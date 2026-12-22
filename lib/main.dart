import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:firebase_core/firebase_core.dart';
import 'package:subscription_rooks_app/firebase_options.dart';
import 'package:subscription_rooks_app/frontend/screens/splash_screen.dart';
import 'package:subscription_rooks_app/services/theme_service.dart';
import 'package:subscription_rooks_app/services/auth_state_service.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:subscription_rooks_app/services/notification_service.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:subscription_rooks_app/services/subscription_expiry_service.dart';
import 'package:subscription_rooks_app/services/invoice_email_service.dart';
import 'package:subscription_rooks_app/services/storage_service.dart';
import 'package:subscription_rooks_app/services/app_update_service.dart';
import 'package:subscription_rooks_app/services/connectivity_service.dart';
import 'package:subscription_rooks_app/widgets/connectivity_overlay.dart';
import 'package:subscription_rooks_app/services/navigation/web_navigation_observer.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  // Set up background message handler (mobile only)
  if (!kIsWeb) {
    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
  }

  // Run independent startup initializations in parallel for faster cold start
  await Future.wait([
    // Initialize App Check
    FirebaseAppCheck.instance
        .activate(
          androidProvider: AndroidProvider.debug,
          appleProvider: AppleProvider.debug,
        )
        .then((_) => debugPrint('Firebase App Check initialized'))
        .catchError((e) {
          debugPrint('Firebase App Check initialization failed: $e');
        }),
    // Initialize Notification Service
    NotificationService.instance.initialize(),
    // Initialize Auth
    AuthStateService.instance.init(),
    // Initialize Theme
    ThemeService.instance.init(),
  ]);

  // Pre-initialize and warm up branding logo cache for instant Admin Dashboard display (mobile only)
  if (!kIsWeb) {
    StorageService.instance.initLogoCache().catchError((e) {
      debugPrint('Logo cache init error: $e');
      return null;
    });
  }

  // Initialize Subscription Expiry Service
  SubscriptionExpiryService.instance.initialize();

  // Initialize Global Internet Connectivity Monitoring
  ConnectivityService.instance.initialize();

  // Retry any pending invoice emails in the background (fire-and-forget)
  InvoiceEmailService.instance.retryPendingInvoices().catchError((e) {
    debugPrint('Background invoice retry failed: $e');
  });

  runApp(const MyApp());
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    getWebNavigationObserver().init(SubscriptionExpiryService.instance.navigatorKey);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    getWebNavigationObserver().dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      AppUpdateService.instance.onAppResumed();
      ConnectivityService.instance.onAppResumed();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ThemeService.instance,
      builder: (context, _) {
        return MaterialApp(
          navigatorKey: SubscriptionExpiryService.instance.navigatorKey,
          navigatorObservers: [
            getWebNavigationObserver(),
          ],
          debugShowCheckedModeBanner: false,
          title: 'Servnex',
          theme: ThemeService.instance.themeData,
          builder: (context, child) {
            return AnnotatedRegion<SystemUiOverlayStyle>(
              value: ThemeService.instance.isDarkMode
                  ? SystemUiOverlayStyle.light
                  : SystemUiOverlayStyle.dark,
              child: ConnectivityOverlay(child: child ?? const SizedBox.shrink()),
            );
          },
          home: const SplashScreen(),
        );
      },
    );
  }
}
