/// Single Authoritative Conservative Risk Classification Aggregator.
///
/// Enforces the exact monotonic precedence table:
/// - Priority 1: Independently established HIGH_RISK evidence (preserved even
///   during partial analysis or subsequent parse errors, with explicit
///   incomplete-check disclosure).
/// - Priority 2: Fatal internal engine error, asset-integrity failure, or
///   worker timeout/cancellation without prior Priority 1 evidence -> CAUTION.
/// - Priority 3: Any conservative CAUTION condition -> CAUTION.
/// - Priority 4: Complete, error-free analysis of supported input with zero
///   Priority 1–3 findings -> NO_INDICATORS_DETECTED (Neutral Gray + caveat).
///
/// Privacy & simplicity guarantees (`AC-UX-04`, `AC-DET-02`):
/// - NEVER emits user-derived URL strings, hosts, domains, paths, queries, or
///   text excerpts into `AnalysisResult`, `EvidenceItem.params`, or streamed
///   checkpoints. Emits ONLY static `localizationKey`s, static trusted registry
///   organization names, and non-sensitive numeric metadata.
/// - Evaluates destinations independently (`_DestinationAssessment`) so one
///   URL's official match or deceptive path never corrupts another URL.
/// - Uses active solicitation rules paired with narrowly scoped local negation
///   rather than global or clause-wide educational suppression.
library;

import '../assets/confusables.dart';
import '../assets/psl.dart';
import '../assets/registry.dart';
import '../assets/ruleset.dart';
import '../models.dart';
import '../text/prose_normalizer.dart';
import '../url/url_analyzer.dart';

typedef HighRiskCheckpointCallback = void Function(EvidenceItem item);

class RiskAggregator {
  const RiskAggregator._();

  /// Narrowly scoped prohibitive/educational prefixes checked ONLY immediately
  /// before a matched solicitation verb within the same punctuation-bounded
  /// segment (never skipping a clause or hiding a subsequent active demand).
  static const List<String> _localNegationPrefixes = <String>[
    'never ',
    'do not ',
    "don't ",
    'dont ',
    'μην ',
    'μη ',
    'min ',
    'mhn ',
    'mh ',
    'fraudsters ',
    'scammers ',
    'απατεωνεσ ',
  ];

  /// Host-name terms suggesting payment or security, in addition to the
  /// ruleset's deceptive path keywords.
  static const Set<String> _sensitiveHostTerms = <String>{
    'pay',
    'payment',
    'payments',
    'security',
    'pliromi',
  };

