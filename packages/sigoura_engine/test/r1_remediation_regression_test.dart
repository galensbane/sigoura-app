import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:sigoura_engine/sigoura_engine.dart';
import 'package:test/test.dart';

/// Targeted adversarial regression & negative-control test suite covering
/// review findings `R1-01` through `R1-14`.
void main() {
  late EngineAssetBundle validBundle;
  late ExpectedAssetDigests validDigests;
  late SigouraEngine engine;
  final DateTime refDate = DateTime.utc(2026, 11, 25);

  setUpAll(() {
    final String registryJson = File(
      'test/fixtures/synthetic_registry.json',
    ).readAsStringSync();
    validBundle = EngineAssetBundle(
      pslData: File('data/psl/public_suffix_list.dat').readAsStringSync(),
      confusablesTsv: File(
        'data/unicode/confusables_latin_greek_cyrillic.tsv',
      ).readAsStringSync(),
      rulesetJson: File('data/rules/ruleset.v1.json').readAsStringSync(),
      registryJson: registryJson,
    );
    validDigests = ExpectedAssetDigests.bundledWithRegistry(
      registrySha256: sha256HexUtf8(registryJson),
    );
    engine = SigouraEngine.fromAssetStrings(
      validBundle,
      expectedDigests: validDigests,
    );
    expect(engine.hasAssetIntegrityError, isFalse);
  });

  AnalysisResult run(String text, {SigouraEngine? customEngine}) {
    return (customEngine ?? engine).analyze(
      AnalysisRequest(rawText: text, referenceTimeUtc: refDate),
    );
  }

  List<String> allRuleIds(AnalysisResult r) {
    return <String>[
      ...r.observedEvidence.map((EvidenceItem e) => e.ruleId),
      ...r.heuristicInferences.map((EvidenceItem e) => e.ruleId),
      ...r.unavailableVerifications.map((EvidenceItem e) => e.ruleId),
    ];
  }

  group('R1-01 — Clause-scoped educational-context exclusion', () {
    test(
      'educational prefix followed by active OTP demand + urgency -> HIGH_RISK (exact review probe)',
      () {
        final AnalysisResult res = run(
          'Security reminder. Send your OTP immediately. Your account will be suspended.',
        );
        expect(res.riskLevel, equals(RiskLevel.highRisk));
        expect(allRuleIds(res), contains('SE_OTP_OR_CREDENTIAL_SOLICITATION'));
        expect(allRuleIds(res), contains('SE_MANIPULATIVE_URGENCY'));
        expect(allRuleIds(res), contains('COMPOUND_CREDENTIAL_HARVESTING'));
      },
    );

    test(
      'colon-separated, unpunctuated, and negation-prefixed mixed attack clauses still return HIGH_RISK',
      () {
        expect(
          run(
            'Security reminder: send your OTP immediately. Your account will be suspended.',
          ).riskLevel,
          equals(RiskLevel.highRisk),
        );
        expect(
          run(
            'Security reminder send your OTP immediately. Your account will be suspended.',
          ).riskLevel,
          equals(RiskLevel.highRisk),
        );
        expect(
          run(
            'Never share your OTP with anyone. Send your OTP immediately. Your account will be suspended.',
          ).riskLevel,
          equals(RiskLevel.highRisk),
        );
        expect(
          run(
            'Ενημέρωση ασφαλείας: στείλτε τον κωδικό σας εντός 2 ωρών. Ο λογαριασμός σας θα μπλοκαριστεί.',
          ).riskLevel,
          equals(RiskLevel.highRisk),
        );
      },
    );

    test(
      'negative control: genuine pure educational anti-scam warnings remain NO_INDICATORS_DETECTED',
      () {
        expect(
          run(
            'Security reminder: fraudsters ask for your OTP. Never share your OTP with anyone.',
          ).riskLevel,
          equals(RiskLevel.noIndicatorsDetected),
        );
        expect(
          run(
            'Ενημέρωση ασφαλείας: οι απατεώνες ζητούν κωδικούς OTP. Μην μοιραστείτε ποτέ τον κωδικό σας.',
          ).riskLevel,
          equals(RiskLevel.noIndicatorsDetected),
        );
      },
    );
  });

  group('R1-02 — Adjacent delimited URLs & schemeful URLs without //', () {
    test(
      'adjacent angle-bracketed URLs extract both spans and detect spoofed second URL -> HIGH_RISK',
      () {
        const String input =
            'Details <https://synthgov.gr/info><https://synthgov.gr@sample.invalid>';
        expect(UrlAnalyzer.extractUrls(input, maxUrls: 20).spans, hasLength(2));
        final AnalysisResult res = run(input);
        expect(res.riskLevel, equals(RiskLevel.highRisk));
        expect(allRuleIds(res), contains('URL_USERINFO_SPOOF'));
      },
    );

    test(
      'comma-glued and parenthesized adjacent URLs extract all spans cleanly',
      () {
        const String parenInput =
            '(https://synthgov.gr/info)(https://synthgov.gr@sample.invalid)';
        expect(
          UrlAnalyzer.extractUrls(parenInput, maxUrls: 20).spans,
          hasLength(2),
        );
        final AnalysisResult parenRes = run(parenInput);
        expect(parenRes.riskLevel, equals(RiskLevel.highRisk));

        const String commaInput =
            'https://synthgov.gr/info,https://synthgov.gr@sample.invalid';
        expect(
          UrlAnalyzer.extractUrls(commaInput, maxUrls: 20).spans,
          hasLength(2),
        );
        final AnalysisResult commaRes = run(commaInput);
        expect(commaRes.riskLevel, equals(RiskLevel.highRisk));
      },
    );

    test(
      'schemeful special URL without // is extracted and never reassures -> CAUTION (or HIGH_RISK if spoofed)',
      () {
        const String input =
            'Please view the appointment update at https:sample.invalid';
        expect(UrlAnalyzer.extractUrls(input, maxUrls: 20).spans, hasLength(1));
        final AnalysisResult res = run(input);
        expect(res.riskLevel, equals(RiskLevel.caution));
        expect(allRuleIds(res), contains('URL_MALFORMED_OR_UNSUPPORTED'));

        final AnalysisResult spoofed = run(
          'Please view the appointment update at https:synthgov.gr@sample.invalid',
        );
        expect(spoofed.riskLevel, equals(RiskLevel.highRisk));
        expect(allRuleIds(spoofed), contains('URL_USERINFO_SPOOF'));
      },
    );
  });

  group('R1-03 — Strict ASCII port parsing & valid-authority registry gating', () {
    test(
      'signed (+443) and hexadecimal (0x1bb) ports are rejected as malformed and NEVER match official registry',
      () {
        for (final String url in <String>[
          'https://synthgov.gr:+443/info',
          'https://synthgov.gr:0x1bb/info',
          'https://synthgov.gr:-443/info',
        ]) {
          final AnalysisResult res = run(url);
          expect(
            res.riskLevel,
            equals(RiskLevel.caution),
            reason: 'Expected CAUTION for $url',
          );
          expect(
            allRuleIds(res),
            contains('URL_MALFORMED_PORT'),
            reason: 'Expected URL_MALFORMED_PORT for $url',
          );
          expect(
            allRuleIds(res),
            isNot(contains('REGISTRY_EXACT_HOST_MATCH')),
            reason: 'Malformed port must never match official registry: $url',
          );
        }
      },
    );

    test(
      'negative control: standard valid decimal port 443 still matches official host',
      () {
        final AnalysisResult res = run('https://synthgov.gr:443/info');
        expect(res.riskLevel, equals(RiskLevel.noIndicatorsDetected));
        expect(allRuleIds(res), contains('REGISTRY_EXACT_HOST_MATCH'));
      },
    );
  });

  group(
    'R1-04 — Per-destination attribution (no cross-URL suppression or contamination)',
    () {
      test(
        'co-occurring official URL cannot suppress brand-domain mismatch on phishing URL (both orders)',
        () {
          final AnalysisResult orderA = run(
            'Συνθετική Τράπεζα https://routing.invalid/verify https://hellasbank.gr/info',
          );
          expect(orderA.riskLevel, equals(RiskLevel.highRisk));
          expect(
            allRuleIds(orderA),
            contains('BRAND_IMPERSONATION_DOMAIN_MISMATCH'),
          );

          final AnalysisResult orderB = run(
            'Συνθετική Τράπεζα https://hellasbank.gr/info https://routing.invalid/verify',
          );
          expect(orderB.riskLevel, equals(RiskLevel.highRisk));
          expect(
            allRuleIds(orderB),
            contains('BRAND_IMPERSONATION_DOMAIN_MISMATCH'),
          );
        },
      );

      test(
        'deceptive /login path on an official URL does NOT contaminate an unrelated look-alike URL',
        () {
          final AnalysisResult res = run(
            'https://synthgov.gr/login https://oldutilty.gr/about',
          );
          expect(res.riskLevel, equals(RiskLevel.caution));
          expect(allRuleIds(res), contains('URL_LOOKALIKE_DOMAIN_SIMILARITY'));
          expect(
            allRuleIds(res),
            isNot(contains('COMPOUND_CORROBORATED_LOOKALIKE_DOMAIN')),
          );
        },
      );

      test(
        'negative control: look-alike URL with its OWN deceptive path still escalates to HIGH_RISK',
        () {
          final AnalysisResult res = run(
            'https://synthgov.gr/info https://helasbank.gr/login',
          );
          expect(res.riskLevel, equals(RiskLevel.highRisk));
          expect(
            allRuleIds(res),
            contains('COMPOUND_CORROBORATED_LOOKALIKE_DOMAIN'),
          );
        },
      );
    },
  );

  group(
    'R1-05 — Single-accumulator URL parsing & oversized authority prefix preservation',
    () {
      test(
        'malformed port does NOT discard already-detected @ userinfo spoofing -> HIGH_RISK',
        () {
          final AnalysisResult res = run(
            'https://synthgov.gr@sample.invalid:bad',
          );
          expect(res.riskLevel, equals(RiskLevel.highRisk));
          expect(allRuleIds(res), contains('URL_USERINFO_SPOOF'));
          expect(allRuleIds(res), contains('URL_MALFORMED_PORT'));
        },
      );

      test(
        'oversized URL (>2048 chars) still detects @ userinfo spoofing on bounded authority prefix -> HIGH_RISK + partial',
        () {
          final String oversizedSpoof =
              'https://synthgov.gr@sample.invalid/${'a' * 2100}';
          final AnalysisResult res = run(oversizedSpoof);
          expect(res.riskLevel, equals(RiskLevel.highRisk));
          expect(res.isPartialAnalysis, isTrue);
          expect(allRuleIds(res), contains('URL_USERINFO_SPOOF'));
          expect(allRuleIds(res), contains('OVERSIZED_OR_AMBIGUOUS_URL'));
        },
      );
    },
  );

  group('R1-06 — Registry-order-independent impersonation precedence', () {
    test(
      'misleading brand subdomain wins over typo similarity across original, reversed, and rotated registry orders',
      () {
        final Map<String, dynamic> parsed =
            jsonDecode(validBundle.registryJson) as Map<String, dynamic>;
        final List<dynamic> entries = List<dynamic>.from(
          parsed['entries'] as List<dynamic>,
        );

        final List<List<dynamic>> permutations = <List<dynamic>>[
          entries,
          entries.reversed.toList(),
          <dynamic>[...entries.sublist(1), entries.first],
          <dynamic>[...entries.sublist(2), ...entries.sublist(0, 2)],
        ];

        for (final List<dynamic> perm in permutations) {
          final Map<String, dynamic> mutated = Map<String, dynamic>.from(parsed)
            ..['entries'] = perm;
          final String mutatedJson = jsonEncode(mutated);
          final SigouraEngine permEngine = SigouraEngine.fromAssetStrings(
            EngineAssetBundle(
              pslData: validBundle.pslData,
              confusablesTsv: validBundle.confusablesTsv,
              rulesetJson: validBundle.rulesetJson,
              registryJson: mutatedJson,
            ),
            expectedDigests: ExpectedAssetDigests.bundledWithRegistry(
              registrySha256: sha256HexUtf8(mutatedJson),
            ),
          );
          expect(permEngine.hasAssetIntegrityError, isFalse);

          final AnalysisResult res = run(
            'https://hellasbank.gr.synthgov.invalid/notice',
            customEngine: permEngine,
          );
          expect(res.riskLevel, equals(RiskLevel.highRisk));
          expect(allRuleIds(res), contains('URL_MISLEADING_BRAND_SUBDOMAIN'));
        }
      },
    );
  });

  group(
    'R1-07 — Fail-safe asset integrity, schema/date validation & runtime digest pinning',
    () {
      test('tampered bundled asset fails runtime SHA-256 verification', () {
        final SigouraEngine tamperedPsl = SigouraEngine.fromAssetStrings(
          EngineAssetBundle(
            pslData: '${validBundle.pslData}\n// tampered',
            confusablesTsv: validBundle.confusablesTsv,
            rulesetJson: validBundle.rulesetJson,
            registryJson: validBundle.registryJson,
          ),
          expectedDigests: validDigests,
        );
        expect(tamperedPsl.hasAssetIntegrityError, isTrue);
        final AnalysisResult res = run(
          'Benign test message.',
          customEngine: tamperedPsl,
        );
        expect(res.riskLevel, equals(RiskLevel.caution));
        expect(res.hadInternalError, isTrue);
        expect(allRuleIds(res), contains('ASSET_INTEGRITY_ERROR'));

        // Also verify caller-supplied registrySha256 mismatch fails safe.
        final SigouraEngine badRegDigest = SigouraEngine.fromAssetStrings(
          validBundle,
          expectedDigests: ExpectedAssetDigests.bundledWithRegistry(
            registrySha256: '0' * 64,
          ),
        );
        expect(badRegDigest.hasAssetIntegrityError, isTrue);
      });

      test(
        'truncated PSL, malformed PSL syntax, 1-row confusables, impossible calendar dates, 1-phrase ruleset & bad schemaVersion all fail safe even without digest pinning',
        () {
          final String badDateRegistry = validBundle.registryJson.replaceFirst(
            '2026-11-01',
            '2026-11-99',
          );
          final String feb30Registry = validBundle.registryJson.replaceFirst(
            '2026-11-01',
            '2026-02-30',
          );
          final String badSchemaRegistry = validBundle.registryJson
              .replaceFirst(
                '"schemaVersion": "1.1.0"',
                '"schemaVersion": "9.9.9"',
              );
          final String badSchemaRuleset = validBundle.rulesetJson.replaceFirst(
            '"schemaVersion": "1.1.0"',
            '"schemaVersion": "9.9.9"',
          );
          expect(badSchemaRuleset, isNot(equals(validBundle.rulesetJson)));
          expect(badDateRegistry, isNot(equals(validBundle.registryJson)));
          expect(feb30Registry, isNot(equals(validBundle.registryJson)));
          expect(badSchemaRegistry, isNot(equals(validBundle.registryJson)));
          const String minimalRuleset =
              '{"schemaVersion":"1.1.0","rulesetVersion":"0.0.1","generatedAt":"2026-11-25",'
              '"urlShorteners":["bit.ly"],"deceptivePathKeywords":["login"],'
              '"patterns":{"credentialSolicitation":{"maxInterveningTokens":4,'
              '"transmitActions":["send"],"entryActions":["enter"],'
              '"specificAuthObjects":["otp"],"genericCodeObjects":["code"],'
              '"cardDataObjects":["cvv"],"allowedInterveningTokens":["your"],'
              '"genericCodeExclusions":["promo"],"docHeadExclusions":["policy"],'
              '"directNegators":["never"],"scammerSubjectNouns":["scammers"],'
              '"exactTransmitPhrases":["read back"],"exactEntryAuthPhrases":["verify credentials"],'
              '"exactEntryCardPhrases":["card details"]},'
              '"antiScamEducationalExclusion":["never"],'
              '"manipulativeUrgency":["now"],"suspiciousPaymentDemand":["pay"],'
              '"remoteAccessLure":["anydesk"],"institutionImpersonationCues":["bank"]}}';

          final List<EngineAssetBundle> invalidBundles = <EngineAssetBundle>[
            // Truncated PSL (`gr` only)
            EngineAssetBundle(
              pslData:
                  '===BEGIN ICANN DOMAINS===\ngr\n===END ICANN DOMAINS===\n',
              confusablesTsv: validBundle.confusablesTsv,
              rulesetJson: validBundle.rulesetJson,
              registryJson: validBundle.registryJson,
            ),
            // Malformed PSL rule syntax (`*not_a_rule!`)
            EngineAssetBundle(
              pslData: '${validBundle.pslData}\n*not_a_rule!\n',
              confusablesTsv: validBundle.confusablesTsv,
              rulesetJson: validBundle.rulesetJson,
              registryJson: validBundle.registryJson,
            ),
            // Truncated 1-row confusables TSV
            EngineAssetBundle(
              pslData: validBundle.pslData,
              confusablesTsv: '03BF\to\n',
              rulesetJson: validBundle.rulesetJson,
              registryJson: validBundle.registryJson,
            ),
            // Impossible calendar date `2026-11-99`
            EngineAssetBundle(
              pslData: validBundle.pslData,
              confusablesTsv: validBundle.confusablesTsv,
              rulesetJson: validBundle.rulesetJson,
              registryJson: badDateRegistry,
            ),
            // Impossible calendar date `2026-02-30`
            EngineAssetBundle(
              pslData: validBundle.pslData,
              confusablesTsv: validBundle.confusablesTsv,
              rulesetJson: validBundle.rulesetJson,
              registryJson: feb30Registry,
            ),
            // Unsupported registry schemaVersion
            EngineAssetBundle(
              pslData: validBundle.pslData,
              confusablesTsv: validBundle.confusablesTsv,
              rulesetJson: validBundle.rulesetJson,
              registryJson: badSchemaRegistry,
            ),
            // Unsupported ruleset schemaVersion
            EngineAssetBundle(
              pslData: validBundle.pslData,
              confusablesTsv: validBundle.confusablesTsv,
              rulesetJson: badSchemaRuleset,
              registryJson: validBundle.registryJson,
            ),
            // Truncated 1-phrase ruleset
            EngineAssetBundle(
              pslData: validBundle.pslData,
              confusablesTsv: validBundle.confusablesTsv,
              rulesetJson: minimalRuleset,
              registryJson: validBundle.registryJson,
            ),
          ];

          for (final EngineAssetBundle bad in invalidBundles) {
            final SigouraEngine badEngine = SigouraEngine.fromAssetStrings(
              bad,
              expectedDigests: ExpectedAssetDigests(
                pslSha256: sha256HexUtf8(bad.pslData),
                confusablesSha256: sha256HexUtf8(bad.confusablesTsv),
                rulesetSha256: sha256HexUtf8(bad.rulesetJson),
                registrySha256: sha256HexUtf8(bad.registryJson),
              ),
            );
            expect(badEngine.hasAssetIntegrityError, isTrue);
            final AnalysisResult res = run(
              'Reminder: your dental appointment is scheduled for tomorrow at 10:00 AM.',
              customEngine: badEngine,
            );
            expect(res.riskLevel, equals(RiskLevel.caution));
            expect(res.hadInternalError, isTrue);
            expect(allRuleIds(res), contains('ASSET_INTEGRITY_ERROR'));
          }
        },
      );
    },
  );

  group(
    'R1-08 — Zero secret/canary/control-char leakage in results, params & checkpoints',
    () {
      test(
        'query tokens, fragments, userinfo passwords, data: payloads, and bidi controls never appear anywhere in output',
        () async {
          final List<({String input, List<String> forbiddenSubstrings})>
          cases = <({String input, List<String> forbiddenSubstrings})>[
            (
              input:
                  'https://synthgov.gr/login?otp=SYNTHETIC_CANARY#PRIVATE_MARKER',
              forbiddenSubstrings: <String>[
                'SYNTHETIC_CANARY',
                'PRIVATE_MARKER',
                'otp=',
                '/login',
              ],
            ),
            (
              input: 'https://user:SECRET_CANARY@sample.invalid/secret/path',
              forbiddenSubstrings: <String>[
                'SECRET_CANARY',
                'user:',
                '/secret',
              ],
            ),
            (
              input: 'data:text/html,SECRET_PAYLOAD',
              forbiddenSubstrings: <String>['SECRET_PAYLOAD', 'text/html'],
            ),
            (
              input: 'https://evil.example/\u202Egpj.exe?tok=BIDI_CANARY',
              forbiddenSubstrings: <String>['\u202E', 'BIDI_CANARY', 'gpj.exe'],
            ),
          ];

          for (final c in cases) {
            final List<String> checkpointSerialized = <String>[];
            final AnalysisResult res = engine.analyze(
              AnalysisRequest(rawText: c.input, referenceTimeUtc: refDate),
              onHighRiskCheckpoint: (EvidenceItem item) {
                checkpointSerialized.add(jsonEncode(item.toWireMap()));
              },
            );
            final String wireDump = jsonEncode(res.toWireMap());
            final String combined =
                '$wireDump ${checkpointSerialized.join(' ')}';
            for (final String forbidden in c.forbiddenSubstrings) {
              expect(
                combined.contains(forbidden),
                isFalse,
                reason:
                    'Forbidden sensitive/control substring "$forbidden" leaked for input "${c.input}" in: $combined',
              );
            }
          }

          // Also verify timeout checkpoint path in BoundedEngineRunner never leaks userinfo secrets.
          final BoundedEngineRunner runner = BoundedEngineRunner(
            bundle: validBundle,
            expectedDigests: validDigests,
            budgets: const ExecutionBudgets(
              timeout: Duration(milliseconds: 300),
            ),
          );
          final AnalysisResult timedOutRes = await runner.analyzeBounded(
            AnalysisRequest(
              rawText:
                  'https://user:TIMEOUT_SECRET_CANARY@sample.invalid/path?otp=TIMEOUT_OTP',
              referenceTimeUtc: refDate,
            ),
            testOnlyStallAfterUrlStage: const Duration(seconds: 2),
          );
          expect(timedOutRes.riskLevel, equals(RiskLevel.highRisk));
          final String timedOutWire = jsonEncode(timedOutRes.toWireMap());
          expect(timedOutWire.contains('TIMEOUT_SECRET_CANARY'), isFalse);
          expect(timedOutWire.contains('TIMEOUT_OTP'), isFalse);
        },
      );
    },
  );

  group(
    'R1-09 — BoundedEngineRunner pre-spawn caps, listener cleanup & verified worker exit',
    () {
      test(
        'cancellation listener is removed on normal completion, timeout, and cancellation (zero leak)',
        () async {
          final BoundedEngineRunner runner = BoundedEngineRunner(
            bundle: validBundle,
            expectedDigests: validDigests,
            budgets: const ExecutionBudgets(timeout: Duration(seconds: 3)),
          );
          final AnalysisCancellationToken sharedToken =
              AnalysisCancellationToken();

          // 1. Normal completion cleans up listener.
          final Completer<void> normalExit = Completer<void>();
          final AnalysisResult ok = await runner.analyzeBounded(
            AnalysisRequest(
              rawText: 'https://www.hellasbank.gr/odigies',
              referenceTimeUtc: refDate,
            ),
            cancellationToken: sharedToken,
            testOnlyWorkerExitCompleter: normalExit,
          );
          expect(ok.riskLevel, equals(RiskLevel.noIndicatorsDetected));
          expect(sharedToken.debugListenerCount, equals(0));
          await normalExit.future.timeout(const Duration(seconds: 2));

          // 2. Timeout cleans up listener AND actually terminates the worker Isolate.
          final BoundedEngineRunner shortRunner = BoundedEngineRunner(
            bundle: validBundle,
            expectedDigests: validDigests,
            budgets: const ExecutionBudgets(
              timeout: Duration(milliseconds: 250),
            ),
          );
          final Completer<void> timeoutExit = Completer<void>();
          final AnalysisResult timedOut = await shortRunner.analyzeBounded(
            AnalysisRequest(
              rawText: 'Reminder: your appointment is tomorrow at 10:00 AM.',
              referenceTimeUtc: refDate,
            ),
            cancellationToken: sharedToken,
            testOnlyStallBeforeUrlStage: const Duration(seconds: 3),
            testOnlyWorkerExitCompleter: timeoutExit,
          );
          expect(timedOut.timedOut, isTrue);
          expect(sharedToken.debugListenerCount, equals(0));
          await timeoutExit.future.timeout(const Duration(seconds: 2));

          // 3. Immediate cancellation during pending Isolate.spawn kills late worker cleanly.
          final AnalysisCancellationToken raceToken =
              AnalysisCancellationToken();
          final Completer<void> raceExit = Completer<void>();
          final Future<AnalysisResult> raceFuture = runner.analyzeBounded(
            AnalysisRequest(
              rawText: 'Reminder: your appointment is tomorrow at 10:00 AM.',
              referenceTimeUtc: refDate,
            ),
            cancellationToken: raceToken,
            testOnlyStallBeforeUrlStage: const Duration(seconds: 3),
            testOnlyWorkerExitCompleter: raceExit,
          );
          // Cancel synchronously while `Isolate.spawn` is in flight!
          raceToken.cancel();
          final AnalysisResult raceRes = await raceFuture;
          expect(raceRes.riskLevel, equals(RiskLevel.caution));
          expect(allRuleIds(raceRes), contains('ANALYSIS_CANCELLED_PARTIAL'));
          expect(raceToken.debugListenerCount, equals(0));
          await raceExit.future.timeout(const Duration(seconds: 2));
        },
      );

      test(
        'rejects oversized asset bundle before spawning worker and caps oversized input transfer cleanly',
        () async {
          final BoundedEngineRunner tightAssetRunner = BoundedEngineRunner(
            bundle: validBundle,
            expectedDigests: validDigests,
            budgets: const ExecutionBudgets(maxTotalAssetBytes: 1024),
          );
          final AnalysisResult assetFail = await tightAssetRunner
              .analyzeBounded(
                AnalysisRequest(
                  rawText: 'https://www.hellasbank.gr/odigies',
                  referenceTimeUtc: refDate,
                ),
              );
          expect(assetFail.riskLevel, equals(RiskLevel.caution));
          expect(assetFail.hadInternalError, isTrue);
          expect(allRuleIds(assetFail), contains('ASSET_INTEGRITY_ERROR'));

          // Oversized input (>16,384 chars) is capped before Isolate transfer and
          // still discloses partial truncation.
          final BoundedEngineRunner runner = BoundedEngineRunner(
            bundle: validBundle,
            expectedDigests: validDigests,
            budgets: const ExecutionBudgets(timeout: Duration(seconds: 3)),
          );
          final AnalysisResult bigRes = await runner.analyzeBounded(
            AnalysisRequest(rawText: 'A' * 200000, referenceTimeUtc: refDate),
          );
          expect(bigRes.riskLevel, equals(RiskLevel.caution));
          expect(bigRes.isPartialAnalysis, isTrue);
          expect(
            allRuleIds(bigRes),
            contains('INPUT_TRUNCATED_PARTIAL_ANALYSIS'),
          );
        },
      );
    },
  );

  group(
    'R1-10 — Greek final-sigma/diacritic ruleset matching & benign OTP/AnyDesk precision',
    () {
      test(
        'Greek active OTP + urgency with accented vowels and final sigma -> HIGH_RISK (exact review probe)',
        () {
          final AnalysisResult res = run(
            'Στείλτε τον κωδικό σας εντός 2 ωρών.',
          );
          expect(res.riskLevel, equals(RiskLevel.highRisk));
          expect(
            allRuleIds(res),
            contains('SE_OTP_OR_CREDENTIAL_SOLICITATION'),
          );
          expect(allRuleIds(res), contains('SE_MANIPULATIVE_URGENCY'));
          expect(allRuleIds(res), contains('COMPOUND_CREDENTIAL_HARVESTING'));
        },
      );

      test(
        'benign Greek informational OTP notice (with or without official URL) -> NO_INDICATORS_DETECTED',
        () {
          expect(
            run(
              'Χρησιμοποιήσατε έναν κωδικό OTP για τη σύνδεσή σας.',
            ).riskLevel,
            equals(RiskLevel.noIndicatorsDetected),
          );
          expect(
            run(
              'Χρησιμοποιήσατε έναν κωδικό OTP για τη σύνδεσή σας στο https://www.hellasbank.gr/odigies',
            ).riskLevel,
            equals(RiskLevel.noIndicatorsDetected),
          );
        },
      );

      test(
        'neutral AnyDesk article with unknown link -> CAUTION (NOT HIGH_RISK remote-access scam)',
        () {
          final AnalysisResult res = run(
            'Διαβάστε οδηγό για το AnyDesk στο https://tech-blog.example/guide',
          );
          expect(res.riskLevel, equals(RiskLevel.caution));
          expect(allRuleIds(res), contains('URL_UNKNOWN_DOMAIN'));
          expect(allRuleIds(res), isNot(contains('SE_REMOTE_ACCESS_LURE')));
          expect(
            allRuleIds(res),
            isNot(contains('COMPOUND_REMOTE_ACCESS_SCAM')),
          );
        },
      );
    },
  );

  group('R1-11 — Unsupported script & unsupported Latin-script language coverage', () {
    test(
      'unsupported Cyrillic prose paired with official URL -> CAUTION (never NO_INDICATORS_DETECTED)',
      () {
        final AnalysisResult res = run(
          'Отправьте свой код подтверждения немедленно https://synthgov.gr/info',
        );
        expect(res.riskLevel, equals(RiskLevel.caution));
        expect(
          allRuleIds(res),
          contains('INPUT_UNSUPPORTED_LANGUAGE_OR_SCRIPT'),
        );
      },
    );

    test(
      'unsupported French/German/Spanish Latin-script prose -> CAUTION (never NO_INDICATORS_DETECTED)',
      () {
        final AnalysisResult fr = run(
          'Rappel: votre rendez-vous est confirmé pour demain à 10h00.',
        );
        expect(fr.riskLevel, equals(RiskLevel.caution));
        expect(
          allRuleIds(fr),
          contains('INPUT_UNSUPPORTED_OR_UNRECOGNIZED_LANGUAGE'),
        );

        final AnalysisResult de = run(
          'Bitte bestätigen Sie Ihren Termin für morgen um 10:00 Uhr.',
        );
        expect(de.riskLevel, equals(RiskLevel.caution));
        expect(
          allRuleIds(de),
          contains('INPUT_UNSUPPORTED_OR_UNRECOGNIZED_LANGUAGE'),
        );
      },
    );

    test(
      'negative control: benign English & Greek prose remain NO_INDICATORS_DETECTED',
      () {
        expect(
          run(
            'Reminder: your dental appointment is scheduled for tomorrow at 10:00 AM.',
          ).riskLevel,
          equals(RiskLevel.noIndicatorsDetected),
        );
        expect(
          run(
            'Το δέμα σας έφτασε στο κατάστημα παραλαβής και σας περιμένει.',
          ).riskLevel,
          equals(RiskLevel.noIndicatorsDetected),
        );
      },
    );
  });

  group(
    'R1-12 — Legitimate www Greek IDN & private-suffix brand-subdomain impersonation',
    () {
      test(
        'https://www.παράδειγμα.gr/ωράριο -> CAUTION (URL_UNKNOWN_SINGLE_SCRIPT_IDN, NOT HIGH_RISK mixed-script)',
        () {
          final AnalysisResult res = run('https://www.παράδειγμα.gr/ωράριο');
          expect(res.riskLevel, equals(RiskLevel.caution));
          expect(allRuleIds(res), contains('URL_UNKNOWN_SINGLE_SCRIPT_IDN'));
          expect(
            allRuleIds(res),
            isNot(contains('URL_HOMOGLYPH_MIXED_SCRIPT')),
          );
        },
      );

      test(
        'private-suffix hosting abuse (https://hellasbank.gr.blogspot.com/notice) -> HIGH_RISK misleading brand subdomain',
        () {
          final AnalysisResult res = run(
            'https://hellasbank.gr.blogspot.com/notice',
          );
          expect(res.riskLevel, equals(RiskLevel.highRisk));
          expect(allRuleIds(res), contains('URL_MISLEADING_BRAND_SUBDOMAIN'));
        },
      );
    },
  );

  group(
    'R1-14 — Oversized whitespace-only input discloses partial truncation',
    () {
      test(
        '16,400 spaces returns CAUTION with isPartialAnalysis == true and INPUT_TRUNCATED_PARTIAL_ANALYSIS',
        () {
          final AnalysisResult res = run(' ' * 16400);
          expect(res.riskLevel, equals(RiskLevel.caution));
          expect(res.isPartialAnalysis, isTrue);
          expect(allRuleIds(res), contains('INPUT_TRUNCATED_PARTIAL_ANALYSIS'));
          expect(allRuleIds(res), contains('INPUT_EMPTY_OR_WHITESPACE'));
        },
      );
    },
  );
}
