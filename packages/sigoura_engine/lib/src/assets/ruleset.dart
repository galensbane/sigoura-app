/// Versioned offline detection ruleset loader with strict schema validation
/// and prose-consistent phrase normalization (Greek tonos, dialytika, final
/// sigma `ς -> σ`, lowercase, and whitespace collapse).
///
/// Any malformed, unsupported-schema, or incomplete ruleset asset throws
/// [FormatException] so `SigouraEngine` fails safely to `CAUTION`
/// (`ASSET_INTEGRITY_ERROR`).
library;

import 'dart:convert';

import '../text/prose_normalizer.dart';

class CredentialSolicitationRules {
  CredentialSolicitationRules._({
    required this.maxInterveningTokens,
    required Set<String> transmitActions,
    required Set<String> entryActions,
    required List<List<String>> specificAuthObjects,
    required Set<String> genericCodeObjects,
    required List<List<String>> cardDataObjects,
    required Set<String> allowedInterveningTokens,
    required Set<String> genericCodeExclusions,
    required Set<String> docHeadExclusions,
    required Set<String> directNegators,
    required Set<String> scammerSubjectNouns,
    required List<List<String>> exactTransmitPhrases,
    required List<List<String>> exactEntryAuthPhrases,
    required List<List<String>> exactEntryCardPhrases,
  }) : transmitActions = Set<String>.unmodifiable(transmitActions),
       entryActions = Set<String>.unmodifiable(entryActions),
       specificAuthObjects = List<List<String>>.unmodifiable(
         specificAuthObjects.map(List<String>.unmodifiable),
       ),
       genericCodeObjects = Set<String>.unmodifiable(genericCodeObjects),
       cardDataObjects = List<List<String>>.unmodifiable(
         cardDataObjects.map(List<String>.unmodifiable),
       ),
       allowedInterveningTokens = Set<String>.unmodifiable(
         allowedInterveningTokens,
       ),
       genericCodeExclusions = Set<String>.unmodifiable(genericCodeExclusions),
       docHeadExclusions = Set<String>.unmodifiable(docHeadExclusions),
       directNegators = Set<String>.unmodifiable(directNegators),
       scammerSubjectNouns = Set<String>.unmodifiable(scammerSubjectNouns),
       exactTransmitPhrases = List<List<String>>.unmodifiable(
         exactTransmitPhrases.map(List<String>.unmodifiable),
       ),
       exactEntryAuthPhrases = List<List<String>>.unmodifiable(
         exactEntryAuthPhrases.map(List<String>.unmodifiable),
       ),
       exactEntryCardPhrases = List<List<String>>.unmodifiable(
         exactEntryCardPhrases.map(List<String>.unmodifiable),
       );

  final int maxInterveningTokens;
  final Set<String> transmitActions;
  final Set<String> entryActions;
  final List<List<String>> specificAuthObjects;
  final Set<String> genericCodeObjects;
  final List<List<String>> cardDataObjects;
  final Set<String> allowedInterveningTokens;
  final Set<String> genericCodeExclusions;
  final Set<String> docHeadExclusions;
  final Set<String> directNegators;
  final Set<String> scammerSubjectNouns;
  final List<List<String>> exactTransmitPhrases;
  final List<List<String>> exactEntryAuthPhrases;
  final List<List<String>> exactEntryCardPhrases;
}

class DetectionRuleset {
  DetectionRuleset._({
    required this.schemaVersion,
    required this.rulesetVersion,
    required this.generatedAt,
    required Set<String> urlShorteners,
    required Set<String> deceptivePathKeywords,
    required this.credentialSolicitation,
    required List<String> antiScamEducationalExclusion,
    required List<String> manipulativeUrgency,
    required List<String> suspiciousPaymentDemand,
    required List<String> remoteAccessLure,
    required List<String> institutionImpersonationCues,
  }) : urlShorteners = Set<String>.unmodifiable(urlShorteners),
       deceptivePathKeywords = Set<String>.unmodifiable(deceptivePathKeywords),
       antiScamEducationalExclusion = List<String>.unmodifiable(
         antiScamEducationalExclusion,
       ),
       manipulativeUrgency = List<String>.unmodifiable(manipulativeUrgency),
       suspiciousPaymentDemand = List<String>.unmodifiable(
         suspiciousPaymentDemand,
       ),
       remoteAccessLure = List<String>.unmodifiable(remoteAccessLure),
       institutionImpersonationCues = List<String>.unmodifiable(
         institutionImpersonationCues,
       );

