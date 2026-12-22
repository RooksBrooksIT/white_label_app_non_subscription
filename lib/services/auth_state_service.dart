import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:subscription_rooks_app/services/firestore_service.dart';
import 'package:subscription_rooks_app/services/theme_service.dart';
import 'package:subscription_rooks_app/services/notification_service.dart';
import 'package:subscription_rooks_app/frontend/screens/admin_dashboard.dart';
import 'package:subscription_rooks_app/frontend/screens/engineer_dashboard_page.dart';
import 'package:subscription_rooks_app/frontend/screens/amc_main_page.dart';
import 'package:subscription_rooks_app/frontend/screens/role_selection_screen.dart';
import 'package:subscription_rooks_app/frontend/screens/unified_login_screen.dart';
import 'package:subscription_rooks_app/services/subscription_expiry_service.dart';
import 'package:subscription_rooks_app/services/payment_recovery_service.dart';
import 'package:subscription_rooks_app/subscription/payment_recovery_screen.dart';
import 'package:subscription_rooks_app/subscription/subscription_plans_screen.dart';

class AuthStateService extends ChangeNotifier {
  AuthStateService._();
  static final AuthStateService instance = AuthStateService._();

  static const String _kIsRegistered = 'app_is_registered';
  static const String _kUserRole = 'user_role';
  static const String _kBrandingCompleted = 'branding_completed';

  // Standardized session keys for SharedPreferences-based login persistence
  static const String kIsLoggedIn = 'is_logged_in';
  static const String kUserRole = 'user_role';
  static const String kAdminIsLoggedIn = 'admin_isLoggedIn';
  static const String kAdminEmail = 'admin_email';
  static const String kAdminOrgCollection = 'admin_org_collection';
  static const String kEngineerName = 'engineerName';
  static const String kEngineerEmail = 'engineerEmail';
  static const String kCustomerEmail = 'email';
  static const String kTenantId = 'tenantId';
  static const String kDatabaseName = 'databaseName';
  static const String kAppName = 'appName';

