import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

const accents = [Color(0xffd97757), Color(0xff006b5f), Color(0xff1d619d)];
// Checked for colour-blind separation in this order; append, never reorder.
const _series = [
  (Color(0xfff47230), Color(0xffe76624)),
  (Color(0xff257de0), Color(0xff338ced)),
  (Color(0xff00b894), Color(0xff00a888)),
  (Color(0xfff2a600), Color(0xffd28e05)),
  (Color(0xffee7fac), Color(0xffe24d8b)),
  (Color(0xff008a17), Color(0xff0aac23)),
  (Color(0xff6a4ce2), Color(0xff9887ef)),
  (Color(0xffec4647), Color(0xffeb6263)),
];

/// Names of the chart colours, in the same order.
const seriesNames = [
  'Orange',
  'Blue',
  'Teal',
  'Amber',
  'Pink',
  'Green',
  'Violet',
  'Red',
];
const motionCurve = Cubic(.2, 0, 0, 1);
const motionDuration = Duration(milliseconds: 280);

enum Tone { healthy, moderate, critical, reset, stale }

Tone quotaTone(int? remaining) => switch (remaining) {
  null => Tone.stale,
  < 20 => Tone.critical,
  <= 50 => Tone.moderate,
  _ => Tone.healthy,
};

extension Palette on BuildContext {
  ColorScheme get colors => Theme.of(this).colorScheme;
  bool get dark => Theme.of(this).brightness == Brightness.dark;

  /// Chart colour of an account.
  // shortcut: accounts after the eighth share grey, add small charts if anyone tracks that many.
  Color series(int slot) => slot >= _series.length
      ? colors.onSurfaceVariant
      : dark
      ? _series[slot].$2
      : _series[slot].$1;

  (Color, Color) tone(Tone tone) => switch ((dark, tone)) {
    (false, Tone.healthy) => (const Color(0xff1f6e4e), const Color(0xffe3f3ec)),
    (false, Tone.moderate) => (
      const Color(0xff8a5200),
      const Color(0xfffbf0dc),
    ),
    (false, Tone.critical) => (
      const Color(0xffaa3436),
      const Color(0xfffce8e8),
    ),
    (false, Tone.reset) => (const Color(0xff1d619d), const Color(0xffe5eff8)),
    (false, Tone.stale) => (const Color(0xff5e5f5a), const Color(0xffecece8)),
    (true, Tone.healthy) => (const Color(0xff6fdba8), const Color(0xff163326)),
    (true, Tone.moderate) => (const Color(0xffffb86b), const Color(0xff382714)),
    (true, Tone.critical) => (const Color(0xffffb3af), const Color(0xff3b1c1d)),
    (true, Tone.reset) => (const Color(0xff9ecaff), const Color(0xff1a2e42)),
    (true, Tone.stale) => (const Color(0xffacaba6), const Color(0xff2b2b28)),
  };
}