  static const Set<String> supportedSchemaVersions = <String>{'1.1.0'};

  final String schemaVersion;
  final String rulesetVersion;
  final String generatedAt;
  final Set<String> urlShorteners;
  final Set<String> deceptivePathKeywords;
  final CredentialSolicitationRules credentialSolicitation;
  final List<String> antiScamEducationalExclusion;
  final List<String> manipulativeUrgency;
  final List<String> suspiciousPaymentDemand;
  final List<String> remoteAccessLure;
  final List<String> institutionImpersonationCues;

  factory DetectionRuleset.fromJsonString(String rawJson) {
    final Object? decoded;
    try {
      decoded = jsonDecode(rawJson);
    } on Object catch (e) {
      throw FormatException('Invalid ruleset JSON: $e');
    }

    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Ruleset root must be a JSON object.');
    }

    final String schemaVersion = _requireString(
      decoded['schemaVersion'],
      'schemaVersion',
    );
    if (!supportedSchemaVersions.contains(schemaVersion)) {
      throw FormatException(
        'Unsupported ruleset schemaVersion: $schemaVersion',
      );
    }
    final String rulesetVersion = _requireString(
      decoded['rulesetVersion'],
      'rulesetVersion',
    );
    final String generatedAt = _requireStrictIsoDateString(
      decoded['generatedAt'],
      'generatedAt',
    );

    final Set<String> shorteners = _requireNormalizedTokenList(
      decoded['urlShorteners'],
      'urlShorteners',
      minCount: 5,
    ).toSet();
    final Set<String> deceptivePaths = _requireNormalizedTokenList(
      decoded['deceptivePathKeywords'],
      'deceptivePathKeywords',
      minCount: 5,
    ).toSet();

    final Object? rawPatterns = decoded['patterns'];
    if (rawPatterns is! Map<String, dynamic>) {
      throw const FormatException('Ruleset missing "patterns" object.');
    }

    // Normalize every rule phrase and token through the exact same
    // ProseNormalizer pipeline used at runtime so Greek accents and final
    // sigma `ς -> σ` always match consistently.
    final CredentialSolicitationRules credRules =
        _parseCredentialSolicitationRules(
          rawPatterns['credentialSolicitation'],
        );

