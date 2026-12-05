import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:subscription_rooks_app/services/firestore_service.dart';
import 'package:subscription_rooks_app/frontend/screens/engineer_dashboard_page.dart'; // For ProfessionalTheme
import 'package:subscription_rooks_app/frontend/screens/engineer_location_screen.dart';
import 'package:subscription_rooks_app/frontend/screens/admin_tickets_overview.dart'
    show computeTicketPagination;
import 'package:subscription_rooks_app/widgets/compact_pagination_bar.dart';
import 'package:subscription_rooks_app/utils/responsive_wrapper.dart';

class AssignedTicketsScreen extends StatefulWidget {
  final String engineerName;

  const AssignedTicketsScreen({super.key, required this.engineerName});

  @override
  State<AssignedTicketsScreen> createState() => _AssignedTicketsScreenState();
}

class _AssignedTicketsScreenState extends State<AssignedTicketsScreen> {
  static const int _pageSize = 10;
  int _currentPage = 1;

  @override
  Widget build(BuildContext context) {
    final stream = FirestoreService.instance
        .collection('Admin_ticket_entry')
        .where(
          Filter.or(
            Filter('assignedEmployee', isEqualTo: widget.engineerName),
            Filter('assignedEngineer', isEqualTo: widget.engineerName),
            Filter('helperName', isEqualTo: widget.engineerName),
            Filter('Helper1', isEqualTo: widget.engineerName),
            Filter('helper', isEqualTo: widget.engineerName),
          ),
        )
        .snapshots();

    return Scaffold(
      backgroundColor: ProfessionalTheme.background(context),
      appBar: AppBar(
        automaticallyImplyLeading: true,
        title: const Text(
          'Assigned Tickets',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        backgroundColor: ProfessionalTheme.primary(context),
        foregroundColor: Colors.white,
        centerTitle: true,
        elevation: 0,
      ),
      body: ResponsiveWrapper(
        maxWidth: 960,
        child: StreamBuilder<QuerySnapshot>(
          stream: stream,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }

            if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
              return _buildEmptyState(context);
            }

            final docs = snapshot.data!.docs;
            final seenIds = <String>{};
            final assignedDocs = <QueryDocumentSnapshot>[];
            for (final d in docs) {
              final data = d.data() as Map<String, dynamic>;
              final bId = (data['bookingId'] ?? d.id).toString();
              if (seenIds.add(bId)) {
                final status =
                    (data['engineerStatus'] ?? data['adminStatus'] ?? '')
                        .toString()
                        .toLowerCase();
                if (status != 'completed') {
                  assignedDocs.add(d);
                }
              }
            }

            if (assignedDocs.isEmpty) {
              return _buildEmptyState(context);
            }

            final pagination = computeTicketPagination(
              totalCount: assignedDocs.length,
              pageSize: _pageSize,
              requestedPage: _currentPage,
            );
            final pagedDocs = assignedDocs.sublist(
              pagination.startIndex,
              pagination.endIndex,
            );

            return Column(
              children: [
                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                    itemCount: pagedDocs.length,
                    itemBuilder: (context, index) {
                      final doc = pagedDocs[index];
                      return _buildTicketCard(context, doc);
                    },
                  ),
                ),
                SafeArea(
                  top: false,
                  child: CompactPaginationBar(
                    currentPage: pagination.currentPage,
                    totalPages: pagination.totalPages,
                    startIndex: pagination.startIndex,
                    endIndex: pagination.endIndex,
                    totalCount: assignedDocs.length,
                    itemLabel: 'tickets',
                    primaryColor: ProfessionalTheme.primary(context),
                    onPageChanged: (p) => setState(() => _currentPage = p),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.assignment_turned_in_rounded,
            size: 64,
            color: ProfessionalTheme.borderLight(context),
          ),
          const SizedBox(height: 16),
          Text(
            'No assigned tickets',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: ProfessionalTheme.textSecondary(context),
            ),
          ),
        ],
      ),
    );
  }

  double? _parseCoord(dynamic raw) {
    if (raw == null) return null;
    if (raw is num) return raw.toDouble();
    return double.tryParse(raw.toString().trim());
  }

  Widget _buildTicketCard(BuildContext context, QueryDocumentSnapshot doc) {
    final booking = AdminDetails.fromFirestore(doc);
    final data = doc.data() as Map<String, dynamic>;
    final primary = ProfessionalTheme.primary(context);

    final bookingId = booking.bookingId.isNotEmpty ? booking.bookingId : doc.id;
    final customerName = booking.customerName.isNotEmpty
        ? booking.customerName
        : 'Customer';
    final rawPhone = (booking.mobileNumber.isNotEmpty
            ? booking.mobileNumber
            : (data['phone'] ?? data['customerPhone'] ?? ''))
        .toString()
        .trim();
    final customerPhone =
        rawPhone.isNotEmpty && rawPhone.toLowerCase() != 'null'
            ? rawPhone
            : 'Phone not available';
    final rawAddress = booking.address.trim();
    final address = rawAddress.isNotEmpty && rawAddress.toLowerCase() != 'null'
        ? rawAddress
        : 'Address not available';

    final customerLat = _parseCoord(
      data['latitude'] ?? data['customerLat'] ?? data['lat'],
    );
    final customerLng = _parseCoord(
      data['longitude'] ?? data['customerLng'] ?? data['lng'],
    );

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: ProfessionalTheme.surface(context),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: ProfessionalTheme.borderLight(context)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => TicketDetailScreen(
                booking: booking,
                userName: widget.engineerName,
              ),
            ),
          );
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: ProfessionalTheme.primaryExtraLight(context),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      bookingId,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 11.5,
                        color: primary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      customerName,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14.5,
                        color: ProfessionalTheme.textPrimary(context),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    onPressed: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => EngineerLocationScreen(
                            engineerName: widget.engineerName,
                            initialBookingId: bookingId,
                            initialCustomerName: customerName,
                            initialCustomerPhone: rawPhone,
                            initialCustomerAddress: rawAddress,
                            initialCustomerLat: customerLat,
                            initialCustomerLng: customerLng,
                            showBackButton: true,
                          ),
                        ),
                      );
                    },
                    icon: const Icon(Icons.location_on_rounded, size: 14),
                    label: const Text(
                      'Location',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: primary,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      minimumSize: const Size(0, 30),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              _buildInfoRow(
                context,
                icon: Icons.phone_rounded,
                text: customerPhone,
              ),
              const SizedBox(height: 4),
              _buildInfoRow(
                context,
                icon: Icons.place_rounded,
                text: address,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildInfoRow(
    BuildContext context, {
    required IconData icon,
    required String text,
    Color? iconColor,
    Color? textColor,
    bool isBold = false,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          icon,
          size: 16,
          color: iconColor ?? ProfessionalTheme.textTertiary(context),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              color: textColor ?? ProfessionalTheme.textSecondary(context),
              fontWeight: isBold ? FontWeight.w700 : FontWeight.w500,
              fontSize: 13,
              height: 1.3,
            ),
          ),
        ),
      ],
    );
  }
}
