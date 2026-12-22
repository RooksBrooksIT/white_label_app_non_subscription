import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../backend/brand_model_backend.dart';
import '../../utils/responsive_wrapper.dart';
import '../../widgets/compact_pagination_bar.dart';

class BrandModelPage extends StatefulWidget {
  const BrandModelPage({super.key});

  @override
  State<BrandModelPage> createState() => _BrandModelPageState();
}

class _BrandModelPageState extends State<BrandModelPage> {
  Color get primaryColor => Theme.of(context).primaryColor;
  Color get errorColor => Theme.of(context).colorScheme.error;
  Color get successColor => Colors.green;
  Color get lightTextColor => Theme.of(context).hintColor;

  final BrandModelBackend _backend = BrandModelBackend();
  late final Stream<QuerySnapshot> _devicesStream;
  bool isLoading = false;
  String _sortBy = 'newest';
  String _searchQuery = '';
  int _currentPage = 1;
  static const int _pageSize = 10;
  final Set<String> _expandedCategories = {};

  @override
  void initState() {
    super.initState();
    _devicesStream = _backend.streamDevices('Devices');
  }

  void _toggleCategoryExpanded(String categoryKey) {
    if (_expandedCategories.contains(categoryKey)) {
      _expandedCategories.remove(categoryKey);
    } else {
      _expandedCategories.add(categoryKey);
    }
  }

