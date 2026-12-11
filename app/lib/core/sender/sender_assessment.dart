import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:sigoura_engine/sigoura_engine.dart';

import '../engine_session.dart';
import 'sender_address_parser.dart';
import 'sender_domain_dataset.dart';

/// Engine sender-run evidence that counts as genuine look-alike evidence for
/// the two approved compounds.
const Set<String> kSenderLookAlikeRuleIds = <String>{
  'URL_LOOKALIKE_DOMAIN_SIMILARITY',
  'URL_BRAND_NAME_IN_UNLISTED_DOMAIN',
};

/// Message-run evidence that forms compound (b) with sender look-alike
/// evidence: the corroboration set of `COMPOUND_CORROBORATED_LOOKALIKE_DOMAIN`.
const Set<String> kSenderCompoundMessageRuleIds = <String>{
  'SE_MANIPULATIVE_URGENCY',
  'SE_SUSPICIOUS_PAYMENT_DEMAND',
  'SE_OTP_OR_CREDENTIAL_SOLICITATION',
  'SE_REMOTE_ACCESS_LURE',
};

/// How a sender-run engine rule is presented. Sender wording always describes
/// the sender domain and never a link.
enum SenderEvidenceKind {
  hiddenChars,
  mixedScript,
  unusualSeparator,
  lookAlike,
  unlisted,
  websiteOnly,
  unreadable,
  incomplete,

  /// Engine item whose existing copy is link-neutral; passed through as-is.
  neutralPassThrough,

  /// Informational item already covered by app-level sender copy. Never
  /// applied to `high` severity items.
  omitted,
}

/// Closed inventory of engine rule IDs the sender run can be translated into.
/// Any rule ID not listed falls back to [kSenderGenericWarningKey] with its
/// severity and signal type preserved, so unmapped `HIGH_RISK` evidence is
/// never discarded.
const Map<String, SenderEvidenceKind> kSenderRunEvidenceMapping =
    <String, SenderEvidenceKind>{
      'URL_ZERO_WIDTH_OR_BIDI': SenderEvidenceKind.hiddenChars,
      'URL_HOMOGLYPH_MIXED_SCRIPT': SenderEvidenceKind.mixedScript,
      'URL_UNICODE_SEPARATOR': SenderEvidenceKind.unusualSeparator,
      'URL_UNICODE_SEPARATOR_SPOOF': SenderEvidenceKind.unusualSeparator,
      'URL_HOMOGLYPH_BRAND_SPOOF': SenderEvidenceKind.lookAlike,
      'URL_MISLEADING_BRAND_SUBDOMAIN': SenderEvidenceKind.lookAlike,
      'URL_BANK_LOOKALIKE_DOMAIN': SenderEvidenceKind.lookAlike,
      'URL_BRAND_NAME_WITH_SENSITIVE_TERM': SenderEvidenceKind.lookAlike,
      'URL_LOOKALIKE_DOMAIN_SIMILARITY': SenderEvidenceKind.lookAlike,
      'URL_BRAND_NAME_IN_UNLISTED_DOMAIN': SenderEvidenceKind.lookAlike,
      'URL_UNKNOWN_DOMAIN': SenderEvidenceKind.unlisted,
      'URL_UNKNOWN_SINGLE_SCRIPT_IDN': SenderEvidenceKind.unlisted,
      'URL_SHORTENER_OPAQUE': SenderEvidenceKind.unlisted,
      'REGISTRY_EXACT_HOST_MATCH': SenderEvidenceKind.websiteOnly,
      'REGISTRY_AUTHORIZED_SUBDOMAIN_MATCH': SenderEvidenceKind.websiteOnly,
      'URL_UNSUPPORTED_OR_INVALID_IDNA': SenderEvidenceKind.unreadable,
      'URL_MALFORMED_OR_UNSUPPORTED': SenderEvidenceKind.unreadable,
      'OVERSIZED_OR_AMBIGUOUS_URL': SenderEvidenceKind.unreadable,
      'URL_PERCENT_ENCODED_HOST': SenderEvidenceKind.unreadable,
      'URL_INVALID_PERCENT_ENCODING': SenderEvidenceKind.unreadable,
      'URL_MALFORMED_PORT': SenderEvidenceKind.unreadable,
      'URL_NON_STANDARD_PORT': SenderEvidenceKind.unreadable,
      'URL_BACKSLASH_AMBIGUITY': SenderEvidenceKind.unreadable,
      'URL_NUMERIC_OR_IP_HOST': SenderEvidenceKind.unreadable,
      'INPUT_EMPTY_OR_WHITESPACE': SenderEvidenceKind.unreadable,
      'INPUT_BINARY_OR_CONTROL_CHARS': SenderEvidenceKind.unreadable,
      'INPUT_UNSUPPORTED_LANGUAGE_OR_SCRIPT': SenderEvidenceKind.unreadable,
      'INPUT_UNSUPPORTED_OR_UNRECOGNIZED_LANGUAGE':
          SenderEvidenceKind.unreadable,
      'INPUT_TOO_SHORT_OR_AMBIGUOUS': SenderEvidenceKind.unreadable,
      'ANALYSIS_TIMED_OUT_PARTIAL': SenderEvidenceKind.incomplete,
      'ANALYSIS_CANCELLED_PARTIAL': SenderEvidenceKind.incomplete,
      'ENGINE_ERROR_FALLBACK': SenderEvidenceKind.incomplete,
      'ENGINE_WORKER_SPAWN_FAILED': SenderEvidenceKind.incomplete,
      'ENGINE_NOT_IMPLEMENTED_PHASE_1A': SenderEvidenceKind.incomplete,
      'INPUT_TRUNCATED_PARTIAL_ANALYSIS': SenderEvidenceKind.incomplete,
      'URL_COUNT_CAPPED_PARTIAL_ANALYSIS': SenderEvidenceKind.incomplete,
      'REGISTRY_ENTRY_STALE': SenderEvidenceKind.neutralPassThrough,
      'ASSET_INTEGRITY_ERROR': SenderEvidenceKind.neutralPassThrough,
      'OFFLINE_LIMITS_NO_LIVE_VERIFICATION': SenderEvidenceKind.omitted,
      'URL_SHORTENER_REDIRECT_UNAVAILABLE': SenderEvidenceKind.omitted,
    };

