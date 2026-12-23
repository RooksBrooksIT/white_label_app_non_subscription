import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:subscription_rooks_app/firebase_options.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:subscription_rooks_app/frontend/screens/amc_main_page.dart';
import 'package:subscription_rooks_app/frontend/screens/engineer_dashboard_page.dart';
import 'package:subscription_rooks_app/services/firestore_service.dart';
import 'package:subscription_rooks_app/services/theme_service.dart';
import 'package:subscription_rooks_app/services/subscription_expiry_service.dart';
import 'package:subscription_rooks_app/frontend/screens/admin_notifications_page.dart';
import 'package:subscription_rooks_app/frontend/screens/admin_tickets_overview.dart';
import 'package:subscription_rooks_app/frontend/screens/customer_notifications_page.dart';
import 'package:subscription_rooks_app/frontend/screens/engineer_notifications_page.dart';
import 'package:subscription_rooks_app/frontend/screens/engineer_reminder_detail_screen.dart';
import 'package:subscription_rooks_app/frontend/screens/customer_feedback_screen.dart';
import 'package:subscription_rooks_app/frontend/screens/reminders/reminder_dashboard_screen.dart';
import 'package:subscription_rooks_app/frontend/screens/reminders/reminder_detail_screen.dart';
import 'package:subscription_rooks_app/subscription/plan_expired_screen.dart';
import 'package:subscription_rooks_app/utils/logger_util.dart';
import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform;
import 'package:shared_preferences/shared_preferences.dart';

// Top-level background message handler
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    // Ensure Firebase is initialized for background work
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
    }
    LoggerUtil.i("Handling a background message: ${message.messageId}");

    // If the message has a notification payload, Android system handles it automatically
    // using the FCM notification payload and default notification channel.
    // We only show a local notification if it's a data-only message (message.notification == null).
    if (message.notification == null && message.data.isNotEmpty) {
      final localNotifications = FlutterLocalNotificationsPlugin();
      const androidInit = AndroidInitializationSettings('ic_stat_notification');
      const iosInit = DarwinInitializationSettings();
      await localNotifications.initialize(
        settings: const InitializationSettings(
          android: androidInit,
          iOS: iosInit,
        ),
      );

      final title =
          message.data['title'] ??
          message.data['notificationTitle'] ??
          'New Update';
      final body =
          message.data['body'] ??
          message.data['notificationBody'] ??
          'You have a new message';
      final appName = message.data['appName'] ?? 'ServNex';

      final bigTextStyle = BigTextStyleInformation(
        body,
        htmlFormatBigText: true,
        contentTitle: title,
        htmlFormatContentTitle: true,
        summaryText: appName,
        htmlFormatSummaryText: true,
      );

      final androidDetails = AndroidNotificationDetails(
        'servnex_channel',
        'ServNex Alerts',
        channelDescription:
            'Notifications for new tickets, assignments, urgent status updates, and OTPs.',
        importance: Importance.max,
        priority: Priority.high,
        icon: 'ic_stat_notification',
        largeIcon: const DrawableResourceAndroidBitmap('@mipmap/ic_launcher'),
        styleInformation: bigTextStyle,
        showWhen: true,
        when: DateTime.now().millisecondsSinceEpoch,
      );
      final platformDetails = NotificationDetails(
        android: androidDetails,
        iOS: const DarwinNotificationDetails(),
      );

      final notifKey = NotificationService.buildNotificationDedupKey(
        message.data,
        fallbackId: message.messageId,
      );
      await localNotifications.show(
        id: NotificationService.resolveStableNotificationId(
          notifKey.isNotEmpty ? notifKey : null,
        ),
        title: title,
        body: body,
        notificationDetails: platformDetails,
        payload: jsonEncode(message.data),
      );
      LoggerUtil.i(
        "Background data-only notification displayed for message: ${message.messageId}",
      );
    } else {
      LoggerUtil.i(
        "Background notification payload handled natively by Android OS: ${message.notification?.title}",
      );
    }
  } catch (e) {
    LoggerUtil.e("Error in firebaseMessagingBackgroundHandler: $e");
  }
}

/// Extracts a ticket/booking ID from a push or in-app notification payload.
String extractNotificationTicketId(Map<String, dynamic> data) {
  final candidates = [
    data['bookingId'],
    data['ticketId'],
    data['ticketNumber'],
    data['ticket_id'],
    data['ticketNo'],
  ];
  for (final raw in candidates) {
    final s = (raw ?? '').toString().trim();
    if (s.isNotEmpty &&
        s.toLowerCase() != 'null' &&
        s.toLowerCase() != 'n/a') {
      return s;
    }
  }
  return '';
}

/// Resolves the intended recipient role (`'admin'`, `'engineer'`, or `'customer'`)
/// from a notification payload without misrouting helper assignments.
String resolveNotificationAudienceRole(Map<String, dynamic> data) {
  final audience = (data['audience'] ?? '').toString().toLowerCase().trim();
  if (audience == 'engineer' || audience == 'helper') return 'engineer';
  if (audience == 'customer') return 'customer';
  if (audience == 'admin') return 'admin';

  final role = (data['role'] ?? '').toString().toLowerCase().trim();
  if (role == 'engineer' || role == 'helper') return 'engineer';
  if (role == 'customer') return 'customer';
  if (role == 'admin') return 'admin';

  final type = (data['type'] ?? data['notificationType'] ?? '')
      .toString()
      .toLowerCase()
      .trim();
  if (type == 'new_assignment' ||
      type == 'visit_scheduled' ||
      type == 'visit_rescheduled' ||
      type == 'helper_assigned' ||
      type == 'ticket_reassigned' ||
      type == 'engineer_notifications') {
    return 'engineer';
  }
  if (type == 'ticket_completed_feedback' || type == 'customer_notifications') {
    return 'customer';
  }
  if ((data['engineerName'] ?? '').toString().trim().isNotEmpty &&
      (data['customerId'] ?? '').toString().trim().isEmpty) {
    return 'engineer';
  }
  return 'admin';
}

/// Returns true if the notification relates to a ticket lifecycle event.
bool isTicketNotificationEvent(String? rawType, String ticketId) {
  if (ticketId.trim().isNotEmpty) return true;
  final type = (rawType ?? '').toLowerCase().trim();
  const ticketEventTypes = <String>{
    'new_ticket',
    'new_assignment',
    'ticket_assigned',
    'engineer_assigned',
    'ticket_update',
    'ticket_updated',
    'ticket_reassigned',
    'status_update',
    'engineer_status_update',
    'ticket_acknowledged',
    'visit_scheduled',
    'visit_rescheduled',
    'helper_assigned',
    'order_delivered',
    'ticket_canceled',
    'ticket_cancelled',
    'ticket_completed',
    'ticket_completed_feedback',
  };
  return ticketEventTypes.contains(type);
}

class NotificationService {
  // Android Notification Channels
  static const String channelServnex = 'servnex_channel';
  static const String channelHighImportance = 'servnex_channel';
  static const String channelLegacyHighImportance = 'high_importance_channel';
  static const String channelGeneral = 'general_notifications_channel';
  static const String channelSubscription = 'subscription_channel';

  static final NotificationService _instance = NotificationService._internal();
  static NotificationService get instance => _instance;

  final FirebaseMessaging _fcm = FirebaseMessaging.instance;
  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();

  String? _pendingNotificationPayload;
  bool _isNavigationReady = false;
  String? _lastHandledTapKey;
  int _lastHandledTapAtMs = 0;
  bool _isInitialized = false;
  Future<void>? _initializingFuture;
  String? _currentRegisteredRole;
  String? _currentRegisteredUserId;
  String? _currentRegisteredToken;
  String? _currentRegisteredTenant;
  StreamSubscription<RemoteMessage>? _onMessageSubscription;
  StreamSubscription<RemoteMessage>? _onMessageOpenedAppSubscription;
  StreamSubscription<String>? _tokenRefreshSubscription;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>?
  _customerNotificationsSubscription;
  final Set<String> _locallyHandledNotificationIds = {};
  final Map<String, int> _recentNotificationTimestamps = {};
  final Map<String, int> _recentDialogTimestamps = {};

  bool get hasRegisteredToken =>
      _currentRegisteredToken != null && _currentRegisteredToken!.isNotEmpty;

  /// Builds a deterministic deduplication key shared across FCM and Firestore
  /// listeners for the same notification event, scoped by tenantId when present
  /// so identical ticket/reminder IDs across organizations never suppress each other.
  static String buildNotificationDedupKey(
    Map<String, dynamic> data, {
    String? fallbackId,
  }) {
    final tenantPrefix = (data['tenantId'] ?? '').toString().trim();
    String scope(String raw) =>
        tenantPrefix.isNotEmpty ? '$tenantPrefix:$raw' : raw;

    final eventId = (data['eventId'] ?? '').toString().trim();
    if (eventId.isNotEmpty) return scope(eventId);

    final bookingId =
        (data['bookingId'] ?? data['ticketId'] ?? '').toString().trim();
    final type =
        (data['type'] ?? data['notificationType'] ?? '').toString().trim();
    if (type.toLowerCase() == 'new_ticket' && bookingId.isNotEmpty) {
      return scope('new_ticket_${bookingId.toLowerCase()}');
    }

    final remId = (data['reminderId'] ?? '').toString().trim();
    final schedId = (data['scheduleId'] ?? '').toString().trim();
    if (remId.isNotEmpty && schedId.isNotEmpty) {
      return scope('rem_${remId}_$schedId');
    }

    final notifId = (data['notificationId'] ?? '').toString().trim();
    if (notifId.isNotEmpty) return scope(notifId);

    final fb = (fallbackId ?? '').trim();
    if (fb.isNotEmpty) return scope(fb);

    final status = (data['status'] ?? '').toString().trim();
    final combined = '${bookingId}_${type}_$status';
    return combined == '__' ? '' : scope(combined);
  }

