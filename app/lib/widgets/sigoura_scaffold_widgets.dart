import 'package:flutter/material.dart';

import '../theme/sigoura_theme.dart';

/// Accessible top header bar that preserves >= 48x48 dp touch targets, >= 8 dp
/// control spacing, deterministic reading order, and vertical expansion up to
/// 250% system text scaling without clipping or overflow (`AC-A11Y-03`,
/// `AC-A11Y-04`).
///
/// With [useWordmark] the title is drawn as the restrained serif wordmark
/// and the header wraps its controls onto a second row when
/// they do not fit. A visible [legalInfoLabel] shows a named Info control
/// whose accessible name stays [legalInfoTooltip] (D3).
class SigouraTopBar extends StatelessWidget {
  const SigouraTopBar({
    required this.title,
    required this.languageSwitchLabel,
    required this.languageSwitchSemanticsLabel,
    required this.onToggleLocale,
    this.onBack,
    this.backTooltip,
    this.onOpenLegalInfo,
    this.legalInfoTooltip,
    this.legalInfoLabel,
    this.useWordmark = false,
    super.key,
  });

  static const Key legalInfoButtonKey = ValueKey<String>(
    'top_bar_legal_info_button',
  );

  final String title;
  final String languageSwitchLabel;
  final String languageSwitchSemanticsLabel;
  final VoidCallback onToggleLocale;
  final VoidCallback? onBack;
  final String? backTooltip;
  final VoidCallback? onOpenLegalInfo;

  /// Full localized accessible name of the Info control.
  final String? legalInfoTooltip;

  /// Short visible Info label. When null, an icon-only control is shown.
  final String? legalInfoLabel;
  final bool useWordmark;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final double scale = MediaQuery.textScalerOf(context).scale(1.0);
    final bool stackControls = scale >= 1.85;

    final Widget titleText = Semantics(
      header: true,
      child: useWordmark
          ? SigouraWordmark(text: title)
          : Text(title, style: theme.textTheme.titleLarge),
    );

    final Widget titleRow = Row(
      mainAxisSize: useWordmark ? MainAxisSize.min : MainAxisSize.max,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        if (onBack != null) ...<Widget>[
          IconButton(
            tooltip: backTooltip,
            onPressed: onBack,
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          const SizedBox(width: 8),
        ],
        if (useWordmark)
          Flexible(child: titleText)
        else
          Expanded(child: titleText),
      ],
    );

    final Widget? infoControl = onOpenLegalInfo == null
        ? null
        : legalInfoLabel == null
        ? IconButton(
            key: legalInfoButtonKey,
            tooltip: legalInfoTooltip,
            onPressed: onOpenLegalInfo,
            icon: const Icon(Icons.info_outline_rounded),
          )
        : OutlinedButton.icon(
            key: legalInfoButtonKey,
            onPressed: onOpenLegalInfo,
            icon: const ExcludeSemantics(
              child: Icon(Icons.info_outline_rounded, size: 20),
            ),
            label: Text(legalInfoLabel!, semanticsLabel: legalInfoTooltip),
          );

    final Widget actionsRow = Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      alignment: WrapAlignment.end,
      children: <Widget>[
        TextButton(
          onPressed: onToggleLocale,
          child: Text(
            languageSwitchLabel,
            semanticsLabel: languageSwitchSemanticsLabel,
          ),
        ),
        ?infoControl,
      ],
    );

    final Widget content;
    if (stackControls) {
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (useWordmark)
            Align(alignment: AlignmentDirectional.centerStart, child: titleRow)
          else
            titleRow,
          const SizedBox(height: 8),
          Align(alignment: AlignmentDirectional.centerEnd, child: actionsRow),
        ],
      );
    } else if (useWordmark) {
      // Wordmark and controls share one row when they fit; otherwise the
      // controls move to their own row instead of clipping.
      content = Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 4,
        children: <Widget>[titleRow, actionsRow],
      );
    } else {
      content = Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          Expanded(child: titleRow),
          const SizedBox(width: 12),
          actionsRow,
        ],
      );
    }

    return Material(
      color: theme.colorScheme.surface,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
        child: content,
      ),
    );
  }
}

