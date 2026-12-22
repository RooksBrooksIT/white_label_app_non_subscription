import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:subscription_rooks_app/frontend/screens/reminders/create_edit_reminder_screen.dart';
import 'package:subscription_rooks_app/frontend/screens/reminders/reminder_access_gate.dart';
import 'package:subscription_rooks_app/frontend/screens/reminders/reminder_detail_screen.dart';
import 'package:subscription_rooks_app/models/reminder_model.dart';
import 'package:subscription_rooks_app/services/reminder_service.dart';
import 'package:subscription_rooks_app/services/theme_service.dart';
import 'package:subscription_rooks_app/widgets/compact_pagination_bar.dart';

enum _ReminderSortOption {
  dueDateAsc,
  dueDateDesc,
  nextScheduleAsc,
  updatedDesc,
  titleAsc,
}

enum ReminderDashboardTab { upcoming, rescheduled, completed }

class ReminderPaginationSlice {
  final int currentPage;
  final int totalPages;
  final int startIndex;
  final int endIndex;

  const ReminderPaginationSlice({
    required this.currentPage,
    required this.totalPages,
    required this.startIndex,
    required this.endIndex,
  });
}

ReminderPaginationSlice computeReminderPagination({
  required int totalCount,
  required int requestedPage,
  int pageSize = 10,
}) {
  final safeSize = pageSize < 1 ? 10 : pageSize;
  final totalPages = totalCount <= 0 ? 1 : (totalCount / safeSize).ceil();
  final currentPage = requestedPage.clamp(1, totalPages);
  final startIndex = totalCount <= 0 ? 0 : (currentPage - 1) * safeSize;
  final endIndex = totalCount <= 0
      ? 0
      : (startIndex + safeSize).clamp(0, totalCount);
  return ReminderPaginationSlice(
    currentPage: currentPage,
    totalPages: totalPages,
    startIndex: startIndex,
    endIndex: endIndex,
  );
}

/// Returns true when [r] was rescheduled from Reminder Details.
bool isRescheduledReminder(ReminderRecord r) {
  if (r.rawStatus.trim().toLowerCase() == 'rescheduled') return true;
  if (r.reminderSchedules.any(
    (s) => s.label.trim().toLowerCase().contains('rescheduled'),
  )) {
    return true;
  }
  if (r.notes.toLowerCase().contains('[rescheduled ')) {
    return true;
  }
  return false;
}

/// Returns true when [r] is active/non-terminal and its renewal/expiry [dueDate]
/// falls within one calendar month from [now] (inclusive of today).
bool isRenewalDueWithinOneMonth(ReminderRecord r, {DateTime? now}) {
  final parsedRaw = ReminderStatusExt.fromWire(r.rawStatus);
  if (parsedRaw.isTerminal) return false;

  final refNow = now ?? DateTime.now();
  final todayStart = DateTime(refNow.year, refNow.month, refNow.day);
  final nextMonth = refNow.month == 12 ? 1 : refNow.month + 1;
  final nextMonthYear = refNow.month == 12 ? refNow.year + 1 : refNow.year;
  final daysInNextMonth = DateTime(nextMonthYear, nextMonth + 1, 0).day;
  final clampedDay =
      refNow.day > daysInNextMonth ? daysInNextMonth : refNow.day;
  final oneMonthLaterDay = DateTime(nextMonthYear, nextMonth, clampedDay);
  final dueDay = DateTime(r.dueDate.year, r.dueDate.month, r.dueDate.day);

  return !dueDay.isBefore(todayStart) && !dueDay.isAfter(oneMonthLaterDay);
}

/// Classifies whether [r] belongs to the requested dashboard [tab] based on
/// its actual status and due/notification schedule.
bool matchesReminderDashboardTab(
  ReminderRecord r,
  ReminderDashboardTab tab, {
  DateTime? now,
}) {
  final refNow = now ?? DateTime.now();
  final parsedRaw = ReminderStatusExt.fromWire(r.rawStatus);

  final dueNotExpired = !refNow.isAfter(endOfLocalCalendarDay(r.dueDate));
  final hasFuturePendingAlert = r.reminderSchedules.any(
    (s) => s.status == 'pending' && !s.scheduledAt.isBefore(refNow),
  );
  final isUpcoming = !parsedRaw.isTerminal && (dueNotExpired || hasFuturePendingAlert);
  final isRescheduled = isRescheduledReminder(r);

  switch (tab) {
    case ReminderDashboardTab.upcoming:
      return isUpcoming && !isRescheduled;
    case ReminderDashboardTab.rescheduled:
      return isUpcoming && isRescheduled;
    case ReminderDashboardTab.completed:
      return !isUpcoming;
  }
}

