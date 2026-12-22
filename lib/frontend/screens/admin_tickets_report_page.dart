import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:open_file/open_file.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:subscription_rooks_app/frontend/screens/admin_tickets_overview.dart'
    show computeTicketPagination;
import 'package:subscription_rooks_app/services/firestore_service.dart';
import 'package:subscription_rooks_app/services/theme_service.dart';
import 'package:subscription_rooks_app/utils/pdf_utils.dart';
import 'package:subscription_rooks_app/utils/responsive_wrapper.dart';
import 'package:subscription_rooks_app/widgets/compact_pagination_bar.dart';

enum TicketReportDateFilter { all, today, monthWise, dateRange }

/// Pure helper extracting a ticket's creation [DateTime] safely.
DateTime? extractTicketReportDate(Map<String, dynamic> data) {
  const keys = [
    'createdAt',
    'timestamp',
    'created_at',
    'createdDate',
    'bookingDate',
    'date',
    'updatedAt',
  ];
  for (final key in keys) {
    final raw = data[key];
    if (raw == null) continue;
    if (raw is Timestamp) return raw.toDate();
    if (raw is DateTime) return raw;
    if (raw is int) {
      return raw > 1000000000000
          ? DateTime.fromMillisecondsSinceEpoch(raw)
          : DateTime.fromMillisecondsSinceEpoch(raw * 1000);
    }
    if (raw is String) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty || trimmed.toLowerCase() == 'n/a') continue;
      final parsed = DateTime.tryParse(trimmed);
      if (parsed != null) return parsed;
    }
  }
  return null;
}

/// Pure helper checking if [data] matches [query] on Customer ID, Customer Name,
/// Ticket/Booking ID, or Customer Phone Number.
bool ticketReportMatchesSearch(
  Map<String, dynamic> data,
  String docId,
  String query,
) {
  final q = query.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  if (q.isEmpty) return false;

  bool hasValue(dynamic v) {
    final s = (v ?? '').toString().trim();
    return s.isNotEmpty &&
        s.toLowerCase() != 'null' &&
        s.toLowerCase() != 'n/a';
  }

  final hasExplicitTicketId =
      hasValue(data['bookingId']) ||
      hasValue(data['ticketId']) ||
      hasValue(data['ticketNumber']) ||
      hasValue(data['ticket_id']);

  final textCandidates = [
    data['id'],
    data['customerId'],
    data['customerid'],
    data['customer_id'],
    data['amcId'],
    data['bookingId'],
    data['ticketId'],
    data['ticketNumber'],
    data['ticket_id'],
    if (!hasExplicitTicketId) docId,
    data['customerName'],
    data['CustomerName'],
    data['customer_name'],
    data['name'],
  ];

  final phoneCandidates = [
    data['mobileNumber'],
    data['MobileNumber'],
    data['customerPhone'],
    data['customerPhoneNumber'],
    data['phoneNumber'],
    data['Phone Number'],
    data['phone'],
    data['contactNumber'],
  ];

  for (final c in [...textCandidates, ...phoneCandidates]) {
    if (!hasValue(c)) continue;
    final text = c
        .toString()
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'\s+'), ' ');
    if (text.contains(q)) {
      return true;
    }
  }

  // Normalized digit-only matching for formatted phone numbers
  final hasLetters = RegExp(r'[a-z]').hasMatch(q);
  final queryDigits = q.replaceAll(RegExp(r'\D'), '');
  if (!hasLetters && queryDigits.isNotEmpty) {
    for (final p in phoneCandidates) {
      if (!hasValue(p)) continue;
      final phoneDigits = p.toString().replaceAll(RegExp(r'\D'), '');
      if (phoneDigits.isNotEmpty && phoneDigits.contains(queryDigits)) {
        return true;
      }
    }
  }

  return false;
}

