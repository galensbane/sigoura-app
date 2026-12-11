/// Offline URL extractor, bounded structural spoof inspector, and strict
/// supported HTTP/HTTPS host parser (`punycoder` + `unorm_dart` + PSL +
/// UTS #39 confusables).
///
/// Architectural invariants:
/// - NEVER opens, visits, fetches, or resolves URLs.
/// - NEVER produces user-derived display strings (`AC-UX-04`).
/// - Strictly separates raw URL tokens from prose (prose normalizations never
///   mutate URLs).
/// - Two-pass design:
///   - Pass A (Bounded Structural Pre-Scan): inspects bounded prefix strictly
///     within URL component boundaries for Priority 1 spoofing signals
///     (executable scheme, zero-width/bidi, `@` userinfo in authority,
///     backslash authority spoof, percent-encoded delimiter spoofing in host)
///     so no later parsing failure can drop established `HIGH_RISK` evidence.
///   - Pass B (Strict Supported Parser): validates standard HTTP/HTTPS host,
///     port, IP literal, bounded IDNA label syntax, and PSL registrable domain;
///     all unsupported, malformed, or ambiguous forms fail conservatively to
///     `CAUTION` without attempting full browser-equivalent URL parsing.
library;

import 'package:punycoder/punycoder.dart';
import 'package:unorm_dart/unorm_dart.dart' as unorm;

import '../assets/confusables.dart';
import '../assets/psl.dart';
import '../text/prose_normalizer.dart';

class RawUrlSpan {
  const RawUrlSpan({
    required this.rawToken,
    required this.start,
    required this.end,
    required this.hasExplicitScheme,
  });

  final String rawToken;
  final int start;
  final int end;
  final bool hasExplicitScheme;
}

class UrlExtractionResult {
  UrlExtractionResult({
    required List<RawUrlSpan> spans,
    required this.proseWithoutUrls,
    required this.exceededUrlCap,
    List<String> proseSegments = const <String>[],
  }) : spans = List<RawUrlSpan>.unmodifiable(spans),
       proseSegments = List<String>.unmodifiable(proseSegments);

  final List<RawUrlSpan> spans;
  final String proseWithoutUrls;
  final bool exceededUrlCap;

  /// Non-URL prose chunks split strictly across line breaks and extracted URL
  /// positions so bounded prose rules never pair tokens across newlines or links.
  final List<String> proseSegments;
}

class AnalyzedUrl {
  AnalyzedUrl({
    required this.rawToken,
    required this.scheme,
    required this.canonicalAsciiHost,
    required this.unicodeHost,
    required this.registrableDomain,
    required this.subdomain,
    required this.pathAndQueryLower,
    required this.isMalformedOrUnsupported,
    required this.isExecutableOrRiskyScheme,
    required this.hasUserinfoAtSpoof,
    required this.hasBackslashAmbiguity,
    required this.hasBackslashAuthoritySpoof,
    required this.hasUnicodeSeparator,
    required this.hasPercentEncodedHost,
    required this.hasPercentEncodedHostDelimiterSpoof,
    required this.hasInvalidPercentEncoding,
    required this.hasZeroWidthOrBidi,
    required this.isNumericOrIpHost,
    required this.hasMalformedPort,
    required this.hasNonStandardPort,
    required this.hasInvalidOrUnsupportedIdna,
    required this.hasMixedScriptLabels,
    required this.hasNonAsciiConfusables,
    required this.isSingleScriptUnknownIdn,
    required this.isOversized,
    required List<String> structuralFlags,
  }) : structuralFlags = List<String>.unmodifiable(structuralFlags);

  final String rawToken;
  final String scheme;
  final String? canonicalAsciiHost;
  final String? unicodeHost;
  final String? registrableDomain;
  final String? subdomain;
  final String pathAndQueryLower;
  final bool isMalformedOrUnsupported;
  final bool isExecutableOrRiskyScheme;
  final bool hasUserinfoAtSpoof;
  final bool hasBackslashAmbiguity;
  final bool hasBackslashAuthoritySpoof;
  final bool hasUnicodeSeparator;
  final bool hasPercentEncodedHost;
  final bool hasPercentEncodedHostDelimiterSpoof;
  final bool hasInvalidPercentEncoding;
  final bool hasZeroWidthOrBidi;
  final bool isNumericOrIpHost;
  final bool hasMalformedPort;
  final bool hasNonStandardPort;
  final bool hasInvalidOrUnsupportedIdna;
  final bool hasMixedScriptLabels;
  final bool hasNonAsciiConfusables;
  final bool isSingleScriptUnknownIdn;
  final bool isOversized;
  final List<String> structuralFlags;

  /// True only when the URL authority parsed cleanly as a standard supported
  /// HTTP/HTTPS domain with zero ambiguity, spoofing, malformed port, invalid
  /// IDNA, or oversized truncation. Registry matching MUST be gated on this.
  bool get hasValidAuthority =>
      !isMalformedOrUnsupported &&
      !isOversized &&
      !isExecutableOrRiskyScheme &&
      !hasMalformedPort &&
      !hasInvalidPercentEncoding &&
      !hasInvalidOrUnsupportedIdna &&
      !hasUserinfoAtSpoof &&
      !hasBackslashAuthoritySpoof &&
      !hasBackslashAmbiguity &&
      !hasUnicodeSeparator &&
      !hasPercentEncodedHost &&
      !hasZeroWidthOrBidi &&
      !isNumericOrIpHost &&
      canonicalAsciiHost != null;
}

class IdnaLabelValidation {
  const IdnaLabelValidation({
    required this.isSupportedValid,
    required this.asciiLabel,
    required this.unicodeLabel,
    required this.errorCode,
  });

  final bool isSupportedValid;
  final String? asciiLabel;
  final String? unicodeLabel;
  final String? errorCode;
}

class UrlAnalyzer {
  const UrlAnalyzer._();

  static const PunycodeCodec _punycode = PunycodeCodec();

  static const Set<String> _executableOrRiskySchemes = <String>{
    'javascript',
    'data',
    'vbscript',
    'blob',
    'file',
    'intent',
  };

  static const Set<String> _opaqueUnsupportedSchemes = <String>{
    'mailto',
    'tel',
    'sms',
    'ftp',
    'sftp',
  };

  static const Set<int> _unicodeDotSeparators = <int>{
    0x3002, // IDEOGRAPHIC FULL STOP 。
    0xFF0E, // FULLWIDTH FULL STOP ．
    0xFF61, // HALFWIDTH IDEOGRAPHIC FULL STOP ｡
  };

