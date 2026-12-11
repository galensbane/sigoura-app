/// Span-isolated prose normalizer and conservative unsupported-script /
/// minimal Latin-coverage checker.
///
/// Safety invariants:
/// - Applied **strictly to non-URL prose** and NEVER mutates URL tokens.
/// - Detects substantial non-Greek/non-Latin scripts without enumerating every
///   script block.
/// - Applies a minimal conservative Latin-coverage check (non-English Latin
///   diacritics + presence of core English/Greeklish function words) rather
///   than attempting full offline language classification.
library;

import 'package:unorm_dart/unorm_dart.dart' as unorm;

class ProseAnalysisView {
  const ProseAnalysisView({
    required this.rawProse,
    required this.normalizedProse,
    required this.greeklishFoldedProse,
    required this.hasZeroWidthOrBidiChars,
    required this.hasUnsupportedScriptMajority,
    required this.hasUnsupportedNonGreekLatinLanguage,
    required this.hasBinaryOrControlChars,
    required this.meaningfulLetterCount,
    required this.greekLetterCount,
    required this.latinLetterCount,
    required this.otherScriptLetterCount,
  });

  final String rawProse;
  final String normalizedProse;
  final String greeklishFoldedProse;
  final bool hasZeroWidthOrBidiChars;
  final bool hasUnsupportedScriptMajority;
  final bool hasUnsupportedNonGreekLatinLanguage;
  final bool hasBinaryOrControlChars;
  final int meaningfulLetterCount;
  final int greekLetterCount;
  final int latinLetterCount;
  final int otherScriptLetterCount;
}

class ProseNormalizer {
  const ProseNormalizer._();

  /// Minimal core English and Greeklish function/domain words used only to
  /// avoid automatically equating arbitrary Latin-script prose with supported
  /// English or Greeklish. Inherently conservative and intentionally small
  /// (no offline language-classification framework or AI).
  static const Set<String> _coreSupportedLatinWords = <String>{
    // Core English function & everyday message words
    'the', 'your', 'you', 'our', 'we', 'this', 'that', 'is', 'are', 'was',
    'will', 'be', 'have', 'has', 'do', 'not', 'no', 'for', 'to', 'of', 'and',
    'or', 'in', 'on', 'at', 'by', 'with', 'from', 'as', 'if', 'please',
    'thank', 'thanks', 'hello', 'reminder', 'warning', 'security', 'notice',
    'account', 'bank', 'card', 'code', 'otp', 'pin', 'password', 'invoice',
    'bill', 'payment', 'parcel', 'delivery', 'appointment', 'tomorrow',
    'today', 'never', 'share', 'send', 'enter', 'verify', 'confirm', 'check',
    'message', 'link', 'details', 'directory', 'police', 'greek',
    // Core Greeklish function & everyday message words
    'ta', 'ti', 'tis', 'tou', 'ton', 'tin', 'gia', 'sas', 'mas', 'sou', 'mou',
    'einai', 'tha', 'den', 'min', 'kai', 'sto', 'sti', 'stin', 'stis', 'apo',
    'me', 'se', 'na', 'avrio', 'simera', 'rantevou', 'logariasmos', 'kodiko',
    'kwdiko', 'karta', 'kartas', 'arithmos', 'arithmo', 'dema', 'pliromi',
    'dose', 'doste', 'steile', 'steilte', 'eisagete', 'entos', 'mhn', 'pote',
    'steilete', 'moirasteite', 'kwdikous', 'kodikous', 'logariasmou',
  };

  /// Returns true when [needle] appears in [haystack] bounded on both sides by
  /// non-word characters (supporting ASCII, extended Latin, and Greek letters
  /// as well as digits for single-word and multiword phrases).
  static bool containsWholeWord(String haystack, String needle) {
    if (haystack.isEmpty || needle.isEmpty) {
      return false;
    }
    int index = haystack.indexOf(needle);
    while (index != -1) {
      final bool leftOk =
          index == 0 || !isWordChar(haystack.codeUnitAt(index - 1));
      final int end = index + needle.length;
      final bool rightOk =
          end == haystack.length || !isWordChar(haystack.codeUnitAt(end));
      if (leftOk && rightOk) {
        return true;
      }
      index = haystack.indexOf(needle, index + 1);
    }
    return false;
  }

