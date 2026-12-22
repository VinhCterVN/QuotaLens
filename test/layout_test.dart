import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:quotalens/main.dart';
import 'package:quotalens/quota.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Any RenderFlex overflow fails these tests automatically.
void main() {
  setUpAll(() async {
    // The default test font is far wider than the real ones.
    for (final (family, files) in [
      ('Inter', ['Inter-400', 'Inter-500', 'Inter-600']),
      ('Manrope', ['Manrope-600']),
      ('JetBrains Mono', ['JetBrainsMono-500', 'JetBrainsMono-600']),
    ]) {
      final loader = FontLoader(family);
      for (final file in files) {
        loader.addFont(
          File('assets/fonts/$file.ttf')
              .readAsBytes()
              .then(ByteData.sublistView),
        );
      }
      await loader.load();
    }
  });

  for (final (width, scale) in [(384.0, 1.0), (320.0, 1.3), (384.0, 2.0)]) {
    testWidgets('screens fit ${width.toInt()}dp at ${scale}x text', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 3500);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      SharedPreferences.setMockInitialValues({
        Tracker.storageKey: const TrackerState(
          onboarded: true,
          sample: true,
        ).encode(),
      });
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [preferencesProvider.overrideWithValue(prefs)],
          child: const MainApp(),
        ),
      );
      await tester.pumpAndSettle();
      final router = GoRouter.of(tester.element(find.byType(Scaffold).first));
      for (final path in [
        '/onboarding',
        '/overview',
        '/overview/provider/claude',
        '/analytics',
        '/settings',
        '/activity',
        '/widgets',
        '/companion',
      ]) {
        router.go(path);
        await tester.pumpAndSettle();
      }
      router.go('/providers');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Record').first);
      await tester.pumpAndSettle();
      expect(find.text('Save reading'), findsOneWidget);
      Navigator.of(tester.element(find.text('Save reading'))).pop();
      await tester.pumpAndSettle();
      router.go('/alerts');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Add threshold rule'));
      await tester.pumpAndSettle();
      expect(find.text('Add rule'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
