import 'package:flutter_test/flutter_test.dart';
import 'package:subscription_rooks_app/services/attendance_alert_service.dart';

void main() {
  group('AttendanceAlertService helpers', () {
    test('isAfterAttendanceAlertCutoff returns true at and after 4:30 PM only', () {
      expect(
        isAfterAttendanceAlertCutoff(DateTime(2026, 12, 19, 16, 29)),
        isFalse,
      );
      expect(
        isAfterAttendanceAlertCutoff(DateTime(2026, 12, 19, 16, 30)),
        isTrue,
      );
      expect(
        isAfterAttendanceAlertCutoff(DateTime(2026, 12, 19, 18, 0)),
        isTrue,
      );
    });

    test('nextAttendanceAlertDateTime schedules today at 16:30 before cutoff and tomorrow at 16:30 at/after cutoff', () {
      final beforeCutoff = DateTime(2026, 12, 19, 10, 15);
      expect(
        nextAttendanceAlertDateTime(beforeCutoff),
        DateTime(2026, 12, 19, 16, 30),
      );

      final atCutoff = DateTime(2026, 12, 19, 16, 30);
      expect(
        nextAttendanceAlertDateTime(atCutoff),
        DateTime(2026, 12, 20, 16, 30),
      );

      final afterCutoff = DateTime(2026, 12, 19, 20, 0);
      expect(
        nextAttendanceAlertDateTime(afterCutoff),
        DateTime(2026, 12, 20, 16, 30),
      );
    });

    test('formatAttendanceDateKey formats yyyy-MM-dd consistently', () {
      expect(
        formatAttendanceDateKey(DateTime(2026, 12, 5)),
        '2026-12-05',
      );
    });
  });
}
