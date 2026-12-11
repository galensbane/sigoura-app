import 'package:flutter/foundation.dart';
import 'package:sigoura_engine/sigoura_engine.dart';

/// Bounded input limits (UTF-16 units).
const int kSenderFieldMaxUnits = 512;
const int kSenderLocalPartMaxUnits = 64;
const int kSenderDomainMaxUnits = 253;
const int kSenderLabelMaxUnits = 63;

const String kSenderSyntheticUrlPrefix = 'https://';
const String kSenderSyntheticUrlSuffix = '/';

enum SenderParseStatus {
  /// Empty or ASCII-whitespace-only field: equivalent to no sender.
  empty,

  /// One supported address with a validated domain and synthetic URL.
  valid,

  /// Unsupported or malformed form (`CAUTION`, no engine run).
  unsupported,

  /// A field, local-part, domain or label limit was exceeded (`CAUTION`, no
  /// engine run, never truncated).
  overLimit,
}

/// Transient, in-memory parse of the optional sender field.
///
/// Holds user-derived content only for the duration of one check. It is never
/// serialized, logged, placed in evidence parameters or shown in results.
@immutable
class ParsedSender {
  const ParsedSender._({
    required this.status,
    this.displayName,
    this.localPart,
    this.domain,
    this.syntheticUrl,
    this.registrableDomain,
    this.hasConflictingDisplayAddress = false,
  });

  const ParsedSender.empty() : this._(status: SenderParseStatus.empty);
  const ParsedSender.unsupported()
    : this._(status: SenderParseStatus.unsupported);
  const ParsedSender.overLimit() : this._(status: SenderParseStatus.overLimit);

  final SenderParseStatus status;
  final String? displayName;
  final String? localPart;
  final String? domain;

  /// Exactly `https://<validated-domain>/`; internal engine input only. Never
  /// opened, resolved, transmitted or shown.
  final String? syntheticUrl;

  /// Canonical lowercase ASCII registrable domain (IDNA A-labels, Unicode dots
  /// mapped) used only for own-organization comparison. Null when the domain
  /// contains zero-width or bidi characters, so such input is never treated as
  /// an organization's own domain. Never used for documented-domain lookup.
  final String? registrableDomain;

  /// The display name contains an address-like `@` that is not the address.
  final bool hasConflictingDisplayAddress;

  bool get isValid => status == SenderParseStatus.valid;
  bool get isPresent => status != SenderParseStatus.empty;
}

enum _DomainCheck { ok, unsupported, overLimit }

/// Strict bounded parser for the four accepted address forms:
/// `local@domain`, `<local@domain>`, `Name <local@domain>` and
/// `"Name" <local@domain>`. It is deliberately not a general email parser.
abstract final class SenderAddressParser {
  static const Set<int> _unicodeDots = <int>{0x3002, 0xFF0E, 0xFF61};

  /// Characters whose compatibility-normalized form must not appear inside a
  /// validated domain (URL delimiters plus angle brackets).
  static const String _delimiters = '/\\?#@:%[]<>';

  static final RegExp _localPartDotAtom = RegExp(
    r"^[A-Za-z0-9!#$%&'*+/=?^_`{|}~-]+(?:\.[A-Za-z0-9!#$%&'*+/=?^_`{|}~-]+)*$",
  );
  static final RegExp _unicodeLetterMarkDigit = RegExp(
    r'^[\p{L}\p{M}\p{Nd}]$',
    unicode: true,
  );

  static bool _isAsciiWhitespace(int unit) =>
      unit == 0x20 || (unit >= 0x09 && unit <= 0x0D);

  static bool _isControl(int unit) =>
      unit < 0x20 || (unit >= 0x7F && unit <= 0x9F);

