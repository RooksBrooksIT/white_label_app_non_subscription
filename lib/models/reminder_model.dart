import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

enum ReminderStatus {
  upcoming,
  dueSoon,
  notified,
  completed,
  renewed,
  expired,
  cancelled,
}

extension ReminderStatusExt on ReminderStatus {
  String get wireValue {
    switch (this) {
      case ReminderStatus.upcoming:
        return 'upcoming';
      case ReminderStatus.dueSoon:
        return 'due_soon';
      case ReminderStatus.notified:
        return 'notified';
      case ReminderStatus.completed:
        return 'completed';
      case ReminderStatus.renewed:
        return 'renewed';
      case ReminderStatus.expired:
        return 'expired';
      case ReminderStatus.cancelled:
        return 'cancelled';
    }
  }

  String get label {
    switch (this) {
      case ReminderStatus.upcoming:
        return 'Upcoming';
      case ReminderStatus.dueSoon:
        return 'Due Soon';
      case ReminderStatus.notified:
        return 'Notified';
      case ReminderStatus.completed:
        return 'Completed';
      case ReminderStatus.renewed:
        return 'Renewed';
      case ReminderStatus.expired:
        return 'Expired';
      case ReminderStatus.cancelled:
        return 'Cancelled';
    }
  }

  Color get color {
    switch (this) {
      case ReminderStatus.upcoming:
        return const Color(0xFF0284C7);
      case ReminderStatus.dueSoon:
        return const Color(0xFFD97706);
      case ReminderStatus.notified:
        return const Color(0xFF7C3AED);
      case ReminderStatus.completed:
        return const Color(0xFF16A34A);
      case ReminderStatus.renewed:
        return const Color(0xFF0D9488);
      case ReminderStatus.expired:
        return const Color(0xFFDC2626);
      case ReminderStatus.cancelled:
        return const Color(0xFF64748B);
    }
  }

  bool get isTerminal =>
      this == ReminderStatus.completed ||
      this == ReminderStatus.renewed ||
      this == ReminderStatus.cancelled;

  static ReminderStatus fromWire(String? value) {
    switch ((value ?? '').toLowerCase().trim()) {
      case 'due_soon':
        return ReminderStatus.dueSoon;
      case 'notified':
        return ReminderStatus.notified;
      case 'completed':
        return ReminderStatus.completed;
      case 'renewed':
        return ReminderStatus.renewed;
      case 'expired':
        return ReminderStatus.expired;
      case 'cancelled':
      case 'canceled':
        return ReminderStatus.cancelled;
      default:
        return ReminderStatus.upcoming;
    }
  }
}

class ReminderCategoryMeta {
  final String key;
  final String label;
  final String description;
  final IconData icon;
  final Color color;
  final List<String> subcategories;
  final String itemNameLabel;
  final String startDateLabel;
  final bool startDateRequired;
  final String dueDateLabel;
  final bool supportsBarcodeLink;

  const ReminderCategoryMeta({
    required this.key,
    required this.label,
    required this.description,
    required this.icon,
    required this.color,
    required this.subcategories,
    required this.itemNameLabel,
    required this.startDateLabel,
    required this.startDateRequired,
    required this.dueDateLabel,
    this.supportsBarcodeLink = true,
  });
}

class ReminderCategoryCatalog {
  ReminderCategoryCatalog._();

