import 'dart:async';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';
import 'package:subscription_rooks_app/services/firestore_service.dart';
import 'package:flutter/services.dart';
import 'package:subscription_rooks_app/backend/brand_model_backend.dart';
import 'package:subscription_rooks_app/frontend/screens/admin_tickets_overview.dart';
import 'package:subscription_rooks_app/frontend/screens/admin_deliverytickets_screen.dart';
import 'package:subscription_rooks_app/utils/responsive_wrapper.dart';
import 'package:subscription_rooks_app/services/notification_service.dart';
import 'package:subscription_rooks_app/models/reminder_model.dart';
import 'package:subscription_rooks_app/services/reminder_service.dart';
import 'package:subscription_rooks_app/frontend/screens/reminders/create_edit_reminder_screen.dart';

class CreateTickets extends StatefulWidget {
  final String customerId;
  final String customerName;
  final String mobileNumber;
  final String categoryName;

  const CreateTickets({
    super.key,
    required this.customerId,
    required this.customerName,
    required this.mobileNumber,
    required this.categoryName,
    required String loggedInName,
    required String name,
    required String statusFilter,
  });

  @override
  _CreateTicketsState createState() => _CreateTicketsState();
}

class _CreateTicketsState extends State<CreateTickets> {
  final _formKey = GlobalKey<FormState>();

  // Wizard state: 0 = Customer, 1 = Ticket Type, 2 = Details, 3 = Review, 4 = Success
  int _currentStep = 0;

  // Customer sub-flow selection: 'new' vs 'existing'
  String _customerType = 'existing';

  // Customer Form Controllers
  final TextEditingController _customerIdController = TextEditingController();
  final TextEditingController _customerNameController = TextEditingController();
  final TextEditingController _mobileNumberController = TextEditingController();
  final TextEditingController _addressController = TextEditingController();

  // Search Controllers for Existing Customer
  final TextEditingController _existingSearchController =
      TextEditingController();
  List<Map<String, dynamic>> _searchResults = [];
  bool _isSearchingCustomers = false;

  // Selected Customer details
  Map<String, dynamic>? _selectedCustomer;

  // Mobile check state
  bool _isCheckingMobileNumber = false;
  String _mobileNumberError = '';
  final FocusNode _mobileNumberFocusNode = FocusNode();

  // Ticket Type: 'Service' or 'Delivery'
  String jobType = 'Service';

  // Ticket Form Controllers
  String deviceType = '';
  String deviceBrand = '';
  String deviceCondition = '';
  final TextEditingController _messageController = TextEditingController();
  final TextEditingController _descriptionController = TextEditingController();
  static const String _customConditionOption = 'Custom / Other';

  final TextEditingController _customDeviceTypeController =
      TextEditingController();
  final TextEditingController _customDeviceBrandController =
      TextEditingController();
  final TextEditingController _customDeviceConditionController =
      TextEditingController();

  // Dynamic Lists fetched from backend configuration
  List<String> deviceTypes = [];
  List<String> deviceBrands = [];
  final List<String> currentDeviceConditions = [
    'Working',
    'Partially working',
    'Display Problem',
    'Not working',
    _customConditionOption,
  ];

  String get _resolvedDeviceCondition =>
      deviceCondition == _customConditionOption
      ? _customDeviceConditionController.text.trim()
      : deviceCondition;
  final List<String> jobTypes = ['Service', 'Delivery'];

  bool _isDeviceTypesLoading = true;
  bool _isDeviceBrandsLoading = true;
  bool _isSubmitting = false;

  // Real-time synchronization subscriptions
  StreamSubscription? _devicesSubscription;
  StreamSubscription? _deviceDetailsSubscription;

  // Staff Assignment State
  List<Map<String, dynamic>> _registeredStaff = [];
  bool _isLoadingStaff = false;
  String? _selectedEngineer;
  String? _selectedEngineerId;
  String? _selectedHelper;
  String? _selectedHelperId;
  final TextEditingController _helperReasonController = TextEditingController();

  // Visit Scheduling State
  DateTime? _expectedVisitDate;
  TimeOfDay? _expectedVisitTime;
  final TextEditingController _visitNotesController = TextEditingController();

  // Success step results
  String _createdTicketId = '';
  String _createdCustomerId = '';
  String? _previewNextCustomerId;
  bool _configureReminderAfterCreate = false;
  DateTime? _reminderDate;
  TimeOfDay? _reminderTime;
  String _reminderPriority = 'Medium';
  final TextEditingController _reminderDaysBeforeController =
      TextEditingController(text: '1');
  ReminderTicketContext? _createdTicketContext;
  StreamSubscription<Map<String, dynamic>?>? _subscriptionStatusSubscription;
  RemindersAccessResult? _remindersAccess;
  bool _isCheckingRemindersAccess = true;

  @override
  void initState() {
    super.initState();
    _fetchDeviceTypes();
    _fetchGlobalDeviceBrands();
    _fetchRegisteredStaff();
    _fetchPreviewNextCustomerId();
    _initRemindersAccessListener();

    // Real-time synchronization: listen for admin changes to device configurations
    _devicesSubscription = FirestoreService.instance
        .collection('Devices')
        .snapshots()
        .listen((_) {
          if (mounted) {
            _fetchDeviceTypes();
            if (deviceType.isNotEmpty && deviceType != 'Others') {
              _fetchGlobalDeviceBrands(deviceType);
            } else {
              _fetchGlobalDeviceBrands();
            }
          }
        });
    _deviceDetailsSubscription = FirestoreService.instance
        .collection('deviceDetails')
        .snapshots()
        .listen((_) {
          if (mounted) {
            _fetchDeviceTypes();
          }
        });

    if (widget.customerId.isNotEmpty) {
      _customerType = 'existing';
      _customerIdController.text = widget.customerId;
      _customerNameController.text = widget.customerName;
      _mobileNumberController.text = widget.mobileNumber;
      _selectedCustomer = {
        'id': widget.customerId,
        'customerName': widget.customerName,
        'mobileNumber': widget.mobileNumber,
        'address': '',
      };
    }
  }

  @override
  void dispose() {
    _devicesSubscription?.cancel();
    _deviceDetailsSubscription?.cancel();
    _subscriptionStatusSubscription?.cancel();
    _customerIdController.dispose();
    _customerNameController.dispose();
    _mobileNumberController.dispose();
    _addressController.dispose();
    _existingSearchController.dispose();
    _messageController.dispose();
    _descriptionController.dispose();
    _customDeviceTypeController.dispose();
    _customDeviceBrandController.dispose();
    _customDeviceConditionController.dispose();
    _helperReasonController.dispose();
    _visitNotesController.dispose();
    _reminderDaysBeforeController.dispose();
    _mobileNumberFocusNode.dispose();
    super.dispose();
  }

  // --- ATOMIC FIRESTORE COUNTERS ---

  Future<void> _initRemindersAccessListener() async {
    final tenantId = await ReminderService.instance.resolveTenantId();
    if (!mounted) return;
    if (tenantId.isEmpty) {
      setState(() {
        _remindersAccess = const RemindersAccessResult(
          eligible: false,
          status: 'inactive',
          reason:
              'Active Platinum subscription or 7-Day Free Trial is required to use Reminders.',
        );
        _configureReminderAfterCreate = false;
        _isCheckingRemindersAccess = false;
      });
      return;
    }

    _subscriptionStatusSubscription = FirestoreService.instance
        .streamTenantSubscription(tenantId)
        .listen((subData) {
          final result = ReminderService.evaluateSubscriptionMap(subData);
          if (!mounted) return;
          setState(() {
            _remindersAccess = result;
            _isCheckingRemindersAccess = false;
            if (!result.eligible) {
              _configureReminderAfterCreate = false;
            }
          });
        });
  }

  Future<void> _fetchPreviewNextCustomerId() async {
    try {
      final snapshot = await FirestoreService.instance
          .collection('counters')
          .doc('customerId')
          .get();
      int lastId = 0;
      if (snapshot.exists &&
          snapshot.data() != null &&
          snapshot.data()!['lastId'] != null) {
        lastId = (snapshot.data()!['lastId'] as num).toInt();
      } else {
        final customersSnapshot = await FirestoreService.instance
            .collection('customers')
            .get();
        final loginSnapshot = await FirestoreService.instance
            .collection('CustomerLogindetails')
            .get();
        final RegExp cPattern = RegExp(r'^C(\d+)$');
        int highest = 0;
        for (var doc in customersSnapshot.docs) {
          final id = doc.data()['id']?.toString() ?? '';
          final match = cPattern.firstMatch(id);
          if (match != null) {
            final numVal = int.tryParse(match.group(1)!);
            if (numVal != null && numVal > highest) highest = numVal;
          }
        }
        for (var doc in loginSnapshot.docs) {
          final id = doc.data()['id']?.toString() ?? '';
          final match = cPattern.firstMatch(id);
          if (match != null) {
            final numVal = int.tryParse(match.group(1)!);
            if (numVal != null && numVal > highest) highest = numVal;
          }
        }
        lastId = highest;
      }
      final nextId = lastId + 1;
      if (mounted) {
        setState(() {
          _previewNextCustomerId = 'C${nextId.toString().padLeft(4, '0')}';
        });
      }
    } catch (_) {}
  }

  Future<String> _generateNextCustomerId() async {
    final counterRef = FirestoreService.instance
        .collection('counters')
        .doc('customerId');
    return FirestoreService.instance.runTransaction((transaction) async {
      final snapshot = await transaction.get(counterRef);
      int lastId = 0;
      if (snapshot.exists &&
          snapshot.data() != null &&
          snapshot.data()!['lastId'] != null) {
        lastId = snapshot.data()!['lastId'] as int;
      } else {
        // Scan fallback if counter doc is fresh
        final customersSnapshot = await FirestoreService.instance
            .collection('customers')
            .get();
        final loginSnapshot = await FirestoreService.instance
            .collection('CustomerLogindetails')
            .get();
        final RegExp cPattern = RegExp(r'^C(\d+)$');
        int highest = 0;

        for (var doc in customersSnapshot.docs) {
          final id = doc.data()['id']?.toString() ?? '';
          final match = cPattern.firstMatch(id);
          if (match != null) {
            final num = int.tryParse(match.group(1)!);
            if (num != null && num > highest) highest = num;
          }
        }
        for (var doc in loginSnapshot.docs) {
          final id = doc.data()['id']?.toString() ?? '';
          final match = cPattern.firstMatch(id);
          if (match != null) {
            final num = int.tryParse(match.group(1)!);
            if (num != null && num > highest) highest = num;
          }
        }
        lastId = highest;
      }

      final nextId = lastId + 1;
      transaction.set(counterRef, {'lastId': nextId}, SetOptions(merge: true));
      return 'C${nextId.toString().padLeft(4, '0')}';
    });
  }

