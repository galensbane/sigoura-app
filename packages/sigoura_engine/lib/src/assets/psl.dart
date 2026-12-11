/// Pure Dart Public Suffix List (PSL) parser and matcher.
///
/// Implements the official PSL matching algorithm (exact rules, wildcard `*.`
/// rules, exception `!` rules, implicit `*` rule, and ICANN vs. Private section
/// separation) against the hash-pinned MPL-2.0 `public_suffix_list.dat`
/// snapshot, with strict rule-syntax and completeness validation.
library;

import 'package:punycoder/punycoder.dart';

class PslResult {
  const PslResult({
    required this.publicSuffix,
    required this.registrableDomain,
    required this.subdomain,
    required this.isIcann,
    required this.isPrivate,
    required this.isKnownRule,
  });

  final String publicSuffix;
  final String? registrableDomain;
  final String? subdomain;
  final bool isIcann;
  final bool isPrivate;
  final bool isKnownRule;
}

class _PslRule {
  const _PslRule({
    required this.labelsReversed,
    required this.isWildcard,
    required this.isException,
    required this.isPrivate,
  });

  final List<String> labelsReversed;
  final bool isWildcard;
  final bool isException;
  final bool isPrivate;
}

class PublicSuffixList {
  PublicSuffixList._({
    required Map<String, _PslRule> exactRules,
    required Map<String, _PslRule> wildcardRules,
    required Map<String, _PslRule> exceptionRules,
    required this.ruleCount,
  }) : _exactRules = exactRules,
       _wildcardRules = wildcardRules,
       _exceptionRules = exceptionRules;

  final Map<String, _PslRule> _exactRules;
  final Map<String, _PslRule> _wildcardRules;
  final Map<String, _PslRule> _exceptionRules;
  final int ruleCount;

  static const PunycodeCodec _punycode = PunycodeCodec();
  static const int minProductionRuleCount = 500;

  /// Parses an official `public_suffix_list.dat` text snapshot with strict
  /// rule syntax and completeness validation.
  ///
  /// Throws [FormatException] if the input is empty, lacks ICANN section
  /// structure, has too few rules, or contains malformed PSL rule syntax
  /// (such as `*not_a_rule!`).
  factory PublicSuffixList.parse(
    String rawData, {
    int minRules = minProductionRuleCount,
    bool requireSectionMarkers = true,
  }) {
    final Map<String, _PslRule> exact = <String, _PslRule>{};
    final Map<String, _PslRule> wildcard = <String, _PslRule>{};
    final Map<String, _PslRule> exception = <String, _PslRule>{};

    bool sawIcannBegin = false;
    bool sawIcannEnd = false;
    bool inPrivateSection = false;
    int count = 0;

    for (final String rawLine in rawData.split('\n')) {
      final String trimmed = rawLine.trim();
      if (trimmed.isEmpty) {
        continue;
      }
      if (trimmed.startsWith('//')) {
        if (trimmed.contains('===BEGIN ICANN DOMAINS===')) {
          sawIcannBegin = true;
        } else if (trimmed.contains('===END ICANN DOMAINS===')) {
          sawIcannEnd = true;
        } else if (trimmed.contains('===BEGIN PRIVATE DOMAINS===')) {
          inPrivateSection = true;
        } else if (trimmed.contains('===END PRIVATE DOMAINS===')) {
          inPrivateSection = false;
        }
        continue;
      }

      // Official PSL spec: first whitespace-delimited token is the rule.
      final String token = trimmed.split(RegExp(r'\s+')).first.toLowerCase();
      if (token.isEmpty) {
        continue;
      }

      bool isException = false;
      bool isWildcard = false;
      String body = token;

      if (body.startsWith('!')) {
        isException = true;
        body = body.substring(1);
      } else if (body.startsWith('*.')) {
        isWildcard = true;
        body = body.substring(2);
      } else if (body.startsWith('*')) {
        throw FormatException('Malformed PSL wildcard rule: "$token"');
      }

      if (body.isEmpty ||
          body.startsWith('.') ||
          body.endsWith('.') ||
          body.contains('!') ||
          body.contains('*')) {
        throw FormatException('Malformed PSL rule syntax: "$token"');
      }

      final List<String> rawLabels = body.split('.');
      if (rawLabels.any((String l) => !_isValidPslLabel(l))) {
        throw FormatException('Invalid PSL label syntax in rule: "$token"');
      }

      final String unicodeKey = rawLabels.join('.');
      final String asciiKey = rawLabels.map(_toAsciiLabel).join('.');

      final _PslRule rule = _PslRule(
        labelsReversed: rawLabels.reversed.toList(growable: false),
        isWildcard: isWildcard,
        isException: isException,
        isPrivate: inPrivateSection,
      );

      final Map<String, _PslRule> targetMap = isException
          ? exception
          : (isWildcard ? wildcard : exact);

      targetMap[unicodeKey] = rule;
      if (asciiKey != unicodeKey) {
        targetMap[asciiKey] = rule;
      }
      count++;
    }

    if (requireSectionMarkers && (!sawIcannBegin || !sawIcannEnd)) {
      throw const FormatException(
        'Public Suffix List asset is missing required ICANN section markers.',
      );
    }

    if (count < minRules) {
      throw FormatException(
        'Public Suffix List asset is incomplete ($count rules < minimum $minRules).',
      );
    }

    return PublicSuffixList._(
      exactRules: exact,
      wildcardRules: wildcard,
      exceptionRules: exception,
      ruleCount: count,
    );
  }

