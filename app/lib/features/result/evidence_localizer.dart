import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:sigoura_engine/sigoura_engine.dart';

import '../../core/engine_session.dart';
import '../../l10n/generated/app_localizations.dart';

/// Complete inventory of all 46 documented `sigoura_engine` localization keys
/// (45 production keys + 1 non-production placeholder).
const List<String> kAll46EngineLocalizationKeys = <String>[
  // Group A (18 keys)
  'urlExecutableScheme',
  'urlHiddenUnicodeChars',
  'urlUserinfoSpoof',
  'urlBackslashAuthoritySpoof',
  'urlBackslashAmbiguity',
  'urlUnicodeSeparator',
  'urlPercentEncodedHost',
  'urlMalformedOrUnsupported',
  'urlNonStandardPort',
  'urlNumericOrIpHost',
  'urlUnsupportedOrInvalidIdna',
  'urlHomoglyphMixedScript',
  'urlShortenerOpaque',
  'registryHostMatchedNotProof',
  'urlHomoglyphBrandSpoof',
  'urlMisleadingBrandSubdomain',
  'urlUnknownDomain',
  'proseHiddenUnicodeChars',
  // Group B (14 keys)
  'urlLookAlikeDomain',
  'urlBrandNameWithSensitiveTerm',
  'urlBrandNameInUnlistedDomain',
  'urlLookAlikeDomainCorroborated',
  'seOtpOrCredentialSolicitation',
  'seManipulativeUrgency',
  'seSuspiciousPaymentDemand',
  'seRemoteAccessLure',
  'compoundCredentialHarvesting',
  'compoundSuspiciousPaymentScam',
  'compoundRemoteAccessScam',
  'compoundObscuredDestination',
  'brandImpersonationDomainMismatch',
  'brandDomainMismatchUncorroborated',
  // Group C (13 production keys + 1 placeholder)
  'offlineUnavailableChecks',
  'urlShortenerCannotResolveOffline',
  'registryEntryStaleCaution',
  'partialAnalysisTruncated',
  'partialAnalysisUrlCap',
  'inputEmptyOrUnsupported',
  'inputUnsupportedBinaryOrControl',
  'inputUnsupportedLanguage',
  'inputTooShortOrAmbiguous',
  'analysisTimedOutPartial',
  'analysisCancelledPartial',
  'engineInternalErrorFallback',
  'assetIntegrityError',
  'analysisNotImplementedNotice',
];

/// Immutable partitioned display lines routed strictly by actual runtime
/// [EvidenceItem.signalType].
@immutable
class PartitionedLocalizedEvidence {
  const PartitionedLocalizedEvidence({
    required this.observedLines,
    required this.heuristicLines,
    required this.unavailableLines,
  });

  final List<String> observedLines;
  final List<String> heuristicLines;
  final List<String> unavailableLines;
}

final RegExp _nonNegativeDigitsRegex = RegExp(r'^\d{1,7}$');
final RegExp _positiveDigitsRegex = RegExp(r'^[1-9]\d{0,6}$');

String? _validatedNonNegativeIntParam(String? raw) {
  if (raw == null || !_nonNegativeDigitsRegex.hasMatch(raw)) {
    return null;
  }
  return raw;
}

String? _validatedPositiveIntParam(String? raw) {
  if (raw == null || !_positiveDigitsRegex.hasMatch(raw)) {
    return null;
  }
  return raw;
}

