import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'design.dart';
import 'quota.dart';

class TrendPanel extends StatelessWidget {
  const TrendPanel({
    super.key,
    required this.title,
    required this.subtitle,
    required this.readings,
    this.showForecast = false,
  });
  final String title;
  final String subtitle;
  final List<QuotaReading> readings;
  final bool showForecast;

  @override
  Widget build(BuildContext context) {
    final sorted = [...readings]
      ..sort((a, b) => a.recordedAt.compareTo(b.recordedAt));
    final latest = sorted.lastOrNull;
    final previous = sorted.length > 1 ? sorted[sorted.length - 2] : null;
    Duration? forecast;
    if (showForecast &&
        latest != null &&
        previous != null &&
        latest.remaining > 0 &&
        latest.remaining < previous.remaining &&
        latest.recordedAt.isAfter(previous.recordedAt) &&
        (latest.resetsAt == null || latest.resetsAt!.isAfter(DateTime.now()))) {
      final span = latest.recordedAt.difference(previous.recordedAt);
      final estimate =
          (span.inSeconds *
                  latest.remaining /
                  (previous.remaining - latest.remaining))
              .round();
      final duration = Duration(seconds: estimate);
      if (duration <= const Duration(days: 7) &&
          latest.resetsAt?.isBefore(latest.recordedAt.add(duration)) != true) {
        forecast = duration;
      }
    }
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              if (latest != null)
                Text(
                  '${latest.remaining}% last',
                  style: mono(
                    context,
                    color: context.tone(quotaTone(latest.remaining)).$1,
                  ),
                ),
            ],
          ),
          Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 16),
          if (sorted.isEmpty)
            const SizedBox(
              height: 96,
              child: Center(child: Text('No readings in this range.')),
            )
          else ...[
            _PercentAxis(
              height: 92,
              child: Semantics(
                label:
                    'Quota history, ${sorted.length} readings. Last reading ${latest?.remaining} percent.',
                child: CustomPaint(
                  painter: _TrendPainter(
                    sorted,
                    context.colors.primary,
                    context.colors.outlineVariant,
                    forecast,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: '●  ',
                          style: TextStyle(color: context.colors.primary),
                        ),
                        const TextSpan(text: 'Recorded'),
                      ],
                    ),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                if (forecast != null)
                  Text(
                    'Est. 0% in ${forecast.inMinutes}m',
                    style: mono(context),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

bool _resetBetween(QuotaReading earlier, QuotaReading later) =>
    earlier.resetsAt?.isBefore(later.recordedAt) == true;

void _drawGrid(Canvas canvas, Size size, Color color) {
  final paint = Paint()..color = color;
  for (final ratio in [0.0, .5, 1.0]) {
    final y = size.height * ratio;
    canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
  }
}

/// Percent labels beside a plot, centred on its grid lines.
class _PercentAxis extends StatelessWidget {
  const _PercentAxis({required this.height, required this.child});
  final double height;
  final Widget child;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      SizedBox(
        // One label taller than the chart, so labels centre on lines.
        height: height + MediaQuery.textScalerOf(context).scale(10) * 1.3,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (final label in ['100%', '50%', '0%'])
              Text(label, style: mono(context, size: 10).copyWith(height: 1.3)),
          ],
        ),
      ),
      const SizedBox(width: 5),
      Expanded(
        child: SizedBox(height: height, child: child),
      ),
    ],
  );
}

class _TrendPainter extends CustomPainter {
  const _TrendPainter(this.points, this.accent, this.grid, this.forecast);
  final List<QuotaReading> points;
  final Color accent, grid;
  final Duration? forecast;