  static const Set<int> _unicodeSlashSeparators = <int>{
    0xFF0F, // FULLWIDTH SOLIDUS ／
    0x2044, // FRACTION SLASH ⁄
    0x2215, // DIVISION SLASH ∕
  };

  static final RegExp _leadingLabelPrefixRegex = RegExp(
    r'^([a-zA-Z][a-zA-Z0-9_-]{0,19}[=:])(?=(?:https?:|mailto:|tel:|sms:|ftp:|sftp:|javascript:|data:|vbscript:|blob:|file:|intent:|//))',
    caseSensitive: false,
  );

  static final RegExp _adjacentHttpSchemeRegex = RegExp(
    r'[,;<|](?=https?://)',
    caseSensitive: false,
  );

  static final RegExp _gluedHttpSchemeInPath = RegExp(
    r'^/[^?#]*[^/?#]https?://',
  );

  /// Extracts raw URL spans and returns the remaining non-URL prose so prose
  /// normalizers NEVER mutate URL tokens.
  ///
  /// Recognizes clear boundaries (whitespace, adjacent wrapper pairs `><`,
  /// `»«`, `)(`, non-scheme `key=`/`key:` prefixes, and adjacent HTTP schemes
  /// after a closed authority). Opening angles and pipes separate links only
  /// after an HTTP path has started and outside query or fragment content.
  static UrlExtractionResult extractUrls(String input, {required int maxUrls}) {
    final List<RawUrlSpan> spans = <RawUrlSpan>[];
    final StringBuffer proseBuf = StringBuffer();
    final List<String> proseSegments = <String>[];
    final StringBuffer segBuf = StringBuffer();
    bool exceededCap = false;

    void flushSegment() {
      if (segBuf.isNotEmpty) {
        final String seg = segBuf.toString();
        segBuf.clear();
        if (seg.trim().isNotEmpty) {
          proseSegments.add(seg);
        }
      }
    }

    void appendProsePiece(String piece) {
      for (int k = 0; k < piece.length; k++) {
        final int cu = piece.codeUnitAt(k);
        if (cu == 0x0A ||
            cu == 0x0D ||
            cu == 0x0085 ||
            cu == 0x2028 ||
            cu == 0x2029) {
          flushSegment();
        } else {
          segBuf.writeCharCode(cu);
        }
      }
    }

    int i = 0;
    final int n = input.length;

    while (i < n) {
      final int cu = input.codeUnitAt(i);
      if (_isDelimiterWhitespace(cu)) {
        proseBuf.writeCharCode(cu);
        if (cu == 0x0A || cu == 0x0D) {
          flushSegment();
        } else {
          segBuf.writeCharCode(cu);
        }
        i++;
        continue;
      }

      final int pieceStart = i;
      while (i < n && !_isDelimiterWhitespace(input.codeUnitAt(i))) {
        i++;
      }
      final String rawPiece = input.substring(pieceStart, i);
      final List<_SubTokenSlice> subTokens = _splitClearBoundaries(
        rawPiece,
        pieceStart,
      );

      for (final _SubTokenSlice sub in subTokens) {
        final _TrimmedToken trimmed = _trimSurroundingPunctuation(sub.text);
        if (trimmed.core.isEmpty) {
          proseBuf.write(sub.text);
          appendProsePiece(sub.text);
          continue;
        }

        String candidate = trimmed.core;
        int candidateOffset = sub.offset + trimmed.leadingCount;
        final _LabelSplit? labelSplit = _stripLeadingLabelPrefix(candidate);
        if (labelSplit != null) {
          proseBuf.write(labelSplit.labelPrefix);
          proseBuf.write(' ');
          appendProsePiece(labelSplit.labelPrefix);
          segBuf.write(' ');
          candidate = labelSplit.remainder;
          candidateOffset += labelSplit.labelPrefix.length;
        }

        if (candidate.isNotEmpty && _looksLikeUrlCandidate(candidate)) {
          if (spans.length < maxUrls) {
            spans.add(
              RawUrlSpan(
                rawToken: candidate,
                start: candidateOffset,
                end: candidateOffset + candidate.length,
                hasExplicitScheme: _hasExplicitSchemePrefix(candidate),
              ),
            );
          } else {
            exceededCap = true;
          }
          proseBuf.write(' ');
          flushSegment();
        } else {
          proseBuf.write(sub.text);
          appendProsePiece(sub.text);
        }
      }
    }
    flushSegment();

    return UrlExtractionResult(
      spans: spans,
      proseWithoutUrls: proseBuf.toString(),
      exceededUrlCap: exceededCap,
      proseSegments: proseSegments,
    );
  }

