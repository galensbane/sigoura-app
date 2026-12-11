import 'package:flutter/material.dart';
import 'package:sigoura_engine/sigoura_engine.dart';

import '../../core/engine_session.dart';
import '../../core/sender/sender_assessment.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../theme/sigoura_theme.dart';
import '../../widgets/sigoura_scaffold_widgets.dart';
import '../legal/legal_screens.dart';
import 'evidence_localizer.dart';

/// Screen `S4` — Analysis Result Screen.
///
/// Key invariants:
/// - Triple-encoded risk banner (`HIGH_RISK` Red, `CAUTION` Amber,
///   `NO_INDICATORS_DETECTED` Neutral Gray; never green, never checkmarks,
///   never confidence percentages or guaranteed-safe claims).
/// - Places initial focus directly on the Risk Classification Banner upon
///   arrival.
/// - Routes all evidence strictly according to actual runtime
///   [EvidenceItem.signalType] with completion-aware empty states and zero
///   user-derived URL or text echoes.
/// - Displays verified-only version and freshness metadata (defaulting to
///   `Unverified data` and `Registry freshness: Unavailable` whenever metadata
///   is absent, corrupted, or unverified).
class AnalysisResultScreen extends StatefulWidget {
  const AnalysisResultScreen({
    required this.result,
    required this.engineSession,
    required this.appVersion,
    required this.onClearAndNewCheck,
    required this.onToggleLocale,
    this.composition = CheckComposition.messageOnly,
    super.key,
  });

  static const Key senderIncompleteCalloutKey = ValueKey<String>(
    's4_sender_incomplete_callout',
  );
  static const Key riskBannerKey = ValueKey<String>('s4_risk_banner');
  static const Key incompleteCalloutKey = ValueKey<String>(
    's4_incomplete_callout',
  );
  static const Key nextStepsCardKey = ValueKey<String>('s4_next_steps_card');
  static const Key observedSectionKey = ValueKey<String>(
    's4_observed_evidence_section',
  );
  static const Key heuristicSectionKey = ValueKey<String>(
    's4_heuristic_evidence_section',
  );
  static const Key unavailableSectionKey = ValueKey<String>(
    's4_unavailable_verification_section',
  );
  static const Key advisoryWarningKey = ValueKey<String>(
    's4_mandatory_advisory_warning',
  );
  static const Key scopeNoticeKey = ValueKey<String>('s4_scope_notice');
  static const Key clearNewCheckButtonKey = ValueKey<String>(
    's4_clear_new_check_button',
  );
  static const Key legalInfoButtonKey = ValueKey<String>(
    's4_open_legal_hub_button',
  );
  static const Key staleReminderBannerKey = ValueKey<String>(
    's4_stale_registry_reminder_banner',
  );
  static const Key freshnessStatusKey = ValueKey<String>(
    's4_registry_freshness_status',
  );
  static const Key versionFooterKey = ValueKey<String>(
    's4_version_status_footer',
  );
  static const Key syntheticNoticeKey = ValueKey<String>(
    's4_synthetic_dev_data_notice',
  );
  static const Key scopeStatusKey = ValueKey<String>('s4_scope_status_line');
  static const Key privacyLineKey = ValueKey<String>('s4_privacy_line');

  final AnalysisResult result;
  final VerifiedEngineSession engineSession;
  final String appVersion;
  final VoidCallback onClearAndNewCheck;
  final VoidCallback onToggleLocale;

  /// Which parts the check contained; drives message-neutral copy and names
  /// the incomplete part. Defaults to the unchanged message-only behavior.
  final CheckComposition composition;

  @override
  State<AnalysisResultScreen> createState() => AnalysisResultScreenState();
}

class AnalysisResultScreenState extends State<AnalysisResultScreen> {
  late final FocusNode _riskBannerFocusNode;

  @visibleForTesting
  FocusNode get debugRiskBannerFocusNode => _riskBannerFocusNode;

