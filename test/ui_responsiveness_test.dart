import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:subscription_rooks_app/frontend/screens/auth_selection_screen.dart';
import 'package:subscription_rooks_app/frontend/screens/offline_screen.dart';
import 'package:subscription_rooks_app/frontend/screens/role_selection_screen.dart';
import 'package:subscription_rooks_app/widgets/compact_pagination_bar.dart';

void main() {
  const viewports = <String, Size>{
    'small_320x568': Size(320, 568),
    'standard_360x740': Size(360, 740),
    'large_412x915': Size(412, 915),
    'landscape_740x360': Size(740, 360),
  };

  Future<void> pumpAtViewport(
    WidgetTester tester,
    Size size,
    Widget child,
  ) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final errors = <FlutterErrorDetails>[];
    final previousOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      errors.add(details);
    };
    addTearDown(() => FlutterError.onError = previousOnError);

    await tester.pumpWidget(MaterialApp(home: child));
    await tester.pump(const Duration(milliseconds: 100));

    final overflowErrors = errors
        .where((e) => e.toString().contains('overflowed'))
        .toList();
    expect(
      overflowErrors,
      isEmpty,
      reason: 'Overflow detected at $size: $overflowErrors',
    );
  }

  group('Mobile UI Responsiveness & Zero-Overflow Tests', () {
    for (final entry in viewports.entries) {
      testWidgets('RoleSelectionScreen renders without overflow on ${entry.key}',
          (tester) async {
        await pumpAtViewport(tester, entry.value, const RoleSelectionScreen());
      });

      testWidgets('AuthSelectionScreen renders without overflow on ${entry.key}',
          (tester) async {
        await pumpAtViewport(tester, entry.value, const AuthSelectionScreen());
      });

      testWidgets('OfflineScreen renders without overflow on ${entry.key}',
          (tester) async {
        await pumpAtViewport(tester, entry.value, const OfflineScreen());
      });

      testWidgets('CompactPaginationBar renders without overflow on ${entry.key}',
          (tester) async {
        await pumpAtViewport(
          tester,
          entry.value,
          Scaffold(
            body: Center(
              child: CompactPaginationBar(
                currentPage: 2,
                totalPages: 12,
                startIndex: 10,
                endIndex: 20,
                totalCount: 118,
                itemLabel: 'tickets',
                onPageChanged: (_) {},
              ),
            ),
          ),
        );
      });
    }
  });
}