  void _showSortFilterSheet() {
    final searchCtrl = TextEditingController(text: _searchQuery);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        final bottomInset = MediaQuery.of(ctx).viewInsets.bottom;
        return Padding(
          padding: EdgeInsets.only(bottom: bottomInset),
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: const Color(0xFFE2E8F0),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Sort & Filter Devices',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      if (_searchQuery.isNotEmpty || _sortBy != 'newest')
                        TextButton(
                          onPressed: () {
                            setState(() {
                              _searchQuery = '';
                              _sortBy = 'newest';
                              _currentPage = 1;
                            });
                            Navigator.pop(ctx);
                          },
                          child: const Text('Reset'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: searchCtrl,
                    decoration: InputDecoration(
                      hintText: 'Search by device name, brand, model...',
                      prefixIcon: const Icon(Icons.search_rounded, size: 20),
                      suffixIcon: searchCtrl.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear_rounded, size: 18),
                              onPressed: () {
                                searchCtrl.clear();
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
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
                      ),
                    ),
                    onChanged: (val) {
                      setState(() {
                        _searchQuery = val.trim();
                        _currentPage = 1;
                      });
                    },
                  ),
                  const SizedBox(height: 12),
                  const Divider(),
                  ListTile(
                    leading: const Icon(Icons.access_time_rounded),
                    title: const Text('Sort by Newest (Default)'),
                    trailing: _sortBy == 'newest'
                        ? Icon(Icons.check_rounded, color: primaryColor)
                        : null,
                    onTap: () {
                      setState(() {
                        _sortBy = 'newest';
                        _currentPage = 1;
                      });
                      Navigator.pop(ctx);
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.sort_by_alpha_rounded),
                    title: const Text('Sort by Device Name (A-Z)'),
                    trailing: _sortBy == 'name'
                        ? Icon(Icons.check_rounded, color: primaryColor)
                        : null,
                    onTap: () {
                      setState(() {
                        _sortBy = 'name';
                        _currentPage = 1;
                      });
                      Navigator.pop(ctx);
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.branding_watermark_outlined),
                    title: const Text('Sort by Brand'),
                    trailing: _sortBy == 'brand'
                        ? Icon(Icons.check_rounded, color: primaryColor)
                        : null,
                    onTap: () {
                      setState(() {
                        _sortBy = 'brand';
                        _currentPage = 1;
                      });
                      Navigator.pop(ctx);
                    },
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  // ────────────────────────────────────────────
  // Delete
  // ────────────────────────────────────────────
  Future<void> _deleteItem(String docId, String deviceName) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'Delete Device',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        content: Text('Delete "$deviceName"? This cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    if (!mounted) return;
    setState(() => isLoading = true);
    try {
      await _backend.deleteDeviceItem('Devices', docId);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('"$deviceName" deleted'),
          backgroundColor: successColor,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error: $e'),
          backgroundColor: errorColor,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
    if (!mounted) return;
    setState(() => isLoading = false);
  }

  // ────────────────────────────────────────────
  // Open bottom sheet form  (add OR edit)
  // ────────────────────────────────────────────
  void _openForm({
    Map<String, dynamic>? existing,
    String? editDocId,
    String? preselectedCategory,
    List<String> existingCategories = const [],
    List<Map<String, String>> existingEntries = const [],
  }) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _DeviceFormSheet(
        primaryColor: primaryColor,
        errorColor: errorColor,
        successColor: successColor,
        backend: _backend,
        existingData: existing,
        editDocId: editDocId,
        preselectedCategory: preselectedCategory,
        existingCategories: existingCategories,
        existingEntries: existingEntries,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      // ── AppBar ──────────────────────────────
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0.5,
        leading: Padding(
                padding: const EdgeInsets.all(8.0),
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
          'Devices',
          style: TextStyle(
            color: Color(0xFF0F172A),
            fontWeight: FontWeight.w800,
            fontSize: 18,
            letterSpacing: -0.4,
          ),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.tune_rounded, color: Color(0xFF0F172A)),
            tooltip: 'Filter & Sort',
            onPressed: _showSortFilterSheet,
          ),
          const SizedBox(width: 8),
        ],
      ),
      // ── Body: Live device list ───────────────
      body: ResponsiveWrapper(
        maxWidth: 960,
        child: isLoading
            ? Center(
                child: CircularProgressIndicator(
                  valueColor: AlwaysStoppedAnimation<Color>(primaryColor),
                ),
              )
            : StreamBuilder<QuerySnapshot>(
                stream: _devicesStream,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return _centeredMessage(
                      Icons.error_outline_rounded,
                      'Error loading devices',
                      snapshot.error.toString(),
                      iconColor: errorColor,
                    );
                  }
                  if (snapshot.connectionState == ConnectionState.waiting &&
                      !snapshot.hasData) {
                    return Center(
                      child: CircularProgressIndicator(
                        valueColor: AlwaysStoppedAnimation<Color>(primaryColor),
                      ),
                    );
                  }

                  final allDocs = snapshot.data?.docs ?? [];
                  final Map<String, String> categoryMap = {};
                  final List<Map<String, String>> existingEntries = [];
                  for (final doc in allDocs) {
                    final data = doc.data() as Map<String, dynamic>;
                    final rawName =
                        (data['deviceName'] ?? data['deviceType'] ?? '')
                            .toString()
                            .trim();
                    final rawBrand =
                        (data['brandName'] ?? data['brand'] ?? '')
                            .toString()
                            .trim();
                    final rawModel = (data['model'] ?? '').toString().trim();
                    if (rawName.isNotEmpty) {
                      categoryMap.putIfAbsent(
                        rawName.toLowerCase(),
                        () => rawName,
                      );
                    }
                    existingEntries.add({
                      'deviceName': rawName,
                      'brandName': rawBrand,
                      'model': rawModel,
                    });
                  }
                  final existingCategories = categoryMap.values.toList()
                    ..sort(
                      (a, b) => a.toLowerCase().compareTo(b.toLowerCase()),
                    );

                  var docs = allDocs;
                  if (_searchQuery.isNotEmpty) {
                    final q = _searchQuery.toLowerCase();
                    docs = docs.where((doc) {
                      final data = doc.data() as Map<String, dynamic>;
                      final name =
                          (data['deviceName'] ?? data['deviceType'] ?? '')
                              .toString()
                              .toLowerCase();
                      final brand = (data['brandName'] ?? data['brand'] ?? '')
                          .toString()
                          .toLowerCase();
                      final model = (data['model'] ?? '')
                          .toString()
                          .toLowerCase();
                      return name.contains(q) ||
                          brand.contains(q) ||
                          model.contains(q);
                    }).toList();
                  }

                  // Group device records by unique main device category
                  final Map<String, _DeviceCategoryGroup> groupedMap = {};
                  for (final doc in docs) {
                    final data = doc.data() as Map<String, dynamic>;
                    final rawName =
                        (data['deviceName'] ??
                                data['deviceType'] ??
                                'Unknown Device')
                            .toString()
                            .trim();
                    final displayName =
                        rawName.isEmpty ? 'Unknown Device' : rawName;
                    final key = displayName.toLowerCase();
                    groupedMap
                        .putIfAbsent(
                          key,
                          () => _DeviceCategoryGroup(
                            categoryKey: key,
                            categoryName: categoryMap[key] ?? displayName,
                          ),
                        )
                        .items
                        .add(doc);
                  }

                  var groups = groupedMap.values.toList();
                  if (_sortBy == 'name') {
                    groups.sort(
                      (a, b) => a.categoryName.toLowerCase().compareTo(
                        b.categoryName.toLowerCase(),
                      ),
                    );
                  } else if (_sortBy == 'brand') {
                    groups.sort((a, b) {
                      final aBrand =
                          ((a.items.first.data()
                                      as Map<String, dynamic>)['brandName'] ??
                                  '')
                              .toString();
                      final bBrand =
                          ((b.items.first.data()
                                      as Map<String, dynamic>)['brandName'] ??
                                  '')
                              .toString();
                      return aBrand.toLowerCase().compareTo(
                        bBrand.toLowerCase(),
                      );
                    });
                  }

                  final int totalCount = groups.length;
                  final int totalPages = totalCount == 0
                      ? 1
                      : (totalCount / _pageSize).ceil();

                  if (_currentPage > totalPages) {
                    _currentPage = totalPages;
                  }
                  if (_currentPage < 1) {
                    _currentPage = 1;
                  }

                  final int startIndex = (_currentPage - 1) * _pageSize;
                  final int endIndex = (startIndex + _pageSize > totalCount)
                      ? totalCount
                      : (startIndex + _pageSize);
                  final List<_DeviceCategoryGroup> pagedGroups = groups.isEmpty
                      ? <_DeviceCategoryGroup>[]
                      : groups.sublist(startIndex, endIndex);

                  return Column(
                    children: [
                      Expanded(
                        child: CustomScrollView(
                          slivers: [
                            // ── Header info bar ────────
                            SliverToBoxAdapter(
                              child: SafeArea(
                                top: false,
                                bottom: false,
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    16,
                                    16,
                                    8,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              const Text(
                                                'All Devices',
                                                style: TextStyle(
                                                  fontSize: 16,
                                                  fontWeight: FontWeight.w800,
                                                  color: Color(0xFF0F172A),
                                                  letterSpacing: -0.3,
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              const Text(
                                                'Equipment & hardware catalog',
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  color: Color(0xFF64748B),
                                                  fontWeight: FontWeight.w500,
                                                ),
                                              ),
                                            ],
                                          ),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 5,
                                            ),
                                            decoration: BoxDecoration(
                                              color: primaryColor.withValues(
                                                alpha: 0.1,
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                            ),
                                            child: Text(
                                              '$totalCount Categor${totalCount == 1 ? 'y' : 'ies'}',
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.w700,
                                                color: primaryColor,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      if (_searchQuery.isNotEmpty) ...[
                                        const SizedBox(height: 8),
                                        Row(
                                          children: [
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 10,
                                                    vertical: 4,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: primaryColor.withValues(
                                                  alpha: 0.08,
                                                ),
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                              ),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Text(
                                                    'Search: "$_searchQuery"',
                                                    style: TextStyle(
                                                      fontSize: 12,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: primaryColor,
                                                    ),
                                                  ),
                                                  const SizedBox(width: 4),
                                                  InkWell(
                                                    onTap: () {
                                                      setState(() {
                                                        _searchQuery = '';
                                                        _currentPage = 1;
                                                      });
                                                    },
                                                    child: Icon(
                                                      Icons.close_rounded,
                                                      size: 16,
                                                      color: primaryColor,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                      const SizedBox(height: 12),
                                      SizedBox(
                                        width: double.infinity,
                                        height: 48,
                                        child: ElevatedButton.icon(
                                          onPressed: () => _openForm(
                                            existingCategories:
                                                existingCategories,
                                            existingEntries: existingEntries,
                                          ),
                                          icon: const Icon(
                                            Icons.add_rounded,
                                            size: 20,
                                          ),
                                          label: const Text(
                                            'Add New Device',
                                            style: TextStyle(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w700,
                                              letterSpacing: 0.2,
                                            ),
                                          ),
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor: primaryColor,
                                            foregroundColor: Colors.white,
                                            elevation: 2,
                                            shadowColor: primaryColor
                                                .withValues(alpha: 0.3),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),

                            // ── Empty state ────────────
                            if (docs.isEmpty)
                              SliverFillRemaining(
                                child: _centeredMessage(
                                  Icons.devices_outlined,
                                  'No Devices Yet',
                                  _searchQuery.isNotEmpty
                                      ? 'No devices found matching "$_searchQuery".'
                                      : 'Add your first device to configure supported device types.',
                                  showAddButton: true,
                                ),
                              ),

                            // ── Device cards (grouped by unique main category) ───────────
                            if (pagedGroups.isNotEmpty)
                              SliverPadding(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  12,
                                  16,
                                  8,
                                ),
                                sliver: SliverList(
                                  delegate: SliverChildBuilderDelegate((
                                    ctx,
                                    i,
                                  ) {
                                    final group = pagedGroups[i];
                                    return _DeviceCategoryCard(
                                      key: ValueKey(group.categoryKey),
                                      group: group,
                                      initiallyExpanded: _expandedCategories
                                          .contains(group.categoryKey),
                                      primaryColor: primaryColor,
                                      errorColor: errorColor,
                                      onToggleExpanded: (_) =>
                                          _toggleCategoryExpanded(
                                            group.categoryKey,
                                          ),
                                      onAddBrand: () => _openForm(
                                        preselectedCategory: group.categoryName,
                                        existingCategories: existingCategories,
                                        existingEntries: existingEntries,
                                      ),
                                      onEditItem: (docId, data) => _openForm(
                                        existing: data,
                                        editDocId: docId,
                                        existingCategories: existingCategories,
                                        existingEntries: existingEntries,
                                      ),
                                      onDeleteItem: (docId, brand) =>
                                          _deleteItem(
                                            docId,
                                            '${group.categoryName} ($brand)',
                                          ),
                                    );
                                  }, childCount: pagedGroups.length),
                                ),
                              ),
                          ],
                        ),
                      ),
                      // ── Fixed bottom pagination footer ──────
                      if (docs.isNotEmpty)
                        SafeArea(
                          top: false,
                          child: CompactPaginationBar(
                            currentPage: _currentPage,
                            totalPages: totalPages,
                            startIndex: startIndex,
                            endIndex: endIndex,
                            totalCount: totalCount,
                            itemLabel: 'categories',
                            primaryColor: primaryColor,
                            onPageChanged: (p) =>
                                setState(() => _currentPage = p),
                          ),
                        ),
                    ],
                  );
                },
              ),
      ),
    );
  }

  Widget _centeredMessage(
    IconData icon,
    String title,
    String subtitle, {
    Color? iconColor,
    bool showAddButton = false,
  }) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 60,
            color: iconColor ?? lightTextColor.withValues(alpha: 0.4),
          ),
          const SizedBox(height: 14),
          Text(
            title,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: Color(0xFF475569),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 13, color: Color(0xFF94A3B8)),
          ),
          if (showAddButton) ...[
            const SizedBox(height: 20),
            ElevatedButton.icon(
              onPressed: () => _openForm(),
              icon: const Icon(Icons.add_rounded, size: 20),
              label: const Text(
                '+ Add New Device',
                style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
              ),
              style: ElevatedButton.styleFrom(
                backgroundColor: primaryColor,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 22,
                  vertical: 12,
                ),
                elevation: 2,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ══════════════════════════════════════════════════
// Bottom Sheet Form — Add / Edit Device
// ══════════════════════════════════════════════════
class _DeviceFormSheet extends StatefulWidget {
  final Color primaryColor;
  final Color errorColor;
  final Color successColor;
  final BrandModelBackend backend;
  final Map<String, dynamic>? existingData;
  final String? editDocId;
  final String? preselectedCategory;
  final List<String> existingCategories;
  final List<Map<String, String>> existingEntries;

  const _DeviceFormSheet({
    required this.primaryColor,
    required this.errorColor,
    required this.successColor,
    required this.backend,
    this.existingData,
    this.editDocId,
    this.preselectedCategory,
    this.existingCategories = const [],
    this.existingEntries = const [],
  });

  @override
  State<_DeviceFormSheet> createState() => _DeviceFormSheetState();
}

class _DeviceFormSheetState extends State<_DeviceFormSheet> {
  static const String _newCategoryOption = '__new_category__';

  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _deviceNameCtrl;
  late final TextEditingController _brandCtrl;
  late final TextEditingController _modelCtrl;
  late final TextEditingController _specCtrl;
  late final TextEditingController _descCtrl;

  String _selectedCategoryOption = _newCategoryOption;
  bool _isSaving = false;
  bool get isEditing => widget.editDocId != null;

  bool get _isFormValid =>
      _deviceNameCtrl.text.trim().isNotEmpty &&
      _brandCtrl.text.trim().isNotEmpty &&
      _modelCtrl.text.trim().isNotEmpty;

  String? _findDuplicateCategory(String input) {
    final clean = input.trim().toLowerCase();
    if (clean.isEmpty) return null;
    for (final c in widget.existingCategories) {
      if (c.toLowerCase() == clean) return c;
    }
    return null;
  }

  List<String> _brandsForSelectedCategory() {
    final cat = _deviceNameCtrl.text.trim().toLowerCase();
    if (cat.isEmpty) return const [];
    final brands = <String, String>{};
    for (final entry in widget.existingEntries) {
      final dName = (entry['deviceName'] ?? '').trim().toLowerCase();
      final bName = (entry['brandName'] ?? '').trim();
      if (dName == cat && bName.isNotEmpty) {
        brands.putIfAbsent(bName.toLowerCase(), () => bName);
      }
    }
    final list = brands.values.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return list;
  }

  void _onFieldChanged() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    final d = widget.existingData;
    String initialDeviceName =
        (d?['deviceName'] ?? d?['deviceType'] ?? '').toString().trim();

    if (!isEditing) {
      if (widget.preselectedCategory != null &&
          widget.preselectedCategory!.trim().isNotEmpty) {
        final match = _findDuplicateCategory(widget.preselectedCategory!);
        if (match != null) {
          _selectedCategoryOption = match;
          initialDeviceName = match;
        } else {
          _selectedCategoryOption = _newCategoryOption;
          initialDeviceName = widget.preselectedCategory!.trim();
        }
      } else if (widget.existingCategories.isNotEmpty) {
        _selectedCategoryOption = widget.existingCategories.first;
        initialDeviceName = widget.existingCategories.first;
      } else {
        _selectedCategoryOption = _newCategoryOption;
      }
    }

    _deviceNameCtrl = TextEditingController(text: initialDeviceName);
    _brandCtrl = TextEditingController(
      text: d?['brandName'] ?? d?['brand'] ?? '',
    );
    _modelCtrl = TextEditingController(text: d?['model'] ?? '');
    _specCtrl = TextEditingController(text: d?['specification'] ?? '');
    _descCtrl = TextEditingController(text: d?['description'] ?? '');

    _deviceNameCtrl.addListener(_onFieldChanged);
    _brandCtrl.addListener(_onFieldChanged);
    _modelCtrl.addListener(_onFieldChanged);
  }

  @override
  void dispose() {
    _deviceNameCtrl.removeListener(_onFieldChanged);
    _brandCtrl.removeListener(_onFieldChanged);
    _modelCtrl.removeListener(_onFieldChanged);

    _deviceNameCtrl.dispose();
    _brandCtrl.dispose();
    _modelCtrl.dispose();
    _specCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate() || !_isFormValid) return;
    if (!mounted) return;
    setState(() => _isSaving = true);

    try {
      await widget.backend.saveDeviceEntry(
        deviceName: _deviceNameCtrl.text.trim(),
        brandName: _brandCtrl.text.trim(),
        model: _modelCtrl.text.trim(),
        specification: _specCtrl.text.trim(),
        description: _descCtrl.text.trim(),
        editingDocumentId: isEditing ? widget.editDocId : null,
      );

      if (!mounted) return;
      Navigator.of(context).pop(); // close sheet
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Device ${isEditing ? 'updated' : 'added'} successfully',
          ),
          backgroundColor: widget.successColor,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error: $e'),
          backgroundColor: widget.errorColor,
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
    if (!mounted) return;
    setState(() => _isSaving = false);
  }

  InputDecoration _dec(String label, String hint, IconData icon) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      labelStyle: TextStyle(
        color: widget.primaryColor,
        fontWeight: FontWeight.w600,
      ),
      hintStyle: const TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
      prefixIcon: Icon(
        icon,
        color: widget.primaryColor.withValues(alpha: 0.7),
        size: 20,
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: widget.primaryColor, width: 2),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: widget.errorColor, width: 1.5),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: widget.errorColor, width: 2),
      ),
      filled: true,
      fillColor: const Color(0xFFF8FAFC),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.fromLTRB(20, 0, 20, bottom + 24),
      child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ── drag handle ──
              Center(
                child: Container(
                  margin: const EdgeInsets.symmetric(vertical: 12),
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: const Color(0xFFCBD5E1),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ),

              // ── title row ────
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: widget.primaryColor.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      isEditing ? Icons.edit_rounded : Icons.add_rounded,
                      color: widget.primaryColor,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isEditing ? 'Edit Device' : 'Add New Device',
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF0F172A),
                          letterSpacing: -0.3,
                        ),
                      ),
                      Text(
                        isEditing
                            ? 'Update device details'
                            : 'Saved to: Devices / deviceName_date',
                        style: TextStyle(
                          fontSize: 11,
                          color: widget.primaryColor.withValues(alpha: 0.8),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 18),

              // ── Main Device Category ────────────────
              const _FieldLabel('MAIN DEVICE CATEGORY *'),
              const SizedBox(height: 6),
              if (!isEditing && widget.existingCategories.isNotEmpty) ...[
                DropdownButtonFormField<String>(
                  initialValue: _selectedCategoryOption,
                  decoration: _dec(
                    'Device Category *',
                    'Select main device category',
                    Icons.category_rounded,
                  ),
                  items: [
                    ...widget.existingCategories.map(
                      (cat) => DropdownMenuItem<String>(
                        value: cat,
                        child: Text(
                          cat,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                      ),
                    ),
                    const DropdownMenuItem<String>(
                      value: _newCategoryOption,
                      child: Text(
                        '+ Add New Category',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                          color: Color(0xFF0284C7),
                        ),
                      ),
                    ),
                  ],
                  onChanged: (val) {
                    if (val == null) return;
                    setState(() {
                      _selectedCategoryOption = val;
                      if (val == _newCategoryOption) {
                        _deviceNameCtrl.clear();
                      } else {
                        _deviceNameCtrl.text = val;
                      }
                    });
                  },
                ),
                const SizedBox(height: 10),
              ],
              if (isEditing ||
                  widget.existingCategories.isEmpty ||
                  _selectedCategoryOption == _newCategoryOption) ...[
                TextFormField(
                  controller: _deviceNameCtrl,
                  textCapitalization: TextCapitalization.words,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                    color: Color(0xFF0F172A),
                  ),
                  decoration: _dec(
                    'Device Category Name *',
                    'e.g., Monitor, Printer, Laptop, Desktop...',
                    Icons.devices_other_rounded,
                  ),
                  validator: (v) {
                    final clean = (v ?? '').trim();
                    if (clean.isEmpty) {
                      return 'Device category name is required';
                    }
                    if (!isEditing &&
                        _selectedCategoryOption == _newCategoryOption) {
                      final dup = _findDuplicateCategory(clean);
                      if (dup != null) {
                        return 'Category "$dup" already exists. Select it above.';
                      }
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 10),
              ],

              // ── Brand (Subcategory) & Details ────────────────────
              const _FieldLabel('BRAND (SUBCATEGORY) & DETAILS'),
              const SizedBox(height: 8),
              if (_brandsForSelectedCategory().isNotEmpty) ...[
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _brandsForSelectedCategory().map((brand) {
                    final isPicked =
                        _brandCtrl.text.trim().toLowerCase() ==
                        brand.toLowerCase();
                    return ActionChip(
                      label: Text(
                        brand,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: isPicked
                              ? Colors.white
                              : const Color(0xFF334155),
                        ),
                      ),
                      backgroundColor: isPicked
                          ? widget.primaryColor
                          : const Color(0xFFF1F5F9),
                      side: BorderSide(
                        color: isPicked
                            ? widget.primaryColor
                            : const Color(0xFFE2E8F0),
                      ),
                      onPressed: () {
                        setState(() {
                          _brandCtrl.text = brand;
                        });
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 10),
              ],

              TextFormField(
                controller: _brandCtrl,
                textCapitalization: TextCapitalization.words,
                decoration: _dec(
                  'Brand Name *',
                  'e.g., Dell, HP, Lenovo, Samsung...',
                  Icons.branding_watermark_rounded,
                ),
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? 'Brand name is required'
                    : null,
              ),
              const SizedBox(height: 12),

              TextFormField(
                controller: _modelCtrl,
                decoration: _dec(
                  'Model *',
                  'e.g., XPS 15, LaserJet Pro...',
                  Icons.model_training_rounded,
                ),
                validator: (v) {
                  final cleanModel = (v ?? '').trim();
                  if (cleanModel.isEmpty) {
                    return 'Model is required';
                  }
                  if (!isEditing) {
                    final cat = _deviceNameCtrl.text.trim().toLowerCase();
                    final brand = _brandCtrl.text.trim().toLowerCase();
                    final exists = widget.existingEntries.any(
                      (e) =>
                          (e['deviceName'] ?? '').trim().toLowerCase() == cat &&
                          (e['brandName'] ?? '').trim().toLowerCase() ==
                              brand &&
                          (e['model'] ?? '').trim().toLowerCase() ==
                              cleanModel.toLowerCase(),
                    );
                    if (exists) {
                      return 'This brand and model already exists under this category';
                    }
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),

              TextFormField(
                controller: _specCtrl,
                maxLines: 2,
                decoration: _dec(
                  'Specification / Configuration',
                  'e.g., i7, 16GB RAM, 512GB SSD...',
                  Icons.list_alt_rounded,
                ),
              ),
              const SizedBox(height: 12),

              TextFormField(
                controller: _descCtrl,
                maxLines: 2,
                decoration: _dec(
                  'Description',
                  'Additional details about this device...',
                  Icons.description_rounded,
                ),
              ),
              const SizedBox(height: 22),

              // ── Save button ──────────────
              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton.icon(
                  onPressed: (_isSaving || !_isFormValid) ? null : _save,
                  icon: _isSaving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            color: Colors.white,
                            strokeWidth: 2,
                          ),
                        )
                      : Icon(
                          isEditing ? Icons.save_rounded : Icons.add_rounded,
                          size: 20,
                        ),
                  label: Text(
                    _isSaving
                        ? 'Saving...'
                        : isEditing
                        ? 'Update Device'
                        : 'Save to Devices',
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: widget.primaryColor,
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: const Color(0xFFE2E8F0),
                    disabledForegroundColor: const Color(0xFF94A3B8),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    elevation: 0,
                  ),
                ),
              ),
              const SizedBox(height: 10),

              // ── Cancel button ─────────────
              SizedBox(
                width: double.infinity,
                height: 48,
                child: OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF64748B),
                    side: const BorderSide(color: Color(0xFFE2E8F0)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text(
                    'Cancel',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DeviceCategoryCard extends StatefulWidget {
  final _DeviceCategoryGroup group;
  final bool initiallyExpanded;
  final Color primaryColor;
  final Color errorColor;
  final ValueChanged<bool> onToggleExpanded;
  final VoidCallback onAddBrand;
  final void Function(String docId, Map<String, dynamic> data) onEditItem;
  final void Function(String docId, String brand) onDeleteItem;

  const _DeviceCategoryCard({
    super.key,
    required this.group,
    required this.initiallyExpanded,
    required this.primaryColor,
    required this.errorColor,
    required this.onToggleExpanded,
    required this.onAddBrand,
    required this.onEditItem,
    required this.onDeleteItem,
  });

  @override
  State<_DeviceCategoryCard> createState() => _DeviceCategoryCardState();
}

class _DeviceCategoryCardState extends State<_DeviceCategoryCard> {
  late bool _isExpanded;

  @override
  void initState() {
    super.initState();
    _isExpanded = widget.initiallyExpanded;
  }

  void _toggle() {
    setState(() {
      _isExpanded = !_isExpanded;
    });
    widget.onToggleExpanded(_isExpanded);
  }

  @override
  Widget build(BuildContext context) {
    final group = widget.group;
    final primaryColor = widget.primaryColor;
    final errorColor = widget.errorColor;
    final uniqueBrands = <String>{};
    for (final itemDoc in group.items) {
      final d = itemDoc.data() as Map<String, dynamic>;
      final b = (d['brandName'] ?? d['brand'] ?? '').toString().trim();
      if (b.isNotEmpty) uniqueBrands.add(b);
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: _toggle,
            borderRadius: BorderRadius.circular(16),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 10, 12),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: primaryColor.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.devices_rounded,
                      color: primaryColor,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          group.categoryName,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${uniqueBrands.length} Brand${uniqueBrands.length == 1 ? '' : 's'} · ${group.items.length} Model${group.items.length == 1 ? '' : 's'}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF64748B),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  TextButton.icon(
                    onPressed: widget.onAddBrand,
                    icon: Icon(
                      Icons.add_rounded,
                      size: 16,
                      color: primaryColor,
                    ),
                    label: Text(
                      'Add Brand',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: primaryColor,
                      ),
                    ),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      backgroundColor: primaryColor.withValues(alpha: 0.08),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    _isExpanded
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    color: const Color(0xFF64748B),
                    size: 24,
                  ),
                ],
              ),
            ),
          ),
          if (_isExpanded) ...[
            const Divider(height: 1, color: Color(0xFFF1F5F9)),
            ...group.items.asMap().entries.map((entry) {
              final idx = entry.key;
              final doc = entry.value;
              final data = doc.data() as Map<String, dynamic>;
              final brand =
                  (data['brandName'] ?? data['brand'] ?? 'N/A').toString();
              final model = (data['model'] ?? 'N/A').toString();
              return Column(
                children: [
                  if (idx > 0)
                    const Divider(
                      height: 1,
                      indent: 16,
                      endIndent: 16,
                      color: Color(0xFFF1F5F9),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                    child: Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: primaryColor.withValues(alpha: 0.55),
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '$brand · $model',
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF1E293B),
                                ),
                              ),
                              Text(
                                'ID: ${doc.id}',
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  color: Color(0xFF94A3B8),
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: Icon(
                            Icons.edit_rounded,
                            color: primaryColor,
                            size: 19,
                          ),
                          onPressed: () => widget.onEditItem(doc.id, data),
                          tooltip: 'Edit',
                        ),
                        IconButton(
                          icon: Icon(
                            Icons.delete_outline_rounded,
                            color: errorColor,
                            size: 19,
                          ),
                          onPressed: () => widget.onDeleteItem(doc.id, brand),
                          tooltip: 'Delete',
                        ),
                      ],
                    ),
                  ),
                ],
              );
            }),
          ],
        ],
      ),
    );
  }
}

class _DeviceCategoryGroup {
  final String categoryKey;
  final String categoryName;
  final List<QueryDocumentSnapshot> items = [];

  _DeviceCategoryGroup({
    required this.categoryKey,
    required this.categoryName,
  });
}

class _FieldLabel extends StatelessWidget {
  final String text;
  const _FieldLabel(this.text);

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: const TextStyle(
      fontSize: 11,
      fontWeight: FontWeight.w800,
      color: Color(0xFF64748B),
      letterSpacing: 0.8,
    ),
  );
}
