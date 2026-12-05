import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:subscription_rooks_app/models/reminder_model.dart';
import 'package:subscription_rooks_app/services/firestore_service.dart';
import 'package:subscription_rooks_app/services/theme_service.dart';

class ReminderOperationException implements Exception {
  final String message;
  const ReminderOperationException(this.message);

  @override
  String toString() => message;
}

class ReminderService {
  ReminderService._();
  static final ReminderService instance = ReminderService._();

  final FirebaseFunctions _functions = FirebaseFunctions.instanceFor(
    region: 'us-central1',
  );

  static const String remindersCollection = 'reminders';

  static final RegExp _mobile10DigitRegex = RegExp(r'^\d{10}$');
  static final RegExp _emailRegex = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  /// Validates required new-customer name using ServNex conventions.
  static String? validateNewCustomerName(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Please enter customer name';
    }
    return null;
  }

  /// Validates required 10-digit mobile number matching existing ServNex rules.
  static String? validateNewCustomerMobile(String? value) {
    final trimmed = (value ?? '').trim();
    if (trimmed.isEmpty) {
      return 'Please enter mobile number';
    }
    if (!_mobile10DigitRegex.hasMatch(trimmed)) {
      return 'Mobile number must be exactly 10 digits';
    }
    return null;
  }

  /// Validates optional email address when provided.
  static String? validateNewCustomerOptionalEmail(String? value) {
    final raw = value ?? '';
    if (raw.trim().isEmpty) return null;
    if (raw.contains(' ')) {
      return 'Email cannot contain spaces';
    }
    if (!_emailRegex.hasMatch(raw.trim())) {
      return 'Please enter a valid email address';
    }
    return null;
  }

  /// Generates next sequential AMC ID (`AMC001`, `AMC002`, ...) matching AMCCreatePage.
  static String computeNextAmcCustomerId(Iterable<String?> existingIds) {
    var highestNumber = 0;
    for (final raw in existingIds) {
      final id = (raw ?? '').trim();
      if (id.startsWith('AMC') && id.length > 3) {
        final number = int.tryParse(id.substring(3));
        if (number != null && number > highestNumber) {
          highestNumber = number;
        }
      }
    }
    return 'AMC${(highestNumber + 1).toString().padLeft(3, '0')}';
  }

  /// Parses the highest numeric suffix from existing `C0001`-style customer IDs.
  static int parseHighestNormalCustomerNumber(Iterable<String?> existingIds) {
    final cPattern = RegExp(r'^C(\d+)$');
    var highest = 0;
    for (final raw in existingIds) {
      final id = (raw ?? '').trim();
      final match = cPattern.firstMatch(id);
      if (match != null) {
        final number = int.tryParse(match.group(1)!);
        if (number != null && number > highest) {
          highest = number;
        }
      }
    }
    return highest;
  }

  /// Formats sequential Normal customer ID (`C0001`, `C0002`, ...) matching AdminAssignTickets.
  static String formatNormalCustomerId(int sequenceNumber) {
    final safeSeq = sequenceNumber < 1 ? 1 : sequenceNumber;
    return 'C${safeSeq.toString().padLeft(4, '0')}';
  }

  /// Converts Firebase / Cloud Function errors into clear user-facing messages.
  static String formatErrorMessage(
    Object error, {
    String fallback = 'Unable to process reminder. Please try again.',
  }) {
    if (error is ReminderOperationException) {
      return error.message;
    }
    if (error is FirebaseFunctionsException) {
      final rawMsg = (error.message ?? '').trim();
      switch (error.code) {
        case 'not-found':
          if (rawMsg.isNotEmpty && rawMsg.toUpperCase() != 'NOT_FOUND') {
            return rawMsg;
          }
          return 'Reminder backend endpoint was not found. Please contact support or deploy Firebase Cloud Functions.';
        case 'permission-denied':
          return rawMsg.isNotEmpty
              ? rawMsg
              : 'You do not have permission to manage reminders on your current plan.';
        case 'unauthenticated':
          return 'Your session has expired. Please log in again as an organization admin.';
        case 'invalid-argument':
          return rawMsg.isNotEmpty
              ? rawMsg
              : 'Please verify the reminder details and dates.';
        case 'unavailable':
        case 'deadline-exceeded':
          return 'Service is temporarily unavailable. Please check your connection and try again.';
        default:
          return rawMsg.isNotEmpty && rawMsg.toUpperCase() != error.code.toUpperCase()
              ? rawMsg
              : fallback;
      }
    }
    if (error is FirebaseException) {
      switch (error.code) {
        case 'permission-denied':
          return 'You do not have permission to access organization reminders.';
        case 'unavailable':
          return 'Network unavailable. Please check your internet connection.';
        default:
          return error.message?.trim().isNotEmpty == true
              ? error.message!.trim()
              : fallback;
      }
    }
    final text = error.toString().replaceFirst('Exception: ', '').trim();
    return text.isNotEmpty ? text : fallback;
  }

  /// Generates a unique document ID once per Create Reminder form session
  /// so retries or double-taps cannot create duplicate reminder documents.
  String generateNewReminderId({String? tenantId}) {
    final effectiveTenant = (tenantId != null && tenantId.isNotEmpty)
        ? tenantId
        : ThemeService.instance.databaseName;
    return FirestoreService.instance
        .collection(remindersCollection, tenantId: effectiveTenant)
        .doc()
        .id;
  }

  Future<String> resolveTenantId() async {
    if (ThemeService.instance.databaseName.isNotEmpty) {
      return ThemeService.instance.databaseName;
    }
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('tenantId') ??
        prefs.getString('admin_org_collection') ??
        prefs.getString('databaseName') ??
        '';
  }

  /// Checks whether a plan name is Platinum or Free Trial.
  static bool isPlanEligible(String? planName) {
    if (planName == null || planName.trim().isEmpty) return false;
    final lower = planName.toLowerCase().trim();
    return lower.contains('platinum') || lower.contains('trial');
  }

  /// Evaluates local subscription eligibility from Firestore subscription doc.
  static RemindersAccessResult evaluateSubscriptionMap(
    Map<String, dynamic>? subData,
  ) {
    if (subData == null) {
      return const RemindersAccessResult(
        eligible: false,
        planName: null,
        status: 'inactive',
        reason:
            'No active subscription found. Upgrade to Platinum to access Reminders.',
      );
    }

    final planName = subData['planName']?.toString();
    final status = (subData['status'] ?? '').toString().toLowerCase().trim();

    DateTime? expiryDate;
    final exp = subData['expiresAt'] ?? subData['expiryDate'];
    if (exp is Timestamp) {
      expiryDate = exp.toDate().toUtc();
    } else if (exp is String) {
      expiryDate = DateTime.tryParse(exp)?.toUtc();
    }
    if (expiryDate == null && subData['nextBillingAt'] != null) {
      expiryDate = DateTime.tryParse(
        subData['nextBillingAt'].toString(),
      )?.toUtc();
    }

    final nowUtc = DateTime.now().toUtc();
    const inactiveStatuses = {
      'expired',
      'inactive',
      'cancelled',
      'canceled',
      'revoked',
      'suspended',
      'failed',
    };
    final isRejectedStatus = inactiveStatuses.contains(status);
    final isNotExpired = expiryDate != null
        ? expiryDate.isAfter(nowUtc)
        : status == 'active';
    final isActive =
        !isRejectedStatus &&
        isNotExpired &&
        (status == 'active' ||
            status == 'trial' ||
            status == 'trialing' ||
            (status.isEmpty &&
                expiryDate != null &&
                expiryDate.isAfter(nowUtc)));

    if (!isActive) {
      final isTrialPlan = (planName ?? '').toLowerCase().contains('trial');
      return RemindersAccessResult(
        eligible: false,
        planName: planName,
        status: isRejectedStatus && status != 'expired' ? status : 'expired',
        expiresAt: expiryDate?.toLocal(),
        reason: isTrialPlan
            ? 'Your 7-Day Free Trial has expired or is inactive. Upgrade to an active Platinum subscription to continue using Reminders.'
            : 'Your subscription is expired or inactive. An active Platinum subscription is required to use Reminders.',
      );
    }

    if (!isPlanEligible(planName)) {
      return RemindersAccessResult(
        eligible: false,
        planName: planName,
        status: 'active',
        expiresAt: expiryDate?.toLocal(),
        reason:
            'Reminders are not included in your current ${planName ?? 'Standard'} plan. Upgrade to an active Platinum subscription to unlock Reminders.',
      );
    }

    return RemindersAccessResult(
      eligible: true,
      planName: planName,
      status: 'active',
      expiresAt: expiryDate?.toLocal(),
      organizationEmail: subData['corporateEmail']?.toString(),
    );
  }

  /// Validates Reminders access via backend Cloud Function (`checkRemindersAccess`).
  Future<RemindersAccessResult> verifyAccess({String? tenantId}) async {
    final effectiveTenant = (tenantId != null && tenantId.isNotEmpty)
        ? tenantId
        : await resolveTenantId();

    if (effectiveTenant.isEmpty) {
      return const RemindersAccessResult(
        eligible: false,
        status: 'unauthorized',
        reason: 'Organization tenant could not be resolved.',
      );
    }

    final currentUser = FirebaseAuth.instance.currentUser;
    if (currentUser == null || currentUser.isAnonymous) {
      return const RemindersAccessResult(
        eligible: false,
        status: 'unauthenticated',
        reason: 'Only authorized organization admin users can access Reminders.',
      );
    }

    try {
      final callable = _functions.httpsCallable('checkRemindersAccess');
      final response = await callable.call(<String, dynamic>{
        'tenantId': effectiveTenant,
      });
      final map = Map<String, dynamic>.from(response.data as Map);
      final expiresAtMs = map['expiresAtMs'] as num?;
      return RemindersAccessResult(
        eligible: map['eligible'] == true,
        planName: map['planName']?.toString(),
        status: (map['status'] ?? 'unknown').toString(),
        expiresAt: expiresAtMs != null
            ? DateTime.fromMillisecondsSinceEpoch(
                expiresAtMs.toInt(),
                isUtc: true,
              ).toLocal()
            : null,
        reason: map['reason']?.toString(),
        organizationEmail: map['organizationEmail']?.toString(),
      );
    } on FirebaseFunctionsException catch (e) {
      if (e.code == 'permission-denied' || e.code == 'unauthenticated') {
        return RemindersAccessResult(
          eligible: false,
          status: e.code,
          reason:
              e.message ??
              'Access restricted to authorized Platinum or Free Trial organization admins.',
        );
      }
      debugPrint(
        'ReminderService.verifyAccess fallback: ${e.code} ${e.message}',
      );
    } catch (e) {
      debugPrint('ReminderService.verifyAccess error, falling back: $e');
    }

    final subData = await FirestoreService.instance.getTenantSubscriptionData(
      tenantId: effectiveTenant,
    );
    return evaluateSubscriptionMap(subData);
  }

  /// Fetches existing AMC & Normal customers from `AMC_user`, `customers`, `CustomerLogindetails`.
  Future<List<ReminderCustomerOption>> fetchAllCustomers({
    String? tenantId,
  }) async {
    final effectiveTenant = (tenantId != null && tenantId.isNotEmpty)
        ? tenantId
        : await resolveTenantId();
    if (effectiveTenant.isEmpty) return [];

    final List<ReminderCustomerOption> results = [];
    final Set<String> seenKeys = {};

    void addIfUnique(ReminderCustomerOption option) {
      final key =
          '${option.customerType}:${option.id.toLowerCase()}:${option.phone.toLowerCase()}';
      if (seenKeys.add(key)) {
        results.add(option);
      }
    }

    try {
      final amcSnap = await FirestoreService.instance
          .collection('AMC_user', tenantId: effectiveTenant)
          .get();
      for (final doc in amcSnap.docs) {
        final data = doc.data();
        final id = (data['Id'] ?? doc.id).toString().trim();
        final name = (data['name'] ?? '').toString().trim();
        final phone = (data['Phone Number'] ?? '').toString().trim();
        final email = (data['email'] ?? '').toString().trim();
        if (name.isEmpty && id.isEmpty) continue;
        addIfUnique(
          ReminderCustomerOption(
            id: id,
            name: name.isNotEmpty ? name : id,
            phone: phone,
            email: email,
            address: (data['address'] ?? '').toString().trim(),
            customerType: 'amc',
          ),
        );
      }
    } catch (e) {
      debugPrint('Error fetching AMC_user: $e');
    }

    try {
      final customersSnap = await FirestoreService.instance
          .collection('customers', tenantId: effectiveTenant)
          .get();
      for (final doc in customersSnap.docs) {
        final data = doc.data();
        final id = (data['id'] ?? doc.id).toString().trim();
        final name = (data['customerName'] ?? '').toString().trim();
        final phone = (data['mobileNumber'] ?? '').toString().trim();
        final address = (data['address'] ?? '').toString().trim();
        if (name.isEmpty && id.isEmpty) continue;
        addIfUnique(
          ReminderCustomerOption(
            id: id,
            name: name.isNotEmpty ? name : id,
            phone: phone,
            email: (data['email'] ?? '').toString().trim(),
            address: address,
            customerType: 'normal',
          ),
        );
      }
    } catch (e) {
      debugPrint('Error fetching customers: $e');
    }

    try {
      final loginSnap = await FirestoreService.instance
          .collection('CustomerLogindetails', tenantId: effectiveTenant)
          .get();
      for (final doc in loginSnap.docs) {
        final data = doc.data();
        final id = (data['id'] ?? doc.id).toString().trim();
        final name = (data['name'] ?? '').toString().trim();
        final phone = (data['phonenumber'] ?? '').toString().trim();
        final email = (data['email'] ?? '').toString().trim();
        final address = (data['address'] ?? '').toString().trim();
        if (name.isEmpty && id.isEmpty) continue;
        addIfUnique(
          ReminderCustomerOption(
            id: id,
            name: name.isNotEmpty ? name : id,
            phone: phone,
            email: email,
            address: address,
            customerType: 'normal',
          ),
        );
      }
    } catch (e) {
      debugPrint('Error fetching CustomerLogindetails: $e');
    }

    results.sort(
      (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
    );
    return results;
  }

  /// Checks `AMC_user`, `customers`, and `CustomerLogindetails` in the current
  /// organization for an existing customer matching [mobileNumber].
  Future<ReminderCustomerOption?> findExistingCustomerByMobile({
    required String mobileNumber,
    String? tenantId,
  }) async {
    final cleanPhone = mobileNumber.trim();
    if (!_mobile10DigitRegex.hasMatch(cleanPhone)) {
      return null;
    }

    final effectiveTenant = (tenantId != null && tenantId.isNotEmpty)
        ? tenantId
        : await resolveTenantId();
    if (effectiveTenant.isEmpty) {
      return null;
    }

    final amcSnap = await FirestoreService.instance
        .collection('AMC_user', tenantId: effectiveTenant)
        .where('Phone Number', isEqualTo: cleanPhone)
        .limit(1)
        .get();
    if (amcSnap.docs.isNotEmpty) {
      final doc = amcSnap.docs.first;
      final data = doc.data();
      final id = (data['Id'] ?? doc.id).toString().trim();
      final name = (data['name'] ?? '').toString().trim();
      return ReminderCustomerOption(
        id: id,
        name: name.isNotEmpty ? name : id,
        phone: (data['Phone Number'] ?? cleanPhone).toString().trim(),
        email: (data['email'] ?? '').toString().trim(),
        address: (data['address'] ?? '').toString().trim(),
        customerType: 'amc',
      );
    }

    final customersSnap = await FirestoreService.instance
        .collection('customers', tenantId: effectiveTenant)
        .where('mobileNumber', isEqualTo: cleanPhone)
        .limit(1)
        .get();
    if (customersSnap.docs.isNotEmpty) {
      final doc = customersSnap.docs.first;
      final data = doc.data();
      final id = (data['id'] ?? doc.id).toString().trim();
      final name = (data['customerName'] ?? '').toString().trim();
      return ReminderCustomerOption(
        id: id,
        name: name.isNotEmpty ? name : id,
        phone: (data['mobileNumber'] ?? cleanPhone).toString().trim(),
        email: (data['email'] ?? '').toString().trim(),
        address: (data['address'] ?? '').toString().trim(),
        customerType: 'normal',
      );
    }

    final loginSnap = await FirestoreService.instance
        .collection('CustomerLogindetails', tenantId: effectiveTenant)
        .where('phonenumber', isEqualTo: cleanPhone)
        .limit(1)
        .get();
    if (loginSnap.docs.isNotEmpty) {
      final doc = loginSnap.docs.first;
      final data = doc.data();
      final id = (data['id'] ?? doc.id).toString().trim();
      final name = (data['name'] ?? '').toString().trim();
      return ReminderCustomerOption(
        id: id,
        name: name.isNotEmpty ? name : id,
        phone: (data['phonenumber'] ?? cleanPhone).toString().trim(),
        email: (data['email'] ?? '').toString().trim(),
        address: (data['address'] ?? '').toString().trim(),
        customerType: 'normal',
      );
    }

    return null;
  }

  /// Registers a new AMC or Normal customer in the organization's existing
  /// `AMC_user` or `customers` Firestore collection using ServNex's exact
  /// document schema and ID-generation mechanism.
  Future<ReminderCustomerOption> registerNewCustomer({
    required String customerName,
    required String mobileNumber,
    required String customerType, // 'amc' | 'normal'
    String email = '',
    String address = '',
    String? tenantId,
  }) async {
    final effectiveTenant = (tenantId != null && tenantId.isNotEmpty)
        ? tenantId
        : await resolveTenantId();
    if (effectiveTenant.isEmpty) {
      throw const ReminderOperationException(
        'Organization workspace not found. Please log in again.',
      );
    }

    final currentUser = FirebaseAuth.instance.currentUser;
    if (currentUser == null || currentUser.isAnonymous) {
      throw const ReminderOperationException(
        'Only authorized organization admin users can register customers.',
      );
    }

    final cleanName = customerName.trim();
    final cleanPhone = mobileNumber.trim();
    final cleanType = customerType.trim().toLowerCase();
    final cleanEmail = email.replaceAll(RegExp(r'\s+'), '').trim().toLowerCase();
    final cleanAddress = address.trim();

    final nameErr = validateNewCustomerName(cleanName);
    if (nameErr != null) {
      throw ReminderOperationException(nameErr);
    }
    final phoneErr = validateNewCustomerMobile(cleanPhone);
    if (phoneErr != null) {
      throw ReminderOperationException(phoneErr);
    }
    if (cleanType != 'amc' && cleanType != 'normal') {
      throw const ReminderOperationException(
        'Please choose whether the new customer is AMC or Normal.',
      );
    }
    final emailErr = validateNewCustomerOptionalEmail(email);
    if (emailErr != null) {
      throw ReminderOperationException(emailErr);
    }

    final existingByPhone = await findExistingCustomerByMobile(
      mobileNumber: cleanPhone,
      tenantId: effectiveTenant,
    );
    if (existingByPhone != null) {
      final typeLabel = existingByPhone.isAmc ? 'AMC' : 'Normal';
      throw ReminderOperationException(
        'Mobile number $cleanPhone is already registered for ${existingByPhone.name} ($typeLabel Customer${existingByPhone.id.isNotEmpty ? ', ID: ${existingByPhone.id}' : ''}). Please select them under $typeLabel Customer.',
      );
    }

    if (cleanType == 'amc') {
      final amcCollection = FirestoreService.instance.collection(
        'AMC_user',
        tenantId: effectiveTenant,
      );

      if (cleanEmail.isNotEmpty) {
        final emailSnap = await amcCollection
            .where('email', isEqualTo: cleanEmail)
            .limit(1)
            .get();
        if (emailSnap.docs.isNotEmpty) {
          throw ReminderOperationException(
            'Email $cleanEmail is already registered for an AMC customer.',
          );
        }
      }

      final allAmcDocs = await amcCollection.get();

      final subData = await FirestoreService.instance.getTenantSubscriptionData(
        tenantId: effectiveTenant,
      );
      final limits = subData?['limits'];
      if (limits is Map) {
        final maxCustomers = limits['maxCustomers'];
        if (maxCustomers is int &&
            maxCustomers > 0 &&
            allAmcDocs.docs.length >= maxCustomers) {
          throw ReminderOperationException(
            'Subscription limit reached. You can only create up to $maxCustomers AMC customers.',
          );
        }
      }

      final existingAmcIds = allAmcDocs.docs
          .map((doc) => (doc.data()['Id'] ?? doc.id).toString())
          .toList();
      final newAmcId = computeNextAmcCustomerId(existingAmcIds);

      await amcCollection.doc(newAmcId).set({
        'email': cleanEmail,
        'name': cleanName,
        'Phone Number': cleanPhone,
        'Id': newAmcId,
        if (cleanAddress.isNotEmpty) 'address': cleanAddress,
        'createdAt': FieldValue.serverTimestamp(),
      });

      return ReminderCustomerOption(
        id: newAmcId,
        name: cleanName,
        phone: cleanPhone,
        email: cleanEmail,
        address: cleanAddress,
        customerType: 'amc',
      );
    }

    // Normal Customer: reuse exact `customers` + `counters/customerId` transaction
    final customersCol = FirestoreService.instance.collection(
      'customers',
      tenantId: effectiveTenant,
    );
    final counterRef = FirestoreService.instance
        .collection('counters', tenantId: effectiveTenant)
        .doc('customerId');

    final existingCounterSnap = await counterRef.get();
    var fallbackHighest = 0;
    if (!existingCounterSnap.exists ||
        existingCounterSnap.data()?['lastId'] == null) {
      final customersSnapshot = await customersCol.get();
      final loginSnapshot = await FirestoreService.instance
          .collection('CustomerLogindetails', tenantId: effectiveTenant)
          .get();
      fallbackHighest = parseHighestNormalCustomerNumber([
        ...customersSnapshot.docs.map((d) => (d.data()['id'] ?? '').toString()),
        ...loginSnapshot.docs.map((d) => (d.data()['id'] ?? '').toString()),
      ]);
    }

    final newCustomerId = await FirestoreService.instance.runTransaction((
      transaction,
    ) async {
      final snapshot = await transaction.get(counterRef);
      var lastId = fallbackHighest;
      final rawLastId = snapshot.data()?['lastId'];
      if (snapshot.exists && rawLastId is int && rawLastId > lastId) {
        lastId = rawLastId;
      } else if (snapshot.exists && rawLastId is num && rawLastId.toInt() > lastId) {
        lastId = rawLastId.toInt();
      }

      final nextId = lastId + 1;
      final generatedId = formatNormalCustomerId(nextId);
      transaction.set(counterRef, {'lastId': nextId}, SetOptions(merge: true));
      transaction.set(customersCol.doc(generatedId), {
        'id': generatedId,
        'customerName': cleanName,
        'mobileNumber': cleanPhone,
        'address': cleanAddress,
        if (cleanEmail.isNotEmpty) 'email': cleanEmail,
        'timestamp': Timestamp.now(),
        'createdAt': FieldValue.serverTimestamp(),
      });
      return generatedId;
    });

    return ReminderCustomerOption(
      id: newCustomerId,
      name: cleanName,
      phone: cleanPhone,
      email: cleanEmail,
      address: cleanAddress,
      customerType: 'normal',
    );
  }

  /// Fetches existing Barcode / Asset & Warranty records from `Barcode_Scanning_Details`.
  Future<List<BarcodeAssetOption>> fetchBarcodeAssets({
    String? tenantId,
  }) async {
    final effectiveTenant = (tenantId != null && tenantId.isNotEmpty)
        ? tenantId
        : await resolveTenantId();
    if (effectiveTenant.isEmpty) return [];

    try {
      final snap = await FirestoreService.instance
          .collection('Barcode_Scanning_Details', tenantId: effectiveTenant)
          .orderBy('createdAt', descending: true)
          .get();
      return snap.docs
          .map((doc) => BarcodeAssetOption.fromFirestore(doc))
          .toList();
    } catch (e) {
      debugPrint('Error fetching Barcode_Scanning_Details: $e');
      return [];
    }
  }

  /// Fetches a single linked Barcode / Asset record live (without duplicating its warranty data).
  Future<BarcodeAssetOption?> fetchBarcodeAssetById(
    String docId, {
    String? tenantId,
  }) async {
    if (docId.trim().isEmpty) return null;
    final effectiveTenant = (tenantId != null && tenantId.isNotEmpty)
        ? tenantId
        : await resolveTenantId();
    if (effectiveTenant.isEmpty) return null;

    try {
      final doc = await FirestoreService.instance
          .collection('Barcode_Scanning_Details', tenantId: effectiveTenant)
          .doc(docId)
          .get();
      if (!doc.exists) return null;
      return BarcodeAssetOption.fromFirestore(doc);
    } catch (_) {
      return null;
    }
  }

  /// Fetches existing Engineers & Admin Staff for assignment dropdown.
  Future<List<StaffMemberOption>> fetchOrganizationStaff({
    String? tenantId,
  }) async {
    final effectiveTenant = (tenantId != null && tenantId.isNotEmpty)
        ? tenantId
        : await resolveTenantId();
    if (effectiveTenant.isEmpty) return [];

    final List<StaffMemberOption> staff = [];
    final Set<String> seen = {};

    try {
      final engSnap = await FirestoreService.instance
          .collection('EngineerLogin', tenantId: effectiveTenant)
          .get();
      for (final doc in engSnap.docs) {
        final d = doc.data();
        final name = (d['Username'] ?? d['name'] ?? '').toString().trim();
        if (name.isEmpty) continue;
        final key = 'eng:${name.toLowerCase()}';
        if (seen.add(key)) {
          staff.add(
            StaffMemberOption(
              id: doc.id,
              name: name,
              roleLabel: (d['Specialization'] ?? 'Engineer').toString().trim(),
              email: (d['Email'] ?? '').toString().trim(),
              phone: (d['Phone'] ?? '').toString().trim(),
            ),
          );
        }
      }
    } catch (e) {
      debugPrint('Error fetching EngineerLogin: $e');
    }

    try {
      final usersSnap = await FirestoreService.instance
          .collection('users', tenantId: effectiveTenant)
          .get();
      for (final doc in usersSnap.docs) {
        final d = doc.data();
        final role = (d['role'] ?? '').toString().toLowerCase().trim();
        if (role != 'admin' && role != 'owner' && role != 'engineer') {
          continue;
        }
        final name = (d['name'] ?? d['email'] ?? '').toString().trim();
        if (name.isEmpty) continue;
        final key = 'usr:${doc.id}';
        if (seen.add(key)) {
          staff.add(
            StaffMemberOption(
              id: doc.id,
              name: name,
              roleLabel: role == 'engineer' ? 'Engineer' : 'Admin',
              email: (d['email'] ?? '').toString().trim(),
              phone: (d['phone'] ?? '').toString().trim(),
            ),
          );
        }
      }
    } catch (e) {
      debugPrint('Error fetching tenant users: $e');
    }

    staff.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return staff;
  }

  /// Uploads an optional reminder attachment to Firebase Storage (`images/{tenantId}/reminder_attachments/{fileName}`).
  Future<ReminderAttachment?> uploadAttachment({
    required Uint8List bytes,
    required String fileName,
    String? tenantId,
  }) async {
    final effectiveTenant = (tenantId != null && tenantId.isNotEmpty)
        ? tenantId
        : await resolveTenantId();
    if (effectiveTenant.isEmpty) return null;

    final currentUser = FirebaseAuth.instance.currentUser;
    if (currentUser == null || currentUser.isAnonymous) {
      throw const ReminderOperationException(
        'Only authorized organization admin users can upload reminder attachments.',
      );
    }
    await _verifyAdminAndSubscriptionDirect(
      tenantId: effectiveTenant,
      currentUser: currentUser,
    );

    final safeName = fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final storagePath =
        'images/$effectiveTenant/reminder_attachments/${DateTime.now().millisecondsSinceEpoch}_$safeName';
    final ref = FirebaseStorage.instance.ref().child(storagePath);
    final snap = await ref.putData(bytes);
    final url = await snap.ref.getDownloadURL();
    final ext = safeName.split('.').last.toLowerCase();
    return ReminderAttachment(name: fileName, url: url, type: ext);
  }

  /// Streams all reminders for the tenant ordered by dueDate ascending.
  Stream<List<ReminderRecord>> streamReminders({String? tenantId}) {
    final effectiveTenant = (tenantId != null && tenantId.isNotEmpty)
        ? tenantId
        : ThemeService.instance.databaseName;
    if (effectiveTenant.isEmpty) {
      return Stream.value(const []);
    }
    return FirestoreService.instance
        .collection(remindersCollection, tenantId: effectiveTenant)
        .orderBy('dueDate')
        .snapshots()
        .map(
          (snap) =>
              snap.docs.map((doc) => ReminderRecord.fromFirestore(doc)).toList(),
        );
  }

  /// Streams a single reminder document.
  Stream<ReminderRecord?> streamReminderById(
    String reminderId, {
    String? tenantId,
  }) {
    final effectiveTenant = (tenantId != null && tenantId.isNotEmpty)
        ? tenantId
        : ThemeService.instance.databaseName;
    if (effectiveTenant.isEmpty || reminderId.isEmpty) {
      return Stream.value(null);
    }
    return FirestoreService.instance
        .collection(remindersCollection, tenantId: effectiveTenant)
        .doc(reminderId)
        .snapshots()
        .map(
          (doc) => doc.exists ? ReminderRecord.fromFirestore(doc) : null,
        );
  }

  /// Streams audit history entries for a reminder.
  Stream<List<ReminderHistoryEntry>> streamReminderHistory(
    String reminderId, {
    String? tenantId,
  }) {
    final effectiveTenant = (tenantId != null && tenantId.isNotEmpty)
        ? tenantId
        : ThemeService.instance.databaseName;
    if (effectiveTenant.isEmpty || reminderId.isEmpty) {
      return Stream.value(const []);
    }
    return FirestoreService.instance
        .collection(remindersCollection, tenantId: effectiveTenant)
        .doc(reminderId)
        .collection('history')
        .orderBy('timestamp', descending: true)
        .snapshots()
        .map(
          (snap) => snap.docs
              .map((doc) => ReminderHistoryEntry.fromFirestore(doc))
              .toList(),
        );
  }

  /// Streams active (upcoming / due_soon) reminder count for dashboard badge.
  Stream<int> streamActiveRemindersCount({String? tenantId}) {
    return streamReminders(tenantId: tenantId).map(
      (list) => list
          .where(
            (r) =>
                r.effectiveStatus == ReminderStatus.upcoming ||
                r.effectiveStatus == ReminderStatus.dueSoon,
          )
          .length,
    );
  }

  /// Creates or updates a Reminder via the backend Cloud Function (`saveReminder`),
  /// with validated organization-scoped Firestore persistence if the callable endpoint
  /// is not yet deployed (`not-found`).
  Future<String> saveReminder({
    String? reminderId,
    String? clientReminderId,
    String? tenantId,
    required String reminderTitle,
    required String customerType,
    required String customerId,
    required String customerName,
    required String customerPhone,
    required String customerEmail,
    required String mainCategory,
    required String subcategory,
    required String itemName,
    String referenceId = '',
    String linkedBarcodeDocId = '',
    String linkedBarcode = '',
    String linkedAssetSummary = '',
    DateTime? startDate,
    required DateTime dueDate,
    required Map<String, dynamic> categoryDetails,
    required List<ReminderScheduleEntry> reminderSchedules,
    required bool inAppChannel,
    required bool emailChannel,
    String assignedStaffId = '',
    String assignedStaffName = '',
    String notes = '',
    List<ReminderAttachment> attachments = const [],
  }) async {
    final effectiveTenant = (tenantId != null && tenantId.isNotEmpty)
        ? tenantId
        : await resolveTenantId();
    if (effectiveTenant.isEmpty) {
      throw const ReminderOperationException(
        'Organization workspace not found. Please log in again.',
      );
    }

    final currentUser = FirebaseAuth.instance.currentUser;
    if (currentUser == null || currentUser.isAnonymous) {
      throw const ReminderOperationException(
        'Only authorized organization admin users can create or edit reminders.',
      );
    }

    final now = DateTime.now();

    try {
      final callable = _functions.httpsCallable('saveReminder');
      final result = await callable.call(<String, dynamic>{
        'tenantId': effectiveTenant,
        if (reminderId != null && reminderId.isNotEmpty) 'reminderId': reminderId,
        if (clientReminderId != null && clientReminderId.isNotEmpty)
          'clientReminderId': clientReminderId,
        'reminderTitle': reminderTitle,
        'customerType': customerType,
        'customerId': customerId,
        'customerName': customerName,
        'customerPhone': customerPhone,
        'customerEmail': customerEmail,
        'mainCategory': mainCategory,
        'subcategory': subcategory,
        'itemName': itemName,
        'referenceId': referenceId,
        'linkedBarcodeDocId': linkedBarcodeDocId,
        'linkedBarcode': linkedBarcode,
        'linkedAssetSummary': linkedAssetSummary,
        if (startDate != null)
          'startDateMs': startDate.toUtc().millisecondsSinceEpoch,
        'dueDateMs': dueDate.toUtc().millisecondsSinceEpoch,
        'categoryDetails': categoryDetails,
        'reminderSchedules':
            reminderSchedules.map((s) => s.toCallableMap()).toList(),
        'notificationChannels': {'inApp': inAppChannel, 'email': emailChannel},
        'assignedStaffId': assignedStaffId,
        'assignedStaffName': assignedStaffName,
        'notes': notes,
        'attachments': attachments.map((a) => a.toMap()).toList(),
        'timezoneOffsetMinutes': now.timeZoneOffset.inMinutes,
        'timezoneName': now.timeZoneName,
      });

      final data = Map<String, dynamic>.from(result.data as Map);
      return (data['id'] ?? '').toString();
    } on FirebaseFunctionsException catch (e) {
      final isUndeployedEndpoint = e.code == 'not-found' &&
          (e.message == null ||
              e.message!.trim().isEmpty ||
              e.message!.trim().toUpperCase() == 'NOT_FOUND');
      if (!isUndeployedEndpoint) {
        throw ReminderOperationException(formatErrorMessage(e));
      }
      debugPrint(
        'ReminderService.saveReminder: callable not deployed (NOT_FOUND), using validated Firestore fallback for tenant $effectiveTenant',
      );
      return _saveReminderDirectToFirestore(
        effectiveTenant: effectiveTenant,
        currentUser: currentUser,
        reminderId: reminderId,
        clientReminderId: clientReminderId,
        reminderTitle: reminderTitle,
        customerType: customerType,
        customerId: customerId,
        customerName: customerName,
        customerPhone: customerPhone,
        customerEmail: customerEmail,
        mainCategory: mainCategory,
        subcategory: subcategory,
        itemName: itemName,
        referenceId: referenceId,
        linkedBarcodeDocId: linkedBarcodeDocId,
        linkedBarcode: linkedBarcode,
        linkedAssetSummary: linkedAssetSummary,
        startDate: startDate,
        dueDate: dueDate,
        categoryDetails: categoryDetails,
        reminderSchedules: reminderSchedules,
        inAppChannel: inAppChannel,
        emailChannel: emailChannel,
        assignedStaffId: assignedStaffId,
        assignedStaffName: assignedStaffName,
        notes: notes,
        attachments: attachments,
      );
    }
  }

  /// Transitions a reminder status (`completed`, `renewed`, `cancelled`, `upcoming`).
  Future<void> transitionReminderStatus({
    required String reminderId,
    required String status,
    String note = '',
    String? tenantId,
  }) async {
    final effectiveTenant = (tenantId != null && tenantId.isNotEmpty)
        ? tenantId
        : await resolveTenantId();
    if (effectiveTenant.isEmpty) {
      throw const ReminderOperationException(
        'Organization workspace not found. Please log in again.',
      );
    }

    final currentUser = FirebaseAuth.instance.currentUser;
    if (currentUser == null || currentUser.isAnonymous) {
      throw const ReminderOperationException(
        'Only authorized organization admin users can update reminder status.',
      );
    }

    try {
      final callable = _functions.httpsCallable('transitionReminderStatus');
      await callable.call(<String, dynamic>{
        'tenantId': effectiveTenant,
        'reminderId': reminderId,
        'status': status,
        'note': note,
      });
    } on FirebaseFunctionsException catch (e) {
      final isUndeployedEndpoint = e.code == 'not-found' &&
          (e.message == null ||
              e.message!.trim().isEmpty ||
              e.message!.trim().toUpperCase() == 'NOT_FOUND');
      if (!isUndeployedEndpoint) {
        throw ReminderOperationException(formatErrorMessage(e));
      }
      debugPrint(
        'ReminderService.transitionReminderStatus: callable not deployed (NOT_FOUND), using validated Firestore fallback',
      );
      await _transitionReminderStatusDirect(
        effectiveTenant: effectiveTenant,
        currentUser: currentUser,
        reminderId: reminderId,
        targetStatus: status,
        note: note,
      );
    }
  }

  Future<Map<String, String>> _verifyAdminAndSubscriptionDirect({
    required String tenantId,
    required User currentUser,
  }) async {
    // 1. Verify organization admin authorization
    final userDoc = await FirestoreService.instance
        .collection('users', tenantId: tenantId)
        .doc(currentUser.uid)
        .get();
    Map<String, dynamic>? userData = userDoc.data();

    if (userData == null) {
      final globalDoc = await FirebaseFirestore.instance
          .collection('global_user_directory')
          .doc(currentUser.uid)
          .get();
      if (globalDoc.exists && globalDoc.data()?['tenantId'] == tenantId) {
        userData = globalDoc.data();
      }
    }

    if (userData == null) {
      throw const ReminderOperationException(
        'User does not belong to this organization.',
      );
    }

    final role = (userData['role'] ?? '').toString().toLowerCase().trim();
    if (role != 'admin' && role != 'owner') {
      throw const ReminderOperationException(
        'Only authorized organization admin users can manage Reminders.',
      );
    }

    // 2. Verify Platinum or active Free Trial subscription
    final subData = await FirestoreService.instance.getTenantSubscriptionData(
      tenantId: tenantId,
    );
    final eligibility = evaluateSubscriptionMap(subData);
    if (!eligibility.eligible) {
      throw ReminderOperationException(
        eligibility.reason ??
            'Reminders are available only on the Platinum plan or active Free Trial.',
      );
    }

    final orgEmail = (eligibility.organizationEmail?.isNotEmpty == true)
        ? eligibility.organizationEmail!
        : (userData['email']?.toString() ?? currentUser.email ?? '');

    return {
      'email': (userData['email'] ?? currentUser.email ?? '').toString(),
      'name': (userData['name'] ?? 'Admin').toString(),
      'orgEmail': orgEmail,
    };
  }

  Map<String, dynamic> _sanitizeDetailsDirect(Map<String, dynamic> raw) {
    const forbidden = {
      'password',
      'passcode',
      'pin',
      'cvv',
      'cardnumber',
      'creditcard',
      'secret',
    };
    final out = <String, dynamic>{};
    for (final entry in raw.entries) {
      final k = entry.key.trim();
      if (k.isEmpty || forbidden.contains(k.toLowerCase())) continue;
      final v = entry.value;
      if (v == null) continue;
      if (v is String) {
        final t = v.trim();
        if (t.isNotEmpty) out[k] = t;
      } else if (v is num || v is bool) {
        out[k] = v;
      }
    }
    return out;
  }

  String _computeStatusDirect({
    required DateTime dueDate,
    required List<ReminderScheduleEntry> schedules,
    String? currentStatus,
  }) {
    final normalized = (currentStatus ?? '').toLowerCase().trim();
    if (normalized == 'completed' ||
        normalized == 'renewed' ||
        normalized == 'cancelled') {
      return normalized;
    }

    final now = DateTime.now();
    final dueEnd = endOfLocalCalendarDay(dueDate);
    if (now.isAfter(dueEnd)) return 'expired';

    if (schedules.any((s) => s.status == 'sent')) return 'notified';

    final dueWithin7Days = dueEnd.difference(now).inHours <= 7 * 24;
    final nextPendingWithin48h = schedules.any(
      (s) =>
          s.status == 'pending' &&
          !s.scheduledAt.isBefore(now) &&
          s.scheduledAt.difference(now).inHours <= 48,
    );
    if (dueWithin7Days || nextPendingWithin48h) return 'due_soon';
    return 'upcoming';
  }

  Future<String> _saveReminderDirectToFirestore({
    required String effectiveTenant,
    required User currentUser,
    String? reminderId,
    String? clientReminderId,
    required String reminderTitle,
    required String customerType,
    required String customerId,
    required String customerName,
    required String customerPhone,
    required String customerEmail,
    required String mainCategory,
    required String subcategory,
    required String itemName,
    required String referenceId,
    required String linkedBarcodeDocId,
    required String linkedBarcode,
    required String linkedAssetSummary,
    DateTime? startDate,
    required DateTime dueDate,
    required Map<String, dynamic> categoryDetails,
    required List<ReminderScheduleEntry> reminderSchedules,
    required bool inAppChannel,
    required bool emailChannel,
    required String assignedStaffId,
    required String assignedStaffName,
    required String notes,
    required List<ReminderAttachment> attachments,
  }) async {
    final catMeta = ReminderCategoryCatalog.byKey(mainCategory);
    if (catMeta == null) {
      throw const ReminderOperationException('Invalid reminder category.');
    }
    if (!catMeta.subcategories.contains(subcategory)) {
      throw ReminderOperationException(
        'Invalid subcategory for ${catMeta.label}.',
      );
    }
    if (customerName.trim().isEmpty || itemName.trim().isEmpty) {
      throw const ReminderOperationException(
        'Customer and product/service name are required.',
      );
    }
    if (reminderSchedules.isEmpty) {
      throw const ReminderOperationException(
        'At least one custom reminder schedule is required.',
      );
    }

    final caller = await _verifyAdminAndSubscriptionDirect(
      tenantId: effectiveTenant,
      currentUser: currentUser,
    );

    final colRef = FirestoreService.instance.collection(
      remindersCollection,
      tenantId: effectiveTenant,
    );
    final docRef = (reminderId != null && reminderId.isNotEmpty)
        ? colRef.doc(reminderId)
        : (clientReminderId != null && clientReminderId.isNotEmpty
            ? colRef.doc(clientReminderId)
            : colRef.doc());

    final existingSnap = (reminderId != null || clientReminderId != null)
        ? await docRef.get()
        : null;
    if (reminderId != null &&
        reminderId.isNotEmpty &&
        existingSnap != null &&
        !existingSnap.exists) {
      throw const ReminderOperationException('Reminder record not found.');
    }
    final existingData = existingSnap?.exists == true ? existingSnap!.data() : null;

    // Deduplicate and sort schedules
    final seenMinutes = <int>{};
    final normalizedSchedules = <ReminderScheduleEntry>[];
    for (final s in reminderSchedules) {
      final minuteKey = s.scheduledAt.toUtc().millisecondsSinceEpoch ~/ 60000;
      if (seenMinutes.add(minuteKey)) {
        normalizedSchedules.add(s);
      }
    }
    normalizedSchedules.sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));

    final now = DateTime.now();
    final previousStatus = existingData?['status']?.toString();
    final isPrevTerminal = previousStatus == 'completed' ||
        previousStatus == 'renewed' ||
        previousStatus == 'cancelled';
    final nextStatus = _computeStatusDirect(
      dueDate: dueDate,
      schedules: normalizedSchedules,
      currentStatus: existingData != null && isPrevTerminal
          ? 'upcoming'
          : previousStatus,
    );
    final hasPending = normalizedSchedules.any((s) => s.status == 'pending');
    final isScheduledActive = (nextStatus != 'completed' &&
            nextStatus != 'renewed' &&
            nextStatus != 'cancelled') &&
        (hasPending &&
            (nextStatus != 'expired' ||
                normalizedSchedules.any(
                  (s) => s.status == 'pending' && s.isPostExpiryFollowUp,
                )));

    final effectiveTitle = reminderTitle.trim().isNotEmpty
        ? reminderTitle.trim()
        : '${customerName.trim()} — ${itemName.trim()}';

    final payload = <String, dynamic>{
      'id': docRef.id,
      'tenantId': effectiveTenant,
      'reminderTitle': effectiveTitle,
      'customerType': customerType,
      'customerId': customerId.trim(),
      'customerName': customerName.trim(),
      'customerPhone': customerPhone.trim(),
      'customerEmail': customerEmail.trim(),
      'mainCategory': mainCategory,
      'mainCategoryLabel': catMeta.label,
      'subcategory': subcategory,
      'itemName': itemName.trim(),
      'referenceId': referenceId.trim(),
      'linkedBarcodeDocId': linkedBarcodeDocId.trim(),
      'linkedBarcode': linkedBarcode.trim(),
      'linkedAssetSummary': linkedAssetSummary.trim(),
      'startDate': startDate != null
          ? Timestamp.fromDate(startDate.toUtc())
          : null,
      'dueDate': Timestamp.fromDate(dueDate.toUtc()),
      'categoryDetails': _sanitizeDetailsDirect(categoryDetails),
      'reminderSchedules': normalizedSchedules
          .map(
            (s) => {
              'scheduleId': s.scheduleId,
              'scheduledAt': Timestamp.fromDate(s.scheduledAt.toUtc()),
              'isPostExpiryFollowUp': s.isPostExpiryFollowUp,
              'label': s.label,
              'status': s.status,
              'sentAt': s.sentAt != null
                  ? Timestamp.fromDate(s.sentAt!.toUtc())
                  : null,
              'inAppDelivered': s.inAppDelivered,
              'emailDelivered': s.emailDelivered,
              'errorMessage': s.errorMessage,
            },
          )
          .toList(),
      'notificationChannels': {'inApp': inAppChannel, 'email': emailChannel},
      'assignedStaffId': assignedStaffId.trim(),
      'assignedStaffName': assignedStaffName.trim(),
      'notes': notes.trim(),
      'attachments': attachments.map((a) => a.toMap()).toList(),
      'timezoneOffsetMinutes': now.timeZoneOffset.inMinutes,
      'timezoneName': now.timeZoneName.trim().isNotEmpty
          ? now.timeZoneName
          : 'Asia/Kolkata',
      'organizationEmail': caller['orgEmail'] ?? '',
      'status': nextStatus,
      'isScheduledActive': isScheduledActive,
      'createdByUid': existingData?['createdByUid'] ?? currentUser.uid,
      'createdByEmail': existingData?['createdByEmail'] ?? caller['email'],
      'updatedByUid': currentUser.uid,
      'updatedAt': FieldValue.serverTimestamp(),
      if (existingData == null) 'createdAt': FieldValue.serverTimestamp(),
    };

    final historyRef = docRef.collection('history').doc();
    final batch = FirebaseFirestore.instance.batch();
    batch.set(docRef, payload, SetOptions(merge: true));
    batch.set(historyRef, {
      'id': historyRef.id,
      'action': existingData != null ? 'edited' : 'created',
      'actorUid': currentUser.uid,
      'actorEmail': caller['email'],
      'actorName': caller['name'],
      'details': existingData != null
          ? 'Updated reminder "$effectiveTitle" (${normalizedSchedules.length} schedule(s))'
          : 'Created ${catMeta.label} reminder "$effectiveTitle" with ${normalizedSchedules.length} schedule(s)',
      'previousStatus': previousStatus,
      'newStatus': nextStatus,
      'metadata': <String, dynamic>{},
      'timestamp': FieldValue.serverTimestamp(),
    });
    await batch.commit();

    return docRef.id;
  }

  Future<void> _transitionReminderStatusDirect({
    required String effectiveTenant,
    required User currentUser,
    required String reminderId,
    required String targetStatus,
    required String note,
  }) async {
    final caller = await _verifyAdminAndSubscriptionDirect(
      tenantId: effectiveTenant,
      currentUser: currentUser,
    );

    final normalizedTarget = targetStatus.trim().toLowerCase();
    final isTerminalTarget = normalizedTarget == 'completed' ||
        normalizedTarget == 'renewed' ||
        normalizedTarget == 'cancelled';

    final docRef = FirestoreService.instance
        .collection(remindersCollection, tenantId: effectiveTenant)
        .doc(reminderId);
    final historyRef = docRef.collection('history').doc();

    await FirebaseFirestore.instance.runTransaction((tx) async {
      final snap = await tx.get(docRef);
      if (!snap.exists) {
        throw const ReminderOperationException('Reminder not found.');
      }

      final d = snap.data()!;
      final previousStatus = (d['status'] ?? '').toString().trim().toLowerCase();
      if (previousStatus == normalizedTarget) {
        return;
      }
      final isPrevTerminal = previousStatus == 'completed' ||
          previousStatus == 'renewed' ||
          previousStatus == 'cancelled';
      if (isPrevTerminal && isTerminalTarget) {
        throw ReminderOperationException(
          'Reminder is already marked as ${previousStatus.toUpperCase()}. Reopen it first before changing status.',
        );
      }

      final dueDate = parseReminderTimestamp(d['dueDate']) ?? DateTime.now();
      final rawSchedules = (d['reminderSchedules'] is List)
          ? (d['reminderSchedules'] as List).whereType<Map>().toList()
          : <Map>[];

      final updatedSchedules = rawSchedules.map((s) {
        final copy = Map<String, dynamic>.from(s);
        if (isTerminalTarget && copy['status'] == 'pending') {
          copy['status'] = 'cancelled';
        }
        return copy;
      }).toList();

      String resolvedStatus = normalizedTarget;
      if (normalizedTarget == 'upcoming') {
        resolvedStatus = _computeStatusDirect(
          dueDate: dueDate,
          schedules: updatedSchedules
              .map((m) => ReminderScheduleEntry.fromMap(m))
              .toList(),
          currentStatus: 'upcoming',
        );
      }

      final isScheduledActive = !isTerminalTarget &&
          updatedSchedules.any((s) => s['status'] == 'pending');

      final updates = <String, dynamic>{
        'status': resolvedStatus,
        'reminderSchedules': updatedSchedules,
        'isScheduledActive': isScheduledActive,
        'updatedByUid': currentUser.uid,
        'updatedAt': FieldValue.serverTimestamp(),
        if (resolvedStatus == 'completed')
          'completedAt': FieldValue.serverTimestamp(),
        if (resolvedStatus == 'renewed')
          'renewedAt': FieldValue.serverTimestamp(),
        if (resolvedStatus == 'cancelled') ...{
          'cancelledAt': FieldValue.serverTimestamp(),
          'cancellationReason': note,
        },
        if (normalizedTarget == 'upcoming') ...{
          'completedAt': FieldValue.delete(),
          'renewedAt': FieldValue.delete(),
          'cancelledAt': FieldValue.delete(),
          'cancellationReason': FieldValue.delete(),
        },
      };

      tx.update(docRef, updates);
      tx.set(historyRef, {
        'id': historyRef.id,
        'action': resolvedStatus,
        'actorUid': currentUser.uid,
        'actorEmail': caller['email'],
        'actorName': caller['name'],
        'details': note.isNotEmpty
            ? note
            : 'Status changed from $previousStatus to $resolvedStatus',
        'previousStatus': previousStatus,
        'newStatus': resolvedStatus,
        'metadata': <String, dynamic>{},
        'timestamp': FieldValue.serverTimestamp(),
      });
    });
  }
}