ThemeData quotaTheme(
  Brightness brightness,
  int accent, [
  int titleWeight = 800,
]) {
  final dark = brightness == Brightness.dark;
  final brand = accents[accent];
  final primary = switch ((dark, accent)) {
    (false, 0) => const Color(0xff99462a),
    (true, 0) => const Color(0xffffb59e),
    (true, 1) => const Color(0xff5edac7),
    (true, _) => const Color(0xff9ecaff),
    _ => brand,
  };
  final color = ColorScheme.fromSeed(seedColor: brand, brightness: brightness)
      .copyWith(
        primary: primary,
        onPrimary: dark ? const Color(0xff141413) : Colors.white,
        primaryContainer: brand,
        onPrimaryContainer: accent == 0
            ? const Color(0xff20201e)
            : Colors.white,
        secondaryContainer: dark
            ? const Color(0xff3a2822)
            : const Color(0xfff6e7e1),
        onSecondaryContainer: dark
            ? const Color(0xfff4b9a7)
            : const Color(0xff5c362a),
        surface: dark ? const Color(0xff1e1e1c) : Colors.white,
        onSurface: dark ? const Color(0xfff5f3ee) : const Color(0xff20201e),
        surfaceContainerLow: dark
            ? const Color(0xff1a1a18)
            : const Color(0xfff6f4ee),
        surfaceContainer: dark
            ? const Color(0xff262624)
            : const Color(0xfff1efe8),
        surfaceContainerHigh: dark
            ? const Color(0xff30302d)
            : const Color(0xffe9e6dd),
        onSurfaceVariant: dark
            ? const Color(0xffb5b3ac)
            : const Color(0xff575651),
        outline: dark ? const Color(0xff7e7d77) : const Color(0xff85837c),
        outlineVariant: dark
            ? const Color(0xff32322f)
            : const Color(0xffe2dfd5),
      );
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: color,
    fontFamily: 'Inter',
  );
  final heading = TextStyle(
    fontFamily: 'Manrope',
    fontWeight: FontWeight.w600,
    letterSpacing: -.2,
    color: color.onSurface,
  );
  final small = TextStyle(
    fontFamily: 'Inter',
    fontSize: 12,
    height: 1.33,
    letterSpacing: .1,
    color: color.onSurfaceVariant,
  );
  return base.copyWith(
    scaffoldBackgroundColor: dark
        ? const Color(0xff141413)
        : const Color(0xfffaf9f5),
    dividerTheme: DividerThemeData(
      color: color.outlineVariant,
      thickness: 1,
      space: 1,
    ),
    textTheme: base.textTheme.copyWith(
      headlineLarge: heading.copyWith(fontSize: 28, height: 1.21),
      headlineMedium: heading.copyWith(fontSize: 24, height: 1.25),
      // Page titles only; their weight is a setting.
      headlineSmall: heading.copyWith(
        fontSize: 18,
        height: 1.33,
        fontWeight: FontWeight.values[titleWeight ~/ 100 - 1],
      ),
      titleLarge: heading.copyWith(fontSize: 18, height: 1.33),
      titleMedium: TextStyle(
        fontFamily: 'Inter',
        color: color.onSurface,
        fontSize: 15,
        height: 1.33,
        letterSpacing: 0,
        fontWeight: FontWeight.w600,
      ),
      bodyMedium: TextStyle(
        fontFamily: 'Inter',
        color: color.onSurface,
        fontSize: 14,
        height: 1.43,
        letterSpacing: 0,
      ),
      bodySmall: small,
      labelLarge: const TextStyle(
        fontFamily: 'Inter',
        fontSize: 13,
        height: 1.38,
        letterSpacing: .1,
        fontWeight: FontWeight.w500,
      ),
    ),
    listTileTheme: ListTileThemeData(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      titleTextStyle: TextStyle(
        fontFamily: 'Inter',
        color: color.onSurface,
        fontSize: 15,
        height: 1.33,
        letterSpacing: 0,
        fontWeight: FontWeight.w600,
      ),
      subtitleTextStyle: small,
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: color.surface,
      hintStyle: TextStyle(fontSize: 14, color: color.onSurfaceVariant),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(24)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(24),
        borderSide: BorderSide(color: color.outlineVariant),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
    ),
  );
}

/// Text buttons whose label must line up with the edge of their container.
final flushButton = TextButton.styleFrom(
  padding: EdgeInsets.zero,
  minimumSize: const Size(48, 48),
);

TextStyle mono(
  BuildContext context, {
  double size = 12,
  Color? color,
  bool bold = false,
}) => TextStyle(
  fontFamily: 'JetBrains Mono',
  fontFamilyFallback: const ['monospace'],
  fontFeatures: const [FontFeature.tabularFigures()],
  fontSize: size,
  fontWeight: bold ? FontWeight.w600 : FontWeight.w500,
  color: color ?? context.colors.onSurfaceVariant,
);

class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
    this.color,
    this.border,
  });
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final Color? color;
  final Color? border;

  @override
  Widget build(BuildContext context) => Material(
    color: color ?? context.colors.surface,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(21),
      side: BorderSide(color: border ?? context.colors.outlineVariant),
    ),
    child: InkWell(
      onTap: onTap,
      child: Padding(padding: padding, child: child),
    ),
  );
}

class Badge extends StatelessWidget {
  const Badge(this.label, {super.key, this.tone = Tone.stale, this.icon});
  final String label;
  final Tone tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final (foreground, background) = context.tone(tone);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(30),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              DesignIcon(tone.name, icon!, size: 14),
              const SizedBox(width: 4),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.17,
                  letterSpacing: .2,
                  color: foreground,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class DesignIcon extends StatelessWidget {
  const DesignIcon(
    this.asset,
    this.fallback, {
    super.key,
    this.size = 20,
    this.tint,
  });
  final String asset;
  final IconData fallback;
  final double size;
  final Color? tint;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: SvgPicture.asset(
      'assets/figma/${asset}_${context.dark ? 'dark' : 'light'}.svg',
      fit: BoxFit.scaleDown,
      colorFilter: tint == null
          ? null
          : ColorFilter.mode(tint!, BlendMode.srcIn),
      errorBuilder: (_, _, _) => Icon(fallback, size: size, color: tint),
    ),
  );
}

