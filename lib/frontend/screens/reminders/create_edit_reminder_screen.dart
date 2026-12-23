import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:subscription_rooks_app/frontend/screens/reminders/reminder_access_gate.dart';
import 'package:subscription_rooks_app/models/reminder_model.dart';
import 'package:subscription_rooks_app/services/reminder_service.dart';
import 'package:subscription_rooks_app/services/theme_service.dart';
import 'package:subscription_rooks_app/utils/responsive_wrapper.dart';

class CreateEditReminderScreen extends StatelessWidget {
  final ReminderRecord? existingReminder;
  final ReminderTicketContext? ticketContext;

  const CreateEditReminderScreen({
    super.key,
    this.existingReminder,
    this.ticketContext,
  });

  @override
  Widget build(BuildContext context) {
    final isEdit = existingReminder != null;
    return ReminderAccessGate(
      title: isEdit ? 'Edit Reminder' : 'Create Reminder',
      builder: (context, access, tenantId) {
        return _CreateEditReminderBody(
          tenantId: tenantId,
          access: access,
          existingReminder: existingReminder,
          ticketContext: ticketContext,
        );
      },
    );
  }
}

class _CreateEditReminderBody extends StatefulWidget {
  final String tenantId;
  final RemindersAccessResult access;
  final ReminderRecord? existingReminder;
  final ReminderTicketContext? ticketContext;

  const _CreateEditReminderBody({
    required this.tenantId,
    required this.access,
    this.existingReminder,
    this.ticketContext,
  });

  @override
  State<_CreateEditReminderBody> createState() =>
      _CreateEditReminderBodyState();
}

class _CreateEditReminderBodyState extends State<_CreateEditReminderBody> {
  final _formKey = GlobalKey<FormState>();

  // Step 1-2: Customer
  String _customerType = 'amc'; // 'amc' | 'normal' | 'new'
  List<ReminderCustomerOption> _customers = [];
  bool _loadingCustomers = true;
  ReminderCustomerOption? _selectedCustomer;

  // Inline New Customer Registration
  final _newCustomerFormKey = GlobalKey<FormState>();
  final _newCustomerNameController = TextEditingController();
  final _newCustomerMobileController = TextEditingController();
  final _newCustomerEmailController = TextEditingController();
  final _newCustomerAddressController = TextEditingController();
  String _newCustomerCategory = 'normal'; // 'amc' | 'normal'
  bool _isRegisteringCustomer = false;
  String? _newCustomerError;
  String? _justRegisteredCustomerBanner;

  // Step 3-4: Category & Subcategory (dynamic Firestore-backed)
  String _mainCategory = '';
  String _subcategory = '';
  List<ReminderMainCategoryOption> _mainCategories = [];
  List<ReminderSubcategoryOption> _subcategories = [];
  String? _selectedMainCategoryId;
  String? _selectedSubcategoryId;
  bool _loadingMainCategories = true;
  bool _loadingSubcategories = false;
  bool _isSavingCategory = false;
  bool _isSavingSubcategory = false;
  String? _categoryLoadError;

  // Common Fields
  final _titleController = TextEditingController();
  bool _titleManuallyEdited = false;
  final _itemNameController = TextEditingController();
  final _referenceIdController = TextEditingController();
  final _notesController = TextEditingController();

  // Existing Barcode / Asset Integration
  List<BarcodeAssetOption> _barcodeAssets = [];
  bool _loadingBarcodes = true;
  BarcodeAssetOption? _linkedBarcode;

  // Dates
  DateTime? _startDate;
  DateTime? _dueDate;
  DateTime? _licenseStartDate;
  DateTime? _lastMaintenanceDate;

  // Custom Reminder Schedules
  final List<ReminderScheduleEntry> _schedules = [];

  // Notification Channels
  bool _inAppChannel = true;
  bool _emailChannel = true;

  // Staff Assignment
  List<StaffMemberOption> _staff = [];
  bool _loadingStaff = true;
  StaffMemberOption? _assignedStaff;

  // Attachments
  final List<ReminderAttachment> _attachments = [];
  bool _isUploadingAttachment = false;

  // Category-specific controllers / dropdown state
  final _vendorController = TextEditingController();
  final _softwareVendorNameController = TextEditingController();
  final _softwareVendorPhoneController = TextEditingController();
  final _costController = TextEditingController();
  final _equipmentCoveredController = TextEditingController();
  final _contractNoController = TextEditingController();
  final _visitsIncludedController = TextEditingController();
  final _serviceScopeController = TextEditingController();
  final _issuingAuthorityController = TextEditingController();
  final _licenseHolderController = TextEditingController();
  final _licenseScopeController = TextEditingController();
  final _domainAssetController = TextEditingController();
  final _certSerialController = TextEditingController();
  final _installLocationController = TextEditingController();
  final _brandModelController = TextEditingController();
  final _serialNoController = TextEditingController();

  String _softwareProviderType = 'self'; // 'self' | 'vendor'
  String _frequency = 'Yearly';
  String _coverageType = 'Comprehensive';
  String _contractStatus = 'Active';
  String _serviceStatus = 'Active';
  String _maintenanceType = 'Preventive';

  bool _isSaving = false;
  String? _draftReminderId;

  bool get _isEditMode => widget.existingReminder != null;

  ReminderMainCategoryOption? get _selectedMainCategoryOption {
    final id = _selectedMainCategoryId;
    if (id == null || id.isEmpty) return null;
    for (final c in _mainCategories) {
      if (c.id == id) return c;
    }
    return null;
  }

  String get _selectedMainCategoryName =>
      _selectedMainCategoryOption?.name ?? '';

  ReminderSubcategoryOption? get _selectedSubcategoryOption {
    final id = _selectedSubcategoryId;
    if (id == null || id.isEmpty) return null;
    for (final s in _subcategories) {
      if (s.id == id) return s;
    }
    return null;
  }

  String get _selectedSubcategoryName =>
      _selectedSubcategoryOption?.name ?? _subcategory;

  ReminderCategoryMeta get _catMeta {
    final byKey = ReminderCategoryCatalog.byKey(_mainCategory);
    if (byKey != null) return byKey;
    final nameLower = _selectedMainCategoryName.trim().toLowerCase();
    if (nameLower.isNotEmpty) {
      for (final c in ReminderCategoryCatalog.categories) {
        if (c.label.toLowerCase() == nameLower) return c;
      }
    }
    return ReminderCategoryCatalog.categories.first;
  }

  @override
  void initState() {
    super.initState();
    _loadReferenceData();

    final ex = widget.existingReminder;
    if (ex != null) {
      _populateFromExisting(ex);
    } else {
      final now = DateTime.now();
      _startDate = DateTime(now.year, now.month, now.day);
      _dueDate = DateTime(now.year + 1, now.month, now.day);
      final tc = widget.ticketContext;
      if (tc != null) {
        _populateFromTicketContext(tc);
      }
    }

    _itemNameController.addListener(_autoSuggestTitle);
  }

  void _populateFromTicketContext(ReminderTicketContext tc) {
    _customerType = tc.normalizedCustomerType;
    if (tc.customerId.trim().isNotEmpty ||
        tc.customerName.trim().isNotEmpty ||
        tc.customerPhone.trim().isNotEmpty) {
      _selectedCustomer = ReminderCustomerOption(
        id: tc.customerId.trim(),
        name: tc.customerName.trim().isNotEmpty
            ? tc.customerName.trim()
            : (tc.customerId.trim().isNotEmpty
                  ? tc.customerId.trim()
                  : 'Customer'),
        phone: tc.customerPhone.trim(),
        email: tc.customerEmail.trim(),
        address: tc.customerAddress.trim(),
        customerType: tc.normalizedCustomerType,
      );
    }
    _mainCategory = tc.suggestedMainCategory;
    _subcategory = tc.suggestedSubcategory;
    if (_catMeta.startDateRequired && _startDate == null) {
      final now = DateTime.now();
      _startDate = DateTime(now.year, now.month, now.day);
    }
    if (_mainCategory != 'software_renewal') {
      _referenceIdController.text = tc.ticketId.trim();
    }
    _itemNameController.text = tc.suggestedItemName;
    if (_mainCategory == 'amc_renewal') {
      if (_equipmentCoveredController.text.trim().isEmpty &&
          tc.suggestedItemName.trim().isNotEmpty) {
        _equipmentCoveredController.text = tc.suggestedItemName.trim();
      }
      if (_contractNoController.text.trim().isEmpty &&
          tc.customerId.trim().isNotEmpty) {
        _contractNoController.text = tc.customerId.trim();
      }
    }
    if (tc.suggestedBrandModel.isNotEmpty) {
      _brandModelController.text = tc.suggestedBrandModel;
    }
    if (tc.suggestedNotes.isNotEmpty) {
      _notesController.text = tc.suggestedNotes;
    }
    _autoSuggestTitle();
  }

