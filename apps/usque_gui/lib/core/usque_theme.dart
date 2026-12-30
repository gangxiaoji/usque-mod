import 'package:flutter/material.dart';

import 'usque_motion.dart';

/// Typeface roles.
///
/// Space Grotesk carries display copy and readouts, Manrope carries the
/// interface, IBM Plex Mono carries machine values such as addresses, ports,
/// and keys. CJK, Hangul, and Arabic-script glyphs fall through to platform
/// families.
class UsqueFonts {
  const UsqueFonts._();

  static const String display = 'SpaceGrotesk';
  static const String body = 'Manrope';
  static const String mono = 'IBMPlexMono';

  static const List<String> fallback = <String>[
    'Microsoft YaHei UI',
    'Microsoft YaHei',
    'Microsoft JhengHei UI',
    'Microsoft JhengHei',
    'Yu Gothic UI',
    'Malgun Gothic',
    'Segoe UI',
    'Tahoma',
    'Noto Sans CJK SC',
    'Noto Sans SC',
    'Noto Sans CJK TC',
    'Noto Sans TC',
    'Noto Sans JP',
    'Noto Sans KR',
    'Noto Naskh Arabic',
    'Noto Sans Arabic',
    'Leelawadee UI',
    'Noto Sans Thai',
    'Thonburi',
    'Source Han Sans SC',
    'PingFang SC',
    'PingFang TC',
    'PingFang HK',
    'Hiragino Sans',
    'Apple SD Gothic Neo',
    'Geeza Pro',
  ];

  static const List<String> monoFallback = <String>[
    'Cascadia Mono',
    'Consolas',
    'Roboto Mono',
    'monospace',
  ];
}

/// Corner radii. Tighter than Material defaults so panels read as instrument
/// plates rather than pill-shaped cards.
class UsqueRadii {
  const UsqueRadii._();

  static const double card = 28;
  static const double control = 16;
  static const double chip = 999;
  static const double pill = 999;
}

/// Spacing steps on a 4-pixel grid. Layouts pick a step rather than a value,
/// so neighbouring sections keep one rhythm.
class UsqueSpace {
  const UsqueSpace._();

  static const double xxs = 4;
  static const double xs = 8;
  static const double s = 12;
  static const double m = 16;
  static const double l = 24;
  static const double xl = 32;
  static const double xxl = 40;
}

/// Visual style: opaque standard surfaces, or frosted-glass surfaces over a
/// soft seed-tinted gradient backdrop.
enum UsqueThemeStyle { standard, glass }

/// One icon size scale for the whole app. Every icon set in use is the
/// rounded Lucide line set; sizes come from here, not per-widget literals.
class UsqueIconSizes {
  const UsqueIconSizes._();

  /// Bottom navigation and rail destinations.
  static const double nav = 22;

  /// List rows, menus, buttons, section headings.
  static const double list = 20;

  /// Inline/secondary glyphs beside small text.
  static const double small = 18;

  /// Hero/status glyphs.
  static const double large = 24;
}

class UsqueColors {
  const UsqueColors._();

  /// Legacy alias for the light brand accent; themed decoration uses tokens.
  static const Color orange = ember;

  /// Interactive accent, light theme. Reaches 4.5:1 on white.
  static const Color ember = Color(0xFF0A84FF);

  /// Interactive accent, dark theme.
  static const Color emberLight = Color(0xFF64B5FF);

  static const Color ink = Color(0xFF141D1B);
  static const Color canvas = Color(0xFFF2F2F7);
  static const Color canvasDark = Color(0xFF101014);

  static const Color success = Color(0xFF128257);
  static const Color successLight = Color(0xFF4ADE9C);
  static const Color caution = Color(0xFFA15C00);
  static const Color cautionLight = Color(0xFFF2B24C);
  static const Color danger = Color(0xFFB3261E);
  static const Color dangerLight = Color(0xFFFFB4AB);