  /// Returns true for ASCII digits, ASCII letters, Latin-1/Extended-A/B letters,
  /// and Greek/Coptic word characters.
  static bool isWordChar(int codeUnit) {
    return (codeUnit >= 0x30 && codeUnit <= 0x39) ||
        (codeUnit >= 0x41 && codeUnit <= 0x5A) ||
        (codeUnit >= 0x61 && codeUnit <= 0x7A) ||
        (codeUnit >= 0x00C0 &&
            codeUnit <= 0x024F &&
            codeUnit != 0x00D7 &&
            codeUnit != 0x00F7) ||
        (codeUnit >= 0x0370 && codeUnit <= 0x03FF);
  }

  static bool isZeroWidthOrBidi(int rune) {
    return (rune >= 0x200B && rune <= 0x200F) ||
        rune == 0xFEFF ||
        rune == 0x00AD ||
        (rune >= 0x202A && rune <= 0x202E) ||
        (rune >= 0x2066 && rune <= 0x2069);
  }

  /// Normalizes non-URL [rawProse] in linear `O(n)` time without backtracking.
  static ProseAnalysisView normalize(String rawProse) {
    bool hasHidden = false;
    bool hasBinary = false;
    int greekLetters = 0;
    int latinLetters = 0;
    int nonEnglishLatinDiacritics = 0;
    int unsupportedScriptChars = 0;

    final String nfkc = unorm.nfkc(rawProse);
    final StringBuffer cleaned = StringBuffer();

    for (final int rune in nfkc.runes) {
      if (isZeroWidthOrBidi(rune)) {
        hasHidden = true;
        continue;
      }
      if (_isDisallowedControl(rune)) {
        hasBinary = true;
        continue;
      }
      if (_isNonEnglishLatinDiacritic(rune)) {
        nonEnglishLatinDiacritics++;
      }
      cleaned.writeCharCode(rune);
    }

    // Fold Greek tonos/dialytika via NFD + strip combining diacritical marks
    // (U+0300..U+036F) and normalize final sigma `ς` -> `σ`.
    final String decomposed = unorm.nfd(cleaned.toString().toLowerCase());
    final StringBuffer normBuf = StringBuffer();
    bool lastWasSpace = true;

    for (final int rune in decomposed.runes) {
      if (rune >= 0x0300 && rune <= 0x036F) {
        continue;
      }
      final int folded = rune == 0x03C2 ? 0x03C3 : rune; // ς -> σ
      if (_isWhitespace(folded)) {
        if (!lastWasSpace) {
          normBuf.write(' ');
          lastWasSpace = true;
        }
        continue;
      }
      lastWasSpace = false;
      normBuf.writeCharCode(folded);

      if (folded >= 0x03B1 && folded <= 0x03C9) {
        greekLetters++;
      } else if (folded >= 0x61 && folded <= 0x7A) {
        latinLetters++;
      } else if (_isUnclassifiedNonGreekLatinScriptChar(folded)) {
        unsupportedScriptChars++;
      }
    }

    final String normalized = normBuf.toString().trim();
    final String greeklishFolded = _unfoldScopedLeetspeak(normalized);

    final int supportedScriptLetters = greekLetters + latinLetters;
    final int totalLetters = supportedScriptLetters + unsupportedScriptChars;

    // Treat substantial non-Greek/non-Latin Unicode script text (Thai,
    // Cyrillic, Arabic, Hebrew, CJK, Georgian, etc.) as unsupported without
    // enumerating script blocks.
    final bool unsupportedScript =
        unsupportedScriptChars >= 12 ||
        (totalLetters >= 6 && (unsupportedScriptChars / totalLetters) > 0.40);

    // Minimal conservative Latin coverage check (when prose is mostly Latin
    // without Greek): flag identifiable non-English Latin diacritics or
    // substantial Latin prose with zero core English/Greeklish words.
    final bool unsupportedLatinLanguage =
        !unsupportedScript &&
        greekLetters < 4 &&
        latinLetters >= 12 &&
        _looksUnsupportedLatin(
          normalized,
          nonEnglishLatinDiacritics: nonEnglishLatinDiacritics,
        );

    return ProseAnalysisView(
      rawProse: rawProse,
      normalizedProse: normalized,
      greeklishFoldedProse: greeklishFolded,
      hasZeroWidthOrBidiChars: hasHidden,
      hasUnsupportedScriptMajority: unsupportedScript,
      hasUnsupportedNonGreekLatinLanguage: unsupportedLatinLanguage,
      hasBinaryOrControlChars: hasBinary,
      meaningfulLetterCount: supportedScriptLetters,
      greekLetterCount: greekLetters,
      latinLetterCount: latinLetters,
      otherScriptLetterCount: unsupportedScriptChars,
    );
  }

