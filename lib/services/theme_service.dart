import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Snappy page transitions builder: instant zero-animation routing on Flutter Web,
/// standard zoom/cupertino transitions on native platforms.
class SnappyWebPageTransitionsBuilder extends PageTransitionsBuilder {
  const SnappyWebPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (kIsWeb) {
      return child;
    }
    return const ZoomPageTransitionsBuilder().buildTransitions(
      route,
      context,
      animation,
      secondaryAnimation,
      child,
    );
  }
}

class ThemeService extends ChangeNotifier {
  ThemeService._();
  static final ThemeService instance = ThemeService._();

  /// Derives a harmonious lighter shade from [primary] for secondary accents
  /// and gradients.
  static Color deriveSecondaryColor(Color primary) {
    final hsl = HSLColor.fromColor(primary);
    final targetLightness = (hsl.lightness + 0.16).clamp(0.35, 0.82);
    return hsl.withLightness(targetLightness).toColor();
  }

  /// Derives a subtle, uniform tinted surface/scaffold background from [primary].
  static Color deriveBackgroundColor(Color primary, {bool isDarkMode = false}) {
    if (isDarkMode) return const Color(0xFF121212);
    return Color.alphaBlend(
      primary.withValues(alpha: 0.06),
      Colors.white,
    );
  }

  Color _primaryColor = Colors.black;
  Color _secondaryColor = deriveSecondaryColor(Colors.black);
  Color _backgroundColor = deriveBackgroundColor(Colors.black);
  bool _isDarkMode = false;
  String _fontFamily = 'Roboto';
  String _appName = 'ServNex';
  String _databaseName = '';
  String? _logoUrl;

  Color get primaryColor => _primaryColor;
  Color get secondaryColor => _secondaryColor;
  Color get backgroundColor => _backgroundColor;
  bool get isDarkMode => _isDarkMode;
  String get fontFamily => _fontFamily;
  String get appName => _appName;
  String get databaseName => _databaseName;
  String? get logoUrl => _logoUrl;

