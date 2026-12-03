import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:subscription_rooks_app/frontend/screens/customer_var_data_screen.dart'
    as customer_var;
import 'package:subscription_rooks_app/frontend/screens/reminders/create_edit_reminder_screen.dart';
import 'package:subscription_rooks_app/frontend/screens/reminders/reminder_detail_screen.dart';
import 'package:subscription_rooks_app/models/reminder_model.dart';
import 'package:subscription_rooks_app/services/reminder_service.dart';

/// Shared optional Reminder card embedded inside Admin Ticket detail sheets
/// (All Tickets & Delivery Tickets) so Admins can configure reminders linked
/// to a ticket and inspect live status, history, and scheduled alerts.
class TicketRemindersSection extends StatelessWidget {
  final ReminderTicketContext ticketContext;
  final Color primaryColor;

  const TicketRemindersSection({
    super.key,
    required this.ticketContext,
    required this.primaryColor,
  });

  factory TicketRemindersSection.forCustomer({
    Key? key,
    required customer_var.Customer customer,
    required Color primaryColor,
    String assignedEmployee = '',
  }) {
    final effectiveAssigned = assignedEmployee.trim().isNotEmpty
        ? assignedEmployee.trim()
        : customer.assignedEngineer.trim();
    return TicketRemindersSection(
      key: key,
      primaryColor: primaryColor,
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
  Widget build(BuildContext context) {
    final targetTicketId = ticketContext.ticketId.trim().toUpperCase();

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
      child: StreamBuilder<List<ReminderRecord>>(
        stream: ReminderService.instance.streamReminders(),
        builder: (context, snapshot) {
          final allReminders = snapshot.data ?? const <ReminderRecord>[];
          final linked = targetTicketId.isEmpty
              ? const <ReminderRecord>[]
              : allReminders
                    .where(
                      (r) =>
                          r.referenceId.trim().toUpperCase() == targetTicketId,
                    )
                    .toList();

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: primaryColor.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      Icons.notifications_active_outlined,
                      size: 18,
                      color: primaryColor,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Ticket Reminders${linked.isNotEmpty ? ' (${linked.length})' : ''}',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                  ),
                ],
              ),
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
                        child: CircularProgressIndicator(strokeWidth: 2),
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
                        border: Border.all(color: const Color(0xFFE2E8F0)),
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
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            r.reminderTitle,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w700,
                                              color: Color(0xFF0F172A),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: status.color.withValues(
                                              alpha: 0.12,
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              999,
                                            ),
                                          ),
                                          child: Text(
                                            status.label,
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              fontWeight: FontWeight.w700,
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
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => CreateEditReminderScreen(
                          ticketContext: ticketContext,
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
                    foregroundColor: primaryColor,
                    side: BorderSide(color: primaryColor.withValues(alpha: 0.4)),
                    backgroundColor: primaryColor.withValues(alpha: 0.05),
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
      ),
    );
  }
}
