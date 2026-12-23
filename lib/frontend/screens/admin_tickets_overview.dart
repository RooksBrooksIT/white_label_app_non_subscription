import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import 'package:open_file/open_file.dart';
import 'package:path_provider/path_provider.dart';
import 'package:subscription_rooks_app/services/firestore_service.dart';
import 'package:subscription_rooks_app/widgets/compact_pagination_bar.dart';
import 'package:intl/intl.dart';
import 'dart:math';
import 'package:subscription_rooks_app/frontend/screens/admin_assign_engineer_page.dart';
import 'package:subscription_rooks_app/frontend/screens/admin_assigndelivery_page.dart';
import 'package:subscription_rooks_app/frontend/screens/admin_assign_tickets.dart';
import 'package:subscription_rooks_app/frontend/screens/admin_geo_location_screen.dart';
import 'package:subscription_rooks_app/services/notification_service.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:subscription_rooks_app/frontend/screens/customer_var_data_screen.dart'
    as customer_var;
import 'package:subscription_rooks_app/frontend/screens/reminders/ticket_reminders_section.dart';

class TicketPaginationSlice {
  final int currentPage;
  final int totalPages;
  final int startIndex;
  final int endIndex;

  const TicketPaginationSlice({
    required this.currentPage,
    required this.totalPages,
    required this.startIndex,
    required this.endIndex,
  });
}

TicketPaginationSlice computeTicketPagination({
  required int totalCount,
  required int requestedPage,
  int pageSize = 10,
}) {
  final safePageSize = pageSize < 1 ? 10 : pageSize;
  if (totalCount <= 0) {
    return const TicketPaginationSlice(
      currentPage: 1,
      totalPages: 1,
      startIndex: 0,
      endIndex: 0,
    );
  }
  final totalPages = (totalCount / safePageSize).ceil();
  final safePage = requestedPage.clamp(1, totalPages);
  final startIndex = (safePage - 1) * safePageSize;
  final rawEnd = startIndex + safePageSize;
  final endIndex = rawEnd > totalCount ? totalCount : rawEnd;
  return TicketPaginationSlice(
    currentPage: safePage,
    totalPages: totalPages,
    startIndex: startIndex,
    endIndex: endIndex,
  );
}

/// Checks whether a ticket document matches a target ticket/booking ID across
/// standard identifier fields (`bookingId`, `ticketId`, `ticketNumber`, etc.,
/// or `docId`).
bool ticketMatchesIdentifier(
  Map<String, dynamic> data,
  String docId,
  String targetId,
) {
  final needle = targetId.trim().toLowerCase();
  if (needle.isEmpty) return false;
  final candidates = [
    data['bookingId'],
    data['ticketId'],
    data['ticketNumber'],
    data['ticket_id'],
    data['ticketNo'],
    docId,
  ];
  for (final c in candidates) {
    final s = (c ?? '').toString().trim().toLowerCase();
    if (s.isNotEmpty && s != 'n/a' && s != 'null' && s == needle) {
      return true;
    }
  }
  return false;
}

/// Evaluates whether a ticket belongs to the selected category filter
/// (`'All'`, `'Service'`, or `'Product'`).
bool matchesTicketCategoryFilter(
  Map<String, dynamic> data,
  String docId,
  String categoryFilter,
) {
  if (categoryFilter == 'All' || categoryFilter.trim().isEmpty) {
    return true;
  }
  final bookingIdRaw =
      (data['bookingId'] ?? data['ticketId'] ?? docId).toString().trim();
  final jobTypeRaw =
      (data['jobType'] ?? data['JobType'] ?? '').toString().toLowerCase().trim();

  final bool isProductTicket =
      jobTypeRaw == 'product' ||
      jobTypeRaw == 'delivery' ||
      bookingIdRaw.toUpperCase().startsWith('P') ||
      bookingIdRaw.toUpperCase().startsWith('D');
  final bool isServiceTicket =
      jobTypeRaw == 'service' ||
      bookingIdRaw.toUpperCase().startsWith('S') ||
      (!isProductTicket && jobTypeRaw != 'product' && jobTypeRaw != 'delivery');

  if (categoryFilter == 'Service') return isServiceTicket;
  if (categoryFilter == 'Product') return isProductTicket;
  return true;
}

class _TicketStatusFlags {
  final String engineerStatusRaw;
  final String adminStatusRaw;
  final String statusRaw;
  final bool isCanceled;
  final bool isAppointment;
  final bool isCompleted;
  final bool isNotAssigned;
  final bool isAssigned;
  final bool isInProgress;
  final bool isOthers;

  const _TicketStatusFlags({
    required this.engineerStatusRaw,
    required this.adminStatusRaw,
    required this.statusRaw,
    required this.isCanceled,
    required this.isAppointment,
    required this.isCompleted,
    required this.isNotAssigned,
    required this.isAssigned,
    required this.isInProgress,
    required this.isOthers,
  });

  bool get isCurrentActive => !isCanceled && !isCompleted;

  factory _TicketStatusFlags.fromData(Map<String, dynamic> data) {
    String readStr(List<String> keys) {
      for (final k in keys) {
        final v = (data[k] ?? '').toString().trim();
        if (v.isNotEmpty && v.toLowerCase() != 'n/a') {
          return v.toLowerCase();
        }
      }
      return '';
    }

    final engineerStatusRaw = readStr(['engineerStatus', 'statusDescription']);
    final adminStatusRaw = readStr(['adminStatus']);
    final statusRaw = readStr(['status']);
    final customerStatusRaw = (data['customerStatus'] ?? '')
        .toString()
        .toLowerCase()
        .trim();
    final customerDecisionRaw = (data['Customer_decision'] ?? '')
        .toString()
        .toLowerCase()
        .trim();
    final reasonCancelRaw = (data['Reason_cancel'] ?? '')
        .toString()
        .toLowerCase()
        .trim();
    final cancellationReasonRaw = (data['cancellationReason'] ?? '')
        .toString()
        .toLowerCase()
        .trim();

    final isCanceled =
        adminStatusRaw == 'canceled' ||
        adminStatusRaw == 'cancelled' ||
        adminStatusRaw.contains('cancel') ||
        statusRaw == 'canceled' ||
        statusRaw == 'cancelled' ||
        statusRaw.contains('cancel') ||
        engineerStatusRaw == 'canceled' ||
        engineerStatusRaw == 'cancelled' ||
        engineerStatusRaw.contains('cancel') ||
        customerStatusRaw == 'canceled' ||
        customerStatusRaw == 'cancelled' ||
        customerStatusRaw.contains('cancel') ||
        customerDecisionRaw.contains('cancel') ||
        reasonCancelRaw.isNotEmpty ||
        cancellationReasonRaw.isNotEmpty ||
        data['cancelledAt'] != null ||
        data['isCancelled'] == true ||
        data['isCanceled'] == true;

    final isAppointment = adminStatusRaw == 'appointment' && !isCanceled;
    final isCompleted =
        (engineerStatusRaw.contains('complete') ||
            adminStatusRaw.contains('complete') ||
            statusRaw.contains('complete') ||
            data['completedAt'] != null ||
            data['orderDelivered'] == true ||
            adminStatusRaw == 'delivered' ||
            engineerStatusRaw == 'delivered') &&
        !isCanceled;
    final isNotAssigned =
        (adminStatusRaw == 'not assigned' ||
            adminStatusRaw == 'unassigned' ||
            engineerStatusRaw == 'not assigned' ||
            engineerStatusRaw == 'unassigned' ||
            (adminStatusRaw.isEmpty && engineerStatusRaw.isEmpty)) &&
        !isCanceled &&
        !isCompleted;
    final isAssigned =
        (engineerStatusRaw == 'assigned' ||
            (adminStatusRaw == 'assigned' && engineerStatusRaw.isEmpty)) &&
        !isCanceled &&
        !isCompleted;
    final isInProgress =
        (engineerStatusRaw == 'in progress' ||
            engineerStatusRaw == 'inprogress' ||
            engineerStatusRaw == 'in_progress' ||
            engineerStatusRaw == 'in-progress' ||
            engineerStatusRaw == 'work in progress' ||
            engineerStatusRaw == 'wip' ||
            adminStatusRaw == 'in progress') &&
        !isCanceled &&
        !isCompleted;
    final isOthers =
        (engineerStatusRaw == 'pending for approval' ||
            engineerStatusRaw == 'pending for spares' ||
            engineerStatusRaw == 'under observation' ||
            isAppointment) &&
        !isCanceled &&
        !isCompleted;

    return _TicketStatusFlags(
      engineerStatusRaw: engineerStatusRaw,
      adminStatusRaw: adminStatusRaw,
      statusRaw: statusRaw,
      isCanceled: isCanceled,
      isAppointment: isAppointment,
      isCompleted: isCompleted,
      isNotAssigned: isNotAssigned,
      isAssigned: isAssigned,
      isInProgress: isInProgress,
      isOthers: isOthers,
    );
  }
}

/// Returns true if the ticket represents a current/active (non-completed,
/// non-cancelled) ticket that should appear at the top of All Tickets.
bool isCurrentActiveTicket(Map<String, dynamic> data) {
  return _TicketStatusFlags.fromData(data).isCurrentActive;
}

/// Safely extracts a ticket's creation [DateTime] for chronological sorting.
/// Returns `null` if missing or invalid so sorting never throws.
DateTime? extractTicketCreatedAt(Map<String, dynamic> data) {
  const keys = [
    'createdAt',
    'timestamp',
    'created_at',
    'createdDate',
    'bookingDate',
    'date',
    'updatedAt',
  ];
  for (final key in keys) {
    final raw = data[key];
    if (raw == null) continue;
    if (raw is Timestamp) return raw.toDate();
    if (raw is DateTime) return raw;
    if (raw is int) {
      return raw > 1000000000000
          ? DateTime.fromMillisecondsSinceEpoch(raw)
          : DateTime.fromMillisecondsSinceEpoch(raw * 1000);
    }
    if (raw is String) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty || trimmed.toLowerCase() == 'n/a') continue;
      final parsed = DateTime.tryParse(trimmed);
      if (parsed != null) return parsed;
    }
  }
  return null;
}

/// Comparator that orders current/active tickets first, then terminal tickets
/// (Completed / Delivered / Cancelled), sorting newest-created first within
/// each group and falling back to descending ticket ID when dates match/missing.
int compareTicketsCurrentFirst(
  Map<String, dynamic> dataA,
  String docIdA,
  Map<String, dynamic> dataB,
  String docIdB,
) {
  final rankA = isCurrentActiveTicket(dataA) ? 0 : 1;
  final rankB = isCurrentActiveTicket(dataB) ? 0 : 1;
  if (rankA != rankB) {
    return rankA.compareTo(rankB);
  }

  final tsA = extractTicketCreatedAt(dataA);
  final tsB = extractTicketCreatedAt(dataB);
  if (tsA != null && tsB != null) {
    final tsCmp = tsB.compareTo(tsA);
    if (tsCmp != 0) {
      return tsCmp;
    }
  } else if (tsA != null && tsB == null) {
    return -1;
  } else if (tsA == null && tsB != null) {
    return 1;
  }

  final keyA =
      (dataA['bookingId'] ?? dataA['ticketId'] ?? docIdA).toString().trim();
  final keyB =
      (dataB['bookingId'] ?? dataB['ticketId'] ?? docIdB).toString().trim();
  final idCmp = keyB.compareTo(keyA);
  if (idCmp != 0) {
    return idCmp;
  }
  return docIdB.compareTo(docIdA);
}

/// Evaluates whether a ticket matches the selected status filter chip.
bool matchesTicketStatusFilter(
  Map<String, dynamic> data,
  String statusFilter,
) {
  final normFilter = statusFilter.toLowerCase().trim();
  if (normFilter.isEmpty || normFilter == 'all') {
    return true;
  }

  final flags = _TicketStatusFlags.fromData(data);

  if (normFilter == 'canceled' || normFilter == 'cancelled') {
    return flags.isCanceled;
  }
  if (normFilter == 'assigned') return flags.isAssigned;
  if (normFilter == 'in progress' ||
      normFilter == 'inprogress' ||
      normFilter == 'in_progress' ||
      normFilter == 'in-progress') {
    return flags.isInProgress;
  }
  if (normFilter == 'completed') return flags.isCompleted;
  if (normFilter == 'not assigned' || normFilter == 'not assinged') {
    return flags.isNotAssigned;
  }
  if (normFilter == 'open') {
    return flags.engineerStatusRaw == 'open' && !flags.isCanceled;
  }
  if (normFilter == 'appointment') return flags.isAppointment;
  if (normFilter == 'others') return flags.isOthers;
  return true;
}

class AdminPage_CusDetails extends StatefulWidget {
  final customer_var.Customer? newCustomer;
  final String? searchQuery;
  final String? initialTicketId;
  final bool completedOnlyMode;
  const AdminPage_CusDetails({
    super.key,
    this.newCustomer,
    required String statusFilter,
    this.searchQuery,
    this.initialTicketId,
    this.completedOnlyMode = false,
  });

  @override
  _AdminPage_CusDetailsState createState() => _AdminPage_CusDetailsState();
}

class _AdminPage_CusDetailsState extends State<AdminPage_CusDetails> {
  final Set<String> _downloadingCustomerFiles = <String>{};

