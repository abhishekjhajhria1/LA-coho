import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/i18n.dart';

/// RepUp's design language: near-black canvas, warm ivory type, one
/// champagne accent, hairline structure and a serif display face.
abstract final class Luxe {
  // Canvas and surfaces.
  static const ink = Color(0xFF0A0A0B);
  static const surface = Color(0xFF131314);
  static const raised = Color(0xFF1B1B1D);
  static const line = Color(0xFF29292C);
  static const lineStrong = Color(0xFF3A3A3E);

  // Type.
  static const ivory = Color(0xFFF2EEE6);
  static const stone = Color(0xFFA7A195);
  static const ash = Color(0xFF6D6961);

  // Accents, used sparingly.
  static const gold = Color(0xFFCFB27C);
  static const goldDim = Color(0xFF8A7752);
  static const sage = Color(0xFF9CB9A0);
  static const ember = Color(0xFFD98E72);

  static const serif = 'Instrument Serif';
  static const sans = 'Inter';

  /// For scripts Inter and Instrument Serif lack (Hindi). Phones fall back
  /// to their own fonts anyway; naming one keeps renders consistent.
  static const fallback = ['Noto Sans Devanagari'];

  static const radius = 22.0;
  static const radiusSmall = 14.0;
  static const gutter = 24.0;

  /// Large serif numerals and headlines.
  static TextStyle display(
    double size, {
    Color color = ivory,
    double? height,
  }) => TextStyle(
    fontFamily: serif,
    fontFamilyFallback: fallback,
    fontSize: size,
    height: height ?? 1.0,
    color: color,
    letterSpacing: -0.5,
  );

  /// Small uppercase label above a section or value.
  static const eyebrow = TextStyle(
    fontFamily: sans,
    fontFamilyFallback: fallback,
    fontSize: 11,
    fontWeight: FontWeight.w600,
    letterSpacing: 1.8,
    color: stone,
  );

  static const tabular = [FontFeature.tabularFigures()];

  /// Wide tracking suits uppercase Latin labels but breaks up Devanagari.
  static double tracking(double latin) =>
      currentLanguage == AppLanguage.hi ? 0.2 : latin;
}

