/// Unicode UTS #39 confusable skeleton table and Latin/Greek/Cyrillic
/// script-restriction analyzer with exact PVALID lowercase code-point checks.
///
/// Consumes the hash-pinned `confusables_latin_greek_cyrillic.tsv` dataset
/// derived directly from Unicode 18.0.0 UTS #39 `confusables.txt`.
library;

import 'package:unorm_dart/unorm_dart.dart' as unorm;

enum HostScript { latin, greek, cyrillic, other }

class ScriptAnalysis {
  ScriptAnalysis({
    required Set<HostScript> scripts,
    required this.hasNonAscii,
    required this.hasDisallowedMixedScripts,
    required this.hasConfusableCharacters,
    required this.asciiSkeleton,
  }) : scripts = Set<HostScript>.unmodifiable(scripts);

  final Set<HostScript> scripts;
  final bool hasNonAscii;
  final bool hasDisallowedMixedScripts;
  final bool hasConfusableCharacters;
  final String asciiSkeleton;
}

class ConfusablesTable {
  ConfusablesTable._(this._mappings);

  final Map<int, String> _mappings;

  static const int minProductionEntryCount = 100;

  int get entryCount => _mappings.length;

  /// Parses `confusables_latin_greek_cyrillic.tsv` (`<src_hex>\t<dst_hex...>`).
  ///
  /// Throws [FormatException] on empty, malformed, or truncated input so
  /// runtime loaders fail safe to `CAUTION` (`ASSET_INTEGRITY_ERROR`).
  factory ConfusablesTable.parse(
    String rawTsv, {
    int minEntries = minProductionEntryCount,
  }) {
    final Map<int, String> map = <int, String>{};
    for (final String rawLine in rawTsv.split('\n')) {
      final String line = rawLine.trim();
      if (line.isEmpty || line.startsWith('#')) {
        continue;
      }
      final List<String> parts = line.split('\t');
      if (parts.length != 2) {
        throw FormatException('Malformed confusables entry: "$line"');
      }
      final int? src = int.tryParse(parts[0].trim(), radix: 16);
      if (src == null || src < 0 || src > 0x10FFFF) {
        throw FormatException('Invalid hex source in confusables: "$line"');
      }
      final List<int> dstRunes = <int>[];
      for (final String hex in parts[1].trim().split(RegExp(r'\s+'))) {
        final int? cp = int.tryParse(hex, radix: 16);
        if (cp == null || cp < 0 || cp > 0x10FFFF) {
          throw FormatException('Invalid hex target in confusables: "$line"');
        }
        dstRunes.add(cp);
      }
      if (dstRunes.isEmpty) {
        throw FormatException('Empty target in confusables entry: "$line"');
      }
      map[src] = String.fromCharCodes(dstRunes);
    }

    if (map.length < minEntries) {
      throw FormatException(
        'Confusables dataset is incomplete (${map.length} entries < minimum $minEntries).',
      );
    }

    return ConfusablesTable._(map);
  }

  /// Computes a simplified UTS #39 ASCII skeleton for [input] (NFD -> map -> NFC
  /// -> lowercase) for cross-script homoglyph comparison against protected hosts.
  String skeleton(String input) {
    final String decomposed = unorm.nfd(input);
    final StringBuffer mapped = StringBuffer();
    for (final int rune in decomposed.runes) {
      if (isCombiningMark(rune)) {
        continue;
      }
      final String? replacement = _mappings[rune];
      if (replacement != null) {
        mapped.write(replacement);
      } else {
        mapped.writeCharCode(rune);
      }
    }
    return unorm.nfc(mapped.toString()).toLowerCase();
  }

  /// Analyzes script mixing and confusable substitution within a single DNS
  /// label (UTS #39 Moderately/Highly Restrictive exclusion of mixing Latin,
  /// Greek, and Cyrillic inside a label).
  ScriptAnalysis analyzeLabel(String label) {
    final Set<HostScript> scripts = <HostScript>{};
    bool hasNonAscii = false;
    bool hasConfusable = false;

    for (final int rune in label.runes) {
      if (rune > 0x7F) {
        hasNonAscii = true;
      }
      if (_isCommonIdentifierRune(rune) || isCombiningMark(rune)) {
        continue;
      }
      final HostScript script = classifyRune(rune);
      scripts.add(script);
      if (rune > 0x7F && _mappings.containsKey(rune)) {
        hasConfusable = true;
      }
    }

    final bool hasDisallowedMixed = scripts.length > 1;
    final String skel = skeleton(label);

    return ScriptAnalysis(
      scripts: scripts,
      hasNonAscii: hasNonAscii,
      hasDisallowedMixedScripts: hasDisallowedMixed,
      hasConfusableCharacters: hasConfusable,
      asciiSkeleton: skel,
    );
  }

