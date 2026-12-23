import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:subscription_rooks_app/services/auth_state_service.dart';
import 'package:subscription_rooks_app/services/firestore_service.dart';
import 'package:subscription_rooks_app/services/theme_service.dart';
import 'package:subscription_rooks_app/utils/responsive_wrapper.dart';
import 'package:subscription_rooks_app/widgets/compact_pagination_bar.dart';

class AMCCreatePage extends StatefulWidget {
  const AMCCreatePage({super.key});

  @override
  State<AMCCreatePage> createState() => _AMCCreatePageState();
}

class _AMCCreatePageState extends State<AMCCreatePage>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final TextEditingController _searchController = TextEditingController();
  List<Map<String, dynamic>> _customers = [];
  List<Map<String, dynamic>> _filteredCustomers = [];
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>?
      _customersSubscription;
  String _tenantId = '';
  int _currentPage = 1;
  static const int _pageSize = 10;

  final _formKey = GlobalKey<FormState>();
  final TextEditingController _usernameController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _confirmPasswordController =
      TextEditingController();

  bool _obscurePassword = true;
  final Map<String, bool> _directoryPasswordVisible = {};
  bool _isLoading = false;
  bool _isCheckingEmail = false;
  bool _isCheckingPhone = false;
  String? _emailError;
  String? _phoneError;

  // New variables for edit mode
  bool _isEditMode = false;
  String? _editingDocId;
  String? _originalEmail;
  String? _originalPhone;

  // Dynamic Color Palette from ThemeService
  late Color primaryColor;
  late Color secondaryColor;
  late Color backgroundColor;
  final Color accentColor = const Color(0xFF00D2FF);
  final Color textColor = const Color(0xFF1A1A2E);
  final Color textLightColor = const Color(0xFF6C6C7A);
  final Color errorColor = const Color(0xFFE74C3C);
  final Color successColor = const Color(0xFF2ECC71);
  final Color editModeColor = const Color(0xFFF39C12);
  final Color cardColor = const Color(0xFFFFFFFF);

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _tenantId = _sanitizeTenant(ThemeService.instance.databaseName);
    ThemeService.instance.addListener(_onTenantChanged);
    _initTenantAndCustomers();
  }

  @override
  void dispose() {
    ThemeService.instance.removeListener(_onTenantChanged);
    _customersSubscription?.cancel();
    _tabController.dispose();
    _usernameController.dispose();
    _emailController.dispose();
    _phoneController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _searchController.dispose();
    super.dispose();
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

  Future<void> _initTenantAndCustomers() async {
    final resolved = await _resolveTenantId();
    if (!mounted) return;
    if (resolved != _tenantId) {
      setState(() {
        _tenantId = resolved;
      });
    }
    _fetchCustomers();
  }

  void _onTenantChanged() {
    final nextTenant = _sanitizeTenant(ThemeService.instance.databaseName);
    if (nextTenant != _tenantId) {
      if (!mounted) return;
      setState(() {
        _tenantId = nextTenant;
        _customers = [];
        _filteredCustomers = [];
        _currentPage = 1;
      });
      _fetchCustomers();
    }
  }

  Future<void> _fetchCustomers() async {
    _customersSubscription?.cancel();
    final tenantId = _currentTenantId();
    if (tenantId.isEmpty) {
      if (mounted) {
        setState(() {
          _customers = [];
          _filteredCustomers = [];
          _currentPage = 1;
        });
      }
      return;
    }

    _customersSubscription = FirestoreService.instance
        .collection('AMC_user', tenantId: tenantId)
        .snapshots()
        .listen((snapshot) {
      if (mounted) {
        setState(() {
          _customers = snapshot.docs
              .where((doc) {
                final docTenant =
                    (doc.data()['tenantId'] ?? '').toString().trim();
                return docTenant.isEmpty || docTenant == tenantId;
              })
              .map((doc) {
                final data = doc.data();
                return {...data, 'id': doc.id};
              })
              .toList();

          final query = _searchController.text.trim();
          if (query.isEmpty) {
            _filteredCustomers = _customers;
          } else {
            final q = query.toLowerCase();
            _filteredCustomers = _customers
                .where(
                  (customer) =>
                      (customer['name'] ?? '').toString().toLowerCase().contains(q) ||
                      (customer['email'] ?? '').toString().toLowerCase().contains(q) ||
                      (customer['Id'] ?? '').toString().toLowerCase().contains(q),
                )
                .toList();
          }

          final totalPages = _filteredCustomers.isEmpty
              ? 1
              : (_filteredCustomers.length / _pageSize).ceil();
          if (_currentPage > totalPages) {
            _currentPage = totalPages;
          }
          if (_currentPage < 1) {
            _currentPage = 1;
          }
        });
      }
    });
  }

  void _filterCustomers(String query) {
    setState(() {
      _currentPage = 1;
      final q = query.trim().toLowerCase();
      if (q.isEmpty) {
        _filteredCustomers = _customers;
      } else {
        _filteredCustomers = _customers
            .where(
              (customer) =>
                  (customer['name'] ?? '').toString().toLowerCase().contains(q) ||
                  (customer['email'] ?? '').toString().toLowerCase().contains(q) ||
                  (customer['Id'] ?? '').toString().toLowerCase().contains(q),
            )
            .toList();
      }
    });
  }

  void _clearForm() {
    _formKey.currentState?.reset();
    _usernameController.clear();
    _emailController.clear();
    _phoneController.clear();
    _passwordController.clear();
    _confirmPasswordController.clear();
    setState(() {
      _obscurePassword = true;
      _emailError = null;
      _phoneError = null;
      _isEditMode = false;
      _editingDocId = null;
      _originalEmail = null;
      _originalPhone = null;
    });
  }

  void _loadAccountForEdit(Map<String, dynamic> data, String docId) {
    setState(() {
      _isEditMode = true;
      _editingDocId = docId;
      _usernameController.text = data['name'] ?? '';
      _emailController.text = data['email'] ?? '';
      _phoneController.text = data['Phone Number'] ?? '';
      _originalEmail = data['email'] ?? '';
      _originalPhone = data['Phone Number'] ?? '';
      _passwordController.clear();
      _confirmPasswordController.clear();
    });

    _tabController.animateTo(0);
  }

  Future<bool> _checkEmailExists(String email) async {
    try {
      final tenantId = await _resolveTenantId();
      if (tenantId.isEmpty) return false;
      final querySnapshot = await FirestoreService.instance
          .collection('AMC_user', tenantId: tenantId)
          .where('email', isEqualTo: email.toLowerCase().trim())
          .limit(1)
          .get();

      return querySnapshot.docs.isNotEmpty;
    } catch (e) {
      print('Error checking email: $e');
      return false;
    }
  }

  Future<String?> _validateEmailUnique(String? value) async {
    // Skip validation if we're in edit mode and email hasn't changed
    if (_isEditMode && value == _originalEmail) {
      setState(() {
        _emailError = null;
      });
      return null;
    }

    final basicValidation = _validateEmail(value);
    if (basicValidation != null) {
      setState(() {
        _emailError = null;
      });
      return basicValidation;
    }

    setState(() {
      _isCheckingEmail = true;
      _emailError = null;
    });

    try {
      final emailExists = await _checkEmailExists(value!);
      if (emailExists) {
        setState(() {
          _emailError = 'This email is already registered';
        });
        return _emailError;
      }
      setState(() {
        _emailError = null;
      });
      return null;
    } catch (e) {
      setState(() {
        _emailError = 'Error checking email availability';
      });
      return _emailError;
    } finally {
      setState(() {
        _isCheckingEmail = false;
      });
    }
  }

  String? _validateEmail(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Please enter your email';
    }
    if (value.contains(' ')) {
      return 'Email cannot contain spaces';
    }
    final emailRegex = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
    if (!emailRegex.hasMatch(value.trim())) {
      return 'Please enter a valid email address';
    }
    return null;
  }

  Future<String?> _validatePhoneNumberUnique(String? value) async {
    // Skip validation if we're in edit mode and phone hasn't changed
    if (_isEditMode && value == _originalPhone) {
      setState(() {
        _phoneError = null;
      });
      return null;
    }

    if (value == null || value.isEmpty) {
      setState(() {
        _phoneError = null;
      });
      return 'Please enter a phone number';
    }
    final numericRegex = RegExp(r'^\d{10}$');
    if (!numericRegex.hasMatch(value)) {
      setState(() {
        _phoneError = null;
      });
      return 'Phone number must be exactly 10 digits';
    }

    setState(() {
      _isCheckingPhone = true;
      _phoneError = null;
    });

    try {
      final tenantId = await _resolveTenantId();
      if (tenantId.isEmpty) {
        return 'Organization tenant not found';
      }
      final querySnapshot = await FirestoreService.instance
          .collection('AMC_user', tenantId: tenantId)
          .where('Phone Number', isEqualTo: value)
          .limit(1)
          .get();

      if (querySnapshot.docs.isNotEmpty) {
        setState(() {
          _phoneError = 'This phone number is already registered';
        });
        return _phoneError;
      } else {
        setState(() {
          _phoneError = null;
        });
        return null;
      }
    } catch (e) {
      setState(() {
        _phoneError = 'Error checking phone number';
      });
      return _phoneError;
    } finally {
      setState(() {
        _isCheckingPhone = false;
      });
    }
  }

  String? _validatePhoneNumberBasic(String? value) {
    if (value == null || value.isEmpty) {
      return 'Please enter a phone number';
    }
    if (!RegExp(r'^\d{10}$').hasMatch(value)) {
      return 'Phone number must be exactly 10 digits';
    }
    if (_phoneError != null) {
      return _phoneError;
    }
    return null;
  }

  String? _validatePassword(String? value) {
    // In edit mode, password is optional
    if (_isEditMode && (value == null || value.isEmpty)) {
      return null;
    }

    if (value == null || value.isEmpty) {
      return 'Please enter a password';
    }
    if (value.length < 8) {
      return 'Password must be at least 8 characters long';
    }
    if (!value.contains(RegExp(r'[A-Z]'))) {
      return 'Password must contain at least one uppercase letter';
    }
    if (!value.contains(RegExp(r'[0-9]'))) {
      return 'Password must contain at least one number';
    }
    return null;
  }

  String? _validateConfirmPassword(String? value) {
    // In edit mode, if password is empty, confirmation should also be empty
    if (_isEditMode && _passwordController.text.isEmpty) {
      return null;
    }

    if (value == null || value.isEmpty) {
      return 'Please confirm your password';
    }
    if (value != _passwordController.text) {
      return 'Passwords do not match';
    }
    return null;
  }

  Future<void> _toggleAccountStatus(
    String docId,
    String userName,
    String email,
    bool currentlyActive,
  ) async {
    final nextActive = !currentlyActive;
    final actionLabel = nextActive ? 'Activate' : 'Deactivate';
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(
          '$actionLabel Account',
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
        ),
        content: Text(
          nextActive
              ? 'Are you sure you want to activate $userName\'s account? They will be able to log in again.'
              : 'Are you sure you want to deactivate $userName\'s account? They will not be able to log in, while all existing records and history will be preserved.',
          style: const TextStyle(fontSize: 13.5, color: Color(0xFF475569)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: nextActive
                  ? const Color(0xFF16A34A)
                  : const Color(0xFFDC2626),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            child: Text(actionLabel),
          ),
        ],
      ),
    );

    if (confirmed != true) return;
    final tenantId = await _resolveTenantId();
    if (tenantId.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Organization tenant not found. Please log in again.',
          ),
          backgroundColor: errorColor,
        ),
      );
      return;
    }
    await FirestoreService.instance
        .collection('AMC_user', tenantId: tenantId)
        .doc(docId)
        .set({
          'isActive': nextActive,
          'status': nextActive ? 'Active' : 'Deactivated',
          'statusUpdatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
    await AuthStateService.instance.syncUserAccountActiveStatus(
      tenantId: tenantId,
      email: email,
      isActive: nextActive,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '$userName account ${nextActive ? 'activated' : 'deactivated'} successfully!',
        ),
        backgroundColor: nextActive ? Colors.green : const Color(0xFFDC2626),
      ),
    );
  }

  Widget _buildDetailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
          ),
          Text(
            value,
            style: const TextStyle(color: Colors.black54, fontSize: 13),
          ),
        ],
      ),
    );
  }

  Widget _buildAccountCreatedDialog(
    String userName,
    String email,
    String password,
    String id,
  ) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16.0)),
      elevation: 0,
      backgroundColor: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.1),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircleAvatar(
              radius: 24,
              backgroundColor: Color(0xFFE8F5E9),
              child: Icon(
                Icons.check_circle_outline,
                color: Colors.green,
                size: 32,
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Account Created',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            Text(
              'AMC ID: $id',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                color: primaryColor,
              ),
            ),
            const SizedBox(height: 16),
            _buildDetailRow('Name', userName),
            _buildDetailRow('Email', email),
            _buildDetailRow('Password', password),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(false),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8.0),
                      ),
                    ),
                    child: Text(
                      'CLOSE',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: primaryColor,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () => Navigator.of(context).pop(true),
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8.0),
                      ),
                      backgroundColor: primaryColor,
                    ),
                    child: const Text(
                      'CONFIRM',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _submitForm() async {
    if (_isLoading) return;
    if (_formKey.currentState?.validate() ?? false) {
      final bool? shouldProceed = await showDialog(
        context: context,
        builder: (BuildContext context) {
          return _buildConfirmationDialog();
        },
      );

      if (shouldProceed == true) {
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
              setState(() {
                _isLoading = false;
              });
            }
            return;
          }

          if (_isEditMode) {
            // Update existing account - only password can be changed
            final updateData = <String, dynamic>{};

            // Only update password if a new one is provided
            if (_passwordController.text.isNotEmpty) {
              updateData['password'] = _passwordController.text;
            }

            await FirestoreService.instance
                .collection('AMC_user', tenantId: tenantId)
                .doc(_editingDocId)
                .update(updateData);

            if (!mounted) return;

            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Account updated successfully!'),
                backgroundColor: accentColor,
              ),
            );

            _clearForm();
          } else {
            // Create new account (existing logic)

            final cleanEmail = _emailController.text
                .replaceAll(RegExp(r'\s+'), '')
                .trim()
                .toLowerCase();

            // Run subscription limit check, email uniqueness, and phone uniqueness in parallel
            final validationResults = await Future.wait([
              FirestoreService.instance
                  .subscriptionsRef(tenantId: tenantId, appId: tenantId)
                  .limit(1)
                  .get(),
              _checkEmailExists(cleanEmail),
              FirestoreService.instance
                  .collection('AMC_user', tenantId: tenantId)
                  .where('Phone Number', isEqualTo: _phoneController.text)
                  .limit(1)
                  .get(),
            ]);

            final subSnapshot =
                validationResults[0] as QuerySnapshot<Map<String, dynamic>>;
            final emailExists = validationResults[1] as bool;
            final phoneQuery =
                validationResults[2] as QuerySnapshot<Map<String, dynamic>>;

            if (subSnapshot.docs.isNotEmpty) {
              final subData = subSnapshot.docs.first.data();
              final limits = subData['limits'] as Map<String, dynamic>?;
              final maxCustomers = limits?['maxCustomers'] as int?;

              if (maxCustomers != null && _customers.length >= maxCustomers) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        'Subscription limit reached. You can only create up to $maxCustomers customers.',
                      ),
                      backgroundColor: errorColor,
                    ),
                  );
                  setState(() {
                    _isLoading = false;
                  });
                }
                return;
              }
            }

            if (emailExists) {
              if (!mounted) return;
              setState(() {
                _emailError = 'This email is already registered';
                _isLoading = false;
              });
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('Email $cleanEmail is already registered!'),
                  backgroundColor: errorColor,
                ),
              );
              return;
            }

            if (phoneQuery.docs.isNotEmpty) {
              if (!mounted) return;
              setState(() {
                _phoneError = 'This phone number is already registered';
                _isLoading = false;
              });
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    'Phone number ${_phoneController.text} is already registered!',
                  ),
                  backgroundColor: errorColor,
                ),
              );
              return;
            }

            String newAmcId;
            try {
              final allDocs = await FirestoreService.instance
                  .collection('AMC_user', tenantId: tenantId)
                  .get();

              if (allDocs.docs.isEmpty) {
                newAmcId = 'AMC001';
              } else {
                int highestNumber = 0;
                for (var doc in allDocs.docs) {
                  final data = doc.data();
                  final id = data['Id'];
                  if (id != null && id.toString().startsWith('AMC')) {
                    try {
                      final numberPart = id.toString().substring(3);
                      final number = int.parse(numberPart);
                      if (number > highestNumber) {
                        highestNumber = number;
                      }
                    } catch (e) {
                      print('Skipping invalid ID format: $id');
                    }
                  }
                }
                newAmcId =
                    'AMC${(highestNumber + 1).toString().padLeft(3, '0')}';
              }
            } catch (e) {
              print('Error generating AMC ID: $e');
              final timestamp = DateTime.now().millisecondsSinceEpoch;
              final count = await FirestoreService.instance
                  .collection('AMC_user', tenantId: tenantId)
                  .get()
                  .then((snapshot) => snapshot.docs.length);
              newAmcId = 'AMC${(count + 1).toString().padLeft(3, '0')}';
            }

            await FirestoreService.instance
                .collection('AMC_user', tenantId: tenantId)
                .doc(newAmcId)
                .set({
                  'email': cleanEmail,
                  'name': _usernameController.text.trim(),
                  'password': _passwordController.text,
                  'Phone Number': _phoneController.text.trim(),
                  'Id': newAmcId,
                  'createdAt': FieldValue.serverTimestamp(),
                });

            if (!mounted) return;

            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  'Account created successfully with ID: $newAmcId',
                ),
                backgroundColor: accentColor,
              ),
            );

            // Store values before clearing the form
            final userName = _usernameController.text;
            final email = _emailController.text;
            final password = _passwordController.text;

            showDialog(
              context: context,
              builder: (BuildContext context) {
                return _buildAccountCreatedDialog(
                  userName,
                  email,
                  password,
                  newAmcId,
                );
              },
            );

            _clearForm();
          }
        } catch (e) {
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Error ${_isEditMode ? 'updating' : 'creating'} account: $e',
              ),
              backgroundColor: errorColor,
            ),
          );
          print('Detailed error: $e');
        } finally {
          if (mounted) {
            setState(() {
              _isLoading = false;
            });
          }
        }
      }
    }
  }

  Widget _buildConfirmationDialog() {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16.0)),
      elevation: 0,
      backgroundColor: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.1),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              _isEditMode ? Icons.edit_outlined : Icons.account_circle_outlined,
              size: 48,
              color: _isEditMode ? editModeColor : primaryColor,
            ),
            const SizedBox(height: 16),
            Text(
              _isEditMode
                  ? 'Confirm Account Update'
                  : 'Confirm Account Creation',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: _isEditMode ? editModeColor : primaryColor,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              _isEditMode
                  ? 'Are you sure you want to update this account? Only password will be changed.'
                  : 'Are you sure you want to create this account?',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 14, color: Colors.black54),
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(false),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8.0),
                      ),
                      side: BorderSide(
                        color: _isEditMode ? editModeColor : primaryColor,
                      ),
                    ),
                    child: Text(
                      'CANCEL',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: _isEditMode ? editModeColor : primaryColor,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () => Navigator.of(context).pop(true),
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8.0),
                      ),
                      backgroundColor: _isEditMode
                          ? editModeColor
                          : primaryColor,
                    ),
                    child: Text(
                      _isEditMode ? 'UPDATE' : 'CONFIRM',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDeleteConfirmationDialog(String userName) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16.0)),
      elevation: 0,
      backgroundColor: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: Theme.of(context).cardColor,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.1),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.warning_amber_rounded, size: 48, color: errorColor),
            const SizedBox(height: 16),
            Text(
              'Delete Account',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: errorColor,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Are you sure you want to delete $userName\'s account?',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 14, color: Colors.black54),
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(false),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8.0),
                      ),
                      side: const BorderSide(color: Colors.grey),
                    ),
                    child: const Text(
                      'CANCEL',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: Colors.grey,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () => Navigator.of(context).pop(true),
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8.0),
                      ),
                      backgroundColor: errorColor,
                    ),
                    child: const Text(
                      'DELETE',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Refresh colors from ThemeService
    primaryColor = ThemeService.instance.primaryColor;
    secondaryColor = ThemeService.instance.secondaryColor;
    backgroundColor = ThemeService.instance.backgroundColor;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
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
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'AMC Management',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: Color(0xFF0F172A),
                letterSpacing: -0.4,
              ),
            ),
            Text(
              'Manage your AMC customer accounts',
              style: TextStyle(
                fontSize: 11,
                color: primaryColor,
                fontWeight: FontWeight.w600,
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
          children: [_buildCustomerForm(), _buildCustomerDirectory()],
        ),
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.05),
              blurRadius: 10,
              offset: const Offset(0, -3),
            ),
          ],
          border: const Border(
            top: BorderSide(color: Color(0xFFE2E8F0), width: 1),
          ),
        ),
        child: SafeArea(
          child: AnimatedBuilder(
            animation: _tabController,
            builder: (context, _) {
              final selectedIndex = _tabController.index;

              return SizedBox(
                height: 62,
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
                            const SizedBox(height: 3),
                            Text(
                              'Add Customer',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: selectedIndex == 0
                                    ? FontWeight.w800
                                    : FontWeight.w600,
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
                            const SizedBox(height: 3),
                            Text(
                              'Directory',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: selectedIndex == 1
                                    ? FontWeight.w800
                                    : FontWeight.w600,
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
    );
  }

  Widget _buildCustomerForm() {
    return SingleChildScrollView(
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
                    _isEditMode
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
                          _isEditMode ? 'Edit Customer' : 'Add New Customer',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            letterSpacing: -0.3,
                          ),
                        ),
                        Text(
                          _isEditMode
                              ? 'Update information for this account'
                              : 'Create a new AMC customer account',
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
                      label: 'Full Name',
                      icon: Icons.person_outline_rounded,
                      hint: 'Enter customer full name',
                      validator: (value) {
                        if (value == null || value.isEmpty)
                          return 'Please enter name';
                        if (value.length < 3) return 'Name too short';
                        return null;
                      },
                      enabled: !_isEditMode,
                    ),
                    const SizedBox(height: 20),
                    _buildEmailFieldRedesigned(),
                    const SizedBox(height: 20),
                    _buildPhoneNumberFieldRedesigned(),
                    const SizedBox(height: 20),
                    _buildFormField(
                      controller: _passwordController,
                      label: _isEditMode
                          ? 'New Password (Optional)'
                          : 'Password',
                      icon: Icons.lock_outline_rounded,
                      hint: _isEditMode
                          ? 'Leave blank to keep current password'
                          : 'Create a strong password',
                      isPasswordField: true,
                      validator: _validatePassword,
                    ),
                    const SizedBox(height: 20),
                    _buildFormField(
                      controller: _confirmPasswordController,
                      label: 'Confirm Password',
                      icon: Icons.shield_outlined,
                      hint: 'Re-enter your password',
                      isPasswordField: true,
                      validator: _validateConfirmPassword,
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
                    onPressed: _isLoading ? null : _submitForm,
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
                            _isEditMode ? 'Update Account' : 'Create Account',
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
                onPressed: _isEditMode ? _cancelEdit : _clearForm,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 12,
                  ),
                ),
                child: Text(
                  _isEditMode ? 'Cancel Edit' : 'Clear Form',
                  style: TextStyle(
                    color: _isEditMode ? errorColor : textLightColor,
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

  void _cancelEdit() {
    setState(() {
      _isEditMode = false;
      _editingDocId = null;
      _clearForm();
    });
  }

  Widget _buildFormField({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    required String hint,
    bool isPasswordField = false,
    String? Function(String?)? validator,
    bool enabled = true,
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
            color: enabled
                ? Colors.white
                : backgroundColor.withValues(alpha: 0.3),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.grey.shade200, width: 1.5),
          ),
          child: TextFormField(
            controller: controller,
            obscureText: isPasswordField && _obscurePassword,
            enabled: enabled,
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: TextStyle(
                color: textLightColor.withValues(alpha: 0.6),
                fontSize: 13,
              ),
              prefixIcon: Icon(icon, color: primaryColor, size: 20),
              suffixIcon: isPasswordField
                  ? IconButton(
                      icon: Icon(
                        _obscurePassword
                            ? Icons.visibility_off
                            : Icons.visibility,
                        color: textLightColor,
                        size: 20,
                      ),
                      onPressed: () {
                        setState(() {
                          _obscurePassword = !_obscurePassword;
                        });
                      },
                    )
                  : null,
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
            ),
            validator: validator,
          ),
        ),
      ],
    );
  }

  Widget _buildEmailFieldRedesigned() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Email Address',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: textColor,
          ),
        ),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            color: !_isEditMode
                ? Colors.white
                : backgroundColor.withValues(alpha: 0.3),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: _emailError != null ? errorColor : Colors.grey.shade200,
              width: 1.5,
            ),
          ),
          child: TextFormField(
            controller: _emailController,
            keyboardType: TextInputType.emailAddress,
            enabled: !_isEditMode,
            inputFormatters: [FilteringTextInputFormatter.deny(RegExp(r'\s'))],
            decoration: InputDecoration(
              hintText: 'customer@example.com',
              hintStyle: TextStyle(
                color: textLightColor.withValues(alpha: 0.6),
                fontSize: 13,
              ),
              prefixIcon: Icon(
                Icons.email_outlined,
                color: primaryColor,
                size: 20,
              ),
              suffixIcon: _isCheckingEmail
                  ? Padding(
                      padding: const EdgeInsets.all(12),
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: primaryColor,
                        ),
                      ),
                    )
                  : _emailError != null
                  ? Icon(Icons.error_outline, color: errorColor, size: 20)
                  : null,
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
            ),
            onChanged: (value) {
              if (value.isNotEmpty && !_isEditMode) {
                _validateEmailUnique(value);
              }
            },
            validator: _validateEmail,
          ),
        ),
        if (_emailError != null)
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 12),
            child: Row(
              children: [
                Icon(Icons.info_outline, color: errorColor, size: 12),
                const SizedBox(width: 4),
                Text(
                  _emailError!,
                  style: TextStyle(fontSize: 11, color: errorColor),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildPhoneNumberFieldRedesigned() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Phone Number',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: textColor,
          ),
        ),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            color: !_isEditMode
                ? Colors.white
                : backgroundColor.withValues(alpha: 0.3),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: _phoneError != null ? errorColor : Colors.grey.shade200,
              width: 1.5,
            ),
          ),
          child: TextFormField(
            controller: _phoneController,
            keyboardType: TextInputType.phone,
            enabled: !_isEditMode,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(10),
            ],
            decoration: InputDecoration(
              hintText: 'Enter 10-digit mobile number',
              hintStyle: TextStyle(
                color: textLightColor.withValues(alpha: 0.6),
                fontSize: 13,
              ),
              prefixIcon: Icon(
                Icons.phone_android_rounded,
                color: primaryColor,
                size: 20,
              ),
              suffixIcon: _isCheckingPhone
                  ? Padding(
                      padding: const EdgeInsets.all(12),
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: primaryColor,
                        ),
                      ),
                    )
                  : _phoneError != null
                  ? Icon(Icons.error_outline, color: errorColor, size: 20)
                  : null,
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
              counterText: '',
            ),
            maxLength: 10,
            onChanged: (value) {
              if (value.length == 10 && !_isEditMode) {
                _validatePhoneNumberUnique(value);
              }
            },
            validator: _validatePhoneNumberBasic,
          ),
        ),
        if (_phoneError != null)
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 12),
            child: Row(
              children: [
                Icon(Icons.info_outline, color: errorColor, size: 12),
                const SizedBox(width: 4),
                Text(
                  _phoneError!,
                  style: TextStyle(fontSize: 11, color: errorColor),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildCustomerDirectory() {
    final totalCount = _filteredCustomers.length;
    final totalPages = totalCount == 0 ? 1 : (totalCount / _pageSize).ceil();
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

    final List<Map<String, dynamic>> pagedCustomers = _filteredCustomers.isEmpty
        ? []
        : _filteredCustomers.sublist(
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
              onChanged: _filterCustomers,
              style: const TextStyle(fontSize: 14, color: Color(0xFF0F172A)),
              decoration: InputDecoration(
                hintText: 'Search by name, email or AMC ID...',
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
          child: _filteredCustomers.isEmpty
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
                          size: 48,
                          color: textLightColor.withValues(alpha: 0.5),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'No customers found',
                        style: TextStyle(
                          fontSize: 18,
                          color: textLightColor,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Try adjusting your search',
                        style: TextStyle(
                          fontSize: 14,
                          color: textLightColor.withValues(alpha: 0.7),
                        ),
                      ),
                    ],
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
                  itemCount: pagedCustomers.length,
                  itemBuilder: (context, index) {
                    final customer = pagedCustomers[index];
                    final String name = customer['name'] ?? 'No Name';
                    final String id = customer['Id'] ?? 'No ID';
                    final String email = customer['email'] ?? 'No Email';
                    final String phone = customer['Phone Number'] ?? 'No Phone';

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
                            blurRadius: 10,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      child: Material(
                        color: Colors.transparent,
                        borderRadius: BorderRadius.circular(20),
                        child: InkWell(
                          onTap: () =>
                              _loadAccountForEdit(customer, customer['id']),
                          borderRadius: BorderRadius.circular(20),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Row(
                              children: [
                                Container(
                                  width: 46,
                                  height: 46,
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      colors: [
                                        primaryColor,
                                        primaryColor.withValues(alpha: 0.75),
                                      ],
                                      begin: Alignment.topLeft,
                                      end: Alignment.bottomRight,
                                    ),
                                    shape: BoxShape.circle,
                                    boxShadow: [
                                      BoxShadow(
                                        color: primaryColor.withValues(
                                          alpha: 0.2,
                                        ),
                                        blurRadius: 8,
                                        offset: const Offset(0, 2),
                                      ),
                                    ],
                                  ),
                                  child: Center(
                                    child: Text(
                                      name.isNotEmpty
                                          ? name[0].toUpperCase()
                                          : '?',
                                      style: const TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.w800,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        name,
                                        style: const TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w800,
                                          color: Color(0xFF0F172A),
                                          letterSpacing: -0.3,
                                        ),
                                      ),
                                      const SizedBox(height: 5),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 4,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 7,
                                              vertical: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              color: primaryColor.withValues(
                                                alpha: 0.1,
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                            ),
                                            child: Text(
                                              id,
                                              style: TextStyle(
                                                fontSize: 10,
                                                fontWeight: FontWeight.w700,
                                                color: primaryColor,
                                              ),
                                            ),
                                          ),
                                          Builder(
                                            builder: (_) {
                                              final isActive =
                                                  AuthStateService
                                                      .isAccountActiveFromData(
                                                        customer,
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
                                      const SizedBox(height: 4),
                                      Row(
                                        children: [
                                          const Icon(
                                            Icons.email_outlined,
                                            size: 13,
                                            color: Color(0xFF64748B),
                                          ),
                                          const SizedBox(width: 5),
                                          Expanded(
                                            child: Text(
                                              email,
                                              style: const TextStyle(
                                                fontSize: 12,
                                                color: Color(0xFF64748B),
                                                fontWeight: FontWeight.w500,
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 2),
                                      Row(
                                        children: [
                                          const Icon(
                                            Icons.phone_android_rounded,
                                            size: 13,
                                            color: Color(0xFF64748B),
                                          ),
                                          const SizedBox(width: 5),
                                          Text(
                                            phone,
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
                                          const Icon(
                                            Icons.lock_outline_rounded,
                                            size: 13,
                                            color: Color(0xFF64748B),
                                          ),
                                          const SizedBox(width: 5),
                                          Expanded(
                                            child: Text(
                                              (customer['password']
                                                          ?.toString()
                                                          .isNotEmpty ??
                                                      false)
                                                  ? ((_directoryPasswordVisible[customer['id']] ??
                                                            false)
                                                        ? customer['password']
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
                                                _directoryPasswordVisible[customer['id']] =
                                                    !(_directoryPasswordVisible[customer['id']] ??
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
                                                (_directoryPasswordVisible[customer['id']] ??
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
                                const SizedBox(width: 6),
                                Row(
                                  children: [
                                    Container(
                                      width: 36,
                                      height: 36,
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFFEF3C7),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: IconButton(
                                        padding: EdgeInsets.zero,
                                        icon: const Icon(
                                          Icons.edit_rounded,
                                          color: Color(0xFFD97706),
                                          size: 18,
                                        ),
                                        onPressed: () => _loadAccountForEdit(
                                          customer,
                                          customer['id'],
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Builder(
                                      builder: (_) {
                                        final isActive =
                                            AuthStateService
                                                .isAccountActiveFromData(
                                                  customer,
                                                );
                                        return Container(
                                          width: 36,
                                          height: 36,
                                          decoration: BoxDecoration(
                                            color: isActive
                                                ? const Color(0xFFFEE2E2)
                                                : const Color(0xFFDCFCE7),
                                            borderRadius: BorderRadius.circular(
                                              10,
                                            ),
                                          ),
                                          child: IconButton(
                                            padding: EdgeInsets.zero,
                                            tooltip: isActive
                                                ? 'Deactivate Account'
                                                : 'Activate Account',
                                            icon: Icon(
                                              LucideIcons.power,
                                              color: isActive
                                                  ? const Color(0xFFDC2626)
                                                  : const Color(0xFF16A34A),
                                              size: 18,
                                            ),
                                            onPressed: () =>
                                                _toggleAccountStatus(
                                                  customer['id'],
                                                  name,
                                                  email,
                                                  isActive,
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

        // ── Fixed bottom pagination footer ──────
        if (_filteredCustomers.isNotEmpty)
          SafeArea(
            top: false,
            child: CompactPaginationBar(
              currentPage: _currentPage,
              totalPages: totalPages,
              startIndex: startIndex,
              endIndex: endIndex,
              totalCount: totalCount,
              itemLabel: 'customers',
              primaryColor: primaryColor,
              onPageChanged: (p) => setState(() => _currentPage = p),
            ),
          ),
      ],
    );
  }
}