class ReminderDashboardScreen extends StatelessWidget {
  const ReminderDashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ReminderAccessGate(
      title: 'Reminders',
      builder: (context, access, tenantId) {
        return _ReminderDashboardContent(access: access, tenantId: tenantId);
      },
    );
  }
}

class _ReminderDashboardContent extends StatefulWidget {
  final RemindersAccessResult access;
  final String tenantId;

  const _ReminderDashboardContent({
    required this.access,
    required this.tenantId,
  });

  @override
  State<_ReminderDashboardContent> createState() =>
      _ReminderDashboardContentState();
}

class _ReminderDashboardContentState extends State<_ReminderDashboardContent>
    with SingleTickerProviderStateMixin {
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  late final TabController _tabController;
  ReminderDashboardTab _activeTab = ReminderDashboardTab.upcoming;

  String _searchQuery = '';
  String _customerTypeFilter = 'all'; // 'all' | 'amc' | 'normal'
  String? _selectedCustomerId;
  String? _selectedMainCategory;
  String? _selectedSubcategory;
  ReminderStatus? _selectedStatus;
  DateTimeRange? _dateRangeFilter;
  _ReminderSortOption _sortOption = _ReminderSortOption.dueDateAsc;
  bool _showFilters = false;

  int _currentPage = 1;
  static const int _pageSize = 10;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _tabController.addListener(_onTabChanged);
  }

  ReminderDashboardTab _tabFromIndex(int index) {
    switch (index) {
      case 0:
        return ReminderDashboardTab.upcoming;
      case 1:
        return ReminderDashboardTab.rescheduled;
      default:
        return ReminderDashboardTab.completed;
    }
  }

  void _onTabChanged() {
    if (_tabController.indexIsChanging) return;
    final nextTab = _tabFromIndex(_tabController.index);
    if (nextTab != _activeTab) {
      setState(() {
        _activeTab = nextTab;
        _selectedStatus = null;
        _currentPage = 1;
      });
    }
  }

  @override
  void dispose() {
    _tabController.removeListener(_onTabChanged);
    _tabController.dispose();
    _scrollController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _goToPage(int targetPage) {
    setState(() => _currentPage = targetPage);
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
  }

  List<ReminderRecord> _applyFiltersAndSort(List<ReminderRecord> all) {
    final now = DateTime.now();
    final filtered = all.where((r) {
      if (!matchesReminderDashboardTab(r, _activeTab, now: now)) {
        return false;
      }
      if (_customerTypeFilter != 'all' &&
          r.customerType != _customerTypeFilter) {
        return false;
      }
      if (_selectedCustomerId != null &&
          _selectedCustomerId!.isNotEmpty &&
          r.customerId != _selectedCustomerId &&
          r.customerName != _selectedCustomerId) {
        return false;
      }
      if (_selectedMainCategory != null &&
          r.mainCategory != _selectedMainCategory) {
        return false;
      }
      if (_selectedSubcategory != null &&
          r.subcategory != _selectedSubcategory) {
        return false;
      }
      if (_selectedStatus != null && r.effectiveStatus != _selectedStatus) {
        return false;
      }
      if (_dateRangeFilter != null) {
        final start = DateTime(
          _dateRangeFilter!.start.year,
          _dateRangeFilter!.start.month,
          _dateRangeFilter!.start.day,
        );
        final end = DateTime(
          _dateRangeFilter!.end.year,
          _dateRangeFilter!.end.month,
          _dateRangeFilter!.end.day,
          23,
          59,
          59,
        );
        if (r.dueDate.isBefore(start) || r.dueDate.isAfter(end)) {
          return false;
        }
      }
      if (_searchQuery.isNotEmpty) {
        final q = _searchQuery.toLowerCase();
        final match = r.reminderTitle.toLowerCase().contains(q) ||
            r.customerName.toLowerCase().contains(q) ||
            r.itemName.toLowerCase().contains(q) ||
            r.subcategory.toLowerCase().contains(q) ||
            r.mainCategoryLabel.toLowerCase().contains(q) ||
            r.referenceId.toLowerCase().contains(q) ||
            r.linkedBarcode.toLowerCase().contains(q);
        if (!match) return false;
      }
      return true;
    }).toList();

    filtered.sort((a, b) {
      switch (_sortOption) {
        case _ReminderSortOption.dueDateAsc:
          return a.dueDate.compareTo(b.dueDate);
        case _ReminderSortOption.dueDateDesc:
          return b.dueDate.compareTo(a.dueDate);
        case _ReminderSortOption.nextScheduleAsc:
          final aNext = a.nextPendingScheduleAt;
          final bNext = b.nextPendingScheduleAt;
          if (aNext == null && bNext == null) return a.dueDate.compareTo(b.dueDate);
          if (aNext == null) return 1;
          if (bNext == null) return -1;
          return aNext.compareTo(bNext);
        case _ReminderSortOption.updatedDesc:
          final aUpd = a.updatedAt ?? a.dueDate;
          final bUpd = b.updatedAt ?? b.dueDate;
          return bUpd.compareTo(aUpd);
        case _ReminderSortOption.titleAsc:
          return a.reminderTitle.toLowerCase().compareTo(
            b.reminderTitle.toLowerCase(),
          );
      }
    });

    return filtered;
  }

  void _clearAllFilters() {
    _searchController.clear();
    setState(() {
      _searchQuery = '';
      _customerTypeFilter = 'all';
      _selectedCustomerId = null;
      _selectedMainCategory = null;
      _selectedSubcategory = null;
      _selectedStatus = null;
      _dateRangeFilter = null;
      _currentPage = 1;
    });
  }

  Future<void> _pickDateRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
      initialDateRange:
          _dateRangeFilter ??
          DateTimeRange(
            start: now,
            end: now.add(const Duration(days: 90)),
          ),
    );
    if (picked != null && mounted) {
      setState(() {
        _dateRangeFilter = picked;
        _currentPage = 1;
      });
    }
  }

  void _openCreate() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const CreateEditReminderScreen()),
    );
  }

  void _openDetail(ReminderRecord r) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ReminderDetailScreen(reminderId: r.id),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final primaryColor = ThemeService.instance.primaryColor;
    final secondaryColor = ThemeService.instance.secondaryColor;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        leading: Padding(
          padding: const EdgeInsets.all(8),
          child: CircleAvatar(
            backgroundColor: Colors.white,
            child: IconButton(
              padding: EdgeInsets.zero,
              icon: const Icon(
                Icons.arrow_back_rounded,
                color: Color(0xFF0F172A),
                size: 19,
              ),
              onPressed: () => Navigator.pop(context),
            ),
          ),
        ),
        title: const Text(
          'Reminder Dashboard',
          style: TextStyle(
            color: Color(0xFF0F172A),
            fontWeight: FontWeight.w800,
            fontSize: 18,
            letterSpacing: -0.3,
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openCreate,
        backgroundColor: primaryColor,
        icon: const Icon(Icons.add_alarm_rounded, color: Colors.white),
        label: const Text(
          'Create Reminder',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
        ),
      ),
      body: SafeArea(
        top: false,
        child: StreamBuilder<List<ReminderRecord>>(
          stream: ReminderService.instance.streamReminders(
            tenantId: widget.tenantId,
          ),
          builder: (context, snapshot) {
            final all = snapshot.data ?? const <ReminderRecord>[];

            final customerMap = <String, String>{};
            for (final r in all) {
              if (r.customerName.isNotEmpty) {
                final key = r.customerId.isNotEmpty
                    ? r.customerId
                    : r.customerName;
                customerMap[key] =
                    '${r.customerName} (${r.isAmcCustomer ? 'AMC' : 'Normal'})';
              }
            }

            final now = DateTime.now();
            final upcomingCount = all
                .where(
                  (r) => matchesReminderDashboardTab(
                    r,
                    ReminderDashboardTab.upcoming,
                    now: now,
                  ),
                )
                .length;
            final rescheduledCount = all
                .where(
                  (r) => matchesReminderDashboardTab(
                    r,
                    ReminderDashboardTab.rescheduled,
                    now: now,
                  ),
                )
                .length;
            final completedCount = all
                .where(
                  (r) => matchesReminderDashboardTab(
                    r,
                    ReminderDashboardTab.completed,
                    now: now,
                  ),
                )
                .length;
            final filtered = _applyFiltersAndSort(all);
            final pagination = computeReminderPagination(
              totalCount: filtered.length,
              requestedPage: _currentPage,
              pageSize: _pageSize,
            );
            final totalPages = pagination.totalPages;
            final safePage = pagination.currentPage;
            final startIndex = pagination.startIndex;
            final endIndex = pagination.endIndex;
            final pageItems = filtered.isEmpty
                ? const <ReminderRecord>[]
                : filtered.sublist(startIndex, endIndex);

            final hasActiveFilters = _searchQuery.isNotEmpty ||
                _customerTypeFilter != 'all' ||
                _selectedCustomerId != null ||
                _selectedMainCategory != null ||
                _selectedSubcategory != null ||
                _selectedStatus != null ||
                _dateRangeFilter != null;

            return CustomScrollView(
              controller: _scrollController,
              physics: const BouncingScrollPhysics(),
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Org Notification Email Banner
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [primaryColor, secondaryColor],
                            ),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.mark_email_read_outlined,
                                color: Colors.white,
                                size: 20,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  widget.access.organizationEmail?.isNotEmpty ==
                                          true
                                      ? 'Organization Alerts Email: ${widget.access.organizationEmail}'
                                      : 'In-App & Organization Email Notifications Active',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Text(
                                  widget.access.planName ?? 'Active',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),

                        // Dedicated Upcoming, Rescheduled & Completed Status Tabs
                        _buildStatusTabs(
                          primaryColor,
                          upcomingCount: upcomingCount,
                          rescheduledCount: rescheduledCount,
                          completedCount: completedCount,
                        ),
                        const SizedBox(height: 10),

                        // Search, Sort & Filter Toggle Row
                        _buildSearchAndFilterPanel(
                          primaryColor: primaryColor,
                          customerMap: customerMap,
                          hasActiveFilters: hasActiveFilters,
                        ),
                      ],
                    ),
                  ),
                ),

                if (snapshot.connectionState == ConnectionState.waiting &&
                    all.isEmpty)
                  SliverFillRemaining(
                    child: Center(
                      child: CircularProgressIndicator(color: primaryColor),
                    ),
                  )
                else if (filtered.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 16,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _activeTab == ReminderDashboardTab.completed
                                  ? Icons.task_alt_rounded
                                  : (_activeTab ==
                                            ReminderDashboardTab.rescheduled
                                        ? Icons.event_repeat_rounded
                                        : Icons.notifications_none_rounded),
                              size: 52,
                              color: const Color(0xFF94A3B8),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              hasActiveFilters
                                  ? 'No reminders match your filters'
                                  : (_activeTab ==
                                            ReminderDashboardTab.completed
                                        ? 'No completed reminders yet'
                                        : (_activeTab ==
                                                  ReminderDashboardTab
                                                      .rescheduled
                                              ? 'No rescheduled reminders'
                                              : 'No upcoming reminders scheduled')),
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              hasActiveFilters
                                  ? 'Try adjusting your search or filter criteria.'
                                  : (_activeTab ==
                                            ReminderDashboardTab.completed
                                        ? 'Reminders marked as completed will appear here.'
                                        : (_activeTab ==
                                                  ReminderDashboardTab
                                                      .rescheduled
                                              ? 'Reminders rescheduled from Reminder Details will appear here.'
                                              : 'Tap "Create Reminder" to schedule software, AMC, service, license, certificate, or maintenance alerts.')),
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 13,
                                color: Color(0xFF64748B),
                              ),
                            ),
                            if (hasActiveFilters) ...[
                              const SizedBox(height: 14),
                              OutlinedButton(
                                onPressed: _clearAllFilters,
                                child: const Text('Clear Filters'),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  )
                else ...[
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      child: Row(
                        children: [
                          Text(
                            'Showing ${startIndex + 1}–$endIndex of ${filtered.length} reminders',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF64748B),
                            ),
                          ),
                          const Spacer(),
                          DropdownButton<_ReminderSortOption>(
                            value: _sortOption,
                            underline: const SizedBox.shrink(),
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF334155),
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: _ReminderSortOption.dueDateAsc,
                                child: Text('Sort: Due Date (Soonest)'),
                              ),
                              DropdownMenuItem(
                                value: _ReminderSortOption.dueDateDesc,
                                child: Text('Sort: Due Date (Latest)'),
                              ),
                              DropdownMenuItem(
                                value: _ReminderSortOption.nextScheduleAsc,
                                child: Text('Sort: Next Alert'),
                              ),
                              DropdownMenuItem(
                                value: _ReminderSortOption.updatedDesc,
                                child: Text('Sort: Recently Updated'),
                              ),
                              DropdownMenuItem(
                                value: _ReminderSortOption.titleAsc,
                                child: Text('Sort: Title A–Z'),
                              ),
                            ],
                            onChanged: (val) {
                              if (val != null) {
                                setState(() {
                                  _sortOption = val;
                                  _currentPage = 1;
                                });
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                  ),

                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
                    sliver: SliverList.builder(
                      itemCount: pageItems.length,
                      itemBuilder: (ctx, i) {
                        final reminder = pageItems[i];
                        return _ReminderListCard(
                          reminder: reminder,
                          primaryColor: primaryColor,
                          onTap: () => _openDetail(reminder),
                          onEdit: () => _openEdit(reminder),
                        );
                      },
                    ),
                  ),

                  // Pagination Controls
                  if (totalPages > 1)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(0, 4, 0, 96),
                        child: CompactPaginationBar(
                          currentPage: safePage,
                          totalPages: totalPages,
                          startIndex: startIndex,
                          endIndex: endIndex,
                          totalCount: filtered.length,
                          itemLabel: 'reminders',
                          primaryColor: primaryColor,
                          onPageChanged: _goToPage,
                        ),
                      ),
                    )
                  else
                    const SliverToBoxAdapter(child: SizedBox(height: 92)),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  void _openEdit(ReminderRecord r) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CreateEditReminderScreen(existingReminder: r),
      ),
    );
  }

  Widget _buildStatusTabs(
    Color primaryColor, {
    required int upcomingCount,
    required int rescheduledCount,
    required int completedCount,
  }) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: TabBar(
        controller: _tabController,
        labelPadding: const EdgeInsets.symmetric(horizontal: 4),
        onTap: (index) {
          final nextTab = _tabFromIndex(index);
          if (nextTab != _activeTab) {
            setState(() {
              _activeTab = nextTab;
              _selectedStatus = null;
              _currentPage = 1;
            });
          }
        },
        indicator: BoxDecoration(
          color: primaryColor,
          borderRadius: BorderRadius.circular(10),
        ),
        indicatorSize: TabBarIndicatorSize.tab,
        dividerColor: Colors.transparent,
        labelColor: Colors.white,
        unselectedLabelColor: const Color(0xFF475569),
        labelStyle: const TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
        ),
        unselectedLabelStyle: const TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
        ),
        tabs: [
          Tab(
            height: 40,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.schedule_rounded, size: 15),
                  const SizedBox(width: 4),
                  Text('Upcoming ($upcomingCount)'),
                ],
              ),
            ),
          ),
          Tab(
            height: 40,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.event_repeat_rounded, size: 15),
                  const SizedBox(width: 4),
                  Text('Rescheduled ($rescheduledCount)'),
                ],
              ),
            ),
          ),
          Tab(
            height: 40,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.check_circle_outline_rounded, size: 15),
                  const SizedBox(width: 4),
                  Text('Completed ($completedCount)'),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchAndFilterPanel({
    required Color primaryColor,
    required Map<String, String> customerMap,
    required bool hasActiveFilters,
  }) {
    final selectedCatMeta = ReminderCategoryCatalog.byKey(_selectedMainCategory);
    final hasExtraFilters = _customerTypeFilter != 'all' ||
        _selectedCustomerId != null ||
        _selectedMainCategory != null ||
        _selectedSubcategory != null ||
        _selectedStatus != null ||
        _dateRangeFilter != null;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchController,
                  onChanged: (v) => setState(() {
                    _searchQuery = v.trim();
                    _currentPage = 1;
                  }),
                  decoration: InputDecoration(
                    hintText: 'Search title, customer, item, ref...',
                    hintStyle: const TextStyle(
                      color: Color(0xFF94A3B8),
                      fontSize: 13,
                    ),
                    prefixIcon: Icon(
                      Icons.search_rounded,
                      color: primaryColor,
                      size: 20,
                    ),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.close_rounded, size: 18),
                            onPressed: () {
                              _searchController.clear();
                              setState(() {
                                _searchQuery = '';
                                _currentPage = 1;
                              });
                            },
                          )
                        : null,
                    isDense: true,
                    filled: true,
                    fillColor: const Color(0xFFF8FAFC),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 11,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: () => setState(() => _showFilters = !_showFilters),
                icon: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Icon(
                      _showFilters
                          ? Icons.filter_alt_off_rounded
                          : Icons.tune_rounded,
                      size: 18,
                      color: primaryColor,
                    ),
                    if (hasExtraFilters && !_showFilters)
                      Positioned(
                        right: -2,
                        top: -2,
                        child: Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: primaryColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                  ],
                ),
                label: Text(
                  _showFilters ? 'Hide' : 'Filters',
                  style: TextStyle(
                    color: primaryColor,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  backgroundColor: (_showFilters || hasExtraFilters)
                      ? primaryColor.withValues(alpha: 0.06)
                      : null,
                  side: BorderSide(
                    color: (_showFilters || hasExtraFilters)
                        ? primaryColor.withValues(alpha: 0.45)
                        : const Color(0xFFE2E8F0),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ],
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeInOutCubic,
            alignment: Alignment.topCenter,
            child: !_showFilters
                ? const SizedBox.shrink()
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: 10),
                      const Divider(height: 1, color: Color(0xFFF1F5F9)),
                      const SizedBox(height: 10),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          const spacing = 10.0;
                          final twoColumns = constraints.maxWidth >= 330;
                          final fieldWidth = twoColumns
                              ? ((constraints.maxWidth - spacing) / 2)
                                    .floorToDouble()
                              : constraints.maxWidth;

                          final fields = <Widget>[
                            // Customer Type
                            SizedBox(
                              width: fieldWidth,
                              child: DropdownButtonFormField<String>(
                                initialValue: _customerTypeFilter,
                                isExpanded: true,
                                isDense: true,
                                decoration: _filterDeco('Customer Type'),
                                items: const [
                                  DropdownMenuItem(
                                    value: 'all',
                                    child: Text(
                                      'All Types',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  DropdownMenuItem(
                                    value: 'amc',
                                    child: Text(
                                      'AMC Customer',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  DropdownMenuItem(
                                    value: 'normal',
                                    child: Text(
                                      'Normal Customer',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                                onChanged: (v) => setState(() {
                                  _customerTypeFilter = v ?? 'all';
                                  _currentPage = 1;
                                }),
                              ),
                            ),
                            // Specific Customer
                            SizedBox(
                              width: fieldWidth,
                              child: DropdownButtonFormField<String>(
                                initialValue:
                                    customerMap.containsKey(_selectedCustomerId)
                                        ? _selectedCustomerId
                                        : null,
                                isExpanded: true,
                                isDense: true,
                                decoration: _filterDeco('Customer'),
                                items: [
                                  const DropdownMenuItem<String>(
                                    value: null,
                                    child: Text(
                                      'All Customers',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  ...customerMap.entries.map(
                                    (e) => DropdownMenuItem<String>(
                                      value: e.key,
                                      child: Text(
                                        e.value,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ),
                                ],
                                onChanged: (v) => setState(() {
                                  _selectedCustomerId = v;
                                  _currentPage = 1;
                                }),
                              ),
                            ),
                            // Main Category
                            SizedBox(
                              width: fieldWidth,
                              child: DropdownButtonFormField<String>(
                                initialValue: _selectedMainCategory,
                                isExpanded: true,
                                isDense: true,
                                decoration: _filterDeco('Main Category'),
                                items: [
                                  const DropdownMenuItem<String>(
                                    value: null,
                                    child: Text(
                                      'All Categories',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  ...ReminderCategoryCatalog.categories.map(
                                    (c) => DropdownMenuItem<String>(
                                      value: c.key,
                                      child: Text(
                                        c.label,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ),
                                ],
                                onChanged: (v) => setState(() {
                                  _selectedMainCategory = v;
                                  _selectedSubcategory = null;
                                  _currentPage = 1;
                                }),
                              ),
                            ),
                            // Subcategory (shown when a Main Category is selected)
                            if (selectedCatMeta != null)
                              SizedBox(
                                width: fieldWidth,
                                child: DropdownButtonFormField<String>(
                                  initialValue: _selectedSubcategory,
                                  isExpanded: true,
                                  isDense: true,
                                  decoration: _filterDeco('Subcategory'),
                                  items: [
                                    const DropdownMenuItem<String>(
                                      value: null,
                                      child: Text(
                                        'All Subcategories',
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    ...selectedCatMeta.subcategories.map(
                                      (sub) => DropdownMenuItem<String>(
                                        value: sub,
                                        child: Text(
                                          sub,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ),
                                  ],
                                  onChanged: (v) => setState(() {
                                    _selectedSubcategory = v;
                                    _currentPage = 1;
                                  }),
                                ),
                              ),
                            // Status
                            if (_activeTab == ReminderDashboardTab.upcoming)
                              SizedBox(
                                width: fieldWidth,
                                child: DropdownButtonFormField<ReminderStatus>(
                                  initialValue: const [
                                    ReminderStatus.upcoming,
                                    ReminderStatus.dueSoon,
                                    ReminderStatus.notified,
                                  ].contains(_selectedStatus)
                                      ? _selectedStatus
                                      : null,
                                  isExpanded: true,
                                  isDense: true,
                                  decoration: _filterDeco('Status'),
                                  items: [
                                    const DropdownMenuItem<ReminderStatus>(
                                      value: null,
                                      child: Text(
                                        'All Upcoming',
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    ...[
                                      ReminderStatus.upcoming,
                                      ReminderStatus.dueSoon,
                                      ReminderStatus.notified,
                                    ].map(
                                      (s) => DropdownMenuItem<ReminderStatus>(
                                        value: s,
                                        child: Text(
                                          s.label,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ),
                                  ],
                                  onChanged: (v) => setState(() {
                                    _selectedStatus = v;
                                    _currentPage = 1;
                                  }),
                                ),
                              ),
                            // Due Date Range
                            SizedBox(
                              width: fieldWidth,
                              child: InkWell(
                                onTap: _pickDateRange,
                                borderRadius: BorderRadius.circular(12),
                                child: InputDecorator(
                                  decoration: _filterDeco('Due Date Range')
                                      .copyWith(
                                    suffixIcon: _dateRangeFilter != null
                                        ? IconButton(
                                            tooltip: 'Clear date range',
                                            padding: EdgeInsets.zero,
                                            constraints: const BoxConstraints(
                                              minWidth: 32,
                                              minHeight: 32,
                                            ),
                                            icon: const Icon(
                                              Icons.close_rounded,
                                              size: 16,
                                              color: Color(0xFF64748B),
                                            ),
                                            onPressed: () => setState(() {
                                              _dateRangeFilter = null;
                                              _currentPage = 1;
                                            }),
                                          )
                                        : const Icon(
                                            Icons.date_range_rounded,
                                            size: 18,
                                            color: Color(0xFF64748B),
                                          ),
                                    suffixIconConstraints: const BoxConstraints(
                                      minWidth: 34,
                                      minHeight: 34,
                                    ),
                                  ),
                                  child: Text(
                                    _dateRangeFilter == null
                                        ? 'Any Date'
                                        : '${DateFormat('dd/MM/yy').format(_dateRangeFilter!.start)} – ${DateFormat('dd/MM/yy').format(_dateRangeFilter!.end)}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: _dateRangeFilter != null
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                      color: _dateRangeFilter != null
                                          ? const Color(0xFF0F172A)
                                          : const Color(0xFF64748B),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ];

                          return Wrap(
                            spacing: spacing,
                            runSpacing: spacing,
                            children: fields,
                          );
                        },
                      ),
                      if (hasActiveFilters) ...[
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton.icon(
                            onPressed: _clearAllFilters,
                            style: TextButton.styleFrom(
                              foregroundColor: primaryColor,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            icon: const Icon(Icons.clear_all_rounded, size: 17),
                            label: const Text(
                              'Reset Filters',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  InputDecoration _filterDeco(String label) {
    return InputDecoration(
      labelText: label,
      labelStyle: const TextStyle(fontSize: 12.5),
      isDense: true,
      filled: true,
      fillColor: const Color(0xFFF8FAFC),
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
    );
  }
}

class _ReminderListCard extends StatelessWidget {
  final ReminderRecord reminder;
  final Color primaryColor;
  final VoidCallback onTap;
  final VoidCallback onEdit;

  const _ReminderListCard({
    required this.reminder,
    required this.primaryColor,
    required this.onTap,
    required this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    final status = reminder.effectiveStatus;
    final catMeta = reminder.categoryMeta;
    final catColor = catMeta?.color ?? const Color(0xFF4F46E5);
    final nextAlert = reminder.nextPendingScheduleAt;
    final isCompleted = status == ReminderStatus.completed;
    final isRenewalSoon = isRenewalDueWithinOneMonth(reminder);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: isRenewalSoon ? const Color(0xFFFFFBEB) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isRenewalSoon
              ? const Color(0xFFF59E0B).withValues(alpha: 0.7)
              : (status == ReminderStatus.dueSoon
                    ? status.color.withValues(alpha: 0.45)
                    : const Color(0xFFE2E8F0)),
          width: isRenewalSoon ? 1.4 : 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.025),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: catColor.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      catMeta?.icon ?? Icons.notifications_active_rounded,
                      color: catColor,
                      size: 19,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          reminder.reminderTitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${reminder.customerName} (${reminder.isAmcCustomer ? 'AMC' : 'Normal'}) • ${reminder.mainCategoryLabel}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF475569),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        Text(
                          reminder.subcategory,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  _StatusPill(status: status),
                ],
              ),
              const SizedBox(height: 10),
              if (isRenewalSoon) ...[
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF3C7),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: const Color(0xFFF59E0B).withValues(alpha: 0.45),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: const [
                      Icon(
                        Icons.warning_amber_rounded,
                        size: 14,
                        color: Color(0xFFD97706),
                      ),
                      SizedBox(width: 5),
                      Text(
                        'Renewal Due Soon',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFFB45309),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: isRenewalSoon
                      ? const Color(0xFFFEF3C7).withValues(alpha: 0.45)
                      : const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    Icon(
                      isCompleted
                          ? Icons.event_available_rounded
                          : Icons.event_busy_rounded,
                      size: 14,
                      color: isCompleted
                          ? const Color(0xFF16A34A)
                          : const Color(0xFFDC2626),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      'Due: ${DateFormat('dd MMM yyyy').format(reminder.dueDate)}',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    const Spacer(),
                    if (isCompleted)
                      Text(
                        reminder.completedAt != null
                            ? 'Completed: ${DateFormat('dd MMM yyyy').format(reminder.completedAt!)}'
                            : 'Completed',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF16A34A),
                        ),
                      )
                    else if (nextAlert != null) ...[
                      const Icon(
                        Icons.alarm_rounded,
                        size: 13.5,
                        color: Color(0xFF0284C7),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        DateFormat('dd MMM • hh:mm a').format(nextAlert),
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF0284C7),
                        ),
                      ),
                    ] else
                      Text(
                        '${reminder.reminderSchedules.length} alert(s)',
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: Color(0xFF64748B),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        if (reminder.referenceId.isNotEmpty)
                          _MetaBadge(
                            icon: Icons.confirmation_number_outlined,
                            label: 'Ref: ${reminder.referenceId}',
                          ),
                        if (reminder.linkedBarcode.isNotEmpty)
                          _MetaBadge(
                            icon: Icons.qr_code_2_rounded,
                            label: 'Asset: ${reminder.linkedBarcode}',
                          ),
                        if (reminder.assignedStaffName.isNotEmpty)
                          _MetaBadge(
                            icon: Icons.engineering_outlined,
                            label: reminder.assignedStaffName,
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Edit Reminder',
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    padding: EdgeInsets.zero,
                    icon: const Icon(
                      Icons.edit_outlined,
                      size: 18,
                      color: Color(0xFF0284C7),
                    ),
                    onPressed: onEdit,
                  ),
                  const SizedBox(width: 2),
                  IconButton(
                    tooltip: 'View Details',
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(
                      minWidth: 32,
                      minHeight: 32,
                    ),
                    padding: EdgeInsets.zero,
                    icon: Icon(
                      Icons.visibility_outlined,
                      size: 18,
                      color: primaryColor,
                    ),
                    onPressed: onTap,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  final ReminderStatus status;
  const _StatusPill({required this.status});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: status.color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        status.label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          color: status.color,
        ),
      ),
    );
  }
}

class _MetaBadge extends StatelessWidget {
  final IconData icon;
  final String label;
  const _MetaBadge({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: const Color(0xFF475569)),
          const SizedBox(width: 4),
          Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: Color(0xFF475569),
            ),
          ),
        ],
      ),
    );
  }
}