  static AnalysisResult evaluate({
    required AnalysisRequest request,
    required PublicSuffixList psl,
    required ConfusablesTable confusables,
    required TrustedDomainRegistry registry,
    required DetectionRuleset ruleset,
    required ExecutionBudgets budgets,
    required String engineVersion,
    HighRiskCheckpointCallback? onHighRiskCheckpoint,
    void Function()? testOnlyHookAfterUrlStage,
    void Function()? testOnlyHookInsideEvaluation,
  }) {
    final DateTime referenceUtc = (request.referenceTimeUtc ?? DateTime.now())
        .toUtc();
    final RegistryFreshnessSummary freshness = registry.evaluateFreshness(
      referenceUtc,
      budgets.registryStaleThresholdDays,
    );
    final EngineMetadata metadata = EngineMetadata(
      engineVersion: engineVersion,
      rulesetVersion: ruleset.rulesetVersion,
      registryVersion: registry.registryVersion,
      isAnalysisImplemented: true,
      oldestRegistryEntryVerifiedAt: freshness.oldestVerifiedAtIso,
      staleRegistryEntryCount: freshness.staleEntryCount,
    );

    final List<EvidenceItem> observed = <EvidenceItem>[];
    final List<EvidenceItem> heuristics = <EvidenceItem>[];
    final List<EvidenceItem> unavailable = <EvidenceItem>[
      EvidenceItem(
        ruleId: 'OFFLINE_LIMITS_NO_LIVE_VERIFICATION',
        signalType: SignalType.unavailableVerification,
        severity: EvidenceSeverity.info,
        localizationKey: 'offlineUnavailableChecks',
      ),
    ];

    bool hasHighRisk = false;
    bool hasCaution = false;
    bool isPartialAnalysis = false;

    void addObserved(
      EvidenceItem item, {
      bool isHigh = false,
      bool isCaution = false,
    }) {
      observed.add(item);
      if (isHigh) {
        hasHighRisk = true;
        onHighRiskCheckpoint?.call(item);
      } else if (isCaution) {
        hasCaution = true;
      }
    }

    void addHeuristic(
      EvidenceItem item, {
      bool isHigh = false,
      bool isCaution = false,
    }) {
      heuristics.add(item);
      if (isHigh) {
        hasHighRisk = true;
        onHighRiskCheckpoint?.call(item);
      } else if (isCaution) {
        hasCaution = true;
      }
    }

    void addUnavailable(EvidenceItem item, {bool triggersCaution = false}) {
      unavailable.add(item);
      if (triggersCaution) {
        hasCaution = true;
      }
    }

    // 1. Enforce input truncation cap FIRST so oversized whitespace-only inputs
    //    always disclose `isPartialAnalysis == true`.
    final String rawInput = request.rawText;
    final bool truncatedInput = rawInput.length > budgets.maxInputChars;
    final String boundedInput = truncatedInput
        ? rawInput.substring(0, budgets.maxInputChars)
        : rawInput;
    if (truncatedInput) {
      isPartialAnalysis = true;
      addUnavailable(
        EvidenceItem(
          ruleId: 'INPUT_TRUNCATED_PARTIAL_ANALYSIS',
          signalType: SignalType.unavailableVerification,
          severity: EvidenceSeverity.medium,
          localizationKey: 'partialAnalysisTruncated',
          params: <String, String>{
            'maxChars': budgets.maxInputChars.toString(),
          },
        ),
        triggersCaution: true,
      );
    }

    if (boundedInput.trim().isEmpty) {
      addUnavailable(
        EvidenceItem(
          ruleId: 'INPUT_EMPTY_OR_WHITESPACE',
          signalType: SignalType.unavailableVerification,
          severity: EvidenceSeverity.medium,
          localizationKey: 'inputEmptyOrUnsupported',
        ),
        triggersCaution: true,
      );
      return AnalysisResult(
        riskLevel: RiskLevel.caution,
        observedEvidence: observed,
        heuristicInferences: heuristics,
        unavailableVerifications: unavailable,
        isPartialAnalysis: isPartialAnalysis,
        hadInternalError: false,
        isOfflineOnly: true,
        metadata: metadata,
      );
    }

    testOnlyHookInsideEvaluation?.call();

    // 2. Separate raw URL tokens from prose BEFORE any prose normalization.
    final UrlExtractionResult extraction = UrlAnalyzer.extractUrls(
      boundedInput,
      maxUrls: budgets.maxUrls,
    );
    if (extraction.exceededUrlCap) {
      isPartialAnalysis = true;
      addUnavailable(
        EvidenceItem(
          ruleId: 'URL_COUNT_CAPPED_PARTIAL_ANALYSIS',
          signalType: SignalType.unavailableVerification,
          severity: EvidenceSeverity.medium,
          localizationKey: 'partialAnalysisUrlCap',
          params: <String, String>{'maxUrls': budgets.maxUrls.toString()},
        ),
        triggersCaution: true,
      );
    }

    // 3. Stage 1 — Inspect all extracted raw URLs independently into
    //    per-destination assessments. High-confidence structural spoofs are
    //    always emitted first and never dropped by later parsing errors.
    final List<_DestinationAssessment> destinations =
        <_DestinationAssessment>[];

    for (final RawUrlSpan span in extraction.spans) {
      final AnalyzedUrl url = UrlAnalyzer.analyzeUrl(
        span,
        psl: psl,
        confusables: confusables,
        maxSingleUrlChars: budgets.maxSingleUrlChars,
      );

      final bool urlHasDeceptivePath = _containsDeceptivePath(
        url.pathAndQueryLower,
        ruleset.deceptivePathKeywords,
      );

      if (url.isOversized) {
        isPartialAnalysis = true;
        addObserved(
          EvidenceItem(
            ruleId: 'OVERSIZED_OR_AMBIGUOUS_URL',
            signalType: SignalType.observedEvidence,
            severity: EvidenceSeverity.medium,
            localizationKey: 'urlMalformedOrUnsupported',
          ),
          isCaution: true,
        );
      }

      if (url.isExecutableOrRiskyScheme) {
        addObserved(
          EvidenceItem(
            ruleId: 'URL_EXECUTABLE_OR_RISKY_SCHEME',
            signalType: SignalType.observedEvidence,
            severity: EvidenceSeverity.high,
            localizationKey: 'urlExecutableScheme',
          ),
          isHigh: true,
        );
        destinations.add(
          _DestinationAssessment(
            url: url,
            matchedOfficialEntry: null,
            isShortener: false,
            hasDeceptivePath: urlHasDeceptivePath,
            isLookAlikeTypo: false,
            lookAlikeTargetEntryId: null,
            isUnverifiedNonOfficial: true,
          ),
        );
        continue;
      }

      // Priority 1 structural spoofing signals (orthogonal & monotonic).
      if (url.hasZeroWidthOrBidi) {
        addObserved(
          EvidenceItem(
            ruleId: 'URL_ZERO_WIDTH_OR_BIDI',
            signalType: SignalType.observedEvidence,
            severity: EvidenceSeverity.high,
            localizationKey: 'urlHiddenUnicodeChars',
          ),
          isHigh: true,
        );
      }

      if (url.hasUserinfoAtSpoof) {
        addObserved(
          EvidenceItem(
            ruleId: 'URL_USERINFO_SPOOF',
            signalType: SignalType.observedEvidence,
            severity: EvidenceSeverity.high,
            localizationKey: 'urlUserinfoSpoof',
          ),
          isHigh: true,
        );
      }

      if (url.hasBackslashAuthoritySpoof) {
        addObserved(
          EvidenceItem(
            ruleId: 'URL_BACKSLASH_AUTHORITY_SPOOF',
            signalType: SignalType.observedEvidence,
            severity: EvidenceSeverity.high,
            localizationKey: 'urlBackslashAuthoritySpoof',
          ),
          isHigh: true,
        );
      } else if (url.hasBackslashAmbiguity) {
        addObserved(
          EvidenceItem(
            ruleId: 'URL_BACKSLASH_AMBIGUITY',
            signalType: SignalType.observedEvidence,
            severity: EvidenceSeverity.medium,
            localizationKey: 'urlBackslashAmbiguity',
          ),
          isCaution: true,
        );
      }

      if (url.hasUnicodeSeparator) {
        final String hostSkeleton = url.unicodeHost != null
            ? confusables.skeleton(url.unicodeHost!)
            : '';
        final bool mimicsProtected = registry.entries.any(
          (RegistryEntry e) => e.fullHostComparisonHosts.contains(hostSkeleton),
        );
        addObserved(
          EvidenceItem(
            ruleId: mimicsProtected
                ? 'URL_UNICODE_SEPARATOR_SPOOF'
                : 'URL_UNICODE_SEPARATOR',
            signalType: SignalType.observedEvidence,
            severity: mimicsProtected
                ? EvidenceSeverity.high
                : EvidenceSeverity.medium,
            localizationKey: 'urlUnicodeSeparator',
          ),
          isHigh: mimicsProtected,
          isCaution: !mimicsProtected,
        );
      }

      if (url.hasPercentEncodedHostDelimiterSpoof) {
        addObserved(
          EvidenceItem(
            ruleId: 'URL_PERCENT_ENCODED_HOST_SPOOF',
            signalType: SignalType.observedEvidence,
            severity: EvidenceSeverity.high,
            localizationKey: 'urlPercentEncodedHost',
          ),
          isHigh: true,
        );
      } else if (url.hasPercentEncodedHost && !url.hasInvalidPercentEncoding) {
        addObserved(
          EvidenceItem(
            ruleId: 'URL_PERCENT_ENCODED_HOST',
            signalType: SignalType.observedEvidence,
            severity: EvidenceSeverity.medium,
            localizationKey: 'urlPercentEncodedHost',
          ),
          isCaution: true,
        );
      }

      if (url.hasInvalidPercentEncoding) {
        addObserved(
          EvidenceItem(
            ruleId: 'URL_INVALID_PERCENT_ENCODING',
            signalType: SignalType.observedEvidence,
            severity: EvidenceSeverity.medium,
            localizationKey: 'urlMalformedOrUnsupported',
          ),
          isCaution: true,
        );
      }

      if (url.hasMalformedPort) {
        addObserved(
          EvidenceItem(
            ruleId: 'URL_MALFORMED_PORT',
            signalType: SignalType.observedEvidence,
            severity: EvidenceSeverity.medium,
            localizationKey: 'urlMalformedOrUnsupported',
          ),
          isCaution: true,
        );
      } else if (url.hasNonStandardPort) {
        addObserved(
          EvidenceItem(
            ruleId: 'URL_NON_STANDARD_PORT',
            signalType: SignalType.observedEvidence,
            severity: EvidenceSeverity.medium,
            localizationKey: 'urlNonStandardPort',
          ),
          isCaution: true,
        );
      }

      if (url.isNumericOrIpHost) {
        final bool highIp = urlHasDeceptivePath;
        addObserved(
          EvidenceItem(
            ruleId: highIp
                ? 'URL_IP_HOST_CREDENTIAL_LURE'
                : 'URL_NUMERIC_OR_IP_HOST',
            signalType: SignalType.observedEvidence,
            severity: highIp ? EvidenceSeverity.high : EvidenceSeverity.medium,
            localizationKey: 'urlNumericOrIpHost',
          ),
          isHigh: highIp,
          isCaution: !highIp,
        );
        destinations.add(
          _DestinationAssessment(
            url: url,
            matchedOfficialEntry: null,
            isShortener: false,
            hasDeceptivePath: urlHasDeceptivePath,
            isLookAlikeTypo: false,
            lookAlikeTargetEntryId: null,
            isUnverifiedNonOfficial: true,
          ),
        );
        continue;
      }

      if (url.isMalformedOrUnsupported || url.canonicalAsciiHost == null) {
        if (!url.hasMalformedPort &&
            !url.hasInvalidPercentEncoding &&
            !url.isOversized) {
          addObserved(
            EvidenceItem(
              ruleId: 'URL_MALFORMED_OR_UNSUPPORTED',
              signalType: SignalType.observedEvidence,
              severity: EvidenceSeverity.medium,
              localizationKey: 'urlMalformedOrUnsupported',
            ),
            isCaution: true,
          );
        }
        destinations.add(
          _DestinationAssessment(
            url: url,
            matchedOfficialEntry: null,
            isShortener: false,
            hasDeceptivePath: urlHasDeceptivePath,
            isLookAlikeTypo: false,
            lookAlikeTargetEntryId: null,
            isUnverifiedNonOfficial: true,
          ),
        );
        continue;
      }

      if (url.hasInvalidOrUnsupportedIdna) {
        addObserved(
          EvidenceItem(
            ruleId: 'URL_UNSUPPORTED_OR_INVALID_IDNA',
            signalType: SignalType.observedEvidence,
            severity: EvidenceSeverity.medium,
            localizationKey: 'urlUnsupportedOrInvalidIdna',
          ),
          isCaution: true,
        );
      }

      if (url.hasMixedScriptLabels) {
        addObserved(
          EvidenceItem(
            ruleId: 'URL_HOMOGLYPH_MIXED_SCRIPT',
            signalType: SignalType.observedEvidence,
            severity: EvidenceSeverity.high,
            localizationKey: 'urlHomoglyphMixedScript',
          ),
          isHigh: true,
        );
      }

      // Check known URL shorteners.
      final String? reg = url.registrableDomain?.toLowerCase();
      final bool isShortener =
          reg != null && ruleset.urlShorteners.contains(reg);
      if (isShortener) {
        addObserved(
          EvidenceItem(
            ruleId: 'URL_SHORTENER_OPAQUE',
            signalType: SignalType.observedEvidence,
            severity: EvidenceSeverity.medium,
            localizationKey: 'urlShortenerOpaque',
          ),
          isCaution: true,
        );
        addUnavailable(
          EvidenceItem(
            ruleId: 'URL_SHORTENER_REDIRECT_UNAVAILABLE',
            signalType: SignalType.unavailableVerification,
            severity: EvidenceSeverity.info,
            localizationKey: 'urlShortenerCannotResolveOffline',
          ),
        );
        destinations.add(
          _DestinationAssessment(
            url: url,
            matchedOfficialEntry: null,
            isShortener: true,
            hasDeceptivePath: urlHasDeceptivePath,
            isLookAlikeTypo: false,
            lookAlikeTargetEntryId: null,
            isUnverifiedNonOfficial: true,
          ),
        );
        continue;
      }

      // Exact-host & opt-in authorized-subdomain registry matching:
      // strictly gated on `url.hasValidAuthority`.
      if (url.hasValidAuthority) {
        final RegistryHostMatch regMatch = registry.matchHost(
          url.canonicalAsciiHost!,
          referenceUtc: referenceUtc,
          staleThresholdDays: budgets.registryStaleThresholdDays,
        );

        if (regMatch.isMatched && regMatch.entry != null) {
          // Static, registry-derived claim marker for exact hosts outside the
          // entry's message-claim hosts. Never emitted for legacy data.
          final bool destinationOnly =
              regMatch.kind == HostMatchKind.exactHost &&
              !regMatch.isMessageClaimHost;
          addObserved(
            EvidenceItem(
              ruleId: regMatch.kind == HostMatchKind.exactHost
                  ? 'REGISTRY_EXACT_HOST_MATCH'
                  : 'REGISTRY_AUTHORIZED_SUBDOMAIN_MATCH',
              signalType: SignalType.observedEvidence,
              severity: EvidenceSeverity.info,
              localizationKey: 'registryHostMatchedNotProof',
              params: <String, String>{
                'organization': regMatch.entry!.displayNameEn,
                if (destinationOnly)
                  kRegistryClaimScopeParam: kRegistryClaimScopeDestinationOnly,
              },
            ),
          );
          if (regMatch.isStale) {
            addUnavailable(
              EvidenceItem(
                ruleId: 'REGISTRY_ENTRY_STALE',
                signalType: SignalType.unavailableVerification,
                severity: EvidenceSeverity.medium,
                localizationKey: 'registryEntryStaleCaution',
                params: <String, String>{
                  'organization': regMatch.entry!.displayNameEn,
                  'ageDays': regMatch.ageDays.toString(),
                  if (destinationOnly)
                    kRegistryClaimScopeParam:
                        kRegistryClaimScopeDestinationOnly,
                },
              ),
              triggersCaution: true,
            );
          }
          destinations.add(
            _DestinationAssessment(
              url: url,
              matchedOfficialEntry: regMatch.entry,
              isShortener: false,
              hasDeceptivePath: urlHasDeceptivePath,
              isLookAlikeTypo: false,
              lookAlikeTargetEntryId: null,
              isUnverifiedNonOfficial: false,
            ),
          );
          continue;
        }
      }

      // Host is NOT a clean verified official destination.
      final DomainImpersonationMatch? imp = registry.detectDomainImpersonation(
        canonicalAsciiHost: url.canonicalAsciiHost!,
        unicodeHost: url.unicodeHost ?? url.canonicalAsciiHost!,
        registrableDomain: url.registrableDomain,
        subdomain: url.subdomain,
        confusables: confusables,
        psl: psl,
        sensitiveTerms: <String>{
          ...ruleset.deceptivePathKeywords,
          ..._sensitiveHostTerms,
        },
      );

      bool isLookAlikeTypo = false;
      String? lookAlikeTargetEntryId;

      if (imp != null) {
        final Map<String, String> orgParams = <String, String>{
          'organization': imp.targetEntry.displayNameEn,
        };
        switch (imp.kind) {
          case ImpersonationKind.homoglyphSkeletonCollision:
            addObserved(
              EvidenceItem(
                ruleId: 'URL_HOMOGLYPH_BRAND_SPOOF',
                signalType: SignalType.observedEvidence,
                severity: EvidenceSeverity.high,
                localizationKey: 'urlHomoglyphBrandSpoof',
                params: orgParams,
              ),
              isHigh: true,
            );
          case ImpersonationKind.misleadingSubdomain:
            addObserved(
              EvidenceItem(
                ruleId: 'URL_MISLEADING_BRAND_SUBDOMAIN',
                signalType: SignalType.observedEvidence,
                severity: EvidenceSeverity.high,
                localizationKey: 'urlMisleadingBrandSubdomain',
                params: orgParams,
              ),
              isHigh: true,
            );
          case ImpersonationKind.bankLookAlike:
            isLookAlikeTypo = true;
            lookAlikeTargetEntryId = imp.targetEntry.id;
            addHeuristic(
              EvidenceItem(
                ruleId: 'URL_BANK_LOOKALIKE_DOMAIN',
                signalType: SignalType.heuristicInference,
                severity: EvidenceSeverity.high,
                localizationKey: 'urlLookAlikeDomain',
                params: orgParams,
              ),
              isHigh: true,
            );
          case ImpersonationKind.brandWithSensitiveTerm:
            addHeuristic(
              EvidenceItem(
                ruleId: 'URL_BRAND_NAME_WITH_SENSITIVE_TERM',
                signalType: SignalType.heuristicInference,
                severity: EvidenceSeverity.high,
                localizationKey: 'urlBrandNameWithSensitiveTerm',
                params: orgParams,
              ),
              isHigh: true,
            );
          case ImpersonationKind.brandNameInUnlistedDomain:
            isLookAlikeTypo = true;
            lookAlikeTargetEntryId = imp.targetEntry.id;
            addHeuristic(
              EvidenceItem(
                ruleId: 'URL_BRAND_NAME_IN_UNLISTED_DOMAIN',
                signalType: SignalType.heuristicInference,
                severity: EvidenceSeverity.medium,
                localizationKey: 'urlBrandNameInUnlistedDomain',
                params: orgParams,
              ),
              isCaution: true,
            );
          case ImpersonationKind.lookAlikeTypo:
            isLookAlikeTypo = true;
            lookAlikeTargetEntryId = imp.targetEntry.id;
            addHeuristic(
              EvidenceItem(
                ruleId: 'URL_LOOKALIKE_DOMAIN_SIMILARITY',
                signalType: SignalType.heuristicInference,
                severity: EvidenceSeverity.medium,
                localizationKey: 'urlLookAlikeDomain',
                params: orgParams,
              ),
              isCaution: true,
            );
        }
      } else if (url.isSingleScriptUnknownIdn) {
        addObserved(
          EvidenceItem(
            ruleId: 'URL_UNKNOWN_SINGLE_SCRIPT_IDN',
            signalType: SignalType.observedEvidence,
            severity: EvidenceSeverity.medium,
            localizationKey: 'urlUnknownDomain',
          ),
          isCaution: true,
        );
      } else {
        addObserved(
          EvidenceItem(
            ruleId: 'URL_UNKNOWN_DOMAIN',
            signalType: SignalType.observedEvidence,
            severity: EvidenceSeverity.medium,
            localizationKey: 'urlUnknownDomain',
          ),
          isCaution: true,
        );
      }

      destinations.add(
        _DestinationAssessment(
          url: url,
          matchedOfficialEntry: null,
          isShortener: false,
          hasDeceptivePath: urlHasDeceptivePath,
          isLookAlikeTypo: isLookAlikeTypo,
          lookAlikeTargetEntryId: lookAlikeTargetEntryId,
          isUnverifiedNonOfficial: true,
        ),
      );
    }

    testOnlyHookAfterUrlStage?.call();

    // 4. Stage 2 — Prose-Only Normalization, Language Coverage & Active
    //    Social Engineering Rules with Narrow Local Negation.
    final ProseAnalysisView prose = ProseNormalizer.normalize(
      extraction.proseWithoutUrls,
    );

    if (prose.hasZeroWidthOrBidiChars) {
      addObserved(
        EvidenceItem(
          ruleId: 'PROSE_HIDDEN_UNICODE_CHARS',
          signalType: SignalType.observedEvidence,
          severity: EvidenceSeverity.medium,
          localizationKey: 'proseHiddenUnicodeChars',
        ),
        isCaution: true,
      );
    }

    if (prose.hasBinaryOrControlChars) {
      addUnavailable(
        EvidenceItem(
          ruleId: 'INPUT_BINARY_OR_CONTROL_CHARS',
          signalType: SignalType.unavailableVerification,
          severity: EvidenceSeverity.medium,
          localizationKey: 'inputUnsupportedBinaryOrControl',
        ),
        triggersCaution: true,
      );
    }

    if (prose.hasUnsupportedScriptMajority) {
      addUnavailable(
        EvidenceItem(
          ruleId: 'INPUT_UNSUPPORTED_LANGUAGE_OR_SCRIPT',
          signalType: SignalType.unavailableVerification,
          severity: EvidenceSeverity.medium,
          localizationKey: 'inputUnsupportedLanguage',
        ),
        triggersCaution: true,
      );
    } else if (prose.hasUnsupportedNonGreekLatinLanguage) {
      addUnavailable(
        EvidenceItem(
          ruleId: 'INPUT_UNSUPPORTED_OR_UNRECOGNIZED_LANGUAGE',
          signalType: SignalType.unavailableVerification,
          severity: EvidenceSeverity.medium,
          localizationKey: 'inputUnsupportedLanguage',
        ),
        triggersCaution: true,
      );
    }

    if (destinations.isEmpty &&
        !prose.hasUnsupportedScriptMajority &&
        !prose.hasUnsupportedNonGreekLatinLanguage &&
        !prose.hasBinaryOrControlChars &&
        prose.meaningfulLetterCount < 12) {
      addUnavailable(
        EvidenceItem(
          ruleId: 'INPUT_TOO_SHORT_OR_AMBIGUOUS',
          signalType: SignalType.unavailableVerification,
          severity: EvidenceSeverity.medium,
          localizationKey: 'inputTooShortOrAmbiguous',
        ),
        triggersCaution: true,
      );
    }

    final _CredentialSolicitationAssessment solicitation =
        _evaluateCredentialSolicitation(
          extraction.proseSegments,
          ruleset.credentialSolicitation,
        );
    final bool hasOtpOrCredentialDemand = solicitation.hasAny;
    final bool hasManipulativeUrgency = _matchesUnnegatedAny(
      prose,
      ruleset.manipulativeUrgency,
    );
    final bool hasSuspiciousPayment = _matchesUnnegatedAny(
      prose,
      ruleset.suspiciousPaymentDemand,
    );
    final bool hasRemoteAccessLure = _matchesUnnegatedAny(
      prose,
      ruleset.remoteAccessLure,
    );

    final bool hasInstitutionCue = _matchesWholeWordAny(
      prose,
      ruleset.institutionImpersonationCues,
    );
    final List<RegistryEntry> mentionedOrgs = registry
        .findMentionedOrganizations(prose.normalizedProse);
    final bool mentionsKnownOrg = mentionedOrgs.isNotEmpty || hasInstitutionCue;

    if (hasOtpOrCredentialDemand) {
      addHeuristic(
        EvidenceItem(
          ruleId: 'SE_OTP_OR_CREDENTIAL_SOLICITATION',
          signalType: SignalType.heuristicInference,
          severity: EvidenceSeverity.medium,
          localizationKey: 'seOtpOrCredentialSolicitation',
        ),
        isCaution: true,
      );
    }
    if (hasManipulativeUrgency) {
      addHeuristic(
        EvidenceItem(
          ruleId: 'SE_MANIPULATIVE_URGENCY',
          signalType: SignalType.heuristicInference,
          severity: EvidenceSeverity.medium,
          localizationKey: 'seManipulativeUrgency',
        ),
        isCaution: true,
      );
    }
    if (hasSuspiciousPayment) {
      addHeuristic(
        EvidenceItem(
          ruleId: 'SE_SUSPICIOUS_PAYMENT_DEMAND',
          signalType: SignalType.heuristicInference,
          severity: EvidenceSeverity.medium,
          localizationKey: 'seSuspiciousPaymentDemand',
        ),
        isCaution: true,
      );
    }
    if (hasRemoteAccessLure) {
      addHeuristic(
        EvidenceItem(
          ruleId: 'SE_REMOTE_ACCESS_LURE',
          signalType: SignalType.heuristicInference,
          severity: EvidenceSeverity.medium,
          localizationKey: 'seRemoteAccessLure',
        ),
        isCaution: true,
      );
    }

    // 5. Stage 3 — Explicitly Justified High-Risk Compound Combinations
    //    with per-destination and organization-specific attribution.
    final bool hasPhishingProseCorroboration =
        hasOtpOrCredentialDemand ||
        hasSuspiciousPayment ||
        hasManipulativeUrgency ||
        hasRemoteAccessLure;
    final bool hasAnyUnverifiedLink = destinations.any(
      (_DestinationAssessment d) => d.isUnverifiedNonOfficial,
    );
    final bool hasAnyMatchedOfficial = destinations.any(
      (_DestinationAssessment d) => d.matchedOfficialEntry != null,
    );

    // Explicit credential transmission or sensitive card-data requests escalate
    // with urgency, unverified links, institution references, or co-occurring
    // official hosts. Routine login-code entry (`ENTER` + auth code) escalates
    // with independent urgency or an unverified link, remaining CAUTION when an
    // institution name or exact registry host is the sole corroborator.
    final bool escalatesTransmitOrCard =
        (solicitation.hasTransmit || solicitation.hasCardData) &&
        (hasManipulativeUrgency ||
            hasAnyUnverifiedLink ||
            mentionsKnownOrg ||
            hasAnyMatchedOfficial);
    final bool escalatesRoutineAuthEntry =
        solicitation.hasRoutineAuthEntry &&
        (hasManipulativeUrgency || hasAnyUnverifiedLink);

    if (escalatesTransmitOrCard || escalatesRoutineAuthEntry) {
      addHeuristic(
        EvidenceItem(
          ruleId: 'COMPOUND_CREDENTIAL_HARVESTING',
          signalType: SignalType.heuristicInference,
          severity: EvidenceSeverity.high,
          localizationKey: 'compoundCredentialHarvesting',
        ),
        isHigh: true,
      );
    }

    if (hasSuspiciousPayment &&
        (hasManipulativeUrgency || hasAnyUnverifiedLink || mentionsKnownOrg)) {
      addHeuristic(
        EvidenceItem(
          ruleId: 'COMPOUND_SUSPICIOUS_PAYMENT_SCAM',
          signalType: SignalType.heuristicInference,
          severity: EvidenceSeverity.high,
          localizationKey: 'compoundSuspiciousPaymentScam',
        ),
        isHigh: true,
      );
    }

    if (hasRemoteAccessLure &&
        (mentionsKnownOrg ||
            hasManipulativeUrgency ||
            hasSuspiciousPayment ||
            hasOtpOrCredentialDemand)) {
      addHeuristic(
        EvidenceItem(
          ruleId: 'COMPOUND_REMOTE_ACCESS_SCAM',
          signalType: SignalType.heuristicInference,
          severity: EvidenceSeverity.high,
          localizationKey: 'compoundRemoteAccessScam',
        ),
        isHigh: true,
      );
    }

    final bool hasIpHost = destinations.any(
      (_DestinationAssessment d) => d.url.isNumericOrIpHost,
    );
    if (hasIpHost && hasPhishingProseCorroboration) {
      addHeuristic(
        EvidenceItem(
          ruleId: 'COMPOUND_IP_HOST_PHISHING',
          signalType: SignalType.heuristicInference,
          severity: EvidenceSeverity.high,
          localizationKey: 'urlNumericOrIpHost',
        ),
        isHigh: true,
      );
    }

    final bool hasCorroboratedLookAlike = destinations.any((
      _DestinationAssessment d,
    ) {
      if (!d.isLookAlikeTypo) {
        return false;
      }
      final bool mentionsSameTargetOrg = mentionedOrgs.any(
        (RegistryEntry e) => e.id == d.lookAlikeTargetEntryId,
      );
      return hasPhishingProseCorroboration ||
          d.hasDeceptivePath ||
          mentionsSameTargetOrg;
    });
    if (hasCorroboratedLookAlike) {
      addHeuristic(
        EvidenceItem(
          ruleId: 'COMPOUND_CORROBORATED_LOOKALIKE_DOMAIN',
          signalType: SignalType.heuristicInference,
          severity: EvidenceSeverity.high,
          localizationKey: 'urlLookAlikeDomainCorroborated',
        ),
        isHigh: true,
      );
    }

    // A hidden destination plus either a verified
    // banking identity or qualifying urgency. Neither proves fraud.
    final bool hasShortener = destinations.any(
      (_DestinationAssessment d) => d.isShortener,
    );
    final bool mentionsBank = mentionedOrgs.any(
      (RegistryEntry e) => e.category == kBankingRegistryCategory,
    );
    if (hasShortener && (mentionsBank || hasManipulativeUrgency)) {
      addHeuristic(
        EvidenceItem(
          ruleId: 'COMPOUND_OBSCURED_DESTINATION',
          signalType: SignalType.heuristicInference,
          severity: EvidenceSeverity.high,
          localizationKey: 'compoundObscuredDestination',
        ),
        isHigh: true,
      );
    }

    if (mentionedOrgs.isNotEmpty || hasInstitutionCue) {
      bool emittedHighMismatch = false;
      bool emittedUncorroboratedMismatch = false;

      for (final _DestinationAssessment d in destinations) {
        // A shortener hides its destination, so only sensitive-action prose
        // corroborates it; its path says nothing about the final page.
        if (!d.isUnverifiedNonOfficial ||
            (d.isShortener && !hasPhishingProseCorroboration)) {
          continue;
        }
        final bool corroborated =
            hasPhishingProseCorroboration || d.hasDeceptivePath;
        if (corroborated) {
          if (!emittedHighMismatch) {
            emittedHighMismatch = true;
            addHeuristic(
              EvidenceItem(
                ruleId: 'BRAND_IMPERSONATION_DOMAIN_MISMATCH',
                signalType: SignalType.heuristicInference,
                severity: EvidenceSeverity.high,
                localizationKey: 'brandImpersonationDomainMismatch',
              ),
              isHigh: true,
            );
          }
        } else if (!emittedHighMismatch && !emittedUncorroboratedMismatch) {
          emittedUncorroboratedMismatch = true;
          addHeuristic(
            EvidenceItem(
              ruleId: 'BRAND_DOMAIN_MISMATCH_UNCORROBORATED',
              signalType: SignalType.heuristicInference,
              severity: EvidenceSeverity.medium,
              localizationKey: 'brandDomainMismatchUncorroborated',
            ),
            isCaution: true,
          );
        }
      }
    }

    // 6. Centralized, monotonic final risk precedence.
    final RiskLevel finalLevel;
    if (hasHighRisk) {
      finalLevel = RiskLevel.highRisk;
    } else if (hasCaution || isPartialAnalysis) {
      finalLevel = RiskLevel.caution;
    } else {
      finalLevel = RiskLevel.noIndicatorsDetected;
    }

    return AnalysisResult(
      riskLevel: finalLevel,
      observedEvidence: observed,
      heuristicInferences: heuristics,
      unavailableVerifications: unavailable,
      isPartialAnalysis: isPartialAnalysis,
      hadInternalError: false,
      isOfflineOnly: true,
      metadata: metadata,
    );
  }