/// App-owned sender localization keys.
const String kSenderGenericWarningKey = 'senderGenericWarning';
const List<String> kSenderLocalizationKeys = <String>[
  'senderUnlisted',
  'senderWebsiteOnly',
  'senderDocumentedDomain',
  'senderClaimMismatch',
  'senderLookAlike',
  'senderConflictingName',
  'senderUnreadable',
  'senderReferenceUnavailable',
  'senderReferenceStale',
  'senderCheckIncomplete',
  'senderForgeryDisclosure',
  'senderHiddenChars',
  'senderMixedScript',
  'senderUnusualSeparator',
  'senderCompoundSameOrganization',
  'senderCompoundMessageSignals',
  kSenderGenericWarningKey,
];

/// Sender items that never count as a sender warning on their own.
const Set<String> _nonWarningSenderRuleIds = <String>{
  'SENDER_DOCUMENTED_DOMAIN',
  'SENDER_FORGERY_DISCLOSURE',
};

/// Result of the app-layer sender assessment. Contains only static keys,
/// registry organization names and engine flags (zero user-derived echo).
@immutable
class SenderAssessment {
  const SenderAssessment({
    required this.items,
    required this.isHighRisk,
    required this.hasWarning,
    required this.isIncomplete,
    required this.timedOut,
    required this.hadInternalError,
  });

  final List<EvidenceItem> items;
  final bool isHighRisk;
  final bool hasWarning;
  final bool isIncomplete;
  final bool timedOut;
  final bool hadInternalError;
}

/// Which parts a check contained and which did not finish, so result copy can
/// stay message-neutral and name the incomplete part.
@immutable
class CheckComposition {
  const CheckComposition({
    required this.hasMessage,
    required this.hasSender,
    this.messageIncomplete = false,
    this.messageTimedOut = false,
    this.messageHadError = false,
    this.messagePartial = false,
    this.senderIncomplete = false,
  });

  static const CheckComposition messageOnly = CheckComposition(
    hasMessage: true,
    hasSender: false,
  );

  final bool hasMessage;
  final bool hasSender;
  final bool messageIncomplete;
  final bool messageTimedOut;
  final bool messageHadError;
  final bool messagePartial;
  final bool senderIncomplete;

