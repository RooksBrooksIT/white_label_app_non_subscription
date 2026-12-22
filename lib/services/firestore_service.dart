import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:subscription_rooks_app/services/theme_service.dart';

class FirestoreService {
  FirestoreService._();
  static final FirestoreService instance = FirestoreService._();

  final FirebaseFirestore _db = FirebaseFirestore.instance;

  /// Generates an organization document ID based on organization name and date (YYYYMMDD).
  /// Format: {CleanName}_{YYYYMMDD} (e.g. Duaiagency_20260919)
  /// If [counter] is provided and > 0, formats as {CleanName}_{YYYYMMDD}_{counter} to prevent overwriting.
  static String generateTenantId(
    String name, [
    DateTime? registrationDate,
    int? counter,
  ]) {
    final date = registrationDate ?? DateTime.now();
    final yearStr = date.year.toString();
    final monthStr = date.month.toString().padLeft(2, '0');
    final dayStr = date.day.toString().padLeft(2, '0');
    final dateStr = "$yearStr$monthStr$dayStr";
    // Clean name: alphanumeric only, remove spaces/special chars (preserve case)
    String cleanName = name.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '');
    if (cleanName.isEmpty) cleanName = 'Org';
    if (counter != null && counter > 0) {
      return "${cleanName}_${dateStr}_$counter";
    }
    return "${cleanName}_$dateStr";
  }

  /// Checks whether a tenant / organization document ID already exists in Firestore.
  Future<bool> tenantIdExists(String tenantId) async {
    try {
      // 1. Check if root collection has any docs
      final rootSnap = await _db.collection(tenantId).limit(1).get();
      if (rootSnap.docs.isNotEmpty) return true;

      // 2 & 3. Check global user directory and admin collectionGroup in parallel
      final results = await Future.wait([
        _db
            .collection('global_user_directory')
            .where('tenantId', isEqualTo: tenantId)
            .limit(1)
            .get(),
        _db
            .collectionGroup('admin')
            .where('tenantId', isEqualTo: tenantId)
            .limit(1)
            .get(),
      ]);
      if (results[0].docs.isNotEmpty || results[1].docs.isNotEmpty) {
        return true;
      }

      return false;
    } catch (e) {
      debugPrint('FirestoreService.tenantIdExists error: $e');
      return false;
    }
  }

  /// Generates a unique organization / tenant document ID asynchronously.
  /// Primary format: {CleanName}_{YYYYMMDD} (e.g. Duaiagency_20260919).
  /// If an existing document with the same ID is found in Firestore, appends
  /// an incremental suffix ({CleanName}_{YYYYMMDD}_1, {CleanName}_{YYYYMMDD}_2, etc.)
  /// to prevent data overwriting.
  Future<String> generateUniqueTenantId(
    String name, [
    DateTime? registrationDate,
  ]) async {
    final baseId = generateTenantId(name, registrationDate);
    final exists = await tenantIdExists(baseId);
    if (!exists) {
      return baseId;
    }

    // Handle duplicates by appending incremental index to prevent data overwriting
    int counter = 1;
    while (counter <= 100) {
      final candidateId = generateTenantId(name, registrationDate, counter);
      final candidateExists = await tenantIdExists(candidateId);
      if (!candidateExists) {
        return candidateId;
      }
      counter++;
    }

    return "${baseId}_${DateTime.now().millisecondsSinceEpoch}";
  }

  /// Static convenience helper for generating a unique organization / tenant document ID.
  static Future<String> getUniqueTenantId(
    String name, [
    DateTime? registrationDate,
  ]) => instance.generateUniqueTenantId(name, registrationDate);

  /// Returns a collection reference rooted under:
  /// {tenantId} (coll) -> {appId} (doc) -> {collectionName} (coll)
  /// Standardized tenant collection path: {tenantId} (coll) -> data (doc) -> {subCollection} (coll)
  CollectionReference<Map<String, dynamic>> collection(
    String collectionName, {
    String? tenantId,
    String? appId,
  }) {
    String effectiveTenant = (tenantId != null && tenantId.isNotEmpty)
        ? tenantId
        : ThemeService.instance.databaseName;
    if (effectiveTenant.isEmpty) {
      effectiveTenant = 'global_user_directory';
    }
    final effectiveApp = appId ?? 'data';
    return _db
        .collection(effectiveTenant)
        .doc(effectiveApp)
        .collection(collectionName);
  }

  /// Exposes collectionGroup query that is scoped to the current tenant
  Query<Map<String, dynamic>> collectionGroup(String collectionPath) {
    final effectiveTenant = ThemeService.instance.databaseName;
    final effectiveApp = 'data';
    // Create document references for path filtering using __name__ field which stores full path as DocumentReference
    final startRef = _db.doc('$effectiveTenant/$effectiveApp');
    final endRef = _db.doc('$effectiveTenant/$effectiveApp\uf8ff');

    return _db
        .collectionGroup(collectionPath)
        .where(
          FieldPath.fromString('__name__'),
          isGreaterThanOrEqualTo: startRef,
        )
        .where(FieldPath.fromString('__name__'), isLessThanOrEqualTo: endRef);
  }

  /// Tenant-specific reference for subscriptions
  CollectionReference<Map<String, dynamic>> subscriptionsRef({
    required String tenantId,
    String? appId,
  }) {
    // Force use of tenantId as the document bucket for subscriptions to avoid duplicates.
    // This ensures path is always: {tenantId} (coll) -> {tenantId} (doc) -> subscription (coll)
    // instead of defaulting to 'data' or being split between 'data' and the appName.
    return collection('subscription', tenantId: tenantId, appId: tenantId);
  }

  /// Tenant-specific reference for referral codes
  CollectionReference<Map<String, dynamic>> referralCodesRef({
    required String tenantId,
    String? appId,
  }) => collection('referral_codes', tenantId: tenantId, appId: appId);

  /// Tenant-specific reference for branding
  DocumentReference<Map<String, dynamic>> brandingDoc({
    required String tenantId,
    String? appId,
  }) => collection('branding', tenantId: tenantId, appId: appId).doc('config');

  /// Stream of all tickets combined from both Admin_ticket_entry and Raised_tickets
  Stream<List<DocumentSnapshot>> getAllTicketsCombinedStream({
    String? tenantId,
    String? appId,
  }) {
    final adminStream = collection(
      'Admin_ticket_entry',
      tenantId: tenantId,
      appId: appId,
    ).snapshots();

    final raisedStream = collection(
      'Raised_tickets',
      tenantId: tenantId,
      appId: appId,
    ).snapshots();

    return Stream<List<DocumentSnapshot>>.multi((controller) {
      List<DocumentSnapshot> adminDocs = [];
      List<DocumentSnapshot> raisedDocs = [];

      bool isDocCancelled(Map<String, dynamic> data) {
        final s = (data['status'] ?? '').toString().toLowerCase().trim();
        final a = (data['adminStatus'] ?? '').toString().toLowerCase().trim();
        final e = (data['engineerStatus'] ?? data['statusDescription'] ?? '')
            .toString()
            .toLowerCase()
            .trim();
        final c = (data['customerStatus'] ?? '')
            .toString()
            .toLowerCase()
            .trim();
        final d = (data['Customer_decision'] ?? '')
            .toString()
            .toLowerCase()
            .trim();
        final rc = (data['Reason_cancel'] ?? '')
            .toString()
            .toLowerCase()
            .trim();
        final cr = (data['cancellationReason'] ?? '')
            .toString()
            .toLowerCase()
            .trim();
        return s == 'cancelled' ||
            s == 'canceled' ||
            s.contains('cancel') ||
            a == 'cancelled' ||
            a == 'canceled' ||
            a.contains('cancel') ||
            e == 'cancelled' ||
            e == 'canceled' ||
            e.contains('cancel') ||
            c == 'cancelled' ||
            c == 'canceled' ||
            c.contains('cancel') ||
            d.contains('cancel') ||
            rc.isNotEmpty ||
            cr.isNotEmpty ||
            data['cancelledAt'] != null ||
            data['isCancelled'] == true ||
            data['isCanceled'] == true;
      }

      String getTicketKey(DocumentSnapshot doc) {
        final data = doc.data() as Map<String, dynamic>?;
        if (data != null) {
          final bId = data['bookingId']?.toString().trim();
          if (bId != null && bId.isNotEmpty) return bId.toUpperCase();
          final tId = data['ticketId']?.toString().trim();
          if (tId != null && tId.isNotEmpty) return tId.toUpperCase();
        }
        return doc.id.trim().toUpperCase();
      }

      void emitCombined() {
        final Map<String, DocumentSnapshot> combinedMap = {};

        // 1. Add Raised_tickets docs (Customer raised tickets)
        for (var doc in raisedDocs) {
          final key = getTicketKey(doc);
          if (key.isNotEmpty) {
            combinedMap[key] = doc;
          }
        }

        // 2. Add/Merge Admin_ticket_entry docs
        for (var doc in adminDocs) {
          final key = getTicketKey(doc);
          if (key.isNotEmpty) {
            final existing = combinedMap[key];
            if (existing != null) {
              final existingData =
                  existing.data() as Map<String, dynamic>? ?? {};
              final newData = (doc.data() as Map<String, dynamic>?) ?? {};
              final existingIsCancelled = isDocCancelled(existingData);
              final newIsCancelled = isDocCancelled(newData);

              // If existing Raised_tickets is cancelled but Admin_ticket_entry is not yet,
              // prioritize the cancelled state so Admin sees cancellation in real-time.
              if (existingIsCancelled && !newIsCancelled) {
                continue;
              }
            }
            combinedMap[key] = doc;
          }
        }

        // Pre-compute sort keys once per document to avoid O(N log N) doc.data() casts during sort
        final sortKeys = <String, String>{};
        for (final doc in combinedMap.values) {
          final data = doc.data() as Map<String, dynamic>? ?? {};
          sortKeys[doc.reference.path] =
              data['bookingId']?.toString() ??
              data['ticketId']?.toString() ??
              doc.id;
        }
        final result = combinedMap.values.toList();
        result.sort((a, b) {
          final keyA = sortKeys[a.reference.path] ?? a.id;
          final keyB = sortKeys[b.reference.path] ?? b.id;
          return keyB.compareTo(keyA); // Descending (e.g. T002, T001)
        });

        controller.add(result);
      }

      final subAdmin = adminStream.listen((snap) {
        adminDocs = snap.docs;
        emitCombined();
      }, onError: controller.addError);

      final subRaised = raisedStream.listen(
        (snap) {
          raisedDocs = snap.docs;
          emitCombined();
        },
        onError: (_) {
          emitCombined();
        },
      );

      controller.onCancel = () {
        subAdmin.cancel();
        subRaised.cancel();
      };
    });
  }

  // --- Global User Directory ---
  // Maps UID -> AppName/TenantID
  Future<void> saveUserDirectory({
    required String uid,
    required String tenantId,
    required String role,
    String? appName,
    String? email,
    String? name,
    String? phone,
  }) async {
    final Map<String, dynamic> data = {
      'tenantId': tenantId,
      'role': role,
      'updatedAt': FieldValue.serverTimestamp(),
      if (email != null && email.isNotEmpty) 'email': email,
      if (name != null && name.isNotEmpty) 'name': name,
      if (phone != null && phone.isNotEmpty) ...{
        'phone': phone,
        'customerMobile': phone,
      },
    };

    // Write local tenant mapping and global lookup in parallel
    await Future.wait([
      collection(
        'users',
        tenantId: tenantId,
      ).doc(uid).set(data, SetOptions(merge: true)),
      _db.collection('global_user_directory').doc(uid).set({
        ...data,
        'appName': appName ?? 'data',
      }, SetOptions(merge: true)),
    ]);
  }

  Future<String?> getUserTenantAssociation(String uid) async {
    try {
      final doc = await _db.collection('global_user_directory').doc(uid).get();
      if (doc.exists) {
        return doc.data()?['tenantId'] as String?;
      }
    } catch (_) {}
    return null;
  }

  /// Generates a new ticket ID in the sequential format: T001, T002, T003...
  Future<String> generateTicketId({
    String? customerName,
    String? customerType,
  }) async {
    // Reference to counter document
    final counterRef = collection('counters').doc('ticket_counter');

    return runTransaction((transaction) async {
      final snapshot = await transaction.get(counterRef);

      // Get current counter value (or start at 0)
      int currentCount = 0;
      if (snapshot.exists && snapshot.data() != null) {
        final data = snapshot.data()!['lastTicketCount'] as int? ?? 0;
        currentCount = data;
      }

      // Increment counter
      final newCount = currentCount + 1;

      // Update counter
      transaction.set(counterRef, {
        'lastTicketCount': newCount,
      }, SetOptions(merge: true));

      // Generate padded to 3 digits (e.g. T001, T002...)
      final paddedNumber = newCount.toString().padLeft(3, '0');

      return 'T$paddedNumber';
    });
  }

  /// New: Get User Role and Org/App associations
  Future<Map<String, dynamic>?> getUserMetadata(String uid) async {
    try {
      final doc = await _db.collection('global_user_directory').doc(uid).get();
      if (doc.exists) {
        return doc.data();
      }
    } catch (_) {}
    return null;
  }

  Future<T> runTransaction<T>(
    Future<T> Function(Transaction transaction) updateFunction,
  ) {
    return _db.runTransaction(updateFunction);
  }

  /// Updates the online status of an engineer in the EngineerLogin collection.
  Future<void> updateEngineerStatus({
    required String tenantId,
    required String username,
    required bool isOnline,
  }) async {
    try {
      // Find the document ID for the given username
      final querySnapshot = await collection(
        'EngineerLogin',
        tenantId: tenantId,
      ).where('Username', isEqualTo: username).get();

      if (querySnapshot.docs.isNotEmpty) {
        final docId = querySnapshot.docs.first.id;
        await collection('EngineerLogin', tenantId: tenantId).doc(docId).update(
          {
            'isOnline': isOnline,
            'lastStatusUpdate': FieldValue.serverTimestamp(),
          },
        );
      }
    } catch (e) {
      debugPrint('Error updating engineer status: $e');
    }
  }

  // Create/update current subscription for a tenant user
  Future<void> upsertSubscription({
    required String uid,
    required String tenantId,
    required String planName,
    required bool isYearly,
    bool isSixMonths = false,
    int subscriptionYears = 1,
    required int price,
    int? originalPrice,
    String paymentMethod = 'unknown',
    String status = 'active', // Add status parameter
    Map<String, dynamic>? brandingData,
    String? appId,
    String? customerMobile, // stored for future payment lookups
    String? gstNumber, // optional GST number
    Map<String, dynamic>? limits,
    bool? geoLocation,
    bool? attendance,
    bool? barcode,
    bool? reportExport,
    bool? welcomeModalViewed,
  }) async {
    final normalizedPlanName = planName.trim();
    if (normalizedPlanName.isEmpty) {
      throw ArgumentError('planName must not be empty');
    }
    if (price < 0) {
      throw ArgumentError('price must be zero or greater');
    }
    final normalizedPaymentMethod = paymentMethod.trim().isEmpty
        ? 'Unknown'
        : paymentMethod.trim();

    final now = DateTime.now();
    DateTime nextBilling;

    if (normalizedPlanName.toLowerCase().contains('trial')) {
      // Free Trial is exactly 7 days
      nextBilling = now.add(const Duration(days: 7));
    } else if (isYearly) {
      final yearsToAdd = subscriptionYears > 0 ? subscriptionYears : 1;
      nextBilling = DateTime(now.year + yearsToAdd, now.month, now.day);
    } else if (isSixMonths) {
      nextBilling = DateTime(now.year, now.month + 6, now.day);
    } else {
      nextBilling = DateTime(now.year, now.month + 1, now.day);
    }

    final data = <String, dynamic>{
      'planName': normalizedPlanName,
      'isYearly': isYearly,
      'isSixMonths': isSixMonths,
      'subscriptionYears': subscriptionYears > 0 ? subscriptionYears : 1,
      'billingYears': subscriptionYears > 0 ? subscriptionYears : 1,
      'durationYears': subscriptionYears > 0 ? subscriptionYears : 1,
      'annualPrice': isYearly
          ? (price / (subscriptionYears > 0 ? subscriptionYears : 1)).round()
          : null,
      'totalAmount': price,
      'billingType': isYearly
          ? 'Yearly'
          : (isSixMonths ? '6 Months' : 'Monthly'),
      'billingCycle': isYearly
          ? (subscriptionYears > 1 ? '$subscriptionYears Years' : 'Yearly')
          : (isSixMonths ? '6 Months' : 'Monthly'),
      'price': price,
      'paymentMethod': normalizedPaymentMethod,
      'status': status,
      'startedAt': now.toIso8601String(),
      'startDate': now.toIso8601String(),
      'nextBillingAt': nextBilling.toIso8601String(),
      'expiresAt':
          nextBilling, // DateTime is converted to Timestamp by Firestore
      'expiryDate': nextBilling,
      'updatedAt': FieldValue.serverTimestamp(),
      'originalPrice': ?originalPrice,
      'welcomeModalViewed': welcomeModalViewed ?? false,
      if (customerMobile != null && customerMobile.isNotEmpty)
        'customerMobile': customerMobile,
      if (gstNumber != null && gstNumber.isNotEmpty) 'gstNumber': gstNumber,
      'limits': ?limits,
      'geoLocation': ?geoLocation,
      'attendance': ?attendance,
      'barcode': ?barcode,
      'reportExport': ?reportExport,
    };

    if (brandingData != null) {
      data['branding'] = brandingData;
    }

    await subscriptionsRef(
      tenantId: tenantId,
      appId: appId,
    ).doc(uid).set(data, SetOptions(merge: true));
  }

  /// Check if a user has an active subscription within a tenant
  /// Also checks if the subscription has expired based on expiresAt/nextBillingAt
  Future<bool> hasActiveSubscription({
    required String uid,
    required String tenantId,
    String? appId,
  }) async {
    try {
      final doc = await subscriptionsRef(
        tenantId: tenantId,
        appId: appId,
      ).doc(uid).get();
      if (doc.exists && doc.data() != null) {
        final data = doc.data()!;
        if (data['status'] != 'active') return false;

        final expiryDate = _getExpiryDate(data);
        if (expiryDate == null || DateTime.now().toUtc().isAfter(expiryDate)) {
          // Subscription has expired — mark as expired and deactivate user in parallel
          await Future.wait([
            subscriptionsRef(
              tenantId: tenantId,
              appId: appId,
            ).doc(uid).update({'status': 'expired'}),
            setUserActiveStatus(
              uid: uid,
              tenantId: tenantId,
              active: false,
            ),
          ]);
          return false;
        }
        return true;
      }
    } catch (_) {}
    return false;
  }

  /// Check if an organization (tenant) has any active subscription.
  /// Useful for gating access for non-admin users (Engineers, Customers).
  Future<bool> isTenantActive({required String tenantId, String? appId}) async {
    try {
      // Check in the standardized bucket (now forced to tenantId bucket in subscriptionsRef)
      var querySnapshot = await subscriptionsRef(
        tenantId: tenantId,
        appId: appId,
      ).where('status', isEqualTo: 'active').limit(1).get();

      if (querySnapshot.docs.isNotEmpty) {
        final doc = querySnapshot.docs.first;
        final data = doc.data();
        final expiryDate = _getExpiryDate(data);
        if (expiryDate == null || DateTime.now().toUtc().isAfter(expiryDate)) {
          // Found an active doc but it's expired -> Update status to expired
          await Future.wait([
            doc.reference.update({'status': 'expired'}),
            setUserActiveStatus(
              uid: doc.id,
              tenantId: tenantId,
              active: false,
            ),
          ]);
          return false;
        }
        return true;
      }

      // If no doc had status == 'active', check if any doc has a valid future expiry date
      final allDocs = await subscriptionsRef(
        tenantId: tenantId,
        appId: appId,
      ).limit(5).get();

      for (final doc in allDocs.docs) {
        final data = doc.data();
        final expiryDate = _getExpiryDate(data);
        if (expiryDate != null && DateTime.now().toUtc().isBefore(expiryDate)) {
          // Auto-heal status to active
          await Future.wait([
            doc.reference.update({'status': 'active'}),
            setUserActiveStatus(
              uid: doc.id,
              tenantId: tenantId,
              active: true,
            ),
          ]);
          return true;
        }
      }

      return false;
    } catch (e) {
      debugPrint('Error checking tenant active status: $e');
      return false;
    }
  }

  /// Fetches the subscription data for a tenant to check for features like geoLocation
  Future<Map<String, dynamic>?> getTenantSubscriptionData({
    required String tenantId,
    String? appId,
  }) async {
    try {
      // Check in the standardized bucket
      var querySnapshot = await subscriptionsRef(
        tenantId: tenantId,
        appId: appId,
      ).where('status', isEqualTo: 'active').limit(1).get();

      if (querySnapshot.docs.isNotEmpty) {
        return querySnapshot.docs.first.data();
      }
    } catch (e) {
      debugPrint('Error fetching tenant subscription data: $e');
    }
    return null;
  }

  /// Expiry date helper for timezone consistency
  DateTime? _getExpiryDate(Map<String, dynamic> data) {
    final expiresAt = data['expiresAt'];
    if (expiresAt != null) {
      if (expiresAt is Timestamp) {
        return expiresAt.toDate().toUtc();
      } else if (expiresAt is String) {
        return DateTime.tryParse(expiresAt)?.toUtc();
      }
    }
    final nextBillingStr = data['nextBillingAt'] as String?;
    if (nextBillingStr != null) {
      return DateTime.tryParse(nextBillingStr)?.toUtc();
    }
    return null;
  }

  /// Set the active status flag on a user document
  Future<void> setUserActiveStatus({
    required String uid,
    required String tenantId,
    required bool active,
  }) async {
    await collection('users', tenantId: tenantId).doc(uid).set({
      'active': active,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  // Stream subscription for a specific user within a tenant
  Stream<Map<String, dynamic>?> streamSubscription(
    String uid,
    String tenantId, {
    String? appId,
  }) {
    return subscriptionsRef(
      tenantId: tenantId,
      appId: appId,
    ).doc(uid).snapshots().map((snapshot) {
      if (snapshot.exists && snapshot.data() != null) {
        return snapshot.data() as Map<String, dynamic>;
      }
      return null;
    });
  }

  // Stream any subscription for a tenant (useful when doc ID is unknown)
  Stream<Map<String, dynamic>?> streamTenantSubscription(
    String tenantId, {
    String? appId,
  }) {
    return subscriptionsRef(tenantId: tenantId, appId: appId).snapshots().map((
      snapshot,
    ) {
      if (snapshot.docs.isNotEmpty) {
        // 1. Try to find one that is marked 'active'
        for (final doc in snapshot.docs) {
          final data = Map<String, dynamic>.from(doc.data());
          data['docId'] = doc.id;
          if (data['status'] == 'active') {
            return data;
          }
        }
        // 2. If none explicitly marked active, return the first doc so expiry logic can evaluate
        final firstData = Map<String, dynamic>.from(snapshot.docs.first.data());
        firstData['docId'] = snapshot.docs.first.id;
        return firstData;
      }
      return null;
    });
  }

  /// Marks the subscription welcome modal as viewed in Firestore.
  Future<void> markSubscriptionWelcomeModalViewed({
    required String tenantId,
    String? docId,
    String? uid,
    String? appId,
  }) async {
    try {
      final targetDocId =
          docId ?? uid ?? FirebaseAuth.instance.currentUser?.uid;
      if (targetDocId != null && targetDocId.isNotEmpty) {
        await subscriptionsRef(
          tenantId: tenantId,
          appId: appId,
        ).doc(targetDocId).set({
          'welcomeModalViewed': true,
          'welcomeModalViewedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }
    } catch (e) {
      debugPrint('Error marking subscription welcome modal viewed: $e');
    }
  }

  Future<String?> getActiveSubscriptionAppId({
    required String tenantId,
    String? appId,
  }) async {
    var querySnapshot = await subscriptionsRef(
      tenantId: tenantId,
      appId: appId,
    ).limit(1).get();
    if (querySnapshot.docs.isNotEmpty) return tenantId;

    return tenantId;
  }

  // Update only branding data for a tenant
  Future<void> updateBranding({
    required String tenantId,
    required Map<String, dynamic> brandingData,
    String? appId,
  }) async {
    await brandingDoc(tenantId: tenantId, appId: appId).set({
      ...brandingData,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  // Create an app-specific collection to store branding configuration
  Future<void> saveAppBranding({
    required String tenantId,
    required Map<String, dynamic> brandingData,
    String? appId,
  }) async {
    await brandingDoc(
      tenantId: tenantId,
      appId: appId,
    ).set({...brandingData, 'updatedAt': FieldValue.serverTimestamp()});
  }

  /// Clears only the branding `logoUrl` field for [tenantId] while preserving
  /// all other branding settings (appName, colors, fontFamily, etc.).
  Future<void> clearAppLogo({
    required String tenantId,
    String? appId,
  }) async {
    await brandingDoc(tenantId: tenantId, appId: appId).set({
      'logoUrl': null,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  // Fetch and apply branding configuration for a tenant
  Future<void> syncBranding(String tenantId, {String? appId}) async {
    try {
      var doc = await brandingDoc(tenantId: tenantId, appId: appId).get();
      if (!doc.exists && appId != null && appId != 'data') {
        doc = await brandingDoc(tenantId: tenantId, appId: 'data').get();
      }
      if (doc.exists && doc.data() != null) {
        ThemeService.instance.loadFromMap({
          ...doc.data()!,
          'databaseName': tenantId, // Ensure databaseName is restored
        });
      }
    } catch (e) {
      // debugPrint('Error syncing branding: $e');
    }
  }

  // --- Referral Code Logic ---

  // Check if a referral code matches any active subscription/app
  // Returns the appName associated with the code if valid, null otherwise.
  Future<String?> validateReferralCode(
    String code,
    String tenantId, {
    String? appId,
  }) async {
    try {
      final doc = await referralCodesRef(
        tenantId: tenantId,
        appId: appId,
      ).doc(code).get();
      if (doc.exists) {
        return doc.data()?['tenantId'] as String?;
      }
    } catch (e) {
      // debugPrint('Error checking referral code: $e');
    }
    return null;
  }

  // Save a new referral code linked to a tenant
  Future<void> saveReferralCode({
    required String code,
    required String tenantId,
    required String adminUid,
    String? appId,
  }) async {
    await referralCodesRef(tenantId: tenantId, appId: appId).doc(code).set({
      'code': code,
      'tenantId': tenantId,
      'adminUid': adminUid,
      'appId': appId,
      'createdAt': FieldValue.serverTimestamp(),
      'isActive': true,
    });
  }

  /// Global lookup for referral codes across all tenants (used during registration)
  /// Returns a map containing 'tenantId' and 'appId' if found.
  Future<Map<String, String?>?> validateGlobalReferralCode(String code) async {
    try {
      final snapshot = await _db
          .collectionGroup('referral_codes')
          .where('code', isEqualTo: code)
          .where('isActive', isEqualTo: true)
          .get();

      if (snapshot.docs.isNotEmpty) {
        final doc = snapshot.docs.first;
        return {
          'tenantId': doc.get('tenantId') as String?,
          'appId': doc.data().containsKey('appId')
              ? doc.get('appId') as String?
              : 'data',
        };
      }
    } catch (e) {
      // debugPrint('Error validating global referral code: $e');
    }
    return null;
  }

  /// Get the referral code for a specific admin
  Future<String?> getReferralCodeForAdmin(String adminUid) async {
    try {
      final snapshot = await _db
          .collectionGroup('referral_codes')
          .where('adminUid', isEqualTo: adminUid)
          .where('isActive', isEqualTo: true)
          .limit(1)
          .get();

      if (snapshot.docs.isNotEmpty) {
        return snapshot.docs.first.get('code') as String?;
      }
    } catch (e) {
      // debugPrint('Error fetching admin referral code: $e');
    }
    return null;
  }

  /// Save Terms & Conditions acceptance for a user
  Future<void> saveTermsAndConditionsAcceptance({
    required String uid,
    required String tenantId,
    required DateTime timestamp,
    String? appId,
  }) async {
    try {
      await collection(
        'users',
        tenantId: tenantId,
        appId: appId,
      ).doc(uid).update({
        'termsAndConditionsAccepted': true,
        'termsAcceptedAt': timestamp.toIso8601String(),
        'termsAcceptedTimestamp': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      debugPrint('Error saving T&C acceptance: $e');
      rethrow;
    }
  }

  /// Check if a user has accepted Terms & Conditions
  Future<bool> hasAcceptedTermsAndConditions({
    required String uid,
    required String tenantId,
    String? appId,
  }) async {
    try {
      final doc = await collection(
        'users',
        tenantId: tenantId,
        appId: appId,
      ).doc(uid).get();

      if (doc.exists && doc.data() != null) {
        return doc.data()?['termsAndConditionsAccepted'] == true;
      }
    } catch (e) {
      debugPrint('Error checking T&C acceptance: $e');
    }
    return false;
  }

  /// Get Terms & Conditions acceptance details for a user
  Future<Map<String, dynamic>?> getTermsAndConditionsDetails({
    required String uid,
    required String tenantId,
    String? appId,
  }) async {
    try {
      final doc = await collection(
        'users',
        tenantId: tenantId,
        appId: appId,
      ).doc(uid).get();

      if (doc.exists && doc.data() != null) {
        final data = doc.data()!;
        return {
          'accepted': data['termsAndConditionsAccepted'] ?? false,
          'acceptedAt': data['termsAcceptedAt'],
          'acceptedTimestamp': data['termsAcceptedTimestamp'],
        };
      }
    } catch (e) {
      debugPrint('Error fetching T&C details: $e');
    }
    return null;
  }

  /// Logs a payment transaction to the centralized 'payment_logs' collection
  /// and the user's tenant-specific 'payment_logs' subcollection.
  ///
  /// Every call creates a **new** Firestore document with a unique composite ID
  /// `{txnId}_{timestampMs}` — existing records are never overwritten.
  ///
  /// Returns the full Firestore document ID of the created log record,
  /// which callers must pass to [updateInvoiceStatus] and invoice services.
  Future<String> logPaymentTransaction({
    required String txnId,
    required String uidOrMobile,
    required String planName,
    required int amount,
    required String status,
    bool isYearly = false,
    bool isSixMonths = false,
    int subscriptionYears = 1,
    String? failureReason,
    bool registrationCompleted = false,
    bool firestoreSynced = false,
    String? tenantId,
    String? customerName,
    String? customerEmail,
    String? customerMobile,
    Map<String, dynamic>? gatewayResponse,
    // Queue metadata
    String queueStatus = 'Immediate', // 'Immediate' | 'Queued'
    String? previousPlan,
    String? newPlan,
    String? userId,
  }) async {
    // Unique doc ID = txnId + current timestamp in ms to ensure no overwrites.
    final timestampMs = DateTime.now().millisecondsSinceEpoch;
    final logDocId = '${txnId}_$timestampMs';

    try {
      // 1. Create a NEW document in the centralized global collection.
      final docRef = _db.collection('payment_logs').doc(logDocId);

      final data = <String, dynamic>{
        'logDocId': logDocId,
        'transactionId': txnId,
        'userId': userId ?? uidOrMobile,
        'userIdOrMobile': uidOrMobile,
        'planName': planName,
        'newPlan': newPlan ?? planName,
        'previousPlan': ?previousPlan,
        'amount': amount,
        'status': status,
        'isYearly': isYearly,
        'isSixMonths': isSixMonths,
        'subscriptionYears': subscriptionYears,
        'billingYears': subscriptionYears,
        'durationYears': subscriptionYears,
        'annualPrice': isYearly
            ? (amount / (subscriptionYears > 0 ? subscriptionYears : 1)).round()
            : null,
        'totalAmount': amount,
        'billingType': isYearly
            ? 'Yearly'
            : (isSixMonths ? '6 Months' : 'Monthly'),
        'queueStatus': queueStatus,
        'failureReason': ?failureReason,
        'timestamp': FieldValue.serverTimestamp(),
        'registrationCompleted': registrationCompleted,
        'firestoreSynced': firestoreSynced,
        // Invoice fields — always initialized on creation
        'invoiceSent': false,
        'invoiceStatus': 'Pending',
        'invoiceDetails': {
          'planName': planName,
          'amount': amount,
          'billingCycle': isYearly
              ? (subscriptionYears > 1 ? '$subscriptionYears Years' : 'Yearly')
              : (isSixMonths ? '6 Months' : 'Monthly'),
          'customerName': ?customerName,
          'customerEmail': ?customerEmail,
        },
      };

      final effectiveTenant = tenantId ?? ThemeService.instance.databaseName;
      final writes = <Future<void>>[docRef.set(data)];

      // 2. Mirror to tenant-specific payment_logs subcollection.
      if (effectiveTenant.isNotEmpty) {
        final userLogData = <String, dynamic>{
          'logDocId': logDocId,
          'transactionId': txnId,
          'orderId': txnId,
          'userId': userId ?? uidOrMobile,
          'userIdOrMobile': uidOrMobile,
          'amount': amount,
          'currency': 'INR',
          'paymentStatus': status,
          'paymentMethod':
              gatewayResponse?['paymentMode'] ??
              gatewayResponse?['paymentMethod'] ??
              'Unknown',
          'customerName': customerName ?? 'Customer',
          'customerEmail': customerEmail ?? '',
          'customerMobile': customerMobile ?? '',
          'planName': planName,
          'queueStatus': queueStatus,
          'previousPlan': ?previousPlan,
          'newPlan': newPlan ?? planName,
          'gatewayResponse': gatewayResponse ?? {},
          'createdAt': FieldValue.serverTimestamp(),
        };

        writes.add(
          _db
              .collection(effectiveTenant)
              .doc('data')
              .collection('payment_logs')
              .doc(logDocId)
              .set(userLogData),
        );
      }

      await Future.wait(writes);
    } catch (e) {
      debugPrint('Error logging payment transaction ($logDocId): $e');
    }

    return logDocId;
  }

  /// Updates invoice delivery status in payment_logs.
  ///
  /// [logDocId] is the full Firestore document ID returned by [logPaymentTransaction]
  /// (format: `{txnId}_{timestampMs}`). Do NOT pass a bare txnId.
  Future<void> updateInvoiceStatus(
    String logDocId, {
    String? invoiceNumber,
    String? status,
    bool? invoiceSent,
    DateTime? invoiceSentAt,
  }) async {
    try {
      final docRef = _db.collection('payment_logs').doc(logDocId);
      final updates = <String, dynamic>{};

      if (invoiceNumber != null) updates['invoiceNumber'] = invoiceNumber;
      if (status != null) updates['invoiceStatus'] = status;
      if (invoiceSent != null) updates['invoiceSent'] = invoiceSent;
      if (invoiceSentAt != null) {
        updates['invoiceSentAt'] = invoiceSentAt.toIso8601String();
      }

      if (updates.isNotEmpty) {
        await docRef.update(updates);
      }
    } catch (e) {
      debugPrint('Error updating invoice status for doc $logDocId: $e');
    }
  }

  /// Reference to the queued_subscriptions collection for a tenant.
  /// Path: {tenantId} → {tenantId} → queued_subscriptions
  CollectionReference<Map<String, dynamic>> queuedSubscriptionsRef({
    required String tenantId,
  }) {
    return _db
        .collection(tenantId)
        .doc(tenantId)
        .collection('queued_subscriptions');
  }
}