  /// Resolves the public suffix and registrable domain (eTLD+1) for [rawHost].
  ///
  /// Returns `null` for invalid hosts (empty, leading dot, empty labels).
  /// Matches the official `checkPublicSuffix` semantics from `publicsuffix.org`.
  PslResult? parseHost(String rawHost, {bool includePrivate = true}) {
    final String lower = rawHost.toLowerCase();
    if (lower.isEmpty || lower.startsWith('.')) {
      return null;
    }

    final String host = lower.endsWith('.')
        ? lower.substring(0, lower.length - 1)
        : lower;
    if (host.isEmpty) {
      return null;
    }

    final List<String> labels = host.split('.');
    if (labels.any((String l) => l.isEmpty)) {
      return null;
    }

    int? bestSuffixLabelCount;
    bool bestIsPrivate = false;
    bool bestIsKnown = false;

    for (int i = 0; i < labels.length; i++) {
      final String candidate = labels.sublist(i).join('.');
      final int candidateCount = labels.length - i;

      // 1. Exception rule (`!foo.bar`) has highest precedence.
      final _PslRule? exc = _exceptionRules[candidate];
      if (exc != null && (includePrivate || !exc.isPrivate)) {
        bestSuffixLabelCount = candidateCount - 1;
        bestIsPrivate = exc.isPrivate;
        bestIsKnown = true;
        break;
      }

      // 2. Exact rule (`foo.bar`).
      final _PslRule? ex = _exactRules[candidate];
      if (ex != null && (includePrivate || !ex.isPrivate)) {
        if (bestSuffixLabelCount == null ||
            candidateCount > bestSuffixLabelCount) {
          bestSuffixLabelCount = candidateCount;
          bestIsPrivate = ex.isPrivate;
          bestIsKnown = true;
        }
      }

      // 3. Wildcard rule (`*.bar`).
      if (i > 0) {
        final _PslRule? wc = _wildcardRules[candidate];
        if (wc != null && (includePrivate || !wc.isPrivate)) {
          final int wcCount = candidateCount + 1;
          if (bestSuffixLabelCount == null || wcCount > bestSuffixLabelCount) {
            bestSuffixLabelCount = wcCount;
            bestIsPrivate = wc.isPrivate;
            bestIsKnown = true;
          }
        }
      }
    }

    final int suffixLen = bestSuffixLabelCount ?? 1;
    final String publicSuffix = labels
        .sublist(labels.length - suffixLen)
        .join('.');

    if (labels.length <= suffixLen) {
      return PslResult(
        publicSuffix: publicSuffix,
        registrableDomain: null,
        subdomain: null,
        isIcann: bestIsKnown && !bestIsPrivate,
        isPrivate: bestIsKnown && bestIsPrivate,
        isKnownRule: bestIsKnown,
      );
    }

    final int regStart = labels.length - suffixLen - 1;
    final String registrable = labels.sublist(regStart).join('.');
    final String? subdomain = regStart > 0
        ? labels.sublist(0, regStart).join('.')
        : null;

    return PslResult(
      publicSuffix: publicSuffix,
      registrableDomain: registrable,
      subdomain: subdomain,
      isIcann: bestIsKnown && !bestIsPrivate,
      isPrivate: bestIsKnown && bestIsPrivate,
      isKnownRule: bestIsKnown,
    );
  }

  static bool _isValidPslLabel(String label) {
    if (label.isEmpty || label.length > 63) {
      return false;
    }
    for (final int rune in label.runes) {
      if (rune <= 0x20 ||
          rune == 0x21 || // !
          rune == 0x22 || // "
          rune == 0x23 || // #
          rune == 0x2A || // *
          rune == 0x2F || // /
          rune == 0x3A || // :
          rune == 0x3C || // <
          rune == 0x3E || // >
          rune == 0x3F || // ?
          rune == 0x40 || // @
          rune == 0x5B || // [
          rune == 0x5C || // \
          rune == 0x5D || // ]
          rune == 0x7C) {
        // |
        return false;
      }
    }
    return true;
  }

  static String _toAsciiLabel(String label) {
    final bool isAscii = label.codeUnits.every((int c) => c <= 0x7F);
    if (isAscii) {
      return label;
    }
    try {
      return 'xn--${_punycode.encode(label)}';
    } on Object {
      return label;
    }
  }
}
