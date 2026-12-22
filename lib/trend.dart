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
            Row(
              children: [
                SizedBox(
                  // One label taller than the chart, so labels centre on lines.
                  height: 92 + MediaQuery.textScalerOf(context).scale(10) * 1.3,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (final label in ['100%', '50%', '0%'])
                        Text(
                          label,
                          style: mono(context, size: 10).copyWith(height: 1.3),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Semantics(
                    label:
                        'Quota history, ${sorted.length} readings. Last reading ${latest?.remaining} percent.',
                    child: SizedBox(
                      height: 92,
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
                ),
              ],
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

class _TrendPainter extends CustomPainter {
  const _TrendPainter(this.points, this.accent, this.grid, this.forecast);
  final List<QuotaReading> points;
  final Color accent, grid;
  final Duration? forecast;

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()..color = grid;
    for (final ratio in [0.0, .5, 1.0]) {
      final y = size.height * ratio;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }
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
      if (points[i - 1].resetsAt?.isBefore(points[i].recordedAt) == true) {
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