class RoundAction extends StatelessWidget {
  const RoundAction(
    this.icon,
    this.label,
    this.onPressed, {
    super.key,
    this.primary = false,
    this.asset,
  });
  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final bool primary;
  final String? asset;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: label,
    onPressed: onPressed,
    style: IconButton.styleFrom(
      minimumSize: const Size(48, 48),
      backgroundColor: primary
          ? context.colors.primary
          : context.colors.surface,
      foregroundColor: primary
          ? context.colors.onPrimary
          : context.colors.onSurface,
      side: BorderSide(
        color: primary ? Colors.transparent : context.colors.outlineVariant,
      ),
    ),
    icon: asset == null ? Icon(icon, size: 21) : DesignIcon(asset!, icon),
  );
}

class QuotaHeader extends StatelessWidget {
  const QuotaHeader(
    this.title,
    this.subtitle, {
    super.key,
    this.sample = false,
    this.leading,
    this.actions = const [],
  });
  final String title;
  final String subtitle;
  final bool sample;
  final Widget? leading;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
    decoration: BoxDecoration(
      border: Border(bottom: BorderSide(color: context.colors.outlineVariant)),
    ),
    // Keeps the header the same height on tabs without 48dp actions.
    constraints: const BoxConstraints(minHeight: 77),
    child: Row(
      children: [
        leading ?? const ApertureMark(),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 5,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(title, style: Theme.of(context).textTheme.headlineSmall),
                  if (sample) const Badge('Sample Data'),
                ],
              ),
              Text(
                subtitle,
                style: mono(context),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        ...actions.map(
          (action) =>
              Padding(padding: const EdgeInsets.only(left: 4), child: action),
        ),
      ],
    ),
  );
}

class ApertureMark extends StatelessWidget {
  const ApertureMark({super.key});

  @override
  Widget build(BuildContext context) => Container(
    width: 36,
    height: 36,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: context.colors.primaryContainer,
      borderRadius: BorderRadius.circular(16),
    ),
    child: const DesignIcon('mark', Icons.camera_outlined),
  );
}

class Filters extends StatelessWidget {
  const Filters({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
  });
  final List<String> options;
  final int selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    // Chips scroll to the screen edge, not the page margin.
    clipBehavior: Clip.none,
    child: Row(
      children: [
        for (final (index, label) in options.indexed)
          Padding(
            padding: EdgeInsets.only(
              right: index == options.length - 1 ? 0 : 8,
            ),
            child: OutlinedButton(
              onPressed: () => onSelected(index),
              style: OutlinedButton.styleFrom(
                // Drawn at 36; the default tap target still pads touches to 48.
                minimumSize: const Size(48, 36),
                padding: const EdgeInsets.symmetric(horizontal: 15),
                foregroundColor: selected == index
                    ? context.colors.onPrimaryContainer
                    : context.colors.onSurface,
                backgroundColor: selected == index
                    ? context.colors.primaryContainer
                    : context.colors.surface,
                side: BorderSide(
                  color: selected == index
                      ? Colors.transparent
                      : context.colors.outlineVariant,
                ),
              ),
              child: label == 'Lowest first' || label == 'Default order'
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const DesignIcon('sort', Icons.sort, size: 18),
                        const SizedBox(width: 5),
                        Text(label),
                      ],
                    )
                  : Text(label),
            ),
          ),
      ],
    ),
  );
}

class Meter extends StatelessWidget {
  const Meter(
    this.percent, {
    super.key,
    this.height = 8,
    this.ring = false,
    this.color,
    this.cap = StrokeCap.round,
    this.track = true,
  });
  final int? percent;
  final double height;
  final bool ring;
  final Color? color;
  final StrokeCap cap;

  /// Whether the unfilled part is drawn.
  final bool track;

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    final foreground = color ?? context.tone(quotaTone(percent)).$1;
    final background = track
        ? context.colors.surfaceContainerHigh
        : Colors.transparent;
    return Semantics(
      value: percent == null ? 'Unavailable' : '$percent% remaining',
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: (percent ?? 0) / 100),
        duration: reduced ? Duration.zero : const Duration(milliseconds: 240),
        curve: motionCurve,
        builder: (context, value, _) => ring
            ? CircularProgressIndicator(
                value: value,
                color: foreground,
                backgroundColor: background,
                strokeWidth: height,
                strokeCap: cap,
              )
            : LinearProgressIndicator(
                value: value,
                color: foreground,
                backgroundColor: background,
                minHeight: height,
                borderRadius: BorderRadius.circular(20),
              ),
      ),
    );
  }
}

