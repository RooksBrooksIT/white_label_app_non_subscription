import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:subscription_rooks_app/frontend/screens/reminders/create_edit_reminder_screen.dart';
import 'package:subscription_rooks_app/frontend/screens/reminders/reminder_access_gate.dart';
import 'package:subscription_rooks_app/models/reminder_model.dart';
import 'package:subscription_rooks_app/services/reminder_service.dart';
import 'package:subscription_rooks_app/services/theme_service.dart';
import 'package:subscription_rooks_app/utils/responsive_wrapper.dart';
import 'package:url_launcher/url_launcher.dart';

class ReminderDetailScreen extends StatelessWidget {
  final String reminderId;

  const ReminderDetailScreen({super.key, required this.reminderId});

  @override
  Widget build(BuildContext context) {
    return ReminderAccessGate(
      title: 'Reminder Details',
      builder: (context, access, tenantId) {
        return _ReminderDetailBody(
          reminderId: reminderId,
          tenantId: tenantId,
        );
      },
    );
  }
}

class _ReminderDetailBody extends StatefulWidget {
  final String reminderId;
  final String tenantId;

  const _ReminderDetailBody({
    required this.reminderId,
    required this.tenantId,
  });

  @override
  State<_ReminderDetailBody> createState() => _ReminderDetailBodyState();
}

class _ReminderDetailBodyState extends State<_ReminderDetailBody> {
  bool _isMutating = false;

