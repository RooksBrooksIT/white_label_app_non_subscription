import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:subscription_rooks_app/frontend/screens/customer_var_data_screen.dart'
    as customer_var;
import 'package:subscription_rooks_app/frontend/screens/reminders/create_edit_reminder_screen.dart';
import 'package:subscription_rooks_app/frontend/screens/reminders/reminder_detail_screen.dart';
import 'package:subscription_rooks_app/models/reminder_model.dart';
import 'package:subscription_rooks_app/services/firestore_service.dart';
import 'package:subscription_rooks_app/services/reminder_service.dart';
import 'package:subscription_rooks_app/subscription/subscription_plans_screen.dart';

/// Shared optional Reminder card embedded inside Admin Ticket detail sheets
/// (All Tickets & Delivery Tickets) so Admins can configure reminders linked
/// to a ticket and inspect live status, history, and scheduled alerts.
class TicketRemindersSection extends StatefulWidget {
  final ReminderTicketContext ticketContext;
  final Color primaryColor;
  final bool isCancelled;

  const TicketRemindersSection({
    super.key,
    required this.ticketContext,
    required this.primaryColor,
    this.isCancelled = false,
  });

  factory TicketRemindersSection.forCustomer({
    Key? key,
    required customer_var.Customer customer,
    required Color primaryColor,
    bool isCancelled = false,
    String assignedEmployee = '',
  }) {
    final effectiveAssigned = assignedEmployee.trim().isNotEmpty
        ? assignedEmployee.trim()
        : customer.assignedEngineer.trim();
    return TicketRemindersSection(
      key: key,
      primaryColor: primaryColor,
      isCancelled: isCancelled,
      ticketContext: ReminderTicketContext(
        ticketId: customer.bookingId.trim().isNotEmpty
            ? customer.bookingId.trim()
            : customer.ticketId.trim(),
        customerId: customer.customerid.trim(),
        customerType: customer.customerType.trim(),
        customerName: customer.customerName.trim(),
        customerPhone: customer.mobileNumber.trim(),
        customerAddress: customer.address.trim(),
        jobType: customer.jobType.trim(),
        deviceType: customer.deviceType.trim(),
        deviceBrand: customer.deviceBrand.trim(),
        issueDescription: customer.issueDescription.trim(),
        assignedEmployee: effectiveAssigned,
      ),
    );
  }

  @override
  State<TicketRemindersSection> createState() => _TicketRemindersSectionState();
}

class _TicketRemindersSectionState extends State<TicketRemindersSection> {
  late final Future<String> _tenantFuture;
  String? _cachedTenantId;
  Stream<Map<String, dynamic>?>? _subscriptionStream;

  @override
  void initState() {
    super.initState();
    _tenantFuture = ReminderService.instance.resolveTenantId();
  }

  Stream<Map<String, dynamic>?> _getSubscriptionStream(String tenantId) {
    if (_cachedTenantId != tenantId || _subscriptionStream == null) {
      _cachedTenantId = tenantId;
      _subscriptionStream = FirestoreService.instance.streamTenantSubscription(
        tenantId,
      );
    }
    return _subscriptionStream!;
  }