  static const List<ReminderCategoryMeta> categories = [
    ReminderCategoryMeta(
      key: 'software_renewal',
      label: 'Software Renewal',
      description: 'Licenses, subscriptions & periodic software renewals',
      icon: Icons.apps_rounded,
      color: Color(0xFF2563EB),
      itemNameLabel: 'Software / Product Name *',
      startDateLabel: 'Installation / Activation Date *',
      startDateRequired: true,
      dueDateLabel: 'Renewal / Expiry Date *',
      subcategories: [
        'Antivirus / Endpoint Security',
        'Operating System License',
        'Accounting / Billing Software',
        'CRM / ERP Software',
        'Office / Productivity Software',
        'Backup / Cloud Storage Subscription',
        'Design / Engineering Software',
        'Remote Access / Monitoring Software',
        'Other Software',
      ],
    ),
    ReminderCategoryMeta(
      key: 'amc_renewal',
      label: 'AMC Renewal',
      description: 'Annual Maintenance Contracts for customer systems',
      icon: Icons.verified_user_rounded,
      color: Color(0xFF16A34A),
      itemNameLabel: 'AMC / Contract Name *',
      startDateLabel: 'Contract Start Date *',
      startDateRequired: true,
      dueDateLabel: 'Contract End / Renewal Date *',
      subcategories: [
        'CCTV AMC',
        'Computer / Laptop AMC',
        'Server AMC',
        'Printer / Scanner AMC',
        'Networking / Wi-Fi AMC',
        'Biometric / Access Control AMC',
        'UPS / Power Backup AMC',
        'Fire Alarm / Safety System AMC',
        'Other Equipment AMC',
      ],
    ),
    ReminderCategoryMeta(
      key: 'service_renewal',
      label: 'Service Renewal',
      description: 'Recurring service agreements & managed support',
      icon: Icons.miscellaneous_services_rounded,
      color: Color(0xFF0D9488),
      itemNameLabel: 'Service Name *',
      startDateLabel: 'Service Start Date *',
      startDateRequired: true,
      dueDateLabel: 'Next Renewal Date *',
      supportsBarcodeLink: false,
      subcategories: [
        'IT Support Contract',
        'Network / Wi-Fi Support',
        'Cloud Hosting / Server Support',
        'Website / Domain Management Service',
        'Software Support Contract',
        'Security System Maintenance',
        'Data Backup / Recovery Service',
        'Managed Service Agreement',
        'Other Recurring Service',
      ],
    ),
    ReminderCategoryMeta(
      key: 'license_renewal',
      label: 'License Renewal',
      description: 'Device, network, business or technical licenses',
      icon: Icons.badge_rounded,
      color: Color(0xFFD97706),
      itemNameLabel: 'License Name *',
      startDateLabel: 'Issue / Activation Date',
      startDateRequired: false,
      dueDateLabel: 'Expiry / Renewal Date *',
      subcategories: [
        'Device / Product License',
        'Network Equipment License',
        'Security / Surveillance License',
        'Business / Trade License',
        'Professional / Technical License',
        'User / Access License',
        'Other License',
      ],
    ),
    ReminderCategoryMeta(
      key: 'certificate_renewal',
      label: 'Certificate Renewal',
      description: 'SSL/TLS, security, domain & compliance certificates',
      icon: Icons.security_rounded,
      color: Color(0xFF7C3AED),
      itemNameLabel: 'Certificate Name *',
      startDateLabel: 'Issue Date',
      startDateRequired: false,
      dueDateLabel: 'Expiry / Renewal Date *',
      subcategories: [
        'SSL / TLS Certificate',
        'Domain Validation Certificate',
        'Code Signing Certificate',
        'Email Security Certificate',
        'VPN / Authentication Certificate',
        'Digital Signature Certificate',
        'Compliance / Inspection Certificate',
        'Other Certificate',
      ],
    ),
    ReminderCategoryMeta(
      key: 'equipment_maintenance',
      label: 'Equipment Maintenance',
      description: 'Preventive servicing & scheduled equipment maintenance',
      icon: Icons.build_rounded,
      color: Color(0xFFE11D48),
      itemNameLabel: 'Equipment Name *',
      startDateLabel: 'Installation / Purchase Date',
      startDateRequired: false,
      dueDateLabel: 'Next Maintenance Due Date *',
      subcategories: [
        'CCTV Camera / DVR / NVR Maintenance',
        'Computer / Laptop Maintenance',
        'Server Maintenance',
        'Printer / Scanner Maintenance',
        'Networking Equipment Maintenance',
        'UPS / Battery Maintenance',
        'Biometric / Access Control Maintenance',
        'Fire / Safety Equipment Maintenance',
        'Other Equipment Maintenance',
      ],
    ),
  ];

  static ReminderCategoryMeta? byKey(String? key) {
    if (key == null) return null;
    for (final c in categories) {
      if (c.key == key) return c;
    }
    return null;
  }
}

DateTime? parseReminderTimestamp(dynamic value) {
  if (value == null) return null;
  if (value is Timestamp) return value.toDate().toLocal();
  if (value is DateTime) return value.toLocal();
  if (value is int) {
    return DateTime.fromMillisecondsSinceEpoch(value, isUtc: true).toLocal();
  }
  if (value is String) return DateTime.tryParse(value)?.toLocal();
  return null;
}

