import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' as latlong;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:http/http.dart' as http;
import 'package:subscription_rooks_app/services/theme_service.dart';
import 'package:subscription_rooks_app/services/firestore_service.dart';
import 'package:subscription_rooks_app/services/attendance_service.dart';
import 'package:subscription_rooks_app/services/location_service.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:subscription_rooks_app/frontend/screens/engineer_dashboard_page.dart';
import 'package:subscription_rooks_app/frontend/screens/assigned_tickets_screen.dart';

class EngineerLocationScreen extends StatefulWidget {
  final String engineerName;
  final String? initialBookingId;
  final String? initialCustomerName;
  final String? initialCustomerPhone;
  final String? initialCustomerAddress;
  final double? initialCustomerLat;
  final double? initialCustomerLng;
  final bool showBackButton;

  const EngineerLocationScreen({
    super.key,
    required this.engineerName,
    this.initialBookingId,
    this.initialCustomerName,
    this.initialCustomerPhone,
    this.initialCustomerAddress,
    this.initialCustomerLat,
    this.initialCustomerLng,
    this.showBackButton = false,
  });

  @override
  State<EngineerLocationScreen> createState() => _EngineerLocationScreenState();
}

class _EngineerLocationScreenState extends State<EngineerLocationScreen> {
  final MapController _mapController = MapController();
  StreamSubscription<QuerySnapshot>? _locationSubscription;
  StreamSubscription<Position>? _navPositionSubscription;

  latlong.LatLng? _currentLocation;
  latlong.LatLng? _navDestination;
  List<latlong.LatLng> _routePoints = [];
  double? _routeDistanceMeters;
  double? _routeDurationSeconds;
  String? _navigatingBookingId;
  String? _navCustomerName;
  String? _navCustomerAddress;
  String? _navLocationError;
  bool _isResolvingDestination = false;
  bool _isFetchingRoute = false;
  DateTime? _lastRouteFetchAt;
  latlong.LatLng? _lastRouteFetchOrigin;

  bool _isOnline = false;
  bool _autoFollow = true;
  bool _isTogglingStatus = false;
  bool _geoLocationFeatureEnabled = true;

