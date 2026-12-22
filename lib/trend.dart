import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import 'design.dart';
import 'quota.dart';

/// When the drop since the last reset would reach 0%, from [sorted] readings
/// (oldest first). Null when quota is not falling or the estimate is unusable.
DateTime? estimateEmpty(List<QuotaReading> sorted, DateTime now) {
  final latest = sorted.lastOrNull;
  if (latest == null || latest.remaining <= 0 || latest.expiredAt(now)) {
    return null;
  }
  var first = sorted.length - 1;
  while (first > 0 &&
      sorted[first - 1].remaining >= sorted[first].remaining &&
      !_resetBetween(sorted[first - 1], sorted[first])) {
    first--;
  }
  final drop = sorted[first].remaining - latest.remaining;
  if (drop <= 0) return null;
  final span = latest.recordedAt.difference(sorted[first].recordedAt);
  final empty = latest.recordedAt.add(span * (latest.remaining / drop));
  return empty.isAfter(now) ? empty : null;
}

class TrendPanel extends StatelessWidget {
  const TrendPanel({
    super.key,
    required this.title,
    required this.subtitle,
    required this.readings,
    this.showForecast = false,
    this.popupHeight,
  });
  final String title;
  final String subtitle;
  final List<QuotaReading> readings;
  final bool showForecast;

  /// Chart height inside the popup; null on the page.
  final double? popupHeight;

  @override
  Widget build(BuildContext context) {
    final sorted = [...readings]
      ..sort((a, b) => a.recordedAt.compareTo(b.recordedAt));
    final latest = sorted.lastOrNull;
    final now = DateTime.now();
    final empty = showForecast ? estimateEmpty(sorted, now) : null;
    Duration? forecast;
    String? estimate;
    if (empty != null) {
      if (latest!.resetsAt?.isAfter(empty) == false) {
        estimate = 'Resets before 0%';
      } else if (empty.difference(now) <= const Duration(days: 7)) {
        forecast = empty.difference(latest.recordedAt);
        estimate = 'Est. 0% in ${countdown(empty, now)}';
      }
    }
    return ChartPanel(
      title: title,
      subtitle: subtitle,
      onExpand: popupHeight != null
          ? null
          : () => showChartPopup(
              context,
              .6,
              (context, height) => TrendPanel(
                title: title,
                subtitle: subtitle,
                readings: readings,
                showForecast: showForecast,
                popupHeight: height,
              ),
            ),
      builder: (context, zoom) => latest == null
          ? const SizedBox(
              height: 96,
              child: Center(child: Text('No readings in this range.')),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _PercentAxis(
                  height: popupHeight ?? 92,
                  view: zoom.value,
                  child: _ChartTouch(
                    zoom: zoom,
                    child: Semantics(
                      label:
                          'Quota history, ${sorted.length} readings. Last reading ${latest.remaining} percent.${estimate == null ? '' : ' $estimate.'}',
                      child: CustomPaint(
                        size: Size.infinite,
                        painter: _TrendPainter(
                          sorted,
                          context.colors.primary,
                          context.colors.outlineVariant,
                          forecast,
                          zoom.value,
                        ),
                      ),
                    ),
                  ),
                ),
                _TimeAxis(
                  from: sorted.first.recordedAt,
                  to: latest.recordedAt.add(forecast ?? Duration.zero),
                  view: zoom.value,
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Flexible(
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: '●  ',
                              style: TextStyle(color: context.colors.primary),
                            ),
                            const TextSpan(text: 'Recorded  '),
                            TextSpan(
                              text: '${latest.remaining}% last',
                              style: mono(
                                context,
                                color: context
                                    .tone(quotaTone(latest.remaining))
                                    .$1,
                              ),
                            ),
                          ],
                        ),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                    if (estimate != null) ...[
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          estimate,
                          textAlign: TextAlign.end,
                          style: mono(context),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
    );
  }
}

/// The part of a chart on screen, as fractions of its time (x) and percent (y)
/// axes.
class ChartZoom extends ValueNotifier<Rect> {
  ChartZoom() : super(full);
  static const full = Rect.fromLTWH(0, 0, 1, 1);

