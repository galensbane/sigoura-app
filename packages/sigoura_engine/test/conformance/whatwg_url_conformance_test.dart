import 'dart:convert';
import 'dart:io';

import 'package:sigoura_engine/sigoura_engine.dart';
import 'package:test/test.dart';

/// Official WPT WHATWG URL conformance subset (`whatwg_url_subset.json` — 52
/// hash-pinned vectors derived from web-platform-tests `urltestdata.json`,
/// BSD-3-Clause).
///
/// Every single vector is exercised through production `UrlAnalyzer.extractUrls`,
/// `UrlAnalyzer.analyzeUrl`, AND `SigouraEngine.analyze` with explicit assertions
/// and zero silently skipped rows.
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

  group('Official WPT WHATWG URL conformance subset (52 pinned vectors)', () {
    test(
      'asserts every pinned WPT vector through production extractor, parser, and engine',
      () {
        final Map<String, dynamic> doc =
            jsonDecode(
                  File(
                    'test/conformance/vectors/whatwg_url_subset.json',
                  ).readAsStringSync(),
                )
                as Map<String, dynamic>;
        final List<Object?> rawVectors = doc['vectors'] as List<Object?>;
        expect(rawVectors.length, equals(52));

        int asserted = 0;
        final Map<String, int> categoryCounts = <String, int>{};

        for (final Object? raw in rawVectors) {
          final Map<String, dynamic> vec = raw! as Map<String, dynamic>;
          final String input = vec['input'] as String;
          final String category = vec['category'] as String;
          final bool expectedFailure = vec['failure'] as bool;
          final String? expectedHost = vec['hostname'] as String?;

          // 1. Production extractor must extract the URL token cleanly.
          final UrlExtractionResult extracted = UrlAnalyzer.extractUrls(
            input,
            maxUrls: 5,
          );
          expect(
            extracted.spans,
            hasLength(1),
            reason:
                'Expected exactly 1 extracted URL span for WPT vector "$input"',
          );

          // 2. Production parser on the extracted span.
          final AnalyzedUrl analyzed = UrlAnalyzer.analyzeUrl(
            extracted.spans.single,
            psl: psl,
            confusables: confusables,
            maxSingleUrlChars: 2048,
          );

          // 3. Production SigouraEngine evaluation must NEVER reassure on any
          //    unregistered/malformed/spoofed WPT vector.
          final AnalysisResult engineResult = engine.analyze(
            AnalysisRequest(rawText: input, referenceTimeUtc: refDate),
          );
          expect(
            engineResult.riskLevel,
            isNot(RiskLevel.noIndicatorsDetected),
            reason: 'WPT vector "$input" must never reassure',
          );

          switch (category) {
            case 'valid_domain':
              expect(expectedFailure, isFalse);
              expect(
                analyzed.canonicalAsciiHost,
                equals(expectedHost),
                reason: 'Hostname mismatch for "$input"',
              );
              expect(analyzed.isMalformedOrUnsupported, isFalse);
              expect(engineResult.riskLevel, equals(RiskLevel.caution));
            case 'valid_ipv4':
              expect(expectedFailure, isFalse);
              expect(analyzed.isNumericOrIpHost, isTrue);
              expect(
                analyzed.canonicalAsciiHost,
                equals(expectedHost),
                reason: 'WHATWG IPv4 mismatch for "$input"',
              );
              expect(
                engineResult.riskLevel,
                anyOf(RiskLevel.caution, RiskLevel.highRisk),
              );
            case 'valid_ipv6':
              expect(expectedFailure, isFalse);
              expect(analyzed.isNumericOrIpHost, isTrue);
              expect(
                analyzed.canonicalAsciiHost,
                equals(expectedHost),
                reason: 'WHATWG IPv6 mismatch for "$input"',
              );
              expect(engineResult.riskLevel, equals(RiskLevel.caution));
            case 'userinfo':
              expect(expectedFailure, isFalse);
              expect(
                analyzed.hasUserinfoAtSpoof,
                isTrue,
                reason: 'Userinfo @ spoof missed for "$input"',
              );
              expect(
                analyzed.canonicalAsciiHost,
                equals(expectedHost),
                reason: 'Host after userinfo mismatch for "$input"',
              );
              expect(engineResult.riskLevel, equals(RiskLevel.highRisk));
            case 'backslash':
              expect(expectedFailure, isFalse);
              expect(
                analyzed.hasBackslashAmbiguity,
                isTrue,
                reason: 'Backslash ambiguity missed for "$input"',
              );
              expect(
                analyzed.canonicalAsciiHost,
                equals(expectedHost),
                reason: 'Backslash host mismatch for "$input"',
              );
              expect(engineResult.riskLevel, equals(RiskLevel.caution));
            case 'percent_host':
              expect(expectedFailure, isFalse);
              expect(
                analyzed.hasPercentEncodedHost,
                isTrue,
                reason: 'Percent-encoded host flag missed for "$input"',
              );
              // Both WPT percent_host vectors (`%e2%98%83` snowman symbol and
              // `%C2%AD` soft hyphen) fall outside Sigoura's validated
              // Latin/Greek/Cyrillic IDNA allowlist and must fail safe.
              expect(analyzed.hasValidAuthority, isFalse);
              expect(
                engineResult.riskLevel,
                anyOf(RiskLevel.caution, RiskLevel.highRisk),
              );
            case 'failure':
              expect(expectedFailure, isTrue);
              expect(
                analyzed.hasValidAuthority,
                isFalse,
                reason:
                    'WHATWG failure vector "$input" must never have valid authority',
              );
              expect(
                analyzed.isMalformedOrUnsupported ||
                    analyzed.hasMalformedPort ||
                    analyzed.hasInvalidPercentEncoding ||
                    analyzed.hasInvalidOrUnsupportedIdna,
                isTrue,
                reason:
                    'WHATWG failure vector "$input" was not flagged as malformed/unsupported',
              );
            default:
              fail('Unexpected WPT vector category: $category');
          }

          categoryCounts[category] = (categoryCounts[category] ?? 0) + 1;
          asserted++;
        }

        expect(asserted, equals(52));
        expect(categoryCounts['valid_domain'], equals(12));
        expect(categoryCounts['valid_ipv4'], equals(6));
        expect(categoryCounts['valid_ipv6'], equals(2));
        expect(categoryCounts['userinfo'], equals(8));
        expect(categoryCounts['backslash'], equals(2));
        expect(categoryCounts['percent_host'], equals(2));
        expect(categoryCounts['failure'], equals(20));
      },
    );
  });
}