    return DetectionRuleset._(
      schemaVersion: schemaVersion,
      rulesetVersion: rulesetVersion,
      generatedAt: generatedAt,
      urlShorteners: shorteners,
      deceptivePathKeywords: deceptivePaths,
      credentialSolicitation: credRules,
      antiScamEducationalExclusion: _requireNormalizedPhraseList(
        rawPatterns['antiScamEducationalExclusion'],
        'patterns.antiScamEducationalExclusion',
        minCount: 5,
      ),
      manipulativeUrgency: _requireNormalizedPhraseList(
        rawPatterns['manipulativeUrgency'],
        'patterns.manipulativeUrgency',
        minCount: 10,
      ),
      suspiciousPaymentDemand: _requireNormalizedPhraseList(
        rawPatterns['suspiciousPaymentDemand'],
        'patterns.suspiciousPaymentDemand',
        minCount: 8,
      ),
      remoteAccessLure: _requireNormalizedPhraseList(
        rawPatterns['remoteAccessLure'],
        'patterns.remoteAccessLure',
        minCount: 4,
      ),
      institutionImpersonationCues: _requireNormalizedPhraseList(
        rawPatterns['institutionImpersonationCues'],
        'patterns.institutionImpersonationCues',
        minCount: 5,
      ),
    );
  }

  static CredentialSolicitationRules _parseCredentialSolicitationRules(
    Object? raw,
  ) {
    if (raw is! Map<String, dynamic>) {
      throw const FormatException(
        'Ruleset missing "patterns.credentialSolicitation" object.',
      );
    }
    final Object? rawMax = raw['maxInterveningTokens'];
    if (rawMax is! int || rawMax < 1 || rawMax > 6) {
      throw const FormatException(
        'Invalid "patterns.credentialSolicitation.maxInterveningTokens" (must be 1..6).',
      );
    }
    return CredentialSolicitationRules._(
      maxInterveningTokens: rawMax,
      transmitActions: _requireNormalizedSingleWordSet(
        raw['transmitActions'],
        'patterns.credentialSolicitation.transmitActions',
        minCount: 15,
      ),
      entryActions: _requireNormalizedSingleWordSet(
        raw['entryActions'],
        'patterns.credentialSolicitation.entryActions',
        minCount: 10,
      ),
      specificAuthObjects: _requireNormalizedWordSequences(
        raw['specificAuthObjects'],
        'patterns.credentialSolicitation.specificAuthObjects',
        minCount: 8,
        minWords: 1,
        maxWords: 5,
      ),
      genericCodeObjects: _requireNormalizedSingleWordSet(
        raw['genericCodeObjects'],
        'patterns.credentialSolicitation.genericCodeObjects',
        minCount: 4,
      ),
      cardDataObjects: _requireNormalizedWordSequences(
        raw['cardDataObjects'],
        'patterns.credentialSolicitation.cardDataObjects',
        minCount: 8,
        minWords: 1,
        maxWords: 5,
      ),
      allowedInterveningTokens: _requireNormalizedSingleWordSet(
        raw['allowedInterveningTokens'],
        'patterns.credentialSolicitation.allowedInterveningTokens',
        minCount: 15,
      ),
      genericCodeExclusions: _requireNormalizedSingleWordSet(
        raw['genericCodeExclusions'],
        'patterns.credentialSolicitation.genericCodeExclusions',
        minCount: 12,
      ),
      docHeadExclusions: _requireNormalizedSingleWordSet(
        raw['docHeadExclusions'],
        'patterns.credentialSolicitation.docHeadExclusions',
        minCount: 6,
      ),
      directNegators: _requireNormalizedSingleWordSet(
        raw['directNegators'],
        'patterns.credentialSolicitation.directNegators',
        minCount: 6,
      ),
      scammerSubjectNouns: _requireNormalizedSingleWordSet(
        raw['scammerSubjectNouns'],
        'patterns.credentialSolicitation.scammerSubjectNouns',
        minCount: 4,
      ),
      exactTransmitPhrases: _requireNormalizedWordSequences(
        raw['exactTransmitPhrases'],
        'patterns.credentialSolicitation.exactTransmitPhrases',
        minCount: 1,
        minWords: 2,
        maxWords: 6,
      ),
      exactEntryAuthPhrases: _requireNormalizedWordSequences(
        raw['exactEntryAuthPhrases'],
        'patterns.credentialSolicitation.exactEntryAuthPhrases',
        minCount: 1,
        minWords: 2,
        maxWords: 6,
      ),
      exactEntryCardPhrases: _requireNormalizedWordSequences(
        raw['exactEntryCardPhrases'],
        'patterns.credentialSolicitation.exactEntryCardPhrases',
        minCount: 1,
        minWords: 2,
        maxWords: 6,
      ),
    );
  }

  static String _requireString(Object? value, String field) {
    if (value is! String || value.trim().isEmpty) {
      throw FormatException('Ruleset missing or invalid "$field".');
    }
    return value.trim();
  }

  static String _requireStrictIsoDateString(Object? value, String field) {
    final String raw = _requireString(value, field);
    final RegExpMatch? m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(raw);
    if (m == null) {
      throw FormatException('Invalid ISO-8601 date in "$field": "$raw".');
    }
    final int y = int.parse(m.group(1)!);
    final int mo = int.parse(m.group(2)!);
    final int d = int.parse(m.group(3)!);
    final DateTime dt = DateTime.utc(y, mo, d);
    if (dt.year != y || dt.month != mo || dt.day != d) {
      throw FormatException('Non-existent calendar date in "$field": "$raw".');
    }
    return raw;
  }

  static List<String> _requireNormalizedTokenList(
    Object? value,
    String field, {
    required int minCount,
  }) {
    if (value is! List || value.length < minCount) {
      throw FormatException(
        'Ruleset "$field" must contain at least $minCount entries.',
      );
    }
    final List<String> out = <String>[];
    for (final Object? item in value) {
      if (item is! String || item.trim().isEmpty) {
        throw FormatException('Invalid token in "$field".');
      }
      out.add(item.trim().toLowerCase());
    }
    return out;
  }

  static List<String> _requireNormalizedPhraseList(
    Object? value,
    String field, {
    required int minCount,
  }) {
    if (value is! List || value.length < minCount) {
      throw FormatException(
        'Ruleset "$field" must contain at least $minCount phrases.',
      );
    }
    final Set<String> deduped = <String>{};
    for (final Object? item in value) {
      if (item is! String || item.trim().isEmpty) {
        throw FormatException('Invalid phrase in "$field".');
      }
      final String norm = ProseNormalizer.normalize(item).normalizedProse;
      if (norm.isEmpty) {
        throw FormatException('Phrase normalizes to empty in "$field".');
      }
      deduped.add(norm);
    }
    return deduped.toList(growable: false);
  }

  static String _foldApostrophes(String s) {
    return s
        .replaceAll('\u2019', "'")
        .replaceAll('\u2018', "'")
        .replaceAll('\u02BC', "'");
  }

  static Set<String> _requireNormalizedSingleWordSet(
    Object? value,
    String field, {
    required int minCount,
  }) {
    if (value is! List || value.length < minCount) {
      throw FormatException(
        'Ruleset "$field" must contain at least $minCount entries.',
      );
    }
    final Set<String> out = <String>{};
    for (final Object? item in value) {
      if (item is! String || item.trim().isEmpty) {
        throw FormatException('Invalid token in "$field".');
      }
      final String norm = ProseNormalizer.normalize(
        _foldApostrophes(item),
      ).normalizedProse;
      if (!_isValidMatcherToken(norm)) {
        throw FormatException(
          'Single-word token invalid or contains non-word characters in "$field": "$item".',
        );
      }
      out.add(norm);
    }
    if (out.length < minCount) {
      throw FormatException(
        'Ruleset "$field" must contain at least $minCount distinct entries.',
      );
    }
    return out;
  }

  static List<List<String>> _requireNormalizedWordSequences(
    Object? value,
    String field, {
    required int minCount,
    required int minWords,
    required int maxWords,
  }) {
    if (value is! List || value.length < minCount) {
      throw FormatException(
        'Ruleset "$field" must contain at least $minCount entries.',
      );
    }
    final Set<String> seen = <String>{};
    final List<List<String>> out = <List<String>>[];
    for (final Object? item in value) {
      if (item is! String || item.trim().isEmpty) {
        throw FormatException('Invalid phrase in "$field".');
      }
      final String norm = ProseNormalizer.normalize(
        _foldApostrophes(item),
      ).normalizedProse;
      if (norm.isEmpty) {
        throw FormatException('Phrase normalizes to empty in "$field".');
      }
      final List<String> words = norm.split(' ');
      if (words.length < minWords || words.length > maxWords) {
        throw FormatException(
          'Phrase word count out of bounds ($minWords..$maxWords) in "$field": "$item".',
        );
      }
      for (final String w in words) {
        if (!_isValidMatcherToken(w)) {
          throw FormatException(
            'Phrase contains invalid matcher token "$w" in "$field": "$item".',
          );
        }
      }
      if (seen.add(norm)) {
        out.add(words);
      }
    }
    if (out.length < minCount) {
      throw FormatException(
        'Ruleset "$field" must contain at least $minCount distinct entries.',
      );
    }
    // Sort longest sequences first so specific multiword credential objects
    // take precedence over shorter prefixes at the same start offset.
    out.sort((List<String> a, List<String> b) => b.length.compareTo(a.length));
    return out;
  }

  /// Ensures every matcher token matches the exact token grammar produced by
  /// `RiskAggregator._splitClausesAndTokenize` (word characters with optional
  /// internal `-` or `'`), rejecting punctuation-split tokens like `new.action`.
  static bool _isValidMatcherToken(String token) {
    if (token.isEmpty) {
      return false;
    }
    for (int i = 0; i < token.length; i++) {
      final int cu = token.codeUnitAt(i);
      if (ProseNormalizer.isWordChar(cu)) {
        continue;
      }
      if ((cu == 0x2D || cu == 0x27) &&
          i > 0 &&
          i + 1 < token.length &&
          ProseNormalizer.isWordChar(token.codeUnitAt(i - 1)) &&
          ProseNormalizer.isWordChar(token.codeUnitAt(i + 1))) {
        continue;
      }
      return false;
    }
    return true;
  }
}
