import 'package:flutter/material.dart';
import 'package:subscription_rooks_app/services/storage_service.dart';
import 'package:subscription_rooks_app/services/theme_service.dart';

/// Displays the organization's branding logo inside a circular avatar,
/// falling back gracefully to the official ServNex logo asset when no custom
/// logo URL is configured or if loading fails.
class OrganizationBrandLogo extends StatelessWidget {
  static const String defaultLogoAsset = 'assets/images/logo.png';

  final double radius;
  final Color backgroundColor;

  const OrganizationBrandLogo({
    super.key,
    required this.radius,
    this.backgroundColor = Colors.white,
  });

  /// Resolves the active organization App Name, defaulting to 'ServNex'
  /// when none is configured.
  static String resolveAppName() {
    final name = ThemeService.instance.appName.trim();
    return name.isNotEmpty ? name : 'ServNex';
  }

  /// Returns true if [url] is a valid non-empty HTTP/HTTPS image URL.
  static bool hasValidLogoUrl(String? url) {
    final trimmed = (url ?? '').trim();
    return trimmed.startsWith('http://') || trimmed.startsWith('https://');
  }

  Widget _buildDefaultLogo(double size) {
    return Image.asset(
      defaultLogoAsset,
      width: size,
      height: size,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => Icon(
        Icons.business_rounded,
        size: size * 0.55,
        color: ThemeService.instance.primaryColor,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = radius * 2;
    return ListenableBuilder(
      listenable: ThemeService.instance,
      builder: (context, _) {
        final logoUrl = ThemeService.instance.logoUrl?.trim();
        final tenantId = ThemeService.instance.databaseName.trim();

        Widget imageChild;
        if (hasValidLogoUrl(logoUrl)) {
          final cachedFile = tenantId.isNotEmpty
              ? StorageService.instance.getSyncCachedLogoFile(
                  tenantId: tenantId,
                )
              : null;

          if (cachedFile != null &&
              StorageService.memoryCachedLogoUrl == logoUrl) {
            imageChild = Image.file(
              cachedFile,
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => _buildDefaultLogo(size),
            );
          } else {
            imageChild = Image.network(
              logoUrl!,
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => _buildDefaultLogo(size),
            );
          }
        } else {
          imageChild = _buildDefaultLogo(size);
        }

        return CircleAvatar(
          radius: radius,
          backgroundColor: backgroundColor,
          child: ClipOval(child: imageChild),
        );
      },
    );
  }
}