  void _populateFromExisting(ReminderRecord ex) {
    _customerType = ex.customerType;
    _selectedCustomer = ReminderCustomerOption(
      id: ex.customerId,
      name: ex.customerName,
      phone: ex.customerPhone,
      email: ex.customerEmail,
      address: '',
      customerType: ex.customerType,
    );
    _mainCategory = ex.mainCategory;
    _subcategory = ex.subcategory;
    _titleController.text = ex.reminderTitle;
    _titleManuallyEdited = ex.reminderTitle.isNotEmpty;
    _itemNameController.text = ex.itemName;
    if (ex.mainCategory != 'software_renewal') {
      _referenceIdController.text = ex.referenceId;
    }
    _notesController.text = ex.notes;
    _startDate = ex.startDate;
    _dueDate = ex.dueDate;
    _inAppChannel = ex.inAppChannel;
    _emailChannel = ex.emailChannel;
    _schedules.addAll(ex.reminderSchedules);
    _attachments.addAll(ex.attachments);

    if (ex.linkedBarcodeDocId.isNotEmpty || ex.linkedBarcode.isNotEmpty) {
      _linkedBarcode = BarcodeAssetOption(
        docId: ex.linkedBarcodeDocId,
        barcode: ex.linkedBarcode,
        productName: ex.itemName,
        brandName: '',
        modelNumber: '',
        serialNumber: '',
        customerId: ex.customerId,
        customerName: ex.customerName,
        customerPhone: ex.customerPhone,
      );
    }

    if (ex.assignedStaffName.isNotEmpty) {
      _assignedStaff = StaffMemberOption(
        id: ex.assignedStaffId,
        name: ex.assignedStaffName,
        roleLabel: '',
      );
    }

    final d = ex.categoryDetails;
    if (ex.mainCategory == 'software_renewal') {
      final rawProviderType = (d['providerType'] ?? '').toString().toLowerCase().trim();
      final existingVendorName = (d['vendorName'] ?? d['vendor'] ?? '').toString().trim();
      final existingVendorPhone = (d['vendorPhone'] ?? '').toString().trim();
      if (rawProviderType == 'vendor' ||
          existingVendorName.isNotEmpty ||
          existingVendorPhone.isNotEmpty) {
        _softwareProviderType = 'vendor';
        _softwareVendorNameController.text = existingVendorName;
        _softwareVendorPhoneController.text = existingVendorPhone;
      } else {
        _softwareProviderType = 'self';
      }
    } else {
      _vendorController.text = (d['vendor'] ?? d['serviceProvider'] ?? '').toString();
    }
    _costController.text = (d['cost'] ?? '').toString();
    _equipmentCoveredController.text = (d['equipmentCovered'] ?? '').toString();
    _contractNoController.text = (d['contractNumber'] ?? '').toString();
    _visitsIncludedController.text = (d['visitsIncluded'] ?? '').toString();
    _serviceScopeController.text = (d['serviceScope'] ?? '').toString();
    _issuingAuthorityController.text = (d['issuingAuthority'] ?? '').toString();
    _licenseHolderController.text = (d['licenseHolder'] ?? '').toString();
    _licenseScopeController.text = (d['licenseScope'] ?? '').toString();
    _domainAssetController.text = (d['domainAssetCovered'] ?? '').toString();
    _certSerialController.text = (d['certificateSerial'] ?? '').toString();
    _installLocationController.text = (d['location'] ?? '').toString();
    _brandModelController.text = (d['brandModel'] ?? '').toString();
    _serialNoController.text = (d['serialNumber'] ?? '').toString();

    String pickAllowed(dynamic raw, List<String> allowed, String fallback) {
      final v = raw?.toString().trim() ?? '';
      return allowed.contains(v) ? v : fallback;
    }

    _frequency = pickAllowed(
      d['frequency'],
      const ['Monthly', 'Quarterly', 'Half-yearly', 'Yearly', 'Custom'],
      _frequency,
    );
    _coverageType = pickAllowed(
      d['coverageType'],
      const ['Comprehensive', 'Non-comprehensive', 'Preventive-only', 'Custom'],
      _coverageType,
    );
    _contractStatus = pickAllowed(
      d['contractStatus'],
      const ['Active', 'Expired', 'Cancelled'],
      _contractStatus,
    );
    _serviceStatus = pickAllowed(
      d['serviceStatus'],
      const ['Active', 'Paused', 'Expired', 'Cancelled'],
      _serviceStatus,
    );
    _maintenanceType = pickAllowed(
      d['maintenanceType'],
      const ['Preventive', 'Calibration', 'Inspection', 'Filter / Part Replacement', 'Annual Servicing'],
      _maintenanceType,
    );
    _licenseStartDate = parseReminderTimestamp(d['licenseStartDate']);
    _lastMaintenanceDate = parseReminderTimestamp(d['lastMaintenanceDate']);
  }

  @override
  void dispose() {
    _itemNameController.removeListener(_autoSuggestTitle);
    _newCustomerNameController.dispose();
    _newCustomerMobileController.dispose();
    _newCustomerEmailController.dispose();
    _newCustomerAddressController.dispose();
    _titleController.dispose();
    _itemNameController.dispose();
    _referenceIdController.dispose();
    _notesController.dispose();
    _vendorController.dispose();
    _softwareVendorNameController.dispose();
    _softwareVendorPhoneController.dispose();
    _costController.dispose();
    _equipmentCoveredController.dispose();
    _contractNoController.dispose();
    _visitsIncludedController.dispose();
    _serviceScopeController.dispose();
    _issuingAuthorityController.dispose();
    _licenseHolderController.dispose();
    _licenseScopeController.dispose();
    _domainAssetController.dispose();
    _certSerialController.dispose();
    _installLocationController.dispose();
    _brandModelController.dispose();
    _serialNoController.dispose();
    super.dispose();
  }

  Future<void> _loadReferenceData() async {
    final customersFuture = ReminderService.instance.fetchAllCustomers(
      tenantId: widget.tenantId,
    );
    final barcodesFuture = ReminderService.instance.fetchBarcodeAssets(
      tenantId: widget.tenantId,
    );
    final staffFuture = ReminderService.instance.fetchOrganizationStaff(
      tenantId: widget.tenantId,
    );
    final mainCatsFuture = _loadMainCategories();

    final results = await Future.wait([
      customersFuture,
      barcodesFuture,
      staffFuture,
      mainCatsFuture,
    ]);
    if (!mounted) return;
    final loadedCustomers = results[0] as List<ReminderCustomerOption>;
    final loadedBarcodes = results[1] as List<BarcodeAssetOption>;
    final loadedStaff = results[2] as List<StaffMemberOption>;

    setState(() {
      _customers = loadedCustomers;
      _loadingCustomers = false;
      _barcodeAssets = loadedBarcodes;
      _loadingBarcodes = false;
      _staff = loadedStaff;
      _loadingStaff = false;

      if (widget.ticketContext != null && widget.existingReminder == null) {
        if (_selectedCustomer != null) {
          final targetId = _selectedCustomer!.id.toLowerCase();
          final targetPhoneRaw = _selectedCustomer!.phone.replaceAll(
            RegExp(r'\D'),
            '',
          );
          final targetPhoneLast10 = targetPhoneRaw.length >= 10
              ? targetPhoneRaw.substring(targetPhoneRaw.length - 10)
              : targetPhoneRaw;
          final preferredType = widget.ticketContext!.normalizedCustomerType;

          bool matchesCustomer(ReminderCustomerOption c) {
            final phoneDigits = c.phone.replaceAll(RegExp(r'\D'), '');
            final phoneLast10 = phoneDigits.length >= 10
                ? phoneDigits.substring(phoneDigits.length - 10)
                : phoneDigits;
            final idMatch =
                targetId.isNotEmpty && c.id.toLowerCase() == targetId;
            final phoneMatch =
                targetPhoneLast10.length >= 7 &&
                phoneLast10 == targetPhoneLast10;
            return idMatch || phoneMatch;
          }

          ReminderCustomerOption? matched;
          for (final c in loadedCustomers) {
            if (c.customerType == preferredType && matchesCustomer(c)) {
              matched = c;
              break;
            }
          }
          matched ??= loadedCustomers.cast<ReminderCustomerOption?>().firstWhere(
            (c) => c != null && matchesCustomer(c),
            orElse: () => null,
          );
          if (matched != null) {
            _selectedCustomer = matched;
            _customerType = matched.customerType;
            _autoSuggestTitle();
          }
        }
      }
      if (_isEditMode && _assignedStaff != null) {
        final staffId = _assignedStaff!.id.toLowerCase();
        final staffName = _assignedStaff!.name.toLowerCase();
        StaffMemberOption? matchedStaff;
        for (final s in loadedStaff) {
          final idMatch = staffId.isNotEmpty && s.id.toLowerCase() == staffId;
          final nameMatch =
              staffName.isNotEmpty && s.name.toLowerCase() == staffName;
          if (idMatch || nameMatch) {
            matchedStaff = s;
            break;
          }
        }
        _assignedStaff = matchedStaff;
      } else if (!_isEditMode) {
        _assignedStaff = null;
      }
    });
  }

  void _autoSuggestTitle() {
    if (_titleManuallyEdited) return;
    final cust = _selectedCustomer?.name.trim() ?? '';
    final item = _itemNameController.text.trim();
    if (cust.isNotEmpty && item.isNotEmpty) {
      _titleController.text = '$cust — $item';
    } else if (item.isNotEmpty) {
      _titleController.text = item;
    }
  }

