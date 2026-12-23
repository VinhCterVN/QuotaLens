import 'package:flutter/material.dart';

import 'accounts.dart';
import 'design.dart';
import 'provider_pages.dart';
import 'quota.dart';
import 'trend.dart';

/// Every account on one chart. The table below it is the legend, the switch
/// for each line and the exact values.
class CombinedChart extends StatefulWidget {
  const CombinedChart({
    super.key,
    required this.state,
    required this.accounts,
    required this.now,
    required this.start,
    required this.end,
    required this.onToggle,
    required this.onColor,
    this.onExpand,
    this.height = 160,
  });
  final TrackerState state;
  final List<QuotaAccount> accounts;
  final DateTime now, start, end;
  final ValueChanged<String> onToggle;
  final void Function(String line, int slot) onColor;

  /// Null in the popup.
  final VoidCallback? onExpand;
  final double height;

  @override
  State<CombinedChart> createState() => _CombinedChartState();
}

class _CombinedChartState extends State<CombinedChart> {
  /// Where the finger is on the time axis, from 0 to 1.
  double? touch;

  Future<void> pickColor(
    QuotaAccount account,
    QuotaBucket bucket,
    int current,
  ) async {
    final slot = await pickOption(
      context,
      title: '${widget.state.accountTitle(account)} ${bucket.label} line color',
      options: seriesNames,
      selected: current,
      leading: (index) =>
          CircleAvatar(radius: 10, backgroundColor: context.series(index)),
    );
    if (slot == null || !mounted) return;
    final line = chartLineKey(account, bucket);
    widget.onColor(line, slot);
    // A colour chosen for a hidden line is meant to be seen.
    if (!widget.state.showsLine(account, bucket)) widget.onToggle(line);
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final small = Theme.of(context).textTheme.bodySmall;
    final all = [
      for (final service in QuotaService.values) ...state.accountsFor(service),
    ];
    int slot(QuotaAccount account, QuotaBucket bucket) =>
        state.lineColors[chartLineKey(account, bucket)] ?? all.indexOf(account);
    final readings = {
      for (final account in widget.accounts)
        account: chartReadings(
          state.accountHistory(account, widget.now),
          widget.start,
          widget.end,
        ),
    };
    // Hidden lines count too, so switching one never moves the others.
    final from = chartStart(
      readings.values.expand((items) => items),
      widget.start,
      widget.end,
    );
    final lines = [
      for (final account in widget.accounts)
        for (final bucket in QuotaBucket.values)
          if (state.showsLine(account, bucket))
            ChartLine(
              [
                for (final item in readings[account]!)
                  if (item.bucket == bucket) item,
              ],
              context.series(slot(account, bucket)),
              dashed: bucket == QuotaBucket.weekly,
            ),
    ];
    final time = touch == null
        ? null
        : from.add(widget.end.difference(from) * touch!);
    int? percent(QuotaAccount account, QuotaBucket bucket) => time == null
        ? currentPercent(state.latest(account, bucket, widget.now), widget.now)
        : currentPercent(
            readings[account]!
                .where(
                  (item) =>
                      item.bucket == bucket && !item.recordedAt.isAfter(time),
                )
                .lastOrNull,
            time,
          );
    final cell = MediaQuery.textScalerOf(context).scale(44) + 26;
    return ChartPanel(
      title: 'All quotas together',
      subtitle: time == null
          ? 'Touch the chart for past values'
          : '% remaining · ${chartTime(context, time, exact: true)}',
      // One line, so the chart stays put under the finger.
      subtitleLines: 1,
      onExpand: widget.onExpand,
      builder: (context, zoom) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LineChart(
            lines: lines,
            from: from,
            to: widget.end,
            now: widget.now,
            height: widget.height,
            zoom: zoom,
            marker: touch,
            onTouch: (value) => setState(() => touch = value),
            empty: lines.isEmpty
                ? 'Tap a value below to show its line.'
                : 'No readings in this range.',
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: Text('Show lines', style: small)),
              for (final bucket in QuotaBucket.values)
                SizedBox(
                  width: cell + 4,
                  child: Text(
                    bucket.label,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    style: small,
                  ),
                ),
            ],
          ),
          for (final account in widget.accounts)
            Row(
              children: [
                ProviderLogo(account.service, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        account.service.short,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (state.accountsFor(account.service).length > 1)
                        Text(
                          state.accountLabel(account)!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: small,
                        ),
                    ],
                  ),
                ),
                for (final bucket in QuotaBucket.values)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 4, 0, 0),
                    child: _LineToggle(
                      label:
                          '${state.accountTitle(account)} ${bucket.label} line',
                      width: cell,
                      percent: percent(account, bucket),
                      color: context.series(slot(account, bucket)),
                      dashed: bucket == QuotaBucket.weekly,
                      on: state.showsLine(account, bucket),
                      onTap: () =>
                          widget.onToggle(chartLineKey(account, bucket)),
                      onLongPress: () =>
                          pickColor(account, bucket, slot(account, bucket)),
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _LineToggle extends StatelessWidget {
  const _LineToggle({
    required this.label,
    required this.width,
    required this.percent,
    required this.color,
    required this.dashed,
    required this.on,
    required this.onTap,
    required this.onLongPress,
  });
  final String label;
  final double width;
  final int? percent;
  final Color color;
  final bool dashed, on;
  final VoidCallback onTap, onLongPress;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    toggled: on,
    label: label,
    onLongPressHint: 'Choose line color',
    child: Material(
      color: on ? context.colors.surfaceContainer : Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        onLongPress: onLongPress,
        child: SizedBox(
          width: width,
          height: 48,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    percent == null ? '—' : '$percent%',
                    style: mono(
                      context,
                      color: on ? context.colors.onSurface : null,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 5),
              LineSwatch(
                on ? color : context.colors.outlineVariant,
                dashed: dashed,
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