DateTime endOfLocalCalendarDay(DateTime date) {
  final local = date.toLocal();
  return DateTime(local.year, local.month, local.day, 23, 59, 59, 999);
}

class ReminderScheduleEntry {
  final String scheduleId;
  final DateTime scheduledAt;
  final bool isPostExpiryFollowUp;
  final String label;
  final String status; // 'pending' | 'sent' | 'cancelled' | 'failed'
  final DateTime? sentAt;
  final bool inAppDelivered;
  final bool pushDelivered;
  final bool emailDelivered;
  final String? errorMessage;

  const ReminderScheduleEntry({
    required this.scheduleId,
    required this.scheduledAt,
    this.isPostExpiryFollowUp = false,
    this.label = '',
    this.status = 'pending',
    this.sentAt,
    this.inAppDelivered = false,
    this.pushDelivered = false,
    this.emailDelivered = false,
    this.errorMessage,
  });

  ReminderScheduleEntry copyWith({
    String? scheduleId,
    DateTime? scheduledAt,
    bool? isPostExpiryFollowUp,
    String? label,
    String? status,
    DateTime? sentAt,
    bool? inAppDelivered,
    bool? pushDelivered,
    bool? emailDelivered,
    String? errorMessage,
  }) {
    return ReminderScheduleEntry(
      scheduleId: scheduleId ?? this.scheduleId,
      scheduledAt: scheduledAt ?? this.scheduledAt,
      isPostExpiryFollowUp: isPostExpiryFollowUp ?? this.isPostExpiryFollowUp,
      label: label ?? this.label,
      status: status ?? this.status,
      sentAt: sentAt ?? this.sentAt,
      inAppDelivered: inAppDelivered ?? this.inAppDelivered,
      pushDelivered: pushDelivered ?? this.pushDelivered,
      emailDelivered: emailDelivered ?? this.emailDelivered,
      errorMessage: errorMessage ?? this.errorMessage,
    );
  }

  Map<String, dynamic> toCallableMap() {
    return {
      'scheduleId': scheduleId,
      'scheduledAtMs': scheduledAt.toUtc().millisecondsSinceEpoch,
      'isPostExpiryFollowUp': isPostExpiryFollowUp,
      'label': label,
      'status': status,
      if (sentAt != null) 'sentAtMs': sentAt!.toUtc().millisecondsSinceEpoch,
      'inAppDelivered': inAppDelivered,
      'pushDelivered': pushDelivered,
      'emailDelivered': emailDelivered,
      if (errorMessage != null) 'errorMessage': errorMessage,
    };
  }

  factory ReminderScheduleEntry.fromMap(Map<String, dynamic> map) {
    return ReminderScheduleEntry(
      scheduleId: (map['scheduleId'] ?? '').toString(),
      scheduledAt:
          parseReminderTimestamp(map['scheduledAt']) ?? DateTime.now(),
      isPostExpiryFollowUp: map['isPostExpiryFollowUp'] == true,
      label: (map['label'] ?? '').toString(),
      status: (map['status'] ?? 'pending').toString().toLowerCase(),
      sentAt: parseReminderTimestamp(map['sentAt']),
      inAppDelivered: map['inAppDelivered'] == true,
      pushDelivered: map['pushDelivered'] == true,
      emailDelivered: map['emailDelivered'] == true,
      errorMessage: map['errorMessage']?.toString(),
    );
  }
}

class ReminderAttachment {
  final String name;
  final String url;
  final String type;

  const ReminderAttachment({
    required this.name,
    required this.url,
    this.type = 'file',
  });

  Map<String, dynamic> toMap() => {'name': name, 'url': url, 'type': type};

  factory ReminderAttachment.fromMap(Map<String, dynamic> map) {
    return ReminderAttachment(
      name: (map['name'] ?? 'Attachment').toString(),
      url: (map['url'] ?? '').toString(),
      type: (map['type'] ?? 'file').toString(),
    );
  }
}