  Future<void> _loadMainCategories() async {
    if (mounted) {
      setState(() {
        _loadingMainCategories = true;
        _categoryLoadError = null;
      });
    }
    try {
      final cats = await ReminderService.instance.fetchMainCategories(
        tenantId: widget.tenantId,
      );
      if (!mounted) return;

      ReminderMainCategoryOption? matched;
      final existing = widget.existingReminder;
      if (existing != null) {
        final targetId = existing.mainCategory.trim();
        final targetLabel = existing.mainCategoryLabel.trim().toLowerCase();
        for (final c in cats) {
          if (c.id == targetId ||
              (targetLabel.isNotEmpty &&
                  c.name.toLowerCase() == targetLabel)) {
            matched = c;
            break;
          }
        }
      } else if (_selectedMainCategoryId != null) {
        for (final c in cats) {
          if (c.id == _selectedMainCategoryId) {
            matched = c;
            break;
          }
        }
      } else if (widget.ticketContext != null) {
        final target = widget.ticketContext!.suggestedMainCategory;
        for (final c in cats) {
          if (c.id == target || c.name.toLowerCase() == target.toLowerCase()) {
            matched = c;
            break;
          }
        }
      }
      matched ??= cats.isNotEmpty ? cats.first : null;

      setState(() {
        _mainCategories = cats;
        _loadingMainCategories = false;
        _selectedMainCategoryId = matched?.id;
        _mainCategory = matched?.id ?? '';
      });

      if (matched != null) {
        await _loadSubcategoriesFor(
          matched.id,
          preselectName:
              existing?.subcategory ?? widget.ticketContext?.suggestedSubcategory,
        );
      } else {
        setState(() {
          _subcategories = [];
          _selectedSubcategoryId = null;
          _subcategory = '';
          _loadingSubcategories = false;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingMainCategories = false;
        _categoryLoadError = ReminderService.formatErrorMessage(
          e,
          fallback: 'Failed to load categories.',
        );
      });
    }
  }

  Future<void> _loadSubcategoriesFor(
    String mainCategoryId, {
    String? preselectName,
  }) async {
    final trimmedParentId = mainCategoryId.trim();
    if (trimmedParentId.isEmpty) {
      if (mounted) {
        setState(() {
          _subcategories = [];
          _selectedSubcategoryId = null;
          _subcategory = '';
          _loadingSubcategories = false;
        });
      }
      return;
    }

    if (mounted) {
      setState(() {
        _loadingSubcategories = true;
        _subcategories = [];
        _selectedSubcategoryId = null;
        _subcategory = '';
      });
    }

    try {
      final subs = await ReminderService.instance.fetchSubcategories(
        mainCategoryId: trimmedParentId,
        tenantId: widget.tenantId,
      );
      if (!mounted) return;

      ReminderSubcategoryOption? matched;
      if (preselectName != null && preselectName.trim().isNotEmpty) {
        final target = preselectName.trim().toLowerCase();
        for (final s in subs) {
          if (s.id == preselectName.trim() ||
              s.name.toLowerCase() == target) {
            matched = s;
            break;
          }
        }
      }
      matched ??= subs.isNotEmpty ? subs.first : null;

      setState(() {
        _subcategories = subs;
        _loadingSubcategories = false;
        _selectedSubcategoryId = matched?.id;
        _subcategory = matched?.name ?? '';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingSubcategories = false);
      _showSnack(
        ReminderService.formatErrorMessage(
          e,
          fallback: 'Failed to load subcategories.',
        ),
        isError: true,
      );
    }
  }

  Future<void> _onCategoryChanged(String newCatId) async {
    ReminderMainCategoryOption? chosen;
    for (final c in _mainCategories) {
      if (c.id == newCatId) {
        chosen = c;
        break;
      }
    }
    if (chosen == null) return;

    final matchedMeta = ReminderCategoryCatalog.byKey(newCatId) ??
        ReminderCategoryCatalog.categories.cast<ReminderCategoryMeta?>().firstWhere(
          (m) => m!.label.toLowerCase() == chosen!.name.toLowerCase(),
          orElse: () => null,
        );

    setState(() {
      _selectedMainCategoryId = chosen!.id;
      _mainCategory = chosen.id;
      if (matchedMeta != null && !matchedMeta.supportsBarcodeLink) {
        _linkedBarcode = null;
      }
      if (matchedMeta != null &&
          matchedMeta.startDateRequired &&
          _startDate == null) {
        final now = DateTime.now();
        _startDate = DateTime(now.year, now.month, now.day);
      }
    });

    await _loadSubcategoriesFor(chosen.id);
  }

  Future<void> _showAddMainCategoryDialog() async {
    if (_isSavingCategory) return;
    setState(() => _isSavingCategory = true);

    final created = await showDialog<ReminderMainCategoryOption>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _AddCategoryItemDialog<ReminderMainCategoryOption>(
        title: 'Add Main Category',
        labelText: 'Main Category Name *',
        hintText: 'e.g., AMC Renewal, Software License',
        emptyError: 'Please enter a category name',
        existingNames: _mainCategories.map((c) => c.name).toList(),
        duplicateError: 'This Main Category already exists',
        fallbackError: 'Unable to save Main Category.',
        onSave: (name) => ReminderService.instance.addMainCategory(
          name: name,
          tenantId: widget.tenantId,
        ),
      ),
    );

    if (mounted) {
      setState(() => _isSavingCategory = false);
    }

    if (created != null && mounted) {
      setState(() {
        _mainCategories = [..._mainCategories, created];
        _selectedMainCategoryId = created.id;
        _mainCategory = created.id;
        _subcategories = [];
        _selectedSubcategoryId = null;
        _subcategory = '';
      });
      _showSnack('Main Category "${created.name}" added');
      await _loadSubcategoriesFor(created.id);
    }
  }

  Future<void> _showAddSubcategoryDialog() async {
    if (_isSavingSubcategory) return;
    final parent = _selectedMainCategoryOption;
    if (parent == null) {
      _showSnack(
        'Please select or add a Main Category first.',
        isError: true,
      );
      return;
    }

    setState(() => _isSavingSubcategory = true);

    final created = await showDialog<ReminderSubcategoryOption>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _AddCategoryItemDialog<ReminderSubcategoryOption>(
        title: 'Add Subcategory',
        subtitle: 'Main Category: ${parent.name}',
        labelText: 'Subcategory Name *',
        hintText: 'e.g., Antivirus License, CCTV AMC',
        emptyError: 'Please enter a subcategory name',
        existingNames: _subcategories.map((s) => s.name).toList(),
        duplicateError: 'This Subcategory already exists',
        fallbackError: 'Unable to save Subcategory.',
        onSave: (name) => ReminderService.instance.addSubcategory(
          mainCategoryId: parent.id,
          name: name,
          tenantId: widget.tenantId,
        ),
      ),
    );

    if (mounted) {
      setState(() => _isSavingSubcategory = false);
    }

    if (created != null && mounted) {
      setState(() {
        _subcategories = [..._subcategories, created];
        _selectedSubcategoryId = created.id;
        _subcategory = created.name;
      });
      _showSnack('Subcategory "${created.name}" added');
    }
  }