  /// Clitic pronouns, particles, and auxiliaries permitted directly between a
  /// prohibitive particle (`μην`, `δεν`, `never`, `not`, `don't`) and its
  /// governed action verb without crossing another predicate.
  static const Set<String> _directNegationBridges = <String>{
    'μου',
    'σου',
    'του',
    'τησ',
    'μασ',
    'σασ',
    'τουσ',
    'το',
    'τον',
    'την',
    'τα',
    'τη',
    'να',
    'θα',
    'ποτε',
    'ξανα',
    'mou',
    'sou',
    'tou',
    'tis',
    'mas',
    'sas',
    'tous',
    'to',
    'ton',
    'tin',
    'thn',
    'ta',
    'na',
    'tha',
    'pote',
    'xana',
    'ever',
    'you',
    'please',
  };

  /// Clitic object pronouns permitted between Greek/Greeklish `να`/`na` and a
  /// subjunctive verb (e.g. `να μας το στείλετε`).
  static const Set<String> _subjunctiveClitics = <String>{
    'μου',
    'σου',
    'του',
    'τησ',
    'μασ',
    'σασ',
    'τουσ',
    'το',
    'τον',
    'την',
    'τα',
    'τη',
    'mou',
    'sou',
    'tou',
    'tis',
    'mas',
    'sas',
    'tous',
    'to',
    'ton',
    'tin',
    'thn',
    'ta',
  };