  Future<String> _generateNextServiceTicketId() async {
    final counterRef = FirestoreService.instance
        .collection('counters')
        .doc('serviceTicketId');
    return FirestoreService.instance.runTransaction((transaction) async {
      final snapshot = await transaction.get(counterRef);
      int lastId = 0;
      if (snapshot.exists &&
          snapshot.data() != null &&
          snapshot.data()!['lastId'] != null) {
        lastId = snapshot.data()!['lastId'] as int;
      } else {
        final adminSnapshot = await FirestoreService.instance
            .collection('Admin_ticket_entry')
            .get();
        final RegExp sPattern = RegExp(r'^S(\d+)$');
        int highest = 0;
        for (var doc in adminSnapshot.docs) {
          final bookingId = doc.data()['bookingId']?.toString() ?? '';
          final match = sPattern.firstMatch(bookingId);
          if (match != null) {
            final num = int.tryParse(match.group(1)!);
            if (num != null && num > highest) highest = num;
          }
        }
        lastId = highest;
      }
      final nextId = lastId + 1;
      transaction.set(counterRef, {'lastId': nextId}, SetOptions(merge: true));
      return 'S${nextId.toString().padLeft(4, '0')}';
    });
  }

  Future<String> _generateNextDeliveryTicketId() async {
    final counterRef = FirestoreService.instance
        .collection('counters')
        .doc('deliveryTicketId');
    return FirestoreService.instance.runTransaction((transaction) async {
      final snapshot = await transaction.get(counterRef);
      int lastId = 0;
      if (snapshot.exists &&
          snapshot.data() != null &&
          snapshot.data()!['lastId'] != null) {
        lastId = snapshot.data()!['lastId'] as int;
      } else {
        final adminSnapshot = await FirestoreService.instance
            .collection('Admin_ticket_entry')
            .get();
        final RegExp dPattern = RegExp(r'^D(\d+)$');
        int highest = 0;
        for (var doc in adminSnapshot.docs) {
          final bookingId = doc.data()['bookingId']?.toString() ?? '';
          final match = dPattern.firstMatch(bookingId);
          if (match != null) {
            final num = int.tryParse(match.group(1)!);
            if (num != null && num > highest) highest = num;
          }
        }
        lastId = highest;
      }
      final nextId = lastId + 1;
      transaction.set(counterRef, {'lastId': nextId}, SetOptions(merge: true));
      return 'D${nextId.toString().padLeft(4, '0')}';
    });
  }

  // --- EXISTING CUSTOMER SEARCH ---

  Future<void> _searchExistingCustomers(String query) async {
    if (query.trim().isEmpty) {
      setState(() {
        _searchResults = [];
      });
      return;
    }

    setState(() {
      _isSearchingCustomers = true;
    });

    final cleanQuery = query.trim().toLowerCase();
    final List<Map<String, dynamic>> results = [];
    final Set<String> seenIds = {};

    try {
      // 1. Search customers collection
      final customersSnap = await FirestoreService.instance
          .collection('customers')
          .get();
      for (var doc in customersSnap.docs) {
        final data = doc.data();
        final id = (data['id'] ?? doc.id).toString();
        final name = (data['customerName'] ?? '').toString();
        final mobile = (data['mobileNumber'] ?? '').toString();
        final address = (data['address'] ?? '').toString();

        if (id.toLowerCase().contains(cleanQuery) ||
            name.toLowerCase().contains(cleanQuery) ||
            mobile.toLowerCase().contains(cleanQuery)) {
          if (!seenIds.contains(id)) {
            seenIds.add(id);
            results.add({
              'id': id,
              'customerName': name,
              'mobileNumber': mobile,
              'address': address,
              'source': 'Customers',
            });
          }
        }
      }

      // 2. Search CustomerLogindetails collection
      final loginSnap = await FirestoreService.instance
          .collection('CustomerLogindetails')
          .get();
      for (var doc in loginSnap.docs) {
        final data = doc.data();
        final id = (data['id'] ?? doc.id).toString();
        final name = (data['name'] ?? '').toString();
        final mobile = (data['phonenumber'] ?? '').toString();
        final address = (data['address'] ?? '').toString();

        if (id.toLowerCase().contains(cleanQuery) ||
            name.toLowerCase().contains(cleanQuery) ||
            mobile.toLowerCase().contains(cleanQuery)) {
          if (!seenIds.contains(id)) {
            seenIds.add(id);
            results.add({
              'id': id,
              'customerName': name,
              'mobileNumber': mobile,
              'address': address,
              'source': 'Login Details',
            });
          }
        }
      }

      // 3. Search AMC_user collection
      final amcSnap = await FirestoreService.instance
          .collection('AMC_user')
          .get();
      for (var doc in amcSnap.docs) {
        final data = doc.data();
        final id = (data['Id'] ?? doc.id).toString();
        final name = (data['name'] ?? '').toString();
        final mobile = (data['Phone Number'] ?? '').toString();
        final address = (data['address'] ?? '').toString();

        if (id.toLowerCase().contains(cleanQuery) ||
            name.toLowerCase().contains(cleanQuery) ||
            mobile.toLowerCase().contains(cleanQuery)) {
          if (!seenIds.contains(id)) {
            seenIds.add(id);
            results.add({
              'id': id,
              'customerName': name,
              'mobileNumber': mobile,
              'address': address,
              'source': 'AMC User',
            });
          }
        }
      }

      setState(() {
        _searchResults = results;
      });
    } catch (e) {
      print('Error searching customers: $e');
    } finally {
      setState(() {
        _isSearchingCustomers = false;
      });
    }
  }

  Future<String?> _checkMobileNumberExists(String mobileNumber) async {
    if (mobileNumber.isEmpty || mobileNumber.length != 10) {
      return null;
    }
    setState(() {
      _isCheckingMobileNumber = true;
      _mobileNumberError = '';
    });

    try {
      final customersSnapshot = await FirestoreService.instance
          .collection('customers')
          .where('mobileNumber', isEqualTo: mobileNumber)
          .limit(1)
          .get();
      if (customersSnapshot.docs.isNotEmpty) {
        return 'Mobile number already registered in customer database';
      }

      final customerLoginSnapshot = await FirestoreService.instance
          .collection('CustomerLogindetails')
          .where('phonenumber', isEqualTo: mobileNumber)
          .limit(1)
          .get();
      if (customerLoginSnapshot.docs.isNotEmpty) {
        return 'Mobile number already registered in customer login details';
      }

      return null;
    } catch (e) {
      return 'Error verifying mobile number availability';
    } finally {
      setState(() {
        _isCheckingMobileNumber = false;
      });
    }
  }