  Future<void> _pickCustomer() async {
    final filtered = _customers
        .where((c) => c.customerType == _customerType)
        .toList();
    final picked = await showModalBottomSheet<ReminderCustomerOption>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _CustomerSelectorSheet(
        customers: filtered,
        isLoading: _loadingCustomers,
        customerType: _customerType,
      ),
    );
    if (picked != null && mounted) {
      setState(() {
        _selectedCustomer = picked;
        _justRegisteredCustomerBanner = null;
        _autoSuggestTitle();
      });
    }
  }

  Future<ReminderCustomerOption?> _performNewCustomerRegistration({
    bool showSuccessFeedback = true,
  }) async {
    if (_isRegisteringCustomer) return null;
    if (!(_newCustomerFormKey.currentState?.validate() ?? false)) {
      return null;
    }

    setState(() {
      _isRegisteringCustomer = true;
      _newCustomerError = null;
    });

    try {
      final created = await ReminderService.instance.registerNewCustomer(
        customerName: _newCustomerNameController.text,
        mobileNumber: _newCustomerMobileController.text,
        customerType: _newCustomerCategory,
        email: _newCustomerEmailController.text,
        address: _newCustomerAddressController.text,
        tenantId: widget.tenantId,
      );

      if (!mounted) return created;
      setState(() {
        _customers = [..._customers, created]
          ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        _selectedCustomer = created;
        _customerType = created.customerType;
        _newCustomerError = null;
        _justRegisteredCustomerBanner =
            'New ${created.isAmc ? 'AMC' : 'Normal'} Customer registered (ID: ${created.id}) and linked to this reminder.';
        _newCustomerNameController.clear();
        _newCustomerMobileController.clear();
        _newCustomerEmailController.clear();
        _newCustomerAddressController.clear();
        _autoSuggestTitle();
      });

      if (showSuccessFeedback) {
        _showSnack(
          'Customer "${created.name}" (${created.id}) registered & selected.',
        );
      }
      return created;
    } catch (e) {
      final msg = ReminderService.formatErrorMessage(
        e,
        fallback: 'Failed to register new customer. Please verify the details.',
      );
      if (mounted) {
        setState(() => _newCustomerError = msg);
        _showSnack(msg, isError: true);
      }
      return null;
    } finally {
      if (mounted) {
        setState(() => _isRegisteringCustomer = false);
      }
    }
  }

  Future<void> _pickBarcodeAsset() async {
    final picked = await showModalBottomSheet<BarcodeAssetOption>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _BarcodeAssetPickerSheet(
        assets: _barcodeAssets,
        isLoading: _loadingBarcodes,
        customerFilterName: _selectedCustomer?.name,
      ),
    );
    if (picked != null && mounted) {
      setState(() {
        _linkedBarcode = picked;
        if (_itemNameController.text.trim().isEmpty &&
            picked.productName.isNotEmpty) {
          _itemNameController.text = picked.productName;
        }
        if (_brandModelController.text.trim().isEmpty) {
          _brandModelController.text = [
            if (picked.brandName.isNotEmpty) picked.brandName,
            if (picked.modelNumber.isNotEmpty) picked.modelNumber,
          ].join(' ');
        }
        if (_serialNoController.text.trim().isEmpty &&
            picked.serialNumber.isNotEmpty) {
          _serialNoController.text = picked.serialNumber;
        }
        if (_referenceIdController.text.trim().isEmpty &&
            picked.barcode.isNotEmpty) {
          _referenceIdController.text = picked.barcode;
        }
        if (picked.warrantyStartDate != null) {
          _startDate = picked.warrantyStartDate;
        }
        if (picked.warrantyEndDate != null) {
          _dueDate = picked.warrantyEndDate;
        }
        _autoSuggestTitle();
      });
    }
  }

  Future<DateTime?> _pickDate(DateTime? initial, {DateTime? first}) {
    final now = DateTime.now();
    return showDatePicker(
      context: context,
      initialDate: initial ?? now,
      firstDate: first ?? DateTime(2010),
      lastDate: DateTime(2100),
    );
  }

  Future<void> _addOrEditSchedule({int? editIndex}) async {
    if (_dueDate == null) {
      _showSnack('Please set the Expiry / Due Date first.', isError: true);
      return;
    }

    final existingEntry = editIndex != null ? _schedules[editIndex] : null;
    final dueEnd = endOfLocalCalendarDay(_dueDate!);

    DateTime selectedDate = existingEntry != null
        ? DateTime(
            existingEntry.scheduledAt.year,
            existingEntry.scheduledAt.month,
            existingEntry.scheduledAt.day,
          )
        : DateTime(_dueDate!.year, _dueDate!.month, _dueDate!.day);
    TimeOfDay selectedTime = existingEntry != null
        ? TimeOfDay(
            hour: existingEntry.scheduledAt.hour,
            minute: existingEntry.scheduledAt.minute,
          )
        : const TimeOfDay(hour: 9, minute: 30);
    bool isPostExpiryFollowUp = existingEntry?.isPostExpiryFollowUp ?? false;
    final labelCtrl = TextEditingController(text: existingEntry?.label ?? '');

    final result = await showDialog<ReminderScheduleEntry>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final combined = DateTime(
              selectedDate.year,
              selectedDate.month,
              selectedDate.day,
              selectedTime.hour,
              selectedTime.minute,
            );
            final isAfterDue = combined.isAfter(dueEnd);

            return AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(22),
              ),
              title: Text(
                editIndex != null
                    ? 'Edit Reminder Schedule'
                    : 'Add Custom Reminder Schedule',
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 17,
                ),
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Expiry / Due Date: ${DateFormat('dd MMM yyyy').format(_dueDate!)}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF64748B),
                      ),
                    ),
                    const SizedBox(height: 14),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.event_rounded),
                      title: const Text('Custom Date'),
                      subtitle: Text(
                        DateFormat('dd MMM yyyy').format(selectedDate),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      onTap: () async {
                        final picked = await showDatePicker(
                          context: ctx,
                          initialDate: selectedDate,
                          firstDate: DateTime(2015),
                          lastDate: DateTime(2100),
                        );
                        if (picked != null) {
                          setDialogState(() => selectedDate = picked);
                        }
                      },
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.access_time_rounded),
                      title: const Text('Exact Notification Time'),
                      subtitle: Text(
                        selectedTime.format(ctx),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      onTap: () async {
                        final picked = await showTimePicker(
                          context: ctx,
                          initialTime: selectedTime,
                        );
                        if (picked != null) {
                          setDialogState(() => selectedTime = picked);
                        }
                      },
                    ),
                    TextField(
                      controller: labelCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Schedule Label (optional)',
                        hintText: 'e.g., First notice, Final follow-up',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    if (isAfterDue) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFEF3C7),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'This date is after the expiry / due date.',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF92400E),
                              ),
                            ),
                            CheckboxListTile(
                              contentPadding: EdgeInsets.zero,
                              value: isPostExpiryFollowUp,
                              onChanged: (v) => setDialogState(
                                () => isPostExpiryFollowUp = v ?? false,
                              ),
                              title: const Text(
                                'Explicit post-expiry follow-up',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: () {
                    if (isAfterDue && !isPostExpiryFollowUp) {
                      ScaffoldMessenger.of(ctx).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Enable "Explicit post-expiry follow-up" or choose a date on/before the due date.',
                          ),
                        ),
                      );
                      return;
                    }
                    Navigator.pop(
                      ctx,
                      ReminderScheduleEntry(
                        scheduleId:
                            existingEntry?.scheduleId ??
                            'sch_${combined.millisecondsSinceEpoch}_${_schedules.length}',
                        scheduledAt: combined,
                        isPostExpiryFollowUp: isAfterDue && isPostExpiryFollowUp,
                        label: labelCtrl.text.trim(),
                        status: 'pending',
                      ),
                    );
                  },
                  child: const Text('Save Schedule'),
                ),
              ],
            );
          },
        );
      },
    );

    if (result != null && mounted) {
      setState(() {
        if (editIndex != null) {
          _schedules[editIndex] = result;
        } else {
          _schedules.add(result);
        }
        _schedules.sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));
      });
    }
  }

  Future<void> _pickAndUploadAttachment() async {
    try {
      final result = await FilePicker.pickFiles(withData: true);
      if (result == null || result.files.isEmpty) return;
      final file = result.files.first;
      if (file.bytes == null) {
        _showSnack('Could not read file bytes.', isError: true);
        return;
      }
      setState(() => _isUploadingAttachment = true);
      final uploaded = await ReminderService.instance.uploadAttachment(
        bytes: file.bytes!,
        fileName: file.name,
        tenantId: widget.tenantId,
      );
      if (!mounted) return;
      if (uploaded != null) {
        setState(() => _attachments.add(uploaded));
        _showSnack('Attachment uploaded: ${uploaded.name}');
      }
    } catch (e) {
      if (!mounted) return;
      _showSnack('Attachment upload failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isUploadingAttachment = false);
    }
  }

  Map<String, dynamic> _buildCategoryDetailsMap() {
    switch (_mainCategory) {
      case 'software_renewal':
        return {
          'providerType': _softwareProviderType,
          if (_softwareProviderType == 'vendor') ...{
            'vendorName': _softwareVendorNameController.text.trim(),
            'vendorPhone': _softwareVendorPhoneController.text.trim(),
          },
          if (_licenseStartDate != null)
            'licenseStartDate': _licenseStartDate!.toIso8601String(),
          'frequency': _frequency,
        };
      case 'amc_renewal':
        return {
          'equipmentCovered': _equipmentCoveredController.text.trim(),
          'contractNumber': _contractNoController.text.trim(),
          'coverageType': _coverageType,
          'visitsIncluded': _visitsIncludedController.text.trim(),
          'frequency': _frequency,
          'cost': _costController.text.trim(),
          'serviceProvider': _vendorController.text.trim(),
          'contractStatus': _contractStatus,
        };
      case 'service_renewal':
        return {
          'serviceProvider': _vendorController.text.trim(),
          'contractNumber': _contractNoController.text.trim(),
          'frequency': _frequency,
          'cost': _costController.text.trim(),
          'serviceScope': _serviceScopeController.text.trim(),
          'serviceStatus': _serviceStatus,
        };
      case 'license_renewal':
        return {
          'contractNumber': _contractNoController.text.trim(),
          'issuingAuthority': _issuingAuthorityController.text.trim(),
          'licenseHolder': _licenseHolderController.text.trim(),
          'cost': _costController.text.trim(),
          'licenseScope': _licenseScopeController.text.trim(),
        };
      case 'certificate_renewal':
        return {
          'domainAssetCovered': _domainAssetController.text.trim(),
          'certificateSerial': _certSerialController.text.trim(),
          'issuingAuthority': _issuingAuthorityController.text.trim(),
          'cost': _costController.text.trim(),
          'location': _installLocationController.text.trim(),
        };
      case 'equipment_maintenance':
        return {
          'brandModel': _brandModelController.text.trim(),
          'serialNumber': _serialNoController.text.trim(),
          if (_lastMaintenanceDate != null)
            'lastMaintenanceDate': _lastMaintenanceDate!.toIso8601String(),
          'frequency': _frequency,
          'maintenanceType': _maintenanceType,
          'cost': _costController.text.trim(),
          'location': _installLocationController.text.trim(),
        };
      default:
        return {};
    }
  }

  Future<void> _submit() async {
    if (_isSaving || _isRegisteringCustomer) return;

    if (_customerType == 'new') {
      final newCustValid =
          _newCustomerFormKey.currentState?.validate() ?? false;
      final mainValid = _formKey.currentState?.validate() ?? false;
      if (!newCustValid || !mainValid) {
        if (!newCustValid) {
          _showSnack(
            'Please complete the New Customer required fields.',
            isError: true,
          );
        }
        return;
      }
    } else {
      if (!_formKey.currentState!.validate()) return;
      if (_selectedCustomer == null) {
        _showSnack('Please select an existing customer.', isError: true);
        return;
      }
    }
    if (_selectedMainCategoryId == null || _selectedMainCategoryId!.isEmpty) {
      _showSnack('Please select or add a Main Category.', isError: true);
      return;
    }
    if (_selectedSubcategoryId == null || _selectedSubcategoryId!.isEmpty) {
      _showSnack('Please select or add a Subcategory.', isError: true);
      return;
    }
    if (_catMeta.startDateRequired && _startDate == null) {
      _showSnack(
        'Please select ${_catMeta.startDateLabel.replaceAll('*', '').trim()}.',
        isError: true,
      );
      return;
    }
    if (_dueDate == null) {
      _showSnack(
        'Please select ${_catMeta.dueDateLabel.replaceAll('*', '').trim()}.',
        isError: true,
      );
      return;
    }
    if (_startDate != null && _dueDate!.isBefore(_startDate!)) {
      _showSnack(
        'Expiry / Due date cannot be earlier than start date.',
        isError: true,
      );
      return;
    }
    if (_schedules.isEmpty) {
      _showSnack(
        'Add at least one custom reminder schedule date and time.',
        isError: true,
      );
      return;
    }
    if (!_inAppChannel && !_emailChannel) {
      _showSnack(
        'Select at least one notification channel (In-app or Organization Email).',
        isError: true,
      );
      return;
    }

    final dueEnd = endOfLocalCalendarDay(_dueDate!);
    for (final s in _schedules) {
      if (s.scheduledAt.isAfter(dueEnd) && !s.isPostExpiryFollowUp) {
        _showSnack(
          'Schedule ${DateFormat('dd MMM yyyy • hh:mm a').format(s.scheduledAt)} is after due date without post-expiry follow-up enabled.',
          isError: true,
        );
        return;
      }
    }

    setState(() => _isSaving = true);
    try {
      ReminderCustomerOption? customerToSave = _selectedCustomer;
      if (_customerType == 'new' || customerToSave == null) {
        customerToSave = await _performNewCustomerRegistration(
          showSuccessFeedback: false,
        );
        if (customerToSave == null) {
          return;
        }
      }

      final savedId = await ReminderService.instance.saveReminder(
        reminderId: widget.existingReminder?.id,
        clientReminderId: widget.existingReminder == null
            ? _draftReminderId
            : null,
        tenantId: widget.tenantId,
        reminderTitle: _titleController.text.trim(),
        customerType: customerToSave.customerType,
        customerId: customerToSave.id,
        customerName: customerToSave.name,
        customerPhone: customerToSave.phone,
        customerEmail: customerToSave.email,
        mainCategory: _selectedMainCategoryId ?? _mainCategory,
        mainCategoryLabel: _selectedMainCategoryName,
        subcategory: _selectedSubcategoryName,
        itemName: _itemNameController.text.trim(),
        referenceId: _mainCategory == 'software_renewal'
            ? (widget.ticketContext?.ticketId.trim() ?? '')
            : (_referenceIdController.text.trim().isNotEmpty
                  ? _referenceIdController.text.trim()
                  : (widget.ticketContext?.ticketId.trim() ?? '')),
        linkedBarcodeDocId: _linkedBarcode?.docId ?? '',
        linkedBarcode: _linkedBarcode?.barcode ?? '',
        linkedAssetSummary: _linkedBarcode?.displaySummary ?? '',
        startDate: _startDate,
        dueDate: _dueDate!,
        categoryDetails: _buildCategoryDetailsMap(),
        reminderSchedules: _schedules,
        inAppChannel: _inAppChannel,
        emailChannel: _emailChannel,
        assignedStaffId: _isEditMode ? (_assignedStaff?.id ?? '') : '',
        assignedStaffName: _isEditMode ? (_assignedStaff?.name ?? '') : '',
        notes: _notesController.text.trim(),
        attachments: _attachments,
      );
      if (widget.existingReminder == null && savedId.isNotEmpty) {
        _draftReminderId = savedId;
      }

      String snackMessage = widget.existingReminder != null
          ? 'Reminder updated successfully'
          : 'Reminder created & scheduled successfully';

      if (_isEditMode && _assignedStaff != null) {
        final staffId = _assignedStaff!.id.trim();
        final staffName = _assignedStaff!.name.trim();
        if (staffId.isEmpty || staffName.isEmpty) {
          throw const ReminderOperationException(
            'Selected Engineer must have a valid ID and name.',
          );
        }
        final targetReminderId =
            savedId.isNotEmpty ? savedId : widget.existingReminder!.id;
        final assignResult =
            await ReminderService.instance.assignEngineerAndSyncTicket(
          reminderId: targetReminderId,
          staffId: staffId,
          staffName: staffName,
          tenantId: widget.tenantId,
        );
        snackMessage =
            'Assigned to ${assignResult.staffName} · Ticket ${assignResult.ticketId} ${assignResult.createdNew ? 'created' : 'updated'}';
      }

      if (!mounted) return;
      _showSnack(snackMessage);
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      _showSnack(
        ReminderService.formatErrorMessage(
          e,
          fallback: 'Failed to save reminder. Please try again.',
        ),
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  void _showSnack(String msg, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg, style: const TextStyle(fontWeight: FontWeight.w600)),
        backgroundColor: isError
            ? const Color(0xFFEF4444)
            : const Color(0xFF0F172A),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final primaryColor = ThemeService.instance.primaryColor;
    final isEdit = widget.existingReminder != null;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0.5,
        centerTitle: true,
        leading: Padding(
          padding: const EdgeInsets.all(8),
          child: CircleAvatar(
            backgroundColor: const Color(0xFFF1F5F9),
            child: IconButton(
              icon: const Icon(
                Icons.arrow_back_rounded,
                color: Color(0xFF0F172A),
                size: 18,
              ),
              onPressed: () => Navigator.pop(context),
            ),
          ),
        ),
        title: Text(
          isEdit ? 'Edit Reminder' : 'Create Reminder',
          style: const TextStyle(
            color: Color(0xFF0F172A),
            fontWeight: FontWeight.w800,
            fontSize: 18,
          ),
        ),
      ),
      body: ResponsiveWrapper(
        maxWidth: 860,
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              if (widget.ticketContext != null &&
                  widget.existingReminder == null) ...[
                Container(
                  margin: const EdgeInsets.only(bottom: 16),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFBFDBFE)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.confirmation_number_outlined,
                        color: Color(0xFF1D4ED8),
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Linked to Ticket ${widget.ticketContext!.ticketId}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 13.5,
                                color: Color(0xFF1E3A8A),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Pre-filled from ticket details. Adjust category, dates, schedules, or notification channels as needed.',
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.blueGrey.shade700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              // 1 & 2. Customer Type + Customer
              _SectionCard(
                stepLabel: '1. Customer Type & Customer',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    LayoutBuilder(
                      builder: (context, constraints) {
                        Widget buildTypeChip({
                          required String value,
                          required String label,
                          required Color activeColor,
                          IconData? icon,
                        }) {
                          final selected = _customerType == value;
                          return ChoiceChip(
                            label: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (icon != null) ...[
                                  Icon(
                                    icon,
                                    size: 16,
                                    color: selected
                                        ? Colors.white
                                        : const Color(0xFF334155),
                                  ),
                                  const SizedBox(width: 6),
                                ],
                                Flexible(
                                  child: Text(
                                    label,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                            selected: selected,
                            selectedColor: activeColor,
                            labelStyle: TextStyle(
                              color: selected
                                  ? Colors.white
                                  : const Color(0xFF334155),
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                            ),
                            onSelected: (_) => setState(() {
                              if (_customerType != value) {
                                _customerType = value;
                                _newCustomerError = null;
                                if (value == 'new') {
                                  _justRegisteredCustomerBanner = null;
                                } else if (_selectedCustomer?.customerType !=
                                    value) {
                                  _selectedCustomer = null;
                                  _justRegisteredCustomerBanner = null;
                                }
                              }
                            }),
                          );
                        }

                        if (constraints.maxWidth >= 520) {
                          return Row(
                            children: [
                              Expanded(
                                child: buildTypeChip(
                                  value: 'amc',
                                  label: 'AMC Customer',
                                  activeColor: const Color(0xFF16A34A),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: buildTypeChip(
                                  value: 'normal',
                                  label: 'Normal Customer',
                                  activeColor: const Color(0xFF0284C7),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: buildTypeChip(
                                  value: 'new',
                                  label: 'New Customer',
                                  activeColor: primaryColor,
                                  icon: Icons.person_add_alt_1_rounded,
                                ),
                              ),
                            ],
                          );
                        }

                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: buildTypeChip(
                                    value: 'amc',
                                    label: 'AMC Customer',
                                    activeColor: const Color(0xFF16A34A),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: buildTypeChip(
                                    value: 'normal',
                                    label: 'Normal Customer',
                                    activeColor: const Color(0xFF0284C7),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            SizedBox(
                              width: double.infinity,
                              child: buildTypeChip(
                                value: 'new',
                                label: 'New Customer',
                                activeColor: primaryColor,
                                icon: Icons.person_add_alt_1_rounded,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 12),
                    if (_customerType == 'new')
                      _buildNewCustomerForm(primaryColor)
                    else ...[
                      InkWell(
                        onTap: _pickCustomer,
                        borderRadius: BorderRadius.circular(14),
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: _selectedCustomer != null
                                  ? primaryColor.withValues(alpha: 0.45)
                                  : const Color(0xFFCBD5E1),
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.person_search_rounded,
                                color: primaryColor,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: _selectedCustomer == null
                                    ? Text(
                                        _loadingCustomers
                                            ? 'Loading customers...'
                                            : 'Select existing ${_customerType == 'amc' ? 'AMC' : 'Normal'} customer *',
                                        style: const TextStyle(
                                          color: Color(0xFF64748B),
                                          fontWeight: FontWeight.w600,
                                        ),
                                      )
                                    : Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            _selectedCustomer!.name,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w800,
                                              color: Color(0xFF0F172A),
                                            ),
                                          ),
                                          Text(
                                            [
                                              if (_selectedCustomer!
                                                  .id
                                                  .isNotEmpty)
                                                'ID: ${_selectedCustomer!.id}',
                                              if (_selectedCustomer!
                                                  .phone
                                                  .isNotEmpty)
                                                _selectedCustomer!.phone,
                                            ].join(' • '),
                                            style: const TextStyle(
                                              fontSize: 12,
                                              color: Color(0xFF64748B),
                                            ),
                                          ),
                                        ],
                                      ),
                              ),
                              const Icon(Icons.keyboard_arrow_down_rounded),
                            ],
                          ),
                        ),
                      ),
                      if (_justRegisteredCustomerBanner != null) ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF0FDF4),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: const Color(0xFF86EFAC),
                            ),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.check_circle_rounded,
                                color: Color(0xFF16A34A),
                                size: 18,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  _justRegisteredCustomerBanner!,
                                  style: const TextStyle(
                                    color: Color(0xFF166534),
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // 3, 4 & 5. Combined Reminder Details (Category, Subcategory & Category Fields)
              _SectionCard(
                stepLabel: 'Reminder Details',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            key: ValueKey(
                              'main_cat_${_selectedMainCategoryId ?? ''}_${_mainCategories.length}',
                            ),
                            initialValue:
                                _mainCategories.any(
                                  (c) => c.id == _selectedMainCategoryId,
                                )
                                ? _selectedMainCategoryId
                                : null,
                            isExpanded: true,
                            decoration: _deco(
                              'Main Category *',
                              primaryColor,
                              hint: _loadingMainCategories
                                  ? 'Loading categories...'
                                  : (_mainCategories.isEmpty
                                        ? 'Tap + Add to create category'
                                        : 'Select Main Category'),
                            ),
                            items: _mainCategories
                                .map(
                                  (c) => DropdownMenuItem<String>(
                                    value: c.id,
                                    child: Text(
                                      c.name,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                )
                                .toList(),
                            validator: (val) => (val == null || val.isEmpty)
                                ? 'Please select a Main Category'
                                : null,
                            onChanged: _loadingMainCategories
                                ? null
                                : (val) {
                                    if (val != null) _onCategoryChanged(val);
                                  },
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          height: 48,
                          child: OutlinedButton.icon(
                            onPressed: _isSavingCategory
                                ? null
                                : _showAddMainCategoryDialog,
                            icon: const Icon(Icons.add_rounded, size: 18),
                            label: const Text(
                              'Add',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: primaryColor,
                              side: BorderSide(
                                color: primaryColor.withValues(alpha: 0.45),
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (_categoryLoadError != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        _categoryLoadError!,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFFDC2626),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            key: ValueKey(
                              'sub_cat_${_selectedMainCategoryId ?? ''}_${_selectedSubcategoryId ?? ''}_${_subcategories.length}',
                            ),
                            initialValue:
                                _subcategories.any(
                                  (s) => s.id == _selectedSubcategoryId,
                                )
                                ? _selectedSubcategoryId
                                : null,
                            isExpanded: true,
                            decoration: _deco(
                              'Subcategory *',
                              primaryColor,
                              hint: _loadingSubcategories
                                  ? 'Loading subcategories...'
                                  : (_selectedMainCategoryId == null
                                        ? 'Select Main Category first'
                                        : (_subcategories.isEmpty
                                              ? 'Tap + Add to create subcategory'
                                              : 'Select Subcategory')),
                            ),
                            items: _subcategories
                                .map(
                                  (sub) => DropdownMenuItem<String>(
                                    value: sub.id,
                                    child: Text(
                                      sub.name,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                )
                                .toList(),
                            validator: (val) => (val == null || val.isEmpty)
                                ? 'Please select a Subcategory'
                                : null,
                            onChanged:
                                (_loadingSubcategories ||
                                    _selectedMainCategoryId == null)
                                ? null
                                : (val) {
                                    if (val == null) return;
                                    ReminderSubcategoryOption? chosen;
                                    for (final s in _subcategories) {
                                      if (s.id == val) {
                                        chosen = s;
                                        break;
                                      }
                                    }
                                    if (chosen != null) {
                                      setState(() {
                                        _selectedSubcategoryId = chosen!.id;
                                        _subcategory = chosen.name;
                                      });
                                    }
                                  },
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          height: 48,
                          child: OutlinedButton.icon(
                            onPressed:
                                (_isSavingSubcategory ||
                                    _selectedMainCategoryId == null)
                                ? null
                                : _showAddSubcategoryDialog,
                            icon: const Icon(Icons.add_rounded, size: 18),
                            label: const Text(
                              'Add',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: primaryColor,
                              side: BorderSide(
                                color: primaryColor.withValues(alpha: 0.45),
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (_catMeta.supportsBarcodeLink) ...[
                      const SizedBox(height: 12),
                      InkWell(
                        onTap: _pickBarcodeAsset,
                        borderRadius: BorderRadius.circular(14),
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF0FDF4),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: const Color(0xFF16A34A)
                                  .withValues(alpha: 0.35),
                            ),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.qr_code_scanner_rounded,
                                color: Color(0xFF15803D),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: _linkedBarcode == null
                                    ? Text(
                                        _loadingBarcodes
                                            ? 'Loading barcode assets...'
                                            : 'Optional: Link existing Barcode / Asset record',
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                          color: Color(0xFF15803D),
                                        ),
                                      )
                                    : Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'Linked Asset: ${_linkedBarcode!.barcode.isNotEmpty ? _linkedBarcode!.barcode : _linkedBarcode!.docId}',
                                            style: const TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w800,
                                              color: Color(0xFF14532D),
                                            ),
                                          ),
                                          if (_linkedBarcode!.displaySummary.isNotEmpty)
                                            Text(
                                              _linkedBarcode!.displaySummary,
                                              style: const TextStyle(
                                                fontSize: 11.5,
                                                color: Color(0xFF15803D),
                                              ),
                                            ),
                                        ],
                                      ),
                              ),
                              if (_linkedBarcode != null)
                                IconButton(
                                  icon: const Icon(Icons.close_rounded, size: 18),
                                  onPressed: () =>
                                      setState(() => _linkedBarcode = null),
                                )
                              else
                                const Icon(Icons.chevron_right_rounded),
                            ],
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _itemNameController,
                      decoration: _deco(_catMeta.itemNameLabel, primaryColor),
                      validator: (v) => (v == null || v.trim().isEmpty)
                          ? 'This field is required'
                          : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _titleController,
                      onChanged: (_) => _titleManuallyEdited = true,
                      decoration: _deco(
                        'Reminder Title *',
                        primaryColor,
                        hint: 'Auto-suggested from customer + item',
                      ),
                      validator: (v) => (v == null || v.trim().isEmpty)
                          ? 'Please enter a reminder title'
                          : null,
                    ),
                    if (_mainCategory != 'software_renewal') ...[
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _referenceIdController,
                        decoration: _deco(
                          'Reference ID (optional)',
                          primaryColor,
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    ..._buildConditionalCategoryFields(primaryColor),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // 6 & 7. Relevant Dates
              _SectionCard(
                stepLabel: '4. Dates',
                child: Row(
                  children: [
                    Expanded(
                      child: _DatePickTile(
                        label: _catMeta.startDateLabel,
                        value: _startDate != null
                            ? DateFormat('dd MMM yyyy').format(_startDate!)
                            : 'Select Date',
                        icon: Icons.calendar_today_rounded,
                        onTap: () async {
                          final p = await _pickDate(_startDate);
                          if (p != null) setState(() => _startDate = p);
                        },
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _DatePickTile(
                        label: _catMeta.dueDateLabel,
                        value: _dueDate != null
                            ? DateFormat('dd MMM yyyy').format(_dueDate!)
                            : 'Select Date',
                        icon: Icons.event_busy_rounded,
                        accentColor: const Color(0xFFDC2626),
                        onTap: () async {
                          final p = await _pickDate(
                            _dueDate,
                            first: _startDate,
                          );
                          if (p != null) setState(() => _dueDate = p);
                        },
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // 8. Custom Reminder Schedules
              _SectionCard(
                stepLabel: '5. Custom Reminder Schedule(s)',
                trailing: TextButton.icon(
                  onPressed: () => _addOrEditSchedule(),
                  icon: Icon(Icons.add_alarm_rounded, color: primaryColor),
                  label: Text(
                    'Add Schedule',
                    style: TextStyle(
                      color: primaryColor,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Configure custom dates and exact notification times (${DateTime.now().timeZoneName}).',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF64748B),
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (_schedules.isEmpty)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: const Text(
                          'No schedules added yet. Tap "Add Schedule" to choose custom date(s) and exact time(s).',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      )
                    else
                      ...List.generate(_schedules.length, (i) {
                        final s = _schedules[i];
                        return Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: s.isPostExpiryFollowUp
                                  ? const Color(0xFFD97706)
                                  : const Color(0xFFE2E8F0),
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                s.status == 'sent'
                                    ? Icons.mark_email_read_rounded
                                    : Icons.alarm_rounded,
                                size: 18,
                                color: s.status == 'sent'
                                    ? const Color(0xFF16A34A)
                                    : primaryColor,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      DateFormat(
                                        'dd MMM yyyy • hh:mm a',
                                      ).format(s.scheduledAt),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 13,
                                      ),
                                    ),
                                    if (s.label.isNotEmpty ||
                                        s.isPostExpiryFollowUp)
                                      Text(
                                        [
                                          if (s.label.isNotEmpty) s.label,
                                          if (s.isPostExpiryFollowUp)
                                            'Post-expiry follow-up',
                                          if (s.status == 'sent') 'Already sent',
                                        ].join(' • '),
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          color: Color(0xFF64748B),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              if (s.status == 'pending') ...[
                                IconButton(
                                  icon: const Icon(Icons.edit_outlined, size: 18),
                                  onPressed: () =>
                                      _addOrEditSchedule(editIndex: i),
                                ),
                                IconButton(
                                  icon: const Icon(
                                    Icons.delete_outline_rounded,
                                    size: 18,
                                    color: Color(0xFFEF4444),
                                  ),
                                  onPressed: () =>
                                      setState(() => _schedules.removeAt(i)),
                                ),
                              ],
                            ],
                          ),
                        );
                      }),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // 9 & 10. Channels & Staff Assignment
              _SectionCard(
                stepLabel: '6. Channels & Responsible Staff',
                child: Column(
                  children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _inAppChannel,
                      activeThumbColor: primaryColor,
                      onChanged: (v) => setState(() => _inAppChannel = v),
                      title: const Text(
                        'In-App & Push Notifications',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: const Text(
                        'Delivers ServNex notifications even when app is closed',
                      ),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _emailChannel,
                      activeThumbColor: primaryColor,
                      onChanged: (v) => setState(() => _emailChannel = v),
                      title: const Text(
                        'Organization Email Notification',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        widget.access.organizationEmail?.isNotEmpty == true
                            ? 'Sends to ${widget.access.organizationEmail}'
                            : 'Sends to configured organization email',
                      ),
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      key: ValueKey(
                        'staff_${_isEditMode}_${_assignedStaff?.id ?? ''}_${_staff.length}',
                      ),
                      initialValue: _isEditMode &&
                              _staff.any((s) => s.id == _assignedStaff?.id)
                          ? _assignedStaff?.id
                          : null,
                      isExpanded: true,
                      decoration: _deco(
                        _loadingStaff
                            ? 'Loading staff...'
                            : 'Assigned Engineer / Responsible Staff (optional)',
                        primaryColor,
                        hint: _isEditMode
                            ? 'Select an Engineer / Staff'
                            : 'Engineer can be assigned after creation in Edit mode',
                      ),
                      items: [
                        const DropdownMenuItem<String>(
                          value: null,
                          child: Text('Unassigned'),
                        ),
                        ..._staff.map(
                          (s) => DropdownMenuItem<String>(
                            value: s.id,
                            child: Text(
                              '${s.name} (${s.roleLabel})',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                      onChanged: _isEditMode
                          ? (id) {
                              setState(() {
                                _assignedStaff = id == null
                                    ? null
                                    : _staff.firstWhere((s) => s.id == id);
                              });
                            }
                          : null,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // 11. Notes & Attachments
              _SectionCard(
                stepLabel: '7. Notes & Attachments',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextFormField(
                      controller: _notesController,
                      maxLines: 3,
                      decoration: _deco(
                        'Notes',
                        primaryColor,
                        hint: 'Additional renewal instructions or context...',
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        OutlinedButton.icon(
                          onPressed: _isUploadingAttachment
                              ? null
                              : _pickAndUploadAttachment,
                          icon: _isUploadingAttachment
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.attach_file_rounded, size: 18),
                          label: Text(
                            _isUploadingAttachment
                                ? 'Uploading...'
                                : 'Add Attachment',
                          ),
                        ),
                      ],
                    ),
                    if (_attachments.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      ...List.generate(_attachments.length, (i) {
                        final att = _attachments[i];
                        return ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.insert_drive_file_outlined),
                          title: Text(att.name),
                          trailing: IconButton(
                            icon: const Icon(Icons.close_rounded, size: 18),
                            onPressed: () =>
                                setState(() => _attachments.removeAt(i)),
                          ),
                        );
                      }),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 22),

              // 12. Save Button
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: _isSaving ? null : _submit,
                  icon: _isSaving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.save_rounded, color: Colors.white),
                  label: Text(
                    _isSaving
                        ? 'Saving...'
                        : (isEdit ? 'Save Changes' : 'Create Reminder'),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: primaryColor,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 32),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNewCustomerForm(Color primaryColor) {
    final nameField = TextFormField(
      controller: _newCustomerNameController,
      textCapitalization: TextCapitalization.words,
      enabled: !_isRegisteringCustomer && !_isSaving,
      decoration: _deco('Customer Name *', primaryColor),
      validator: ReminderService.validateNewCustomerName,
    );

    final mobileField = TextFormField(
      controller: _newCustomerMobileController,
      keyboardType: TextInputType.phone,
      enabled: !_isRegisteringCustomer && !_isSaving,
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(10),
      ],
      decoration: _deco('Mobile Number *', primaryColor).copyWith(
        hintText: '10-digit mobile number',
      ),
      validator: ReminderService.validateNewCustomerMobile,
      onChanged: (_) {
        if (_newCustomerError != null) {
          setState(() => _newCustomerError = null);
        }
      },
    );

    final emailField = TextFormField(
      controller: _newCustomerEmailController,
      keyboardType: TextInputType.emailAddress,
      enabled: !_isRegisteringCustomer && !_isSaving,
      decoration: _deco('Email Address (optional)', primaryColor),
      validator: ReminderService.validateNewCustomerOptionalEmail,
    );

    return Form(
      key: _newCustomerFormKey,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFCBD5E1)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.person_add_rounded, color: primaryColor, size: 19),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Register New Customer',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            const Text(
              'Saves directly into your organization customer records and links to this reminder.',
              style: TextStyle(
                fontSize: 12,
                color: Color(0xFF64748B),
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Customer Type *',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: Color(0xFF334155),
              ),
            ),
            const SizedBox(height: 6),
            RadioGroup<String>(
              groupValue: _newCustomerCategory,
              onChanged: (v) {
                if (v == null || _isRegisteringCustomer || _isSaving) return;
                setState(() {
                  _newCustomerCategory = v;
                  _newCustomerError = null;
                });
              },
              child: Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: _isRegisteringCustomer || _isSaving
                          ? null
                          : () => setState(() {
                                _newCustomerCategory = 'normal';
                                _newCustomerError = null;
                              }),
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: _newCustomerCategory == 'normal'
                              ? const Color(0xFFE0F2FE)
                              : Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: _newCustomerCategory == 'normal'
                                ? const Color(0xFF0284C7)
                                : const Color(0xFFE2E8F0),
                          ),
                        ),
                        child: Row(
                          children: [
                            Radio<String>(
                              value: 'normal',
                              activeColor: const Color(0xFF0284C7),
                            ),
                            const Expanded(
                              child: Text(
                                'Normal',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF0F172A),
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: InkWell(
                      onTap: _isRegisteringCustomer || _isSaving
                          ? null
                          : () => setState(() {
                                _newCustomerCategory = 'amc';
                                _newCustomerError = null;
                              }),
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: _newCustomerCategory == 'amc'
                              ? const Color(0xFFDCFCE7)
                              : Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: _newCustomerCategory == 'amc'
                                ? const Color(0xFF16A34A)
                                : const Color(0xFFE2E8F0),
                          ),
                        ),
                        child: Row(
                          children: [
                            Radio<String>(
                              value: 'amc',
                              activeColor: const Color(0xFF16A34A),
                            ),
                            const Expanded(
                              child: Text(
                                'AMC',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF0F172A),
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, constraints) {
                if (constraints.maxWidth >= 560) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: nameField),
                      const SizedBox(width: 12),
                      Expanded(child: mobileField),
                    ],
                  );
                }
                return Column(
                  children: [
                    nameField,
                    const SizedBox(height: 12),
                    mobileField,
                  ],
                );
              },
            ),
            const SizedBox(height: 12),
            emailField,
            const SizedBox(height: 12),
            TextFormField(
              controller: _newCustomerAddressController,
              maxLines: 2,
              enabled: !_isRegisteringCustomer && !_isSaving,
              decoration: _deco('Address (optional)', primaryColor),
            ),
            if (_newCustomerError != null) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFFCA5A5)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.error_outline_rounded,
                      color: Color(0xFFDC2626),
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _newCustomerError!,
                        style: const TextStyle(
                          color: Color(0xFF991B1B),
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: (_isRegisteringCustomer || _isSaving)
                    ? null
                    : () => _performNewCustomerRegistration(),
                icon: _isRegisteringCustomer
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(
                        Icons.person_add_alt_1_rounded,
                        color: Colors.white,
                        size: 18,
                      ),
                label: Text(
                  _isRegisteringCustomer
                      ? 'Saving Customer...'
                      : 'Save New Customer',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: primaryColor,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _setSoftwareProviderType(String val) {
    setState(() {
      _softwareProviderType = val;
      if (_softwareProviderType == 'self') {
        _softwareVendorNameController.clear();
        _softwareVendorPhoneController.clear();
      }
    });
  }

  Widget _buildSoftwareProviderSelector(Color primaryColor) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Managed / Renewed By *',
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: Color(0xFF475569),
          ),
        ),
        const SizedBox(height: 8),
        RadioGroup<String>(
          groupValue: _softwareProviderType,
          onChanged: (val) {
            if (val != null) _setSoftwareProviderType(val);
          },
          child: Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: () => _setSoftwareProviderType('self'),
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: _softwareProviderType == 'self'
                          ? primaryColor.withValues(alpha: 0.08)
                          : const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: _softwareProviderType == 'self'
                            ? primaryColor
                            : const Color(0xFFE2E8F0),
                        width: _softwareProviderType == 'self' ? 1.5 : 1,
                      ),
                    ),
                    child: const Row(
                      children: [
                        Radio<String>(value: 'self'),
                        SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            'Self',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: InkWell(
                  onTap: () => _setSoftwareProviderType('vendor'),
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: _softwareProviderType == 'vendor'
                          ? primaryColor.withValues(alpha: 0.08)
                          : const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: _softwareProviderType == 'vendor'
                            ? primaryColor
                            : const Color(0xFFE2E8F0),
                        width: _softwareProviderType == 'vendor' ? 1.5 : 1,
                      ),
                    ),
                    child: const Row(
                      children: [
                        Radio<String>(value: 'vendor'),
                        SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            'Vendor',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  List<Widget> _buildConditionalCategoryFields(Color primaryColor) {
    switch (_mainCategory) {
      case 'software_renewal':
        return [
          _buildSoftwareProviderSelector(primaryColor),
          if (_softwareProviderType == 'vendor') ...[
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, constraints) {
                final vendorNameField = TextFormField(
                  controller: _softwareVendorNameController,
                  textCapitalization: TextCapitalization.words,
                  decoration: _deco('Vendor Name *', primaryColor),
                  validator: (v) {
                    if (_softwareProviderType != 'vendor') return null;
                    if (v == null || v.trim().isEmpty) {
                      return 'Please enter vendor name';
                    }
                    return null;
                  },
                );
                final vendorPhoneField = TextFormField(
                  controller: _softwareVendorPhoneController,
                  keyboardType: TextInputType.phone,
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9+\-\s()]')),
                  ],
                  decoration: _deco('Vendor Phone Number *', primaryColor),
                  validator: (v) {
                    if (_softwareProviderType != 'vendor') return null;
                    final raw = (v ?? '').trim();
                    if (raw.isEmpty) {
                      return 'Please enter vendor phone number';
                    }
                    final digitsOnly = raw.replaceAll(RegExp(r'[^0-9]'), '');
                    if (digitsOnly.length < 7 || digitsOnly.length > 15) {
                      return 'Enter a valid phone number';
                    }
                    return null;
                  },
                );

                if (constraints.maxWidth >= 560) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: vendorNameField),
                      const SizedBox(width: 12),
                      Expanded(child: vendorPhoneField),
                    ],
                  );
                }
                return Column(
                  children: [
                    vendorNameField,
                    const SizedBox(height: 12),
                    vendorPhoneField,
                  ],
                );
              },
            ),
          ],
          const SizedBox(height: 12),
          _DatePickTile(
            label: 'License Start Date (optional)',
            value: _licenseStartDate != null
                ? DateFormat('dd MMM yyyy').format(_licenseStartDate!)
                : 'Select Date',
            icon: Icons.date_range_rounded,
            onTap: () async {
              final p = await _pickDate(_licenseStartDate);
              if (p != null) setState(() => _licenseStartDate = p);
            },
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _frequency,
            isExpanded: true,
            decoration: _deco('Renewal Frequency', primaryColor),
            items: const [
              'Monthly',
              'Quarterly',
              'Half-yearly',
              'Yearly',
              'Custom',
            ]
                .map(
                  (e) => DropdownMenuItem(
                    value: e,
                    child: Text(e, overflow: TextOverflow.ellipsis),
                  ),
                )
                .toList(),
            onChanged: (v) => setState(() => _frequency = v ?? _frequency),
          ),
        ];

      case 'amc_renewal':
        return [
          TextFormField(
            controller: _equipmentCoveredController,
            decoration: _deco('Equipment / System Covered *', primaryColor),
            validator: (v) => (v == null || v.trim().isEmpty)
                ? 'Please specify equipment or system covered'
                : null,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _contractNoController,
            decoration: _deco('Contract Number / AMC ID', primaryColor),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _coverageType,
            isExpanded: true,
            decoration: _deco('Coverage Type', primaryColor),
            items: const [
              'Comprehensive',
              'Non-comprehensive',
              'Preventive-only',
              'Custom',
            ]
                .map(
                  (e) => DropdownMenuItem(
                    value: e,
                    child: Text(e, overflow: TextOverflow.ellipsis),
                  ),
                )
                .toList(),
            onChanged: (v) =>
                setState(() => _coverageType = v ?? _coverageType),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  controller: _visitsIncludedController,
                  keyboardType: TextInputType.number,
                  decoration: _deco('Visits Included', primaryColor),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _frequency,
                  isExpanded: true,
                  decoration: _deco('Visit Frequency', primaryColor),
                  items: const [
                    'Monthly',
                    'Quarterly',
                    'Half-yearly',
                    'Yearly',
                    'Custom',
                  ]
                      .map(
                        (e) => DropdownMenuItem(
                          value: e,
                          child: Text(e, overflow: TextOverflow.ellipsis),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => setState(() => _frequency = v ?? _frequency),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  controller: _costController,
                  keyboardType: TextInputType.number,
                  decoration: _deco('Contract / Renewal Cost', primaryColor),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _contractStatus,
                  isExpanded: true,
                  decoration: _deco('Contract Status', primaryColor),
                  items: const ['Active', 'Expired', 'Cancelled']
                      .map(
                        (e) => DropdownMenuItem(
                          value: e,
                          child: Text(e, overflow: TextOverflow.ellipsis),
                        ),
                      )
                      .toList(),
                  onChanged: (v) =>
                      setState(() => _contractStatus = v ?? _contractStatus),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _vendorController,
            decoration: _deco('Service Provider / Vendor', primaryColor),
          ),
        ];

      case 'service_renewal':
        return [
          TextFormField(
            controller: _vendorController,
            decoration: _deco('Service Provider', primaryColor),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _contractNoController,
            decoration: _deco('Contract / Reference Number', primaryColor),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _frequency,
                  isExpanded: true,
                  decoration: _deco('Service Frequency', primaryColor),
                  items: const [
                    'Monthly',
                    'Quarterly',
                    'Half-yearly',
                    'Yearly',
                    'Custom',
                  ]
                      .map(
                        (e) => DropdownMenuItem(
                          value: e,
                          child: Text(e, overflow: TextOverflow.ellipsis),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => setState(() => _frequency = v ?? _frequency),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextFormField(
                  controller: _costController,
                  keyboardType: TextInputType.number,
                  decoration: _deco('Renewal Amount', primaryColor),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _serviceStatus,
            isExpanded: true,
            decoration: _deco('Service Status', primaryColor),
            items: const ['Active', 'Due', 'Expired', 'Cancelled']
                .map(
                  (e) => DropdownMenuItem(
                    value: e,
                    child: Text(e, overflow: TextOverflow.ellipsis),
                  ),
                )
                .toList(),
            onChanged: (v) =>
                setState(() => _serviceStatus = v ?? _serviceStatus),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _serviceScopeController,
            maxLines: 2,
            decoration: _deco('Service Scope / Description', primaryColor),
          ),
        ];

      case 'license_renewal':
        return [
          TextFormField(
            controller: _contractNoController,
            decoration: _deco('License Number / ID (optional)', primaryColor),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _issuingAuthorityController,
            decoration: _deco('Issuing Authority / Vendor', primaryColor),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _licenseHolderController,
            decoration: _deco('License Holder Name', primaryColor),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  controller: _costController,
                  keyboardType: TextInputType.number,
                  decoration: _deco('Renewal Fee', primaryColor),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextFormField(
                  controller: _licenseScopeController,
                  decoration: _deco('Scope / Quantity / Devices', primaryColor),
                ),
              ),
            ],
          ),
        ];

      case 'certificate_renewal':
        return [
          TextFormField(
            controller: _domainAssetController,
            decoration: _deco('Domain / System / Asset Covered', primaryColor),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _certSerialController,
            decoration: _deco('Certificate ID / Serial Number', primaryColor),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _issuingAuthorityController,
            decoration: _deco('Issued By / Certificate Authority', primaryColor),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  controller: _costController,
                  keyboardType: TextInputType.number,
                  decoration: _deco('Renewal Cost', primaryColor),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextFormField(
                  controller: _installLocationController,
                  decoration: _deco('Install Location / Server', primaryColor),
                ),
              ),
            ],
          ),
        ];

      case 'equipment_maintenance':
        return [
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  controller: _brandModelController,
                  decoration: _deco('Brand / Model', primaryColor),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextFormField(
                  controller: _serialNoController,
                  decoration: _deco('Serial Number', primaryColor),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _DatePickTile(
            label: 'Last Maintenance Date (optional)',
            value: _lastMaintenanceDate != null
                ? DateFormat('dd MMM yyyy').format(_lastMaintenanceDate!)
                : 'Select Date',
            icon: Icons.history_rounded,
            onTap: () async {
              final p = await _pickDate(_lastMaintenanceDate);
              if (p != null) setState(() => _lastMaintenanceDate = p);
            },
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _frequency,
                  isExpanded: true,
                  decoration: _deco('Maintenance Frequency', primaryColor),
                  items: const [
                    'Monthly',
                    'Quarterly',
                    'Half-yearly',
                    'Yearly',
                    'Custom',
                  ]
                      .map(
                        (e) => DropdownMenuItem(
                          value: e,
                          child: Text(e, overflow: TextOverflow.ellipsis),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => setState(() => _frequency = v ?? _frequency),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: _maintenanceType,
                  isExpanded: true,
                  decoration: _deco('Maintenance Type', primaryColor),
                  items: const [
                    'Preventive',
                    'Inspection',
                    'Cleaning',
                    'Calibration',
                    'Battery Replacement',
                    'Other',
                  ]
                      .map(
                        (e) => DropdownMenuItem(
                          value: e,
                          child: Text(e, overflow: TextOverflow.ellipsis),
                        ),
                      )
                      .toList(),
                  onChanged: (v) =>
                      setState(() => _maintenanceType = v ?? _maintenanceType),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  controller: _costController,
                  keyboardType: TextInputType.number,
                  decoration: _deco('Estimated Cost', primaryColor),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextFormField(
                  controller: _installLocationController,
                  decoration: _deco('Equipment Location', primaryColor),
                ),
              ),
            ],
          ),
        ];

      default:
        return [];
    }
  }

  InputDecoration _deco(String label, Color primaryColor, {String? hint}) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      filled: true,
      fillColor: const Color(0xFFF8FAFC),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: primaryColor, width: 1.8),
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  final String stepLabel;
  final Widget child;
  final Widget? trailing;

  const _SectionCard({
    required this.stepLabel,
    required this.child,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  stepLabel,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF0F172A),
                  ),
                ),
              ),
              ?trailing,
            ],
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

class _DatePickTile extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color? accentColor;
  final VoidCallback onTap;

  const _DatePickTile({
    required this.label,
    required this.value,
    required this.icon,
    this.accentColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = accentColor ?? const Color(0xFF334155);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: Color(0xFF64748B),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Icon(icon, size: 15, color: c),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    value,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: c,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CustomerSelectorSheet extends StatefulWidget {
  final List<ReminderCustomerOption> customers;
  final bool isLoading;
  final String customerType;

  const _CustomerSelectorSheet({
    required this.customers,
    required this.isLoading,
    required this.customerType,
  });

  @override
  State<_CustomerSelectorSheet> createState() => _CustomerSelectorSheetState();
}

class _CustomerSelectorSheetState extends State<_CustomerSelectorSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final primaryColor = ThemeService.instance.primaryColor;
    final filtered = widget.customers.where((c) {
      if (_query.isEmpty) return true;
      final q = _query.toLowerCase();
      return c.name.toLowerCase().contains(q) ||
          c.id.toLowerCase().contains(q) ||
          c.phone.toLowerCase().contains(q) ||
          c.email.toLowerCase().contains(q);
    }).toList();

    return Container(
      height: MediaQuery.of(context).size.height * 0.72,
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        children: [
          const SizedBox(height: 10),
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: const Color(0xFFCBD5E1),
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Select ${widget.customerType == 'amc' ? 'AMC' : 'Normal'} Customer',
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  onChanged: (v) => setState(() => _query = v.trim()),
                  decoration: InputDecoration(
                    hintText: 'Search name, ID, phone...',
                    prefixIcon: Icon(Icons.search_rounded, color: primaryColor),
                    filled: true,
                    fillColor: const Color(0xFFF8FAFC),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: widget.isLoading
                ? Center(child: CircularProgressIndicator(color: primaryColor))
                : filtered.isEmpty
                ? const Center(child: Text('No customers found.'))
                : ListView.separated(
                    padding: const EdgeInsets.all(14),
                    itemCount: filtered.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (ctx, i) {
                      final c = filtered[i];
                      return ListTile(
                        onTap: () => Navigator.pop(ctx, c),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: const BorderSide(color: Color(0xFFE2E8F0)),
                        ),
                        title: Text(
                          c.name,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          [
                            if (c.id.isNotEmpty) c.id,
                            if (c.phone.isNotEmpty) c.phone,
                            if (c.email.isNotEmpty) c.email,
                          ].join(' • '),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _BarcodeAssetPickerSheet extends StatefulWidget {
  final List<BarcodeAssetOption> assets;
  final bool isLoading;
  final String? customerFilterName;

  const _BarcodeAssetPickerSheet({
    required this.assets,
    required this.isLoading,
    this.customerFilterName,
  });

  @override
  State<_BarcodeAssetPickerSheet> createState() =>
      _BarcodeAssetPickerSheetState();
}

class _BarcodeAssetPickerSheetState extends State<_BarcodeAssetPickerSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final primaryColor = ThemeService.instance.primaryColor;
    final filtered = widget.assets.where((a) {
      if (_query.isEmpty) return true;
      final q = _query.toLowerCase();
      return a.barcode.toLowerCase().contains(q) ||
          a.productName.toLowerCase().contains(q) ||
          a.brandName.toLowerCase().contains(q) ||
          a.modelNumber.toLowerCase().contains(q) ||
          a.serialNumber.toLowerCase().contains(q) ||
          a.customerName.toLowerCase().contains(q);
    }).toList();

    return Container(
      height: MediaQuery.of(context).size.height * 0.72,
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        children: [
          const SizedBox(height: 10),
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: const Color(0xFFCBD5E1),
              borderRadius: BorderRadius.circular(10),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Link Existing Barcode / Asset',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 10),
                TextField(
                  onChanged: (v) => setState(() => _query = v.trim()),
                  decoration: InputDecoration(
                    hintText: 'Search barcode, product, brand, serial, customer...',
                    prefixIcon: Icon(
                      Icons.qr_code_scanner_rounded,
                      color: primaryColor,
                    ),
                    filled: true,
                    fillColor: const Color(0xFFF8FAFC),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: widget.isLoading
                ? Center(child: CircularProgressIndicator(color: primaryColor))
                : filtered.isEmpty
                ? const Center(child: Text('No barcode / asset records found.'))
                : ListView.separated(
                    padding: const EdgeInsets.all(14),
                    itemCount: filtered.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (ctx, i) {
                      final a = filtered[i];
                      return ListTile(
                        onTap: () => Navigator.pop(ctx, a),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: const BorderSide(color: Color(0xFFE2E8F0)),
                        ),
                        leading: const Icon(Icons.qr_code_2_rounded),
                        title: Text(
                          a.productName.isNotEmpty
                              ? a.productName
                              : (a.barcode.isNotEmpty ? a.barcode : a.docId),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          [
                            if (a.barcode.isNotEmpty) 'Barcode: ${a.barcode}',
                            if (a.customerName.isNotEmpty) a.customerName,
                            if (a.warrantyEndDate != null)
                              'Warranty End: ${DateFormat('dd/MM/yyyy').format(a.warrantyEndDate!)}',
                          ].join(' • '),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _AddCategoryItemDialog<T> extends StatefulWidget {
  final String title;
  final String? subtitle;
  final String labelText;
  final String hintText;
  final String emptyError;
  final List<String> existingNames;
  final String duplicateError;
  final String fallbackError;
  final Future<T> Function(String name) onSave;

  const _AddCategoryItemDialog({
    required this.title,
    this.subtitle,
    required this.labelText,
    required this.hintText,
    required this.emptyError,
    required this.existingNames,
    required this.duplicateError,
    required this.fallbackError,
    required this.onSave,
  });

  @override
  State<_AddCategoryItemDialog<T>> createState() =>
      _AddCategoryItemDialogState<T>();
}

class _AddCategoryItemDialogState<T> extends State<_AddCategoryItemDialog<T>> {
  final _ctrl = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
      ),
      title: Text(
        widget.title,
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
      ),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.subtitle != null && widget.subtitle!.isNotEmpty) ...[
              Text(
                widget.subtitle!,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF475569),
                ),
              ),
              const SizedBox(height: 10),
            ],
            TextFormField(
              controller: _ctrl,
              autofocus: true,
              enabled: !_saving,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: widget.labelText,
                hintText: widget.hintText,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              validator: (v) {
                final trimmed = (v ?? '').trim();
                if (trimmed.isEmpty) {
                  return widget.emptyError;
                }
                final dup = widget.existingNames.any(
                  (n) => n.trim().toLowerCase() == trimmed.toLowerCase(),
                );
                if (dup) {
                  return widget.duplicateError;
                }
                return null;
              },
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: const TextStyle(
                  fontSize: 12,
                  color: Color(0xFFDC2626),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: _saving
              ? null
              : () async {
                  if (!(_formKey.currentState?.validate() ?? false)) return;
                  setState(() {
                    _saving = true;
                    _error = null;
                  });
                  try {
                    final nav = Navigator.of(context);
                    final added = await widget.onSave(_ctrl.text.trim());
                    if (mounted) nav.pop(added);
                  } catch (e) {
                    if (!mounted) return;
                    setState(() {
                      _saving = false;
                      _error = ReminderService.formatErrorMessage(
                        e,
                        fallback: widget.fallbackError,
                      );
                    });
                  }
                },
          child: _saving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Save'),
        ),
      ],
    );
  }
}