  /// Coordinating/adversative conjunctions that prevent an earlier negated
  /// verb from suppressing a subsequent active predicate in the same clause
  /// (e.g. `Μην ανησυχείτε και στείλτε τον κωδικό`).
  static const Set<String> _conjunctionBarriers = <String>{
    'και',
    'αλλα',
    'ομωσ',
    'μα',
    'ειτε',
    'kai',
    'alla',
    'omos',
    'omws',
    'and',
    'but',
    'or',
    'yet',
    'then',
  };

  static const Set<String> _conditionalParticles = <String>{
    'if',
    'unless',
    'αν',
    'εαν',
    'εφοσον',
    'an',
    'ean',
  };

  static const Set<String> _conditionalSubjects = <String>{
    'you',
    'εσυ',
    'εσεισ',
    'eseis',
  };

  /// Conjunctions joining two credential objects governed by the same action
  /// verb (`Enter your OTP and card number`, `τον κωδικό OTP και τα στοιχεία`).
  static const Set<String> _objectCoordinators = <String>{
    'and',
    'or',
    'και',
    'η',
    'kai',
  };

  /// Post-nominal Greek/Greeklish possessive enclitics permitted between a
  /// first credential object and a coordinating conjunction (`τον κωδικό σας και...`).
  static const Set<String> _possessiveEnclitics = <String>{
    'σασ',
    'σου',
    'μασ',
    'μου',
    'sas',
    'sou',
    'mas',
    'mou',
  };

