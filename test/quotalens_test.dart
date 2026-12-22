import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quotalens/design.dart';
import 'package:quotalens/main.dart';
import 'package:quotalens/provider_pages.dart';
import 'package:quotalens/quota.dart';
import 'package:quotalens/secondary_pages.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('headings use the foreground color in each theme', () {
    for (final brightness in Brightness.values) {
      final theme = quotaTheme(brightness, 0);
      expect(theme.textTheme.titleLarge?.color, theme.colorScheme.onSurface);
      expect(theme.textTheme.bodyMedium?.color, theme.colorScheme.onSurface);
    }
  });
  Future<SharedPreferences> preferences([TrackerState? initial]) async {
    SharedPreferences.setMockInitialValues({
      if (initial != null) Tracker.storageKey: initial.encode(),
    });
    return SharedPreferences.getInstance();
  }

  testWidgets('first launch offers provider setup and sample data', (
    tester,
  ) async {
    final prefs = await preferences();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [preferencesProvider.overrideWithValue(prefs)],
        child: const MainApp(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Connect your AI stack'), findsOneWidget);
    expect(find.text('Explore sample data'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('tab transition direction follows index order', () {
    expect(tabSlideOffset(0, 3).dx, greaterThan(0));
    expect(tabSlideOffset(3, 1).dx, lessThan(0));
    expect(tabSlideOffset(2, 2), Offset.zero);
  });

  test('zero remains valid until the reset window ends', () {
    final now = DateTime.utc(2026, 12, 22);
    final reading = QuotaReading(
      QuotaService.claude,
      QuotaBucket.session,
      0,
      now,
      now.add(const Duration(hours: 1)),
    );
    expect(currentPercent(reading, now), 0);
    expect(currentPercent(reading, now.add(const Duration(hours: 1))), isNull);
    expect(currentPercent(null, now), isNull);
  });

  test(
    'saving a manual reading exits sample mode and persists history',
    () async {
      final prefs = await preferences(
        const TrackerState(onboarded: true, sample: true),
      );
      final container = ProviderContainer(
        overrides: [preferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);
      final now = DateTime.utc(2026, 12, 22);
      final tracker = container.read(trackerProvider.notifier);
      await tracker.record(
        QuotaReading(QuotaService.chatgpt, QuotaBucket.weekly, 42, now, null),
      );
      final restored = TrackerState.decode(prefs.getString(Tracker.storageKey));
      expect(restored.sample, isFalse);
      expect(
        restored
            .latest(
              (service: QuotaService.chatgpt, id: null),
              QuotaBucket.weekly,
              now,
            )
            ?.remaining,
        42,
      );
      expect(
        restored.latest(
          (service: QuotaService.claude, id: null),
          QuotaBucket.session,
          now,
        ),
        isNull,
      );
      await tracker.update(restored.copyWith(sample: true));
      expect(container.read(trackerProvider).readings.single.remaining, 42);
    },
  );

  testWidgets(
    'overview opens a provider detail and both tab directions render',
    (tester) async {
      final prefs = await preferences(
        const TrackerState(onboarded: true, sample: true),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [preferencesProvider.overrideWithValue(prefs)],
          child: const MainApp(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Anthropic Claude').first);
      await tester.pumpAndSettle();
      expect(find.text('Quota buckets'), findsOneWidget);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Analytics').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 65));
      expect(tester.getTopLeft(find.byType(AnalyticsPage)).dx, greaterThan(0));
      await tester.pumpAndSettle();
      expect(find.text('Remaining quota over time'), findsOneWidget);
      await tester.tap(find.text('Overview').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 65));
      expect(tester.getTopLeft(find.byType(OverviewPage)).dx, lessThan(0));
      await tester.pumpAndSettle();
      expect(find.text('QuotaLens'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('records a zero reading from provider management', (
    tester,
  ) async {
    final prefs = await preferences(const TrackerState(onboarded: true));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [preferencesProvider.overrideWithValue(prefs)],
        child: const MainApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Providers').last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Record').first);
    await tester.pumpAndSettle();
    final field = find.byType(TextFormField);
    await tester.enterText(field, '101');
    await tester.tap(find.text('Save reading'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a whole number from 0 to 100'), findsOneWidget);
    await tester.enterText(field, '0');
    await tester.tap(find.text('Save reading'));
    await tester.pumpAndSettle();
    final restored = TrackerState.decode(prefs.getString(Tracker.storageKey));
    expect(restored.readings.single.remaining, 0);
    expect(restored.readings.single.service, QuotaService.claude);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