class QuotaRing extends StatelessWidget {
  const QuotaRing(
    this.percent, {
    super.key,
    this.size = 128,
    this.caption,
    this.color,
    this.track = true,
  });
  final int? percent;
  final double size;
  final String? caption;
  final Color? color;
  final bool track;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: Stack(
      fit: StackFit.expand,
      children: [
        Meter(
          percent,
          height: size >= 100 ? 9 : 6,
          ring: true,
          color: color,
          track: track,
        ),
        Padding(
          padding: EdgeInsets.all(size >= 100 ? 18 : 9),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  percent == null ? '—%' : '$percent%',
                  style: mono(
                    context,
                    size: size >= 100 ? 26 : 16,
                    bold: true,
                    color: context.colors.onSurface,
                  ),
                ),
                if (caption != null)
                  Text(caption!, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

/// Two quotas as one chart: [outer] around [inner].
class DoubleRing extends StatelessWidget {
  const DoubleRing({
    super.key,
    required this.outer,
    required this.inner,
    required this.outerColor,
    required this.innerColor,
    this.track = true,
  });
  final int? outer, inner;
  final Color outerColor, innerColor;
  final bool track;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 88,
    child: Stack(
      fit: StackFit.expand,
      children: [
        // Strokes are centred on the edge, so 12 apart leaves a gap of 4.
        for (final (inset, percent, color) in [
          (4.0, outer, outerColor),
          (16.0, inner, innerColor),
        ])
          Padding(
            padding: EdgeInsets.all(inset),
            child: Meter(percent, ring: true, color: color, track: track),
          ),
      ],
    ),
  );
}

/// The remaining share as a filled slice.
class QuotaPie extends StatelessWidget {
  const QuotaPie(this.percent, {super.key, this.size = 72});
  final int? percent;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    // A ring as thick as its radius leaves no hole.
    child: Padding(
      padding: EdgeInsets.all(size / 4),
      child: Meter(percent, height: size / 2, ring: true, cap: StrokeCap.butt),
    ),
  );
}

class PageList extends StatelessWidget {
  const PageList({
    super.key,
    required this.children,
    this.storageKey,
    this.onRefresh,
  });
  final List<Widget> children;
  final String? storageKey;
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    final list = ListView.separated(
      key: storageKey == null ? null : PageStorageKey(storageKey),
      physics: onRefresh == null ? null : const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      itemCount: children.length,
      itemBuilder: (context, index) => children[index],
      separatorBuilder: (context, index) => const SizedBox(height: 16),
    );
    return onRefresh == null
        ? list
        : RefreshIndicator(onRefresh: onRefresh!, child: list);
  }
}

/// Every bottom sheet covers the whole app, including the tab bar.
Future<T?> showQuotaSheet<T>(BuildContext context, WidgetBuilder builder) =>
    showModalBottomSheet<T>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: builder,
    );

/// Asks for one of [options]; returns its index.
Future<int?> pickOption(
  BuildContext context, {
  required String title,
  required List<String> options,
  required int selected,
  Widget Function(int index)? leading,
}) => showQuotaSheet<int>(
  context,
  (context) => SingleChildScrollView(
    padding: const EdgeInsets.only(bottom: 16),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text(title, style: Theme.of(context).textTheme.titleLarge),
        ),
        for (final (index, label) in options.indexed)
          ListTile(
            leading: leading?.call(index),
            title: Text(label),
            selected: index == selected,
            trailing: index == selected ? const Icon(Icons.check) : null,
            onTap: () => Navigator.pop(context, index),
          ),
      ],
    ),
  ),
);

/// Compact control showing the current choice; opens a picker.
class PickerPill extends StatelessWidget {
  const PickerPill(
    this.value, {
    super.key,
    required this.label,
    required this.onPressed,
    this.leading,
  });
  final String value, label;
  final VoidCallback onPressed;
  final Widget? leading;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    child: OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        // Drawn at 36; the default tap target still pads touches to 48.
        minimumSize: const Size(48, 36),
        padding: const EdgeInsets.only(left: 10, right: 6),
        foregroundColor: context.colors.onSurface,
        backgroundColor: context.colors.surface,
        side: BorderSide(color: context.colors.outlineVariant),
      ),
      child: Row(
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: 6)],
          Expanded(
            child: Text(value, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          const Icon(Icons.expand_more, size: 16),
        ],
      ),
    ),
  );
}
