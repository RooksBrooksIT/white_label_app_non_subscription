import 'package:flutter_test/flutter_test.dart';
import 'package:subscription_rooks_app/frontend/screens/admin_tickets_overview.dart';
import 'package:subscription_rooks_app/services/notification_service.dart';

void main() {
  group('All Tickets computeTicketPagination', () {
    test('handles empty list safely', () {
      final slice = computeTicketPagination(
        totalCount: 0,
        requestedPage: 3,
        pageSize: 10,
      );
      expect(slice.currentPage, 1);
      expect(slice.totalPages, 1);
      expect(slice.startIndex, 0);
      expect(slice.endIndex, 0);
    });

    test('computes 10 items per page and exact final partial page', () {
      final page1 = computeTicketPagination(
        totalCount: 25,
        requestedPage: 1,
        pageSize: 10,
      );
      expect(page1.currentPage, 1);
      expect(page1.totalPages, 3);
      expect(page1.startIndex, 0);
      expect(page1.endIndex, 10);

      final page2 = computeTicketPagination(
        totalCount: 25,
        requestedPage: 2,
        pageSize: 10,
      );
      expect(page2.currentPage, 2);
      expect(page2.startIndex, 10);
      expect(page2.endIndex, 20);

      final page3 = computeTicketPagination(
        totalCount: 25,
        requestedPage: 3,
        pageSize: 10,
      );
      expect(page3.currentPage, 3);
      expect(page3.startIndex, 20);
      expect(page3.endIndex, 25);
    });

    test('clamps out-of-range page numbers when filters reduce total items', () {
      final belowRange = computeTicketPagination(
        totalCount: 18,
        requestedPage: 0,
        pageSize: 10,
      );
      expect(belowRange.currentPage, 1);
      expect(belowRange.startIndex, 0);
      expect(belowRange.endIndex, 10);

      final aboveRange = computeTicketPagination(
        totalCount: 8,
        requestedPage: 4,
        pageSize: 10,
      );
      expect(aboveRange.currentPage, 1);
      expect(aboveRange.totalPages, 1);
      expect(aboveRange.startIndex, 0);
      expect(aboveRange.endIndex, 8);
    });
  });

  group('All Tickets category and status filters', () {
    test('default All category shows both Service and Product tickets, and tabs filter accurately', () {
      final serviceTicket = {'bookingId': 'S0012', 'jobType': 'Service'};
      final productTicket = {'bookingId': 'P0004', 'jobType': 'Product'};
      final deliveryTicket = {'bookingId': 'D0009', 'jobType': 'Delivery'};

      expect(matchesTicketCategoryFilter(serviceTicket, 'S0012', 'All'), isTrue);
      expect(matchesTicketCategoryFilter(productTicket, 'P0004', 'All'), isTrue);
      expect(matchesTicketCategoryFilter(deliveryTicket, 'D0009', 'All'), isTrue);

      expect(matchesTicketCategoryFilter(serviceTicket, 'S0012', 'Service'), isTrue);
      expect(matchesTicketCategoryFilter(productTicket, 'P0004', 'Service'), isFalse);

      expect(matchesTicketCategoryFilter(serviceTicket, 'S0012', 'Product'), isFalse);
      expect(matchesTicketCategoryFilter(productTicket, 'P0004', 'Product'), isTrue);
      expect(matchesTicketCategoryFilter(deliveryTicket, 'D0009', 'Product'), isTrue);
    });

    test('status filters match Not Assigned, Assigned, Completed, Cancelled, and Others accurately', () {
      final notAssignedEmpty = <String, dynamic>{'bookingId': 'S0001'};
      final assigned = {'engineerStatus': 'Assigned'};
      final completedDelivered = {'adminStatus': 'Delivered', 'orderDelivered': true};
      final cancelled = {'customerStatus': 'Cancelled', 'isCancelled': true};
      final spares = {'engineerStatus': 'Pending for Spares'};

      expect(matchesTicketStatusFilter(notAssignedEmpty, 'All'), isTrue);
      expect(matchesTicketStatusFilter(assigned, 'All'), isTrue);
      expect(matchesTicketStatusFilter(completedDelivered, 'All'), isTrue);
      expect(matchesTicketStatusFilter(cancelled, 'All'), isTrue);

      expect(matchesTicketStatusFilter(notAssignedEmpty, 'Not Assigned'), isTrue);
      expect(matchesTicketStatusFilter(assigned, 'Not Assigned'), isFalse);
      expect(matchesTicketStatusFilter(assigned, 'Assigned'), isTrue);
      expect(matchesTicketStatusFilter(completedDelivered, 'Completed'), isTrue);
      expect(matchesTicketStatusFilter(cancelled, 'Cancelled'), isTrue);
      expect(matchesTicketStatusFilter(cancelled, 'Assigned'), isFalse);
      expect(matchesTicketStatusFilter(spares, 'Others'), isTrue);
      expect(
        matchesTicketStatusFilter({'engineerStatus': 'In Progress'}, 'In Progress'),
        isTrue,
      );
    });

    test('prioritizes current/active tickets above Completed and Cancelled tickets while keeping descending order within groups', () {
      final entries = <MapEntry<String, Map<String, dynamic>>>[
        MapEntry('doc1', {'bookingId': 'S0005', 'engineerStatus': 'Completed'}),
        MapEntry('doc2', {'bookingId': 'S0004', 'isCancelled': true, 'adminStatus': 'Cancelled'}),
        MapEntry('doc3', {'bookingId': 'S0003', 'engineerStatus': 'Assigned'}),
        MapEntry('doc4', {'bookingId': 'S0002', 'engineerStatus': 'In Progress'}),
        MapEntry('doc5', {'bookingId': 'S0001'}), // Not Assigned
        MapEntry('doc6', {'bookingId': 'D0006', 'adminStatus': 'Delivered', 'orderDelivered': true}),
      ];

      entries.sort((a, b) => compareTicketsCurrentFirst(a.value, a.key, b.value, b.key));
      expect(
        entries.map((e) => e.value['bookingId']).toList(),
        ['S0003', 'S0002', 'S0001', 'S0005', 'S0004', 'D0006'],
      );
      expect(isCurrentActiveTicket({'engineerStatus': 'In Progress'}), isTrue);
      expect(isCurrentActiveTicket({'engineerStatus': 'Not Delivered'}), isTrue);
      expect(isCurrentActiveTicket({'engineerStatus': 'Completed'}), isFalse);
      expect(isCurrentActiveTicket({'adminStatus': 'Delivered'}), isFalse);
      expect(isCurrentActiveTicket({'isCancelled': true}), isFalse);
    });

    test('sorts tickets by creation date descending across AMC, Service, and Product and handles missing or invalid dates safely', () {
      final entries = <MapEntry<String, Map<String, dynamic>>>[
        MapEntry('d1', {
          'bookingId': 'S0009',
          'createdAt': DateTime(2026, 12, 10, 9, 0),
          'engineerStatus': 'Assigned',
        }),
        MapEntry('d2', {
          'bookingId': 'P0001',
          'timestamp': DateTime(2026, 12, 18, 15, 30),
          'engineerStatus': 'In Progress',
        }),
        MapEntry('d3', {
          'bookingId': 'AMC001',
          'createdAt': '2026-12-19T11:00:00',
          'engineerStatus': 'Assigned',
        }),
        MapEntry('d4', {
          'bookingId': 'S0010',
          'createdAt': 'invalid-date',
          'engineerStatus': 'Assigned',
        }),
      ];

      entries.sort((a, b) => compareTicketsCurrentFirst(a.value, a.key, b.value, b.key));
      expect(
        entries.map((e) => e.value['bookingId']).toList(),
        ['AMC001', 'P0001', 'S0009', 'S0010'],
      );
    });

    test('ticketMatchesIdentifier matches across bookingId, ticketId, ticketNumber, and docId', () {
      final ticket = {'bookingId': 'S0042', 'ticketNumber': 'TN-42'};
      expect(ticketMatchesIdentifier(ticket, 'doc_99', 's0042'), isTrue);
      expect(ticketMatchesIdentifier(ticket, 'doc_99', 'TN-42'), isTrue);
      expect(ticketMatchesIdentifier(ticket, 'doc_99', 'DOC_99'), isTrue);
      expect(ticketMatchesIdentifier(ticket, 'doc_99', 'S9999'), isFalse);
      expect(ticketMatchesIdentifier(ticket, 'N/A', 'n/a'), isFalse);
    });
  });

  group('Notification ticket payload routing helpers', () {
    test('extracts ticket IDs and resolves audience roles safely including helpers', () {
      expect(
        extractNotificationTicketId({'ticketId': 'S0077', 'bookingId': ''}),
        'S0077',
      );
      expect(
        extractNotificationTicketId({'bookingId': 'N/A'}),
        isEmpty,
      );

      expect(
        resolveNotificationAudienceRole({'audience': 'admin', 'role': 'admin'}),
        'admin',
      );
      expect(
        resolveNotificationAudienceRole({'audience': 'engineer', 'role': 'helper'}),
        'engineer',
      );
      expect(
        resolveNotificationAudienceRole({'type': 'ticket_completed_feedback'}),
        'customer',
      );

      expect(isTicketNotificationEvent('new_ticket', ''), isTrue);
      expect(isTicketNotificationEvent('ticket_canceled', ''), isTrue);
      expect(isTicketNotificationEvent('ticket_assigned', ''), isTrue);
      expect(isTicketNotificationEvent('general_news', ''), isFalse);
    });
  });
}