/// Restrained serif text wordmark. A trailing Greek
/// question mark (`;`) takes the primary violet. Uses an installed serif when
/// available and the platform font otherwise; no font is bundled or
/// downloaded. The launcher artwork is separate and unchanged.
class SigouraWordmark extends StatelessWidget {
  const SigouraWordmark({required this.text, super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final TextStyle style = TextStyle(
      fontFamily: SigouraTheme.wordmarkFontFamily,
      fontFamilyFallback: SigouraTheme.wordmarkFontFallback,
      fontSize: 26.4,
      fontWeight: FontWeight.w600,
      height: 1.12,
      letterSpacing: -0.6,
      color: theme.colorScheme.onSurface,
    );
    final bool accent = text.endsWith(';') && text.length > 1;
    return Text.rich(
      TextSpan(
        style: style,
        children: <InlineSpan>[
          TextSpan(text: accent ? text.substring(0, text.length - 1) : text),
          if (accent)
            TextSpan(
              text: ';',
              style: TextStyle(color: theme.colorScheme.primary),
            ),
        ],
      ),
      semanticsLabel: text,
    );
  }
}

/// Compact lavender tagline panel with the overlapping message illustration.
/// The illustration is decorative and yields at larger text
/// sizes, where the panel becomes text-only.
class SigouraTaglineHero extends StatelessWidget {
  const SigouraTaglineHero({required this.tagline, super.key});

  static const Key illustrationKey = ValueKey<String>('s2_hero_illustration');