  ThemeData get themeData {
    final base = _isDarkMode ? ThemeData.dark() : ThemeData.light();
    return base.copyWith(
      primaryColor: _primaryColor,
      colorScheme: ColorScheme.fromSeed(
        seedColor: _primaryColor,
        primary: _primaryColor,
        secondary: _secondaryColor,
        brightness: _isDarkMode ? Brightness.dark : Brightness.light,
        surface:
            _backgroundColor, // Use background color for surface/background
      ),
      textTheme: GoogleFonts.getTextTheme(_fontFamily, base.textTheme),
      scaffoldBackgroundColor: _backgroundColor,
      canvasColor: _backgroundColor,
      snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.fixed),
      appBarTheme: AppBarTheme(
        backgroundColor: _backgroundColor,
        foregroundColor:
            _isDarkMode || _backgroundColor.computeLuminance() < 0.5
            ? Colors.white
            : const Color(0xFF0F172A),
        systemOverlayStyle:
            _isDarkMode || _backgroundColor.computeLuminance() < 0.5
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark,
        elevation: 0,
      ),
      pageTransitionsTheme: PageTransitionsTheme(
        builders: kIsWeb
            ? const {
                TargetPlatform.android: SnappyWebPageTransitionsBuilder(),
                TargetPlatform.iOS: SnappyWebPageTransitionsBuilder(),
                TargetPlatform.windows: SnappyWebPageTransitionsBuilder(),
                TargetPlatform.macOS: SnappyWebPageTransitionsBuilder(),
                TargetPlatform.linux: SnappyWebPageTransitionsBuilder(),
                TargetPlatform.fuchsia: SnappyWebPageTransitionsBuilder(),
              }
            : {
                TargetPlatform.android: const ZoomPageTransitionsBuilder(),
                TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
                TargetPlatform.windows: const ZoomPageTransitionsBuilder(),
                TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
                TargetPlatform.linux: const ZoomPageTransitionsBuilder(),
              },
      ),
    );
  }

  /// Default Rooks & Brooks theme for subscription screens
  ThemeData get defaultTheme {
    const primary = Colors.black;
    const secondary = Colors.grey;
    const background = Colors.white;
    const fontFamily = 'Roboto';

    final base = ThemeData.light();
    return base.copyWith(
      primaryColor: primary,
      colorScheme: ColorScheme.fromSeed(
        seedColor: primary,
        secondary: secondary,
        brightness: Brightness.light,
        surface: background,
      ),
      textTheme: GoogleFonts.getTextTheme(fontFamily, base.textTheme),
      scaffoldBackgroundColor: background,
      canvasColor: background,
      snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.fixed),
      appBarTheme: const AppBarTheme(
        backgroundColor: background,
        foregroundColor: Colors.black,
        systemOverlayStyle: SystemUiOverlayStyle.dark,
        elevation: 0,
      ),
      pageTransitionsTheme: PageTransitionsTheme(
        builders: kIsWeb
            ? const {
                TargetPlatform.android: SnappyWebPageTransitionsBuilder(),
                TargetPlatform.iOS: SnappyWebPageTransitionsBuilder(),
                TargetPlatform.windows: SnappyWebPageTransitionsBuilder(),
                TargetPlatform.macOS: SnappyWebPageTransitionsBuilder(),
                TargetPlatform.linux: SnappyWebPageTransitionsBuilder(),
                TargetPlatform.fuchsia: SnappyWebPageTransitionsBuilder(),
              }
            : {
                TargetPlatform.android: const ZoomPageTransitionsBuilder(),
                TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
                TargetPlatform.windows: const ZoomPageTransitionsBuilder(),
                TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
                TargetPlatform.linux: const ZoomPageTransitionsBuilder(),
              },
      ),
    );
  }

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    final primaryValue = prefs.getInt('primaryColor');

    _isDarkMode = prefs.getBool('isDarkMode') ?? false;
    if (primaryValue != null) {
      _primaryColor = Color(primaryValue);
    }
    _secondaryColor = deriveSecondaryColor(_primaryColor);
    _backgroundColor = deriveBackgroundColor(
      _primaryColor,
      isDarkMode: _isDarkMode,
    );
    _fontFamily = prefs.getString('fontFamily') ?? 'Roboto';
    _appName = prefs.getString('appName') ?? 'ServNex';

    // Support 'tenantId', 'databaseName', and 'admin_org_collection' keys for consistency
    final storedTenantId = prefs.getString('tenantId');
    final storedDatabaseName = prefs.getString('databaseName');
    final adminOrgCollection = prefs.getString('admin_org_collection');
    _databaseName =
        storedTenantId ?? storedDatabaseName ?? adminOrgCollection ?? '';

    _logoUrl = prefs.getString('logoUrl');
    notifyListeners();
  }

  Future<void> saveToLocal() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('primaryColor', _primaryColor.toARGB32());
    await prefs.setInt('secondaryColor', _secondaryColor.toARGB32());
    await prefs.setInt('backgroundColor', _backgroundColor.toARGB32());
    await prefs.setBool('isDarkMode', _isDarkMode);
    await prefs.setString('fontFamily', _fontFamily);
    await prefs.setString('appName', _appName);
    await prefs.setString('databaseName', _databaseName);
    await prefs.setString('tenantId', _databaseName); // Keep synchronized
    if (_databaseName.isNotEmpty) {
      await prefs.setString('admin_org_collection', _databaseName);
    }
    if (_logoUrl != null) {
      await prefs.setString('logoUrl', _logoUrl!);
    } else {
      await prefs.remove('logoUrl');
    }
  }

  void updateTheme({
    required Color primary,
    Color? secondary,
    Color? backgroundColor,
    required bool isDarkMode,
    required String fontFamily,
    required String appName,
    String? logoUrl,
    String? databaseName,
  }) {
    _primaryColor = primary;
    _isDarkMode = isDarkMode;
    _secondaryColor = deriveSecondaryColor(primary);
    _backgroundColor = deriveBackgroundColor(primary, isDarkMode: isDarkMode);
    _fontFamily = fontFamily;
    _appName = appName;
    if (databaseName != null) _databaseName = databaseName;
    // Only update logo if a new one is provided.
    // This prevents accidental clearing of the logo URL when updating other theme properties.
    if (logoUrl != null) _logoUrl = logoUrl;

    notifyListeners();
    saveToLocal();
  }

  void loadFromMap(Map<String, dynamic> data) {
    if (data['primaryColor'] != null) {
      _primaryColor = Color(data['primaryColor']);
    }
    if (data['useDarkMode'] != null) {
      _isDarkMode = data['useDarkMode'];
    }
    _secondaryColor = deriveSecondaryColor(_primaryColor);
    _backgroundColor = deriveBackgroundColor(
      _primaryColor,
      isDarkMode: _isDarkMode,
    );
    if (data['fontFamily'] != null) {
      _fontFamily = data['fontFamily'];
    }
    if (data['appName'] != null) {
      _appName = data['appName'];
    }
    if (data['databaseName'] != null) {
      _databaseName = data['databaseName'];
    }
    // Only update logo if present in the map
    if (data['logoUrl'] != null) {
      _logoUrl = data['logoUrl'];
    }
    notifyListeners();
    saveToLocal();
  }

  void resetToDefault() {
    _primaryColor = Colors.black;
    _isDarkMode = false;
    _secondaryColor = deriveSecondaryColor(_primaryColor);
    _backgroundColor = deriveBackgroundColor(_primaryColor);
    _fontFamily = 'Roboto';
    _appName = 'ServNex';
    _databaseName = '';
    _logoUrl = null;
    notifyListeners();
    saveToLocal();
  }
}