  static const Color inbound = Color(0xFF0A84FF);
  static const Color inboundLight = Color(0xFF7FCEE8);

  /// Upload traffic. A violet hue keeps data apart from the orange interactive
  /// accent; contrast on each canvas matches [inbound].
  static const Color outbound = Color(0xFF7A4CC9);
  static const Color outboundLight = Color(0xFFC4A5FF);

  /// Legacy alias; new code should use [caution].
  static const Color warning = caution;

  /// Foreground on a saturated seed/accent fill (e.g. the check on a theme
  /// colour dot), where the scheme has no matching on-colour.
  static const Color onAccent = Color(0xFFFFFFFF);

  /// Desktop caption close-button hover fill (platform convention).
  static const Color windowClose = Color(0xFFC42B1C);
}

/// Semantic colours that Material's [ColorScheme] has no slot for.
@immutable
class UsqueTokens extends ThemeExtension<UsqueTokens> {
  const UsqueTokens({
    required this.canvas,
    required this.hairline,
    required this.hairlineStrong,
    required this.brand,
    required this.brandSoft,
    required this.success,
    required this.caution,
    required this.danger,
    required this.inbound,
    required this.outbound,
    required this.ringTrack,
    required this.tint,
    this.style = UsqueThemeStyle.standard,
    this.glassFill = const Color(0x8CFFFFFF),
    this.glassBorder = const Color(0xA6FFFFFF),
    this.backdropStart = UsqueColors.canvas,
    this.backdropMid = UsqueColors.canvas,
    this.backdropEnd = UsqueColors.canvas,
  });

  /// Page background behind every panel.
  final Color canvas;

  /// Default 1px separator and panel border.
  final Color hairline;

  /// Border for hovered panels and outlined controls.
  final Color hairlineStrong;

  /// The Usque orange, unchanged across themes.
  final Color brand;

  /// Brand wash for decorative fills.
  final Color brandSoft;

  final Color success;
  final Color caution;
  final Color danger;

  /// Download metric.
  final Color inbound;

  /// Upload metric.
  final Color outbound;

  /// Unlit bezel ticks on the connection ring.
  final Color ringTrack;

  /// Alpha used for soft status fills, so tints stay consistent app-wide.
  final double tint;

  /// Standard opaque surfaces or frosted glass.
  final UsqueThemeStyle style;

  bool get glass => style == UsqueThemeStyle.glass;

  /// Translucent card/nav fill in glass style.
  final Color glassFill;

  /// Fine highlight border on glass surfaces.
  final Color glassBorder;

  /// Seed-tinted gradient behind glass surfaces (top/middle/bottom).
  final Color backdropStart;
  final Color backdropMid;
  final Color backdropEnd;

  static UsqueTokens of(BuildContext context) {
    final UsqueTokens? tokens = Theme.of(context).extension<UsqueTokens>();
    assert(
      tokens != null,
      'UsqueTokens missing from Theme; use UsqueTheme.light/dark',
    );
    return tokens ?? _light;
  }

  @override
  UsqueTokens copyWith({
    Color? canvas,
    Color? hairline,
    Color? hairlineStrong,
    Color? brand,
    Color? brandSoft,
    Color? success,
    Color? caution,
    Color? danger,
    Color? inbound,
    Color? outbound,
    Color? ringTrack,
    double? tint,
    UsqueThemeStyle? style,
    Color? glassFill,
    Color? glassBorder,
    Color? backdropStart,
    Color? backdropMid,
    Color? backdropEnd,
  }) {
    return UsqueTokens(
      canvas: canvas ?? this.canvas,
      hairline: hairline ?? this.hairline,
      hairlineStrong: hairlineStrong ?? this.hairlineStrong,
      brand: brand ?? this.brand,
      brandSoft: brandSoft ?? this.brandSoft,
      success: success ?? this.success,
      caution: caution ?? this.caution,
      danger: danger ?? this.danger,
      inbound: inbound ?? this.inbound,
      outbound: outbound ?? this.outbound,
      ringTrack: ringTrack ?? this.ringTrack,
      tint: tint ?? this.tint,
      style: style ?? this.style,
      glassFill: glassFill ?? this.glassFill,
      glassBorder: glassBorder ?? this.glassBorder,
      backdropStart: backdropStart ?? this.backdropStart,
      backdropMid: backdropMid ?? this.backdropMid,
      backdropEnd: backdropEnd ?? this.backdropEnd,
    );
  }

