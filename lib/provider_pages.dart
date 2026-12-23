import 'package:flutter/material.dart' hide Badge;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import 'accounts.dart';
import 'design.dart';
import 'platform.dart';
import 'quota.dart';
import 'trend.dart';
import 'sync/model.dart';

DateTime watchClock(WidgetRef ref) =>
    ref.watch(clockProvider).value ?? DateTime.now();

int? currentPercent(QuotaReading? reading, DateTime now) =>
    reading == null || reading.expiredAt(now) ? null : reading.remaining;

Future<void> openUsage(BuildContext context, QuotaService service) async {
  try {
    if (service == QuotaService.antigravity && await openAntigravity()) return;
    if (await launchUrl(
      Uri.parse(service.usageUrl),
      mode: LaunchMode.externalApplication,
    )) {
      return;
    }
  } on Exception {
    // A browser or the provider app may be missing.
  }
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Could not open ${service.short} usage.')),
    );
  }
}

Future<void> enterReading(
  BuildContext context,
  WidgetRef ref,
  QuotaService service,
) async {
  final tracker = ref.read(trackerProvider.notifier);
  final reading = await showQuotaSheet<QuotaReading>(
    context,
    (_) => _ReadingForm(service),
  );
  if (reading == null) return;
  try {
    await tracker.record(reading);
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Reading saved')));
    }
  } on StateError {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save the reading.')),
      );
    }
  } on Exception {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not save the reading.')),
      );
    }
  }
}

class _ReadingForm extends StatefulWidget {
  const _ReadingForm(this.service);
  final QuotaService service;

  @override
  State<_ReadingForm> createState() => _ReadingFormState();
}

class _ReadingFormState extends State<_ReadingForm> {
  final key = GlobalKey<FormState>();
  final percent = TextEditingController();
  QuotaBucket bucket = QuotaBucket.session;
  DateTime? reset;

  @override
  void dispose() {
    percent.dispose();
    super.dispose();
  }

  Future<void> chooseReset() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      initialDate: reset ?? now,
      firstDate: DateUtils.dateOnly(now),
      lastDate: now.add(const Duration(days: 366)),
    );
    if (!mounted || date == null) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(reset ?? now),
    );
    if (!mounted || time == null) return;
    setState(
      () => reset = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: EdgeInsets.fromLTRB(
      20,
      0,
      20,
      24 + MediaQuery.viewInsetsOf(context).bottom,
    ),
    child: Form(
      key: key,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Record ${widget.service.short} quota',
            style: Theme.of(context).textTheme.headlineMedium,
          ),
          const SizedBox(height: 16),
          SegmentedButton<QuotaBucket>(
            segments: [
              for (final item in QuotaBucket.values)
                ButtonSegment(value: item, label: Text(item.label)),
            ],
            selected: {bucket},
            onSelectionChanged: (value) =>
                setState(() => bucket = value.single),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: percent,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Percentage remaining',
              suffixText: '%',
            ),
            validator: (value) {
              final parsed = int.tryParse(value?.trim() ?? '');
              return parsed == null || parsed < 0 || parsed > 100
                  ? 'Enter a whole number from 0 to 100'
                  : null;
            },
          ),
          const SizedBox(height: 8),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.schedule),
            title: Text(
              reset == null
                  ? 'Reset time (optional)'
                  : '${MaterialLocalizations.of(context).formatMediumDate(reset!)} · ${TimeOfDay.fromDateTime(reset!).format(context)}',
            ),
            onTap: chooseReset,
            trailing: reset == null
                ? null
                : IconButton(
                    tooltip: 'Clear reset time',
                    icon: const Icon(Icons.close),
                    onPressed: () => setState(() => reset = null),
                  ),
          ),
          FilledButton(
            onPressed: () {
              if (key.currentState?.validate() != true) return;
              final now = DateTime.now();
              if (reset?.isAfter(now) == false) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Choose a future reset time.')),
                );
                return;
              }
              Navigator.pop(
                context,
                QuotaReading(
                  widget.service,
                  bucket,
                  int.parse(percent.text.trim()),
                  now,
                  reset,
                ),
              );
            },
            child: const Text('Save reading'),
          ),
        ],
      ),
    ),
  );
}