  bool get active => value != full;
  void reset() => value = full;

  /// Follows two fingers from [before] to [after] on a plot of [size]. Each
  /// axis zooms by itself, and what is between the fingers stays there.
  void pinch((Offset, Offset) before, (Offset, Offset) after, Size size) {
    (double, double) axis(
      double start,
      double extent,
      double length,
      double least,
      double Function(Offset) along,
    ) {
      final (a, b) = (along(before.$1), along(before.$2));
      final (c, d) = (along(after.$1), along(after.$2));
      final (was, isNow) = ((a - b).abs(), (c - d).abs());
      // Fingers level on this axis would make tiny moves zoom wildly.
      final scale = was < 32 || isNow < 32 ? 1.0 : was / isNow;
      final next = (extent * scale).clamp(least, 1.0);
      final held = start + extent * (a + b) / 2 / length;
      return ((held - next * (c + d) / 2 / length).clamp(0.0, 1 - next), next);
    }

    final (left, width) = axis(
      value.left,
      value.width,
      size.width,
      1 / 20,
      (at) => at.dx,
    );
    final (top, height) = axis(
      value.top,
      value.height,
      size.height,
      1 / 10,
      (at) => at.dy,
    );
    value = Rect.fromLTWH(left, top, width, height);
  }
}

/// Wins the touch from the page scroll once a second finger is down.
class _TwoFingerRecognizer extends OneSequenceGestureRecognizer {
  int _down = 0;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    if (++_down >= 2) resolve(GestureDisposition.accepted);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerUpEvent || event is PointerCancelEvent) {
      _down--;
      stopTrackingPointer(event.pointer);
    }
  }

  @override
  void didStopTrackingLastPointer(int pointer) {}

  @override
  String get debugDescription => 'two fingers';
}

/// One finger reads the chart, two fingers zoom and drag it.
class _ChartTouch extends StatefulWidget {
  const _ChartTouch({required this.child, this.zoom, this.onTouch});
  final Widget child;
  final ChartZoom? zoom;

  /// Touched position on the time axis, from 0 to 1.
  final ValueChanged<double?>? onTouch;

  @override
  State<_ChartTouch> createState() => _ChartTouchState();
}

class _ChartTouchState extends State<_ChartTouch> {
  final fingers = <int, Offset>{};
  bool pinched = false;

  void read(Offset at) {
    final view = widget.zoom?.value ?? ChartZoom.full;
    widget.onTouch?.call(
      view.left + view.width * (at.dx / context.size!.width).clamp(0, 1),
    );
  }

  void down(PointerDownEvent event) {
    fingers[event.pointer] = event.localPosition;
    if (fingers.length > 1 && widget.zoom != null) {
      pinched = true;
      widget.onTouch?.call(null);
    } else {
      read(event.localPosition);
    }
  }

  void move(PointerMoveEvent event) {
    if (!fingers.containsKey(event.pointer)) return;
    final before = fingers.values.toList();
    fingers[event.pointer] = event.localPosition;
    if (!pinched) {
      read(event.localPosition);
    } else if (fingers.length == 2) {
      final after = fingers.values.toList();
      widget.zoom?.pinch(
        (before[0], before[1]),
        (after[0], after[1]),
        context.size!,
      );
    }
  }

  void up(PointerEvent event) {
    fingers.remove(event.pointer);
    if (fingers.isEmpty) pinched = false;
    widget.onTouch?.call(null);
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.opaque,
    onPointerDown: down,
    onPointerMove: move,
    onPointerUp: up,
    onPointerCancel: up,
    child: RawGestureDetector(
      gestures: {
        if (widget.zoom != null)
          _TwoFingerRecognizer:
              GestureRecognizerFactoryWithHandlers<_TwoFingerRecognizer>(
                _TwoFingerRecognizer.new,
                (_) {},
              ),
      },
      child: widget.child,
    ),
  );
}