  @override
  void paint(Canvas canvas, Size size) {
    _drawGrid(canvas, size, grid);
    final span = math.max(
      1,
      points.last.recordedAt.difference(points.first.recordedAt).inSeconds,
    );
    final scale = span + (forecast?.inSeconds ?? 0);
    Offset offset(QuotaReading reading) => Offset(
      size.width *
          (reading.recordedAt.difference(points.first.recordedAt).inSeconds /
              scale),
      size.height * (1 - reading.remaining / 100),
    );
    final stroke = Paint()
      ..color = accent
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (var i = 1; i < points.length; i++) {
      final a = offset(points[i - 1]);
      final b = offset(points[i]);
      // A later snapshot belongs to a new quota window when the earlier reset elapsed.
      if (_resetBetween(points[i - 1], points[i])) {
        canvas.drawCircle(a, 2.8, stroke);
        continue;
      }
      final fill = Path()
        ..moveTo(a.dx, size.height)
        ..lineTo(a.dx, a.dy)
        ..lineTo(b.dx, b.dy)
        ..lineTo(b.dx, size.height)
        ..close();
      canvas.drawPath(
        fill,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              accent.withValues(alpha: .19),
              accent.withValues(alpha: 0),
            ],
          ).createShader(Offset.zero & size),
      );
      canvas.drawLine(a, b, stroke);
    }
    final last = offset(points.last);
    canvas.drawCircle(last, 3, stroke);
    if (forecast != null) {
      final end = Offset(size.width, size.height);
      for (var i = 0; i < 10; i += 2) {
        canvas.drawLine(
          Offset.lerp(last, end, i / 10)!,
          Offset.lerp(last, end, (i + 1) / 10)!,
          stroke,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _TrendPainter oldDelegate) =>
      oldDelegate.points != points ||
      oldDelegate.accent != accent ||
      oldDelegate.grid != grid ||
      oldDelegate.forecast != forecast;
}

class ChartLine {
  const ChartLine(this.points, this.color, {this.dashed = false});

  /// Oldest first.
  final List<QuotaReading> points;
  final Color color;
  final bool dashed;
}

/// The readings a chart from [start] to [end] shows, oldest first.
List<QuotaReading> chartReadings(
  Iterable<QuotaReading> readings,
  DateTime start,
  DateTime end,
) =>
    readings
        .where(
          (item) =>
              !item.recordedAt.isBefore(start) && !item.recordedAt.isAfter(end),
        )
        .toList()
      ..sort((a, b) => a.recordedAt.compareTo(b.recordedAt));

/// Where the time axis begins: the first reading, but at least an hour back.
DateTime chartStart(
  Iterable<QuotaReading> readings,
  DateTime start,
  DateTime end,
) {
  final hourBack = end.subtract(const Duration(hours: 1));
  if (readings.isEmpty) return start;
  return readings
      .map((item) => item.recordedAt)
      .fold(hourBack, (first, time) => time.isBefore(first) ? time : first);
}

String chartTime(BuildContext context, DateTime time, {bool exact = false}) {
  final local = time.toLocal();
  final day = MaterialLocalizations.of(context).formatShortMonthDay(local);
  final hour = TimeOfDay.fromDateTime(local).format(context);
  if (DateUtils.isSameDay(local, DateTime.now())) return hour;
  return exact ? '$day, $hour' : day;
}

/// Several quota lines on one time axis.
class LineChart extends StatelessWidget {
  const LineChart({
    super.key,
    required this.lines,
    required this.from,
    required this.to,
    required this.now,
    required this.height,
    this.empty = 'No readings in this range.',
    this.marker,
    this.onTouch,
  });
  final List<ChartLine> lines;
  final DateTime from, to, now;
  final double height;
  final String empty;

  /// Touched position on the time axis, from 0 to 1.
  final double? marker;
  final ValueChanged<double?>? onTouch;

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(context).textTheme.bodySmall;
    final blank = lines.every((line) => line.points.isEmpty);
    return Column(
      children: [
        _PercentAxis(
          height: height,
          child: LayoutBuilder(
            builder: (context, box) {
              void touch(PointerEvent event) => onTouch?.call(
                (event.localPosition.dx / box.maxWidth).clamp(0, 1),
              );
              return Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: touch,
                onPointerMove: touch,
                onPointerUp: (_) => onTouch?.call(null),
                onPointerCancel: (_) => onTouch?.call(null),
                child: Semantics(
                  label: 'Quota history, ${lines.length} lines',
                  child: CustomPaint(
                    size: Size.infinite,
                    painter: _LinesPainter(
                      lines,
                      from,
                      to,
                      context.colors.outlineVariant,
                      marker,
                      context.colors.onSurfaceVariant,
                    ),
                    child: blank
                        ? Center(
                            child: ColoredBox(
                              // Hides the grid line behind the words.
                              color: context.colors.surface,
                              child: Text(
                                ' $empty ',
                                textAlign: TextAlign.center,
                                style: small,
                              ),
                            ),
                          )
                        : null,
                  ),
                ),
              );
            },
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(chartTime(context, from), style: small),
            Text(
              to.isBefore(now)
                  ? chartTime(
                      context,
                      to.subtract(const Duration(milliseconds: 1)),
                    )
                  : 'Now',
              style: small,
            ),
          ],
        ),
      ],
    );
  }
}

/// A short piece of a line, for legends.
class LineSwatch extends StatelessWidget {
  const LineSwatch(this.color, {super.key, this.dashed = false});
  final Color color;
  final bool dashed;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (var i = 0; i < (dashed ? 3 : 1); i++)
        Container(
          width: dashed ? 5 : 21,
          height: 3,
          margin: EdgeInsets.only(left: i == 0 ? 0 : 3),
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
    ],
  );
}

class _LinesPainter extends CustomPainter {
  const _LinesPainter(
    this.lines,
    this.from,
    this.to,
    this.grid,
    this.marker,
    this.markerColor,
  );
  final List<ChartLine> lines;
  final DateTime from, to;
  final Color grid, markerColor;
  final double? marker;

  @override
  void paint(Canvas canvas, Size size) {
    _drawGrid(canvas, size, grid);
    final span = math.max(1, to.difference(from).inSeconds);
    Offset offset(QuotaReading reading) => Offset(
      size.width * reading.recordedAt.difference(from).inSeconds / span,
      size.height * (1 - reading.remaining / 100),
    );
    for (final line in lines) {
      if (line.points.isEmpty) continue;
      final path = Path();
      final fill = Paint()..color = line.color;
      for (final (i, point) in line.points.indexed) {
        final at = offset(point);
        final starts = i == 0 || _resetBetween(line.points[i - 1], point);
        final ends =
            i == line.points.length - 1 ||
            _resetBetween(point, line.points[i + 1]);
        starts ? path.moveTo(at.dx, at.dy) : path.lineTo(at.dx, at.dy);
        // A reading alone in its quota window has no line to show it.
        if (starts && ends) canvas.drawCircle(at, 2, fill);
      }
      final stroke = Paint()
        ..color = line.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round;
      if (line.dashed) {
        for (final metric in path.computeMetrics()) {
          for (var at = 0.0; at < metric.length; at += 8) {
            canvas.drawPath(metric.extractPath(at, at + 5), stroke);
          }
        }
      } else {
        canvas.drawPath(path, stroke);
      }
      canvas.drawCircle(offset(line.points.last), 4, fill);
    }
    if (marker case final marker?) {
      final x = size.width * marker;
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        Paint()..color = markerColor,
      );
    }
  }

  // The lines are rebuilt with their readings, so there is nothing to compare.
  @override
  bool shouldRepaint(covariant _LinesPainter oldDelegate) => true;
}