  /// Returns `true` if [rune] is a Unicode combining mark (rejected at start of
  /// IDNA labels per UTS #46 `V5`, and skipped when computing base scripts).
  static bool isCombiningMark(int rune) {
    return (rune >= 0x0300 && rune <= 0x036F) || // Combining Diacritical Marks
        (rune >= 0x0483 && rune <= 0x0489) || // Cyrillic combining marks
        (rune >= 0x1AB0 && rune <= 0x1AFF) || // Combining Diacritical Extended
        (rune >= 0x1DC0 &&
            rune <= 0x1DFF) || // Combining Diacritical Supplement
        (rune >= 0x20D0 && rune <= 0x20FF) || // Combining Marks for Symbols
        (rune >= 0x2DE0 && rune <= 0x2DFF) || // Cyrillic Extended-A combining
        (rune >= 0xA66F && rune <= 0xA672) || // Cyrillic Extended-B combining
        (rune >= 0xA674 && rune <= 0xA67D) ||
        (rune >= 0xA69E && rune <= 0xA69F) ||
        (rune >= 0xFE20 && rune <= 0xFE2F); // Combining Half Marks
  }

  /// Strictly validates whether a non-ASCII lowercase [rune] belongs to our
  /// curated, assigned IDNA PVALID Latin, Greek, or Cyrillic letter ranges.
  ///
  /// Explicitly excludes unassigned code points (e.g., U+0378, U+0379,
  /// U+0380–U+0383, U+038B, U+038D, U+03A2), Greek/Cyrillic punctuation,
  /// symbols, and combining marks.
  static bool isValidatedIdnaLowercaseLetter(int rune) {
    // Latin-1 Supplement lowercase letters (`ß`..`ö`, `ø`..`ÿ`; excludes `×` U+00D7 & `÷` U+00F7).
    if ((rune >= 0x00DF && rune <= 0x00F6) ||
        (rune >= 0x00F8 && rune <= 0x00FF)) {
      return true;
    }
    // Latin Extended-A assigned lowercase letters (odd code points 0x0101..0x0137, etc.).
    if (rune >= 0x0100 && rune <= 0x017F) {
      // Exclude deprecated `ŉ` (U+0149) and uppercase code points.
      if (rune == 0x0149 || rune == 0x0138 || rune == 0x017F) {
        return false;
      }
      final String s = String.fromCharCode(rune);
      return s == s.toLowerCase() && s != s.toUpperCase();
    }
    // Modern Greek lowercase letters (U+03AC..U+03CE: ά έ ή ί ΰ α..ω ϊ ϋ ό ύ ώ)
    // plus `ΐ` (U+0390). Excludes unassigned U+0378, punctuation, and symbols!
    if (rune == 0x0390 || (rune >= 0x03AC && rune <= 0x03CE)) {
      return true;
    }
    // Modern Cyrillic lowercase letters (U+0430..U+044F: а..я, plus U+0450..U+045F: ѐ..џ).
    if ((rune >= 0x0430 && rune <= 0x044F) ||
        (rune >= 0x0450 && rune <= 0x045F)) {
      return true;
    }
    return false;
  }

  /// Classifies letter runes into Latin, Greek, Cyrillic, or Other.
  static HostScript classifyRune(int rune) {
    if ((rune >= 0x0041 && rune <= 0x005A) ||
        (rune >= 0x0061 && rune <= 0x007A) ||
        (rune >= 0x00DF && rune <= 0x00F6) ||
        (rune >= 0x00F8 && rune <= 0x00FF) ||
        (rune >= 0x0100 && rune <= 0x017F)) {
      return HostScript.latin;
    }
    if (rune == 0x0390 ||
        (rune >= 0x0391 && rune <= 0x03A1) ||
        (rune >= 0x03A3 && rune <= 0x03CE)) {
      return HostScript.greek;
    }
    if ((rune >= 0x0400 && rune <= 0x045F)) {
      return HostScript.cyrillic;
    }
    return HostScript.other;
  }

  static bool _isCommonIdentifierRune(int rune) {
    return (rune >= 0x0030 && rune <= 0x0039) ||
        rune == 0x002D ||
        rune == 0x002E ||
        rune == 0x005F;
  }
}
