import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:quotalens/accounts.dart';
import 'package:quotalens/design.dart';
import 'package:quotalens/main.dart';
import 'package:quotalens/provider_pages.dart';
import 'package:quotalens/quota.dart';
import 'package:quotalens/sync/model.dart';
import 'package:quotalens/sync/web.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _SignedIn extends WebUsageController {
  @override
  WebUsageView build() {
    final now = DateTime.now();
    final reset = now.toUtc().add(const Duration(hours: 3)).toIso8601String();
    return WebUsageView(
      accounts: const {
        'claude/a': WebAccount(profile: 'a'),
        'claude/b': WebAccount(connected: false, profile: 'b'),
      },
      readings: [
        for (final id in ['a', 'b'])
          ...parseWebUsage(
            QuotaService.claude,
            '{"account":"$id","label":"$id.long.address@company-example.com","plan":"max_5x","usage":{"five_hour":{"utilization":42,"resets_at":"$reset"},"seven_day":{"utilization":70,"resets_at":"$reset"},"seven_day_opus":{"utilization":88}}}',
            now,
          ),
      ],
      lastSync: now,
    );
  }
}

Future<void> _showEveryChart(WidgetTester tester, GoRouter router) async {
  final container = ProviderScope.containerOf(
    tester.element(find.byType(Scaffold).first),
  );
  for (final chart in OverviewChart.values) {
    final state = container.read(trackerProvider);
    await container
        .read(trackerProvider.notifier)
        .update(state.copyWith(overviewChart: chart));
    for (final path in ['/overview', '/settings']) {
      router.go(path);
      await tester.pumpAndSettle();
      expect(find.byType(QuotaChart), findsWidgets);
    }
    if (chart case OverviewChart.rings || OverviewChart.doubleRing) {
      Iterable<Color?> tracks() => tester
          .widgetList<CircularProgressIndicator>(
            find.descendant(
              of: find.byType(QuotaChart),
              matching: find.byType(CircularProgressIndicator),
            ),
          )
          .map((ring) => ring.backgroundColor);
      expect(tracks(), everyElement(isNot(Colors.transparent)));
      await tester.tap(find.text('Ring track'));
      await tester.pumpAndSettle();
      expect(tracks(), hasLength(2));
      expect(tracks(), everyElement(Colors.transparent));
      await tester.tap(find.text('Ring track'));
      await tester.pumpAndSettle();
    }
    if (chart == OverviewChart.bars) {
      // The lowest quota card has the only ring on this overview.
      await tester.tap(find.text('Ring track'));
      await tester.pumpAndSettle();
      router.go('/overview');
      await tester.pumpAndSettle();
      final ring = find.byType(CircularProgressIndicator);
      expect(
        tester.widget<CircularProgressIndicator>(ring).backgroundColor,
        Colors.transparent,
      );
      expect(
        tester.getCenter(ring),
        within(
          distance: 0.5,
          from: tester.getCenter(
            find.byWidgetPredicate(
              (widget) => widget is ProviderLogo && widget.size == 18,
            ),
          ),
        ),
      );
      router.go('/settings');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ring track'));
      await tester.pumpAndSettle();
    }
    if (chart == OverviewChart.doubleRing) {
      await tester.tap(find.text('Weekly ring color'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Violet'));
      await tester.pumpAndSettle();
      expect(container.read(trackerProvider).weeklyColor, 6);
    }
  }
}

// Any RenderFlex overflow fails these tests automatically.
void main() {
  setUpAll(() async {
    // The default test font is far wider than the real ones.
    for (final (family, files) in [
      ('Inter', ['Inter-400', 'Inter-500', 'Inter-600']),
      ('Manrope', ['Manrope-600', 'Manrope-700', 'Manrope-800']),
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
      ]) {
        router.go(path);
        await tester.pumpAndSettle();
      }
      await _showEveryChart(tester, router);
      router.go('/providers');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Record').first);
      await tester.pumpAndSettle();
      expect(find.text('Save reading'), findsOneWidget);
      Navigator.of(tester.element(find.text('Save reading'))).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Connect server'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'http://vps.test');
      await tester.tap(find.text('Connect'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Paste the whole link'), findsOneWidget);
      Navigator.of(tester.element(find.text('Server link'))).pop();
      await tester.pumpAndSettle();
      router.go('/alerts');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Add threshold rule'));
      await tester.pumpAndSettle();
      expect(find.text('Add rule'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('two accounts fit ${width.toInt()}dp at ${scale}x text', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 3500);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      SharedPreferences.setMockInitialValues({
        Tracker.storageKey: const TrackerState(onboarded: true).encode(),
      });
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            preferencesProvider.overrideWithValue(prefs),
            webUsageProvider.overrideWith(_SignedIn.new),
          ],
          child: const MainApp(),
        ),
      );
      await tester.pumpAndSettle();
      final router = GoRouter.of(tester.element(find.byType(Scaffold).first));
      for (final path in [
        '/providers',
        '/overview/provider/claude?account=b',
        '/overview/provider/antigravity',
        '/settings',
        '/activity',
        '/widgets',
        '/alerts',
        '/analytics',
      ]) {
        router.go(path);
        await tester.pumpAndSettle();
      }
      await _showEveryChart(tester, router);
      router.go('/analytics');
      await tester.pumpAndSettle();
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.byTooltip('Expand chart').at(i));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Close chart'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byType(PickerPill).first);
      await tester.pumpAndSettle();
      // Sheets cover the tab bar.
      expect(
        ModalRoute.of(tester.element(find.text('Account').last))?.navigator,
        Navigator.of(
          tester.element(find.byType(Scaffold).first),
          rootNavigator: true,
        ),
      );
      await tester.tap(
        find.text('Claude · b.long.address@company-example.com').last,
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('b.long.address'), findsWidgets);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