class ReminderRecord {
  final String id;
  final String tenantId;
  final String reminderTitle;
  final String customerType; // 'amc' | 'normal'
  final String customerId;
  final String customerName;
  final String customerPhone;
  final String customerEmail;
  final String mainCategory;
  final String mainCategoryLabel;
  final String subcategory;
  final String itemName;
  final String referenceId;
  final String linkedBarcodeDocId;
  final String linkedBarcode;
  final String linkedAssetSummary;
  final DateTime? startDate;
  final DateTime dueDate;
  final Map<String, dynamic> categoryDetails;
  final List<ReminderScheduleEntry> reminderSchedules;
  final bool inAppChannel;
  final bool emailChannel;
  final String assignedStaffId;
  final String assignedStaffName;
  final String linkedTicketId;
  final String notes;
  final List<ReminderAttachment> attachments;
  final int timezoneOffsetMinutes;
  final String timezoneName;
  final String organizationEmail;
  final String rawStatus;
  final DateTime? lastNotifiedAt;
  final DateTime? completedAt;
  final DateTime? renewedAt;
  final DateTime? cancelledAt;
  final String cancellationReason;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const ReminderRecord({
    required this.id,
    required this.tenantId,
    required this.reminderTitle,
    required this.customerType,
    required this.customerId,
    required this.customerName,
    required this.customerPhone,
    required this.customerEmail,
    required this.mainCategory,
    required this.mainCategoryLabel,
    required this.subcategory,
    required this.itemName,
    this.referenceId = '',
    this.linkedBarcodeDocId = '',
    this.linkedBarcode = '',
    this.linkedAssetSummary = '',
    this.startDate,
    required this.dueDate,
    this.categoryDetails = const {},
    this.reminderSchedules = const [],
    this.inAppChannel = true,
    this.emailChannel = true,
    this.assignedStaffId = '',
    this.assignedStaffName = '',
    this.linkedTicketId = '',
    this.notes = '',
    this.attachments = const [],
    this.timezoneOffsetMinutes = 0,
    this.timezoneName = '',
    this.organizationEmail = '',
    this.rawStatus = 'upcoming',
    this.lastNotifiedAt,
    this.completedAt,
    this.renewedAt,
    this.cancelledAt,
    this.cancellationReason = '',
    this.createdAt,
    this.updatedAt,
  });

  bool get isAmcCustomer => customerType.toLowerCase() == 'amc';

  ReminderCategoryMeta? get categoryMeta =>
      ReminderCategoryCatalog.byKey(mainCategory);