  /// Invisible format characters that must never sit at the field edges.
  static bool _isInvisible(int rune) =>
      ProseNormalizer.isZeroWidthOrBidi(rune) ||
      rune == 0x2060 ||
      rune == 0x061C ||
      (rune >= 0x2061 && rune <= 0x2064) ||
      rune == 0x180E;

  static String _trimAsciiWhitespace(String input) {
    int start = 0;
    int end = input.length;
    while (start < end && _isAsciiWhitespace(input.codeUnitAt(start))) {
      start++;
    }
    while (end > start && _isAsciiWhitespace(input.codeUnitAt(end - 1))) {
      end--;
    }
    return input.substring(start, end);
  }

  /// Parses [rawField]. [psl] is the already verified engine PSL; without it
  /// the domain cannot be validated and the input is unsupported.
  static ParsedSender parse(String rawField, {required PublicSuffixList? psl}) {
    final String trimmed = _trimAsciiWhitespace(rawField);
    if (trimmed.isEmpty) {
      return const ParsedSender.empty();
    }
    if (rawField.length > kSenderFieldMaxUnits) {
      return const ParsedSender.overLimit();
    }
    if (_isInvisible(trimmed.runes.first) || _isInvisible(trimmed.runes.last)) {
      return const ParsedSender.unsupported();
    }
    for (int i = 0; i < trimmed.length; i++) {
      final int unit = trimmed.codeUnitAt(i);
      // Newlines, header folding, tabs and other control characters.
      if (_isControl(unit)) {
        return const ParsedSender.unsupported();
      }
    }
    final String lower = trimmed.toLowerCase();
    if (lower.startsWith('mailto:') || trimmed.contains('=?')) {
      return const ParsedSender.unsupported();
    }

    String? displayName;
    final String address;

    if (trimmed.endsWith('>')) {
      final String angle;
      if (trimmed.startsWith('"')) {
        final int closing = trimmed.indexOf('"', 1);
        if (closing < 0) {
          return const ParsedSender.unsupported();
        }
        final String quoted = trimmed.substring(1, closing);
        if (quoted.contains('\\')) {
          return const ParsedSender.unsupported();
        }
        displayName = quoted;
        angle = trimmed.substring(closing + 1).trimLeft();
      } else if (trimmed.startsWith('<')) {
        angle = trimmed;
      } else {
        final int open = trimmed.indexOf('<');
        if (open <= 0) {
          return const ParsedSender.unsupported();
        }
        final String name = trimmed.substring(0, open).trimRight();
        if (name.isEmpty || _containsAny(name, '"<>(),;:\\[]')) {
          return const ParsedSender.unsupported();
        }
        displayName = name;
        angle = trimmed.substring(open);
      }
      if (!angle.startsWith('<') || !angle.endsWith('>') || angle.length < 3) {
        return const ParsedSender.unsupported();
      }
      address = angle.substring(1, angle.length - 1);
      if (_containsAny(address, '<>"')) {
        return const ParsedSender.unsupported();
      }
    } else {
      if (_containsAny(trimmed, '<>"(),;')) {
        return const ParsedSender.unsupported();
      }
      address = trimmed;
    }

    for (int i = 0; i < address.length; i++) {
      if (_isAsciiWhitespace(address.codeUnitAt(i))) {
        return const ParsedSender.unsupported();
      }
    }
    if (displayName != null) {
      for (final int rune in displayName.runes) {
        if (_isInvisible(rune)) {
          return const ParsedSender.unsupported();
        }
      }
    }

    final int at = address.indexOf('@');
    if (at < 0 || address.indexOf('@', at + 1) >= 0) {
      return const ParsedSender.unsupported();
    }
    final String localPart = address.substring(0, at);
    final String domain = address.substring(at + 1);

    if (localPart.isEmpty) {
      return const ParsedSender.unsupported();
    }
    if (localPart.length > kSenderLocalPartMaxUnits) {
      return const ParsedSender.overLimit();
    }
    if (!_localPartDotAtom.hasMatch(localPart)) {
      // Quoted, non-ASCII or otherwise unsupported local parts.
      return const ParsedSender.unsupported();
    }

    final ({_DomainCheck check, String? registrable}) domainCheck =
        _validateDomain(domain, psl: psl);
    switch (domainCheck.check) {
      case _DomainCheck.unsupported:
        return const ParsedSender.unsupported();
      case _DomainCheck.overLimit:
        return const ParsedSender.overLimit();
      case _DomainCheck.ok:
        break;
    }

    final String? syntheticUrl = buildVerifiedSyntheticUrl(domain);
    if (syntheticUrl == null) {
      return const ParsedSender.unsupported();
    }

    final bool conflicting =
        displayName != null &&
        displayName.contains('@') &&
        displayName.trim().toLowerCase() != address.toLowerCase();

    return ParsedSender._(
      status: SenderParseStatus.valid,
      displayName: displayName,
      localPart: localPart,
      domain: domain,
      syntheticUrl: syntheticUrl,
      registrableDomain: domainCheck.registrable,
      hasConflictingDisplayAddress: conflicting,
    );
  }