ThemeData buildLuxeTheme() {
  const scheme = ColorScheme(
    brightness: Brightness.dark,
    primary: Luxe.ivory,
    onPrimary: Luxe.ink,
    secondary: Luxe.gold,
    onSecondary: Luxe.ink,
    tertiary: Luxe.sage,
    onTertiary: Luxe.ink,
    error: Luxe.ember,
    onError: Luxe.ink,
    surface: Luxe.ink,
    onSurface: Luxe.ivory,
    onSurfaceVariant: Luxe.stone,
    surfaceContainerLowest: Luxe.ink,
    surfaceContainerLow: Luxe.surface,
    surfaceContainer: Luxe.surface,
    surfaceContainerHigh: Luxe.raised,
    surfaceContainerHighest: Luxe.raised,
    outline: Luxe.lineStrong,
    outlineVariant: Luxe.line,
    inverseSurface: Luxe.ivory,
    onInverseSurface: Luxe.ink,
    shadow: Colors.black,
    scrim: Colors.black,
  );
  const sans = Luxe.sans;
  final text = const TextTheme(
    displayLarge: TextStyle(
      fontFamilyFallback: Luxe.fallback,
      fontFamily: Luxe.serif,
      fontSize: 64,
      height: 1,
    ),
    displayMedium: TextStyle(
      fontFamilyFallback: Luxe.fallback,
      fontFamily: Luxe.serif,
      fontSize: 48,
      height: 1,
    ),
    displaySmall: TextStyle(
      fontFamilyFallback: Luxe.fallback,
      fontFamily: Luxe.serif,
      fontSize: 38,
      height: 1.05,
    ),
    headlineLarge: TextStyle(
      fontFamilyFallback: Luxe.fallback,
      fontFamily: Luxe.serif,
      fontSize: 34,
      height: 1.1,
    ),
    headlineMedium: TextStyle(
      fontFamilyFallback: Luxe.fallback,
      fontFamily: Luxe.serif,
      fontSize: 28,
      height: 1.1,
    ),
    headlineSmall: TextStyle(
      fontFamilyFallback: Luxe.fallback,
      fontFamily: Luxe.serif,
      fontSize: 24,
      height: 1.15,
    ),
    titleLarge: TextStyle(
      fontFamilyFallback: Luxe.fallback,
      fontFamily: sans,
      fontSize: 18,
      fontWeight: FontWeight.w600,
    ),
    titleMedium: TextStyle(
      fontFamilyFallback: Luxe.fallback,
      fontFamily: sans,
      fontSize: 16,
      fontWeight: FontWeight.w500,
    ),
    titleSmall: TextStyle(
      fontFamilyFallback: Luxe.fallback,
      fontFamily: sans,
      fontSize: 14,
      fontWeight: FontWeight.w500,
    ),
    bodyLarge: TextStyle(
      fontFamilyFallback: Luxe.fallback,
      fontFamily: sans,
      fontSize: 16,
      height: 1.45,
    ),
    bodyMedium: TextStyle(
      fontFamilyFallback: Luxe.fallback,
      fontFamily: sans,
      fontSize: 14,
      height: 1.45,
    ),
    bodySmall: TextStyle(
      fontFamilyFallback: Luxe.fallback,
      fontFamily: sans,
      fontSize: 12,
      height: 1.4,
      color: Luxe.stone,
    ),
    labelLarge: TextStyle(
      fontFamilyFallback: Luxe.fallback,
      fontFamily: sans,
      fontSize: 15,
      fontWeight: FontWeight.w600,
    ),
    labelMedium: TextStyle(
      fontFamilyFallback: Luxe.fallback,
      fontFamily: sans,
      fontSize: 13,
      fontWeight: FontWeight.w500,
    ),
    labelSmall: TextStyle(
      fontFamilyFallback: Luxe.fallback,
      fontFamily: sans,
      fontSize: 11,
      fontWeight: FontWeight.w600,
      letterSpacing: 1.2,
    ),
  ).apply(bodyColor: Luxe.ivory, displayColor: Luxe.ivory, fontFamily: sans);

  final pill = RoundedRectangleBorder(borderRadius: BorderRadius.circular(100));
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: sans,
    fontFamilyFallback: Luxe.fallback,
    textTheme: text.copyWith(
      displayLarge: text.displayLarge?.copyWith(fontFamily: Luxe.serif),
      displayMedium: text.displayMedium?.copyWith(fontFamily: Luxe.serif),
      displaySmall: text.displaySmall?.copyWith(fontFamily: Luxe.serif),
      headlineLarge: text.headlineLarge?.copyWith(fontFamily: Luxe.serif),
      headlineMedium: text.headlineMedium?.copyWith(fontFamily: Luxe.serif),
      headlineSmall: text.headlineSmall?.copyWith(fontFamily: Luxe.serif),
    ),
    scaffoldBackgroundColor: Luxe.ink,
    canvasColor: Luxe.ink,
    splashFactory: InkSparkle.splashFactory,
    dividerTheme: const DividerThemeData(
      color: Luxe.line,
      thickness: 1,
      space: 1,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: Luxe.ink,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: true,
      foregroundColor: Luxe.ivory,
      systemOverlayStyle: SystemUiOverlayStyle.light,
      titleTextStyle: TextStyle(
        fontFamilyFallback: Luxe.fallback,
        fontFamily: Luxe.sans,
        fontSize: 13,
        fontWeight: FontWeight.w600,
        letterSpacing: 2,
        color: Luxe.ivory,
      ),
    ),
    cardTheme: CardThemeData(
      color: Luxe.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Luxe.radius),
        side: const BorderSide(color: Luxe.line),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: Luxe.ivory,
        foregroundColor: Luxe.ink,
        disabledBackgroundColor: Luxe.raised,
        disabledForegroundColor: Luxe.ash,
        minimumSize: const Size.fromHeight(56),
        textStyle: const TextStyle(
          fontFamilyFallback: Luxe.fallback,
          fontFamily: Luxe.sans,
          fontSize: 15,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.2,
        ),
        shape: pill,
        elevation: 0,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: Luxe.ivory,
        minimumSize: const Size.fromHeight(52),
        side: const BorderSide(color: Luxe.lineStrong),
        textStyle: const TextStyle(
          fontFamilyFallback: Luxe.fallback,
          fontFamily: Luxe.sans,
          fontSize: 15,
          fontWeight: FontWeight.w500,
        ),
        shape: pill,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: Luxe.gold,
        textStyle: const TextStyle(
          fontFamilyFallback: Luxe.fallback,
          fontFamily: Luxe.sans,
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(foregroundColor: Luxe.ivory),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: Colors.transparent,
      selectedColor: Luxe.ivory,
      disabledColor: Luxe.surface,
      side: const BorderSide(color: Luxe.line),
      shape: pill,
      labelStyle: const TextStyle(
        fontFamilyFallback: Luxe.fallback,
        fontFamily: Luxe.sans,
        fontSize: 13,
        fontWeight: FontWeight.w500,
        color: Luxe.ivory,
      ),
      secondaryLabelStyle: const TextStyle(
        fontFamilyFallback: Luxe.fallback,
        fontFamily: Luxe.sans,
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: Luxe.ink,
      ),
      showCheckmark: false,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: ButtonStyle(
        side: const WidgetStatePropertyAll(BorderSide(color: Luxe.line)),
        backgroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected)
              ? Luxe.ivory
              : Colors.transparent,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? Luxe.ink : Luxe.stone,
        ),
        textStyle: const WidgetStatePropertyAll(
          TextStyle(
            fontFamilyFallback: Luxe.fallback,
            fontFamily: Luxe.sans,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? Luxe.ink : Luxe.stone,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? Luxe.gold : Luxe.raised,
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
    ),
    sliderTheme: const SliderThemeData(
      activeTrackColor: Luxe.gold,
      inactiveTrackColor: Luxe.line,
      thumbColor: Luxe.ivory,
      trackHeight: 2,
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: Luxe.gold,
      linearTrackColor: Luxe.line,
      circularTrackColor: Luxe.line,
    ),
    listTileTheme: const ListTileThemeData(
      iconColor: Luxe.stone,
      textColor: Luxe.ivory,
      contentPadding: EdgeInsets.zero,
      titleTextStyle: TextStyle(
        fontFamilyFallback: Luxe.fallback,
        fontFamily: Luxe.sans,
        fontSize: 15,
        fontWeight: FontWeight.w500,
        color: Luxe.ivory,
      ),
      subtitleTextStyle: TextStyle(
        fontFamilyFallback: Luxe.fallback,
        fontFamily: Luxe.sans,
        fontSize: 13,
        color: Luxe.stone,
        height: 1.35,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Luxe.surface,
      labelStyle: const TextStyle(
        fontFamilyFallback: Luxe.fallback,
        color: Luxe.stone,
      ),
      hintStyle: const TextStyle(
        fontFamilyFallback: Luxe.fallback,
        color: Luxe.ash,
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Luxe.radiusSmall),
        borderSide: const BorderSide(color: Luxe.line),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Luxe.radiusSmall),
        borderSide: const BorderSide(color: Luxe.line),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(Luxe.radiusSmall),
        borderSide: const BorderSide(color: Luxe.gold),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Luxe.surface,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Luxe.radius),
        side: const BorderSide(color: Luxe.line),
      ),
      titleTextStyle: const TextStyle(
        fontFamilyFallback: Luxe.fallback,
        fontFamily: Luxe.serif,
        fontSize: 26,
        color: Luxe.ivory,
      ),
      contentTextStyle: const TextStyle(
        fontFamilyFallback: Luxe.fallback,
        fontFamily: Luxe.sans,
        fontSize: 14,
        color: Luxe.stone,
        height: 1.45,
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Luxe.surface,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      dragHandleColor: Luxe.lineStrong,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: Luxe.ivory,
      contentTextStyle: const TextStyle(
        fontFamilyFallback: Luxe.fallback,
        fontFamily: Luxe.sans,
        color: Luxe.ink,
        fontWeight: FontWeight.w500,
      ),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Luxe.radiusSmall),
      ),
    ),
    tabBarTheme: const TabBarThemeData(
      labelColor: Luxe.ivory,
      unselectedLabelColor: Luxe.ash,
      indicatorColor: Luxe.gold,
      dividerColor: Luxe.line,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: Luxe.raised,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Luxe.radiusSmall),
        side: const BorderSide(color: Luxe.line),
      ),
    ),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: Luxe.raised,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Luxe.line),
      ),
      textStyle: const TextStyle(
        fontFamilyFallback: Luxe.fallback,
        color: Luxe.ivory,
        fontSize: 12,
      ),
    ),
  );
}

