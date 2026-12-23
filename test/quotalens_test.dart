import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quotalens/combined_chart.dart';
import 'package:quotalens/design.dart';
import 'package:quotalens/main.dart';
import 'package:quotalens/provider_pages.dart';
import 'package:quotalens/quota.dart';
import 'package:quotalens/secondary_pages.dart';
import 'package:quotalens/trend.dart';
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
    expect([tabSlide(0, 3), tabSlide(3, 1), tabSlide(2, 2)], [1, -1, 0]);
  });

  testWidgets('pages slide side by side without fading', (tester) async {
    final prefs = await preferences(const TrackerState(onboarded: true));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [preferencesProvider.overrideWithValue(prefs)],
        child: const MainApp(),
      ),
    );
    await tester.pumpAndSettle();
    final width = tester.getSize(find.byType(MaterialApp)).width;
    Future<void> check(String tab, Type old, Type next, int side) async {
      await tester.tap(find.text(tab).last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      final from = tester.getTopLeft(find.byType(old)).dx;
      final to = tester.getTopLeft(find.byType(next)).dx;
      expect(to * side, greaterThan(0));
      expect(to - from, moreOrLessEquals(width * side, epsilon: 1));
      expect(
        find.ancestor(
          of: find.byType(next),
          matching: find.byType(FadeTransition),
        ),
        findsNothing,
      );
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.byType(next)).dx, 0);
    }

    await check('Settings', OverviewPage, SettingsPage, 1);
    await check('Overview', SettingsPage, OverviewPage, -1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('summary cards describe the real quota state', (tester) async {
    Future<void> show(int session, int weekly) async {
      final now = DateTime.now();
      QuotaReading reading(QuotaBucket bucket, int left, int hours) =>
          QuotaReading(
            QuotaService.claude,
            bucket,
            left,
            now,
            now.add(Duration(hours: hours, minutes: 1)),
          );
      final prefs = await preferences(
        TrackerState(
          onboarded: true,
          readings: [
            reading(QuotaBucket.session, session, 2),
            reading(QuotaBucket.weekly, weekly, 50),
          ],
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [preferencesProvider.overrideWithValue(prefs)],
          child: const MainApp(),
        ),
      );
      await tester.pumpAndSettle();
    }

    // Only the filter chip may say "Low Quota" while 80% is left.
    await show(100, 80);
    expect(find.text('Lowest Quota'), findsOneWidget);
    expect(find.text('Low Quota'), findsOneWidget);
    expect(find.text('Weekly left'), findsOneWidget);
    // The full session window resets sooner but gives nothing back.
    expect(find.text('Weekly · 80% left'), findsOneWidget);

    await show(60, 9);
    expect(find.text('Lowest Quota'), findsNothing);
    // Card, filter and provider badge agree.
    expect(find.text('Low Quota'), findsNWidgets(3));
    expect(find.text('Session · 60% left'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('combined chart lines can be switched and stay switched', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 2000);
    addTearDown(tester.view.reset);
    final semantics = tester.ensureSemantics();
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
    await tester.tap(find.text('Analytics').last);
    await tester.pumpAndSettle();
    List<ChartLine> lines() =>
        tester.widget<LineChart>(find.byType(LineChart)).lines;
    expect(lines().map((line) => line.dashed), [false, false, false]);
    final claude = lines().first.color;
    final chatgpt = lines()[1].color;

    await tester.tap(find.bySemanticsLabel(RegExp('^Claude Session line')));
    await tester.tap(find.bySemanticsLabel(RegExp('^Claude Weekly line')));
    await tester.pumpAndSettle();
    expect(lines().map((line) => line.dashed), [true, false, false]);
    expect([lines().first.color, lines()[1].color], [claude, chatgpt]);
    expect(
      TrackerState.decode(prefs.getString(Tracker.storageKey)).flippedLines,
      ['claude/manual:session', 'claude/manual:weekly'],
    );

    // Holding the left edge shows the oldest reading instead of the current one.
    final values = find.descendant(
      of: find.bySemanticsLabel(RegExp('^Claude Session line')),
      matching: find.byType(Text),
    );
    final current = tester.widget<Text>(values).data;
    final plot = tester.getRect(
      find
          .descendant(
            of: find.byType(LineChart),
            matching: find.byType(Listener),
          )
          .first,
    );
    final touch = await tester.startGesture(
      plot.centerLeft + const Offset(1, 0),
    );
    await tester.pump();
    expect(tester.widget<Text>(values).data, '96%');
    await touch.up();
    await tester.pump();
    expect(tester.widget<Text>(values).data, current);
    semantics.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('holding a combined chart value picks its line color', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 2000);
    addTearDown(tester.view.reset);
    final semantics = tester.ensureSemantics();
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
    await tester.tap(find.text('Analytics').last);
    await tester.pumpAndSettle();
    List<ChartLine> lines() =>
        tester.widget<LineChart>(find.byType(LineChart)).lines;
    final before = [for (final line in lines()) line.color];
    final green = tester.element(find.byType(LineChart)).series(5);
    Future<void> hold(String line) async {
      await tester.longPress(find.bySemanticsLabel(RegExp('^$line line')));
      await tester.pumpAndSettle();
    }

    // Closing the picker changes nothing.
    await hold('Claude Session');
    expect(find.text('Claude Session line color'), findsOneWidget);
    await tester.tapAt(const Offset(200, 20));
    await tester.pumpAndSettle();
    expect([for (final line in lines()) line.color], before);

    await hold('Claude Session');
    await tester.tap(find.text('Green'));
    await tester.pumpAndSettle();
    expect(
      [for (final line in lines()) line.color],
      [green, ...before.skip(1)],
    );

    // A hidden line shows up in its new color; the session line keeps its own.
    await hold('Claude Weekly');
    await tester.tap(find.text('Red'));
    await tester.pumpAndSettle();
    expect(lines().map((line) => line.dashed), [false, true, false, false]);
    expect(lines().first.color, green);
    final saved = TrackerState.decode(prefs.getString(Tracker.storageKey));
    expect(saved.lineColors, {
      'claude/manual:session': 5,
      'claude/manual:weekly': 7,
    });
    expect(saved.flippedLines, ['claude/manual:weekly']);
    semantics.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('charts zoom and drag with two fingers and open in a popup', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    // Short, so the page can scroll.
    tester.view.physicalSize = const Size(400, 800);
    addTearDown(tester.view.reset);
    final semantics = tester.ensureSemantics();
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
    await tester.tap(find.text('Analytics').last);
    await tester.pumpAndSettle();
    final chart = find.byType(LineChart);
    await tester.ensureVisible(chart);
    await tester.pumpAndSettle();
    Rect view() => tester.widget<LineChart>(chart.last).zoom!.value;
    final box = tester.getRect(chart);
    final middle = box.center;

    final one = await tester.startGesture(middle - const Offset(40, 40));
    final two = await tester.startGesture(middle + const Offset(40, 40));
    for (var i = 0; i < 10; i++) {
      await one.moveBy(const Offset(-4, 0));
      await two.moveBy(const Offset(4, 0));
      await tester.pump();
    }
    // Only the axis the fingers spread along zooms.
    expect(view().width, closeTo(.5, .01));
    expect(view().height, 1);
    for (var i = 0; i < 10; i++) {
      await one.moveBy(const Offset(0, -4));
      await two.moveBy(const Offset(0, 4));
      await tester.pump();
    }
    expect(view().height, closeTo(.5, .01));
    final zoomed = view();
    for (var i = 0; i < 10; i++) {
      await one.moveBy(const Offset(3, 3));
      await two.moveBy(const Offset(3, 3));
      await tester.pump();
    }
    // Dragging moves the view without zooming or scrolling the page.
    expect(view().left, lessThan(zoomed.left - .02));
    expect(view().top, lessThan(zoomed.top - .02));
    expect(view().width, closeTo(zoomed.width, .001));
    await one.up();
    await two.up();
    await tester.pumpAndSettle();
    expect(tester.getRect(chart), box);

    await tester.ensureVisible(find.byTooltip('Reset zoom'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Reset zoom'));
    await tester.pumpAndSettle();
    expect(view(), ChartZoom.full);
    expect(find.byTooltip('Reset zoom'), findsNothing);

    // One finger still scrolls the page.
    final top = tester.getRect(chart).top;
    await tester.drag(chart, const Offset(0, -80));
    await tester.pumpAndSettle();
    expect(tester.getRect(chart).top, lessThan(top));

    final expand = find.descendant(
      of: find.byType(CombinedChart),
      matching: find.byTooltip('Expand chart'),
    );
    await tester.ensureVisible(expand);
    await tester.pumpAndSettle();
    await tester.tap(expand);
    await tester.pumpAndSettle();
    expect(tester.getSize(chart.last).height, greaterThan(box.height * 1.5));
    final lines = tester.widget<LineChart>(chart.last).lines.length;
    final toggle = find.bySemanticsLabel(RegExp('^Claude Session line')).last;
    await tester.ensureVisible(toggle);
    await tester.pumpAndSettle();
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(tester.widget<LineChart>(chart.last).lines.length, lines - 1);
    // The colour picker opens over the popup and brings the line back.
    await tester.longPress(toggle);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Green'));
    await tester.pumpAndSettle();
    expect(tester.widget<LineChart>(chart.last).lines.length, lines);
    expect(
      tester.widget<LineChart>(chart.last).lines.first.color,
      tester.element(chart.last).series(5),
    );
    await tester.ensureVisible(find.byTooltip('Close chart'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Close chart'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    semantics.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  group('depletion estimate', () {
    final now = DateTime.now();
    // Readings an hour apart, the last one now.
    List<QuotaReading> falling(List<int> values, {Duration? reset}) => [
      for (final (index, value) in values.indexed)
        QuotaReading(
          QuotaService.claude,
          QuotaBucket.session,
          value,
          now.subtract(Duration(hours: values.length - 1 - index)),
          reset == null ? null : now.add(reset),
        ),
    ];

    test('follows the whole drop since the last reset', () {
      expect(
        estimateEmpty(falling([20, 80, 60, 40, 40]), now),
        now.add(const Duration(hours: 3)),
      );
      expect(estimateEmpty(falling([40, 40]), now), isNull);
      expect(estimateEmpty(falling([40, 90]), now), isNull);
      expect(estimateEmpty(falling([40, 0]), now), isNull);
      expect(estimateEmpty(falling([40]), now), isNull);
      expect(estimateEmpty([], now), isNull);
      expect(
        estimateEmpty(falling([60, 40], reset: Duration.zero), now),
        isNull,
      );
      expect(
        estimateEmpty(falling([60, 40]), now.add(const Duration(days: 1))),
        isNull,
      );
    });

    testWidgets('shows beside the last reading and can be off', (tester) async {
      Future<void> show(Duration reset, {bool on = true}) => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TrendPanel(
              title: 'Quota',
              subtitle: 'Session',
              readings: falling([80, 40], reset: reset),
              showForecast: on,
            ),
          ),
        ),
      );
      await show(const Duration(hours: 4));
      expect(find.textContaining('Est. 0% in'), findsOneWidget);
      await show(const Duration(minutes: 30));
      expect(find.text('Resets before 0%'), findsOneWidget);
      await show(const Duration(hours: 4), on: false);
      expect(find.textContaining('0% in'), findsNothing);
    });
  });

  test('display choices survive a restart and old data gets defaults', () {
    const chosen = TrackerState(
      overviewChart: OverviewChart.doubleRing,
      sessionColor: 6,
      weeklyColor: 2,
      titleWeight: 700,
      showForecast: false,
      showRingTrack: false,
    );
    final restored = TrackerState.decode(chosen.encode());
    expect(restored.overviewChart, OverviewChart.doubleRing);
    expect((restored.sessionColor, restored.weeklyColor), (6, 2));
    expect(restored.titleWeight, 700);
    expect(restored.showForecast, isFalse);
    expect(restored.showRingTrack, isFalse);
    final old = TrackerState.decode('{"onboarded":true}');
    expect((old.overviewChart, old.titleWeight), (OverviewChart.bars, 800));
    expect((old.sessionColor, old.weeklyColor), (0, 1));
    expect(old.showForecast, isTrue);
    expect(old.showRingTrack, isTrue);
    expect(
      quotaTheme(Brightness.light, 0, 700).textTheme.headlineSmall?.fontWeight,
      FontWeight.w700,
    );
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
      Rect panel(Finder child) => tester.getRect(
        find.ancestor(of: child, matching: find.byType(Panel)).first,
      );
      // The whole card grows into the detail card, and shrinks on the way back.
      final card = panel(find.text('Anthropic Claude'));
      await tester.tap(find.text('Anthropic Claude').first);
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final flying = panel(find.byType(QuotaRing));
      await tester.pumpAndSettle();
      final detail = panel(find.byType(QuotaRing));
      expect([flying.left, flying.width], [card.left, card.width]);
      expect(flying.top, inExclusiveRange(detail.top, card.top));
      expect(find.text('Quota buckets'), findsOneWidget);
      await tester.tap(find.byTooltip('Back'));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        panel(find.byType(QuotaRing)).top,
        inExclusiveRange(detail.top, card.top),
      );
      await tester.pumpAndSettle();
      expect(panel(find.text('Anthropic Claude')), card);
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