  Future<void> _fetchDeviceTypes() async {
    if (mounted) setState(() => _isDeviceTypesLoading = true);
    try {
      final types = await BrandModelBackend().fetchAllDeviceTypes();
      if (mounted) {
        setState(() {
          deviceTypes = types.isNotEmpty ? types : ['Others'];
          if (deviceType.isNotEmpty && !deviceTypes.contains(deviceType)) {
            if (deviceType != 'Others') {
              deviceTypes.insert(deviceTypes.length - 1, deviceType);
            }
          }
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => deviceTypes = ['Others']);
      }
    } finally {
      if (mounted) {
        setState(() => _isDeviceTypesLoading = false);
      }
    }
  }

  Future<void> _fetchGlobalDeviceBrands([String? forDeviceType]) async {
    if (mounted) setState(() => _isDeviceBrandsLoading = true);
    try {
      final brands = await BrandModelBackend().fetchAllDeviceBrands(
        forDeviceType,
      );
      if (mounted) {
        setState(() {
          deviceBrands = brands.isNotEmpty ? brands : ['Others'];
          if (deviceBrand.isNotEmpty && !deviceBrands.contains(deviceBrand)) {
            if (deviceBrand != 'Others') {
              deviceBrands.insert(deviceBrands.length - 1, deviceBrand);
            }
          }
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => deviceBrands = ['Others']);
      }
    } finally {
      if (mounted) {
        setState(() => _isDeviceBrandsLoading = false);
      }
    }
  }

  Future<void> _fetchRegisteredStaff() async {
    setState(() => _isLoadingStaff = true);
    try {
      final snapshot = await FirestoreService.instance
          .collection('EngineerLogin')
          .get();

      final staff = <Map<String, dynamic>>[];
      for (var doc in snapshot.docs) {
        final data = doc.data();
        final username = (data['Username'] ?? '').toString().trim();
        // Prevent assigning invalid or inactive users
        final isActive =
            data['isActive'] != false && data['status'] != 'inactive';
        if (username.isNotEmpty && isActive) {
          staff.add({
            'id': doc.id,
            'username': username,
            'email': (data['Email'] ?? '').toString(),
            'phone': (data['Phone'] ?? '').toString(),
            'specialization': (data['Specialization'] ?? '').toString(),
          });
        }
      }

      staff.sort(
        (a, b) => (a['username'] as String).toLowerCase().compareTo(
          (b['username'] as String).toLowerCase(),
        ),
      );

      setState(() {
        _registeredStaff = staff;
      });
    } catch (e) {
      debugPrint('Error fetching registered staff from EngineerLogin: $e');
    } finally {
      if (mounted) {
        setState(() => _isLoadingStaff = false);
      }
    }
  }

  bool _isSameStaffMember({
    String? nameA,
    String? idA,
    String? nameB,
    String? idB,
  }) {
    final cleanIdA = (idA ?? '').trim();
    final cleanIdB = (idB ?? '').trim();
    if (cleanIdA.isNotEmpty && cleanIdB.isNotEmpty && cleanIdA == cleanIdB) {
      return true;
    }
    final cleanNameA = (nameA ?? '').trim().toLowerCase();
    final cleanNameB = (nameB ?? '').trim().toLowerCase();
    return cleanNameA.isNotEmpty &&
        cleanNameB.isNotEmpty &&
        cleanNameA == cleanNameB;
  }

  bool get _hasDuplicateEngineerAndHelper => _isSameStaffMember(
    nameA: _selectedEngineer,
    idA: _selectedEngineerId,
    nameB: _selectedHelper,
    idB: _selectedHelperId,
  );

  // --- SUBMIT FINAL TICKET TRANSACTION ---

  Future<void> _handleFinalTicketCreation() async {
    if (_hasDuplicateEngineerAndHelper) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Primary Engineer and Helper cannot be the same engineer.',
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return;
    }
    setState(() {
      _isSubmitting = true;
    });

    try {
      String customerIdToUse = _customerIdController.text.trim();

      // If New Customer, generate ID and persist customer record to Firestore now
      if (_customerType == 'new') {
        if (customerIdToUse.isEmpty) {
          customerIdToUse = await _generateNextCustomerId();
          _customerIdController.text = customerIdToUse;
        }

        final custData = {
          'id': customerIdToUse,
          'customerName': _customerNameController.text.trim(),
          'mobileNumber': _mobileNumberController.text.trim(),
          'address': _addressController.text.trim(),
          'timestamp': Timestamp.now(),
          'createdAt': FieldValue.serverTimestamp(),
        };

        await FirestoreService.instance
            .collection('customers')
            .doc(customerIdToUse)
            .set(custData);

        _selectedCustomer = custData;
      } else {
        if (customerIdToUse.isEmpty) {
          customerIdToUse = (_selectedCustomer?['id'] ?? 'C0001')
              .toString()
              .trim();
        }
      }

      String generatedTicketId = '';
      if (jobType == 'Service') {
        generatedTicketId = await _generateNextServiceTicketId();
      } else {
        generatedTicketId = await _generateNextDeliveryTicketId();
      }

      final actualDeviceType = deviceType == 'Others'
          ? (_customDeviceTypeController.text.trim().isNotEmpty
                ? _customDeviceTypeController.text.trim()
                : 'Others')
          : deviceType;
      final actualDeviceBrand = deviceBrand == 'Others'
          ? (_customDeviceBrandController.text.trim().isNotEmpty
                ? _customDeviceBrandController.text.trim()
                : 'Others')
          : deviceBrand;

      final hasEngineer =
          _selectedEngineer != null && _selectedEngineer!.trim().isNotEmpty;
      final hasHelper =
          _selectedHelper != null && _selectedHelper!.trim().isNotEmpty;

      final assignedEngineerName = hasEngineer
          ? _selectedEngineer!.trim()
          : 'Not Assigned';
      final assignedStatus = (hasEngineer || hasHelper) ? 'Assigned' : 'Open';
      final engineerStatus = (hasEngineer || hasHelper)
          ? 'Assigned'
          : 'Not Assigned';
      final customerDisplayName = _customerNameController.text.trim().isNotEmpty
          ? _customerNameController.text.trim()
          : (_selectedCustomer?['customerName'] ?? 'Customer');

      final customerUid = (_selectedCustomer?['uid'] ??
              _selectedCustomer?['customerUid'] ??
              _selectedCustomer?['userId'] ??
              '')
          .toString()
          .trim();
      final issueDescriptionText = jobType == 'Delivery'
          ? _descriptionController.text.trim()
          : _messageController.text.trim();

      Map<String, dynamic> ticketData = {
        'id': customerIdToUse,
        'customerId': customerIdToUse,
        'customerid': customerIdToUse,
        if (customerUid.isNotEmpty) 'customerUid': customerUid,
        if (customerUid.isNotEmpty) 'uid': customerUid,
        'bookingId': generatedTicketId,
        'ticketId': generatedTicketId,
        'ticket_id': generatedTicketId,
        'ticketNumber': generatedTicketId,
        'customerName': customerDisplayName,
        'mobileNumber': _mobileNumberController.text.trim().isNotEmpty
            ? _mobileNumberController.text.trim()
            : (_selectedCustomer?['mobileNumber'] ?? ''),
        'address': _addressController.text.trim().isNotEmpty
            ? _addressController.text.trim()
            : (_selectedCustomer?['address'] ?? ''),
        'categoryName': widget.categoryName,
        'timestamp': Timestamp.now(),
        'createdAt': Timestamp.now(),
        'updatedAt': Timestamp.now(),
        'JobType': jobType,
        'jobType': jobType,
        'customerType': _customerType,
        'deviceType': actualDeviceType,
        'DeviceName': actualDeviceType,
        'deviceBrand': actualDeviceBrand,
        'deviceCondition': jobType == 'Service'
            ? _resolvedDeviceCondition
            : 'N/A',
        'message': issueDescriptionText,
        'issueDescription': issueDescriptionText,
        'adminStatus': assignedStatus,
        'customerStatus': 'Ticket Created',
        'engineerStatus': engineerStatus,
        'assignedEmployee': assignedEngineerName,
        'assignedEngineer': assignedEngineerName,
        'assignedEngineerId': _selectedEngineerId ?? '',
      };

      if (hasEngineer) {
        ticketData['AssignedTimestamp'] = FieldValue.serverTimestamp();
      }

      // Store Helper assignment separately without overwriting primary Engineer
      if (hasHelper) {
        final helperName = _selectedHelper!.trim();
        ticketData['helper'] = helperName;
        ticketData['helperName'] = helperName;
        ticketData['helperId'] = _selectedHelperId ?? '';
        ticketData['Helper1'] = helperName;
        final reason = _helperReasonController.text.trim();
        if (reason.isNotEmpty) {
          ticketData['Helper1_Reason'] = reason;
          ticketData['helperReason'] = reason;
        }
        ticketData['helpers'] = [helperName];
        ticketData['helperAssignedTimestamp'] = FieldValue.serverTimestamp();
      }

      // Store combined list for unified query support
      final assignedUsersList = <String>{
        if (hasEngineer) _selectedEngineer!.trim(),
        if (hasHelper) _selectedHelper!.trim(),
      }.toList();

      if (assignedUsersList.isNotEmpty) {
        ticketData['assignedUsers'] = assignedUsersList;
      }

      final assignedUserIdsList = <String>{
        if (hasEngineer &&
            (_selectedEngineerId != null && _selectedEngineerId!.isNotEmpty))
          _selectedEngineerId!.trim(),
        if (hasHelper &&
            (_selectedHelperId != null && _selectedHelperId!.isNotEmpty))
          _selectedHelperId!.trim(),
      }.toList();

      if (assignedUserIdsList.isNotEmpty) {
        ticketData['assignedUserIds'] = assignedUserIdsList;
      }

      String visitDateStr = '';
      String visitTimeStr = '';
      if (_expectedVisitDate != null && _expectedVisitTime != null) {
        visitDateStr = DateFormat('dd MMMM yyyy').format(_expectedVisitDate!);
        final dtTime = DateTime(
          _expectedVisitDate!.year,
          _expectedVisitDate!.month,
          _expectedVisitDate!.day,
          _expectedVisitTime!.hour,
          _expectedVisitTime!.minute,
        );
        visitTimeStr = DateFormat('h:mm a').format(dtTime);
        ticketData['expectedVisitDate'] = visitDateStr;
        ticketData['expectedVisitTime'] = visitTimeStr;
        ticketData['expectedVisitAt'] = Timestamp.fromDate(dtTime);
        ticketData['visitNotes'] = _visitNotesController.text.trim();
        ticketData['assignedAt'] = FieldValue.serverTimestamp();
        ticketData['assignmentNotificationStatus'] = {
          'lastNotifiedPrimary': hasEngineer ? _selectedEngineer!.trim() : '',
          'lastNotifiedHelper': hasHelper ? _selectedHelper!.trim() : '',
          'lastNotifiedVisitDate': visitDateStr,
          'lastNotifiedVisitTime': visitTimeStr,
          'lastNotifiedAt': FieldValue.serverTimestamp(),
        };
      }

      final bool canConfigureReminder =
          (_remindersAccess?.eligible ?? false) &&
          _configureReminderAfterCreate;
      final int reminderDaysBefore =
          int.tryParse(_reminderDaysBeforeController.text.trim()) ?? 0;
      DateTime? reminderScheduledAt;
      if (canConfigureReminder &&
          _reminderDate != null &&
          _reminderTime != null) {
        reminderScheduledAt = DateTime(
          _reminderDate!.year,
          _reminderDate!.month,
          _reminderDate!.day,
          _reminderTime!.hour,
          _reminderTime!.minute,
        );
        ticketData['reminderConfig'] = {
          'enabled': true,
          'reminderDate': DateFormat('yyyy-MM-dd').format(_reminderDate!),
          'reminderTime': DateFormat('h:mm a').format(reminderScheduledAt),
          'scheduledAt': Timestamp.fromDate(reminderScheduledAt),
          'priority': _reminderPriority,
          'notifyBeforeDays': reminderDaysBefore,
        };
      }

      // Save ticket to Admin_ticket_entry
      await FirestoreService.instance
          .collection('Admin_ticket_entry')
          .doc(generatedTicketId)
          .set(ticketData);

      try {
        await FirestoreService.instance
            .collection('Raised_tickets')
            .doc(generatedTicketId)
            .set(ticketData, SetOptions(merge: true));
      } catch (_) {}

      // If custom Device Type or Brand was entered via "Others", persist to backend device configuration
      if (deviceType == 'Others' || deviceBrand == 'Others') {
        try {
          await BrandModelBackend().saveCustomDeviceConfiguration(
            deviceType: actualDeviceType,
            deviceBrand: actualDeviceBrand,
          );
        } catch (e) {
          debugPrint('Error auto-configuring custom device/brand: $e');
        }
      }

      // Notifications:
      // 1. Primary Engineer Assignment Notification
      if (hasEngineer) {
        final visitScheduleText =
            (visitDateStr.isNotEmpty && visitTimeStr.isNotEmpty)
            ? ' Expected customer visit: $visitDateStr at $visitTimeStr.'
            : '';
        await NotificationService.sendNotificationToFirestore(
          audience: 'engineer',
          engineerName: _selectedEngineer!.trim(),
          type: 'new_assignment',
          bookingId: generatedTicketId,
          body:
              'Ticket $generatedTicketId has been assigned to you.$visitScheduleText',
          customerName: customerDisplayName,
          customerId: customerIdToUse,
          additionalData: {
            'eventId': 'assign_eng_${generatedTicketId}_${_selectedEngineer!.trim()}',
            'processed': false,
            'status': 'pending',
            'expectedVisitDate': visitDateStr,
            'expectedVisitTime': visitTimeStr,
            'visitNotes': _visitNotesController.text.trim(),
          },
          title: 'New Service Ticket Assigned',
        );

        // Customer Notification
        if (visitDateStr.isNotEmpty && visitTimeStr.isNotEmpty) {
          await NotificationService.sendNotificationToFirestore(
            audience: 'customer',
            customerId: customerIdToUse,
            bookingId: generatedTicketId,
            title: 'Engineer Assigned – Service Visit Scheduled',
            body:
                'Your service ticket $generatedTicketId has been assigned to Engineer ${_selectedEngineer!.trim()}. Our engineer is expected to visit you on $visitDateStr at $visitTimeStr for your service request.',
            customerName: customerDisplayName,
            engineerName: _selectedEngineer!.trim(),
            type: 'visit_scheduled',
            additionalData: {
              'eventId': 'visit_scheduled_$generatedTicketId',
              'expectedVisitDate': visitDateStr,
              'expectedVisitTime': visitTimeStr,
              'visitNotes': _visitNotesController.text.trim(),
              'primaryEngineer': _selectedEngineer!.trim(),
              'helperEngineer': hasHelper ? _selectedHelper!.trim() : '',
            },
          );
        }
      }

      // 2. Helper Notification (identifies ticket and communicates responsibility)
      // If the same person is selected as both Engineer and Helper, prevent duplicate notification
      if (hasHelper) {
        final isSamePerson =
            hasEngineer &&
            (_selectedEngineer!.trim().toLowerCase() ==
                _selectedHelper!.trim().toLowerCase());
        if (!isSamePerson) {
          final visitScheduleText =
              (visitDateStr.isNotEmpty && visitTimeStr.isNotEmpty)
              ? ' Expected customer visit: $visitDateStr at $visitTimeStr. Primary Engineer: ${_selectedEngineer!.trim()}.'
              : (hasEngineer
                    ? ' Primary Engineer: ${_selectedEngineer!.trim()}.'
                    : '');
          await NotificationService.sendNotificationToFirestore(
            audience: 'engineer',
            engineerName: _selectedHelper!.trim(),
            type: 'new_assignment',
            bookingId: generatedTicketId,
            body:
                'You have been assigned as a helper for ticket $generatedTicketId.$visitScheduleText',
            customerName: customerDisplayName,
            customerId: customerIdToUse,
            additionalData: {
              'eventId': 'assign_helper_${generatedTicketId}_${_selectedHelper!.trim()}',
              'processed': false,
              'status': 'pending',
              'role': 'helper',
              'isHelper': true,
              'helperReason': _helperReasonController.text.trim(),
              'expectedVisitDate': visitDateStr,
              'expectedVisitTime': visitTimeStr,
              'visitNotes': _visitNotesController.text.trim(),
              'primaryEngineer': hasEngineer ? _selectedEngineer!.trim() : '',
            },
            title: 'New Helper Assignment',
          );
        }
      }

      final rawCustType =
          (_selectedCustomer?['customerType'] ??
                  _selectedCustomer?['type'] ??
                  '')
              .toString()
              .toLowerCase();
      final isAmcCustomer =
          rawCustType.contains('amc') ||
          _selectedCustomer?['isAmc'] == true ||
          customerIdToUse.toUpperCase().contains('AMC');
      final createdContext = ReminderTicketContext(
        ticketId: generatedTicketId,
        customerId: customerIdToUse,
        customerType: isAmcCustomer ? 'amc' : 'normal',
        customerName: customerDisplayName,
        customerPhone: (ticketData['mobileNumber'] ?? '').toString().trim(),
        customerEmail:
            (_selectedCustomer?['email'] ??
                    _selectedCustomer?['emailAddress'] ??
                    '')
                .toString()
                .trim(),
        customerAddress: (ticketData['address'] ?? '').toString().trim(),
        jobType: jobType,
        deviceType: actualDeviceType,
        deviceBrand: actualDeviceBrand,
        issueDescription: issueDescriptionText,
        assignedEmployee: assignedEngineerName,
        assignedEngineerId: _selectedEngineerId ?? '',
      );

      setState(() {
        _createdTicketId = generatedTicketId;
        _createdCustomerId = customerIdToUse;
        _createdTicketContext = createdContext;
        _currentStep = 5; // Success step
      });

      if (canConfigureReminder && reminderScheduledAt != null) {
        try {
          final now = DateTime.now();
          final advanceAt = reminderScheduledAt.subtract(
            Duration(days: reminderDaysBefore),
          );
          final schedules = <ReminderScheduleEntry>[];
          if (reminderDaysBefore > 0 && advanceAt.isAfter(now)) {
            schedules.add(
              ReminderScheduleEntry(
                scheduleId: 'sched_advance_${now.millisecondsSinceEpoch}',
                scheduledAt: advanceAt,
                label:
                    '$reminderDaysBefore day(s) before • $_reminderPriority Priority',
              ),
            );
          }
          if (reminderScheduledAt.isAfter(now) || schedules.isEmpty) {
            schedules.add(
              ReminderScheduleEntry(
                scheduleId: 'sched_due_${now.millisecondsSinceEpoch}',
                scheduledAt: reminderScheduledAt,
                label: 'Scheduled Reminder • $_reminderPriority Priority',
              ),
            );
          }

          await ReminderService.instance.saveReminder(
            reminderTitle: '$jobType Ticket Reminder • $generatedTicketId',
            customerType: createdContext.customerType,
            customerId: createdContext.customerId,
            customerName: createdContext.customerName,
            customerPhone: createdContext.customerPhone,
            customerEmail: createdContext.customerEmail,
            mainCategory: 'service_renewal',
            subcategory: 'Other Recurring Service',
            itemName: '$actualDeviceBrand $actualDeviceType',
            referenceId: generatedTicketId,
            startDate: now,
            dueDate: reminderScheduledAt,
            categoryDetails: {
              'priority': _reminderPriority,
              'notifyBeforeDays': reminderDaysBefore,
              'reminderTime': DateFormat('h:mm a').format(reminderScheduledAt),
              'ticketId': generatedTicketId,
              'source': 'ticket_creation',
            },
            reminderSchedules: schedules,
            inAppChannel: true,
            emailChannel: createdContext.customerEmail.isNotEmpty,
            assignedStaffId: _selectedEngineerId ?? '',
            assignedStaffName: assignedEngineerName,
            notes:
                'Auto-created for $jobType Ticket $generatedTicketId (Priority: $_reminderPriority, Notify $reminderDaysBefore day(s) before).',
          );
        } catch (e) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  'Ticket created, but reminder could not be scheduled: $e',
                ),
                behavior: SnackBarBehavior.floating,
              ),
            );
          }
        }
      }
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to create ticket: $e'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      setState(() {
        _isSubmitting = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _currentStep == 0 || _currentStep >= 5,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (_currentStep > 0 && _currentStep < 5) {
          setState(() {
            _currentStep--;
          });
        }
      },
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        appBar: AppBar(
          backgroundColor: Colors.white,
          elevation: 0.5,
          leading: IconButton(
            icon: const Icon(
              Icons.arrow_back_rounded,
              color: Color(0xFF0F172A),
            ),
            onPressed: () {
              if (_currentStep > 0 && _currentStep < 5) {
                setState(() {
                  _currentStep--;
                });
              } else {
                Navigator.pop(context);
              }
            },
          ),
          title: const Text(
            'Create Ticket',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: Color(0xFF0F172A),
              letterSpacing: -0.3,
            ),
          ),
        ),
        body: SafeArea(
          child: ResponsiveWrapper(
            maxWidth: 960,
            child: Column(
              children: [
                if (_currentStep < 5) ...[
                  const SizedBox(height: 12),
                  _buildStepProgressBar(),
                  const SizedBox(height: 12),
                ],
                Expanded(
                  child: SingleChildScrollView(
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.all(20),
                    child: _buildCurrentStepContent(),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // --- STEP PROGRESS BAR ---

  Widget _buildStepProgressBar() {
    final primaryColor = Theme.of(context).primaryColor;
    final secondaryColor = Theme.of(context).colorScheme.secondary;
    const totalSteps = 5;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: primaryColor.withValues(alpha: 0.12)),
        boxShadow: [
          BoxShadow(
            color: primaryColor.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(end: _currentStep.toDouble()),
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeInOutCubic,
        builder: (context, animatedStep, _) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: List.generate(totalSteps * 2 - 1, (i) {
                  if (i.isOdd) {
                    final stepBefore = i ~/ 2;
                    final lineProgress = (animatedStep - stepBefore).clamp(0.0, 1.0);
                    return Expanded(
                      child: SizedBox(
                        height: 4,
                        child: Stack(
                          children: [
                            Container(color: const Color(0xFFE2E8F0)),
                            if (lineProgress > 0)
                              FractionallySizedBox(
                                widthFactor: lineProgress,
                                alignment: Alignment.centerLeft,
                                child: Container(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      colors: [primaryColor, secondaryColor],
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    );
                  }

                  final index = i ~/ 2;
                  final isActive = index == _currentStep;
                  final isCompleted = index < _currentStep;
                  final isReached = animatedStep >= index - 0.15;

                  return AnimatedScale(
                    scale: isActive ? 1.08 : 1.0,
                    duration: const Duration(milliseconds: 280),
                    curve: Curves.easeOutBack,
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 280),
                      curve: Curves.easeInOut,
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: isReached
                            ? LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [primaryColor, secondaryColor],
                              )
                            : null,
                        color: isReached ? null : const Color(0xFFF1F5F9),
                        border: Border.all(
                          color: isActive
                              ? primaryColor.withValues(alpha: 0.28)
                              : isCompleted
                              ? primaryColor.withValues(alpha: 0.15)
                              : const Color(0xFFE2E8F0),
                          width: isActive ? 3 : 1.5,
                        ),
                        boxShadow: isActive
                            ? [
                                BoxShadow(
                                  color: primaryColor.withValues(alpha: 0.25),
                                  blurRadius: 8,
                                  spreadRadius: 1,
                                ),
                              ]
                            : null,
                      ),
                      child: Center(
                        child: Text(
                          '${index + 1}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: isReached
                                ? Colors.white
                                : const Color(0xFF64748B),
                          ),
                        ),
                      ),
                    ),
                  );
                }),
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: List.generate(totalSteps, (index) {
                  final isActive = index == _currentStep;
                  final isCompleted = index < _currentStep;
                  return SizedBox(
                    width: 38,
                    child: AnimatedDefaultTextStyle(
                      duration: const Duration(milliseconds: 250),
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: isActive ? FontWeight.w800 : FontWeight.w600,
                        color: isActive
                            ? primaryColor
                            : isCompleted
                            ? primaryColor.withValues(alpha: 0.75)
                            : const Color(0xFF94A3B8),
                      ),
                      child: Text(
                        'Step ${index + 1}',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  );
                }),
              ),
            ],
          );
        },
      ),
    );
  }

  // --- CURRENT STEP SWITCHER ---

  Widget _buildCurrentStepContent() {
    switch (_currentStep) {
      case 0:
        return _buildStep0CustomerSelection();
      case 1:
        return _buildStep1TicketTypeSelection();
      case 2:
        return _buildStep2DetailsForm();
      case 3:
        return _buildStep3ReviewTicket();
      case 4:
        return _buildStep4ReviewSummary();
      case 5:
        return _buildStep4SuccessScreen();
      default:
        return _buildStep0CustomerSelection();
    }
  }

  // --- STEP 0: CUSTOMER SELECTION / REGISTRATION ---

  Widget _buildStep0CustomerSelection() {
    final primaryColor = Theme.of(context).primaryColor;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Customer Profile',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w900,
            color: Color(0xFF0F172A),
            letterSpacing: -0.4,
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'Is this ticket for a new or existing customer?',
          style: TextStyle(
            fontSize: 14,
            color: Color(0xFF64748B),
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 20),

        // Choice Tabs
        Row(
          children: [
            _buildChoiceCard(
              title: 'New Customer',
              subtitle: 'Register new profile',
              icon: Icons.person_add_rounded,
              isSelected: _customerType == 'new',
              onTap: () {
                setState(() {
                  _customerType = 'new';
                  _selectedCustomer = null;
                  _customerNameController.clear();
                  _mobileNumberController.clear();
                  _addressController.clear();
                  _customerIdController.clear();
                  _mobileNumberError = '';
                });
              },
            ),
            const SizedBox(width: 14),
            _buildChoiceCard(
              title: 'Existing Customer',
              subtitle: 'Search database',
              icon: Icons.search_rounded,
              isSelected: _customerType == 'existing',
              onTap: () {
                setState(() {
                  _customerType = 'existing';
                  _mobileNumberError = '';
                });
              },
            ),
          ],
        ),

        const SizedBox(height: 24),

        if (_customerType == 'new') ...[
          // New Customer Registration Form
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: const Color(0xFFE2E8F0)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.03),
                  blurRadius: 16,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: primaryColor.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        Icons.person_add_rounded,
                        color: primaryColor,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    const Text(
                      'Customer Registration',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                const Divider(color: Color(0xFFF1F5F9), height: 1),
                const SizedBox(height: 16),
                _buildTextField(
                  'Customer Name',
                  'Enter full customer name',
                  Icons.person_rounded,
                  _customerNameController,
                  required: true,
                ),
                const SizedBox(height: 16),
                _buildMobileNumberField(),
                const SizedBox(height: 16),
                _buildTextField(
                  'Customer Address',
                  'Enter complete location address',
                  Icons.location_on_rounded,
                  _addressController,
                  maxLines: 2,
                  required: true,
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _isSubmitting ? null : _handleNewCustomerSubmit,
              style: ElevatedButton.styleFrom(
                backgroundColor: primaryColor,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                elevation: 0,
              ),
              icon: _isSubmitting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        color: Colors.white,
                        strokeWidth: 2,
                      ),
                    )
                  : const Icon(
                      Icons.arrow_forward_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
              label: Text(
                _isSubmitting
                    ? 'Checking Details...'
                    : 'Continue to Ticket Type →',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ] else ...[
          // Existing Customer Search View
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: const Color(0xFFE2E8F0)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.03),
                  blurRadius: 16,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Search Customer Database',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _existingSearchController,
                  onChanged: (val) => _searchExistingCustomers(val),
                  decoration: InputDecoration(
                    hintText: 'Search by Customer ID, Name, or Mobile...',
                    hintStyle: const TextStyle(
                      color: Color(0xFF94A3B8),
                      fontSize: 13,
                    ),
                    filled: true,
                    fillColor: const Color(0xFFF8FAFC),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                    ),
                    prefixIcon: Icon(
                      Icons.search_rounded,
                      color: primaryColor,
                      size: 20,
                    ),
                    suffixIcon: _existingSearchController.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(
                              Icons.clear_rounded,
                              size: 18,
                              color: Color(0xFF94A3B8),
                            ),
                            onPressed: () {
                              _existingSearchController.clear();
                              _searchExistingCustomers('');
                            },
                          )
                        : null,
                  ),
                ),
                const SizedBox(height: 16),

                if (_isSearchingCustomers)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: CircularProgressIndicator(color: primaryColor),
                    ),
                  )
                else if (_searchResults.isNotEmpty) ...[
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 220),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: _searchResults.length,
                      separatorBuilder: (_, _) =>
                          const Divider(color: Color(0xFFF1F5F9), height: 1),
                      itemBuilder: (context, idx) {
                        final item = _searchResults[idx];
                        final isSel = _selectedCustomer?['id'] == item['id'];

                        return Material(
                          color: Colors.transparent,
                          child: ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 4,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            tileColor: isSel
                                ? primaryColor.withValues(alpha: 0.1)
                                : null,
                            leading: CircleAvatar(
                              backgroundColor: primaryColor.withValues(
                                alpha: 0.1,
                              ),
                              child: Icon(
                                Icons.person_rounded,
                                color: primaryColor,
                                size: 20,
                              ),
                            ),
                            title: Text(
                              item['customerName'],
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                              ),
                            ),
                            subtitle: Text(
                              'ID: ${item['id']} • Mobile: ${item['mobileNumber']}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF64748B),
                              ),
                            ),
                            trailing: isSel
                                ? Icon(
                                    Icons.check_circle_rounded,
                                    color: primaryColor,
                                  )
                                : const Icon(
                                    Icons.chevron_right_rounded,
                                    color: Color(0xFF94A3B8),
                                  ),
                            onTap: () {
                              setState(() {
                                _selectedCustomer = item;
                                _customerIdController.text = item['id'] ?? '';
                                _customerNameController.text =
                                    item['customerName'] ?? '';
                                _mobileNumberController.text =
                                    item['mobileNumber'] ?? '';
                                _addressController.text = item['address'] ?? '';
                              });
                            },
                          ),
                        );
                      },
                    ),
                  ),
                ] else if (_existingSearchController.text.isNotEmpty) ...[
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 20),
                    child: Center(
                      child: Text(
                        'No matching customer profiles found',
                        style: TextStyle(
                          color: Color(0xFF64748B),
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ],

                // Selected Customer Display Card
                if (_selectedCustomer != null) ...[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: primaryColor.withValues(alpha: 0.05),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: primaryColor.withValues(alpha: 0.3),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.check_circle_rounded,
                          color: primaryColor,
                          size: 24,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _selectedCustomer!['customerName'],
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 15,
                                  color: Color(0xFF0F172A),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Customer ID: ${_selectedCustomer!['id']} • Mobile: ${_selectedCustomer!['mobileNumber']}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF475569),
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),

          const SizedBox(height: 24),

          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _selectedCustomer != null
                  ? () {
                      setState(() {
                        _currentStep = 1;
                      });
                    }
                  : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: primaryColor,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                elevation: 0,
              ),
              icon: const Icon(
                Icons.arrow_forward_rounded,
                color: Colors.white,
                size: 20,
              ),
              label: const Text(
                'Continue to Ticket Type →',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _handleNewCustomerSubmit() async {
    if (_customerNameController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter customer name')),
      );
      return;
    }
    if (_mobileNumberController.text.trim().length != 10) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter a valid 10-digit mobile number'),
        ),
      );
      return;
    }
    if (_addressController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter customer address')),
      );
      return;
    }

    setState(() {
      _isSubmitting = true;
    });

    try {
      final mobileErr = await _checkMobileNumberExists(
        _mobileNumberController.text.trim(),
      );
      if (mobileErr != null) {
        setState(() {
          _mobileNumberError = mobileErr;
        });
        return;
      }

      // Store entered customer details in temporary state without persisting to Firestore yet
      final custData = {
        'id': '',
        'customerName': _customerNameController.text.trim(),
        'mobileNumber': _mobileNumberController.text.trim(),
        'address': _addressController.text.trim(),
      };

      setState(() {
        _selectedCustomer = custData;
        _currentStep = 1; // Ticket Type Selection
      });
    } catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error validating customer details: $e')),
      );
    } finally {
      setState(() {
        _isSubmitting = false;
      });
    }
  }

  // --- STEP 1: TICKET TYPE SELECTION ---

  Widget _buildStep1TicketTypeSelection() {
    final primaryColor = Theme.of(context).primaryColor;
    final secondaryColor = Theme.of(context).colorScheme.secondary;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Ticket Type Selection',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w900,
            color: Color(0xFF0F172A),
            letterSpacing: -0.4,
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'Choose how you want to handle this request',
          style: TextStyle(
            fontSize: 14,
            color: Color(0xFF64748B),
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 20),

        _buildTypeCard(
          type: 'Service',
          title: 'Service Ticket',
          subtitle: 'Repair, maintenance, diagnostics, and on-site service',
          icon: Icons.build_rounded,
          primaryColor: primaryColor,
          secondaryColor: secondaryColor,
          isSelected: jobType == 'Service',
          onTap: () {
            setState(() {
              jobType = 'Service';
            });
          },
        ),
        const SizedBox(height: 14),
        _buildTypeCard(
          type: 'Delivery',
          title: 'Delivery Ticket',
          subtitle: 'Dispatch, item delivery, and customer pickup requests',
          icon: Icons.local_shipping_rounded,
          primaryColor: primaryColor,
          secondaryColor: secondaryColor,
          isSelected: jobType == 'Delivery',
          onTap: () {
            setState(() {
              jobType = 'Delivery';
            });
          },
        ),

        const SizedBox(height: 28),

        Container(
          width: double.infinity,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [primaryColor, secondaryColor],
            ),
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: primaryColor.withValues(alpha: 0.25),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: ElevatedButton(
            onPressed: () {
              // Refresh dynamic device types and brands to reflect any recent admin configuration changes
              _fetchDeviceTypes();
              if (deviceType.isNotEmpty && deviceType != 'Others') {
                _fetchGlobalDeviceBrands(deviceType);
              } else {
                _fetchGlobalDeviceBrands();
              }
              setState(() {
                _currentStep = 2;
              });
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.transparent,
              shadowColor: Colors.transparent,
              padding: const EdgeInsets.symmetric(vertical: 16),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              elevation: 0,
            ),
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  'Continue to Ticket Details',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
                SizedBox(width: 8),
                Icon(
                  Icons.arrow_forward_rounded,
                  color: Colors.white,
                  size: 20,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTypeCard({
    required String type,
    required String title,
    required String subtitle,
    required IconData icon,
    required Color primaryColor,
    required Color secondaryColor,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: isSelected
              ? Color.alphaBlend(
                  primaryColor.withValues(alpha: 0.05),
                  Colors.white,
                )
              : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected ? primaryColor : const Color(0xFFE2E8F0),
            width: isSelected ? 2 : 1,
          ),
          boxShadow: [
            BoxShadow(
              color: isSelected
                  ? primaryColor.withValues(alpha: 0.14)
                  : Colors.black.withValues(alpha: 0.03),
              blurRadius: isSelected ? 16 : 8,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                gradient: isSelected
                    ? LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [primaryColor, secondaryColor],
                      )
                    : null,
                color: isSelected
                    ? null
                    : primaryColor.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Icon(
                icon,
                color: isSelected ? Colors.white : primaryColor,
                size: 26,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: isSelected
                          ? primaryColor
                          : const Color(0xFF0F172A),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: Color(0xFF64748B),
                      fontWeight: FontWeight.w500,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isSelected ? primaryColor : Colors.transparent,
                border: Border.all(
                  color: isSelected
                      ? primaryColor
                      : const Color(0xFFCBD5E1),
                  width: 2,
                ),
              ),
              child: isSelected
                  ? const Icon(
                      Icons.check_rounded,
                      color: Colors.white,
                      size: 15,
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }

  // --- STEP 2: TICKET DETAILS FORM ---

  Widget _buildStep2DetailsForm() {
    final primaryColor = Theme.of(context).primaryColor;

    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: jobType == 'Service'
                      ? primaryColor.withValues(alpha: 0.1)
                      : const Color(0xFF10B981).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  jobType == 'Service'
                      ? Icons.build_circle_rounded
                      : Icons.local_shipping_rounded,
                  color: jobType == 'Service'
                      ? primaryColor
                      : const Color(0xFF10B981),
                  size: 24,
                ),
              ),
              const SizedBox(width: 14),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$jobType Ticket Details',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w900,
                      color: Color(0xFF0F172A),
                      letterSpacing: -0.4,
                    ),
                  ),
                  const Text(
                    'Specify device & service requirements',
                    style: TextStyle(
                      fontSize: 13,
                      color: Color(0xFF64748B),
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 20),

          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: const Color(0xFFE2E8F0)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.03),
                  blurRadius: 16,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            padding: const EdgeInsets.all(20),
            child: Column(
              children: [
                if (_isDeviceTypesLoading)
                  Center(child: CircularProgressIndicator(color: primaryColor))
                else ...[
                  _buildDropdownField(
                    'Device Type',
                    deviceTypes,
                    Icons.devices_rounded,
                    (value) async {
                      setState(() {
                        deviceType = value ?? '';
                        if (deviceType != 'Others') {
                          _customDeviceTypeController.clear();
                        }
                      });
                      if (deviceType.isNotEmpty && deviceType != 'Others') {
                        await _fetchGlobalDeviceBrands(deviceType);
                      } else {
                        await _fetchGlobalDeviceBrands();
                      }
                    },
                    value: deviceType.isNotEmpty ? deviceType : null,
                  ),
                  if (deviceType == 'Others')
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: _buildTextField(
                        'Custom Device Type',
                        'Enter device type name',
                        Icons.devices_other_rounded,
                        _customDeviceTypeController,
                        required: true,
                      ),
                    ),
                ],
                const SizedBox(height: 16),
                if (_isDeviceBrandsLoading)
                  Center(child: CircularProgressIndicator(color: primaryColor))
                else ...[
                  _buildDropdownField(
                    'Device Brand',
                    deviceBrands.isNotEmpty ? deviceBrands : ['Others'],
                    Icons.branding_watermark_rounded,
                    (value) {
                      setState(() {
                        deviceBrand = value ?? '';
                        if (deviceBrand != 'Others') {
                          _customDeviceBrandController.clear();
                        }
                      });
                    },
                    value: deviceBrand.isNotEmpty ? deviceBrand : null,
                  ),
                  if (deviceBrand == 'Others')
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: _buildTextField(
                        'Custom Device Brand',
                        'Enter device brand name',
                        Icons.branding_watermark_rounded,
                        _customDeviceBrandController,
                        required: true,
                      ),
                    ),
                ],

                // Condition (Only shown for Service tickets)
                if (jobType == 'Service') ...[
                  const SizedBox(height: 16),
                  _buildDropdownField(
                    'Device Condition',
                    currentDeviceConditions,
                    Icons.build_rounded,
                    (value) {
                      setState(() {
                        deviceCondition = value ?? '';
                        if (deviceCondition != _customConditionOption) {
                          _customDeviceConditionController.clear();
                        }
                      });
                    },
                    value: deviceCondition.isNotEmpty ? deviceCondition : null,
                  ),
                  if (deviceCondition == _customConditionOption)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: _buildTextField(
                        'Custom Device Condition',
                        'Enter device condition',
                        Icons.build_circle_outlined,
                        _customDeviceConditionController,
                        required: true,
                      ),
                    ),
                ],

                const SizedBox(height: 16),
                if (jobType == 'Delivery') ...[
                  _buildTextField(
                    'Delivery Description',
                    'Enter delivery instructions and item details',
                    Icons.description_rounded,
                    _descriptionController,
                    maxLines: 3,
                    required: false,
                  ),
                ] else ...[
                  _buildTextField(
                    'Additional Message / Issue Details',
                    'Enter detailed description of the service issue',
                    Icons.message_rounded,
                    _messageController,
                    maxLines: 3,
                    required: false,
                  ),
                ],

                const SizedBox(height: 16),
                _buildTextField(
                  'Service Address',
                  'Enter complete location address',
                  Icons.location_on_rounded,
                  _addressController,
                  maxLines: 2,
                  required: true,
                ),
              ],
            ),
          ),

          const SizedBox(height: 24),

          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: () {
                if (_formKey.currentState!.validate()) {
                  if (deviceType.isEmpty) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Please select a Device Type'),
                      ),
                    );
                    return;
                  }
                  if (deviceType == 'Others' &&
                      _customDeviceTypeController.text.trim().isEmpty) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Please enter custom Device Type'),
                      ),
                    );
                    return;
                  }
                  if (deviceBrand.isEmpty) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Please select a Device Brand'),
                      ),
                    );
                    return;
                  }
                  if (deviceBrand == 'Others' &&
                      _customDeviceBrandController.text.trim().isEmpty) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Please enter custom Device Brand'),
                      ),
                    );
                    return;
                  }
                  if (jobType == 'Service' && deviceCondition.isEmpty) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Please select a Device Condition'),
                      ),
                    );
                    return;
                  }
                  if (jobType == 'Service' &&
                      deviceCondition == _customConditionOption &&
                      _customDeviceConditionController.text.trim().isEmpty) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Please enter custom Device Condition'),
                      ),
                    );
                    return;
                  }

                  setState(() {
                    _currentStep = 3; // Move to Review Step
                  });
                }
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: primaryColor,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
                elevation: 0,
              ),
              icon: const Icon(
                Icons.rate_review_rounded,
                color: Colors.white,
                size: 20,
              ),
              label: const Text(
                'Assign & Continue →',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // --- STEP 4: ASSIGN TECHNICIAN, HELPER & REMINDER ---

  Widget _buildStep3ReviewTicket() {
    final primaryColor = Theme.of(context).primaryColor;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Assign & Reminder',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w900,
            color: Color(0xFF0F172A),
            letterSpacing: -0.4,
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'Assign technician, helper, and configure reminder',
          style: TextStyle(
            fontSize: 14,
            color: Color(0xFF64748B),
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 20),

        // 1. Assign Technician
        _buildReviewCard(
          title: '1. Assign Technician',
          icon: Icons.engineering_rounded,
          children: [
            // Primary Engineer Assignment Section
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.badge_rounded, size: 16, color: primaryColor),
                    const SizedBox(width: 8),
                    const Text(
                      'Primary Engineer Assignment',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                _isLoadingStaff
                    ? const Padding(
                        padding: EdgeInsets.symmetric(vertical: 8),
                        child: Center(
                          child: SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        ),
                      )
                    : Container(
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: DropdownButtonFormField<String>(
                          initialValue: _selectedEngineer,
                          isExpanded: true,
                          decoration: InputDecoration(
                            border: InputBorder.none,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            prefixIcon: Icon(
                              Icons.person_outline_rounded,
                              color: primaryColor,
                              size: 20,
                            ),
                          ),
                          hint: const Text(
                            'Select Primary Engineer (Optional)',
                            style: TextStyle(
                              color: Color(0xFF94A3B8),
                              fontSize: 13,
                            ),
                          ),
                          dropdownColor: Colors.white,
                          icon: Icon(
                            Icons.keyboard_arrow_down_rounded,
                            color: primaryColor,
                          ),
                          items: [
                            const DropdownMenuItem<String>(
                              value: null,
                              child: Text(
                                'None / Unassigned',
                                style: TextStyle(
                                  fontSize: 13,
                                  color: Color(0xFF64748B),
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            ..._registeredStaff.map((staff) {
                              final name = staff['username'] as String;
                              final spec = staff['specialization'] as String;
                              return DropdownMenuItem<String>(
                                value: name,
                                child: Text(
                                  spec.isNotEmpty ? '$name ($spec)' : name,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF0F172A),
                                  ),
                                ),
                              );
                            }),
                          ],
                          onChanged: (val) {
                            setState(() {
                              _selectedEngineer = val;
                              if (val != null) {
                                final matched = _registeredStaff.firstWhere(
                                  (s) => s['username'] == val,
                                  orElse: () => {},
                                );
                                _selectedEngineerId = matched['id'] as String?;
                                if (_hasDuplicateEngineerAndHelper) {
                                  _selectedHelper = null;
                                  _selectedHelperId = null;
                                  _helperReasonController.clear();
                                }
                              } else {
                                _selectedEngineerId = null;
                              }
                            });
                          },
                        ),
                      ),
              ],
            ),

          ],
        ),

        const SizedBox(height: 14),

        // 2. Assign Helper
        Builder(
          builder: (context) {
            final eligibleHelpers = _registeredStaff
                .where(
                  (staff) => !_isSameStaffMember(
                    nameA: staff['username']?.toString(),
                    idA: staff['id']?.toString(),
                    nameB: _selectedEngineer,
                    idB: _selectedEngineerId,
                  ),
                )
                .toList();
            final effectiveSelectedHelper =
                (_selectedHelper != null &&
                    eligibleHelpers.any(
                      (s) => s['username'] == _selectedHelper,
                    ))
                ? _selectedHelper
                : null;

            return _buildReviewCard(
              title: '2. Assign Helper',
              icon: Icons.group_rounded,
              children: [
                // Helper Assignment Section
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.group_rounded, size: 16, color: primaryColor),
                        const SizedBox(width: 8),
                        const Text(
                          'Helper Assignment',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    _isLoadingStaff
                        ? const SizedBox.shrink()
                        : Container(
                            decoration: BoxDecoration(
                              color: const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: const Color(0xFFE2E8F0),
                              ),
                            ),
                            child: DropdownButtonFormField<String>(
                              key: ValueKey(
                                'helper_${_selectedEngineerId ?? ""}_${_selectedEngineer ?? ""}_${effectiveSelectedHelper ?? ""}',
                              ),
                              initialValue: effectiveSelectedHelper,
                              isExpanded: true,
                              decoration: InputDecoration(
                                border: InputBorder.none,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 12,
                                ),
                                prefixIcon: Icon(
                                  Icons.handshake_rounded,
                                  color: primaryColor,
                                  size: 20,
                                ),
                              ),
                              hint: const Text(
                                'Select Helper (Optional)',
                                style: TextStyle(
                                  color: Color(0xFF94A3B8),
                                  fontSize: 13,
                                ),
                              ),
                              dropdownColor: Colors.white,
                              icon: Icon(
                                Icons.keyboard_arrow_down_rounded,
                                color: primaryColor,
                              ),
                              items: [
                                const DropdownMenuItem<String>(
                                  value: null,
                                  child: Text(
                                    'None / No Helper',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: Color(0xFF64748B),
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                                ...eligibleHelpers.map((staff) {
                                  final name = staff['username'] as String;
                                  final spec = staff['specialization'] as String;
                                  return DropdownMenuItem<String>(
                                    value: name,
                                    child: Text(
                                      spec.isNotEmpty ? '$name ($spec)' : name,
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xFF0F172A),
                                      ),
                                    ),
                                  );
                                }),
                              ],
                              onChanged: (val) {
                                final matched = val != null
                                    ? eligibleHelpers.firstWhere(
                                        (s) => s['username'] == val,
                                        orElse: () => {},
                                      )
                                    : <String, dynamic>{};
                                final matchedId = matched['id'] as String?;
                                if (_isSameStaffMember(
                                  nameA: val,
                                  idA: matchedId,
                                  nameB: _selectedEngineer,
                                  idB: _selectedEngineerId,
                                )) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'Primary Engineer and Helper cannot be the same engineer.',
                                      ),
                                      behavior: SnackBarBehavior.floating,
                                    ),
                                  );
                                  setState(() {
                                    _selectedHelper = null;
                                    _selectedHelperId = null;
                                    _helperReasonController.clear();
                                  });
                                  return;
                                }
                                setState(() {
                                  _selectedHelper = val;
                                  if (val != null) {
                                    _selectedHelperId = matchedId;
                                  } else {
                                    _selectedHelperId = null;
                                    _helperReasonController.clear();
                                  }
                                });
                              },
                            ),
                          ),
                  ],
                ),

                if (effectiveSelectedHelper != null &&
                    effectiveSelectedHelper.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: _helperReasonController,
                    decoration: InputDecoration(
                      labelText: 'Helper Instructions / Reason (Optional)',
                      hintText: 'e.g. Assistance required with heavy equipment',
                      labelStyle: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF64748B),
                      ),
                      hintStyle: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF94A3B8),
                      ),
                      filled: true,
                      fillColor: const Color(0xFFF8FAFC),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: primaryColor, width: 2),
                      ),
                    ),
                  ),
                ],
              ],
            );
          },
        ),

        const SizedBox(height: 14),

        // 3. Reminder
        Builder(
          builder: (context) {
            final isRemindersEligible = _remindersAccess?.eligible ?? false;
            final isReminderEnabled =
                isRemindersEligible && _configureReminderAfterCreate;
            final lockReason =
                _remindersAccess?.reason ??
                'Reminders require an active Platinum subscription or 7-Day Free Trial.';

            return Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: isReminderEnabled
                      ? primaryColor.withValues(alpha: 0.45)
                      : const Color(0xFFE2E8F0),
                  width: isReminderEnabled ? 1.5 : 1,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.02),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  InkWell(
                    onTap: !isRemindersEligible
                        ? null
                        : () {
                            setState(() {
                              _configureReminderAfterCreate =
                                  !_configureReminderAfterCreate;
                              if (_configureReminderAfterCreate) {
                                _reminderDate ??= DateTime.now().add(
                                  const Duration(days: 7),
                                );
                                _reminderTime ??= const TimeOfDay(
                                  hour: 10,
                                  minute: 0,
                                );
                              }
                            });
                          },
                    borderRadius: BorderRadius.circular(12),
                    child: Row(
                      children: [
                        Icon(
                          isRemindersEligible
                              ? Icons.notifications_active_rounded
                              : Icons.lock_outline_rounded,
                          size: 18,
                          color: isRemindersEligible
                              ? primaryColor
                              : const Color(0xFF4F46E5),
                        ),
                        const SizedBox(width: 10),
                        const Expanded(
                          child: Text(
                            '3. Reminder',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                        ),
                        if (_isCheckingRemindersAccess)
                          const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        else if (!isRemindersEligible)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFEEF2FF),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: const Color(
                                  0xFF4F46E5,
                                ).withValues(alpha: 0.28),
                              ),
                            ),
                            child: const Text(
                              'Platinum Only',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF4F46E5),
                              ),
                            ),
                          )
                        else
                          Switch.adaptive(
                            value: _configureReminderAfterCreate,
                            activeThumbColor: primaryColor,
                            activeTrackColor: primaryColor.withValues(
                              alpha: 0.45,
                            ),
                            onChanged: (val) {
                              setState(() {
                                _configureReminderAfterCreate = val;
                                if (val) {
                                  _reminderDate ??= DateTime.now().add(
                                    const Duration(days: 7),
                                  );
                                  _reminderTime ??= const TimeOfDay(
                                    hour: 10,
                                    minute: 0,
                                  );
                                }
                              });
                            },
                          ),
                      ],
                    ),
                  ),
                  if (!_isCheckingRemindersAccess && !isRemindersEligible) ...[
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Text(
                        lockReason,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF64748B),
                          height: 1.4,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                  if (isReminderEnabled) ...[
                const SizedBox(height: 12),
                const Divider(color: Color(0xFFF1F5F9), height: 1),
                const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Reminder Date *',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        const SizedBox(height: 6),
                        InkWell(
                          onTap: () async {
                            final now = DateTime.now();
                            final picked = await showDatePicker(
                              context: context,
                              initialDate: _reminderDate ?? now,
                              firstDate: DateTime(now.year, now.month, now.day),
                              lastDate: now.add(const Duration(days: 1825)),
                            );
                            if (picked != null) {
                              setState(() => _reminderDate = picked);
                            }
                          },
                          borderRadius: BorderRadius.circular(14),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 13,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: _reminderDate != null
                                    ? primaryColor
                                    : const Color(0xFFE2E8F0),
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.calendar_today_rounded,
                                  size: 16,
                                  color: primaryColor,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _reminderDate != null
                                        ? DateFormat(
                                            'dd MMM yyyy',
                                          ).format(_reminderDate!)
                                        : 'Select Date',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: _reminderDate != null
                                          ? const Color(0xFF0F172A)
                                          : const Color(0xFF94A3B8),
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Reminder Time *',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        const SizedBox(height: 6),
                        InkWell(
                          onTap: () async {
                            final picked = await showTimePicker(
                              context: context,
                              initialTime:
                                  _reminderTime ??
                                  const TimeOfDay(hour: 10, minute: 0),
                            );
                            if (picked != null) {
                              setState(() => _reminderTime = picked);
                            }
                          },
                          borderRadius: BorderRadius.circular(14),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 13,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: _reminderTime != null
                                    ? primaryColor
                                    : const Color(0xFFE2E8F0),
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.schedule_rounded,
                                  size: 16,
                                  color: primaryColor,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _reminderTime != null
                                        ? _reminderTime!.format(context)
                                        : 'Select Time',
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: _reminderTime != null
                                          ? const Color(0xFF0F172A)
                                          : const Color(0xFF94A3B8),
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              const Text(
                'Priority',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF0F172A),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: ['High', 'Medium', 'Low'].map((level) {
                  final isSelected = _reminderPriority == level;
                  final Color badgeColor = level == 'High'
                      ? const Color(0xFFDC2626)
                      : level == 'Medium'
                      ? const Color(0xFFD97706)
                      : const Color(0xFF16A34A);
                  return Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(
                        right: level == 'Low' ? 0 : 8,
                      ),
                      child: InkWell(
                        onTap: () => setState(() => _reminderPriority = level),
                        borderRadius: BorderRadius.circular(12),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? badgeColor.withValues(alpha: 0.1)
                                : const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: isSelected
                                  ? badgeColor
                                  : const Color(0xFFE2E8F0),
                              width: isSelected ? 1.5 : 1,
                            ),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  color: badgeColor,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                level,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: isSelected
                                      ? FontWeight.w800
                                      : FontWeight.w600,
                                  color: isSelected
                                      ? badgeColor
                                      : const Color(0xFF475569),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),
              const Text(
                'Reminder Notification Before (Days)',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF0F172A),
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _reminderDaysBeforeController,
                keyboardType: const TextInputType.numberWithOptions(
                  signed: false,
                  decimal: false,
                ),
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF0F172A),
                ),
                decoration: InputDecoration(
                  hintText: 'e.g. 1',
                  hintStyle: const TextStyle(
                    fontSize: 13,
                    color: Color(0xFF94A3B8),
                    fontWeight: FontWeight.w500,
                  ),
                  suffixText: 'days before',
                  suffixStyle: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF64748B),
                  ),
                  prefixIcon: Icon(
                    Icons.notifications_paused_rounded,
                    color: primaryColor,
                    size: 20,
                  ),
                  suffixIcon: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Decrease days',
                        icon: Icon(
                          Icons.remove_circle_outline_rounded,
                          color: primaryColor,
                          size: 20,
                        ),
                        onPressed: () {
                          final current =
                              int.tryParse(
                                _reminderDaysBeforeController.text.trim(),
                              ) ??
                              0;
                          final next = current > 0 ? current - 1 : 0;
                          setState(() {
                            _reminderDaysBeforeController.text = '$next';
                          });
                        },
                      ),
                      IconButton(
                        tooltip: 'Increase days',
                        icon: Icon(
                          Icons.add_circle_outline_rounded,
                          color: primaryColor,
                          size: 20,
                        ),
                        onPressed: () {
                          final current =
                              int.tryParse(
                                _reminderDaysBeforeController.text.trim(),
                              ) ??
                              0;
                          setState(() {
                            _reminderDaysBeforeController.text =
                                '${current + 1}';
                          });
                        },
                      ),
                    ],
                  ),
                  filled: true,
                  fillColor: const Color(0xFFF8FAFC),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: primaryColor, width: 2),
                  ),
                ),
              ),
            ],
          ],
          ),
        );
          },
        ),

        const SizedBox(height: 24),

        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _isSubmitting
                    ? null
                    : () {
                        setState(() {
                          _currentStep = 2;
                        });
                      },
                style: OutlinedButton.styleFrom(
                  foregroundColor: primaryColor,
                  side: BorderSide(
                    color: primaryColor.withValues(alpha: 0.4),
                    width: 1.5,
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                icon: const Icon(Icons.arrow_back_rounded, size: 18),
                label: const Text(
                  'Back',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: ElevatedButton.icon(
                onPressed: () {
                  if (_hasDuplicateEngineerAndHelper) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Primary Engineer and Helper cannot be the same engineer.',
                        ),
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                    return;
                  }
                  if (_configureReminderAfterCreate) {
                    if (_reminderDate == null || _reminderTime == null) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Please select both Reminder Date and Reminder Time.',
                          ),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                      return;
                    }
                    final days = int.tryParse(
                      _reminderDaysBeforeController.text.trim(),
                    );
                    if (days == null || days < 0) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Please enter a valid number of days before reminder.',
                          ),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                      return;
                    }
                  }
                  if (_customerType == 'new') {
                    _fetchPreviewNextCustomerId();
                  }
                  setState(() {
                    _currentStep = 4;
                  });
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: primaryColor,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  elevation: 0,
                ),
                icon: const Icon(
                  Icons.fact_check_rounded,
                  color: Colors.white,
                  size: 20,
                ),
                label: const Text(
                  'Review Ticket →',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  // --- STEP 5: REVIEW TICKET ---

  Widget _buildStep4ReviewSummary() {
    final primaryColor = Theme.of(context).primaryColor;
    final custName = _customerNameController.text.isNotEmpty
        ? _customerNameController.text
        : (_selectedCustomer?['customerName'] ?? 'Customer');
    final custMobile = _mobileNumberController.text.isNotEmpty
        ? _mobileNumberController.text
        : (_selectedCustomer?['mobileNumber'] ?? '');
    final custId = _customerIdController.text.isNotEmpty
        ? _customerIdController.text
        : (_selectedCustomer?['id'] ?? '');

    final displayDeviceType = deviceType == 'Others'
        ? (_customDeviceTypeController.text.trim().isNotEmpty
              ? _customDeviceTypeController.text.trim()
              : 'Others')
        : deviceType;
    final displayDeviceBrand = deviceBrand == 'Others'
        ? (_customDeviceBrandController.text.trim().isNotEmpty
              ? _customDeviceBrandController.text.trim()
              : 'Others')
        : deviceBrand;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Review Ticket',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w900,
            color: Color(0xFF0F172A),
            letterSpacing: -0.4,
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'Verify all details before creating the ticket',
          style: TextStyle(
            fontSize: 14,
            color: Color(0xFF64748B),
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 20),

        _buildReviewCard(
          title: 'Customer Information',
          icon: Icons.person_rounded,
          children: [
            _buildReviewRow(
              'Customer ID',
              custId.isNotEmpty
                  ? custId
                  : (_customerType == 'new'
                        ? (_previewNextCustomerId ?? 'Loading...')
                        : 'N/A'),
              isHighlight: true,
            ),
            const Divider(color: Color(0xFFF1F5F9), height: 16),
            _buildReviewRow('Customer Name', custName),
            const Divider(color: Color(0xFFF1F5F9), height: 16),
            _buildReviewRow('Mobile Number', custMobile),
          ],
        ),

        const SizedBox(height: 14),

        _buildReviewCard(
          title: 'Ticket Specifications',
          icon: jobType == 'Service'
              ? Icons.build_circle_rounded
              : Icons.local_shipping_rounded,
          children: [
            _buildReviewRow('Ticket Type', jobType, isHighlight: true),
            const Divider(color: Color(0xFFF1F5F9), height: 16),
            _buildReviewRow('Device Type', displayDeviceType),
            const Divider(color: Color(0xFFF1F5F9), height: 16),
            _buildReviewRow('Device Brand', displayDeviceBrand),
            if (jobType == 'Service') ...[
              const Divider(color: Color(0xFFF1F5F9), height: 16),
              _buildReviewRow('Condition', _resolvedDeviceCondition),
              if (_messageController.text.isNotEmpty) ...[
                const Divider(color: Color(0xFFF1F5F9), height: 16),
                _buildReviewRow('Issue Details', _messageController.text),
              ],
            ],
            if (jobType == 'Delivery' &&
                _descriptionController.text.isNotEmpty) ...[
              const Divider(color: Color(0xFFF1F5F9), height: 16),
              _buildReviewRow(
                'Delivery Instructions',
                _descriptionController.text,
              ),
            ],
            const Divider(color: Color(0xFFF1F5F9), height: 16),
            _buildReviewRow('Service Address', _addressController.text),
          ],
        ),

        const SizedBox(height: 14),

        _buildReviewCard(
          title: 'Assignment & Reminder',
          icon: Icons.engineering_rounded,
          children: [
            _buildReviewRow(
              'Technician',
              _selectedEngineer != null && _selectedEngineer!.isNotEmpty
                  ? _selectedEngineer!
                  : 'Unassigned',
              isHighlight:
                  _selectedEngineer != null && _selectedEngineer!.isNotEmpty,
            ),
            const Divider(color: Color(0xFFF1F5F9), height: 16),
            _buildReviewRow(
              'Helper',
              _selectedHelper != null && _selectedHelper!.isNotEmpty
                  ? _selectedHelper!
                  : 'None',
            ),
            if (_selectedHelper != null &&
                _selectedHelper!.isNotEmpty &&
                _helperReasonController.text.trim().isNotEmpty) ...[
              const Divider(color: Color(0xFFF1F5F9), height: 16),
              _buildReviewRow(
                'Helper Note',
                _helperReasonController.text.trim(),
              ),
            ],
            const Divider(color: Color(0xFFF1F5F9), height: 16),
            _buildReviewRow(
              'Reminder Setup',
              _configureReminderAfterCreate ? 'Enabled' : 'Disabled',
              isHighlight: _configureReminderAfterCreate,
            ),
            if (_configureReminderAfterCreate) ...[
              if (_reminderDate != null) ...[
                const Divider(color: Color(0xFFF1F5F9), height: 16),
                _buildReviewRow(
                  'Reminder Date',
                  DateFormat('dd MMM yyyy').format(_reminderDate!),
                ),
              ],
              if (_reminderTime != null) ...[
                const Divider(color: Color(0xFFF1F5F9), height: 16),
                _buildReviewRow(
                  'Reminder Time',
                  _reminderTime!.format(context),
                ),
              ],
              const Divider(color: Color(0xFFF1F5F9), height: 16),
              _buildReviewRow(
                'Priority',
                _reminderPriority,
                isHighlight: true,
              ),
              const Divider(color: Color(0xFFF1F5F9), height: 16),
              _buildReviewRow(
                'Notify Before',
                '${int.tryParse(_reminderDaysBeforeController.text.trim()) ?? 0} day(s) before',
              ),
            ],
          ],
        ),

        const SizedBox(height: 24),

        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _isSubmitting
                    ? null
                    : () {
                        setState(() {
                          _currentStep = 3;
                        });
                      },
                style: OutlinedButton.styleFrom(
                  foregroundColor: primaryColor,
                  side: BorderSide(
                    color: primaryColor.withValues(alpha: 0.4),
                    width: 1.5,
                  ),
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                icon: const Icon(Icons.arrow_back_rounded, size: 18),
                label: const Text(
                  'Back',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: ElevatedButton.icon(
                onPressed: _isSubmitting ? null : _handleFinalTicketCreation,
                style: ElevatedButton.styleFrom(
                  backgroundColor: primaryColor,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  elevation: 0,
                ),
                icon: _isSubmitting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2,
                        ),
                      )
                    : Icon(
                        jobType == 'Service'
                            ? Icons.check_circle_rounded
                            : Icons.local_shipping_rounded,
                        color: Colors.white,
                        size: 20,
                      ),
                label: Text(
                  _isSubmitting
                      ? 'Generating Ticket...'
                      : 'Create $jobType Ticket',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildReviewCard({
    required String title,
    required IconData icon,
    required List<Widget> children,
  }) {
    final primaryColor = Theme.of(context).primaryColor;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: primaryColor),
              const SizedBox(width: 10),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F172A),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Divider(color: Color(0xFFF1F5F9), height: 1),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    );
  }

  Widget _buildReviewRow(
    String label,
    String value, {
    bool isHighlight = false,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 120,
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 13,
              color: Color(0xFF64748B),
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            value.isNotEmpty ? value : 'N/A',
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: isHighlight
                  ? Theme.of(context).primaryColor
                  : const Color(0xFF0F172A),
            ),
          ),
        ),
      ],
    );
  }

  // --- STEP 4: SUCCESS CONFIRMATION SCREEN ---

  Widget _buildStep4SuccessScreen() {
    final primaryColor = Theme.of(context).primaryColor;

    return Center(
      child: Container(
        width: double.infinity,
        constraints: const BoxConstraints(maxWidth: 420),
        padding: const EdgeInsets.all(28),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: const Color(0xFFE2E8F0)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.08),
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Checkmark Badge
            Container(
              width: 80,
              height: 80,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF22C55E), Color(0xFF16A34A)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF22C55E).withValues(alpha: 0.35),
                    blurRadius: 20,
                    offset: const Offset(0, 8),
                  ),
                ],
              ),
              child: const Icon(
                Icons.check_rounded,
                color: Colors.white,
                size: 48,
              ),
            ),
            const SizedBox(height: 20),

            Text(
              '✓ $jobType Ticket Created',
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w900,
                color: Color(0xFF0F172A),
                letterSpacing: -0.4,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'The ticket has been logged into the workspace database.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                color: Color(0xFF64748B),
                height: 1.4,
              ),
            ),

            const SizedBox(height: 24),

            // Summary IDs Box
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Ticket Number',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF64748B),
                        ),
                      ),
                      Text(
                        _createdTicketId,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w900,
                          color: jobType == 'Service'
                              ? primaryColor
                              : const Color(0xFF10B981),
                          letterSpacing: 0.5,
                        ),
                      ),
                    ],
                  ),
                  const Divider(color: Color(0xFFE2E8F0), height: 20),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Customer ID',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF64748B),
                        ),
                      ),
                      Text(
                        _createdCustomerId,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                    ],
                  ),
                  if (_selectedEngineer != null &&
                      _selectedEngineer!.isNotEmpty) ...[
                    const Divider(color: Color(0xFFE2E8F0), height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Primary Engineer',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF64748B),
                          ),
                        ),
                        Text(
                          _selectedEngineer!,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (_selectedHelper != null &&
                      _selectedHelper!.isNotEmpty) ...[
                    const Divider(color: Color(0xFFE2E8F0), height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Assigned Helper',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF64748B),
                          ),
                        ),
                        Text(
                          _selectedHelper!,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (_expectedVisitDate != null &&
                      _expectedVisitTime != null) ...[
                    const Divider(color: Color(0xFFE2E8F0), height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Expected Visit',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF64748B),
                          ),
                        ),
                        Text(
                          '${DateFormat('dd MMM yyyy').format(_expectedVisitDate!)} at ${_expectedVisitTime!.format(context)}',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),

            const SizedBox(height: 24),

            Row(
              children: [
                Expanded(
                  child: ElevatedButton(
                    onPressed: () {
                      Navigator.pop(context);
                      if (jobType == 'Service') {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) =>
                                AdminPage_CusDetails(statusFilter: ""),
                          ),
                        );
                      } else {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) =>
                                AdminDeliveryTickets(statusFilter: ""),
                          ),
                        );
                      }
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0F172A),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      elevation: 0,
                    ),
                    child: const Text(
                      'View Ticket',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () {
                      Navigator.pop(context);
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: primaryColor,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      elevation: 0,
                    ),
                    child: const Text(
                      'Done',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // --- REUSABLE UI HELPERS ---

  Widget _buildChoiceCard({
    required String title,
    required String subtitle,
    required IconData icon,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    final primaryColor = Theme.of(context).primaryColor;

    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: isSelected
                ? primaryColor.withValues(alpha: 0.08)
                : Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isSelected ? primaryColor : const Color(0xFFE2E8F0),
              width: isSelected ? 2 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                icon,
                color: isSelected ? primaryColor : const Color(0xFF64748B),
                size: 24,
              ),
              const SizedBox(height: 10),
              Text(
                title,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: isSelected ? primaryColor : const Color(0xFF0F172A),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTextField(
    String label,
    String hint,
    IconData icon,
    TextEditingController controller, {
    int maxLines = 1,
    bool required = true,
  }) {
    final primaryColor = Theme.of(context).primaryColor;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        RichText(
          text: TextSpan(
            children: [
              TextSpan(
                text: label,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF0F172A),
                ),
              ),
              if (required)
                const TextSpan(
                  text: ' *',
                  style: TextStyle(
                    color: Colors.red,
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        TextFormField(
          controller: controller,
          maxLines: maxLines,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: Color(0xFF0F172A),
          ),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: const TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
            filled: true,
            fillColor: const Color(0xFFF8FAFC),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide(color: primaryColor, width: 2),
            ),
            contentPadding: const EdgeInsets.symmetric(
              vertical: 14,
              horizontal: 16,
            ),
            prefixIcon: Icon(icon, color: primaryColor, size: 20),
          ),
          validator: required
              ? (v) =>
                    v == null || v.trim().isEmpty ? '$label is required' : null
              : null,
        ),
      ],
    );
  }

  Widget _buildMobileNumberField() {
    final primaryColor = Theme.of(context).primaryColor;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        RichText(
          text: TextSpan(
            children: [
              const TextSpan(
                text: 'Mobile Number',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF0F172A),
                ),
              ),
              const TextSpan(
                text: ' *',
                style: TextStyle(
                  color: Colors.red,
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        TextFormField(
          controller: _mobileNumberController,
          focusNode: _mobileNumberFocusNode,
          keyboardType: TextInputType.phone,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: Color(0xFF0F172A),
          ),
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(10),
          ],
          decoration: InputDecoration(
            hintText: 'Enter 10-digit mobile number',
            hintStyle: const TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
            filled: true,
            fillColor: const Color(0xFFF8FAFC),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide(
                color: _mobileNumberError.isNotEmpty
                    ? Colors.red.shade400
                    : const Color(0xFFE2E8F0),
              ),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide(color: primaryColor, width: 2),
            ),
            contentPadding: const EdgeInsets.symmetric(
              vertical: 14,
              horizontal: 16,
            ),
            prefixIcon: Icon(
              Icons.phone_android_rounded,
              color: primaryColor,
              size: 20,
            ),
            suffixIcon: _isCheckingMobileNumber
                ? const Padding(
                    padding: EdgeInsets.all(12),
                    child: SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : null,
          ),
          validator: (v) {
            if (v == null || v.trim().isEmpty)
              return 'Mobile number is required';
            if (v.trim().length != 10)
              return 'Enter a valid 10-digit mobile number';
            return null;
          },
        ),
        if (_mobileNumberError.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  color: Colors.red.shade400,
                  size: 14,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    _mobileNumberError,
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.red.shade600,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildDropdownField(
    String label,
    List<String> options,
    IconData icon,
    Function(String?) onChanged, {
    String? value,
    bool required = true,
  }) {
    final primaryColor = Theme.of(context).primaryColor;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        RichText(
          text: TextSpan(
            children: [
              TextSpan(
                text: label,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF0F172A),
                ),
              ),
              if (required)
                const TextSpan(
                  text: ' *',
                  style: TextStyle(
                    color: Colors.red,
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            color: const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: DropdownButtonFormField<String>(
            key: ValueKey('${label}_${value ?? ""}'),
            initialValue: (value != null && options.contains(value))
                ? value
                : null,
            isExpanded: true,
            decoration: InputDecoration(
              border: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(
                vertical: 12,
                horizontal: 16,
              ),
              prefixIcon: Icon(icon, color: primaryColor, size: 20),
            ),
            dropdownColor: Colors.white,
            icon: Icon(Icons.keyboard_arrow_down_rounded, color: primaryColor),
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: Color(0xFF0F172A),
            ),
            items: options.map((String val) {
              return DropdownMenuItem<String>(
                value: val,
                child: Text(
                  val,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF0F172A),
                  ),
                ),
              );
            }).toList(),
            onChanged: onChanged,
            validator: required
                ? (v) => v == null || v.isEmpty ? '$label is required' : null
                : null,
          ),
        ),
      ],
    );
  }
}