  Future<void> _downloadCustomerFile(String url, String fileName) async {
    if (_downloadingCustomerFiles.contains(url)) return;
    setState(() => _downloadingCustomerFiles.add(url));
    try {
      if (kIsWeb) {
        final uri = Uri.parse(url);
        if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
          throw Exception('Could not open the file in your browser.');
        }
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('File opened in browser')),
          );
        }
        return;
      }

      final response = await http.get(Uri.parse(url));
      if (response.statusCode != 200 || response.bodyBytes.isEmpty) {
        throw Exception('The file could not be downloaded.');
      }
      final directory =
          await getDownloadsDirectory() ?? await getApplicationDocumentsDirectory();
      final safeName = fileName
          .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
          .trim();
      final localFile = File('${directory.path}/$safeName');
      await localFile.writeAsBytes(response.bodyBytes, flush: true);
      await OpenFile.open(localFile.path);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Downloaded $safeName'),
            action: SnackBarAction(
              label: 'Open',
              onPressed: () => OpenFile.open(localFile.path),
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Download failed: $error'),
            backgroundColor: Colors.red.shade700,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _downloadingCustomerFiles.remove(url));
    }
  }

  static const int _pageSize = 10;

  final TextEditingController _searchController = TextEditingController();
  final ScrollController _listScrollController = ScrollController();
  late final Stream<List<DocumentSnapshot>> _ticketsStream;

  String searchQuery = "";
  String selectedFilter = 'All';
  String ticketTypeFilter = 'All'; // 'All', 'Service', 'Product'
  int _currentPage = 1;
  bool _activeExpanded = true;
  bool _hasAutoOpenedNotificationTicket = false;

  @override
  void initState() {
    super.initState();
    _ticketsStream = FirestoreService.instance.getAllTicketsCombinedStream();
    if (widget.searchQuery != null) {
      searchQuery = widget.searchQuery!;
      _searchController.text = widget.searchQuery!;
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _listScrollController.dispose();
    super.dispose();
  }

  void _goToPage(int page) {
    setState(() => _currentPage = page);
    if (_listScrollController.hasClients) {
      _listScrollController.jumpTo(0);
    }
  }

  // Calculate working days between two dates (excludes Sat/Sun)
  int _workingDaysBetween(DateTime start, DateTime end) {
    if (end.isBefore(start)) return 0;
    // Normalize to dates only
    DateTime s = DateTime(start.year, start.month, start.day);
    DateTime e = DateTime(end.year, end.month, end.day);

    int days = 0;
    for (DateTime d = s; !d.isAfter(e); d = d.add(const Duration(days: 1))) {
      if (d.weekday != DateTime.saturday && d.weekday != DateTime.sunday) {
        days++;
      }
    }
    return max(
      0,
      days - 1,
    ); // exclude start day from count (e.g., same day -> 0)
  }

  // Build duration label and style based on ticket status
  Map<String, dynamic> _buildDurationInfo({
    required Map<String, dynamic> ticketData,
    required bool isCompleted,
    required Timestamp createdTs,
  }) {
    // Prefer explicit completed timestamp fields if present
    Timestamp? completedTs;
    final completedKeys = ['completedAt', 'completedTS', 'completedOn'];
    for (final k in completedKeys) {
      if (ticketData[k] is Timestamp) {
        completedTs = ticketData[k] as Timestamp;
        break;
      }
    }

    final now = DateTime.now();
    final created = createdTs.toDate();

    if (isCompleted && completedTs != null) {
      final completed = completedTs.toDate();
      final wd = _workingDaysBetween(created, completed);
      return {
        'label': 'Completed in $wd d',
        'color': const Color(0xFF10B981),
        'bg': const Color(0xFFECFDF5),
      };
    }

    if (isCompleted) {
      return {
        'label': 'Completed',
        'color': const Color(0xFF10B981),
        'bg': const Color(0xFFECFDF5),
      };
    }

    // Open/in-progress ticket: countdown to today from created
    final wdOpen = _workingDaysBetween(created, now);
    return {
      'label': '$wdOpen d to go',
      'color': Theme.of(context).primaryColor,
      'bg': Theme.of(context).primaryColor.withValues(alpha: 0.1),
    };
  }

  // Helper method to safely get customer document stream
  Stream<DocumentSnapshot> _getCustomerIdStream(
    customer_var.Customer customer,
  ) {
    try {
      String customerId = customer.customerid;

      // Validate and clean the customer ID
      if (customerId.isEmpty ||
          customerId.toLowerCase() == 'n/a' ||
          customerId.contains('/') ||
          customerId.trim().isEmpty) {
        customerId = customer.bookingId;
      }

      // Final validation
      if (customerId.isEmpty || customerId.contains('/')) {
        return Stream<DocumentSnapshot>.empty();
      }

      return FirestoreService.instance
          .collection('customers')
          .doc(customerId)
          .snapshots();
    } catch (e) {
      // Return empty stream if any error occurs during setup
      return Stream<DocumentSnapshot>.empty();
    }
  }

  @override
  Widget build(BuildContext context) {
    final mediaQuery = MediaQuery.of(context);
    final screenWidth = mediaQuery.size.width;
    final screenHeight = mediaQuery.size.height;
    final primaryColor = Theme.of(context).primaryColor;

    double getProportionalSize(double size) {
      final baseSize = screenWidth < screenHeight ? screenWidth : screenHeight;
      return size * (baseSize / 375);
    }

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: StreamBuilder<List<DocumentSnapshot>>(
        stream: _ticketsStream,
        builder: (context, snapshot) {
          final docs = snapshot.data ?? const <DocumentSnapshot>[];
          return Column(
        children: [
          // Full-width white top header + search/filters + ticket-type tabs
          Container(
            width: double.infinity,
            color: Colors.white,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        InkWell(
                          onTap: () => Navigator.pop(context),
                          borderRadius: BorderRadius.circular(10),
                          child: const Padding(
                            padding: EdgeInsets.all(6),
                            child: Icon(
                              Icons.arrow_back_ios_new_rounded,
                              size: 18,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            widget.completedOnlyMode
                                ? 'Complete Tickets'
                                : 'All Tickets',
                            style: const TextStyle(
                              color: Color(0xFF0F172A),
                              fontWeight: FontWeight.w800,
                              fontSize: 22,
                              letterSpacing: -0.5,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (!widget.completedOnlyMode) ...[
                          const SizedBox(width: 8),
                          ElevatedButton.icon(
                          onPressed: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (context) => const CreateTickets(
                                  statusFilter: '',
                                  customerId: '',
                                  customerName: '',
                                  mobileNumber: '',
                                  categoryName: '',
                                  loggedInName: '',
                                  name: '',
                                ),
                              ),
                            );
                          },
                          icon: const Icon(
                            Icons.add_rounded,
                            size: 18,
                            color: Colors.white,
                          ),
                          label: const Text(
                            'Create Ticket',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                              color: Colors.white,
                            ),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: primaryColor,
                            foregroundColor: Colors.white,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 9,
                            ),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                        ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 10),
                    _buildSearchBar(screenWidth, getProportionalSize),
                    const SizedBox(height: 10),
                    _buildTicketTypeSegmentedControl(docs),
                  ],
                ),
              ),
            ),
          ),
          const Divider(height: 1, color: Color(0xFFE2E8F0)),
          Expanded(
            child: SafeArea(
              top: false,
              child: _buildCustomerStreamBuilder(
                snapshot,
                screenWidth,
                screenHeight,
                getProportionalSize,
              ),
            ),
          ),
        ],
      );
        },
      ),
    );
  }

  Widget _buildTicketTypeSegmentedControl(List<DocumentSnapshot> docs) {
    final primaryColor = Theme.of(context).primaryColor;
    var allCount = 0;
    var serviceCount = 0;
    var productCount = 0;
    for (final doc in docs) {
      final data = doc.data() as Map<String, dynamic>?;
      if (data == null) continue;
      final isComp = _TicketStatusFlags.fromData(data).isCompleted;
      if (widget.completedOnlyMode && !isComp) continue;
      if (!widget.completedOnlyMode && isComp) continue;
      allCount++;
      if (matchesTicketCategoryFilter(data, doc.id, 'Service')) {
        serviceCount++;
      }
      if (matchesTicketCategoryFilter(data, doc.id, 'Product')) {
        productCount++;
      }
    }

    final options = [
      {'label': 'All Tickets', 'value': 'All', 'count': allCount},
      {'label': 'Service', 'value': 'Service', 'count': serviceCount},
      {'label': 'Product', 'value': 'Product', 'count': productCount},
    ];

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        children: options.map((opt) {
          final val = opt['value'] as String;
          final label = opt['label'] as String;
          final count = opt['count'] as int;
          final isSelected = ticketTypeFilter == val;

          return Expanded(
            child: GestureDetector(
              onTap: () {
                setState(() {
                  ticketTypeFilter = val;
                  _currentPage = 1;
                });
                if (_listScrollController.hasClients) {
                  _listScrollController.jumpTo(0);
                }
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
                decoration: BoxDecoration(
                  color: isSelected ? primaryColor : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                ),
                alignment: Alignment.center,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                          color: isSelected
                              ? Colors.white
                              : const Color(0xFF334155),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(width: 5),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? Colors.white.withValues(alpha: 0.22)
                              : const Color(0xFFE2E8F0),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '$count',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: isSelected
                                ? Colors.white
                                : const Color(0xFF334155),
                          ),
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
    );
  }

  Widget _buildSearchBar(
    double screenWidth,
    double Function(double) getProportionalSize,
  ) {
    final primaryColor = Theme.of(context).primaryColor;
    final hasActiveFilter = selectedFilter != 'All';

    return Row(
      children: [
        Expanded(
          child: Container(
            height: 44,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: TextField(
              controller: _searchController,
              onChanged: (value) {
                setState(() {
                  searchQuery = value.trim();
                  _currentPage = 1;
                });
                if (_listScrollController.hasClients) {
                  _listScrollController.jumpTo(0);
                }
              },
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
                color: Color(0xFF0F172A),
              ),
              decoration: InputDecoration(
                prefixIcon: const Icon(
                  Icons.search_rounded,
                  color: Color(0xFF64748B),
                  size: 19,
                ),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(
                          Icons.clear_rounded,
                          size: 17,
                          color: Color(0xFF94A3B8),
                        ),
                        onPressed: () {
                          _searchController.clear();
                          setState(() {
                            searchQuery = '';
                            _currentPage = 1;
                          });
                          if (_listScrollController.hasClients) {
                            _listScrollController.jumpTo(0);
                          }
                        },
                      )
                    : null,
                hintText: 'Search ID, customer, or mobile',
                hintStyle: const TextStyle(
                  color: Color(0xFF94A3B8),
                  fontWeight: FontWeight.w400,
                  fontSize: 13,
                ),
                border: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: 11),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        InkWell(
          onTap: _showFilterDialog,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: hasActiveFilter
                  ? primaryColor.withValues(alpha: 0.08)
                  : Colors.white,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: hasActiveFilter
                    ? primaryColor.withValues(alpha: 0.45)
                    : const Color(0xFFE2E8F0),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.tune_rounded,
                  size: 17,
                  color: hasActiveFilter
                      ? primaryColor
                      : const Color(0xFF0F172A),
                ),
                const SizedBox(width: 6),
                Text(
                  'Filters',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: hasActiveFilter
                        ? primaryColor
                        : const Color(0xFF0F172A),
                  ),
                ),
                if (hasActiveFilter) ...[
                  const SizedBox(width: 5),
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: primaryColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  String getField(
    Map<String, dynamic> data,
    List<String> keys, [
    String defaultValue = '',
  ]) {
    for (final key in keys) {
      if (data.containsKey(key) &&
          data[key] != null &&
          data[key].toString().trim().isNotEmpty) {
        final value = data[key].toString().trim();
        // Avoid returning 'N/A' or similar invalid values
        if (value.toLowerCase() != 'n/a') {
          return value;
        }
      }
    }
    return defaultValue;
  }

  String _extractHelperName(Map<String, dynamic> data) {
    if (data['helpers'] is List && (data['helpers'] as List).isNotEmpty) {
      final list = (data['helpers'] as List)
          .map((e) => e.toString().trim())
          .where(
            (e) =>
                e.isNotEmpty &&
                e.toLowerCase() != 'null' &&
                e.toLowerCase() != 'n/a',
          )
          .toList();
      if (list.isNotEmpty) return list.join(', ');
    }
    final helperName =
        (data['helperName'] ?? data['helper'] ?? data['Helper1'] ?? '')
            .toString()
            .trim();
    if (helperName.isNotEmpty &&
        helperName.toLowerCase() != 'null' &&
        helperName.toLowerCase() != 'n/a' &&
        helperName != 'Unknown Helper') {
      return helperName;
    }
    final helperRegex = RegExp(r'^Helper(\d+)$');
    final helperKeys = data.keys.where((k) => helperRegex.hasMatch(k)).toList()
      ..sort((a, b) {
        final aIdx =
            int.tryParse(helperRegex.firstMatch(a)?.group(1) ?? '0') ?? 0;
        final bIdx =
            int.tryParse(helperRegex.firstMatch(b)?.group(1) ?? '0') ?? 0;
        return aIdx.compareTo(bIdx);
      });
    final names = <String>[];
    for (final key in helperKeys) {
      final val = data[key]?.toString().trim() ?? '';
      if (val.isNotEmpty &&
          val.toLowerCase() != 'null' &&
          val.toLowerCase() != 'n/a' &&
          val != 'Unknown Helper') {
        names.add(val);
      }
    }
    if (names.isNotEmpty) {
      return names.join(', ');
    }
    return '';
  }

  Timestamp parseTimestamp(dynamic v) {
    if (v is Timestamp) return v;
    if (v is String) {
      DateTime? dt = DateTime.tryParse(v);
      if (dt != null) return Timestamp.fromDate(dt);
    }
    return Timestamp.now();
  }

  void _showFilterDialog() {
    final primaryColor = Theme.of(context).primaryColor;
    final filterOptions = [
      'All',
      'Not Assigned',
      'Assigned',
      'Completed',
      'Cancelled',
      'Others',
    ];

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Container(
              padding: const EdgeInsets.all(24),
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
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
                          Icons.tune_rounded,
                          color: primaryColor,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 12),
                      const Text(
                        'Filter Service Tickets',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF0F172A),
                          letterSpacing: -0.3,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        icon: const Icon(
                          Icons.close_rounded,
                          color: Color(0xFF64748B),
                        ),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  const Divider(color: Color(0xFFF1F5F9), height: 1),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 10,
                    children: filterOptions.map((opt) {
                      final isSel =
                          selectedFilter == opt ||
                          (opt == 'Cancelled' &&
                              (selectedFilter == 'Canceled' ||
                                  selectedFilter == 'Cancelled'));
                      return ChoiceChip(
                        label: Text(
                          opt,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: isSel
                                ? FontWeight.w800
                                : FontWeight.w600,
                            color: isSel
                                ? Colors.white
                                : const Color(0xFF475569),
                          ),
                        ),
                        selected: isSel,
                        selectedColor: primaryColor,
                        backgroundColor: const Color(0xFFF8FAFC),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(20),
                          side: BorderSide(
                            color: isSel
                                ? primaryColor
                                : const Color(0xFFE2E8F0),
                          ),
                        ),
                        onSelected: (selected) {
                          setModalState(() {
                            selectedFilter = opt;
                          });
                          setState(() {
                            selectedFilter = opt;
                            _currentPage = 1;
                          });
                          if (_listScrollController.hasClients) {
                            _listScrollController.jumpTo(0);
                          }
                        },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: () => Navigator.pop(context),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: primaryColor,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      child: const Text(
                        'Apply Filters',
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
          },
        );
      },
    );
  }

  Widget _buildCustomerStreamBuilder(
    AsyncSnapshot<List<DocumentSnapshot>> snapshot,
    double screenWidth,
    double screenHeight,
    double Function(double) getProportionalSize,
  ) {
    if (snapshot.connectionState == ConnectionState.waiting &&
        !snapshot.hasData) {
      return Center(
        child: CircularProgressIndicator(
          color: Theme.of(context).primaryColor,
        ),
      );
    }
    if (snapshot.hasError) {
      return Center(child: Text('Error: ${snapshot.error}'));
    }

    List<DocumentSnapshot> docs = snapshot.data ?? [];

        List<DocumentSnapshot> filteredDocs = docs.where((doc) {
          final data = doc.data() as Map<String, dynamic>?;
          if (data == null) return false;

          if (!matchesTicketCategoryFilter(data, doc.id, ticketTypeFilter)) {
            return false;
          }

          final bookingIdRaw = getField(data, [
            'bookingId',
            'ticketId',
          ], doc.id);
          final ticketNumberRaw = getField(data, [
            'ticketNumber',
            'ticket_id',
          ], '');
          final bookingId = bookingIdRaw.toLowerCase().trim();
          final customerName = getField(data, [
            'customerName',
            'CustomerName',
          ], '').toLowerCase().trim();
          final mobileNumber = getField(data, [
            'mobileNumber',
            'MobileNumber',
          ], '').toLowerCase().trim();

          if (searchQuery.isNotEmpty) {
            final query = searchQuery.toLowerCase().trim();
            final matchesSearch =
                bookingId.contains(query) ||
                bookingIdRaw.toLowerCase().contains(query) ||
                ticketNumberRaw.toLowerCase().contains(query) ||
                doc.id.toLowerCase().contains(query) ||
                customerName.contains(query) ||
                mobileNumber.contains(query);
            if (!matchesSearch) {
              return false;
            }
          }

          return matchesTicketStatusFilter(data, selectedFilter);
        }).toList();

        // Prioritize current/active tickets at the top before Completed/Cancelled
        filteredDocs.sort((a, b) {
          final dataA = a.data() as Map<String, dynamic>? ?? const {};
          final dataB = b.data() as Map<String, dynamic>? ?? const {};
          return compareTicketsCurrentFirst(dataA, a.id, dataB, b.id);
        });

        // Auto-open ticket details if navigated from a ticket notification
        final targetDeepLinkId =
            (widget.initialTicketId ?? widget.searchQuery ?? '').trim();
        if (targetDeepLinkId.isNotEmpty && !_hasAutoOpenedNotificationTicket) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || _hasAutoOpenedNotificationTicket) return;
            _hasAutoOpenedNotificationTicket = true;
            _openNotificationTargetTicket(
              targetDeepLinkId,
              docs: docs,
              filteredDocs: filteredDocs,
            );
          });
        }

        if (filteredDocs.isEmpty) {
          IconData emptyIcon = Icons.inbox_rounded;
          String emptyTitle = 'No tickets found';
          String emptySubtitle =
              'Service and product tickets will appear here.';

          final normFilter = selectedFilter.toLowerCase().trim();
          if (normFilter == 'canceled' || normFilter == 'cancelled') {
            emptyIcon = Icons.cancel_outlined;
            emptyTitle = 'No cancelled tickets found';
            emptySubtitle =
                'Cancelled service and product tickets will appear here.';
          } else if (ticketTypeFilter == 'Service') {
            emptyIcon = Icons.handyman_outlined;
            emptyTitle = 'No service tickets found';
            emptySubtitle = 'Create a service repair ticket to get started.';
          } else if (ticketTypeFilter == 'Product') {
            emptyIcon = Icons.inventory_2_outlined;
            emptyTitle = 'No product tickets found';
            emptySubtitle =
                'Create a product/spare parts request to get started.';
          }

          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(emptyIcon, size: 48, color: const Color(0xFFCBD5E1)),
                const SizedBox(height: 12),
                Text(
                  emptyTitle,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF64748B),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  emptySubtitle,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: Color(0xFF94A3B8),
                  ),
                ),
              ],
            ),
          );
        }

        final List<DocumentSnapshot> activeDocs = [];
        final List<DocumentSnapshot> completedDocs = [];
        for (final doc in filteredDocs) {
          final data = doc.data() as Map<String, dynamic>? ?? const {};
          if (_TicketStatusFlags.fromData(data).isCompleted) {
            completedDocs.add(doc);
          } else {
            activeDocs.add(doc);
          }
        }

        final List<DocumentSnapshot> visibleDocs = widget.completedOnlyMode
            ? completedDocs
            : activeDocs;
        final totalVisibleCount = visibleDocs.length;
        final pagination = computeTicketPagination(
          totalCount: totalVisibleCount,
          requestedPage: _currentPage,
          pageSize: _pageSize,
        );
        final pagedVisibleDocs = totalVisibleCount > 0
            ? visibleDocs.sublist(pagination.startIndex, pagination.endIndex)
            : const <DocumentSnapshot>[];

        if (widget.completedOnlyMode) {
          return ListView(
            controller: _listScrollController,
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            physics: const BouncingScrollPhysics(),
            children: [
              if (pagedVisibleDocs.isEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 16,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: const Text(
                    'No completed tickets match the current filter.',
                    style: TextStyle(
                      fontSize: 13,
                      color: Color(0xFF64748B),
                      fontWeight: FontWeight.w500,
                    ),
                    textAlign: TextAlign.center,
                  ),
                )
              else
                ...List.generate(pagedVisibleDocs.length, (index) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _buildTicketCardFromDoc(
                      pagedVisibleDocs[index],
                      pagination.startIndex + index + 1,
                      screenWidth,
                      screenHeight,
                      getProportionalSize,
                    ),
                  );
                }),
              if (totalVisibleCount > 0) ...[
                const SizedBox(height: 4),
                _buildPaginationBar(
                  currentPage: pagination.currentPage, 
                  totalPages: pagination.totalPages,
                  startIndex: pagination.startIndex,
                  endIndex: pagination.endIndex,
                  totalCount: totalVisibleCount,
                ),
              ],
            ],
          );
        }

        return ListView(
          controller: _listScrollController,
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
          physics: const BouncingScrollPhysics(),
          children: [
            _buildSectionHeader(
              title: 'Active tickets',
              count: totalVisibleCount,
              showCount: false,
              isExpanded: _activeExpanded,
              onTap: () => setState(() => _activeExpanded = !_activeExpanded),
            ),
            if (_activeExpanded) ...[
              const SizedBox(height: 10),
              if (pagedVisibleDocs.isEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 16,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: const Text(
                    'No active tickets match the current filter.',
                    style: TextStyle(
                      fontSize: 13,
                      color: Color(0xFF64748B),
                      fontWeight: FontWeight.w500,
                    ),
                    textAlign: TextAlign.center,
                  ),
                )
              else
                ...List.generate(pagedVisibleDocs.length, (index) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _buildTicketCardFromDoc(
                      pagedVisibleDocs[index],
                      pagination.startIndex + index + 1,
                      screenWidth,
                      screenHeight,
                      getProportionalSize,
                    ),
                  );
                }),
              if (totalVisibleCount > 0) ...[
                const SizedBox(height: 4),
                _buildPaginationBar(
                  currentPage: pagination.currentPage,
                  totalPages: pagination.totalPages,
                  startIndex: pagination.startIndex,
                  endIndex: pagination.endIndex,
                  totalCount: totalVisibleCount,
                ),
              ],
            ],
          ],
        );
  }

  Widget _buildSectionHeader({
    required String title,
    required int count,
    bool showCount = true,
    required bool isExpanded,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Text(
              title,
              style: const TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w800,
                color: Color(0xFF0F172A),
                letterSpacing: -0.2,
              ),
            ),
            if (showCount) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Text(
                  '$count',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF475569),
                  ),
                ),
              ),
            ],
            const Spacer(),
            Icon(
              isExpanded
                  ? Icons.keyboard_arrow_up_rounded
                  : Icons.keyboard_arrow_down_rounded,
              size: 20,
              color: const Color(0xFF475569),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTicketCardFromDoc(
    DocumentSnapshot doc,
    int serialNumber,
    double screenWidth,
    double screenHeight,
    double Function(double) getProportionalSize,
  ) {
    final data = doc.data() as Map<String, dynamic>?;
    if (data == null) return const SizedBox.shrink();

    final customer = customer_var.Customer(
      bookingId: getField(data, ['bookingId', 'ticketId'], doc.id),
      customerName: getField(data, ['customerName', 'CustomerName']),
      deviceType: getField(data, ['deviceType', 'description']),
      deviceBrand: getField(data, ['deviceBrand']),
      deviceCondition: getField(data, ['deviceCondition']),
      message: getField(data, ['issueDescription', 'message', 'Message']),
      timestamp: parseTimestamp(
        data['timestamp'] ?? data['createdAt'] ?? data['updatedAt'],
      ),
      address: getField(data, ['address', 'Address']),
      mobileNumber: getField(data, ['mobileNumber', 'MobileNumber']),
      jobType: getField(data, ['jobType', 'JobType']),
      amount: getField(data, ['amount', 'paymentDetails']),
      customerid: getField(data, ['customerid', 'id', 'Id', 'customerId']),
      customerType: getField(data, [
        'customerType',
        'customer_type',
        'CustomerType',
      ]),
      customerFileUrl: getField(data, ['customerFileUrl']),
      fileName: getField(data, ['fileName']),
    );
    final String statusRaw = getField(data, [
      'engineerStatus',
      'statusDescription',
    ], '');
    final bool inferredCompleted = statusRaw.toLowerCase().contains('complete');
    final durationInfo = _buildDurationInfo(
      ticketData: data,
      isCompleted: inferredCompleted,
      createdTs: customer.timestamp,
    );
    final adminStatus = getField(data, ['adminStatus'], '').toLowerCase().trim();
    final rawTicketStatus = getField(data, ['status'], '').toLowerCase().trim();
    final engStatus = statusRaw.toLowerCase().trim();
    final custStatus =
        (data['customerStatus'] ?? '').toString().toLowerCase().trim();
    final custDecision =
        (data['Customer_decision'] ?? '').toString().toLowerCase().trim();
    final reasonCancel =
        (data['Reason_cancel'] ?? '').toString().toLowerCase().trim();
    final cancellationReason =
        (data['cancellationReason'] ?? '').toString().toLowerCase().trim();

    final isCanceled =
        adminStatus == 'canceled' ||
        adminStatus == 'cancelled' ||
        adminStatus.contains('cancel') ||
        rawTicketStatus == 'canceled' ||
        rawTicketStatus == 'cancelled' ||
        rawTicketStatus.contains('cancel') ||
        engStatus == 'canceled' ||
        engStatus == 'cancelled' ||
        engStatus.contains('cancel') ||
        custStatus == 'canceled' ||
        custStatus == 'cancelled' ||
        custStatus.contains('cancel') ||
        custDecision.contains('cancel') ||
        reasonCancel.isNotEmpty ||
        cancellationReason.isNotEmpty ||
        data['cancelledAt'] != null ||
        data['isCancelled'] == true ||
        data['isCanceled'] == true;
    final isAppointment = adminStatus == 'appointment' && !isCanceled;
    final isCanceledByCustomer =
        isCanceled &&
        (custDecision.contains('cancel') ||
            custStatus.contains('cancel') ||
            (data['cancelledByRole'] ?? '')
                    .toString()
                    .toLowerCase()
                    .trim() ==
                'customer');

    final status = statusRaw.isEmpty ? 'Not Assigned' : statusRaw;
    final displayStatus = isCanceled
        ? 'Cancelled'
        : isAppointment
        ? 'Appointment'
        : status;

    final assignedEmployee = getField(data, ['assignedEmployee'], 'Not Assigned');
    final helperEngineer = _extractHelperName(data);
    final expectedVisitDate = (data['expectedVisitDate'] ?? '').toString().trim();
    final expectedVisitTime = (data['expectedVisitTime'] ?? '').toString().trim();
    final visitNotes = (data['visitNotes'] ?? '').toString().trim();
    final bool isCompleted =
        status.toLowerCase().contains('complete') ||
        data['completedAt'] != null ||
        data['orderDelivered'] == true ||
        adminStatus.toLowerCase() == 'delivered';
    final bool hasWarranty =
        data['warranty'] == true ||
        data['isWarranty'] == true ||
        customer.customerType.toLowerCase().contains('warranty') ||
        (data['warrantyStatus'] ?? '')
            .toString()
            .toLowerCase()
            .contains('warranty') ||
        (data['coverageType'] ?? '')
            .toString()
            .toLowerCase()
            .contains('warranty');

    final double? customerLat =
        data['latitude'] != null ? (data['latitude'] as num).toDouble() : null;
    final double? customerLng =
        data['longitude'] != null ? (data['longitude'] as num).toDouble() : null;

    return _buildCustomerCard(
      customer,
      serialNumber,
      displayStatus,
      assignedEmployee,
      isCompleted,
      isCanceled,
      isAppointment,
      isCanceledByCustomer,
      doc.id,
      screenWidth,
      screenHeight,
      getProportionalSize,
      durationInfo,
      customerLat,
      customerLng,
      helperEngineer: helperEngineer,
      expectedVisitDate: expectedVisitDate,
      expectedVisitTime: expectedVisitTime,
      visitNotes: visitNotes,
      hasWarranty: hasWarranty,
    );
  }

  Widget _buildPaginationBar({
    required int currentPage,
    required int totalPages,
    required int startIndex,
    required int endIndex,
    required int totalCount,
  }) {
    return CompactPaginationBar(
      currentPage: currentPage,
      totalPages: totalPages,
      startIndex: startIndex,
      endIndex: endIndex,
      totalCount: totalCount,
      itemLabel: 'tickets',
      onPageChanged: _goToPage,
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: null,
    );
  }

  Future<void> _openNotificationTargetTicket(
    String targetId, {
    required List<DocumentSnapshot> docs,
    required List<DocumentSnapshot> filteredDocs,
  }) async {
    final targetIndex = docs.indexWhere((doc) {
      final d = doc.data() as Map<String, dynamic>? ?? {};
      return ticketMatchesIdentifier(d, doc.id, targetId);
    });

    if (targetIndex >= 0) {
      final selectedDoc = docs[targetIndex];
      final docData = selectedDoc.data() as Map<String, dynamic>? ?? {};
      final filteredIdx = filteredDocs.indexWhere(
        (d) => d.id == selectedDoc.id,
      );
      if (filteredIdx >= 0) {
        final targetPage = (filteredIdx ~/ _pageSize) + 1;
        if (mounted && targetPage != _currentPage) {
          setState(() => _currentPage = targetPage);
        }
      }
      if (!mounted) return;
      _openTicketFromData(
        context,
        docData,
        selectedDoc.id,
        (filteredIdx >= 0 ? filteredIdx : targetIndex) + 1,
      );
      return;
    }

    // Fallback direct lookup in case one of the combined streams hasn't emitted
    // the ticket yet or it lives under an alternate document ID/collection.
    DocumentSnapshot<Map<String, dynamic>>? resolvedDoc;
    for (final colName in const ['Raised_tickets', 'Admin_ticket_entry', 'Admin_details']) {
      try {
        final col = FirestoreService.instance.collection(colName);
        final byId = await col.doc(targetId).get();
        if (byId.exists && byId.data() != null) {
          resolvedDoc = byId;
          break;
        }
        final byBooking = await col
            .where('bookingId', isEqualTo: targetId)
            .limit(1)
            .get();
        if (byBooking.docs.isNotEmpty) {
          resolvedDoc = byBooking.docs.first;
          break;
        }
        final byTicket = await col
            .where('ticketId', isEqualTo: targetId)
            .limit(1)
            .get();
        if (byTicket.docs.isNotEmpty) {
          resolvedDoc = byTicket.docs.first;
          break;
        }
      } catch (_) {}
    }

    if (!mounted) return;
    if (resolvedDoc != null && resolvedDoc.data() != null) {
      _openTicketFromData(
        context,
        resolvedDoc.data()!,
        resolvedDoc.id,
        1,
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Ticket #$targetId was not found or may have been deleted.',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          backgroundColor: const Color(0xFF334155),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      );
    }
  }

  void _openTicketFromData(
    BuildContext context,
    Map<String, dynamic> data,
    String docId,
    int serialNumber,
  ) {
    final screenWidth = MediaQuery.of(context).size.width;
    final screenHeight = MediaQuery.of(context).size.height;
    double getProportionalSize(double size) => (size / 375.0) * screenWidth;

    final customer = customer_var.Customer(
      bookingId: getField(data, ['bookingId', 'ticketId'], docId),
      customerName: getField(data, ['customerName', 'CustomerName']),
      deviceType: getField(data, ['deviceType', 'description']),
      deviceBrand: getField(data, ['deviceBrand']),
      deviceCondition: getField(data, ['deviceCondition']),
      message: getField(data, ['issueDescription', 'message', 'Message']),
      timestamp: parseTimestamp(
        data['timestamp'] ?? data['createdAt'] ?? data['updatedAt'],
      ),
      address: getField(data, ['address', 'Address']),
      mobileNumber: getField(data, ['mobileNumber', 'MobileNumber']),
      jobType: getField(data, ['jobType', 'JobType']),
      amount: getField(data, ['amount', 'paymentDetails']),
      customerid: getField(data, ['customerid', 'id', 'Id', 'customerId']),
      customerType: getField(data, [
        'customerType',
        'customer_type',
        'CustomerType',
      ]),
      customerFileUrl: getField(data, ['customerFileUrl']),
      fileName: getField(data, ['fileName']),
    );

    final statusRaw = getField(data, [
      'engineerStatus',
      'statusDescription',
    ], '');
    final adminStatus = getField(data, [
      'adminStatus',
    ], '').toLowerCase().trim();
    final rawTicketStatus = getField(data, ['status'], '').toLowerCase().trim();
    final engStatus = statusRaw.toLowerCase().trim();
    final custStatus = (data['customerStatus'] ?? '')
        .toString()
        .toLowerCase()
        .trim();
    final custDecision = (data['Customer_decision'] ?? '')
        .toString()
        .toLowerCase()
        .trim();
    final reasonCancel = (data['Reason_cancel'] ?? '')
        .toString()
        .toLowerCase()
        .trim();
    final cancellationReason = (data['cancellationReason'] ?? '')
        .toString()
        .toLowerCase()
        .trim();

    final isCanceled =
        adminStatus == 'canceled' ||
        adminStatus == 'cancelled' ||
        adminStatus.contains('cancel') ||
        rawTicketStatus == 'canceled' ||
        rawTicketStatus == 'cancelled' ||
        rawTicketStatus.contains('cancel') ||
        engStatus == 'canceled' ||
        engStatus == 'cancelled' ||
        engStatus.contains('cancel') ||
        custStatus == 'canceled' ||
        custStatus == 'cancelled' ||
        custStatus.contains('cancel') ||
        custDecision.contains('cancel') ||
        reasonCancel.isNotEmpty ||
        cancellationReason.isNotEmpty ||
        data['cancelledAt'] != null ||
        data['isCancelled'] == true ||
        data['isCanceled'] == true;
    final isAppointment = adminStatus == 'appointment' && !isCanceled;
    final isCanceledByCustomer =
        isCanceled &&
        (custDecision.contains('cancel') ||
            custStatus.contains('cancel') ||
            (data['cancelledByRole'] ?? '').toString().toLowerCase().trim() ==
                'customer');
    final status = statusRaw.isEmpty ? 'Not Assigned' : statusRaw;
    final assignedEmployee = getField(data, [
      'assignedEmployee',
    ], 'Not Assigned');
    final helperEngineer = _extractHelperName(data);
    final expectedVisitDate = (data['expectedVisitDate'] ?? '')
        .toString()
        .trim();
    final expectedVisitTime = (data['expectedVisitTime'] ?? '')
        .toString()
        .trim();
    final visitNotes = (data['visitNotes'] ?? '').toString().trim();
    final bool isCompleted =
        status.toLowerCase().contains('complete') ||
        data['completedAt'] != null ||
        data['orderDelivered'] == true ||
        adminStatus.toLowerCase() == 'delivered';
    final double? customerLat = data['latitude'] != null
        ? (data['latitude'] as num).toDouble()
        : null;
    final double? customerLng = data['longitude'] != null
        ? (data['longitude'] as num).toDouble()
        : null;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _buildTicketDetailSheet(
        ctx,
        customer,
        serialNumber,
        status,
        isCompleted,
        isCanceled,
        isAppointment,
        isCanceledByCustomer,
        assignedEmployee,
        docId,
        screenWidth,
        screenHeight,
        getProportionalSize,
        customerLat,
        customerLng,
        helperEngineer: helperEngineer,
        expectedVisitDate: expectedVisitDate,
        expectedVisitTime: expectedVisitTime,
        visitNotes: visitNotes,
      ),
    );
  }

  Widget _buildCustomerCard(
    customer_var.Customer customer,
    int serialNumber,
    String status,
    String assignedEmployee,
    bool isCompleted,
    bool isCanceled,
    bool isAppointment,
    bool isCanceledByCustomer,
    String docId,
    double screenWidth,
    double screenHeight,
    double Function(double) getProportionalSize,
    Map<String, dynamic> durationInfo,
    double? customerLat,
    double? customerLng, {
    String helperEngineer = '',
    String expectedVisitDate = '',
    String expectedVisitTime = '',
    String visitNotes = '',
    bool hasWarranty = false,
  }) {
    Color getStatusColor(String status) {
      final s = status.toLowerCase().trim();
      if (s == 'assigned') return const Color(0xFF2563EB);
      if (s == 'completed' || s == 'complete' || s == 'delivered') {
        return const Color(0xFF059669);
      }
      if (s == 'not assigned' || s == 'not assinged') {
        return const Color(0xFF475569);
      }
      if (s.contains('approval')) return const Color(0xFF7C3AED);
      if (s.contains('spare')) return const Color(0xFFD97706);
      if (s.contains('observation')) return const Color(0xFF0891B2);
      if (s == 'canceled' || s == 'cancelled') return const Color(0xFFDC2626);
      if (s == 'appointment') return const Color(0xFFDB2777);
      return const Color(0xFF2563EB);
    }

    final isAMC =
        customer.bookingId.toUpperCase().startsWith('AMC') ||
        customer.customerType.toLowerCase().trim() == 'amc' ||
        customer.customerid.toUpperCase().startsWith('AMC') ||
        customer.jobType.toLowerCase().trim() == 'amc';
    final isProduct =
        customer.jobType.toLowerCase().trim() == 'product' ||
        customer.jobType.toLowerCase().trim() == 'delivery' ||
        customer.bookingId.toUpperCase().startsWith('P') ||
        customer.bookingId.toUpperCase().startsWith('D');
    final statusColor = getStatusColor(status);
    final isNotAssignedStatus =
        status.toLowerCase().trim() == 'not assigned' ||
        status.toLowerCase().trim() == 'not assinged';

    final String titleText = customer.customerName.trim().isNotEmpty
        ? '${customer.bookingId}-${customer.customerName.trim()}'
        : customer.bookingId;

    final String deviceLabel = isProduct
        ? (customer.deviceType.isNotEmpty
              ? customer.deviceType
              : (customer.message.isNotEmpty
                    ? customer.message
                    : 'Product Request'))
        : (customer.deviceBrand.isNotEmpty && customer.deviceType.isNotEmpty
              ? '${customer.deviceBrand} ${customer.deviceType}'
              : (customer.deviceType.isNotEmpty
                    ? customer.deviceType
                    : (customer.deviceBrand.isNotEmpty
                          ? customer.deviceBrand
                          : 'General Service')));

    final String coverageLabel = isAMC
        ? 'AMC'
        : (hasWarranty ? 'Warranty' : '');
    final String subtitleLine = [
      deviceLabel,
      isProduct ? 'Product' : 'Service',
      if (coverageLabel.isNotEmpty) coverageLabel,
    ].join(' · ');

    final String addressText = customer.address.isNotEmpty
        ? customer.address
        : 'No address provided';
    final String assignmentText = assignedEmployee != 'Not Assigned'
        ? 'Assigned to $assignedEmployee${helperEngineer.isNotEmpty ? ' (Helper: $helperEngineer)' : ''}'
        : 'Unassigned';

    final String scheduleText;
    if (expectedVisitDate.isNotEmpty && expectedVisitTime.isNotEmpty) {
      scheduleText = '$expectedVisitDate · $expectedVisitTime';
    } else if (expectedVisitDate.isNotEmpty) {
      scheduleText = expectedVisitDate;
    } else {
      scheduleText = DateFormat(
        'd MMM yyyy · h:mm a',
      ).format(customer.timestamp.toDate());
    }

    return InkWell(
      onTap: () {
        showModalBottomSheet(
          context: context,
          isScrollControlled: true,
          backgroundColor: Colors.transparent,
          builder: (context) {
            return _buildTicketDetailSheet(
              context,
              customer,
              serialNumber,
              status,
              isCompleted,
              isCanceled,
              isAppointment,
              isCanceledByCustomer,
              assignedEmployee,
              docId,
              screenWidth,
              screenHeight,
              getProportionalSize,
              customerLat,
              customerLng,
              helperEngineer: helperEngineer,
              expectedVisitDate: expectedVisitDate,
              expectedVisitTime: expectedVisitTime,
              visitNotes: visitNotes,
            );
          },
        );
      },
      borderRadius: BorderRadius.circular(12),
      child: Container(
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
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          titleText,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF0F172A),
                            letterSpacing: -0.2,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (isAMC) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFEF3C7),
                            borderRadius: BorderRadius.circular(5),
                            border: Border.all(
                              color: const Color(0xFFF59E0B)
                                  .withValues(alpha: 0.45),
                            ),
                          ),
                          child: const Text(
                            'AMC',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFFB45309),
                              letterSpacing: 0.3,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 3.5,
                  ),
                  decoration: BoxDecoration(
                    color: isNotAssignedStatus
                        ? const Color(0xFFF1F5F9)
                        : statusColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    status,
                    style: TextStyle(
                      color: statusColor,
                      fontWeight: FontWeight.w600,
                      fontSize: 11.5,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Text(
                    subtitleLine,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: Color(0xFF475569),
                      fontWeight: FontWeight.w500,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: Color(0xFF64748B),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                const Icon(
                  Icons.location_on_outlined,
                  size: 14,
                  color: Color(0xFF64748B),
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    '$addressText · $assignmentText',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF64748B),
                      fontWeight: FontWeight.w500,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 5),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                const Icon(
                  Icons.calendar_today_outlined,
                  size: 13,
                  color: Color(0xFF64748B),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    scheduleText,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF64748B),
                      fontWeight: FontWeight.w500,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            if (isCanceledByCustomer || isCanceled) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: Colors.red.shade50,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.red.shade200),
                ),
                child: Row(
                  children: [
                    Icon(
                      isCanceledByCustomer
                          ? Icons.info_outline
                          : Icons.cancel_outlined,
                      color: Colors.red,
                      size: 14,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        isCanceledByCustomer
                            ? 'This ticket was cancelled by ${customer.customerName}'
                            : 'This ticket has been cancelled by Admin',
                        style: const TextStyle(
                          color: Colors.red,
                          fontSize: 11,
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
    );
  }

  Widget _buildCustomerUploadedFilesSection(
    BuildContext context,
    customer_var.Customer customer,
    Stream<DocumentSnapshot> ticketEntryStream,
    Color primaryColor,
  ) {
    return StreamBuilder<DocumentSnapshot>(
      stream: ticketEntryStream,
      builder: (context, snapshot) {
        if (!snapshot.hasData || !snapshot.data!.exists) {
          return const SizedBox.shrink();
        }

        final ticketData = snapshot.data!.data() as Map<String, dynamic>?;
        if (ticketData == null) return const SizedBox.shrink();

        final savedTicketId = (ticketData['bookingId'] ??
                ticketData['ticketId'] ??
                ticketData['ticketNumber'] ??
                '')
            .toString()
            .trim();
        final savedCustomerId = (ticketData['customerId'] ??
                ticketData['customerid'] ??
                ticketData['id'] ??
                ticketData['Id'] ??
                '')
            .toString()
            .trim();
        if (savedTicketId != customer.bookingId ||
            (savedCustomerId.isNotEmpty &&
                savedCustomerId.toLowerCase() !=
                    customer.customerid.trim().toLowerCase())) {
          return const SizedBox.shrink();
        }

        final files = <Map<String, dynamic>>[];
        final rawFiles = ticketData['uploadedFiles'];
        if (rawFiles is List) {
          for (final rawFile in rawFiles) {
            if (rawFile is Map) {
              final file = Map<String, dynamic>.from(rawFile);
              final url = (file['url'] ?? file['downloadUrl'] ?? '')
                  .toString()
                  .trim();
              if (url.startsWith('https://') || url.startsWith('http://')) {
                files.add({...file, 'url': url});
              }
            }
          }
        }

        final legacyUrl = customer.customerFileUrl?.trim() ?? '';
        if (legacyUrl.isNotEmpty &&
            legacyUrl != 'N/A' &&
            !files.any((file) => file['url'] == legacyUrl)) {
          files.add({'url': legacyUrl});
        }
        if (files.isEmpty) return const SizedBox.shrink();

        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Customer Uploaded Files',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 8),
                ...files.map((file) {
                  final url = file['url'].toString();
                  final uri = Uri.tryParse(url);
                  final urlName = uri?.pathSegments.isNotEmpty == true
                      ? Uri.decodeComponent(uri!.pathSegments.last)
                      : '';
                  final name = (file['name'] ?? file['fileName'] ?? urlName)
                      .toString();
                  final dotIndex = name.lastIndexOf('.');
                  final fileType = dotIndex >= 0 && dotIndex < name.length - 1
                      ? name.substring(dotIndex + 1).toUpperCase()
                      : 'FILE';
                  final rawDate = file['uploadedAt'] ??
                      file['timestamp'] ??
                      file['createdAt'];
                  DateTime? uploadedAt;
                  if (rawDate is Timestamp) uploadedAt = rawDate.toDate();
                  if (rawDate is DateTime) uploadedAt = rawDate;
                  if (rawDate is String) {
                    uploadedAt = DateTime.tryParse(rawDate);
                  }

                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    leading: Icon(
                      fileType == 'PDF'
                          ? Icons.picture_as_pdf_rounded
                          : Icons.attach_file_rounded,
                      color: primaryColor,
                    ),
                    title: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    subtitle: Text(
                      '$fileType${uploadedAt == null ? '' : ' • ${DateFormat('dd MMM yyyy').format(uploadedAt)}'}',
                      style: const TextStyle(fontSize: 11),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Download file',
                          onPressed: _downloadingCustomerFiles.contains(url)
                              ? null
                              : () => _downloadCustomerFile(url, name),
                          icon: _downloadingCustomerFiles.contains(url)
                              ? SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: primaryColor,
                                  ),
                                )
                              : const Icon(
                                  Icons.download_rounded,
                                  size: 19,
                                ),
                          color: primaryColor,
                        ),
                      ],
                    ),
                  );
                }),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildTicketDetailSheet(
    BuildContext context,
    customer_var.Customer customer,
    int serialNumber,
    String status,
    bool isCompleted,
    bool isCanceled,
    bool isAppointment,
    bool isCanceledByCustomer,
    String assignedEmployee,
    String docId,
    double screenWidth,
    double screenHeight,
    double Function(double) getProportionalSize,
    double? customerLat,
    double? customerLng, {
    String helperEngineer = '',
    String expectedVisitDate = '',
    String expectedVisitTime = '',
    String visitNotes = '',
  }) {
    final dt = customer.timestamp.toDate();
    final ticketEntryStream = FirestoreService.instance
        .collection('Admin_ticket_entry')
        .doc(customer.bookingId)
        .snapshots()
        .asBroadcastStream();
    final dateString = DateFormat('dd MMM yyyy').format(dt);
    final timeString = DateFormat('hh:mm a').format(dt);
    final displayStatus = isCanceled
        ? 'Cancelled'
        : isAppointment
        ? 'Appointment'
        : isCompleted
        ? 'Completed'
        : status;

    final primaryColor = Theme.of(context).primaryColor;
    final isAMC =
        customer.bookingId.toUpperCase().startsWith('AMC') ||
        customer.customerType.toLowerCase().trim() == 'amc' ||
        customer.customerid.toUpperCase().startsWith('AMC') ||
        customer.jobType.toLowerCase().trim() == 'amc';
    final isProduct =
        customer.jobType.toLowerCase().trim() == 'product' ||
        customer.jobType.toLowerCase().trim() == 'delivery' ||
        customer.bookingId.toUpperCase().startsWith('P') ||
        customer.bookingId.toUpperCase().startsWith('D');

    Color getStatusColor(String status) {
      final s = status.toLowerCase().trim();
      if (s == 'assigned') return const Color(0xFF0984E3);
      if (s == 'completed' || s == 'complete' || s == 'delivered')
        return const Color(0xFF10B981);
      if (s == 'not assigned' || s == 'not assinged')
        return const Color(0xFFEF4444);
      if (s.contains('approval')) return const Color(0xFF8B5CF6);
      if (s.contains('spare')) return const Color(0xFFF59E0B);
      if (s.contains('observation')) return const Color(0xFF06B6D4);
      if (s == 'canceled' || s == 'cancelled') return const Color(0xFFEF4444);
      if (s == 'appointment') return const Color(0xFFEC4899);
      return const Color(0xFF3B82F6);
    }

    final statusColor = getStatusColor(displayStatus);

    return SafeArea(
      top: false,
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.85,
        minChildSize: 0.50,
        maxChildSize: 0.95,
        builder: (context, controller) {
          return Container(
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
            ),
            child: Column(
              children: [
                // Sheet Handle Bar & Close Header
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 12,
                  ),
                  child: Column(
                    children: [
                      Container(
                        width: 36,
                        height: 4,
                        decoration: BoxDecoration(
                          color: const Color(0xFFCBD5E1),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: primaryColor.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(
                              Icons.receipt_long_rounded,
                              color: primaryColor,
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 12),
                          const Text(
                            'Ticket Details Workspace',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: Color(0xFF0F172A),
                              letterSpacing: -0.3,
                            ),
                          ),
                          const Spacer(),
                          IconButton(
                            icon: const Icon(
                              Icons.close_rounded,
                              color: Color(0xFF64748B),
                            ),
                            onPressed: () => Navigator.pop(context),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                const Divider(color: Color(0xFFF1F5F9), height: 1),

                // Sheet Content Body
                Expanded(
                  child: SingleChildScrollView(
                    controller: controller,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 16,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Hero Customer & Booking Header Card
                        Container(
                          padding: const EdgeInsets.all(18),
                          decoration: BoxDecoration(
                            color: isAMC
                                ? const Color(0xFFFFFBEB)
                                : const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: isAMC
                                  ? const Color(0xFFF59E0B)
                                  : const Color(0xFFE2E8F0),
                              width: isAMC ? 1.5 : 1,
                            ),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 52,
                                height: 52,
                                decoration: BoxDecoration(
                                  color: isProduct
                                      ? const Color(0xFFECFDF5)
                                      : const Color(0xFFEFF6FF),
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                child: Icon(
                                  isProduct
                                      ? Icons.inventory_2_rounded
                                      : Icons.handyman_rounded,
                                  color: isProduct
                                      ? const Color(0xFF059669)
                                      : const Color(0xFF2563EB),
                                  size: 26,
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            customer.bookingId,
                                            style: const TextStyle(
                                              fontSize: 16,
                                              fontWeight: FontWeight.w800,
                                              color: Color(0xFF0F172A),
                                              letterSpacing: -0.3,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        if (isAMC) ...[
                                          const SizedBox(width: 6),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 7,
                                              vertical: 2.5,
                                            ),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFF59E0B),
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                            ),
                                            child: const Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  Icons.star_rounded,
                                                  color: Colors.white,
                                                  size: 12,
                                                ),
                                                SizedBox(width: 2),
                                                Text(
                                                  'AMC',
                                                  style: TextStyle(
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.w900,
                                                    color: Colors.white,
                                                    letterSpacing: 0.3,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'Customer: ${customer.customerName}',
                                      style: const TextStyle(
                                        fontSize: 13,
                                        color: Color(0xFF64748B),
                                        fontWeight: FontWeight.w600,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                ),
                              ),
                              StreamBuilder<DocumentSnapshot>(
                                stream: ticketEntryStream,
                                builder: (context, snapshot) {
                                  final latestData =
                                      snapshot.data?.data()
                                          as Map<String, dynamic>? ??
                                      {};
                                  final latestAdminStatus =
                                      (latestData['adminStatus'] ?? '')
                                          .toString()
                                          .trim()
                                          .toLowerCase();
                                  final latestEngineerStatus =
                                      (latestData['engineerStatus'] ?? '')
                                          .toString()
                                          .trim()
                                          .toLowerCase();
                                  final latestEngineer =
                                      (latestData['assignedEmployee'] ??
                                              latestData['assignedEngineer'] ??
                                              '')
                                          .toString()
                                          .trim();
                                  final explicitlyUnassigned =
                                      latestAdminStatus == 'not assigned' ||
                                      latestAdminStatus == 'unassigned' ||
                                      latestEngineerStatus == 'not assigned' ||
                                      latestEngineerStatus == 'unassigned';
                                  final hasLatestAssignment =
                                      latestAdminStatus == 'assigned' ||
                                      latestEngineerStatus == 'assigned' ||
                                      (latestAdminStatus.isEmpty &&
                                          latestEngineerStatus.isEmpty &&
                                          latestEngineer.isNotEmpty &&
                                          latestEngineer.toLowerCase() !=
                                              'not assigned' &&
                                          latestEngineer.toLowerCase() !=
                                              'unassigned');
                                  final liveStatus = hasLatestAssignment &&
                                          !explicitlyUnassigned &&
                                          !isCompleted &&
                                          !isCanceled &&
                                          !isAppointment
                                      ? 'Assigned'
                                      : displayStatus;
                                  final liveStatusColor = liveStatus == 'Assigned'
                                      ? const Color(0xFF0984E3)
                                      : statusColor;
                                  return Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: liveStatusColor.withValues(
                                        alpha: 0.12,
                                      ),
                                      borderRadius: BorderRadius.circular(20),
                                      border: Border.all(
                                        color: liveStatusColor.withValues(
                                          alpha: 0.3,
                                        ),
                                      ),
                                    ),
                                    child: Text(
                                      liveStatus,
                                      style: TextStyle(
                                        color: liveStatusColor,
                                        fontWeight: FontWeight.w800,
                                        fontSize: 12,
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
                        ),

                        // Special Status Banners
                        if (isCompleted &&
                            assignedEmployee.isNotEmpty &&
                            assignedEmployee != 'Not Assigned') ...[
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: const Color(0xFFECFDF5),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: const Color(0xFFA7F3D0),
                              ),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.check_circle_rounded,
                                  color: Color(0xFF10B981),
                                  size: 20,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'Service Completed',
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w800,
                                          color: Color(0xFF065F46),
                                        ),
                                      ),
                                      Text(
                                        'Completed by $assignedEmployee',
                                        style: const TextStyle(
                                          fontSize: 12,
                                          color: Color(0xFF047857),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],

                        if (isCanceledByCustomer) ...[
                          const SizedBox(height: 12),
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFEF2F2),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: const Color(0xFFFCA5A5),
                              ),
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.info_rounded,
                                  color: Color(0xFFEF4444),
                                  size: 20,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    'This service ticket was cancelled by ${customer.customerName}',
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF991B1B),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],

                        const SizedBox(height: 16),

                        // Section: Device & Service Details Card
                        _buildSectionCard(
                          title: isProduct
                              ? 'Product Specifications'
                              : 'Service & Device Specifications',
                          icon: isProduct
                              ? Icons.inventory_2_rounded
                              : Icons.laptop_mac_rounded,
                          child: Column(
                            children: [
                              _buildDetailGridRow(
                                'Job Type',
                                customer.jobType.isNotEmpty
                                    ? customer.jobType
                                    : (isProduct ? 'Product' : 'Service'),
                                isHighlight: true,
                              ),
                              if (isProduct) ...[
                                const Divider(
                                  color: Color(0xFFF1F5F9),
                                  height: 16,
                                ),
                                _buildDetailGridRow(
                                  'Product Name',
                                  customer.deviceType.isNotEmpty
                                      ? customer.deviceType
                                      : 'N/A',
                                ),
                                if (customer.message.isNotEmpty) ...[
                                  const Divider(
                                    color: Color(0xFFF1F5F9),
                                    height: 16,
                                  ),
                                  _buildDetailGridRow(
                                    'Product Description',
                                    customer.message,
                                  ),
                                ],
                              ] else ...[
                                const Divider(
                                  color: Color(0xFFF1F5F9),
                                  height: 16,
                                ),
                                _buildDetailGridRow(
                                  'Device Type',
                                  customer.deviceType.isNotEmpty
                                      ? customer.deviceType
                                      : 'N/A',
                                ),
                                if (customer.deviceBrand.isNotEmpty) ...[
                                  const Divider(
                                    color: Color(0xFFF1F5F9),
                                    height: 16,
                                  ),
                                  _buildDetailGridRow(
                                    'Device Brand',
                                    customer.deviceBrand,
                                  ),
                                ],
                                if (customer.deviceCondition.isNotEmpty) ...[
                                  const Divider(
                                    color: Color(0xFFF1F5F9),
                                    height: 16,
                                  ),
                                  _buildDetailGridRow(
                                    'Condition',
                                    customer.deviceCondition,
                                  ),
                                ],
                                if (customer.message.isNotEmpty) ...[
                                  const Divider(
                                    color: Color(0xFFF1F5F9),
                                    height: 16,
                                  ),
                                  _buildDetailGridRow(
                                    'Issue Description',
                                    customer.message,
                                  ),
                                ],
                              ],
                            ],
                          ),
                        ),

                        const SizedBox(height: 16),

                        // Section: Customer & Address Information Card
                        _buildSectionCard(
                          title: 'Customer & Assignment Info',
                          icon: Icons.person_pin_rounded,
                          child: Column(
                            children: [
                              StreamBuilder<DocumentSnapshot>(
                                stream: _getCustomerIdStream(customer),
                                builder: (context, snapshot) {
                                  String customerId =
                                      customer.customerid.isNotEmpty
                                      ? customer.customerid
                                      : 'N/A';
                                  if (snapshot.hasData &&
                                      snapshot.data!.exists) {
                                    final customerData =
                                        snapshot.data!.data()
                                            as Map<String, dynamic>?;
                                    if (customerData != null &&
                                        customerData.containsKey('id')) {
                                      customerId = customerData['id']
                                          .toString();
                                    }
                                  }
                                  return _buildDetailGridRow(
                                    'Customer ID',
                                    customerId,
                                  );
                                },
                              ),
                              const Divider(
                                color: Color(0xFFF1F5F9),
                                height: 16,
                              ),
                              _buildDetailGridRow(
                                'Contact Number',
                                customer.mobileNumber.isNotEmpty
                                    ? customer.mobileNumber
                                    : 'N/A',
                              ),
                              const Divider(
                                color: Color(0xFFF1F5F9),
                                height: 16,
                              ),
                              _buildDetailGridRow(
                                'Full Address',
                                customer.address.isNotEmpty
                                    ? customer.address
                                    : 'N/A',
                              ),
                              const Divider(
                                color: Color(0xFFF1F5F9),
                                height: 16,
                              ),
                              StreamBuilder<DocumentSnapshot>(
                                stream: ticketEntryStream,
                                builder: (context, snapshot) {
                                  final latestData =
                                      snapshot.data?.data()
                                          as Map<String, dynamic>?;
                                  final latestEngineer =
                                      (latestData?['assignedEmployee'] ??
                                              latestData?['assignedEngineer'] ??
                                              assignedEmployee)
                                          .toString()
                                          .trim();
                                  final latestAdminStatus =
                                      (latestData?['adminStatus'] ?? '')
                                          .toString()
                                          .trim()
                                          .toLowerCase();
                                  final latestEngineerStatus =
                                      (latestData?['engineerStatus'] ?? '')
                                          .toString()
                                          .trim()
                                          .toLowerCase();
                                  final explicitlyUnassigned =
                                      latestAdminStatus == 'not assigned' ||
                                      latestAdminStatus == 'unassigned' ||
                                      latestEngineerStatus == 'not assigned' ||
                                      latestEngineerStatus == 'unassigned';
                                  final displayEngineer =
                                      explicitlyUnassigned ||
                                          latestEngineer.isEmpty ||
                                          latestEngineer.toLowerCase() == 'null'
                                      ? 'Not Assigned'
                                      : latestEngineer;
                                  return _buildDetailGridRow(
                                    'Assigned Engineer',
                                    displayEngineer,
                                    customValue: Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    Text(
                                      displayEngineer,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color:
                                            displayEngineer != 'Not Assigned' &&
                                                displayEngineer != 'Unassigned'
                                            ? const Color(0xFF0984E3)
                                            : const Color(0xFF94A3B8),
                                      ),
                                    ),
                                    if (displayEngineer.isNotEmpty &&
                                        displayEngineer != 'Not Assigned' &&
                                        displayEngineer != 'Unassigned') ...[
                                      const SizedBox(width: 8),
                                      GestureDetector(
                                        onTap: () {
                                          Navigator.push(
                                            context,
                                            MaterialPageRoute(
                                              builder: (context) =>
                                                  AdminGeoLocationScreen(
                                                    engineerId: displayEngineer,
                                                    engineerName:
                                                        displayEngineer,
                                                    bookingDocId: docId,
                                                    customerLat: customerLat,
                                                    customerLng: customerLng,
                                                    customerAddress:
                                                        customer.address,
                                                  ),
                                            ),
                                          );
                                        },
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 4,
                                          ),
                                          decoration: BoxDecoration(
                                            color: const Color(
                                              0xFF0984E3,
                                            ).withValues(alpha: 0.1),
                                            borderRadius: BorderRadius.circular(
                                              8,
                                            ),
                                          ),
                                          child: const Row(
                                            children: [
                                              Icon(
                                                Icons.map_rounded,
                                                size: 12,
                                                color: Color(0xFF0984E3),
                                              ),
                                              SizedBox(width: 4),
                                              Text(
                                                'Live Track',
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w800,
                                                  color: Color(0xFF0984E3),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                    ),
                                  );
                                },
                              ),
                              if (helperEngineer.isNotEmpty) ...[
                                const Divider(
                                  color: Color(0xFFF1F5F9),
                                  height: 16,
                                ),
                                _buildDetailGridRow(
                                  'Helper Engineer',
                                  helperEngineer,
                                  customValue: Text(
                                    helperEngineer,
                                    textAlign: TextAlign.right,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFFD97706),
                                    ),
                                  ),
                                ),
                              ],
                              if (expectedVisitDate.isNotEmpty &&
                                  expectedVisitTime.isNotEmpty) ...[
                                const Divider(
                                  color: Color(0xFFF1F5F9),
                                  height: 16,
                                ),
                                _buildDetailGridRow(
                                  'Scheduled Visit',
                                  '$expectedVisitDate at $expectedVisitTime',
                                  customValue: Text(
                                    '$expectedVisitDate at $expectedVisitTime',
                                    textAlign: TextAlign.right,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w800,
                                      color: Color(0xFF059669),
                                    ),
                                  ),
                                ),
                              ],
                              if (visitNotes.isNotEmpty) ...[
                                const Divider(
                                  color: Color(0xFFF1F5F9),
                                  height: 16,
                                ),
                                _buildDetailGridRow(
                                  'Visit Notes',
                                  visitNotes,
                                  customValue: Text(
                                    visitNotes,
                                    textAlign: TextAlign.right,
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF475569),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),

                        const SizedBox(height: 16),

                        // Section: Payment & Billing Card
                        _buildSectionCard(
                          title: 'Payment & Billing',
                          icon: Icons.payments_rounded,
                          child: Column(
                            children: [
                              StreamBuilder<DocumentSnapshot>(
                                stream: ticketEntryStream,
                                builder: (context, snapshot) {
                                  String paymentType = 'N/A';
                                  if (snapshot.hasData &&
                                      snapshot.data!.exists) {
                                    final data =
                                        snapshot.data!.data()
                                            as Map<String, dynamic>?;
                                    if (data != null) {
                                      paymentType = getField(data, [
                                        'PaymentType',
                                        'paymentType',
                                      ], 'N/A');
                                    }
                                  }
                                  return _buildDetailGridRow(
                                    'Payment Method',
                                    paymentType,
                                  );
                                },
                              ),
                              const Divider(
                                color: Color(0xFFF1F5F9),
                                height: 16,
                              ),
                              _buildDetailGridRow(
                                'Total Bill Amount',
                                '₹ ${customer.amount}',
                                customValue: Text(
                                  '₹ ${customer.amount}',
                                  textAlign: TextAlign.right,
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF10B981),
                                  ),
                                ),
                              ),
                              const Divider(
                                color: Color(0xFFF1F5F9),
                                height: 16,
                              ),
                              _buildDetailGridRow(
                                'Ticket Created',
                                '$dateString at $timeString',
                              ),
                            ],
                          ),
                        ),

                        const SizedBox(height: 20),

                        TicketRemindersSection.forCustomer(
                          customer: customer,
                          primaryColor: primaryColor,
                          isCancelled: isCanceled,
                          assignedEmployee: assignedEmployee,
                        ),

                        const SizedBox(height: 20),

                        _buildCustomerUploadedFilesSection(
                          context,
                          customer,
                          ticketEntryStream,
                          primaryColor,
                        ),

                        // Main Action Buttons Bar
                        StreamBuilder<DocumentSnapshot>(
                          stream: ticketEntryStream,
                          builder: (context, snapshot) {
                            final ticketData =
                                snapshot.data?.data()
                                    as Map<String, dynamic>? ??
                                {};
                            final engStatus =
                                (ticketData['engineerStatus'] ?? status)
                                    .toString()
                                    .toLowerCase()
                                    .trim();
                            final admStatus = (ticketData['adminStatus'] ?? '')
                                .toString()
                                .toLowerCase()
                                .trim();
                            final rawStatus = (ticketData['status'] ?? '')
                                .toString()
                                .toLowerCase()
                                .trim();
                            final cusStatus =
                                (ticketData['Customer_decision'] ??
                                        ticketData['customerStatus'] ??
                                        '')
                                    .toString()
                                    .toLowerCase()
                                    .trim();

                            final bool isTicketCanceled =
                                isCanceled ||
                                admStatus == 'canceled' ||
                                admStatus == 'cancelled' ||
                                rawStatus == 'canceled' ||
                                rawStatus == 'cancelled' ||
                                engStatus == 'canceled' ||
                                engStatus == 'cancelled' ||
                                cusStatus == 'canceled' ||
                                cusStatus == 'cancelled';

                            final bool isCompletedByEngineer =
                                isCompleted ||
                                engStatus == 'completed' ||
                                engStatus.contains('complete') ||
                                ticketData['completedAt'] != null;
                            final bool isOrderDelivered =
                                ticketData['orderDelivered'] == true ||
                                ticketData['isDelivered'] == true ||
                                admStatus == 'delivered';

                            if (isTicketCanceled) {
                              final cancelReason =
                                  (ticketData['cancellationReason'] ??
                                          ticketData['Reason_cancel'] ??
                                          ticketData['cancellation_reason'] ??
                                          ticketData['cancelReason'] ??
                                          'Cancelled by Admin')
                                      .toString();
                              final cancelledBy =
                                  (ticketData['cancelledByRole'] ?? 'Admin')
                                      .toString()
                                      .toUpperCase();
                              final cancelTimestamp =
                                  ticketData['cancelledAt'] as Timestamp? ??
                                  ticketData['updatedAt'] as Timestamp?;
                              final cancelDateStr = cancelTimestamp != null
                                  ? DateFormat(
                                      'dd MMM yyyy, hh:mm a',
                                    ).format(cancelTimestamp.toDate())
                                  : 'N/A';

                              return Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFEF2F2),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: const Color(0xFFFCA5A5),
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.all(6),
                                          decoration: const BoxDecoration(
                                            color: Color(0xFFEF4444),
                                            shape: BoxShape.circle,
                                          ),
                                          child: const Icon(
                                            Icons.cancel_rounded,
                                            size: 18,
                                            color: Colors.white,
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        const Expanded(
                                          child: Text(
                                            'THIS TICKET HAS BEEN CANCELLED',
                                            style: TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w900,
                                              color: Color(0xFF991B1B),
                                              letterSpacing: 0.2,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 12),
                                    _buildDetailGridRow(
                                      'Cancellation Reason',
                                      cancelReason,
                                    ),
                                    const Divider(
                                      color: Color(0xFFFEE2E2),
                                      height: 16,
                                    ),
                                    _buildDetailGridRow(
                                      'Cancelled By',
                                      cancelledBy,
                                    ),
                                    const Divider(
                                      color: Color(0xFFFEE2E2),
                                      height: 16,
                                    ),
                                    _buildDetailGridRow(
                                      'Cancelled At',
                                      cancelDateStr,
                                    ),
                                    const SizedBox(height: 10),
                                    Container(
                                      width: double.infinity,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 8,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFFEE2E2),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: const Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.lock_outline_rounded,
                                            size: 15,
                                            color: Color(0xFF991B1B),
                                          ),
                                          SizedBox(width: 6),
                                          Expanded(
                                            child: Text(
                                              'Terminal State: No reactivation or further edits permitted',
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w700,
                                                color: Color(0xFF991B1B),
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

                            return Column(
                              children: [
                                Builder(
                                  builder: (context) {
                                    final cRating =
                                        (ticketData['customerRating'] ??
                                                ticketData['rating'] as num?)
                                            ?.toDouble() ??
                                        customer.customerRating;
                                    final cFeedback =
                                        (ticketData['customerFeedback'] ??
                                                ticketData['ratingComment'] ??
                                                ticketData['comment'] ??
                                                customer.customerFeedback)
                                            .toString()
                                            .trim();
                                    final fStatus =
                                        (ticketData['feedbackStatus'] ??
                                                customer.feedbackStatus)
                                            .toString()
                                            .trim();
                                    final fTimestamp =
                                        ticketData['feedbackSubmittedAt']
                                            as Timestamp? ??
                                        ticketData['ratedAt'] as Timestamp? ??
                                        customer.feedbackSubmittedAt;

                                    if (cRating != null ||
                                        cFeedback.isNotEmpty ||
                                        fStatus.toLowerCase() == 'submitted') {
                                      return Padding(
                                        padding: const EdgeInsets.only(
                                          bottom: 14,
                                        ),
                                        child: _buildCustomerFeedbackCard(
                                          cRating ?? 5.0,
                                          cFeedback,
                                          fTimestamp,
                                          customer.customerName,
                                        ),
                                      );
                                    } else if (isCompletedByEngineer ||
                                        isOrderDelivered) {
                                      return Padding(
                                        padding: const EdgeInsets.only(
                                          bottom: 14,
                                        ),
                                        child: _buildFeedbackPendingNotice(),
                                      );
                                    }
                                    return const SizedBox.shrink();
                                  },
                                ),
                                if (isCompletedByEngineer)
                                  SizedBox(
                                    width: double.infinity,
                                    child: ElevatedButton.icon(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: isOrderDelivered
                                            ? const Color(0xFF059669)
                                            : const Color(0xFF10B981),
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 16,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            16,
                                          ),
                                        ),
                                        elevation: 0,
                                      ),
                                      onPressed: isOrderDelivered
                                          ? null
                                          : () async {
                                              try {
                                                final updateData = {
                                                  'orderDelivered': true,
                                                  'isDelivered': true,
                                                  'deliveredAt':
                                                      FieldValue.serverTimestamp(),
                                                  'adminStatus': 'Delivered',
                                                  'customerStatus': 'Delivered',
                                                  'engineerStatus': 'Completed',
                                                  'completionFeedbackNotificationSent':
                                                      true,
                                                  'lastUpdated':
                                                      FieldValue.serverTimestamp(),
                                                };

                                                await FirestoreService.instance
                                                    .collection(
                                                      'Admin_ticket_entry',
                                                    )
                                                    .doc(customer.bookingId)
                                                    .set(
                                                      updateData,
                                                      SetOptions(merge: true),
                                                    );

                                                try {
                                                  await FirestoreService
                                                      .instance
                                                      .collection(
                                                        'Raised_tickets',
                                                      )
                                                      .doc(customer.bookingId)
                                                      .set(
                                                        updateData,
                                                        SetOptions(merge: true),
                                                      );
                                                } catch (_) {}

                                                await NotificationService.sendNotificationToFirestore(
                                                  audience: 'customer',
                                                  customerName:
                                                      customer.customerName,
                                                  customerId:
                                                      customer.customerid,
                                                  type:
                                                      'ticket_completed_feedback',
                                                  bookingId: customer.bookingId,
                                                  title:
                                                      'Service Completed – Share Your Feedback',
                                                  body:
                                                      'Your service ticket ${customer.bookingId} has been completed successfully. Please share your rating and feedback about our service.',
                                                );

                                                if (context.mounted) {
                                                  ScaffoldMessenger.of(
                                                    context,
                                                  ).showSnackBar(
                                                    const SnackBar(
                                                      content: Text(
                                                        'Order marked as Delivered! Admin status updated to Delivered.',
                                                      ),
                                                      backgroundColor: Color(
                                                        0xFF10B981,
                                                      ),
                                                    ),
                                                  );
                                                }
                                              } catch (e) {
                                                if (context.mounted) {
                                                  ScaffoldMessenger.of(
                                                    context,
                                                  ).showSnackBar(
                                                    SnackBar(
                                                      content: Text(
                                                        'Failed to update status: $e',
                                                      ),
                                                      backgroundColor:
                                                          Colors.red,
                                                    ),
                                                  );
                                                }
                                              }
                                            },
                                      icon: Icon(
                                        isOrderDelivered
                                            ? Icons.verified_rounded
                                            : Icons.local_shipping_rounded,
                                        size: 20,
                                        color: Colors.white,
                                      ),
                                      label: Text(
                                        isOrderDelivered
                                            ? 'Order Delivered'
                                            : 'Order Delivered',
                                        style: const TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w800,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                  )
                                else
                                  Row(
                                    children: [
                                      Expanded(
                                        child: ElevatedButton.icon(
                                          onPressed: () {
                                            Navigator.push(
                                              context,
                                              MaterialPageRoute(
                                                builder: (context) =>
                                                    AdminGeoLocationScreen(
                                                      engineerId:
                                                          assignedEmployee !=
                                                              'Not Assigned'
                                                          ? assignedEmployee
                                                          : 'N/A',
                                                      engineerName:
                                                          assignedEmployee !=
                                                              'Not Assigned'
                                                          ? assignedEmployee
                                                          : 'N/A',
                                                      bookingDocId: docId,
                                                      customerLat: customerLat,
                                                      customerLng: customerLng,
                                                      customerAddress:
                                                          customer.address,
                                                      bookingId:
                                                          customer.bookingId,
                                                      customerName:
                                                          customer.customerName,
                                                      jobType: customer.jobType,
                                                      deviceType:
                                                          customer.deviceType,
                                                      deviceBrand:
                                                          customer.deviceBrand,
                                                      assignedEmployee:
                                                          assignedEmployee !=
                                                              'Not Assigned'
                                                          ? assignedEmployee
                                                          : null,
                                                      customerStatus:
                                                          displayStatus,
                                                    ),
                                              ),
                                            );
                                          },
                                          icon: const Icon(
                                            Icons.location_on_rounded,
                                            size: 18,
                                            color: Colors.white,
                                          ),
                                          label: const Text(
                                            'Customer Location',
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w800,
                                              color: Colors.white,
                                            ),
                                          ),
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: const Color(
                                              0xFFEF4444,
                                            ),
                                            padding: const EdgeInsets.symmetric(
                                              vertical: 16,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(16),
                                            ),
                                            elevation: 0,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: ElevatedButton.icon(
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: primaryColor,
                                            padding: const EdgeInsets.symmetric(
                                              vertical: 16,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(16),
                                            ),
                                            elevation: 0,
                                          ),
                                          onPressed: () {
                                            Navigator.pop(context);
                                            _navigateToAssignPage(customer);
                                          },
                                          icon: const Icon(
                                            Icons.person_add_rounded,
                                            size: 18,
                                            color: Colors.white,
                                          ),
                                          label: const Text(
                                            'Assign Ticket',
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w800,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                if (!isOrderDelivered) ...[
                                  const SizedBox(height: 12),
                                  SizedBox(
                                    width: double.infinity,
                                    child: OutlinedButton.icon(
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: const Color(
                                          0xFFEF4444,
                                        ),
                                        side: const BorderSide(
                                          color: Color(0xFFEF4444),
                                          width: 1.5,
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 14,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            16,
                                          ),
                                        ),
                                      ),
                                      onPressed: () {
                                        _showCancelTicketDialog(
                                          context,
                                          customer,
                                          assignedEmployee,
                                          ticketData,
                                        );
                                      },
                                      icon: const Icon(
                                        Icons.cancel_outlined,
                                        size: 18,
                                        color: Color(0xFFEF4444),
                                      ),
                                      label: const Text(
                                        'Cancel Ticket',
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w800,
                                          color: Color(0xFFEF4444),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            );
                          },
                        ),
                        const SizedBox(height: 16),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _showCancelTicketDialog(
    BuildContext parentContext,
    customer_var.Customer customer,
    String assignedEmployee,
    Map<String, dynamic> ticketData,
  ) async {
    final reasonController = TextEditingController();
    final formKey = GlobalKey<FormState>();
    bool isSubmitting = false;

    await showDialog<void>(
      context: parentContext,
      barrierDismissible: !isSubmitting,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
              titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 12),
              contentPadding: const EdgeInsets.symmetric(horizontal: 24),
              actionsPadding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              title: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEE2E2),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.warning_amber_rounded,
                      color: Color(0xFFEF4444),
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text(
                      'Cancel Service Ticket',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                  ),
                ],
              ),
              content: Form(
                key: formKey,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Column(
                          children: [
                            _buildDialogInfoRow(
                              'Ticket ID',
                              customer.bookingId,
                            ),
                            const Divider(color: Color(0xFFE2E8F0), height: 12),
                            _buildDialogInfoRow(
                              'Customer Name',
                              customer.customerName,
                            ),
                            const Divider(color: Color(0xFFE2E8F0), height: 12),
                            _buildDialogInfoRow(
                              'Assigned Engineer',
                              assignedEmployee.isNotEmpty &&
                                      assignedEmployee != 'Not Assigned'
                                  ? assignedEmployee
                                  : 'Not Assigned',
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'Cancellation Reason *',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF334155),
                        ),
                      ),
                      const SizedBox(height: 6),
                      TextFormField(
                        controller: reasonController,
                        maxLines: 3,
                        enabled: !isSubmitting,
                        decoration: InputDecoration(
                          hintText: 'Enter mandatory cancellation reason...',
                          hintStyle: const TextStyle(
                            fontSize: 13,
                            color: Color(0xFF94A3B8),
                          ),
                          filled: true,
                          fillColor: const Color(0xFFF8FAFC),
                          contentPadding: const EdgeInsets.all(12),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(
                              color: Color(0xFFCBD5E1),
                            ),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(
                              color: Color(0xFFCBD5E1),
                            ),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(
                              color: Color(0xFFEF4444),
                              width: 1.5,
                            ),
                          ),
                          errorBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: const BorderSide(
                              color: Color(0xFFEF4444),
                            ),
                          ),
                        ),
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return 'Please enter a cancellation reason';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFFBEB),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFFDE68A)),
                        ),
                        child: const Row(
                          children: [
                            Icon(
                              Icons.info_outline,
                              size: 14,
                              color: Color(0xFFD97706),
                            ),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Cancellation is permanent. Both customer and assigned engineer will be immediately notified.',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF92400E),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: isSubmitting
                      ? null
                      : () => Navigator.pop(dialogContext),
                  child: const Text(
                    'Go Back',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF64748B),
                    ),
                  ),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFEF4444),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    elevation: 0,
                  ),
                  onPressed: isSubmitting
                      ? null
                      : () async {
                          if (!formKey.currentState!.validate()) return;
                          setDialogState(() => isSubmitting = true);

                          final reason = reasonController.text.trim();
                          final adminUid =
                              FirebaseAuth.instance.currentUser?.uid ?? 'admin';
                          final bookingId = customer.bookingId.trim();

                          try {
                            // 1. Atomic Firestore check: Ensure ticket is not already cancelled
                            final ticketRef = FirestoreService.instance
                                .collection('Admin_ticket_entry')
                                .doc(bookingId);

                            final freshDoc = await ticketRef.get();
                            if (freshDoc.exists) {
                              final freshData = freshDoc.data() ?? {};
                              final existingStatus =
                                  (freshData['status'] ??
                                          freshData['adminStatus'] ??
                                          '')
                                      .toString()
                                      .toLowerCase();
                              if (existingStatus == 'cancelled' ||
                                  existingStatus == 'canceled') {
                                if (dialogContext.mounted)
                                  Navigator.pop(dialogContext);
                                if (parentContext.mounted) {
                                  ScaffoldMessenger.of(
                                    parentContext,
                                  ).showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'Ticket is already cancelled.',
                                      ),
                                      backgroundColor: Colors.orange,
                                    ),
                                  );
                                }
                                return;
                              }
                            }

                            // 2. Prepare cancellation payload
                            final cancelUpdate = {
                              'status': 'Cancelled',
                              'adminStatus': 'Cancelled',
                              'engineerStatus': 'Cancelled',
                              'customerStatus': 'Cancelled',
                              'cancellationReason': reason,
                              'cancelledBy': adminUid,
                              'cancelledByRole': 'admin',
                              'cancelledAt': FieldValue.serverTimestamp(),
                              'updatedAt': FieldValue.serverTimestamp(),
                              'lastUpdated': FieldValue.serverTimestamp(),
                            };

                            // 3. Update Admin_ticket_entry
                            await ticketRef.set(
                              cancelUpdate,
                              SetOptions(merge: true),
                            );

                            // 4. Update Raised_tickets if present
                            try {
                              await FirestoreService.instance
                                  .collection('Raised_tickets')
                                  .doc(bookingId)
                                  .set(cancelUpdate, SetOptions(merge: true));
                            } catch (_) {}

                            // 5. Send FCM push notification to Customer
                            final customerId =
                                (ticketData['id'] ??
                                        ticketData['customerId'] ??
                                        customer.customerid)
                                    .toString()
                                    .trim();
                            await NotificationService.sendNotificationToFirestore(
                              audience: 'customer',
                              customerId: customerId.isNotEmpty
                                  ? customerId
                                  : null,
                              customerName: customer.customerName,
                              bookingId: bookingId,
                              type: 'ticket_cancelled',
                              title: 'Service Ticket Cancelled',
                              body:
                                  'Your service ticket $bookingId has been cancelled by Admin. Reason: $reason',
                              additionalData: {
                                'role': 'customer',
                                'cancellationReason': reason,
                                'ticketId': bookingId,
                                'cancelledByRole': 'admin',
                              },
                            );

                            // 6. Send FCM push notification to Primary Assigned Engineer
                            final effectivePrimary =
                                (ticketData['assignedEmployee'] ??
                                        ticketData['assignedEngineer'] ??
                                        assignedEmployee)
                                    .toString()
                                    .trim();
                            if (effectivePrimary.isNotEmpty &&
                                effectivePrimary != 'Not Assigned' &&
                                effectivePrimary.toLowerCase() != 'null') {
                              await NotificationService.sendNotificationToFirestore(
                                audience: 'engineer',
                                engineerName: effectivePrimary,
                                bookingId: bookingId,
                                type: 'ticket_cancelled',
                                title: 'Assigned Ticket Cancelled',
                                body:
                                    'Ticket $bookingId assigned to you has been cancelled by Admin. Reason: $reason',
                                additionalData: {
                                  'role': 'engineer',
                                  'processed': false,
                                  'cancellationReason': reason,
                                  'ticketId': bookingId,
                                  'cancelledByRole': 'admin',
                                },
                              );
                            }

                            // 7. Send FCM push notification to Helper Engineers
                            final Set<String> notifiedEngineers = {
                              effectivePrimary.toLowerCase(),
                              'not assigned',
                              '',
                              'null',
                            };

                            final rawHelpers = ticketData['helpers'];
                            if (rawHelpers is List) {
                              for (var h in rawHelpers) {
                                final hStr = h.toString().trim();
                                if (hStr.isNotEmpty &&
                                    !notifiedEngineers.contains(
                                      hStr.toLowerCase(),
                                    )) {
                                  notifiedEngineers.add(hStr.toLowerCase());
                                  await NotificationService.sendNotificationToFirestore(
                                    audience: 'engineer',
                                    engineerName: hStr,
                                    bookingId: bookingId,
                                    type: 'ticket_cancelled',
                                    title: 'Assigned Ticket Cancelled',
                                    body:
                                        'Ticket $bookingId assigned to you has been cancelled by Admin. Reason: $reason',
                                    additionalData: {
                                      'role': 'engineer',
                                      'processed': false,
                                      'cancellationReason': reason,
                                      'ticketId': bookingId,
                                      'cancelledByRole': 'admin',
                                    },
                                  );
                                }
                              }
                            }

                            final singleHelper =
                                (ticketData['helperName'] ??
                                        ticketData['helper'] ??
                                        ticketData['Helper1'] ??
                                        '')
                                    .toString()
                                    .trim();
                            if (singleHelper.isNotEmpty &&
                                !notifiedEngineers.contains(
                                  singleHelper.toLowerCase(),
                                )) {
                              notifiedEngineers.add(singleHelper.toLowerCase());
                              await NotificationService.sendNotificationToFirestore(
                                audience: 'engineer',
                                engineerName: singleHelper,
                                bookingId: bookingId,
                                type: 'ticket_cancelled',
                                title: 'Assigned Ticket Cancelled',
                                body:
                                    'Ticket $bookingId assigned to you has been cancelled by Admin. Reason: $reason',
                                additionalData: {
                                  'role': 'engineer',
                                  'processed': false,
                                  'cancellationReason': reason,
                                  'ticketId': bookingId,
                                  'cancelledByRole': 'admin',
                                },
                              );
                            }

                            if (dialogContext.mounted)
                              Navigator.pop(dialogContext);
                            if (parentContext.mounted) {
                              Navigator.pop(
                                parentContext,
                              ); // Close ticket detail bottom sheet
                              ScaffoldMessenger.of(parentContext).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Ticket #$bookingId cancelled successfully.',
                                  ),
                                  backgroundColor: const Color(0xFFEF4444),
                                ),
                              );
                            }
                          } catch (e) {
                            if (dialogContext.mounted) {
                              setDialogState(() => isSubmitting = false);
                              ScaffoldMessenger.of(dialogContext).showSnackBar(
                                SnackBar(
                                  content: Text('Failed to cancel ticket: $e'),
                                  backgroundColor: Colors.red,
                                ),
                              );
                            }
                          }
                        },
                  child: isSubmitting
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text(
                          'Confirm Cancellation',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildDialogInfoRow(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            color: Color(0xFF64748B),
            fontWeight: FontWeight.w600,
          ),
        ),
        Text(
          value,
          style: const TextStyle(
            fontSize: 12,
            color: Color(0xFF0F172A),
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }

  Widget _buildSectionCard({
    required String title,
    required IconData icon,
    required Widget child,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Row(
              children: [
                Icon(icon, size: 18, color: Theme.of(context).primaryColor),
                const SizedBox(width: 8),
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF0F172A),
                    letterSpacing: -0.2,
                  ),
                ),
              ],
            ),
          ),
          const Divider(color: Color(0xFFF1F5F9), height: 1),
          Padding(padding: const EdgeInsets.all(16), child: child),
        ],
      ),
    );
  }

  Widget _buildCustomerFeedbackCard(
    double rating,
    String comment,
    Timestamp? submittedAt,
    String customerName,
  ) {
    final dateStr = submittedAt != null
        ? DateFormat('dd MMM yyyy, hh:mm a').format(submittedAt.toDate())
        : 'Recently Submitted';

    const ratingLabels = ['', 'Poor', 'Fair', 'Good', 'Very Good', 'Excellent'];
    final rounded = rating.round().clamp(1, 5);
    final label = ratingLabels[rounded];

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFFDE68A)),
        boxShadow: [
          BoxShadow(
            color: Colors.amber.withValues(alpha: 0.06),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: const BoxDecoration(
                  color: Color(0xFFF59E0B),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.star_rounded,
                  size: 16,
                  color: Colors.white,
                ),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'Customer Rating & Feedback',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF78350F),
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFFECFDF5),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFA7F3D0)),
                ),
                child: const Text(
                  'Verified Feedback',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF047857),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: List.generate(5, (index) {
                  return Icon(
                    index < rounded
                        ? Icons.star_rounded
                        : Icons.star_outline_rounded,
                    color: const Color(0xFFF59E0B),
                    size: 20,
                  );
                }),
              ),
              const SizedBox(width: 8),
              Text(
                '${rating.toStringAsFixed(1)} / 5.0 ($label)',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFFB45309),
                ),
              ),
            ],
          ),
          if (comment.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: Text(
                '"$comment"',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontStyle: FontStyle.italic,
                  color: Color(0xFF451A03),
                  height: 1.35,
                ),
              ),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Text(
                'Submitted by $customerName',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: Color(0xFF92400E),
                ),
              ),
              const Spacer(),
              Text(
                dateStr,
                style: const TextStyle(fontSize: 11, color: Color(0xFFB45309)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildFeedbackPendingNotice() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFFDE68A)),
      ),
      child: const Row(
        children: [
          Icon(Icons.rate_review_outlined, size: 16, color: Color(0xFFD97706)),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'Awaiting Customer Rating & Feedback (notification sent)',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: Color(0xFF92400E),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDetailGridRow(
    String label,
    String value, {
    bool isHighlight = false,
    bool isFullWidth = false,
    Widget? customValue,
  }) {
    if (isFullWidth) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              color: Color(0xFF64748B),
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          customValue ??
              Text(
                value,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: isHighlight ? FontWeight.w800 : FontWeight.w600,
                  color: isHighlight
                      ? Theme.of(context).primaryColor
                      : const Color(0xFF0F172A),
                  height: 1.4,
                ),
              ),
        ],
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 125,
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 13,
              color: Color(0xFF64748B),
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child:
              customValue ??
              Text(
                value,
                textAlign: TextAlign.right,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: isHighlight ? FontWeight.w800 : FontWeight.w600,
                  color: isHighlight
                      ? Theme.of(context).primaryColor
                      : const Color(0xFF0F172A),
                  height: 1.35,
                ),
              ),
        ),
      ],
    );
  }

  // Custom method for Job Type row with special handling
  Widget _buildJobTypeRow(
    String jobType,
    double Function(double) getProportionalSize,
  ) {
    // Handle "Service" and "N/A" values specifically
    String displayValue;
    TextStyle? valueStyle;

    if (jobType.toLowerCase() == 'service') {
      displayValue = 'Service';
      valueStyle = TextStyle(
        color: Colors.blue,
        fontSize: getProportionalSize(14),
        fontWeight: FontWeight.bold,
      );
    } else if (jobType.toLowerCase() == 'n/a' || jobType.isEmpty) {
      displayValue = 'N/A';
      valueStyle = TextStyle(
        color: Colors.grey,
        fontSize: getProportionalSize(14),
        fontStyle: FontStyle.italic,
      );
    } else {
      displayValue = jobType;
      valueStyle = TextStyle(
        color: Colors.black,
        fontSize: getProportionalSize(14),
        fontFamily: 'Arial',
      );
    }

    return Padding(
      padding: EdgeInsets.symmetric(vertical: getProportionalSize(4)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: getProportionalSize(100),
            child: Text(
              'Job Type',
              style: TextStyle(
                color: Colors.black.withValues(alpha: 0.5),
                fontSize: getProportionalSize(14),
                fontFamily: 'Arial',
              ),
            ),
          ),
          Text(': ', style: TextStyle(fontSize: getProportionalSize(14))),
          Expanded(child: Text(displayValue, style: valueStyle)),
        ],
      ),
    );
  }

  // Helper method to build helpers table with S.No
  Widget _buildHelpersTable(
    List<Map<String, String>> helperPairs,
    double Function(double) getProportionalSize,
  ) {
    return Column(
      children: [
        // Table Header
        Container(
          decoration: BoxDecoration(
            color: const Color(0xFF0B3470).withValues(alpha: 0.1),
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(getProportionalSize(8)),
              topRight: Radius.circular(getProportionalSize(8)),
            ),
            border: Border.all(
              color: const Color(0xFF0B3470).withValues(alpha: 0.3),
              width: 1,
            ),
          ),
          child: Row(
            children: [
              // S.No Column Header
              Container(
                width: getProportionalSize(60),
                padding: EdgeInsets.symmetric(
                  horizontal: getProportionalSize(8),
                  vertical: getProportionalSize(10),
                ),
                decoration: BoxDecoration(
                  border: Border(
                    right: BorderSide(
                      color: const Color(0xFF0B3470).withValues(alpha: 0.3),
                      width: 1,
                    ),
                  ),
                ),
                child: Text(
                  'S.No',
                  style: TextStyle(
                    fontSize: getProportionalSize(14),
                    fontWeight: FontWeight.bold,
                    color: const Color(0xFF0B3470),
                    letterSpacing: 0.5,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
              // Helper Column Header
              Expanded(
                flex: 2,
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: getProportionalSize(12),
                    vertical: getProportionalSize(10),
                  ),
                  decoration: BoxDecoration(
                    border: Border(
                      right: BorderSide(
                        color: const Color(0xFF0B3470).withValues(alpha: 0.3),
                        width: 1,
                      ),
                    ),
                  ),
                  child: Text(
                    'HELPER',
                    style: TextStyle(
                      fontSize: getProportionalSize(14),
                      fontWeight: FontWeight.bold,
                      color: const Color(0xFF0B3470),
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
              ),
              // Reason Column Header
              Expanded(
                flex: 3,
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: getProportionalSize(12),
                    vertical: getProportionalSize(10),
                  ),
                  child: Text(
                    'REASON',
                    style: TextStyle(
                      fontSize: getProportionalSize(14),
                      fontWeight: FontWeight.bold,
                      color: const Color(0xFF0B3470),
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        // Table Rows
        ...helperPairs.asMap().entries.map((entry) {
          final index = entry.key;
          final pair = entry.value;
          final isLast = index == helperPairs.length - 1;
          final serialNumber = index + 1;

          return Container(
            decoration: BoxDecoration(
              border: Border.all(
                color: const Color(0xFF0B3470).withValues(alpha: 0.2),
                width: 1,
              ),
              borderRadius: isLast
                  ? BorderRadius.only(
                      bottomLeft: Radius.circular(getProportionalSize(8)),
                      bottomRight: Radius.circular(getProportionalSize(8)),
                    )
                  : null,
            ),
            child: Row(
              children: [
                // S.No Cell
                Container(
                  width: getProportionalSize(60),
                  padding: EdgeInsets.symmetric(
                    horizontal: getProportionalSize(8),
                    vertical: getProportionalSize(10),
                  ),
                  decoration: BoxDecoration(
                    border: Border(
                      right: BorderSide(
                        color: const Color(0xFF0B3470).withValues(alpha: 0.2),
                        width: 1,
                      ),
                    ),
                    color: index.isEven ? Colors.white : Colors.grey[50],
                  ),
                  child: Text(
                    serialNumber.toString(),
                    style: TextStyle(
                      fontSize: getProportionalSize(14),
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF0B3470),
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
                // Helper Cell
                Expanded(
                  flex: 2,
                  child: Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: getProportionalSize(12),
                      vertical: getProportionalSize(10),
                    ),
                    decoration: BoxDecoration(
                      border: Border(
                        right: BorderSide(
                          color: const Color(0xFF0B3470).withValues(alpha: 0.2),
                          width: 1,
                        ),
                      ),
                      color: index.isEven ? Colors.white : Colors.grey[50],
                    ),
                    child: Text(
                      pair['helperName'] ?? 'Unknown Helper',
                      style: TextStyle(
                        fontSize: getProportionalSize(14),
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF0B3470),
                      ),
                    ),
                  ),
                ),
                // Reason Cell
                Expanded(
                  flex: 3,
                  child: Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: getProportionalSize(12),
                      vertical: getProportionalSize(10),
                    ),
                    color: index.isEven ? Colors.white : Colors.grey[50],
                    child: Text(
                      pair['reason'] ?? '—',
                      style: TextStyle(
                        fontSize: getProportionalSize(14),
                        color: Colors.black87,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  // Helper method to extract and pair helper-reason data from document
  List<Map<String, String>> _extractHelperPairs(Map<String, dynamic> data) {
    final List<Map<String, String>> pairs = [];

    // Regular expression to match Helper1, Helper2, etc.
    final helperRegex = RegExp(r'^Helper(\d+)$');

    // Find all helper keys and sort them numerically
    final helperKeys =
        data.keys.where((key) => helperRegex.hasMatch(key)).toList()
          ..sort((a, b) {
            final aMatch = helperRegex.firstMatch(a);
            final bMatch = helperRegex.firstMatch(b);
            final aIndex = int.tryParse(aMatch?.group(1) ?? '0') ?? 0;
            final bIndex = int.tryParse(bMatch?.group(1) ?? '0') ?? 0;
            return aIndex.compareTo(bIndex);
          });

    // Pair each helper with its corresponding reason
    for (final helperKey in helperKeys) {
      final match = helperRegex.firstMatch(helperKey);
      if (match != null) {
        final index = match.group(1);
        final reasonKey = 'Helper${index}_Reason';

        final helperName = data[helperKey]?.toString() ?? 'Unknown Helper';
        final reason = data[reasonKey]?.toString() ?? '—';

        pairs.add({'helperName': helperName, 'reason': reason});
      }
    }

    return pairs;
  }

  Widget _ticketDetailRow(
    String label,
    String value,
    double Function(double) getProportionalSize, {
    TextStyle? valueStyle,
  }) {
    return Padding(
      padding: EdgeInsets.symmetric(vertical: getProportionalSize(4)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: getProportionalSize(100),
            child: Text(
              label,
              style: TextStyle(
                color: Colors.black.withValues(alpha: 0.5),
                fontSize: getProportionalSize(14),
                fontFamily: 'Arial',
              ),
            ),
          ),
          Text(': ', style: TextStyle(fontSize: getProportionalSize(14))),
          Expanded(
            child: Text(
              value,
              style:
                  valueStyle ??
                  TextStyle(
                    color: Colors.black,
                    fontSize: getProportionalSize(14),
                    fontFamily: 'Arial',
                  ),
            ),
          ),
        ],
      ),
    );
  }

  // Helper method to get color for payment type
  Color _getPaymentTypeColor(String paymentType) {
    switch (paymentType.toLowerCase()) {
      case 'paid':
        return Colors.green;
      case 'pending':
        return Colors.orange;
      case 'cash':
        return Colors.blue;
      case 'online':
        return Colors.purple;
      case 'card':
        return Colors.teal;
      default:
        return Colors.black;
    }
  }

  Color getStatusColor(String status) {
    final statusLower = status.toLowerCase().trim();
    if (statusLower == 'assigned' ||
        statusLower == 'completed' ||
        statusLower == 'complete' ||
        statusLower == 'delivered') {
      return Colors.green;
    }
    if (statusLower == 'not assigned' || statusLower == 'not assinged') {
      return Colors.red;
    }
    if (statusLower.contains('approval')) {
      return Colors.purple;
    }
    if (statusLower.contains('spare')) {
      return Colors.amber;
    }
    if (statusLower.contains('observation')) {
      return Colors.cyan;
    }
    if (statusLower == 'canceled' ||
        statusLower == 'cancelled' ||
        statusLower.contains('cancel')) {
      return Colors.grey;
    }
    if (statusLower.contains('appointment')) {
      return Colors.pink;
    }
    if (statusLower == 'open' ||
        statusLower == 'pending' ||
        statusLower.contains('progress')) {
      return Colors.orange;
    }
    return Colors.blueGrey;
  }

  void _navigateToAssignPage(customer_var.Customer customer) {
    final isDelivery =
        customer.jobType.toLowerCase().trim() == 'delivery' ||
        customer.bookingId.toUpperCase().startsWith('D');
    if (isDelivery) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => AssigndeliveryCustomerPage(customer: customer),
        ),
      );
    } else {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (context) => AssignEngineerPage(customer: customer),
        ),
      );
    }
  }
}
