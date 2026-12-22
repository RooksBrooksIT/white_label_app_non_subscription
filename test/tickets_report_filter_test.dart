import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:subscription_rooks_app/frontend/screens/admin_tickets_report_page.dart';

void main() {
  group('AdminTicketsReportPage helpers', () {
    test('ticketReportMatchesSearch matches Customer ID, Name, Ticket/Booking ID, and Phone', () {
      final ticket = {
        'id': 'AMC001',
        'customerId': 'AMC001',
        'bookingId': 'T013',
        'customerName': 'Abinesh Kumar',
        'mobileNumber': '+91 98765-43210',
      };
      expect(ticketReportMatchesSearch(ticket, 'doc_xyz_99', 'AMC001'), isTrue);
      expect(ticketReportMatchesSearch(ticket, 'doc_xyz_99', 'amc001'), isTrue);
      expect(ticketReportMatchesSearch(ticket, 'doc_xyz_99', 'abinesh'), isTrue);
      expect(
        ticketReportMatchesSearch(ticket, 'doc_xyz_99', 'Abinesh   Kumar'),
        isTrue,
      );
      expect(ticketReportMatchesSearch(ticket, 'doc_xyz_99', 't013'), isTrue);
      expect(ticketReportMatchesSearch(ticket, 'doc_xyz_99', '9876543210'), isTrue);
      expect(ticketReportMatchesSearch(ticket, 'doc_xyz_99', 'other'), isFalse);
      // Random Firestore docId must not cause false-positive match when bookingId exists
      expect(ticketReportMatchesSearch(ticket, 'doc_xyz_99', 'xyz'), isFalse);

      // Empty or whitespace-only query must not match any ticket
      expect(ticketReportMatchesSearch(ticket, 'doc_xyz_99', ''), isFalse);
      expect(ticketReportMatchesSearch(ticket, 'doc_xyz_99', '   '), isFalse);

      // Falls back to docId when explicit booking/ticket ID fields are absent
      final fallbackTicket = {'customerName': 'Cus1', 'phone': '8489044570'};
      expect(ticketReportMatchesSearch(fallbackTicket, 'S0002', 'S0002'), isTrue);
    });

    test('ticketReportMatchesDateFilter filters Today, Month-wise, and Date Range accurately', () {
      final now = DateTime(2026, 12, 19, 15, 0);
      final todayDt = DateTime(2026, 12, 19, 9, 30);
      final earlierMonthDt = DateTime(2026, 12, 5, 11, 0);
      final prevMonthDt = DateTime(2026, 11, 28, 14, 0);

      expect(
        ticketReportMatchesDateFilter(
          todayDt,
          TicketReportDateFilter.today,
          now: now,
        ),
        isTrue,
      );
      expect(
        ticketReportMatchesDateFilter(
          earlierMonthDt,
          TicketReportDateFilter.today,
          now: now,
        ),
        isFalse,
      );

      expect(
        ticketReportMatchesDateFilter(
          earlierMonthDt,
          TicketReportDateFilter.monthWise,
          selectedYear: 2026,
          selectedMonth: 12,
        ),
        isTrue,
      );
      expect(
        ticketReportMatchesDateFilter(
          prevMonthDt,
          TicketReportDateFilter.monthWise,
          selectedYear: 2026,
          selectedMonth: 12,
        ),
        isFalse,
      );

      final range = DateTimeRange(
        start: DateTime(2026, 12, 1),
        end: DateTime(2026, 12, 10),
      );
      expect(
        ticketReportMatchesDateFilter(
          earlierMonthDt,
          TicketReportDateFilter.dateRange,
          dateRange: range,
        ),
        isTrue,
      );
      expect(
        ticketReportMatchesDateFilter(
          todayDt,
          TicketReportDateFilter.dateRange,
          dateRange: range,
        ),
        isFalse,
      );
    });
  });
}