  /// Save session for Admin / Business Owner role
  Future<void> saveAdminSession({
    required String email,
    required String tenantId,
    String? appName,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await Future.wait([
      prefs.setBool(kIsLoggedIn, true),
      prefs.setString(kUserRole, 'admin'),
      prefs.setString('last_role', 'admin'),
      prefs.setBool(kAdminIsLoggedIn, true),
      prefs.setString(kAdminEmail, email),
      prefs.setBool(_kIsRegistered, true),
      prefs.setBool(_kBrandingCompleted, true),
      if (tenantId.isNotEmpty) ...[
        prefs.setString(kAdminOrgCollection, tenantId),
        prefs.setString(kTenantId, tenantId),
        prefs.setString(kDatabaseName, tenantId),
        prefs.setBool('${_kBrandingCompleted}_$tenantId', true),
      ],
      if (appName != null && appName.isNotEmpty)
        prefs.setString(kAppName, appName),
    ]);
    _isRegistered = true;
    notifyListeners();
  }

  /// Save session for Service Engineer role
  Future<void> saveEngineerSession({
    required String username,
    required String tenantId,
    String? email,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await Future.wait([
      prefs.setBool(kIsLoggedIn, true),
      prefs.setString(kUserRole, 'engineer'),
      prefs.setString('last_role', 'engineer'),
      prefs.setString(kEngineerName, username),
      if (email != null && email.isNotEmpty)
        prefs.setString(kEngineerEmail, email),
      if (tenantId.isNotEmpty) ...[
        prefs.setString(kTenantId, tenantId),
        prefs.setString(kDatabaseName, tenantId),
      ],
      prefs.setBool(_kIsRegistered, true),
    ]);
    _isRegistered = true;
    notifyListeners();
  }

  /// Save session for Customer role
  Future<void> saveCustomerSession({
    required String email,
    required String tenantId,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await Future.wait([
      prefs.setBool(kIsLoggedIn, true),
      prefs.setString(kUserRole, 'customer'),
      prefs.setString('last_role', 'customer'),
      prefs.setString(kCustomerEmail, email),
      if (tenantId.isNotEmpty) ...[
        prefs.setString(kTenantId, tenantId),
        prefs.setString(kDatabaseName, tenantId),
      ],
      prefs.setBool(_kIsRegistered, true),
    ]);
    _isRegistered = true;
    notifyListeners();
  }

  FirebaseAuth? _auth;
  FirebaseAuth get auth {
    if (_auth == null) {
      try {
        _auth = FirebaseAuth.instance;
      } catch (e) {
        debugPrint('Failed to get FirebaseAuth instance: $e');
      }
    }
    return _auth!;
  }

  bool _isRegistered = false;
  bool get isRegistered => _isRegistered;
  User? get currentUser => _auth?.currentUser;

  // Temporary storage for registration data during the multi-step process
  Map<String, dynamic>? _pendingRegistrationData;

  void restorePendingRegistrationData(Map<String, dynamic> data) {
    _pendingRegistrationData = data;
  }

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    _isRegistered = prefs.getBool(_kIsRegistered) ?? false;

    try {
      _auth = FirebaseAuth.instance;
      // Also check if user is logged in via Firebase
      if (_auth?.currentUser != null) {
        // If Firebase user exists, we consider it a registered session
        _isRegistered = true;
        await prefs.setBool(_kIsRegistered, true);
      }
    } catch (e) {
      debugPrint('Firebase not fully ready during AuthStateService.init: $e');
    }
  }

  Future<Map<String, dynamic>> registerUser({
    required String name,
    required String email,
    required String password,
    required String role,
    String? phone,
    Map<String, dynamic>? additionalData,
    bool deferAuth = false,
  }) async {
    try {
      final cleanEmail = email
          .replaceAll(RegExp(r'\s+'), '')
          .trim()
          .toLowerCase();
      final resolvedPhone =
          phone?.trim() ??
          (additionalData?['phone'] as String?)?.trim() ??
          (additionalData?['customerMobile'] as String?)?.trim() ??
          '';

      final Map<String, dynamic> mergedAdditionalData = {
        if (resolvedPhone.isNotEmpty) ...{
          'phone': resolvedPhone,
          'customerMobile': resolvedPhone,
        },
        ...?additionalData,
      };

      if (deferAuth) {
        final auth = FirebaseAuth.instance;

        // 1. Validate credentials by creating or signing in the Auth account
        if (auth.currentUser == null || auth.currentUser!.email != cleanEmail) {
          try {
            await auth.createUserWithEmailAndPassword(
              email: cleanEmail,
              password: password,
            );
          } on FirebaseAuthException catch (e) {
            if (e.code == 'email-already-in-use') {
              try {
                await auth.signInWithEmailAndPassword(
                  email: cleanEmail,
                  password: password,
                );
                debugPrint(
                  'User already exists, signed in to validate credentials',
                );
              } catch (signInError) {
                return {
                  'success': false,
                  'message':
                      'Auth Error: The email address is already in use and the password provided is incorrect.',
                };
              }
            } else {
              return {
                'success': false,
                'message': 'Auth Error: ${e.message} (Code: ${e.code})',
              };
            }
          }
        }

        final uid = auth.currentUser!.uid;

        // Determine tenant ID
        String targetScope = '';
        if (mergedAdditionalData.containsKey('tenantId') &&
            (mergedAdditionalData['tenantId'] as String).isNotEmpty) {
          targetScope = mergedAdditionalData['tenantId'];
        } else {
          targetScope = await FirestoreService.getUniqueTenantId(name);
          mergedAdditionalData['tenantId'] = targetScope;
        }

        // Store data in memory
        _pendingRegistrationData = {
          'uid': uid,
          'name': name,
          'email': cleanEmail,
          'password': password,
          'phone': resolvedPhone,
          'role': role,
          'tenantId': targetScope,
          'additionalData': mergedAdditionalData,
        };

        // 2. Immediately write the initial user record to Firestore (with active: false until paid)
        final initialUserData = {
          'uid': uid,
          'name': name,
          'email': cleanEmail,
          if (resolvedPhone.isNotEmpty) ...{
            'phone': resolvedPhone,
            'customerMobile': resolvedPhone,
          },
          'role': role,
          'registeredAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
          'isApproved': role == 'admin' ? true : false,
          'active': false,
          'tenantId': targetScope,
          ...mergedAdditionalData,
        };

        await FirestoreService.instance
            .collection('users', tenantId: targetScope)
            .doc(uid)
            .set(initialUserData, SetOptions(merge: true));

        // Register in Global Directory
        await FirestoreService.instance.saveUserDirectory(
          uid: uid,
          tenantId: targetScope,
          appName: 'data',
          role: role,
          email: cleanEmail,
          name: name,
          phone: resolvedPhone,
        );

        // Persist pending tenant to SharedPreferences as safety fallback
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('pending_tenantId', targetScope);
        await prefs.setString('pending_email', cleanEmail);
        if (resolvedPhone.isNotEmpty) {
          await prefs.setString('pending_phone', resolvedPhone);
        }

        debugPrint(
          'Account auth validated & initial record created in Firestore for $cleanEmail ($targetScope)',
        );
        return {'success': true, 'message': 'Account details saved.'};
      }

      final auth = FirebaseAuth.instance;

      // 1. Check if user is already logged in with same email
      if (auth.currentUser != null && auth.currentUser!.email == cleanEmail) {
        debugPrint('User already authenticated: ${auth.currentUser!.uid}');
      } else {
        try {
          await auth.createUserWithEmailAndPassword(
            email: cleanEmail,
            password: password,
          );
        } on FirebaseAuthException catch (e) {
          if (e.code == 'email-already-in-use') {
            try {
              await auth.signInWithEmailAndPassword(
                email: cleanEmail,
                password: password,
              );
              debugPrint('User already exists, signed in instead');
            } catch (signInError) {
              return {
                'success': false,
                'message':
                    'Auth Error: The email address is already in use by another account.',
              };
            }
          } else {
            rethrow;
          }
        }
      }

      final uid = auth.currentUser!.uid;

      // Store data for finalization
      _pendingRegistrationData = {
        'uid': uid,
        'name': name,
        'email': cleanEmail,
        'password': password,
        'phone': resolvedPhone,
        'role': role,
        'additionalData': mergedAdditionalData,
        if (mergedAdditionalData.containsKey('tenantId'))
          'tenantId': mergedAdditionalData['tenantId'],
      };

      return await finalizeRegistration();
    } on FirebaseAuthException catch (e) {
      debugPrint('Registration Error (FirebaseAuth): ${e.code} - ${e.message}');
      return {
        'success': false,
        'message': 'Auth Error: ${e.message} (Code: ${e.code})',
      };
    } catch (e) {
      debugPrint('Registration Error (App): $e');
      return {'success': false, 'message': 'System Error: ${e.toString()}'};
    }
  }

  /// Creates the actual Firebase Auth account and then the Firestore records.
  /// Used after successful payment for new users.
  Future<Map<String, dynamic>> createAndFinalizeAccount({
    Map<String, dynamic>? fallbackData,
  }) async {
    final data = _pendingRegistrationData ?? fallbackData;
    if (data == null) {
      return {
        'success': false,
        'message': 'No pending registration data found.',
      };
    }

    try {
      final email = data['email'];
      final password = data['password'];

      final auth = FirebaseAuth.instance;

      // 1. Create the Auth account if not already logged in
      if (auth.currentUser == null || auth.currentUser!.email != email) {
        try {
          await auth.createUserWithEmailAndPassword(
            email: email,
            password: password,
          );
        } on FirebaseAuthException catch (e) {
          if (e.code == 'email-already-in-use') {
            await auth.signInWithEmailAndPassword(
              email: email,
              password: password,
            );
          } else {
            rethrow;
          }
        }
      }

      final uid = auth.currentUser!.uid;
      data['uid'] = uid;
      _pendingRegistrationData = data;

      // 2. Call standard finalization to create Firestore records
      return await finalizeRegistration(fallbackData: data);
    } catch (e) {
      debugPrint('Error creating and finalizing account: $e');
      return {'success': false, 'message': e.toString()};
    }
  }

  Future<Map<String, dynamic>> finalizeRegistration({
    Map<String, dynamic>? fallbackData,
  }) async {
    final data = _pendingRegistrationData ?? fallbackData;
    if (data == null) {
      // Fallback from active Firebase Auth user if available
      final currentAuthUser = auth.currentUser;
      if (currentAuthUser != null) {
        final prefs = await SharedPreferences.getInstance();
        final tenantId =
            prefs.getString('pending_tenantId') ??
            prefs.getString('admin_org_collection') ??
            ThemeService.instance.databaseName;
        if (tenantId.isNotEmpty) {
          final email =
              currentAuthUser.email ?? prefs.getString('pending_email') ?? '';
          final phone = prefs.getString('pending_phone') ?? '';
          await FirestoreService.instance
              .collection('users', tenantId: tenantId)
              .doc(currentAuthUser.uid)
              .set({
                'uid': currentAuthUser.uid,
                'email': email,
                if (phone.isNotEmpty) ...{
                  'phone': phone,
                  'customerMobile': phone,
                },
                'tenantId': tenantId,
                'updatedAt': FieldValue.serverTimestamp(),
              }, SetOptions(merge: true));

          return {'success': true, 'uid': currentAuthUser.uid};
        }
      }
      return {'success': false, 'message': 'No registration data found.'};
    }

    try {
      final uid = data['uid'] ?? auth.currentUser?.uid;
      if (uid == null) {
        return {'success': false, 'message': 'User authentication ID missing.'};
      }

      final name = data['name'] ?? 'User';
      final email = data['email'] ?? auth.currentUser?.email ?? '';
      final role = data['role'] ?? 'admin';
      final additionalData =
          data['additionalData'] as Map<String, dynamic>? ?? {};
      final phone =
          (data['phone'] as String?)?.trim() ??
          (additionalData['phone'] as String?)?.trim() ??
          (additionalData['customerMobile'] as String?)?.trim() ??
          '';

      // Determine proper scope (User/Company DB)
      String targetScope = '';
      if (data.containsKey('tenantId') &&
          (data['tenantId'] as String).isNotEmpty) {
        targetScope = data['tenantId'];
      } else if (additionalData.containsKey('tenantId') &&
          (additionalData['tenantId'] as String).isNotEmpty) {
        targetScope = additionalData['tenantId'];
      } else if (additionalData.containsKey('linkedAppName')) {
        targetScope = additionalData['linkedAppName'];
      } else {
        targetScope = await FirestoreService.getUniqueTenantId(name);
      }

      // 2. Store details in Firestore (Isolated to Company DB)
      final userData = {
        'uid': uid,
        'name': name,
        'email': email,
        if (phone.isNotEmpty) ...{'phone': phone, 'customerMobile': phone},
        'role': role,
        'registeredAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
        'isApproved': role == 'admin' ? true : false,
        'active': true, // User is finalized after successful setup
        'tenantId': targetScope,
        ...additionalData,
      };

      // Store in the specific Company's 'users' collection with merge
      await FirestoreService.instance
          .collection('users', tenantId: targetScope)
          .doc(uid)
          .set(userData, SetOptions(merge: true));

      // 2b. Register in Global Directory for Login Lookup
      await FirestoreService.instance.saveUserDirectory(
        uid: uid,
        tenantId: targetScope,
        appName: 'data',
        role: role,
        email: email,
        name: name,
        phone: phone,
      );

      // 3. Mark as registered and persist session locally
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(kIsLoggedIn, true);
      await prefs.setBool(_kIsRegistered, true);
      await prefs.setString(kUserRole, role);
      await prefs.setString(_kUserRole, role);
      _isRegistered = true;

      if (role == 'admin' || role == 'Owner') {
        await saveAdminSession(
          email: email,
          tenantId: targetScope,
          appName: name,
        );

        ThemeService.instance.updateTheme(
          primary: ThemeService.instance.primaryColor,
          secondary: ThemeService.instance.secondaryColor,
          backgroundColor: ThemeService.instance.backgroundColor,
          isDarkMode: ThemeService.instance.isDarkMode,
          fontFamily: ThemeService.instance.fontFamily,
          appName: name,
          databaseName: targetScope,
        );
      }

      if (role == 'customer') {
        final custId = (data['Id'] ?? data['customerId'] ?? data['id'] ?? uid)
            .toString();
        final phone =
            (data['Phone Number'] ?? data['phonenumber'])?.toString();
        NotificationService.instance.registerToken(
          role: 'customer',
          userId: uid,
          email: email,
          tenantId: targetScope,
          customerId: custId,
          phoneNumber: phone,
          displayName: data['name'] as String?,
        );
      } else if (role == 'engineer') {
        NotificationService.instance.registerToken(
          role: 'engineer',
          userId: uid,
          username: (data['Username'] ?? data['name'] ?? email).toString(),
          email: email,
          tenantId: targetScope,
          displayName: data['name'] as String?,
        );
      } else if (role == 'admin' || role == 'Owner') {
        NotificationService.instance.registerToken(
          role: 'admin',
          userId: uid,
          email: email,
          tenantId: targetScope,
          displayName: data['name'] as String?,
        );
      }

      _pendingRegistrationData = null; // Clear after successful save
      notifyListeners();

      return {'success': true, 'uid': uid};
    } catch (e) {
      debugPrint('Finalize Registration Error: $e');
      return {'success': false, 'message': 'Finalize Error: ${e.toString()}'};
    }
  }

  StreamSubscription<dynamic>? _engineerStatusSubscription;
  bool _isEngineerDeactivatedModalOpen = false;
  BuildContext? _engineerDeactivatedModalContext;

  StreamSubscription<dynamic>? _customerStatusSubscription;
  bool _isCustomerDeactivatedModalOpen = false;
  BuildContext? _customerDeactivatedModalContext;

  /// Strict status validation for Customer accounts:
  /// requires `status == "Active"` (case-insensitive) and `isActive != false`.
  /// Missing, invalid, or "Deactivated" status returns false.
  static bool isCustomerStatusActive(Map<String, dynamic>? data) {
    if (data == null) return false;
    final status = (data['status'] ?? '').toString().trim().toLowerCase();
    if (status != 'active') return false;
    if (data['isActive'] == false) return false;
    return true;
  }

  /// Fetches the latest `AMC_user` record from Firestore (preferring server)
  /// and verifies its `status` field.
  Future<bool> isCustomerAccountVerifiedActive({
    required String tenantId,
    String email = '',
    String customerId = '',
  }) async {
    final cleanTenant = tenantId.trim();
    if (cleanTenant.isEmpty || cleanTenant == 'global_user_directory') {
      return false;
    }
    final cleanEmail = email.replaceAll(RegExp(r'\s+'), '').trim().toLowerCase();
    final cleanCustId = customerId.trim();

    Future<QuerySnapshot<Map<String, dynamic>>> runQuery(
      Query<Map<String, dynamic>> query,
    ) async {
      try {
        return await query.get(const GetOptions(source: Source.server));
      } catch (_) {
        return await query.get();
      }
    }

    try {
      final col = FirestoreService.instance.collection(
        'AMC_user',
        tenantId: cleanTenant,
      );

      if (cleanCustId.isNotEmpty) {
        DocumentSnapshot<Map<String, dynamic>> docSnap;
        try {
          docSnap = await col
              .doc(cleanCustId)
              .get(const GetOptions(source: Source.server));
        } catch (_) {
          docSnap = await col.doc(cleanCustId).get();
        }
        if (docSnap.exists) {
          return isCustomerStatusActive(docSnap.data());
        }
      }

      if (cleanEmail.isNotEmpty) {
        final byEmail = await runQuery(
          col.where('email', isEqualTo: cleanEmail).limit(1),
        );
        if (byEmail.docs.isNotEmpty) {
          return isCustomerStatusActive(byEmail.docs.first.data());
        }
      }

      if (cleanCustId.isNotEmpty) {
        final byId = await runQuery(
          col.where('Id', isEqualTo: cleanCustId).limit(1),
        );
        if (byId.docs.isNotEmpty) {
          return isCustomerStatusActive(byId.docs.first.data());
        }
      }

      return false;
    } catch (e) {
      debugPrint('isCustomerAccountVerifiedActive error: $e');
      return false;
    }
  }

  /// Starts a real-time Firestore listener on the active customer's `AMC_user`
  /// record. If `status` changes to `"Deactivated"` (or becomes invalid),
  /// immediately displays a persistent, non-dismissible modal across the Customer module.
  void startCustomerStatusMonitor({
    required String tenantId,
    String customerId = '',
    String email = '',
  }) {
    final cleanTenant = tenantId.trim();
    if (cleanTenant.isEmpty || cleanTenant == 'global_user_directory') return;

    _customerStatusSubscription?.cancel();
    _customerStatusSubscription = null;

    final col = FirestoreService.instance.collection(
      'AMC_user',
      tenantId: cleanTenant,
    );

    void handleCustomerData(Map<String, dynamic>? data) {
      if (data == null) return;
      if (!isCustomerStatusActive(data)) {
        _showPersistentCustomerDeactivatedModal();
      } else {
        _dismissPersistentCustomerDeactivatedModal();
      }
    }

    final cleanCustId = customerId.trim();
    final cleanEmail = email.replaceAll(RegExp(r'\s+'), '').trim().toLowerCase();

    if (cleanCustId.isNotEmpty) {
      _customerStatusSubscription = col.doc(cleanCustId).snapshots().listen((
        snap,
      ) {
        if (snap.exists) {
          handleCustomerData(snap.data());
        } else if (cleanEmail.isNotEmpty) {
          col.where('email', isEqualTo: cleanEmail).limit(1).snapshots().listen(
            (qSnap) {
              if (qSnap.docs.isNotEmpty) {
                handleCustomerData(qSnap.docs.first.data());
              }
            },
          );
        }
      });
    } else if (cleanEmail.isNotEmpty) {
      _customerStatusSubscription = col
          .where('email', isEqualTo: cleanEmail)
          .limit(1)
          .snapshots()
          .listen((snap) {
            if (snap.docs.isNotEmpty) {
              handleCustomerData(snap.docs.first.data());
            }
          });
    }
  }

  /// Stops the real-time Customer status monitor (e.g. on logout).
  void stopCustomerStatusMonitor() {
    _customerStatusSubscription?.cancel();
    _customerStatusSubscription = null;
    _dismissPersistentCustomerDeactivatedModal();
  }

  void _showPersistentCustomerDeactivatedModal() {
    if (_isCustomerDeactivatedModalOpen) return;
    final ctx = SubscriptionExpiryService.instance.navigatorKey.currentContext;
    if (ctx == null || !ctx.mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _showPersistentCustomerDeactivatedModal();
      });
      return;
    }

    _isCustomerDeactivatedModalOpen = true;
    showDialog<void>(
      context: ctx,
      barrierDismissible: false,
      useRootNavigator: true,
      builder: (dialogCtx) {
        _customerDeactivatedModalContext = dialogCtx;
        return PopScope(
          canPop: false,
          child: AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEE2E2),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.block_rounded,
                    color: Color(0xFFDC2626),
                    size: 22,
                  ),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Account Deactivated',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
            content: const Text(
              'Your account has been deactivated. Please contact your organization.',
              style: TextStyle(fontSize: 14, color: Color(0xFF334155)),
            ),
          ),
        );
      },
    ).whenComplete(() {
      _isCustomerDeactivatedModalOpen = false;
      _customerDeactivatedModalContext = null;
    });
  }

  void _dismissPersistentCustomerDeactivatedModal() {
    if (!_isCustomerDeactivatedModalOpen) return;
    final dialogCtx = _customerDeactivatedModalContext;
    _isCustomerDeactivatedModalOpen = false;
    _customerDeactivatedModalContext = null;
    if (dialogCtx != null && dialogCtx.mounted) {
      Navigator.of(dialogCtx, rootNavigator: true).pop();
    }
  }

  /// Starts a real-time Firestore listener on the active engineer's `EngineerLogin`
  /// record. If `status` changes to `"Deactivated"` (or becomes invalid),
  /// immediately displays a persistent, non-dismissible modal across the Engineer module.
  void startEngineerStatusMonitor({
    required String tenantId,
    String username = '',
    String email = '',
    String engineerDocId = '',
  }) {
    final cleanTenant = tenantId.trim();
    if (cleanTenant.isEmpty || cleanTenant == 'global_user_directory') return;

    _engineerStatusSubscription?.cancel();
    _engineerStatusSubscription = null;

    final col = FirestoreService.instance.collection(
      'EngineerLogin',
      tenantId: cleanTenant,
    );

    void handleEngineerData(Map<String, dynamic>? data) {
      if (data == null) return;
      final isActive = isEngineerStatusActive(data);
      if (!isActive) {
        _showPersistentEngineerDeactivatedModal();
      } else {
        _dismissPersistentEngineerDeactivatedModal();
      }
    }

    final cleanDocId = engineerDocId.trim();
    final cleanUsername = username.trim();
    final cleanEmail = email.replaceAll(RegExp(r'\s+'), '').trim().toLowerCase();

    if (cleanDocId.isNotEmpty) {
      _engineerStatusSubscription = col.doc(cleanDocId).snapshots().listen((
        snap,
      ) {
        if (snap.exists) {
          handleEngineerData(snap.data());
        }
      });
    } else if (cleanUsername.isNotEmpty) {
      _engineerStatusSubscription = col
          .where('Username', isEqualTo: cleanUsername)
          .limit(1)
          .snapshots()
          .listen((snap) {
            if (snap.docs.isNotEmpty) {
              handleEngineerData(snap.docs.first.data());
            }
          });
    } else if (cleanEmail.isNotEmpty) {
      _engineerStatusSubscription = col
          .where('Email', isEqualTo: cleanEmail)
          .limit(1)
          .snapshots()
          .listen((snap) {
            if (snap.docs.isNotEmpty) {
              handleEngineerData(snap.docs.first.data());
            }
          });
    }
  }

  /// Stops the real-time Engineer status monitor (e.g. on logout).
  void stopEngineerStatusMonitor() {
    _engineerStatusSubscription?.cancel();
    _engineerStatusSubscription = null;
    _dismissPersistentEngineerDeactivatedModal();
  }

  void _showPersistentEngineerDeactivatedModal() {
    if (_isEngineerDeactivatedModalOpen) return;
    final ctx = SubscriptionExpiryService.instance.navigatorKey.currentContext;
    if (ctx == null || !ctx.mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _showPersistentEngineerDeactivatedModal();
      });
      return;
    }

    _isEngineerDeactivatedModalOpen = true;
    showDialog<void>(
      context: ctx,
      barrierDismissible: false,
      useRootNavigator: true,
      builder: (dialogCtx) {
        _engineerDeactivatedModalContext = dialogCtx;
        return PopScope(
          canPop: false,
          child: AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEE2E2),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.block_rounded,
                    color: Color(0xFFDC2626),
                    size: 22,
                  ),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Account Deactivated',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                ),
              ],
            ),
            content: const Text(
              'Your account has been deactivated. Please contact your organization.',
              style: TextStyle(fontSize: 14, color: Color(0xFF334155)),
            ),
          ),
        );
      },
    ).whenComplete(() {
      _isEngineerDeactivatedModalOpen = false;
      _engineerDeactivatedModalContext = null;
    });
  }

  void _dismissPersistentEngineerDeactivatedModal() {
    if (!_isEngineerDeactivatedModalOpen) return;
    final dialogCtx = _engineerDeactivatedModalContext;
    _isEngineerDeactivatedModalOpen = false;
    _engineerDeactivatedModalContext = null;
    if (dialogCtx != null && dialogCtx.mounted) {
      Navigator.of(dialogCtx, rootNavigator: true).pop();
    }
  }

  /// Strict status validation for Engineer accounts:
  /// requires `status == "Active"` (case-insensitive) and `isActive != false`.
  /// Missing, invalid, or "Deactivated" status returns false.
  static bool isEngineerStatusActive(Map<String, dynamic>? data) {
    if (data == null) return false;
    final status = (data['status'] ?? '').toString().trim().toLowerCase();
    if (status != 'active') return false;
    if (data['isActive'] == false) return false;
    return true;
  }

  /// Fetches the latest EngineerLogin record from Firestore (preferring server)
  /// and verifies its `status` field.
  Future<bool> isEngineerAccountVerifiedActive({
    required String tenantId,
    String email = '',
    String username = '',
  }) async {
    final cleanTenant = tenantId.trim();
    if (cleanTenant.isEmpty || cleanTenant == 'global_user_directory') {
      return false;
    }
    final cleanEmail = email.replaceAll(RegExp(r'\s+'), '').trim().toLowerCase();
    final cleanUsername = username.trim();

    Future<QuerySnapshot<Map<String, dynamic>>> runQuery(
      Query<Map<String, dynamic>> query,
    ) async {
      try {
        return await query.get(const GetOptions(source: Source.server));
      } catch (_) {
        return await query.get();
      }
    }

    try {
      final col = FirestoreService.instance.collection(
        'EngineerLogin',
        tenantId: cleanTenant,
      );

      if (cleanEmail.isNotEmpty) {
        final byEmail = await runQuery(
          col.where('Email', isEqualTo: cleanEmail).limit(1),
        );
        if (byEmail.docs.isNotEmpty) {
          return isEngineerStatusActive(byEmail.docs.first.data());
        }
      }

      if (cleanUsername.isNotEmpty) {
        final byUsername = await runQuery(
          col.where('Username', isEqualTo: cleanUsername).limit(1),
        );
        if (byUsername.docs.isNotEmpty) {
          return isEngineerStatusActive(byUsername.docs.first.data());
        }
      }

      return false;
    } catch (e) {
      debugPrint('isEngineerAccountVerifiedActive error: $e');
      return false;
    }
  }

  /// Returns true unless the account document explicitly marks it deactivated.
  static bool isAccountActiveFromData(Map<String, dynamic>? data) {
    if (data == null) return true;
    if (data['isActive'] == false) return false;
    final status = (data['status'] ?? '').toString().trim().toLowerCase();
    if (status == 'deactivated' || status == 'inactive') return false;
    return true;
  }

  /// Syncs activation status to matching user records in `{tenantId}/data/users`.
  Future<void> syncUserAccountActiveStatus({
    required String tenantId,
    required String email,
    required bool isActive,
  }) async {
    final cleanTenant = tenantId.trim();
    final cleanEmail = email.replaceAll(RegExp(r'\s+'), '').trim().toLowerCase();
    if (cleanTenant.isEmpty ||
        cleanTenant == 'global_user_directory' ||
        cleanEmail.isEmpty) {
      return;
    }
    try {
      final snap = await FirestoreService.instance
          .collection('users', tenantId: cleanTenant)
          .where('email', isEqualTo: cleanEmail)
          .get();
      for (final doc in snap.docs) {
        await doc.reference.set({
          'isActive': isActive,
          'status': isActive ? 'Active' : 'Deactivated',
          'statusUpdatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }
    } catch (e) {
      debugPrint('syncUserAccountActiveStatus error: $e');
    }
  }

  Future<Map<String, dynamic>> loginUser(String email, String password) async {
    try {
      final cleanEmail = email
          .replaceAll(RegExp(r'\s+'), '')
          .trim()
          .toLowerCase();

      UserCredential userCredential = await auth.signInWithEmailAndPassword(
        email: cleanEmail,
        password: password,
      );

      final uid = userCredential.user!.uid;

      // 1. Check Global Directory for Tenant Association
      final metadata = await FirestoreService.instance.getUserMetadata(uid);
      String scope = ThemeService.instance.appName;

      if (metadata != null) {
        scope = metadata['tenantId'] ?? scope;
        // Fetch actual branding from 'branding/config' under the tenant
        // Always prefer the stable 'data' bucket for branding
        final brandingDoc = await FirestoreService.instance
            .brandingDoc(tenantId: scope, appId: 'data')
            .get();

        Map<String, dynamic>? brandingData;
        if (brandingDoc.exists) {
          brandingData = brandingDoc.data();
        } else {
          // Fallback check if for some reason 'data' isn't there but a named one is
          final appNameFromMetadata = metadata['appName'];
          if (appNameFromMetadata != null && appNameFromMetadata != 'data') {
            final namedDoc = await FirestoreService.instance
                .brandingDoc(tenantId: scope, appId: appNameFromMetadata)
                .get();
            if (namedDoc.exists) {
              brandingData = namedDoc.data();
            }
          }
        }

        final appName = brandingData?['appName'] ?? metadata['appName'];

        ThemeService.instance.updateTheme(
          primary: brandingData?['primaryColor'] != null
              ? Color(brandingData!['primaryColor'])
              : ThemeService.instance.primaryColor,
          secondary: brandingData?['secondaryColor'] != null
              ? Color(brandingData!['secondaryColor'])
              : ThemeService.instance.secondaryColor,
          backgroundColor: brandingData?['backgroundColor'] != null
              ? Color(brandingData!['backgroundColor'])
              : ThemeService.instance.backgroundColor,
          isDarkMode:
              brandingData?['useDarkMode'] ?? ThemeService.instance.isDarkMode,
          fontFamily:
              brandingData?['fontFamily'] ?? ThemeService.instance.fontFamily,
          appName: appName ?? scope,
          databaseName: scope,
          logoUrl: brandingData?['logoUrl'],
        );
      }

      // Fetch user data from the specific Company DB
      final doc = await FirestoreService.instance
          .collection('users', tenantId: scope)
          .doc(uid)
          .get();

      if (!doc.exists) {
        // Fallback: Check global/default bucket if not found in specific scope?
        // Or return error.
        return {'success': false, 'message': 'User record not found in $scope'};
      }

      final userData = doc.data() as Map<String, dynamic>;
      final role = userData['role'] ?? 'user';

      if (role == 'engineer' || role == 'customer') {
        final bool isAccountActive = role == 'engineer'
            ? await isEngineerAccountVerifiedActive(
                tenantId: scope,
                email: cleanEmail,
                username:
                    (userData['Username'] ?? userData['name'] ?? '').toString(),
              )
            : await isCustomerAccountVerifiedActive(
                tenantId: scope,
                email: cleanEmail,
                customerId:
                    (userData['Id'] ??
                            userData['customerId'] ??
                            userData['id'] ??
                            '')
                        .toString(),
              );

        if (!isAccountActive) {
          await auth.signOut();
          return {
            'success': false,
            'isDeactivated': true,
            'message':
                'Your account has been deactivated. Please contact your organization.',
          };
        }
      }

      // Check subscription status
      final isSubscribed = await FirestoreService.instance.isTenantActive(
        tenantId: scope,
        appId: 'data',
      );

      if (!isSubscribed) {
        final subDoc = await FirestoreService.instance
            .subscriptionsRef(tenantId: scope, appId: 'data')
            .limit(1)
            .get();
        final alreadyHasSubscription = subDoc.docs.isNotEmpty;

        if (role == 'admin' || role == 'Owner') {
          if (alreadyHasSubscription) {
            return {
              'success': true,
              'userData': userData,
              'subscriptionExpired': true,
            };
          }
          // Admins are sent to SubscriptionPlansScreen
          return {
            'success': true,
            'userData': userData,
            'needsSubscription': true,
          };
        } else {
          if (alreadyHasSubscription) {
            return {
              'success': false,
              'message':
                  'Your organization\'s subscription has expired. Please contact your admin.',
            };
          }
          // Engineers and Customers are blocked from logging in
          return {
            'success': false,
            'message':
                'Your administrator hasn\'t subscribed to a plan. Please contact your admin for access.',
          };
        }
      }

      final prefs = await SharedPreferences.getInstance();
      await Future.wait([
        prefs.setBool(kIsLoggedIn, true),
        prefs.setBool(_kIsRegistered, true), // Ensure this is set
        prefs.setString(kUserRole, role),
        prefs.setString(_kUserRole, role),
        prefs.setString(kTenantId, scope),
        prefs.setString(kDatabaseName, scope),
      ]);

      if (role == 'admin' || role == 'Owner') {
        await saveAdminSession(
          email: cleanEmail,
          tenantId: scope,
          appName: userData['name'] as String?,
        );
        NotificationService.instance.registerToken(
          role: 'admin',
          userId: uid,
          email: cleanEmail,
          tenantId: scope,
          displayName: userData['name'] as String?,
        );
      } else if (role == 'engineer') {
        final engUsername =
            (userData['Username'] ?? userData['name'] ?? cleanEmail)
                .toString();
        await saveEngineerSession(
          username: engUsername,
          tenantId: scope,
          email: cleanEmail,
        );
        NotificationService.instance.registerToken(
          role: 'engineer',
          userId: uid,
          username: engUsername,
          email: cleanEmail,
          tenantId: scope,
          displayName: userData['name'] as String?,
        );
      } else if (role == 'customer') {
        await saveCustomerSession(email: cleanEmail, tenantId: scope);
        final custId =
            (userData['Id'] ?? userData['customerId'] ?? userData['id'] ?? uid)
                .toString();
        final phone =
            (userData['Phone Number'] ?? userData['phonenumber'])?.toString();
        NotificationService.instance.registerToken(
          role: 'customer',
          userId: uid,
          email: cleanEmail,
          tenantId: scope,
          customerId: custId,
          phoneNumber: phone,
          displayName: userData['name'] as String?,
        );
      }

      _isRegistered = true;
      notifyListeners();

      return {'success': true, 'userData': userData};
    } on FirebaseAuthException catch (e) {
      debugPrint('Login Error (FirebaseAuth): ${e.code} - ${e.message}');

      String diagnosticMessage = e.message ?? 'Login failed';

      // FALLBACK CHECK: If auth fails, check if user exists only in legacy 'admin' collection
      if (e.code == 'user-not-found' ||
          e.code == 'invalid-credential' ||
          e.code == 'wrong-password') {
        try {
          final legacyCheck = await FirestoreService.instance
              .collectionGroup('admin')
              .where('email', isEqualTo: email)
              .get();

          if (legacyCheck.docs.isNotEmpty) {
            diagnosticMessage =
                'This account exists in our legacy system but hasn\'t been migrated to the new secure login. Please use the "Forgot Password" flow or contact support to migrate.';
            debugPrint(
              'Diagnostic: User found in legacy admin collection but Auth failed.',
            );
          }
        } catch (err) {
          debugPrint('Legacy fallback check failed: $err');
        }
      }

      return {'success': false, 'message': diagnosticMessage};
    } catch (e) {
      debugPrint('Login Error (System): $e');
      return {'success': false, 'message': e.toString()};
    }
  }

  Future<void> logout() async {
    stopEngineerStatusMonitor();
    stopCustomerStatusMonitor();
    try {
      await NotificationService.instance
          .unregisterToken()
          .timeout(const Duration(milliseconds: 1200));
    } catch (e) {
      debugPrint(
        'AuthStateService: Error unregistering notification token: $e',
      );
    }

    await Future.wait([
      auth
          .signOut()
          .timeout(const Duration(seconds: 2))
          .catchError((e) {
            debugPrint('AuthStateService: Error signing out Firebase Auth: $e');
          }),
      clearLocalSession(),
    ]);
  }

  /// Clears all persisted and in-memory session state locally without waiting
  /// for remote network requests.
  Future<void> clearLocalSession() async {
    final prefs = await SharedPreferences.getInstance();

    final keysToRemove = <String>[
      kIsLoggedIn,
      kUserRole,
      _kUserRole,
      'last_role',
      kAdminIsLoggedIn,
      kAdminEmail,
      kAdminOrgCollection,
      kEngineerName,
      kEngineerEmail,
      'engineerName',
      'engineerEmail',
      'engineerUserId',
      kCustomerEmail,
      'customerId',
      'customerName',
      'customerPhone',
      'phoneNumber',
      'userId',
      'fcm_registered_role',
      'fcm_registered_user_id',
      'fcm_registered_tenant',
      _kIsRegistered,
      kTenantId,
      kDatabaseName,
      kAppName,
      'primaryColor',
      'secondaryColor',
      'backgroundColor',
      'isDarkMode',
      'fontFamily',
      'logoUrl',
      _kBrandingCompleted,
    ];

    for (final key in prefs.getKeys()) {
      if (key.startsWith('${_kBrandingCompleted}_')) {
        keysToRemove.add(key);
      }
    }

    await Future.wait(keysToRemove.map(prefs.remove));

    // Clear pending recovery payment state
    await PaymentRecoveryService.instance.clearPendingPayment();

    // Stop subscription listener on logout
    SubscriptionExpiryService.instance.stopListening();

    // Clear any pending notification deep-link state
    NotificationService.instance.clearPendingNotification(
      resetNavigationReady: true,
    );

    // Reset ThemeService in-memory state
    ThemeService.instance.resetToDefault();

    _isRegistered = false;
    _pendingRegistrationData = null;
    notifyListeners();
  }

  /// Determines the initial screen based on persisted login state
  Future<Widget> getInitialScreen() async {
    try {
      debugPrint('AuthStateService: Determining initial screen...');
      final prefs = await SharedPreferences.getInstance();

      // 1. Check for pending payment recovery (local SharedPreferences cache ONLY for active flow within 20 min)
      final pendingPayment = await PaymentRecoveryService.instance
          .getPendingPayment();

      if (pendingPayment != null) {
        // If payment has already been confirmed and subscription is activated,
        // navigate directly to the appropriate screen without showing the verification screen again.
        final txnId = pendingPayment['txnId']?.toString() ?? '';
        final tenantId =
            pendingPayment['tenantId'] as String? ??
            prefs.getString(kTenantId) ??
            prefs.getString(kAdminOrgCollection) ??
            prefs.getString(kDatabaseName);

        bool alreadyHandled = false;

        if (tenantId != null && tenantId.isNotEmpty) {
          try {
            // Check if tenant already has an active subscription in Firestore
            final isSubscribed = await FirestoreService.instance.isTenantActive(
              tenantId: tenantId,
            );

            if (isSubscribed) {
              debugPrint(
                'Subscription is active. Clearing pending recovery without showing verification screen.',
              );
              await PaymentRecoveryService.instance.clearPendingPayment();
              alreadyHandled = true;
            } else if (txnId.isNotEmpty) {
              final paymentDoc = await FirebaseFirestore.instance
                  .collection('payments')
                  .doc(txnId)
                  .get();
              if (paymentDoc.exists) {
                final status = (paymentDoc.data()?['status'] as String? ?? '')
                    .toUpperCase();
                if (status == 'FAILED' || status == 'CANCELLED') {
                  debugPrint(
                    'Payment was already marked FAILED/CANCELLED. Clearing pending recovery.',
                  );
                  await PaymentRecoveryService.instance.clearPendingPayment();
                  alreadyHandled = true;
                }
              }
            }
          } catch (e) {
            debugPrint(
              'Error checking if pending payment already confirmed: $e',
            );
          }
        }

        if (!alreadyHandled) {
          debugPrint(
            'AuthStateService: Found genuine pending payment requiring verification, redirecting to PaymentRecoveryScreen',
          );
          return PaymentRecoveryScreen(pendingPayment: pendingPayment);
        }
      }

      // ── 1. SharedPreferences-based Session Check (Instant & Offline-friendly) ──
      final bool isExplicitlyLoggedIn = prefs.getBool(kIsLoggedIn) ?? false;
      final bool isAdminLoggedIn = prefs.getBool(kAdminIsLoggedIn) ?? false;
      final String? engineerName = prefs.getString(kEngineerName);
      final String? customerEmail = prefs.getString(kCustomerEmail);
      String? role = prefs.getString(kUserRole) ?? prefs.getString(_kUserRole);

      // Infer role if not explicitly set
      if (role == null || role.isEmpty) {
        if (isAdminLoggedIn) {
          role = 'admin';
        } else if (engineerName != null && engineerName.isNotEmpty) {
          role = 'engineer';
        } else if (customerEmail != null && customerEmail.isNotEmpty) {
          role = 'customer';
        }
      }

      final bool hasSavedSession =
          isExplicitlyLoggedIn ||
          isAdminLoggedIn ||
          (engineerName != null && engineerName.isNotEmpty) ||
          (customerEmail != null && customerEmail.isNotEmpty);

      if (hasSavedSession && role != null) {
        debugPrint(
          'AuthStateService: Found saved session in SharedPreferences for role: $role',
        );

        // Route directly to Admin Dashboard or Plan Screen based on verified subscription
        if (role == 'admin' || role == 'Owner') {
          final adminTenantId =
              prefs.getString(kAdminOrgCollection) ??
              prefs.getString(kTenantId);
          if (adminTenantId != null && adminTenantId.isNotEmpty) {
            // Register FCM token for Admin on session restore
            final adminUser = FirebaseAuth.instance.currentUser;
            if (adminUser != null) {
              NotificationService.instance.registerToken(
                role: 'admin',
                userId: adminUser.uid,
                email: adminUser.email ?? '',
                tenantId: adminTenantId,
              );
            }

            // Trigger branding sync in background
            FirestoreService.instance.syncBranding(adminTenantId).catchError((
              e,
            ) {
              debugPrint('Background syncBranding error: $e');
            });

            // Verify tenant subscription status directly from backend
            final isSubscribed = await FirestoreService.instance.isTenantActive(
              tenantId: adminTenantId,
            );
            if (!isSubscribed) {
              debugPrint(
                'AuthStateService: Admin subscription is inactive or expired',
              );
              return const SubscriptionPlansScreen(hideTrial: true);
            }
          }
          return const admindashboard();
        }

        // Route directly to Service Engineer Dashboard only if latest status is Active
        if (role == 'engineer') {
          final resolvedName =
              engineerName ?? prefs.getString(kEngineerName) ?? '';
          final email = prefs.getString(kEngineerEmail) ?? '';
          final tenantId = prefs.getString(kTenantId);

          final isEngineerActive =
              tenantId != null &&
              tenantId.isNotEmpty &&
              await isEngineerAccountVerifiedActive(
                tenantId: tenantId,
                email: email,
                username: resolvedName,
              );

          if (!isEngineerActive) {
            await clearLocalSession();
            try {
              await auth.signOut();
            } catch (_) {}
            return const UnifiedLoginScreen(showDeactivatedDialog: true);
          }

          // Register FCM token for Engineer on session restore
          NotificationService.instance.registerToken(
            role: 'engineer',
            userId: FirebaseAuth.instance.currentUser?.uid ?? resolvedName,
            username: resolvedName,
            email: email,
            tenantId: tenantId,
          );

          // Background branding sync
          FirestoreService.instance.syncBranding(tenantId).catchError((e) {});

          // Trigger anonymous auth in background so Firestore security rules succeed
          if (FirebaseAuth.instance.currentUser == null) {
            FirebaseAuth.instance
                .signInAnonymously()
                .then<void>((_) {})
                .catchError((e) {
                  debugPrint('Background anonymous auth failed: $e');
                });
          }

          return EngineerPage(userEmail: email, userName: resolvedName);
        }

        // Route directly to Customer Dashboard only when explicitly logged in with valid email and tenantId
        if (role == 'customer') {
          final tenantId = (prefs.getString(kTenantId) ??
                  prefs.getString(kDatabaseName) ??
                  '')
              .trim();
          final custEmail = (customerEmail ?? '').trim();

          if (!isExplicitlyLoggedIn ||
              custEmail.isEmpty ||
              tenantId.isEmpty ||
              tenantId == 'global_user_directory') {
            debugPrint(
              'AuthStateService: Incomplete or logged-out customer session detected, clearing and showing RoleSelectionScreen',
            );
            await clearLocalSession();
            return const RoleSelectionScreen();
          }

          final customerUser = FirebaseAuth.instance.currentUser;
          final custId =
              prefs.getString('customerId') ?? customerUser?.uid ?? '';

          final isCustomerActive = await isCustomerAccountVerifiedActive(
            tenantId: tenantId,
            email: custEmail,
            customerId: custId,
          );
          if (!isCustomerActive) {
            await clearLocalSession();
            try {
              await auth.signOut();
            } catch (_) {}
            return const UnifiedLoginScreen(showDeactivatedDialog: true);
          }

          // Register FCM token for Customer on session restore
          NotificationService.instance.registerToken(
            role: 'customer',
            userId: customerUser?.uid ?? custId,
            email: custEmail,
            tenantId: tenantId,
            customerId: custId,
          );

          // Background branding sync
          FirestoreService.instance.syncBranding(tenantId).catchError((e) {});

          // Trigger anonymous auth in background so Firestore security rules succeed
          if (FirebaseAuth.instance.currentUser == null) {
            FirebaseAuth.instance
                .signInAnonymously()
                .then<void>((_) {})
                .catchError((e) {
                  debugPrint('Background anonymous auth failed: $e');
                });
          }

          return const AMCCustomerMainPage();
        }
      }

      // ── 2. Firebase Session Fallback (If SharedPreferences was cleared but Auth user exists) ──
      final user = auth.currentUser;
      if (user != null && !user.isAnonymous) {
        debugPrint(
          'AuthStateService: Firebase Auth session found for ${user.email}',
        );
        final metadata = await FirestoreService.instance.getUserMetadata(
          user.uid,
        );
        if (metadata != null) {
          final recoveredRole = metadata['role'] as String?;
          final tenantId = metadata['tenantId'] as String?;

          if (recoveredRole == 'admin' || recoveredRole == 'Owner') {
            await saveAdminSession(
              email: user.email ?? '',
              tenantId: tenantId ?? '',
              appName: metadata['appName'] ?? metadata['name'],
            );
            NotificationService.instance.registerToken(
              role: 'admin',
              userId: user.uid,
              email: user.email ?? '',
              tenantId: tenantId ?? '',
              displayName: (metadata['appName'] ?? metadata['name']) as String?,
            );
            if (tenantId != null && tenantId.isNotEmpty) {
              final isSubscribed = await FirestoreService.instance
                  .isTenantActive(tenantId: tenantId);
              if (!isSubscribed) {
                return const SubscriptionPlansScreen(hideTrial: true);
              }
            }
            return const admindashboard();
          } else if (recoveredRole == 'engineer') {
            final name = metadata['name'] ?? metadata['Username'] ?? '';
            await saveEngineerSession(
              username: name,
              tenantId: tenantId ?? '',
              email: user.email,
            );
            NotificationService.instance.registerToken(
              role: 'engineer',
              userId: user.uid,
              username: name,
              email: user.email ?? '',
              tenantId: tenantId ?? '',
              displayName: metadata['name'] as String?,
            );
            return EngineerPage(userEmail: user.email ?? '', userName: name);
          } else if (recoveredRole == 'customer') {
            await saveCustomerSession(
              email: user.email ?? '',
              tenantId: tenantId ?? '',
            );
            final custId =
                (metadata['Id'] ??
                        metadata['customerId'] ??
                        metadata['id'] ??
                        user.uid)
                    .toString();
            NotificationService.instance.registerToken(
              role: 'customer',
              userId: user.uid,
              email: user.email ?? '',
              tenantId: tenantId ?? '',
              customerId: custId,
            );
            return const AMCCustomerMainPage();
          }
        }
      }

      debugPrint(
        'AuthStateService: No active session found, showing RoleSelectionScreen',
      );
      return const RoleSelectionScreen();
    } catch (e) {
      debugPrint('AuthStateService: Error determining initial screen: $e');
      return const RoleSelectionScreen();
    }
  }
}