/// A card around a zoomable chart, on the page or in its popup.
class ChartPanel extends StatefulWidget {
  const ChartPanel({
    super.key,
    required this.title,
    required this.subtitle,
    required this.onExpand,
    required this.builder,
    this.subtitleLines,
  });
  final String title, subtitle;
  final int? subtitleLines;

  /// Null in the popup, which gets a close button instead.
  final VoidCallback? onExpand;
  final Widget Function(BuildContext context, ChartZoom zoom) builder;

  @override
  State<ChartPanel> createState() => _ChartPanelState();
}

class _ChartPanelState extends State<ChartPanel> {
  final zoom = ChartZoom();

  @override
  void dispose() {
    zoom.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Panel(
    // The 48 px buttons already add 6 above and below the heading.
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
    child: ListenableBuilder(
      listenable: zoom,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.title,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text(
                      widget.subtitle,
                      maxLines: widget.subtitleLines,
                      overflow: widget.subtitleLines == null
                          ? null
                          : TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              if (zoom.active)
                IconButton(
                  tooltip: 'Reset zoom',
                  onPressed: zoom.reset,
                  icon: const Icon(Icons.zoom_out_map, size: 21),
                )
              else
                // Keeps the text from rewrapping when a pinch starts.
                const SizedBox(width: 48),
              IconButton(
                tooltip: widget.onExpand == null
                    ? 'Close chart'
                    : 'Expand chart',
                onPressed: widget.onExpand ?? () => Navigator.pop(context),
                icon: Icon(
                  widget.onExpand == null ? Icons.close : Icons.open_in_full,
                  size: 21,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          widget.builder(context, zoom),
        ],
      ),
    ),
  );
}

/// Shows a chart over the whole app; the chart gets [share] of the height.
Future<void> showChartPopup(
  BuildContext context,
  double share,
  Widget Function(BuildContext context, double height) builder,
) => showDialog<void>(
  context: context,
  builder: (context) => Dialog(
    insetPadding: const EdgeInsets.all(12),
    backgroundColor: Colors.transparent,
    elevation: 0,
    child: LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        child: builder(context, math.max(220, box.maxHeight * share)),
      ),
    ),
  ),
);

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
  const _PercentAxis({
    required this.height,
    required this.view,
    required this.child,
  });
  final double height;
  final Rect view;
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
            for (final at in [view.top, view.center.dy, view.bottom])
              Text(
                // Always four wide, so zooming never resizes the plot.
                '${(100 * (1 - at)).round()}%'.padLeft(4),
                style: mono(context, size: 10).copyWith(height: 1.3),
              ),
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

/// The times at both ends of the visible part of a chart.
class _TimeAxis extends StatelessWidget {
  const _TimeAxis({
    required this.from,
    required this.to,
    required this.view,
    this.endLabel,
  });
  final DateTime from, to;
  final Rect view;

  /// Replaces the time at the far end.
  final String? endLabel;

  @override
  Widget build(BuildContext context) {
    String label(double at) => chartTime(
      context,
      from.add(to.difference(from) * at),
      exact: view.width < 1,
    );
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        for (final text in [
          label(view.left),
          // Rounding can leave the far end just short of 1.
          view.right > .999 ? endLabel ?? label(1) : label(view.right),
        ])
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
      ],
    );
  }
}

/// Where a point at [time] (0 to 1) and [percent] is on a plot showing [view].
Offset _place(Rect view, Size size, double time, num percent) => Offset(
  size.width * (time - view.left) / view.width,
  size.height * (1 - percent / 100 - view.top) / view.height,
);

/// Keeps zoomed lines inside the plot, with room for the dots on its edge.
void _clipPlot(Canvas canvas, Size size) =>
    canvas.clipRect((Offset.zero & size).inflate(4));