  @override
  void initState() {
    super.initState();
    _riskBannerFocusNode = FocusNode(debugLabel: 'S4RiskClassificationBanner');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _riskBannerFocusNode.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    _riskBannerFocusNode.dispose();
    super.dispose();
  }

  void _openLegalHub(BuildContext context) {
    Navigator.of(context).push<void>(
      buildAccessibleRoute<void>(
        context: context,
        builder: (_) => LegalHubScreen(onToggleLocale: widget.onToggleLocale),
      ),
    );
  }

  String _riskLabel(AppLocalizations l10n, RiskLevel level) {
    switch (level) {
      case RiskLevel.highRisk:
        return l10n.riskHighLabel;
      case RiskLevel.caution:
        return l10n.riskCautionLabel;
      case RiskLevel.noIndicatorsDetected:
        return l10n.riskNoIndicatorsLabel;
    }
  }

  List<String> _nextSteps(AppLocalizations l10n, RiskLevel level) {
    if (widget.composition.isSenderOnly) {
      switch (level) {
        case RiskLevel.highRisk:
          return <String>[
            l10n.senderOnlyHighRiskNextStep1,
            l10n.senderOnlyHighRiskNextStep2,
            l10n.senderOnlyHighRiskNextStep3,
            l10n.senderOnlyHighRiskNextStep4,
          ];
        case RiskLevel.caution:
        case RiskLevel.noIndicatorsDetected:
          return <String>[
            l10n.senderOnlyCautionNextStep1,
            l10n.senderOnlyCautionNextStep2,
            l10n.senderOnlyCautionNextStep3,
          ];
      }
    }
    switch (level) {
      case RiskLevel.highRisk:
        return <String>[
          l10n.highRiskNextStep1,
          l10n.highRiskNextStep2,
          l10n.highRiskNextStep3,
          l10n.highRiskNextStep4,
        ];
      case RiskLevel.caution:
        return <String>[
          l10n.cautionNextStep1,
          l10n.cautionNextStep2,
          l10n.cautionNextStep3,
        ];
      case RiskLevel.noIndicatorsDetected:
        return <String>[l10n.noIndicatorsNextStep2, l10n.noIndicatorsNextStep3];
    }
  }

  ({RiskTierStyle style, String title, String body})? _incompleteCallout(
    AppLocalizations l10n,
    SigouraRiskTokens tokens,
    AnalysisResult res,
  ) {
    final CheckComposition c = widget.composition;
    if (c.hasSender) {
      // Only the message part uses the message callout copy.
      if (!c.messageIncomplete) {
        return null;
      }
      if (res.riskLevel == RiskLevel.highRisk) {
        return (
          style: tokens.highRisk,
          title: l10n.incompleteHighRiskTitle,
          body: l10n.incompleteHighRiskBody,
        );
      }
      if (c.messageTimedOut) {
        return (
          style: tokens.caution,
          title: l10n.incompleteTimedOutTitle,
          body: l10n.incompleteTimedOutBody,
        );
      }
      if (c.messageHadError) {
        return (
          style: tokens.caution,
          title: l10n.incompleteErrorTitle,
          body: l10n.incompleteErrorBody,
        );
      }
      return (
        style: tokens.caution,
        title: l10n.incompletePartialTitle,
        body: l10n.incompletePartialBody,
      );
    }
    if (!res.isPartialAnalysis && !res.timedOut && !res.hadInternalError) {
      return null;
    }
    if (res.riskLevel == RiskLevel.highRisk) {
      return (
        style: tokens.highRisk,
        title: l10n.incompleteHighRiskTitle,
        body: l10n.incompleteHighRiskBody,
      );
    }
    if (res.timedOut) {
      return (
        style: tokens.caution,
        title: l10n.incompleteTimedOutTitle,
        body: l10n.incompleteTimedOutBody,
      );
    }
    if (res.hadInternalError) {
      return (
        style: tokens.caution,
        title: l10n.incompleteErrorTitle,
        body: l10n.incompleteErrorBody,
      );
    }
    return (
      style: tokens.caution,
      title: l10n.incompletePartialTitle,
      body: l10n.incompletePartialBody,
    );
  }

