import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:subscription_rooks_app/frontend/screens/reminders/reminder_dashboard_screen.dart';
import 'package:subscription_rooks_app/models/reminder_model.dart';
import 'package:subscription_rooks_app/services/reminder_service.dart';

void main() {
  group('ReminderService subscription eligibility', () {
    test('allows active Platinum plan and active Free Trial', () {
      final future = Timestamp.fromDate(
        DateTime.now().toUtc().add(const Duration(days: 30)),
      );

      expect(
        ReminderService.evaluateSubscriptionMap({
          'planName': 'Platinum',
          'status': 'active',
          'expiresAt': future,
        }).eligible,
        isTrue,
      );

      expect(
        ReminderService.evaluateSubscriptionMap({
          'planName': 'Platinum – 2 Years',
          'status': 'active',
          'expiresAt': future,
        }).eligible,
        isTrue,
      );

      expect(
        ReminderService.evaluateSubscriptionMap({
          'planName': '7-Day Free Trial',
          'status': 'active',
          'expiresAt': future,
        }).eligible,
        isTrue,
      );
    });

    test('restricts Silver, Gold, Enterprise, expired, and null plans', () {
      final future = Timestamp.fromDate(
        DateTime.now().toUtc().add(const Duration(days: 30)),
      );
      final past = Timestamp.fromDate(
        DateTime.now().toUtc().subtract(const Duration(days: 1)),
      );

      for (final plan in ['Silver', 'Gold', 'Enterprise']) {
        expect(
          ReminderService.evaluateSubscriptionMap({
            'planName': plan,
            'status': 'active',
            'expiresAt': future,
          }).eligible,
          isFalse,
        );
      }

      expect(
        ReminderService.evaluateSubscriptionMap({
          'planName': 'Platinum',
          'status': 'expired',
          'expiresAt': past,
        }).eligible,
        isFalse,
      );
      expect(
        ReminderService.evaluateSubscriptionMap({
          'planName': '7-Day Free Trial',
          'status': 'active',
          'expiresAt': past,
        }).eligible,
        isFalse,
      );
      expect(ReminderService.evaluateSubscriptionMap(null).eligible, isFalse);
    });
  });

  group('ReminderCategoryCatalog specification parity', () {
    test('contains all 6 required main categories and their subcategories', () {
      expect(ReminderCategoryCatalog.categories.length, 6);
      expect(
        ReminderCategoryCatalog.categories.map((c) => c.key).toList(),
        [
          'software_renewal',
          'amc_renewal',
          'service_renewal',
          'license_renewal',
          'certificate_renewal',
          'equipment_maintenance',
        ],
      );

      expect(
        ReminderCategoryCatalog.byKey('software_renewal')!.subcategories,
        contains('Antivirus / Endpoint Security'),
      );
      expect(
        ReminderCategoryCatalog.byKey('amc_renewal')!.subcategories,
        contains('CCTV AMC'),
      );
      expect(
        ReminderCategoryCatalog.byKey('service_renewal')!.subcategories,
        contains('IT Support Contract'),
      );
      expect(
        ReminderCategoryCatalog.byKey('license_renewal')!.subcategories,
        contains('Business / Trade License'),
      );
      expect(
        ReminderCategoryCatalog.byKey('certificate_renewal')!.subcategories,
        contains('SSL / TLS Certificate'),
      );
      expect(
        ReminderCategoryCatalog.byKey('equipment_maintenance')!.subcategories,
        contains('UPS / Battery Maintenance'),
      );
    });
  });

  group('ReminderRecord lifecycle statuses', () {
    ReminderRecord buildRecord({
      required DateTime dueDate,
      String rawStatus = 'upcoming',
      List<ReminderScheduleEntry> schedules = const [],
    }) {
      return ReminderRecord(
        id: 'rem_1',
        tenantId: 'tenant_1',
        reminderTitle: 'Acme — Antivirus',
        customerType: 'amc',
        customerId: 'AMC001',
        customerName: 'Acme Corp',
        customerPhone: '9876543210',
        customerEmail: 'acme@example.com',
        mainCategory: 'software_renewal',
        mainCategoryLabel: 'Software Renewal',
        subcategory: 'Antivirus / Endpoint Security',
        itemName: 'QuickHeal Pro',
        dueDate: dueDate,
        reminderSchedules: schedules,
        rawStatus: rawStatus,
      );
    }

    test('computes upcoming, dueSoon, notified, expired, and terminal states', () {
      final now = DateTime.now();

      expect(
        buildRecord(
          dueDate: now.add(const Duration(days: 30)),
          schedules: [
            ReminderScheduleEntry(
              scheduleId: 's1',
              scheduledAt: now.add(const Duration(days: 20)),
            ),
          ],
        ).effectiveStatus,
        ReminderStatus.upcoming,
      );

      expect(
        buildRecord(
          dueDate: now.add(const Duration(days: 3)),
          schedules: [
            ReminderScheduleEntry(
              scheduleId: 's1',
              scheduledAt: now.add(const Duration(days: 2)),
            ),
          ],
        ).effectiveStatus,
        ReminderStatus.dueSoon,
      );

      expect(
        buildRecord(
          dueDate: now.add(const Duration(days: 15)),
          schedules: [
            ReminderScheduleEntry(
              scheduleId: 's1',
              scheduledAt: now.subtract(const Duration(hours: 1)),
              status: 'sent',
            ),
          ],
        ).effectiveStatus,
        ReminderStatus.notified,
      );

      expect(
        buildRecord(
          dueDate: now.subtract(const Duration(days: 2)),
          rawStatus: 'upcoming',
        ).effectiveStatus,
        ReminderStatus.expired,
      );

      expect(
        buildRecord(
          dueDate: now.subtract(const Duration(days: 2)),
          rawStatus: 'completed',
        ).effectiveStatus,
        ReminderStatus.completed,
      );

      expect(
        buildRecord(
          dueDate: now.add(const Duration(days: 5)),
          rawStatus: 'renewed',
        ).effectiveStatus,
        ReminderStatus.renewed,
      );

      expect(
        buildRecord(
          dueDate: now.add(const Duration(days: 5)),
          rawStatus: 'cancelled',
        ).effectiveStatus,
        ReminderStatus.cancelled,
      );
    });
  });

  group('ReminderService error formatting', () {
    test('translates raw NOT_FOUND and Firebase errors cleanly', () {
      final rawNotFound = FirebaseFunctionsException(
        code: 'not-found',
        message: 'NOT_FOUND',
      );
      final formatted = ReminderService.formatErrorMessage(rawNotFound);
      expect(formatted, isNot(equals('NOT_FOUND')));
      expect(formatted.toLowerCase(), contains('not found'));

      const customOp = ReminderOperationException(
        'Software Vendor Name is required when Vendor is selected.',
      );
      expect(
        ReminderService.formatErrorMessage(customOp),
        'Software Vendor Name is required when Vendor is selected.',
      );

      final detailedNotFound = FirebaseFunctionsException(
        code: 'not-found',
        message: 'Customer record no longer exists.',
      );
      expect(
        ReminderService.formatErrorMessage(detailedNotFound),
        'Customer record no longer exists.',
      );
    });
  });

  group('ReminderService new customer validation and ID generation', () {
    test('validates required customer name, 10-digit mobile, and optional email', () {
      expect(ReminderService.validateNewCustomerName(''), isNotNull);
      expect(ReminderService.validateNewCustomerName('   '), isNotNull);
      expect(ReminderService.validateNewCustomerName('Acme Corp'), isNull);

      expect(ReminderService.validateNewCustomerMobile(''), isNotNull);
      expect(ReminderService.validateNewCustomerMobile('987654321'), isNotNull);
      expect(
        ReminderService.validateNewCustomerMobile('98765abcde'),
        isNotNull,
      );
      expect(
        ReminderService.validateNewCustomerMobile('9876543210'),
        isNull,
      );

      expect(ReminderService.validateNewCustomerOptionalEmail(''), isNull);
      expect(ReminderService.validateNewCustomerOptionalEmail(null), isNull);
      expect(
        ReminderService.validateNewCustomerOptionalEmail('invalid-email'),
        isNotNull,
      );
      expect(
        ReminderService.validateNewCustomerOptionalEmail('user @test.com'),
        isNotNull,
      );
      expect(
        ReminderService.validateNewCustomerOptionalEmail('ops@servnex.in'),
        isNull,
      );
    });

    test('generates sequential AMC and Normal customer IDs matching ServNex', () {
      expect(ReminderService.computeNextAmcCustomerId([]), 'AMC001');
      expect(
        ReminderService.computeNextAmcCustomerId(['AMC001', 'AMC009', 'OLD']),
        'AMC010',
      );
      expect(
        ReminderService.computeNextAmcCustomerId(['AMC099', 'AMC105']),
        'AMC106',
      );

      expect(
        ReminderService.parseHighestNormalCustomerNumber([]),
        0,
      );
      expect(
        ReminderService.parseHighestNormalCustomerNumber([
          'C0001',
          'C0014',
          'AMC099',
        ]),
        14,
      );
      expect(ReminderService.formatNormalCustomerId(1), 'C0001');
      expect(ReminderService.formatNormalCustomerId(15), 'C0015');
    });
  });

  group('ReminderTicketContext prefill and normalization', () {
    test('normalizes customer types cleanly to amc or normal', () {
      const amcUpper = ReminderTicketContext(
        ticketId: 'S0010',
        customerType: 'AMC',
      );
      const normalExisting = ReminderTicketContext(
        ticketId: 'S0011',
        customerType: 'existing',
      );
      const normalNew = ReminderTicketContext(
        ticketId: 'S0012',
        customerType: 'new',
      );

      expect(amcUpper.normalizedCustomerType, 'amc');
      expect(normalExisting.normalizedCustomerType, 'normal');
      expect(normalNew.normalizedCustomerType, 'normal');
    });

    test('suggests appropriate categories, subcategories, item names, and notes', () {
      const antivirusTicket = ReminderTicketContext(
        ticketId: 'D0042',
        customerType: 'normal',
        jobType: 'Delivery',
        deviceType: 'Antivirus License',
        deviceBrand: 'QuickHeal',
        issueDescription: '1 year antivirus renewal installation',
        assignedEmployee: 'Karthik',
      );
      expect(antivirusTicket.suggestedMainCategory, 'software_renewal');
      expect(
        antivirusTicket.suggestedSubcategory,
        'Antivirus / Endpoint Security',
      );
      expect(antivirusTicket.suggestedItemName, 'QuickHeal Antivirus License');
      expect(antivirusTicket.cleanAssignedEmployee, 'Karthik');
      expect(antivirusTicket.suggestedNotes, contains('D0042'));

      const amcCctvTicket = ReminderTicketContext(
        ticketId: 'S0099',
        customerType: 'amc',
        jobType: 'Service',
        deviceType: 'CCTV DVR',
        deviceBrand: 'Hikvision',
        assignedEmployee: 'Not Assigned',
      );
      expect(amcCctvTicket.suggestedMainCategory, 'amc_renewal');
      expect(amcCctvTicket.suggestedSubcategory, 'CCTV AMC');
      expect(amcCctvTicket.cleanAssignedEmployee, isEmpty);

      const fallbackTicket = ReminderTicketContext(
        ticketId: 'S0105',
        customerType: 'normal',
        jobType: 'Service',
        deviceType: 'N/A',
        deviceBrand: 'N/A',
        issueDescription: '',
      );
      expect(fallbackTicket.suggestedMainCategory, 'service_renewal');
      expect(fallbackTicket.suggestedItemName, 'Ticket S0105');
    });
  });

  group('ReminderDashboardTab classification', () {
    ReminderRecord buildRecord({
      String rawStatus = 'upcoming',
      required DateTime dueDate,
      List<ReminderScheduleEntry> schedules = const [],
    }) {
      return ReminderRecord(
        id: 'rem_1',
        tenantId: 'tenant_1',
        reminderTitle: 'Test Reminder',
        customerType: 'normal',
        customerId: 'C0001',
        customerName: 'Acme Corp',
        customerPhone: '9876543210',
        customerEmail: 'ops@acme.test',
        mainCategory: 'software_renewal',
        mainCategoryLabel: 'Software Renewal',
        subcategory: 'Antivirus / Endpoint Security',
        itemName: 'Endpoint AV',
        dueDate: dueDate,
        rawStatus: rawStatus,
        reminderSchedules: schedules,
      );
    }

    test('places future-dated active and future-scheduled reminders in Upcoming tab and completed in Completed tab', () {
      final now = DateTime(2026, 12, 2, 14, 0);

      final futureDue = buildRecord(
        rawStatus: 'upcoming',
        dueDate: DateTime(2026, 12, 10),
      );
      expect(
        matchesReminderDashboardTab(futureDue, ReminderDashboardTab.upcoming, now: now),
        isTrue,
      );
      expect(
        matchesReminderDashboardTab(futureDue, ReminderDashboardTab.completed, now: now),
        isFalse,
      );

      final notifiedStillActive = buildRecord(
        rawStatus: 'notified',
        dueDate: DateTime(2026, 12, 4),
      );
      expect(
        matchesReminderDashboardTab(notifiedStillActive, ReminderDashboardTab.upcoming, now: now),
        isTrue,
      );

      final postExpiryFutureAlert = buildRecord(
        rawStatus: 'upcoming',
        dueDate: DateTime(2026, 11, 25),
        schedules: [
          ReminderScheduleEntry(
            scheduleId: 's1',
            scheduledAt: DateTime(2026, 12, 5, 10, 0),
            isPostExpiryFollowUp: true,
            status: 'pending',
          ),
        ],
      );
      expect(
        matchesReminderDashboardTab(postExpiryFutureAlert, ReminderDashboardTab.upcoming, now: now),
        isTrue,
      );

      final completed = buildRecord(
        rawStatus: 'completed',
        dueDate: DateTime(2026, 12, 10),
      );
      expect(
        matchesReminderDashboardTab(completed, ReminderDashboardTab.upcoming, now: now),
        isFalse,
      );
      expect(
        matchesReminderDashboardTab(completed, ReminderDashboardTab.completed, now: now),
        isTrue,
      );

      final pastExpired = buildRecord(
        rawStatus: 'upcoming',
        dueDate: DateTime(2026, 11, 20),
      );
      expect(
        matchesReminderDashboardTab(pastExpired, ReminderDashboardTab.upcoming, now: now),
        isFalse,
      );
      expect(
        matchesReminderDashboardTab(pastExpired, ReminderDashboardTab.completed, now: now),
        isFalse,
      );

      final cancelled = buildRecord(
        rawStatus: 'cancelled',
        dueDate: DateTime(2026, 12, 20),
      );
      expect(
        matchesReminderDashboardTab(cancelled, ReminderDashboardTab.upcoming, now: now),
        isFalse,
      );
      expect(
        matchesReminderDashboardTab(cancelled, ReminderDashboardTab.completed, now: now),
        isFalse,
      );
    });
  });

  group('computeReminderPagination', () {
    test('calculates 10-card slices and clamps out-of-range pages cleanly', () {
      final empty = computeReminderPagination(totalCount: 0, requestedPage: 1);
      expect(empty.currentPage, 1);
      expect(empty.totalPages, 1);
      expect(empty.startIndex, 0);
      expect(empty.endIndex, 0);

      final singlePage = computeReminderPagination(
        totalCount: 10,
        requestedPage: 2,
      );
      expect(singlePage.totalPages, 1);
      expect(singlePage.currentPage, 1);
      expect(singlePage.startIndex, 0);
      expect(singlePage.endIndex, 10);

      final pageOne = computeReminderPagination(
        totalCount: 23,
        requestedPage: 1,
      );
      expect(pageOne.totalPages, 3);
      expect(pageOne.currentPage, 1);
      expect(pageOne.startIndex, 0);
      expect(pageOne.endIndex, 10);

      final pageThree = computeReminderPagination(
        totalCount: 23,
        requestedPage: 5,
      );
      expect(pageThree.totalPages, 3);
      expect(pageThree.currentPage, 3);
      expect(pageThree.startIndex, 20);
      expect(pageThree.endIndex, 23);
    });
  });

  group('Rescheduled tab & one-month renewal highlight', () {
    ReminderRecord buildRecord({
      required String rawStatus,
      required DateTime dueDate,
      List<ReminderScheduleEntry> schedules = const [],
    }) {
      return ReminderRecord(
        id: 'R900',
        tenantId: 't1',
        reminderTitle: 'Test Reminder',
        customerType: 'normal',
        customerId: 'c1',
        customerName: 'Alice',
        customerPhone: '9876543210',
        customerEmail: 'a@example.com',
        mainCategory: 'software_renewal',
        mainCategoryLabel: 'Software Renewal',
        subcategory: 'Antivirus',
        itemName: 'Norton',
        dueDate: dueDate,
        reminderSchedules: schedules,
        inAppChannel: true,
        emailChannel: false,
        rawStatus: rawStatus,
      );
    }

    test('places rescheduled reminders only in Rescheduled tab until terminal', () {
      final now = DateTime(2026, 12, 19, 10, 0);
      final rescheduled = buildRecord(
        rawStatus: 'upcoming',
        dueDate: DateTime(2026, 12, 28),
        schedules: [
          ReminderScheduleEntry(
            scheduleId: 'sch_1',
            scheduledAt: DateTime(2026, 12, 28, 10, 0),
            label: 'Rescheduled',
            status: 'pending',
          ),
        ],
      );

      expect(
        matchesReminderDashboardTab(rescheduled, ReminderDashboardTab.rescheduled, now: now),
        isTrue,
      );
      expect(
        matchesReminderDashboardTab(rescheduled, ReminderDashboardTab.upcoming, now: now),
        isFalse,
      );
      expect(
        matchesReminderDashboardTab(rescheduled, ReminderDashboardTab.completed, now: now),
        isFalse,
      );

      final completedRescheduled = buildRecord(
        rawStatus: 'completed',
        dueDate: DateTime(2026, 12, 28),
        schedules: rescheduled.reminderSchedules,
      );
      expect(
        matchesReminderDashboardTab(completedRescheduled, ReminderDashboardTab.rescheduled, now: now),
        isFalse,
      );
      expect(
        matchesReminderDashboardTab(completedRescheduled, ReminderDashboardTab.completed, now: now),
        isTrue,
      );
    });

    test('highlights active reminders due within one month', () {
      final now = DateTime(2026, 12, 19, 10, 0);
      final dueInTwoWeeks = buildRecord(
        rawStatus: 'upcoming',
        dueDate: DateTime(2027, 1, 2),
      );
      final dueInOneMonthExact = buildRecord(
        rawStatus: 'upcoming',
        dueDate: DateTime(2027, 1, 19),
      );
      final dueMoreThanOneMonth = buildRecord(
        rawStatus: 'upcoming',
        dueDate: DateTime(2027, 1, 25),
      );
      final completedDueSoon = buildRecord(
        rawStatus: 'completed',
        dueDate: DateTime(2026, 12, 22),
      );
      final pastDue = buildRecord(
        rawStatus: 'upcoming',
        dueDate: DateTime(2026, 12, 10),
      );

      expect(isRenewalDueWithinOneMonth(dueInTwoWeeks, now: now), isTrue);
      expect(isRenewalDueWithinOneMonth(dueInOneMonthExact, now: now), isTrue);
      expect(isRenewalDueWithinOneMonth(dueMoreThanOneMonth, now: now), isFalse);
      expect(isRenewalDueWithinOneMonth(completedDueSoon, now: now), isFalse);
      expect(isRenewalDueWithinOneMonth(pastDue, now: now), isFalse);
    });
  });
}