/// Localizes a single [EvidenceItem] into plain-language Greek or English
/// without ever exposing raw `localizationKey`s, `ruleId`s, or untrusted
/// parameter values.
String localizeEvidenceItem({
  required EvidenceItem item,
  required AppLocalizations l10n,
  required String localeCode,
  required VerifiedOrganizationDirectory verifiedOrgDirectory,
}) {
  String? resolveOrg() => verifiedOrgDirectory.resolveVerifiedName(
    item.params['organization'],
    localeCode: localeCode,
  );
  switch (item.localizationKey) {
    // Group A
    case 'urlExecutableScheme':
      return l10n.evUrlExecutableScheme;
    case 'urlHiddenUnicodeChars':
      return l10n.evUrlHiddenUnicodeChars;
    case 'urlUserinfoSpoof':
      return l10n.evUrlUserinfoSpoof;
    case 'urlBackslashAuthoritySpoof':
      return l10n.evUrlBackslashAuthoritySpoof;
    case 'urlBackslashAmbiguity':
      return l10n.evUrlBackslashAmbiguity;
    case 'urlUnicodeSeparator':
      return l10n.evUrlUnicodeSeparator;
    case 'urlPercentEncodedHost':
      return l10n.evUrlPercentEncodedHost;
    case 'urlMalformedOrUnsupported':
      return l10n.evUrlMalformedOrUnsupported;
    case 'urlNonStandardPort':
      return l10n.evUrlNonStandardPort;
    case 'urlNumericOrIpHost':
      return l10n.evUrlNumericOrIpHost;
    case 'urlUnsupportedOrInvalidIdna':
      return l10n.evUrlUnsupportedOrInvalidIdna;
    case 'urlHomoglyphMixedScript':
      return l10n.evUrlHomoglyphMixedScript;
    case 'urlShortenerOpaque':
      return l10n.evUrlShortenerOpaque;
    case 'registryHostMatchedNotProof':
      final String? verifiedOrg = verifiedOrgDirectory.resolveVerifiedName(
        item.params['organization'],
        localeCode: localeCode,
      );
      return verifiedOrg != null
          ? l10n.evRegistryHostMatchedNotProof(verifiedOrg)
          : l10n.evRegistryHostMatchedNotProofFallback;
    case 'urlHomoglyphBrandSpoof':
      final String? verifiedOrg = verifiedOrgDirectory.resolveVerifiedName(
        item.params['organization'],
        localeCode: localeCode,
      );
      return verifiedOrg != null
          ? l10n.evUrlHomoglyphBrandSpoof(verifiedOrg)
          : l10n.evUrlHomoglyphBrandSpoofFallback;
    case 'urlMisleadingBrandSubdomain':
      final String? verifiedOrg = verifiedOrgDirectory.resolveVerifiedName(
        item.params['organization'],
        localeCode: localeCode,
      );
      return verifiedOrg != null
          ? l10n.evUrlMisleadingBrandSubdomain(verifiedOrg)
          : l10n.evUrlMisleadingBrandSubdomainFallback;
    case 'urlUnknownDomain':
      return l10n.evUrlUnknownDomain;
    case 'proseHiddenUnicodeChars':
      return l10n.evProseHiddenUnicodeChars;

    // Group B
    case 'urlLookAlikeDomain':
      final String? verifiedOrg = verifiedOrgDirectory.resolveVerifiedName(
        item.params['organization'],
        localeCode: localeCode,
      );
      return verifiedOrg != null
          ? l10n.evUrlLookAlikeDomain(verifiedOrg)
          : l10n.evUrlLookAlikeDomainFallback;
    case 'urlBrandNameWithSensitiveTerm':
      final String? verifiedOrg = verifiedOrgDirectory.resolveVerifiedName(
        item.params['organization'],
        localeCode: localeCode,
      );
      return verifiedOrg != null
          ? l10n.evUrlBrandNameWithSensitiveTerm(verifiedOrg)
          : l10n.evUrlBrandNameWithSensitiveTermFallback;
    case 'urlBrandNameInUnlistedDomain':
      final String? verifiedOrg = verifiedOrgDirectory.resolveVerifiedName(
        item.params['organization'],
        localeCode: localeCode,
      );
      return verifiedOrg != null
          ? l10n.evUrlBrandNameInUnlistedDomain(verifiedOrg)
          : l10n.evUrlBrandNameInUnlistedDomainFallback;
    case 'urlLookAlikeDomainCorroborated':
      return l10n.evUrlLookAlikeDomainCorroborated;
    case 'seOtpOrCredentialSolicitation':
      return l10n.evSeOtpOrCredentialSolicitation;
    case 'seManipulativeUrgency':
      return l10n.evSeManipulativeUrgency;
    case 'seSuspiciousPaymentDemand':
      return l10n.evSeSuspiciousPaymentDemand;
    case 'seRemoteAccessLure':
      return l10n.evSeRemoteAccessLure;
    case 'compoundCredentialHarvesting':
      return l10n.evCompoundCredentialHarvesting;
    case 'compoundSuspiciousPaymentScam':
      return l10n.evCompoundSuspiciousPaymentScam;
    case 'compoundRemoteAccessScam':
      return l10n.evCompoundRemoteAccessScam;
    case 'compoundObscuredDestination':
      return l10n.evCompoundObscuredDestination;
    case 'brandImpersonationDomainMismatch':
      return l10n.evBrandImpersonationDomainMismatch;
    case 'brandDomainMismatchUncorroborated':
      return l10n.evBrandDomainMismatchUncorroborated;

    // Group C
    case 'offlineUnavailableChecks':
      return l10n.offlineUnavailableChecks;
    case 'urlShortenerCannotResolveOffline':
      return l10n.evUrlShortenerCannotResolveOffline;
    case 'registryEntryStaleCaution':
      final String? verifiedOrg = verifiedOrgDirectory.resolveVerifiedName(
        item.params['organization'],
        localeCode: localeCode,
      );
      final String? validAge = _validatedNonNegativeIntParam(
        item.params['ageDays'],
      );
      return (verifiedOrg != null && validAge != null)
          ? l10n.evRegistryEntryStaleCaution(verifiedOrg, validAge)
          : l10n.evRegistryEntryStaleCautionFallback;
    case 'partialAnalysisTruncated':
      final String? validMaxChars = _validatedPositiveIntParam(
        item.params['maxChars'],
      );
      return validMaxChars != null
          ? l10n.evPartialAnalysisTruncated(validMaxChars)
          : l10n.evPartialAnalysisTruncatedFallback;
    case 'partialAnalysisUrlCap':
      final String? validMaxUrls = _validatedPositiveIntParam(
        item.params['maxUrls'],
      );
      return validMaxUrls != null
          ? l10n.evPartialAnalysisUrlCap(validMaxUrls)
          : l10n.evPartialAnalysisUrlCapFallback;
    case 'inputEmptyOrUnsupported':
      return l10n.evInputEmptyOrUnsupported;
    case 'inputUnsupportedBinaryOrControl':
      return l10n.evInputUnsupportedBinaryOrControl;
    case 'inputUnsupportedLanguage':
      return l10n.evInputUnsupportedLanguage;
    case 'inputTooShortOrAmbiguous':
      return l10n.evInputTooShortOrAmbiguous;
    case 'analysisTimedOutPartial':
      return l10n.evAnalysisTimedOutPartial;
    case 'analysisCancelledPartial':
      return l10n.evAnalysisCancelledPartial;
    case 'engineInternalErrorFallback':
      return l10n.evEngineInternalErrorFallback;
    case 'assetIntegrityError':
      return l10n.evAssetIntegrityError;
    case 'analysisNotImplementedNotice':
      return l10n.analysisNotImplementedNotice;

    // App-owned sender keys.
    // Sender copy describes the sender domain and never implies a link.
    case 'senderUnlisted':
      return l10n.evSenderUnlisted;
    case 'senderWebsiteOnly':
      final String? org = resolveOrg();
      return org != null
          ? l10n.evSenderWebsiteOnly(org)
          : l10n.evSenderWebsiteOnlyFallback;
    case 'senderDocumentedDomain':
      final String? org = resolveOrg();
      return org != null
          ? l10n.evSenderDocumentedDomain(org)
          : l10n.evSenderDocumentedDomainFallback;
    case 'senderClaimMismatch':
      final String? org = resolveOrg();
      return org != null
          ? l10n.evSenderClaimMismatch(org)
          : l10n.evSenderClaimMismatchFallback;
    case 'senderLookAlike':
      final String? org = resolveOrg();
      return org != null
          ? l10n.evSenderLookAlike(org)
          : l10n.evSenderLookAlikeFallback;
    case 'senderCompoundSameOrganization':
      final String? org = resolveOrg();
      return org != null
          ? l10n.evSenderCompoundSameOrganization(org)
          : l10n.evSenderCompoundSameOrganizationFallback;
    case 'senderCompoundMessageSignals':
      return l10n.evSenderCompoundMessageSignals;
    case 'senderConflictingName':
      return l10n.evSenderConflictingName;
    case 'senderUnreadable':
      return l10n.evSenderUnreadable;
    case 'senderReferenceUnavailable':
      return l10n.evSenderReferenceUnavailable;
    case 'senderReferenceStale':
      return l10n.evSenderReferenceStale;
    case 'senderCheckIncomplete':
      return l10n.evSenderCheckIncomplete;
    case 'senderForgeryDisclosure':
      return l10n.evSenderForgeryDisclosure;
    case 'senderHiddenChars':
      return l10n.evSenderHiddenChars;
    case 'senderMixedScript':
      return l10n.evSenderMixedScript;
    case 'senderUnusualSeparator':
      return l10n.evSenderUnusualSeparator;
    case 'senderGenericWarning':
      return l10n.evSenderGenericWarning;

    // Safe static fallback for any unknown future key (zero raw identifier echo).
    default:
      return l10n.evUnknownKeySafeFallback;
  }
}