  /// The "checked portion of the message" copy applies only when the message
  /// part itself is partial. An incomplete sender part (for example
  /// over-limit input) uses the existing sender-incomplete wording.
  bool _messagePartial(AnalysisResult res) => widget.composition.hasSender
      ? widget.composition.messagePartial
      : res.isPartialAnalysis;

  String _emptyObservedCopy(AppLocalizations l10n, AnalysisResult res) {
    if (res.timedOut || res.hadInternalError) {
      return l10n.emptyObservedIncomplete;
    }
    if (_messagePartial(res)) {
      return l10n.emptyObservedPartial;
    }
    if (widget.composition.senderIncomplete) {
      return l10n.evSenderCheckIncomplete;
    }
    return l10n.emptyObservedCompleted;
  }

  String _emptyHeuristicCopy(AppLocalizations l10n, AnalysisResult res) {
    if (res.timedOut || res.hadInternalError) {
      return l10n.emptyHeuristicIncomplete;
    }
    if (_messagePartial(res)) {
      return l10n.emptyHeuristicPartial;
    }
    if (widget.composition.senderIncomplete) {
      return l10n.evSenderCheckIncomplete;
    }
    return l10n.emptyHeuristicCompleted;
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String localeCode = Localizations.localeOf(context).languageCode;
    final ThemeData theme = Theme.of(context);
    final SigouraRiskTokens tokens =
        theme.extension<SigouraRiskTokens>() ?? SigouraRiskTokens.light;
    final AnalysisResult res = widget.result;
    // DR-06: the verdict uses the runtime risk tokens in both themes; the
    // neutral frame has a slightly lighter 1.5-unit stroke.
    final RiskTierStyle riskStyle = tokens.styleFor(res.riskLevel);
    final bool isNeutral = res.riskLevel == RiskLevel.noIndicatorsDetected;

    final bool resultReportedAssetError = res.unavailableVerifications.any(
      (EvidenceItem e) =>
          e.ruleId == 'ASSET_INTEGRITY_ERROR' ||
          e.localizationKey == 'assetIntegrityError',
    );
    final bool canUseVerifiedOrgLookup =
        widget.engineSession.isMetadataVerified && !resultReportedAssetError;

    final PartitionedLocalizedEvidence evidence = partitionAndLocalizeEvidence(
      result: res,
      l10n: l10n,
      localeCode: localeCode,
      verifiedOrgDirectory: canUseVerifiedOrgLookup
          ? widget.engineSession.verifiedOrgDirectory
          : VerifiedOrganizationDirectory.empty,
    );

    final ({RiskTierStyle style, String title, String body})? incomplete =
        _incompleteCallout(l10n, tokens, res);
    final ({RiskTierStyle style, String title, String body})? senderIncomplete =
        widget.composition.senderIncomplete
        ? (
            style: res.riskLevel == RiskLevel.highRisk
                ? tokens.highRisk
                : tokens.caution,
            title: res.riskLevel == RiskLevel.highRisk
                ? l10n.incompleteHighRiskTitle
                : l10n.senderIncompleteTitle,
            body: res.riskLevel == RiskLevel.highRisk
                ? l10n.senderIncompleteHighRiskBody
                : l10n.evSenderCheckIncomplete,
          )
        : null;

    // Verified-only version & freshness evaluation.
    final EngineMetadata? hostMeta = widget.engineSession.verifiedMetadata;
    final bool workerInterrupted =
        res.metadata.rulesetVersion == 'bounded-worker-interrupted' ||
        res.metadata.registryVersion == 'bounded-worker-interrupted';
    final bool corruptOrUnimplementedMeta =
        res.metadata.rulesetVersion == 'corrupt-or-missing' ||
        res.metadata.registryVersion == 'corrupt-or-missing' ||
        !res.metadata.isAnalysisImplemented;

    final bool hasTrustedHostMeta =
        widget.engineSession.isMetadataVerified &&
        hostMeta != null &&
        !resultReportedAssetError;

    final String displayEngineVersion;
    final String displayRulesetVersion;
    final String displayRegistryVersion;

    if (!hasTrustedHostMeta ||
        (corruptOrUnimplementedMeta && !workerInterrupted)) {
      displayEngineVersion = l10n.metadataUnverifiedData;
      displayRulesetVersion = l10n.metadataUnverifiedData;
      displayRegistryVersion = l10n.metadataUnverifiedData;
    } else if (workerInterrupted) {
      displayEngineVersion = hostMeta.engineVersion;
      displayRulesetVersion = hostMeta.rulesetVersion;
      displayRegistryVersion = hostMeta.registryVersion;
    } else {
      displayEngineVersion = res.metadata.engineVersion;
      displayRulesetVersion = res.metadata.rulesetVersion;
      displayRegistryVersion = res.metadata.registryVersion;
    }

    final String checkStatusLabel;
    if (res.timedOut || res.hadInternalError) {
      checkStatusLabel = l10n.statusIncompleteCheck;
    } else if (res.isPartialAnalysis) {
      checkStatusLabel = l10n.statusPartialCheck;
    } else {
      checkStatusLabel = l10n.statusCompletedCheck;
    }

    final String scopeLabel = widget.composition.isSenderOnly
        ? l10n.resultScopeSender
        : widget.composition.hasSender
        ? l10n.resultScopeBoth
        : l10n.resultScopeMessage;

    final RegExp isoDateRegex = RegExp(r'^\d{4}-\d{2}-\d{2}$');
    final String? rawOldestDate = res.metadata.oldestRegistryEntryVerifiedAt;
    final String? verifiedOldestDate =
        (hasTrustedHostMeta &&
            !corruptOrUnimplementedMeta &&
            !workerInterrupted &&
            rawOldestDate != null &&
            isoDateRegex.hasMatch(rawOldestDate))
        ? rawOldestDate
        : null;
    final bool showStaleBanner =
        verifiedOldestDate != null && res.metadata.staleRegistryEntryCount > 0;

    return PopScope<void>(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, _) {
        if (!didPop) {
          widget.onClearAndNewCheck();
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
                onToggleLocale: widget.onToggleLocale,
                onBack: widget.onClearAndNewCheck,
                backTooltip: l10n.backButtonTooltip,
                onOpenLegalInfo: () => _openLegalHub(context),
                legalInfoTooltip: l10n.legalInfoTooltip,
                legalInfoLabel: l10n.infoButtonLabel,
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Focus(
                        focusNode: _riskBannerFocusNode,
                        autofocus: true,
                        child: Semantics(
                          container: true,
                          header: true,
                          liveRegion: true,
                          child: MergeSemantics(
                            child: Container(
                              key: AnalysisResultScreen.riskBannerKey,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 15,
                                vertical: 14,
                              ),
                              decoration: BoxDecoration(
                                color: riskStyle.surface,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: riskStyle.border,
                                  width: isNeutral ? 1.5 : 2,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: <Widget>[
                                      ExcludeSemantics(
                                        child: Icon(
                                          riskStyle.icon,
                                          color: riskStyle.foreground,
                                          size: 28,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Text(
                                          _riskLabel(l10n, res.riskLevel),
                                          style: theme.textTheme.headlineMedium
                                              ?.copyWith(
                                                color: riskStyle.foreground,
                                              ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  if (res.riskLevel ==
                                      RiskLevel.noIndicatorsDetected)
                                    Text.rich(
                                      TextSpan(
                                        style: TextStyle(
                                          fontSize: 16,
                                          height: 1.4,
                                          color: riskStyle.foreground,
                                        ),
                                        children: <InlineSpan>[
                                          TextSpan(
                                            text:
                                                '${l10n.riskNoIndicatorsCaveat} ',
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          TextSpan(
                                            text: l10n
                                                .riskNoIndicatorsSupportingBody,
                                          ),
                                        ],
                                      ),
                                    )
                                  else
                                    Text(
                                      res.riskLevel == RiskLevel.highRisk
                                          ? l10n.riskHighImmediateWarning
                                          : widget.composition.isSenderOnly
                                          ? l10n.senderOnlyCautionImmediateWarning
                                          : l10n.riskCautionImmediateWarning,
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w600,
                                        height: 1.4,
                                        color: riskStyle.foreground,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),

                      if (senderIncomplete != null) ...<Widget>[
                        const SizedBox(height: 12),
                        SigouraInsetCallout(
                          key: AnalysisResultScreen.senderIncompleteCalloutKey,
                          title: senderIncomplete.title,
                          body: senderIncomplete.body,
                        ),
                      ],
                      if (incomplete != null) ...<Widget>[
                        const SizedBox(height: 12),
                        SigouraInsetCallout(
                          key: AnalysisResultScreen.incompleteCalloutKey,
                          title: incomplete.title,
                          body: incomplete.body,
                        ),
                      ],
                      const SizedBox(height: 10),
                      Text(
                        '$scopeLabel · $checkStatusLabel',
                        key: AnalysisResultScreen.scopeStatusKey,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 12),
                      _NextStepsSection(
                        key: AnalysisResultScreen.nextStepsCardKey,
                        heading: l10n.resultNextStepsHeading,
                        items: _nextSteps(l10n, res.riskLevel),
                        emphasizeLead: !isNeutral,
                        localeCode: localeCode,
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        key: AnalysisResultScreen.clearNewCheckButtonKey,
                        onPressed: widget.onClearAndNewCheck,
                        icon: const ExcludeSemantics(
                          child: Icon(Icons.arrow_forward_rounded),
                        ),
                        label: Text(l10n.clearNewCheckButton),
                      ),
                      const SizedBox(height: 20),
                      Semantics(
                        header: true,
                        child: Text(
                          l10n.resultExplanationHeading,
                          style: theme.textTheme.titleLarge,
                        ),
                      ),
                      _ResultSection(
                        key: AnalysisResultScreen.observedSectionKey,
                        heading: widget.composition.hasSender
                            ? l10n.observedSectionHeadingNeutral
                            : l10n.observedSectionHeading,
                        items: evidence.observedLines,
                        emptyStateText: _emptyObservedCopy(l10n, res),
                      ),
                      _ResultSection(
                        key: AnalysisResultScreen.heuristicSectionKey,
                        heading: l10n.heuristicSectionHeading,
                        items: evidence.heuristicLines,
                        emptyStateText: _emptyHeuristicCopy(l10n, res),
                      ),
                      _ResultSection(
                        key: AnalysisResultScreen.unavailableSectionKey,
                        heading: l10n.unavailableSectionHeading,
                        items: evidence.unavailableLines,
                        showDivider: false,
                      ),
                      const SizedBox(height: 8),
                      Divider(
                        height: 1,
                        color: theme.colorScheme.outlineVariant,
                      ),
                      const SizedBox(height: 16),

                      SigouraOfflineBadge(
                        label: l10n.resultOfflineBadge,
                        tokens: tokens,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        l10n.resultConciseWarning,
                        key: AnalysisResultScreen.advisoryWarningKey,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        l10n.resultScopeNotice,
                        key: AnalysisResultScreen.scopeNoticeKey,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        l10n.inputPrivacyHelperNotice,
                        key: AnalysisResultScreen.privacyLineKey,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: TextButton.icon(
                          key: AnalysisResultScreen.legalInfoButtonKey,
                          onPressed: () => _openLegalHub(context),
                          icon: const ExcludeSemantics(
                            child: Icon(Icons.info_outline_rounded),
                          ),
                          label: Text(l10n.legalInfoActionLabel),
                        ),
                      ),
                      const SizedBox(height: 12),

                      if (widget
                          .engineSession
                          .isSyntheticDevelopmentData) ...<Widget>[
                        SigouraCalloutBanner(
                          key: AnalysisResultScreen.syntheticNoticeKey,
                          style: tokens.caution,
                          title: l10n.syntheticDevDataBannerTitle,
                          body: l10n.syntheticDevDataBannerBody,
                        ),
                        const SizedBox(height: 12),
                      ],
                      if (showStaleBanner) ...<Widget>[
                        SigouraInsetCallout(
                          key: AnalysisResultScreen.staleReminderBannerKey,
                          body: l10n.registryStaleReminderBanner(
                            verifiedOldestDate,
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      Text(
                        verifiedOldestDate != null
                            ? l10n.registryFreshnessVerifiedDate(
                                verifiedOldestDate,
                              )
                            : l10n.registryFreshnessUnavailable,
                        key: AnalysisResultScreen.freshnessStatusKey,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        l10n.resultVersionFooter(
                          widget.appVersion,
                          displayEngineVersion,
                          displayRulesetVersion,
                          displayRegistryVersion,
                          checkStatusLabel,
                        ),
                        key: AnalysisResultScreen.versionFooterKey,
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

/// Plain evidence group with a heading and a divider below it.
class _ResultSection extends StatelessWidget {
  const _ResultSection({
    required this.heading,
    required this.items,
    this.emptyStateText,
    this.showDivider = true,
    super.key,
  });

  final String heading;
  final List<String> items;
  final String? emptyStateText;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final TextStyle? itemStyle = theme.textTheme.bodyMedium;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 13),
      decoration: showDivider
          ? BoxDecoration(
              border: Border(
                bottom: BorderSide(color: theme.colorScheme.outlineVariant),
              ),
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Semantics(
            header: true,
            child: Text(
              heading,
              style: theme.textTheme.titleMedium?.copyWith(
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          if (emptyStateText != null && items.isEmpty) ...<Widget>[
            const SizedBox(height: 6),
            Text(
              emptyStateText!,
              style: itemStyle?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          for (final String item in items) ...<Widget>[
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                ExcludeSemantics(child: Text('•', style: itemStyle)),
                const SizedBox(width: 8),
                Expanded(child: Text(item, style: itemStyle)),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Numbered practical guidance. The first step of a HIGH_RISK or CAUTION
/// result highlights a short lead phrase in bold; the full approved sentence
/// is always shown and read unchanged.
class _NextStepsSection extends StatelessWidget {
  const _NextStepsSection({
    required this.heading,
    required this.items,
    required this.emphasizeLead,
    required this.localeCode,
    super.key,
  });

  final String heading;
  final List<String> items;
  final bool emphasizeLead;
  final String localeCode;

  /// Leading words emphasized in the first step: two, or three for a Greek
  /// step starting with the negation `Μη`.
  static int leadWordCount(String text, String localeCode) {
    final List<String> words = text.split(' ');
    return localeCode == 'el' && words.first == 'Μη' ? 3 : 2;
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final TextStyle? stepStyle = theme.textTheme.bodyLarge;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Semantics(
          header: true,
          child: Text(heading, style: theme.textTheme.titleLarge),
        ),
        for (int i = 0; i < items.length; i++) ...<Widget>[
          const SizedBox(height: 8),
          MergeSemantics(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                ExcludeSemantics(
                  // At least 22 units, wider when larger text needs it, so
                  // the number never wraps (UI-F3).
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 22),
                    child: Text(
                      '${i + 1}.',
                      style: stepStyle?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text.rich(
                    _stepSpan(items[i], emphasizeLead && i == 0),
                    style: stepStyle,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  InlineSpan _stepSpan(String text, bool emphasize) {
    if (!emphasize) {
      return TextSpan(text: text);
    }
    final List<String> words = text.split(' ');
    final int lead = leadWordCount(text, localeCode);
    if (words.length <= lead) {
      return TextSpan(text: text);
    }
    return TextSpan(
      children: <InlineSpan>[
        TextSpan(
          text: words.take(lead).join(' '),
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        TextSpan(text: ' ${words.skip(lead).join(' ')}'),
      ],
    );
  }
}