  /// Disjunctive coordinators across which an initial prohibition (`Do not
  /// send ... or share ...`, `Μη στέλνετε ... ή δίνετε ...`) governs a second
  /// credential action in the same clause.
  static const Set<String> _disjunctiveProhibitionCoordinators = <String>{
    'or',
    'nor',
    'η',
    'ουτε',
    'μητε',
    'oute',
    'mite',
  };

  /// Adversative/exception markers that block shared negation propagation.
  static const Set<String> _prohibitionResetBarriers = <String>{
    'but',
    'except',
    'unless',
    'instead',
    'however',
    'αλλα',
    'ομωσ',
    'μα',
    'εκτοσ',
    'παρα',
    'αντι',
  };

  /// Visual-reading verbs that only express credential transmission when
  /// accompanied by a vocal or recipient marker immediately before or after the
  /// sensitive object (`read back`, `read your OTP back`, `read your OTP aloud`,
  /// `διαβάστε μου`, `διαβάστε τον κωδικό δυνατά`).
  static const Set<String> _readVerbs = <String>{
    'read',
    'διαβαστε',
    'διαβασε',
    'διαβασετε',
    'diavaste',
    'diavase',
    'diavasete',
  };

  static const Set<String> _preObjectReadVocalMarkers = <String>{
    'me',
    'us',
    'back',
    'out',
    'aloud',
    'μου',
    'μασ',
    'πισω',
    'δυνατα',
    'mou',
    'mas',
    'piso',
    'pisw',
    'dynata',
  };

  static const Set<String> _preVerbReadRecipientClitics = <String>{
    'μου',
    'μασ',
    'mou',
    'mas',
  };