  static bool _containsAny(String haystack, String characters) {
    for (int i = 0; i < characters.length; i++) {
      if (haystack.contains(characters[i])) {
        return true;
      }
    }
    return false;
  }

  /// Validates [domain] against the allowlist, compatibility-delimiter,
  /// label, IP-literal and public-suffix rules. Exposed for tests.
  @visibleForTesting
  static bool isValidDomainForTesting(String domain, {PublicSuffixList? psl}) =>
      _validateDomain(domain, psl: psl).check == _DomainCheck.ok;

  static const ({_DomainCheck check, String? registrable}) _unsupported = (
    check: _DomainCheck.unsupported,
    registrable: null,
  );

  /// WHATWG "ends in a number": decimal or `0x` hexadecimal final label.
  static final RegExp _numericFinalLabel = RegExp(r'^(?:0x[0-9a-f]*|[0-9]+)$');

  static ({_DomainCheck check, String? registrable}) _validateDomain(
    String domain, {
    required PublicSuffixList? psl,
  }) {
    final _DomainCheck syntax = _validateDomainSyntax(domain);
    if (syntax != _DomainCheck.ok) {
      return (check: syntax, registrable: null);
    }
    if (psl == null) {
      return _unsupported;
    }

    // Mirror the engine's own host preparation (zero-width/bidi stripped,
    // Unicode dots mapped) only to validate. The synthetic URL keeps the
    // original spelling so the engine's spoofing checks still see it.
    bool hasHiddenChars = false;
    final StringBuffer prepared = StringBuffer();
    for (final int rune in domain.runes) {
      if (ProseNormalizer.isZeroWidthOrBidi(rune)) {
        hasHiddenChars = true;
      } else if (_unicodeDots.contains(rune)) {
        prepared.write('.');
      } else {
        prepared.writeCharCode(rune);
      }
    }
    final List<String> labels = prepared.toString().toLowerCase().split('.');
    if (labels.length < 2 || labels.any((String l) => l.isEmpty)) {
      return _unsupported;
    }
    if (_numericFinalLabel.hasMatch(labels.last)) {
      return _unsupported; // Decimal, hexadecimal and shorthand IPv4 forms.
    }

    // The frozen engine's public IDNA label validator (no second validator).
    final List<String> asciiLabels = <String>[];
    for (final String label in labels) {
      final IdnaLabelValidation idna = UrlAnalyzer.validateIdnaLabel(label);
      if (!idna.isSupportedValid || idna.asciiLabel == null) {
        return _unsupported;
      }
      asciiLabels.add(idna.asciiLabel!);
    }
    final String canonical = asciiLabels.join('.');
    if (canonical.length > kSenderDomainMaxUnits) {
      return _unsupported; // Encoded form exceeds the DNS limit.
    }

    final PslResult? parsed = psl.parseHost(canonical);
    final String? registrable = parsed?.registrableDomain;
    if (registrable == null) {
      return _unsupported; // Public suffix, including Unicode-dot spellings.
    }
    return (
      check: _DomainCheck.ok,
      registrable: hasHiddenChars ? null : registrable.toLowerCase(),
    );
  }

