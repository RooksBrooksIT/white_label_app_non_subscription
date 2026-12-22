import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:intl/intl.dart';
import 'package:subscription_rooks_app/frontend/screens/admin_tickets_overview.dart'
    show computeTicketPagination;
import 'package:subscription_rooks_app/services/firestore_service.dart';
import 'package:subscription_rooks_app/services/theme_service.dart';
import '../../utils/responsive_wrapper.dart';
import '../../widgets/compact_pagination_bar.dart';

class AdminRatingsPage extends StatefulWidget {
  const AdminRatingsPage({super.key});

  @override
  State<AdminRatingsPage> createState() => _AdminRatingsPageState();
}

class _AdminRatingsPageState extends State<AdminRatingsPage> {
  static const int _pageSize = 10;

  int _selectedStarFilter = 0; // 0 = All, 1..5 = filter by stars
  int _currentPage = 1;
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  late final Stream<QuerySnapshot> _ratingsStream;

  @override
  void initState() {
    super.initState();
    _ratingsStream = FirestoreService.instance
        .collection('ratings')
        .orderBy('createdAt', descending: true)
        .snapshots();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _resetScrollPosition() {
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
  }

  void _goToPage(int page) {
    setState(() => _currentPage = page);
    _resetScrollPosition();
  }

  @override
  Widget build(BuildContext context) {
    final primaryColor = ThemeService.instance.primaryColor;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0.5,
        leading: Padding(
                padding: const EdgeInsets.all(8.0),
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
        title: const Text(
          'Customer Ratings & Feedback',
          style: TextStyle(
            color: Color(0xFF0F172A),
            fontWeight: FontWeight.w800,
            fontSize: 18,
            letterSpacing: -0.4,
          ),
        ),
      ),
      body: ResponsiveWrapper(
        maxWidth: 960,
        child: StreamBuilder<QuerySnapshot>(
        stream: _ratingsStream,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return Center(
              child: CircularProgressIndicator(color: primaryColor),
            );
          }

          final allDocs = snapshot.data?.docs ?? [];
          final allRatings = allDocs.map((doc) {
            final data = doc.data() as Map<String, dynamic>? ?? {};
            return {
              ...data,
              'id': doc.id,
            };
          }).toList();

          // Calculate summary metrics
          double totalRatingSum = 0;
          Map<int, int> starCounts = {1: 0, 2: 0, 3: 0, 4: 0, 5: 0};

          for (final r in allRatings) {
            final ratingVal = (r['rating'] as num?)?.toDouble() ?? 5.0;
            totalRatingSum += ratingVal;
            final roundedStar = ratingVal.round().clamp(1, 5);
            starCounts[roundedStar] = (starCounts[roundedStar] ?? 0) + 1;
          }

          final double averageRating = allRatings.isNotEmpty
              ? totalRatingSum / allRatings.length
              : 0.0;

          // Filter ratings based on star filter and search query
          final filteredRatings = allRatings.where((r) {
            final ratingVal = (r['rating'] as num?)?.toDouble() ?? 5.0;
            final roundedStar = ratingVal.round().clamp(1, 5);

            if (_selectedStarFilter > 0 && roundedStar != _selectedStarFilter) {
              return false;
            }

            if (_searchQuery.isNotEmpty) {
              final q = _searchQuery.toLowerCase();
              final cName = (r['customerName'] ?? '').toString().toLowerCase();
              final tId = (r['ticketId'] ?? r['bookingId'] ?? '').toString().toLowerCase();
              final comment = (r['comment'] ?? '').toString().toLowerCase();
              final engName = (r['engineerName'] ?? '').toString().toLowerCase();

              if (!cName.contains(q) &&
                  !tId.contains(q) &&
                  !comment.contains(q) &&
                  !engName.contains(q)) {
                return false;
              }
            }

            return true;
          }).toList();

          final pagination = computeTicketPagination(
            totalCount: filteredRatings.length,
            requestedPage: _currentPage,
            pageSize: _pageSize,
          );
          final pagedRatings = filteredRatings.sublist(
            pagination.startIndex,
            pagination.endIndex,
          );

          return Column(
            children: [
              Expanded(
                child: CustomScrollView(
                  controller: _scrollController,
                  physics: const BouncingScrollPhysics(),
                  slivers: [
                    // Summary Metric Header Card
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                        child: _buildSummaryCard(
                          averageRating: averageRating,
                          totalReviews: allRatings.length,
                          starCounts: starCounts,
                          primaryColor: primaryColor,
                        ),
                      ),
                    ),

                    // Search Bar & Filter Chips
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Column(
                          children: [
                            // Search Bar
                            Container(
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: const Color(0xFFE2E8F0),
                                ),
                              ),
                              child: TextField(
                                controller: _searchController,
                                onChanged: (val) {
                                  setState(() {
                                    _searchQuery = val.trim();
                                    _currentPage = 1;
                                  });
                                  _resetScrollPosition();
                                },
                                decoration: InputDecoration(
                                  hintText:
                                      'Search by customer, ticket, or engineer...',
                                  hintStyle: const TextStyle(
                                    color: Color(0xFF94A3B8),
                                    fontSize: 13,
                                  ),
                                  prefixIcon: const Icon(
                                    Icons.search_rounded,
                                    color: Color(0xFF94A3B8),
                                    size: 20,
                                  ),
                                  suffixIcon: _searchQuery.isNotEmpty
                                      ? IconButton(
                                          icon: const Icon(
                                            Icons.clear,
                                            size: 18,
                                          ),
                                          onPressed: () {
                                            _searchController.clear();
                                            setState(() {
                                              _searchQuery = '';
                                              _currentPage = 1;
                                            });
                                            _resetScrollPosition();
                                          },
                                        )
                                      : null,
                                  border: InputBorder.none,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 12,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),

                            // Filter Pills
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              physics: const BouncingScrollPhysics(),
                              child: Row(
                                children: [
                                  _buildFilterChip(
                                    'All',
                                    0,
                                    allRatings.length,
                                  ),
                                  _buildFilterChip(
                                    '5 Stars',
                                    5,
                                    starCounts[5] ?? 0,
                                  ),
                                  _buildFilterChip(
                                    '4 Stars',
                                    4,
                                    starCounts[4] ?? 0,
                                  ),
                                  _buildFilterChip(
                                    '3 Stars',
                                    3,
                                    starCounts[3] ?? 0,
                                  ),
                                  _buildFilterChip(
                                    '2 Stars',
                                    2,
                                    starCounts[2] ?? 0,
                                  ),
                                  _buildFilterChip(
                                    '1 Star',
                                    1,
                                    starCounts[1] ?? 0,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),
                          ],
                        ),
                      ),
                    ),

                    // Reviews List or Empty State
                    if (filteredRatings.isEmpty)
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(
                                Icons.rate_review_outlined,
                                size: 64,
                                color: Color(0xFFCBD5E1),
                              ),
                              const SizedBox(height: 16),
                              const Text(
                                'No Ratings Found',
                                style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                _searchQuery.isNotEmpty ||
                                        _selectedStarFilter > 0
                                    ? 'Try adjusting your search or star filters'
                                    : 'Customer feedback for completed services will appear here.',
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: Color(0xFF94A3B8),
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    else
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                        sliver: SliverList(
                          delegate: SliverChildBuilderDelegate(
                            (context, index) {
                              final r = pagedRatings[index];
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: _buildReviewCard(r, primaryColor),
                              );
                            },
                            childCount: pagedRatings.length,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (filteredRatings.isNotEmpty)
                SafeArea(
                  top: false,
                  child: _buildPaginationBar(
                    currentPage: pagination.currentPage,
                    totalPages: pagination.totalPages,
                    startIndex: pagination.startIndex,
                    endIndex: pagination.endIndex,
                    totalCount: filteredRatings.length,
                    primaryColor: primaryColor,
                  ),
                ),
            ],
          );
        },
      ),
    ),
  );
  }

  Widget _buildSummaryCard({
    required double averageRating,
    required int totalReviews,
    required Map<int, int> starCounts,
    required Color primaryColor,
  }) {
    return Container(
      padding: const EdgeInsets.all(20),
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
      child: Row(
        children: [
          // Left: Score & Star Rating
          Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text(
                totalReviews > 0 ? averageRating.toStringAsFixed(1) : '0.0',
                style: const TextStyle(
                  fontSize: 42,
                  fontWeight: FontWeight.w900,
                  color: Color(0xFF0F172A),
                  letterSpacing: -1,
                  height: 1,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: List.generate(5, (index) {
                  final fillPercent = (averageRating - index).clamp(0.0, 1.0);
                  return Icon(
                    fillPercent >= 0.8
                        ? Icons.star_rounded
                        : (fillPercent >= 0.3
                            ? Icons.star_half_rounded
                            : Icons.star_outline_rounded),
                    color: const Color(0xFFF59E0B),
                    size: 18,
                  );
                }),
              ),
              const SizedBox(height: 6),
              Text(
                '$totalReviews ${totalReviews == 1 ? 'review' : 'reviews'}',
                style: const TextStyle(
                  fontSize: 12,
                  color: Color(0xFF64748B),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(width: 24),

          // Right: Star Distribution Bars
          Expanded(
            child: Column(
              children: List.generate(5, (i) {
                final starNum = 5 - i;
                final count = starCounts[starNum] ?? 0;
                final double progress =
                    totalReviews > 0 ? (count / totalReviews) : 0.0;

                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2.5),
                  child: Row(
                    children: [
                      Text(
                        '$starNum★',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF64748B),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: progress,
                            backgroundColor: const Color(0xFFF1F5F9),
                            valueColor: const AlwaysStoppedAnimation<Color>(
                              Color(0xFFF59E0B),
                            ),
                            minHeight: 6,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 24,
                        child: Text(
                          '$count',
                          textAlign: TextAlign.right,
                          style: const TextStyle(
                            fontSize: 11,
                            color: Color(0xFF94A3B8),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChip(String label, int starFilter, int count) {
    final isSelected = _selectedStarFilter == starFilter;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () {
            setState(() {
              _selectedStarFilter = starFilter;
              _currentPage = 1;
            });
            _resetScrollPosition();
          },
          borderRadius: BorderRadius.circular(20),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: isSelected ? const Color(0xFF0F172A) : Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: isSelected ? const Color(0xFF0F172A) : const Color(0xFFE2E8F0),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (starFilter > 0) ...[
                  const Icon(
                    Icons.star_rounded,
                    size: 14,
                    color: Color(0xFFF59E0B),
                  ),
                  const SizedBox(width: 4),
                ],
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                    color: isSelected ? Colors.white : const Color(0xFF64748B),
                  ),
                ),
                if (count > 0) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? Colors.white.withValues(alpha: 0.2)
                          : const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '$count',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: isSelected ? Colors.white : const Color(0xFF64748B),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildReviewCard(Map<String, dynamic> review, Color primaryColor) {
    final customerName =
        (review['customerName']?.toString().trim().isNotEmpty ?? false)
            ? review['customerName'].toString().trim()
            : 'Customer';
    final ticketId = (review['ticketId'] ?? review['bookingId'] ?? '')
        .toString()
        .trim();
    final rating = (review['rating'] as num?)?.toDouble() ?? 5.0;
    final comment = (review['comment'] ?? '').toString().trim();
    final engineerName = (review['engineerName'] ?? '').toString().trim();
    final deviceBrand = (review['deviceBrand'] ?? '').toString().trim();
    final deviceType = (review['deviceType'] ?? '').toString().trim();
    final deviceLabel = [
      if (deviceBrand.isNotEmpty) deviceBrand,
      if (deviceType.isNotEmpty) deviceType,
    ].join(' • ');

    final createdAt =
        review['createdAt'] as Timestamp? ?? review['timestamp'] as Timestamp?;
    String dateStr = '';
    if (createdAt != null) {
      dateStr = DateFormat('dd MMM yyyy, hh:mm a').format(createdAt.toDate());
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: Customer Name, Ticket ID, Date & Compact Rating Pill
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 16,
                backgroundColor: primaryColor.withValues(alpha: 0.1),
                child: Text(
                  customerName[0].toUpperCase(),
                  style: TextStyle(
                    color: primaryColor,
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            customerName,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF0F172A),
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (ticketId.isNotEmpty) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF1F5F9),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '#$ticketId',
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF64748B),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (dateStr.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        dateStr,
                        style: const TextStyle(
                          fontSize: 11,
                          color: Color(0xFF94A3B8),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFBEB),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: const Color(0xFFF59E0B).withValues(alpha: 0.35),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.star_rounded,
                      size: 14,
                      color: Color(0xFFD97706),
                    ),
                    const SizedBox(width: 3),
                    Text(
                      rating.toStringAsFixed(1),
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFFD97706),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          // Feedback Comment
          if (comment.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              comment,
              style: const TextStyle(
                fontSize: 13,
                color: Color(0xFF334155),
                height: 1.4,
              ),
            ),
          ],

          // Compact Device & Engineer Metadata
          if (deviceLabel.isNotEmpty || engineerName.isNotEmpty) ...[
            const Divider(
              height: 16,
              thickness: 0.8,
              color: Color(0xFFF1F5F9),
            ),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (deviceLabel.isNotEmpty)
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 220),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.devices_rounded,
                          size: 13,
                          color: Color(0xFF94A3B8),
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            deviceLabel,
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: Color(0xFF64748B),
                              fontWeight: FontWeight.w600,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                if (engineerName.isNotEmpty)
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 220),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.person_outline_rounded,
                          size: 13,
                          color: primaryColor,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            engineerName,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: primaryColor,
                              fontWeight: FontWeight.w700,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPaginationBar({
    required int currentPage,
    required int totalPages,
    required int startIndex,
    required int endIndex,
    required int totalCount,
    required Color primaryColor,
  }) {
    return CompactPaginationBar(
      currentPage: currentPage,
      totalPages: totalPages,
      startIndex: startIndex,
      endIndex: endIndex,
      totalCount: totalCount,
      itemLabel: 'reviews',
      primaryColor: primaryColor,
      onPageChanged: _goToPage,
    );
  }
}