void _drawDashed(Canvas canvas, Path path, Paint stroke) {
  for (final metric in path.computeMetrics()) {
    for (var at = 0.0; at < metric.length; at += 8) {
      canvas.drawPath(metric.extractPath(at, at + 5), stroke);
    }
  }
}

class _TrendPainter extends CustomPainter {
  const _TrendPainter(
    this.points,
    this.accent,
    this.grid,
    this.forecast,
    this.view,
  );
  final List<QuotaReading> points;
  final Color accent, grid;
  final Duration? forecast;
  final Rect view;

  @override
  void paint(Canvas canvas, Size size) {
    _drawGrid(canvas, size, grid);
    _clipPlot(canvas, size);
    final span = math.max(
      1,
      points.last.recordedAt.difference(points.first.recordedAt).inSeconds,
    );
    final scale = span + (forecast?.inSeconds ?? 0);
    Offset offset(QuotaReading reading) => _place(
      view,
      size,
      reading.recordedAt.difference(points.first.recordedAt).inSeconds / scale,
      reading.remaining,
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
      final end = _place(view, size, 1, 0);
      canvas.drawPath(
        Path()
          ..moveTo(last.dx, end.dy)
          ..lineTo(last.dx, last.dy)
          ..lineTo(end.dx, end.dy)
          ..close(),
        Paint()..color = accent.withValues(alpha: .06),
      );
      // A wide pale line under thin dashes looks like glass.
      canvas.drawLine(
        last,
        end,
        Paint()
          ..color = accent.withValues(alpha: .12)
          ..strokeWidth = 6
          ..strokeCap = StrokeCap.round,
      );
      _drawDashed(
        canvas,
        Path()
          ..moveTo(last.dx, last.dy)
          ..lineTo(end.dx, end.dy),
        Paint()
          ..color = accent.withValues(alpha: .5)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _TrendPainter oldDelegate) =>
      oldDelegate.points != points ||
      oldDelegate.accent != accent ||
      oldDelegate.grid != grid ||
      oldDelegate.forecast != forecast ||
      oldDelegate.view != view;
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
    this.zoom,
  });
  final List<ChartLine> lines;
  final DateTime from, to, now;
  final double height;
  final String empty;

  /// Touched position on the time axis, from 0 to 1.
  final double? marker;
  final ValueChanged<double?>? onTouch;

  /// Lets two fingers zoom the chart. The parent rebuilds when it changes.
  final ChartZoom? zoom;

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(context).textTheme.bodySmall;
    final view = zoom?.value ?? ChartZoom.full;
    final blank = lines.every((line) => line.points.isEmpty);
    return Column(
      children: [
        _PercentAxis(
          height: height,
          view: view,
          child: _ChartTouch(
            zoom: zoom,
            onTouch: onTouch,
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
                  view,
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
          ),
        ),
        _TimeAxis(
          from: from,
          to: to,
          view: view,
          endLabel: to.isBefore(now)
              ? chartTime(context, to.subtract(const Duration(milliseconds: 1)))
              : 'Now',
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
    this.view,
  );
  final List<ChartLine> lines;
  final DateTime from, to;
  final Color grid, markerColor;
  final double? marker;
  final Rect view;

  @override
  void paint(Canvas canvas, Size size) {
    _drawGrid(canvas, size, grid);
    _clipPlot(canvas, size);
    final span = math.max(1, to.difference(from).inSeconds);
    Offset offset(QuotaReading reading) => _place(
      view,
      size,
      reading.recordedAt.difference(from).inSeconds / span,
      reading.remaining,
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
        _drawDashed(canvas, path, stroke);
      } else {
        canvas.drawPath(path, stroke);
      }
      canvas.drawCircle(offset(line.points.last), 4, fill);
    }
    if (marker case final marker?) {
      final x = _place(view, size, marker, 0).dx;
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
