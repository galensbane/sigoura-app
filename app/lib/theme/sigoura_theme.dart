import 'package:flutter/material.dart';
import 'package:sigoura_engine/sigoura_engine.dart';

/// Immutable visual tokens for a single risk classification tier.
///
/// Enforces triple encoding (distinct color + distinct non-checkmark icon +
/// explicit text label) with WCAG 2.1 AA+ / AAA contrast in both Light Mode
/// and Dark Mode (directly addressing an earlier Dark Mode contrast
/// defect).
class RiskTierStyle {
  const RiskTierStyle({
    required this.surface,
    required this.border,
    required this.foreground,
    required this.icon,
  });

  final Color surface;
  final Color border;
  final Color foreground;
  final IconData icon;
}

/// ThemeExtension exposing Red / Amber / Neutral Gray design tokens.
///
/// Green status colors and checkmarks are strictly prohibited across all tiers.
class SigouraRiskTokens extends ThemeExtension<SigouraRiskTokens> {
  const SigouraRiskTokens({
    required this.highRisk,
    required this.caution,
    required this.noIndicatorsDetected,
    required this.offlineBadgeSurface,
    required this.offlineBadgeForeground,
  });

  final RiskTierStyle highRisk;
  final RiskTierStyle caution;
  final RiskTierStyle noIndicatorsDetected;
  final Color offlineBadgeSurface;
  final Color offlineBadgeForeground;

  RiskTierStyle styleFor(RiskLevel level) {
    switch (level) {
      case RiskLevel.highRisk:
        return highRisk;
      case RiskLevel.caution:
        return caution;
      case RiskLevel.noIndicatorsDetected:
        return noIndicatorsDetected;
    }
  }

  /// Light Mode tokens (all foreground/surface pairs exceed 7:1 contrast).
  static const SigouraRiskTokens light = SigouraRiskTokens(
    highRisk: RiskTierStyle(
      surface: Color(0xFFFDECEA),
      border: Color(0xFFB71C1C),
      foreground: Color(0xFF7F1D1D),
      icon: Icons.gpp_bad_outlined,
    ),
    caution: RiskTierStyle(
      surface: Color(0xFFFFF4E5),
      border: Color(0xFFB45309),
      foreground: Color(0xFF6C3400),
      icon: Icons.warning_amber_rounded,
    ),
    noIndicatorsDetected: RiskTierStyle(
      surface: Color(0xFFF3F4F6),
      border: Color(0xFF4B5563),
      foreground: Color(0xFF1F2937),
      icon: Icons.info_outline,
    ),
    offlineBadgeSurface: Color(0xFFE5E7EB),
    offlineBadgeForeground: Color(0xFF111827),
  );

  /// Dark Mode tokens (all foreground/surface pairs exceed 10:1 contrast).
  static const SigouraRiskTokens dark = SigouraRiskTokens(
    highRisk: RiskTierStyle(
      surface: Color(0xFF3B1214),
      border: Color(0xFFF87171),
      foreground: Color(0xFFFEE2E2),
      icon: Icons.gpp_bad_outlined,
    ),
    caution: RiskTierStyle(
      surface: Color(0xFF3A2408),
      border: Color(0xFFFBBF24),
      foreground: Color(0xFFFEF3C7),
      icon: Icons.warning_amber_rounded,
    ),
    noIndicatorsDetected: RiskTierStyle(
      surface: Color(0xFF262B33),
      border: Color(0xFF9CA3AF),
      foreground: Color(0xFFF3F4F6),
      icon: Icons.info_outline,
    ),
    offlineBadgeSurface: Color(0xFF1F2937),
    offlineBadgeForeground: Color(0xFFF9FAFB),
  );

  @override
  SigouraRiskTokens copyWith({
    RiskTierStyle? highRisk,
    RiskTierStyle? caution,
    RiskTierStyle? noIndicatorsDetected,
    Color? offlineBadgeSurface,
    Color? offlineBadgeForeground,
  }) {
    return SigouraRiskTokens(
      highRisk: highRisk ?? this.highRisk,
      caution: caution ?? this.caution,
      noIndicatorsDetected: noIndicatorsDetected ?? this.noIndicatorsDetected,
      offlineBadgeSurface: offlineBadgeSurface ?? this.offlineBadgeSurface,
      offlineBadgeForeground:
          offlineBadgeForeground ?? this.offlineBadgeForeground,
    );
  }