/// Routes all evidence items in [result] strictly according to their actual
/// runtime [EvidenceItem.signalType] and deduplicates identical rendered
/// bullets within each section.
PartitionedLocalizedEvidence partitionAndLocalizeEvidence({
  required AnalysisResult result,
  required AppLocalizations l10n,
  required String localeCode,
  required VerifiedOrganizationDirectory verifiedOrgDirectory,
}) {
  final LinkedHashSet<String> observed = LinkedHashSet<String>();
  final LinkedHashSet<String> heuristic = LinkedHashSet<String>();
  final LinkedHashSet<String> unavailable = LinkedHashSet<String>();

  final Iterable<EvidenceItem> allItems = <EvidenceItem>[
    ...result.observedEvidence,
    ...result.heuristicInferences,
    ...result.unavailableVerifications,
  ];

  for (final EvidenceItem item in allItems) {
    final String localized = localizeEvidenceItem(
      item: item,
      l10n: l10n,
      localeCode: localeCode,
      verifiedOrgDirectory: verifiedOrgDirectory,
    );
    switch (item.signalType) {
      case SignalType.observedEvidence:
        observed.add(localized);
      case SignalType.heuristicInference:
        heuristic.add(localized);
      case SignalType.unavailableVerification:
        unavailable.add(localized);
    }
  }

  if (unavailable.isEmpty) {
    unavailable.add(l10n.offlineUnavailableChecks);
  }

  return PartitionedLocalizedEvidence(
    observedLines: List<String>.unmodifiable(observed),
    heuristicLines: List<String>.unmodifiable(heuristic),
    unavailableLines: List<String>.unmodifiable(unavailable),
  );
}