  Future<void> _transition(
    ReminderRecord reminder,
    String targetStatus, {
    String promptTitle = '',
    bool askNote = false,
  }) async {
    if (_isMutating) return;
    String note = '';
    if (askNote) {
      final ctrl = TextEditingController();
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: Text(
            promptTitle,
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          content: TextField(
            controller: ctrl,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Reason / Note (optional)',
              border: OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Back'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Confirm'),
            ),
          ],
        ),
      );
      if (ok != true) return;
      note = ctrl.text.trim();
    }

    setState(() => _isMutating = true);
    try {
      await ReminderService.instance.transitionReminderStatus(
        reminderId: reminder.id,
        status: targetStatus,
        note: note,
        tenantId: widget.tenantId,
      );
      if (!mounted) return;
      _showSnack('Reminder marked as ${targetStatus.toUpperCase()}');
    } catch (e) {
      if (!mounted) return;
      _showSnack(
        ReminderService.formatErrorMessage(
          e,
          fallback: 'Status update failed. Please try again.',
        ),
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _isMutating = false);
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

    return StreamBuilder<ReminderRecord?>(
      stream: ReminderService.instance.streamReminderById(
        widget.reminderId,
        tenantId: widget.tenantId,
      ),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting &&
            snapshot.data == null) {
          return Scaffold(
            backgroundColor: Theme.of(context).scaffoldBackgroundColor,
            appBar: AppBar(title: const Text('Reminder Details')),
            body: Center(
              child: CircularProgressIndicator(color: primaryColor),
            ),
          );
        }

        final reminder = snapshot.data;
        if (reminder == null) {
          return Scaffold(
            backgroundColor: Theme.of(context).scaffoldBackgroundColor,
            appBar: AppBar(title: const Text('Reminder Details')),
            body: const Center(child: Text('Reminder not found.')),
          );
        }

        final status = reminder.effectiveStatus;
        final catMeta = reminder.categoryMeta;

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
            title: const Text(
              'Reminder Details',
              style: TextStyle(
                color: Color(0xFF0F172A),
                fontWeight: FontWeight.w800,
                fontSize: 18,
              ),
            ),
            actions: [
              IconButton(
                tooltip: 'Edit Reminder',
                icon: Icon(Icons.edit_outlined, color: primaryColor),
                onPressed: _isMutating
                    ? null
                    : () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) =>
                              CreateEditReminderScreen(existingReminder: reminder),
                        ),
                      ),
              ),
            ],
          ),
          body: ResponsiveWrapper(
            maxWidth: 900,
            child: ListView(
              padding: const EdgeInsets.all(18),
              children: [
                // Header Card
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: (catMeta?.color ?? primaryColor)
                                  .withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Icon(
                              catMeta?.icon ?? Icons.notifications_active_rounded,
                              color: catMeta?.color ?? primaryColor,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  reminder.reminderTitle,
                                  style: const TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w800,
                                    color: Color(0xFF0F172A),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${reminder.mainCategoryLabel} • ${reminder.subcategory}',
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    color: Color(0xFF64748B),
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: status.color.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              status.label,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: status.color,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      const Divider(height: 1),
                      const SizedBox(height: 12),
                      _DetailLine(
                        'Customer',
                        '${reminder.customerName} (${reminder.isAmcCustomer ? 'AMC' : 'Normal'})',
                      ),
                      if (reminder.customerId.isNotEmpty)
                        _DetailLine('Customer ID', reminder.customerId),
                      if (reminder.customerPhone.isNotEmpty)
                        _DetailLine('Customer Phone', reminder.customerPhone),
                      if (reminder.customerEmail.isNotEmpty)
                        _DetailLine('Customer Email', reminder.customerEmail),
                      _DetailLine('Product / Service / Asset', reminder.itemName),
                      if (reminder.referenceId.isNotEmpty)
                        _DetailLine('Reference ID', reminder.referenceId),
                      if (reminder.startDate != null)
                        _DetailLine(
                          catMeta?.startDateLabel.replaceAll('*', '').trim() ??
                              'Start Date',
                          DateFormat('dd MMM yyyy').format(reminder.startDate!),
                        ),
                      _DetailLine(
                        catMeta?.dueDateLabel.replaceAll('*', '').trim() ??
                            'Due Date',
                        DateFormat('dd MMM yyyy').format(reminder.dueDate),
                        valueColor: const Color(0xFFDC2626),
                      ),
                      if (reminder.assignedStaffName.isNotEmpty)
                        _DetailLine('Assigned Staff', reminder.assignedStaffName),
                      _DetailLine(
                        'Channels',
                        [
                          if (reminder.inAppChannel) 'In-App & Push',
                          if (reminder.emailChannel)
                            reminder.organizationEmail.isNotEmpty
                                ? 'Email (${reminder.organizationEmail})'
                                : 'Organization Email',
                        ].join(' • '),
                      ),
                    ],
                  ),
                ),

                // Status Action Buttons
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    if (!status.isTerminal) ...[
                      ElevatedButton.icon(
                        onPressed: _isMutating
                            ? null
                            : () => _transition(
                                reminder,
                                'completed',
                                promptTitle: 'Complete Reminder',
                                askNote: true,
                              ),
                        icon: const Icon(
                          Icons.check_circle_outline_rounded,
                          color: Colors.white,
                          size: 18,
                        ),
                        label: const Text(
                          'Complete',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF16A34A),
                        ),
                      ),
                      ElevatedButton.icon(
                        onPressed: _isMutating
                            ? null
                            : () => _transition(
                                reminder,
                                'renewed',
                                promptTitle: 'Mark as Renewed',
                                askNote: true,
                              ),
                        icon: const Icon(
                          Icons.autorenew_rounded,
                          color: Colors.white,
                          size: 18,
                        ),
                        label: const Text(
                          'Mark Renewed',
                          style: TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF0D9488),
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: _isMutating
                            ? null
                            : () => _transition(
                                reminder,
                                'cancelled',
                                promptTitle: 'Cancel Reminder',
                                askNote: true,
                              ),
                        icon: const Icon(
                          Icons.cancel_outlined,
                          color: Color(0xFFDC2626),
                          size: 18,
                        ),
                        label: const Text(
                          'Cancel',
                          style: TextStyle(
                            color: Color(0xFFDC2626),
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ] else
                      OutlinedButton.icon(
                        onPressed: _isMutating
                            ? null
                            : () => _transition(
                                reminder,
                                'upcoming',
                                promptTitle: 'Reopen Reminder',
                              ),
                        icon: const Icon(Icons.replay_rounded, size: 18),
                        label: const Text('Reopen Reminder'),
                      ),
                  ],
                ),

                // Linked Barcode / Asset Card (Live from Barcode_Scanning_Details)
                if (reminder.linkedBarcodeDocId.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  FutureBuilder<BarcodeAssetOption?>(
                    future: ReminderService.instance.fetchBarcodeAssetById(
                      reminder.linkedBarcodeDocId,
                      tenantId: widget.tenantId,
                    ),
                    builder: (ctx, assetSnap) {
                      final asset = assetSnap.data;
                      return _BoxCard(
                        title: 'Linked Barcode / Asset Warranty Record',
                        child: asset == null
                            ? Text(
                                'Asset ID: ${reminder.linkedBarcodeDocId} (${reminder.linkedBarcode})',
                              )
                            : Column(
                                children: [
                                  _DetailLine('Barcode', asset.barcode),
                                  _DetailLine('Product', asset.productName),
                                  if (asset.brandName.isNotEmpty)
                                    _DetailLine('Brand', asset.brandName),
                                  if (asset.modelNumber.isNotEmpty)
                                    _DetailLine('Model', asset.modelNumber),
                                  if (asset.serialNumber.isNotEmpty)
                                    _DetailLine('Serial No', asset.serialNumber),
                                  if (asset.warrantyStartDate != null)
                                    _DetailLine(
                                      'Warranty Start',
                                      DateFormat(
                                        'dd MMM yyyy',
                                      ).format(asset.warrantyStartDate!),
                                    ),
                                  if (asset.warrantyEndDate != null)
                                    _DetailLine(
                                      'Warranty End',
                                      DateFormat(
                                        'dd MMM yyyy',
                                      ).format(asset.warrantyEndDate!),
                                    ),
                                ],
                              ),
                      );
                    },
                  ),
                ],

                // Category-Specific Details
                if (reminder.categoryDetails.entries.any(
                  (e) => e.value != null && e.value.toString().trim().isNotEmpty,
                )) ...[
                  const SizedBox(height: 16),
                  _BoxCard(
                    title: '${reminder.mainCategoryLabel} Details',
                    child: Column(
                      children: reminder.categoryDetails.entries
                          .where(
                            (e) =>
                                e.value != null &&
                                e.value.toString().trim().isNotEmpty,
                          )
                          .map((e) {
                            return _DetailLine(
                              _formatDetailKey(e.key),
                              _formatDetailVal(e.value),
                            );
                          })
                          .toList(),
                    ),
                  ),
                ],

                // Notes & Attachments
                if (reminder.notes.isNotEmpty ||
                    reminder.attachments.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  _BoxCard(
                    title: 'Notes & Attachments',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (reminder.notes.isNotEmpty)
                          Text(
                            reminder.notes,
                            style: const TextStyle(
                              fontSize: 13.5,
                              color: Color(0xFF334155),
                              height: 1.45,
                            ),
                          ),
                        if (reminder.attachments.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          ...reminder.attachments.map(
                            (att) => ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(Icons.attachment_rounded),
                              title: Text(att.name),
                              trailing: const Icon(Icons.open_in_new_rounded, size: 17),
                              onTap: () async {
                                final uri = Uri.tryParse(att.url);
                                if (uri != null) {
                                  await launchUrl(
                                    uri,
                                    mode: LaunchMode.externalApplication,
                                  );
                                }
                              },
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],

                // Notification Delivery Status per Schedule
                const SizedBox(height: 16),
                _BoxCard(
                  title: 'Scheduled Alerts & Delivery Status',
                  child: Column(
                    children: reminder.reminderSchedules.map((s) {
                      final color = s.status == 'sent'
                          ? const Color(0xFF16A34A)
                          : s.status == 'failed'
                          ? const Color(0xFFDC2626)
                          : s.status == 'processing'
                          ? const Color(0xFFD97706)
                          : s.status == 'cancelled'
                          ? const Color(0xFF64748B)
                          : const Color(0xFF0284C7);
                      return Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(Icons.alarm_rounded, size: 16, color: color),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    DateFormat(
                                      'dd MMM yyyy • hh:mm a',
                                    ).format(s.scheduledAt),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: color.withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    s.status.toUpperCase(),
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w800,
                                      color: color,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (s.label.isNotEmpty || s.isPostExpiryFollowUp)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  [
                                    if (s.label.isNotEmpty) s.label,
                                    if (s.isPostExpiryFollowUp)
                                      'Post-expiry follow-up',
                                  ].join(' • '),
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: Color(0xFF64748B),
                                  ),
                                ),
                              ),
                            if (s.sentAt != null ||
                                s.status == 'failed' ||
                                s.inAppDelivered ||
                                s.emailDelivered)
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text(
                                  [
                                    if (s.sentAt != null)
                                      '${s.status == 'failed' ? 'Attempted' : 'Sent'}: ${DateFormat('dd MMM yyyy • hh:mm a').format(s.sentAt!)}',
                                    'In-App: ${s.inAppDelivered ? 'Yes' : 'No'}',
                                    if (s.pushDelivered || s.sentAt != null)
                                      'Push: ${s.pushDelivered ? 'Yes' : 'No'}',
                                    'Email: ${s.emailDelivered ? 'Yes' : 'No'}',
                                  ].join(' | '),
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    color: Color(0xFF475569),
                                  ),
                                ),
                              ),
                            if (s.errorMessage != null &&
                                s.errorMessage!.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  'Note: ${s.errorMessage}',
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    color: Color(0xFFDC2626),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
                ),

                // Reminder History / Audit Trail
                const SizedBox(height: 16),
                _BoxCard(
                  title: 'Reminder History & Audit Trail',
                  child: StreamBuilder<List<ReminderHistoryEntry>>(
                    stream: ReminderService.instance.streamReminderHistory(
                      reminder.id,
                      tenantId: widget.tenantId,
                    ),
                    builder: (ctx, histSnap) {
                      final entries =
                          histSnap.data ?? const <ReminderHistoryEntry>[];
                      if (entries.isEmpty) {
                        return const Text(
                          'No audit entries yet.',
                          style: TextStyle(color: Color(0xFF64748B)),
                        );
                      }
                      return Column(
                        children: entries.map((h) {
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Padding(
                                  padding: EdgeInsets.only(top: 4),
                                  child: Icon(
                                    Icons.circle,
                                    size: 8,
                                    color: Color(0xFF4F46E5),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        h.details,
                                        style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: Color(0xFF0F172A),
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '${h.actorName} • ${DateFormat('dd MMM yyyy • hh:mm a').format(h.timestamp)}',
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          color: Color(0xFF64748B),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          );
                        }).toList(),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 30),
              ],
            ),
          ),
        );
      },
    );
  }

  String _formatDetailKey(String raw) {
    final spaced = raw.replaceAllMapped(
      RegExp(r'([A-Z])'),
      (m) => ' ${m.group(1)}',
    );
    if (spaced.isEmpty) return raw;
    return spaced[0].toUpperCase() + spaced.substring(1);
  }

  String _formatDetailVal(dynamic val) {
    if (val == null) return '—';
    final str = val.toString();
    final dt = DateTime.tryParse(str);
    if (dt != null && str.contains('T')) {
      return DateFormat('dd MMM yyyy').format(dt.toLocal());
    }
    return str;
  }
}

class _BoxCard extends StatelessWidget {
  final String title;
  final Widget child;

  const _BoxCard({required this.title, required this.child});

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
          Text(
            title,
            style: const TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w800,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

class _DetailLine extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;

  const _DetailLine(this.label, this.value, {this.valueColor});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 2,
            child: Text(
              label,
              style: const TextStyle(fontSize: 12.5, color: Color(0xFF64748B)),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 3,
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: valueColor ?? const Color(0xFF0F172A),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