  bool get isSenderOnly => hasSender && !hasMessage;
}

@immutable
class CheckOutcome {
  const CheckOutcome({required this.result, required this.composition});

  final AnalysisResult result;
  final CheckComposition composition;
}

Set<String> _normalizedNames(RegistryEntry entry) => <String>{
  ProseNormalizer.normalize(entry.displayNameEn).normalizedProse,
  ProseNormalizer.normalize(entry.displayNameEl).normalizedProse,
  ...entry.protectedBrandTokens,
}..remove('');

RegistryEntry? _entryByEnglishName(
  TrustedDomainRegistry? registry,
  String? name,
) {
  if (registry == null || name == null || name.isEmpty) {
    return null;
  }
  RegistryEntry? match;
  for (final RegistryEntry e in registry.entries) {
    if (e.displayNameEn == name) {
      if (match != null) {
        return null; // Ambiguous: never guess.
      }
      match = e;
    }
  }
  return match;
}

/// Official-recognition evidence that names the recognized organization.
const Set<String> _registryRecognitionRuleIds = <String>{
  'REGISTRY_EXACT_HOST_MATCH',
  'REGISTRY_ENTRY_STALE',
};

/// Whether a message-run item is official recognition of a destination-only
/// host: exactly the static engine marker on one of the two recognition rule
/// IDs. Any other value, or the key on another rule, keeps the legacy claim.
bool _isDestinationOnlyRecognition(EvidenceItem item) =>
    _registryRecognitionRuleIds.contains(item.ruleId) &&
    item.params[kRegistryClaimScopeParam] == kRegistryClaimScopeDestinationOnly;

/// Organizations the sender claims to be: exact match of the whole display
/// name or local part with a registry name or alias (existing registry
/// normalization only), or existing message-run engine output naming the
/// organization. No partial, substring or edit-distance matching. Only
/// claim-eligible entries can be claimed, and recognition of a
/// destination-only host creates no claim.
Set<String> claimedOrganizationIds({
  required ParsedSender sender,
  required AnalysisResult? messageRun,
  required TrustedDomainRegistry? registry,
}) {
  final Set<String> claimed = <String>{};
  if (registry == null) {
    return claimed;
  }
  final List<String> candidates = <String>[
    for (final String? raw in <String?>[sender.displayName, sender.localPart])
      if (raw != null && raw.trim().isNotEmpty)
        ProseNormalizer.normalize(raw).normalizedProse,
  ];
  for (final RegistryEntry entry in registry.entries) {
    if (!entry.senderClaimEligible) {
      continue;
    }
    final Set<String> names = _normalizedNames(entry);
    if (candidates.any(names.contains)) {
      claimed.add(entry.id);
    }
  }
  if (messageRun != null) {
    for (final EvidenceItem item in <EvidenceItem>[
      ...messageRun.observedEvidence,
      ...messageRun.heuristicInferences,
      ...messageRun.unavailableVerifications,
    ]) {
      if (_isDestinationOnlyRecognition(item)) {
        continue;
      }
      final RegistryEntry? named = _entryByEnglishName(
        registry,
        item.params['organization'],
      );
      if (named != null && named.senderClaimEligible) {
        claimed.add(named.id);
      }
    }
  }
  return claimed;
}

EvidenceItem _senderItem(
  String ruleId,
  String key, {
  SignalType signalType = SignalType.observedEvidence,
  EvidenceSeverity severity = EvidenceSeverity.medium,
  RegistryEntry? organization,
}) {
  return EvidenceItem(
    ruleId: ruleId,
    signalType: signalType,
    severity: severity,
    localizationKey: key,
    params: organization == null
        ? const <String, String>{}
        : <String, String>{'organization': organization.displayNameEn},
  );
}