/// Pure helper checking if [createdAt] matches the selected [filter].
bool ticketReportMatchesDateFilter(
  DateTime? createdAt,
  TicketReportDateFilter filter, {
  DateTime? now,
  int? selectedYear,
  int? selectedMonth,
  DateTimeRange? dateRange,
}) {
  if (filter == TicketReportDateFilter.all) return true;
  if (createdAt == null) return false;

  final refNow = now ?? DateTime.now();
  switch (filter) {
    case TicketReportDateFilter.all:
      return true;
    case TicketReportDateFilter.today:
      return createdAt.year == refNow.year &&
          createdAt.month == refNow.month &&
          createdAt.day == refNow.day;
    case TicketReportDateFilter.monthWise:
      final targetYear = selectedYear ?? refNow.year;
      final targetMonth = selectedMonth ?? refNow.month;
      return createdAt.year == targetYear && createdAt.month == targetMonth;
    case TicketReportDateFilter.dateRange:
      if (dateRange == null) return true;
      final start = DateTime(
        dateRange.start.year,
        dateRange.start.month,
        dateRange.start.day,
      );
      final end = DateTime(
        dateRange.end.year,
        dateRange.end.month,
        dateRange.end.day,
        23,
        59,
        59,
        999,
      );
      return !createdAt.isBefore(start) && !createdAt.isAfter(end);
  }
}

class AdminTicketsReportPage extends StatefulWidget {
  const AdminTicketsReportPage({super.key});

  @override
  State<AdminTicketsReportPage> createState() => _AdminTicketsReportPageState();
}

class _AdminTicketsReportPageState extends State<AdminTicketsReportPage> {
  static const int _pageSize = 10;

  final TextEditingController _searchController = TextEditingController();
  final ScrollController _listScrollController = ScrollController();
  late final Stream<List<DocumentSnapshot>> _ticketsStream;

  String _searchQuery = '';
  TicketReportDateFilter _dateFilter = TicketReportDateFilter.all;
  int _selectedMonth = DateTime.now().month;
  int _selectedYear = DateTime.now().year;
  DateTimeRange? _selectedDateRange;
  int _currentPage = 1;

  bool _isGeneratingPdf = false;
  bool _isDownloadingPdf = false;

  Color get _brand => ThemeService.instance.primaryColor;
  PdfColor get _pdfBrand =>
      PdfColor.fromInt(ThemeService.instance.primaryColor.toARGB32());

  @override
  void initState() {
    super.initState();
    _ticketsStream = FirestoreService.instance.getAllTicketsCombinedStream();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _listScrollController.dispose();
    super.dispose();
  }

  void _goToPage(int page) {
    setState(() => _currentPage = page);
    if (_listScrollController.hasClients) {
      _listScrollController.jumpTo(0);
    }
  }

  String _fmt(dynamic v) {
    if (v == null) return 'N/A';
    final s = v.toString().trim();
    if (s.isEmpty || s.toLowerCase() == 'null' || s.toLowerCase() == 'n/a') {
      return 'N/A';
    }
    return s;
  }

  String _fmtAmount(dynamic v) {
    final parsed = double.tryParse((v ?? '').toString().trim()) ?? 0.0;
    return '₹${parsed.toStringAsFixed(2)}';
  }

  String _fmtPdfAmount(dynamic v) {
    final parsed = double.tryParse((v ?? '').toString().trim()) ?? 0.0;
    return 'Rs. ${parsed.toStringAsFixed(2)}';
  }

  String _fmtDevice(Map<String, dynamic> data) {
    final brand = _fmt(data['deviceBrand']);
    final type = _fmt(data['deviceType']);
    final model = _fmt(
      data['model'] ?? data['deviceModel'] ?? data['Model'] ?? data['modelName'],
    );
    final parts = <String>[
      if (brand != 'N/A') brand,
      if (type != 'N/A') type,
      if (model != 'N/A') model,
    ];
    return parts.isEmpty ? 'N/A' : parts.join(' · ');
  }

  String _fmtEngineer(Map<String, dynamic> data) {
    return _fmt(
      data['assignedEmployee'] ??
          data['assignedEngineer'] ??
          data['engineerName'],
    );
  }

  String _fmtStatus(Map<String, dynamic> data) {
    return _fmt(
      data['engineerStatus'] ?? data['adminStatus'] ?? data['status'],
    );
  }

  String _fmtPhone(Map<String, dynamic> data) {
    return _fmt(
      data['mobileNumber'] ??
          data['MobileNumber'] ??
          data['customerPhone'] ??
          data['Phone Number'] ??
          data['phone'],
    );
  }

  String _fmtCustomer(Map<String, dynamic> data) {
    return _fmt(data['customerName'] ?? data['CustomerName'] ?? data['name']);
  }