  @override
  UsqueTokens lerp(covariant UsqueTokens? other, double t) {
    if (other == null) return this;
    return UsqueTokens(
      canvas: Color.lerp(canvas, other.canvas, t)!,
      hairline: Color.lerp(hairline, other.hairline, t)!,
      hairlineStrong: Color.lerp(hairlineStrong, other.hairlineStrong, t)!,
      brand: Color.lerp(brand, other.brand, t)!,
      brandSoft: Color.lerp(brandSoft, other.brandSoft, t)!,
      success: Color.lerp(success, other.success, t)!,
      caution: Color.lerp(caution, other.caution, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      inbound: Color.lerp(inbound, other.inbound, t)!,
      outbound: Color.lerp(outbound, other.outbound, t)!,
      ringTrack: Color.lerp(ringTrack, other.ringTrack, t)!,
      tint: t < 0.5 ? tint : other.tint,
      style: t < 0.5 ? style : other.style,
      glassFill: Color.lerp(glassFill, other.glassFill, t)!,
      glassBorder: Color.lerp(glassBorder, other.glassBorder, t)!,
      backdropStart: Color.lerp(backdropStart, other.backdropStart, t)!,
      backdropMid: Color.lerp(backdropMid, other.backdropMid, t)!,
      backdropEnd: Color.lerp(backdropEnd, other.backdropEnd, t)!,
    );
  }

  static const UsqueTokens _light = UsqueTokens(
    canvas: UsqueColors.canvas,
    hairline: Color(0xFFE3E3EA),
    hairlineStrong: Color(0xFFC7C7D1),
    brand: UsqueColors.ember,
    brandSoft: Color(0xFFDCEEFF),
    success: UsqueColors.success,
    caution: UsqueColors.caution,
    danger: UsqueColors.danger,
    inbound: UsqueColors.inbound,
    outbound: UsqueColors.outbound,
    ringTrack: Color(0xFFD9D9E3),
    tint: 0.12,
  );

  static const UsqueTokens _dark = UsqueTokens(
    canvas: UsqueColors.canvasDark,
    hairline: Color(0xFF2A2A33),
    hairlineStrong: Color(0xFF3D3D47),
    brand: UsqueColors.emberLight,
    brandSoft: Color(0xFF0E2A47),
    success: UsqueColors.successLight,
    caution: UsqueColors.cautionLight,
    danger: UsqueColors.dangerLight,
    inbound: UsqueColors.inboundLight,
    outbound: UsqueColors.outboundLight,
    ringTrack: Color(0xFF33333D),
    tint: 0.16,
  );
}

class UsqueTheme {
  const UsqueTheme._();

  /// FlClash-style default seed: vivid system blue.
  static const Color defaultSeed = Color(0xFF0A84FF);

  /// Selectable theme seeds shown as colour dots in Settings.
  static const List<Color> seedChoices = <Color>[
    Color(0xFF0A84FF), // blue
    Color(0xFF009688), // teal
    Color(0xFF7C4DFF), // purple
    Color(0xFFFF7A00), // orange
    Color(0xFFFF4D8D), // pink
    Color(0xFF34C759), // green
  ];

  static ThemeData light({
    Color seed = defaultSeed,
    UsqueThemeStyle style = UsqueThemeStyle.standard,
  }) {
    final scheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: Brightness.light,
    ).copyWith(surfaceTint: const Color(0x00000000));
    return _build(scheme, _glassTokens(UsqueTokens._light, scheme, style));
  }