  DateTime? get nextPendingScheduleAt {
    final pending = reminderSchedules
        .where((s) => s.status == 'pending')
        .toList()
      ..sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));
    return pending.isNotEmpty ? pending.first.scheduledAt : null;
  }

  ReminderStatus get effectiveStatus {
    final parsedRaw = ReminderStatusExt.fromWire(rawStatus);
    if (parsedRaw.isTerminal) return parsedRaw;

    final now = DateTime.now();
    if (now.isAfter(endOfLocalCalendarDay(dueDate))) {
      return ReminderStatus.expired;
    }

    final hasSent = reminderSchedules.any((s) => s.status == 'sent');
    if (hasSent || parsedRaw == ReminderStatus.notified) {
      return ReminderStatus.notified;
    }

    final dueWithin7Days =
        endOfLocalCalendarDay(dueDate).difference(now).inHours <= 7 * 24;
    final nextPendingWithin48h = reminderSchedules.any(
      (s) =>
          s.status == 'pending' &&
          !s.scheduledAt.isBefore(now) &&
          s.scheduledAt.difference(now).inHours <= 48,
    );

    if (dueWithin7Days || nextPendingWithin48h) {
      return ReminderStatus.dueSoon;
    }
    return ReminderStatus.upcoming;
  }

  factory ReminderRecord.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data() ?? <String, dynamic>{};
    final now = DateTime.now();
    final channels = (data['notificationChannels'] is Map)
        ? Map<String, dynamic>.from(data['notificationChannels'] as Map)
        : <String, dynamic>{};

    final rawSchedules = (data['reminderSchedules'] is List)
        ? (data['reminderSchedules'] as List)
            .whereType<Map>()
            .map(
              (m) => ReminderScheduleEntry.fromMap(
                Map<String, dynamic>.from(m),
              ),
            )
            .toList()
        : <ReminderScheduleEntry>[];
    rawSchedules.sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));

    final rawAttachments = (data['attachments'] is List)
        ? (data['attachments'] as List)
            .whereType<Map>()
            .map(
              (m) =>
                  ReminderAttachment.fromMap(Map<String, dynamic>.from(m)),
            )
            .toList()
        : <ReminderAttachment>[];

    final catKey = (data['mainCategory'] ?? '').toString();
    final meta = ReminderCategoryCatalog.byKey(catKey);

    return ReminderRecord(
      id: doc.id,
      tenantId: (data['tenantId'] ?? '').toString(),
      reminderTitle: (data['reminderTitle'] ?? '').toString(),
      customerType: (data['customerType'] ?? 'normal').toString().toLowerCase(),
      customerId: (data['customerId'] ?? '').toString(),
      customerName: (data['customerName'] ?? '').toString(),
      customerPhone: (data['customerPhone'] ?? '').toString(),
      customerEmail: (data['customerEmail'] ?? '').toString(),
      mainCategory: catKey,
      mainCategoryLabel:
          (data['mainCategoryLabel'] ?? meta?.label ?? catKey).toString(),
      subcategory: (data['subcategory'] ?? '').toString(),
      itemName: (data['itemName'] ?? '').toString(),
      referenceId: (data['referenceId'] ?? '').toString(),
      linkedBarcodeDocId: (data['linkedBarcodeDocId'] ?? '').toString(),
      linkedBarcode: (data['linkedBarcode'] ?? '').toString(),
      linkedAssetSummary: (data['linkedAssetSummary'] ?? '').toString(),
      startDate: parseReminderTimestamp(data['startDate']),
      dueDate: parseReminderTimestamp(data['dueDate']) ?? now,
      categoryDetails: (data['categoryDetails'] is Map)
          ? Map<String, dynamic>.from(data['categoryDetails'] as Map)
          : <String, dynamic>{},
      reminderSchedules: rawSchedules,
      inAppChannel: channels['inApp'] != false,
      emailChannel: channels['email'] != false,
      assignedStaffId: (data['assignedStaffId'] ?? '').toString(),
      assignedStaffName: (data['assignedStaffName'] ?? '').toString(),
      linkedTicketId: (data['linkedTicketId'] ?? '').toString(),
      notes: (data['notes'] ?? '').toString(),
      attachments: rawAttachments,
      timezoneOffsetMinutes:
          (data['timezoneOffsetMinutes'] as num?)?.toInt() ??
              now.timeZoneOffset.inMinutes,
      timezoneName: (data['timezoneName'] ?? now.timeZoneName).toString(),
      organizationEmail: (data['organizationEmail'] ?? '').toString(),
      rawStatus: (data['status'] ?? 'upcoming').toString(),
      lastNotifiedAt: parseReminderTimestamp(data['lastNotifiedAt']),
      completedAt: parseReminderTimestamp(data['completedAt']),
      renewedAt: parseReminderTimestamp(data['renewedAt']),
      cancelledAt: parseReminderTimestamp(data['cancelledAt']),
      cancellationReason: (data['cancellationReason'] ?? '').toString(),
      createdAt: parseReminderTimestamp(data['createdAt']),
      updatedAt: parseReminderTimestamp(data['updatedAt']),
    );
  }
}

class ReminderHistoryEntry {
  final String id;
  final String action;
  final String actorName;
  final String actorEmail;
  final String details;
  final String? previousStatus;
  final String? newStatus;
  final DateTime timestamp;

  const ReminderHistoryEntry({
    required this.id,
    required this.action,
    required this.actorName,
    required this.actorEmail,
    required this.details,
    this.previousStatus,
    this.newStatus,
    required this.timestamp,
  });

  factory ReminderHistoryEntry.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data() ?? <String, dynamic>{};
    return ReminderHistoryEntry(
      id: doc.id,
      action: (data['action'] ?? '').toString(),
      actorName: (data['actorName'] ?? 'System').toString(),
      actorEmail: (data['actorEmail'] ?? '').toString(),
      details: (data['details'] ?? '').toString(),
      previousStatus: data['previousStatus']?.toString(),
      newStatus: data['newStatus']?.toString(),
      timestamp: parseReminderTimestamp(data['timestamp']) ?? DateTime.now(),
    );
  }
}

class ReminderCustomerOption {
  final String id;
  final String name;
  final String phone;
  final String email;
  final String address;
  final String customerType; // 'amc' | 'normal'

