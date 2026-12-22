import 'package:flutter/material.dart' hide Badge;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'design.dart';
import 'platform.dart';
import 'provider_pages.dart';
import 'quota.dart';
import 'trend.dart';
import 'sync/model.dart';
import 'sync/notices.dart';
import 'sync/pages.dart';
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
                              title: Text(
                                service.label,
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              subtitle: Text(
                                webHosts.containsKey(service)
                                    ? 'Sign in on this phone'
                                    : 'Manual quota tracking',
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
  final csv = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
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
  QuotaService service = QuotaService.claude;
  QuotaBucket bucket = QuotaBucket.session;
  int range = 1;
  String? bucketId;
  DateTimeRange? custom;

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(trackerViewProvider);
    final now = watchClock(ref);
    final services = state.services.isEmpty
        ? QuotaService.values
        : state.services;
    final active = services.contains(service) ? service : services.first;
    final buckets = state
        .newestBuckets(active)
        .values
        .where((item) => item.kind == QuotaKind.subscription)
        .toList();
    final selected =
        buckets.where((item) => item.bucketId == bucketId).firstOrNull ??
        buckets.firstOrNull;
    final history = state.history(now).toList();
    final start = range == 4
        ? custom!.start
        : now.subtract(Duration(days: [1, 7, 30, 90][range]));
    final end = range == 4
        ? DateTime(custom!.end.year, custom!.end.month, custom!.end.day + 1)
        : now;
    final visibleHistory = selected == null
        ? history
        : [
            for (final snapshot in state.providerSnapshots(active))
              if (snapshot.bucketId == selected.bucketId && !snapshot.disabled)
                if (snapshot.remainingPercent case final percent?)
                  QuotaReading(
                    active,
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
                  reading.service == active &&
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
              .providerSnapshots(active)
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
              Filters(
                options: const ['24h', '7d', '30d', '90d', 'Custom'],
                selected: range,
                onSelected: (index) async {
                  if (index != 4) {
                    setState(() => range = index);
                    return;
                  }
                  final dates = await showDateRangePicker(
                    context: context,
                    firstDate: DateTime(2020),
                    lastDate: now,
                    initialDateRange: custom,
                  );
                  if (mounted && dates != null) {
                    setState(() {
                      range = index;
                      custom = dates;
                    });
                  }
                },
              ),
              Filters(
                options: [
                  for (final item in services) item.short,
                  if (selected == null) bucket.label,
                ],
                selected: services.indexOf(active),
                onSelected: (index) => setState(() {
                  if (index < services.length) {
                    service = services[index];
                    bucketId = null;
                  } else {
                    bucket = bucket == QuotaBucket.session
                        ? QuotaBucket.weekly
                        : QuotaBucket.session;
                  }
                }),
              ),
              if (selected != null)
                Filters(
                  options: buckets.map((item) => item.label).toList(),
                  selected: buckets.indexOf(selected),
                  onSelected: (index) =>
                      setState(() => bucketId = buckets[index].bucketId),
                ),
              if (selected != null && selected.remainingPercent == null)
                Panel(child: SnapshotTile(selected, now))
              else
                TrendPanel(
                  title: 'Remaining quota over time',
                  subtitle:
                      '${active.short} · ${selected?.label ?? bucket.label} quota',
                  readings: points,
                  showForecast: true,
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
                      '% remaining per provider',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    for (final item in services) ...[
                      const SizedBox(height: 12),
                      Text(
                        item.short,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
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
                                '${active.short} weekly',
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
                    Container(
                      color: context.colors.surfaceContainerLow,
                      padding: const EdgeInsets.all(12),
                      child: QuotaMetric(
                        'Anthropic Claude',
                        state.latest(
                          QuotaService.claude,
                          QuotaBucket.session,
                          now,
                        ),
                        now,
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
                      title: const Text('Accounts on this phone'),
                      subtitle: Text(
                        state.webAccounts.isEmpty
                            ? 'Sign in to Claude or ChatGPT'
                            : '${state.webAccounts.values.where((status) => status == 'connected').length} connected',
                      ),
                      trailing: const Icon(Icons.account_circle_outlined),
                      onTap: () => context.go('/providers'),
                    ),
                    const Divider(),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Desktop companion'),
                      subtitle: Text(integrationLabel(state.companion.status)),
                      trailing: const Icon(Icons.sync),
                      onTap: () => context.push('/companion'),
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
                      subtitle: const Text('Small, medium and large'),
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
                        'Use enabled quota rules and connection alerts',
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
    final readings = [
      for (final service in state.launcherServices)
        (service, state.latest(service, QuotaBucket.session, now)),
    ];
    final first = readings.firstOrNull ?? (QuotaService.claude, null);
    final second = readings.skip(1).firstOrNull ?? (QuotaService.chatgpt, null);
    final sample = state.sample;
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
        if (state.services.isNotEmpty)
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Widget providers',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Text(
                  'The first selected provider is used by the small and large widgets.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final item in state.services)
                      FilterChip(
                        label: Text(item.short),
                        selected: state.launcherServices.contains(item),
                        onSelected: (enabled) {
                          final chosen = [...state.launcherServices];
                          if (enabled) {
                            chosen.add(item);
                          } else {
                            chosen.remove(item);
                          }
                          if (chosen.isNotEmpty) {
                            ref
                                .read(trackerProvider.notifier)
                                .update(state.copyWith(widgetServices: chosen));
                          }
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
        Row(
          children: [
            for (final item in [first, second]) ...[
              if (item == second) const SizedBox(width: 12),
              Expanded(
                child: Panel(
                  onTap: () => add('small'),
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.$1.short,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 12),
                      Center(
                        child: QuotaRing(
                          currentPercent(item.$2, now),
                          size: 64,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Center(
                        child: Text(
                          item.$2?.resetsAt == null
                              ? 'Reset unavailable'
                              : countdown(item.$2!.resetsAt!, now),
                          textAlign: TextAlign.center,
                          style: mono(
                            context,
                            color: context.tone(Tone.reset).$1,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
        Text(
          'Medium · Multi-Provider',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        Panel(
          onTap: () => add('medium'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('QuotaLens', style: Theme.of(context).textTheme.titleMedium),
              for (final item in readings) ...[
                const SizedBox(height: 8),
                QuotaMetric(item.$1.short, item.$2, now),
              ],
              if (readings.isEmpty) const Text('No providers tracked.'),
            ],
          ),
        ),
        Text(
          'Large · Provider Overview & Trend',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        TrendPanel(
          title: first.$1.label,
          subtitle: 'Session quota',
          readings: state
              .history(now)
              .where(
                (reading) =>
                    reading.service == first.$1 &&
                    reading.bucket == QuotaBucket.session,
              )
              .toList(),
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final size in ['Small', 'Medium', 'Large'])
              OutlinedButton(
                onPressed: () => add(size.toLowerCase()),
                child: Text('Add $size'),
              ),
          ],
        ),
      ],
      sample: sample,
    );
  }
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
          (reading.service, reading.bucket, reading.resetsAt),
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
                      '${reading.service.short} · ${reading.bucket.label}',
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
    final companionEvents = state.sample
        ? const <QuotaNotice>[]
        : quotaNotices(state.companion.readings, state.rules, now)
              .where(
                (event) =>
                    event.time == null ||
                    state.alertsClearedAt?.isBefore(event.time!) != false,
              )
              .toList();
    for (final service in state.services) {
      if (!state.sample && state.activeAccount(service) != null) continue;
      for (final bucket in QuotaBucket.values) {
        final reading = state.latest(service, bucket, now);
        if (reading == null) continue;
        final reset = reading.resetsAt;
        for (final rule in state.rules.where(
          (rule) =>
              rule.enabled &&
              rule.appliesTo(service.name, 'local:manual', bucket.name),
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
                        quotaProviders[rule.providerId]?.name ??
                            rule.providerId!,
                      if (rule.accountId != null) rule.accountId!,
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
              onPressed: events.isEmpty && companionEvents.isEmpty
                  ? null
                  : () => tracker.update(state.copyWith(alertsClearedAt: now)),
              child: const Text('Clear all'),
            ),
          ],
        ),
        if (events.isEmpty && companionEvents.isEmpty)
          const Panel(child: Text('No recent alerts.')),
        if (companionEvents.isNotEmpty)
          Panel(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (final (index, event) in companionEvents.indexed) ...[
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
      for (final provider in quotaProviders.values)
        (provider.id, null, null, provider.name),
      for (final entry
          in state.companion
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
      for (final item in state.companion.latest())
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
