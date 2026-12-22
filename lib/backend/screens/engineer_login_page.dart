import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/foundation.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:subscription_rooks_app/services/firestore_service.dart';
import 'package:subscription_rooks_app/services/notification_service.dart';
import 'package:subscription_rooks_app/services/auth_state_service.dart';

class EngineerLoginBackend {
  static Future<Map<String, dynamic>> checkLoginStatusWithStatus() async {
    SharedPreferences prefs = await SharedPreferences.getInstance();
    final isExplicitlyLoggedIn = prefs.getBool(AuthStateService.kIsLoggedIn) ?? false;
    final role = prefs.getString(AuthStateService.kUserRole);
    final name = prefs.getString(AuthStateService.kEngineerName) ?? prefs.getString('engineerName');
    if (name != null && name.isNotEmpty && (isExplicitlyLoggedIn ? role == 'engineer' : true)) {
      try {
        if (FirebaseAuth.instance.currentUser == null) {
          await FirebaseAuth.instance.signInAnonymously();
        }
      } catch (e) {
        debugPrint('Anonymous Auth failed (checkLoginStatus): $e');
      }

      final tenantId = (prefs.getString(AuthStateService.kTenantId) ?? '').trim();
      final email = (prefs.getString(AuthStateService.kEngineerEmail) ??
              prefs.getString('engineerEmail') ??
              '')
          .trim();
      final engineerDocId = (prefs.getString('engineerUserId') ?? '').trim();

      bool isActive = false;
      if (tenantId.isNotEmpty && tenantId != 'global_user_directory') {
        if (engineerDocId.isNotEmpty) {
          try {
            final docRef = FirestoreService.instance
                .collection('EngineerLogin', tenantId: tenantId)
                .doc(engineerDocId);
            DocumentSnapshot<Map<String, dynamic>> snap;
            try {
              snap = await docRef.get(const GetOptions(source: Source.server));
            } catch (_) {
              snap = await docRef.get();
            }
            if (snap.exists) {
              isActive = AuthStateService.isEngineerStatusActive(snap.data());
            }
          } catch (_) {}
        }
        if (!isActive) {
          isActive = await AuthStateService.instance
              .isEngineerAccountVerifiedActive(
                tenantId: tenantId,
                email: email,
                username: name,
              );
        }
      }

      if (!isActive) {
        await AuthStateService.instance.clearLocalSession();
        try {
          await FirebaseAuth.instance.signOut();
        } catch (_) {}
        return {'username': null, 'isDeactivated': true};
      }

      return {'username': name, 'isDeactivated': false};
    }
    return {'username': null, 'isDeactivated': false};
  }

  static Future<String?> checkLoginStatus() async {
    final res = await checkLoginStatusWithStatus();
    return res['username'] as String?;
  }

  static Future<void> registerFcmToken(
    String engineerName, {
    String? tenantId,
    String? email,
  }) async {
    try {
      // Use the unified NotificationService for consistency
      await NotificationService.instance.registerToken(
        userId: FirebaseAuth.instance.currentUser?.uid ?? engineerName,
        username: engineerName,
        role: 'engineer',
        tenantId: tenantId,
        email: email ?? '',
      );
    } catch (e) {
      debugPrint('Error registering engineer FCM token: $e');
    }
  }