/// Applies the sender risk rules.
///
/// [senderRun] is null when the sender could not be parsed (no engine run).
SenderAssessment assessSender({
  required ParsedSender sender,
  required AnalysisResult? senderRun,
  required AnalysisResult? messageRun,
  required SenderReferenceContext context,
  required DateTime referenceTimeUtc,
}) {
  final List<EvidenceItem> items = <EvidenceItem>[];
  final Set<String> addedRuleKeys = <String>{};
  void add(EvidenceItem item) {
    final String dedupeKey =
        '${item.ruleId}|${item.params['organization'] ?? ''}';
    if (addedRuleKeys.add(dedupeKey)) {
      items.add(item);
    }
  }

  final TrustedDomainRegistry? registry = context.registry;
  final SenderDomainDataset? dataset = context.dataset;

  if (!sender.isValid || senderRun == null) {
    // Over-limit input is never truncated or analysed, so the sender check is
    // incomplete.
    final bool overLimit = sender.status == SenderParseStatus.overLimit;
    add(_senderItem('SENDER_UNREADABLE', 'senderUnreadable'));
    if (overLimit) {
      add(
        _senderItem(
          'SENDER_CHECK_INCOMPLETE',
          'senderCheckIncomplete',
          signalType: SignalType.unavailableVerification,
        ),
      );
    }
    if (dataset == null) {
      add(
        _senderItem(
          'SENDER_REFERENCE_UNAVAILABLE',
          'senderReferenceUnavailable',
          signalType: SignalType.unavailableVerification,
        ),
      );
    }
    add(
      _senderItem(
        'SENDER_FORGERY_DISCLOSURE',
        'senderForgeryDisclosure',
        signalType: SignalType.unavailableVerification,
        severity: EvidenceSeverity.info,
      ),
    );
    return SenderAssessment(
      items: List<EvidenceItem>.unmodifiable(items),
      isHighRisk: false,
      hasWarning: true,
      isIncomplete: overLimit,
      timedOut: false,
      hadInternalError: false,
    );
  }

  final String domain = sender.domain!;
  final bool isAsciiDomain = !domain.runes.any((int r) => r > 0x7F);
  final String domainKey = domain.toLowerCase();

  // Documented status: exact ASCII match in a valid, fresh dataset entry.
  RegistryEntry? documentedOwner;
  bool staleRecord = false;
  if (dataset != null && isAsciiDomain) {
    final SenderDomainRecord? record = dataset.lookup(domainKey);
    if (record != null) {
      if (record.isStaleAt(referenceTimeUtc)) {
        staleRecord = true;
      } else {
        documentedOwner = registry?.entries
            .where((RegistryEntry e) => e.id == record.organizationId)
            .firstOrNull;
      }
    }
  }

  final List<EvidenceItem> senderRunItems = <EvidenceItem>[
    ...senderRun.observedEvidence,
    ...senderRun.heuristicInferences,
    ...senderRun.unavailableVerifications,
  ];

  final Set<String> lookAlikeTargetIds = <String>{};
  bool sawHighItem = false;

  for (final EvidenceItem item in senderRunItems) {
    final RegistryEntry? org = _entryByEnglishName(
      registry,
      item.params['organization'],
    );
    if (item.severity == EvidenceSeverity.high) {
      sawHighItem = true;
    }
    if (kSenderLookAlikeRuleIds.contains(item.ruleId) && org != null) {
      lookAlikeTargetIds.add(org.id);
    }
    final SenderEvidenceKind? kind = kSenderRunEvidenceMapping[item.ruleId];
    switch (kind) {
      case null:
        add(
          _senderItem(
            'SENDER_GENERIC_WARNING',
            kSenderGenericWarningKey,
            signalType: item.signalType,
            severity: item.severity,
          ),
        );
      case SenderEvidenceKind.omitted:
        if (item.severity == EvidenceSeverity.high) {
          add(
            _senderItem(
              'SENDER_GENERIC_WARNING',
              kSenderGenericWarningKey,
              signalType: item.signalType,
              severity: item.severity,
            ),
          );
        }
      case SenderEvidenceKind.neutralPassThrough:
        add(item);
      case SenderEvidenceKind.hiddenChars:
        add(
          _senderItem(
            'SENDER_HIDDEN_CHARS',
            'senderHiddenChars',
            signalType: item.signalType,
            severity: item.severity,
          ),
        );
      case SenderEvidenceKind.mixedScript:
        add(
          _senderItem(
            'SENDER_MIXED_SCRIPT',
            'senderMixedScript',
            signalType: item.signalType,
            severity: item.severity,
          ),
        );
      case SenderEvidenceKind.unusualSeparator:
        add(
          _senderItem(
            'SENDER_UNUSUAL_SEPARATOR',
            'senderUnusualSeparator',
            signalType: item.signalType,
            severity: item.severity,
          ),
        );
      case SenderEvidenceKind.lookAlike:
        // A documented match replaces only the CAUTION-level name explanation
        // for its own organization; it never suppresses HIGH_RISK evidence.
        final bool replacedByDocumented =
            item.ruleId == 'URL_BRAND_NAME_IN_UNLISTED_DOMAIN' &&
            documentedOwner != null &&
            org?.id == documentedOwner.id &&
            item.severity != EvidenceSeverity.high;
        if (!replacedByDocumented) {
          add(
            _senderItem(
              'SENDER_LOOKALIKE',
              'senderLookAlike',
              signalType: item.signalType,
              severity: item.severity,
              organization: org,
            ),
          );
        }
      case SenderEvidenceKind.unlisted:
        if (documentedOwner == null) {
          add(_senderItem('SENDER_UNLISTED', 'senderUnlisted'));
        }
      case SenderEvidenceKind.websiteOnly:
        if (documentedOwner == null || documentedOwner.id != org?.id) {
          add(
            _senderItem(
              'SENDER_WEBSITE_ONLY',
              'senderWebsiteOnly',
              organization: org,
            ),
          );
        }
      case SenderEvidenceKind.unreadable:
        add(_senderItem('SENDER_UNREADABLE', 'senderUnreadable'));
      case SenderEvidenceKind.incomplete:
        add(
          _senderItem(
            'SENDER_CHECK_INCOMPLETE',
            'senderCheckIncomplete',
            signalType: SignalType.unavailableVerification,
          ),
        );
    }
  }

  if (documentedOwner != null) {
    add(
      _senderItem(
        'SENDER_DOCUMENTED_DOMAIN',
        'senderDocumentedDomain',
        severity: EvidenceSeverity.info,
        organization: documentedOwner,
      ),
    );
  }
  if (staleRecord) {
    add(
      _senderItem(
        'SENDER_REFERENCE_STALE',
        'senderReferenceStale',
        signalType: SignalType.unavailableVerification,
      ),
    );
  }
  if (dataset == null) {
    add(
      _senderItem(
        'SENDER_REFERENCE_UNAVAILABLE',
        'senderReferenceUnavailable',
        signalType: SignalType.unavailableVerification,
      ),
    );
  }
  if (sender.hasConflictingDisplayAddress) {
    add(_senderItem('SENDER_CONFLICTING_NAME', 'senderConflictingName'));
  }

  // Ordinary mismatch (CAUTION): a claimed organization whose documented
  // domains and full identity target registrable domains do not include the
  // sender domain. No exact-website exemption.
  final Set<String> claimed = claimedOrganizationIds(
    sender: sender,
    messageRun: messageRun,
    registry: registry,
  );
  // Canonical registrable domain from the validated parse (IDNA A-labels,
  // Unicode dots mapped), so an organization's own Unicode subdomain is not
  // called unrelated. Documented-domain lookup above stays exact ASCII.
  final String? senderRegistrable = sender.registrableDomain;
  for (final RegistryEntry entry in registry?.entries ?? <RegistryEntry>[]) {
    if (!claimed.contains(entry.id)) {
      continue;
    }
    final bool documentedForClaim = documentedOwner?.id == entry.id;
    final bool ownRegistrable =
        senderRegistrable != null &&
        entry.impersonationTargetHosts.any(
          (String host) =>
              context.psl?.parseHost(host)?.registrableDomain?.toLowerCase() ==
              senderRegistrable,
        );
    if (!documentedForClaim && !ownRegistrable) {
      add(
        _senderItem(
          'SENDER_CLAIM_MISMATCH',
          'senderClaimMismatch',
          signalType: SignalType.heuristicInference,
          organization: entry,
        ),
      );
    }
  }

  // Approved compounds only.
  RegistryEntry? compoundATarget;
  for (final RegistryEntry entry in registry?.entries ?? <RegistryEntry>[]) {
    if (lookAlikeTargetIds.contains(entry.id) && claimed.contains(entry.id)) {
      compoundATarget = entry;
      break;
    }
  }
  final bool compoundB =
      lookAlikeTargetIds.isNotEmpty &&
      messageRun != null &&
      messageRun.heuristicInferences.any(
        (EvidenceItem e) => kSenderCompoundMessageRuleIds.contains(e.ruleId),
      );
  if (compoundATarget != null) {
    add(
      _senderItem(
        'SENDER_COMPOUND_SAME_ORGANIZATION',
        'senderCompoundSameOrganization',
        signalType: SignalType.heuristicInference,
        severity: EvidenceSeverity.high,
        organization: compoundATarget,
      ),
    );
  }
  if (compoundB) {
    add(
      _senderItem(
        'SENDER_COMPOUND_MESSAGE_SIGNALS',
        'senderCompoundMessageSignals',
        signalType: SignalType.heuristicInference,
        severity: EvidenceSeverity.high,
      ),
    );
  }

  final bool runIncomplete =
      senderRun.timedOut ||
      senderRun.hadInternalError ||
      senderRun.isPartialAnalysis;
  if (runIncomplete) {
    add(
      _senderItem(
        'SENDER_CHECK_INCOMPLETE',
        'senderCheckIncomplete',
        signalType: SignalType.unavailableVerification,
      ),
    );
  }

  add(
    _senderItem(
      'SENDER_FORGERY_DISCLOSURE',
      'senderForgeryDisclosure',
      signalType: SignalType.unavailableVerification,
      severity: EvidenceSeverity.info,
    ),
  );

  final bool isHighRisk =
      senderRun.riskLevel == RiskLevel.highRisk ||
      sawHighItem ||
      compoundATarget != null ||
      compoundB;

  return SenderAssessment(
    items: List<EvidenceItem>.unmodifiable(items),
    isHighRisk: isHighRisk,
    hasWarning: items.any(
      (EvidenceItem e) => !_nonWarningSenderRuleIds.contains(e.ruleId),
    ),
    isIncomplete: runIncomplete,
    timedOut: senderRun.timedOut,
    hadInternalError: senderRun.hadInternalError,
  );
}

