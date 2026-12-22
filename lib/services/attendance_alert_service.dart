import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:subscription_rooks_app/backend/attendance_backend.dart';
import 'package:subscription_rooks_app/services/firestore_service.dart';
import 'package:subscription_rooks_app/services/notification_service.dart';
import 'package:subscription_rooks_app/services/theme_service.dart';

/// Pure helper returning true when [now] is at or after the daily 4:30 PM cutoff.
bool isAfterAttendanceAlertCutoff(DateTime now) {
  return now.hour > 16 || (now.hour == 16 && now.minute >= 30);
}

/// Pure helper formatting [date] as `yyyy-MM-dd` for daily attendance keys.
String formatAttendanceDateKey(DateTime date) {
  return DateFormat('yyyy-MM-dd').format(date);
}

/// Pure helper computing the next 4:30 PM schedule timestamp relative to [now].
DateTime nextAttendanceAlertDateTime(DateTime now) {
  final todayCutoff = DateTime(now.year, now.month, now.day, 16, 30);
  if (now.isBefore(todayCutoff)) {
    return todayCutoff;
  }
  final tomorrow = now.add(const Duration(days: 1));
  return DateTime(tomorrow.year, tomorrow.month, tomorrow.day, 16, 30);
}

/// Manages the daily 4:30 PM Admin Attendance Missing Alert.
class AttendanceAlertService {
  AttendanceAlertService._internal();
  static final AttendanceAlertService instance =
      AttendanceAlertService._internal();

  Timer? _dailyTimer;
  VoidCallback? _onMissingAttendanceAlert;
  String _activeTenantId = '';
  bool _hasAttendanceFeature = true;
  bool _isChecking = false;

  static String _shownKey(String tenantId, String dateKey) =>
      'attendance_missing_alert_shown_${tenantId}_$dateKey';

  static String _completedKey(String tenantId, String dateKey) =>
      'attendance_completed_${tenantId}_$dateKey';

  /// Starts or refreshes daily 4:30 PM monitoring for the Admin dashboard.
  void startMonitoring({
    required String tenantId,
    required bool hasAttendanceFeature,
    required VoidCallback onMissingAttendanceAlert,
  }) {
    _activeTenantId = tenantId.trim();
    _hasAttendanceFeature = hasAttendanceFeature;
    _onMissingAttendanceAlert = onMissingAttendanceAlert;

    _dailyTimer?.cancel();
    _dailyTimer = null;

    if (!_hasAttendanceFeature ||
        _activeTenantId.isEmpty ||
        _activeTenantId == 'global_user_directory') {
      return;
    }

    final now = DateTime.now();
    if (isAfterAttendanceAlertCutoff(now)) {
      // Already past 4:30 PM today: evaluate immediately, then schedule tomorrow.
      unawaited(checkAndTriggerMissingAttendanceAlert());
    }
    _scheduleNextCutoffTimer(now);
  }

  /// Re-checks attendance alert status when the app returns to foreground.
  void onAppResumed() {
    if (!_hasAttendanceFeature ||
        _activeTenantId.isEmpty ||
        _activeTenantId == 'global_user_directory') {
      return;
    }
    final now = DateTime.now();
    if (isAfterAttendanceAlertCutoff(now)) {
      unawaited(checkAndTriggerMissingAttendanceAlert());
    }
    _scheduleNextCutoffTimer(now);
  }

  void stopMonitoring() {
    _dailyTimer?.cancel();
    _dailyTimer = null;
    _onMissingAttendanceAlert = null;
  }

  void _scheduleNextCutoffTimer(DateTime now) {
    _dailyTimer?.cancel();
    final nextRun = nextAttendanceAlertDateTime(now);
    final delay = nextRun.difference(now);
    _dailyTimer = Timer(delay, () async {
      await checkAndTriggerMissingAttendanceAlert();
      _scheduleNextCutoffTimer(DateTime.now());
    });
  }