  static const Set<String> _postObjectReadVocalMarkers = <String>{
    'back',
    'out',
    'aloud',
    'πισω',
    'δυνατα',
    'piso',
    'pisw',
    'dynata',
  };

  static bool _matchesWholeWordAny(
    ProseAnalysisView prose,
    List<String> phrases,
  ) {
    if (prose.normalizedProse.isEmpty) {
      return false;
    }
    for (final String phrase in phrases) {
      if (ProseNormalizer.containsWholeWord(prose.normalizedProse, phrase) ||
          ProseNormalizer.containsWholeWord(
            prose.greeklishFoldedProse,
            phrase,
          )) {
        return true;
      }
    }
    return false;
  }

  static _CredentialSolicitationAssessment _evaluateCredentialSolicitation(
    List<String> proseSegments,
    CredentialSolicitationRules rules,
  ) {
    if (proseSegments.isEmpty) {
      return const _CredentialSolicitationAssessment(
        hasTransmit: false,
        hasRoutineAuthEntry: false,
        hasCardData: false,
      );
    }

    bool hasTransmit = false;
    bool hasRoutineAuthEntry = false;
    bool hasCardData = false;

    void scanView(String normalizedSegment) {
      if (normalizedSegment.isEmpty) {
        return;
      }
      final List<List<String>> clauses = _splitClausesAndTokenize(
        normalizedSegment,
      );
      for (final List<String> clause in clauses) {
        if (clause.isEmpty) {
          continue;
        }

        bool isExactPhraseAllowed(int endIdx) {
          if (_hasDocHeadExclusion(clause, endIdx, rules)) {
            return false;
          }
          if (rules.genericCodeObjects.contains(clause[endIdx]) &&
              _hasGenericCodeExclusion(clause, endIdx, endIdx, rules)) {
            return false;
          }
          return true;
        }

        void applyMatchedFlags({
          required bool isTransmit,
          required bool matchedCard,
          required bool matchedAuth,
        }) {
          if (matchedCard) {
            hasCardData = true;
            if (isTransmit) {
              hasTransmit = true;
            }
          }
          if (matchedAuth) {
            if (isTransmit) {
              hasTransmit = true;
            } else {
              hasRoutineAuthEntry = true;
            }
          }
        }

        // 1. Check preserved multiword exact phrases with action-anchored
        //    negation and consistent contextual exclusions.
        for (int i = 0; i < clause.length; i++) {
          final int? txEnd = _matchesAnySequenceAt(
            clause,
            i,
            rules.exactTransmitPhrases,
          );
          if (txEnd != null &&
              isExactPhraseAllowed(txEnd) &&
              !_isActionNegated(clause, i, rules)) {
            hasTransmit = true;
          }
          final int? cardPhraseEnd = _matchesAnySequenceAt(
            clause,
            i,
            rules.exactEntryCardPhrases,
          );
          if (cardPhraseEnd != null &&
              isExactPhraseAllowed(cardPhraseEnd) &&
              !_isActionNegated(clause, i, rules)) {
            hasCardData = true;
          }
          final int? authPhraseEnd = _matchesAnySequenceAt(
            clause,
            i,
            rules.exactEntryAuthPhrases,
          );
          if (authPhraseEnd != null &&
              isExactPhraseAllowed(authPhraseEnd) &&
              !_isActionNegated(clause, i, rules)) {
            hasRoutineAuthEntry = true;
          }
        }

        // 2. Bounded forward action -> permitted modifier window -> credential,
        //    including one bounded coordinated second credential object.
        for (int actionIdx = 0; actionIdx < clause.length; actionIdx++) {
          final String actionTok = clause[actionIdx];
          final bool isTransmit = rules.transmitActions.contains(actionTok);
          final bool isEntry =
              !isTransmit && rules.entryActions.contains(actionTok);
          if (!isTransmit && !isEntry) {
            continue;
          }
          if (_isActionNegated(clause, actionIdx, rules)) {
            continue;
          }

          final bool isReadVerb = isTransmit && _readVerbs.contains(actionTok);
          final bool hasPostVerbVocalMarker =
              isReadVerb &&
              actionIdx + 1 < clause.length &&
              _preObjectReadVocalMarkers.contains(clause[actionIdx + 1]);
          final int firstWindowStart = hasPostVerbVocalMarker
              ? actionIdx + 2
              : actionIdx + 1;

          final ({
            int? objectStart,
            int? objectEnd,
            bool matchedCard,
            bool matchedAuth,
          })
          first = _matchCredentialWindowFrom(clause, firstWindowStart, rules);

          ({
            int? objectStart,
            int? objectEnd,
            bool matchedCard,
            bool matchedAuth,
          })
          second = (
            objectStart: null,
            objectEnd: null,
            matchedCard: false,
            matchedAuth: false,
          );

          if (first.objectEnd != null) {
            int coordIdx = first.objectEnd! + 1;
            if (coordIdx < clause.length &&
                _possessiveEnclitics.contains(clause[coordIdx])) {
              coordIdx++;
            }
            if (coordIdx < clause.length &&
                _objectCoordinators.contains(clause[coordIdx])) {
              second = _matchCredentialWindowFrom(clause, coordIdx + 1, rules);
            }
          }

          if (isReadVerb &&
              !hasPostVerbVocalMarker &&
              !_hasReadVocalMarkerAroundObject(
                clause,
                actionIdx: actionIdx,
                firstStart: first.objectStart,
                firstEnd: first.objectEnd,
                secondEnd: second.objectEnd,
              )) {
            continue;
          }

          applyMatchedFlags(
            isTransmit: isTransmit,
            matchedCard: first.matchedCard,
            matchedAuth: first.matchedAuth,
          );
          applyMatchedFlags(
            isTransmit: isTransmit,
            matchedCard: second.matchedCard,
            matchedAuth: second.matchedAuth,
          );
        }
      }
    }

    for (final String rawSegment in proseSegments) {
      final ProseAnalysisView segView = ProseNormalizer.normalize(rawSegment);
      scanView(segView.normalizedProse);
      if (segView.greeklishFoldedProse != segView.normalizedProse) {
        scanView(segView.greeklishFoldedProse);
      }
    }

    return _CredentialSolicitationAssessment(
      hasTransmit: hasTransmit,
      hasRoutineAuthEntry: hasRoutineAuthEntry,
      hasCardData: hasCardData,
    );
  }

  static List<List<String>> _splitClausesAndTokenize(String normalizedSegment) {
    final List<List<String>> clauses = <List<String>>[];
    List<String> currentClause = <String>[];
    final StringBuffer tokenBuf = StringBuffer();

    void flushToken() {
      if (tokenBuf.isNotEmpty) {
        currentClause.add(tokenBuf.toString());
        tokenBuf.clear();
      }
    }

    void flushClause() {
      flushToken();
      if (currentClause.isNotEmpty) {
        clauses.add(currentClause);
        currentClause = <String>[];
      }
    }

    final int len = normalizedSegment.length;
    for (int i = 0; i < len; i++) {
      int cu = normalizedSegment.codeUnitAt(i);
      if (cu == 0x2019 || cu == 0x2018 || cu == 0x02BC) {
        cu = 0x27; // '
      }

      if (cu == 0x3B || // ;
          cu == 0x3A || // :
          cu == 0x21 || // !
          cu == 0x3F || // ?
          cu == 0x00B7 || // ·
          cu == 0x2014 || // —
          cu == 0x2013 || // –
          cu == 0x28 || // (
          cu == 0x29 || // )
          cu == 0x5B || // [
          cu == 0x5D || // ]
          cu == 0x7B || // {
          cu == 0x7D || // }
          cu == 0x2F || // /
          cu == 0x5C || // \
          cu == 0x7C) {
        flushClause();
        continue;
      }

      if (cu == 0x2E || cu == 0x2C) {
        final bool insideDecimal =
            i > 0 &&
            i + 1 < len &&
            _isAsciiDigit(normalizedSegment.codeUnitAt(i - 1)) &&
            _isAsciiDigit(normalizedSegment.codeUnitAt(i + 1));
        if (insideDecimal) {
          tokenBuf.writeCharCode(cu);
        } else {
          flushClause();
        }
        continue;
      }

      if (cu == 0x2D) {
        final bool hyphenatedWord =
            i > 0 &&
            i + 1 < len &&
            ProseNormalizer.isWordChar(normalizedSegment.codeUnitAt(i - 1)) &&
            ProseNormalizer.isWordChar(normalizedSegment.codeUnitAt(i + 1));
        if (hyphenatedWord) {
          tokenBuf.writeCharCode(cu);
        } else {
          flushClause();
        }
        continue;
      }

      if (cu == 0x27) {
        final bool internalApostrophe =
            tokenBuf.isNotEmpty &&
            i + 1 < len &&
            ProseNormalizer.isWordChar(normalizedSegment.codeUnitAt(i + 1));
        if (internalApostrophe) {
          tokenBuf.writeCharCode(cu);
        } else {
          flushToken();
        }
        continue;
      }

      if (ProseNormalizer.isWordChar(cu)) {
        tokenBuf.writeCharCode(cu);
      } else {
        flushToken();
      }
    }
    flushClause();
    return clauses;
  }