int _rank(RiskLevel level) => switch (level) {
  RiskLevel.highRisk => 2,
  RiskLevel.caution => 1,
  RiskLevel.noIndicatorsDetected => 0,
};

/// Merges the sender assessment with the (optional) message result. Takes the
/// higher risk and combines completion flags. Sender-only is never
/// `NO_INDICATORS_DETECTED`.
CheckOutcome mergeSenderAndMessage({
  required SenderAssessment sender,
  required AnalysisResult? messageRun,
  required EngineMetadata fallbackMetadata,
  AnalysisResult? senderRun,
}) {
  final RiskLevel senderLevel = sender.isHighRisk
      ? RiskLevel.highRisk
      : (sender.hasWarning || messageRun == null)
      ? RiskLevel.caution
      : RiskLevel.noIndicatorsDetected;

  RiskLevel finalLevel = senderLevel;
  if (messageRun != null && _rank(messageRun.riskLevel) > _rank(finalLevel)) {
    finalLevel = messageRun.riskLevel;
  }

  List<EvidenceItem> section(SignalType type) => <EvidenceItem>[
    ...sender.items.where((EvidenceItem e) => e.signalType == type),
    if (messageRun != null)
      ...switch (type) {
        SignalType.observedEvidence => messageRun.observedEvidence,
        SignalType.heuristicInference => messageRun.heuristicInferences,
        SignalType.unavailableVerification =>
          messageRun.unavailableVerifications,
      },
  ];

  final bool messageIncomplete =
      messageRun != null &&
      (messageRun.timedOut ||
          messageRun.hadInternalError ||
          messageRun.isPartialAnalysis);

  final AnalysisResult merged = AnalysisResult(
    riskLevel: finalLevel,
    observedEvidence: section(SignalType.observedEvidence),
    heuristicInferences: section(SignalType.heuristicInference),
    unavailableVerifications: section(SignalType.unavailableVerification),
    isPartialAnalysis:
        sender.isIncomplete || (messageRun?.isPartialAnalysis ?? false),
    hadInternalError:
        sender.hadInternalError || (messageRun?.hadInternalError ?? false),
    timedOut: sender.timedOut || (messageRun?.timedOut ?? false),
    isOfflineOnly: true,
    metadata: messageRun?.metadata ?? senderRun?.metadata ?? fallbackMetadata,
  );

  return CheckOutcome(
    result: merged,
    composition: CheckComposition(
      hasMessage: messageRun != null,
      hasSender: true,
      messageIncomplete: messageIncomplete,
      messageTimedOut: messageRun?.timedOut ?? false,
      messageHadError: messageRun?.hadInternalError ?? false,
      messagePartial: messageRun?.isPartialAnalysis ?? false,
      senderIncomplete: sender.isIncomplete,
    ),
  );
}