class ProviderMark extends StatelessWidget {
  const ProviderMark(this.service, this.hero, {super.key});
  final QuotaService service;

  /// Unique per screen; null inside a [_HeroPanel], which flies as a whole.
  final String? hero;

  @override
  Widget build(BuildContext context) {
    final mark = Material(
      borderRadius: BorderRadius.circular(15),
      color: context.colors.surfaceContainer,
      child: SizedBox.square(
        dimension: 40,
        child: Center(child: ProviderLogo(service)),
      ),
    );
    return hero == null ? mark : Hero(tag: hero!, child: mark);
  }
}

/// A panel that grows into the panel with the same [tag] on the next page.
class _HeroPanel extends StatefulWidget {
  const _HeroPanel({
    required this.tag,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
  });

  /// Unique per screen: a provider can appear once per account.
  final String tag;
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  @override
  State<_HeroPanel> createState() => _HeroPanelState();
}

class _HeroPanelState extends State<_HeroPanel> {
  // Keeps the panel alive during a flight, so meters don't refill on landing.
  final panel = GlobalKey();

  static Widget _flight(
    BuildContext context,
    Animation<double> animation,
    HeroFlightDirection direction,
    BuildContext from,
    BuildContext to,
  ) {
    // The two contents differ in height, so each keeps its own and is clipped.
    Widget content(BuildContext hero, Animation<double> opacity) {
      final panel = (hero.widget as Hero).child as Panel;
      return FadeTransition(
        opacity: opacity,
        child: OverflowBox(
          alignment: Alignment.topCenter,
          minHeight: 0,
          maxHeight: double.infinity,
          child: Padding(padding: panel.padding, child: panel.child),
        ),
      );
    }

    // The animation runs backwards on the way back.
    final push = direction == HeroFlightDirection.push;
    return MediaQuery(
      // Meters show their value at once instead of filling up again.
      data: MediaQuery.of(context).copyWith(disableAnimations: true),
      child: Panel(
        padding: EdgeInsets.zero,
        child: Stack(
          fit: StackFit.expand,
          children: [
            content(push ? from : to, ReverseAnimation(animation)),
            content(push ? to : from, animation),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Hero(
    tag: widget.tag,
    flightShuttleBuilder: _flight,
    placeholderBuilder: (_, size, child) => SizedBox.fromSize(
      size: size,
      child: Offstage(child: child),
    ),
    child: Panel(
      key: panel,
      padding: widget.padding,
      onTap: widget.onTap,
      child: widget.child,
    ),
  );
}

/// The account's most depleted window; null when nothing is current.
QuotaReading? lowestReading(
  TrackerState state,
  QuotaAccount account,
  DateTime now,
) {
  QuotaReading? lowest;
  for (final bucket in QuotaBucket.values) {
    final reading = state.latest(account, bucket, now);
    if (reading == null ||
        reading.expiredAt(now) ||
        (account.id != null &&
            now.difference(reading.recordedAt) > const Duration(hours: 24))) {
      continue;
    }
    if (lowest == null || reading.remaining < lowest.remaining) {
      lowest = reading;
    }
  }
  return lowest;
}

/// The soonest reset that gives quota back; a full window gains nothing.
QuotaReading? nextReset(TrackerState state, DateTime now) {
  QuotaReading? next;
  for (final account in state.accounts) {
    for (final bucket in QuotaBucket.values) {
      final reading = state.latest(account, bucket, now);
      final reset = reading?.resetsAt;
      if (reading == null ||
          reading.remaining == 100 ||
          reset?.isAfter(now) != true) {
        continue;
      }
      if (next == null || reset!.isBefore(next.resetsAt!)) next = reading;
    }
  }
  return next;
}

class OverviewPage extends ConsumerStatefulWidget {
  const OverviewPage({super.key});
  @override
  ConsumerState<OverviewPage> createState() => _OverviewPageState();
}

class _OverviewPageState extends ConsumerState<OverviewPage> {
  bool low = false;
  bool sort = false;
  final expanded = <String, bool>{};

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(trackerViewProvider);
    final now = watchClock(ref);
    final accounts = state.accounts;
    final tracked = accounts
        .map((account) => state.latest(account, QuotaBucket.session, now))
        .whereType<QuotaReading>()
        .toList();
    int? percent(QuotaAccount account) =>
        lowestReading(state, account, now)?.remaining;
    final lowest = accounts
        .map((account) => lowestReading(state, account, now))
        .nonNulls
        .fold<QuotaReading?>(
          null,
          (low, item) =>
              low == null || item.remaining < low.remaining ? item : low,
        );
    final lowestTone = quotaTone(lowest?.remaining);
    final next = nextReset(state, now);
    // Says which account a card means when a provider has several.
    String owner(QuotaReading reading) =>
        state.accountsFor(reading.service).length < 2
        ? ''
        : '\n${state.accountLabel(reading.account)}';
    final shown = accounts
        .where(
          (account) => !low || quotaTone(percent(account)) == Tone.critical,
        )
        .toList();
    if (sort) {
      int rank(QuotaAccount account) => percent(account) ?? 101;
      shown.sort((a, b) => rank(a).compareTo(rank(b)));
    }
    final newest = tracked.fold<DateTime?>(
      null,
      (value, reading) => value == null || reading.recordedAt.isAfter(value)
          ? reading.recordedAt
          : value,
    );
    return Column(
      children: [
        QuotaHeader(
          'QuotaLens',
          state.web.lastSync != null && state.connected && !state.sample
              ? 'Checked ${age(state.web.lastSync!, now).toLowerCase()}'
              : newest == null
              ? '${state.services.length} providers · Local tracking'
              : '${age(newest, now)} · ${state.services.length} providers',
          sample: state.sample,
          actions: [
            RoundAction(Icons.refresh, 'Update quotas', () {
              if (!state.connected) {
                context.go('/providers');
              } else {
                refreshQuotas(ref);
              }
            }, asset: 'refresh'),
            RoundAction(
              Icons.notifications_none,
              'Alerts and rules',
              () => context.push('/alerts'),
              asset: 'bell',
            ),
          ],
        ),
        Expanded(
          child: PageList(
            storageKey: 'overview',
            onRefresh: state.connected ? () => refreshQuotas(ref) : null,
            children: [
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: _Highlight(
                        badge: lowestTone == Tone.critical
                            ? 'Low Quota'
                            : 'Lowest Quota',
                        icon: statusIcon(lowestTone),
                        tone: lowestTone,
                        value: lowest == null ? '—%' : '${lowest.remaining}%',
                        label: lowest?.service.short ?? 'No readings',
                        subtitle: lowest == null
                            ? 'Quota left'
                            : '${lowest.bucket.label} left${owner(lowest)}',
                        ring: lowest?.remaining,
                        ringLogo: lowest?.service,
                        ringTrack: state.showRingTrack,
                        onTap: lowest == null
                            ? null
                            : () => context.push(
                                accountPath('overview', lowest.account),
                              ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _Highlight(
                        badge: 'Next Reset',
                        icon: Icons.autorenew,
                        tone: Tone.reset,
                        value: next == null
                            ? '—'
                            : countdown(next.resetsAt!, now),
                        label: next?.service.short ?? 'Nothing to reset',
                        subtitle: next == null
                            ? 'No used quota is waiting'
                            : '${next.bucket.label} · ${next.remaining}% left${owner(next)}',
                        onTap: next == null
                            ? null
                            : () => context.push(
                                accountPath('overview', next.account),
                              ),
                      ),
                    ),
                  ],
                ),
              ),
              Filters(
                options: [
                  'All (${accounts.length})',
                  'Low Quota',
                  sort ? 'Default order' : 'Lowest first',
                ],
                selected: low ? 1 : 0,
                onSelected: (i) => setState(() {
                  if (i == 2) {
                    sort = !sort;
                  } else {
                    low = i == 1;
                  }
                }),
              ),
              if (shown.isEmpty)
                Panel(
                  child: Text(
                    low
                        ? 'No providers below 20%.'
                        : 'Enable a provider to start tracking.',
                  ),
                ),
              for (final (index, account) in shown.indexed)
                _ProviderCard(
                  account: account,
                  state: state,
                  now: now,
                  expanded: expanded[account.key] ?? index == 0,
                  onExpand: (open) =>
                      setState(() => expanded[account.key] = open),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Highlight extends StatelessWidget {
  const _Highlight({
    required this.badge,
    required this.icon,
    required this.tone,
    required this.value,
    required this.label,
    required this.subtitle,
    this.ring,
    this.ringLogo,
    this.ringTrack = true,
    this.onTap,
  });
  final String badge, value, label, subtitle;
  final IconData icon;
  final Tone tone;
  final int? ring;
  final QuotaService? ringLogo;
  final bool ringTrack;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Panel(
    padding: const EdgeInsets.all(12),
    onTap: onTap,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Badge(badge, tone: tone, icon: icon),
        const SizedBox(height: 7),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      value,
                      style: mono(
                        context,
                        size: 24,
                        bold: true,
                        color: context.colors.onSurface,
                      ),
                    ),
                  ),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  Text(
                    subtitle,
                    style: Theme.of(context).textTheme.bodySmall,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            if (ring != null) const SizedBox(width: 8),
            if (ring != null)
              SizedBox.square(
                dimension: 36,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Meter(ring, height: 4, ring: true, track: ringTrack),
                    if (ringLogo != null)
                      Center(child: ProviderLogo(ringLogo!, size: 18)),
                  ],
                ),
              ),
          ],
        ),
      ],
    ),
  );
}

String statusLabel(Tone tone) => switch (tone) {
  Tone.healthy => 'Healthy',
  Tone.moderate => 'Moderate',
  Tone.critical => 'Low Quota',
  Tone.reset => 'Reset',
  Tone.stale => 'Unavailable',
};

IconData statusIcon(Tone tone) => switch (tone) {
  Tone.healthy => Icons.check_circle_outline,
  Tone.moderate => Icons.timelapse,
  Tone.critical => Icons.warning_amber,
  Tone.reset => Icons.autorenew,
  Tone.stale => Icons.cloud_off_outlined,
};

class _ProviderCard extends StatelessWidget {
  const _ProviderCard({
    required this.account,
    required this.state,
    required this.now,
    required this.expanded,
    required this.onExpand,
  });
  final QuotaAccount account;
  final TrackerState state;
  final DateTime now;
  final bool expanded;
  final ValueChanged<bool> onExpand;

  @override
  Widget build(BuildContext context) {
    final service = account.service;
    final session = state.latest(account, QuotaBucket.session, now);
    final weekly = state.latest(account, QuotaBucket.weekly, now);
    final live = account.id != null;
    final amountOnly = live && session == null
        ? state
              .newestBuckets(account)
              .values
              .where(
                (item) =>
                    item.kind == QuotaKind.subscription &&
                    item.remainingAmount != null,
              )
              .firstOrNull
        : null;
    final stale =
        live &&
        session != null &&
        now.difference(session.recordedAt) > const Duration(hours: 24);
    // Same rule as the summary: a low weekly limit counts as low too.
    final tone = stale || session?.expiredAt(now) == true
        ? Tone.stale
        : quotaTone(lowestReading(state, account, now)?.remaining);
    final reset = session?.resetsAt;
    final padding = state.compact ? 12.0 : 16.0;
    return _HeroPanel(
      tag: 'overview/${account.key}',
      // The 48dp expander row already supplies most of the bottom space.
      padding: EdgeInsets.fromLTRB(
        padding,
        padding,
        padding,
        expanded ? padding : 4,
      ),
      onTap: () => context.push(accountPath('overview', account)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ProviderMark(service, null),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: double.infinity,
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        spacing: 4,
                        runSpacing: 4,
                        children: [
                          Text(
                            service.label,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          Badge(
                            session?.expiredAt(now) == true
                                ? (live ? 'Reset pending' : 'Stale')
                                : stale
                                ? 'Stale'
                                : amountOnly != null
                                ? 'Amount quota'
                                : statusLabel(tone),
                            tone: tone,
                            icon: statusIcon(tone),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      state.sample
                          ? 'Subscription sample'
                          : state.signInExpired(account)
                          ? 'Sign-in expired · ${state.accountLabel(account)}'
                          : [
                              state.accountLabel(account) ??
                                  (session == null
                                      ? 'Manual tracking'
                                      : 'Manual'),
                              if (session != null) age(session.recordedAt, now),
                            ].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (amountOnly != null)
            SnapshotTile(amountOnly, now)
          else
            QuotaChart(account, state, now, expanded: expanded),
          const SizedBox(height: 12),
          const Divider(),
          Row(
            children: [
              Expanded(
                child: Text(
                  reset == null
                      ? 'Reset time unavailable'
                      : session!.expiredAt(now)
                      ? (live
                            ? 'Reset pending verification'
                            : 'Reset window passed')
                      : 'Resets in ${countdown(reset, now)}',
                  style: mono(
                    context,
                    color: reset == null ? null : context.tone(Tone.reset).$1,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: () => onExpand(!expanded),
                style: flushButton,
                iconAlignment: IconAlignment.end,
                icon: Icon(
                  expanded ? Icons.expand_less : Icons.expand_more,
                  size: 16,
                ),
                label: const Text('Windows'),
              ),
            ],
          ),
          AnimatedSize(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 240),
            curve: motionCurve,
            child: expanded
                ? Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: context.colors.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      children: [
                        _WindowRow(
                          'Session reading',
                          currentPercent(session, now),
                        ),
                        const SizedBox(height: 6),
                        _WindowRow(
                          'Weekly reading',
                          currentPercent(weekly, now),
                        ),
                      ],
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }
}

class _WindowRow extends StatelessWidget {
  const _WindowRow(this.label, this.percent, {this.compact = false});
  final bool compact;
  final String label;
  final int? percent;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          label,
          maxLines: compact ? 1 : null,
          overflow: compact ? TextOverflow.ellipsis : null,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
      const SizedBox(width: 8),
      Text(
        percent == null ? '—' : '$percent%${compact ? '' : ' left'}',
        style: mono(context, color: context.tone(quotaTone(percent)).$1),
      ),
    ],
  );
}

class QuotaMetric extends StatelessWidget {
  const QuotaMetric(
    this.label,
    this.reading,
    this.now, {
    super.key,
    this.compact = false,
  });
  final bool compact;
  final String label;
  final QuotaReading? reading;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final percent = currentPercent(reading, now);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _WindowRow(label, percent, compact: compact),
        const SizedBox(height: 5),
        Meter(percent),
      ],
    );
  }
}

/// An account's session and weekly quota, drawn the way Settings asks for.
class QuotaChart extends StatelessWidget {
  const QuotaChart(
    this.account,
    this.state,
    this.now, {
    super.key,
    this.expanded = false,
  });
  final QuotaAccount account;
  final TrackerState state;
  final DateTime now;

  /// Bars get a full row each.
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final session = state.latest(account, QuotaBucket.session, now);
    final weekly = state.latest(account, QuotaBucket.weekly, now);
    final style = state.overviewChart;
    if (style == OverviewChart.bars && expanded) {
      return Column(
        children: [
          QuotaMetric(session?.displayLabel ?? 'Session usage', session, now),
          const SizedBox(height: 10),
          QuotaMetric('Weekly allowance', weekly, now),
        ],
      );
    }
    final cells = [
      (session?.displayLabel ?? 'Session', session),
      ('Weekly', weekly),
    ];
    final sessionColor = context.series(state.sessionColor);
    final weeklyColor = context.series(state.weeklyColor);
    Widget cell(String label, QuotaReading? reading, Color ringColor) {
      final percent = currentPercent(reading, now);
      final caption = _WindowRow(label, percent, compact: true);
      return switch (style) {
        OverviewChart.bars => QuotaMetric(label, reading, now, compact: true),
        OverviewChart.rings => Column(
          children: [
            QuotaRing(percent, size: 80, track: state.showRingTrack),
            const SizedBox(height: 8),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        OverviewChart.pie => Column(
          children: [QuotaPie(percent), const SizedBox(height: 8), caption],
        ),
        OverviewChart.doubleRing => Row(
          children: [
            LineSwatch(ringColor),
            const SizedBox(width: 8),
            Expanded(child: caption),
          ],
        ),
        OverviewChart.line => Row(
          children: [
            LineSwatch(
              context.colors.primary,
              dashed: reading?.bucket == QuotaBucket.weekly,
            ),
            const SizedBox(width: 6),
            Expanded(child: caption),
          ],
        ),
      };
    }

    final first = cell(cells[0].$1, cells[0].$2, sessionColor);
    final second = cell(cells[1].$1, cells[1].$2, weeklyColor);
    if (style == OverviewChart.doubleRing) {
      return Row(
        children: [
          // The rows beside it already read out both values.
          ExcludeSemantics(
            child: DoubleRing(
              outer: currentPercent(session, now),
              inner: currentPercent(weekly, now),
              outerColor: sessionColor,
              innerColor: weeklyColor,
              track: state.showRingTrack,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              children: [first, const SizedBox(height: 12), second],
            ),
          ),
        ],
      );
    }
    final row = Row(
      children: [
        Expanded(child: first),
        const SizedBox(width: 12),
        Expanded(child: second),
      ],
    );
    if (style != OverviewChart.line) return row;
    final start = now.subtract(const Duration(days: 1));
    final readings = chartReadings(
      state.accountHistory(account, now),
      start,
      now,
    );
    return Column(
      children: [
        LineChart(
          lines: [
            for (final bucket in QuotaBucket.values)
              ChartLine(
                [
                  for (final item in readings)
                    if (item.bucket == bucket) item,
                ],
                context.colors.primary,
                dashed: bucket == QuotaBucket.weekly,
              ),
          ],
          from: chartStart(readings, start, now),
          to: now,
          now: now,
          height: 72,
          empty: 'No readings in the last 24 hours.',
        ),
        const SizedBox(height: 8),
        row,
      ],
    );
  }
}

class ProvidersPage extends ConsumerStatefulWidget {
  const ProvidersPage({super.key});
  @override
  ConsumerState<ProvidersPage> createState() => _ProvidersPageState();
}

class _ProvidersPageState extends ConsumerState<ProvidersPage> {
  String query = '';
  int filter = 0;

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(trackerViewProvider);
    final controller = ref.read(trackerProvider.notifier);
    final now = watchClock(ref);
    bool matches(QuotaService service) {
      final label =
          '${service.label} ${service == QuotaService.chatgpt
              ? 'Codex'
              : service == QuotaService.antigravity
              ? 'Gemini'
              : 'Claude Code'}';
      return label.toLowerCase().contains(query.trim().toLowerCase());
    }

    QuotaReading? newest(QuotaService service) => state
        .accountsFor(service)
        .map(
          (account) =>
              state.latest(account, QuotaBucket.session, now) ??
              state.latest(account, QuotaBucket.weekly, now),
        )
        .where((reading) => currentPercent(reading, now) != null)
        .firstOrNull;
    bool available(QuotaService service) => newest(service) != null;
    final visible = state.services.where(matches).where((service) {
      return filter == 0 || (filter == 1) == available(service);
    }).toList();
    final disabled = QuotaService.values.where(
      (service) => !state.services.contains(service) && matches(service),
    );
    return Column(
      children: [
        QuotaHeader(
          'Providers',
          '${state.services.length} tracked · On-device',
          sample: state.sample,
        ),
        Expanded(
          child: PageList(
            storageKey: 'providers',
            children: [
              TextField(
                onChanged: (value) => setState(() => query = value),
                style: const TextStyle(fontSize: 14),
                decoration: const InputDecoration(
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(vertical: 14),
                  prefixIconConstraints: BoxConstraints(
                    minWidth: 44,
                    minHeight: 48,
                  ),
                  prefixIcon: Center(
                    widthFactor: 1,
                    child: DesignIcon('search', Icons.search),
                  ),
                  hintText: 'Search Claude, ChatGPT, Antigravity…',
                ),
              ),
              Filters(
                options: const ['All', 'With readings', 'Unavailable'],
                selected: filter,
                onSelected: (value) => setState(() => filter = value),
              ),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Tracked providers',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  if (query.isEmpty && filter == 0 && visible.length > 1)
                    Text(
                      'Drag to reorder',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                ],
              ),
              if (visible.isEmpty)
                const Panel(child: Text('No matching providers.')),
              if (visible.isNotEmpty)
                ReorderableListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  buildDefaultDragHandles: false,
                  itemCount: visible.length,
                  onReorderItem: (from, to) {
                    if (query.isNotEmpty || filter != 0) return;
                    final services = [...state.services];
                    final service = services.removeAt(from);
                    services.insert(to, service);
                    controller.update(state.copyWith(services: services));
                  },
                  itemBuilder: (context, index) {
                    final service = visible[index];
                    final reading = newest(service);
                    final accounts = state.accountsFor(service);
                    final signedIn = accounts.first.id != null;

                    return Padding(
                      key: ValueKey(service),
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Panel(
                        padding: const EdgeInsets.all(12),
                        onTap: () =>
                            context.push('/providers/provider/${service.name}'),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                if (query.isEmpty && filter == 0)
                                  ReorderableDragStartListener(
                                    index: index,
                                    child: const Padding(
                                      padding: EdgeInsets.only(right: 8),
                                      child: DesignIcon(
                                        'drag',
                                        Icons.drag_indicator,
                                      ),
                                    ),
                                  ),
                                ProviderMark(
                                  service,
                                  'providers/${service.name}',
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        service.label,
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleMedium,
                                      ),
                                      Text(
                                        signedIn
                                            ? '${accounts.length} ${accounts.length == 1 ? 'account' : 'accounts'} connected'
                                            : reading != null
                                            ? 'Recorded ${age(reading.recordedAt, now).toLowerCase()}'
                                            : 'Not connected',
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall,
                                      ),
                                    ],
                                  ),
                                ),
                                PopupMenuButton<String>(
                                  tooltip: 'Manage ${service.short}',
                                  onSelected: (value) {
                                    if (value == 'usage') {
                                      openUsage(context, service);
                                    }
                                    if (value == 'record') {
                                      enterReading(context, ref, service);
                                    }
                                    if (value == 'hide') {
                                      controller.update(
                                        state.copyWith(
                                          services: [...state.services]
                                            ..remove(service),
                                        ),
                                      );
                                    }
                                  },
                                  itemBuilder: (_) => [
                                    const PopupMenuItem(
                                      value: 'usage',
                                      child: Text('Open usage'),
                                    ),
                                    if (!signedIn)
                                      const PopupMenuItem(
                                        value: 'record',
                                        child: Text('Record reading'),
                                      ),
                                    const PopupMenuItem(
                                      value: 'hide',
                                      child: Text('Stop tracking'),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            const Divider(),
                            if (signedIn)
                              for (final account in accounts) ...[
                                AccountRow(
                                  state: state,
                                  account: account,
                                  now: now,
                                  onTap: () => context.push(
                                    accountPath('providers', account),
                                  ),
                                ),
                                const Divider(),
                              ],
                            const SizedBox(height: 8),
                            SizedBox(
                              width: double.infinity,
                              child: Wrap(
                                alignment: WrapAlignment.end,
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  TextButton(
                                    onPressed: () =>
                                        openUsage(context, service),
                                    child: const Text('Open usage'),
                                  ),
                                  if (!signedIn)
                                    FilledButton.tonal(
                                      onPressed: () =>
                                          enterReading(context, ref, service),
                                      child: const Text('Record'),
                                    ),
                                  if (signedIn)
                                    FilledButton.tonal(
                                      onPressed: () =>
                                          connectAccount(context, service),
                                      child: Text(
                                        connectLabel(service, another: true),
                                      ),
                                    ),
                                  if (!signedIn)
                                    FilledButton(
                                      onPressed: () =>
                                          connectAccount(context, service),
                                      child: Text(connectLabel(service)),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              if (disabled.isNotEmpty)
                Text(
                  'Available to track',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              for (final service in disabled)
                Panel(
                  child: Row(
                    children: [
                      Expanded(child: Text(service.label)),
                      FilledButton.tonal(
                        onPressed: () => controller.update(
                          state.copyWith(
                            services: [...state.services, service],
                          ),
                        ),
                        child: const Text('Track'),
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

class ProviderDetailPage extends ConsumerStatefulWidget {
  const ProviderDetailPage(this.service, {super.key, this.account});
  final QuotaService service;
  final String? account;

  @override
  ConsumerState<ProviderDetailPage> createState() => _ProviderDetailPageState();
}

class _ProviderDetailPageState extends ConsumerState<ProviderDetailPage> {
  late String? selected = widget.account;

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(trackerViewProvider);
    final now = watchClock(ref);
    final service = widget.service;
    final accounts = state.accountsFor(service);
    final account =
        accounts.where((item) => item.id == selected).firstOrNull ??
        accounts.first;
    final session = state.latest(account, QuotaBucket.session, now);
    final weekly = state.latest(account, QuotaBucket.weekly, now);
    final percent = currentPercent(session, now);
    final tone = quotaTone(percent);
    final fromProviders = GoRouterState.of(context).uri.path
        .startsWith('/providers');
    final reset = session?.resetsAt;
    final snapshots = state.newestBuckets(account).values;
    final summary = Column(
      children: [
        Row(
          children: [
            ProviderMark(
              service,
              fromProviders ? 'providers/${service.name}' : null,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: Badge(
                  session?.expiredAt(now) == true ? 'Stale' : statusLabel(tone),
                  tone: tone,
                  icon: statusIcon(tone),
                ),
              ),
            ),
            if (state.sample) const Badge('Sample Data'),
          ],
        ),
        const SizedBox(height: 20),
        QuotaRing(percent, caption: 'Session left'),
        const SizedBox(height: 20),
        Badge(
          reset == null
              ? 'Reset time unavailable'
              : session!.expiredAt(now)
              ? 'Reset window passed'
              : 'Resets in ${countdown(reset, now)}',
          tone: Tone.reset,
          icon: Icons.autorenew,
        ),
        if (session != null) ...[
          const SizedBox(height: 8),
          Text(
            'Recorded ${age(session.recordedAt, now).toLowerCase()}',
            style: mono(context),
          ),
        ],
      ],
    );
    return Column(
      children: [
        QuotaHeader(
          service.label,
          state.sample
              ? 'Subscription sample'
              : state.accountLabel(account) ?? 'Manual quota tracking',
          leading: RoundAction(Icons.arrow_back, 'Back', () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go(fromProviders ? '/providers' : '/overview');
            }
          }, asset: 'back'),
          actions: [
            RoundAction(
              Icons.notifications_none,
              'Alerts and rules',
              () => context.push('/alerts'),
              asset: 'bell_alert',
            ),
          ],
        ),
        Expanded(
          child: PageList(
            children: [
              if (accounts.length > 1)
                Filters(
                  options: [
                    for (final item in accounts) state.accountLabel(item)!,
                  ],
                  selected: accounts.indexOf(account),
                  onSelected: (index) =>
                      setState(() => selected = accounts[index].id),
                ),
              if (fromProviders)
                Panel(child: summary)
              else
                _HeroPanel(
                  tag: 'overview/${service.name}/${widget.account ?? 'manual'}',
                  child: summary,
                ),
              Text(
                'Quota buckets',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              if (snapshots.isNotEmpty)
                Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (snapshots.first.plan case final plan?)
                        Text(
                          plan,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      for (final snapshot in snapshots)
                        SnapshotTile(snapshot, now),
                    ],
                  ),
                )
              else
                Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${service.short} subscription',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 12),
                      QuotaMetric(
                        session?.displayLabel ?? 'Session window',
                        session,
                        now,
                      ),
                      const SizedBox(height: 12),
                      QuotaMetric('Weekly window', weekly, now),
                    ],
                  ),
                ),
              TrendPanel(
                title: 'Session depletion',
                subtitle: '% remaining · Recorded history',
                readings: state
                    .accountHistory(account, now)
                    .where((reading) => reading.bucket == QuotaBucket.session)
                    .toList(),
                showForecast: state.showForecast,
              ),
              if (!state.sample) AccountPanel(account),
              if (account.id == null)
                Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Update quota',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        service == QuotaService.antigravity
                            ? 'Open Antigravity and go to Plan and Usage.'
                            : 'Open ${service.short} and go to Settings → Usage.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton(
                            onPressed: () => openUsage(context, service),
                            child: const Text('Open usage'),
                          ),
                          FilledButton(
                            onPressed: () =>
                                enterReading(context, ref, service),
                            child: const Text('Record reading'),
                          ),
                        ],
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