  final String tagline;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final SigouraBrandTokens brand =
        theme.extension<SigouraBrandTokens>() ?? SigouraBrandTokens.light;
    final bool showArt = MediaQuery.textScalerOf(context).scale(1.0) < 1.35;
    final Widget heading = Semantics(
      header: true,
      child: Text(
        tagline,
        style: TextStyle(
          fontSize: 24,
          fontWeight: FontWeight.w600,
          height: 1.13,
          letterSpacing: -0.4,
          color: brand.heroForeground,
        ),
      ),
    );
    return Container(
      constraints: const BoxConstraints(minHeight: 104),
      padding: showArt
          ? const EdgeInsetsDirectional.fromSTEB(18, 8, 12, 8)
          : const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: brand.heroSurface,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: <Widget>[
          Expanded(child: heading),
          if (showArt) ...<Widget>[
            const SizedBox(width: 8),
            ExcludeSemantics(
              child: CustomPaint(
                key: illustrationKey,
                size: const Size(94, 86),
                painter: _OverlappingMessagesPainter(brand),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Two overlapping message shapes with a question mark, drawn in a 106 x 92
/// reference box.
class _OverlappingMessagesPainter extends CustomPainter {
  const _OverlappingMessagesPainter(this.brand);

  final SigouraBrandTokens brand;

  static void _rotateAbout(Canvas canvas, double degrees, Offset center) {
    canvas
      ..translate(center.dx, center.dy)
      ..rotate(degrees * 3.141592653589793 / 180)
      ..translate(-center.dx, -center.dy);
  }

  @override
  void paint(Canvas canvas, Size size) {
    const Radius r = Radius.circular(10);
    canvas.save();
    canvas.scale(size.width / 106, size.height / 92);

    canvas.save();
    _rotateAbout(canvas, -12, const Offset(48, 36));
    final Path back = Path()
      ..moveTo(24, 13)
      ..relativeLineTo(51, 0)
      ..relativeArcToPoint(const Offset(10, 10), radius: r)
      ..relativeLineTo(0, 26)
      ..relativeArcToPoint(const Offset(-10, 10), radius: r)
      ..lineTo(38, 59)
      ..lineTo(26, 70)
      ..lineTo(26, 59)
      ..relativeLineTo(-2, 0)
      ..relativeArcToPoint(const Offset(-10, -10), radius: r)
      ..lineTo(14, 23)
      ..relativeArcToPoint(const Offset(10, -10), radius: r)
      ..close();
    canvas.drawPath(back, Paint()..color = brand.artBack);
    canvas.restore();

    canvas.save();
    _rotateAbout(canvas, 8, const Offset(68, 56));
    final Path front = Path()
      ..moveTo(44, 30)
      ..relativeLineTo(43, 0)
      ..relativeArcToPoint(const Offset(10, 10), radius: r)
      ..relativeLineTo(0, 30)
      ..relativeArcToPoint(const Offset(-10, 10), radius: r)
      ..relativeLineTo(-8, 0)
      ..relativeLineTo(-10, 9)
      ..relativeLineTo(0, -9)
      ..lineTo(44, 80)
      ..relativeArcToPoint(const Offset(-10, -10), radius: r)
      ..lineTo(34, 40)
      ..relativeArcToPoint(const Offset(10, -10), radius: r)
      ..close();
    canvas.drawPath(front, Paint()..color = brand.artFront);
    final Paint ink = Paint()
      ..color = brand.artDetail
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round;
    final Path question = Path()
      ..moveTo(56, 46)
      ..arcToPoint(
        const Offset(70, 54),
        radius: const Radius.circular(9),
        largeArc: true,
      )
      ..cubicTo(67, 56, 66, 57, 66, 60);
    canvas.drawPath(question, ink);
    canvas.drawCircle(
      const Offset(66, 67),
      1.75,
      Paint()..color = brand.artDetail,
    );
    canvas.restore();

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _OverlappingMessagesPainter oldDelegate) =>
      oldDelegate.brand != brand;
}

/// Inset notice with a leading primary accent, used for completion,
/// version-update and freshness notices. The text carries the
/// meaning; the accent is decorative.
class SigouraInsetCallout extends StatelessWidget {
  const SigouraInsetCallout({required this.body, this.title, super.key});

  final String? title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return MergeSemantics(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 12, 10),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest,
            border: BorderDirectional(
              start: BorderSide(color: theme.colorScheme.primary, width: 3),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (title != null) ...<Widget>[
                Semantics(
                  header: true,
                  child: Text(
                    title!,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
              ],
              Text(body, style: theme.textTheme.bodyMedium),
            ],
          ),
        ),
      ),
    );
  }
}

/// High-contrast (>= 13:1) Offline / Privacy status pill.
class SigouraOfflineBadge extends StatelessWidget {
  const SigouraOfflineBadge({
    required this.label,
    required this.tokens,
    super.key,
  });

  final String label;
  final SigouraRiskTokens tokens;

  @override
  Widget build(BuildContext context) {
    // Compact status pill sized to its content; long labels and
    // large text wrap inside it.
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: MergeSemantics(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          decoration: BoxDecoration(
            color: tokens.offlineBadgeSurface,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              ExcludeSemantics(
                child: Icon(
                  Icons.wifi_off_rounded,
                  color: tokens.offlineBadgeForeground,
                  size: 17,
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    height: 1.3,
                    color: tokens.offlineBadgeForeground,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// High-contrast (>= 7:1) triple-encoded callout banner (`color + shape icon +
/// plain-language text`).
class SigouraCalloutBanner extends StatelessWidget {
  const SigouraCalloutBanner({
    required this.style,
    required this.body,
    this.title,
    super.key,
  });

  final RiskTierStyle style;
  final String? title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: style.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: style.border, width: 1.5),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                ExcludeSemantics(
                  child: Icon(style.icon, color: style.foreground, size: 24),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    title ?? body,
                    style: TextStyle(
                      fontSize: title != null ? 17 : 15,
                      fontWeight: title != null
                          ? FontWeight.w700
                          : FontWeight.w600,
                      height: 1.4,
                      color: style.foreground,
                    ),
                  ),
                ),
              ],
            ),
            if (title != null) ...<Widget>[
              const SizedBox(height: 6),
              Text(
                body,
                style: TextStyle(
                  fontSize: 15,
                  height: 1.4,
                  color: style.foreground,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