AnalysisResult _internalFailureResult() {
  return AnalysisResult(
    riskLevel: RiskLevel.caution,
    observedEvidence: const <EvidenceItem>[],
    heuristicInferences: const <EvidenceItem>[],
    unavailableVerifications: <EvidenceItem>[
      EvidenceItem(
        ruleId: 'ENGINE_ERROR_FALLBACK',
        signalType: SignalType.unavailableVerification,
        severity: EvidenceSeverity.medium,
        localizationKey: 'engineInternalErrorFallback',
      ),
      EvidenceItem(
        ruleId: 'OFFLINE_LIMITS_NO_LIVE_VERIFICATION',
        signalType: SignalType.unavailableVerification,
        severity: EvidenceSeverity.info,
        localizationKey: 'offlineUnavailableChecks',
      ),
    ],
    isPartialAnalysis: true,
    hadInternalError: true,
    isOfflineOnly: true,
    metadata: const EngineMetadata(
      engineVersion: kSigouraEngineVersion,
      rulesetVersion: 'bounded-worker-interrupted',
      registryVersion: 'bounded-worker-interrupted',
      isAnalysisImplemented: true,
    ),
  );
}

Future<AnalysisResult> _isolatedRun(Future<AnalysisResult> Function() run) {
  // A failure in one run never cancels or fails the other.
  return Future<AnalysisResult>.sync(
    run,
  ).catchError((Object _) => _internalFailureResult());
}