  /// Evaluates a single raw URL candidate offline using a bounded two-pass
  /// pipeline:
  /// - **Pass A (Structural Pre-Scan):** captures Priority 1 spoofing signals
  ///   strictly within authority/scheme boundaries before any parsing error can
  ///   short-circuit.
  /// - **Pass B (Strict Supported Parser):** validates supported HTTP/HTTPS
  ///   domains, ports, IPs, IDNA labels, and PSL ownership; unsupported or
  ///   ambiguous forms fail conservatively to `CAUTION`.
  static AnalyzedUrl analyzeUrl(
    RawUrlSpan span, {
    required PublicSuffixList psl,
    required ConfusablesTable confusables,
    required int maxSingleUrlChars,
  }) {
    final String raw = span.rawToken;
    final _UrlParseState state = _UrlParseState(rawToken: raw);

    final String boundedRaw = raw.length > maxSingleUrlChars
        ? raw.substring(0, maxSingleUrlChars)
        : raw;
    if (raw.length > maxSingleUrlChars) {
      state.isOversized = true;
      state.flags.add('OVERSIZED_URL');
    }

    // === PASS A: Bounded structural spoof inspection (component-scoped) ===
    for (final int rune in boundedRaw.runes) {
      if (ProseNormalizer.isZeroWidthOrBidi(rune)) {
        state.hasZeroWidthOrBidi = true;
      }
      if (_unicodeDotSeparators.contains(rune) ||
          _unicodeSlashSeparators.contains(rune)) {
        state.hasUnicodeSeparator = true;
      }
    }
    if (state.hasZeroWidthOrBidi) {
      state.flags.add('URL_ZERO_WIDTH_OR_BIDI');
    }
    if (state.hasUnicodeSeparator) {
      state.flags.add('UNICODE_URL_SEPARATOR');
    }

    final String inspected = _stripInvisibleChars(boundedRaw);
    String remainder = inspected;
    bool explicitSchemeConsumed = false;

    if (inspected.startsWith('//')) {
      state.scheme = 'scheme-relative';
      state.isMalformedOrUnsupported = true;
      state.flags.add('SCHEME_RELATIVE_URL');
      remainder = inspected.substring(2);
    } else {
      final int colonIdx = inspected.indexOf(':');
      final int slashIdx = _firstIndexOfAny(inspected, const <String>[
        '/',
        '\\',
        '?',
        '#',
      ]);
      if (colonIdx > 0 && (slashIdx == -1 || colonIdx < slashIdx)) {
        final String candidateScheme = inspected
            .substring(0, colonIdx)
            .toLowerCase();
        final String afterColon = inspected.substring(colonIdx + 1);
        final bool looksLikeBareHostPort =
            !span.hasExplicitScheme &&
            !afterColon.startsWith('//') &&
            !afterColon.startsWith(r'\\') &&
            candidateScheme.contains('.') &&
            RegExp(r'^[0-9]{1,5}([/?#]|$)').hasMatch(afterColon);

        if (!looksLikeBareHostPort) {
          state.scheme = candidateScheme;
          remainder = afterColon;
          explicitSchemeConsumed = true;

          if (_executableOrRiskySchemes.contains(state.scheme)) {
            state.isExecutableOrRiskyScheme = true;
            state.isMalformedOrUnsupported = true;
            state.flags.add('EXECUTABLE_OR_RISKY_SCHEME');
            return state.build();
          }

          if (_opaqueUnsupportedSchemes.contains(state.scheme) ||
              (state.scheme != 'http' && state.scheme != 'https')) {
            state.isMalformedOrUnsupported = true;
            state.flags.add('UNSUPPORTED_OR_MALFORMED_SCHEME');
            return state.build();
          }
        }
      }
    }

    if (explicitSchemeConsumed) {
      if (remainder.startsWith('//')) {
        remainder = remainder.substring(2);
      } else if (remainder.startsWith(r'\\') ||
          remainder.startsWith(r'/\') ||
          remainder.startsWith(r'\/')) {
        state.hasBackslashAmbiguity = true;
        state.flags.add('AMBIGUOUS_URL_BACKSLASH');
        remainder = remainder.substring(2);
      } else {
        state.isMalformedOrUnsupported = true;
        state.flags.add('MALFORMED_SCHEME_AUTHORITY');
        if (remainder.startsWith('/')) {
          remainder = remainder.substring(1);
        } else if (remainder.startsWith(r'\')) {
          state.hasBackslashAmbiguity = true;
          state.flags.add('AMBIGUOUS_URL_BACKSLASH');
          remainder = remainder.substring(1);
        }
      }
    }

    // Isolate the authority component strictly before `/`, `?`, `#` so `@` or
    // percent-encoding in the path/query never triggers authority spoofing.
    final int firstForwardSlash = _firstIndexOfAny(remainder, const <String>[
      '/',
      '?',
      '#',
    ]);
    final int firstBackslash = remainder.indexOf(r'\');
    if (firstBackslash != -1 &&
        (firstForwardSlash == -1 || firstBackslash < firstForwardSlash)) {
      state.hasBackslashAmbiguity = true;
      state.flags.add('AMBIGUOUS_URL_BACKSLASH');
      final int atIdx = remainder.indexOf('@');
      if (atIdx != -1 &&
          (firstForwardSlash == -1 || atIdx < firstForwardSlash)) {
        state.hasBackslashAuthoritySpoof = true;
        state.flags.add('BACKSLASH_AUTHORITY_SPOOF');
      }
    }

    final String normalizedSlashes = _replaceUnicodeSlashesAndBackslashes(
      remainder,
    );
    final int pathStart = _firstIndexOfAny(normalizedSlashes, const <String>[
      '/',
      '?',
      '#',
    ]);
    final bool authorityTruncated = state.isOversized && pathStart == -1;
    final String rawAuthority = pathStart == -1
        ? normalizedSlashes
        : normalizedSlashes.substring(0, pathStart);
    state.pathAndQueryLower = pathStart == -1
        ? ''
        : normalizedSlashes.substring(pathStart).toLowerCase();
    if (inspected.toLowerCase().startsWith('www.') &&
        _gluedHttpSchemeInPath.hasMatch(state.pathAndQueryLower)) {
      // Without a separator, the second scheme could be part of the path.
      state.isMalformedOrUnsupported = true;
      state.flags.add('AMBIGUOUS_ADJACENT_URL');
    }

    if (rawAuthority.isEmpty) {
      state.isMalformedOrUnsupported = true;
      state.flags.add('EMPTY_AUTHORITY');
      return state.build();
    }

    String hostPortPart = rawAuthority;
    final int lastAt = rawAuthority.lastIndexOf('@');
    if (lastAt != -1) {
      state.hasUserinfoAtSpoof = true;
      state.flags.add('URL_USERINFO_SPOOF');
      hostPortPart = rawAuthority.substring(lastAt + 1);
    }

    if (authorityTruncated) {
      state.isMalformedOrUnsupported = true;
      state.flags.add('OVERSIZED_AUTHORITY_TRUNCATED');
      return state.build();
    }

    // Split host & port (handling bracketed IPv6).
    String rawHost;
    String? rawPort;
    bool isBracketedIpv6 = false;

    if (hostPortPart.startsWith('[')) {
      final int closeBracket = hostPortPart.indexOf(']');
      if (closeBracket == -1) {
        state.isMalformedOrUnsupported = true;
        state.flags.add('MALFORMED_IPV6_BRACKET');
        return state.build();
      }
      isBracketedIpv6 = true;
      rawHost = hostPortPart.substring(1, closeBracket);
      final String afterBracket = hostPortPart.substring(closeBracket + 1);
      if (afterBracket.startsWith(':')) {
        rawPort = afterBracket.substring(1);
      } else if (afterBracket.isNotEmpty) {
        state.isMalformedOrUnsupported = true;
        state.flags.add('MALFORMED_IPV6_AUTHORITY');
        return state.build();
      }
    } else {
      final int firstColon = hostPortPart.indexOf(':');
      final int lastColon = hostPortPart.lastIndexOf(':');
      if (firstColon != -1) {
        if (firstColon != lastColon) {
          state.isMalformedOrUnsupported = true;
          state.flags.add('MALFORMED_MULTIPLE_COLONS_IN_HOST');
        }
        // Inspect the host prefix before rejecting the malformed port.
        rawHost = hostPortPart.substring(0, firstColon);
        rawPort = hostPortPart.substring(firstColon + 1);
      } else {
        rawHost = hostPortPart;
      }
    }

    if (rawHost.isEmpty) {
      state.isMalformedOrUnsupported = true;
      state.flags.add('EMPTY_HOST');
      return state.build();
    }

    // Inspect host percent-encoding BEFORE port exit so delimiter spoofing
    // (`%2e`, `%2f`, `%40`, `%5c`) survives malformed ports and invalid `%ZZ`.
    String decodedHost = rawHost;
    if (rawHost.contains('%')) {
      state.hasPercentEncodedHost = true;
      state.flags.add('URL_PERCENT_ENCODED_HOST');
      final String rawHostLower = rawHost.toLowerCase();
      if (rawHostLower.contains('%2e') ||
          rawHostLower.contains('%2f') ||
          rawHostLower.contains('%40') ||
          rawHostLower.contains('%5c')) {
        state.hasPercentEncodedHostDelimiterSpoof = true;
      }
      try {
        decodedHost = Uri.decodeComponent(rawHost);
      } on Object {
        state.hasInvalidPercentEncoding = true;
        state.isMalformedOrUnsupported = true;
        state.flags.add('INVALID_PERCENT_ENCODING');
      }
      if (!state.hasInvalidPercentEncoding) {
        for (final int rune in decodedHost.runes) {
          if (ProseNormalizer.isZeroWidthOrBidi(rune)) {
            state.hasZeroWidthOrBidi = true;
            if (!state.flags.contains('URL_ZERO_WIDTH_OR_BIDI')) {
              state.flags.add('URL_ZERO_WIDTH_OR_BIDI');
            }
          }
        }
      }
    }

    // === PASS B: Strict supported HTTP/HTTPS port, host, IDNA & PSL parser ===
    if (rawPort != null) {
      final bool isAsciiDigits = RegExp(r'^[0-9]{1,5}$').hasMatch(rawPort);
      final int? portNum = isAsciiDigits ? int.tryParse(rawPort) : null;
      if (!isAsciiDigits || portNum == null || portNum < 1 || portNum > 65535) {
        state.hasMalformedPort = true;
        state.isMalformedOrUnsupported = true;
        state.flags.add('MALFORMED_PORT');
      } else if ((state.scheme == 'http' && portNum != 80) ||
          (state.scheme == 'https' && portNum != 443)) {
        state.hasNonStandardPort = true;
        state.flags.add('NON_STANDARD_PORT');
      }
    }

    if (state.hasMalformedPort || state.hasInvalidPercentEncoding) {
      return state.build();
    }

    if (_containsForbiddenHostChar(decodedHost) && !isBracketedIpv6) {
      state.isMalformedOrUnsupported = true;
      state.flags.add('FORBIDDEN_HOST_CHAR');
      return state.build();
    }

    final String dotNormalizedHost = _replaceUnicodeDots(decodedHost);

    if (isBracketedIpv6) {
      final bool validV6 = _isValidIpv6Syntax(dotNormalizedHost);
      state.flags.add(validV6 ? 'URL_IPV6_HOST' : 'MALFORMED_IPV6_HOST');
      if (validV6) {
        state.canonicalAsciiHost = '[$dotNormalizedHost]';
        state.unicodeHost = '[$dotNormalizedHost]';
        state.isNumericOrIpHost = true;
      } else {
        state.isMalformedOrUnsupported = true;
      }
      return state.build();
    }

    final _Ipv4Check ipv4Check = _parseWhatwgIpv4(dotNormalizedHost);
    if (ipv4Check.isIp) {
      state.flags.add(
        ipv4Check.isObfuscated ? 'URL_OBFUSCATED_IP_HOST' : 'URL_IPV4_HOST',
      );
      state.canonicalAsciiHost = ipv4Check.canonical;
      state.unicodeHost = ipv4Check.canonical;
      state.isNumericOrIpHost = true;
      return state.build();
    }
    if (ipv4Check.isMalformedNumeric) {
      state.isMalformedOrUnsupported = true;
      state.flags.add('MALFORMED_NUMERIC_IP_HOST');
      return state.build();
    }

    // Bounded IDNA / Punycode label validation.
    final String strippedTrailingDot = dotNormalizedHost.endsWith('.')
        ? dotNormalizedHost.substring(0, dotNormalizedHost.length - 1)
        : dotNormalizedHost;
    final List<String> rawLabels = strippedTrailingDot.split('.');

    if (rawLabels.isEmpty || rawLabels.any((String l) => l.isEmpty)) {
      state.isMalformedOrUnsupported = true;
      state.flags.add('MALFORMED_DOMAIN_LABELS');
      return state.build();
    }

    final List<String> asciiLabels = <String>[];
    final List<String> unicodeLabels = <String>[];
    bool anyNonAsciiHost = false;
    final Set<HostScript> allHostScripts = <HostScript>{};

    for (final String label in rawLabels) {
      final IdnaLabelValidation val = validateIdnaLabel(label);
      if (!val.isSupportedValid ||
          val.asciiLabel == null ||
          val.unicodeLabel == null) {
        state.hasInvalidOrUnsupportedIdna = true;
        state.flags.add(val.errorCode ?? 'UNSUPPORTED_OR_INVALID_IDNA');
        asciiLabels.add(label.toLowerCase());
        unicodeLabels.add(label.toLowerCase());
        continue;
      }

      asciiLabels.add(val.asciiLabel!);
      unicodeLabels.add(val.unicodeLabel!);

      final ScriptAnalysis scriptInfo = confusables.analyzeLabel(
        val.unicodeLabel!,
      );
      if (scriptInfo.hasNonAscii) {
        anyNonAsciiHost = true;
      }
      if (scriptInfo.hasDisallowedMixedScripts) {
        state.hasMixedScriptLabels = true;
        state.flags.add('URL_MIXED_SCRIPT_LABEL');
      }
      if (scriptInfo.hasConfusableCharacters) {
        state.hasNonAsciiConfusables = true;
      }
      allHostScripts.addAll(scriptInfo.scripts);
    }

    final String canonicalAsciiHost = asciiLabels.join('.');
    final String unicodeHost = unicodeLabels.join('.');
    state.canonicalAsciiHost = canonicalAsciiHost;
    state.unicodeHost = unicodeHost;

    if (canonicalAsciiHost.length > 253) {
      state.hasInvalidOrUnsupportedIdna = true;
      state.flags.add('IDNA_DOMAIN_TOO_LONG');
    }

    if (rawLabels.length < 2) {
      state.isMalformedOrUnsupported = true;
      state.flags.add('SINGLE_LABEL_HOST');
      return state.build();
    }

    final PslResult? pslRes = psl.parseHost(canonicalAsciiHost);
    state.registrableDomain = pslRes?.registrableDomain;
    state.subdomain = pslRes?.subdomain;
    if (pslRes == null || pslRes.registrableDomain == null) {
      state.isMalformedOrUnsupported = true;
    }

    if (pslRes != null && pslRes.registrableDomain != null) {
      final int suffixCount = pslRes.publicSuffix.split('.').length;
      if (unicodeLabels.length > suffixCount) {
        final List<String> nonSuffixUnicodeLabels = unicodeLabels.sublist(
          0,
          unicodeLabels.length - suffixCount,
        );
        final Set<HostScript> nonSuffixScripts = <HostScript>{};
        for (final String lbl in nonSuffixUnicodeLabels) {
          nonSuffixScripts.addAll(confusables.analyzeLabel(lbl).scripts);
        }
        if (nonSuffixScripts.contains(HostScript.cyrillic) &&
            nonSuffixScripts.length > 1) {
          state.hasMixedScriptLabels = true;
          state.flags.add('URL_MIXED_SCRIPT_ACROSS_LABELS');
        }
      }
    }

    state.isSingleScriptUnknownIdn =
        anyNonAsciiHost &&
        !state.hasInvalidOrUnsupportedIdna &&
        !state.hasMixedScriptLabels &&
        allHostScripts.every(
          (HostScript s) => s == HostScript.greek || s == HostScript.latin,
        );

    return state.build();
  }

  /// Bounded IDNA / Punycode label validator using `punycoder` + `unorm_dart`.
  static IdnaLabelValidation validateIdnaLabel(String rawLabel) {
    if (rawLabel.isEmpty) {
      return const IdnaLabelValidation(
        isSupportedValid: false,
        asciiLabel: null,
        unicodeLabel: null,
        errorCode: 'IDNA_EMPTY_LABEL',
      );
    }

    final String lower = rawLabel.toLowerCase();
    final bool isAscii = lower.codeUnits.every((int c) => c <= 0x7F);

    if (isAscii) {
      if (lower.startsWith('xn--')) {
        final String encoded = lower.substring(4);
        if (encoded.isEmpty) {
          return const IdnaLabelValidation(
            isSupportedValid: false,
            asciiLabel: null,
            unicodeLabel: null,
            errorCode: 'IDNA_INVALID_PUNYCODE',
          );
        }
        final String decoded;
        try {
          decoded = _punycode.decode(encoded);
        } on Object {
          return const IdnaLabelValidation(
            isSupportedValid: false,
            asciiLabel: null,
            unicodeLabel: null,
            errorCode: 'IDNA_INVALID_PUNYCODE',
          );
        }
        final bool decodedIsAscii = decoded.codeUnits.every(
          (int c) => c <= 0x7F,
        );
        if (decoded.isEmpty ||
            decodedIsAscii ||
            decoded != unorm.nfc(decoded) ||
            decoded != decoded.toLowerCase() ||
            decoded.startsWith('-') ||
            decoded.endsWith('-') ||
            (decoded.length >= 4 && decoded.substring(2, 4) == '--')) {
          return const IdnaLabelValidation(
            isSupportedValid: false,
            asciiLabel: null,
            unicodeLabel: null,
            errorCode: 'IDNA_INVALID_PUNYCODE',
          );
        }
        if (ConfusablesTable.isCombiningMark(decoded.runes.first)) {
          return const IdnaLabelValidation(
            isSupportedValid: false,
            asciiLabel: null,
            unicodeLabel: null,
            errorCode: 'IDNA_LEADING_COMBINING_MARK',
          );
        }
        if (!_areValidatedIdnaRunes(decoded)) {
          return const IdnaLabelValidation(
            isSupportedValid: false,
            asciiLabel: null,
            unicodeLabel: null,
            errorCode: 'IDNA_UNSUPPORTED_OR_DISALLOWED_CHAR',
          );
        }
        final String reEncoded = 'xn--${_punycode.encode(decoded)}';
        if (reEncoded != lower || reEncoded.length > 63) {
          return const IdnaLabelValidation(
            isSupportedValid: false,
            asciiLabel: null,
            unicodeLabel: null,
            errorCode: 'IDNA_INVALID_PUNYCODE',
          );
        }
        return IdnaLabelValidation(
          isSupportedValid: true,
          asciiLabel: lower,
          unicodeLabel: decoded,
          errorCode: null,
        );
      }

      if (lower.length > 63) {
        return const IdnaLabelValidation(
          isSupportedValid: false,
          asciiLabel: null,
          unicodeLabel: null,
          errorCode: 'IDNA_LABEL_TOO_LONG',
        );
      }
      if (lower.startsWith('-') || lower.endsWith('-')) {
        return const IdnaLabelValidation(
          isSupportedValid: false,
          asciiLabel: null,
          unicodeLabel: null,
          errorCode: 'IDNA_INVALID_HYPHEN_EDGE',
        );
      }
      if (lower.length >= 4 && lower.substring(2, 4) == '--') {
        return const IdnaLabelValidation(
          isSupportedValid: false,
          asciiLabel: null,
          unicodeLabel: null,
          errorCode: 'IDNA_INVALID_HYPHEN_34',
        );
      }
      if (!RegExp(r'^[a-z0-9-]+$').hasMatch(lower)) {
        return const IdnaLabelValidation(
          isSupportedValid: false,
          asciiLabel: null,
          unicodeLabel: null,
          errorCode: 'IDNA_DISALLOWED_ASCII_CHAR',
        );
      }
      return IdnaLabelValidation(
        isSupportedValid: true,
        asciiLabel: lower,
        unicodeLabel: lower,
        errorCode: null,
      );
    }

    final String normalized = unorm.nfc(lower);
    if (normalized.isEmpty) {
      return const IdnaLabelValidation(
        isSupportedValid: false,
        asciiLabel: null,
        unicodeLabel: null,
        errorCode: 'IDNA_EMPTY_LABEL',
      );
    }
    if (ConfusablesTable.isCombiningMark(normalized.runes.first)) {
      return const IdnaLabelValidation(
        isSupportedValid: false,
        asciiLabel: null,
        unicodeLabel: null,
        errorCode: 'IDNA_LEADING_COMBINING_MARK',
      );
    }
    if (normalized.startsWith('-') || normalized.endsWith('-')) {
      return const IdnaLabelValidation(
        isSupportedValid: false,
        asciiLabel: null,
        unicodeLabel: null,
        errorCode: 'IDNA_INVALID_HYPHEN_EDGE',
      );
    }
    if (normalized.length >= 4 && normalized.substring(2, 4) == '--') {
      return const IdnaLabelValidation(
        isSupportedValid: false,
        asciiLabel: null,
        unicodeLabel: null,
        errorCode: 'IDNA_INVALID_HYPHEN_34',
      );
    }
    if (!_areValidatedIdnaRunes(normalized)) {
      return const IdnaLabelValidation(
        isSupportedValid: false,
        asciiLabel: null,
        unicodeLabel: null,
        errorCode: 'IDNA_UNSUPPORTED_OR_DISALLOWED_CHAR',
      );
    }

    final String aLabel;
    try {
      aLabel = 'xn--${_punycode.encode(normalized)}';
    } on Object {
      return const IdnaLabelValidation(
        isSupportedValid: false,
        asciiLabel: null,
        unicodeLabel: null,
        errorCode: 'IDNA_PUNYCODE_ENCODE_FAILED',
      );
    }
    if (aLabel.length > 63) {
      return const IdnaLabelValidation(
        isSupportedValid: false,
        asciiLabel: null,
        unicodeLabel: null,
        errorCode: 'IDNA_LABEL_TOO_LONG',
      );
    }

    return IdnaLabelValidation(
      isSupportedValid: true,
      asciiLabel: aLabel,
      unicodeLabel: normalized,
      errorCode: null,
    );
  }

  static bool _areValidatedIdnaRunes(String label) {
    for (final int rune in label.runes) {
      if ((rune >= 0x30 && rune <= 0x39) ||
          rune == 0x2D ||
          (rune >= 0x61 && rune <= 0x7A)) {
        continue;
      }
      if (!ConfusablesTable.isValidatedIdnaLowercaseLetter(rune)) {
        return false;
      }
    }
    return true;
  }

  static List<_SubTokenSlice> _splitClearBoundaries(
    String piece,
    int baseOffset,
  ) {
    final List<int> wrapperSplits = <int>[0];
    for (int i = 0; i < piece.length - 1; i++) {
      final int c = piece.codeUnitAt(i);
      final int next = piece.codeUnitAt(i + 1);
      if ((c == 0x3E && next == 0x3C) || // ><
          (c == 0x00BB && next == 0x00AB) || // »«
          (c == 0x29 && next == 0x28)) {
        // )(
        wrapperSplits.add(i + 1);
      }
    }

    final List<_SubTokenSlice> out = <_SubTokenSlice>[];
    for (int k = 0; k < wrapperSplits.length; k++) {
      final int start = wrapperSplits[k];
      final int end = k + 1 < wrapperSplits.length
          ? wrapperSplits[k + 1]
          : piece.length;
      if (end <= start) continue;

      final String segment = piece.substring(start, end);
      final int segOffset = baseOffset + start;
      final String trimmedLower = _stripInvisibleChars(
        _trimSurroundingPunctuation(segment).core,
      ).toLowerCase();

      // Never split opaque/risky schemes or ambiguous open authorities.
      if (_startsWithOpaqueOrRiskyScheme(trimmedLower)) {
        out.add(_SubTokenSlice(text: segment, offset: segOffset));
        continue;
      }

      final String firstUrl =
          _stripLeadingLabelPrefix(trimmedLower)?.remainder ?? trimmedLower;
      final bool startsWithBareWww = firstUrl.startsWith('www.');
      final bool startsWithSupportedUrl =
          startsWithBareWww ||
          firstUrl.startsWith('http://') ||
          firstUrl.startsWith('https://');
      int urlStart = 0;
      for (final RegExpMatch match in _adjacentHttpSchemeRegex.allMatches(
        segment,
      )) {
        final String beforeLower = _stripInvisibleChars(
          segment.substring(urlStart, match.start),
        ).toLowerCase();
        final String separator = segment[match.start];
        final bool isAngleOrPipe = separator == '<' || separator == '|';
        // For an angle or pipe, keep the bare URL's original component boundaries.
        final int sep = isAngleOrPipe && startsWithBareWww && urlStart == 0
            ? -1
            : beforeLower.indexOf('://');
        final String afterScheme = sep == -1
            ? beforeLower
            : beforeLower.substring(sep + 3);
        if (_firstIndexOfAny(afterScheme, const <String>['/', '?', '#']) ==
            -1) {
          continue;
        }
        if (isAngleOrPipe &&
            (!startsWithSupportedUrl ||
                afterScheme.contains('?') ||
                afterScheme.contains('#'))) {
          continue;
        }
        out.add(
          _SubTokenSlice(
            text: segment.substring(urlStart, match.start),
            offset: segOffset + urlStart,
          ),
        );
        urlStart = match.end;
      }
      out.add(
        _SubTokenSlice(
          text: segment.substring(urlStart),
          offset: segOffset + urlStart,
        ),
      );
    }
    return out;
  }

  static bool _startsWithOpaqueOrRiskyScheme(String lower) {
    return _executableOrRiskySchemes.any(
          (String s) => lower.startsWith('$s:'),
        ) ||
        _opaqueUnsupportedSchemes.any((String s) => lower.startsWith('$s:'));
  }

  static _LabelSplit? _stripLeadingLabelPrefix(String token) {
    final String lower = _stripInvisibleChars(token).toLowerCase();
    if (lower.startsWith('//') ||
        lower.startsWith('http:') ||
        lower.startsWith('https:') ||
        _startsWithOpaqueOrRiskyScheme(lower)) {
      return null;
    }
    final RegExpMatch? match = _leadingLabelPrefixRegex.firstMatch(token);
    if (match == null) {
      return null;
    }
    final String prefix = match.group(1)!;
    final String remainder = token.substring(prefix.length);
    if (remainder.isEmpty) {
      return null;
    }
    return _LabelSplit(labelPrefix: prefix, remainder: remainder);
  }

  static bool _isDelimiterWhitespace(int codeUnit) {
    return codeUnit == 0x20 ||
        codeUnit == 0x09 ||
        codeUnit == 0x0A ||
        codeUnit == 0x0D ||
        codeUnit == 0x00A0;
  }

  static _TrimmedToken _trimSurroundingPunctuation(String token) {
    int start = 0;
    int end = token.length;
    while (start < end && _isLeadingWrapper(token.codeUnitAt(start))) {
      start++;
    }
    while (end > start && _isTrailingWrapper(token.codeUnitAt(end - 1))) {
      end--;
    }
    return _TrimmedToken(
      core: token.substring(start, end),
      leadingCount: start,
    );
  }

  static bool _isLeadingWrapper(int c) {
    return c == 0x28 || // (
        c == 0x3C || // <
        c == 0x22 || // "
        c == 0x27 || // '
        c == 0x00AB; // «
  }

  static bool _isTrailingWrapper(int c) {
    return c == 0x29 || // )
        c == 0x3E || // >
        c == 0x22 || // "
        c == 0x27 || // '
        c == 0x2C || // ,
        c == 0x3B || // ;
        c == 0x2E || // .
        c == 0x21 || // !
        c == 0x3F || // ?
        c == 0x00BB; // »
  }

  static bool _hasExplicitSchemePrefix(String token) {
    final String lower = _stripInvisibleChars(token).toLowerCase();
    return lower.contains('://') ||
        lower.contains(r':\\') ||
        lower.contains(r':/\') ||
        lower.contains(r':\/') ||
        RegExp(r'^(?:https?|mailto|tel|sms|ftp|sftp):[^\s]+').hasMatch(lower) ||
        _executableOrRiskySchemes.any((String s) => lower.startsWith('$s:'));
  }

  static bool _looksLikeUrlCandidate(String token) {
    if (_hasExplicitSchemePrefix(token)) {
      return true;
    }
    final String clean = _stripInvisibleChars(token);
    final String lower = clean.toLowerCase();

    if (lower.startsWith('//') &&
        lower.length >= 4 &&
        !lower.startsWith('///')) {
      final String hostZone = lower
          .substring(2)
          .split(RegExp(r'[/?#\\]'))
          .first;
      if (hostZone.contains('.') ||
          hostZone.contains('@') ||
          hostZone.contains(':') ||
          hostZone.startsWith('[')) {
        return true;
      }
    }

    // Ordinary email addresses (`user@example.com` without scheme or path)
    // remain prose and are NOT classified as URLs.
    if (lower.contains('@') &&
        !lower.contains('/') &&
        !lower.contains(r'\') &&
        !lower.contains(':')) {
      return false;
    }
    final bool hasUnicodeSep = clean.runes.any(
      (int r) =>
          _unicodeDotSeparators.contains(r) ||
          _unicodeSlashSeparators.contains(r),
    );
    if (hasUnicodeSep && clean.length >= 4) {
      return true;
    }
    final String hostCandidate = lower
        .split(RegExp(r'[/?#\\]'))
        .first
        .split(':')
        .first;
    final List<String> parts = hostCandidate.split('.');
    if (parts.length < 2) {
      return false;
    }
    final String tld = parts.last;
    if (tld.length < 2 || RegExp(r'^\d+$').hasMatch(tld)) {
      return parts.length == 4 &&
          parts.every((String p) => RegExp(r'^\d{1,3}$').hasMatch(p));
    }
    final bool validTld =
        RegExp(r'^[a-z]{2,24}$').hasMatch(tld) ||
        tld.startsWith('xn--') ||
        tld.runes.every((int r) => r >= 0x0370 && r <= 0x03FF);
    return validTld && parts.every((String p) => p.isNotEmpty);
  }

  static String _stripInvisibleChars(String input) {
    final StringBuffer sb = StringBuffer();
    for (final int rune in input.runes) {
      if (!ProseNormalizer.isZeroWidthOrBidi(rune)) {
        sb.writeCharCode(rune);
      }
    }
    return sb.toString();
  }

  static int _firstIndexOfAny(String input, List<String> needles) {
    int best = -1;
    for (final String needle in needles) {
      final int idx = input.indexOf(needle);
      if (idx != -1 && (best == -1 || idx < best)) {
        best = idx;
      }
    }
    return best;
  }

  static String _replaceUnicodeSlashesAndBackslashes(String input) {
    final StringBuffer sb = StringBuffer();
    for (final int rune in input.runes) {
      if (rune == 0x5C || _unicodeSlashSeparators.contains(rune)) {
        sb.write('/');
      } else {
        sb.writeCharCode(rune);
      }
    }
    return sb.toString();
  }

  static String _replaceUnicodeDots(String input) {
    final StringBuffer sb = StringBuffer();
    for (final int rune in input.runes) {
      if (_unicodeDotSeparators.contains(rune)) {
        sb.write('.');
      } else {
        sb.writeCharCode(rune);
      }
    }
    return sb.toString();
  }

  static bool _containsForbiddenHostChar(String host) {
    for (final int c in host.codeUnits) {
      if (c <= 0x20 ||
          c == 0x22 ||
          c == 0x23 ||
          c == 0x2F ||
          c == 0x3A ||
          c == 0x3C ||
          c == 0x3E ||
          c == 0x3F ||
          c == 0x40 ||
          c == 0x5B ||
          c == 0x5C ||
          c == 0x5D ||
          c == 0x5E ||
          c == 0x7C) {
        return true;
      }
    }
    return false;
  }

  static bool _isValidIpv6Syntax(String host) {
    if (!host.contains(':')) {
      return false;
    }
    try {
      Uri.parseIPv6Address(host);
      return true;
    } on Object {
      return false;
    }
  }

  /// Numeric IPv4 detector (dotted decimal, single integer, hex, octal, and
  /// 2/3-part shorthand IPv4 literals).
  static _Ipv4Check _parseWhatwgIpv4(String host) {
    final List<String> parts = host.split('.');
    if (parts.isNotEmpty && parts.last.isEmpty) {
      parts.removeLast();
    }
    if (parts.isEmpty || parts.length > 4) {
      return const _Ipv4Check.notIp();
    }

    if (!_looksNumericIpv4Part(parts.last)) {
      return const _Ipv4Check.notIp();
    }

    final List<int> numbers = <int>[];
    bool obfuscated = parts.length != 4;

    for (final String part in parts) {
      final _ParsedIpv4Number? parsed = _parseIpv4Part(part);
      if (parsed == null) {
        return const _Ipv4Check.malformedNumeric();
      }
      if (parsed.nonDecimal) {
        obfuscated = true;
      }
      numbers.add(parsed.value);
    }

    for (int i = 0; i < numbers.length - 1; i++) {
      if (numbers[i] > 255) {
        return const _Ipv4Check.malformedNumeric();
      }
    }
    final int lastLimit = 1 << (8 * (5 - numbers.length));
    if (numbers.last >= lastLimit) {
      return const _Ipv4Check.malformedNumeric();
    }

    int ipv4 = numbers.last;
    for (int i = 0; i < numbers.length - 1; i++) {
      ipv4 += numbers[i] << (8 * (3 - i));
    }

    final int a = (ipv4 >> 24) & 0xFF;
    final int b = (ipv4 >> 16) & 0xFF;
    final int c = (ipv4 >> 8) & 0xFF;
    final int d = ipv4 & 0xFF;

    return _Ipv4Check(
      isIp: true,
      isObfuscated: obfuscated,
      isMalformedNumeric: false,
      canonical: '$a.$b.$c.$d',
    );
  }

  static bool _looksNumericIpv4Part(String part) {
    if (part.isEmpty) return false;
    final String lower = part.toLowerCase();
    if (lower.startsWith('0x')) {
      return RegExp(r'^0x[0-9a-f]*$').hasMatch(lower);
    }
    return RegExp(r'^[0-9]+$').hasMatch(lower);
  }

  static _ParsedIpv4Number? _parseIpv4Part(String part) {
    if (part.isEmpty) return null;
    final String lower = part.toLowerCase();
    if (lower.startsWith('0x')) {
      if (lower.length == 2) return const _ParsedIpv4Number(0, true);
      final int? v = int.tryParse(lower.substring(2), radix: 16);
      if (v == null || v < 0) return null;
      return _ParsedIpv4Number(v, true);
    }
    if (lower.startsWith('0') && lower.length > 1) {
      if (!RegExp(r'^0[0-7]+$').hasMatch(lower)) {
        return null;
      }
      final int? v = int.tryParse(lower, radix: 8);
      if (v == null || v < 0) return null;
      return _ParsedIpv4Number(v, true);
    }
    if (!RegExp(r'^[0-9]+$').hasMatch(lower)) {
      return null;
    }
    final int? v = int.tryParse(lower, radix: 10);
    if (v == null || v < 0) return null;
    return _ParsedIpv4Number(v, false);
  }
}

class _UrlParseState {
  _UrlParseState({required this.rawToken});

  final String rawToken;
  String scheme = 'https';
  String? canonicalAsciiHost;
  String? unicodeHost;
  String? registrableDomain;
  String? subdomain;
  String pathAndQueryLower = '';

  bool isMalformedOrUnsupported = false;
  bool isExecutableOrRiskyScheme = false;
  bool hasUserinfoAtSpoof = false;
  bool hasBackslashAmbiguity = false;
  bool hasBackslashAuthoritySpoof = false;
  bool hasUnicodeSeparator = false;
  bool hasPercentEncodedHost = false;
  bool hasPercentEncodedHostDelimiterSpoof = false;
  bool hasInvalidPercentEncoding = false;
  bool hasZeroWidthOrBidi = false;
  bool isNumericOrIpHost = false;
  bool hasMalformedPort = false;
  bool hasNonStandardPort = false;
  bool hasInvalidOrUnsupportedIdna = false;
  bool hasMixedScriptLabels = false;
  bool hasNonAsciiConfusables = false;
  bool isSingleScriptUnknownIdn = false;
  bool isOversized = false;
  final List<String> flags = <String>[];

  AnalyzedUrl build() {
    return AnalyzedUrl(
      rawToken: rawToken,
      scheme: scheme,
      canonicalAsciiHost: canonicalAsciiHost,
      unicodeHost: unicodeHost,
      registrableDomain: registrableDomain,
      subdomain: subdomain,
      pathAndQueryLower: pathAndQueryLower,
      isMalformedOrUnsupported: isMalformedOrUnsupported,
      isExecutableOrRiskyScheme: isExecutableOrRiskyScheme,
      hasUserinfoAtSpoof: hasUserinfoAtSpoof,
      hasBackslashAmbiguity: hasBackslashAmbiguity,
      hasBackslashAuthoritySpoof: hasBackslashAuthoritySpoof,
      hasUnicodeSeparator: hasUnicodeSeparator,
      hasPercentEncodedHost: hasPercentEncodedHost,
      hasPercentEncodedHostDelimiterSpoof: hasPercentEncodedHostDelimiterSpoof,
      hasInvalidPercentEncoding: hasInvalidPercentEncoding,
      hasZeroWidthOrBidi: hasZeroWidthOrBidi,
      isNumericOrIpHost: isNumericOrIpHost,
      hasMalformedPort: hasMalformedPort,
      hasNonStandardPort: hasNonStandardPort,
      hasInvalidOrUnsupportedIdna: hasInvalidOrUnsupportedIdna,
      hasMixedScriptLabels: hasMixedScriptLabels,
      hasNonAsciiConfusables: hasNonAsciiConfusables,
      isSingleScriptUnknownIdn: isSingleScriptUnknownIdn,
      isOversized: isOversized,
      structuralFlags: flags,
    );
  }
}

class _SubTokenSlice {
  const _SubTokenSlice({required this.text, required this.offset});
  final String text;
  final int offset;
}

class _LabelSplit {
  const _LabelSplit({required this.labelPrefix, required this.remainder});
  final String labelPrefix;
  final String remainder;
}

class _TrimmedToken {
  const _TrimmedToken({required this.core, required this.leadingCount});
  final String core;
  final int leadingCount;
}

class _ParsedIpv4Number {
  const _ParsedIpv4Number(this.value, this.nonDecimal);
  final int value;
  final bool nonDecimal;
}

class _Ipv4Check {
  const _Ipv4Check({
    required this.isIp,
    required this.isObfuscated,
    required this.isMalformedNumeric,
    required this.canonical,
  });

  const _Ipv4Check.notIp()
    : isIp = false,
      isObfuscated = false,
      isMalformedNumeric = false,
      canonical = null;

  const _Ipv4Check.malformedNumeric()
    : isIp = false,
      isObfuscated = false,
      isMalformedNumeric = true,
      canonical = null;

  final bool isIp;
  final bool isObfuscated;
  final bool isMalformedNumeric;
  final String? canonical;
}