  /// Evaluates today's attendance status at/after 4:30 PM and triggers the
  /// in-app alert + notification at most once per day if attendance is missing.
  Future<bool> checkAndTriggerMissingAttendanceAlert({DateTime? nowOverride}) async {
    if (_isChecking ||
        !_hasAttendanceFeature ||
        _activeTenantId.isEmpty ||
        _activeTenantId == 'global_user_directory') {
      return false;
    }

    final now = nowOverride ?? DateTime.now();
    if (!isAfterAttendanceAlertCutoff(now)) {
      return false;
    }

    _isChecking = true;
    try {
      final tenantId = _activeTenantId;
      final dateKey = formatAttendanceDateKey(now);
      final prefs = await SharedPreferences.getInstance();

      if (prefs.getBool(_completedKey(tenantId, dateKey)) == true) {
        return false;
      }
      if (prefs.getBool(_shownKey(tenantId, dateKey)) == true) {
        return false;
      }

      // Check actual daily attendance records in Firestore for today
      final records = await AttendanceBackend.getDailyAttendance(now);
      if (records.isNotEmpty) {
        await prefs.setBool(_completedKey(tenantId, dateKey), true);
        return false;
      }

      // Atomically claim once-per-day notification doc to prevent duplicates
      final notifDocId = 'attendance_missing_$dateKey';
      final notifRef = FirestoreService.instance
          .collection('notifications', tenantId: tenantId)
          .doc(notifDocId);

      final claimed = await FirebaseFirestore.instance.runTransaction<bool>((
        tx,
      ) async {
        final snap = await tx.get(notifRef);
        if (snap.exists) {
          return false;
        }
        tx.set(notifRef, {
          'audience': 'admin',
          'tenantId': tenantId,
          'title': 'Attendance Missing Alert',
          'body':
              'Daily attendance for $dateKey has not been recorded yet. Please mark today\'s attendance.',
          'type': 'attendance_missing',
          'eventId': notifDocId,
          'date': dateKey,
          'timestamp': FieldValue.serverTimestamp(),
          'seen': false,
          'fcmProcessed': true,
          'fcmProcessedAt': FieldValue.serverTimestamp(),
        });
        return true;
      });

      await prefs.setBool(_shownKey(tenantId, dateKey), true);
      if (!claimed) {
        return false;
      }

      await NotificationService.instance.showNotification(
        title: 'Attendance Missing Alert',
        body:
            'Daily attendance for $dateKey has not been recorded yet. Please mark today\'s attendance.',
        data: {
          'type': 'attendance_missing',
          'eventId': notifDocId,
          'notificationId': notifDocId,
          'tenantId': tenantId,
          'role': 'admin',
          'date': dateKey,
        },
      );

      _onMissingAttendanceAlert?.call();
      return true;
    } catch (e) {
      debugPrint('AttendanceAlertService check error: $e');
      return false;
    } finally {
      _isChecking = false;
    }
  }

  /// Marks [date] as having completed attendance so today's alert will not
  /// fire (and clears any pending missing-attendance notification for today).
  Future<void> markAttendanceCompleted({
    required DateTime date,
    String? tenantId,
  }) async {
    try {
      final resolvedTenant = (tenantId ?? ThemeService.instance.databaseName)
          .trim();
      if (resolvedTenant.isEmpty ||
          resolvedTenant == 'global_user_directory') {
        return;
      }
      final dateKey = formatAttendanceDateKey(date);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_completedKey(resolvedTenant, dateKey), true);

      final todayKey = formatAttendanceDateKey(DateTime.now());
      if (dateKey == todayKey) {
        final notifDocId = 'attendance_missing_$dateKey';
        await FirestoreService.instance
            .collection('notifications', tenantId: resolvedTenant)
            .doc(notifDocId)
            .update({
              'seen': true,
              'resolvedAt': FieldValue.serverTimestamp(),
            })
            .catchError((_) {});
      }
    } catch (e) {
      debugPrint('AttendanceAlertService markAttendanceCompleted error: $e');
    }
  }
}