/// Runs a check. With an empty sender field this is exactly the existing
/// message-only/URL-only path. With a sender, the sender run (on the validated
/// synthetic URL only) and the message run start together, share
/// [cancellationToken] and each keep their own bounded deadline. Sender and
/// message are never concatenated.
Future<CheckOutcome> runCheck({
  required AnalysisExecutionService service,
  required VerifiedEngineSession session,
  required String message,
  required String sender,
  required AnalysisCancellationToken cancellationToken,
  DateTime? referenceTimeUtc,
}) async {
  final SenderReferenceContext context = session.senderReference;
  final ParsedSender parsed = SenderAddressParser.parse(
    sender,
    psl: context.psl,
  );

  if (!parsed.isPresent) {
    final AnalysisResult result = await service.analyzeBounded(
      AnalysisRequest(rawText: message, source: 'manual'),
      session: session,
      cancellationToken: cancellationToken,
    );
    return CheckOutcome(
      result: result,
      composition: CheckComposition.messageOnly,
    );
  }

  final bool hasMessage = message.trim().isNotEmpty;
  final Future<AnalysisResult>? senderFuture = parsed.isValid
      ? _isolatedRun(
          () => service.analyzeBounded(
            AnalysisRequest(rawText: parsed.syntheticUrl!, source: 'sender'),
            session: session,
            cancellationToken: cancellationToken,
          ),
        )
      : null;
  final Future<AnalysisResult>? messageFuture = hasMessage
      ? _isolatedRun(
          () => service.analyzeBounded(
            AnalysisRequest(rawText: message, source: 'manual'),
            session: session,
            cancellationToken: cancellationToken,
          ),
        )
      : null;

  final AnalysisResult? senderRun = senderFuture == null
      ? null
      : await senderFuture;
  final AnalysisResult? messageRun = messageFuture == null
      ? null
      : await messageFuture;

  final SenderAssessment assessment = assessSender(
    sender: parsed,
    senderRun: senderRun,
    messageRun: messageRun,
    context: context,
    referenceTimeUtc: (referenceTimeUtc ?? DateTime.now()).toUtc(),
  );
  return mergeSenderAndMessage(
    sender: assessment,
    messageRun: messageRun,
    senderRun: senderRun,
    fallbackMetadata:
        session.verifiedMetadata ??
        const EngineMetadata(
          engineVersion: kSigouraEngineVersion,
          rulesetVersion: 'corrupt-or-missing',
          registryVersion: 'corrupt-or-missing',
          isAnalysisImplemented: false,
        ),
  );
}