  /// Character allowlist, compatibility-delimiter and raw label rules that
  /// must hold before any synthetic URL is constructed.
  static _DomainCheck _validateDomainSyntax(String domain) {
    if (domain.isEmpty) {
      return _DomainCheck.unsupported;
    }
    if (domain.length > kSenderDomainMaxUnits) {
      return _DomainCheck.overLimit;
    }

    final StringBuffer label = StringBuffer();
    final List<String> labels = <String>[];
    for (final int rune in domain.runes) {
      final bool isAsciiAllowed =
          (rune >= 0x61 && rune <= 0x7A) ||
          (rune >= 0x41 && rune <= 0x5A) ||
          (rune >= 0x30 && rune <= 0x39) ||
          rune == 0x2D ||
          rune == 0x2E;
      if (rune < 0x80) {
        if (!isAsciiAllowed) {
          return _DomainCheck.unsupported;
        }
      } else {
        final bool isPermittedSpecial =
            _unicodeDots.contains(rune) ||
            ProseNormalizer.isZeroWidthOrBidi(rune);
        if (!isPermittedSpecial) {
          final String char = String.fromCharCode(rune);
          if (!_unicodeLetterMarkDigit.hasMatch(char) ||
              _compatibilityFormIsUnsafe(char)) {
            return _DomainCheck.unsupported;
          }
        }
      }
      if (rune == 0x2E || _unicodeDots.contains(rune)) {
        labels.add(label.toString());
        label.clear();
      } else {
        label.writeCharCode(rune);
      }
    }
    labels.add(label.toString());

    if (labels.length < 2) {
      return _DomainCheck.unsupported; // Single label.
    }
    for (final String l in labels) {
      if (l.isEmpty) {
        return _DomainCheck.unsupported; // Leading, trailing or double dot.
      }
      if (l.length > kSenderLabelMaxUnits) {
        return _DomainCheck.overLimit;
      }
      if (l.startsWith('-') || l.endsWith('-')) {
        return _DomainCheck.unsupported;
      }
    }
    return _DomainCheck.ok;
  }

  /// Uses the frozen engine's own NFKC normalization (no new dependency) to
  /// reject characters whose compatibility form contains a URL delimiter,
  /// whitespace or a control character (for example `／`, `＠`, `：`).
  static bool _compatibilityFormIsUnsafe(String char) {
    // Sentinels keep any compatibility whitespace internal so it survives the
    // normalizer's edge trimming.
    final ProseAnalysisView view = ProseNormalizer.normalize('a${char}a');
    if (view.hasBinaryOrControlChars) {
      return true;
    }
    final String folded = view.normalizedProse;
    if (folded.contains(' ')) {
      return true;
    }
    return _containsAny(folded, _delimiters);
  }

  /// Builds `https://<domain>/` and verifies, through the engine's public URL
  /// extractor, that it yields exactly one candidate covering the whole input.
  static String? buildVerifiedSyntheticUrl(String domain) {
    if (domain.isEmpty) {
      return null;
    }
    final String url =
        '$kSenderSyntheticUrlPrefix$domain$kSenderSyntheticUrlSuffix';
    final UrlExtractionResult extraction = UrlAnalyzer.extractUrls(
      url,
      maxUrls: ExecutionBudgets.defaultMainApp.maxUrls,
    );
    if (extraction.spans.length != 1) {
      return null;
    }
    final RawUrlSpan span = extraction.spans.single;
    if (span.start != 0 || span.end != url.length || span.rawToken != url) {
      return null;
    }
    return url;
  }
}