  static int? _matchesAnySequenceAt(
    List<String> clause,
    int start,
    List<List<String>> sequences,
  ) {
    for (final List<String> seq in sequences) {
      if (start + seq.length > clause.length) {
        continue;
      }
      bool ok = true;
      for (int k = 0; k < seq.length; k++) {
        if (clause[start + k] != seq[k]) {
          ok = false;
          break;
        }
      }
      if (ok) {
        return start + seq.length - 1;
      }
    }
    return null;
  }

  static ({
    int? objectStart,
    int? objectEnd,
    bool matchedCard,
    bool matchedAuth,
  })
  _matchCredentialWindowFrom(
    List<String> clause,
    int windowStart,
    CredentialSolicitationRules rules,
  ) {
    for (int gap = 0; gap <= rules.maxInterveningTokens; gap++) {
      final int objStart = windowStart + gap;
      if (objStart >= clause.length) {
        break;
      }

      final int? cardEnd = _matchesAnySequenceAt(
        clause,
        objStart,
        rules.cardDataObjects,
      );
      if (cardEnd != null && !_hasDocHeadExclusion(clause, cardEnd, rules)) {
        return (
          objectStart: objStart,
          objectEnd: cardEnd,
          matchedCard: true,
          matchedAuth: false,
        );
      }

      final int? authEnd = _matchesAnySequenceAt(
        clause,
        objStart,
        rules.specificAuthObjects,
      );
      if (authEnd != null && !_hasDocHeadExclusion(clause, authEnd, rules)) {
        return (
          objectStart: objStart,
          objectEnd: authEnd,
          matchedCard: false,
          matchedAuth: true,
        );
      }

      if (rules.genericCodeObjects.contains(clause[objStart])) {
        final bool validGeneric =
            !_hasDocHeadExclusion(clause, objStart, rules) &&
            !_hasGenericCodeExclusion(clause, objStart, objStart, rules);
        return (
          objectStart: objStart,
          objectEnd: objStart,
          matchedCard: false,
          matchedAuth: validGeneric,
        );
      }

      if (!_isAllowedInterveningToken(clause[objStart], rules)) {
        break;
      }
    }
    return (
      objectStart: null,
      objectEnd: null,
      matchedCard: false,
      matchedAuth: false,
    );
  }

  static bool _hasReadVocalMarkerAroundObject(
    List<String> clause, {
    required int actionIdx,
    required int? firstStart,
    required int? firstEnd,
    required int? secondEnd,
  }) {
    if (actionIdx > 0 &&
        _preVerbReadRecipientClitics.contains(clause[actionIdx - 1])) {
      return true;
    }
    if (firstStart != null) {
      for (int i = actionIdx + 1; i < firstStart; i++) {
        if (_preObjectReadVocalMarkers.contains(clause[i])) {
          return true;
        }
      }
    }
    return _hasPostObjectReadVocalMarker(clause, firstEnd) ||
        _hasPostObjectReadVocalMarker(clause, secondEnd);
  }

  static bool _hasPostObjectReadVocalMarker(
    List<String> clause,
    int? objectEnd,
  ) {
    if (objectEnd == null) {
      return false;
    }
    int postIdx = objectEnd + 1;
    if (postIdx < clause.length &&
        _possessiveEnclitics.contains(clause[postIdx])) {
      postIdx++;
    }
    if (postIdx >= clause.length) {
      return false;
    }
    final String tok = clause[postIdx];
    // In "read the code out of your email", "out of" identifies the source.
    if (tok == 'out' &&
        postIdx + 1 < clause.length &&
        clause[postIdx + 1] == 'of') {
      return false;
    }
    if (_postObjectReadVocalMarkers.contains(tok)) {
      return true;
    }
    if (postIdx + 1 < clause.length) {
      final String next = clause[postIdx + 1];
      if (tok == 'to' && (next == 'me' || next == 'us')) {
        return true;
      }
      if ((tok == 'σε' &&
              (next == 'εμασ' || next == 'εμενα' || next == 'μενα')) ||
          (tok == 'se' &&
              (next == 'emas' || next == 'emena' || next == 'mena'))) {
        return true;
      }
    }
    return false;
  }

  static bool _isActionNegated(
    List<String> clause,
    int actionIdx,
    CredentialSolicitationRules rules,
  ) {
    if (_isDirectlyOrComplementNegated(clause, actionIdx, rules)) {
      return true;
    }

    // 3. Coordinated prohibition (`Do not send your OTP or share your PIN`,
    //    `Μη στέλνετε τον κωδικό ή δίνετε το PIN`): propagate negation across a
    //    disjunctive prohibition coordinator (`or`/`nor`/`ή`/`ούτε`) from an
    //    earlier negated credential action in the same clause.
    if (actionIdx >= 2) {
      int? coordIdx;
      final int minBridge = actionIdx - 3 >= 0 ? actionIdx - 3 : 0;
      for (int b = actionIdx - 1; b >= minBridge; b--) {
        final String tok = clause[b];
        if (_disjunctiveProhibitionCoordinators.contains(tok)) {
          coordIdx = b;
          break;
        }
        if (!_directNegationBridges.contains(tok) &&
            tok != 'to' &&
            tok != 'να' &&
            tok != 'na') {
          break;
        }
      }

      if (coordIdx != null && coordIdx > 0) {
        final int minPrev = coordIdx - 8 >= 0 ? coordIdx - 8 : 0;
        for (int p = coordIdx - 1; p >= minPrev; p--) {
          final String prevTok = clause[p];
          if (_prohibitionResetBarriers.contains(prevTok)) {
            break;
          }
          if ((rules.transmitActions.contains(prevTok) ||
                  rules.entryActions.contains(prevTok)) &&
              _isDirectlyOrComplementNegated(clause, p, rules)) {
            return true;
          }
        }
      }
    }

    return false;
  }

