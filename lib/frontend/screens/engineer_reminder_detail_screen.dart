import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:subscription_rooks_app/models/reminder_model.dart';
import 'package:subscription_rooks_app/services/reminder_service.dart';
import 'package:subscription_rooks_app/services/theme_service.dart';
import 'package:subscription_rooks_app/utils/responsive_wrapper.dart';

/// Read-only Engineer-facing reminder details page opened when an Engineer
/// taps a reminder notification in the notification list or push tray.
/// Never exposes Admin-only reminder management controls or dashboards.
class EngineerReminderDetailScreen extends StatefulWidget {
  final String reminderId;
  final String engineerName;
  final String? engineerId;
  final String? tenantId;
  final String? fallbackTitle;
  final String? fallbackBody;
  final String? fallbackCustomerName;
  final String? fallbackDueDate;

  const EngineerReminderDetailScreen({
    super.key,
    required this.reminderId,
    required this.engineerName,
    this.engineerId,
    this.tenantId,
    this.fallbackTitle,
    this.fallbackBody,
    this.fallbackCustomerName,
    this.fallbackDueDate,
  });

  @override
  State<EngineerReminderDetailScreen> createState() =>
      _EngineerReminderDetailScreenState();
}

class _EngineerReminderDetailScreenState
    extends State<EngineerReminderDetailScreen> {
  String _resolvedTenantId = '';
  String _resolvedEngineerName = '';
  String _resolvedEngineerId = '';
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _resolveIdentity();
  }

  Future<void> _resolveIdentity() async {
    final prefs = await SharedPreferences.getInstance();
    String tenant = (widget.tenantId ?? '').trim();
    if (tenant.isEmpty) {
      tenant = await ReminderService.instance.resolveTenantId();
    }
    String engName = widget.engineerName.trim();
    if (engName.isEmpty) {
      engName =
          (prefs.getString('engineer_name') ?? prefs.getString('userName') ?? '')
              .trim();
    }
    String engId = (widget.engineerId ?? '').trim();
    if (engId.isEmpty) {
      engId =
          (prefs.getString('engineerUserId') ?? prefs.getString('userId') ?? '')
              .trim();
    }
    if (!mounted) return;
    setState(() {
      _resolvedTenantId = tenant;
      _resolvedEngineerName = engName;
      _resolvedEngineerId = engId;
      _initialized = true;
    });
  }

  bool _isAssignedToCurrentEngineer(ReminderRecord reminder) {
    final staffName = reminder.assignedStaffName.trim().toLowerCase();
    final staffId = reminder.assignedStaffId.trim().toLowerCase();
    final currentName = _resolvedEngineerName.trim().toLowerCase();
    final currentId = _resolvedEngineerId.trim().toLowerCase();

    if (staffName.isEmpty && staffId.isEmpty) return false;
    if (currentName.isNotEmpty && staffName == currentName) return true;
    if (currentId.isNotEmpty &&
        (staffId == currentId || staffName == currentId)) {
      return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final primaryColor = ThemeService.instance.primaryColor;
    final reminderId = widget.reminderId.trim();

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        centerTitle: true,
        leading: InkWell(
          onTap: () => Navigator.pop(context),
          borderRadius: BorderRadius.circular(12),
          child: Container(
            margin: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: const Icon(
              Icons.arrow_back_ios_new_rounded,
              size: 15,
              color: Color(0xFF0F172A),
            ),
          ),
        ),
        title: Text(
          'Reminder Details',
          style: GoogleFonts.plusJakartaSans(
            color: const Color(0xFF0F172A),
            fontWeight: FontWeight.w700,
            fontSize: 18,
          ),
        ),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(color: const Color(0xFFE2E8F0), height: 1),
        ),
      ),
      body: ResponsiveWrapper(
        maxWidth: 720,
        child: !_initialized
            ? Center(child: CircularProgressIndicator(color: primaryColor))
            : (reminderId.isEmpty || _resolvedTenantId.isEmpty)
            ? _buildFallbackView(primaryColor)
            : StreamBuilder<ReminderRecord?>(
                stream: ReminderService.instance.streamReminderById(
                  reminderId,
                  tenantId: _resolvedTenantId,
                ),
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting &&
                      !snapshot.hasData) {
                    return Center(
                      child: CircularProgressIndicator(color: primaryColor),
                    );
                  }

                  if (snapshot.hasError) {
                    return _buildFallbackView(primaryColor);
                  }

                  final reminder = snapshot.data;
                  if (reminder == null) {
                    return _buildFallbackView(primaryColor);
                  }

                  if (!_isAssignedToCurrentEngineer(reminder)) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(18),
                              decoration: const BoxDecoration(
                                color: Color(0xFFFEF2F2),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.lock_outline_rounded,
                                color: Color(0xFFDC2626),
                                size: 32,
                              ),
                            ),
                            const SizedBox(height: 16),
                            Text(
                              'Access Restricted',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF0F172A),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'This reminder is assigned to another staff member and cannot be viewed here.',
                              textAlign: TextAlign.center,
                              style: GoogleFonts.inter(
                                fontSize: 13.5,
                                color: const Color(0xFF64748B),
                                height: 1.45,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }

                  return _buildReminderContent(reminder, primaryColor);
                },
              ),
      ),
    );
  }

  Widget _buildFallbackView(Color primaryColor) {
    final title = (widget.fallbackTitle ?? '').trim();
    final body = (widget.fallbackBody ?? '').trim();
    final customerName = (widget.fallbackCustomerName ?? '').trim();
    final dueDate = (widget.fallbackDueDate ?? '').trim();

    if (title.isEmpty && body.isEmpty && customerName.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'Reminder details are currently unavailable.',
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(
              fontSize: 14,
              color: const Color(0xFF64748B),
            ),
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Container(
          padding: const EdgeInsets.all(18),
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
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFEEF2FF),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.notifications_active_rounded,
                      color: Color(0xFF4F46E5),
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      title.isNotEmpty ? title : 'Reminder Alert',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: const Color(0xFF0F172A),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const Divider(height: 1),
              const SizedBox(height: 12),
              if (customerName.isNotEmpty)
                _InfoRow(label: 'Customer', value: customerName),
              if (dueDate.isNotEmpty)
                _InfoRow(
                  label: 'Due Date',
                  value: dueDate,
                  valueColor: const Color(0xFFDC2626),
                ),
              if (body.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  body,
                  style: GoogleFonts.inter(
                    fontSize: 13.5,
                    color: const Color(0xFF475569),
                    height: 1.45,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildReminderContent(ReminderRecord reminder, Color primaryColor) {
    final status = reminder.effectiveStatus;
    final catMeta = reminder.categoryMeta;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: (catMeta?.color ?? const Color(0xFF4F46E5))
                          .withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      catMeta?.icon ?? Icons.notifications_active_rounded,
                      color: catMeta?.color ?? const Color(0xFF4F46E5),
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          reminder.reminderTitle,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 16.5,
                            fontWeight: FontWeight.w800,
                            color: const Color(0xFF0F172A),
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${reminder.mainCategoryLabel} • ${reminder.subcategory}',
                          style: GoogleFonts.inter(
                            fontSize: 12.5,
                            color: const Color(0xFF64748B),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: status.color.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      status.label,
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: status.color,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const Divider(height: 1, color: Color(0xFFE2E8F0)),
              const SizedBox(height: 12),
              _InfoRow(
                label: 'Customer',
                value:
                    '${reminder.customerName} (${reminder.isAmcCustomer ? 'AMC' : 'Normal'})',
              ),
              if (reminder.customerPhone.isNotEmpty)
                _InfoRow(label: 'Customer Phone', value: reminder.customerPhone),
              if (reminder.itemName.isNotEmpty)
                _InfoRow(
                  label: 'Product / Service',
                  value: reminder.itemName,
                ),
              if (reminder.referenceId.isNotEmpty)
                _InfoRow(label: 'Reference ID', value: reminder.referenceId),
              if (reminder.startDate != null)
                _InfoRow(
                  label:
                      catMeta?.startDateLabel.replaceAll('*', '').trim() ??
                      'Start Date',
                  value: DateFormat('dd MMM yyyy').format(reminder.startDate!),
                ),
              _InfoRow(
                label:
                    catMeta?.dueDateLabel.replaceAll('*', '').trim() ??
                    'Due Date',
                value: DateFormat('dd MMM yyyy').format(reminder.dueDate),
                valueColor: const Color(0xFFDC2626),
              ),
              if (reminder.assignedStaffName.isNotEmpty)
                _InfoRow(
                  label: 'Assigned Engineer',
                  value: reminder.assignedStaffName,
                  valueColor: primaryColor,
                ),
            ],
          ),
        ),
        if (reminder.categoryDetails.isNotEmpty) ...[
          const SizedBox(height: 14),
          _SectionCard(
            title: '${reminder.mainCategoryLabel} Details',
            child: Column(
              children: reminder.categoryDetails.entries.map((e) {
                return _InfoRow(
                  label: _formatDetailKey(e.key),
                  value: _formatDetailValue(e.value),
                );
              }).toList(),
            ),
          ),
        ],
        if (reminder.notes.isNotEmpty) ...[
          const SizedBox(height: 14),
          _SectionCard(
            title: 'Notes',
            child: Text(
              reminder.notes,
              style: GoogleFonts.inter(
                fontSize: 13.5,
                color: const Color(0xFF334155),
                height: 1.45,
              ),
            ),
          ),
        ],
        if (reminder.reminderSchedules.isNotEmpty) ...[
          const SizedBox(height: 14),
          _SectionCard(
            title: 'Reminder Schedules',
            child: Column(
              children: reminder.reminderSchedules.map((s) {
                final color = s.status == 'sent'
                    ? const Color(0xFF16A34A)
                    : s.status == 'failed'
                    ? const Color(0xFFDC2626)
                    : s.status == 'cancelled'
                    ? const Color(0xFF64748B)
                    : const Color(0xFF0284C7);
                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.alarm_rounded, size: 16, color: color),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              DateFormat(
                                'dd MMM yyyy • hh:mm a',
                              ).format(s.scheduledAt),
                              style: GoogleFonts.inter(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF0F172A),
                              ),
                            ),
                            if (s.label.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                s.label,
                                style: GoogleFonts.inter(
                                  fontSize: 11.5,
                                  color: const Color(0xFF64748B),
                                ),
                              ),
                            ],
                          ],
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
                          style: GoogleFonts.inter(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: color,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ),
        ],
        const SizedBox(height: 24),
      ],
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

  String _formatDetailValue(dynamic val) {
    if (val == null) return '—';
    final str = val.toString();
    final dt = DateTime.tryParse(str);
    if (dt != null && str.contains('T')) {
      return DateFormat('dd MMM yyyy').format(dt.toLocal());
    }
    return str;
  }
}

class _SectionCard extends StatelessWidget {
  final String title;
  final Widget child;

  const _SectionCard({required this.title, required this.child});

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
            style: GoogleFonts.plusJakartaSans(
              fontSize: 14.5,
              fontWeight: FontWeight.w800,
              color: const Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;

  const _InfoRow({
    required this.label,
    required this.value,
    this.valueColor,
  });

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
              style: GoogleFonts.inter(
                fontSize: 12.5,
                color: const Color(0xFF64748B),
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 3,
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: GoogleFonts.inter(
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
