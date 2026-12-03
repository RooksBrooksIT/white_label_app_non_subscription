import 'dart:async';
import 'package:flutter/material.dart';
import 'package:subscription_rooks_app/models/reminder_model.dart';
import 'package:subscription_rooks_app/services/firestore_service.dart';
import 'package:subscription_rooks_app/services/reminder_service.dart';
import 'package:subscription_rooks_app/services/theme_service.dart';
import 'package:subscription_rooks_app/subscription/subscription_plans_screen.dart';
import 'package:subscription_rooks_app/utils/responsive_wrapper.dart';

/// Shared access gate for all Reminders screens.
/// Validates subscription eligibility (Platinum plan or active Free Trial)
/// against both the live Firestore subscription stream and the backend Cloud Function.
class ReminderAccessGate extends StatefulWidget {
  final Widget Function(
    BuildContext context,
    RemindersAccessResult access,
    String tenantId,
  )
  builder;
  final String title;

  const ReminderAccessGate({
    super.key,
    required this.builder,
    this.title = 'Reminders',
  });

  @override
  State<ReminderAccessGate> createState() => _ReminderAccessGateState();
}

class _ReminderAccessGateState extends State<ReminderAccessGate> {
  String _tenantId = '';
  bool _isChecking = true;
  RemindersAccessResult? _accessResult;
  StreamSubscription<Map<String, dynamic>?>? _subSubscription;

  @override
  void initState() {
    super.initState();
    _initAccessValidation();
  }

  @override
  void dispose() {
    _subSubscription?.cancel();
    super.dispose();
  }

  Future<void> _initAccessValidation() async {
    final tenantId = await ReminderService.instance.resolveTenantId();
    if (!mounted) return;
    setState(() => _tenantId = tenantId);

    // 1. Live subscription stream for instant UI lock on downgrade/expiry
    if (tenantId.isNotEmpty) {
      _subSubscription = FirestoreService.instance
          .streamTenantSubscription(tenantId)
          .listen((subData) {
            final localResult = ReminderService.evaluateSubscriptionMap(
              subData,
            );
            if (!mounted) return;
            setState(() {
              _accessResult = RemindersAccessResult(
                eligible: localResult.eligible,
                planName: localResult.planName ?? _accessResult?.planName,
                status: localResult.status,
                expiresAt: localResult.expiresAt,
                reason: localResult.reason,
                organizationEmail:
                    localResult.organizationEmail ??
                    _accessResult?.organizationEmail,
              );
            });
          });
    }

    // 2. Authoritative backend validation
    final backendResult = await ReminderService.instance.verifyAccess(
      tenantId: tenantId,
    );
    if (!mounted) return;
    setState(() {
      _accessResult = backendResult;
      _isChecking = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final primaryColor = ThemeService.instance.primaryColor;

    if (_isChecking && _accessResult == null) {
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
          title: Text(
            widget.title,
            style: const TextStyle(
              color: Color(0xFF0F172A),
              fontWeight: FontWeight.w800,
              fontSize: 18,
            ),
          ),
        ),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(color: primaryColor),
              const SizedBox(height: 16),
              const Text(
                'Verifying subscription eligibility...',
                style: TextStyle(
                  color: Color(0xFF64748B),
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final access =
        _accessResult ??
        const RemindersAccessResult(
          eligible: false,
          status: 'inactive',
          reason:
              'Reminders are available only on the Platinum plan or active Free Trial.',
        );

    if (!access.eligible) {
      return ReminderUpgradeScreen(
        title: widget.title,
        access: access,
        onRefresh: _initAccessValidation,
      );
    }

    return widget.builder(context, access, _tenantId);
  }
}

class ReminderUpgradeScreen extends StatelessWidget {
  final String title;
  final RemindersAccessResult access;
  final VoidCallback? onRefresh;

  const ReminderUpgradeScreen({
    super.key,
    required this.title,
    required this.access,
    this.onRefresh,
  });

  @override
  Widget build(BuildContext context) {
    final primaryColor = ThemeService.instance.primaryColor;
    final secondaryColor = ThemeService.instance.secondaryColor;
    final currentPlan = access.planName?.trim().isNotEmpty == true
        ? access.planName!
        : 'Current Plan';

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
        title: Text(
          title,
          style: const TextStyle(
            color: Color(0xFF0F172A),
            fontWeight: FontWeight.w800,
            fontSize: 18,
          ),
        ),
      ),
      body: ResponsiveWrapper(
        maxWidth: 680,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                  boxShadow: [
                    BoxShadow(
                      color: primaryColor.withValues(alpha: 0.08),
                      blurRadius: 24,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: Column(
                  children: [
                    Container(
                      width: 72,
                      height: 72,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            const Color(0xFF4F46E5).withValues(alpha: 0.16),
                            primaryColor.withValues(alpha: 0.08),
                          ],
                        ),
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(
                          color: const Color(0xFF4F46E5).withValues(alpha: 0.25),
                          width: 1.5,
                        ),
                      ),
                      child: const Icon(
                        Icons.workspace_premium_rounded,
                        color: Color(0xFF4F46E5),
                        size: 36,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEEF2FF),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: const Color(0xFF4F46E5).withValues(alpha: 0.3),
                        ),
                      ),
                      child: const Text(
                        'PLATINUM FEATURE',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF4F46E5),
                          letterSpacing: 0.8,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'Upgrade to Unlock Reminders',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF0F172A),
                        letterSpacing: -0.4,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      access.reason ??
                          'Products Reminders and Work Reminders are available exclusively on the Platinum subscription plan or during an active 7-Day Free Trial.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 14,
                        color: Color(0xFF64748B),
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 20),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.info_outline_rounded,
                            color: Color(0xFF64748B),
                            size: 20,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Active Plan: $currentPlan (${access.status.toUpperCase()})',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF334155),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 22),
                    _buildFeatureRow(
                      Icons.inventory_2_rounded,
                      'Products Reminders',
                      'Schedule warranty expiry & software renewal reminders for AMC and normal customers.',
                    ),
                    const SizedBox(height: 12),
                    _buildFeatureRow(
                      Icons.event_note_rounded,
                      'Work Reminders',
                      'Plan organization tasks with exact reminder dates, times, and advance alerts.',
                    ),
                    const SizedBox(height: 12),
                    _buildFeatureRow(
                      Icons.notifications_active_rounded,
                      'App Push & Email Alerts',
                      'Receive background push alerts and branded email notifications automatically.',
                    ),
                    const SizedBox(height: 26),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => SubscriptionPlansScreen(
                                currentPlanName: access.planName,
                                hideTrial: true,
                              ),
                            ),
                          ).then((_) => onRefresh?.call());
                        },
                        icon: const Icon(
                          Icons.upgrade_rounded,
                          color: Colors.white,
                        ),
                        label: const Text(
                          'Upgrade to Platinum',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: secondaryColor.computeLuminance() < 0.7
                              ? primaryColor
                              : const Color(0xFF4F46E5),
                          padding: const EdgeInsets.symmetric(vertical: 15),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          elevation: 0,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text(
                        'Back to Dashboard',
                        style: TextStyle(
                          color: Color(0xFF64748B),
                          fontWeight: FontWeight.w600,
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
    );
  }

  Widget _buildFeatureRow(IconData icon, String title, String subtitle) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: const Color(0xFFEEF2FF),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, size: 18, color: const Color(0xFF4F46E5)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF0F172A),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: const TextStyle(
                  fontSize: 12.5,
                  color: Color(0xFF64748B),
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