  static bool _isDirectlyOrComplementNegated(
    List<String> clause,
    int actionIdx,
    CredentialSolicitationRules rules,
  ) {
    if (actionIdx <= 0) {
      return false;
    }

    // 1. Direct pre-action negation (`μην [μας] στείλετε`, `never send`,
    //    `do not [ever] share`), stopping before any unrelated verb or
    //    conjunction (`Μην ανησυχείτε και στείλτε` remains active).
    final int minDirect = actionIdx - 4 >= 0 ? actionIdx - 4 : 0;
    for (int k = actionIdx - 1; k >= minDirect; k--) {
      final String tok = clause[k];
      if (rules.directNegators.contains(tok)) {
        if (!_isConditionalThreatBefore(clause, k)) {
          return true;
        }
        break;
      }
      if (!_directNegationBridges.contains(tok)) {
        break;
      }
    }

    // 2. Governed complement negation or explicit scammer-warning subject
    //    (`will never ask you to send`, `δεν θα σας ζητήσει ποτέ να στείλετε`,
    //    `scammers may ask you to share`), while keeping `We ask you to share`
    //    and `Παρακαλούμε να μας στείλετε` active.
    int? compIdx;
    if (clause[actionIdx - 1] == 'to') {
      compIdx = actionIdx - 1;
    } else if (actionIdx >= 2 &&
        clause[actionIdx - 2] == 'to' &&
        clause[actionIdx - 1] == 'ever') {
      compIdx = actionIdx - 2;
    } else {
      final int minComp = actionIdx - 3 >= 0 ? actionIdx - 3 : 0;
      for (int c = actionIdx - 1; c >= minComp; c--) {
        final String tok = clause[c];
        if (tok == 'να' || tok == 'na') {
          compIdx = c;
          break;
        }
        if (!_subjunctiveClitics.contains(tok)) {
          break;
        }
      }
    }

    if (compIdx != null && compIdx > 0) {
      final int minGov = compIdx - 6 >= 0 ? compIdx - 6 : 0;
      for (int j = compIdx - 1; j >= minGov; j--) {
        final String tok = clause[j];
        if (_conjunctionBarriers.contains(tok)) {
          break;
        }
        if (rules.scammerSubjectNouns.contains(tok)) {
          return true;
        }
        if (rules.directNegators.contains(tok) &&
            !_isConditionalThreatBefore(clause, j)) {
          return true;
        }
      }
    }

    return false;
  }

  static bool _isConditionalThreatBefore(List<String> clause, int negIdx) {
    final String negTok = clause[negIdx];
    if (negTok == 'never' || negTok == 'ποτε' || negTok == 'pote') {
      return false;
    }
    int anchor = negIdx;
    if (anchor > 0 &&
        (clause[anchor - 1] == 'do' ||
            clause[anchor - 1] == 'did' ||
            clause[anchor - 1] == 'will' ||
            clause[anchor - 1] == 'would')) {
      anchor--;
    }
    if (anchor <= 0) {
      return false;
    }
    final String prev = clause[anchor - 1];
    if (_conditionalParticles.contains(prev)) {
      return true;
    }
    if (_conditionalSubjects.contains(prev) &&
        anchor >= 2 &&
        _conditionalParticles.contains(clause[anchor - 2])) {
      return true;
    }
    return false;
  }

  static bool _isAllowedInterveningToken(
    String token,
    CredentialSolicitationRules rules,
  ) {
    if (rules.allowedInterveningTokens.contains(token)) {
      return true;
    }
    return _isDigitLengthModifier(token);
  }

  static bool _isDigitLengthModifier(String token) {
    if (token.length < 5) {
      return false;
    }
    int idx = 0;
    while (idx < token.length &&
        idx < 2 &&
        _isAsciiDigit(token.codeUnitAt(idx))) {
      idx++;
    }
    if (idx == 0) {
      return false;
    }
    if (idx < token.length && token.codeUnitAt(idx) == 0x2D) {
      idx++;
    }
    final String rest = token.substring(idx);
    return rest.startsWith('digit') ||
        rest.startsWith('ψηφι') ||
        rest.startsWith('psifi');
  }

  static bool _isAsciiDigit(int codeUnit) {
    return codeUnit >= 0x30 && codeUnit <= 0x39;
  }

  static bool _hasDocHeadExclusion(
    List<String> clause,
    int objEnd,
    CredentialSolicitationRules rules,
  ) {
    return objEnd + 1 < clause.length &&
        rules.docHeadExclusions.contains(clause[objEnd + 1]);
  }

  static bool _hasGenericCodeExclusion(
    List<String> clause,
    int objStart,
    int objEnd,
    CredentialSolicitationRules rules,
  ) {
    final int preStart = objStart - 2 >= 0 ? objStart - 2 : 0;
    for (int i = preStart; i < objStart; i++) {
      if (rules.genericCodeExclusions.contains(clause[i])) {
        return true;
      }
    }
    final int postEnd = objEnd + 4 < clause.length
        ? objEnd + 4
        : clause.length - 1;
    for (int i = objEnd + 1; i <= postEnd; i++) {
      if (rules.genericCodeExclusions.contains(clause[i])) {
        return true;
      }
    }
    return false;
  }

  /// Returns true if ANY occurrence of any phrase in [phrases] is NOT
  /// immediately preceded by a local prohibitive/educational prefix within the
  /// same punctuation-bounded window.
  static bool _matchesUnnegatedAny(
    ProseAnalysisView prose,
    List<String> phrases,
  ) {
    if (prose.normalizedProse.isEmpty) {
      return false;
    }
    for (final String phrase in phrases) {
      if (_hasUnnegatedOccurrence(prose.normalizedProse, phrase) ||
          _hasUnnegatedOccurrence(prose.greeklishFoldedProse, phrase)) {
        return true;
      }
    }
    return false;
  }

  static bool _hasUnnegatedOccurrence(String text, String phrase) {
    int idx = text.indexOf(phrase);
    while (idx != -1) {
      if (!_isLocallyNegatedAt(text, idx)) {
        return true;
      }
      idx = text.indexOf(phrase, idx + 1);
    }
    return false;
  }

  static bool _isLocallyNegatedAt(String text, int matchStart) {
    if (matchStart == 0) {
      return false;
    }
    int windowStart = matchStart > 24 ? matchStart - 24 : 0;
    String prefix = text.substring(windowStart, matchStart);
    // Stop strictly at the last clause/punctuation separator before the match.
    for (final String sep in const <String>[
      ',',
      '.',
      ';',
      ':',
      '!',
      '?',
      '·',
    ]) {
      final int sepIdx = prefix.lastIndexOf(sep);
      if (sepIdx != -1) {
        prefix = prefix.substring(sepIdx + 1);
        windowStart += sepIdx + 1;
      }
    }
    final String trimmedPrefix = prefix.trimLeft();
    if (trimmedPrefix.isEmpty) {
      return false;
    }
    // Conditional threats (`"if you do not send your otp"`) are NOT protective
    // negations.
    if (trimmedPrefix.startsWith('if ') || trimmedPrefix.contains(' if ')) {
      return false;
    }
    // Negators must be whole words (`στιγμή`, `admin` are not negations), also
    // where the window itself begins inside a word.
    for (final String neg in _localNegationPrefixes) {
      int at = prefix.indexOf(neg);
      while (at != -1) {
        final int before = windowStart + at - 1;
        if (before < 0 ||
            !ProseNormalizer.isWordChar(text.codeUnitAt(before))) {
          return true;
        }
        at = prefix.indexOf(neg, at + 1);
      }
    }
    return false;
  }

  static bool _containsDeceptivePath(
    String pathAndQueryLower,
    Set<String> keywords,
  ) {
    // Match literal URL separators without treating percent escapes as delimiters.
    const String separators = '/?#&=;_+.-:';
    for (final String kw in keywords) {
      int start = pathAndQueryLower.indexOf(kw);
      while (start != -1) {
        final int end = start + kw.length;
        if ((start == 0 || separators.contains(pathAndQueryLower[start - 1])) &&
            (end == pathAndQueryLower.length ||
                separators.contains(pathAndQueryLower[end]))) {
          return true;
        }
        start = pathAndQueryLower.indexOf(kw, start + 1);
      }
    }
    return false;
  }
}

class _DestinationAssessment {
  const _DestinationAssessment({
    required this.url,
    required this.matchedOfficialEntry,
    required this.isShortener,
    required this.hasDeceptivePath,
    required this.isLookAlikeTypo,
    required this.lookAlikeTargetEntryId,
    required this.isUnverifiedNonOfficial,
  });

  final AnalyzedUrl url;
  final RegistryEntry? matchedOfficialEntry;
  final bool isShortener;
  final bool hasDeceptivePath;
  final bool isLookAlikeTypo;
  final String? lookAlikeTargetEntryId;
  final bool isUnverifiedNonOfficial;
}

class _CredentialSolicitationAssessment {
  const _CredentialSolicitationAssessment({
    required this.hasTransmit,
    required this.hasRoutineAuthEntry,
    required this.hasCardData,
  });

  final bool hasTransmit;
  final bool hasRoutineAuthEntry;
  final bool hasCardData;

  bool get hasAny => hasTransmit || hasRoutineAuthEntry || hasCardData;
}