  /// Computes a deterministic 31-bit Android notification ID from an event key
  /// so matching alerts replace rather than stack duplicates.
  static int resolveStableNotificationId(String? key) {
    if (key == null || key.isEmpty) {
      return DateTime.now().millisecondsSinceEpoch.remainder(100000);
    }
    var hash = 0x811c9dc5;
    for (final unit in key.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0x7fffffff;
    }
    return hash == 0 ? 1 : hash;
  }

  bool _isDuplicateNotification(String? key) {
    if (key == null || key.isEmpty) return false;
    final now = DateTime.now().millisecondsSinceEpoch;
    // Retain recent keys for 5 minutes to suppress FCM/Firestore races and retries
    _recentNotificationTimestamps.removeWhere((_, time) => now - time > 300000);
    if (_recentNotificationTimestamps.containsKey(key)) {
      return true;
    }
    _recentNotificationTimestamps[key] = now;
    return false;
  }

  /// Tracks recent in-app alerts so Firestore and FCM listeners do not pop duplicates.
  bool checkAndMarkRecentEvent(String? key) => _isDuplicateNotification(key);

  /// Tracks foreground in-app dialog alerts separately from OS tray notifications
  /// so tray delivery deduplication does not suppress the in-app popup once.
  bool checkAndMarkRecentDialogEvent(String? key) {
    if (key == null || key.isEmpty) return false;
    final now = DateTime.now().millisecondsSinceEpoch;
    _recentDialogTimestamps.removeWhere((_, time) => now - time > 300000);
    if (_recentDialogTimestamps.containsKey(key)) {
      return true;
    }
    _recentDialogTimestamps[key] = now;
    return false;
  }

  bool get hasPendingNotification => _pendingNotificationPayload != null;

  NotificationService._internal();

  static const String _kLastConsumedLaunchNotifKey =
      'last_consumed_launch_notif_key';

  /// Clears any queued pending notification payload (e.g. on logout or unauthenticated launch).
  void clearPendingNotification({bool resetNavigationReady = false}) {
    _pendingNotificationPayload = null;
    if (resetNavigationReady) {
      _isNavigationReady = false;
    }
  }

  /// Marks navigation as ready without consuming any pending deep-link payload.
  void markNavigationReady() {
    _isNavigationReady = true;
  }

  /// Marks navigation as ready after SplashScreen completes routing and consumes
  /// any queued cold-start notification payload.
  void markNavigationReadyAndConsumePending() {
    _isNavigationReady = true;
    consumePendingNotification();
  }

  /// Consumes and deep-links any pending notification once session & tenant are ready
  Future<void> consumePendingNotification() async {
    _isNavigationReady = true;
    if (_pendingNotificationPayload == null) return;

    final payload = _pendingNotificationPayload!;

    try {
      final prefs = await SharedPreferences.getInstance();
      final isExplicitlyLoggedIn = prefs.getBool('is_logged_in') ?? false;
      final isAdminLoggedIn = prefs.getBool('admin_is_logged_in') ?? false;
      final engName = prefs.getString('engineer_name') ?? '';
      final custEmail = prefs.getString('customer_email') ?? '';
      final hasSession =
          isExplicitlyLoggedIn ||
          isAdminLoggedIn ||
          engName.isNotEmpty ||
          custEmail.isNotEmpty;
      if (!hasSession) {
        LoggerUtil.i(
          'Deferring pending notification deep link until user logs in',
        );
        return;
      }

      _pendingNotificationPayload = null;
      final activeRole =
          (prefs.getString('user_role') ??
                  (isAdminLoggedIn
                      ? 'admin'
                      : (engName.isNotEmpty
                            ? 'engineer'
                            : (custEmail.isNotEmpty ? 'customer' : ''))))
              .toLowerCase();
      final normalizedActiveRole =
          activeRole == 'owner' ? 'admin' : activeRole;
      final parsed = _parsePayload(payload);
      final targetRole = resolveNotificationAudienceRole(parsed).toLowerCase();
      if (targetRole.isNotEmpty &&
          normalizedActiveRole.isNotEmpty &&
          targetRole != normalizedActiveRole) {
        LoggerUtil.i(
          'Skipping pending notification deep link: role mismatch ($targetRole != $normalizedActiveRole)',
        );
        return;
      }
    } catch (_) {
      _pendingNotificationPayload = null;
    }

    LoggerUtil.i("Consuming pending notification deep link: $payload");
    await _handleNotificationResponse(payload);
  }

  Future<void> initialize() async {
    if (_isInitialized) {
      return;
    }
    if (_initializingFuture != null) {
      return _initializingFuture;
    }
    _initializingFuture = _initializeInternal();
    try {
      await _initializingFuture;
    } finally {
      _initializingFuture = null;
    }
  }

