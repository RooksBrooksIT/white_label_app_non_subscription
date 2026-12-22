import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:subscription_rooks_app/utils/responsive_wrapper.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:image_picker/image_picker.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:intl/intl.dart';
import 'package:subscription_rooks_app/frontend/screens/engineer_barcode_identifier.dart';
import 'package:subscription_rooks_app/frontend/screens/engineer_barcode_scanner_page.dart';
import 'package:subscription_rooks_app/frontend/screens/engineer_notifications_page.dart';
import 'package:subscription_rooks_app/frontend/screens/engineer_reminder_detail_screen.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:subscription_rooks_app/frontend/screens/engineer_office_pay_qr_screen.dart';
import 'package:subscription_rooks_app/frontend/screens/engineer_login_page.dart';
import 'package:subscription_rooks_app/services/auth_state_service.dart';
import 'package:url_launcher/url_launcher.dart';
import 'dart:io';
import 'package:subscription_rooks_app/services/firestore_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:geolocator/geolocator.dart';
import 'package:subscription_rooks_app/services/location_service.dart';
import 'package:subscription_rooks_app/services/notification_service.dart';
import 'package:subscription_rooks_app/services/theme_service.dart';
import 'package:subscription_rooks_app/services/storage_service.dart';
import 'package:subscription_rooks_app/widgets/organization_brand_logo.dart';
import 'package:subscription_rooks_app/services/attendance_service.dart';
import 'package:subscription_rooks_app/frontend/screens/engineer_location_screen.dart';
import 'package:subscription_rooks_app/services/app_tour_service.dart';
import 'package:subscription_rooks_app/widgets/interactive_tour/tour_step_model.dart';

final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin =
    FlutterLocalNotificationsPlugin();

class EngineerStatusConfig {
  static const String assigned = 'Assigned';
  static const String inProgress = 'In Progress';
  static const String underObservation = 'Under Observation';
  static const String pendingForSpares = 'Pending for Spares';
  static const String pendingForApproval = 'Pending for Approval';
  static const String completed = 'Completed';
  static const String delivered = 'Delivered';
  static const String notDelivered = 'Not Delivered';
  static const String cancelled = 'Cancelled';

  static const List<String> serviceEditableStatuses = [
    assigned,
    inProgress,
    underObservation,
    pendingForSpares,
    pendingForApproval,
    completed,
  ];

  static const List<String> deliveryEditableStatuses = [
    delivered,
    notDelivered,
  ];

  static const List<String> filterTabStatuses = [
    assigned,
    inProgress,
    pendingForApproval,
    pendingForSpares,
    underObservation,
    notDelivered,
    delivered,
  ];

  /// Normalizes case variants and legacy status strings into canonical Engineer Module statuses.
  static String normalize(String? rawStatus) {
    final s = (rawStatus ?? '').trim();
    if (s.isEmpty) return assigned;
    final lower = s.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    if (lower.contains('cancel')) return cancelled;
    switch (lower) {
      case 'assigned':
      case 'open':
        return assigned;
      case 'in progress':
      case 'inprogress':
      case 'in_progress':
      case 'in-progress':
      case 'on progress':
      case 'work in progress':
      case 'wip':
        return inProgress;
      case 'pending for approval':
      case 'pending for approval (pfa)':
      case 'pending approval':
      case 'pfa':
        return pendingForApproval;
      case 'pending for spares':
      case 'pending for spares (pfs)':
      case 'pending spares':
      case 'pfs':
        return pendingForSpares;
      case 'under observation':
      case 'under the observation':
      case 'observation':
      case 'on hold':
      case 'on - hold':
      case 'on-hold':
        return underObservation;
      case 'not delivered':
      case 'not_delivered':
      case 'not-delivered':
        return notDelivered;
      case 'delivered':
        return delivered;
      case 'completed':
      case 'complete':
      case 'closed':
      case 'close':
        return completed;
      default:
        if (lower.contains('progress')) return inProgress;
        if (lower.contains('spare')) return pendingForSpares;
        if (lower.contains('approval')) return pendingForApproval;
        if (lower.contains('observation')) return underObservation;
        if (lower.contains('complete')) return completed;
        return s;
    }
  }

  static String shortLabel(String status) {
    switch (normalize(status)) {
      case pendingForApproval:
        return 'Pending';
      case pendingForSpares:
        return 'Spares';
      case underObservation:
        return 'Observation';
      case assigned:
        return 'Assigned';
      case inProgress:
        return 'In Progress';
      case notDelivered:
        return 'Not Delivered';
      case delivered:
        return 'Delivered';
      case cancelled:
        return 'Cancelled';
      default:
        return status;
    }
  }

  static Map<String, dynamic> badgeStyle(
    String status, {
    bool forceCancelled = false,
  }) {
    const statusMap = <String, Map<String, dynamic>>{
      completed: {
        'color': Color(0xFF10B981),
        'icon': Icons.check_circle_outline,
        'text': 'Completed',
      },
      assigned: {
        'color': Color(0xFF10B981),
        'icon': Icons.assignment_ind_outlined,
        'text': 'Assigned',
      },
      inProgress: {
        'color': Color(0xFF0284C7),
        'icon': Icons.autorenew_rounded,
        'text': 'In Progress',
      },
      delivered: {
        'color': Color(0xFF10B981),
        'icon': Icons.local_shipping_outlined,
        'text': 'Delivered',
      },
      notDelivered: {
        'color': Color(0xFFDC2626),
        'icon': Icons.cancel_schedule_send_outlined,
        'text': 'Not Delivered',
      },
      pendingForApproval: {
        'color': Color(0xFF8B5CF6),
        'icon': Icons.hourglass_empty_rounded,
        'text': 'Pending',
      },
      pendingForSpares: {
        'color': Color(0xFFF59E0B),
        'icon': Icons.settings_input_component_outlined,
        'text': 'Spares',
      },
      underObservation: {
        'color': Color(0xFF06B6D4),
        'icon': Icons.visibility_outlined,
        'text': 'Observation',
      },
      cancelled: {
        'color': Color(0xFFDC2626),
        'bgColor': Color(0xFFFEF2F2),
        'borderColor': Color(0xFFFCA5A5),
        'icon': Icons.cancel_outlined,
        'text': 'Cancelled',
      },
    };

    final normalized = normalize(status);
    if (forceCancelled ||
        normalized == cancelled ||
        status.toLowerCase().contains('cancel')) {
      return statusMap[cancelled]!;
    }
    return statusMap[normalized] ??
        {
          'color': const Color(0xFF64748B),
          'icon': Icons.help_outline,
          'text': status,
        };
  }
}

class ProfessionalTheme {
  static Color primary(BuildContext context) => Theme.of(context).primaryColor;
  static Color primaryDark(BuildContext context) =>
      Theme.of(context).primaryColor;
  static Color primaryLight(BuildContext context) =>
      Theme.of(context).primaryColor.withValues(alpha: 0.8);
  static Color primaryExtraLight(BuildContext context) =>
      Theme.of(context).primaryColor.withValues(alpha: 0.1);

  static Color background(BuildContext context) =>
      Theme.of(context).scaffoldBackgroundColor;
  static Color surface(BuildContext context) => Theme.of(context).cardColor;
  static Color surfaceElevated(BuildContext context) =>
      Theme.of(context).cardColor;

  static const Color success = Color(0xFF10B981);
  static const Color successLight = Color(0xFFD1FAE5);
  static const Color warning = Color(0xFFF59E0B);
  static const Color warningLight = Color(0xFFFEF3C7);
  static const Color error = Color(0xFFEF4444);
  static const Color errorLight = Color(0xFFFEE2E2);
  static Color info(BuildContext context) => Theme.of(context).primaryColor;
  static const Color infoLight = Color(0xFFCFFAFE);

  static Color textPrimary(BuildContext context) =>
      Theme.of(context).textTheme.bodyLarge?.color ?? const Color(0xFF0F172A);
  static Color textSecondary(BuildContext context) =>
      Theme.of(context).textTheme.bodyMedium?.color ?? const Color(0xFF64748B);
  static Color textTertiary(BuildContext context) =>
      Theme.of(context).hintColor;
  static Color textInverse(BuildContext context) =>
      Theme.of(context).colorScheme.onPrimary;

  static Color borderLight(BuildContext context) =>
      Theme.of(context).dividerColor.withValues(alpha: 0.5);
  static Color borderMedium(BuildContext context) =>
      Theme.of(context).dividerColor;

  static List<BoxShadow> cardShadow = [
    BoxShadow(
      color: Color(0x0A000000),
      blurRadius: 10,
      offset: Offset(0, 4),
      spreadRadius: 0,
    ),
  ];

  static List<BoxShadow> elevatedShadow = [
    BoxShadow(
      color: Color(0x1A000000),
      blurRadius: 12,
      offset: Offset(0, 2),
      spreadRadius: 0,
    ),
  ];

  static List<BoxShadow> buttonShadow = [
    BoxShadow(
      color: Color(0x0F000000),
      blurRadius: 4,
      offset: Offset(0, 1),
      spreadRadius: 0,
    ),
  ];

  // Utility for section headers
  static TextStyle sectionHeader(BuildContext context) => TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w700,
    color: textSecondary(context),
    letterSpacing: 0.5,
  );

  // Utility for card decoration
  static BoxDecoration cardDecoration(BuildContext context) => BoxDecoration(
    color: surface(context),
    borderRadius: BorderRadius.circular(16),
    boxShadow: cardShadow,
    border: Border.all(color: borderLight(context)),
  );
}

// Professional Animations
class ProfessionalAnimations {
  static const Duration quick = Duration(milliseconds: 150);
  static const Duration medium = Duration(milliseconds: 300);
  static const Duration slow = Duration(milliseconds: 450);

  static Curve easeInOut = Curves.easeInOut;
  static Curve elasticOut = Curves.elasticOut;
}

// AdminDetails Model
class AdminDetails {
  final String docId;
  final String bookingId;
  final String customerName;
  final String deviceBrand;
  final String deviceType;
  final String deviceCondition;
  final String address;
  final String mobileNumber;
  final String customerId;

  String selectedStatus;
  String description;
  String amount;
  List<String> imageUrls;
  String paymentType;
  final String adminStatus;
  final String customerDecision;
  final Timestamp? assignedTimestamp;
  final Timestamp? completedAt;
  final String id;
  final String assignedDate;
  final double? lat;
  final double? lng;

  // Cancellation Fields
  final String status;
  final String cancellationReason;
  final String cancelledBy;
  final String cancelledByRole;
  final Timestamp? cancelledAt;

  // Staff Assignment Fields
  final String assignedEmployee;
  final String assignedEngineer;
  final String assignedEngineerId;
  final String helperName;
  final String helperId;
  final String helper1;
  final String helperReason;
  final List<String> helpers;

  // Visit Scheduling Fields
  final String expectedVisitDate;
  final String expectedVisitTime;
  final Timestamp? expectedVisitAt;
  final String visitNotes;
  final double? customerRating;
  final String customerFeedback;
  final String feedbackStatus;
  final Timestamp? feedbackSubmittedAt;
  final bool completionFeedbackNotificationSent;

  AdminDetails({
    required this.docId,
    required this.bookingId,
    required this.customerName,
    required this.deviceBrand,
    required this.deviceType,
    required this.deviceCondition,
    required this.address,
    required this.mobileNumber,
    required this.customerId,
    required this.selectedStatus,
    required this.description,
    required this.amount,
    this.imageUrls = const [],
    this.paymentType = '',
    required this.adminStatus,
    required this.customerDecision,
    this.assignedTimestamp,
    this.completedAt,
    this.id = '',
    this.lat,
    this.lng,
    this.status = '',
    this.cancellationReason = '',
    this.cancelledBy = '',
    this.cancelledByRole = '',
    this.cancelledAt,
    this.assignedEmployee = '',
    this.assignedEngineer = '',
    this.assignedEngineerId = '',
    this.helperName = '',
    this.helperId = '',
    this.helper1 = '',
    this.helperReason = '',
    this.helpers = const [],
    this.expectedVisitDate = '',
    this.expectedVisitTime = '',
    this.expectedVisitAt,
    this.visitNotes = '',
    this.customerRating,
    this.customerFeedback = '',
    this.feedbackStatus = '',
    this.feedbackSubmittedAt,
    this.completionFeedbackNotificationSent = false,
  }) : assignedDate = assignedTimestamp != null
           ? '${assignedTimestamp.toDate().day}/${assignedTimestamp.toDate().month}/${assignedTimestamp.toDate().year}'
           : 'Not assigned';
  String get assignedDateTimeFormatted {
    if (assignedTimestamp == null) return 'Not assigned';

    final date = assignedTimestamp!.toDate();
    final formatter = DateFormat('MMMM d, yyyy \'at\' h:mm:ss a');
    return formatter.format(date);
  }

  factory AdminDetails.fromFirestore(DocumentSnapshot doc) {
    var data = doc.data() as Map<String, dynamic>;
    final rawHelpers = data['helpers'];
    List<String> parsedHelpers = [];
    if (rawHelpers is List) {
      parsedHelpers = rawHelpers.map((e) => e.toString().trim()).toList();
    }
    // Also scan all Helper1, Helper2, etc. fields
    data.forEach((key, value) {
      if (RegExp(r'^Helper\d+$').hasMatch(key) && value != null) {
        final val = value.toString().trim();
        if (val.isNotEmpty && !parsedHelpers.contains(val)) {
          parsedHelpers.add(val);
        }
      }
    });
    final hName =
        (data['helperName'] ?? data['helper'] ?? data['Helper1'] ?? '')
            .toString()
            .trim();
    if (hName.isNotEmpty && !parsedHelpers.contains(hName)) {
      parsedHelpers.add(hName);
    }

    final rawEngStatus = (data['engineerStatus'] ?? '').toString().trim();
    final rawAdmStatus = (data['adminStatus'] ?? '').toString().trim();
    final rawDocStatus = (data['status'] ?? '').toString().trim();
    final resolvedSelectedStatus = rawEngStatus.isNotEmpty
        ? rawEngStatus
        : (rawAdmStatus.isNotEmpty ? rawAdmStatus : rawDocStatus);

    final resolvedBookingId = (data['bookingId'] ?? data['ticketId'] ?? '')
        .toString()
        .trim();

    return AdminDetails(
      docId: doc.id,
      bookingId: resolvedBookingId.isNotEmpty ? resolvedBookingId : doc.id,
      customerName: data['customerName'] ?? '',
      deviceBrand: data['deviceBrand'] ?? '',
      deviceType: data['deviceType'] ?? '',
      deviceCondition: data['deviceCondition'] ?? '',
      address: data['address'] ?? '',
      mobileNumber: data['mobileNumber'] ?? '',
      customerId: data['id']?.toString() ?? '',
      selectedStatus: resolvedSelectedStatus,
      description: data['description'] ?? '',
      amount: data['amount']?.toString() ?? '',
      imageUrls: List<String>.from(data['imageUrls'] ?? []),
      paymentType: data['PaymentType'] ?? '',
      adminStatus: data['adminStatus'] ?? '',
      customerDecision: data['Customer_decision'] ?? '',
      assignedTimestamp: data['AssignedTimestamp'],
      completedAt: data['completedAt'],
      id: data['id'] ?? '',
      lat: (data['lat'] as num?)?.toDouble(),
      lng: (data['lng'] as num?)?.toDouble(),
      status: (data['status'] ?? '').toString().trim(),
      cancellationReason:
          (data['cancellationReason'] ??
                  data['cancellation_reason'] ??
                  data['cancelReason'] ??
                  data['Reason_cancel'] ??
                  '')
              .toString()
              .trim(),
      cancelledBy: (data['cancelledBy'] ?? '').toString().trim(),
      cancelledByRole: (data['cancelledByRole'] ?? '').toString().trim(),
      cancelledAt: data['cancelledAt'] is Timestamp
          ? data['cancelledAt'] as Timestamp
          : null,
      assignedEmployee: (data['assignedEmployee'] ?? '').toString().trim(),
      assignedEngineer: (data['assignedEngineer'] ?? '').toString().trim(),
      assignedEngineerId: (data['assignedEngineerId'] ?? '').toString().trim(),
      helperName: hName,
      helperId: (data['helperId'] ?? '').toString().trim(),
      helper1: (data['Helper1'] ?? '').toString().trim(),
      helperReason: (data['Helper1_Reason'] ?? data['helperReason'] ?? '')
          .toString()
          .trim(),
      helpers: parsedHelpers,
      expectedVisitDate: (data['expectedVisitDate'] ?? '').toString().trim(),
      expectedVisitTime: (data['expectedVisitTime'] ?? '').toString().trim(),
      expectedVisitAt: data['expectedVisitAt'] is Timestamp
          ? data['expectedVisitAt'] as Timestamp
          : null,
      visitNotes: (data['visitNotes'] ?? '').toString().trim(),
      customerRating: (data['customerRating'] ?? data['rating'] as num?)
          ?.toDouble(),
      customerFeedback:
          (data['customerFeedback'] ??
                  data['ratingComment'] ??
                  data['comment'] ??
                  '')
              .toString()
              .trim(),
      feedbackStatus: (data['feedbackStatus'] ?? '').toString().trim(),
      feedbackSubmittedAt: data['feedbackSubmittedAt'] is Timestamp
          ? data['feedbackSubmittedAt'] as Timestamp
          : (data['ratedAt'] is Timestamp
                ? data['ratedAt'] as Timestamp
                : null),
      completionFeedbackNotificationSent:
          data['completionFeedbackNotificationSent'] == true,
    );
  }

  bool get hasVisitSchedule =>
      expectedVisitDate.isNotEmpty || expectedVisitTime.isNotEmpty;

  String get formattedVisitSchedule {
    if (expectedVisitDate.isNotEmpty && expectedVisitTime.isNotEmpty) {
      return '$expectedVisitDate at $expectedVisitTime';
    } else if (expectedVisitDate.isNotEmpty) {
      return expectedVisitDate;
    } else if (expectedVisitTime.isNotEmpty) {
      return expectedVisitTime;
    }
    return 'Not scheduled';
  }

  bool isPrimaryAssignment(
    String currentUserName, [
    String currentUserId = '',
  ]) {
    final cleanUser = currentUserName.trim().toLowerCase();
    final cleanId = currentUserId.trim().toLowerCase();
    final matchesName =
        cleanUser.isNotEmpty &&
        (assignedEmployee.trim().toLowerCase() == cleanUser ||
            assignedEngineer.trim().toLowerCase() == cleanUser ||
            assignedEngineerId.trim().toLowerCase() == cleanUser);
    final matchesId =
        cleanId.isNotEmpty &&
        assignedEngineerId.trim().toLowerCase() == cleanId;
    return matchesName || matchesId;
  }

  bool isHelperAssignment(String currentUserName, [String currentUserId = '']) {
    final cleanUser = currentUserName.trim().toLowerCase();
    final cleanId = currentUserId.trim().toLowerCase();
    final matchesName =
        cleanUser.isNotEmpty &&
        (helperName.trim().toLowerCase() == cleanUser ||
            helper1.trim().toLowerCase() == cleanUser ||
            helpers.any((h) => h.trim().toLowerCase() == cleanUser) ||
            helperId.trim().toLowerCase() == cleanUser);
    final matchesId =
        cleanId.isNotEmpty && helperId.trim().toLowerCase() == cleanId;
    final isHelper = matchesName || matchesId;
    final isPrimary = isPrimaryAssignment(currentUserName, currentUserId);
    return isHelper && !isPrimary;
  }

  bool isBothLeadAndHelper(
    String currentUserName, [
    String currentUserId = '',
  ]) {
    final cleanUser = currentUserName.trim().toLowerCase();
    final cleanId = currentUserId.trim().toLowerCase();
    final matchesName =
        cleanUser.isNotEmpty &&
        (helperName.trim().toLowerCase() == cleanUser ||
            helper1.trim().toLowerCase() == cleanUser ||
            helpers.any((h) => h.trim().toLowerCase() == cleanUser));
    final matchesId =
        cleanId.isNotEmpty && helperId.trim().toLowerCase() == cleanId;
    final isHelper = matchesName || matchesId;
    final isPrimary = isPrimaryAssignment(currentUserName, currentUserId);
    return isHelper && isPrimary;
  }

  bool get isCompleted {
    final engRaw = selectedStatus.trim();
    final admRaw = adminStatus.trim();
    final normEng = engRaw.isNotEmpty
        ? EngineerStatusConfig.normalize(engRaw)
        : '';
    final normAdm = admRaw.isNotEmpty
        ? EngineerStatusConfig.normalize(admRaw)
        : '';

    if (normEng == EngineerStatusConfig.completed ||
        normEng == EngineerStatusConfig.delivered ||
        normAdm == EngineerStatusConfig.completed ||
        normAdm == EngineerStatusConfig.delivered) {
      return true;
    }

    const activeStatuses = <String>{
      EngineerStatusConfig.assigned,
      EngineerStatusConfig.inProgress,
      EngineerStatusConfig.underObservation,
      EngineerStatusConfig.pendingForSpares,
      EngineerStatusConfig.pendingForApproval,
      EngineerStatusConfig.notDelivered,
    };
    if (normEng.isNotEmpty && activeStatuses.contains(normEng)) {
      return false;
    }

    return completedAt != null;
  }

  bool get isCanceled {
    final adm = adminStatus.toLowerCase().trim();
    final sel = selectedStatus.toLowerCase().trim();
    final cus = customerDecision.toLowerCase().trim();
    final st = status.toLowerCase().trim();
    return adm == 'canceled' ||
        adm == 'cancelled' ||
        sel == 'canceled' ||
        sel == 'cancelled' ||
        st == 'canceled' ||
        st == 'cancelled' ||
        cus == 'canceled' ||
        cus == 'cancelled';
  }

  String get cancellationMessage {
    if (cancellationReason.isNotEmpty) {
      return 'Cancelled by ${cancelledByRole.isNotEmpty ? cancelledByRole : "Admin"}: $cancellationReason';
    } else if (adminStatus.toLowerCase() == 'canceled' ||
        adminStatus.toLowerCase() == 'cancelled') {
      return 'This ticket was cancelled by Admin';
    } else if (customerDecision.toLowerCase() == 'canceled' ||
        customerDecision.toLowerCase() == 'cancelled') {
      return 'This ticket was cancelled by customer: $customerName';
    }
    return 'This ticket has been cancelled';
  }

  // Calculate days since assignment
  int get daysSinceAssignment {
    if (assignedTimestamp == null) return 0;

    final assignedDate = assignedTimestamp!.toDate();
    final now = DateTime.now();

    // Calculate difference in days
    final difference = now.difference(assignedDate);
    return difference.inDays;
  }

  // Calculate days it took to complete
  int? get daysToComplete {
    if (assignedTimestamp == null) return null;

    final assignedDate = assignedTimestamp!.toDate();
    final endDate = completedAt?.toDate() ?? DateTime.now();

    // Calculate difference in days
    final difference = endDate.difference(assignedDate);
    return difference.inDays;
  }

  // Get display text for days
  String get daysDisplayText {
    if (selectedStatus.toLowerCase() == 'completed' && daysToComplete != null) {
      return 'Completed in $daysToComplete ${daysToComplete == 1 ? 'day' : 'days'}';
    } else {
      return '$daysSinceAssignment ${daysSinceAssignment == 1 ? 'day' : 'days'} since assignment';
    }
  }

