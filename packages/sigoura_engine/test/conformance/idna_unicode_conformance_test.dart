import 'dart:io';

import 'package:sigoura_engine/sigoura_engine.dart';
import 'package:test/test.dart';

/// Official Unicode 18.0.0 UTS #46 (`IdnaTestV2.txt` subset — 138 vectors) and
/// UTS #39 (`confusables.txt` subset) production-path conformance tests.
///
/// Every single non-comment row in `idna_test_v2_subset.txt` is exercised
/// through production `UrlAnalyzer.analyzeUrl` AND `SigouraEngine.analyze`
/// with an explicit assertion (zero silently skipped rows).
///
/// Honesty note: Sigoura implements a bounded IDNA/Punycode validator
/// (validated ASCII LDH, NFC normalization, STD3 hyphen placement, leading
/// combining-mark rejection, Punycode round-trip, and exact lowercase
/// Latin Extended / Greek / Cyrillic identifier allowlist). Valid UTS #46
/// vectors outside that script allowlist (e.g., Hebrew, Arabic, Sinhala,
/// symbols) MUST fail conservatively to CAUTION/HIGH_RISK and never reassure.
void main() {
  late PublicSuffixList psl;
  late ConfusablesTable confusables;
  late SigouraEngine engine;
  final DateTime refDate = DateTime.utc(2026, 11, 25);

  setUpAll(() {
    final String pslData = File(
      'data/psl/public_suffix_list.dat',
    ).readAsStringSync();
    final String confusablesTsv = File(
      'data/unicode/confusables_latin_greek_cyrillic.tsv',
    ).readAsStringSync();
    final String rulesetJson = File(
      'data/rules/ruleset.v1.json',
    ).readAsStringSync();
    final String registryJson = File(
      'test/fixtures/synthetic_registry.json',
    ).readAsStringSync();

    psl = PublicSuffixList.parse(pslData);
    confusables = ConfusablesTable.parse(confusablesTsv);
    engine = SigouraEngine.fromAssetStrings(
      EngineAssetBundle(
        pslData: pslData,
        confusablesTsv: confusablesTsv,
        rulesetJson: rulesetJson,
        registryJson: registryJson,
      ),
      expectedDigests: ExpectedAssetDigests.bundledWithRegistry(
        registrySha256: sha256HexUtf8(registryJson),
      ),
    );
    expect(engine.hasAssetIntegrityError, isFalse);
  });

  group('Unicode 18.0.0 UTS #46 IdnaTestV2.txt subset (production path)', () {
    test(
      'asserts every single one of the 138 vectors through UrlAnalyzer and SigouraEngine',
      () {
        final List<String> lines = File(
          'test/conformance/vectors/idna_test_v2_subset.txt',
        ).readAsLinesSync();

        int totalRows = 0;
        int supportedValidAsserted = 0;
        int outsideAllowlistRejected = 0;
        int invalidVectorRejected = 0;

        for (final String raw in lines) {
          final String stripped = raw.split('#').first.trim();
          if (stripped.isEmpty) {
            continue;
          }
          final List<String> cols = stripped
              .split(';')
              .map((String c) => c.trim())
              .toList();
          expect(cols.length, greaterThanOrEqualTo(5));
          totalRows++;

          final String source = _unescapeUnicode(cols[0]);
          final String toUniStatus = cols[2];
          final String toAscN = cols[3];
          final String toAscNStatus = cols[4];

          final String urlInput = 'https://$source';
          final AnalyzedUrl analyzed = UrlAnalyzer.analyzeUrl(
            RawUrlSpan(
              rawToken: urlInput,
              start: 0,
              end: urlInput.length,
              hasExplicitScheme: true,
            ),
            psl: psl,
            confusables: confusables,
            maxSingleUrlChars: 2048,
          );
          final AnalysisResult engineResult = engine.analyze(
            AnalysisRequest(rawText: urlInput, referenceTimeUtc: refDate),
          );

          // None of the synthetic UTS #46 vectors are in the verified Greek
          // registry, so production SigouraEngine must NEVER return
          // NO_INDICATORS_DETECTED on any of them.
          expect(
            engineResult.riskLevel,
            isNot(RiskLevel.noIndicatorsDetected),
            reason: 'UTS #46 vector "$source" must never reassure',
          );

          final bool hasUts46Error =
              toUniStatus.isNotEmpty || toAscNStatus.isNotEmpty;

          if (hasUts46Error) {
            // Every invalid UTS #46 vector (`P4`, `V2`, `V3`, `V6`, `V7`,
            // `C1`, `C2`, `B1`, `A4_2`, `X4_2`, etc.) MUST be flagged/rejected
            // by production UrlAnalyzer.
            final bool rejectedOrFlagged =
                analyzed.hasInvalidOrUnsupportedIdna ||
                analyzed.isMalformedOrUnsupported ||
                analyzed.hasZeroWidthOrBidi ||
                analyzed.hasUnicodeSeparator;
            expect(
              rejectedOrFlagged,
              isTrue,
              reason:
                  'Invalid UTS #46 vector accepted without error: "$source" '
                  '(toUniStatus=$toUniStatus, toAscNStatus=$toAscNStatus)',
            );
            expect(analyzed.hasValidAuthority, isFalse);
            invalidVectorRejected++;
            continue;
          }

          // Valid UTS #46 vector (no toUniStatus or toAscNStatus error):
          // Either accepted with exact canonical ASCII host matching `toAscN`
          // (within our documented Latin/Greek/Cyrillic allowlist) OR
          // conservatively rejected as outside our script allowlist.
          final String expectedAscii = toAscN.isEmpty
              ? source.toLowerCase()
              : toAscN.toLowerCase();

          if (!analyzed.hasInvalidOrUnsupportedIdna &&
              !analyzed.hasZeroWidthOrBidi &&
              analyzed.canonicalAsciiHost != null) {
            expect(
              analyzed.canonicalAsciiHost,
              equals(expectedAscii),
              reason:
                  'Canonical ASCII host mismatch for valid UTS #46 vector "$source"',
            );
            supportedValidAsserted++;
          } else {
            // Must be explicitly marked invalid/unsupported IDNA or zero-width,
            // never silently accepted with a mangled host.
            expect(
              analyzed.hasInvalidOrUnsupportedIdna ||
                  analyzed.isMalformedOrUnsupported ||
                  analyzed.hasZeroWidthOrBidi,
              isTrue,
              reason:
                  'Outside-allowlist vector "$source" must be explicitly flagged',
            );
            expect(analyzed.hasValidAuthority, isFalse);
            outsideAllowlistRejected++;
          }
        }

        // Exact accounting: zero silently skipped rows!
        expect(totalRows, equals(138));
        expect(
          supportedValidAsserted +
              outsideAllowlistRejected +
              invalidVectorRejected,
          equals(totalRows),
        );
        // Verify meaningful representation across all three buckets (including
        // valid Greek/Latin non-ASCII & A-label vectors, not only ASCII!).
        expect(supportedValidAsserted, greaterThanOrEqualTo(35));
        expect(outsideAllowlistRejected, greaterThanOrEqualTo(15));
        expect(invalidVectorRejected, greaterThanOrEqualTo(60));
      },
    );

    test(
      'rejects unassigned Greek U+0378 and leading combining marks (UTS #46 V5)',
      () {
        // Unassigned code point U+0378 inside Greek block.
        final IdnaLabelValidation unassigned = UrlAnalyzer.validateIdnaLabel(
          'test\u0378label',
        );
        expect(unassigned.isSupportedValid, isFalse);
        expect(
          unassigned.errorCode,
          equals('IDNA_UNSUPPORTED_OR_DISALLOWED_CHAR'),
        );

        // Leading Cyrillic combining mark (U+0483) and combining acute (U+0301).
        final IdnaLabelValidation cyrCombining = UrlAnalyzer.validateIdnaLabel(
          '\u0483test',
        );
        expect(cyrCombining.isSupportedValid, isFalse);
        expect(cyrCombining.errorCode, equals('IDNA_LEADING_COMBINING_MARK'));

        final IdnaLabelValidation latinCombining =
            UrlAnalyzer.validateIdnaLabel('\u0301test');
        expect(latinCombining.isSupportedValid, isFalse);
        expect(latinCombining.errorCode, equals('IDNA_LEADING_COMBINING_MARK'));

        // Production engine rejects URLs carrying unassigned U+0378 or leading
        // combining marks conservatively to CAUTION.
        final AnalysisResult unassignedRes = engine.analyze(
          AnalysisRequest(
            rawText: 'https://test\u0378.gr/info',
            referenceTimeUtc: refDate,
          ),
        );
        expect(unassignedRes.riskLevel, equals(RiskLevel.caution));
        expect(
          unassignedRes.observedEvidence.map((EvidenceItem e) => e.ruleId),
          contains('URL_UNSUPPORTED_OR_INVALID_IDNA'),
        );

        final AnalysisResult combiningRes = engine.analyze(
          AnalysisRequest(
            rawText: 'https://\u0483sample.gr/info',
            referenceTimeUtc: refDate,
          ),
        );
        expect(combiningRes.riskLevel, equals(RiskLevel.caution));
        expect(
          combiningRes.observedEvidence.map((EvidenceItem e) => e.ruleId),
          contains('URL_UNSUPPORTED_OR_INVALID_IDNA'),
        );
      },
    );

    test(
      'round-trips valid Greek IDN labels via punycoder and NFC normalization',
      () {
        final IdnaLabelValidation greekLabel = UrlAnalyzer.validateIdnaLabel(
          'παράδειγμα',
        );
        expect(greekLabel.isSupportedValid, isTrue);
        expect(greekLabel.asciiLabel, startsWith('xn--'));
        expect(greekLabel.unicodeLabel, equals('παράδειγμα'));

        final IdnaLabelValidation decoded = UrlAnalyzer.validateIdnaLabel(
          greekLabel.asciiLabel!,
        );
        expect(decoded.isSupportedValid, isTrue);
        expect(decoded.unicodeLabel, equals('παράδειγμα'));
      },
    );
  });

  group(
    'Unicode 18.0.0 UTS #39 confusables & script restriction verification',
    () {
      test('loads all 2,252 derived Unicode 18.0.0 confusable entries', () {
        expect(confusables.entryCount, equals(2252));
      });

      test('detects Greek & Cyrillic homoglyphs targeting Latin hosts', () {
        expect(confusables.skeleton('synthg\u03BFv.gr'), equals('synthgov.gr'));
        final ScriptAnalysis mixedGreek = confusables.analyzeLabel(
          'synthg\u03BFv',
        );
        expect(mixedGreek.hasDisallowedMixedScripts, isTrue);
        expect(mixedGreek.hasConfusableCharacters, isTrue);

        expect(
          confusables.skeleton('h\u0435ll\u0430sbank.gr'),
          equals('hellasbank.gr'),
        );
        final ScriptAnalysis mixedCyr = confusables.analyzeLabel(
          'h\u0435ll\u0430sbank',
        );
        expect(mixedCyr.hasDisallowedMixedScripts, isTrue);

        expect(
          confusables.skeleton('\u0430\u0435\u043E\u0440\u0441'),
          equals('aeopc'),
        );

        final ScriptAnalysis pureGreek = confusables.analyzeLabel('παράδειγμα');
        expect(pureGreek.hasDisallowedMixedScripts, isFalse);
        expect(pureGreek.scripts, equals(<HostScript>{HostScript.greek}));
      });
    },
  );
}

String _unescapeUnicode(String input) {
  return input.replaceAllMapped(
    RegExp(r'\\u([0-9a-fA-F]{4})'),
    (Match m) => String.fromCharCode(int.parse(m.group(1)!, radix: 16)),
  );
}