  Future<void> _initializeInternal() async {
    LoggerUtil.i(
      "Initializing NotificationService with white-label UI enhancements...",
    );

    // Skip FCM and local notifications on web - they're not supported
    if (kIsWeb) {
      LoggerUtil.i(
        "Running on web, skipping FCM and local notifications initialization",
      );
      _isInitialized = true;
      return;
    }

    // 1. Request permissions
    NotificationSettings settings = await _fcm.requestPermission(
      alert: true,
      announcement: false,
      badge: true,
      carPlay: false,
      criticalAlert: false,
      provisional: false,
      sound: true,
    );

    LoggerUtil.i('User granted permission: ${settings.authorizationStatus}');

    // Request Android 13+ notification permissions
    final AndroidFlutterLocalNotificationsPlugin? androidImplementation =
        _localNotifications
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >();
    if (androidImplementation != null) {
      await androidImplementation.requestNotificationsPermission();
    }

    // 2. Setup Notification Channels for Android
    final List<AndroidNotificationChannel> channels = [
      const AndroidNotificationChannel(
        channelServnex,
        'ServNex Alerts',
        description:
            'Notifications for new tickets, assignments, urgent status updates, and OTPs.',
        importance: Importance.max,
        playSound: true,
        enableVibration: true,
      ),
      const AndroidNotificationChannel(
        channelLegacyHighImportance,
        'Urgent & Ticket Alerts',
        description:
            'Notifications for new tickets, urgent status updates, and OTPs.',
        importance: Importance.max,
        playSound: true,
        enableVibration: true,
      ),
      const AndroidNotificationChannel(
        channelGeneral,
        'General Notifications',
        description: 'General updates, announcements, and activity alerts.',
        importance: Importance.high,
        playSound: true,
        enableVibration: true,
      ),
      const AndroidNotificationChannel(
        channelSubscription,
        'Subscription & Billing',
        description:
            'Reminders for subscription renewals, payment confirmations, and invoices.',
        importance: Importance.defaultImportance,
        playSound: true,
      ),
    ];

    if (androidImplementation != null) {
      for (final ch in channels) {
        await androidImplementation.createNotificationChannel(ch);
      }
    }

    // 3. Initialize Local Notifications with compliant status bar icon
    const AndroidInitializationSettings androidInitSettings =
        AndroidInitializationSettings('ic_stat_notification');
    const DarwinInitializationSettings iosInitSettings =
        DarwinInitializationSettings(
          requestSoundPermission: true,
          requestBadgePermission: true,
          requestAlertPermission: true,
        );

    final InitializationSettings initSettings = const InitializationSettings(
      android: androidInitSettings,
      iOS: iosInitSettings,
    );

    try {
      await _localNotifications.initialize(
        settings: initSettings,
        onDidReceiveNotificationResponse: (details) {
          _handleNotificationResponse(details.payload);
        },
      );
      LoggerUtil.i("Local Notifications initialized successfully.");
    } catch (e) {
      LoggerUtil.e("Error initializing local notifications: $e");
    }

    // 4. Set up iOS Foreground Presentation Options
    await _fcm.setForegroundNotificationPresentationOptions(
      alert: true,
      badge: true,
      sound: true,
    );

    // 5. Set up Foreground handling (Styled local push in notification tray)
    await _onMessageSubscription?.cancel();
    _onMessageSubscription = FirebaseMessaging.onMessage.listen((
      RemoteMessage message,
    ) {
      LoggerUtil.i(
        "Foreground message received: ${message.notification?.title ?? message.data['title']}",
      );
      _showLocalNotification(message);
    });

    // 6. Handle app opened from notification (Background state)
    await _onMessageOpenedAppSubscription?.cancel();
    _onMessageOpenedAppSubscription =
        FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
          LoggerUtil.i(
            "App opened from notification (background): ${message.notification?.title}",
          );
          _handleNotificationResponse(_encodeRemoteMessageData(message));
        });

    // 7. Capture terminated-state notification launches (FCM or Local Notification)
    // and queue until SplashScreen finishes session & tenant initialization.
    // Deduplicate against the last consumed launch notification so restarting the app
    // from Recents or after closing never reopens an old Ticket Details screen.
    try {
      final prefs = await SharedPreferences.getInstance();
      final lastConsumedKey =
          prefs.getString(_kLastConsumedLaunchNotifKey) ?? '';

      final RemoteMessage? initialMessage = await _fcm
          .getInitialMessage()
          .timeout(const Duration(seconds: 2), onTimeout: () => null);
      if (initialMessage != null) {
        final encoded = _encodeRemoteMessageData(initialMessage);
        final launchKey =
            (initialMessage.messageId ??
                    initialMessage.data['eventId'] ??
                    initialMessage.data['notificationId'] ??
                    '${initialMessage.sentTime?.millisecondsSinceEpoch ?? ''}_$encoded')
                .toString();
        if (launchKey.isNotEmpty && launchKey != lastConsumedKey) {
          LoggerUtil.i(
            "App opened from FCM notification (terminated): ${initialMessage.notification?.title}",
          );
          await prefs.setString(_kLastConsumedLaunchNotifKey, launchKey);
          _pendingNotificationPayload = encoded;
        }
      } else {
        final launchDetails = await _localNotifications
            .getNotificationAppLaunchDetails()
            .timeout(const Duration(seconds: 2), onTimeout: () => null);
        if ((launchDetails?.didNotificationLaunchApp ?? false) &&
            launchDetails?.notificationResponse?.payload != null) {
          final rawPayload = launchDetails!.notificationResponse!.payload!;
          final parsed = _parsePayload(rawPayload);
          final launchKey =
              (parsed['eventId'] ??
                      parsed['notificationId'] ??
                      parsed['docId'] ??
                      rawPayload)
                  .toString();
          if (launchKey.isNotEmpty && launchKey != lastConsumedKey) {
            LoggerUtil.i(
              "App opened from local notification (terminated)",
            );
            await prefs.setString(_kLastConsumedLaunchNotifKey, launchKey);
            _pendingNotificationPayload = rawPayload;
          }
        }
      }
    } catch (e) {
      LoggerUtil.w("Error checking terminated-state notification launch: $e");
    }

    // 8. Get initial token
    try {
      String? token = await _fcm.getToken();
      LoggerUtil.d("FCM Token on init: $token");
    } catch (e) {
      LoggerUtil.w("FCM token unavailable (will retry): $e");
    }
    _isInitialized = true;
  }

  String _encodeRemoteMessageData(RemoteMessage message) {
    final Map<String, dynamic> data = Map<String, dynamic>.from(message.data);
    if (message.notification != null) {
      data['title'] ??= message.notification!.title;
      data['body'] ??= message.notification!.body;
    }
    return jsonEncode(data);
  }

  Map<String, dynamic> _parsePayload(String? rawPayload) {
    if (rawPayload == null || rawPayload.trim().isEmpty) return {};
    try {
      if (rawPayload.startsWith('{') && rawPayload.endsWith('}')) {
        return jsonDecode(rawPayload) as Map<String, dynamic>;
      }
    } catch (_) {}

    // Fallback: parse toString() format if not valid JSON
    final Map<String, dynamic> map = {};
    final cleaned = rawPayload.replaceAll('{', '').replaceAll('}', '');
    for (var pair in cleaned.split(',')) {
      final parts = pair.split(':');
      if (parts.length >= 2) {
        map[parts[0].trim()] = parts.sublist(1).join(':').trim();
      }
    }
    return map;
  }

  Future<void> _handleNotificationResponse(String? payload) async {
    LoggerUtil.i("Notification response handled: $payload");
    if (payload == null) return;

    try {
      final data = _parsePayload(payload);
      final navState =
          SubscriptionExpiryService.instance.navigatorKey.currentState;
      if (!_isNavigationReady || navState == null) {
        LoggerUtil.w(
          "Navigator or session not ready for notification deep linking - queuing payload",
        );
        _pendingNotificationPayload = payload;
        return;
      }

      // Ensure user has an active session before navigating to protected screens
      final prefs = await SharedPreferences.getInstance();
      final isExplicitlyLoggedIn = prefs.getBool('is_logged_in') ?? false;
      final isAdminLoggedIn = prefs.getBool('admin_is_logged_in') ?? false;
      final engName = prefs.getString('engineer_name') ?? '';
      final custEmail = prefs.getString('customer_email') ?? '';
      final hasSession =
          isExplicitlyLoggedIn ||
          isAdminLoggedIn ||
          engName.isNotEmpty ||
          custEmail.isNotEmpty;
      if (!hasSession) {
        LoggerUtil.i(
          'No active session on notification tap - queuing payload until login',
        );
        _pendingNotificationPayload = payload;
        return;
      }

      final activeRoleRaw =
          (prefs.getString('user_role') ??
                  (isAdminLoggedIn
                      ? 'admin'
                      : (engName.isNotEmpty
                            ? 'engineer'
                            : (custEmail.isNotEmpty ? 'customer' : ''))))
              .toLowerCase();
      final activeRole = activeRoleRaw == 'owner' ? 'admin' : activeRoleRaw;

      // Deduplicate rapid double-fires for the same notification tap
      final tapKey = buildNotificationDedupKey(data, fallbackId: payload);
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      if (tapKey.isNotEmpty &&
          _lastHandledTapKey == tapKey &&
          nowMs - _lastHandledTapAtMs < 2000) {
        LoggerUtil.d('Skipping duplicate notification tap: $tapKey');
        return;
      }
      _lastHandledTapKey = tapKey;
      _lastHandledTapAtMs = nowMs;

      final bookingId = extractNotificationTicketId(data);
      final type = (data['type'] ?? data['notificationType'])?.toString();
      final targetRole = resolveNotificationAudienceRole(data).toLowerCase();
      if (targetRole.isNotEmpty &&
          activeRole.isNotEmpty &&
          targetRole != activeRole) {
        LoggerUtil.i(
          'Skipping notification tap: role mismatch ($targetRole != $activeRole)',
        );
        return;
      }
      final role = activeRole.isNotEmpty ? activeRole : targetRole;

      if (bookingId.isNotEmpty) {
        if (role == 'customer') {
          if (type == 'ticket_completed_feedback') {
            navState.push(
              MaterialPageRoute(
                builder: (_) => CustomerFeedbackScreen(
                  ticketId: bookingId,
                  customerId: (data['customerId'] ?? data['id'] ?? '')
                      .toString(),
                  customerName: data['customerName']?.toString() ?? '',
                  deviceBrand: data['deviceBrand']?.toString(),
                  deviceType: data['deviceType']?.toString(),
                  engineerName: data['engineerName']?.toString(),
                ),
              ),
            );
            return;
          }
          navState.push(
            MaterialPageRoute(
              builder: (_) => AMCTrackMyService(
                customerName: data['customerName']?.toString() ?? '',
                customerId: (data['customerId'] ?? data['id'] ?? '').toString(),
                initialBookingId: bookingId,
              ),
            ),
          );
          return;
        } else if (role == 'engineer') {
          _navigateToEngineerTicket(navState, data, bookingId);
          return;
        } else {
          navState.push(
            MaterialPageRoute(
              builder: (_) => AdminPage_CusDetails(
                statusFilter: "",
                initialTicketId: bookingId,
              ),
            ),
          );
          return;
        }
      }

      if (type == 'customer_notifications' ||
          data['audience'] == 'customer' ||
          role == 'customer') {
        navState.push(
          MaterialPageRoute(
            builder: (_) => CustomerNotificationsPage(
              customerId: (data['customerId'] ?? data['id'] ?? '').toString(),
              customerName: data['customerName']?.toString() ?? '',
            ),
          ),
        );
        return;
      }

      if (type == 'engineer_notifications' ||
          data['audience'] == 'engineer' ||
          role == 'engineer' ||
          data['screen'] == 'engineer_reminder_detail') {
        final remId = (data['reminderId'] ?? '').toString().trim();
        final isReminderPayload =
            type == 'product_renewal_reminder' ||
            data['screen'] == 'engineer_reminder_detail' ||
            remId.isNotEmpty;
        final user = FirebaseAuth.instance.currentUser;
        final resolvedEngName =
            (data['engineerName'] ??
                    data['assignedStaffName'] ??
                    user?.displayName ??
                    '')
                .toString()
                .trim();
        final resolvedEngId =
            (data['engineerId'] ??
                    data['assignedStaffId'] ??
                    data['userId'] ??
                    user?.uid ??
                    '')
                .toString()
                .trim();
        final tenantId = (data['tenantId'] ?? ThemeService.instance.databaseName)
            .toString()
            .trim();
        final notifId = (data['notificationId'] ??
                data['docId'] ??
                data['eventId'] ??
                '')
            .toString()
            .trim();
        if (notifId.isNotEmpty && tenantId.isNotEmpty) {
          FirestoreService.instance
              .collection('notifications', tenantId: tenantId)
              .doc(notifId)
              .update({'seen': true, 'processed': true})
              .catchError((_) {});
        }

        if (isReminderPayload) {
          navState.push(
            MaterialPageRoute(
              builder: (_) => EngineerReminderDetailScreen(
                reminderId: remId,
                engineerName: resolvedEngName,
                engineerId: resolvedEngId.isNotEmpty ? resolvedEngId : null,
                tenantId: tenantId.isNotEmpty ? tenantId : null,
                fallbackTitle: data['title']?.toString(),
                fallbackBody: data['body']?.toString(),
                fallbackCustomerName: data['customerName']?.toString(),
                fallbackDueDate: data['dueDate']?.toString(),
              ),
            ),
          );
          return;
        }

        navState.push(
          MaterialPageRoute(
            builder: (_) => EngineerNotificationsPage(
              engineerName:
                  resolvedEngName.isNotEmpty ? resolvedEngName : 'Engineer',
              engineerId: resolvedEngId.isNotEmpty ? resolvedEngId : user?.uid,
              userEmail: user?.email ?? '',
            ),
          ),
        );
        return;
      }

      if (type == 'subscription_expiry' || type == 'plan_expired') {
        navState.push(
          MaterialPageRoute(builder: (_) => PlanExpiredScreen(role: role)),
        );
        return;
      }

      if (type == 'product_renewal_reminder' ||
          data['screen'] == 'reminder_detail' ||
          (data['reminderId'] != null &&
              data['reminderId'].toString().isNotEmpty)) {
        final remId = data['reminderId']?.toString() ?? '';
        navState.push(
          MaterialPageRoute(
            builder: (_) => remId.isNotEmpty
                ? ReminderDetailScreen(reminderId: remId)
                : const ReminderDashboardScreen(),
          ),
        );
        return;
      }

      if (isTicketNotificationEvent(type, '') && role == 'admin') {
        navState.push(
          MaterialPageRoute(
            builder: (_) => const AdminPage_CusDetails(statusFilter: ""),
          ),
        );
        return;
      }

      if (type == 'notification' || data['audience'] == 'admin') {
        navState.push(
          MaterialPageRoute(builder: (_) => const AdminNotificationsPage()),
        );
        return;
      }
    } catch (e) {
      LoggerUtil.e("Error navigating from notification response: $e");
    }
  }

  /// Resolves a ticket snapshot across Admin_ticket_entry, Raised_tickets, and Admin_details
  /// by document ID first, then falling back to a bookingId/ticketId field query.
  Future<DocumentSnapshot?> fetchTicketSnapshotById(
    String bookingId, {
    String? tenantId,
  }) async {
    final cleanId = bookingId.trim();
    if (cleanId.isEmpty) return null;

    for (final colName in const [
      'Admin_ticket_entry',
      'Raised_tickets',
      'Admin_details',
    ]) {
      try {
        final col = FirestoreService.instance.collection(
          colName,
          tenantId: tenantId,
        );
        final docSnap = await col.doc(cleanId).get();
        if (docSnap.exists && docSnap.data() != null) {
          return docSnap;
        }
        final querySnap = await col
            .where('bookingId', isEqualTo: cleanId)
            .limit(1)
            .get();
        if (querySnap.docs.isNotEmpty) {
          return querySnap.docs.first;
        }
      } catch (e) {
        LoggerUtil.w("Ticket lookup failed in $colName for #$cleanId: $e");
      }
    }
    return null;
  }

  Future<void> _navigateToEngineerTicket(
    NavigatorState navState,
    Map<String, dynamic> data,
    String bookingId,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final user = FirebaseAuth.instance.currentUser;
      final savedName = (prefs.getString('engineerName') ?? '').trim();
      final payloadName = (data['engineerName'] ?? '').toString().trim();
      final engName = savedName.isNotEmpty
          ? savedName
          : (payloadName.isNotEmpty
              ? payloadName
              : (user?.displayName ?? 'Engineer'));
      final engId = (prefs.getString('engineerUserId') ?? user?.uid ?? '')
          .trim();
      final engEmail =
          (prefs.getString('engineerEmail') ?? user?.email ?? '').trim();
      final effectiveTenant = (data['tenantId']?.toString().trim().isNotEmpty ??
              false)
          ? data['tenantId'].toString().trim()
          : (ThemeService.instance.databaseName.isNotEmpty
              ? ThemeService.instance.databaseName
              : (prefs.getString('tenantId') ?? ''));

      final notifId = (data['notificationId'] ??
              data['docId'] ??
              data['eventId'] ??
              '')
          .toString()
          .trim();
      if (notifId.isNotEmpty && effectiveTenant.isNotEmpty) {
        FirestoreService.instance
            .collection('notifications', tenantId: effectiveTenant)
            .doc(notifId)
            .update({'seen': true, 'processed': true})
            .catchError((_) {});
      }

      final ticketDoc = await fetchTicketSnapshotById(
        bookingId,
        tenantId: effectiveTenant.isNotEmpty ? effectiveTenant : null,
      );

      if (!navState.mounted) return;

      if (ticketDoc != null && ticketDoc.data() != null) {
        final booking = AdminDetails.fromFirestore(ticketDoc);
        navState.push(
          MaterialPageRoute(
            builder: (_) => TicketDetailScreen(
              booking: booking,
              userName: engName,
              userId: engId,
            ),
          ),
        );
        return;
      }

      final ctx = navState.context;
      if (ctx.mounted) {
        ScaffoldMessenger.of(ctx).showSnackBar(
          SnackBar(
            content: Text(
              'Ticket #$bookingId details are no longer available.',
            ),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      navState.push(
        MaterialPageRoute(
          builder: (_) => EngineerNotificationsPage(
            engineerName: engName,
            engineerId: engId,
            userEmail: engEmail,
          ),
        ),
      );
    } catch (e) {
      LoggerUtil.e("Error opening engineer ticket from notification: $e");
    }
  }

  /// General purpose notification method with dynamic white-label branding
  Future<void> showNotification({
    required String title,
    required String body,
    Map<String, String>? data,
    String? channelId,
  }) async {
    // Safety check: filter out test notifications
    final type = data?['type']?.toString().toLowerCase();
    final lowerTitle = title.toLowerCase();
    if (type == 'test' || lowerTitle.contains('test notification')) {
      return;
    }

    final dedupKey = buildNotificationDedupKey(
      data ?? const <String, dynamic>{},
      fallbackId: data?['docId'] ?? data?['id'],
    );
    if (dedupKey.isNotEmpty && _isDuplicateNotification(dedupKey)) {
      LoggerUtil.d("Skipping duplicate local notification: $dedupKey");
      return;
    }

    final theme = ThemeService.instance;
    final primaryColor = theme.primaryColor;
    final appName = theme.appName.isNotEmpty ? theme.appName : 'ServNex';
    final targetChannel = channelId ?? _resolveChannelId(data?['type']);

    final bigTextStyle = BigTextStyleInformation(
      body,
      htmlFormatBigText: true,
      contentTitle: title,
      htmlFormatContentTitle: true,
      summaryText: appName,
      htmlFormatSummaryText: true,
    );

    final AndroidNotificationDetails
    androidDetails = AndroidNotificationDetails(
      targetChannel,
      _getChannelName(targetChannel),
      channelDescription: _getChannelDescription(targetChannel),
      importance: targetChannel == channelSubscription
          ? Importance.defaultImportance
          : Importance.max,
      priority: targetChannel == channelSubscription
          ? Priority.defaultPriority
          : Priority.high,
      icon: 'ic_stat_notification',
      largeIcon: const DrawableResourceAndroidBitmap('@mipmap/ic_launcher'),
      color: primaryColor,
      subText: appName,
      styleInformation: bigTextStyle,
      showWhen: true,
      when: DateTime.now().millisecondsSinceEpoch,
      groupKey:
          'com.servnex.${theme.databaseName.isNotEmpty ? theme.databaseName : "general"}.notifications',
      category: _resolveCategory(data?['type']),
    );

    final NotificationDetails platformDetails = NotificationDetails(
      android: androidDetails,
      iOS: const DarwinNotificationDetails(),
    );

    try {
      final payloadString = data != null ? jsonEncode(data) : null;
      await _localNotifications.show(
        id: resolveStableNotificationId(dedupKey.isNotEmpty ? dedupKey : null),
        title: title,
        body: body,
        notificationDetails: platformDetails,
        payload: payloadString,
      );
    } catch (e) {
      LoggerUtil.e('Error displaying local notification: $e');
    }
  }

  Future<void> _showLocalNotification(RemoteMessage message) async {
    final notifType =
        (message.data['type'] ?? message.data['notificationType'] ?? '')
            .toString()
            .trim()
            .toLowerCase();
    final rawTitle = (message.notification?.title ?? message.data['title'] ?? '').toString().toLowerCase();
    if (notifType == 'test' || rawTitle.contains('test notification')) {
      LoggerUtil.d("Skipping test notification");
      return;
    }
    final targetRole = resolveNotificationAudienceRole(message.data).toLowerCase();
    final activeRole = (_currentRegisteredRole ?? '').trim().toLowerCase();
    if (targetRole.isNotEmpty &&
        activeRole.isNotEmpty &&
        targetRole != activeRole) {
      LoggerUtil.d(
        "Skipping foreground push for targetRole=$targetRole on activeRole=$activeRole",
      );
      return;
    }
    if (notifType == 'new_ticket' &&
        activeRole.isNotEmpty &&
        activeRole != 'admin') {
      LoggerUtil.d(
        "Skipping admin-only new_ticket foreground push for role=$activeRole",
      );
      return;
    }

    // Strict tenant isolation: drop foreground FCM pushes belonging to another tenant.
    final msgTenant = (message.data['tenantId'] ?? '').toString().trim();
    final activeTenant = (_currentRegisteredTenant != null &&
            _currentRegisteredTenant!.isNotEmpty)
        ? _currentRegisteredTenant!.trim()
        : ThemeService.instance.databaseName.trim();
    if (msgTenant.isNotEmpty &&
        activeTenant.isNotEmpty &&
        msgTenant != activeTenant) {
      LoggerUtil.w(
        "Skipping cross-tenant foreground push: msgTenant=$msgTenant activeTenant=$activeTenant",
      );
      return;
    }

    final notifKey = buildNotificationDedupKey(
      message.data,
      fallbackId: message.messageId,
    );
    if (notifKey.isNotEmpty && _isDuplicateNotification(notifKey)) {
      LoggerUtil.d("Skipping duplicate foreground push: $notifKey");
      return;
    }

    final theme = ThemeService.instance;
    final primaryColor = theme.primaryColor;
    final appName = theme.appName.isNotEmpty ? theme.appName : 'ServNex';

    String title =
        message.notification?.title ?? message.data['title'] ?? 'Notification';
    String body = message.notification?.body ?? message.data['body'] ?? '';
    final type = message.data['type']?.toString();
    final targetChannel = _resolveChannelId(type);

    final bigTextStyle = BigTextStyleInformation(
      body,
      htmlFormatBigText: true,
      contentTitle: title,
      htmlFormatContentTitle: true,
      summaryText: appName,
      htmlFormatSummaryText: true,
    );

    final AndroidNotificationDetails
    androidDetails = AndroidNotificationDetails(
      targetChannel,
      _getChannelName(targetChannel),
      channelDescription: _getChannelDescription(targetChannel),
      importance: targetChannel == channelSubscription
          ? Importance.defaultImportance
          : Importance.max,
      priority: targetChannel == channelSubscription
          ? Priority.defaultPriority
          : Priority.high,
      icon: 'ic_stat_notification',
      largeIcon: const DrawableResourceAndroidBitmap('@mipmap/ic_launcher'),
      color: primaryColor,
      subText: appName,
      styleInformation: bigTextStyle,
      showWhen: true,
      when: DateTime.now().millisecondsSinceEpoch,
      groupKey:
          'com.servnex.${theme.databaseName.isNotEmpty ? theme.databaseName : "general"}.notifications',
      category: _resolveCategory(type),
    );

    final NotificationDetails platformDetails = NotificationDetails(
      android: androidDetails,
      iOS: const DarwinNotificationDetails(),
    );

    final payload = _encodeRemoteMessageData(message);
    await _localNotifications.show(
      id: resolveStableNotificationId(notifKey.isNotEmpty ? notifKey : null),
      title: title,
      body: body,
      notificationDetails: platformDetails,
      payload: payload,
    );
  }

  String _resolveChannelId(String? type) {
    if (type == 'subscription_expiry' ||
        type == 'plan_expired' ||
        type == 'invoice') {
      return channelSubscription;
    }
    if (type == 'new_ticket' ||
        type == 'new_assignment' ||
        type == 'ticket_assigned' ||
        type == 'engineer_assigned' ||
        type == 'ticket_updated' ||
        type == 'ticket_update' ||
        type == 'ticket_reassigned' ||
        type == 'visit_scheduled' ||
        type == 'visit_rescheduled' ||
        type == 'helper_assigned' ||
        type == 'ticket_cancelled' ||
        type == 'product_renewal_reminder' ||
        type == 'urgent' ||
        type == 'otp') {
      return channelHighImportance;
    }
    return channelGeneral;
  }

  String _getChannelName(String channelId) {
    switch (channelId) {
      case channelSubscription:
        return 'Subscription & Billing';
      case channelGeneral:
        return 'General Notifications';
      case channelHighImportance:
      default:
        return 'Urgent & Ticket Alerts';
    }
  }

  String _getChannelDescription(String channelId) {
    switch (channelId) {
      case channelSubscription:
        return 'Reminders for subscription renewals, payment confirmations, and invoices.';
      case channelGeneral:
        return 'General updates, announcements, and activity alerts.';
      case channelHighImportance:
      default:
        return 'Notifications for new tickets, urgent status updates, and OTPs.';
    }
  }

  AndroidNotificationCategory _resolveCategory(String? type) {
    if (type == 'subscription_expiry' ||
        type == 'plan_expired' ||
        type == 'product_renewal_reminder') {
      return AndroidNotificationCategory.reminder;
    }
    if (type == 'new_ticket' || type == 'new_assignment') {
      return AndroidNotificationCategory.event;
    }
    return AndroidNotificationCategory.message;
  }

  /// Sends a notification to Firestore to be picked up by the targeted audience
  static Future<void> sendNotificationToFirestore({
    required String audience,
    required String title,
    required String body,
    String? type,
    String? bookingId,
    String? customerId,
    String? customerName,
    String? engineerName,
    String? tenantId,
    String? notificationId,
    Map<String, dynamic>? additionalData,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final effectiveTenant = (tenantId != null && tenantId.isNotEmpty)
          ? tenantId
          : (ThemeService.instance.databaseName.isNotEmpty
              ? ThemeService.instance.databaseName
              : (prefs.getString('tenantId') ??
                  prefs.getString('databaseName') ??
                  prefs.getString('admin_org_collection') ??
                  ''));

      if (!_isValidTenant(effectiveTenant)) {
        LoggerUtil.w(
          "Skipping sendNotificationToFirestore: invalid or missing tenantId ('$effectiveTenant')",
        );
        return;
      }

      final Map<String, dynamic> notificationData = {
        'audience': audience.trim().toLowerCase(),
        'title': title,
        'body': body,
        'timestamp': FieldValue.serverTimestamp(),
        'createdAt': FieldValue.serverTimestamp(),
        'seen': false,
        'fcmProcessed': false,
        'type': type,
        'bookingId': bookingId,
        'ticketId': bookingId,
        'customerId': customerId,
        'id': customerId,
        'customerName': customerName,
        'engineerName': engineerName,
        'tenantId': effectiveTenant,
      };

      if (additionalData != null) {
        notificationData.addAll(additionalData);
      }

      if (type == 'new_ticket' &&
          bookingId != null &&
          bookingId.trim().isNotEmpty &&
          (notificationData['eventId']?.toString().trim().isEmpty ?? true)) {
        notificationData['eventId'] = 'new_ticket_${bookingId.trim()}';
      }

      final notifications = FirestoreService.instance.collection(
        'notifications',
        tenantId: effectiveTenant,
      );
      if (notificationId != null && notificationId.trim().isNotEmpty) {
        // Keep a retry from replacing the existing notification or resetting
        // its read state.
        final notificationRef = notifications.doc(notificationId.trim());
        await FirebaseFirestore.instance.runTransaction((transaction) async {
          final existing = await transaction.get(notificationRef);
          if (!existing.exists) {
            transaction.set(notificationRef, notificationData);
          }
        });
      } else {
        await notifications.add(notificationData);
      }
      LoggerUtil.i(
        "Notification sent to Firestore for audience: $audience in tenant: $effectiveTenant",
      );
    } catch (e) {
      LoggerUtil.e("Error sending notification to Firestore: $e");
    }
  }

  /// Marks all notifications as seen for an admin
  Future<void> markAllNotificationsAsRead(
    String tenantId, {
    String? appId,
  }) async {
    if (!_isValidTenant(tenantId)) return;
    try {
      final query = await FirestoreService.instance
          .collection('notifications', tenantId: tenantId, appId: appId)
          .where('seen', isEqualTo: false)
          .get();

      final batch = FirebaseFirestore.instance.batch();
      var hasUpdates = false;
      for (var doc in query.docs) {
        if (!_isAdminNotificationDoc(doc.data(), tenantId)) continue;
        batch.update(doc.reference, {'seen': true});
        hasUpdates = true;
      }
      if (hasUpdates) {
        await batch.commit();
      }
    } catch (e) {
      LoggerUtil.e("Error marking all notifications as read: $e");
    }
  }

  /// Marks a specific notification as seen
  Future<void> markNotificationAsRead(
    String tenantId,
    String notificationId, {
    String? appId,
  }) async {
    if (!_isValidTenant(tenantId)) return;
    try {
      await FirestoreService.instance
          .collection('notifications', tenantId: tenantId, appId: appId)
          .doc(notificationId)
          .update({'seen': true});
    } catch (e) {
      LoggerUtil.e("Error marking notification as read: $e");
    }
  }

  static bool _isValidTenant(String? tenantId) {
    final clean = (tenantId ?? '').trim();
    return clean.isNotEmpty && clean != 'global_user_directory';
  }

  static bool _matchesTenantData(
    Map<String, dynamic> data,
    String expectedTenantId,
  ) {
    final docTenant = (data['tenantId'] ?? '').toString().trim();
    return docTenant.isEmpty || docTenant == expectedTenantId.trim();
  }

  static DateTime? parseDateTime(dynamic raw) {
    if (raw == null) return null;
    if (raw is Timestamp) return raw.toDate();
    if (raw is DateTime) return raw;
    if (raw is int) {
      return raw > 1000000000000
          ? DateTime.fromMillisecondsSinceEpoch(raw)
          : DateTime.fromMillisecondsSinceEpoch(raw * 1000);
    }
    if (raw is String) return DateTime.tryParse(raw.trim());
    return null;
  }

  static Timestamp? _extractTimestamp(Map<String, dynamic> data) {
    final dt = parseDateTime(
      data['timestamp'] ??
          data['createdAt'] ??
          data['updatedAt'] ??
          data['fcmProcessedAt'],
    );
    return dt != null ? Timestamp.fromDate(dt) : null;
  }

  static bool _isAdminNotificationDoc(
    Map<String, dynamic> data,
    String tenantId,
  ) {
    if (!_matchesTenantData(data, tenantId)) return false;
    final type = (data['type'] ?? '').toString().trim().toLowerCase();
    final title = (data['title'] ?? '').toString().trim().toLowerCase();
    if (type == 'test' || title.contains('test notification')) return false;

    final audience = (data['audience'] ?? '').toString().trim().toLowerCase();
    if (audience == 'system_lock') return false;
    if (audience == 'admin' ||
        audience == 'owner' ||
        audience == 'all' ||
        audience == 'admin_only') {
      return true;
    }
    if (audience.isNotEmpty) return false;

    final role = (data['targetRole'] ?? data['role'] ?? '')
        .toString()
        .trim()
        .toLowerCase();
    return role.isEmpty || role == 'admin' || role == 'owner' || role == 'all';
  }

  /// Stream of admin notifications (both read and unread, newest first)
  Stream<List<Map<String, dynamic>>> getAdminNotificationsStream(
    String tenantId, {
    String? appId,
  }) {
    if (!_isValidTenant(tenantId)) return Stream.value(const []);
    return FirestoreService.instance
        .collection('notifications', tenantId: tenantId, appId: appId)
        .snapshots()
        .map((snapshot) {
          final docs = snapshot.docs
              .map((doc) {
                final data = doc.data();
                data['id'] = doc.id;
                return data;
              })
              // The Notifications page is the admin's history view. Keep older
              // records even when their audience/role fields use legacy values;
              // read state must not affect whether a record is retained here.
              .where((data) {
                if (!_matchesTenantData(data, tenantId)) return false;
                final type = (data['type'] ?? '').toString().trim().toLowerCase();
                final title = (data['title'] ?? '').toString().trim().toLowerCase();
                final audience =
                    (data['audience'] ?? '').toString().trim().toLowerCase();
                return type != 'test' &&
                    !title.contains('test notification') &&
                    audience != 'system_lock' &&
                    audience != 'customer';
              })
              .toList();

          // Sort in memory (newest first) supporting both timestamp and createdAt
          docs.sort((a, b) {
            final tsA = _extractTimestamp(a);
            final tsB = _extractTimestamp(b);
            if (tsA == null && tsB == null) return 0;
            if (tsA == null) return 1;
            if (tsB == null) return -1;
            return tsB.compareTo(tsA); // Descending
          });
          return docs;
        });
  }

  /// Stream of unread admin notifications count
  Stream<int> getUnreadAdminNotificationsCountStream(
    String tenantId, {
    String? appId,
  }) {
    if (!_isValidTenant(tenantId)) return Stream.value(0);
    return FirestoreService.instance
        .collection('notifications', tenantId: tenantId, appId: appId)
        .where('seen', isEqualTo: false)
        .snapshots()
        .map((snapshot) {
          return snapshot.docs
              .where((doc) => _isAdminNotificationDoc(doc.data(), tenantId))
              .length;
        });
  }

  /// Stream of unread new ticket notifications for admin indicators and banners
  Stream<List<Map<String, dynamic>>> getUnreadNewTicketsNotificationStream(
    String tenantId, {
    String? appId,
  }) {
    if (!_isValidTenant(tenantId)) return Stream.value(const []);
    return FirestoreService.instance
        .collection('notifications', tenantId: tenantId, appId: appId)
        .where('audience', isEqualTo: 'admin')
        .where('seen', isEqualTo: false)
        .snapshots()
        .map((snapshot) {
          final docs = snapshot.docs
              .map((doc) {
                final data = doc.data();
                data['id'] = doc.id;
                return data;
              })
              .where((data) =>
                  _matchesTenantData(data, tenantId) &&
                  data['type'] == 'new_ticket')
              .toList();

          docs.sort((a, b) {
            final tsA = a['timestamp'] as Timestamp?;
            final tsB = b['timestamp'] as Timestamp?;
            if (tsA == null && tsB == null) return 0;
            if (tsA == null) return 1;
            if (tsB == null) return -1;
            return tsB.compareTo(tsA);
          });
          return docs;
        });
  }

  /// Stream of customer notifications
  Stream<List<Map<String, dynamic>>> getCustomerNotificationsStream(
    String tenantId, {
    required String customerId,
    String? uid,
    String? appId,
  }) {
    if (!_isValidTenant(tenantId)) return Stream.value(const []);
    final cId = customerId.trim().toLowerCase();
    final uId = (uid ?? FirebaseAuth.instance.currentUser?.uid ?? '')
        .trim()
        .toLowerCase();

    return FirestoreService.instance
        .collection('notifications', tenantId: tenantId, appId: appId)
        .where('audience', isEqualTo: 'customer')
        .snapshots()
        .map((snapshot) {
          final docs = snapshot.docs
              .where((doc) {
                final d = doc.data();
                if (!_matchesTenantData(d, tenantId)) return false;
                final type = d['type']?.toString().toLowerCase();
                final title = d['title']?.toString().toLowerCase() ?? '';
                if (type == 'test' || title.contains('test notification')) {
                  return false;
                }
                final docCustId =
                    (d['customerId'] ?? d['userId'] ?? d['id'] ?? '')
                        .toString()
                        .trim()
                        .toLowerCase();
                // If doc doesn't specify customerId or matches either customerId or uid
                if (docCustId.isEmpty) return true;
                return (cId.isNotEmpty && docCustId == cId) ||
                    (uId.isNotEmpty && docCustId == uId);
              })
              .map((doc) {
                final data = doc.data();
                data['id'] = doc.id;
                return data;
              })
              .toList();

          docs.sort((a, b) {
            final tsA = a['timestamp'] as Timestamp?;
            final tsB = b['timestamp'] as Timestamp?;
            if (tsA == null && tsB == null) return 0;
            if (tsA == null) return 1;
            if (tsB == null) return -1;
            return tsB.compareTo(tsA); // Descending
          });
          return docs;
        });
  }

  /// Stream of unread customer notifications count
  Stream<int> getCustomerUnreadNotificationsCountStream(
    String tenantId, {
    required String customerId,
    String? uid,
    String? appId,
  }) {
    return getCustomerNotificationsStream(
      tenantId,
      customerId: customerId,
      uid: uid,
      appId: appId,
    ).map((docs) => docs.where((d) => d['seen'] != true).length);
  }

  /// Marks all notifications as seen for a customer
  Future<void> markAllCustomerNotificationsAsRead(
    String tenantId, {
    required String customerId,
    String? uid,
    String? appId,
  }) async {
    if (!_isValidTenant(tenantId)) return;
    try {
      final cId = customerId.trim().toLowerCase();
      final uId = (uid ?? FirebaseAuth.instance.currentUser?.uid ?? '')
          .trim()
          .toLowerCase();

      final query = await FirestoreService.instance
          .collection('notifications', tenantId: tenantId, appId: appId)
          .where('audience', isEqualTo: 'customer')
          .where('seen', isEqualTo: false)
          .get();

      final batch = FirebaseFirestore.instance.batch();
      for (var doc in query.docs) {
        final d = doc.data();
        final docCustId = (d['customerId'] ?? d['userId'] ?? d['id'] ?? '')
            .toString()
            .trim()
            .toLowerCase();
        if (docCustId.isEmpty ||
            (cId.isNotEmpty && docCustId == cId) ||
            (uId.isNotEmpty && docCustId == uId)) {
          batch.update(doc.reference, {'seen': true});
        }
      }
      await batch.commit();
    } catch (e) {
      LoggerUtil.e("Error marking all customer notifications as read: $e");
    }
  }

  bool _matchesEngineerNotification(
    Map<String, dynamic> d,
    String engName,
    String engId,
  ) {
    final docEngName = (d['engineerName'] ?? d['assignedStaffName'] ?? '')
        .toString()
        .trim()
        .toLowerCase();
    final docHelperName =
        (d['helperName'] ?? d['Helper1'] ?? '').toString().trim().toLowerCase();
    final docEngId =
        (d['engineerId'] ?? d['assignedStaffId'] ?? d['userId'] ?? '')
            .toString()
            .trim()
            .toLowerCase();

    final type = (d['type'] ?? d['notificationType'] ?? '')
        .toString()
        .trim()
        .toLowerCase();
    if (type == 'new_ticket') {
      return false;
    }
    final isReminder =
        type == 'product_renewal_reminder' ||
        (d['reminderId'] ?? '').toString().trim().isNotEmpty;

    if (docEngName.isEmpty && docEngId.isEmpty && docHelperName.isEmpty) {
      return !isReminder;
    }
    if (engName.isNotEmpty &&
        (docEngName == engName || docHelperName == engName)) {
      return true;
    }
    if (engId.isNotEmpty &&
        (docEngId == engId ||
            docEngName == engId ||
            docHelperName == engId)) {
      return true;
    }
    return false;
  }

  /// Stream of engineer notifications
  Stream<List<Map<String, dynamic>>> getEngineerNotificationsStream(
    String tenantId, {
    required String engineerName,
    String? engineerId,
    String? appId,
  }) {
    if (!_isValidTenant(tenantId)) return Stream.value(const []);
    final engName = engineerName.trim().toLowerCase();
    final engId = (engineerId ?? '').trim().toLowerCase();

    return FirestoreService.instance
        .collection('notifications', tenantId: tenantId, appId: appId)
        .where('audience', isEqualTo: 'engineer')
        .snapshots()
        .map((snapshot) {
          final rawDocs = snapshot.docs
              .where((doc) {
                final d = doc.data();
                if (!_matchesTenantData(d, tenantId)) return false;
                final type = d['type']?.toString().toLowerCase();
                final title = d['title']?.toString().toLowerCase() ?? '';
                if (type == 'test' || title.contains('test notification')) {
                  return false;
                }
                return _matchesEngineerNotification(d, engName, engId);
              })
              .map((doc) {
                final data = doc.data();
                data['id'] = doc.id;
                return data;
              })
              .toList();

          rawDocs.sort((a, b) {
            final tsA = a['timestamp'] as Timestamp?;
            final tsB = b['timestamp'] as Timestamp?;
            if (tsA == null && tsB == null) return 0;
            if (tsA == null) return -1;
            if (tsB == null) return 1;
            return tsB.compareTo(tsA); // Descending (newest first)
          });

          final seenReminderEvents = <String>{};
          final docs = <Map<String, dynamic>>[];
          for (final data in rawDocs) {
            final type = (data['type'] ?? '').toString().toLowerCase();
            final remId = (data['reminderId'] ?? '').toString().trim();
            if (type == 'product_renewal_reminder' || remId.isNotEmpty) {
              final dedupKey = (data['eventId'] ??
                      (remId.isNotEmpty
                          ? 'rem_${remId}_${data['scheduleId'] ?? ''}'
                          : ''))
                  .toString()
                  .trim();
              if (dedupKey.isNotEmpty && !seenReminderEvents.add(dedupKey)) {
                continue;
              }
            }
            docs.add(data);
          }
          return docs;
        });
  }

  /// Stream of unread engineer notifications count
  Stream<int> getUnreadEngineerNotificationsCountStream(
    String tenantId, {
    required String engineerName,
    String? engineerId,
    String? appId,
  }) {
    return getEngineerNotificationsStream(
      tenantId,
      engineerName: engineerName,
      engineerId: engineerId,
      appId: appId,
    ).map((docs) => docs.where((d) => d['seen'] != true).length);
  }

  /// Marks all notifications as seen for an engineer
  Future<void> markAllEngineerNotificationsAsRead(
    String tenantId, {
    required String engineerName,
    String? engineerId,
    String? appId,
  }) async {
    if (!_isValidTenant(tenantId)) return;
    try {
      final engName = engineerName.trim().toLowerCase();
      final engId = (engineerId ?? '').trim().toLowerCase();

      final query = await FirestoreService.instance
          .collection('notifications', tenantId: tenantId, appId: appId)
          .where('audience', isEqualTo: 'engineer')
          .where('seen', isEqualTo: false)
          .get();

      final batch = FirebaseFirestore.instance.batch();
      for (var doc in query.docs) {
        if (_matchesEngineerNotification(doc.data(), engName, engId)) {
          batch.update(doc.reference, {'seen': true});
        }
      }
      await batch.commit();
    } catch (e) {
      LoggerUtil.e("Error marking all engineer notifications as read: $e");
    }
  }

  Future<void> registerToken({
    required String role,
    required String userId,
    String email = '',
    String? tenantId,
    String? customerId,
    String? username,
    String? phoneNumber,
    String? displayName,
  }) async {
    try {
      if (kIsWeb) {
        LoggerUtil.i("Skipping FCM token registration on web (not supported).");
        return;
      }

      final effectiveUserId = userId.isNotEmpty
          ? userId
          : (customerId ?? FirebaseAuth.instance.currentUser?.uid ?? '');

      if (effectiveUserId.isEmpty) {
        LoggerUtil.w(
          "Skipping token registration: UserId is empty for role $role",
        );
        return;
      }

      String? token = await _fcm.getToken();
      if (token == null) {
        LoggerUtil.w("FCM Token is null, cannot register.");
        return;
      }

      final prefs = await SharedPreferences.getInstance();
      final effectiveTenant = (tenantId != null && tenantId.isNotEmpty)
          ? tenantId
          : (ThemeService.instance.databaseName.isNotEmpty
              ? ThemeService.instance.databaseName
              : (prefs.getString('tenantId') ??
                  prefs.getString('databaseName') ??
                  prefs.getString('admin_org_collection') ??
                  ''));

      if (!_isValidTenant(effectiveTenant)) {
        LoggerUtil.w(
          "Skipping token registration: invalid or missing tenantId ('$effectiveTenant')",
        );
        return;
      }

      final cleanRole = role.toLowerCase().trim();
      LoggerUtil.i(
        "Registering FCM token for $cleanRole ($effectiveUserId, customerId: $customerId, username: $username, phone: $phoneNumber) under tenant $effectiveTenant: $token",
      );

      _currentRegisteredRole = cleanRole;
      _currentRegisteredUserId = effectiveUserId;
      _currentRegisteredToken = token;
      _currentRegisteredTenant = effectiveTenant;

      String platform = defaultTargetPlatform.name;

      final tokenPayload = {
        'token': token,
        'tokens': FieldValue.arrayUnion([token]), // Multi-device support
        'email': email.trim().toLowerCase(),
        'userId': effectiveUserId,
        'uid': FirebaseAuth.instance.currentUser?.uid ?? effectiveUserId,
        'customerId': (customerId != null && customerId.isNotEmpty)
            ? customerId
            : effectiveUserId,
        'customerid': (customerId != null && customerId.isNotEmpty)
            ? customerId
            : effectiveUserId,
        'username': username ?? '',
        'userName': username ?? '',
        'engineerName': (cleanRole == 'engineer')
            ? (username ?? displayName ?? effectiveUserId)
            : '',
        'name': displayName ?? username ?? '',
        'displayName': displayName ?? username ?? '',
        'phone': phoneNumber ?? '',
        'mobileNumber': phoneNumber ?? '',
        'customerPhone': phoneNumber ?? '',
        'role': cleanRole,
        'tenantId': effectiveTenant,
        'lastUpdated': FieldValue.serverTimestamp(),
        'platform': platform,
      };

      // Collect all document IDs under which to register this token for foolproof lookup
      final targetDocIds = <String>{effectiveUserId};
      if (customerId != null && customerId.trim().isNotEmpty) {
        targetDocIds.add(customerId.trim());
      }
      if (username != null && username.trim().isNotEmpty) {
        targetDocIds.add(username.trim());
      }
      if (phoneNumber != null && phoneNumber.trim().isNotEmpty) {
        targetDocIds.add(phoneNumber.trim());
      }
      final currentUid = FirebaseAuth.instance.currentUser?.uid;
      if (currentUid != null && currentUid.isNotEmpty) {
        targetDocIds.add(currentUid);
      }

      final prevTenant = (prefs.getString('fcm_registered_tenant') ?? '').trim();
      final prevRole = (prefs.getString('fcm_registered_role') ?? '').trim();
      final prevUserId = (prefs.getString('fcm_registered_user_id') ?? '').trim();

      // 0. Remove this device token from any previous tenant (e.g. org switch /
      // incomplete offline logout) and any other roles so switching accounts or
      // organizations never leaks pushes across tenants or roles.
      if (_isValidTenant(prevTenant) && prevTenant != effectiveTenant) {
        LoggerUtil.i(
          "Cleaning up previous tenant FCM token from $prevTenant before registering under $effectiveTenant",
        );
        for (final r in const ['admin', 'engineer', 'customer']) {
          await _removeTokenFromRole(
            tenant: prevTenant,
            role: r,
            token: token,
            fallbackDocId: r == prevRole && prevUserId.isNotEmpty ? prevUserId : null,
          );
        }
      }

      final tenantsToClean = <String>{
        effectiveTenant,
        if (effectiveTenant != 'global_user_directory') 'global_user_directory',
      };
      for (final otherRole in const ['admin', 'engineer', 'customer']) {
        if (otherRole == cleanRole) continue;
        for (final t in tenantsToClean) {
          await _removeTokenFromRole(tenant: t, role: otherRole, token: token);
        }
      }

      // 1. Register strictly in primary tenant (never dual-register into shared global_user_directory).
      // Also purge any legacy shared global_user_directory token for this role to stop cross-tenant leaks.
      await _removeTokenFromRole(
        tenant: 'global_user_directory',
        role: cleanRole,
        token: token,
      );

      for (final docId in targetDocIds) {
        final ref = FirestoreService.instance
            .collection('notifications_tokens', tenantId: effectiveTenant)
            .doc(cleanRole)
            .collection('tokens')
            .doc(docId);
        await ref
            .set(tokenPayload, SetOptions(merge: true))
            .then(
              (_) => LoggerUtil.i(
                "Token registered SUCCESSFULLY at ${ref.path}",
              ),
            )
            .catchError((e) {
              LoggerUtil.e("Token registration FAILED for $docId: $e");
              return null;
            });
      }

      // Persist registered FCM context so logout or next-login cleanup works even across app restarts
      await prefs.setString('fcm_registered_role', cleanRole);
      await prefs.setString('fcm_registered_user_id', effectiveUserId);
      await prefs.setString('fcm_registered_tenant', effectiveTenant);

      // Setup token refresh listener
      _tokenRefreshSubscription?.cancel();
      _tokenRefreshSubscription = _fcm.onTokenRefresh.listen((newToken) {
        LoggerUtil.i(
          "FCM Token refreshed: $newToken for $cleanRole ($effectiveUserId)",
        );
        _currentRegisteredToken = newToken;
        final refreshUpdate = {
          'token': newToken,
          'tokens': FieldValue.arrayUnion([newToken]),
          'tenantId': effectiveTenant,
          'lastUpdated': FieldValue.serverTimestamp(),
        };

        for (final docId in targetDocIds) {
          FirestoreService.instance
              .collection('notifications_tokens', tenantId: effectiveTenant)
              .doc(cleanRole)
              .collection('tokens')
              .doc(docId)
              .set(refreshUpdate, SetOptions(merge: true))
              .catchError((_) => null);
        }
      });

      // Automatically maintain global notification listener for customer
      if (cleanRole == 'customer') {
        startCustomerNotificationListener(
          customerId: customerId ?? effectiveUserId,
          tenantId: effectiveTenant,
        );
      }
    } catch (e) {
      LoggerUtil.w(
        "FCM token registration temporarily unavailable (will retry): $e",
      );
    }
  }

  /// Starts global customer notification listener that stays active across all screens
  void startCustomerNotificationListener({
    required String customerId,
    String? tenantId,
  }) {
    if (kIsWeb) return;
    _customerNotificationsSubscription?.cancel();

    final effectiveTenant = (tenantId != null && tenantId.isNotEmpty)
        ? tenantId
        : ThemeService.instance.databaseName;

    if (!_isValidTenant(effectiveTenant)) {
      LoggerUtil.w(
        "Skipping global customer notification listener: invalid tenantId ('$effectiveTenant')",
      );
      return;
    }

    final cId = customerId.trim().toLowerCase();
    final uId = (FirebaseAuth.instance.currentUser?.uid ?? '')
        .trim()
        .toLowerCase();

    LoggerUtil.i(
      "Starting global customer notification listener for $customerId in $effectiveTenant",
    );

    try {
      _customerNotificationsSubscription = FirestoreService.instance
          .collection('notifications', tenantId: effectiveTenant)
          .where('audience', isEqualTo: 'customer')
          .where('seen', isEqualTo: false)
          .snapshots()
          .listen((snapshot) {
            for (var change in snapshot.docChanges) {
              if (change.type == DocumentChangeType.added) {
                final docId = change.doc.id;
                final data = change.doc.data();
                if (data == null) continue;
                if (!_matchesTenantData(data, effectiveTenant)) continue;
                if (data['fcmProcessed'] == true && hasRegisteredToken) {
                  _locallyHandledNotificationIds.add(docId);
                  continue;
                }

                final docCustId =
                    (data['customerId'] ?? data['userId'] ?? data['id'] ?? '')
                        .toString()
                        .trim()
                        .toLowerCase();
                final matchesCustomer = docCustId.isEmpty ||
                    (cId.isNotEmpty && docCustId == cId) ||
                    (uId.isNotEmpty && docCustId == uId);

                if (!matchesCustomer) continue;

                // Deduplicate if already displayed in this local session
                if (_locallyHandledNotificationIds.contains(docId)) continue;
                _locallyHandledNotificationIds.add(docId);

                final notifKey = buildNotificationDedupKey(
                  data,
                  fallbackId: docId,
                );
                if (notifKey.isNotEmpty && _isDuplicateNotification(notifKey)) {
                  LoggerUtil.d(
                    "Skipping duplicate local customer notification: $notifKey",
                  );
                  continue;
                }

                // Check timestamp: only show push for notifications received recently (within 5 minutes)
                final ts = data['timestamp'];
                if (ts is Timestamp) {
                  final age = DateTime.now().difference(ts.toDate());
                  if (age.inMinutes > 5) continue;
                }

                final title = (data['title'] ?? 'Service Update').toString();
                final body =
                    (data['body'] ?? 'Your ticket has been updated.').toString();

                showNotification(
                  title: title,
                  body: body,
                  data: data.map((k, v) => MapEntry(k, v?.toString() ?? '')),
                );
              }
            }
          }, onError: (err) {
            LoggerUtil.w("Global customer notification listener error: $err");
          });
    } catch (e) {
      LoggerUtil.w("Error setting up global customer notification listener: $e");
    }
  }

  /// Stops global customer notification listener on logout
  void stopCustomerNotificationListener() {
    _customerNotificationsSubscription?.cancel();
    _customerNotificationsSubscription = null;
    _locallyHandledNotificationIds.clear();
    _recentNotificationTimestamps.clear();
    _recentDialogTimestamps.clear();
  }

  Future<void> _removeTokenFromRole({
    required String tenant,
    required String role,
    required String token,
    String? fallbackDocId,
  }) async {
    if (tenant.isEmpty || role.isEmpty || token.isEmpty) return;
    try {
      final colRef = FirestoreService.instance
          .collection('notifications_tokens', tenantId: tenant)
          .doc(role)
          .collection('tokens');

      final matchedRefs = <String, DocumentReference<Map<String, dynamic>>>{};

      final queryResults = await Future.wait([
        colRef.where('tokens', arrayContains: token).get(),
        colRef.where('token', isEqualTo: token).get(),
      ]);
      for (final snap in queryResults) {
        for (final doc in snap.docs) {
          matchedRefs[doc.reference.path] = doc.reference;
        }
      }

      if (fallbackDocId != null && fallbackDocId.isNotEmpty) {
        final fbRef = colRef.doc(fallbackDocId);
        matchedRefs[fbRef.path] = fbRef;
      }

      await Future.wait(
        matchedRefs.values.map(
          (ref) => ref
              .set({
                'token': FieldValue.delete(),
                'tokens': FieldValue.arrayRemove([token]),
                'lastUnregistered': FieldValue.serverTimestamp(),
              }, SetOptions(merge: true))
              .catchError((_) => null),
        ),
      );
    } catch (e) {
      LoggerUtil.w("Error removing token from $tenant/$role: $e");
    }
  }

  /// Removes current device token association when a user logs out
  Future<void> unregisterToken() async {
    try {
      if (kIsWeb) return;
      _tokenRefreshSubscription?.cancel();
      _tokenRefreshSubscription = null;
      stopCustomerNotificationListener();

      final prefs = await SharedPreferences.getInstance();
      final role = _currentRegisteredRole ?? prefs.getString('fcm_registered_role');
      final userId =
          _currentRegisteredUserId ?? prefs.getString('fcm_registered_user_id');
      final token = _currentRegisteredToken ??
          await _fcm
              .getToken()
              .timeout(const Duration(seconds: 1), onTimeout: () => null);
      final tenant =
          _currentRegisteredTenant ??
          prefs.getString('fcm_registered_tenant') ??
          (ThemeService.instance.databaseName.isNotEmpty
              ? ThemeService.instance.databaseName
              : '');

      await Future.wait([
        if (role != null && role.isNotEmpty && token != null) ...[
          if (_isValidTenant(tenant))
            _removeTokenFromRole(
              tenant: tenant,
              role: role,
              token: token,
              fallbackDocId: userId,
            ),
          _removeTokenFromRole(
            tenant: 'global_user_directory',
            role: role,
            token: token,
            fallbackDocId: userId,
          ),
        ],
        prefs.remove('fcm_registered_role'),
        prefs.remove('fcm_registered_user_id'),
        prefs.remove('fcm_registered_tenant'),
      ]);

      _currentRegisteredRole = null;
      _currentRegisteredUserId = null;
      _currentRegisteredToken = null;
      _currentRegisteredTenant = null;
    } catch (e) {
      LoggerUtil.w("FCM unregisterToken failed: $e");
    }
  }
}