  // Get the completion message with days
  String get completionMessage {
    if (selectedStatus.toLowerCase() == 'completed' && daysToComplete != null) {
      return 'This job took $daysToComplete ${daysToComplete == 1 ? 'day' : 'days'} to complete';
    }
    return '';
  }
}

// Professional Loading Spinner
class ProfessionalLoadingSpinner extends StatelessWidget {
  const ProfessionalLoadingSpinner({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 60,
            height: 60,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: ProfessionalTheme.primary(context).withValues(alpha: 0.1),
              shape: BoxShape.circle,
            ),
            child: CircularProgressIndicator(
              strokeWidth: 3,
              valueColor: AlwaysStoppedAnimation<Color>(
                ProfessionalTheme.primary(context),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Loading assignments...',
            style: TextStyle(
              fontSize: 16,
              color: ProfessionalTheme.textSecondary(context),
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

// Professional Empty State
class ProfessionalEmptyState extends StatelessWidget {
  const ProfessionalEmptyState({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 120,
              height: 120,
              decoration: BoxDecoration(
                color: ProfessionalTheme.surface(context),
                shape: BoxShape.circle,
                boxShadow: ProfessionalTheme.cardShadow,
                border: Border.all(
                  color: ProfessionalTheme.borderLight(context),
                ),
              ),
              child: Icon(
                Icons.assignment_outlined,
                size: 48,
                color: ProfessionalTheme.textTertiary(context),
              ),
            ),
            const SizedBox(height: 24),
            Text(
              'No Assigned Bookings',
              style: TextStyle(
                fontSize: 20,
                color: ProfessionalTheme.textPrimary(context),
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'New assignments from admin will appear here automatically',
              style: TextStyle(
                fontSize: 14,
                color: ProfessionalTheme.textSecondary(context),
                height: 1.5,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

// Professional Navigation Drawer with Staggered Entrance Animation
class ProfessionalNavigationDrawer extends StatefulWidget {
  final String userName;
  final String userEmail;
  final VoidCallback onLogout;
  final String currentSection;
  final Function(String) onSectionChange;
  final bool barcodeEnabled;
  final VoidCallback? onStartTour;

  const ProfessionalNavigationDrawer({
    super.key,
    required this.userName,
    required this.userEmail,
    required this.onLogout,
    required this.currentSection,
    required this.onSectionChange,
    this.barcodeEnabled = true,
    this.onStartTour,
  });

  @override
  State<ProfessionalNavigationDrawer> createState() =>
      _ProfessionalNavigationDrawerState();
}

class _ProfessionalNavigationDrawerState
    extends State<ProfessionalNavigationDrawer>
    with SingleTickerProviderStateMixin {
  late AnimationController _animController;
  late final Future<DocumentSnapshot> _userProfileFuture;

  @override
  void initState() {
    super.initState();
    StorageService.instance.preloadQRCodeCache();
    _userProfileFuture = FirestoreService.instance
        .collection('users')
        .doc(FirebaseAuth.instance.currentUser?.uid)
        .get();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 450),
    );
    _animController.forward();
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).primaryColor;

    return Drawer(
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(28),
          bottomLeft: Radius.circular(28),
        ),
      ),
      child: Column(
        children: [
          // Header Card with Admin Primary Gradient & Animated Avatar
          Container(
            width: double.infinity,
            padding: const EdgeInsets.only(
              top: 60,
              bottom: 28,
              left: 24,
              right: 24,
            ),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  primary,
                  HSLColor.fromColor(primary).withLightness(0.30).toColor(),
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: const BorderRadius.only(
                bottomLeft: Radius.circular(24),
                bottomRight: Radius.circular(24),
              ),
              boxShadow: [
                BoxShadow(
                  color: primary.withValues(alpha: 0.3),
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: FadeTransition(
              opacity: Tween<double>(begin: 0.0, end: 1.0).animate(
                CurvedAnimation(
                  parent: _animController,
                  curve: const Interval(0.0, 0.6, curve: Curves.easeOut),
                ),
              ),
              child: SlideTransition(
                position:
                    Tween<Offset>(
                      begin: const Offset(0, -0.2),
                      end: Offset.zero,
                    ).animate(
                      CurvedAnimation(
                        parent: _animController,
                        curve: const Interval(
                          0.0,
                          0.6,
                          curve: Curves.easeOutCubic,
                        ),
                      ),
                    ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FutureBuilder<DocumentSnapshot>(
                      future: _userProfileFuture,
                      builder: (context, snapshot) {
                        String? photoUrl;
                        if (snapshot.hasData &&
                            snapshot.data != null &&
                            snapshot.data!.exists) {
                          final data =
                              snapshot.data!.data() as Map<String, dynamic>?;
                          photoUrl = data?['photoUrl'] ?? data?['profileImage'];
                        }
                        photoUrl ??=
                            FirebaseAuth.instance.currentUser?.photoURL;

                        return Container(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 2.5),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.2),
                                blurRadius: 10,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: CircleAvatar(
                            radius: 34,
                            backgroundColor: Colors.white.withValues(
                              alpha: 0.2,
                            ),
                            backgroundImage: photoUrl != null
                                ? NetworkImage(photoUrl)
                                : null,
                            child: photoUrl == null
                                ? const Icon(
                                    Icons.engineering_rounded,
                                    size: 36,
                                    color: Colors.white,
                                  )
                                : null,
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 16),
                    Text(
                      widget.userName,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                        letterSpacing: -0.3,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      widget.userEmail,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: Colors.white.withValues(alpha: 0.85),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Menu Items with Staggered Entrance Animation
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final minH = constraints.maxHeight > 32
                    ? constraints.maxHeight - 32
                    : 0.0;
                return SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  padding: const EdgeInsets.symmetric(
                    vertical: 16,
                    horizontal: 12,
                  ),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: minH),
                    child: IntrinsicHeight(
                      child: Column(
                        children: [
                          _buildAnimatedMenuItem(
                            index: 0,
                            icon: Icons.dashboard_rounded,
                            title: 'Dashboard',
                            isSelected: widget.currentSection == 'dashboard',
                            onTap: () {
                              Navigator.pop(context);
                              widget.onSectionChange('dashboard');
                            },
                          ),
                          _buildAnimatedMenuItem(
                            index: 1,
                            icon: Icons.assignment_turned_in_rounded,
                            title: 'Completed Tickets',
                            isSelected: widget.currentSection == 'completed',
                            onTap: () {
                              Navigator.pop(context);
                              widget.onSectionChange('completed');
                            },
                          ),
                          if (widget.barcodeEnabled) ...[
                            _buildAnimatedMenuItem(
                              index: 2,
                              icon: Icons.qr_code_scanner_rounded,
                              title: 'Barcode Scanner',
                              onTap: () {
                                Navigator.pop(context);
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (context) => BarcodeScannerScreen(
                                      userName: widget.userName,
                                    ),
                                  ),
                                );
                              },
                            ),
                            _buildAnimatedMenuItem(
                              index: 3,
                              icon: Icons.qr_code_2_rounded,
                              title: 'Barcode Identifier',
                              onTap: () {
                                Navigator.pop(context);
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (context) =>
                                        EngineerBarcodeIdentifierScreen(
                                          scannedBarcode: '',
                                          userName: widget.userName,
                                        ),
                                  ),
                                );
                              },
                            ),
                          ],
                          _buildAnimatedMenuItem(
                            index: widget.barcodeEnabled ? 4 : 2,
                            icon: Icons.qr_code_rounded,
                            title: 'Office Pay QR Scanner',
                            onTap: () {
                              Navigator.pop(context);
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (context) =>
                                      const EngineerOfficePayQRScreen(),
                                ),
                              );
                            },
                          ),
                          _buildAnimatedMenuItem(
                            index: widget.barcodeEnabled ? 5 : 3,
                            icon: Icons.explore_rounded,
                            title: 'App Tour & Guide',
                            onTap: () {
                              Navigator.pop(context);
                              Future.delayed(
                                const Duration(milliseconds: 300),
                                () {
                                  widget.onStartTour?.call();
                                },
                              );
                            },
                          ),
                          const Spacer(),
                          const SizedBox(height: 12),
                          _buildAnimatedMenuItem(
                            index: widget.barcodeEnabled ? 6 : 4,
                            icon: Icons.logout_rounded,
                            title: 'Logout',
                            isLogout: true,
                            onTap: widget.onLogout,
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAnimatedMenuItem({
    required int index,
    required IconData icon,
    required String title,
    bool isSelected = false,
    bool isLogout = false,
    required VoidCallback onTap,
  }) {
    final double start = (0.15 + (index * 0.08)).clamp(0.0, 0.8);
    final double end = (start + 0.4).clamp(0.0, 1.0);

    final animation = CurvedAnimation(
      parent: _animController,
      curve: Interval(start, end, curve: Curves.easeOutCubic),
    );

    final primary = Theme.of(context).primaryColor;

    return AnimatedBuilder(
      animation: animation,
      builder: (context, child) {
        return Transform.translate(
          offset: Offset((1.0 - animation.value) * 35, 0),
          child: Opacity(opacity: animation.value, child: child),
        );
      },
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          color: isSelected
              ? primary.withValues(alpha: 0.1)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
          border: isSelected
              ? Border.all(color: primary.withValues(alpha: 0.25))
              : null,
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(14),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: isLogout
                          ? const Color(0xFFFEE2E2)
                          : isSelected
                          ? primary.withValues(alpha: 0.15)
                          : const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      icon,
                      size: 20,
                      color: isLogout
                          ? const Color(0xFFEF4444)
                          : isSelected
                          ? primary
                          : const Color(0xFF64748B),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: isSelected
                            ? FontWeight.w800
                            : FontWeight.w600,
                        color: isLogout
                            ? const Color(0xFFEF4444)
                            : isSelected
                            ? primary
                            : const Color(0xFF1E293B),
                        letterSpacing: -0.1,
                      ),
                    ),
                  ),
                  if (isSelected)
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: primary,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: primary.withValues(alpha: 0.5),
                            blurRadius: 6,
                          ),
                        ],
                      ),
                    )
                  else if (!isLogout)
                    const Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: Color(0xFFCBD5E1),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// Enhanced Professional Engineer Page
class EngineerPage extends StatefulWidget {
  final String userEmail;
  final String userName;
  final String? userId;
  final Map<String, dynamic>? notificationData;

  const EngineerPage({
    super.key,
    required this.userEmail,
    required this.userName,
    this.userId,
    this.notificationData,
  });

  @override
  _EngineerPageState createState() => _EngineerPageState();
}

class _EngineerPageState extends State<EngineerPage> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  String? _statusFilter;
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  // GlobalKeys for Engineer Interactive Tour - Dashboard Tab
  final GlobalKey _engProfileHeaderKey = GlobalKey();
  final GlobalKey _engStatusToggleKey = GlobalKey();
  final GlobalKey _engActiveTaskKey = GlobalKey();
  final GlobalKey _engWorkSummaryKey = GlobalKey();
  final GlobalKey _engMonthlyBreakdownKey = GlobalKey();
  final GlobalKey _engBottomNavKey = GlobalKey();

  // GlobalKeys for Engineer Interactive Tour - Bookings Tab
  final GlobalKey _engBookingsSwitcherKey = GlobalKey();
  final GlobalKey _engBookingsSearchKey = GlobalKey();
  final GlobalKey _engBookingsFilterChipsKey = GlobalKey();

  int _selectedIndex = 0; // Current tab index
  final List<int> _tabHistory = [0];
  DateTime? _lastBackPressedAt;
  String _currentSection = 'dashboard';

  void _navigateToTab(int nextIndex, {VoidCallback? extraState}) {
    setState(() {
      extraState?.call();
      if (_selectedIndex != nextIndex) {
        _selectedIndex = nextIndex;
        if (nextIndex == 0) {
          // Returning to the main Dashboard resets inner tab history
          _tabHistory
            ..clear()
            ..add(0);
        } else if (_tabHistory.isEmpty || _tabHistory.last != nextIndex) {
          _tabHistory.add(nextIndex);
          if (_tabHistory.length > 20) {
            _tabHistory.removeAt(0);
          }
        }
        _lastBackPressedAt = null;
      }
    });
  }

  void _handleBackNavigation() {
    if (_scaffoldKey.currentState?.isEndDrawerOpen ?? false) {
      _scaffoldKey.currentState?.closeEndDrawer();
      return;
    }
    if (_scaffoldKey.currentState?.isDrawerOpen ?? false) {
      _scaffoldKey.currentState?.closeDrawer();
      return;
    }

    // Inner pages: navigate to previously visited page
    if (_selectedIndex != 0) {
      if (_tabHistory.length > 1) {
        _tabHistory.removeLast();
      }
      int previousTab = _tabHistory.isNotEmpty ? _tabHistory.last : 0;
      if (previousTab == 2 && !_geoLocationEnabled) {
        previousTab = 0;
      }
      setState(() {
        _selectedIndex = previousTab;
        if (previousTab == 0) {
          _tabHistory
            ..clear()
            ..add(0);
        }
        _lastBackPressedAt = null;
      });
      return;
    }

    // Main Dashboard page: require double back within 2 seconds to exit
    final now = DateTime.now();
    if (_lastBackPressedAt == null ||
        now.difference(_lastBackPressedAt!) > const Duration(seconds: 2)) {
      _lastBackPressedAt = now;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: const Text('Press back again to exit.'),
            duration: const Duration(seconds: 2),
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
            ),
            margin: const EdgeInsets.all(16),
          ),
        );
      return;
    }

    SystemNavigator.pop();
  }

  // Firestore subscription for incoming notifications targeted to this engineer
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>?
  _notificationSubscription;

  // FCM message subscription
  StreamSubscription<RemoteMessage>? _fcmSubscription;
  final Set<String> _handledInAppNotifIds = {};

  // Optimization variables
  Timer? _searchDebounceTimer;
  List<AdminDetails> _allBookings = [];
  List<AdminDetails> _filteredBookings = [];
  bool _isOnline = true; // Default to true as they just logged in
  int _onlineToggleEpoch = 0;
  bool _isLoading = true;
  bool _isCheckedIn = false;
  bool _isCheckingIn = false;
  bool _isLoggingOut = false;
  bool _barcodeEnabled =
      true; // Default to true to maintain backward compatibility
  bool _attendanceEnabled = true;
  bool _geoLocationEnabled = true;
  StreamSubscription<Map<String, dynamic>?>? _subscriptionSubscription;
  late String _engineerUserId;
  late Stream<QuerySnapshot> _engineerTicketsStream;
  late final Stream<QuerySnapshot> _engineerProfileStream;

  Stream<QuerySnapshot> _createEngineerTicketsStream() {
    return FirestoreService.instance
        .collection('Admin_ticket_entry')
        .where(_buildEngineerFilter())
        .snapshots()
        .asBroadcastStream();
  }

  @override
  void initState() {
    super.initState();
    _engineerUserId = widget.userId ?? '';
    _engineerTicketsStream = _createEngineerTicketsStream();
    _engineerProfileStream = FirestoreService.instance
        .collection(
          'EngineerLogin',
          tenantId: ThemeService.instance.databaseName,
        )
        .where('Username', isEqualTo: widget.userName)
        .limit(1)
        .snapshots();
    _initEngineerUserId();
    AuthStateService.instance.startEngineerStatusMonitor(
      tenantId: ThemeService.instance.databaseName,
      username: widget.userName,
      email: widget.userEmail,
      engineerDocId: _engineerUserId,
    );

    final currentEngUid =
        widget.userId ?? FirebaseAuth.instance.currentUser?.uid;
    NotificationService.instance.registerToken(
      role: 'engineer',
      userId: (currentEngUid != null && currentEngUid.isNotEmpty)
          ? currentEngUid
          : widget.userName,
      username: widget.userName,
      email: widget.userEmail,
      displayName: widget.userName,
    );

    _handleInitialNotification();
    _listenToNotifications();
    _setupFCMListeners();
    _fetchInitialOnlineStatus();
    _checkAttendanceStatus();
    _fetchSubscriptionData();
    if (ThemeService.instance.databaseName.isNotEmpty) {
      FirestoreService.instance
          .syncBranding(ThemeService.instance.databaseName)
          .catchError((_) {});
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future.delayed(const Duration(milliseconds: 900), () {
        if (mounted) _checkAndStartEngineerTour();
      });
    });
  }

  Future<void> _initEngineerUserId() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final cached =
          prefs.getString('engineerUserId') ?? prefs.getString('userId') ?? '';
      if (cached.isNotEmpty && cached != _engineerUserId) {
        if (mounted) {
          setState(() {
            _engineerUserId = cached;
            _engineerTicketsStream = _createEngineerTicketsStream();
          });
        }
      } else if (_engineerUserId.isEmpty && widget.userName.isNotEmpty) {
        final snap = await FirestoreService.instance
            .collection('EngineerLogin')
            .where('Username', isEqualTo: widget.userName)
            .limit(1)
            .get();
        if (snap.docs.isNotEmpty) {
          final id = snap.docs.first.id;
          await prefs.setString('engineerUserId', id);
          if (mounted) {
            setState(() {
              _engineerUserId = id;
              _engineerTicketsStream = _createEngineerTicketsStream();
            });
          }
          NotificationService.instance.registerToken(
            role: 'engineer',
            userId: id,
            username: widget.userName,
            email: widget.userEmail,
            displayName: widget.userName,
          );
        }
      }
    } catch (e) {
      debugPrint('Error initializing engineer user id: $e');
    }
  }

  Filter _buildEngineerFilter() {
    final cleanName = widget.userName.trim();
    final cleanId = _engineerUserId.trim();
    if (cleanId.isNotEmpty) {
      return Filter.or(
        Filter('assignedEmployee', isEqualTo: cleanName),
        Filter('assignedEngineer', isEqualTo: cleanName),
        Filter('helperName', isEqualTo: cleanName),
        Filter('helper', isEqualTo: cleanName),
        Filter('Helper1', isEqualTo: cleanName),
        Filter('assignedEngineerId', isEqualTo: cleanId),
        Filter('helperId', isEqualTo: cleanId),
      );
    } else {
      return Filter.or(
        Filter('assignedEmployee', isEqualTo: cleanName),
        Filter('assignedEngineer', isEqualTo: cleanName),
        Filter('helperName', isEqualTo: cleanName),
        Filter('helper', isEqualTo: cleanName),
        Filter('Helper1', isEqualTo: cleanName),
      );
    }
  }

  Future<void> _checkAndStartEngineerTour({bool force = false}) async {
    if (!mounted) return;
    final prefs = await SharedPreferences.getInstance();
    final completed = prefs.getBool('hasCompletedEngineerTour') ?? false;

    if (!completed) {
      // First-time tour: always ensure Dashboard tab is active so all 6 dashboard tour steps are shown on screen
      if (_selectedIndex != 0) {
        setState(() => _selectedIndex = 0);
        await Future.delayed(const Duration(milliseconds: 250));
      }
      if (!mounted) return;
      final steps = _buildEngineerTourSteps();
      if (steps.isNotEmpty) {
        AppTourService.instance.startTour(
          context: context,
          steps: steps,
          force: false,
          onComplete: () async {
            final p = await SharedPreferences.getInstance();
            await p.setBool('hasCompletedEngineerTour', true);
          },
        );
      }
    } else if (force) {
      // Replay tour: provide steps tailored to whichever tab the engineer is currently viewing
      List<TourStep> steps;
      if (_selectedIndex == 1) {
        steps = _buildBookingsTourSteps();
      } else {
        if (_selectedIndex != 0) {
          setState(() => _selectedIndex = 0);
          await Future.delayed(const Duration(milliseconds: 250));
        }
        steps = _buildEngineerTourSteps();
      }

      if (mounted && steps.isNotEmpty) {
        AppTourService.instance.startTour(
          context: context,
          steps: steps,
          force: true,
          onComplete: () {},
        );
      }
    }
  }

  List<TourStep> _buildEngineerTourSteps() {
    final primary = Theme.of(context).primaryColor;
    return [
      TourStep(
        id: 'eng_profile_header',
        targetKey: _engProfileHeaderKey,
        category: '👋 Welcome Engineer',
        title: 'Technician Command Center',
        description:
            'Welcome to your field workspace! Monitor your profile, active tickets, and daily performance metrics.',
        icon: Icons.engineering_rounded,
        accentColor: primary,
      ),
      TourStep(
        id: 'eng_online_toggle',
        targetKey: _engStatusToggleKey,
        category: '🟢 Duty Status',
        title: 'Go Online / Offline',
        description:
            'Toggle your status to "Online" when starting your shift so the dispatch admin can assign customer service tickets and track live GPS coordinates.',
        icon: Icons.toggle_on_rounded,
        accentColor: const Color(0xFF10B981),
      ),
      TourStep(
        id: 'eng_active_tasks',
        targetKey: _engActiveTaskKey,
        category: '🛠️ Priority Task',
        title: 'Recent & Active Tasks',
        description:
            'Your current priority service ticket. View customer contact, symptom details, and location. Tap "Call" to reach the customer or "View Ticket" to submit onsite updates and photo proofs.',
        icon: Icons.assignment_turned_in_rounded,
        accentColor: const Color(0xFFE17055),
        workflowSteps: const [
          '1. Assigned',
          '2. Check-In',
          '3. Add Notes & Photos',
          '4. Complete',
        ],
        currentWorkflowIndex: 0,
      ),
      TourStep(
        id: 'eng_work_summary',
        targetKey: _engWorkSummaryKey,
        category: '📊 Performance Metrics',
        title: 'Work Summary & Rate',
        description:
            'Monitor your daily task load at a glance — review counts for assigned, completed, pending, and in-progress jobs alongside your completion rate percentage.',
        icon: Icons.analytics_rounded,
        accentColor: const Color(0xFF0984E3),
      ),
      TourStep(
        id: 'eng_monthly_breakdown',
        targetKey: _engMonthlyBreakdownKey,
        category: '📅 Monthly Tracking',
        title: 'Monthly Performance',
        description:
            'Swipe horizontally across past months to inspect your completed tasks and track your overall job volume over time.',
        icon: Icons.calendar_month_rounded,
        accentColor: const Color(0xFF6C5CE7),
      ),
      TourStep(
        id: 'eng_bottom_nav',
        targetKey: _engBottomNavKey,
        category: '🧭 App Navigation',
        title: 'Quick Navigation Bar',
        description:
            'Navigate seamlessly between Dashboard, All Assigned Bookings, Live Maps & Navigation, and your Profile & Shift settings.',
        icon: Icons.grid_view_rounded,
        accentColor: primary,
      ),
    ];
  }

  List<TourStep> _buildBookingsTourSteps() {
    final primary = Theme.of(context).primaryColor;
    return [
      TourStep(
        id: 'eng_bookings_switcher',
        targetKey: _engBookingsSwitcherKey,
        category: '📋 Ticket Status',
        title: 'Assigned & Completed',
        description:
            'Easily toggle between your active Assigned service jobs and your history of Completed tickets.',
        icon: Icons.assignment_rounded,
        accentColor: primary,
      ),
      TourStep(
        id: 'eng_bookings_search',
        targetKey: _engBookingsSearchKey,
        category: '🔍 Smart Search',
        title: 'Find Tickets Instantly',
        description:
            'Quickly search for any job by Booking ID, Customer Name, or Phone Number.',
        icon: Icons.search_rounded,
        accentColor: const Color(0xFF0984E3),
      ),
      TourStep(
        id: 'eng_bookings_filters',
        targetKey: _engBookingsFilterChipsKey,
        category: '⚡ Quick Filters',
        title: 'Status Filtering',
        description:
            'Filter your workload by sub-statuses like Spares Required, Observation, In Progress, or Pending.',
        icon: Icons.filter_alt_rounded,
        accentColor: const Color(0xFFE17055),
      ),
      TourStep(
        id: 'eng_bottom_nav_bookings',
        targetKey: _engBottomNavKey,
        category: '🧭 App Navigation',
        title: 'Tab Navigation',
        description:
            'Switch anytime between your Bookings list, main Dashboard, Live Map, and Profile.',
        icon: Icons.grid_view_rounded,
        accentColor: primary,
      ),
    ];
  }

  Future<void> _fetchSubscriptionData() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final tenantId =
          prefs.getString('tenantId') ??
          (ThemeService.instance.databaseName.isNotEmpty
              ? ThemeService.instance.databaseName
              : null);
      if (tenantId != null) {
        final subscriptionData = await FirestoreService.instance
            .getTenantSubscriptionData(tenantId: tenantId);
        if (subscriptionData != null && mounted) {
          _updateSubscriptionFeatures(subscriptionData);
        }

        // Listen for real-time subscription changes
        _subscriptionSubscription?.cancel();
        _subscriptionSubscription = FirestoreService.instance
            .streamTenantSubscription(tenantId)
            .listen((data) {
              if (mounted && data != null) {
                _updateSubscriptionFeatures(data);
              }
            });
      }
    } catch (e) {
      debugPrint('Error fetching subscription data: $e');
    }
  }

  void _updateSubscriptionFeatures(Map<String, dynamic> data) {
    setState(() {
      _barcodeEnabled = data['barcode'] as bool? ?? true;
      _attendanceEnabled = data['attendance'] as bool? ?? true;
      _geoLocationEnabled = data['geoLocation'] as bool? ?? true;

      // If currently on Live Map (index 2) and geoLocation is disabled, switch to Dashboard (index 0)
      if (!_geoLocationEnabled && _selectedIndex == 2) {
        _selectedIndex = 0;
      }
    });
  }

  Future<void> _checkAttendanceStatus() async {
    if (!_attendanceEnabled) return;
    bool checkedIn = await AttendanceService.instance.hasCheckedInToday(
      widget.userName,
    );
    if (mounted) {
      setState(() {
        _isCheckedIn = checkedIn;
      });
    }
  }

  Future<void> _handleCheckIn() async {
    if (!_attendanceEnabled) return;
    setState(() => _isCheckingIn = true);
    try {
      await AttendanceService.instance.checkIn(widget.userName);
      setState(() {
        _isCheckedIn = true;
      });
      _showSnackBar('Checked in successfully!', ProfessionalTheme.success);
      if (!_isOnline) {
        _toggleOnlineStatus(true);
      } else {
        LocationService.instance.startTracking(widget.userName);
      }
    } catch (e) {
      _showSnackBar(e.toString(), ProfessionalTheme.error);
    } finally {
      if (mounted) setState(() => _isCheckingIn = false);
    }
  }

  Future<String> _resolveTenantId() async {
    final prefs = await SharedPreferences.getInstance();
    final storedTenantId = prefs.getString('tenantId')?.trim() ?? '';
    if (storedTenantId.isNotEmpty) return storedTenantId;
    return ThemeService.instance.databaseName.trim();
  }

  Future<void> _fetchInitialOnlineStatus() async {
    final int initialEpoch = _onlineToggleEpoch;
    final tenantId = await _resolveTenantId();
    if (tenantId.isEmpty) return;

    final doc = await FirestoreService.instance
        .collection('EngineerLogin', tenantId: tenantId)
        .where('Username', isEqualTo: widget.userName)
        .get();

    if (doc.docs.isNotEmpty && mounted && _onlineToggleEpoch == initialEpoch) {
      bool online = doc.docs.first.data()['isOnline'] ?? false;
      setState(() {
        _isOnline = online;
      });

      // Only start tracking (and validate permissions) when recovered state is online
      if (online) {
        LocationService.instance.startTracking(widget.userName);
      }
    }
  }

  void _showSnackBar(String message, Color color) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: color,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    );
  }

  Future<void> _toggleOnlineStatus(bool value) async {
    final int requestEpoch = ++_onlineToggleEpoch;
    if (mounted) {
      setState(() => _isOnline = value);
    }

    if (!value) {
      // Switching to Offline: stop active tracking and update status without checking permissions
      await LocationService.instance.stopTracking(widget.userName);
      final tenantId = await _resolveTenantId();
      if (tenantId.isNotEmpty && requestEpoch == _onlineToggleEpoch) {
        await FirestoreService.instance.updateEngineerStatus(
          tenantId: tenantId,
          username: widget.userName,
          isOnline: false,
        );
      }
      return;
    }

    // Switching to Online: validate permissions and start location tracking
    bool started = await LocationService.instance.startTracking(
      widget.userName,
    );
    if (!mounted || requestEpoch != _onlineToggleEpoch) {
      // A newer toggle (e.g., switching to Offline) superseded this request
      return;
    }
    if (!started) {
      // If tracking failed to start (likely due to permissions), revert toggle
      setState(() => _isOnline = false);
      _showSnackBar(
        'Could not start location tracking. Please enable location permissions.',
        ProfessionalTheme.error,
      );
      return; // Exit without updating Firestore status
    }

    final tenantId = await _resolveTenantId();
    if (tenantId.isNotEmpty && requestEpoch == _onlineToggleEpoch) {
      await FirestoreService.instance.updateEngineerStatus(
        tenantId: tenantId,
        username: widget.userName,
        isOnline: true,
      );
    }
  }

  @override
  void dispose() {
    AuthStateService.instance.stopEngineerStatusMonitor();
    _subscriptionSubscription?.cancel();
    _searchDebounceTimer?.cancel();
    _searchController.dispose();
    _notificationSubscription?.cancel();
    _fcmSubscription?.cancel();
    super.dispose();
  }

  bool _matchesCurrentEngineer(Map<String, dynamic> data) {
    final cleanUser = widget.userName.trim().toLowerCase();
    final cleanId = _engineerUserId.trim().toLowerCase();

    final docEngName =
        (data['engineerName'] ?? data['assignedStaffName'] ?? '')
            .toString()
            .trim()
            .toLowerCase();
    final docEngId =
        (data['engineerId'] ?? data['assignedStaffId'] ?? data['userId'] ?? '')
            .toString()
            .trim()
            .toLowerCase();
    final docHelperName =
        (data['helperName'] ?? data['Helper1'] ?? '').toString().trim().toLowerCase();

    final type = (data['type'] ?? data['notificationType'] ?? '')
        .toString()
        .trim()
        .toLowerCase();
    final isReminder =
        type == 'product_renewal_reminder' ||
        (data['reminderId'] ?? '').toString().trim().isNotEmpty;

    if (docEngName.isEmpty && docEngId.isEmpty && docHelperName.isEmpty) {
      return !isReminder;
    }
    if (cleanUser.isNotEmpty &&
        (docEngName == cleanUser || docHelperName == cleanUser)) {
      return true;
    }
    if (cleanId.isNotEmpty &&
        (docEngId == cleanId || docEngName == cleanId || docHelperName == cleanId)) {
      return true;
    }
    return false;
  }

  void _listenToNotifications() {
    try {
      final query = FirestoreService.instance
          .collection('notifications')
          .where('audience', isEqualTo: 'engineer')
          .where('seen', isEqualTo: false)
          .snapshots();

      _notificationSubscription = query.listen(
        (snapshot) {
          for (final change in snapshot.docChanges) {
            if (change.type == DocumentChangeType.added) {
              final data = change.doc.data();
              if (data == null) continue;

              final type = data['type']?.toString().toLowerCase();
              final title = data['title']?.toString().toLowerCase() ?? '';
              if (type == 'test' || title.contains('test notification')) {
                continue;
              }
              final remId = (data['reminderId'] ?? '').toString().trim();
              final isReminder =
                  type == 'product_renewal_reminder' || remId.isNotEmpty;
              if (data['processed'] == true) continue;
              if (!_matchesCurrentEngineer(data)) continue;

              final docId = change.doc.id;
              if (!_handledInAppNotifIds.add(docId)) continue;

              final ts = data['timestamp'];
              if (ts is Timestamp &&
                  DateTime.now().difference(ts.toDate()).inMinutes > 5) {
                continue;
              }

              final bookingId = extractNotificationTicketId(data);
              if (bookingId.isEmpty && !isReminder) continue;

              final dedupKey = (data['eventId'] ??
                      (isReminder && remId.isNotEmpty
                          ? 'rem_${remId}_${data['scheduleId'] ?? ''}'
                          : null) ??
                      data['notificationId'] ??
                      '${bookingId}_${type}_${data['body'] ?? ''}')
                  .toString();
              if (NotificationService.instance.checkAndMarkRecentDialogEvent(
                dedupKey,
              )) {
                continue;
              }

              if (isReminder) {
                if (!mounted) continue;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (!mounted || ModalRoute.of(context)?.isCurrent != true) {
                    return;
                  }
                  _showNotificationDialog({
                    ...data,
                    'docId': docId,
                    'type': type ?? 'product_renewal_reminder',
                    'reminderId': remId,
                    'title': data['title'] ?? 'Reminder Alert',
                    'body': data['body'] ?? '',
                  });
                });
                FirestoreService.instance
                    .collection('notifications')
                    .doc(docId)
                    .update({'processed': true})
                    .catchError((_) {});
                continue;
              }

              _checkTicketStatusAndNotify(bookingId, data, docId);
            }
          }
        },
        onError: (e) {
          print('Notifications listener error: $e');
        },
      );
    } catch (e) {
      print('Error starting notifications listener: $e');
    }
  }

  Future<void> _checkTicketStatusAndNotify(
    String bookingId,
    Map<String, dynamic> data,
    String docId,
  ) async {
    try {
      final ticketDoc = await NotificationService.instance
          .fetchTicketSnapshotById(bookingId);
      final ticketData = ticketDoc?.data() as Map<String, dynamic>?;
      final resolvedCustomerName =
          (data['customerName'] ?? ticketData?['customerName'] ?? '')
              .toString()
              .trim();
      final type = (data['type'] ?? data['notificationType'] ?? 'notification')
          .toString();
      final isCancelledNotif = type == 'ticket_cancelled';

      if (!mounted) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
        _showNotificationDialog({
          ...data,
          'docId': docId,
          'type': type,
          'bookingId': bookingId,
          'customerName': resolvedCustomerName,
          'title': data['title'] ??
              (isCancelledNotif ? 'Assigned Ticket Cancelled' : 'Ticket Update'),
          'body': data['body'] ?? '',
        });
      });

      // Mark processed non-blockingly so this update popup is not shown repeatedly
      FirestoreService.instance
          .collection('notifications')
          .doc(docId)
          .update({'processed': true})
          .catchError((_) {});
    } catch (e) {
      print('Error checking ticket status: $e');
    }
  }

  void _setupFCMListeners() {
    // Listen for foreground FCM messages targeting this engineer
    _fcmSubscription?.cancel();
    _fcmSubscription = FirebaseMessaging.onMessage.listen((
      RemoteMessage message,
    ) {
      print('Received FCM message: ${message.messageId}');
      if (message.data.isEmpty) return;

      final role = resolveNotificationAudienceRole(message.data);
      if (role != 'engineer') return;
      if (!_matchesCurrentEngineer(message.data)) return;

      final bookingId = extractNotificationTicketId(message.data);
      final remId = (message.data['reminderId'] ?? '').toString().trim();
      final type =
          (message.data['type'] ?? message.data['notificationType'] ?? 'notification')
              .toString();
      final body = message.notification?.body ?? message.data['body'] ?? '';
      final title =
          message.notification?.title ?? message.data['title'] ?? 'Notification';

      final dedupKey = (message.data['eventId'] ??
              (remId.isNotEmpty
                  ? 'rem_${remId}_${message.data['scheduleId'] ?? ''}'
                  : null) ??
              message.data['notificationId'] ??
              '${bookingId}_${type}_$body')
          .toString();
      if (NotificationService.instance.checkAndMarkRecentDialogEvent(
        dedupKey,
      )) {
        return;
      }

      if (!mounted) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
        _showNotificationDialog({
          ...message.data,
          'type': type,
          'title': title,
          'customerName': message.data['customerName'] ?? '',
          'bookingId': bookingId,
          'body': body,
        });
      });
    });
  }

  Future<void> _openTicketFromNotification(Map<String, dynamic> data) async {
    final bookingId = extractNotificationTicketId(data);
    if (bookingId.isEmpty) return;

    final docId = (data['docId'] ?? data['notificationId'] ?? data['eventId'] ?? '')
        .toString()
        .trim();
    if (docId.isNotEmpty) {
      FirestoreService.instance
          .collection('notifications')
          .doc(docId)
          .update({'seen': true, 'processed': true})
          .catchError((_) {});
    }

    try {
      final ticketDoc = await NotificationService.instance
          .fetchTicketSnapshotById(bookingId);
      if (!mounted) return;
      if (ticketDoc != null && ticketDoc.data() != null) {
        final booking = AdminDetails.fromFirestore(ticketDoc);
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => TicketDetailScreen(
              booking: booking,
              userName: widget.userName,
              userId: widget.userId ?? '',
            ),
          ),
        );
      } else {
        _showSnackBar(
          'Ticket #$bookingId details are no longer available.',
          ProfessionalTheme.warning,
        );
      }
    } catch (e) {
      if (mounted) {
        _showSnackBar('Could not open ticket: $e', ProfessionalTheme.error);
      }
    }
  }

  Future<void> _openReminderFromNotification(
    Map<String, dynamic> data,
  ) async {
    final remId = (data['reminderId'] ?? '').toString().trim();
    final docId =
        (data['docId'] ?? data['notificationId'] ?? data['eventId'] ?? '')
            .toString()
            .trim();
    if (docId.isNotEmpty) {
      FirestoreService.instance
          .collection('notifications')
          .doc(docId)
          .update({'seen': true, 'processed': true})
          .catchError((_) {});
    }

    if (!mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => EngineerReminderDetailScreen(
          reminderId: remId,
          engineerName: widget.userName,
          engineerId:
              _engineerUserId.isNotEmpty ? _engineerUserId : widget.userId,
          fallbackTitle: data['title']?.toString(),
          fallbackBody: data['body']?.toString(),
          fallbackCustomerName: data['customerName']?.toString(),
          fallbackDueDate: data['dueDate']?.toString(),
        ),
      ),
    );
  }

  void _handleInitialNotification() {
    if (widget.notificationData != null) {
      final data = widget.notificationData!;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final type = (data['type'] ?? data['notificationType'] ?? '')
            .toString()
            .toLowerCase();
        final remId = (data['reminderId'] ?? '').toString().trim();
        if (type == 'product_renewal_reminder' || remId.isNotEmpty) {
          _openReminderFromNotification(data);
          return;
        }
        final bookingId = extractNotificationTicketId(data);
        if (bookingId.isNotEmpty) {
          _openTicketFromNotification(data);
        } else {
          _showNotificationDialog(data);
        }
      });
    }
  }

  String _resolveDialogTitle(Map<String, dynamic> data) {
    final explicitTitle = (data['title'] ?? '').toString().trim();
    if (explicitTitle.isNotEmpty) return explicitTitle;
    switch (data['type']?.toString()) {
      case 'ticket_cancelled':
        return 'Ticket Cancelled';
      case 'new_assignment':
        return 'New Assignment';
      case 'visit_rescheduled':
        return 'Visit Schedule Updated';
      case 'visit_scheduled':
        return 'Visit Scheduled';
      case 'ticket_reassigned':
        return 'Ticket Reassigned';
      case 'ticket_updated':
      case 'status_update':
        return 'Ticket Updated';
      case 'product_renewal_reminder':
        return 'Reminder Alert';
      default:
        return 'Notification';
    }
  }

  void _showNotificationDialog(Map<String, dynamic> data) async {
    final isCancelled = data['type'] == 'ticket_cancelled';
    final bookingId = extractNotificationTicketId(data);
    final remId = (data['reminderId'] ?? '').toString().trim();
    final isReminder =
        data['type'] == 'product_renewal_reminder' || remId.isNotEmpty;
    final dialogTitle = _resolveDialogTitle(data);

    // Show in-app dialog
    showDialog(
      context: context,
      builder: (dialogContext) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  color: isCancelled
                      ? const Color(0xFFFEF2F2)
                      : ProfessionalTheme.primary(
                          context,
                        ).withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  isCancelled
                      ? Icons.cancel_rounded
                      : Icons.notifications_active,
                  color: isCancelled
                      ? const Color(0xFFEF4444)
                      : ProfessionalTheme.primary(context),
                  size: 32,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                dialogTitle,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: isCancelled
                      ? const Color(0xFF991B1B)
                      : ProfessionalTheme.textPrimary(context),
                ),
              ),
              const SizedBox(height: 12),
              if (bookingId.isNotEmpty) ...[
                _buildNotificationItem('Booking ID', '#$bookingId'),
              ],
              if (data['customerName'] != null &&
                  data['customerName'].toString().isNotEmpty) ...[
                const SizedBox(height: 8),
                _buildNotificationItem(
                  'Customer',
                  data['customerName'].toString(),
                ),
              ],
              if (data['expectedVisitDate'] != null &&
                  data['expectedVisitDate'].toString().isNotEmpty) ...[
                const SizedBox(height: 8),
                _buildNotificationItem(
                  'Expected Visit',
                  '${data['expectedVisitDate']}${data['expectedVisitTime'] != null && data['expectedVisitTime'].toString().isNotEmpty ? " at ${data['expectedVisitTime']}" : ""}',
                ),
              ],
              if (data['visitNotes'] != null &&
                  data['visitNotes'].toString().trim().isNotEmpty) ...[
                const SizedBox(height: 8),
                _buildNotificationItem(
                  'Visit Notes',
                  data['visitNotes'].toString(),
                ),
              ],
              if (data['dueDate'] != null &&
                  data['dueDate'].toString().trim().isNotEmpty) ...[
                const SizedBox(height: 8),
                _buildNotificationItem('Due Date', data['dueDate'].toString()),
              ],
              if (data['body'] != null &&
                  data['body'].toString().trim().isNotEmpty) ...[
                const SizedBox(height: 8),
                _buildNotificationItem('Message', data['body'].toString()),
              ],
              const SizedBox(height: 20),
              if (isReminder || bookingId.isNotEmpty)
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(dialogContext),
                        style: OutlinedButton.styleFrom(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          side: BorderSide(color: Colors.grey.shade300),
                        ),
                        child: Text(
                          'Dismiss',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: ProfessionalTheme.textSecondary(context),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton(
                        onPressed: () {
                          Navigator.pop(dialogContext);
                          if (isReminder) {
                            _openReminderFromNotification(data);
                          } else {
                            _openTicketFromNotification(data);
                          }
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: ProfessionalTheme.primary(context),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                        child: Text(
                          isReminder ? 'View Reminder' : 'View Ticket',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: ProfessionalTheme.textInverse(context),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                )
              else
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: ProfessionalTheme.primary(context),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      padding: const EdgeInsets.symmetric(vertical: 16),
                    ),
                    child: Text(
                      'Got It',
                      style: TextStyle(
                        color: ProfessionalTheme.textInverse(context),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNotificationItem(String label, String value) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: ProfessionalTheme.surfaceElevated(context),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: ProfessionalTheme.borderLight(context)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$label: ',
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: ProfessionalTheme.textSecondary(context),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(color: ProfessionalTheme.textPrimary(context)),
            ),
          ),
        ],
      ),
    );
  }

  void _showLogoutConfirmation() {
    showDialog(
      context: context,
      builder: (dialogContext) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  color: ProfessionalTheme.error.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.logout,
                  color: ProfessionalTheme.error,
                  size: 32,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Confirm Logout',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: ProfessionalTheme.textPrimary(context),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Are you sure you want to logout from your account?',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: ProfessionalTheme.textSecondary(context),
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(dialogContext),
                      style: OutlinedButton.styleFrom(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        side: BorderSide(color: Colors.grey.shade300),
                        backgroundColor: Colors.grey.shade200,
                        foregroundColor: ProfessionalTheme.textSecondary(
                          context,
                        ),
                      ),
                      child: Text(
                        'Cancel',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: ProfessionalTheme.textSecondary(context),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () {
                        Navigator.pop(dialogContext);
                        _performLogout();
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: ProfessionalTheme.error,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      child: Text(
                        'Logout',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: ProfessionalTheme.textInverse(context),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _performLogout() async {
    if (_isLoggingOut) return;
    _isLoggingOut = true;
    try {
      // Cancel local listeners immediately so no stale events fire during logout
      unawaited(_notificationSubscription?.cancel());
      _notificationSubscription = null;
      unawaited(_fcmSubscription?.cancel());
      _fcmSubscription = null;

      final prefs = await SharedPreferences.getInstance();
      final tenantId = prefs.getString('tenantId');

      // Clear all local session state before navigating so previous session cannot be restored
      await AuthStateService.instance.clearLocalSession();

      // Run remote status/token/tracking cleanup without blocking logout navigation
      unawaited(
        LocationService.instance
            .stopTracking(widget.userName)
            .catchError((_) {}),
      );
      if (tenantId != null && tenantId.isNotEmpty) {
        unawaited(
          FirestoreService.instance
              .updateEngineerStatus(
                tenantId: tenantId,
                username: widget.userName,
                isOnline: false,
              )
              .catchError((_) {}),
        );
      }
      unawaited(NotificationService.instance.unregisterToken().catchError((_) {}));
      unawaited(FirebaseAuth.instance.signOut().catchError((_) {}));

      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (context) => const Engineerlogin()),
        (Route<dynamic> route) => false,
      );
    } catch (_) {
      _isLoggingOut = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.white,
        statusBarIconBrightness: Brightness.dark,
        statusBarBrightness: Brightness.light,
      ),
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, result) {
          if (didPop) return;
          _handleBackNavigation();
        },
        child: Scaffold(
          key: _scaffoldKey,
          backgroundColor: Theme.of(context).scaffoldBackgroundColor,
          endDrawer: ProfessionalNavigationDrawer(
            userName: widget.userName,
            userEmail: widget.userEmail,
            onLogout: _showLogoutConfirmation,
            currentSection: _currentSection,
            onSectionChange: (section) {
              _navigateToTab(
                section == 'completed' ? 1 : 0,
                extraState: () {
                  _currentSection = section;
                  _statusFilter = null;
                  _isLoading = true;
                },
              );
            },
            barcodeEnabled: _barcodeEnabled,
            onStartTour: () => _checkAndStartEngineerTour(force: true),
          ),
          body: Column(
            children: [
              // Status bar background (time/battery area) - Location tab uses full-screen map behind status bar
              if (_selectedIndex != 2)
                Container(
                  height: MediaQuery.of(context).padding.top,
                  color: _selectedIndex == 0
                      ? Colors.white
                      : Theme.of(context).scaffoldBackgroundColor,
                ),
              Expanded(
                child: SafeArea(
                  top: false,
                  child: Column(
                    children: [
                      if (_selectedIndex == 0) _buildTopSection(),
                      Expanded(
                        child: IndexedStack(
                          index: _selectedIndex,
                          children: [
                            _buildDashboardView(),
                            _buildBookingsView(),
                            _buildLocationView(),
                            _buildProfileView(),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          bottomNavigationBar: _buildBottomNavigationBar(),
        ),
      ),
    );
  }

  Widget _buildTopSection() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0), width: 1)),
      ),
      child: Row(
        children: [
          // Logo / Avatar & Profile
          Expanded(
            child: Container(
              key: _engProfileHeaderKey,
              child: Row(
                children: [
                  const OrganizationBrandLogo(
                    radius: 18,
                    backgroundColor: Color(0xFFF1F5F9),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ListenableBuilder(
                          listenable: ThemeService.instance,
                          builder: (context, _) => Text(
                            OrganizationBrandLogo.resolveAppName(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF94A3B8),
                              letterSpacing: 0.8,
                            ),
                          ),
                        ),
                        Text(
                          widget.userName,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF0F172A),
                            letterSpacing: -0.3,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          // Online Toggle
          _buildOnlineToggle(),
          const SizedBox(width: 8),
          // Notification Bell Icon with Live Unread Badge
          _buildNotificationBell(),
          const SizedBox(width: 8),
          // Burger Menu Button
          GestureDetector(
            onTap: () => _scaffoldKey.currentState?.openEndDrawer(),
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                Icons.menu_rounded,
                color: Color(0xFF0F172A),
                size: 20,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNotificationBell() {
    final tenantId = ThemeService.instance.databaseName;
    final primaryColor = Theme.of(context).primaryColor;

    final effectiveEngId =
        _engineerUserId.isNotEmpty ? _engineerUserId : widget.userId;
    return StreamBuilder<int>(
      stream: NotificationService.instance
          .getUnreadEngineerNotificationsCountStream(
        tenantId,
        engineerName: widget.userName,
        engineerId: effectiveEngId,
      ),
      builder: (context, snapshot) {
        final unreadCount = snapshot.data ?? 0;
        return GestureDetector(
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => EngineerNotificationsPage(
                  engineerName: widget.userName,
                  engineerId: effectiveEngId,
                  userEmail: widget.userEmail,
                ),
              ),
            );
          },
          child: Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                const Icon(
                  LucideIcons.bell,
                  color: Color(0xFF0F172A),
                  size: 20,
                ),
                if (unreadCount > 0)
                  Positioned(
                    top: -4,
                    right: -6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: primaryColor,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.white, width: 1.5),
                      ),
                      constraints: const BoxConstraints(
                        minWidth: 16,
                        minHeight: 16,
                      ),
                      child: Center(
                        child: Text(
                          unreadCount > 99 ? '99+' : '$unreadCount',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 9,
                            fontWeight: FontWeight.w800,
                            height: 1.1,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildOnlineToggle() {
    final statusColor = _isOnline
        ? const Color(0xFF10B981)
        : const Color(0xFF94A3B8);
    return Container(
      key: _engStatusToggleKey,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            _isOnline ? Icons.circle : Icons.circle_outlined,
            size: 8,
            color: statusColor,
          ),
          const SizedBox(width: 5),
          Text(
            _isOnline ? "Online" : "Offline",
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: statusColor,
            ),
          ),
          const SizedBox(width: 4),
          SizedBox(
            height: 18,
            width: 30,
            child: FittedBox(
              fit: BoxFit.fill,
              child: Switch(
                value: _isOnline,
                onChanged: _toggleOnlineStatus,
                activeThumbColor: const Color(0xFF10B981),
                activeTrackColor: const Color(
                  0xFF10B981,
                ).withValues(alpha: 0.4),
                inactiveThumbColor: Colors.white,
                inactiveTrackColor: const Color(0xFFCBD5E1),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // Replacing _buildSelectedTab with _buildDashboardView and helpers
  EdgeInsets _pagePadding(BuildContext context) {
    final w = MediaQuery.of(context).size.width;
    final horizontal = w >= 420 ? 20.0 : 16.0;
    return EdgeInsets.fromLTRB(horizontal, 16, horizontal, 24);
  }

  double _sectionTitleSize(BuildContext context) {
    final w = MediaQuery.of(context).size.width;
    return w >= 420 ? 20 : 18;
  }

  Widget _sectionHeader(String title, {Widget? trailing}) {
    final titleStyle = Theme.of(context).textTheme.titleLarge?.copyWith(
      fontSize: _sectionTitleSize(context),
      fontWeight: FontWeight.w800,
      color: ProfessionalTheme.textPrimary(context),
      letterSpacing: -0.2,
    );

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: titleStyle,
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: 8), trailing],
      ],
    );
  }

  Widget _buildQuickActionsGrid() {
    final primary = Theme.of(context).primaryColor;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 1.35);
    final items = [
      _EngineerQuickAction(
        icon: Icons.assignment_rounded,
        label: 'Bookings',
        subtitle: 'Assigned jobs',
        color: primary,
        onTap: () => _navigateToTab(1),
      ),
      if (_barcodeEnabled)
        _EngineerQuickAction(
          icon: Icons.qr_code_scanner_rounded,
          label: 'Scan Barcode',
          subtitle: 'Asset scanner',
          color: const Color(0xFF10B981),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (ctx) => BarcodeScannerScreen(userName: widget.userName),
            ),
          ),
        ),
      if (_geoLocationEnabled)
        _EngineerQuickAction(
          icon: Icons.location_on_rounded,
          label: 'Live Map',
          subtitle: 'Live route',
          color: const Color(0xFFF59E0B),
          onTap: () => _navigateToTab(2),
        ),
      _EngineerQuickAction(
        icon: Icons.person_rounded,
        label: 'My Profile',
        subtitle: 'Stats & details',
        color: const Color(0xFF8B5CF6),
        onTap: () => _navigateToTab(3),
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Flexible(
              child: Text(
                'Quick Actions',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F172A),
                  letterSpacing: -0.3,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              'Tap action to open',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: Colors.grey.shade600,
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.zero,
          itemCount: items.length,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisSpacing: 14,
            crossAxisSpacing: 14,
            mainAxisExtent: 168 * textScale,
          ),
          itemBuilder: (context, index) {
            final item = items[index];
            return _buildModernEngineerActionCard(item);
          },
        ),
      ],
    );
  }

  Widget _buildModernEngineerActionCard(_EngineerQuickAction item) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFFF1F5F9), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: item.color.withValues(alpha: 0.12),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: item.onTap,
          borderRadius: BorderRadius.circular(24),
          splashColor: item.color.withValues(alpha: 0.12),
          highlightColor: item.color.withValues(alpha: 0.05),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  // 3D / Gradient Squircle Icon Pod (Concept UI)
                  Container(
                    width: 52,
                    height: 52,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          item.color.withValues(alpha: 0.18),
                          item.color.withValues(alpha: 0.05),
                        ],
                      ),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: item.color.withValues(alpha: 0.22),
                        width: 1.5,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: item.color.withValues(alpha: 0.18),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Center(
                      child: Icon(item.icon, color: item.color, size: 26),
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Label
                  Text(
                    item.label,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF0F172A),
                      letterSpacing: -0.2,
                    ),
                  ),
                  const SizedBox(height: 4),

                  // Subtitle
                  Text(
                    item.subtitle,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: Color(0xFF64748B),
                      height: 1.25,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDashboardView() {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── 1. Attendance / Check-In Hero Card ──
          if (_attendanceEnabled && !_isCheckedIn) ...[
            _buildCheckInCard(),
            const SizedBox(height: 20),
          ],

          // ── 2. Quick Action Shortcuts Grid ──
          _buildQuickActionsGrid(),
          const SizedBox(height: 24),

          // ── 3. Featured Hero Task & Active Tasks ──
          Container(
            key: _engActiveTaskKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Expanded(
                      child: Text(
                        'Recent & Active Tasks',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF0F172A),
                          letterSpacing: -0.3,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () {
                        _navigateToTab(1); // Go to Bookings
                      },
                      icon: const Icon(Icons.arrow_forward_rounded, size: 14),
                      label: const Text(
                        'View All',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      style: TextButton.styleFrom(
                        foregroundColor: Theme.of(context).primaryColor,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _buildRecentTasks(),
              ],
            ),
          ),
          const SizedBox(height: 24),

          // ── 4. Work Summary Dashboard ──
          const Text(
            'Work Summary & Analytics',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: Color(0xFF0F172A),
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 14),
          _buildWorkSummaryDashboard(),
        ],
      ),
    );
  }

  Widget _buildCheckInCard() {
    final primary = Theme.of(context).primaryColor;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: primary.withValues(alpha: 0.1),
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.location_on_rounded, color: primary, size: 32),
          ),
          const SizedBox(height: 14),
          const Text(
            'Check In to Start Your Day',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: Color(0xFF0F172A),
              letterSpacing: -0.2,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'We need your location to assign nearby tasks and track your active hours.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Color(0xFF64748B),
              fontSize: 13,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _isCheckingIn ? null : _handleCheckIn,
              icon: _isCheckingIn
                  ? const SizedBox.shrink()
                  : const Icon(Icons.login_rounded, size: 18),
              label: _isCheckingIn
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(
                        color: Colors.white,
                        strokeWidth: 2,
                      ),
                    )
                  : const Text(
                      'Check In Now',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
              style: ElevatedButton.styleFrom(
                backgroundColor: primary,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                elevation: 0,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatsCards() {
    return StreamBuilder<QuerySnapshot>(
      stream: _engineerTicketsStream,
      builder: (context, snapshot) {
        int totalCompleted = 0;
        int activeTasks = 0;
        int newlyAssigned = 0;

        if (snapshot.hasData) {
          final Set<String> seenIds = {};
          for (var doc in snapshot.data!.docs) {
            final data = doc.data() as Map<String, dynamic>;
            final bookingId = (data['bookingId'] ?? doc.id).toString();
            if (seenIds.add(bookingId)) {
              final status =
                  data['engineerStatus']?.toString().toLowerCase() ?? '';
              if (status == 'completed') {
                totalCompleted++;
              } else if (status == 'assigned') {
                newlyAssigned++;
              } else {
                activeTasks++;
              }
            }
          }
        }

        return Row(
          children: [
            Expanded(
              child: _buildStatCard(
                'Completed',
                totalCompleted.toString(),
                Icons.check_circle_outline,
                ProfessionalTheme.success,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildStatCard(
                'Active',
                activeTasks.toString(),
                Icons.run_circle_outlined,
                ProfessionalTheme.warning,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildStatCard(
                'New',
                newlyAssigned.toString(),
                Icons.new_releases_outlined,
                ProfessionalTheme.primary(context),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildStatCard(
    String title,
    String value,
    IconData icon,
    Color color,
  ) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: ProfessionalTheme.cardDecoration(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 28),
          const SizedBox(height: 12),
          Text(
            value,
            style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 4),
          Text(
            title,
            style: TextStyle(
              color: ProfessionalTheme.textSecondary(context),
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWorkSummaryDashboard() {
    return StreamBuilder<QuerySnapshot>(
      stream: _engineerTicketsStream,
      builder: (context, snapshot) {
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }

        final docs = snapshot.data!.docs;
        final now = DateTime.now();
        int currentMonthAssigned = 0;
        int currentMonthCompleted = 0;
        int pendingTickets = 0;
        int inProgressTickets = 0;

        Map<int, int> assignedPerMonth = {};
        Map<int, int> completedPerMonth = {};

        final Set<String> seenIds = {};
        for (var doc in docs) {
          final data = doc.data() as Map<String, dynamic>;
          final bookingId = (data['bookingId'] ?? doc.id).toString();
          if (!seenIds.add(bookingId)) continue;

          final rawStatus = (data['engineerStatus'] ?? '')
                  .toString()
                  .trim()
                  .isNotEmpty
              ? data['engineerStatus'].toString().trim()
              : (data['adminStatus'] ?? data['status'] ?? '').toString().trim();
          final canonicalStatus = EngineerStatusConfig.normalize(rawStatus);
          final status = canonicalStatus.toLowerCase();

          DateTime? assignedDate;
          if (data['AssignedTimestamp'] != null) {
            assignedDate = (data['AssignedTimestamp'] as Timestamp).toDate();
          }

          DateTime? completedDate;
          if (data['completedAt'] != null) {
            completedDate = (data['completedAt'] as Timestamp).toDate();
          } else if (status == 'completed') {
            completedDate = assignedDate;
          }

          if (status != 'completed') {
            if (status == 'assigned') {
              pendingTickets++;
            } else {
              inProgressTickets++;
            }
          }

          if (assignedDate != null && assignedDate.year == now.year) {
            assignedPerMonth[assignedDate.month] =
                (assignedPerMonth[assignedDate.month] ?? 0) + 1;
            if (assignedDate.month == now.month) {
              currentMonthAssigned++;
            }
          }

          if (status == 'completed' &&
              completedDate != null &&
              completedDate.year == now.year) {
            completedPerMonth[completedDate.month] =
                (completedPerMonth[completedDate.month] ?? 0) + 1;
            if (completedDate.month == now.month) {
              currentMonthCompleted++;
            }
          }
        }

        final completionPercentage = currentMonthAssigned > 0
            ? (currentMonthCompleted / currentMonthAssigned).clamp(0.0, 1.0)
            : 0.0;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── Ultra-Compact Single-Card 4-Column Metric Bar ──
            Container(
              key: _engWorkSummaryKey,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFFE2E8F0)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.03),
                    blurRadius: 6,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: _buildCompactMetric(
                          'Assigned',
                          currentMonthAssigned.toString(),
                          const Color(0xFF3B82F6),
                        ),
                      ),
                      Container(
                        width: 1,
                        height: 32,
                        color: const Color(0xFFE2E8F0),
                      ),
                      Expanded(
                        child: _buildCompactMetric(
                          'Completed',
                          currentMonthCompleted.toString(),
                          const Color(0xFF10B981),
                        ),
                      ),
                      Container(
                        width: 1,
                        height: 32,
                        color: const Color(0xFFE2E8F0),
                      ),
                      Expanded(
                        child: _buildCompactMetric(
                          'Pending',
                          pendingTickets.toString(),
                          const Color(0xFFF59E0B),
                        ),
                      ),
                      Container(
                        width: 1,
                        height: 32,
                        color: const Color(0xFFE2E8F0),
                      ),
                      Expanded(
                        child: _buildCompactMetric(
                          'In Progress',
                          inProgressTickets.toString(),
                          const Color(0xFF8B5CF6),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Divider(height: 1, color: Color(0xFFF1F5F9)),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      const Flexible(
                        flex: 0,
                        child: Text(
                          'Completion Rate',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: LinearProgressIndicator(
                            value: completionPercentage,
                            minHeight: 6,
                            backgroundColor: const Color(0xFFF1F5F9),
                            valueColor: const AlwaysStoppedAnimation<Color>(
                              Color(0xFF10B981),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        '${(completionPercentage * 100).toInt()}%',
                        style: const TextStyle(
                          fontWeight: FontWeight.w900,
                          color: Color(0xFF10B981),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            const SizedBox(height: 20),
            Container(
              key: _engMonthlyBreakdownKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          'Monthly Breakdown (${now.year})',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF0F172A),
                            letterSpacing: -0.2,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Swipe',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF94A3B8),
                            ),
                          ),
                          SizedBox(width: 2),
                          Icon(
                            Icons.arrow_forward_rounded,
                            size: 12,
                            color: Color(0xFF94A3B8),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 76,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      physics: const BouncingScrollPhysics(),
                      itemCount: now.month,
                      separatorBuilder: (context, index) =>
                          const SizedBox(width: 10),
                      itemBuilder: (context, index) {
                        int month = now.month - index;
                        int assigned = assignedPerMonth[month] ?? 0;
                        int completed = completedPerMonth[month] ?? 0;
                        String monthName = DateFormat(
                          'MMMM',
                        ).format(DateTime(now.year, month));
                        bool isCurrentMonth = index == 0;
                        final primary = Theme.of(context).primaryColor;

                        return Container(
                          width: 145,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: isCurrentMonth ? primary : Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: isCurrentMonth
                                  ? primary
                                  : const Color(0xFFE2E8F0),
                              width: 1.5,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: isCurrentMonth
                                    ? primary.withValues(alpha: 0.25)
                                    : Colors.black.withValues(alpha: 0.03),
                                blurRadius: 6,
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Expanded(
                                    child: Text(
                                      monthName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                        color: isCurrentMonth
                                            ? Colors.white
                                            : const Color(0xFF0F172A),
                                      ),
                                    ),
                                  ),
                                  if (isCurrentMonth) ...[
                                    const SizedBox(width: 4),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 5,
                                        vertical: 1,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.white.withValues(
                                          alpha: 0.25,
                                        ),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: const Text(
                                        'NOW',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 8,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 6),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Row(
                                  children: [
                                    Text(
                                      '$assigned ',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w900,
                                        color: isCurrentMonth
                                            ? Colors.white
                                            : const Color(0xFF0F172A),
                                      ),
                                    ),
                                    Text(
                                      'Assigned  ',
                                      style: TextStyle(
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w600,
                                        color: isCurrentMonth
                                            ? Colors.white.withValues(alpha: 0.8)
                                            : const Color(0xFF64748B),
                                      ),
                                    ),
                                    Text(
                                      '$completed ',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w900,
                                        color: isCurrentMonth
                                            ? Colors.white
                                            : const Color(0xFF10B981),
                                      ),
                                    ),
                                    Text(
                                      'Done',
                                      style: TextStyle(
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w600,
                                        color: isCurrentMonth
                                            ? Colors.white.withValues(alpha: 0.8)
                                            : const Color(0xFF64748B),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildCompactMetric(String label, String value, Color color) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: 19,
            fontWeight: FontWeight.w900,
            color: color,
            letterSpacing: -0.5,
          ),
        ),
        const SizedBox(height: 1),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            color: Color(0xFF64748B),
          ),
        ),
      ],
    );
  }

  Widget _buildMiniStat(String title, String value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w900,
              color: Color(0xFF0F172A),
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            title,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRecentTasks() {
    final primary = Theme.of(context).primaryColor;

    return StreamBuilder<QuerySnapshot>(
      stream: _engineerTicketsStream,
      builder: (context, snapshot) {
        if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
          return _buildNoActiveTasksEmptyState(primary);
        }

        final docs = snapshot.data!.docs;
        final Set<String> seenIds = {};
        final uniqueDocs = <QueryDocumentSnapshot>[];
        for (final d in docs) {
          final data = d.data() as Map<String, dynamic>;
          final bookingId = (data['bookingId'] ?? d.id).toString();
          if (seenIds.add(bookingId)) {
            uniqueDocs.add(d);
          }
        }

        final activeTasks = uniqueDocs.where((d) {
          final data = d.data() as Map<String, dynamic>;
          final engStatus = (data['engineerStatus'] ?? '')
              .toString()
              .toLowerCase()
              .trim();
          final admStatus = (data['adminStatus'] ?? '')
              .toString()
              .toLowerCase()
              .trim();
          final bool isCompleted =
              engStatus == 'completed' ||
              engStatus.contains('complete') ||
              admStatus == 'completed' ||
              admStatus == 'delivered' ||
              data['orderDelivered'] == true ||
              data['isDelivered'] == true ||
              data['completedAt'] != null;
          final bool isCanceled =
              admStatus == 'canceled' || admStatus == 'cancelled';
          return !isCompleted && !isCanceled;
        }).toList();

        if (activeTasks.isEmpty) {
          return _buildNoActiveTasksEmptyState(primary);
        }

        final firstDoc = activeTasks.first;
        final firstData = firstDoc.data() as Map<String, dynamic>;
        final otherDocs = activeTasks.skip(1).take(2).toList();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── HERO FEATURED TASK CARD (Admin Branding Color Highlighted) ──
            _buildHeroTaskCard(firstData, firstDoc.id),

            if (otherDocs.isNotEmpty) ...[
              const SizedBox(height: 16),
              const Text(
                'Other Active Tasks',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF64748B),
                ),
              ),
              const SizedBox(height: 8),
              ...otherDocs.map((doc) {
                final data = doc.data() as Map<String, dynamic>;
                return _buildStandardTaskCard(data, doc.id);
              }),
            ],
          ],
        );
      },
    );
  }

  Widget _buildNoActiveTasksEmptyState(Color primary) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Center(
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFF10B981).withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.task_alt_rounded,
                size: 32,
                color: Color(0xFF10B981),
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'No active tasks pending',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: Color(0xFF0F172A),
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'All tasks are completed! When new requests are assigned to you, they will appear here.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: Color(0xFF94A3B8),
                height: 1.4,
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _launchPhoneDialer(String rawPhone) async {
    String phone = rawPhone.trim().replaceAll(' ', '');
    if (phone.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Customer phone number is not available'),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }
    final sanitized = phone.replaceAll(RegExp(r'[^\d+]'), '');
    final Uri dialUri = Uri(
      scheme: 'tel',
      path: sanitized.isNotEmpty ? sanitized : phone,
    );
    try {
      final success = await launchUrl(
        dialUri,
        mode: LaunchMode.externalApplication,
      );
      if (!success) {
        final fallbackSuccess = await launchUrl(dialUri);
        if (!fallbackSuccess) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Phone app unavailable on Simulator. Number: $phone',
              ),
              backgroundColor: Colors.orangeAccent,
              duration: const Duration(seconds: 4),
            ),
          );
        }
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Phone app unavailable on Simulator. Number: $phone'),
          backgroundColor: Colors.orangeAccent,
          duration: const Duration(seconds: 4),
        ),
      );
    }
  }

  Widget _buildHeroTaskCard(Map<String, dynamic> data, String docId) {
    final primary = Theme.of(context).primaryColor;
    final bookingId = data['bookingId']?.toString() ?? 'N/A';
    final customerName = data['customerName']?.toString() ?? 'Customer';
    final deviceBrand = data['deviceBrand']?.toString() ?? '';
    final deviceType = data['deviceType']?.toString() ?? 'Service Request';
    final mobileNumber =
        (data['mobileNumber'] ??
                data['customerMobile'] ??
                data['mobile'] ??
                data['phone'] ??
                data['contactNumber'] ??
                '')
            .toString();
    final address = data['address']?.toString() ?? '';
    final status = (data['engineerStatus'] ?? data['adminStatus'] ?? 'Assigned')
        .toString();
    final isTaskCancelled = status.toLowerCase().contains('cancel');
    final statusColor = isTaskCancelled
        ? const Color(0xFFDC2626)
        : primary;
    final statusBg = isTaskCancelled
        ? const Color(0xFFFEF2F2)
        : primary.withValues(alpha: 0.08);
    final statusBorder = isTaskCancelled
        ? const Color(0xFFFCA5A5)
        : Colors.transparent;

    final cleanUser = widget.userName.trim().toLowerCase();
    final cleanId = _engineerUserId.trim().toLowerCase();
    final hName =
        (data['helperName'] ?? data['helper'] ?? data['Helper1'] ?? '')
            .toString()
            .trim()
            .toLowerCase();
    final hId = (data['helperId'] ?? '').toString().trim().toLowerCase();
    final primaryEmp =
        (data['assignedEmployee'] ?? data['assignedEngineer'] ?? '')
            .toString()
            .trim()
            .toLowerCase();
    final primaryId = (data['assignedEngineerId'] ?? '')
        .toString()
        .trim()
        .toLowerCase();

    final isPrimaryAssignment =
        (cleanUser.isNotEmpty && primaryEmp == cleanUser) ||
        (cleanId.isNotEmpty && primaryId == cleanId);
    final isHelperAssignment =
        ((cleanUser.isNotEmpty && hName == cleanUser) ||
            (cleanId.isNotEmpty && hId == cleanId)) &&
        !isPrimaryAssignment;

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            primary,
            HSLColor.fromColor(primary).withLightness(0.32).toColor(),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: primary.withValues(alpha: 0.35),
            blurRadius: 16,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Stack(
        children: [
          // Background subtle decorative pattern
          Positioned(
            right: -20,
            top: -20,
            child: Icon(
              Icons.build_circle_rounded,
              size: 140,
              color: Colors.white.withValues(alpha: 0.08),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Top Badges (Main Task Pill + Status Badge + Ticket ID)
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: isHelperAssignment
                              ? const Color(0xFFF59E0B)
                              : Colors.white.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: isHelperAssignment
                                ? const Color(0xFFFDE68A)
                                : Colors.white.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              isHelperAssignment
                                  ? Icons.handshake_rounded
                                  : Icons.badge_rounded,
                              size: 12,
                              color: Colors.white,
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                isHelperAssignment
                                    ? 'HELPER ASSIGNED'
                                    : 'PRIMARY ENGINEER',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w900,
                                  color: Colors.white,
                                  letterSpacing: 0.8,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: isTaskCancelled
                                    ? statusBg
                                    : Colors.white.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: isTaskCancelled
                                      ? statusBorder
                                      : Colors.white.withValues(alpha: 0.3),
                                ),
                              ),
                              child: Text(
                                status,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: isTaskCancelled
                                      ? statusColor
                                      : Colors.white,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                '#$bookingId',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  color: primary,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // Customer & Device Info
                Row(
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.3),
                        ),
                      ),
                      child: const Icon(
                        Icons.home_repair_service_rounded,
                        color: Colors.white,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            customerName,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w900,
                              color: Colors.white,
                              letterSpacing: -0.3,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            [
                              deviceBrand,
                              deviceType,
                            ].where((s) => s.isNotEmpty).join(' · '),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              color: Colors.white.withValues(alpha: 0.88),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),

                if (address.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Icon(
                        Icons.location_on_rounded,
                        size: 14,
                        color: Colors.white.withValues(alpha: 0.85),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          address,
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.white.withValues(alpha: 0.9),
                            fontWeight: FontWeight.w500,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ],

                const SizedBox(height: 18),
                const Divider(color: Colors.white24, height: 1),
                const SizedBox(height: 14),

                // Equal 50/50 Quick Action Buttons inside Hero Card
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () => _launchPhoneDialer(mobileNumber),
                        icon: const Icon(Icons.phone_rounded, size: 16),
                        label: const Text(
                          'Call',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: primary,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          elevation: 0,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () {
                          _navigateToTab(1);
                        },
                        icon: const Icon(Icons.arrow_forward_rounded, size: 16),
                        label: const Text(
                          'View Ticket',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.white.withValues(alpha: 0.2),
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Colors.white38),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          elevation: 0,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStandardTaskCard(Map<String, dynamic> data, String docId) {
    final primary = Theme.of(context).primaryColor;
    final bookingId = data['bookingId']?.toString() ?? '';
    final customerName = data['customerName']?.toString() ?? 'Customer';
    final deviceBrand = data['deviceBrand']?.toString() ?? 'Task';
    final status = (data['engineerStatus'] ?? data['adminStatus'] ?? 'Assigned')
        .toString();
    final isTaskCancelled = status.toLowerCase().contains('cancel');
    final statusColor = isTaskCancelled
        ? const Color(0xFFDC2626)
        : primary;
    final statusBg = isTaskCancelled
        ? const Color(0xFFFEF2F2)
        : primary.withValues(alpha: 0.08);
    final statusBorder = isTaskCancelled
        ? const Color(0xFFFCA5A5)
        : Colors.transparent;

    final cleanUser = widget.userName.trim().toLowerCase();
    final cleanId = _engineerUserId.trim().toLowerCase();
    final hName =
        (data['helperName'] ?? data['helper'] ?? data['Helper1'] ?? '')
            .toString()
            .trim()
            .toLowerCase();
    final hId = (data['helperId'] ?? '').toString().trim().toLowerCase();
    final primaryEmp =
        (data['assignedEmployee'] ?? data['assignedEngineer'] ?? '')
            .toString()
            .trim()
            .toLowerCase();
    final primaryId = (data['assignedEngineerId'] ?? '')
        .toString()
        .trim()
        .toLowerCase();

    final isPrimary =
        (cleanUser.isNotEmpty && primaryEmp == cleanUser) ||
        (cleanId.isNotEmpty && primaryId == cleanId);
    final isHelper =
        ((cleanUser.isNotEmpty && hName == cleanUser) ||
            (cleanId.isNotEmpty && hId == cleanId)) &&
        !isPrimary;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _navigateToTab(1),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: primary.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(Icons.assignment_rounded, color: primary, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          deviceBrand,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 14,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        if (bookingId.isNotEmpty)
                          Text(
                            '#$bookingId',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF94A3B8),
                            ),
                          ),
                        if (isHelper)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFEF3C7),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: const Color(
                                  0xFFF59E0B,
                                ).withValues(alpha: 0.5),
                              ),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.handshake_rounded,
                                  size: 10,
                                  color: Color(0xFFD97706),
                                ),
                                SizedBox(width: 3),
                                Flexible(
                                  child: Text(
                                    'HELPER ASSIGNED',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 9,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFFD97706),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          )
                        else if (isPrimary)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFEFF6FF),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: const Color(
                                  0xFF3B82F6,
                                ).withValues(alpha: 0.5),
                              ),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.badge_rounded,
                                  size: 10,
                                  color: Color(0xFF1D4ED8),
                                ),
                                SizedBox(width: 3),
                                Flexible(
                                  child: Text(
                                    'PRIMARY ENGINEER',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 9,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF1D4ED8),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      customerName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFF64748B),
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 110),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: statusBg,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: statusBorder),
                  ),
                  child: Text(
                    status,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: statusColor,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              const Icon(
                Icons.chevron_right_rounded,
                color: Color(0xFF94A3B8),
                size: 20,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBottomNavigationBar() {
    final primary = Theme.of(context).primaryColor;
    final isPrimaryDark =
        ThemeData.estimateBrightnessForColor(primary) == Brightness.dark;
    final barStart = primary;
    final barEnd = isPrimaryDark
        ? (Color.lerp(primary, Colors.black, 0.24) ?? primary)
        : (Color.lerp(primary, Colors.black, 0.12) ?? primary);

    final activePillColor = isPrimaryDark
        ? Colors.white
        : (HSLColor.fromColor(primary).lightness > 0.7
              ? (Color.lerp(primary, const Color(0xFF0F172A), 0.85) ??
                    const Color(0xFF0F172A))
              : HSLColor.fromColor(primary).withLightness(0.18).toColor());
    final activeForegroundColor = isPrimaryDark
        ? (primary.computeLuminance() > 0.18
              ? (Color.lerp(primary, Colors.black, 0.28) ?? primary)
              : primary)
        : Colors.white;
    final inactiveForegroundColor = isPrimaryDark
        ? Colors.white.withValues(alpha: 0.88)
        : const Color(0xFF0F172A).withValues(alpha: 0.80);

    final navItems = [
      {'icon': Icons.grid_view_rounded, 'label': 'Dashboard', 'index': 0},
      {'icon': Icons.assignment_rounded, 'label': 'Bookings', 'index': 1},
      if (_geoLocationEnabled)
        {'icon': Icons.location_on_rounded, 'label': 'Location', 'index': 2},
      {'icon': Icons.person_rounded, 'label': 'Profile', 'index': 3},
    ];

    return SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(16, 6, 16, 12),
      child: Container(
        key: _engBottomNavKey,
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [barStart, barEnd],
          ),
          borderRadius: BorderRadius.circular(34),
          border: isPrimaryDark
              ? null
              : Border.all(color: Colors.black.withValues(alpha: 0.08)),
          boxShadow: [
            BoxShadow(
              color: primary.withValues(alpha: 0.28),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: Row(
            children: List.generate(navItems.length, (i) {
              final item = navItems[i];
              final itemIndex = item['index'] as int;
              final isSelected = _selectedIndex == itemIndex;
              final icon = item['icon'] as IconData;
              final label = item['label'] as String;

              return Expanded(
                child: InkWell(
                  onTap: () {
                    _navigateToTab(itemIndex);
                  },
                  borderRadius: BorderRadius.circular(28),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: isSelected ? activePillColor : Colors.transparent,
                      borderRadius: BorderRadius.circular(28),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          icon,
                          size: 20,
                          color: isSelected
                              ? activeForegroundColor
                              : inactiveForegroundColor,
                        ),
                        const SizedBox(height: 3),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            label,
                            maxLines: 1,
                            softWrap: false,
                            style: TextStyle(
                              fontSize: 11,
                              height: 1.1,
                              fontWeight: isSelected
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: isSelected
                                  ? activeForegroundColor
                                  : inactiveForegroundColor,
                              letterSpacing: -0.1,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),
          ),
        ),
      ),
    );
  }

  Widget _buildLocationView() {
    if (!_geoLocationEnabled) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.amber.shade50,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.location_off_rounded,
                  size: 48,
                  color: Colors.amber.shade700,
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Live Map Disabled',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF1E293B),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Live Map functionality is not enabled in your organization\'s active subscription plan.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14, color: Colors.grey.shade600),
              ),
            ],
          ),
        ),
      );
    }
    return EngineerLocationScreen(engineerName: widget.userName);
  }

  Widget _buildProfileView() {
    final primary = Theme.of(context).primaryColor;

    return StreamBuilder<QuerySnapshot>(
      stream: _engineerProfileStream,
      builder: (context, snapshot) {
        Map<String, dynamic> data = {};
        if (snapshot.hasData && snapshot.data!.docs.isNotEmpty) {
          data = snapshot.data!.docs.first.data() as Map<String, dynamic>;
        }

        final email = data['Email'] ?? widget.userEmail;
        final phone = data['Phone'] ?? 'Not provided';
        final specialization = data['Specialization'] ?? 'Service Engineer';
        final address = data['Address'] ?? 'Not provided';

        return SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          physics: const BouncingScrollPhysics(),
          child: Column(
            children: [
              // Spectacular Hero Profile Card
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  vertical: 28,
                  horizontal: 20,
                ),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      primary,
                      HSLColor.fromColor(primary).withLightness(0.30).toColor(),
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: [
                    BoxShadow(
                      color: primary.withValues(alpha: 0.3),
                      blurRadius: 18,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: Column(
                  children: [
                    // Avatar Ring
                    Container(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 3),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.2),
                            blurRadius: 12,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: CircleAvatar(
                        radius: 46,
                        backgroundColor: Colors.white.withValues(alpha: 0.2),
                        child: Text(
                          (widget.userName.isNotEmpty
                                  ? widget.userName[0]
                                  : 'E')
                              .toUpperCase(),
                          style: const TextStyle(
                            fontSize: 38,
                            fontWeight: FontWeight.w900,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Name
                    Text(
                      widget.userName,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                        letterSpacing: -0.4,
                      ),
                    ),
                    const SizedBox(height: 6),

                    // Specialization Badge Pill
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.verified_user_rounded,
                            size: 14,
                            color: Colors.amberAccent,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              specialization,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                                letterSpacing: 0.2,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // Section Header
              const Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'PERSONAL & CONTACT INFORMATION',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                    color: Color(0xFF64748B),
                    letterSpacing: 1.2,
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // Modern Info Cards
              _buildProfileItem(
                Icons.email_outlined,
                'Email Address',
                email,
                onCopy: () {
                  Clipboard.setData(ClipboardData(text: email));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Email copied to clipboard'),
                      backgroundColor: Colors.blueAccent,
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                },
              ),
              _buildProfileItem(
                Icons.phone_android_outlined,
                'Mobile Number',
                phone,
                onCopy: () {
                  Clipboard.setData(ClipboardData(text: phone));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Phone number copied'),
                      backgroundColor: Colors.blueAccent,
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                },
              ),
              _buildProfileItem(
                Icons.engineering_outlined,
                'Specialization',
                specialization,
              ),
              _buildProfileItem(Icons.location_on_outlined, 'Address', address),

              const SizedBox(height: 24),

              // Logout Button
              SizedBox(
                width: double.infinity,
                height: 52,
                child: OutlinedButton.icon(
                  onPressed: _showLogoutConfirmation,
                  icon: const Icon(Icons.logout_rounded, size: 18),
                  label: const Text(
                    'Logout Account',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFEF4444),
                    side: const BorderSide(color: Color(0xFFFCA5A5)),
                    backgroundColor: const Color(0xFFFEF2F2),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 30),
            ],
          ),
        );
      },
    );
  }

  Widget _buildProfileItem(
    IconData icon,
    String label,
    String value, {
    VoidCallback? onCopy,
  }) {
    final primary = Theme.of(context).primaryColor;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: primary.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: primary, size: 20),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label.toUpperCase(),
                  style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF64748B),
                    letterSpacing: 1.0,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF0F172A),
                  ),
                ),
              ],
            ),
          ),
          if (onCopy != null)
            IconButton(
              onPressed: onCopy,
              icon: const Icon(
                Icons.copy_rounded,
                size: 16,
                color: Color(0xFF94A3B8),
              ),
              tooltip: 'Copy',
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(),
            ),
        ],
      ),
    );
  }

  Widget _buildBookingsView() {
    return StreamBuilder<QuerySnapshot>(
      stream: _engineerTicketsStream,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting && _isLoading) {
          return const ProfessionalLoadingSpinner();
        } else if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
          _isLoading = false;
          return _buildEmptyState();
        }

        final Set<String> seenIds = {};
        final List<AdminDetails> allBookings = [];
        for (var doc in snapshot.data!.docs) {
          final adminDetail = AdminDetails.fromFirestore(doc);
          final idToTrack = adminDetail.bookingId.isNotEmpty
              ? adminDetail.bookingId
              : adminDetail.docId;
          if (seenIds.add(idToTrack)) {
            allBookings.add(adminDetail);
          }
        }

        final int assignedCount = allBookings
            .where((b) => !b.isCompleted)
            .length;
        final int completedCount = allBookings
            .where((b) => b.isCompleted)
            .length;

        // Filter based on current section
        if (_currentSection == 'completed') {
          _allBookings = allBookings.where((b) => b.isCompleted).toList();
        } else {
          // Assigned tab shows ONLY non-completed tickets
          _allBookings = allBookings.where((b) => !b.isCompleted).toList();
        }

        _allBookings.sort((a, b) => b.bookingId.compareTo(a.bookingId));
        _applyFilters();
        _isLoading = false;

        return Column(
          children: [
            Padding(
              padding: _pagePadding(context).copyWith(bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _sectionHeader('Bookings'),
                  const SizedBox(height: 12),
                  Container(
                    key: _engBookingsSwitcherKey,
                    child: _buildBookingSectionSwitcher(
                      assignedCount: assignedCount,
                      completedCount: completedCount,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    key: _engBookingsSearchKey,
                    child: _buildSearchField(),
                  ),
                  if (_currentSection != 'completed') ...[
                    const SizedBox(height: 12),
                    Container(
                      key: _engBookingsFilterChipsKey,
                      child: _buildStatusFilterChips(),
                    ),
                  ],
                  const SizedBox(height: 12),
                  _buildResultsMeta(),
                ],
              ),
            ),

            // Bookings List
            Expanded(child: _buildSearchResults()),
          ],
        );
      },
    );
  }

  Widget _buildResultsMeta() {
    final primary = Theme.of(context).primaryColor;
    final label = _currentSection == 'completed'
        ? 'completed'
        : (_statusFilter != null && _statusFilter!.isNotEmpty
            ? 'in ${EngineerStatusConfig.shortLabel(_statusFilter!)}'
            : 'assigned');
    final count = _filteredBookings.length;

    return SizedBox(
      width: double.infinity,
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: primary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: primary.withValues(alpha: 0.2)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  _currentSection == 'completed'
                      ? Icons.verified_rounded
                      : Icons.assignment_rounded,
                  size: 14,
                  color: primary,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    '$count ${count == 1 ? 'ticket' : 'tickets'} $label',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: primary,
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (_searchQuery.isNotEmpty || _statusFilter != null)
            TextButton.icon(
              onPressed: () {
                _clearSearch();
                setState(() {
                  _statusFilter = null;
                  _applyFilters();
                });
              },
              icon: const Icon(Icons.close_rounded, size: 14),
              label: const Text(
                'Clear filters',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              style: TextButton.styleFrom(
                foregroundColor: primary,
                padding: EdgeInsets.zero,
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildBookingSectionSwitcher({
    required int assignedCount,
    required int completedCount,
  }) {
    final isCompleted = _currentSection == 'completed';

    Widget chip({
      required bool selected,
      required String title,
      required String count,
      required IconData icon,
      required VoidCallback onTap,
    }) {
      return Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeInOut,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
            decoration: BoxDecoration(
              color: selected
                  ? ProfessionalTheme.primary(context)
                  : ProfessionalTheme.surface(context),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: selected
                    ? ProfessionalTheme.primary(context)
                    : ProfessionalTheme.borderLight(context),
              ),
              boxShadow: selected
                  ? [
                      BoxShadow(
                        color: ProfessionalTheme.primary(
                          context,
                        ).withValues(alpha: 0.22),
                        blurRadius: 16,
                        offset: const Offset(0, 8),
                      ),
                    ]
                  : const [
                      BoxShadow(
                        color: Color(0x08000000),
                        blurRadius: 10,
                        offset: Offset(0, 4),
                      ),
                    ],
            ),
            child: Row(
              children: [
                Icon(
                  icon,
                  size: 17,
                  color: selected
                      ? ProfessionalTheme.textInverse(context)
                      : ProfessionalTheme.primary(context),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: selected
                          ? ProfessionalTheme.textInverse(context)
                          : ProfessionalTheme.textPrimary(context),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: selected
                        ? Colors.white.withValues(alpha: 0.18)
                        : ProfessionalTheme.primaryExtraLight(context),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    count,
                    style: TextStyle(
                      fontWeight: FontWeight.w900,
                      color: selected
                          ? ProfessionalTheme.textInverse(context)
                          : ProfessionalTheme.primary(context),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Row(
      children: [
        chip(
          selected: !isCompleted,
          title: 'Assigned',
          count: assignedCount.toString(),
          icon: Icons.assignment_rounded,
          onTap: () {
            if (_currentSection == 'dashboard' || _currentSection == 'assigned')
              return;
            setState(() {
              _currentSection = 'dashboard';
              _statusFilter = null;
            });
          },
        ),
        const SizedBox(width: 12),
        chip(
          selected: isCompleted,
          title: 'Completed',
          count: completedCount.toString(),
          icon: Icons.verified_rounded,
          onTap: () {
            if (_currentSection == 'completed') return;
            setState(() {
              _currentSection = 'completed';
              _statusFilter = null;
            });
          },
        ),
      ],
    );
  }

  Widget _buildEmptyState() {
    if (_currentSection == 'completed') {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 120,
                height: 120,
                decoration: BoxDecoration(
                  color: ProfessionalTheme.surface(context),
                  shape: BoxShape.circle,
                  boxShadow: ProfessionalTheme.cardShadow,
                  border: Border.all(
                    color: ProfessionalTheme.borderLight(context),
                  ),
                ),
                child: Icon(
                  Icons.assignment_turned_in_outlined,
                  size: 48,
                  color: ProfessionalTheme.textTertiary(context),
                ),
              ),
              const SizedBox(height: 24),
              Text(
                'No Completed Tickets',
                style: TextStyle(
                  fontSize: 20,
                  color: ProfessionalTheme.textPrimary(context),
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Completed service tickets will appear here automatically',
                style: TextStyle(
                  fontSize: 14,
                  color: ProfessionalTheme.textSecondary(context),
                  height: 1.5,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    } else {
      return const ProfessionalEmptyState();
    }
  }

  bool _hasDataChanged(List<DocumentSnapshot> newDocs) {
    if (_allBookings.length != newDocs.length) return true;

    for (int i = 0; i < newDocs.length; i++) {
      final newData = newDocs[i].data() as Map<String, dynamic>;
      final oldBooking = _allBookings[i];

      if (newData['bookingId'] != oldBooking.bookingId ||
          newData['engineerStatus'] != oldBooking.selectedStatus) {
        return true;
      }
    }

    return false;
  }

  Widget _buildSearchResults() {
    if (_filteredBookings.isEmpty) {
      if (_searchQuery.isNotEmpty || _statusFilter != null) {
        return _buildNoResults();
      }
      return _buildEmptyState();
    }

    return ListView.builder(
      padding: _pagePadding(context),
      itemCount: _filteredBookings.length,
      itemBuilder: (context, index) {
        var booking = _filteredBookings[index];
        TextEditingController descriptionController = TextEditingController(
          text: booking.description,
        );
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: ProfessionalBookingCard(
            key: ValueKey(booking.bookingId),
            booking: booking,
            descriptionController: descriptionController,
            index: index,
            userName: widget.userName,
            userId: widget.userId,
            isCompletedSection: _currentSection == 'completed',
          ),
        );
      },
    );
  }

  Widget _buildSearchField() {
    final primary = Theme.of(context).primaryColor;
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: TextField(
        controller: _searchController,
        onChanged: _onSearchChanged,
        style: const TextStyle(
          color: Color(0xFF0F172A),
          fontWeight: FontWeight.w600,
          fontSize: 14,
        ),
        decoration: InputDecoration(
          hintText: 'Search by Booking ID or Customer...',
          hintStyle: const TextStyle(
            color: Color(0xFF94A3B8),
            fontWeight: FontWeight.w500,
            fontSize: 13,
          ),
          prefixIcon: Icon(Icons.search_rounded, color: primary, size: 20),
          suffixIcon: _searchQuery.isNotEmpty
              ? IconButton(
                  icon: const Icon(
                    Icons.cancel_rounded,
                    color: Color(0xFF94A3B8),
                    size: 18,
                  ),
                  onPressed: _clearSearch,
                )
              : null,
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 14,
          ),
        ),
      ),
    );
  }

  void _onSearchChanged(String value) {
    // Cancel previous timer
    _searchDebounceTimer?.cancel();

    // Start new timer
    _searchDebounceTimer = Timer(const Duration(milliseconds: 300), () {
      if (mounted) {
        setState(() {
          _searchQuery = value.trim();
          _applyFilters();
        });
      }
    });
  }

  void _clearSearch() {
    _searchController.clear();
    setState(() {
      _searchQuery = '';
      _applyFilters();
    });
  }

  String _effectiveCanonicalStatus(AdminDetails booking) {
    if (booking.isCanceled ||
        booking.selectedStatus.toLowerCase().contains('cancel')) {
      return EngineerStatusConfig.cancelled;
    }
    return EngineerStatusConfig.normalize(booking.selectedStatus);
  }

  void _applyFilters() {
    final normalizedFilter = (_statusFilter != null && _statusFilter!.isNotEmpty)
        ? EngineerStatusConfig.normalize(_statusFilter)
        : null;
    _filteredBookings = _allBookings.where((b) {
      final matchesSearch =
          _searchQuery.isEmpty ||
          b.bookingId.toLowerCase().contains(_searchQuery.toLowerCase()) ||
          b.customerName.toLowerCase().contains(_searchQuery.toLowerCase());
      final matchesStatus = normalizedFilter == null
          ? true
          : _effectiveCanonicalStatus(b) == normalizedFilter;
      return matchesSearch && matchesStatus;
    }).toList();
  }

  Widget _buildStatusFilterChips() {
    final primary = Theme.of(context).primaryColor;
    final Map<String, int> statusCounts = {};
    for (final b in _allBookings) {
      final canonical = _effectiveCanonicalStatus(b);
      statusCounts[canonical] = (statusCounts[canonical] ?? 0) + 1;
    }

    final statuses = <String>[
      ...EngineerStatusConfig.filterTabStatuses,
      if ((statusCounts[EngineerStatusConfig.cancelled] ?? 0) > 0)
        EngineerStatusConfig.cancelled,
    ];

    Widget buildChip({
      required String label,
      required int count,
      required bool isSelected,
      required VoidCallback onTap,
    }) {
      return Padding(
        padding: const EdgeInsets.only(right: 8),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(20),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 8,
            ),
            decoration: BoxDecoration(
              color: isSelected ? primary : const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: isSelected ? primary : const Color(0xFFE2E8F0),
                width: 1,
              ),
              boxShadow: isSelected
                  ? [
                      BoxShadow(
                        color: primary.withValues(alpha: 0.25),
                        blurRadius: 6,
                        offset: const Offset(0, 3),
                      ),
                    ]
                  : [],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isSelected) ...[
                  const Icon(
                    Icons.check_rounded,
                    size: 14,
                    color: Colors.white,
                  ),
                  const SizedBox(width: 4),
                ],
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    color: isSelected ? Colors.white : const Color(0xFF475569),
                    fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1.5,
                  ),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? Colors.white.withValues(alpha: 0.22)
                        : const Color(0xFFE2E8F0),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '$count',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color:
                          isSelected ? Colors.white : const Color(0xFF334155),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final normalizedFilter = (_statusFilter != null && _statusFilter!.isNotEmpty)
        ? EngineerStatusConfig.normalize(_statusFilter)
        : null;

    return SizedBox(
      width: double.infinity,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        child: Row(
        children: [
          buildChip(
            label: 'All',
            count: _allBookings.length,
            isSelected: normalizedFilter == null,
            onTap: () {
              setState(() {
                _statusFilter = null;
                _applyFilters();
              });
            },
          ),
          ...statuses.map((status) {
            final isSelected = normalizedFilter == status;
            return buildChip(
              label: _shortenStatus(status),
              count: statusCounts[status] ?? 0,
              isSelected: isSelected,
              onTap: () {
                setState(() {
                  _statusFilter = isSelected ? null : status;
                  _applyFilters();
                });
              },
            );
          }),
        ],
      ),
      ),
    );
  }

  Widget _buildNoResults() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.search_off,
            size: 64,
            color: ProfessionalTheme.textTertiary(context),
          ),
          const SizedBox(height: 16),
          Text(
            'No results found',
            style: TextStyle(
              fontSize: 18,
              color: ProfessionalTheme.textSecondary(context),
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Try adjusting your search terms',
            style: TextStyle(color: ProfessionalTheme.textTertiary(context)),
          ),
        ],
      ),
    );
  }

  String _shortenStatus(String status) =>
      EngineerStatusConfig.shortLabel(status);
}

// Professional Booking List Card (Clean High-Density List Tile)
class ProfessionalBookingCard extends StatelessWidget {
  final AdminDetails booking;
  final TextEditingController descriptionController;
  final int index;
  final String userName;
  final String? userId;
  final bool isCompletedSection;

  const ProfessionalBookingCard({
    super.key,
    required this.booking,
    required this.descriptionController,
    required this.index,
    required this.userName,
    this.userId,
    this.isCompletedSection = false,
  });

  void _openDetailsPage(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => TicketDetailScreen(
          booking: booking,
          descriptionController: descriptionController,
          index: index,
          userName: userName,
          userId: userId ?? '',
          isCompletedSection: isCompletedSection,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).primaryColor;
    final isCancelled = booking.isCanceled ||
        booking.selectedStatus.toLowerCase().contains('cancel');
    final status = isCancelled ? 'Cancelled' : booking.selectedStatus;
    final customerName = booking.customerName.trim();
    final headingText = customerName.isNotEmpty
        ? '${booking.bookingId} - $customerName'
        : booking.bookingId;
    final deviceLabel = [
      booking.deviceBrand,
      booking.deviceType,
    ].where((s) => s.trim().isNotEmpty).join(' · ');

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _openDetailsPage(context),
          child: Padding(
            padding: const EdgeInsets.all(15),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Top Row: Serial + Ticket ID - Customer Name + Status Badge
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Text(
                      '${index + 1}',
                      style: TextStyle(
                        color: primary,
                        fontWeight: FontWeight.w800,
                        fontSize: 12.5,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        headingText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF0F172A),
                          letterSpacing: -0.2,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 118),
                      child: _buildStatusChip(context, status),
                    ),
                  ],
                ),

                // Role Badge + Optional Helper/Lead Info
                if (booking.isHelperAssignment(userName) ||
                    booking.isPrimaryAssignment(userName)) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (booking.isHelperAssignment(userName))
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFEF3C7),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Text(
                            'Helper Assigned',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFFD97706),
                            ),
                          ),
                        )
                      else if (booking.isPrimaryAssignment(userName))
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEFF6FF),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Text(
                            'Primary Engineer',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF1D4ED8),
                            ),
                          ),
                        ),
                      if (booking.isHelperAssignment(userName) &&
                          booking.assignedEmployee.isNotEmpty)
                        Text(
                          'Lead: ${booking.assignedEmployee}',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFFD97706),
                          ),
                        )
                      else if (booking.isPrimaryAssignment(userName) &&
                          booking.helpers.isNotEmpty)
                        Text(
                          'Helper: ${booking.helpers.join(", ")}',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF1D4ED8),
                          ),
                        ),
                    ],
                  ),
                ],

                // Device Name & Type
                if (deviceLabel.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    deviceLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      color: Color(0xFF64748B),
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],

                // Expected Visit Date & Time
                if (booking.hasVisitSchedule) ...[
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: primary.withValues(alpha: 0.07),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: primary.withValues(alpha: 0.16),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.calendar_today_rounded,
                          size: 13.5,
                          color: primary,
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            'Visit: ${booking.formattedVisitSchedule}',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF1E293B),
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                // Bottom Row: Duration / Days + View Details
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        booking.daysDisplayText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF64748B),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'View Details',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: primary,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          Icons.arrow_forward_rounded,
                          size: 14,
                          color: primary,
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStatusChip(BuildContext context, String status) {
    final config = EngineerStatusConfig.badgeStyle(status);

    final color = config['color'] as Color;
    final text = config['text'] as String;
    final icon = config['icon'] as IconData;
    final bgColor =
        (config['bgColor'] as Color?) ?? color.withValues(alpha: 0.1);
    final borderColor =
        (config['borderColor'] as Color?) ?? color.withValues(alpha: 0.25);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// Dedicated Full-Screen Ticket Details Page
class TicketDetailScreen extends StatefulWidget {
  final AdminDetails booking;
  final TextEditingController? descriptionController;
  final int index;
  final String userName;
  final String userId;
  final bool isCompletedSection;

  const TicketDetailScreen({
    super.key,
    required this.booking,
    this.descriptionController,
    this.index = 0,
    required this.userName,
    this.userId = '',
    this.isCompletedSection = false,
  });

  @override
  State<TicketDetailScreen> createState() => _TicketDetailScreenState();
}

class _TicketDetailScreenState extends State<TicketDetailScreen> {
  final ImagePicker _picker = ImagePicker();
  List<XFile>? _imageFiles = [];
  final TextEditingController _amountController = TextEditingController();
  final TextEditingController _paymentAmountController =
      TextEditingController();
  final TextEditingController _otherPaymentController = TextEditingController();
  late final TextEditingController _effectiveDescriptionController;
  bool _isPickingImages = false;
  bool _isReadOnly = false;
  bool _isEditing = false;
  bool _isUploading = false;
  bool _isDeliveryTicket = false;
  String _currentStatus = '';
  String _selectedPaymentType = 'Cash';
  String _selectedPaymentMethod = 'Visiting Charge';
  List<Map<String, dynamic>> _payments = [];
  double? _capturedLat;
  double? _capturedLng;
  bool _isLoadingLocation = false;

  // Edit-mode rollback snapshots for Cancel
  String _snapshotStatus = '';
  String _snapshotDescription = '';
  String _snapshotPaymentType = 'Cash';
  String _snapshotOtherPaymentType = '';
  String _snapshotAmount = '';
  List<Map<String, dynamic>> _snapshotPayments = [];
  double? _snapshotLat;
  double? _snapshotLng;

  // Real-time Cancellation State
  bool _isLiveCancelled = false;
  String _liveCancellationReason = '';
  String _liveCancelledByRole = 'Admin';
  Timestamp? _liveCancelledAt;
  StreamSubscription<DocumentSnapshot>? _ticketSubscription;

  bool get _isHelper =>
      widget.booking.isHelperAssignment(widget.userName, widget.userId);

  bool get _canEditControls =>
      _isEditing &&
      !_isReadOnly &&
      !_isHelper &&
      !_isLiveCancelled &&
      !widget.booking.isCanceled;

  void _enterEditMode() {
    if (_isReadOnly ||
        _isHelper ||
        _isLiveCancelled ||
        widget.booking.isCanceled) {
      return;
    }
    setState(() {
      _snapshotStatus = _currentStatus;
      _snapshotDescription = _effectiveDescriptionController.text;
      _snapshotPaymentType = _selectedPaymentType;
      _snapshotOtherPaymentType = _otherPaymentController.text;
      _snapshotAmount = _amountController.text;
      _snapshotPayments = _payments
          .map((p) => Map<String, dynamic>.from(p))
          .toList();
      _snapshotLat = _capturedLat;
      _snapshotLng = _capturedLng;
      _isEditing = true;
    });
  }

  void _cancelEditMode() {
    FocusScope.of(context).unfocus();
    setState(() {
      _currentStatus = _snapshotStatus;
      _effectiveDescriptionController.text = _snapshotDescription;
      widget.booking.description = _snapshotDescription;
      _selectedPaymentType = _snapshotPaymentType;
      _otherPaymentController.text = _snapshotOtherPaymentType;
      _amountController.text = _snapshotAmount;
      widget.booking.amount = _snapshotAmount;
      _payments = _snapshotPayments
          .map((p) => Map<String, dynamic>.from(p))
          .toList();
      _paymentAmountController.clear();
      _imageFiles = [];
      _capturedLat = _snapshotLat;
      _capturedLng = _snapshotLng;
      _isEditing = false;
    });
  }

  void _launchPhoneDialer(String rawPhone) async {
    String phone = rawPhone.trim().replaceAll(' ', '');
    if (phone.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Customer phone number is not available'),
          backgroundColor: Colors.redAccent,
        ),
      );
      return;
    }
    final sanitized = phone.replaceAll(RegExp(r'[^\d+]'), '');
    final Uri dialUri = Uri(
      scheme: 'tel',
      path: sanitized.isNotEmpty ? sanitized : phone,
    );
    try {
      final success = await launchUrl(
        dialUri,
        mode: LaunchMode.externalApplication,
      );
      if (!success) {
        final fallbackSuccess = await launchUrl(dialUri);
        if (!fallbackSuccess) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Phone app unavailable on Simulator. Number: $phone',
              ),
              backgroundColor: Colors.orangeAccent,
              duration: const Duration(seconds: 4),
            ),
          );
        }
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Phone app unavailable on Simulator. Number: $phone'),
          backgroundColor: Colors.orangeAccent,
          duration: const Duration(seconds: 4),
        ),
      );
    }
  }

  Future<void> _logManualLocation() async {
    if (!_canEditControls) {
      _showSnackBar(
        (_isLiveCancelled || widget.booking.isCanceled)
            ? 'Location logging is disabled for cancelled tickets.'
            : _isHelper
                ? 'Location logging is restricted for Helper assignments.'
                : 'Tap Edit to log current location.',
        ProfessionalTheme.error,
      );
      return;
    }
    setState(() => _isLoadingLocation = true);
    try {
      Position position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );
      setState(() {
        _capturedLat = position.latitude;
        _capturedLng = position.longitude;
      });
      _showSnackBar('Location captured!', ProfessionalTheme.success);
    } catch (e) {
      _showSnackBar('Error capturing location: $e', ProfessionalTheme.error);
    } finally {
      setState(() => _isLoadingLocation = false);
    }
  }

  @override
  void initState() {
    super.initState();
    if (widget.booking.isCanceled) {
      _isLiveCancelled = true;
      _liveCancellationReason = widget.booking.cancellationReason;
      _liveCancelledByRole = widget.booking.cancelledByRole.isNotEmpty
          ? widget.booking.cancelledByRole
          : 'Admin';
      _liveCancelledAt = widget.booking.cancelledAt;
    }
    _amountController.text = widget.booking.amount;
    _effectiveDescriptionController = widget.descriptionController ??
        TextEditingController(text: widget.booking.description);
    _currentStatus = widget.booking.selectedStatus.trim().isNotEmpty
        ? EngineerStatusConfig.normalize(widget.booking.selectedStatus)
        : EngineerStatusConfig.assigned;
    _isDeliveryTicket = widget.booking.bookingId.toUpperCase().startsWith('D');
    _selectedPaymentType = widget.booking.paymentType.isNotEmpty
        ? ([
                'Cash',
                'UPI Transaction',
                'Cheque',
                'Net Banking',
                'Others',
              ].contains(widget.booking.paymentType)
              ? widget.booking.paymentType
              : 'Others')
        : 'Cash';
    if (_selectedPaymentType == 'Others') {
      _otherPaymentController.text = widget.booking.paymentType;
    }

    _loadExistingPayments();
    _updateReadOnlyStatus();
    _listenToTicketDoc();
  }

  String get _effectiveTicketId {
    final bId = widget.booking.bookingId.trim();
    if (bId.isNotEmpty) return bId;
    return widget.booking.docId.trim();
  }

  void _listenToTicketDoc() {
    final bookingId = _effectiveTicketId;
    if (bookingId.isEmpty) return;
    _ticketSubscription = FirestoreService.instance
        .collection('Admin_ticket_entry')
        .doc(bookingId)
        .snapshots()
        .listen((snapshot) {
          if (!snapshot.exists || !mounted) return;
          final data = snapshot.data();
          if (data == null) return;
          final s = (data['status'] ?? '').toString().toLowerCase().trim();
          final adm = (data['adminStatus'] ?? '')
              .toString()
              .toLowerCase()
              .trim();
          final eng = (data['engineerStatus'] ?? '')
              .toString()
              .toLowerCase()
              .trim();
          final cus =
              (data['Customer_decision'] ?? data['customerStatus'] ?? '')
                  .toString()
                  .toLowerCase()
                  .trim();

          final isCancelled =
              s == 'cancelled' ||
              s == 'canceled' ||
              adm == 'cancelled' ||
              adm == 'canceled' ||
              eng == 'cancelled' ||
              eng == 'canceled' ||
              cus == 'cancelled' ||
              cus == 'canceled';

          if (isCancelled) {
            setState(() {
              _isLiveCancelled = true;
              _liveCancellationReason =
                  (data['cancellationReason'] ??
                          data['cancellation_reason'] ??
                          data['cancelReason'] ??
                          data['Reason_cancel'] ??
                          _liveCancellationReason)
                      .toString()
                      .trim();
              _liveCancelledByRole =
                  (data['cancelledByRole'] ?? _liveCancelledByRole)
                      .toString()
                      .trim();
              if (data['cancelledAt'] is Timestamp) {
                _liveCancelledAt = data['cancelledAt'] as Timestamp;
              }
              _isReadOnly = true;
              _isEditing = false;
              _currentStatus = 'Cancelled';
            });
          }
        });
  }

  @override
  void dispose() {
    _ticketSubscription?.cancel();
    if (widget.descriptionController == null) {
      _effectiveDescriptionController.dispose();
    }
    _amountController.dispose();
    _paymentAmountController.dispose();
    _otherPaymentController.dispose();
    super.dispose();
  }

  void _loadExistingPayments() {
    final ticketId = _effectiveTicketId;
    if (ticketId.isEmpty) return;
    FirestoreService.instance
        .collection('Admin_ticket_entry')
        .doc(ticketId)
        .get()
        .then((docSnap) async {
          Map<String, dynamic>? data = docSnap.data();
          if (data == null) {
            final query = await FirestoreService.instance
                .collection('Admin_ticket_entry')
                .where('bookingId', isEqualTo: ticketId)
                .limit(1)
                .get();
            if (query.docs.isNotEmpty) {
              data = query.docs.first.data();
            }
          }
          if (data != null &&
              data.containsKey('payments') &&
              data['payments'] is List) {
            try {
              List paymentsList = data['payments'];
              final parsed = paymentsList
                  .map<Map<String, dynamic>>((p) {
                    if (p is Map) return Map<String, dynamic>.from(p);
                    return {};
                  })
                  .where((m) => m.isNotEmpty)
                  .toList();

              if (!mounted) return;
              setState(() {
                _payments = parsed;
              });
              _recomputeTotalAmountFromPayments();
            } catch (_) {}
          }
        });
  }

  void _recomputeTotalAmountFromPayments() {
    if (_payments.isEmpty) return;
    final total = _payments.fold<num>(0, (acc, p) {
      final v = p['amount'];
      if (v is num) return acc + v;
      if (v is String) return acc + (double.tryParse(v) ?? 0);
      return acc;
    }).toDouble();

    _amountController.text = total.toStringAsFixed(2);
    widget.booking.amount = _amountController.text;
  }

  void _updateReadOnlyStatus() {
    final bool isHelper = _isHelper;
    final bool wasCompleted =
        widget.booking.selectedStatus.toLowerCase() == 'completed';
    final bool wasDelivered =
        widget.booking.selectedStatus.toLowerCase() == 'delivered';

    setState(() {
      _isReadOnly =
          isHelper ||
          wasCompleted ||
          wasDelivered ||
          _currentStatus.toLowerCase() == 'completed' ||
          _currentStatus.toLowerCase() == 'delivered' ||
          widget.booking.isCanceled ||
          _isLiveCancelled ||
          widget.isCompletedSection;

      if (_isLiveCancelled || widget.booking.isCanceled) {
        _currentStatus = 'Cancelled';
      } else if (wasCompleted || _currentStatus.toLowerCase() == 'completed') {
        _currentStatus = 'Completed';
      } else if ((wasDelivered ||
              _currentStatus.toLowerCase() == 'delivered') &&
          _isDeliveryTicket) {
        _currentStatus = 'Delivered';
      }
    });
  }

  Future<void> _pickImages() async {
    if (_isPickingImages || !_canEditControls) return;

    setState(() {
      _isPickingImages = true;
    });

    try {
      final List<XFile> selectedImages = await _picker.pickMultiImage();
      if (selectedImages.isNotEmpty) {
        setState(() {
          _imageFiles = selectedImages.length <= 3
              ? selectedImages
              : selectedImages.sublist(0, 3);
        });
      }
    } finally {
      setState(() {
        _isPickingImages = false;
      });
    }
  }

  Future<List<String>> _uploadImages(List<XFile> imageFiles) async {
    List<String> downloadUrls = [];
    for (var imageFile in imageFiles) {
      try {
        final downloadUrl = await StorageService.instance.uploadWorkerImage(
          userName: widget.userName,
          file: File(imageFile.path),
        );
        if (downloadUrl != null) {
          downloadUrls.add(downloadUrl);
        }
      } catch (e) {
        debugPrint('Error uploading image: $e');
      }
    }
    return downloadUrls;
  }

  void _addPayment() {
    if (!_canEditControls) {
      _showSnackBar(
        _isHelper || _isReadOnly
            ? 'Payments can only be added by the Primary Engineer.'
            : 'Tap Edit to add payment entries.',
        ProfessionalTheme.error,
      );
      return;
    }

    String paymentTypeToSave = _selectedPaymentType == 'Others'
        ? _otherPaymentController.text.trim()
        : _selectedPaymentType;

    String method = _selectedPaymentMethod;
    String amtText = _paymentAmountController.text.trim();

    if (paymentTypeToSave.isEmpty || method.isEmpty || amtText.isEmpty) {
      _showSnackBar(
        'Please select payment method and enter amount',
        ProfessionalTheme.error,
      );
      return;
    }

    double? amt = double.tryParse(amtText);
    if (amt == null) {
      _showSnackBar('Enter a valid amount', ProfessionalTheme.error);
      return;
    }

    final now = DateTime.now();
    Map<String, dynamic> paymentEntry = {
      'paymentType': paymentTypeToSave,
      'paymentMethod': method,
      'amount': amt,
      'addedBy': widget.userName,
      'addedAt': Timestamp.now(),
      'visitDate': DateFormat('yyyy-MM-dd').format(now),
      'ticketStatus': _currentStatus,
    };

    setState(() {
      _payments.add(paymentEntry);
      _paymentAmountController.clear();
    });

    _recomputeTotalAmountFromPayments();
    _showSnackBar('Payment added to list', ProfessionalTheme.success);
  }

  void _showSnackBar(String message, Color color) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: color,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    );
  }

  Future<void> _performUpdate() async {
    // 1. Frontend validation: Block Helper-assigned engineers from modifying ticket
    if (_isHelper) {
      _showSnackBar(
        'Helper assignment is read-only. Updates can only be performed by the Primary Engineer.',
        ProfessionalTheme.error,
      );
      return;
    }

    if (_isReadOnly) {
      _showSnackBar(
        'This ticket is read-only and cannot be updated.',
        ProfessionalTheme.error,
      );
      return;
    }

    if (!_isEditing || _isUploading) {
      return;
    }

    String paymentTypeToSave = _selectedPaymentType == 'Others'
        ? _otherPaymentController.text.trim()
        : _selectedPaymentType;

    if (_currentStatus.isEmpty ||
        _effectiveDescriptionController.text.trim().isEmpty) {
      _showSnackBar(
        'Status and Status Description are required!',
        ProfessionalTheme.error,
      );
      return;
    }

    bool? confirm = await showDialog<bool>(
      context: context,
      builder: (context) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  color: ProfessionalTheme.primary(
                    context,
                  ).withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.update,
                  color: ProfessionalTheme.primary(context),
                  size: 32,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Confirm Update',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: ProfessionalTheme.textPrimary(context),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Are you sure you want to update this job with the current information?',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: ProfessionalTheme.textSecondary(context),
                ),
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(context, false),
                      style: OutlinedButton.styleFrom(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        side: BorderSide(
                          color: ProfessionalTheme.borderMedium(context),
                        ),
                      ),
                      child: Text(
                        'Cancel',
                        style: TextStyle(
                          color: ProfessionalTheme.textSecondary(context),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton(
                      onPressed: () => Navigator.pop(context, true),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: ProfessionalTheme.primary(context),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      child: Text(
                        'Update',
                        style: TextStyle(
                          color: ProfessionalTheme.textInverse(context),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );

    if (confirm == true) {
      setState(() => _isUploading = true);
      try {
        final String bookingId = _effectiveTicketId;
        if (bookingId.isEmpty) {
          _showSnackBar(
            'Unable to update ticket: missing ticket ID.',
            ProfessionalTheme.error,
          );
          return;
        }
        AdminDetails effectiveBooking = widget.booking;

        // 2. Backend verification: Check live ticket assignment in Firestore database
        try {
          DocumentSnapshot? docSnap;
          try {
            docSnap = await FirestoreService.instance
                .collection('Admin_ticket_entry')
                .doc(bookingId)
                .get();
          } catch (_) {}

          if (docSnap == null || !docSnap.exists) {
            try {
              docSnap = await FirestoreService.instance
                  .collection('Raised_tickets')
                  .doc(bookingId)
                  .get();
            } catch (_) {}
          }

          if (docSnap != null && docSnap.exists) {
            final liveBooking = AdminDetails.fromFirestore(docSnap);
            effectiveBooking = liveBooking;
            if (liveBooking.isCanceled) {
              _showSnackBar(
                'Operation Rejected: This ticket has been cancelled.',
                ProfessionalTheme.error,
              );
              if (mounted) {
                setState(() {
                  _isReadOnly = true;
                  _isLiveCancelled = true;
                  _currentStatus = 'Cancelled';
                });
              }
              return;
            }
            if (liveBooking.isHelperAssignment(
              widget.userName,
              widget.userId,
            )) {
              _showSnackBar(
                'Unauthorized: Helper assignment is read-only. Updates can only be performed by the Primary Engineer.',
                ProfessionalTheme.error,
              );
              if (mounted) {
                setState(() {
                  _isReadOnly = true;
                });
              }
              return;
            }
          }
        } catch (e) {
          debugPrint('Backend assignment verification error: $e');
        }

        List<String> newImageUrls = await _uploadImages(_imageFiles ?? []);
        List<String> allImageUrls = [
          ...widget.booking.imageUrls,
          ...newImageUrls,
        ];

        final String updateDesc =
            _effectiveDescriptionController.text.trim().isNotEmpty
            ? _effectiveDescriptionController.text.trim()
            : 'Status updated to $_currentStatus by engineer';

        Map<String, dynamic> updateData = {
          'engineerStatus': _currentStatus,
          'description': updateDesc,
          'statusDescription': updateDesc,
          'amount': double.tryParse(_amountController.text.trim()) ?? 0,
          'imageUrls': allImageUrls,
          'lastUpdated': FieldValue.serverTimestamp(),
          'PaymentType': paymentTypeToSave,
          'lastUpdatedBy': widget.userName,
        };

        if (_payments.isNotEmpty) {
          updateData['payments'] = _payments.map((p) {
            final copy = Map<String, dynamic>.from(p);
            copy['addedAt'] ??= Timestamp.now();
            return copy;
          }).toList();
        }

        updateData['statusHistory'] = [
          {
            'status': _currentStatus,
            'timestamp': Timestamp.now(),
            'updatedBy': widget.userName,
          },
        ];

        final bool isNowCompleted =
            _currentStatus.toLowerCase() == 'completed' ||
            (_isDeliveryTicket && _currentStatus.toLowerCase() == 'delivered');

        if (_currentStatus.toLowerCase() == 'completed') {
          updateData['engineerStatus'] = 'Completed';
          updateData['completedAt'] = FieldValue.serverTimestamp();
          updateData['completedBy'] = widget.userName;
        }

        if (_isDeliveryTicket && _currentStatus.toLowerCase() == 'delivered') {
          updateData['engineerStatus'] = 'Delivered';
          updateData['adminStatus'] = 'Delivered';
          updateData['customerStatus'] = 'Delivered';
          updateData['completedAt'] = FieldValue.serverTimestamp();
          updateData['completedBy'] = widget.userName;
          updateData['orderDelivered'] = true;
          updateData['isDelivered'] = true;
        }

        if (isNowCompleted &&
            !widget.booking.completionFeedbackNotificationSent) {
          updateData['completionFeedbackNotificationSent'] = true;
        }

        // Direct write to Admin_ticket_entry
        await FirestoreService.instance
            .collection('Admin_ticket_entry')
            .doc(bookingId)
            .set(updateData, SetOptions(merge: true));

        // Direct write to Raised_tickets
        try {
          await FirestoreService.instance
              .collection('Raised_tickets')
              .doc(bookingId)
              .set(updateData, SetOptions(merge: true));
        } catch (_) {}

        // Direct write to Engineer_updates
        await FirestoreService.instance
            .collection('Engineer_updates')
            .doc(bookingId)
            .set({
              'bookingId': bookingId,
              'PaymentType': paymentTypeToSave,
              'engineerStatus': _currentStatus,
              'statusDescription': updateDesc,
              'amount': double.tryParse(_amountController.text.trim()) ?? 0,
              'updatedBy': widget.userName,
              'updatedAt': FieldValue.serverTimestamp(),
              'imageUrls': allImageUrls,
              'payments': _payments.map((p) {
                final copy = Map<String, dynamic>.from(p);
                copy['addedAt'] ??= Timestamp.now();
                return copy;
              }).toList(),
              'lat': _capturedLat,
              'lng': _capturedLng,
            }, SetOptions(merge: true));

        _showSnackBar('Job updated successfully!', ProfessionalTheme.success);

        await NotificationService.sendNotificationToFirestore(
          audience: 'admin',
          title: 'Engineer Job Update',
          body:
              'Engineer ${widget.userName} updated ticket $bookingId to: $_currentStatus',
          type: 'engineer_status_update',
          bookingId: bookingId,
          engineerName: widget.userName,
          customerName: widget.booking.customerName,
        );

        // Notify assigned primary engineer and other eligible assigned engineers in Engineer Module
        final List<String> targetEngineers = [];
        final Set<String> seenEngLower = {};
        void addEligibleEngineer(String raw) {
          final cleaned = raw.trim();
          final lower = cleaned.toLowerCase();
          if (cleaned.isEmpty ||
              lower == 'not assigned' ||
              lower == 'null' ||
              lower == 'n/a') {
            return;
          }
          if (seenEngLower.add(lower)) {
            targetEngineers.add(cleaned);
          }
        }

        final primaryEng = effectiveBooking.assignedEmployee.isNotEmpty
            ? effectiveBooking.assignedEmployee
            : (effectiveBooking.assignedEngineer.isNotEmpty
                ? effectiveBooking.assignedEngineer
                : widget.userName);
        addEligibleEngineer(primaryEng);
        for (final h in effectiveBooking.helpers) {
          addEligibleEngineer(h);
        }
        addEligibleEngineer(effectiveBooking.helperName);
        addEligibleEngineer(effectiveBooking.helper1);

        final custLabel = effectiveBooking.customerName.trim().isNotEmpty
            ? effectiveBooking.customerName.trim()
            : (widget.booking.customerName.trim().isNotEmpty
                ? widget.booking.customerName.trim()
                : 'Customer');
        final defaultDesc = 'Status updated to $_currentStatus by engineer';
        final compactDesc = updateDesc == defaultDesc
            ? ''
            : (updateDesc.length > 100
                ? '${updateDesc.substring(0, 97)}...'
                : updateDesc);
        final updateSummary = compactDesc.isNotEmpty
            ? 'Status updated to $_currentStatus — $compactDesc'
            : 'Status updated to $_currentStatus';
        final engNotifBody =
            'Ticket #$bookingId ($custLabel): $updateSummary';
        final eventPrefix =
            'eng_upd_${bookingId}_${DateTime.now().millisecondsSinceEpoch}';

        for (final targetEng in targetEngineers) {
          final engKey = targetEng.toLowerCase().replaceAll(
            RegExp(r'[^a-z0-9]'),
            '_',
          );
          String targetEngId = '';
          if (effectiveBooking.isPrimaryAssignment(targetEng)) {
            targetEngId = effectiveBooking.assignedEngineerId.isNotEmpty
                ? effectiveBooking.assignedEngineerId
                : (targetEng.toLowerCase() ==
                        widget.userName.trim().toLowerCase()
                    ? widget.userId
                    : '');
          } else {
            targetEngId = effectiveBooking.helperId;
          }

          await NotificationService.sendNotificationToFirestore(
            audience: 'engineer',
            engineerName: targetEng,
            bookingId: bookingId,
            customerId: effectiveBooking.customerId,
            customerName: custLabel,
            type: 'ticket_updated',
            title: 'Ticket #$bookingId Updated',
            body: engNotifBody,
            additionalData: {
              if (targetEngId.isNotEmpty) 'engineerId': targetEngId,
              'eventId': '${eventPrefix}_$engKey',
              'notificationType': 'ticket_updated',
              'screen': 'ticket_detail',
              'status': _currentStatus,
              'updatedBy': widget.userName,
              'processed': false,
            },
          );
        }

        // Completion feedback & status update notifications to the customer are
        // dispatched authoritatively by Cloud Functions (processTicketStatusUpdate)
        // with cross-collection deduplication across Admin_ticket_entry and Raised_tickets.

        setState(() {
          _imageFiles = [];
          widget.booking.imageUrls = allImageUrls;
          widget.booking.selectedStatus = _currentStatus;
          widget.booking.description = updateDesc;
          widget.booking.paymentType = paymentTypeToSave;
          widget.booking.amount =
              (double.tryParse(_amountController.text.trim()) ?? 0)
                  .toStringAsFixed(2);
          _amountController.text = widget.booking.amount;
          _paymentAmountController.clear();
          _isEditing = false;

          _isReadOnly =
              _currentStatus.toLowerCase() == 'completed' ||
              _currentStatus.toLowerCase() == 'delivered' ||
              widget.booking.isCanceled ||
              widget.isCompletedSection;
          _updateReadOnlyStatus();
        });
      } catch (e, stack) {
        String errorType = e.runtimeType.toString();
        String errorMsg = e.toString();
        String stackMsg = stack.toString().split('\n').first;
        _showSnackBar(
          'Failed to update job [$errorType]: $errorMsg\n$stackMsg',
          ProfessionalTheme.error,
        );
      } finally {
        if (mounted) {
          setState(() => _isUploading = false);
        }
      }
    }
  }

  void _showFullImage(String imageUrl) {
    showDialog(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: Colors.transparent,
        child: InteractiveViewer(
          child: Image.network(imageUrl, fit: BoxFit.contain),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).primaryColor;
    final mobileNumber = (widget.booking.mobileNumber).trim();

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0.5,
        leading: IconButton(
                icon: const Icon(
                  Icons.arrow_back_ios_new_rounded,
                  color: Color(0xFF0F172A),
                  size: 20,
                ),
                onPressed: () => Navigator.pop(context),
              ),
        title: Text(
          'Ticket #${widget.booking.bookingId}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Color(0xFF0F172A),
            fontWeight: FontWeight.w900,
            fontSize: 18,
          ),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Center(
              child: _buildStatusHeaderChip(
                (_isLiveCancelled || widget.booking.isCanceled)
                    ? 'Cancelled'
                    : _currentStatus,
              ),
            ),
          ),
        ],
      ),
      body: ResponsiveWrapper(
        maxWidth: 960,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          physics: const BouncingScrollPhysics(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_isLiveCancelled || widget.booking.isCanceled) ...[
                _buildCancellationBanner(),
              ],
              if (_isHelper) ...[
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 16),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFBEB),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFFFDE68A)),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: const BoxDecoration(
                          color: Color(0xFFF59E0B),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.handshake_rounded,
                          color: Colors.white,
                          size: 18,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                const Text(
                                  'Helper Assigned',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 14,
                                    color: Color(0xFF92400E),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFEF3C7),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: const Color(0xFFF59E0B),
                                    ),
                                  ),
                                  child: const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.lock_rounded,
                                        size: 10,
                                        color: Color(0xFFB45309),
                                      ),
                                      SizedBox(width: 3),
                                      Text(
                                        'READ-ONLY',
                                        style: TextStyle(
                                          fontSize: 9,
                                          fontWeight: FontWeight.w900,
                                          color: Color(0xFFB45309),
                                          letterSpacing: 0.5,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'You have read-only access to this ticket as a Helper. Ticket updates can only be made by Primary Engineer: ${widget.booking.assignedEmployee.isNotEmpty ? widget.booking.assignedEmployee : "Not Assigned"}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFFB45309),
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            if (widget.booking.helperReason.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                'Instructions: ${widget.booking.helperReason}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontStyle: FontStyle.italic,
                                  color: Color(0xFF92400E),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ] else if (widget.booking.isPrimaryAssignment(
                widget.userName,
                widget.userId,
              )) ...[
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 16),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFFBFDBFE)),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: const BoxDecoration(
                          color: Color(0xFF3B82F6),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.badge_rounded,
                          color: Colors.white,
                          size: 18,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Primary Engineer',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 14,
                                color: Color(0xFF1E40AF),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              widget.booking.helpers.isNotEmpty
                                  ? 'Assigned Helper: ${widget.booking.helpers.join(", ")}'
                                  : 'You are assigned as the main Engineer for this service ticket.',
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF1D4ED8),
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            if (widget.booking.helperReason.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                'Helper Instructions: ${widget.booking.helperReason}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontStyle: FontStyle.italic,
                                  color: Color(0xFF1E40AF),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      primary,
                      HSLColor.fromColor(primary).withLightness(0.30).toColor(),
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(22),
                  boxShadow: [
                    BoxShadow(
                      color: primary.withValues(alpha: 0.3),
                      blurRadius: 16,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: double.infinity,
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: Colors.white.withValues(alpha: 0.35),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  _isDeliveryTicket
                                      ? Icons.local_shipping_rounded
                                      : Icons.stars_rounded,
                                  size: 12,
                                  color: _isDeliveryTicket
                                      ? const Color(0xFF34D399)
                                      : Colors.amberAccent,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  _isDeliveryTicket
                                      ? 'DELIVERY TICKET DETAILS'
                                      : 'SERVICE TICKET DETAILS',
                                  style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w900,
                                    color: Colors.white,
                                    letterSpacing: 0.8,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            widget.booking.daysDisplayText,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Colors.white.withValues(alpha: 0.9),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      widget.booking.customerName,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                        color: Colors.white,
                        letterSpacing: -0.4,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      [
                        widget.booking.deviceBrand,
                        widget.booking.deviceType,
                      ].where((s) => s.isNotEmpty).join(' · '),
                      style: TextStyle(
                        fontSize: 14,
                        color: Colors.white.withValues(alpha: 0.9),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (widget.booking.address.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Icon(
                            Icons.location_on_rounded,
                            size: 14,
                            color: Colors.white.withValues(alpha: 0.85),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              widget.booking.address,
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.white.withValues(alpha: 0.9),
                                fontWeight: FontWeight.w500,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 18),
                    const Divider(color: Colors.white24, height: 1),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: () => _launchPhoneDialer(mobileNumber),
                            icon: const Icon(Icons.phone_rounded, size: 16),
                            label: const Text(
                              'Call Customer',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontWeight: FontWeight.w800),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.white,
                              foregroundColor: primary,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 12,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              elevation: 0,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: () {
                              Clipboard.setData(
                                ClipboardData(text: widget.booking.address),
                              );
                              _showSnackBar(
                                'Address copied to clipboard',
                                ProfessionalTheme.info(context),
                              );
                            },
                            icon: const Icon(Icons.copy_rounded, size: 16),
                            label: const Text(
                              'Copy Address',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontWeight: FontWeight.w800),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.white.withValues(
                                alpha: 0.2,
                              ),
                              foregroundColor: Colors.white,
                              side: const BorderSide(color: Colors.white38),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 12,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              elevation: 0,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (widget.booking.hasVisitSchedule) ...[
                const SizedBox(height: 16),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: const Color(0xFFBAE6FD)),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF0284C7).withValues(alpha: 0.06),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: const Color(
                                0xFF0284C7,
                              ).withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(
                              Icons.calendar_month_rounded,
                              size: 18,
                              color: Color(0xFF0284C7),
                            ),
                          ),
                          const SizedBox(width: 10),
                          const Text(
                            'ENGINEER VISIT SCHEDULE',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFF0F172A),
                              letterSpacing: 0.5,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF0F9FF),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFE0F2FE)),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.access_time_filled_rounded,
                              size: 20,
                              color: Color(0xFF0284C7),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Expected Customer Visit',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF0284C7),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    widget.booking.formattedVisitSchedule,
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF0C4A6E),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (widget.booking.visitNotes.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Row(
                                children: [
                                  Icon(
                                    Icons.notes_rounded,
                                    size: 14,
                                    color: Color(0xFF64748B),
                                  ),
                                  SizedBox(width: 6),
                                  Text(
                                    'VISIT NOTES',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF64748B),
                                      letterSpacing: 0.5,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                widget.booking.visitNotes,
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: Color(0xFF334155),
                                  fontWeight: FontWeight.w600,
                                  height: 1.4,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 20),
              _buildSectionHeader('Job Details', Icons.info_outline),
              const SizedBox(height: 10),
              _buildDetailsSection(),
              const SizedBox(height: 20),
              _buildSectionHeader(
                'Status Management',
                Icons.assignment_outlined,
              ),
              const SizedBox(height: 10),
              _buildStatusSection(),
              const SizedBox(height: 20),
              _buildSectionHeader(
                'Update Description',
                Icons.description_outlined,
              ),
              const SizedBox(height: 10),
              _buildDescriptionSection(),
              const SizedBox(height: 20),
              _buildSectionHeader(
                'Payments & Charges',
                Icons.payments_outlined,
              ),
              const SizedBox(height: 10),
              _buildPaymentSection(),
              const SizedBox(height: 20),
              _buildSectionHeader(
                'Completion Photos',
                Icons.photo_library_outlined,
              ),
              const SizedBox(height: 10),
              _buildImageSection(),
              const SizedBox(height: 30),
            ],
          ),
        ),
      ),
      bottomNavigationBar: _isHelper
          ? Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: const BoxDecoration(
                color: Color(0xFFFFFBEB),
                border: Border(top: BorderSide(color: Color(0xFFFDE68A))),
              ),
              child: SafeArea(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(
                      Icons.lock_rounded,
                      size: 18,
                      color: Color(0xFFB45309),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'Helper Assignment – Read-Only (Updates Restricted)',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF92400E),
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            )
          : Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.06),
                    blurRadius: 10,
                    offset: const Offset(0, -4),
                  ),
                ],
              ),
              child: SafeArea(
                child: (_isReadOnly ||
                        _isLiveCancelled ||
                        widget.booking.isCanceled)
                    ? SizedBox(
                        width: double.infinity,
                        height: 50,
                        child: ElevatedButton.icon(
                          onPressed: null,
                          icon: const Icon(Icons.lock_outline_rounded, size: 20),
                          label: const Text(
                            'Ticket Read Only',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 15,
                            ),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: primary,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                            elevation: 0,
                          ),
                        ),
                      )
                    : !_isEditing
                    ? SizedBox(
                        width: double.infinity,
                        height: 50,
                        child: ElevatedButton.icon(
                          onPressed: _enterEditMode,
                          icon: const Icon(Icons.edit_rounded, size: 20),
                          label: const Text(
                            'Edit',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 15,
                            ),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: primary,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                            elevation: 0,
                          ),
                        ),
                      )
                    : Row(
                        children: [
                          Expanded(
                            child: SizedBox(
                              height: 50,
                              child: OutlinedButton(
                                onPressed: _isUploading ? null : _cancelEditMode,
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: const Color(0xFF475569),
                                  side: const BorderSide(
                                    color: Color(0xFFCBD5E1),
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                                child: const Text(
                                  'Cancel',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    fontSize: 15,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            flex: 2,
                            child: SizedBox(
                              height: 50,
                              child: ElevatedButton.icon(
                                onPressed: _isUploading ? null : _performUpdate,
                                icon: _isUploading
                                    ? const SizedBox(
                                        width: 20,
                                        height: 20,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Colors.white,
                                        ),
                                      )
                                    : const Icon(
                                        Icons.check_circle_rounded,
                                        size: 20,
                                      ),
                                label: Text(
                                  _isUploading
                                      ? 'Saving Changes...'
                                      : 'Save Changes',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w900,
                                    fontSize: 15,
                                  ),
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: primary,
                                  foregroundColor: Colors.white,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  elevation: 0,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
              ),
            ),
    );
  }

  Widget _buildStatusHeaderChip(String status) {
    final isCancelled = status.toLowerCase().contains('cancel') ||
        _isLiveCancelled ||
        widget.booking.isCanceled;

    final config = EngineerStatusConfig.badgeStyle(
      status,
      forceCancelled: isCancelled,
    );
    final color = config['color'] as Color;
    final text = config['text'] as String;
    final bgColor =
        (config['bgColor'] as Color?) ?? color.withValues(alpha: 0.12);
    final borderColor =
        (config['borderColor'] as Color?) ?? color.withValues(alpha: 0.3);
    final icon = config['icon'] as IconData?;

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 128),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: borderColor),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 13, color: color),
              const SizedBox(width: 4),
            ],
            Flexible(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  color: color,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCancellationBanner() {
    final reason = _liveCancellationReason.isNotEmpty
        ? _liveCancellationReason
        : (widget.booking.cancellationReason.isNotEmpty
              ? widget.booking.cancellationReason
              : 'No reason specified');
    final cancelledBy = _liveCancelledByRole.isNotEmpty
        ? _liveCancelledByRole
        : (widget.booking.cancelledByRole.isNotEmpty
              ? widget.booking.cancelledByRole
              : 'Admin');
    final timestamp = _liveCancelledAt ?? widget.booking.cancelledAt;
    final dateStr = timestamp != null
        ? DateFormat('dd MMM yyyy, hh:mm a').format(timestamp.toDate())
        : 'N/A';

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF2F2),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFFCA5A5), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: Colors.red.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: const BoxDecoration(
                  color: Color(0xFFEF4444),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.cancel_rounded,
                  color: Colors.white,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'THIS TICKET HAS BEEN CANCELLED',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w900,
                        color: Color(0xFF991B1B),
                        letterSpacing: 0.3,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'All actions and edits are locked. This ticket is strictly read-only.',
                      style: TextStyle(
                        fontSize: 11,
                        color: Color(0xFFB91C1C),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFFECACA)),
            ),
            child: Column(
              children: [
                _buildCancellationInfoRow('Cancellation Reason', reason),
                const Divider(color: Color(0xFFFEE2E2), height: 14),
                _buildCancellationInfoRow(
                  'Cancelled By',
                  cancelledBy.toUpperCase(),
                ),
                const Divider(color: Color(0xFFFEE2E2), height: 14),
                _buildCancellationInfoRow('Cancelled Date & Time', dateStr),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCancellationInfoRow(String label, String value) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: Color(0xFF64748B),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Color(0xFF1E293B),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSectionHeader(String title, IconData icon) {
    return Row(
      children: [
        Icon(icon, size: 18, color: Theme.of(context).primaryColor),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            title.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w900,
              color: Color(0xFF0F172A),
              letterSpacing: 1.0,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDetailsSection() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        children: [
          _buildEnhancedDetailRow(
            label: 'Address',
            value: widget.booking.address,
            icon: Icons.location_on_outlined,
            onCopy: () {
              Clipboard.setData(ClipboardData(text: widget.booking.address));
              _showSnackBar(
                'Address copied to clipboard',
                ProfessionalTheme.info(context),
              );
            },
          ),
          const Divider(height: 1, color: Color(0xFFE2E8F0)),
          _buildEnhancedDetailRow(
            label: 'Mobile',
            value: widget.booking.mobileNumber,
            icon: Icons.phone_android_outlined,
            onCopy: () {
              Clipboard.setData(
                ClipboardData(text: widget.booking.mobileNumber),
              );
              _showSnackBar(
                'Phone number copied',
                ProfessionalTheme.info(context),
              );
            },
          ),
          const Divider(height: 1, color: Color(0xFFE2E8F0)),
          _buildEnhancedDetailRow(
            label: 'Condition',
            value: widget.booking.deviceCondition,
            icon: Icons.build_circle_outlined,
          ),
          const Divider(height: 1, color: Color(0xFFE2E8F0)),
          _buildEnhancedDetailRow(
            label: 'Assigned',
            value: widget.booking.assignedDateTimeFormatted,
            icon: Icons.event_available_outlined,
          ),
          if (widget.booking.selectedStatus.toLowerCase() == 'completed' &&
              widget.booking.completionMessage.isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.all(12),
              margin: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFECFDF5),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.verified,
                    size: 16,
                    color: Color(0xFF10B981),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      widget.booking.completionMessage,
                      style: const TextStyle(
                        color: Color(0xFF059669),
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (widget.booking.customerRating != null ||
              widget.booking.customerFeedback.isNotEmpty ||
              widget.booking.feedbackStatus.toLowerCase() == 'submitted') ...[
            Container(
              padding: const EdgeInsets.all(14),
              margin: const EdgeInsets.fromLTRB(12, 4, 12, 12),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(4),
                        decoration: const BoxDecoration(
                          color: Color(0xFFF59E0B),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.star_rounded,
                          size: 14,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Customer Rating & Feedback',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF78350F),
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFECFDF5),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: const Color(0xFFA7F3D0)),
                        ),
                        child: const Text(
                          'Read-Only',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF047857),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: List.generate(5, (index) {
                          final ratingVal =
                              widget.booking.customerRating ?? 5.0;
                          return Icon(
                            index < ratingVal.round()
                                ? Icons.star_rounded
                                : Icons.star_outline_rounded,
                            color: const Color(0xFFF59E0B),
                            size: 18,
                          );
                        }),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${(widget.booking.customerRating ?? 5.0).toStringAsFixed(1)} ★',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFFB45309),
                        ),
                      ),
                    ],
                  ),
                  if (widget.booking.customerFeedback.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFFDE68A)),
                      ),
                      child: Text(
                        '"${widget.booking.customerFeedback}"',
                        style: const TextStyle(
                          fontSize: 12,
                          fontStyle: FontStyle.italic,
                          color: Color(0xFF451A03),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ] else if (widget.booking.isCompleted) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              margin: const EdgeInsets.fromLTRB(12, 4, 12, 12),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: const Row(
                children: [
                  Icon(
                    Icons.rate_review_outlined,
                    size: 14,
                    color: Color(0xFF64748B),
                  ),
                  SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Awaiting customer rating & feedback',
                      style: TextStyle(
                        fontSize: 11,
                        color: Color(0xFF64748B),
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildEnhancedDetailRow({
    required String label,
    required String value,
    required IconData icon,
    VoidCallback? onCopy,
  }) {
    final primary = Theme.of(context).primaryColor;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: primary.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 16, color: primary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label.toUpperCase(),
                  style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF64748B),
                    letterSpacing: 1.0,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF0F172A),
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
          if (onCopy != null)
            IconButton(
              onPressed: onCopy,
              icon: const Icon(
                Icons.copy_rounded,
                size: 16,
                color: Color(0xFF94A3B8),
              ),
              tooltip: 'Copy',
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(),
            ),
        ],
      ),
    );
  }

  Widget _buildStatusSection() {
    if (_isHelper) {
      // Helper has read-only access: Display current status cleanly without editing controls
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF3C7),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    Icons.lock_rounded,
                    size: 16,
                    color: Color(0xFFB45309),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'CURRENT STATUS',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF64748B),
                          letterSpacing: 1.0,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _currentStatus.isNotEmpty ? _currentStatus : 'Assigned',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                    ],
                  ),
                ),
                _buildStatusHeaderChip(_currentStatus),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.info_outline_rounded,
                    size: 14,
                    color: Color(0xFF64748B),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Status updates are restricted to Primary Engineer: ${widget.booking.assignedEmployee.isNotEmpty ? widget.booking.assignedEmployee : "Assigned Engineer"}.',
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFF64748B),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }

    final List<String> allowedStatuses = List<String>.from(
      _isDeliveryTicket
          ? EngineerStatusConfig.deliveryEditableStatuses
          : EngineerStatusConfig.serviceEditableStatuses,
    );
    if (!allowedStatuses.contains(_currentStatus) &&
        _currentStatus.isNotEmpty) {
      allowedStatuses.add(_currentStatus);
    }
    String? dropdownValue = allowedStatuses.contains(_currentStatus)
        ? _currentStatus
        : (_currentStatus.isNotEmpty ? _currentStatus : null);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          decoration: BoxDecoration(
            color: _canEditControls ? Colors.white : const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: DropdownButtonFormField<String>(
            key: ValueKey('status_dd_${_currentStatus}_$_canEditControls'),
            initialValue: dropdownValue,
            isExpanded: true,
            decoration: InputDecoration(
              prefixIcon: Icon(
                Icons.swap_horiz_rounded,
                color: Theme.of(context).primaryColor,
                size: 20,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 12,
              ),
              filled: true,
              fillColor: Colors.transparent,
            ),
            dropdownColor: Colors.white,
            style: const TextStyle(
              fontSize: 14,
              color: Color(0xFF0F172A),
              fontWeight: FontWeight.w700,
            ),
            items: allowedStatuses.map((String value) {
              return DropdownMenuItem<String>(value: value, child: Text(value));
            }).toList(),
            onChanged: !_canEditControls
                ? null
                : (String? newValue) {
                    if (newValue != null) {
                      setState(() {
                        _currentStatus = newValue;
                      });
                    }
                  },
          ),
        ),
        const SizedBox(height: 12),
        // Quick Selection Status Chips
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: allowedStatuses.map((status) {
            final isSelected =
                _currentStatus.toLowerCase() == status.toLowerCase();
            Color chipColor = const Color(0xFF0284C7);
            if (status == 'Completed' || status == 'Delivered')
              chipColor = const Color(0xFF10B981);
            if (status == 'Not Delivered' ||
                status.toLowerCase().contains('cancel')) {
              chipColor = const Color(0xFFDC2626);
            }
            if (status.contains('Pending')) chipColor = const Color(0xFFD97706);
            if (status.contains('Observation'))
              chipColor = const Color(0xFF0D9488);

            return InkWell(
              onTap: !_canEditControls
                  ? null
                  : () {
                      setState(() {
                        _currentStatus = status;
                      });
                    },
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: isSelected ? chipColor : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: isSelected ? chipColor : const Color(0xFFE2E8F0),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (isSelected) ...[
                      const Icon(
                        Icons.check_rounded,
                        size: 14,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 4),
                    ],
                    Text(
                      status,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: isSelected
                            ? FontWeight.w800
                            : FontWeight.w600,
                        color: isSelected
                            ? Colors.white
                            : const Color(0xFF475569),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }).toList(),
        ),
        if (widget.booking.isCanceled) ...[
          const SizedBox(height: 8),
          Text(
            widget.booking.cancellationMessage,
            style: const TextStyle(
              fontSize: 12,
              color: Colors.redAccent,
              fontStyle: FontStyle.italic,
            ),
          ),
        ],
        if (_currentStatus == 'Order Taken' ||
            _currentStatus == 'Order Received') ...[
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: (!_canEditControls || _isLoadingLocation)
                  ? null
                  : _logManualLocation,
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 12),
                side: BorderSide(color: Theme.of(context).primaryColor),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              icon: _isLoadingLocation
                  ? SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Theme.of(context).primaryColor,
                      ),
                    )
                  : Icon(
                      Icons.my_location,
                      color: Theme.of(context).primaryColor,
                    ),
              label: Text(
                _isLoadingLocation ? 'Logging...' : 'Log Current Location',
                style: TextStyle(
                  color: Theme.of(context).primaryColor,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildDescriptionSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _effectiveDescriptionController,
          maxLines: 4,
          minLines: 3,
          enabled: _canEditControls,
          decoration: InputDecoration(
            hintText: _isHelper
                ? 'Ticket update description (Read-only for Helper)'
                : 'Describe the current status, issues found, or work completed...',
            hintStyle: const TextStyle(color: Color(0xFF94A3B8)),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
            ),
            contentPadding: const EdgeInsets.all(16),
            filled: true,
            fillColor: !_canEditControls
                ? const Color(0xFFF8FAFC)
                : Colors.white,
          ),
          style: const TextStyle(fontSize: 14, color: Color(0xFF0F172A)),
          onChanged: (value) {
            if (_canEditControls) {
              widget.booking.description = value;
            }
          },
        ),
      ],
    );
  }

  Widget _buildPaymentSection() {
    if (_isHelper) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF3C7),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    Icons.lock_rounded,
                    size: 16,
                    color: Color(0xFFB45309),
                  ),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'PAYMENTS & CHARGES',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF64748B),
                          letterSpacing: 1.0,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Read-Only Access',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (_payments.isNotEmpty) ...[
              _buildPaymentsTable(),
              const SizedBox(height: 12),
            ],
            _buildAmountField(),
            const SizedBox(height: 8),
            const Text(
              'Payment entries can only be added or modified by the Primary Engineer.',
              style: TextStyle(
                fontSize: 11,
                fontStyle: FontStyle.italic,
                color: Color(0xFF64748B),
              ),
            ),
          ],
        ),
      );
    }

    final paymentTypes = [
      'Cash',
      'UPI Transaction',
      'Cheque',
      'Others',
      'No Payment',
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          decoration: BoxDecoration(
            color: _canEditControls ? Colors.white : const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: DropdownButtonFormField<String>(
            key: ValueKey(
              'payment_dd_${_selectedPaymentType}_$_canEditControls',
            ),
            initialValue: _selectedPaymentType,
            isExpanded: true,
            decoration: InputDecoration(
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 12,
              ),
              filled: true,
              fillColor: Colors.transparent,
            ),
            dropdownColor: Colors.white,
            style: const TextStyle(fontSize: 14, color: Color(0xFF0F172A)),
            items: paymentTypes.map((String type) {
              return DropdownMenuItem<String>(value: type, child: Text(type));
            }).toList(),
            onChanged: !_canEditControls
                ? null
                : (String? newValue) {
                    if (newValue != null) {
                      setState(() {
                        _selectedPaymentType = newValue;
                        if (_selectedPaymentType != 'Others') {
                          _otherPaymentController.clear();
                        }
                      });
                    }
                  },
          ),
        ),
        if (_selectedPaymentType == 'Others') ...[
          const SizedBox(height: 12),
          TextField(
            controller: _otherPaymentController,
            enabled: _canEditControls,
            decoration: InputDecoration(
              labelText: 'Specify Payment Type',
              filled: true,
              fillColor:
                  !_canEditControls ? const Color(0xFFF8FAFC) : Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 12,
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        _buildPaymentMethodSection(),
        const SizedBox(height: 16),
        _buildAmountField(),
      ],
    );
  }

  Widget _buildPaymentMethodSection() {
    final List<String> methods;
    if (_isDeliveryTicket) {
      methods = [
        'Delivery Charge',
        'Visiting Charge',
        'Spare Charge',
        'Service Charge',
      ];
    } else {
      methods = [
        'Visiting Charge',
        'Spare Charge',
        'Service Charge',
        'Delivery Charge',
      ];
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Add Payment Item',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 12),
          Column(
            children: methods.map((m) {
              return Row(
                children: [
                  Radio<String>(
                    value: m,
                    groupValue: _selectedPaymentMethod,
                    onChanged: !_canEditControls
                        ? null
                        : (v) {
                            if (v != null) {
                              setState(() {
                                _selectedPaymentMethod = v;
                              });
                            }
                          },
                  ),
                  Flexible(
                    child: Text(
                      m,
                      style: const TextStyle(
                        fontSize: 15,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                  ),
                ],
              );
            }).toList(),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _paymentAmountController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                  ],
                  enabled:
                      _canEditControls && _selectedPaymentType != 'No Payment',
                  decoration: InputDecoration(
                    prefixText: '₹ ',
                    hintText: 'Amount',
                    filled: true,
                    fillColor: !_canEditControls
                        ? const Color(0xFFF8FAFC)
                        : Colors.white,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              ElevatedButton(
                onPressed:
                    !_canEditControls || _selectedPaymentType == 'No Payment'
                        ? null
                        : _addPayment,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Theme.of(context).primaryColor,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                ),
                child: const Text(
                  'Add',
                  style: TextStyle(color: Colors.white, fontSize: 14),
                ),
              ),
            ],
          ),
          if (_payments.isNotEmpty) ...[
            const SizedBox(height: 12),
            _buildPaymentsTable(),
          ],
        ],
      ),
    );
  }

  DateTime _resolvePaymentDate(Map<String, dynamic> payment) {
    final raw = payment['addedAt'] ?? payment['visitDate'] ?? payment['date'];
    if (raw is Timestamp) return raw.toDate().toLocal();
    if (raw is DateTime) return raw.toLocal();
    if (raw is int) {
      return DateTime.fromMillisecondsSinceEpoch(raw).toLocal();
    }
    if (raw is String && raw.trim().isNotEmpty) {
      final parsed = DateTime.tryParse(raw.trim());
      if (parsed != null) return parsed.toLocal();
    }
    return DateTime.now();
  }

  bool _isCurrentDatePayment(Map<String, dynamic> payment) {
    final dt = _resolvePaymentDate(payment);
    final now = DateTime.now();
    return dt.year == now.year && dt.month == now.month && dt.day == now.day;
  }

  String _formatPaymentAmount(dynamic rawAmount) {
    final numVal = rawAmount is num
        ? rawAmount.toDouble()
        : double.tryParse(rawAmount?.toString() ?? '') ?? 0.0;
    if (numVal == numVal.truncateToDouble()) {
      return numVal.toInt().toString();
    }
    return numVal.toStringAsFixed(2);
  }

  Future<void> _editCurrentDatePayment(int index) async {
    if (!_canEditControls || index < 0 || index >= _payments.length) return;
    final payment = _payments[index];
    if (!_isCurrentDatePayment(payment)) return;

    final amountCtrl = TextEditingController(
      text: _formatPaymentAmount(payment['amount']),
    );
    String selectedType =
        (payment['paymentType'] ?? _selectedPaymentType).toString();
    String selectedMethod =
        (payment['paymentMethod'] ?? _selectedPaymentMethod).toString();

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          title: const Text(
            'Edit Payment',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: const [
                  'Cash',
                  'UPI Transaction',
                  'Bank Transfer',
                  'Card',
                ].contains(selectedType)
                    ? selectedType
                    : null,
                decoration: const InputDecoration(
                  labelText: 'Payment Method',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: const [
                  'Cash',
                  'UPI Transaction',
                  'Bank Transfer',
                  'Card',
                ]
                    .map((e) => DropdownMenuItem(value: e, child: Text(e)))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setDialogState(() => selectedType = v);
                },
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: const [
                  'Visiting Charge',
                  'Spare Charge',
                  'Service Charge',
                  'Delivery Charge',
                ].contains(selectedMethod)
                    ? selectedMethod
                    : null,
                decoration: const InputDecoration(
                  labelText: 'Charge Type',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: const [
                  'Visiting Charge',
                  'Spare Charge',
                  'Service Charge',
                  'Delivery Charge',
                ]
                    .map((e) => DropdownMenuItem(value: e, child: Text(e)))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setDialogState(() => selectedMethod = v);
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: amountCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Amount',
                  prefixText: '₹ ',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
          ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () {
                final parsed = double.tryParse(amountCtrl.text.trim());
                if (parsed == null || parsed < 0) return;
                Navigator.pop(ctx, true);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );

    if (saved == true && mounted) {
      final parsed = double.tryParse(amountCtrl.text.trim());
      if (parsed != null) {
        setState(() {
          _payments[index] = {
            ..._payments[index],
            'paymentType': selectedType,
            'paymentMethod': selectedMethod,
            'amount': parsed,
          };
          _recomputeTotalAmountFromPayments();
        });
      }
    }
  }

  Widget _buildPaymentsTable() {
    // Group payments by calendar date (yyyy-MM-dd) while preserving original indices
    final Map<String, List<MapEntry<int, Map<String, dynamic>>>> grouped = {};
    final Map<String, DateTime> groupDates = {};

    for (final entry in _payments.asMap().entries) {
      final dt = _resolvePaymentDate(entry.value);
      final dateKey = DateFormat('yyyy-MM-dd').format(dt);
      grouped.putIfAbsent(dateKey, () => []).add(entry);
      groupDates.putIfAbsent(
        dateKey,
        () => DateTime(dt.year, dt.month, dt.day),
      );
    }

    final sortedKeys = grouped.keys.toList()
      ..sort((a, b) => groupDates[b]!.compareTo(groupDates[a]!));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Added Payments',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: Color(0xFF0F172A),
          ),
        ),
        const SizedBox(height: 8),
        ...sortedKeys.map((dateKey) {
          final groupDate = groupDates[dateKey]!;
          final entries = grouped[dateKey]!;
          final now = DateTime.now();
          final isTodayGroup =
              groupDate.year == now.year &&
              groupDate.month == now.month &&
              groupDate.day == now.day;
          final formattedVisitDate = DateFormat('MMM d, yyyy').format(groupDate);
          final groupTicketStatus =
              (entries.first.value['ticketStatus'] ??
                      (isTodayGroup
                          ? _currentStatus
                          : widget.booking.selectedStatus))
                  .toString()
                  .trim();

          return Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Visit Date',
                      style: TextStyle(
                        fontSize: 13,
                        color: Color(0xFF64748B),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (!isTodayGroup) ...[
                          Container(
                            margin: const EdgeInsets.only(right: 6),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF1F5F9),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Text(
                              'Read-only',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF64748B),
                              ),
                            ),
                          ),
                        ],
                        Text(
                          formattedVisitDate,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Ticket Status',
                      style: TextStyle(
                        fontSize: 13,
                        color: Color(0xFF64748B),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    Text(
                      groupTicketStatus.isNotEmpty
                          ? groupTicketStatus
                          : _currentStatus,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                  ],
                ),
                const Divider(height: 18, color: Color(0xFFE2E8F0)),
                ...entries.map((entry) {
                  final index = entry.key;
                  final payment = entry.value;
                  final payType = (payment['paymentType'] ?? '').toString().trim();
                  final payMethod =
                      (payment['paymentMethod'] ?? '').toString().trim();
                  final labelParts = <String>[
                    if (payType.isNotEmpty) payType,
                    if (payMethod.isNotEmpty) payMethod,
                  ];
                  final lineLabel = labelParts.join(' · ');
                  final formattedAmt = _formatPaymentAmount(payment['amount']);
                  final canModifyEntry = _canEditControls && isTodayGroup;

                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            lineLabel,
                            style: const TextStyle(
                              fontSize: 13.5,
                              color: Color(0xFF334155),
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        Text(
                          '₹$formattedAmt',
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        if (canModifyEntry) ...[
                          const SizedBox(width: 8),
                          GestureDetector(
                            onTap: () => _editCurrentDatePayment(index),
                            child: const Icon(
                              Icons.edit_outlined,
                              size: 17,
                              color: Color(0xFF475569),
                            ),
                          ),
                          const SizedBox(width: 8),
                          GestureDetector(
                            onTap: () {
                              setState(() {
                                _payments.removeAt(index);
                                _recomputeTotalAmountFromPayments();
                              });
                            },
                            child: const Icon(
                              Icons.delete_outline_rounded,
                              size: 18,
                              color: Colors.redAccent,
                            ),
                          ),
                        ],
                      ],
                    ),
                  );
                }),
              ],
            ),
          );
        }),
      ],
    );
  }

  Widget _buildAmountField() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Total Amount',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: Color(0xFF0F172A),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _amountController,
          readOnly: true,
          enabled: _selectedPaymentType != 'No Payment',
          decoration: InputDecoration(
            prefixText: '₹ ',
            hintText: '0.00',
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 12,
            ),
            helperText: 'Auto-calculated from added payments',
          ),
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: Color(0xFF0F172A),
          ),
        ),
      ],
    );
  }

  Widget _buildImageSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'PHOTOS',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF64748B),
                      letterSpacing: 1.5,
                    ),
                  ),
                  SizedBox(height: 2),
                  Text(
                    'Max 3 images required',
                    style: TextStyle(
                      fontSize: 11,
                      color: Color(0xFF94A3B8),
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ],
              ),
            ),
            if (_canEditControls && (_imageFiles?.length ?? 0) < 3)
              TextButton.icon(
                onPressed: _isPickingImages ? null : _pickImages,
                icon: const Icon(Icons.add_a_photo_outlined, size: 18),
                label: const Text('Add Photo'),
                style: TextButton.styleFrom(
                  foregroundColor: Theme.of(context).primaryColor,
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (_imageFiles != null && _imageFiles!.isNotEmpty)
          SizedBox(
            height: 100,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _imageFiles!.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (context, index) {
                final image = _imageFiles![index];
                return Stack(
                  children: [
                    Container(
                      width: 100,
                      height: 100,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        image: DecorationImage(
                          image: FileImage(File(image.path)),
                          fit: BoxFit.cover,
                        ),
                      ),
                    ),
                    if (_canEditControls)
                      Positioned(
                        top: 4,
                        right: 4,
                        child: GestureDetector(
                          onTap: () =>
                              setState(() => _imageFiles!.removeAt(index)),
                          child: Container(
                            padding: const EdgeInsets.all(4),
                            decoration: const BoxDecoration(
                              color: Colors.white,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.close,
                              size: 14,
                              color: Colors.redAccent,
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          )
        else if (!_canEditControls && widget.booking.imageUrls.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: const Column(
              children: [
                Icon(
                  Icons.no_photography_outlined,
                  color: Color(0xFF94A3B8),
                  size: 32,
                ),
                SizedBox(height: 8),
                Text(
                  'No photos uploaded',
                  style: TextStyle(
                    color: Color(0xFF94A3B8),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          )
        else if (_canEditControls)
          GestureDetector(
            onTap: _isPickingImages ? null : _pickImages,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(32),
              decoration: BoxDecoration(
                color: Theme.of(context).primaryColor.withValues(alpha: 0.04),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: Theme.of(context).primaryColor.withValues(alpha: 0.2),
                ),
              ),
              child: Column(
                children: [
                  Icon(
                    Icons.add_a_photo_rounded,
                    color: Theme.of(context).primaryColor,
                    size: 40,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Tap to capture or upload photos',
                    style: TextStyle(
                      color: Theme.of(context).primaryColor,
                      fontWeight: FontWeight.w700,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Upload up to 3 high-quality job photos',
                    style: TextStyle(color: Color(0xFF64748B), fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
        if (widget.booking.imageUrls.isNotEmpty) ...[
          const SizedBox(height: 20),
          const Text(
            'UPLOADED JOB PHOTOS',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 11,
              color: Color(0xFF64748B),
              letterSpacing: 1.2,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: widget.booking.imageUrls.map((imageUrl) {
              return GestureDetector(
                onTap: () => _showFullImage(imageUrl),
                child: Container(
                  width: 80,
                  height: 80,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.network(
                      imageUrl,
                      width: 80,
                      height: 80,
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ],
    );
  }
}

class _EngineerQuickAction {
  final IconData icon;
  final String label;
  final String subtitle;
  final Color color;
  final VoidCallback onTap;

  const _EngineerQuickAction({
    required this.icon,
    required this.label,
    required this.subtitle,
    required this.color,
    required this.onTap,
  });
}