// ── Components ─────────────────────────────────────────────────────────────

/// Uppercase, tracked label.
class Eyebrow extends StatelessWidget {
  const Eyebrow(this.text, {super.key, this.color = Luxe.stone});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Text(
    t(text).toUpperCase(),
    style: Luxe.eyebrow.copyWith(
      color: color,
      letterSpacing: Luxe.tracking(1.8),
    ),
  );
}

/// Screen header: eyebrow over a serif headline, with optional actions.
class PageHeader extends StatelessWidget {
  const PageHeader({
    super.key,
    this.eyebrow,
    required this.title,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(Luxe.gutter, 12, Luxe.gutter, 20),
  });
  final String? eyebrow;
  final String title;
  final Widget? trailing;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Padding(
    padding: padding,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (eyebrow != null) ...[
                Eyebrow(eyebrow!),
                const SizedBox(height: 10),
              ],
              Text(t(title), style: Luxe.display(40, height: 1.05)),
            ],
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

/// Section title with an optional action on the right.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key, this.action, this.onAction});
  final String title;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(Luxe.gutter, 28, Luxe.gutter, 14),
    child: Row(
      children: [
        Expanded(child: Eyebrow(title)),
        if (action != null)
          GestureDetector(
            onTap: onAction,
            child: Text(
              t(action!),
              style: const TextStyle(
                color: Luxe.gold,
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
      ],
    ),
  );
}

/// A quiet surface with a hairline border.
class LuxeCard extends StatelessWidget {
  const LuxeCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(20),
    this.color = Luxe.surface,
    this.borderColor = Luxe.line,
    this.radius = Luxe.radius,
  });
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsets padding;
  final Color color;
  final Color borderColor;
  final double radius;