  static bool _looksUnsupportedLatin(
    String normalized, {
    required int nonEnglishLatinDiacritics,
  }) {
    final List<String> words = normalized
        .split(RegExp(r'[^a-z0-9-]+'))
        .where((String w) => w.length >= 2 && RegExp(r'[a-z]').hasMatch(w))
        .toList();
    if (words.length < 3) {
      return false;
    }

    int coreHits = 0;
    for (final String w in words) {
      if (_coreSupportedLatinWords.contains(w)) {
        coreHits++;
      }
    }

    // Identifiable non-English Latin diacritics (e.g., French/German/Spanish/
    // Portuguese/Polish/Turkish) with low English/Greeklish overlap.
    if (nonEnglishLatinDiacritics >= 1 && (coreHits / words.length) < 0.35) {
      return true;
    }
    // Material uncertainty: >= 3 Latin words with zero core English/Greeklish
    // words, or >= 5 words with < 20% core overlap.
    if (coreHits == 0) {
      return true;
    }
    if (words.length >= 5 && (coreHits / words.length) < 0.20) {
      return true;
    }
    return false;
  }

  static String _unfoldScopedLeetspeak(String text) {
    if (text.isEmpty) {
      return text;
    }
    final List<String> tokens = text.split(' ');
    final List<String> out = <String>[];

    for (final String token in tokens) {
      final bool hasAsciiLetter = token.codeUnits.any(
        (int c) => (c >= 0x61 && c <= 0x7A) || (c >= 0x41 && c <= 0x5A),
      );
      if (!hasAsciiLetter) {
        out.add(token);
        continue;
      }
      final StringBuffer sb = StringBuffer();
      for (int i = 0; i < token.length; i++) {
        switch (token[i]) {
          case '0':
            sb.write('o');
          case '1':
            sb.write('i');
          case '3':
            sb.write('e');
          case '4':
            sb.write('a');
          case '8':
            sb.write('th');
          case '@':
            sb.write('a');
          default:
            sb.write(token[i]);
        }
      }
      out.add(sb.toString());
    }
    return out.join(' ');
  }

  static bool _isNonEnglishLatinDiacritic(int rune) {
    return (rune >= 0x00C0 &&
            rune <= 0x00FF &&
            rune != 0x00D7 &&
            rune != 0x00F7) ||
        (rune >= 0x0100 && rune <= 0x017F);
  }

  static bool _isDisallowedControl(int rune) {
    if (rune == 0x09 || rune == 0x0A || rune == 0x0D) {
      return false;
    }
    return (rune >= 0x00 && rune <= 0x1F) ||
        (rune >= 0x7F && rune <= 0x9F) ||
        rune == 0xFFFD;
  }

  static bool _isWhitespace(int rune) {
    return rune == 0x20 ||
        rune == 0x09 ||
        rune == 0x0A ||
        rune == 0x0D ||
        rune == 0x00A0;
  }

  /// Returns true for any non-ASCII code point (`> 0x7F`) outside supported
  /// Greek/Latin letters and common punctuation, currency, arrows, or emoji.
  static bool _isUnclassifiedNonGreekLatinScriptChar(int rune) {
    if (rune <= 0x7F) {
      return false;
    }
    if ((rune >= 0x03B1 && rune <= 0x03C9) ||
        rune == 0x037E ||
        rune == 0x0387) {
      return false;
    }
    if ((rune >= 0x00A1 && rune <= 0x00BF) ||
        rune == 0x00D7 ||
        rune == 0x00F7 ||
        (rune >= 0x00C0 && rune <= 0x024F)) {
      return false;
    }
    if ((rune >= 0x2000 && rune <= 0x20CF) ||
        (rune >= 0x2100 && rune <= 0x27BF) ||
        (rune >= 0xFE00 && rune <= 0xFE0F) ||
        (rune >= 0x1F300 && rune <= 0x1FAFF)) {
      return false;
    }
    return true;
  }
}
