import 'package:flutter/material.dart';

import '../../l10n/generated/app_localizations.dart';
import '../../theme/sigoura_theme.dart';
import '../../widgets/sigoura_scaffold_widgets.dart';
import '../legal/legal_screens.dart';

/// Screen `S3` — Temporary Analysis-in-Progress State.
///
/// Respects OS reduced-motion preferences (`disableAnimations`), announces the
/// in-progress offline check politely to screen readers, and provides a
/// prominent `>= 56 dp` Cancel action (`Ακύρωση` / `Cancel`) that immediately
/// terminates the worker `Isolate` and clears session state.
class AnalysisProgressScreen extends StatelessWidget {
  const AnalysisProgressScreen({
    required this.onCancel,
    required this.onToggleLocale,
    super.key,
  });

  static const Key cancelButtonKey = ValueKey<String>(
    's3_cancel_analysis_button',
  );
  static const Key staticProgressIconKey = ValueKey<String>(
    's3_static_progress_icon',
  );
  static const Key animatedSpinnerKey = ValueKey<String>(
    's3_animated_progress_spinner',
  );

  final VoidCallback onCancel;
  final VoidCallback onToggleLocale;

  void _openLegalHub(BuildContext context) {
    Navigator.of(context).push<void>(
      buildAccessibleRoute<void>(
        context: context,
        builder: (_) => LegalHubScreen(onToggleLocale: onToggleLocale),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ThemeData theme = Theme.of(context);
    final SigouraRiskTokens tokens =
        theme.extension<SigouraRiskTokens>() ?? SigouraRiskTokens.light;
    final bool reduceMotion =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    // While a keyboard is still closing after Check, the header scrolls with
    // the content so large text never overflows the remaining height.
    final bool headerInBody = MediaQuery.viewInsetsOf(context).bottom > 0;
    final Widget topBar = SigouraTopBar(
      title: l10n.appTitle,
      useWordmark: true,
      languageSwitchLabel: l10n.languageSwitchLabel,
      languageSwitchSemanticsLabel: l10n.languageSwitchTooltip,
      onToggleLocale: onToggleLocale,
      onOpenLegalInfo: () => _openLegalHub(context),
      legalInfoTooltip: l10n.legalInfoTooltip,
      legalInfoLabel: l10n.infoButtonLabel,
    );

    return PopScope<void>(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, _) {
        if (!didPop) {
          onCancel();
        }
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (!headerInBody) topBar,
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      if (headerInBody) topBar,
                      ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: Container(
                          padding: const EdgeInsetsDirectional.fromSTEB(
                            16,
                            16,
                            16,
                            16,
                          ),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surfaceContainerHighest,
                            border: BorderDirectional(
                              start: BorderSide(
                                color: theme.colorScheme.primary,
                                width: 3,
                              ),
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              ExcludeSemantics(
                                child: reduceMotion
                                    ? Icon(
                                        Icons.hourglass_top_rounded,
                                        key: staticProgressIconKey,
                                        size: 32,
                                        color: theme.colorScheme.primary,
                                      )
                                    : SizedBox(
                                        width: 28,
                                        height: 28,
                                        child: CircularProgressIndicator(
                                          key: animatedSpinnerKey,
                                          strokeWidth: 3,
                                          color: theme.colorScheme.primary,
                                        ),
                                      ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: <Widget>[
                                    Semantics(
                                      liveRegion: true,
                                      header: true,
                                      child: Text(
                                        l10n.analyzingHeading,
                                        style: theme.textTheme.headlineSmall,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      l10n.analyzingSubtext,
                                      style: theme.textTheme.bodyLarge
                                          ?.copyWith(
                                            color: theme
                                                .colorScheme
                                                .onSurfaceVariant,
                                          ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      OutlinedButton(
                        key: cancelButtonKey,
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(
                            SigouraTheme.minTouchTargetSize,
                            SigouraTheme.primaryButtonHeight,
                          ),
                        ),
                        onPressed: onCancel,
                        child: Text(l10n.cancelAnalysisButton),
                      ),
                      const SizedBox(height: 24),
                      SigouraOfflineBadge(
                        label: l10n.offlineBadge,
                        tokens: tokens,
                      ),
                    ],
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
