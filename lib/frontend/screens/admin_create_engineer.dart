import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:subscription_rooks_app/utils/responsive_wrapper.dart';
import 'admin_dashboard.dart';
import 'package:subscription_rooks_app/services/auth_state_service.dart';
import 'package:subscription_rooks_app/services/firestore_service.dart';
import 'package:subscription_rooks_app/services/theme_service.dart';
import 'package:subscription_rooks_app/widgets/compact_pagination_bar.dart';

class EngineerManagementPage extends StatefulWidget {
  static Route route() =>
      MaterialPageRoute(builder: (_) => EngineerManagementPage());
  const EngineerManagementPage({super.key});

  @override
  _EngineerManagementPageState createState() => _EngineerManagementPageState();
}

class _EngineerManagementPageState extends State<EngineerManagementPage>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  bool _isEditing = false;
  String? _editingEngineerId;
  Future<bool> _onWillPop() async {
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (context) => admindashboard()),
      (Route<dynamic> route) => false,
    );
    return false;
  }

  final TextEditingController _usernameController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _confirmPasswordController =
      TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _specializationController =
      TextEditingController();

  final _formKey = GlobalKey<FormState>();
  bool _isLoading = false;
  bool _passwordVisible = false;
  final Map<String, bool> _directoryPasswordVisible = {};
  List<Map<String, dynamic>> _engineers = [];

  String _confirmPasswordMessage = '';
  Color _confirmPasswordMessageColor = Colors.transparent;

  // Updated professional color scheme
  Color get primaryColor => Theme.of(context).primaryColor;
  Color get secondaryColor => Theme.of(context).primaryColorLight;
  Color get backgroundColor => Theme.of(context).scaffoldBackgroundColor;
  Color get cardColor => Theme.of(context).cardColor;
  Color get accentColor => Theme.of(context).primaryColor;
  Color get errorColor => Theme.of(context).colorScheme.error;
  Color get successColor => Colors.green;
  Color get textColor =>
      Theme.of(context).textTheme.bodyLarge?.color ?? Colors.black;
  Color get textLightColor => Theme.of(context).hintColor;

  final TextEditingController _searchController = TextEditingController();
  List<Map<String, dynamic>> _filteredEngineers = [];
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>?
      _engineersSubscription;
  String _tenantId = '';
  int _currentPage = 1;
  static const int _pageSize = 10;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _tenantId = _sanitizeTenant(ThemeService.instance.databaseName);
    ThemeService.instance.addListener(_onTenantChanged);
    _initTenantAndEngineers();
  }

  String _sanitizeTenant(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty || trimmed == 'global_user_directory') {
      return '';
    }
    return trimmed;
  }

  String _currentTenantId() {
    final themeTenant = _sanitizeTenant(ThemeService.instance.databaseName);
    if (themeTenant.isNotEmpty) return themeTenant;
    return _sanitizeTenant(_tenantId);
  }

  Future<String> _resolveTenantId() async {
    final direct = _currentTenantId();
    if (direct.isNotEmpty) return direct;
    final prefs = await SharedPreferences.getInstance();
    final stored = _sanitizeTenant(
      prefs.getString(AuthStateService.kTenantId) ??
          prefs.getString(AuthStateService.kAdminOrgCollection) ??
          prefs.getString(AuthStateService.kDatabaseName) ??
          '',
    );
    if (mounted && stored.isNotEmpty && stored != _tenantId) {
      setState(() {
        _tenantId = stored;
      });
    }
    return stored;
  }

  Future<void> _initTenantAndEngineers() async {
    final resolved = await _resolveTenantId();
    if (!mounted) return;
    if (resolved != _tenantId) {
      setState(() {
        _tenantId = resolved;
      });
    }
    _subscribeToEngineers();
  }

  void _onTenantChanged() {
    final nextTenant = _sanitizeTenant(ThemeService.instance.databaseName);
    if (nextTenant != _tenantId) {
      if (!mounted) return;
      setState(() {
        _tenantId = nextTenant;
        _engineers = [];
        _filteredEngineers = [];
        _currentPage = 1;
      });
      _subscribeToEngineers();
    }
  }

  void _loadForEdit(Map<String, dynamic> engineer) {
    setState(() {
      _isEditing = true;
      _editingEngineerId = engineer['id'];
      _usernameController.text = engineer['Username'] ?? '';
      _emailController.text = engineer['Email'] ?? '';
      _phoneController.text = engineer['Phone'] ?? '';
      _specializationController.text = engineer['Specialization'] ?? '';
      _passwordController.clear();
      _confirmPasswordController.clear();
      _confirmPasswordMessage = '';
    });
    _tabController.animateTo(0);
  }

  void _cancelEdit() {
    _clearForm();
    setState(() {
      _isEditing = false;
      _editingEngineerId = null;
    });
  }

  void _applyFilterToEngineers(String query) {
    final cleanQuery = query.trim().toLowerCase();
    if (cleanQuery.isEmpty) {
      _filteredEngineers = List<Map<String, dynamic>>.from(_engineers);
    } else {
      _filteredEngineers = _engineers
          .where(
            (engineer) =>
                (engineer['Username'] ?? '').toString().toLowerCase().contains(
                  cleanQuery,
                ) ||
                (engineer['Specialization'] ?? '')
                    .toString()
                    .toLowerCase()
                    .contains(cleanQuery),
          )
          .toList();
    }
  }

  void _filterEngineers(String query) {
    setState(() {
      _currentPage = 1;
      _applyFilterToEngineers(query);
    });
  }

  @override
  Widget build(BuildContext context) {
    return WillPopScope(
      onWillPop: _onWillPop,
      child: Scaffold(
        backgroundColor: backgroundColor,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          leading: Container(
                  margin: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.05),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: IconButton(
                    icon: Icon(
                      Icons.arrow_back_ios_new_rounded,
                      color: textColor,
                      size: 18,
                    ),
                    onPressed: () => _onWillPop(),
                  ),
                ),
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Engineer Management',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: textColor,
                  letterSpacing: -0.5,
                ),
              ),
              Text(
                'Manage your service team',
                style: TextStyle(
                  fontSize: 12,
                  color: textLightColor,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
          centerTitle: false,
        ),
        body: ResponsiveWrapper(
          maxWidth: 960,
          child: TabBarView(
            controller: _tabController,
            children: [_buildEngineerForm(), _buildEngineersList()],
          ),
        ),
        bottomNavigationBar: Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(top: BorderSide(color: Color(0xFFE2E8F0), width: 1)),
          ),
          child: SafeArea(
            child: AnimatedBuilder(
              animation: _tabController,
              builder: (context, _) {
                final selectedIndex = _tabController.index;

                return SizedBox(
                  height: 60,
                  child: Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: () => _tabController.animateTo(0),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.person_add_rounded,
                                size: 22,
                                color: selectedIndex == 0
                                    ? primaryColor
                                    : const Color(0xFF94A3B8),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Add Engineer',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: selectedIndex == 0
                                      ? FontWeight.w800
                                      : FontWeight.w500,
                                  color: selectedIndex == 0
                                      ? primaryColor
                                      : const Color(0xFF64748B),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      Container(
                        width: 1,
                        height: 28,
                        color: const Color(0xFFE2E8F0),
                      ),
                      Expanded(
                        child: InkWell(
                          onTap: () => _tabController.animateTo(1),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.people_alt_rounded,
                                size: 22,
                                color: selectedIndex == 1
                                    ? primaryColor
                                    : const Color(0xFF94A3B8),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Directory',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: selectedIndex == 1
                                      ? FontWeight.w800
                                      : FontWeight.w500,
                                  color: selectedIndex == 1
                                      ? primaryColor
                                      : const Color(0xFF64748B),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEngineerForm() {
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.all(20),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [primaryColor, primaryColor.withValues(alpha: 0.7)],
                ),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                children: [
                  Icon(
                    _isEditing
                        ? Icons.edit_note_rounded
                        : Icons.person_add_alt_rounded,
                    color: Colors.white,
                    size: 28,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _isEditing ? 'Edit Engineer' : 'Add New Engineer',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            letterSpacing: -0.3,
                          ),
                        ),
                        Text(
                          _isEditing
                              ? 'Update information for this account'
                              : 'Create a new account for your service team',
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.white.withValues(alpha: 0.85),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),

            // Form Fields Container
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.04),
                    blurRadius: 15,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    _buildFormField(
                      controller: _usernameController,
                      label: 'Username',
                      icon: Icons.person_outline_rounded,
                      hint: 'Enter engineer username',
                      inputFormatters: [
                        FilteringTextInputFormatter.deny(RegExp(r'\s')),
                      ],
                      validator: (value) {
                        if (value == null || value.trim().isEmpty) {
                          return 'Please enter a username';
                        }
                        if (value.contains(' ')) {
                          return 'Username cannot contain spaces';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 20),
                    _buildFormField(
                      controller: _passwordController,
                      label: _isEditing
                          ? 'New Password (Optional)'
                          : 'Password',
                      icon: Icons.lock_outline_rounded,
                      hint: _isEditing
                          ? 'Leave blank to keep current password'
                          : 'Create a strong password',
                      isPasswordField: true,
                      validator: (value) {
                        if (!_isEditing && (value == null || value.isEmpty)) {
                          return 'Please enter a password';
                        }
                        if (value != null &&
                            value.isNotEmpty &&
                            value.length < 6) {
                          return 'Password must be at least 6 characters';
                        }
                        return null;
                      },
                      onChanged: (value) => _validateConfirmPassword(),
                    ),
                    const SizedBox(height: 20),
                    _buildFormField(
                      controller: _confirmPasswordController,
                      label: 'Confirm Password',
                      icon: Icons.shield_outlined,
                      hint: 'Re-enter your password',
                      isPasswordField: true,
                      validator: (value) {
                        if (_passwordController.text.isNotEmpty &&
                            value != _passwordController.text) {
                          return 'Passwords do not match';
                        }
                        return null;
                      },
                      onChanged: (value) => _validateConfirmPassword(),
                    ),
                    if (_confirmPasswordMessage.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(left: 16.0, top: 8),
                        child: Row(
                          children: [
                            Icon(
                              _confirmPasswordMessageColor == successColor
                                  ? Icons.check_circle_outline
                                  : Icons.error_outline,
                              color: _confirmPasswordMessageColor,
                              size: 14,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              _confirmPasswordMessage,
                              style: TextStyle(
                                color: _confirmPasswordMessageColor,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 20),
                    _buildFormField(
                      controller: _emailController,
                      label: 'Email Address',
                      icon: Icons.alternate_email_rounded,
                      hint: 'engineer@example.com',
                      keyboardType: TextInputType.emailAddress,
                      inputFormatters: [
                        FilteringTextInputFormatter.deny(RegExp(r'\s')),
                      ],
                      validator: (value) {
                        if (value == null || value.trim().isEmpty) {
                          return 'Please enter an email';
                        }
                        if (value.contains(' ')) {
                          return 'Email cannot contain spaces';
                        }
                        if (!RegExp(
                          r'^[\w-\.]+@([\w-]+\.)+[\w-]{2,4}$',
                        ).hasMatch(value.trim())) {
                          return 'Please enter a valid email';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 20),
                    _buildFormField(
                      controller: _phoneController,
                      label: 'Phone Number',
                      icon: Icons.phone_iphone_rounded,
                      hint: 'Enter 10-digit mobile number',
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      maxLength: 10,
                      validator: (value) {
                        if (value == null || value.isEmpty) {
                          return 'Please enter a phone number';
                        }
                        if (value.length != 10)
                          return 'Phone number must be 10 digits';
                        return null;
                      },
                    ),
                    const SizedBox(height: 20),
                    _buildFormField(
                      controller: _specializationController,
                      label: 'Specialization',
                      icon: Icons.architecture_rounded,
                      hint: 'e.g., AC Repair, Plumbing, Electrical',
                      validator: (value) => (value == null || value.isEmpty)
                          ? 'Please enter a specialization'
                          : null,
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 24),

            // Action Buttons
            Row(
              children: [
                Expanded(
                  child: ElevatedButton(
                    onPressed: _isLoading
                        ? null
                        : () async {
                            if (_formKey.currentState!.validate()) {
                              _addEngineer();
                            }
                          },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: primaryColor,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      elevation: 0,
                    ),
                    child: _isLoading
                        ? const SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(
                              color: Colors.white,
                              strokeWidth: 2,
                            ),
                          )
                        : Text(
                            _isEditing ? 'Update Account' : 'Create Account',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.5,
                            ),
                          ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Center(
              child: TextButton(
                onPressed: _isEditing ? _cancelEdit : _clearForm,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 12,
                  ),
                ),
                child: Text(
                  _isEditing ? 'Cancel Edit' : 'Clear Form',
                  style: TextStyle(
                    color: _isEditing ? errorColor : textLightColor,
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }

  void _validateConfirmPassword() {
    final password = _passwordController.text;
    final confirm = _confirmPasswordController.text;
    setState(() {
      if (confirm.isEmpty) {
        _confirmPasswordMessage = '';
        _confirmPasswordMessageColor = Colors.transparent;
      } else if (password == confirm) {
        _confirmPasswordMessage = 'Passwords match';
        _confirmPasswordMessageColor = successColor;
      } else {
        _confirmPasswordMessage = 'Passwords do not match';
        _confirmPasswordMessageColor = errorColor;
      }
    });
  }

  Widget _buildFormField({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    required String hint,
    bool obscureText = false,
    TextInputType keyboardType = TextInputType.text,
    String? Function(String?)? validator,
    bool isPasswordField = false,
    Function(String)? onChanged,
    List<TextInputFormatter>? inputFormatters,
    int? maxLength,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: textColor,
          ),
        ),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.grey.shade200, width: 1.5),
          ),
          child: TextFormField(
            controller: controller,
            obscureText: isPasswordField ? !_passwordVisible : obscureText,
            keyboardType: keyboardType,
            inputFormatters: inputFormatters,
            maxLength: maxLength,
            style: TextStyle(
              color: textColor,
              fontSize: 14,
              fontWeight: FontWeight.w500,
            ),
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: TextStyle(
                color: textLightColor.withValues(alpha: 0.6),
                fontSize: 13,
              ),
              prefixIcon: Icon(icon, color: primaryColor, size: 20),
              counterText: "",
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide.none,
              ),
              filled: true,
              fillColor: Colors.transparent,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 14,
              ),
              suffixIcon: isPasswordField
                  ? IconButton(
                      icon: Icon(
                        _passwordVisible
                            ? Icons.visibility
                            : Icons.visibility_off,
                        color: textLightColor,
                        size: 20,
                      ),
                      onPressed: () {
                        setState(() {
                          _passwordVisible = !_passwordVisible;
                        });
                      },
                    )
                  : null,
            ),
            validator: validator,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }

  Widget _buildEngineersList() {
    final int totalCount = _filteredEngineers.length;
    final int totalPages =
        totalCount == 0 ? 1 : (totalCount / _pageSize).ceil();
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
    final List<Map<String, dynamic>> pagedEngineers = _filteredEngineers.isEmpty
        ? []
        : _filteredEngineers.sublist(
            startIndex,
            endIndex.clamp(startIndex, totalCount),
          );

    return Column(
      children: [
        // Search Bar Container
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
          child: Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0xFFE2E8F0), width: 1.5),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.02),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: TextField(
              controller: _searchController,
              onChanged: _filterEngineers,
              style: const TextStyle(fontSize: 14, color: Color(0xFF0F172A)),
              decoration: InputDecoration(
                hintText: 'Search by name or specialization...',
                hintStyle: TextStyle(
                  color: const Color(0xFF94A3B8),
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
                prefixIcon: Icon(
                  Icons.search_rounded,
                  color: primaryColor,
                  size: 22,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(20),
                  borderSide: BorderSide.none,
                ),
                filled: true,
                fillColor: Colors.white,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
              ),
            ),
          ),
        ),

        const SizedBox(height: 4),

        Expanded(
          child: _filteredEngineers.isEmpty
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.05),
                              blurRadius: 10,
                            ),
                          ],
                        ),
                        child: Icon(
                          Icons.person_search_rounded,
                          size: 44,
                          color: const Color(0xFF94A3B8),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        _searchController.text.isEmpty
                            ? 'No engineers found'
                            : 'No results for "${_searchController.text}"',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'Try adjusting your search criteria',
                        style: TextStyle(
                          fontSize: 13,
                          color: Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                  physics: const BouncingScrollPhysics(),
                  itemCount: pagedEngineers.length,
                  itemBuilder: (context, index) {
                    final engineer = pagedEngineers[index];
                    return Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: const Color(0xFFE2E8F0),
                          width: 1,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.03),
                            blurRadius: 14,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(20),
                          onTap: () => _loadForEdit(engineer),
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Row(
                              children: [
                                Container(
                                  width: 48,
                                  height: 48,
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      colors: [
                                        primaryColor,
                                        primaryColor.withValues(alpha: 0.8),
                                      ],
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                    ),
                                    borderRadius: BorderRadius.circular(16),
                                    boxShadow: [
                                      BoxShadow(
                                        color: primaryColor.withValues(
                                          alpha: 0.25,
                                        ),
                                        blurRadius: 8,
                                        offset: const Offset(0, 3),
                                      ),
                                    ],
                                  ),
                                  child: Center(
                                    child: Text(
                                      (engineer['Username'] ?? 'U')
                                          .substring(0, 1)
                                          .toUpperCase(),
                                      style: const TextStyle(
                                        fontSize: 20,
                                        fontWeight: FontWeight.w800,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 4,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          Text(
                                            engineer['Username'] ?? 'No Name',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 16,
                                              fontWeight: FontWeight.w800,
                                              color: Color(0xFF0F172A),
                                              letterSpacing: -0.3,
                                            ),
                                          ),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 7,
                                              vertical: 2.5,
                                            ),
                                            decoration: BoxDecoration(
                                              color: primaryColor.withValues(
                                                alpha: 0.1,
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                            ),
                                            child: Text(
                                              engineer['Specialization'] ??
                                                  'Service Engineer',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 10,
                                                fontWeight: FontWeight.w800,
                                                color: primaryColor,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 6),
                                      Row(
                                        children: [
                                          Icon(
                                            Icons.email_outlined,
                                            size: 13,
                                            color: const Color(0xFF64748B),
                                          ),
                                          const SizedBox(width: 6),
                                          Expanded(
                                            child: Text(
                                              engineer['Email'] ?? 'No Email',
                                              style: const TextStyle(
                                                fontSize: 12,
                                                color: Color(0xFF64748B),
                                                fontWeight: FontWeight.w500,
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          Builder(
                                            builder: (_) {
                                              final isActive =
                                                  AuthStateService
                                                      .isAccountActiveFromData(
                                                        engineer,
                                                      );
                                              return Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 6,
                                                      vertical: 2,
                                                    ),
                                                decoration: BoxDecoration(
                                                  color: isActive
                                                      ? const Color(0xFFDCFCE7)
                                                      : const Color(0xFFFEE2E2),
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                ),
                                                child: Text(
                                                  isActive
                                                      ? 'Active'
                                                      : 'Deactive',
                                                  style: TextStyle(
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.w700,
                                                    color: isActive
                                                        ? const Color(
                                                            0xFF15803D,
                                                          )
                                                        : const Color(
                                                            0xFFDC2626,
                                                          ),
                                                  ),
                                                ),
                                              );
                                            },
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 3),
                                      Row(
                                        children: [
                                          Icon(
                                            Icons.phone_android_rounded,
                                            size: 13,
                                            color: const Color(0xFF64748B),
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            engineer['Phone'] ?? 'No Phone',
                                            style: const TextStyle(
                                              fontSize: 12,
                                              color: Color(0xFF64748B),
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Row(
                                        children: [
                                          Icon(
                                            Icons.lock_outline_rounded,
                                            size: 13,
                                            color: const Color(0xFF64748B),
                                          ),
                                          const SizedBox(width: 6),
                                          Expanded(
                                            child: Text(
                                              (engineer['Password']
                                                          ?.toString()
                                                          .isNotEmpty ??
                                                      false)
                                                  ? ((_directoryPasswordVisible[engineer['id']] ??
                                                            false)
                                                        ? engineer['Password']
                                                              .toString()
                                                        : '••••••••')
                                                  : 'No password set',
                                              style: const TextStyle(
                                                fontSize: 12,
                                                color: Color(0xFF64748B),
                                                fontWeight: FontWeight.w500,
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          InkWell(
                                            onTap: () {
                                              setState(() {
                                                _directoryPasswordVisible[engineer['id']] =
                                                    !(_directoryPasswordVisible[engineer['id']] ??
                                                        false);
                                              });
                                            },
                                            borderRadius: BorderRadius.circular(
                                              8,
                                            ),
                                            child: Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 6,
                                                    vertical: 4,
                                                  ),
                                              child: Icon(
                                                (_directoryPasswordVisible[engineer['id']] ??
                                                        false)
                                                    ? Icons.visibility
                                                    : Icons.visibility_off,
                                                size: 15,
                                                color: primaryColor,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                Row(
                                  children: [
                                    InkWell(
                                      onTap: () => _loadForEdit(engineer),
                                      borderRadius: BorderRadius.circular(10),
                                      child: Container(
                                        padding: const EdgeInsets.all(8),
                                        decoration: BoxDecoration(
                                          color: primaryColor.withValues(
                                            alpha: 0.08,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                        child: Icon(
                                          Icons.edit_rounded,
                                          color: primaryColor,
                                          size: 18,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Builder(
                                      builder: (_) {
                                        final isActive =
                                            AuthStateService
                                                .isAccountActiveFromData(
                                                  engineer,
                                                );
                                        return InkWell(
                                          onTap: () => _toggleEngineerStatus(
                                            engineer['id']?.toString(),
                                            (engineer['Username'] ?? 'Engineer')
                                                .toString(),
                                            (engineer['Email'] ?? '').toString(),
                                            isActive,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                          child: Tooltip(
                                            message: isActive
                                                ? 'Deactivate Account'
                                                : 'Activate Account',
                                            child: Container(
                                              padding: const EdgeInsets.all(8),
                                              decoration: BoxDecoration(
                                                color:
                                                    (isActive
                                                            ? errorColor
                                                            : successColor)
                                                        .withValues(
                                                          alpha: 0.08,
                                                        ),
                                                borderRadius:
                                                    BorderRadius.circular(10),
                                              ),
                                              child: Icon(
                                                LucideIcons.power,
                                                color: isActive
                                                    ? errorColor
                                                    : successColor,
                                                size: 18,
                                              ),
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
        if (_filteredEngineers.isNotEmpty)
          SafeArea(
            top: false,
            child: CompactPaginationBar(
              currentPage: _currentPage,
              totalPages: totalPages,
              startIndex: startIndex,
              endIndex: endIndex,
              totalCount: totalCount,
              itemLabel: 'engineers',
              primaryColor: primaryColor,
              onPageChanged: (p) => setState(() => _currentPage = p),
            ),
          ),
      ],
    );
  }

  Map<String, dynamic> _mapEngineerDoc(
    String id,
    Map<String, dynamic> data,
  ) {
    return {
      'id': id,
      'Username': data['Username'],
      'Email': data['Email'],
      'Phone': data['Phone'],
      'Specialization': data['Specialization'],
      'Password': data['Password'],
      'isActive': data['isActive'] ?? true,
      'status': data['status'] ?? 'Active',
    };
  }

  void _subscribeToEngineers() {
    _engineersSubscription?.cancel();
    final tenantId = _currentTenantId();
    if (tenantId.isEmpty) {
      if (mounted) {
        setState(() {
          _engineers = [];
          _filteredEngineers = [];
          _currentPage = 1;
        });
      }
      return;
    }
    _engineersSubscription = FirestoreService.instance
        .collection('EngineerLogin', tenantId: tenantId)
        .orderBy('createdAt', descending: true)
        .snapshots()
        .listen(
          (querySnapshot) {
            if (!mounted) return;
            setState(() {
              _engineers = querySnapshot.docs
                  .where((doc) {
                    final docTenant =
                        (doc.data()['tenantId'] ?? '').toString().trim();
                    return docTenant.isEmpty || docTenant == tenantId;
                  })
                  .map((doc) => _mapEngineerDoc(doc.id, doc.data()))
                  .toList();
              _applyFilterToEngineers(_searchController.text);
            });
          },
          onError: (error) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('Failed to fetch engineers: ${error.toString()}'),
                  backgroundColor: errorColor,
                ),
              );
            }
          },
        );
  }

  void _upsertLocalEngineer(Map<String, dynamic> updatedEngineer) {
    if (!mounted) return;
    final id = updatedEngineer['id'];
    setState(() {
      final idx = _engineers.indexWhere((e) => e['id'] == id);
      if (idx >= 0) {
        _engineers[idx] = {..._engineers[idx], ...updatedEngineer};
      } else {
        _engineers.insert(0, updatedEngineer);
      }
      _applyFilterToEngineers(_searchController.text);
    });
  }

  Future<void> _addEngineer() async {
    if (_isLoading) return;
    if (_formKey.currentState!.validate()) {
      setState(() {
        _isLoading = true;
      });

      try {
        final tenantId = await _resolveTenantId();
        if (tenantId.isEmpty) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: const Text(
                  'Organization tenant not found. Please log in again.',
                ),
                backgroundColor: errorColor,
              ),
            );
          }
          return;
        }

        final collection = FirestoreService.instance.collection(
          'EngineerLogin',
          tenantId: tenantId,
        );

        if (_isEditing && _editingEngineerId != null) {
          final cleanUsername = _usernameController.text
              .replaceAll(RegExp(r'\s+'), '')
              .trim();
          final cleanEmail = _emailController.text
              .replaceAll(RegExp(r'\s+'), '')
              .trim()
              .toLowerCase();
          final cleanPhone = _phoneController.text.trim();
          final cleanSpec = _specializationController.text.trim();

          // Update existing
          final data = {
            'Username': cleanUsername,
            'Email': cleanEmail,
            'Phone': cleanPhone,
            'Specialization': cleanSpec,
            'updatedAt': FieldValue.serverTimestamp(),
          };

          if (_passwordController.text.isNotEmpty) {
            data['Password'] = _passwordController.text;
          }

          final editId = _editingEngineerId!;
          await collection.doc(editId).update(data);

          _upsertLocalEngineer({
            'id': editId,
            'Username': cleanUsername,
            'Email': cleanEmail,
            'Phone': cleanPhone,
            'Specialization': cleanSpec,
            if (_passwordController.text.isNotEmpty)
              'Password': _passwordController.text,
          });

          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text('Engineer updated successfully!'),
              backgroundColor: successColor,
            ),
          );
        } else {
          final cleanUsername = _usernameController.text
              .replaceAll(RegExp(r'\s+'), '')
              .trim();
          final cleanEmail = _emailController.text
              .replaceAll(RegExp(r'\s+'), '')
              .trim()
              .toLowerCase();
          final cleanPhone = _phoneController.text.trim();
          final cleanSpec = _specializationController.text.trim();

          // Fast local duplicate check before hitting network
          if (_engineers.any(
            (e) =>
                (e['Username'] ?? '').toString().toLowerCase() ==
                cleanUsername.toLowerCase(),
          )) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Username already exists'),
                  backgroundColor: Colors.orange,
                ),
              );
            }
            return;
          }

          // Run subscription limit check & username uniqueness check in parallel
          final appId = ThemeService.instance.appName;
          final results = await Future.wait([
            FirestoreService.instance.getActiveSubscriptionAppId(
              tenantId: tenantId,
              appId: appId,
            ),
            collection
                .where('Username', isEqualTo: cleanUsername)
                .limit(1)
                .get(),
          ]);

          final actualAppId = results[0] as String;
          final existingUserQuery =
              results[1] as QuerySnapshot<Map<String, dynamic>>;

          if (existingUserQuery.docs.isNotEmpty) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Username already exists'),
                  backgroundColor: Colors.orange,
                ),
              );
            }
            return;
          }

          final subSnapshot = await FirestoreService.instance
              .subscriptionsRef(tenantId: tenantId, appId: actualAppId)
              .limit(1)
              .get();

          if (subSnapshot.docs.isNotEmpty) {
            final subData = subSnapshot.docs.first.data();
            final limits = subData['limits'] as Map<String, dynamic>?;
            final maxEngineers = limits?['maxEngineers'] as int?;

            if (maxEngineers != null && _engineers.length >= maxEngineers) {
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      'Subscription limit reached. You can only create up to $maxEngineers engineers.',
                    ),
                    backgroundColor: errorColor,
                  ),
                );
              }
              return;
            }
          }

          final now = DateTime.now();
          final formattedDate =
              '${now.day.toString().padLeft(2, '0')}${now.month.toString().padLeft(2, '0')}${now.year}';
          final docId = '${cleanUsername}_$formattedDate';

          await collection.doc(docId).set({
            'Username': cleanUsername,
            'Password': _passwordController.text,
            'Email': cleanEmail,
            'Phone': cleanPhone,
            'Specialization': cleanSpec,
            'isActive': true,
            'status': 'Active',
            'createdAt': FieldValue.serverTimestamp(),
          });

          _upsertLocalEngineer({
            'id': docId,
            'Username': cleanUsername,
            'Password': _passwordController.text,
            'Email': cleanEmail,
            'Phone': cleanPhone,
            'Specialization': cleanSpec,
            'isActive': true,
            'status': 'Active',
          });

          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text('Engineer created successfully!'),
              backgroundColor: successColor,
            ),
          );
        }

        _isEditing ? _cancelEdit() : _clearForm();
      } catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Operation failed: ${error.toString()}'),
              backgroundColor: errorColor,
            ),
          );
        }
      } finally {
        if (mounted) {
          setState(() {
            _isLoading = false;
          });
        }
      }
    }
  }

  Future<void> _toggleEngineerStatus(
    String? id,
    String username,
    String email,
    bool currentlyActive,
  ) async {
    if (id == null) return;
    final nextActive = !currentlyActive;
    final actionLabel = nextActive ? 'Activate' : 'Deactivate';

    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text('$actionLabel Account', style: TextStyle(color: textColor)),
        content: Text(
          nextActive
              ? 'Are you sure you want to activate $username\'s account? They will be able to log in again.'
              : 'Are you sure you want to deactivate $username\'s account? They will not be able to log in, while all existing tickets, attendance, and history will be preserved.',
          style: TextStyle(color: textLightColor),
        ),
        backgroundColor: cardColor,
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text('Cancel', style: TextStyle(color: textLightColor)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: nextActive ? successColor : errorColor,
              foregroundColor: Colors.white,
            ),
            child: Text(actionLabel),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        final tenantId = await _resolveTenantId();
        if (tenantId.isEmpty) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: const Text(
                  'Organization tenant not found. Please log in again.',
                ),
                backgroundColor: errorColor,
              ),
            );
          }
          return;
        }

        await Future.wait([
          FirestoreService.instance
              .collection('EngineerLogin', tenantId: tenantId)
              .doc(id)
              .set({
            'isActive': nextActive,
            'status': nextActive ? 'Active' : 'Deactivated',
            'statusUpdatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true)),
          AuthStateService.instance.syncUserAccountActiveStatus(
            tenantId: tenantId,
            email: email,
            isActive: nextActive,
          ),
        ]);

        _upsertLocalEngineer({
          'id': id,
          'isActive': nextActive,
          'status': nextActive ? 'Active' : 'Deactivated',
        });

        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Engineer ${nextActive ? 'activated' : 'deactivated'} successfully',
            ),
            backgroundColor: nextActive ? successColor : errorColor,
          ),
        );
      } catch (error) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to update engineer status: ${error.toString()}'),
            backgroundColor: errorColor,
          ),
        );
      }
    }
  }

  void _clearForm() {
    FocusScope.of(context).unfocus();
    _usernameController.clear();
    _passwordController.clear();
    _confirmPasswordController.clear();
    _emailController.clear();
    _phoneController.clear();
    _specializationController.clear();
    setState(() {
      _confirmPasswordMessage = '';
      _confirmPasswordMessageColor = Colors.transparent;
      _passwordVisible = false;
    });
  }

  @override
  void dispose() {
    ThemeService.instance.removeListener(_onTenantChanged);
    _engineersSubscription?.cancel();
    _usernameController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _specializationController.dispose();
    _searchController.dispose();
    _tabController.dispose();
    super.dispose();
  }
}
