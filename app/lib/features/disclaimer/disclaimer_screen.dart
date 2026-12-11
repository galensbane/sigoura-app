import 'package:flutter/material.dart';

import '../../l10n/generated/app_localizations.dart';
import '../../theme/sigoura_theme.dart';
import '../../widgets/sigoura_scaffold_widgets.dart';
import '../legal/legal_screens.dart';

/// Screen `S1` — Mandatory First-Use & Versioned Disclaimer Gate.
///
/// Blocks entry into the application shell until explicit acknowledgement of
/// the current [disclaimerVersion]. Provides complete offline access to all
/// seven legal and limitations documents (`S5`) prior to acceptance, as well
/// as an explicit Decline action and system-back interception.
class DisclaimerScreen extends StatelessWidget {
  const DisclaimerScreen({
    required this.disclaimerVersion,
    required this.isVersionMismatchRePrompt,
    required this.onAccept,
    required this.onDecline,
    required this.onSystemBack,
    required this.onToggleLocale,
    super.key,
  });

  static const Key acceptButtonKey = ValueKey<String>(
    'disclaimer_accept_button',
  );
  static const Key declineButtonKey = ValueKey<String>(
    'disclaimer_decline_button',
  );
  static const Key readLegalButtonKey = ValueKey<String>(
    'disclaimer_read_legal_button',
  );

  final String disclaimerVersion;
  final bool isVersionMismatchRePrompt;
  final VoidCallback onAccept;
  final VoidCallback onDecline;
  final VoidCallback onSystemBack;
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

    final List<({String title, String body})> sections = disclaimerSections(
      l10n,
    );

    return PopScope<void>(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, _) {
        if (!didPop) {
          onSystemBack();
        }
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              SigouraTopBar(
                title: l10n.appTitle,
                useWordmark: true,
                languageSwitchLabel: l10n.languageSwitchLabel,
                languageSwitchSemanticsLabel: l10n.languageSwitchTooltip,
                onToggleLocale: onToggleLocale,
                onOpenLegalInfo: () => _openLegalHub(context),
                legalInfoTooltip: l10n.legalInfoTooltip,
                legalInfoLabel: l10n.infoButtonLabel,
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      SigouraOfflineBadge(
                        label: l10n.offlineBadge,
                        tokens: tokens,
                      ),
                      const SizedBox(height: 16),
                      Semantics(
                        header: true,
                        child: Text(
                          l10n.disclaimerHeading,
                          style: theme.textTheme.headlineSmall,
                        ),
                      ),
                      const SizedBox(height: 16),
                      if (isVersionMismatchRePrompt) ...<Widget>[
                        SigouraInsetCallout(
                          title: l10n.disclaimerVersionUpdatedTitle,
                          body: l10n.disclaimerVersionUpdatedBody(
                            disclaimerVersion,
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      Container(
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: theme.colorScheme.outlineVariant,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            for (
                              int i = 0;
                              i < sections.length;
                              i++
                            ) ...<Widget>[
                              _DisclaimerSection(
                                title: sections[i].title,
                                body: sections[i].body,
                              ),
                              if (i < sections.length - 1)
                                const SizedBox(height: 14),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        l10n.disclaimerLegalAvailability,
                        style: theme.textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        l10n.disclaimerContinueStatement,
                        style: theme.textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 20),
                      OutlinedButton.icon(
                        key: readLegalButtonKey,
                        onPressed: () => _openLegalHub(context),
                        icon: const ExcludeSemantics(
                          child: Icon(Icons.menu_book_outlined),
                        ),
                        label: Text(l10n.disclaimerReadLegalButton),
                      ),
                      const SizedBox(height: 12),
                      FilledButton(
                        key: acceptButtonKey,
                        onPressed: onAccept,
                        child: Text(l10n.disclaimerAcceptButton),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton(
                        key: declineButtonKey,
                        onPressed: onDecline,
                        child: Text(l10n.disclaimerDeclineButton),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        l10n.disclaimerVersionCaption(disclaimerVersion),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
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

/// Static non-analyzing screen presented when the user explicitly declines the
/// disclaimer.
///
/// On Android, declining also requests clean Activity exit via
/// `SystemNavigator.pop()`. On iOS (where programmatic `exit(0)` is forbidden)
/// or while the view remains visible, this screen blocks all app entry while
/// allowing offline legal reading or returning to the disclaimer.
class DisclaimerDeclinedScreen extends StatelessWidget {
  const DisclaimerDeclinedScreen({
    required this.onReturnToDisclaimer,
    required this.onSystemBack,
    required this.onToggleLocale,
    super.key,
  });

  static const Key returnButtonKey = ValueKey<String>(
    'disclaimer_return_button',
  );

  final VoidCallback onReturnToDisclaimer;
  final VoidCallback onSystemBack;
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

    return PopScope<void>(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, _) {
        if (!didPop) {
          onSystemBack();
        }
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              SigouraTopBar(
                title: l10n.appTitle,
                useWordmark: true,
                languageSwitchLabel: l10n.languageSwitchLabel,
                languageSwitchSemanticsLabel: l10n.languageSwitchTooltip,
                onToggleLocale: onToggleLocale,
                onOpenLegalInfo: () => _openLegalHub(context),
                legalInfoTooltip: l10n.legalInfoTooltip,
                legalInfoLabel: l10n.infoButtonLabel,
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      SigouraOfflineBadge(
                        label: l10n.offlineBadge,
                        tokens: tokens,
                      ),
                      const SizedBox(height: 20),
                      Semantics(
                        header: true,
                        child: Text(
                          l10n.disclaimerDeclinedHeading,
                          style: theme.textTheme.headlineSmall,
                        ),
                      ),
                      const SizedBox(height: 16),
                      SigouraCalloutBanner(
                        style: tokens.caution,
                        body: l10n.disclaimerDeclinedBody,
                      ),
                      const SizedBox(height: 24),
                      FilledButton(
                        key: returnButtonKey,
                        onPressed: onReturnToDisclaimer,
                        child: Text(l10n.disclaimerReturnButton),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: () => _openLegalHub(context),
                        icon: const ExcludeSemantics(
                          child: Icon(Icons.menu_book_outlined),
                        ),
                        label: Text(l10n.disclaimerReadLegalButton),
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

class _DisclaimerSection extends StatelessWidget {
  const _DisclaimerSection({required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final List<String> paragraphs = body.split('\n\n');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Semantics(
          header: true,
          child: Text(title, style: theme.textTheme.titleMedium),
        ),
        for (final String paragraph in paragraphs) ...<Widget>[
          const SizedBox(height: 6),
          Text(paragraph, style: theme.textTheme.bodyMedium),
        ],
      ],
    );
  }
}

/// The seven sections of the first-launch notice, in order. Shared
/// with the in-app User Disclaimer document so both stay identical.
List<({String title, String body})> disclaimerSections(AppLocalizations l10n) =>
    <({String title, String body})>[
      (title: l10n.disclaimerSection1Title, body: l10n.disclaimerSection1Body),
      (title: l10n.disclaimerSection2Title, body: l10n.disclaimerSection2Body),
      (title: l10n.disclaimerSection3Title, body: l10n.disclaimerSection3Body),
      (title: l10n.disclaimerSection4Title, body: l10n.disclaimerSection4Body),
      (title: l10n.disclaimerSection5Title, body: l10n.disclaimerSection5Body),
      (title: l10n.disclaimerSection6Title, body: l10n.disclaimerSection6Body),
      (title: l10n.disclaimerSection7Title, body: l10n.disclaimerSection7Body),
    ];