  const ReminderCustomerOption({
    required this.id,
    required this.name,
    required this.phone,
    required this.email,
    required this.address,
    required this.customerType,
  });

  bool get isAmc => customerType == 'amc';
}

class BarcodeAssetOption {
  final String docId;
  final String barcode;
  final String productName;
  final String brandName;
  final String modelNumber;
  final String serialNumber;
  final String customerId;
  final String customerName;
  final String customerPhone;
  final DateTime? warrantyStartDate;
  final DateTime? warrantyEndDate;

  const BarcodeAssetOption({
    required this.docId,
    required this.barcode,
    required this.productName,
    required this.brandName,
    required this.modelNumber,
    required this.serialNumber,
    required this.customerId,
    required this.customerName,
    required this.customerPhone,
    this.warrantyStartDate,
    this.warrantyEndDate,
  });

  String get displaySummary {
    final parts = <String>[
      if (productName.isNotEmpty) productName,
      if (brandName.isNotEmpty) brandName,
      if (modelNumber.isNotEmpty) modelNumber,
      if (barcode.isNotEmpty) 'Barcode: $barcode',
    ];
    return parts.join(' • ');
  }

  factory BarcodeAssetOption.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final d = doc.data() ?? <String, dynamic>{};
    return BarcodeAssetOption(
      docId: doc.id,
      barcode: (d['barcode'] ?? '').toString().trim(),
      productName: (d['productName'] ?? '').toString().trim(),
      brandName: (d['brandName'] ?? '').toString().trim(),
      modelNumber: (d['modelNumber'] ?? '').toString().trim(),
      serialNumber: (d['serialNumber'] ?? '').toString().trim(),
      customerId: (d['customerId'] ?? '').toString().trim(),
      customerName: (d['customerName'] ?? '').toString().trim(),
      customerPhone: (d['customerPhone'] ?? '').toString().trim(),
      warrantyStartDate: parseReminderTimestamp(d['warrantyStartDate']),
      warrantyEndDate: parseReminderTimestamp(d['warrantyEndDate']),
    );
  }
}

class StaffMemberOption {
  final String id;
  final String name;
  final String roleLabel;
  final String email;
  final String phone;

  const StaffMemberOption({
    required this.id,
    required this.name,
    required this.roleLabel,
    this.email = '',
    this.phone = '',
  });
}

class RemindersAccessResult {
  final bool eligible;
  final String? planName;
  final String status;
  final DateTime? expiresAt;
  final String? reason;
  final String? organizationEmail;

  const RemindersAccessResult({
    required this.eligible,
    this.planName,
    required this.status,
    this.expiresAt,
    this.reason,
    this.organizationEmail,
  });
}

/// Optional context passed when configuring a reminder from an Admin ticket
/// creation flow or an existing customer-raised / admin ticket detail sheet.
class ReminderTicketContext {
  final String ticketId;
  final String customerId;
  final String customerType;
  final String customerName;
  final String customerPhone;
  final String customerEmail;
  final String customerAddress;
  final String jobType;
  final String deviceType;
  final String deviceBrand;
  final String issueDescription;
  final String assignedEmployee;
  final String assignedEngineerId;

  const ReminderTicketContext({
    required this.ticketId,
    this.customerId = '',
    this.customerType = 'normal',
    this.customerName = '',
    this.customerPhone = '',
    this.customerEmail = '',
    this.customerAddress = '',
    this.jobType = 'Service',
    this.deviceType = '',
    this.deviceBrand = '',
    this.issueDescription = '',
    this.assignedEmployee = '',
    this.assignedEngineerId = '',
  });

  static String _clean(String raw) {
    final v = raw.trim();
    if (v.isEmpty ||
        v.toLowerCase() == 'n/a' ||
        v.toLowerCase() == 'null' ||
        v.toLowerCase() == 'none' ||
        v.toLowerCase() == 'not assigned') {
      return '';
    }
    return v;
  }

  /// Normalizes ticket customer types (`AMC`, `amc`, `existing`, `new`, etc.)
  /// to the reminder module's canonical customer types (`'amc'` or `'normal'`).
  String get normalizedCustomerType {
    final lower = customerType.trim().toLowerCase();
    if (lower.contains('amc')) return 'amc';
    if (customerId.trim().toUpperCase().startsWith('AMC') ||
        ticketId.trim().toUpperCase().startsWith('AMC') ||
        jobType.trim().toLowerCase() == 'amc') {
      return 'amc';
    }
    return 'normal';
  }

