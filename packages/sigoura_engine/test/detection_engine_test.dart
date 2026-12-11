import 'dart:io';

import 'package:sigoura_engine/sigoura_engine.dart';
import 'package:test/test.dart';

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
  });

  AnalysisResult run(String text, {DateTime? nowUtc}) {
    return engine.analyze(
      AnalysisRequest(rawText: text, referenceTimeUtc: nowUtc ?? refDate),
    );
  }

  List<String> allRuleIds(AnalysisResult r) {
    return <String>[
      ...r.observedEvidence.map((EvidenceItem e) => e.ruleId),
      ...r.heuristicInferences.map((EvidenceItem e) => e.ruleId),
      ...r.unavailableVerifications.map((EvidenceItem e) => e.ruleId),
    ];
  }

  group('Immutability & determinism invariants', () {
    test('result and evidence collections are genuinely immutable', () {
      final AnalysisResult res = run(
        'Επείγον: στείλτε τον κωδικό OTP άμεσα στο https://evil.example/login',
      );
      expect(
        () => res.observedEvidence.add(
          EvidenceItem(
            ruleId: 'MUTATE',
            signalType: SignalType.observedEvidence,
            severity: EvidenceSeverity.info,
            localizationKey: 'x',
          ),
        ),
        throwsUnsupportedError,
      );
      expect(() => res.heuristicInferences.clear(), throwsUnsupportedError);
      expect(
        () => res.unavailableVerifications.clear(),
        throwsUnsupportedError,
      );
      expect(
        () => res.observedEvidence.first.params['injected'] = 'bad',
        throwsUnsupportedError,
      );
    });

    test('identical input produces deterministic identical results', () {
      const String sample =
          'HellasBank: Ο λογαριασμός σας θα μπλοκαριστεί εντός 24 ωρών. '
          'Εισάγετε τον κωδικό OTP στο https://hellasbank.gr.verify-now.example/login';
      final AnalysisResult first = run(sample);
      final AnalysisResult second = run(sample);
      expect(first.riskLevel, equals(second.riskLevel));
      expect(allRuleIds(first), equals(allRuleIds(second)));
      expect(first.toWireMap(), equals(second.toWireMap()));
    });
  });

  group('False-positive resistance (7 mandatory benign classes)', () {
    test(
      'benign invoice reminder with ordinary amount & due date -> NO_INDICATORS_DETECTED',
      () {
        final AnalysisResult res = run(
          'Υπενθύμιση: ο μηνιαίος λογαριασμός #1042 ποσού 48,50€ λήγει στις 30/11.',
        );
        expect(res.riskLevel, RiskLevel.noIndicatorsDetected);
      },
    );

    test('benign appointment reminder -> NO_INDICATORS_DETECTED', () {
      final AnalysisResult res = run(
        'Reminder: your dental appointment is scheduled for tomorrow at 10:00 AM.',
      );
      expect(res.riskLevel, RiskLevel.noIndicatorsDetected);
    });

    test(
      'legitimate delivery notification without fee or unknown link -> NO_INDICATORS_DETECTED',
      () {
        final AnalysisResult res = run(
          'Το δέμα σας έφτασε στο κατάστημα παραλαβής και σας περιμένει.',
        );
        expect(res.riskLevel, RiskLevel.noIndicatorsDetected);
      },
    );

    test('educational scam warning mentioning OTPs -> NO_INDICATORS_DETECTED', () {
      final AnalysisResult res = run(
        'Ενημέρωση ασφαλείας: οι απατεώνες ζητούν κωδικούς OTP. Μην μοιραστείτε ποτέ τον κωδικό σας.',
      );
      expect(res.riskLevel, RiskLevel.noIndicatorsDetected);

      final AnalysisResult enEdu = run(
        'Security reminder: fraudsters ask for your OTP. Never share your OTP with anyone.',
      );
      expect(enEdu.riskLevel, RiskLevel.noIndicatorsDetected);
    });

    test(
      'legitimate informational OTP notice without solicitation -> NO_INDICATORS_DETECTED',
      () {
        final AnalysisResult res = run(
          'Your one-time verification code is 482910. Never share this code with anyone.',
        );
        expect(res.riskLevel, RiskLevel.noIndicatorsDetected);
      },
    );

    test(
      'legitimate single-script Greek IDN without brand collision -> CAUTION (never HIGH_RISK homoglyph)',
      () {
        final AnalysisResult res = run(
          'Δείτε το μενού μας στο https://παράδειγμα.gr/menu',
        );
        expect(res.riskLevel, RiskLevel.caution);
        expect(allRuleIds(res), contains('URL_UNKNOWN_SINGLE_SCRIPT_IDN'));
        expect(allRuleIds(res), isNot(contains('URL_HOMOGLYPH_MIXED_SCRIPT')));
      },
    );

    test(
      'short protected brand (<5 chars) does not false-positive on coincidental short domain',
      () {
        // Fixture has `abx.gr` (< 5 chars). `aby.gr` is edit distance 1 away,
        // MUST NOT be falsely flagged as look-alike impersonation!
        final AnalysisResult res = run(
          'Επισκεφθείτε την ιστοσελίδα μας στο https://aby.gr/info',
        );
        expect(res.riskLevel, RiskLevel.caution);
        expect(allRuleIds(res), contains('URL_UNKNOWN_DOMAIN'));
        expect(
          allRuleIds(res),
          isNot(contains('URL_LOOKALIKE_DOMAIN_SIMILARITY')),
        );
      },
    );
  });

  group('Greek, Greeklish & English social engineering & compound rules', () {
    test('Greek OTP + urgency + spoofed link -> HIGH_RISK', () {
      final AnalysisResult res = run(
        'Ο λογαριασμός σας θα μπλοκαριστεί εντός 24 ωρών! '
        'Στείλτε τον κωδικό OTP στο https://verify-hellas.example/otp',
      );
      expect(res.riskLevel, RiskLevel.highRisk);
      expect(allRuleIds(res), contains('COMPOUND_CREDENTIAL_HARVESTING'));
    });

    test(
      'Greeklish + leetspeak credential & urgency lure -> HIGH_RISK (URL untouched)',
      () {
        const String input =
            'Anastoli logariasmou entos 24 wron! Eisagete ton k0diko OTP sto https://check-101.example/login';
        // Confirm URL extraction preserves `101` without prose leetspeak mutation.
        final UrlExtractionResult extracted = UrlAnalyzer.extractUrls(
          input,
          maxUrls: 20,
        );
        expect(
          extracted.spans.single.rawToken,
          equals('https://check-101.example/login'),
        );
        final AnalysisResult res = run(input);
        expect(res.riskLevel, RiskLevel.highRisk);
        // Revised per AC-UX-04: user-derived URLs are never echoed into results.
        expect(res.toWireMap().toString().contains('check-101'), isFalse);
      },
    );

    test('English customs fee + urgency -> HIGH_RISK', () {
      final AnalysisResult res = run(
        'Final warning: your parcel will be returned to sender unless you pay customs fee at https://parcel-pay.example',
      );
      expect(res.riskLevel, RiskLevel.highRisk);
      expect(allRuleIds(res), contains('COMPOUND_SUSPICIOUS_PAYMENT_SCAM'));
    });

    test(
      'Remote access app lure (AnyDesk) + institution impersonation -> HIGH_RISK',
      () {
        final AnalysisResult res = run(
          'Εθνική Τράπεζα: εγκαταστήστε το AnyDesk για να προστατεύσουμε τον λογαριασμό σας.',
        );
        expect(res.riskLevel, RiskLevel.highRisk);
        expect(allRuleIds(res), contains('COMPOUND_REMOTE_ACCESS_SCAM'));
      },
    );

    test(
      'Single urgency heuristic without compound demand or suspicious URL -> CAUTION (no blanket escalation)',
      () {
        final AnalysisResult res = run(
          'Τελευταία προειδοποίηση για την υποβολή της αίτησής σας στο σεμινάριο.',
        );
        expect(res.riskLevel, RiskLevel.caution);
        expect(allRuleIds(res), contains('SE_MANIPULATIVE_URGENCY'));
      },
    );
  });

  group(
    'Registry exact-host, authorized-subdomain, staleness & compromised official host',
    () {
      test(
        'exact verified official host without scam lures -> NO_INDICATORS_DETECTED',
        () {
          final AnalysisResult res = run(
            'Μπορείτε να διαβάσετε τις οδηγίες στο https://www.hellasbank.gr/odigies',
          );
          expect(res.riskLevel, RiskLevel.noIndicatorsDetected);
          expect(allRuleIds(res), contains('REGISTRY_EXACT_HOST_MATCH'));
        },
      );

      test(
        'unauthorized subdomain on exact-only registry entry -> CAUTION (eTLD+1 alone NOT sufficient)',
        () {
          // `hellasbank.gr` has authorizedSubdomainSuffixes: []
          final AnalysisResult res = run(
            'Δείτε το αρχείο στο https://user-uploads.hellasbank.gr/doc',
          );
          expect(res.riskLevel, RiskLevel.caution);
          expect(allRuleIds(res), contains('URL_UNKNOWN_DOMAIN'));
          expect(allRuleIds(res), isNot(contains('REGISTRY_EXACT_HOST_MATCH')));
        },
      );

      test('explicitly authorized subdomain matches registry policy', () {
        // `synthgov.gr` has authorizedSubdomainSuffixes: ["synthgov.gr"]
        final AnalysisResult res = run(
          'Επίσημη ανακοίνωση στο https://services.synthgov.gr/info',
        );
        expect(res.riskLevel, RiskLevel.noIndicatorsDetected);
        expect(
          allRuleIds(res),
          contains('REGISTRY_AUTHORIZED_SUBDOMAIN_MATCH'),
        );
      });

      test(
        'stale registry entry (>180 days verifiedAt) downgrades official host match to CAUTION',
        () {
          // `oldutility.gr` verifiedAt = 2025-01-15 (> 600 days old at 2026-11-25)
          final AnalysisResult res = run(
            'Πληροφορίες λογαριασμού στο https://www.oldutility.gr/info',
          );
          expect(res.riskLevel, RiskLevel.caution);
          expect(allRuleIds(res), contains('REGISTRY_EXACT_HOST_MATCH'));
          expect(allRuleIds(res), contains('REGISTRY_ENTRY_STALE'));
          expect(res.metadata.staleRegistryEntryCount, greaterThanOrEqualTo(1));
        },
      );

      test(
        'official host combined with active OTP solicitation -> HIGH_RISK (never trusted as safe)',
        () {
          final AnalysisResult res = run(
            'Επείγον: στείλτε τον κωδικό OTP και το PIN σας μέσω https://www.hellasbank.gr/support',
          );
          expect(res.riskLevel, RiskLevel.highRisk);
          expect(allRuleIds(res), contains('REGISTRY_EXACT_HOST_MATCH'));
          expect(allRuleIds(res), contains('COMPOUND_CREDENTIAL_HARVESTING'));
        },
      );

      test(
        'Deferred Item 2: institution mention + unrelated link requires corroboration for HIGH_RISK',
        () {
          // Uncorroborated news/discussion mention -> CAUTION, not HIGH_RISK!
          final AnalysisResult uncorroborated = run(
            'Διαβάστε το σημερινό άρθρο για την HellasBank στο https://news-blog.example/article',
          );
          expect(uncorroborated.riskLevel, RiskLevel.caution);
          expect(
            allRuleIds(uncorroborated),
            contains('BRAND_DOMAIN_MISMATCH_UNCORROBORATED'),
          );

          // Corroborated with deceptive login path -> HIGH_RISK!
          final AnalysisResult corroborated = run(
            'HellasBank: κάντε είσοδο στο https://portal-check.example/login/verify',
          );
          expect(corroborated.riskLevel, RiskLevel.highRisk);
          expect(
            allRuleIds(corroborated),
            contains('BRAND_IMPERSONATION_DOMAIN_MISMATCH'),
          );
        },
      );
    },
  );

  group('Deceptive path and query keyword boundaries', () {
    for (final (input, cautionEvidence, highEvidence) in [
      (
        'https://192.0.2.10/shopping',
        'URL_NUMERIC_OR_IP_HOST',
        'URL_IP_HOST_CREDENTIAL_LURE',
      ),
      (
        'https://oldutilty.gr/cardiology',
        'URL_LOOKALIKE_DOMAIN_SIMILARITY',
        'COMPOUND_CORROBORATED_LOOKALIKE_DOMAIN',
      ),
      (
        'HellasBank: https://reference.invalid/define',
        'BRAND_DOMAIN_MISMATCH_UNCORROBORATED',
        'BRAND_IMPERSONATION_DOMAIN_MISMATCH',
      ),
      (
        'https://192.0.2.10/help?topic=shopping&section=cardiology',
        'URL_NUMERIC_OR_IP_HOST',
        'URL_IP_HOST_CREDENTIAL_LURE',
      ),
      (
        'https://192.0.2.10/help?next=steps%2Flogin',
        'URL_NUMERIC_OR_IP_HOST',
        'URL_IP_HOST_CREDENTIAL_LURE',
      ),
    ]) {
      test('$input lacks path corroboration', () {
        final AnalysisResult result = run(input);
        final List<String> evidence = allRuleIds(result);
        expect(
          result.riskLevel,
          RiskLevel.caution,
          reason: evidence.join(', '),
        );
        expect(evidence, contains(cautionEvidence));
        expect(evidence, isNot(contains(highEvidence)));
      });
    }

    test('literal path and query separators preserve genuine keywords', () {
      for (final String path in [
        '/verify-pin',
        '/card/update',
        '/confirm_otp',
        '/update-password',
        '/login',
        '/shopping/pin',
        '/sign-in.php',
        '/step_otp',
        '/help?view=summary&step=otp',
        '/help?step=otp+status',
      ]) {
        final AnalysisResult result = run('https://192.0.2.10$path');
        expect(result.riskLevel, RiskLevel.highRisk, reason: path);
        expect(allRuleIds(result), contains('URL_IP_HOST_CREDENTIAL_LURE'));
      }
    });

    test('structural and credential evidence retain HIGH_RISK precedence', () {
      final AnalysisResult spoof = run(
        'https://hellasbank.gr@reference.invalid/shopping',
      );
      expect(spoof.riskLevel, RiskLevel.highRisk);
      expect(allRuleIds(spoof), contains('URL_USERINFO_SPOOF'));

      final AnalysisResult request = run(
        'Send us your OTP at https://192.0.2.10/shopping',
      );
      expect(request.riskLevel, RiskLevel.highRisk);
      expect(
        allRuleIds(request),
        containsAll(<String>[
          'URL_NUMERIC_OR_IP_HOST',
          'SE_OTP_OR_CREDENTIAL_SOLICITATION',
          'COMPOUND_IP_HOST_PHISHING',
          'COMPOUND_CREDENTIAL_HARVESTING',
        ]),
      );
      expect(
        allRuleIds(request),
        isNot(contains('URL_IP_HOST_CREDENTIAL_LURE')),
      );
    });
  });

  group(
    'URL spoofing, Unicode homoglyphs, malformed/ambiguous URLs, IPs & shorteners',
    () {
      test('Greek & Cyrillic homoglyph spoofs -> HIGH_RISK', () {
        final AnalysisResult greekSpoof = run(
          'Είσοδος στο https://synthg\u03BFv.gr/login',
        );
        expect(greekSpoof.riskLevel, RiskLevel.highRisk);
        expect(
          allRuleIds(greekSpoof),
          anyOf(
            contains('URL_HOMOGLYPH_MIXED_SCRIPT'),
            contains('URL_HOMOGLYPH_BRAND_SPOOF'),
          ),
        );

        final AnalysisResult cyrSpoof = run(
          'Check https://h\u0435ll\u0430sbank.gr/account',
        );
        expect(cyrSpoof.riskLevel, RiskLevel.highRisk);
      });

      test('misleading brand subdomain -> HIGH_RISK', () {
        final AnalysisResult res = run(
          'https://hellasbank.gr.account-verify.example/step1',
        );
        expect(res.riskLevel, RiskLevel.highRisk);
        expect(allRuleIds(res), contains('URL_MISLEADING_BRAND_SUBDOMAIN'));
      });

      test(
        'long brand typo (>=8 chars) -> CAUTION standalone, HIGH_RISK when corroborated',
        () {
          // Non-bank `oldutility` (10 chars) vs `oldutilty` (edit distance 1,
          // ratio 0.10 <= 0.20). Bank misspellings escalate alone.
          final AnalysisResult standalone = run('https://oldutilty.gr/about');
          expect(standalone.riskLevel, RiskLevel.caution);
          expect(
            allRuleIds(standalone),
            contains('URL_LOOKALIKE_DOMAIN_SIMILARITY'),
          );

          final AnalysisResult corroborated = run(
            'https://oldutilty.gr/login-verify',
          );
          expect(corroborated.riskLevel, RiskLevel.highRisk);
          expect(
            allRuleIds(corroborated),
            contains('COMPOUND_CORROBORATED_LOOKALIKE_DOMAIN'),
          );
        },
      );

      test(
        '@ userinfo, backslash authority spoof, bidi override, executable scheme -> HIGH_RISK',
        () {
          expect(
            run('https://www.hellasbank.gr@evil.example/login').riskLevel,
            RiskLevel.highRisk,
          );
          expect(
            run(r'http://www.hellasbank.gr\@evil.example/login').riskLevel,
            RiskLevel.highRisk,
          );
          expect(
            run('https://evil.example/\u202Egpj.exe').riskLevel,
            RiskLevel.highRisk,
          );
          expect(run('javascript:alert(1)').riskLevel, RiskLevel.highRisk);
        },
      );

      test(
        'malformed URLs, Unicode separators, percent-encoded host & non-standard ports never reassure',
        () {
          expect(
            run('https://[broken-ipv6/login').riskLevel,
            RiskLevel.caution,
          );
          expect(
            run('https://example.com:99999/test').riskLevel,
            RiskLevel.caution,
          );
          expect(
            run('https://xn--invalid---punycode.gr/a').riskLevel,
            RiskLevel.caution,
          );
          expect(run('https://example%ZZ.com/a').riskLevel, RiskLevel.caution);
          expect(
            run('https://hellasbank%2egr.evil.example/a').riskLevel,
            RiskLevel.highRisk,
          );
          expect(
            run('https://synthgov\u3002gr/info').riskLevel,
            RiskLevel.highRisk,
          );
          expect(
            run('https://unknown.example:8443/page').riskLevel,
            RiskLevel.caution,
          );
        },
      );

      test('IPv4, IPv6, decimal, hex & octal numeric IP hosts', () {
        // Standalone numeric IP -> CAUTION; with deceptive login path -> HIGH_RISK.
        expect(run('http://192.0.2.10/info').riskLevel, RiskLevel.caution);
        expect(run('http://3232235777/login').riskLevel, RiskLevel.highRisk);
        expect(run('http://0x7f000001/verify').riskLevel, RiskLevel.highRisk);
        expect(run('http://0177.0.0.1/account').riskLevel, RiskLevel.highRisk);
        expect(run('http://[2001:db8::1]/login').riskLevel, RiskLevel.highRisk);
      });

      test(
        'URL shortener alone -> CAUTION; shortener + urgency/OTP -> HIGH_RISK',
        () {
          final AnalysisResult alone = run(
            'Δείτε τη σελίδα εδώ https://bit.ly/synth123',
          );
          expect(alone.riskLevel, RiskLevel.caution);
          expect(allRuleIds(alone), contains('URL_SHORTENER_OPAQUE'));
          expect(
            allRuleIds(alone),
            contains('URL_SHORTENER_REDIRECT_UNAVAILABLE'),
          );

          final AnalysisResult withLure = run(
            'Επείγον: ο λογαριασμός σας θα μπλοκαριστεί. Εισάγετε τον κωδικό OTP στο https://bit.ly/synth123',
          );
          expect(withLure.riskLevel, RiskLevel.highRisk);
        },
      );

      test(
        'empty, ambiguous/short, binary, and unsupported-script inputs default to CAUTION',
        () {
          expect(run('').riskLevel, RiskLevel.caution);
          expect(run('   \n\t ').riskLevel, RiskLevel.caution);
          expect(run('Πάρε με').riskLevel, RiskLevel.caution);
          expect(run('6900000000').riskLevel, RiskLevel.caution);
          expect(run('hello\u0000\u0007binary').riskLevel, RiskLevel.caution);
          expect(run('これはテストメッセージです確認してください').riskLevel, RiskLevel.caution);
        },
      );
    },
  );

  group(
    'Partial analysis, asset corruption, engine exceptions & bounded Isolate execution',
    () {
      test(
        'oversized benign text -> CAUTION partial; oversized with HIGH_RISK prefix -> preserves HIGH_RISK + partial',
        () {
          final String oversizedBenign =
              'Benign synthetic prose. ' * 900; // >16,384 chars
          final AnalysisResult benignRes = run(oversizedBenign);
          expect(benignRes.riskLevel, RiskLevel.caution);
          expect(benignRes.isPartialAnalysis, isTrue);
          expect(
            allRuleIds(benignRes),
            contains('INPUT_TRUNCATED_PARTIAL_ANALYSIS'),
          );

          final String oversizedHigh =
              'https://www.hellasbank.gr@evil.example/login ${'A ' * 10000}';
          final AnalysisResult highRes = run(oversizedHigh);
          expect(highRes.riskLevel, RiskLevel.highRisk);
          expect(highRes.isPartialAnalysis, isTrue);
          expect(
            allRuleIds(highRes),
            contains('INPUT_TRUNCATED_PARTIAL_ANALYSIS'),
          );
        },
      );

      test(
        'exceeding max URL count (>20) sets isPartialAnalysis and never reassures',
        () {
          final String manyUrls = List<String>.generate(
            25,
            (int i) => 'https://www.hellasbank.gr/page$i',
          ).join(' ');
          final AnalysisResult res = run(manyUrls);
          expect(res.isPartialAnalysis, isTrue);
          expect(res.riskLevel, RiskLevel.caution);
          expect(
            allRuleIds(res),
            contains('URL_COUNT_CAPPED_PARTIAL_ANALYSIS'),
          );
        },
      );

      test(
        'corrupt or incomplete PSL, confusables, ruleset, or registry fails safe to CAUTION',
        () {
          final List<EngineAssetBundle> corruptBundles = <EngineAssetBundle>[
            EngineAssetBundle(
              pslData: '// empty corrupt psl',
              confusablesTsv: validBundle.confusablesTsv,
              rulesetJson: validBundle.rulesetJson,
              registryJson: validBundle.registryJson,
            ),
            EngineAssetBundle(
              pslData: validBundle.pslData,
              confusablesTsv: 'NOT_HEX\tBAD',
              rulesetJson: validBundle.rulesetJson,
              registryJson: validBundle.registryJson,
            ),
            EngineAssetBundle(
              pslData: validBundle.pslData,
              confusablesTsv: validBundle.confusablesTsv,
              rulesetJson: '{"schemaVersion": "1.0.0"}',
              registryJson: validBundle.registryJson,
            ),
            EngineAssetBundle(
              pslData: validBundle.pslData,
              confusablesTsv: validBundle.confusablesTsv,
              rulesetJson: validBundle.rulesetJson,
              registryJson:
                  '{"schemaVersion":"1.1.0","registryVersion":"bad","entries":[{"id":"x","category":"bank","displayNameEl":"x","displayNameEn":"x","exactHosts":["example.gr"],"verifiedAt":"2026-01-01","verificationSources":[]}]}',
            ),
          ];

          for (final EngineAssetBundle bad in corruptBundles) {
            final SigouraEngine badEngine = SigouraEngine.fromAssetStrings(
              bad,
              expectedDigests: validDigests,
            );
            expect(badEngine.hasAssetIntegrityError, isTrue);
            final AnalysisResult res = badEngine.analyze(
              const AnalysisRequest(rawText: 'Benign synthetic message here.'),
            );
            expect(res.riskLevel, RiskLevel.caution);
            expect(res.hadInternalError, isTrue);
            expect(allRuleIds(res), contains('ASSET_INTEGRITY_ERROR'));
          }
        },
      );

      test(
        'injected engine exception fails safe to CAUTION or preserves prior HIGH_RISK',
        () {
          final AnalysisResult failCaution = engine.analyze(
            const AnalysisRequest(
              rawText: 'Benign synthetic prose message here.',
            ),
            testOnlyHookInsideEvaluation: () =>
                throw StateError('Simulated crash'),
          );
          expect(failCaution.riskLevel, RiskLevel.caution);
          expect(failCaution.hadInternalError, isTrue);
          expect(allRuleIds(failCaution), contains('ENGINE_ERROR_FALLBACK'));

          final AnalysisResult failPreserveHigh = engine.analyze(
            const AnalysisRequest(
              rawText: 'https://www.hellasbank.gr@evil.example/login',
            ),
            testOnlyHookAfterUrlStage: () =>
                throw StateError('Simulated crash'),
          );
          expect(failPreserveHigh.riskLevel, RiskLevel.highRisk);
          expect(failPreserveHigh.hadInternalError, isTrue);
          expect(failPreserveHigh.isPartialAnalysis, isTrue);
          expect(
            allRuleIds(failPreserveHigh),
            contains('ENGINE_ERROR_FALLBACK'),
          );
        },
      );

      test(
        'BoundedEngineRunner executes normally within budget in worker Isolate',
        () async {
          final BoundedEngineRunner runner = BoundedEngineRunner(
            bundle: validBundle,
            expectedDigests: validDigests,
            budgets: const ExecutionBudgets(timeout: Duration(seconds: 3)),
          );
          final AnalysisResult res = await runner.analyzeBounded(
            AnalysisRequest(
              rawText: 'https://www.hellasbank.gr/odigies',
              referenceTimeUtc: refDate,
            ),
          );
          expect(res.riskLevel, RiskLevel.noIndicatorsDetected);
          expect(res.timedOut, isFalse);
          expect(res.isOfflineOnly, isTrue);
        },
      );

      test(
        'Deferred Item 3: worker Isolate timeout preserves streamed HIGH_RISK and discloses incomplete checks',
        () async {
          final BoundedEngineRunner runner = BoundedEngineRunner(
            bundle: validBundle,
            expectedDigests: validDigests,
            budgets: const ExecutionBudgets(
              timeout: Duration(milliseconds: 350),
            ),
          );

          // Case A: Stall BEFORE URL stage -> no HIGH_RISK streamed -> CAUTION + timedOut.
          final AnalysisResult timeoutCaution = await runner.analyzeBounded(
            AnalysisRequest(
              rawText: 'Benign synthetic prose message for timeout test.',
              referenceTimeUtc: refDate,
            ),
            testOnlyStallBeforeUrlStage: const Duration(seconds: 2),
          );
          expect(timeoutCaution.riskLevel, RiskLevel.caution);
          expect(timeoutCaution.timedOut, isTrue);
          expect(timeoutCaution.isPartialAnalysis, isTrue);
          expect(
            allRuleIds(timeoutCaution),
            contains('ANALYSIS_TIMED_OUT_PARTIAL'),
          );

          // Case B: Stall AFTER URL stage established HIGH_RISK -> preserves HIGH_RISK + timedOut!
          final AnalysisResult timeoutPreserveHigh = await runner
              .analyzeBounded(
                AnalysisRequest(
                  rawText: 'https://www.hellasbank.gr@evil.example/login',
                  referenceTimeUtc: refDate,
                ),
                testOnlyStallAfterUrlStage: const Duration(seconds: 2),
              );
          expect(timeoutPreserveHigh.riskLevel, RiskLevel.highRisk);
          expect(timeoutPreserveHigh.timedOut, isTrue);
          expect(timeoutPreserveHigh.isPartialAnalysis, isTrue);
          expect(
            allRuleIds(timeoutPreserveHigh),
            contains('ANALYSIS_TIMED_OUT_PARTIAL'),
          );
        },
      );

      test(
        'BoundedEngineRunner supports explicit caller cancellation',
        () async {
          final BoundedEngineRunner runner = BoundedEngineRunner(
            bundle: validBundle,
            expectedDigests: validDigests,
            budgets: const ExecutionBudgets(timeout: Duration(seconds: 5)),
          );
          final AnalysisCancellationToken token = AnalysisCancellationToken();

          final Future<AnalysisResult> future = runner.analyzeBounded(
            AnalysisRequest(
              rawText: 'Synthetic message cancelled mid-flight.',
              referenceTimeUtc: refDate,
            ),
            cancellationToken: token,
            testOnlyStallBeforeUrlStage: const Duration(seconds: 3),
          );

          await Future<void>.delayed(const Duration(milliseconds: 80));
          token.cancel();

          final AnalysisResult res = await future;
          expect(res.riskLevel, RiskLevel.caution);
          expect(res.isPartialAnalysis, isTrue);
          expect(allRuleIds(res), contains('ANALYSIS_CANCELLED_PARTIAL'));
        },
      );
    },
  );
}