  String _fmtBookingId(Map<String, dynamic> data, String docId) {
    return _fmt(
      data['bookingId'] ??
          data['ticketId'] ??
          data['ticketNumber'] ??
          data['ticket_id'] ??
          docId,
    );
  }

  String _activeFilterLabel() {
    switch (_dateFilter) {
      case TicketReportDateFilter.all:
        return 'All Dates';
      case TicketReportDateFilter.today:
        return 'Today (${DateFormat('dd MMM yyyy').format(DateTime.now())})';
      case TicketReportDateFilter.monthWise:
        return DateFormat(
          'MMMM yyyy',
        ).format(DateTime(_selectedYear, _selectedMonth));
      case TicketReportDateFilter.dateRange:
        if (_selectedDateRange == null) return 'Custom Date Range';
        final s = DateFormat('dd MMM yyyy').format(_selectedDateRange!.start);
        final e = DateFormat('dd MMM yyyy').format(_selectedDateRange!.end);
        return '$s - $e';
    }
  }

  List<Map<String, dynamic>> _applyFilters(List<DocumentSnapshot> docs) {
    if (_searchQuery.trim().isEmpty) return const <Map<String, dynamic>>[];
    final results = <Map<String, dynamic>>[];
    for (final doc in docs) {
      final raw = doc.data() as Map<String, dynamic>?;
      if (raw == null) continue;
      if (!ticketReportMatchesSearch(raw, doc.id, _searchQuery)) continue;
      final createdAt = extractTicketReportDate(raw);
      if (!ticketReportMatchesDateFilter(
        createdAt,
        _dateFilter,
        selectedYear: _selectedYear,
        selectedMonth: _selectedMonth,
        dateRange: _selectedDateRange,
      )) {
        continue;
      }
      results.add({
        ...raw,
        '_docId': doc.id,
        '_createdAt': createdAt,
      });
    }

    results.sort((a, b) {
      final dtA = a['_createdAt'] as DateTime?;
      final dtB = b['_createdAt'] as DateTime?;
      if (dtA != null && dtB != null) {
        final cmp = dtB.compareTo(dtA);
        if (cmp != 0) return cmp;
      } else if (dtA != null && dtB == null) {
        return -1;
      } else if (dtA == null && dtB != null) {
        return 1;
      }
      final idA = _fmtBookingId(a, a['_docId'] as String);
      final idB = _fmtBookingId(b, b['_docId'] as String);
      return idB.compareTo(idA);
    });
    return results;
  }