  String get cleanDeviceType => _clean(deviceType);
  String get cleanDeviceBrand => _clean(deviceBrand);
  String get cleanIssueDescription => _clean(issueDescription);
  String get cleanAssignedEmployee => _clean(assignedEmployee);

  String get suggestedMainCategory {
    final combined =
        '$jobType $cleanDeviceType $cleanDeviceBrand $cleanIssueDescription'
            .toLowerCase();
    if (combined.contains('antivirus') ||
        combined.contains('software') ||
        combined.contains('tally') ||
        combined.contains('erp') ||
        combined.contains('crm') ||
        combined.contains('microsoft office') ||
        combined.contains('subscription')) {
      return 'software_renewal';
    }
    if (combined.contains('certificate') || combined.contains('ssl')) {
      return 'certificate_renewal';
    }
    if (combined.contains('amc') ||
        (normalizedCustomerType == 'amc' &&
            jobType.trim().toLowerCase() == 'service')) {
      return 'amc_renewal';
    }
    if (cleanDeviceType.isNotEmpty ||
        jobType.trim().toLowerCase() == 'delivery' ||
        jobType.trim().toLowerCase() == 'product') {
      return 'equipment_maintenance';
    }
    return 'service_renewal';
  }

  String get suggestedSubcategory {
    final catKey = suggestedMainCategory;
    final meta = ReminderCategoryCatalog.byKey(catKey);
    if (meta == null || meta.subcategories.isEmpty) {
      return 'Other Equipment Maintenance';
    }
    final combined =
        '$cleanDeviceType $cleanDeviceBrand $cleanIssueDescription'.toLowerCase();
    final keywordPairs = <List<String>>[
      ['antivirus', 'antivirus'],
      ['endpoint', 'antivirus'],
      ['cctv', 'cctv'],
      ['camera', 'cctv'],
      ['dvr', 'cctv'],
      ['nvr', 'cctv'],
      ['laptop', 'computer'],
      ['computer', 'computer'],
      ['desktop', 'computer'],
      ['pc', 'computer'],
      ['server', 'server'],
      ['printer', 'printer'],
      ['scanner', 'printer'],
      ['wifi', 'network'],
      ['wi-fi', 'network'],
      ['router', 'network'],
      ['network', 'network'],
      ['ups', 'ups'],
      ['battery', 'ups'],
      ['biometric', 'biometric'],
      ['access control', 'biometric'],
    ];
    for (final pair in keywordPairs) {
      if (combined.contains(pair[0])) {
        for (final sub in meta.subcategories) {
          if (sub.toLowerCase().contains(pair[1])) {
            return sub;
          }
        }
      }
    }
    return meta.subcategories.first;
  }

  String get suggestedItemName {
    final parts = <String>[
      if (cleanDeviceBrand.isNotEmpty) cleanDeviceBrand,
      if (cleanDeviceType.isNotEmpty) cleanDeviceType,
    ];
    if (parts.isNotEmpty) {
      return parts.join(' ');
    }
    if (cleanIssueDescription.isNotEmpty) {
      final singleLine =
          cleanIssueDescription.replaceAll(RegExp(r'\s+'), ' ').trim();
      return singleLine.length > 60
          ? '${singleLine.substring(0, 60)}...'
          : singleLine;
    }
    return ticketId.trim().isNotEmpty
        ? 'Ticket ${ticketId.trim()}'
        : 'Ticket Follow-Up';
  }

  String get suggestedBrandModel {
    final parts = <String>[
      if (cleanDeviceBrand.isNotEmpty) cleanDeviceBrand,
      if (cleanDeviceType.isNotEmpty) cleanDeviceType,
    ];
    return parts.join(' ');
  }

  String get suggestedNotes {
    final lines = <String>[
      if (ticketId.trim().isNotEmpty) 'Linked Ticket ID: ${ticketId.trim()}',
      if (cleanIssueDescription.isNotEmpty)
        'Ticket Details: $cleanIssueDescription',
    ];
    return lines.join('\n');
  }
}