  Widget _buildHeader({int linkedCount = 0, bool isLocked = false}) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: (isLocked ? const Color(0xFF4F46E5) : widget.primaryColor)
                .withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(
            isLocked
                ? Icons.lock_outline_rounded
                : Icons.notifications_active_outlined,
            size: 18,
            color: isLocked ? const Color(0xFF4F46E5) : widget.primaryColor,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            'Ticket Reminders${linkedCount > 0 ? ' ($linkedCount)' : ''}',
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: Color(0xFF0F172A),
            ),
          ),
        ),
        if (isLocked)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: const Color(0xFFEEF2FF),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: const Color(0xFF4F46E5).withValues(alpha: 0.28),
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
          ),
      ],
    );
  }

  Widget _buildLockedContent(
    BuildContext context,
    RemindersAccessResult access,
  ) {
    final reason =
        access.reason ??
        'Reminders require an active Platinum subscription or 7-Day Free Trial.';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildHeader(isLocked: true),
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
            reason,
            style: const TextStyle(
              fontSize: 12.5,
              color: Color(0xFF475569),
              height: 1.4,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => SubscriptionPlansScreen(
                    currentPlanName: access.planName,
                    hideTrial: true,
                  ),
                ),
              );
            },
            icon: const Icon(Icons.workspace_premium_rounded, size: 17),
            label: const Text(
              'Upgrade to Platinum',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
            ),
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF4F46E5),
              side: BorderSide(
                color: const Color(0xFF4F46E5).withValues(alpha: 0.4),
              ),
              backgroundColor: const Color(0xFFEEF2FF).withValues(alpha: 0.6),
              padding: const EdgeInsets.symmetric(vertical: 11),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final targetTicketId = widget.ticketContext.ticketId.trim().toUpperCase();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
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
      child: FutureBuilder<String>(
        future: _tenantFuture,
        builder: (context, tenantSnap) {
          if (tenantSnap.connectionState == ConnectionState.waiting &&
              !tenantSnap.hasData) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildHeader(),
                const SizedBox(height: 10),
                const Row(
                  children: [
                    SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    SizedBox(width: 8),
                    Text(
                      'Checking subscription eligibility...',
                      style: TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
                    ),
                  ],
                ),
              ],
            );
          }

          final tenantId = (tenantSnap.data ?? '').trim();
          if (tenantId.isEmpty) {
            return _buildLockedContent(
              context,
              const RemindersAccessResult(
                eligible: false,
                status: 'inactive',
                reason:
                    'Active Platinum subscription is required to use Reminders.',
              ),
            );
          }

          return StreamBuilder<Map<String, dynamic>?>(
            stream: _getSubscriptionStream(tenantId),
            builder: (context, subSnap) {
              if (subSnap.connectionState == ConnectionState.waiting &&
                  !subSnap.hasData) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildHeader(),
                    const SizedBox(height: 10),
                    const Row(
                      children: [
                        SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        SizedBox(width: 8),
                        Text(
                          'Checking subscription eligibility...',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  ],
                );
              }

              final access = ReminderService.evaluateSubscriptionMap(
                subSnap.data,
              );
              if (!access.eligible) {
                return _buildLockedContent(context, access);
              }

              return StreamBuilder<List<ReminderRecord>>(
                stream: ReminderService.instance.streamReminders(
                  tenantId: tenantId,
                ),
                builder: (context, snapshot) {
                  final allReminders =
                      snapshot.data ?? const <ReminderRecord>[];
                  final linked = targetTicketId.isEmpty
                      ? const <ReminderRecord>[]
                      : allReminders
                            .where(
                              (r) =>
                                  r.referenceId.trim().toUpperCase() ==
                                  targetTicketId,
                            )
                            .toList();

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildHeader(linkedCount: linked.length),
                      const SizedBox(height: 10),
                      if (snapshot.connectionState == ConnectionState.waiting &&
                          !snapshot.hasData)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                              SizedBox(width: 8),
                              Text(
                                'Checking linked reminders...',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                            ],
                          ),
                        )
                      else if (linked.isEmpty)
                        const Text(
                          'No reminder configured for this ticket yet. Optionally schedule a warranty, renewal, AMC, or maintenance alert linked to this ticket.',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: Color(0xFF64748B),
                            height: 1.4,
                          ),
                        )
                      else
                        Column(
                          children: linked.map((r) {
                            final status = r.effectiveStatus;
                            final nextAt = r.nextPendingScheduleAt;
                            return Container(
                              margin: const EdgeInsets.only(bottom: 10),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: const Color(0xFFE2E8F0),
                                ),
                              ),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(14),
                                onTap: () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) =>
                                          ReminderDetailScreen(reminderId: r.id),
                                    ),
                                  );
                                },
                                child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Flexible(
                                                  child: Text(
                                                    r.reminderTitle,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                      fontSize: 13.5,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: Color(0xFF0F172A),
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: 8),
                                                Container(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 8,
                                                        vertical: 3,
                                                      ),
                                                  decoration: BoxDecoration(
                                                    color: status.color
                                                        .withValues(
                                                          alpha: 0.12,
                                                        ),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          999,
                                                        ),
                                                  ),
                                                  child: Text(
                                                    status.label,
                                                    style: TextStyle(
                                                      fontSize: 10.5,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: status.color,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              'Due: ${DateFormat('dd MMM yyyy').format(r.dueDate)}'
                                              '${nextAt != null ? ' • Next Alert: ${DateFormat('dd MMM, hh:mm a').format(nextAt)}' : ''}',
                                              style: const TextStyle(
                                                fontSize: 11.5,
                                                color: Color(0xFF475569),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const Icon(
                                        Icons.chevron_right_rounded,
                                        color: Color(0xFF64748B),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: widget.isCancelled
                              ? null
                              : () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => CreateEditReminderScreen(
                                        ticketContext: widget.ticketContext,
                                      ),
                                    ),
                                  );
                                },
                          icon: const Icon(Icons.add_alert_rounded, size: 18),
                          label: Text(
                            linked.isEmpty
                                ? 'Configure Reminder (Optional)'
                                : 'Add Another Reminder',
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13.5,
                            ),
                          ),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: widget.primaryColor,
                            side: BorderSide(
                              color: widget.primaryColor.withValues(alpha: 0.4),
                            ),
                            backgroundColor: widget.primaryColor.withValues(
                              alpha: 0.05,
                            ),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              );
            },
          );
        },
      ),
    );
  }
}