  static Future<Map<String, dynamic>> login(
    String usernameOrEmail,
    String password,
    String referralCode,
  ) async {
    try {
      final cleanInput = usernameOrEmail.replaceAll(RegExp(r'\s+'), '').trim();
      final cleanReferralCode = referralCode.replaceAll(RegExp(r'\s+'), '').trim();
      final isEmailInput = cleanInput.contains('@');

      // 1. Identify Tenant via Referral Code
      final referralData = await FirestoreService.instance
          .validateGlobalReferralCode(cleanReferralCode);
      if (referralData == null) {
        return {'success': false, 'message': 'Invalid Referral Code.'};
      }
      final tenantId = referralData['tenantId']!;
      final referralAppId = referralData['appId'] ?? 'data';

      // 2. Query Engineer within the specific Organization (by Username or Email)
      var querySnapshot = await FirestoreService.instance
          .collection('EngineerLogin', tenantId: tenantId)
          .where(isEmailInput ? 'Email' : 'Username', isEqualTo: cleanInput)
          .where('Password', isEqualTo: password)
          .get();

      if (isEmailInput && querySnapshot.docs.isEmpty) {
        querySnapshot = await FirestoreService.instance
            .collection('EngineerLogin', tenantId: tenantId)
            .where('email', isEqualTo: cleanInput)
            .where('Password', isEqualTo: password)
            .get();
      }

      var matchedDoc =
          querySnapshot.docs.isNotEmpty ? querySnapshot.docs.first : null;

      // 3. Compatibility fallback (case-insensitive email or legacy usernames with spaces)
      if (matchedDoc == null) {
        final legacySnapshot = await FirestoreService.instance
            .collection('EngineerLogin', tenantId: tenantId)
            .where('Password', isEqualTo: password)
            .get();

        if (isEmailInput) {
          final lowerEmail = cleanInput.toLowerCase();
          for (final doc in legacySnapshot.docs) {
            final data = doc.data();
            final storedEmail = (data['Email'] ?? data['email'] ?? '')
                .toString()
                .trim()
                .toLowerCase();
            if (storedEmail.isNotEmpty && storedEmail == lowerEmail) {
              matchedDoc = doc;
              break;
            }
          }
        } else {
          for (final doc in legacySnapshot.docs) {
            final storedUsername = doc.data()['Username']?.toString() ?? '';
            final storedClean =
                storedUsername.replaceAll(RegExp(r'\s+'), '').trim();
            if (storedClean.toLowerCase() == cleanInput.toLowerCase()) {
              // Found existing user record with spaces - auto-migrate to clean username
              await doc.reference.update({'Username': cleanInput});
              matchedDoc = doc;
              break;
            }
          }
        }
      }

      if (matchedDoc != null) {
        // Fetch latest EngineerLogin doc from server to validate status
        Map<String, dynamic> engineerDocData = matchedDoc.data();
        try {
          final freshSnap = await matchedDoc.reference.get(
            const GetOptions(source: Source.server),
          );
          if (freshSnap.exists && freshSnap.data() != null) {
            engineerDocData = freshSnap.data()!;
          }
        } catch (_) {}

        if (!AuthStateService.isEngineerStatusActive(engineerDocData)) {
          return {
            'success': false,
            'isDeactivated': true,
            'message':
                'Your account has been deactivated. Please contact your organization.',
          };
        }

        // 4. Check Organization Subscription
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

        try {
          await FirebaseAuth.instance.signInAnonymously();
        } catch (e) {
          debugPrint('Anonymous Auth failed (login): $e');
        }

        final resolvedUsername =
            (engineerDocData['Username'] ?? cleanInput).toString().trim();
        final email =
            (engineerDocData['Email'] ?? engineerDocData['email'] ?? '')
                .toString()
                .trim();

        SharedPreferences prefs = await SharedPreferences.getInstance();
        await prefs.setString('engineerName', resolvedUsername);
        if (email.isNotEmpty) {
          await prefs.setString('engineerEmail', email);
        }
        await prefs.setString('tenantId', tenantId); // Store tenant association
        await prefs.setBool('app_is_registered', true);
        await prefs.setString('user_role', 'engineer');
        await prefs.setString('last_role', 'engineer');
        await registerFcmToken(
          resolvedUsername,
          tenantId: tenantId,
          email: email,
        );

        // Save persistent session via AuthStateService
        await AuthStateService.instance.saveEngineerSession(
          username: resolvedUsername,
          tenantId: tenantId,
          email: email.isNotEmpty ? email : null,
        );

        // Sync branding configuration immediately
        await FirestoreService.instance.syncBranding(tenantId);

        // Mark engineer as online
        await FirestoreService.instance.updateEngineerStatus(
          tenantId: tenantId,
          username: resolvedUsername,
          isOnline: true,
        );

        final engineerDocId = matchedDoc.id;
        await prefs.setString('engineerUserId', engineerDocId);

        return {
          'success': true,
          'username': resolvedUsername,
          'email': email,
          'userId': engineerDocId,
        };
      } else {
        return {
          'success': false,
          'message': 'Invalid credentials for this organization.',
        };
      }
    } catch (e) {
      return {
        'success': false,
        'message': 'An error occurred. Please try again.',
      };
    }
  }

  static Future<Map<String, dynamic>> resetPassword(
    String username,
    String phone,
    String newPass,
    String referralCode,
  ) async {
    try {
      final cleanUsername = username.replaceAll(RegExp(r'\s+'), '').trim();
      final cleanPhone = phone.replaceAll(RegExp(r'\s+'), '').trim();
      final cleanReferralCode = referralCode.replaceAll(RegExp(r'\s+'), '').trim();

      // 1. Identify Tenant via Referral Code
      final referralData = await FirestoreService.instance
          .validateGlobalReferralCode(cleanReferralCode);
      if (referralData == null) {
        return {'success': false, 'message': 'Invalid Referral Code.'};
      }
      final tenantId = referralData['tenantId']!;

      var query = await FirestoreService.instance
          .collection('EngineerLogin', tenantId: tenantId)
          .where('Username', isEqualTo: cleanUsername)
          .where('Phone', isEqualTo: cleanPhone)
          .get();

      // Compatibility fallback for legacy records with spaces
      if (query.docs.isEmpty) {
        final legacySnapshot = await FirestoreService.instance
            .collection('EngineerLogin', tenantId: tenantId)
            .where('Phone', isEqualTo: cleanPhone)
            .get();

        for (final doc in legacySnapshot.docs) {
          final storedUsername = doc.data()['Username']?.toString() ?? '';
          final storedClean =
              storedUsername.replaceAll(RegExp(r'\s+'), '').trim();
          if (storedClean.toLowerCase() == cleanUsername.toLowerCase()) {
            await doc.reference.update({'Username': cleanUsername});
            query = await FirestoreService.instance
                .collection('EngineerLogin', tenantId: tenantId)
                .where('Username', isEqualTo: cleanUsername)
                .where('Phone', isEqualTo: cleanPhone)
                .get();
            break;
          }
        }
      }

      if (query.docs.isNotEmpty) {
        final docId = query.docs.first.id;
        await FirestoreService.instance
            .collection('EngineerLogin', tenantId: tenantId)
            .doc(docId)
            .update({'Password': newPass});
        return {'success': true, 'message': 'Password updated successfully.'};
      } else {
        return {
          'success': false,
          'message': 'Username, phone number, or referral code is incorrect.',
        };
      }
    } catch (e) {
      return {'success': false, 'message': 'Failed to update password.'};
    }
  }
}
