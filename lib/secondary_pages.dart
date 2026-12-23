import 'package:flutter/material.dart' hide Badge;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'accounts.dart';
import 'combined_chart.dart';
import 'design.dart';
import 'platform.dart';
import 'provider_pages.dart';
import 'quota.dart';
import 'trend.dart';
import 'sync/model.dart';
import 'sync/notices.dart';
import 'sync/web.dart';

class OnboardingPage extends ConsumerStatefulWidget {
  const OnboardingPage({super.key});
  @override
  ConsumerState<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends ConsumerState<OnboardingPage> {
  final selected = <QuotaService>{...QuotaService.values};
  bool saving = false;

  Future<void> finish({required bool sample}) async {
    setState(() => saving = true);
    final state = ref.read(trackerProvider);
    try {
      await ref
          .read(trackerProvider.notifier)
          .update(
            state.copyWith(
              onboarded: true,
              sample: sample,
              services: sample && selected.isEmpty
                  ? QuotaService.values
                  : selected.toList(),
            ),
          );
      if (mounted) context.go(sample ? '/overview' : '/providers');
    } on StateError {
      if (mounted) {
        setState(() => saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save setup. Try again.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Row(
              children: [
                const ApertureMark(),
                const SizedBox(width: 8),
                for (var index = 0; index < 3; index++)
                  Container(
                    margin: const EdgeInsets.only(right: 4),
                    width: 24,
                    height: 6,
                    decoration: BoxDecoration(
                      color: index < 2
                          ? context.colors.primary
                          : context.colors.outlineVariant,
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                const Spacer(),
                TextButton(
                  style: flushButton.copyWith(alignment: Alignment.centerRight),
                  onPressed: saving ? null : () => finish(sample: false),
                  child: const Text('Skip'),
                ),
              ],
            ),
          ),
          Expanded(
            child: PageList(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Connect your AI stack',
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Track session windows, weekly caps, and reset timers across your AI subscriptions.',
                      style: Theme.of(context).textTheme.bodyMedium
                          ?.copyWith(color: context.colors.onSurfaceVariant),
                    ),
                  ],
                ),
                Panel(
                  color: context.colors.surfaceContainerLow,
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    children: [
                      const Row(
                        children: [
                          Expanded(child: Text('Unified glance')),
                          Badge('Sample Data'),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          for (final (index, service)
                              in QuotaService.values.indexed) ...[
                            if (index != 0) const SizedBox(width: 6),
                            Expanded(
                              child: Panel(
                                padding: const EdgeInsets.all(8),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      service.short,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall,
                                    ),
                                    Text(
                                      '${[12, 35, 72][index]}%',
                                      style: mono(
                                        context,
                                        size: 15,
                                        color: context
                                            .tone(
                                              quotaTone([12, 35, 72][index]),
                                            )
                                            .$1,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Choose initial providers',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    Panel(
                      padding: EdgeInsets.zero,
                      child: Column(
                        children: [
                          for (final (index, service)
                              in QuotaService.values.indexed) ...[
                            if (index > 0) const Divider(),
                            ListTile(
                              leading: ProviderLogo(service, size: 28),
                              title: Text(
                                service.label,
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              subtitle: Text(
                                webHosts.containsKey(service)
                                    ? 'Sign in on this phone'
                                    : 'Connect a server or record by hand',
                              ),
                              selected: selected.contains(service),
                              selectedColor: context.colors.onSurfaceVariant,
                              trailing: selected.contains(service)
                                  ? CircleAvatar(
                                      radius: 11,
                                      backgroundColor: context.colors.primary,
                                      child: const DesignIcon(
                                        'check',
                                        Icons.check_circle,
                                      ),
                                    )
                                  : Icon(
                                      Icons.radio_button_unchecked,
                                      size: 20,
                                      color: context.colors.outlineVariant,
                                    ),
                              onTap: () => setState(() {
                                if (!selected.remove(service)) {
                                  selected.add(service);
                                }
                              }),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
                Row(
                  children: [
                    const DesignIcon(
                      'shield',
                      Icons.verified_user_outlined,
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Readings stay on your phone. You sign in on your provider’s own website, and QuotaLens never sees your password.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextButton(
                  onPressed: saving ? null : () => finish(sample: true),
                  child: const Text('Explore sample data'),
                ),
                FilledButton.icon(
                  onPressed: saving || selected.isEmpty
                      ? null
                      : () => finish(sample: false),
                  iconAlignment: IconAlignment.end,
                  icon: const DesignIcon('next', Icons.arrow_forward, size: 18),
                  label: Text(
                    'Track ${selected.length} ${selected.length == 1 ? 'provider' : 'providers'}',
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

Future<void> chooseExport(BuildContext context, TrackerState state) async {
  final csv = await showQuotaSheet<bool>(
    context,
    (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.table_chart_outlined),
            title: const Text('Export as CSV'),
            onTap: () => Navigator.pop(context, true),
          ),
          ListTile(
            leading: const Icon(Icons.data_object),
            title: const Text('Export as JSON'),
            onTap: () => Navigator.pop(context, false),
          ),
        ],
      ),
    ),
  );
  if (csv == null) return;
  try {
    await exportReadings(state, csv);
  } on Exception {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not export readings.')),
      );
    }
  }
}

class AnalyticsPage extends ConsumerStatefulWidget {
  const AnalyticsPage({super.key});
  @override
  ConsumerState<AnalyticsPage> createState() => _AnalyticsPageState();
}

class _AnalyticsPageState extends ConsumerState<AnalyticsPage> {
  String? accountKey;
  QuotaBucket bucket = QuotaBucket.session;
  int range = 1;
  String? bucketId;
  DateTimeRange? custom;

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(trackerViewProvider);
    final now = watchClock(ref);
    final accounts = state.accounts.isEmpty
        ? [
            for (final service in QuotaService.values)
              (service: service, id: null),
          ]
        : state.accounts;
    final active =
        accounts.where((item) => item.key == accountKey).firstOrNull ??
        accounts.first;
    final buckets = state
        .newestBuckets(active)
        .values
        .where((item) => item.kind == QuotaKind.subscription)
        .toList();
    final selected =
        buckets.where((item) => item.bucketId == bucketId).firstOrNull ??
        buckets.firstOrNull;
    final history = state.accountHistory(active, now).toList();
    final start = range == 4
        ? custom!.start
        : now.subtract(Duration(days: [1, 7, 30, 90][range]));
    final end = range == 4
        ? DateTime(custom!.end.year, custom!.end.month, custom!.end.day + 1)
        : now;
    final visibleHistory = selected == null
        ? history
        : [
            for (final snapshot in state.accountSnapshots(active))
              if (snapshot.bucketId == selected.bucketId && !snapshot.disabled)
                if (snapshot.remainingPercent case final percent?)
                  QuotaReading(
                    active.service,
                    bucket,
                    percent.round(),
                    snapshot.capturedAt,
                    snapshot.resetsAt,
                  ),
          ];
    final points =
        visibleHistory
            .where(
              (reading) =>
                  reading.bucket == bucket &&
                  !reading.recordedAt.isBefore(start) &&
                  reading.recordedAt.isBefore(end),
            )
            .toList()
          ..sort((a, b) => a.recordedAt.compareTo(b.recordedAt));
    final weekly = currentPercent(
      state.latest(active, QuotaBucket.weekly, now),
      now,
    );
    final resets = <DateTime>{
      for (final item in points)
        if (item.resetsAt?.isBefore(now) == true) item.resetsAt!,
    }.toList()..sort();
    if (selected != null) {
      final series =
          state
              .accountSnapshots(active)
              .where((item) => item.bucketId == selected.bucketId)
              .toList()
            ..sort((a, b) => a.capturedAt.compareTo(b.capturedAt));
      resets
        ..clear()
        ..addAll([
          for (var i = 1; i < series.length; i++)
            if (!series[i].capturedAt.isBefore(start) &&
                series[i].capturedAt.isBefore(end) &&
                confirmsReset(series[i - 1], series[i]))
              series[i - 1].resetsAt!,
        ]);
    }
    final activity = List<int>.filled(24, 0);
    for (var i = 1; i < points.length; i++) {
      final previous = points[i - 1];
      final next = points[i];
      if (previous.remaining > next.remaining &&
          previous.resetsAt?.isBefore(next.recordedAt) != true) {
        activity[next.recordedAt.toLocal().hour] +=
            previous.remaining - next.remaining;
      }
    }
    final peak = activity.reduce((a, b) => a > b ? a : b);
    CombinedChart combined(
      TrackerState state, {
      VoidCallback? onExpand,
      double height = 160,
    }) => CombinedChart(
      // A new range starts unzoomed.
      key: ValueKey((range, custom)),
      state: state,
      accounts: accounts,
      now: now,
      start: start,
      end: end,
      height: height,
      onExpand: onExpand,
      onToggle: (line) {
        // Read now, so two quick taps both count.
        final current = ref.read(trackerProvider);
        final flipped = [...current.flippedLines];
        if (!flipped.remove(line)) flipped.add(line);
        ref
            .read(trackerProvider.notifier)
            .update(current.copyWith(flippedLines: flipped));
      },
      onColor: (line, slot) {
        final current = ref.read(trackerProvider);
        ref
            .read(trackerProvider.notifier)
            .update(
              current.copyWith(lineColors: {...current.lineColors, line: slot}),
            );
      },
    );
    return Column(
      children: [
        QuotaHeader(
          'Analytics',
          'Per-provider quota history',
          sample: state.sample,
          actions: [
            RoundAction(
              Icons.swap_horiz,
              'View activity',
              () => context.push('/activity'),
              asset: 'compare',
            ),
            RoundAction(
              Icons.ios_share_outlined,
              'Export readings',
              () => chooseExport(context, state),
              asset: 'share',
            ),
          ],
        ),
        Expanded(
          child: PageList(
            storageKey: 'analytics',
            children: [
              Row(
                children: [
                  Expanded(
                    flex: 25,
                    child: PickerPill(
                      active.service.short,
                      label: 'Account',
                      leading: ProviderLogo(active.service, size: 18),
                      onPressed: () async {
                        final index = await pickOption(
                          context,
                          title: 'Account',
                          options: [
                            for (final item in accounts)
                              state.accountTitle(item),
                          ],
                          selected: accounts.indexOf(active),
                          leading: (index) =>
                              ProviderLogo(accounts[index].service),
                        );
                        if (index == null || !mounted) return;
                        setState(() {
                          accountKey = accounts[index].key;
                          bucketId = null;
                        });
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 21,
                    child: PickerPill(
                      (selected?.label ?? bucket.label).replaceAll(
                        ' window',
                        '',
                      ),
                      label: 'Quota window',
                      leading: Icon(
                        Icons.schedule,
                        size: 16,
                        color: context.tone(Tone.reset).$1,
                      ),
                      onPressed: () async {
                        final index = await pickOption(
                          context,
                          title: 'Quota window',
                          options: [
                            if (selected == null)
                              for (final item in QuotaBucket.values) item.label
                            else
                              for (final item in buckets) item.label,
                          ],
                          selected: selected == null
                              ? bucket.index
                              : buckets.indexOf(selected),
                        );
                        if (index == null || !mounted) return;
                        setState(() {
                          if (selected == null) {
                            bucket = QuotaBucket.values[index];
                          } else {
                            bucketId = buckets[index].bucketId;
                          }
                        });
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 16,
                    child: PickerPill(
                      const ['24h', '7d', '30d', '90d', 'Custom'][range],
                      label: 'Time range',
                      leading: Icon(
                        Icons.date_range,
                        size: 16,
                        color: context.series(6),
                      ),
                      onPressed: () async {
                        final index = await pickOption(
                          context,
                          title: 'Time range',
                          options: const [
                            'Last 24 hours',
                            'Last 7 days',
                            'Last 30 days',
                            'Last 90 days',
                            'Custom range',
                          ],
                          selected: range,
                        );
                        if (index == null || !context.mounted) return;
                        final dates = index == 4
                            ? await showDateRangePicker(
                                context: context,
                                firstDate: DateTime(2020),
                                lastDate: now,
                                initialDateRange: custom,
                              )
                            : custom;
                        if (!mounted || (index == 4 && dates == null)) return;
                        setState(() {
                          range = index;
                          custom = dates;
                        });
                      },
                    ),
                  ),
                ],
              ),
              if (selected != null && selected.remainingPercent == null)
                Panel(child: SnapshotTile(selected, now))
              else
                TrendPanel(
                  key: ValueKey((
                    active.key,
                    selected?.bucketId ?? bucket,
                    range,
                    custom,
                  )),
                  title: 'Remaining quota over time',
                  subtitle:
                      '${state.accountTitle(active)} · ${selected?.label ?? bucket.label} quota',
                  readings: points,
                  showForecast: state.showForecast,
                ),
              combined(
                state,
                onExpand: () => showChartPopup(
                  context,
                  .45,
                  // Watches the state itself, so its switches work.
                  (context, height) => Consumer(
                    builder: (context, ref, _) => combined(
                      ref.watch(trackerViewProvider),
                      height: height,
                    ),
                  ),
                ),
              ),
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Quota comparison',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text(
                      '% remaining per account',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    for (final item in accounts) ...[
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          ProviderLogo(item.service, size: 18),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              state.accountTitle(item),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      QuotaMetric(
                        state
                                .latest(item, QuotaBucket.session, now)
                                ?.displayLabel ??
                            'Session',
                        state.latest(item, QuotaBucket.session, now),
                        now,
                      ),
                      const SizedBox(height: 4),
                      QuotaMetric(
                        'Weekly',
                        state.latest(item, QuotaBucket.weekly, now),
                        now,
                      ),
                    ],
                  ],
                ),
              ),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: Panel(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Used vs left',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 12),
                            Center(
                              child: QuotaRing(
                                weekly,
                                size: 72,
                                color: context.colors.primaryContainer,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Center(
                              child: Text(
                                '${active.service.short} weekly',
                                textAlign: TextAlign.center,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Panel(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Peak hours',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 15),
                            for (var row = 0; row < 4; row++)
                              Row(
                                children: [
                                  for (final (hour, value)
                                      in activity.indexed.skip(row * 6).take(6))
                                    Expanded(
                                      child: Tooltip(
                                        message:
                                            '${hour.toString().padLeft(2, '0')}:00 · $value percentage points',
                                        child: Container(
                                          margin: const EdgeInsets.all(1.5),
                                          height: 12,
                                          decoration: BoxDecoration(
                                            color: peak == 0 || value == 0
                                                ? context
                                                      .colors
                                                      .surfaceContainer
                                                : Color.lerp(
                                                    context
                                                        .colors
                                                        .secondaryContainer,
                                                    context.colors.primary,
                                                    value / peak,
                                                  ),
                                            borderRadius: BorderRadius.circular(
                                              12,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            const SizedBox(height: 8),
                            Text(
                              peak == 0
                                  ? 'No depletion recorded'
                                  : 'Peak: ${activity.indexOf(peak).toString().padLeft(2, '0')}:00',
                              style: mono(context),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Depletion & reset steps',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        Badge(
                          '${resets.length} ${selected == null ? 'elapsed' : 'confirmed'}',
                          tone: Tone.reset,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    if (resets.isEmpty)
                      const Text(
                        'No reset windows elapsed in the recorded history.',
                      ),
                    for (final reset in resets.reversed.take(4))
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          Icons.autorenew,
                          color: context.tone(Tone.reset).$1,
                        ),
                        title: Text(
                          MaterialLocalizations.of(context)
                              .formatMediumDate(reset.toLocal()),
                        ),
                        trailing: Text(
                          TimeOfDay.fromDateTime(reset.toLocal())
                              .format(context),
                          style: mono(context),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(trackerViewProvider);
    final tracker = ref.read(trackerProvider.notifier);
    final now = watchClock(ref);
    final preview =
        state.accounts.firstOrNull ?? (service: QuotaService.claude, id: null);
    return Column(
      children: [
        QuotaHeader(
          'Settings',
          'On-device quota tracking',
          sample: state.sample,
        ),
        Expanded(
          child: PageList(
            storageKey: 'settings',
            children: [
              Panel(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Live card preview · ${state.compact ? 'Compact' : 'Comfortable'}',
                          ),
                        ),
                        Badge(
                          ['Terracotta', 'Teal', 'Slate blue'][state.accent],
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    // The dashboard itself: its background, then a card.
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Theme.of(context).scaffoldBackgroundColor,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: context.colors.outlineVariant,
                        ),
                      ),
                      child: Panel(
                        padding: EdgeInsets.all(state.compact ? 12 : 16),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                ProviderLogo(preview.service),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    preview.service.label,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            QuotaChart(preview, state, now),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Appearance',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 12),
                    const Text('Theme mode'),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<ThemeMode>(
                        segments: const [
                          ButtonSegment(
                            value: ThemeMode.light,
                            label: Text('Light'),
                          ),
                          ButtonSegment(
                            value: ThemeMode.dark,
                            label: Text('Dark'),
                          ),
                          ButtonSegment(
                            value: ThemeMode.system,
                            label: Text('System'),
                          ),
                        ],
                        showSelectedIcon: false,
                        style: SegmentedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                        ),
                        selected: {state.theme},
                        onSelectionChanged: (mode) =>
                            tracker.update(state.copyWith(theme: mode.single)),
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Divider(),
                    Row(
                      children: [
                        const Expanded(
                          child: ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text('Accent color'),
                          ),
                        ),
                        for (final (index, color) in accents.indexed)
                          IconButton(
                            tooltip: [
                              'Terracotta',
                              'Teal',
                              'Slate blue',
                            ][index],
                            onPressed: () =>
                                tracker.update(state.copyWith(accent: index)),
                            icon: CircleAvatar(
                              radius: 15,
                              backgroundColor: color,
                              child: state.accent == index
                                  ? const Icon(
                                      Icons.check,
                                      size: 18,
                                      color: Colors.white,
                                    )
                                  : null,
                            ),
                          ),
                      ],
                    ),
                    const Divider(),
                    _ChoiceTile(
                      title: 'Overview chart',
                      values: {
                        for (final item in OverviewChart.values) item.index,
                      },
                      current: state.overviewChart.index,
                      label: (value) => OverviewChart.values[value].label,
                      onChanged: (value) => tracker.update(
                        state.copyWith(
                          overviewChart: OverviewChart.values[value],
                        ),
                      ),
                    ),
                    if (state.overviewChart == OverviewChart.doubleRing)
                      for (final (title, current, change) in [
                        (
                          '5-hour ring color',
                          state.sessionColor,
                          (int value) => state.copyWith(sessionColor: value),
                        ),
                        (
                          'Weekly ring color',
                          state.weeklyColor,
                          (int value) => state.copyWith(weeklyColor: value),
                        ),
                      ]) ...[
                        const Divider(),
                        _ChoiceTile(
                          title: title,
                          values: {
                            for (var i = 0; i < seriesNames.length; i++) i,
                          },
                          current: current,
                          label: (value) => seriesNames[value],
                          swatch: context.series,
                          onChanged: (value) => tracker.update(change(value)),
                        ),
                      ],
                    const Divider(),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Ring track'),
                      subtitle: const Text(
                        'Show the unfilled part of each ring',
                      ),
                      value: state.showRingTrack,
                      onChanged: (value) =>
                          tracker.update(state.copyWith(showRingTrack: value)),
                    ),
                    const Divider(),
                    _ChoiceTile(
                      title: 'Page title weight',
                      values: const {600, 700, 800},
                      current: state.titleWeight,
                      label: (value) => switch (value) {
                        600 => 'Semi-bold',
                        700 => 'Bold',
                        _ => 'Extra bold',
                      },
                      onChanged: (value) =>
                          tracker.update(state.copyWith(titleWeight: value)),
                    ),
                    const Divider(),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Depletion estimate'),
                      subtitle: const Text(
                        'Show when a line chart is heading for 0%',
                      ),
                      value: state.showForecast,
                      onChanged: (value) =>
                          tracker.update(state.copyWith(showForecast: value)),
                    ),
                    const Divider(),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Compact dashboard'),
                      subtitle: Text(
                        state.compact
                            ? '12dp card padding'
                            : '16dp card padding',
                      ),
                      value: state.compact,
                      onChanged: (value) =>
                          tracker.update(state.copyWith(compact: value)),
                    ),
                  ],
                ),
              ),
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Tracking & widgets',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Accounts'),
                      subtitle: Text(
                        state.connected
                            ? '${state.web.accounts.length} connected'
                            : 'Connect your providers',
                      ),
                      trailing: const Icon(Icons.account_circle_outlined),
                      onTap: () => context.go('/providers'),
                    ),
                    const Divider(),
                    _ChoiceTile(
                      title: 'Background refresh',
                      values: const {15, 30, 60, 240},
                      current: state.backgroundMinutes,
                      label: (value) => value < 60
                          ? 'Every $value min'
                          : 'Every ${value ~/ 60} h',
                      onChanged: (value) => tracker.update(
                        state.copyWith(backgroundMinutes: value),
                      ),
                    ),
                    const Divider(),
                    _ChoiceTile(
                      title: 'Keep history',
                      values: const {90, 180, 365, 730},
                      current: state.retentionDays,
                      label: (value) => '$value days',
                      onChanged: (value) =>
                          tracker.update(state.copyWith(retentionDays: value)),
                    ),
                    const Divider(),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Sample data'),
                      subtitle: const Text(
                        'Preview the app with example readings',
                      ),
                      value: state.sample,
                      onChanged: (value) =>
                          tracker.update(state.copyWith(sample: value)),
                    ),
                    const Divider(),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Home-screen widgets'),
                      subtitle: const Text('Strip, small, medium and large'),
                      trailing: const DesignIcon(
                        'widgets',
                        Icons.widgets_outlined,
                        size: 24,
                      ),
                      onTap: () => context.push('/widgets'),
                    ),
                    const Divider(),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Alerts & rules'),
                      trailing: const Icon(Icons.notifications_none),
                      onTap: () => context.push('/alerts'),
                    ),
                    const Divider(),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Android quota notifications'),
                      subtitle: const Text(
                        'Use enabled quota rules and sign-in alerts',
                      ),
                      value: state.pushNotifications,
                      onChanged: (value) async {
                        await tracker.update(
                          state.copyWith(pushNotifications: value),
                        );
                        if (value) await requestQuotaNotifications();
                      },
                    ),
                    const Divider(),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Activity & usage logs'),
                      trailing: const Icon(Icons.history),
                      onTap: () => context.push('/activity'),
                    ),
                    const Divider(),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Export readings'),
                      subtitle: const Text('JSON or CSV'),
                      trailing: const DesignIcon(
                        'download',
                        Icons.file_download_outlined,
                        size: 24,
                      ),
                      onTap: () => chooseExport(context, state),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ChoiceTile extends StatelessWidget {
  const _ChoiceTile({
    required this.title,
    required this.values,
    required this.current,
    required this.label,
    required this.onChanged,
    this.swatch,
  });
  final String title;
  final Set<int> values;
  final int current;
  final String Function(int value) label;
  final ValueChanged<int> onChanged;

  /// The colour a value stands for, when the choice is a colour.
  final Color Function(int value)? swatch;

  Widget _dot(int value) =>
      CircleAvatar(radius: 10, backgroundColor: swatch!(value));

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(title),
    subtitle: Text(label(current)),
    trailing: swatch == null
        ? const Icon(Icons.expand_more)
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _dot(current),
              const SizedBox(width: 8),
              const Icon(Icons.expand_more),
            ],
          ),
    onTap: () async {
      final options = {...values, current}.toList()..sort();
      final index = await pickOption(
        context,
        title: title,
        options: options.map(label).toList(),
        selected: options.indexOf(current),
        leading: swatch == null ? null : (index) => _dot(options[index]),
      );
      if (index != null) onChanged(options[index]);
    },
  );
}

class _Subpage extends StatelessWidget {
  const _Subpage(
    this.title,
    this.subtitle,
    this.children, {
    this.sample = false,
    this.actions = const [],
  });
  final String title, subtitle;
  final List<Widget> children;
  final bool sample;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Column(
        children: [
          QuotaHeader(
            title,
            subtitle,
            sample: sample,
            actions: actions,
            leading: RoundAction(Icons.arrow_back, 'Back', () {
              if (context.canPop()) {
                context.pop();
              } else {
                context.go('/overview');
              }
            }, asset: 'back'),
          ),
          Expanded(child: PageList(children: children)),
        ],
      ),
    ),
  );
}

class WidgetGalleryPage extends ConsumerWidget {
  const WidgetGalleryPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(trackerViewProvider);
    final now = watchClock(ref);
    final accounts = state.launcherAccounts;
    final first =
        accounts.firstOrNull ?? (service: QuotaService.claude, id: null);
    String reset(QuotaAccount account) {
      final time = state.latest(account, QuotaBucket.session, now)?.resetsAt;
      return time == null ? 'No reset time' : countdown(time, now);
    }

    int? session(QuotaAccount account) =>
        currentPercent(state.latest(account, QuotaBucket.session, now), now);
    Future<void> add(String size) async {
      if (!await pinWidget(size) && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Add QuotaLens from your launcher’s widget picker.'),
          ),
        );
      }
    }

    return _Subpage(
      'Widget Gallery',
      context.dark ? 'Dark Mode' : 'Light Mode',
      [
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Accounts on widgets',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Text(
                'Add several small widgets to show one account on each, in this order.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (final item in state.accounts)
                    FilterChip(
                      avatar: ProviderLogo(item.service, size: 18),
                      label: Text(
                        state.accountTitle(item),
                        overflow: TextOverflow.ellipsis,
                      ),
                      showCheckmark: false,
                      selected: accounts.contains(item),
                      onSelected: (enabled) {
                        final chosen = [
                          for (final other in state.accounts)
                            if (other == item
                                ? enabled
                                : accounts.contains(other))
                              other.key,
                        ];
                        if (chosen.isNotEmpty) {
                          ref
                              .read(trackerProvider.notifier)
                              .update(state.copyWith(widgetAccounts: chosen));
                        }
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Widget theme',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              Text(
                'Auto follows your phone’s dark mode.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              SegmentedButton<ThemeMode>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: ThemeMode.system, label: Text('Auto')),
                  ButtonSegment(value: ThemeMode.light, label: Text('Light')),
                  ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
                ],
                selected: {state.widgetTheme},
                onSelectionChanged: (mode) => ref
                    .read(trackerProvider.notifier)
                    .update(state.copyWith(widgetTheme: mode.single)),
              ),
            ],
          ),
        ),
        _WidgetPreview(
          'Strip · 4×1',
          onAdd: () => add('strip'),
          child: Row(
            children: [
              for (final item in accounts.take(3))
                Expanded(
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      ProviderLogo(item.service, size: 20),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          session(item) == null ? '—' : '${session(item)}%',
                          maxLines: 1,
                          style: mono(
                            context,
                            size: 15,
                            bold: true,
                            color: context.tone(quotaTone(session(item))).$1,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        _WidgetPreview(
          'Small · 2×2',
          onAdd: () => add('small'),
          child: Center(
            child: Column(
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ProviderLogo(first.service, size: 18),
                    const SizedBox(width: 6),
                    Text(
                      first.service.short,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                QuotaRing(session(first), size: 72),
                const SizedBox(height: 10),
                Text(
                  reset(first),
                  style: mono(context, color: context.tone(Tone.reset).$1),
                ),
              ],
            ),
          ),
        ),
        _WidgetPreview(
          'Medium · 4×2',
          onAdd: () => add('medium'),
          child: Column(
            children: [
              for (final item in accounts.take(3)) ...[
                if (item != accounts.first) const SizedBox(height: 10),
                Row(
                  children: [
                    ProviderLogo(item.service, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: QuotaMetric(
                        state.accountTitle(item),
                        state.latest(item, QuotaBucket.session, now),
                        now,
                        compact: true,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        _WidgetPreview(
          'Large · 4×4',
          onAdd: () => add('large'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final item in accounts.take(4)) ...[
                if (item != accounts.first) const SizedBox(height: 12),
                Row(
                  children: [
                    ProviderLogo(item.service, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        state.accountTitle(item),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      reset(item),
                      style: mono(context, color: context.tone(Tone.reset).$1),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    for (final bucket in QuotaBucket.values) ...[
                      if (bucket == QuotaBucket.weekly)
                        const SizedBox(width: 12),
                      Expanded(
                        child: QuotaMetric(
                          bucket.label,
                          state.latest(item, bucket, now),
                          now,
                          compact: true,
                        ),
                      ),
                    ],
                  ],
                ),
              ],
              const SizedBox(height: 10),
              Text(
                'Shows a session trend when there is room.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ],
      sample: state.sample,
    );
  }
}

class _WidgetPreview extends StatelessWidget {
  const _WidgetPreview(this.title, {required this.child, required this.onAdd});
  final String title;
  final Widget child;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Expanded(
            child: Text(title, style: Theme.of(context).textTheme.bodySmall),
          ),
          TextButton(
            style: flushButton,
            onPressed: onAdd,
            child: const Text('Add to home'),
          ),
        ],
      ),
      Panel(onTap: onAdd, child: child),
    ],
  );
}

class ActivityPage extends ConsumerStatefulWidget {
  const ActivityPage({super.key});
  @override
  ConsumerState<ActivityPage> createState() => _ActivityPageState();
}

class _ActivityPageState extends ConsumerState<ActivityPage> {
  int filter = 0;
  @override
  Widget build(BuildContext context) {
    final state = ref.watch(trackerViewProvider);
    final now = watchClock(ref);
    final history = state.history(now).toList()
      ..sort((a, b) => b.recordedAt.compareTo(a.recordedAt));
    final readings = history.where(
      (reading) =>
          filter == 0 ||
          (filter == 1 ? reading.remaining < 20 : reading.resetsAt != null),
    );
    final groups = <DateTime, List<QuotaReading>>{};
    for (final reading in readings) {
      final timestamp = filter == 2 ? reading.resetsAt! : reading.recordedAt;
      groups
          .putIfAbsent(DateUtils.dateOnly(timestamp.toLocal()), () => [])
          .add(reading);
    }
    final days = groups.keys.toList()..sort((a, b) => b.compareTo(a));
    final elapsed = {
      for (final reading in history)
        if (reading.resetsAt?.isBefore(now) == true)
          (reading.account, reading.bucket, reading.resetsAt),
    };
    return _Subpage(
      'Activity',
      '${history.length} snapshots · Local history',
      [
        Row(
          children: [
            Expanded(
              child: Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Readings logged'),
                    Text(
                      '${history.length}',
                      style: mono(
                        context,
                        size: 26,
                        bold: true,
                        color: context.colors.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Resets elapsed'),
                    Text(
                      '${elapsed.length}',
                      style: mono(
                        context,
                        size: 26,
                        bold: true,
                        color: context.colors.onSurface,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        Filters(
          options: const ['All events', 'Low quota', 'Resets'],
          selected: filter,
          onSelected: (value) => setState(() => filter = value),
        ),
        if (groups.isEmpty) const Panel(child: Text('No events to show.')),
        for (final day in days) ...[
          Text(
            DateUtils.isSameDay(day, now)
                ? 'Today'
                : MaterialLocalizations.of(context).formatMediumDate(day),
            style: Theme.of(context).textTheme.titleLarge,
          ),
          Panel(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final (index, reading) in groups[day]!.indexed) ...[
                  if (index > 0) const Divider(),
                  ListTile(
                    leading: Icon(
                      filter == 2
                          ? Icons.autorenew
                          : statusIcon(quotaTone(reading.remaining)),
                      color: context
                          .tone(
                            filter == 2
                                ? Tone.reset
                                : quotaTone(reading.remaining),
                          )
                          .$1,
                    ),
                    title: Text(
                      '${state.accountTitle(reading.account)} · ${reading.bucket.label}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      filter == 2
                          ? countdown(reading.resetsAt!, now)
                          : age(reading.recordedAt, now),
                    ),
                    trailing: Text(
                      '${reading.remaining}% left',
                      style: mono(context),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
      sample: state.sample,
      actions: [
        RoundAction(
          Icons.download_outlined,
          'Export readings',
          () => chooseExport(context, state),
        ),
      ],
    );
  }
}

class AlertsPage extends ConsumerWidget {
  const AlertsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(trackerViewProvider);
    final tracker = ref.read(trackerProvider.notifier);
    final now = watchClock(ref);
    final events = <(QuotaReading, QuotaRule, DateTime, Tone)>[];
    final accountEvents = state.sample
        ? const <QuotaNotice>[]
        : quotaNotices(state.web.readings, state.rules, now)
              .where(
                (event) =>
                    event.time == null ||
                    state.alertsClearedAt?.isBefore(event.time!) != false,
              )
              .toList();
    for (final account in state.accounts) {
      if (account.id != null) continue;
      for (final bucket in QuotaBucket.values) {
        final reading = state.latest(account, bucket, now);
        if (reading == null) continue;
        final reset = reading.resetsAt;
        for (final rule in state.rules.where(
          (rule) =>
              rule.enabled &&
              rule.appliesTo(account.service.name, 'local:manual', bucket.name),
        )) {
          final time = rule.id == 'reset'
              ? reset
              : rule.id == 'stale'
              ? reading.recordedAt.add(const Duration(hours: 24))
              : reading.recordedAt;
          if (time == null ||
              time.isAfter(now) ||
              state.alertsClearedAt?.isBefore(time) == false) {
            continue;
          }
          if (rule.id != 'reset' &&
              rule.id != 'stale' &&
              reading.remaining > rule.threshold) {
            continue;
          }
          if (rule.id != 'reset' &&
              rule.id != 'stale' &&
              reading.expiredAt(now)) {
            continue;
          }
          events.add((
            reading,
            rule,
            time,
            switch (rule.id) {
              'reset' => Tone.reset,
              'stale' => Tone.stale,
              'moderate' => Tone.moderate,
              _ => Tone.critical,
            },
          ));
        }
      }
    }
    events.sort((a, b) => b.$3.compareTo(a.$3));
    final count = state.rules.where((rule) => rule.enabled).length;
    return _Subpage(
      'Alerts & Rules',
      '$count active rules · On-device',
      [
        const Panel(
          padding: EdgeInsets.zero,
          child: ListTile(
            leading: Icon(Icons.notifications_active_outlined),
            title: Text('Quota alerts'),
            subtitle: Text('Based on readings saved on this phone'),
          ),
        ),
        Text('Threshold rules', style: Theme.of(context).textTheme.titleLarge),
        Panel(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (final (index, rule) in state.rules.indexed) ...[
                if (index > 0) const Divider(),
                SwitchListTile(
                  title: Text(rule.title),
                  subtitle: Text(
                    [
                      switch (rule.id) {
                        'reset' => 'Upcoming or confirmed reset',
                        'stale' => '24h since the last reading',
                        _ => '≤ ${rule.threshold}% remaining',
                      },
                      if (rule.providerId != null)
                        QuotaService.values
                                .where((item) => item.name == rule.providerId)
                                .firstOrNull
                                ?.short ??
                            rule.providerId!,
                      if (rule.accountId != null)
                        state.web
                                .latest('${rule.providerId}/${rule.accountId}')
                                .firstOrNull
                                ?.accountLabel ??
                            rule.accountId!,
                      if (rule.bucketId != null) rule.bucketId!,
                    ].join(' · '),
                    style: mono(context),
                  ),
                  value: rule.enabled,
                  onChanged: (value) => tracker.update(
                    state.copyWith(
                      rules: [...state.rules]..[index] = rule.enable(value),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        Row(
          children: [
            Expanded(
              child: Text(
                'Recent alerts',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            TextButton(
              style: flushButton,
              onPressed: events.isEmpty && accountEvents.isEmpty
                  ? null
                  : () => tracker.update(state.copyWith(alertsClearedAt: now)),
              child: const Text('Clear all'),
            ),
          ],
        ),
        if (events.isEmpty && accountEvents.isEmpty)
          const Panel(child: Text('No recent alerts.')),
        if (accountEvents.isNotEmpty)
          Panel(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final (index, event) in accountEvents.indexed) ...[
                  if (index > 0) const Divider(),
                  ListTile(
                    title: Text(event.title),
                    subtitle: Text(event.body),
                  ),
                ],
              ],
            ),
          ),
        if (events.isNotEmpty)
          Panel(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final (index, event) in events.indexed) ...[
                  if (index > 0) const Divider(),
                  ListTile(
                    leading: Icon(
                      statusIcon(event.$4),
                      color: context.tone(event.$4).$1,
                    ),
                    title: Text(
                      '${event.$1.service.short} · ${event.$2.id == 'reset' ? 'Reset time passed' : event.$2.title}',
                    ),
                    subtitle: Text(
                      '${event.$1.bucket.label} · ${event.$1.remaining}% last recorded',
                    ),
                    trailing: Text(age(event.$3, now), style: mono(context)),
                  ),
                ],
              ],
            ),
          ),
      ],
      sample: state.sample,
      actions: [
        RoundAction(
          Icons.add,
          'Add threshold rule',
          () => _newRule(context, tracker, state),
          primary: true,
          asset: 'add',
        ),
      ],
    );
  }

  Future<void> _newRule(
    BuildContext context,
    Tracker tracker,
    TrackerState state,
  ) async {
    final scope = [
      (null, null, null, 'All quotas'),
      for (final service in QuotaService.values)
        (service.name, null, null, service.label),
      for (final entry
          in state.web
              .latest()
              .map(
                (item) => (
                  item.providerId,
                  item.accountId,
                  item.accountLabel ?? item.accountId,
                ),
              )
              .toSet())
        (entry.$1, entry.$2, null, '${entry.$3} · All account quotas'),
      for (final item in state.web.latest())
        (
          item.providerId,
          item.accountId,
          item.bucketId,
          '${item.accountLabel ?? item.accountId} · ${item.label}',
        ),
    ];
    final result = await showDialog<(int, int)>(
      context: context,
      builder: (_) =>
          _ThresholdDialog(options: scope.map((item) => item.$4).toList()),
    );
    if (result == null) return;
    final (threshold, index) = result;
    final selection = scope[index];
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    await tracker.update(
      state.copyWith(
        rules: [
          ...state.rules,
          QuotaRule(
            id,
            'Quota at $threshold%',
            threshold,
            true,
            providerId: selection.$1,
            accountId: selection.$2,
            bucketId: selection.$3,
          ),
        ],
      ),
    );
  }
}

class _ThresholdDialog extends StatefulWidget {
  const _ThresholdDialog({required this.options});
  final List<String> options;
  @override
  State<_ThresholdDialog> createState() => _ThresholdDialogState();
}

class _ThresholdDialogState extends State<_ThresholdDialog> {
  double value = 25;
  int selection = 0;
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Add threshold rule'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('${value.round()}% remaining'),
        DropdownButton<int>(
          isExpanded: true,
          value: selection,
          items: [
            for (final (index, label) in widget.options.indexed)
              DropdownMenuItem(
                value: index,
                child: Text(label, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (index) {
            if (index != null) setState(() => selection = index);
          },
        ),
        Slider(
          value: value,
          max: 100,
          divisions: 100,
          onChanged: (next) => setState(() => value = next),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, (value.round(), selection)),
        child: const Text('Add rule'),
      ),
    ],
  );
}