  @override
  Widget build(BuildContext context) => Material(
    color: color,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
      side: BorderSide(color: borderColor),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(padding: padding, child: child),
    ),
  );
}

/// A value in serif numerals with a label underneath.
class StatBlock extends StatelessWidget {
  const StatBlock({
    super.key,
    required this.value,
    required this.label,
    this.size = 34,
    this.color = Luxe.ivory,
    this.crossAxisAlignment = CrossAxisAlignment.start,
  });
  final String value;
  final String label;
  final double size;
  final Color color;
  final CrossAxisAlignment crossAxisAlignment;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: crossAxisAlignment,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        value,
        maxLines: 1,
        style: Luxe.display(
          size,
          color: color,
        ).copyWith(fontFeatures: Luxe.tabular),
      ),
      const SizedBox(height: 8),
      Eyebrow(label),
    ],
  );
}

/// Pill-shaped choice used for filters and options.
class LuxeChoice extends StatelessWidget {
  const LuxeChoice({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    selected: selected,
    button: true,
    child: GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? Luxe.ivory : Colors.transparent,
          borderRadius: BorderRadius.circular(100),
          border: Border.all(color: selected ? Luxe.ivory : Luxe.line),
        ),
        child: Text(
          t(label),
          style: TextStyle(
            fontSize: 13,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? Luxe.ink : Luxe.stone,
          ),
        ),
      ),
    ),
  );
}

/// A row in a settings-style list, separated by hairlines.
class LuxeRow extends StatelessWidget {
  const LuxeRow({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onTap,
    this.showChevron = false,
  });
  final String title;
  final String? subtitle;
  final IconData? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool showChevron;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Luxe.gutter,
        vertical: 16,
      ),
      child: Row(
        children: [
          if (leading != null) ...[
            Icon(leading, size: 20, color: Luxe.stone),
            const SizedBox(width: 16),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  t(title),
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    t(subtitle!),
                    style: const TextStyle(
                      fontSize: 13,
                      color: Luxe.stone,
                      height: 1.35,
                    ),
                  ),
                ],
              ],
            ),
          ),
          ?trailing,
          if (showChevron)
            const Icon(Icons.chevron_right_rounded, color: Luxe.ash, size: 20),
        ],
      ),
    ),
  );
}

/// A thin progress bar.
class HairlineProgress extends StatelessWidget {
  const HairlineProgress({
    super.key,
    required this.value,
    this.color = Luxe.gold,
    this.height = 3,
  });
  final double value;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(height),
    child: LinearProgressIndicator(
      value: value.clamp(0.0, 1.0),
      minHeight: height,
      color: color,
      backgroundColor: Luxe.line,
    ),
  );
}

/// Circular emblem for an icon, used for exercises and features.
class Emblem extends StatelessWidget {
  const Emblem(
    this.icon, {
    super.key,
    this.size = 48,
    this.color = Luxe.ivory,
    this.background = Luxe.raised,
  });
  final IconData icon;
  final double size;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: background,
      shape: BoxShape.circle,
      border: Border.all(color: Luxe.line),
    ),
    child: Icon(icon, color: color, size: size * 0.46),
  );
}

/// A modal sheet with a serif title.
Future<R?> showLuxeSheet<R>(
  BuildContext context, {
  required String title,
  String? message,
  required List<Widget> children,
}) {
  return showModalBottomSheet<R>(
    context: context,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Luxe.gutter, 0, Luxe.gutter, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(t(title), style: Luxe.display(30, height: 1.1)),
            if (message != null) ...[
              const SizedBox(height: 10),
              Text(
                t(message),
                style: const TextStyle(color: Luxe.stone, height: 1.45),
              ),
            ],
            const SizedBox(height: 24),
            ...children,
          ],
        ),
      ),
    ),
  );
}

/// Short confirmation at the bottom of the screen.
void showLuxeToast(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(t(message))));
}