  @override
  SigouraRiskTokens lerp(ThemeExtension<SigouraRiskTokens>? other, double t) {
    if (other is! SigouraRiskTokens) {
      return this;
    }
    return t < 0.5 ? this : other;
  }
}

/// Brand surfaces of the violet/lavender appearance that have no
/// Material [ColorScheme] role.
///
/// Decorative only: none of these colors carries a risk meaning. Risk colors
/// stay in [SigouraRiskTokens].
class SigouraBrandTokens extends ThemeExtension<SigouraBrandTokens> {
  const SigouraBrandTokens({
    required this.paper,
    required this.focus,
    required this.heroSurface,
    required this.heroForeground,
    required this.artBack,
    required this.artFront,
    required this.artDetail,
  });

  /// Quiet near-neutral fill for secondary actions.
  final Color paper;

  /// Visible keyboard focus and focused editor outline.
  final Color focus;

  /// Compact tagline panel on S2.
  final Color heroSurface;
  final Color heroForeground;

  /// Overlapping message illustration shapes.
  final Color artBack;
  final Color artFront;
  final Color artDetail;

  static const SigouraBrandTokens light = SigouraBrandTokens(
    paper: Color(0xFFFFFDFD),
    focus: Color(0xFF6647B0),
    heroSurface: Color(0xFFE7DFFA),
    heroForeground: Color(0xFF2E2055),
    artBack: Color(0xFFAB96E2),
    artFront: Color(0xFFCBB9EF),
    artDetail: Color(0xFF422C74),
  );

  static const SigouraBrandTokens dark = SigouraBrandTokens(
    paper: Color(0xFF201B2D),
    focus: Color(0xFFD4C2FF),
    heroSurface: Color(0xFF31234D),
    heroForeground: Color(0xFFF5EAFF),
    artBack: Color(0xFF7659B2),
    artFront: Color(0xFF58407F),
    artDetail: Color(0xFFF4EAFF),
  );

  @override
  SigouraBrandTokens copyWith({
    Color? paper,
    Color? focus,
    Color? heroSurface,
    Color? heroForeground,
    Color? artBack,
    Color? artFront,
    Color? artDetail,
  }) {
    return SigouraBrandTokens(
      paper: paper ?? this.paper,
      focus: focus ?? this.focus,
      heroSurface: heroSurface ?? this.heroSurface,
      heroForeground: heroForeground ?? this.heroForeground,
      artBack: artBack ?? this.artBack,
      artFront: artFront ?? this.artFront,
      artDetail: artDetail ?? this.artDetail,
    );
  }

  @override
  SigouraBrandTokens lerp(ThemeExtension<SigouraBrandTokens>? other, double t) {
    if (other is! SigouraBrandTokens) {
      return this;
    }
    return t < 0.5 ? this : other;
  }
}

/// Builds accessible Light and Dark Material 3 themes with compact readable
/// typography that follows system text scaling, generous touch targets (56 dp primary, >= 48 dp everywhere),
/// and high-contrast surfaces.
///
/// Violet/lavender palette.
/// The launcher artwork is unchanged and is not drawn from these colors.
class SigouraTheme {
  const SigouraTheme._();

  static const double minTouchTargetSize = 48.0;
  static const double primaryButtonHeight = 56.0;

  /// Serif families tried for the wordmark only. Body text, headings and
  /// controls use the platform sans. When none is installed, or a glyph is
  /// missing, the platform resolves the system font (no bundled or
  /// downloaded font).
  static const String wordmarkFontFamily = 'Georgia';
  static const List<String> wordmarkFontFallback = <String>[
    'Noto Serif',
    'serif',
  ];

  static ThemeData light() {
    const ColorScheme scheme = ColorScheme(
      brightness: Brightness.light,
      primary: Color(0xFF4D329B),
      onPrimary: Color(0xFFFFFFFF),
      secondary: Color(0xFF514963),
      onSecondary: Color(0xFFFFFFFF),
      error: Color(0xFFB71C1C),
      onError: Color(0xFFFFFFFF),
      surface: Color(0xFFFAF8FF),
      onSurface: Color(0xFF221C3B),
      surfaceContainerHighest: Color(0xFFF0ECF9),
      onSurfaceVariant: Color(0xFF514963),
      outline: Color(0xFF827693),
      outlineVariant: Color(0xFFD9D0E7),
    );
    return _buildTheme(
      scheme: scheme,
      riskTokens: SigouraRiskTokens.light,
      brandTokens: SigouraBrandTokens.light,
    );
  }

