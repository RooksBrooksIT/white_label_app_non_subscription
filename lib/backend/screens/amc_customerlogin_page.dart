import 'package:shared_preferences/shared_preferences.dart';
import 'package:subscription_rooks_app/services/firestore_service.dart';
import 'package:subscription_rooks_app/services/notification_service.dart';
import 'package:subscription_rooks_app/services/auth_state_service.dart';

class AMCLoginBackend {
  static Future<String?> checkLoginStatus() async {
    SharedPreferences prefs = await SharedPreferences.getInstance();
    final isExplicitlyLoggedIn = prefs.getBool(AuthStateService.kIsLoggedIn) ?? false;
    final role = prefs.getString(AuthStateService.kUserRole);
    final email = prefs.getString(AuthStateService.kCustomerEmail) ?? prefs.getString('email');
    if (email != null && email.isNotEmpty && (isExplicitlyLoggedIn ? role == 'customer' : true)) {
      return email;
    }
    return null;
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

        final userData = userDocs.first.data();
        final resolvedEmail =
            (userData['email'] ?? '').toString().trim().toLowerCase();
        final sessionEmail = resolvedEmail.isNotEmpty
            ? resolvedEmail
            : (userData['name'] ?? rawInput).toString().trim();

        SharedPreferences prefs = await SharedPreferences.getInstance();
        await prefs.setString('email', sessionEmail);
        await prefs.setString('tenantId', tenantId); // Store tenant association
        await prefs.setBool('app_is_registered', true);
        await prefs.setString('user_role', 'customer');
        await prefs.setString('last_role', 'customer');

        // Save persistent session via AuthStateService
        await AuthStateService.instance.saveCustomerSession(
          email: sessionEmail,
          tenantId: tenantId,
        );

        // Sync branding configuration immediately
        await FirestoreService.instance.syncBranding(tenantId);

        // Register FCM token and start global notification handling immediately upon login
        final userId = (userData['Id'] ?? userDocs.first.id).toString();
        if (userId.isNotEmpty) {
          await NotificationService.instance.registerToken(
            role: 'customer',
            userId: userId,
            email: sessionEmail,
            tenantId: tenantId,
            customerId: userId,
          );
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
