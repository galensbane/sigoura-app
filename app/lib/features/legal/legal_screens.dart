import 'package:flutter/material.dart';

import '../../l10n/generated/app_localizations.dart';
import '../../theme/sigoura_theme.dart';
import '../../widgets/sigoura_scaffold_widgets.dart';
import 'offline_legal_documents.dart';

/// Builds a navigation route that honors OS reduced-motion preferences.
Route<T> buildAccessibleRoute<T>({
  required BuildContext context,
  required WidgetBuilder builder,
}) {
  final bool reduceMotion =
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  if (reduceMotion) {
    return PageRouteBuilder<T>(
      pageBuilder: (BuildContext ctx, _, _) => builder(ctx),
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
    );
  }
  return MaterialPageRoute<T>(builder: builder);
}

/// Screen `S5` — Information, Legal & Limitations Hub.
///
/// Reachable in one tap both BEFORE disclaimer acceptance (`S1`) and from the
/// main application shell. Uses native Flutter scrollable text views with zero
/// WebViews and zero clickable external links (`AC-UX-06`).
class LegalHubScreen extends StatelessWidget {
  const LegalHubScreen({required this.onToggleLocale, super.key});

  final VoidCallback onToggleLocale;

  void _openDocument(BuildContext context, LegalDocumentId id) {
    Navigator.of(context).push<void>(
      buildAccessibleRoute<void>(
        context: context,
        builder: (_) => LegalDocumentReaderScreen(
          documentId: id,
          onToggleLocale: onToggleLocale,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final Locale activeLocale = Localizations.localeOf(context);
    final ThemeData theme = Theme.of(context);
    final SigouraRiskTokens tokens =
        theme.extension<SigouraRiskTokens>() ?? SigouraRiskTokens.light;
    final List<OfflineLegalDocument> documents = buildOfflineLegalDocuments(
      locale: activeLocale,
      l10n: l10n,
    );

    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            SigouraTopBar(
              title: l10n.legalHubTitle,
              languageSwitchLabel: l10n.languageSwitchLabel,
              languageSwitchSemanticsLabel: l10n.languageSwitchTooltip,
              onToggleLocale: onToggleLocale,
              onBack: () => Navigator.of(context).maybePop(),
              backTooltip: l10n.backButtonTooltip,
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
                    Text(l10n.legalHubIntro, style: theme.textTheme.bodyLarge),
                    const SizedBox(height: 20),
                    for (int i = 0; i < documents.length; i++) ...<Widget>[
                      _LegalDocumentTile(
                        document: documents[i],
                        onTap: () => _openDocument(context, documents[i].id),
                      ),
                      if (i < documents.length - 1) const Divider(height: 1),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Offline scrollable plain-text reader for an individual legal, transparency,
/// or attribution document (`S5`).
class LegalDocumentReaderScreen extends StatelessWidget {
  const LegalDocumentReaderScreen({
    required this.documentId,
    required this.onToggleLocale,
    super.key,
  });

  /// Opens Flutter's offline licence page from Licences & Notices.
  static const Key thirdPartyLicensesButtonKey = ValueKey<String>(
    'legal_third_party_licenses_button',
  );

  final LegalDocumentId documentId;
  final VoidCallback onToggleLocale;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final Locale activeLocale = Localizations.localeOf(context);
    final ThemeData theme = Theme.of(context);
    final List<OfflineLegalDocument> documents = buildOfflineLegalDocuments(
      locale: activeLocale,
      l10n: l10n,
    );
    final OfflineLegalDocument doc = documents.firstWhere(
      (OfflineLegalDocument d) => d.id == documentId,
      orElse: () => documents.first,
    );

    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            SigouraTopBar(
              title: l10n.legalHubTitle,
              languageSwitchLabel: l10n.languageSwitchLabel,
              languageSwitchSemanticsLabel: l10n.languageSwitchTooltip,
              onToggleLocale: onToggleLocale,
              onBack: () => Navigator.of(context).maybePop(),
              backTooltip: l10n.backButtonTooltip,
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text(
                      doc.versionStatus,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 20),
                    Semantics(
                      header: true,
                      child: Text(
                        doc.title,
                        style: theme.textTheme.headlineSmall,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      doc.subtitle,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 20),
                    for (final LegalDocumentSection section
                        in doc.sections) ...<Widget>[
                      Semantics(
                        header: true,
                        child: Text(
                          section.heading,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      for (
                        int p = 0;
                        p < section.paragraphs.length;
                        p++
                      ) ...<Widget>[
                        Text(
                          section.paragraphs[p],
                          style: theme.textTheme.bodyMedium,
                        ),
                        if (p < section.paragraphs.length - 1 ||
                            section.bullets.isNotEmpty)
                          const SizedBox(height: 10),
                      ],
                      for (
                        int b = 0;
                        b < section.bullets.length;
                        b++
                      ) ...<Widget>[
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            ExcludeSemantics(
                              child: Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: Text(
                                  '•',
                                  style: theme.textTheme.bodyMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                            Expanded(
                              child: Text(
                                section.bullets[b],
                                style: theme.textTheme.bodyMedium,
                              ),
                            ),
                          ],
                        ),
                        if (b < section.bullets.length - 1)
                          const SizedBox(height: 8),
                      ],
                      const SizedBox(height: 24),
                    ],
                    if (documentId == LegalDocumentId.openSourceLicenses)
                      OutlinedButton(
                        key: thirdPartyLicensesButtonKey,
                        onPressed: () => showLicensePage(
                          context: context,
                          applicationName: l10n.appTitle,
                        ),
                        child: Text(l10n.legalViewThirdPartyLicensesButton),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LegalDocumentTile extends StatelessWidget {
  const _LegalDocumentTile({required this.document, required this.onTap});

  final OfflineLegalDocument document;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Semantics(
      button: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: SigouraTheme.primaryButtonHeight,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          document.title,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          document.subtitle,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  ExcludeSemantics(
                    child: Icon(
                      Icons.chevron_right_rounded,
                      color: theme.colorScheme.onSurface,
                      size: 28,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