  static ThemeData dark({
    Color seed = defaultSeed,
    bool pureBlack = false,
    UsqueThemeStyle style = UsqueThemeStyle.standard,
  }) {
    var scheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: Brightness.dark,
    ).copyWith(surfaceTint: const Color(0x00000000));
    var tokens = UsqueTokens._dark;
    if (pureBlack) {
      scheme = scheme.copyWith(
        surface: Colors.black,
        surfaceDim: Colors.black,
        surfaceContainerLowest: Colors.black,
        surfaceContainerLow: const Color(0xFF0A0A0A),
        surfaceContainer: const Color(0xFF111111),
        surfaceContainerHigh: const Color(0xFF1A1A1A),
        surfaceContainerHighest: const Color(0xFF222222),
      );
      tokens = tokens.copyWith(canvas: Colors.black);
    }
    return _build(
      scheme,
      _glassTokens(tokens, scheme, style, pureBlack: pureBlack),
    );
  }

  /// Derives glass fill/border and the seed-tinted backdrop gradient from the
  /// scheme, so changing the theme colour recolours the whole glass style.
  static UsqueTokens _glassTokens(
    UsqueTokens base,
    ColorScheme scheme,
    UsqueThemeStyle style, {
    bool pureBlack = false,
  }) {
    final light = scheme.brightness == Brightness.light;
    final wash = pureBlack ? 0.16 : (light ? 0.55 : 0.38);
    return base.copyWith(
      style: style,
      glassFill: light
          ? Colors.white.withValues(alpha: 0.55)
          : Colors.white.withValues(alpha: pureBlack ? 0.06 : 0.09),
      glassBorder: light
          ? Colors.white.withValues(alpha: 0.65)
          : Colors.white.withValues(alpha: 0.14),
      backdropStart: Color.lerp(base.canvas, scheme.primaryContainer, wash),
      backdropMid: Color.lerp(base.canvas, scheme.secondaryContainer, wash),
      backdropEnd: Color.lerp(base.canvas, scheme.tertiaryContainer, wash),
    );
  }

  /// Digits share one advance width in every bundled face that supports it.
  static const List<FontFeature> tabularFigures = <FontFeature>[
    FontFeature.tabularFigures(),
  ];

  /// Opaque machine text: keys, hashes, identifiers, package names,
  /// configuration and logs. Addresses and counts use [address].
  static TextStyle mono(
    BuildContext context, {
    double? size,
    FontWeight weight = FontWeight.w400,
    Color? color,
  }) {
    return TextStyle(
      fontFamily: UsqueFonts.mono,
      fontFamilyFallback: UsqueFonts.monoFallback,
      fontSize: size ?? 13,
      fontWeight: weight,
      height: 1.35,
      letterSpacing: 0,
      color: color ?? Theme.of(context).colorScheme.onSurface,
    );
  }

  /// Addresses, ports, versions and counts. The body face with tabular figures
  /// keeps digits aligned without a typewriter texture beside the UI text.
  static TextStyle address(
    BuildContext context, {
    double? size,
    FontWeight weight = FontWeight.w400,
    Color? color,
  }) {
    return TextStyle(
      fontFamily: UsqueFonts.body,
      fontFamilyFallback: UsqueFonts.fallback,
      fontSize: size ?? 13,
      fontWeight: weight,
      height: 1.35,
      letterSpacing: 0,
      fontFeatures: tabularFigures,
      color: color ?? Theme.of(context).colorScheme.onSurface,
    );
  }

  /// Live readouts such as rates, protocols and durations. Tabular figures
  /// keep changing digits from shifting adjacent text.
  static TextStyle readout(
    BuildContext context, {
    double? size,
    FontWeight weight = FontWeight.w600,
    Color? color,
  }) {
    return TextStyle(
      fontFamily: UsqueFonts.display,
      fontFamilyFallback: UsqueFonts.fallback,
      fontSize: size ?? 13.5,
      fontWeight: weight,
      height: 1.3,
      letterSpacing: 0,
      fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
      color: color ?? Theme.of(context).colorScheme.onSurface,
    );
  }

  static const TextTheme _textTheme = TextTheme(
    displayLarge: TextStyle(
      fontFamily: UsqueFonts.display,
      fontFamilyFallback: UsqueFonts.fallback,
      fontSize: 44,
      fontWeight: FontWeight.w600,
      letterSpacing: -1.6,
      height: 1.05,
    ),
    displayMedium: TextStyle(
      fontFamily: UsqueFonts.display,
      fontFamilyFallback: UsqueFonts.fallback,
      fontSize: 36,
      fontWeight: FontWeight.w600,
      letterSpacing: -1.2,
      height: 1.08,
    ),
    displaySmall: TextStyle(
      fontFamily: UsqueFonts.display,
      fontFamilyFallback: UsqueFonts.fallback,
      fontSize: 29,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.9,
      height: 1.1,
    ),
    headlineLarge: TextStyle(
      fontFamily: UsqueFonts.display,
      fontFamilyFallback: UsqueFonts.fallback,
      fontSize: 26,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.7,
      height: 1.14,
    ),
    headlineMedium: TextStyle(
      fontFamily: UsqueFonts.display,
      fontFamilyFallback: UsqueFonts.fallback,
      fontSize: 23,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.5,
      height: 1.18,
    ),
    headlineSmall: TextStyle(
      fontFamily: UsqueFonts.display,
      fontFamilyFallback: UsqueFonts.fallback,
      fontSize: 19,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.3,
      height: 1.2,
    ),
    titleLarge: TextStyle(
      fontFamily: UsqueFonts.display,
      fontFamilyFallback: UsqueFonts.fallback,
      fontSize: 17,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.2,
      height: 1.25,
    ),
    titleMedium: TextStyle(
      fontFamily: UsqueFonts.body,
      fontFamilyFallback: UsqueFonts.fallback,
      fontSize: 14.5,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.05,
      height: 1.3,
    ),
    titleSmall: TextStyle(
      fontFamily: UsqueFonts.body,
      fontFamilyFallback: UsqueFonts.fallback,
      fontSize: 13,
      fontWeight: FontWeight.w600,
      letterSpacing: 0,
      height: 1.3,
    ),
    bodyLarge: TextStyle(
      fontFamily: UsqueFonts.body,
      fontFamilyFallback: UsqueFonts.fallback,
      fontSize: 14.5,
      fontWeight: FontWeight.w400,
      height: 1.5,
    ),
    bodyMedium: TextStyle(
      fontFamily: UsqueFonts.body,
      fontFamilyFallback: UsqueFonts.fallback,
      fontSize: 13,
      fontWeight: FontWeight.w400,
      height: 1.45,
    ),
    bodySmall: TextStyle(
      fontFamily: UsqueFonts.body,
      fontFamilyFallback: UsqueFonts.fallback,
      fontSize: 12,
      fontWeight: FontWeight.w400,
      height: 1.4,
    ),
    labelLarge: TextStyle(
      fontFamily: UsqueFonts.body,
      fontFamilyFallback: UsqueFonts.fallback,
      fontSize: 13.5,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.1,
      height: 1.2,
    ),
    labelMedium: TextStyle(
      fontFamily: UsqueFonts.body,
      fontFamilyFallback: UsqueFonts.fallback,
      fontSize: 12,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.2,
      height: 1.2,
    ),
    labelSmall: TextStyle(
      fontFamily: UsqueFonts.body,
      fontFamilyFallback: UsqueFonts.fallback,
      fontSize: 10.5,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.9,
      height: 1.2,
    ),
  );

  static ThemeData _build(ColorScheme scheme, UsqueTokens tokens) {
    final TextTheme text = _textTheme.apply(
      bodyColor: scheme.onSurface,
      displayColor: scheme.onSurface,
    );
    final bool glass = tokens.glass;
    // Translucent variant of a scheme surface for glass overlays/fields.
    Color veil(Color c, double alpha) => glass ? c.withValues(alpha: alpha) : c;

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      brightness: scheme.brightness,
      scaffoldBackgroundColor: glass ? Colors.transparent : tokens.canvas,
      canvasColor: glass ? Colors.transparent : tokens.canvas,
      splashFactory: InkSparkle.splashFactory,
      visualDensity: VisualDensity.standard,
      textTheme: text,
      extensions: <ThemeExtension<dynamic>>[tokens],
      iconTheme: IconThemeData(
        size: UsqueIconSizes.list,
        color: scheme.onSurfaceVariant,
      ),
      dividerColor: tokens.hairline,
      dividerTheme: DividerThemeData(
        color: tokens.hairline,
        thickness: 1,
        space: 1,
      ),
      cardTheme: CardThemeData(
        color: glass
            ? tokens.glassFill
            : scheme.brightness == Brightness.light
            ? Colors.white
            : scheme.surfaceContainerLow,
        elevation: 0,
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(UsqueRadii.card),
          side: glass ? BorderSide(color: tokens.glassBorder) : BorderSide.none,
        ),
      ),
      chipTheme: ChipThemeData(
        shape: const StadiumBorder(),
        side: BorderSide.none,
        backgroundColor: veil(scheme.surfaceContainerHigh, 0.55),
        selectedColor: veil(scheme.secondaryContainer, 0.75),
        labelStyle: text.labelLarge,
        secondaryLabelStyle: text.labelLarge?.copyWith(
          color: scheme.onSecondaryContainer,
          fontWeight: FontWeight.w700,
        ),
        showCheckmark: false,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.primaryContainer,
        foregroundColor: scheme.onPrimaryContainer,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: veil(scheme.surfaceContainerHigh, 0.55),
        hintStyle: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
        labelStyle: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
        floatingLabelStyle: text.labelMedium?.copyWith(color: scheme.primary),
        helperStyle: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
        errorStyle: text.bodySmall?.copyWith(color: scheme.error),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
        border: _fieldBorder(Colors.transparent),
        enabledBorder: _fieldBorder(Colors.transparent),
        disabledBorder: _fieldBorder(Colors.transparent),
        focusedBorder: _fieldBorder(scheme.primary, width: 1.6),
        errorBorder: _fieldBorder(scheme.error),
        focusedErrorBorder: _fieldBorder(scheme.error, width: 1.6),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          textStyle: text.labelLarge,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(UsqueRadii.pill),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          textStyle: text.labelLarge,
          foregroundColor: scheme.onSurface,
          side: BorderSide(color: tokens.hairlineStrong),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(UsqueRadii.pill),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          textStyle: text.labelLarge,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(UsqueRadii.chip),
          ),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(UsqueRadii.chip),
          ),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          textStyle: text.labelLarge,
          side: BorderSide(color: tokens.hairlineStrong),
          selectedBackgroundColor: scheme.primary.withValues(
            alpha: tokens.tint,
          ),
          selectedForegroundColor: scheme.primary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(UsqueRadii.control),
          ),
        ),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: glass ? Colors.transparent : tokens.canvas,
        indicatorColor: veil(scheme.secondaryContainer, 0.75),
        indicatorShape: const StadiumBorder(),
        selectedIconTheme: IconThemeData(
          color: scheme.primary,
          size: UsqueIconSizes.nav,
        ),
        unselectedIconTheme: IconThemeData(
          color: scheme.onSurfaceVariant,
          size: UsqueIconSizes.nav,
        ),
        selectedLabelTextStyle: text.labelLarge?.copyWith(
          color: scheme.onSurface,
          fontWeight: FontWeight.w700,
        ),
        unselectedLabelTextStyle: text.labelLarge?.copyWith(
          color: scheme.onSurfaceVariant,
        ),
        useIndicator: true,
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 74,
        backgroundColor: glass ? tokens.glassFill : scheme.surfaceContainer,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        indicatorColor: veil(scheme.secondaryContainer, 0.75),
        indicatorShape: const StadiumBorder(),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? text.labelMedium?.copyWith(
                  color: scheme.onSurface,
                  fontWeight: FontWeight.w700,
                )
              : text.labelMedium?.copyWith(color: scheme.onSurfaceVariant),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            size: UsqueIconSizes.nav,
            color: states.contains(WidgetState.selected)
                ? scheme.onSecondaryContainer
                : scheme.onSurfaceVariant,
          ),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) ? scheme.onPrimary : null,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) ? scheme.primary : null,
        ),
        trackOutlineColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? Colors.transparent
              : tokens.hairlineStrong,
        ),
      ),
      checkboxTheme: CheckboxThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
        side: BorderSide(color: tokens.hairlineStrong, width: 1.6),
      ),
      listTileTheme: ListTileThemeData(
        tileColor: glass ? Colors.transparent : null,
        iconColor: scheme.onSurfaceVariant,
        titleTextStyle: text.bodyLarge,
        subtitleTextStyle: text.bodySmall?.copyWith(
          color: scheme.onSurfaceVariant,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: veil(scheme.surface, 0.88),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        titleTextStyle: text.headlineMedium?.copyWith(
          fontWeight: FontWeight.w700,
        ),
        contentTextStyle: text.bodyMedium,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
      ),
      menuTheme: MenuThemeData(
        style: MenuStyle(
          backgroundColor: WidgetStatePropertyAll<Color>(
            veil(scheme.surface, 0.9),
          ),
          surfaceTintColor: const WidgetStatePropertyAll<Color>(
            Colors.transparent,
          ),
          shape: WidgetStatePropertyAll<OutlinedBorder>(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(UsqueRadii.control),
              side: BorderSide(color: tokens.hairline),
            ),
          ),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: veil(scheme.surface, 0.9),
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(UsqueRadii.control),
          side: BorderSide(color: tokens.hairline),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: scheme.inverseSurface,
        contentTextStyle: text.bodyMedium?.copyWith(
          color: scheme.onInverseSurface,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(UsqueRadii.control),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 400),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        textStyle: text.bodySmall?.copyWith(color: scheme.onInverseSurface),
        decoration: BoxDecoration(
          color: scheme.inverseSurface,
          borderRadius: BorderRadius.circular(8),
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: glass ? Colors.transparent : tokens.canvas,
        surfaceTintColor: Colors.transparent,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: text.headlineSmall,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.primary,
        linearTrackColor: tokens.hairline,
        circularTrackColor: Colors.transparent,
      ),
      scrollbarTheme: ScrollbarThemeData(
        thickness: const WidgetStatePropertyAll<double>(8),
        radius: const Radius.circular(8),
        thumbColor: WidgetStatePropertyAll<Color>(
          scheme.onSurfaceVariant.withValues(alpha: 0.28),
        ),
      ),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: <TargetPlatform, PageTransitionsBuilder>{
          TargetPlatform.android: UsquePageTransitionsBuilder(),
          TargetPlatform.windows: UsquePageTransitionsBuilder(),
          TargetPlatform.linux: UsquePageTransitionsBuilder(),
          TargetPlatform.macOS: UsquePageTransitionsBuilder(),
          TargetPlatform.iOS: UsquePageTransitionsBuilder(),
          TargetPlatform.fuchsia: UsquePageTransitionsBuilder(),
        },
      ),
    );
  }

  static OutlineInputBorder _fieldBorder(Color color, {double width = 1}) {
    return OutlineInputBorder(
      borderRadius: BorderRadius.circular(UsqueRadii.control),
      borderSide: BorderSide(color: color, width: width),
    );
  }
}