  static ThemeData dark() {
    const ColorScheme scheme = ColorScheme(
      brightness: Brightness.dark,
      primary: Color(0xFFD4C2FF),
      onPrimary: Color(0xFF261746),
      secondary: Color(0xFFC9BFD9),
      onSecondary: Color(0xFF191625),
      error: Color(0xFFFCA5A5),
      onError: Color(0xFF450A0A),
      surface: Color(0xFF191625),
      onSurface: Color(0xFFF6EFFF),
      surfaceContainerHighest: Color(0xFF252033),
      onSurfaceVariant: Color(0xFFC9BFD9),
      outline: Color(0xFF8C7FA1),
      outlineVariant: Color(0xFF413650),
    );
    return _buildTheme(
      scheme: scheme,
      riskTokens: SigouraRiskTokens.dark,
      brandTokens: SigouraBrandTokens.dark,
    );
  }

  static ThemeData _buildTheme({
    required ColorScheme scheme,
    required SigouraRiskTokens riskTokens,
    required SigouraBrandTokens brandTokens,
  }) {
    // Compact default typography.
    // Logical sizes before system text scaling, which is never clamped.
    final TextTheme textTheme = TextTheme(
      // Risk headings on S4: kept visually prominent.
      headlineMedium: TextStyle(
        fontSize: 26,
        fontWeight: FontWeight.w700,
        height: 1.2,
        color: scheme.onSurface,
      ),
      // Screen headings.
      headlineSmall: TextStyle(
        fontSize: 22,
        fontWeight: FontWeight.w700,
        height: 1.25,
        color: scheme.onSurface,
      ),
      // Top-bar titles and section headings.
      titleLarge: TextStyle(
        fontSize: 19,
        fontWeight: FontWeight.w700,
        height: 1.3,
        color: scheme.onSurface,
      ),
      // Field labels and sub-section headings.
      titleMedium: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        height: 1.3,
        color: scheme.onSurface,
      ),
      // Primary body and input text.
      bodyLarge: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w400,
        height: 1.4,
        color: scheme.onSurface,
      ),
      // Secondary, supporting, legal and evidence text.
      bodyMedium: TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.w400,
        height: 1.4,
        color: scheme.onSurface,
      ),
      labelLarge: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        height: 1.25,
        color: scheme.onSurface,
      ),
    );

    final bool isDark = scheme.brightness == Brightness.dark;
    final Color disabledFilledBg = isDark
        ? const Color(0xFF383044)
        : const Color(0xFFE7DFF4);
    final Color disabledFilledFg = isDark
        ? const Color(0xFFBDB2CD)
        : const Color(0xFF594C70);
    final Color disabledOutlinedFg = isDark
        ? const Color(0xFFBDB2CD)
        : const Color(0xFF594C70);
    final Color disabledOutlinedBorder = isDark
        ? const Color(0xFF6E6380)
        : const Color(0xFFA89CB8);

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      textTheme: textTheme,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      visualDensity: VisualDensity.standard,
      dividerTheme: DividerThemeData(color: scheme.outlineVariant),
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerHighest,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
        hintStyle: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w400,
          height: 1.4,
          color: scheme.onSurfaceVariant,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.outline, width: 1.5),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: brandTokens.focus, width: 2.5),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(minTouchTargetSize, primaryButtonHeight),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          disabledBackgroundColor: disabledFilledBg,
          disabledForegroundColor: disabledFilledFg,
          textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style:
            OutlinedButton.styleFrom(
              minimumSize: const Size(minTouchTargetSize, minTouchTargetSize),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              foregroundColor: scheme.primary,
              backgroundColor: brandTokens.paper,
              disabledForegroundColor: disabledOutlinedFg,
              textStyle: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ).copyWith(
              side: WidgetStateProperty.resolveWith<BorderSide>((
                Set<WidgetState> states,
              ) {
                if (states.contains(WidgetState.disabled)) {
                  return BorderSide(color: disabledOutlinedBorder, width: 1.5);
                }
                return BorderSide(color: scheme.outline, width: 1.5);
              }),
            ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: const Size(minTouchTargetSize, minTouchTargetSize),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(minTouchTargetSize, minTouchTargetSize),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
      ),
      extensions: <ThemeExtension<dynamic>>[riskTokens, brandTokens],
    );
  }
}