  @override
  void initState() {
    super.initState();
    _checkSubscriptionFeature();
    _listenToLocation();
    if (widget.initialBookingId != null &&
        widget.initialBookingId!.trim().isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _initCustomerTracking();
      });
    }
  }

  Future<void> _checkSubscriptionFeature() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final tenantId = prefs.getString('tenantId') ??
          (ThemeService.instance.databaseName.isNotEmpty
              ? ThemeService.instance.databaseName
              : null);
      if (tenantId != null) {
        final data = await FirestoreService.instance
            .getTenantSubscriptionData(tenantId: tenantId);
        if (data != null && mounted) {
          final enabled = data['geoLocation'] as bool? ?? true;
          if (!enabled) {
            setState(() {
              _geoLocationFeatureEnabled = false;
            });
            _locationSubscription?.cancel();
            _navPositionSubscription?.cancel();
          }
        }
      }
    } catch (e) {
      debugPrint('Error checking geoLocation feature: $e');
    }
  }

  void _listenToLocation() {
    final tenantId = ThemeService.instance.databaseName;

    _locationSubscription = FirestoreService.instance
        .collection('EngineerLogin', tenantId: tenantId)
        .where('Username', isEqualTo: widget.engineerName)
        .limit(1)
        .snapshots()
        .listen((snapshot) {
          if (snapshot.docs.isEmpty) return;

          final data = snapshot.docs.first.data();

          if (mounted) {
            setState(() {
              _isOnline = data['isOnline'] ?? false;

              if (!_isOnline) {
                _currentLocation = null;
                _autoFollow = false;
                return;
              }

              if (data['latitude'] != null && data['longitude'] != null) {
                final lat = (data['latitude'] as num).toDouble();
                final lng = (data['longitude'] as num).toDouble();
                final newPos = latlong.LatLng(lat, lng);

                // Only move if significantly changed or first time
                if (_currentLocation == null || _currentLocation != newPos) {
                  _currentLocation = newPos;

                  if (_autoFollow) {
                    _mapController.move(newPos, _mapController.camera.zoom);
                  }
                }
              }
            });
          }
        });
  }

  void _centerOnMe() {
    if (_isOnline && _currentLocation != null) {
      _mapController.move(_currentLocation!, 17.0);
      setState(() => _autoFollow = true);
    }
  }

  @override
  void dispose() {
    _locationSubscription?.cancel();
    _navPositionSubscription?.cancel();
    _mapController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_geoLocationFeatureEnabled) {
      return Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: true,
          title: const Text('Live Map'),
          centerTitle: true,
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24.0),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: Colors.amber.shade50,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.location_off_rounded,
                    size: 48,
                    color: Colors.amber.shade700,
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Live Map Disabled',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF1E293B),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Live Map functionality is not enabled in your organization\'s active subscription plan.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    color: Colors.grey.shade600,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: ProfessionalTheme.primary(context),
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: ProfessionalTheme.background(context),
        body: Stack(
          children: [
            Positioned.fill(child: _buildMap()),
            Positioned(
              top: 8,
              left: 12,
              right: 12,
              child: SafeArea(
                bottom: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildTopOverlay(),
                    if (_navigatingBookingId != null ||
                        _isResolvingDestination ||
                        _navLocationError != null) ...[
                      const SizedBox(height: 10),
                      _buildNavigationInfoOverlay(),
                    ],
                  ],
                ),
              ),
            ),
            _buildFloatingControls(),
          ],
        ),
      ),
    );
  }

  Widget _buildMap() {
    final center =
        _currentLocation ??
        const latlong.LatLng(12.9716, 77.5946); // Fallback to Bangalore if null

    return FlutterMap(
      mapController: _mapController,
      options: MapOptions(
        initialCenter: center,
        initialZoom: 17.0,
        onPositionChanged: (pos, hasGesture) {
          if (hasGesture && _autoFollow) {
            setState(() => _autoFollow = false);
          }
        },
      ),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'com.rooks.charity_app',
        ),
        if (_routePoints.isNotEmpty)
          PolylineLayer(
            polylines: [
              Polyline(
                points: _routePoints,
                strokeWidth: 5,
                color: ProfessionalTheme.primary(
                  context,
                ).withValues(alpha: 0.7),
              ),
            ],
          ),
        if (_navDestination != null)
          MarkerLayer(
            markers: [
              Marker(
                point: _navDestination!,
                width: 120,
                height: 120,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.red.shade50,
                        borderRadius: BorderRadius.circular(12),
                        boxShadow: ProfessionalTheme.elevatedShadow,
                        border: Border.all(color: Colors.red.shade100),
                      ),
                      child: Text(
                        (_navCustomerName != null &&
                                _navCustomerName!.isNotEmpty)
                            ? _navCustomerName!
                            : 'Customer',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: Colors.red.shade900,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Icon(Icons.location_pin, color: Colors.red, size: 40),
                  ],
                ),
              ),
            ],
          ),
        if ((_isOnline || _navigatingBookingId != null) &&
            _currentLocation != null)
          MarkerLayer(
            markers: [
              Marker(
                point: _currentLocation!,
                width: 120,
                height: 120,
                child: _buildAnimatedMarker(),
              ),
            ],
          ),
      ],
    );
  }

  Widget _buildAnimatedMarker() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: ProfessionalTheme.surface(context),
            borderRadius: BorderRadius.circular(20),
            boxShadow: ProfessionalTheme.elevatedShadow,
            border: Border.all(
              color: ProfessionalTheme.primary(context).withValues(alpha: 0.2),
            ),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 108),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  _isOnline ? Icons.circle : Icons.circle_outlined,
                  size: 10,
                  color: _isOnline ? ProfessionalTheme.success : Colors.grey,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    widget.engineerName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: ProfessionalTheme.primary(context),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 4),
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: ProfessionalTheme.primary(context).withValues(alpha: 0.15),
            shape: BoxShape.circle,
          ),
          child: Center(
            child: Container(
              width: 16,
              height: 16,
              decoration: BoxDecoration(
                color: ProfessionalTheme.primary(context),
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
                boxShadow: [
                  BoxShadow(
                    color: ProfessionalTheme.primary(
                      context,
                    ).withValues(alpha: 0.5),
                    blurRadius: 8,
                    spreadRadius: 2,
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTopOverlay() {
    final primary = Theme.of(context).primaryColor;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.showBackButton) ...[
                InkWell(
                  onTap: () => Navigator.pop(context),
                  borderRadius: BorderRadius.circular(20),
                  child: Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF1F5F9),
                      shape: BoxShape.circle,
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: const Icon(
                      Icons.arrow_back_rounded,
                      size: 16,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              // Status Indicator Pill
              Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: _isOnline
                  ? const Color(0xFFECFDF5)
                  : const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: _isOnline
                    ? const Color(0xFFA7F3D0)
                    : const Color(0xFFCBD5E1),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: _isOnline
                        ? const Color(0xFF10B981)
                        : const Color(0xFF64748B),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  _isOnline ? 'Online' : 'Offline',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: _isOnline
                        ? const Color(0xFF047857)
                        : const Color(0xFF64748B),
                  ),
                ),
              ],
            ),
          ),
            ],
          ),

          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Refresh Button
              Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: _isOnline ? _refreshLocation : null,
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: primary.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.refresh_rounded, size: 16, color: primary),
                        const SizedBox(width: 4),
                        Text(
                          'Refresh',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),

              // Check In / Out Button
              ElevatedButton.icon(
                onPressed: _isTogglingStatus ? null : _toggleOnlineStatus,
                icon: Icon(
                  _isOnline ? Icons.logout_rounded : Icons.login_rounded,
                  size: 15,
                ),
                label: Text(
                  _isOnline ? 'Check Out' : 'Check In',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _isOnline
                      ? const Color(0xFFE11D48)
                      : primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  elevation: 0,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<DocumentReference<Map<String, dynamic>>?> _getEngineerDocRef() async {
    final tenantId = ThemeService.instance.databaseName;
    final tenantCollection = FirestoreService.instance.collection(
      'EngineerLogin',
      tenantId: tenantId,
    );

    final query = await tenantCollection
        .where('Username', isEqualTo: widget.engineerName)
        .limit(1)
        .get();

    if (query.docs.isEmpty) return null;
    return tenantCollection.doc(query.docs.first.id);
  }

  Future<void> _updateBackendOnlineStatus(bool isOnline) async {
    final docRef = await _getEngineerDocRef();
    if (docRef == null) {
      throw Exception('Engineer record not found');
    }

    await docRef.update({
      'isOnline': isOnline,
      'isCheckedIn': isOnline,
      'lastStatusUpdate': FieldValue.serverTimestamp(),
    });
  }

  Future<void> _toggleOnlineStatus() async {
    setState(() => _isTogglingStatus = true);
    final nextIsOnline = !_isOnline;

    try {
      if (nextIsOnline) {
        await AttendanceService.instance.checkIn(widget.engineerName);
      } else {
        await LocationService.instance.stopTracking(widget.engineerName);
      }

      await _updateBackendOnlineStatus(nextIsOnline);

      if (!mounted) return;
      setState(() {
        _isOnline = nextIsOnline;
        if (!nextIsOnline) {
          _currentLocation = null;
          _autoFollow = false;
        } else {
          _autoFollow = true;
        }
      });

      if (nextIsOnline) {
        await _refreshLocation();
        _showSnackBar('Checked in successfully', ProfessionalTheme.success);
      } else {
        _showSnackBar('Checked out successfully', ProfessionalTheme.error);
      }
    } catch (e) {
      if (mounted) {
        _showSnackBar('Status update failed: $e', ProfessionalTheme.error);
      }
    } finally {
      if (mounted) setState(() => _isTogglingStatus = false);
    }
  }

  // Refresh location and update Firestore fields
  Future<void> _refreshLocation() async {
    try {
      Position position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
      );
      final tenantId = ThemeService.instance.databaseName;
      final tenantCollection = FirestoreService.instance.collection(
        'EngineerLogin',
        tenantId: tenantId,
      );
      final query = await tenantCollection
          .where('Username', isEqualTo: widget.engineerName)
          .limit(1)
          .get();
      if (query.docs.isEmpty) {
        _showSnackBar('Engineer record not found', ProfessionalTheme.error);
        return;
      }
      final docId = query.docs.first.id;
      final now = FieldValue.serverTimestamp();
      // Use the same tenant-namespaced collection for the update (matches query path)
      await tenantCollection.doc(docId).update({
        'latitude': position.latitude,
        'longitude': position.longitude,
        'lastUpdatedTime': now,
        'lastStatusUpdate': now,
        'isLocationEnabled': true,
        'isOnline': _isOnline,
      });
      _showSnackBar('Location refreshed', ProfessionalTheme.success);
    } catch (e) {
      _showSnackBar('Refresh failed: $e', ProfessionalTheme.error);
    }
  }



  // Helper method to display snackbars
  void _showSnackBar(String message, Color backgroundColor) {
    final snackBar = SnackBar(
      content: Text(message),
      backgroundColor: backgroundColor,
      behavior: SnackBarBehavior.floating,
    );
    ScaffoldMessenger.of(context).showSnackBar(snackBar);
  }

  Widget _buildFloatingControls() {
    final primary = Theme.of(context).primaryColor;
    return Positioned(
      bottom: 16,
      right: 16,
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            // Recenter / My Location FAB
            FloatingActionButton.small(
              heroTag: 'recenter_location',
              onPressed: _centerOnMe,
              backgroundColor: Colors.white,
              foregroundColor: primary,
              elevation: 4,
              child: const Icon(Icons.my_location_rounded, size: 20),
            ),
            const SizedBox(height: 12),

            // Assigned Tickets FAB
            FloatingActionButton.extended(
              heroTag: 'assigned_tickets',
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => AssignedTicketsScreen(
                      engineerName: widget.engineerName,
                    ),
                  ),
                );
              },
              backgroundColor: primary,
              foregroundColor: Colors.white,
              elevation: 6,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              icon: const Icon(Icons.assignment_rounded, size: 18),
              label: const Text(
                'Assigned Tickets',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNavigationInfoOverlay() {
    if (_navigatingBookingId == null &&
        !_isResolvingDestination &&
        _navLocationError == null) {
      return const SizedBox.shrink();
    }

    final String? distanceText;
    if (_routeDistanceMeters == null) {
      distanceText = null;
    } else if (_routeDistanceMeters! < 1000) {
      distanceText = '${_routeDistanceMeters!.round()} m away';
    } else {
      distanceText =
          '${(_routeDistanceMeters! / 1000.0).toStringAsFixed(2)} km away';
    }
    final durationMin = _routeDurationSeconds == null
        ? null
        : (_routeDurationSeconds! / 60.0);

    final titleParts = [
      ?_navigatingBookingId,
      if (_navCustomerName != null && _navCustomerName!.isNotEmpty)
        _navCustomerName!,
    ];

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: ProfessionalTheme.surface(context),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: ProfessionalTheme.borderLight(context)),
        boxShadow: ProfessionalTheme.elevatedShadow,
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: _navLocationError != null
                  ? const Color(0xFFFEF2F2)
                  : ProfessionalTheme.primaryExtraLight(context),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(
              _navLocationError != null
                  ? Icons.location_off_rounded
                  : Icons.navigation_rounded,
              color: _navLocationError != null
                  ? ProfessionalTheme.error
                  : ProfessionalTheme.primary(context),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  titleParts.isNotEmpty
                      ? titleParts.join(' · ')
                      : 'Customer Tracking',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w900,
                    color: ProfessionalTheme.textPrimary(context),
                  ),
                ),
                if (_navCustomerAddress != null &&
                    _navCustomerAddress!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    _navCustomerAddress!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: ProfessionalTheme.textSecondary(context),
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
                const SizedBox(height: 4),
                Text(
                  _navLocationError ??
                      (_isResolvingDestination
                          ? 'Locating customer address…'
                          : [
                              ?distanceText,
                              if (durationMin != null)
                                '${durationMin.round()} min ETA',
                              if (_isFetchingRoute) 'Updating route…',
                              if (distanceText == null && !_isFetchingRoute)
                                'Fetching GPS location…',
                            ].join(' • ')),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: _navLocationError != null
                        ? ProfessionalTheme.error
                        : ProfessionalTheme.primary(context),
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: _stopNavigation,
            style: TextButton.styleFrom(
              foregroundColor: ProfessionalTheme.error,
              textStyle: const TextStyle(fontWeight: FontWeight.w900),
            ),
            child: const Text('Stop'),
          ),
        ],
      ),
    );
  }

  Future<void> _initCustomerTracking() async {
    final bookingId = widget.initialBookingId?.trim() ?? '';
    if (bookingId.isEmpty) return;

    setState(() {
      _navigatingBookingId = bookingId;
      _navCustomerName = widget.initialCustomerName?.trim();
      _navCustomerAddress = widget.initialCustomerAddress?.trim();
      _navLocationError = null;
      _isResolvingDestination = true;
      _routePoints = [];
      _routeDistanceMeters = null;
      _routeDurationSeconds = null;
    });

    latlong.LatLng? destination;
    if (widget.initialCustomerLat != null && widget.initialCustomerLng != null) {
      destination = latlong.LatLng(
        widget.initialCustomerLat!,
        widget.initialCustomerLng!,
      );
    } else if (_navCustomerAddress != null &&
        _navCustomerAddress!.isNotEmpty &&
        _navCustomerAddress!.toLowerCase() != 'address not available') {
      destination = await _geocodeAddress(_navCustomerAddress!);
    }

    if (!mounted) return;
    setState(() => _isResolvingDestination = false);

    if (destination == null) {
      setState(() {
        _navLocationError =
            'Customer coordinates unavailable for this address.';
      });
      _showSnackBar(
        'Unable to locate customer address on map.',
        ProfessionalTheme.warning,
      );
      return;
    }

    await _startNavigation(
      bookingId: bookingId,
      destination: destination,
      requireOnline: false,
    );
  }

  Future<latlong.LatLng?> _geocodeAddress(String address) async {
    try {
      final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
        'format': 'json',
        'limit': '1',
        'q': address,
      });
      final res = await http
          .get(uri, headers: {'User-Agent': 'ServNexApp/1.0'})
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return null;
      final list = jsonDecode(res.body) as List<dynamic>;
      if (list.isEmpty) return null;
      final first = list.first as Map<String, dynamic>;
      final lat = double.tryParse(first['lat']?.toString() ?? '');
      final lon = double.tryParse(first['lon']?.toString() ?? '');
      if (lat == null || lon == null) return null;
      return latlong.LatLng(lat, lon);
    } catch (_) {
      return null;
    }
  }

  Future<void> _startNavigation({
    required String bookingId,
    required latlong.LatLng destination,
    bool requireOnline = true,
  }) async {
    if (requireOnline && !_isOnline) {
      _showSnackBar('Go online to start navigation', ProfessionalTheme.warning);
      return;
    }

    final hasPermission = await _ensureLocationPermission();
    if (!hasPermission) {
      if (mounted) {
        setState(() {
          _navLocationError = 'Location permission or GPS is disabled.';
        });
      }
      _showSnackBar(
        'Location permission required for tracking',
        ProfessionalTheme.error,
      );
      return;
    }

    setState(() {
      _navigatingBookingId = bookingId;
      _navDestination = destination;
      _navLocationError = null;
      _routePoints = [];
      _routeDistanceMeters = null;
      _routeDurationSeconds = null;
      _autoFollow = true;
    });

    await _navPositionSubscription?.cancel();
    _navPositionSubscription =
        Geolocator.getPositionStream(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.bestForNavigation,
            distanceFilter: 8,
          ),
        ).listen(
          (pos) async {
            final origin = latlong.LatLng(pos.latitude, pos.longitude);
            if (!mounted) return;

            final directMeters = const latlong.Distance().as(
              latlong.LengthUnit.Meter,
              origin,
              destination,
            );

            setState(() {
              _currentLocation = origin;
              _routeDistanceMeters ??= directMeters;
              if (_routePoints.length <= 2) {
                _routePoints = [origin, destination];
                _routeDistanceMeters = directMeters;
              }
            });

            if (_autoFollow) {
              _mapController.move(origin, _mapController.camera.zoom);
            }

            await _maybeRefreshRoute(origin: origin, destination: destination);
          },
          onError: (e) {
            if (mounted) {
              setState(() {
                _navLocationError = 'Unable to read live GPS location.';
              });
            }
          },
        );

    // immediate position & route fetch
    try {
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.bestForNavigation,
        ),
      );
      final origin = latlong.LatLng(pos.latitude, pos.longitude);
      if (!mounted) return;
      final directMeters = const latlong.Distance().as(
        latlong.LengthUnit.Meter,
        origin,
        destination,
      );
      setState(() {
        _currentLocation = origin;
        _routeDistanceMeters = directMeters;
        _routePoints = [origin, destination];
      });
      _mapController.fitCamera(
        CameraFit.bounds(
          bounds: LatLngBounds.fromPoints([origin, destination]),
          padding: const EdgeInsets.fromLTRB(48, 170, 48, 96),
        ),
      );
      await _refreshRoute(origin: origin, destination: destination);
    } catch (_) {
      if (!mounted) return;
      _mapController.move(destination, 15.5);
      setState(() {
        _navLocationError = 'Waiting for GPS signal; showing customer pin.';
      });
    }
  }

  void _stopNavigation() {
    _navPositionSubscription?.cancel();
    _navPositionSubscription = null;
    if (!mounted) return;
    setState(() {
      _navigatingBookingId = null;
      _navCustomerName = null;
      _navCustomerAddress = null;
      _navLocationError = null;
      _isResolvingDestination = false;
      _navDestination = null;
      _routePoints = [];
      _routeDistanceMeters = null;
      _routeDurationSeconds = null;
      _isFetchingRoute = false;
      _lastRouteFetchAt = null;
      _lastRouteFetchOrigin = null;
    });
  }

  Future<void> _maybeRefreshRoute({
    required latlong.LatLng origin,
    required latlong.LatLng destination,
  }) async {
    final now = DateTime.now();
    final lastAt = _lastRouteFetchAt;
    final lastOrigin = _lastRouteFetchOrigin;

    final shouldTimeRefresh =
        lastAt == null || now.difference(lastAt).inSeconds >= 12;

    final movedEnough = lastOrigin == null
        ? true
        : const latlong.Distance().as(
                latlong.LengthUnit.Meter,
                lastOrigin,
                origin,
              ) >=
              25;

    if (shouldTimeRefresh && movedEnough) {
      await _refreshRoute(origin: origin, destination: destination);
    }
  }

  Future<void> _refreshRoute({
    required latlong.LatLng origin,
    required latlong.LatLng destination,
  }) async {
    if (_isFetchingRoute) return;
    setState(() => _isFetchingRoute = true);

    try {
      final route = await _fetchOsrmRoute(
        origin: origin,
        destination: destination,
      );
      if (!mounted) return;
      setState(() {
        _routePoints = route.points;
        _routeDistanceMeters = route.distanceMeters;
        _routeDurationSeconds = route.durationSeconds;
        _lastRouteFetchAt = DateTime.now();
        _lastRouteFetchOrigin = origin;
      });
    } catch (e) {
      if (mounted) {
        _showSnackBar('Route fetch failed: $e', ProfessionalTheme.error);
      }
    } finally {
      if (mounted) setState(() => _isFetchingRoute = false);
    }
  }

  Future<bool> _ensureLocationPermission() async {
    final enabled = await Geolocator.isLocationServiceEnabled();
    if (!enabled) return false;

    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
    }
    if (perm == LocationPermission.deniedForever) return false;
    return perm == LocationPermission.always ||
        perm == LocationPermission.whileInUse;
  }

  Future<_RouteResult> _fetchOsrmRoute({
    required latlong.LatLng origin,
    required latlong.LatLng destination,
  }) async {
    final url =
        'https://router.project-osrm.org/route/v1/driving/'
        '${origin.longitude},${origin.latitude};'
        '${destination.longitude},${destination.latitude}'
        '?overview=full&geometries=geojson&steps=false';

    final res = await http.get(Uri.parse(url));
    if (res.statusCode != 200) {
      throw Exception('OSRM ${res.statusCode}');
    }

    final json = jsonDecode(res.body) as Map<String, dynamic>;
    final routes = (json['routes'] as List?) ?? [];
    if (routes.isEmpty) {
      throw Exception('No route found');
    }

    final first = routes.first as Map<String, dynamic>;
    final distance = (first['distance'] as num?)?.toDouble() ?? 0;
    final duration = (first['duration'] as num?)?.toDouble() ?? 0;
    final geometry = first['geometry'] as Map<String, dynamic>;
    final coords = (geometry['coordinates'] as List).cast<List>();

    final points = coords
        .map(
          (c) => latlong.LatLng(
            (c[1] as num).toDouble(),
            (c[0] as num).toDouble(),
          ),
        )
        .toList();

    return _RouteResult(
      points: points,
      distanceMeters: distance,
      durationSeconds: duration,
    );
  }
}

class _RouteResult {
  final List<latlong.LatLng> points;
  final double distanceMeters;
  final double durationSeconds;

  const _RouteResult({
    required this.points,
    required this.distanceMeters,
    required this.durationSeconds,
  });
}