  Future<void> _pickMonthYear() async {
    int tempYear = _selectedYear;
    int tempMonth = _selectedMonth;
    final currentYear = DateTime.now().year;
    final years = List<int>.generate(6, (i) => currentYear - i);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          title: const Text(
            'Select Month & Year',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<int>(
                initialValue: tempMonth,
                decoration: InputDecoration(
                  labelText: 'Month',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                items: List.generate(12, (i) {
                  final monthNum = i + 1;
                  return DropdownMenuItem(
                    value: monthNum,
                    child: Text(
                      DateFormat('MMMM').format(DateTime(2026, monthNum)),
                    ),
                  );
                }),
                onChanged: (v) {
                  if (v != null) setModalState(() => tempMonth = v);
                },
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                initialValue: years.contains(tempYear) ? tempYear : years.first,
                decoration: InputDecoration(
                  labelText: 'Year',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                items: years
                    .map(
                      (y) => DropdownMenuItem(value: y, child: Text('$y')),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setModalState(() => tempYear = v);
                },
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: _brand,
                foregroundColor: Colors.white,
              ),
              child: const Text('Apply'),
            ),
          ],
        ),
      ),
    );

    if (confirmed == true && mounted) {
      setState(() {
        _dateFilter = TicketReportDateFilter.monthWise;
        _selectedMonth = tempMonth;
        _selectedYear = tempYear;
        _currentPage = 1;
      });
    }
  }

  Future<void> _pickDateRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(now.year + 1, 12, 31),
      initialDateRange:
          _selectedDateRange ??
          DateTimeRange(
            start: now.subtract(const Duration(days: 7)),
            end: now,
          ),
    );
    if (picked != null && mounted) {
      setState(() {
        _dateFilter = TicketReportDateFilter.dateRange;
        _selectedDateRange = picked;
        _currentPage = 1;
      });
    }
  }

  Future<pw.Document> _buildPdfDocument(
    List<Map<String, dynamic>> records,
  ) async {
    final theme = await PdfUtils.loadReportTheme();
    final pdf = pw.Document(theme: theme);
    final appName = ThemeService.instance.appName.trim().isNotEmpty
        ? ThemeService.instance.appName.trim()
        : 'ServNex';
    final generatedAt = DateFormat('dd MMM yyyy, hh:mm a').format(DateTime.now());
    final logoUrl = ThemeService.instance.logoUrl;
    pw.MemoryImage? logoImage;
    if (logoUrl != null && logoUrl.trim().isNotEmpty) {
      logoImage = await PdfUtils.fetchNetworkImage(logoUrl);
    }

    double totalAmount = 0;
    for (final r in records) {
      totalAmount += double.tryParse((r['amount'] ?? '').toString()) ?? 0;
    }

    pw.Widget headerCell(String text, {pw.TextAlign align = pw.TextAlign.left}) {
      return pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 6),
        child: pw.Text(
          text,
          textAlign: align,
          style: pw.TextStyle(
            fontSize: 7.2,
            fontWeight: pw.FontWeight.bold,
            color: PdfColors.grey900,
          ),
        ),
      );
    }

    pw.Widget bodyCell(
      String text, {
      pw.TextAlign align = pw.TextAlign.left,
      bool isBold = false,
      PdfColor? color,
    }) {
      return pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 5),
        child: pw.Text(
          text,
          textAlign: align,
          style: pw.TextStyle(
            fontSize: 7.2,
            fontWeight: isBold ? pw.FontWeight.bold : pw.FontWeight.normal,
            color: color ?? PdfColors.grey800,
          ),
        ),
      );
    }

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.symmetric(horizontal: 24, vertical: 22),
        header: (ctx) => pw.Container(
          margin: const pw.EdgeInsets.only(bottom: 12),
          padding: const pw.EdgeInsets.only(bottom: 8),
          decoration: pw.BoxDecoration(
            border: pw.Border(
              bottom: pw.BorderSide(color: _pdfBrand, width: 1.5),
            ),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Row(
                children: [
                  if (logoImage != null)
                    pw.Container(
                      width: 34,
                      height: 34,
                      margin: const pw.EdgeInsets.only(right: 10),
                      child: pw.Image(logoImage, fit: pw.BoxFit.contain),
                    ),
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        '$appName — Tickets Report',
                        style: pw.TextStyle(
                          fontSize: 13,
                          fontWeight: pw.FontWeight.bold,
                          color: _pdfBrand,
                        ),
                      ),
                      pw.Text(
                        'Filter: ${_activeFilterLabel()}${_searchQuery.trim().isNotEmpty ? ' | Search: "${_searchQuery.trim()}"' : ''}',
                        style: const pw.TextStyle(
                          fontSize: 8,
                          color: PdfColors.grey600,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Text(
                    'Total Tickets: ${records.length}   |   Total Amount: Rs. ${totalAmount.toStringAsFixed(2)}',
                    style: pw.TextStyle(
                      fontSize: 8.5,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColors.grey900,
                    ),
                  ),
                  pw.Text(
                    'Generated: $generatedAt',
                    style: const pw.TextStyle(
                      fontSize: 7.5,
                      color: PdfColors.grey600,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        footer: (ctx) => pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.Text(
            'Page ${ctx.pageNumber} of ${ctx.pagesCount}',
            style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
          ),
        ),
        build: (ctx) => [
          pw.Table(
            border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.6),
            columnWidths: {
              0: const pw.FixedColumnWidth(32),
              1: const pw.FlexColumnWidth(1.0),
              2: const pw.FlexColumnWidth(1.3),
              3: const pw.FlexColumnWidth(1.0),
              4: const pw.FlexColumnWidth(1.4),
              5: const pw.FlexColumnWidth(1.1),
              6: const pw.FlexColumnWidth(0.95),
              7: const pw.FlexColumnWidth(0.95),
              8: const pw.FlexColumnWidth(0.9),
            },
            children: [
              pw.TableRow(
                repeat: true,
                decoration: pw.BoxDecoration(
                  color: PdfColor.fromHex('#F1F5F9'),
                ),
                children: [
                  headerCell('SL.NO', align: pw.TextAlign.center),
                  headerCell('BOOKING ID'),
                  headerCell('CUSTOMER NAME'),
                  headerCell('PHONE'),
                  headerCell('DEVICE / HARDWARE'),
                  headerCell('ENGINEER'),
                  headerCell('STATUS', align: pw.TextAlign.center),
                  headerCell('DATE'),
                  headerCell('AMOUNT', align: pw.TextAlign.right),
                ],
              ),
              ...List.generate(records.length, (i) {
                final r = records[i];
                final docId = (r['_docId'] ?? '').toString();
                final createdAt = r['_createdAt'] as DateTime?;
                final dateStr = createdAt != null
                    ? DateFormat('dd MMM yyyy').format(createdAt)
                    : 'N/A';
                final statusStr = _fmtStatus(r);
                return pw.TableRow(
                  decoration: pw.BoxDecoration(
                    color: i.isOdd
                        ? PdfColor.fromHex('#F8FAFC')
                        : PdfColors.white,
                  ),
                  children: [
                    bodyCell('${i + 1}', align: pw.TextAlign.center),
                    bodyCell(_fmtBookingId(r, docId), isBold: true),
                    bodyCell(_fmtCustomer(r), isBold: true),
                    bodyCell(_fmtPhone(r)),
                    bodyCell(_fmtDevice(r)),
                    bodyCell(_fmtEngineer(r)),
                    bodyCell(
                      statusStr == 'N/A'
                          ? statusStr
                          : statusStr.toUpperCase(),
                      align: pw.TextAlign.center,
                    ),
                    bodyCell(dateStr),
                    bodyCell(
                      _fmtPdfAmount(r['amount']),
                      align: pw.TextAlign.right,
                      isBold: true,
                      color: _pdfBrand,
                    ),
                  ],
                );
              }),
            ],
          ),
        ],
      ),
    );
    return pdf;
  }

  Future<void> _generateAndPreviewPdf(
    List<Map<String, dynamic>> records,
  ) async {
    if (records.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No tickets available to generate PDF.')),
      );
      return;
    }
    setState(() => _isGeneratingPdf = true);
    try {
      final pdf = await _buildPdfDocument(records);
      if (!mounted) return;
      final stamp = DateFormat('yyyyMMdd_HHmm').format(DateTime.now());
      await Printing.layoutPdf(
        onLayout: (fmt) async => pdf.save(),
        name: 'Tickets_Report_$stamp',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Unable to generate PDF: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isGeneratingPdf = false);
    }
  }

  Future<void> _downloadPdf(List<Map<String, dynamic>> records) async {
    if (records.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No tickets available to download.')),
      );
      return;
    }
    setState(() => _isDownloadingPdf = true);
    try {
      final pdf = await _buildPdfDocument(records);
      final dir =
          await getDownloadsDirectory() ??
          await getApplicationDocumentsDirectory();
      final stamp = DateFormat('yyyyMMdd_HHmm').format(DateTime.now());
      final file = File('${dir.path}/Tickets_Report_$stamp.pdf');
      await file.writeAsBytes(await pdf.save());
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Tickets Report PDF saved to Downloads'),
          backgroundColor: Colors.green,
          behavior: SnackBarBehavior.floating,
          action: SnackBarAction(
            label: 'Open',
            textColor: Colors.white,
            onPressed: () => OpenFile.open(file.path),
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Download failed: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isDownloadingPdf = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0.5,
        leading: IconButton(
          icon: const Icon(
            Icons.arrow_back_ios_new_rounded,
            color: Color(0xFF0F172A),
            size: 18,
          ),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Tickets Reports',
          style: TextStyle(
            color: Color(0xFF0F172A),
            fontWeight: FontWeight.w800,
            fontSize: 18,
          ),
        ),
      ),
      body: ResponsiveWrapper(
        maxWidth: kMaxContentWidth,
        child: StreamBuilder<List<DocumentSnapshot>>(
          stream: _ticketsStream,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting &&
                !snapshot.hasData) {
              return Center(child: CircularProgressIndicator(color: _brand));
            }
            if (snapshot.hasError) {
              return Center(child: Text('Error: ${snapshot.error}'));
            }

            final filteredRecords = _applyFilters(snapshot.data ?? const []);
            final pagination = computeTicketPagination(
              totalCount: filteredRecords.length,
              requestedPage: _currentPage,
              pageSize: _pageSize,
            );
            final pagedRecords = filteredRecords.isNotEmpty
                ? filteredRecords.sublist(
                    pagination.startIndex,
                    pagination.endIndex,
                  )
                : const <Map<String, dynamic>>[];

            return Column(
              children: [
                Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.03),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextField(
                        controller: _searchController,
                        textInputAction: TextInputAction.search,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF0F172A),
                        ),
                        onChanged: (val) => setState(() {
                          _searchQuery = val;
                          _currentPage = 1;
                        }),
                        onSubmitted: (val) => setState(() {
                          _searchQuery = val;
                          _currentPage = 1;
                        }),
                        decoration: InputDecoration(
                          hintText:
                              'Search by Customer ID, Name, Ticket ID, or Phone...',
                          hintStyle: const TextStyle(
                            fontSize: 13,
                            color: Color(0xFF94A3B8),
                            fontWeight: FontWeight.w500,
                          ),
                          prefixIcon: const Icon(
                            Icons.search_rounded,
                            color: Color(0xFF64748B),
                            size: 20,
                          ),
                          suffixIcon: _searchQuery.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(
                                    Icons.close_rounded,
                                    size: 19,
                                    color: Color(0xFF64748B),
                                  ),
                                  onPressed: () {
                                    _searchController.clear();
                                    setState(() {
                                      _searchQuery = '';
                                      _currentPage = 1;
                                    });
                                  },
                                )
                              : null,
                          filled: true,
                          fillColor: const Color(0xFFF8FAFC),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: const BorderSide(
                              color: Color(0xFFE2E8F0),
                            ),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: const BorderSide(
                              color: Color(0xFFE2E8F0),
                            ),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide(color: _brand, width: 1.5),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            _buildFilterChip(
                              label: 'All',
                              icon: Icons.apps_rounded,
                              selected:
                                  _dateFilter == TicketReportDateFilter.all,
                              onTap: () => setState(() {
                                _dateFilter = TicketReportDateFilter.all;
                                _currentPage = 1;
                              }),
                            ),
                            const SizedBox(width: 8),
                            _buildFilterChip(
                              label: 'Today',
                              icon: Icons.today_rounded,
                              selected:
                                  _dateFilter == TicketReportDateFilter.today,
                              onTap: () => setState(() {
                                _dateFilter = TicketReportDateFilter.today;
                                _currentPage = 1;
                              }),
                            ),
                            const SizedBox(width: 8),
                            _buildFilterChip(
                              label:
                                  _dateFilter ==
                                      TicketReportDateFilter.monthWise
                                  ? DateFormat('MMM yyyy').format(
                                      DateTime(_selectedYear, _selectedMonth),
                                    )
                                  : 'Month-wise',
                              icon: Icons.calendar_month_rounded,
                              selected:
                                  _dateFilter ==
                                  TicketReportDateFilter.monthWise,
                              onTap: _pickMonthYear,
                            ),
                            const SizedBox(width: 8),
                            _buildFilterChip(
                              label:
                                  _dateFilter ==
                                          TicketReportDateFilter.dateRange &&
                                      _selectedDateRange != null
                                  ? '${DateFormat('dd MMM').format(_selectedDateRange!.start)} - ${DateFormat('dd MMM').format(_selectedDateRange!.end)}'
                                  : 'Date Range',
                              icon: Icons.date_range_rounded,
                              selected:
                                  _dateFilter ==
                                  TicketReportDateFilter.dateRange,
                              onTap: _pickDateRange,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        alignment: WrapAlignment.spaceBetween,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: _brand.withValues(alpha: 0.08),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.confirmation_number_outlined,
                                  size: 14,
                                  color: _brand,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  '${filteredRecords.length} Ticket${filteredRecords.length == 1 ? '' : 's'}',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w800,
                                    color: _brand,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton.icon(
                                onPressed: _isGeneratingPdf
                                    ? null
                                    : () => _generateAndPreviewPdf(
                                        filteredRecords,
                                      ),
                                icon: _isGeneratingPdf
                                    ? const SizedBox(
                                        width: 14,
                                        height: 14,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : Icon(
                                        Icons.picture_as_pdf_rounded,
                                        size: 16,
                                        color: _brand,
                                      ),
                                label: Text(
                                  'Generate PDF',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: _brand,
                                  ),
                                ),
                                style: OutlinedButton.styleFrom(
                                  side: BorderSide(color: _brand),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 9,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                              ),
                              ElevatedButton.icon(
                                onPressed: _isDownloadingPdf
                                    ? null
                                    : () => _downloadPdf(filteredRecords),
                                icon: _isDownloadingPdf
                                    ? const SizedBox(
                                        width: 14,
                                        height: 14,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                          color: Colors.white,
                                        ),
                                      )
                                    : const Icon(
                                        Icons.download_rounded,
                                        size: 16,
                                        color: Colors.white,
                                      ),
                                label: const Text(
                                  'Download PDF',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: _brand,
                                  elevation: 0,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 9,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1, color: Color(0xFFE2E8F0)),
                Expanded(
                  child: _searchQuery.trim().isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 68,
                                  height: 68,
                                  decoration: BoxDecoration(
                                    color: _brand.withValues(alpha: 0.08),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    Icons.manage_search_rounded,
                                    size: 34,
                                    color: _brand,
                                  ),
                                ),
                                const SizedBox(height: 14),
                                const Text(
                                  'Search Tickets',
                                  style: TextStyle(
                                    fontSize: 16.5,
                                    color: Color(0xFF0F172A),
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                const Text(
                                  'Enter a Customer ID, Customer Name, Ticket / Booking ID, or Phone Number to view matching tickets.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: Color(0xFF64748B),
                                    fontWeight: FontWeight.w500,
                                    height: 1.4,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      : filteredRecords.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.search_off_rounded,
                                  size: 42,
                                  color: Colors.grey.shade400,
                                ),
                                const SizedBox(height: 10),
                                const Text(
                                  'No Tickets Found',
                                  style: TextStyle(
                                    fontSize: 15,
                                    color: Color(0xFF0F172A),
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                const Text(
                                  'No tickets match the entered search or selected filter.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: Color(0xFF64748B),
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      : ListView.builder(
                          controller: _listScrollController,
                          padding: const EdgeInsets.all(14),
                          itemCount: pagedRecords.length,
                          itemBuilder: (context, index) {
                            final r = pagedRecords[index];
                            final displayIndex =
                                pagination.startIndex + index + 1;
                            final docId = (r['_docId'] ?? '').toString();
                            final createdAt = r['_createdAt'] as DateTime?;
                            final dateStr = createdAt != null
                                ? DateFormat('dd MMM yyyy').format(createdAt)
                                : 'N/A';

                            return Container(
                              margin: const EdgeInsets.only(bottom: 10),
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: const Color(0xFFE2E8F0),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        '$displayIndex. ${_fmtBookingId(r, docId)}',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 14,
                                          color: _brand,
                                        ),
                                      ),
                                      Text(
                                        _fmtStatus(r).toUpperCase(),
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFF334155),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    '${_fmtCustomer(r)} · ${_fmtPhone(r)}',
                                    style: const TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF0F172A),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Device: ${_fmtDevice(r)}',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: Color(0xFF64748B),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Expanded(
                                        child: Text(
                                          'Engineer: ${_fmtEngineer(r)} · $dateStr',
                                          style: const TextStyle(
                                            fontSize: 12,
                                            color: Color(0xFF64748B),
                                          ),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        _fmtAmount(r['amount']),
                                        style: const TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w800,
                                          color: Color(0xFF0F172A),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                ),
                if (filteredRecords.isNotEmpty)
                  SafeArea(
                    top: false,
                    child: CompactPaginationBar(
                      currentPage: pagination.currentPage,
                      totalPages: pagination.totalPages,
                      startIndex: pagination.startIndex,
                      endIndex: pagination.endIndex,
                      totalCount: filteredRecords.length,
                      itemLabel: 'tickets',
                      primaryColor: _brand,
                      onPageChanged: _goToPage,
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildFilterChip({
    required String label,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return ChoiceChip(
      avatar: Icon(
        icon,
        size: 15,
        color: selected ? Colors.white : const Color(0xFF64748B),
      ),
      showCheckmark: false,
      label: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          color: selected ? Colors.white : const Color(0xFF334155),
        ),
      ),
      selected: selected,
      selectedColor: _brand,
      backgroundColor: const Color(0xFFF1F5F9),
      side: BorderSide(
        color: selected ? _brand : const Color(0xFFE2E8F0),
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
      ),
      onSelected: (_) => onTap(),
    );
  }
}
