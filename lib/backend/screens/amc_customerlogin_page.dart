import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:subscription_rooks_app/services/firestore_service.dart';
import 'package:subscription_rooks_app/services/notification_service.dart';
import 'package:subscription_rooks_app/services/auth_state_service.dart';

class AMCLoginBackend {
  static Future<Map<String, dynamic>> checkLoginStatusWithStatus() async {
    SharedPreferences prefs = await SharedPreferences.getInstance();
    final isExplicitlyLoggedIn = prefs.getBool(AuthStateService.kIsLoggedIn) ?? false;
    final role = prefs.getString(AuthStateService.kUserRole);
    final email = prefs.getString(AuthStateService.kCustomerEmail) ?? prefs.getString('email');
    if (email != null && email.isNotEmpty && (isExplicitlyLoggedIn ? role == 'customer' : true)) {
      final tenantId = (prefs.getString(AuthStateService.kTenantId) ??
              prefs.getString(AuthStateService.kDatabaseName) ??
              '')
          .trim();
      final custId = (prefs.getString('customerId') ?? '').trim();

      final isActive =
          tenantId.isNotEmpty &&
          tenantId != 'global_user_directory' &&
          await AuthStateService.instance.isCustomerAccountVerifiedActive(
            tenantId: tenantId,
            email: email,
            customerId: custId,
          );

      if (!isActive) {
        await AuthStateService.instance.clearLocalSession();
        try {
          await FirebaseAuth.instance.signOut();
        } catch (_) {}
        return {'email': null, 'isDeactivated': true};
      }

      return {'email': email, 'isDeactivated': false};
    }
    return {'email': null, 'isDeactivated': false};
  }

  static Future<String?> checkLoginStatus() async {
    final res = await checkLoginStatusWithStatus();
    return res['email'] as String?;
  }

  static Future<Map<String, dynamic>> login(
    String usernameOrEmail,
    String password,
    String referralCode,
  ) async {
    try {
      final rawInput = usernameOrEmail.trim();
      final cleanInput = rawInput.replaceAll(RegExp(r'\s+'), '').toLowerCase();
      final cleanReferralCode = referralCode.replaceAll(RegExp(r'\s+'), '').trim();
      final isEmailInput = rawInput.contains('@');

      // 1. Identify Tenant via Referral Code
      final referralData = await FirestoreService.instance
          .validateGlobalReferralCode(cleanReferralCode);
      if (referralData == null) {
        return {'success': false, 'message': 'Invalid Referral Code.'};
      }
      final tenantId = referralData['tenantId']!;
      final referralAppId = referralData['appId'] ?? 'data';

      // 2. Query User within the specific Organization (by Email or Username)
      var userDocs = await FirestoreService.instance
          .collection('AMC_user', tenantId: tenantId)
          .where(isEmailInput ? 'email' : 'name',
              isEqualTo: isEmailInput ? cleanInput : rawInput)
          .where('password', isEqualTo: password)
          .get()
          .then((s) => s.docs);

      if (userDocs.isEmpty) {
        // Fallback: Check password-matched accounts for case-insensitive or whitespace-normalized match
        final pwdMatches = await FirestoreService.instance
            .collection('AMC_user', tenantId: tenantId)
            .where('password', isEqualTo: password)
            .get();

        if (isEmailInput) {
          for (final doc in pwdMatches.docs) {
            final existingEmail = (doc.data()['email'] ?? '').toString();
            final normalized =
                existingEmail.replaceAll(RegExp(r'\s+'), '').trim().toLowerCase();
            if (normalized.isNotEmpty && normalized == cleanInput) {
              // Auto-migrate record to clean email
              try {
                await doc.reference.update({'email': cleanInput});
              } catch (_) {}
              userDocs = [doc];
              break;
            }
          }
        } else {
          final lowerRaw = rawInput.toLowerCase();
          for (final doc in pwdMatches.docs) {
            final data = doc.data();
            final candidates = [
              data['name'],
              data['username'],
              data['Username'],
            ];
            for (final candidate in candidates) {
              final text = (candidate ?? '').toString().trim();
              if (text.isEmpty) continue;
              final normalized =
                  text.replaceAll(RegExp(r'\s+'), '').toLowerCase();
              if (text.toLowerCase() == lowerRaw || normalized == cleanInput) {
                userDocs = [doc];
                break;
              }
            }
            if (userDocs.isNotEmpty) break;
          }
        }
      }

      if (userDocs.isNotEmpty) {
        // Fetch latest AMC_user doc from server to validate status
        Map<String, dynamic> userData = userDocs.first.data();
        try {
          final freshSnap = await userDocs.first.reference.get(
            const GetOptions(source: Source.server),
          );
          if (freshSnap.exists && freshSnap.data() != null) {
            userData = freshSnap.data()!;
          }
        } catch (_) {}

        if (!AuthStateService.isCustomerStatusActive(userData)) {
          return {
            'success': false,
            'isDeactivated': true,
            'message':
                'Your account has been deactivated. Please contact your organization.',
          };
        }

        // 3. Check Organization Subscription
        final isSubscribed = await FirestoreService.instance.isTenantActive(
          tenantId: tenantId,
          appId: referralAppId,
        );
        if (!isSubscribed) {
          return {
            'success': false,
            'message':
                'Your organization\'s subscription has expired. Please contact your admin.',
          };
        }

        final resolvedEmail =
            (userData['email'] ?? '').toString().trim().toLowerCase();
        final sessionEmail = resolvedEmail.isNotEmpty
            ? resolvedEmail
            : (userData['name'] ?? rawInput).toString().trim();
        final resolvedName = (userData['name'] ?? 'Guest').toString().trim();
        final userId = (userData['Id'] ?? userDocs.first.id).toString().trim();
        final resolvedPhone =
            (userData['Phone Number'] ?? userData['phonenumber'])
                ?.toString()
                .trim() ??
            '';

        SharedPreferences prefs = await SharedPreferences.getInstance();
        await Future.wait([
          prefs.setString('email', sessionEmail),
          prefs.setString('tenantId', tenantId),
          prefs.setBool('app_is_registered', true),
          prefs.setString('user_role', 'customer'),
          prefs.setString('last_role', 'customer'),
          if (resolvedName.isNotEmpty)
            prefs.setString('customerName', resolvedName),
          if (userId.isNotEmpty) prefs.setString('customerId', userId),
          if (resolvedPhone.isNotEmpty)
            prefs.setString('customerPhone', resolvedPhone),
          // Save persistent session via AuthStateService
          AuthStateService.instance.saveCustomerSession(
            email: sessionEmail,
            tenantId: tenantId,
          ),
        ]);

        // Sync branding & register FCM token in background so dashboard opens immediately
        FirestoreService.instance.syncBranding(tenantId).catchError((_) {});

        if (userId.isNotEmpty) {
          NotificationService.instance
              .registerToken(
                role: 'customer',
                userId: userId,
                email: sessionEmail,
                tenantId: tenantId,
                customerId: userId,
                phoneNumber: resolvedPhone,
                displayName: resolvedName,
              )
              .catchError((_) {});
          NotificationService.instance.startCustomerNotificationListener(
            customerId: userId,
            tenantId: tenantId,
          );
        }

        return {'success': true};
      } else {
        return {
          'success': false,
          'message':
              'Invalid username, email, or password for this organization.',
        };
      }
    } catch (e) {
      return {'success': false, 'message': 'An error occurred: $e'};
    }
  }
}
