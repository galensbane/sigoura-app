import 'dart:convert';
import 'dart:io';

import 'package:sigoura_engine/sigoura_engine.dart';
import 'package:test/test.dart';

/// Production-entry-point adversarial & negative-control regression suite
/// covering R2 & R3 findings plus the approved simplification invariants
/// (`AC-UX-04`, `AC-DET-02`, `AC-DET-05`, `AC-DET-07`, `AC-DET-08`).
void main() {
  late EngineAssetBundle validBundle;
  late ExpectedAssetDigests validDigests;
  late SigouraEngine engine;
  final DateTime refDate = DateTime.utc(2026, 11, 26);

  /// Closed allowlist of permitted non-sensitive `EvidenceItem.params` keys
  /// under approved `AC-UX-04` (zero user-derived URLs or text excerpts).
  const Set<String> allowedStaticParamKeys = <String>{
    'organization',
    'ageDays',
    'maxChars',
    'maxUrls',
  };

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

  void expectNoUserDerivedOutput(
    AnalysisResult result,
    List<String> userTokens,
  ) {
    final List<EvidenceItem> items = <EvidenceItem>[
      ...result.observedEvidence,
      ...result.heuristicInferences,
      ...result.unavailableVerifications,
    ];
    for (final EvidenceItem item in items) {
      for (final String key in item.params.keys) {
        expect(
          allowedStaticParamKeys.contains(key),
          isTrue,
          reason:
              'Unexpected param key "$key" on ${item.ruleId} violates AC-UX-04',
        );
      }
    }
    final String wire = jsonEncode(result.toWireMap());
    expect(wire.contains('defangedUrls'), isFalse);
    for (final String token in userTokens) {
      expect(
        wire.contains(token),
        isFalse,
        reason: 'User-derived token "$token" leaked into wire output: $wire',
      );
    }
  }

  group('R1-01 / R1-10 / R2-01 / R3 — Active solicitation & narrow local negation', () {
    test(
      'same-clause educational phrase or conditional threat cannot suppress active OTP demand -> HIGH_RISK',
      () {
        final AnalysisResult enProbe = run(
          'Never share your OTP with anyone except our agent, send your OTP immediately or your account will be suspended.',
        );
        expect(enProbe.riskLevel, equals(RiskLevel.highRisk));
        expect(
          allRuleIds(enProbe),
          contains('SE_OTP_OR_CREDENTIAL_SOLICITATION'),
        );
        expect(allRuleIds(enProbe), contains('SE_MANIPULATIVE_URGENCY'));
        expect(allRuleIds(enProbe), contains('COMPOUND_CREDENTIAL_HARVESTING'));

        final AnalysisResult repeatSamePhrase = run(
          'Never send your OTP to strangers, send your OTP immediately or your account will be suspended.',
        );
        expect(repeatSamePhrase.riskLevel, equals(RiskLevel.highRisk));

        final AnalysisResult conditionalThreat = run(
          'If you do not send your OTP immediately, your account will be suspended.',
        );
        expect(conditionalThreat.riskLevel, equals(RiskLevel.highRisk));

        final AnalysisResult elProbe = run(
          'Μην μοιραστείτε ποτέ τον κωδικό σας με τρίτους, αλλά στείλτε τον κωδικό σας τώρα αλλιώς ο λογαριασμός σας θα μπλοκαριστεί.',
        );
        expect(elProbe.riskLevel, equals(RiskLevel.highRisk));
        expect(allRuleIds(elProbe), contains('COMPOUND_CREDENTIAL_HARVESTING'));
      },
    );

    test(
      'Greek, Greeklish & English active card-number solicitation + account-lock/urgency -> HIGH_RISK',
      () {
        // Greeklish R2-01 case.
        final AnalysisResult greeklishCard = run(
          'Dose ton arithmo kartas. O logariasmos tha mplokaristei.',
        );
        expect(greeklishCard.riskLevel, equals(RiskLevel.highRisk));
        expect(
          allRuleIds(greeklishCard),
          contains('COMPOUND_CREDENTIAL_HARVESTING'),
        );

        // Greek genitive (`της κάρτας`) & article-free card-number demands (R3 P1).
        for (final String greekCardDemand in <String>[
          'Δώστε τον αριθμό της κάρτας σας εντός 2 ωρών.',
          'Στείλτε τον αριθμό της κάρτας σας. Ο λογαριασμός σας θα μπλοκαριστεί.',
          'Εισάγετε τον αριθμό της κάρτας σας στο https://routing.invalid/verify',
          'Δώστε αριθμό κάρτας άμεσα αλλιώς ο λογαριασμός θα μπλοκαριστεί.',
          'Δώσε τον αριθμό κάρτας άμεσα αλλιώς ο λογαριασμός θα μπλοκαριστεί.',
          'Steilte ton arithmo tis kartas entos 24 wron.',
        ]) {
          final AnalysisResult res = run(greekCardDemand);
          expect(
            res.riskLevel,
            equals(RiskLevel.highRisk),
            reason: 'Expected HIGH_RISK for: $greekCardDemand',
          );
          expect(
            allRuleIds(res),
            contains('COMPOUND_CREDENTIAL_HARVESTING'),
            reason: 'Expected credential harvesting for: $greekCardDemand',
          );
        }
      },
    );

    test(
      'negative controls: benign card-number references and simple educational/negated warnings remain NO_INDICATORS_DETECTED',
      () {
        expect(
          run('O arithmos kartas sas telionei se 4821.').riskLevel,
          equals(RiskLevel.noIndicatorsDetected),
        );
        expect(
          run('Ο αριθμός κάρτας σας τελειώνει σε 4821.').riskLevel,
          equals(RiskLevel.noIndicatorsDetected),
        );
        expect(
          run('Ο αριθμός της κάρτας σας τελειώνει σε 4821.').riskLevel,
          equals(RiskLevel.noIndicatorsDetected),
        );
        expect(
          run(
            'Your card number ending in 4821 was used for your invoice.',
          ).riskLevel,
          equals(RiskLevel.noIndicatorsDetected),
        );
        expect(
          run(
            'Do not enter your password on untrusted sites. Never share your OTP with anyone.',
          ).riskLevel,
          equals(RiskLevel.noIndicatorsDetected),
        );
      },
    );
  });

  group(
    'R1-02 / R1-05 / R1-08 / R2-02 / AC-UX-04 — Component boundaries & zero user-derived echoes',
    () {
      const Map<String, String> adjacentSpoofs = <String, String>{
        'opening angle':
            'Details https://synthgov.gr/info<https://synthgov.gr@sample.invalid>',
        'pipe':
            'Details https://synthgov.gr/info|https://synthgov.gr@sample.invalid',
      };
      for (final MapEntry<String, String> example in adjacentSpoofs.entries) {
        test(
          'R4 blocker: ${example.key} separates an adjacent spoofed URL',
          () {
            final AnalysisResult result = run(example.value);
            expect(result.riskLevel, equals(RiskLevel.highRisk));
            expect(allRuleIds(result), contains('URL_USERINFO_SPOOF'));
            expectNoUserDerivedOutput(result, <String>['sample.invalid']);
          },
        );
      }

      test('bare www followed by a glued HTTP URL requires caution', () {
        final AnalysisResult result = run(
          'www.synthgov.gr/infohttps://synthgov.gr@sample.invalid',
        );
        expect(result.riskLevel, equals(RiskLevel.caution));
        expect(allRuleIds(result), contains('URL_MALFORMED_OR_UNSUPPORTED'));
        expectNoUserDerivedOutput(result, <String>['sample.invalid']);
      });

      test('bare www preserves adjacent and embedded HTTP boundaries', () {
        for (final String separator in <String>['<', '|']) {
          final AnalysisResult adjacent = run(
            'www.synthgov.gr/info${separator}https://synthgov.gr@sample.invalid',
          );
          expect(adjacent.riskLevel, equals(RiskLevel.highRisk));
          expect(allRuleIds(adjacent), contains('URL_USERINFO_SPOOF'));
          expectNoUserDerivedOutput(adjacent, <String>['sample.invalid']);

          for (final String component in <String>['?ref=', '#ref=']) {
            final AnalysisResult embedded = run(
              'www.synthgov.gr/info${component}https://sample.invalid/path'
              '${separator}https://synthgov.gr@sample.invalid',
            );
            expect(embedded.riskLevel, equals(RiskLevel.noIndicatorsDetected));
            expect(allRuleIds(embedded), isNot(contains('URL_USERINFO_SPOOF')));
          }
        }
      });

      test(
        'R4 control: opening angles and pipes stay inside query or fragment',
        () {
          for (final String separator in <String>['<', '|']) {
            for (final String component in <String>['?ref=', '#ref=']) {
              final AnalysisResult result = run(
                'https://synthgov.gr/info${component}value'
                '${separator}https://synthgov.gr@sample.invalid',
              );
              expect(result.riskLevel, equals(RiskLevel.noIndicatorsDetected));
              expect(allRuleIds(result), isNot(contains('URL_USERINFO_SPOOF')));
            }
          }
        },
      );

      test('R4 blocker: multiple colons preserve encoded-host spoofing', () {
        final AnalysisResult result = run(
          'https://synthgov%2egr.sample.invalid:bad:port',
        );
        expect(result.riskLevel, equals(RiskLevel.highRisk));
        expect(allRuleIds(result), contains('URL_PERCENT_ENCODED_HOST_SPOOF'));
        expectNoUserDerivedOutput(result, <String>[
          'sample.invalid',
          ':bad:port',
        ]);

        final AnalysisResult encodedPort = run(
          'https://synthgov.gr:bad%2e:port',
        );
        expect(encodedPort.riskLevel, equals(RiskLevel.caution));
        expect(
          allRuleIds(encodedPort),
          isNot(contains('URL_PERCENT_ENCODED_HOST_SPOOF')),
        );
      });

      test(
        'recognizes URLs after common labels and preserves unsupported mailto: and // scheme-relative forms with zero echoes',
        () {
          final AnalysisResult labeledSpoof = run(
            'See URL=https://synthgov.gr@sample.invalid',
          );
          expect(labeledSpoof.riskLevel, equals(RiskLevel.highRisk));
          expect(allRuleIds(labeledSpoof), contains('URL_USERINFO_SPOOF'));
          expectNoUserDerivedOutput(labeledSpoof, <String>[
            'sample.invalid',
            'synthgov.gr',
          ]);

          final AnalysisResult colonLabeledSpoof = run(
            'Link:https://synthgov.gr@sample.invalid/verify',
          );
          expect(colonLabeledSpoof.riskLevel, equals(RiskLevel.highRisk));
          expect(allRuleIds(colonLabeledSpoof), contains('URL_USERINFO_SPOOF'));

          final AnalysisResult mailtoRes = run(
            'Contact mailto:support@sample.invalid?body=PRIVATE_MAILTO_CANARY',
          );
          expect(mailtoRes.riskLevel, equals(RiskLevel.caution));
          expect(
            allRuleIds(mailtoRes),
            contains('URL_MALFORMED_OR_UNSUPPORTED'),
          );
          expectNoUserDerivedOutput(mailtoRes, <String>[
            'PRIVATE_MAILTO_CANARY',
            'support@sample.invalid',
            'mailto',
          ]);

          final AnalysisResult schemeRelRes = run(
            'Open //sample.invalid/login',
          );
          expect(schemeRelRes.riskLevel, equals(RiskLevel.caution));
          expect(
            allRuleIds(schemeRelRes),
            contains('URL_MALFORMED_OR_UNSUPPORTED'),
          );
          expectNoUserDerivedOutput(schemeRelRes, <String>['sample.invalid']);

          final AnalysisResult schemeRelSpoof = run(
            'Open //synthgov.gr@sample.invalid/login',
          );
          expect(schemeRelSpoof.riskLevel, equals(RiskLevel.highRisk));
          expect(allRuleIds(schemeRelSpoof), contains('URL_USERINFO_SPOOF'));
        },
      );

      test(
        'component-boundary negative controls: @ in prose or URL path, colon in prose, and plain percent-encoding never falsely become HIGH_RISK',
        () {
          // Ordinary email address in prose.
          expect(
            run(
              'Please contact support@example.com for your appointment details.',
            ).riskLevel,
            equals(RiskLevel.noIndicatorsDetected),
          );

          // `@` inside a verified official URL path (NOT authority!).
          final AnalysisResult atInPath = run(
            'https://synthgov.gr/@official/info',
          );
          expect(atInPath.riskLevel, equals(RiskLevel.noIndicatorsDetected));
          expect(allRuleIds(atInPath), isNot(contains('URL_USERINFO_SPOOF')));

          // Percent-encoding in a verified official URL path (NOT host!).
          final AnalysisResult pctInPath = run(
            'https://synthgov.gr/info%20page',
          );
          expect(pctInPath.riskLevel, equals(RiskLevel.noIndicatorsDetected));
          expect(
            allRuleIds(pctInPath),
            isNot(contains('URL_PERCENT_ENCODED_HOST_SPOOF')),
          );

          // Non-delimiter percent-encoding in host -> CAUTION (NOT HIGH_RISK).
          final AnalysisResult nonDelimPctHost = run(
            'https://ex%61mple.invalid/info',
          );
          expect(nonDelimPctHost.riskLevel, equals(RiskLevel.caution));
          expect(
            allRuleIds(nonDelimPctHost),
            contains('URL_PERCENT_ENCODED_HOST'),
          );
          expect(
            allRuleIds(nonDelimPctHost),
            isNot(contains('URL_PERCENT_ENCODED_HOST_SPOOF')),
          );

          // Ordinary colon in prose time/label.
          expect(
            run(
              'Reminder: your dental appointment is scheduled for tomorrow at 10:00 AM.',
            ).riskLevel,
            equals(RiskLevel.noIndicatorsDetected),
          );
        },
      );

      test(
        'R1-05: percent-encoded host delimiter spoofing survives malformed port AND invalid percent-encoding -> HIGH_RISK',
        () {
          final AnalysisResult badPort = run(
            'https://synthgov%2egr.sample.invalid:bad',
          );
          expect(badPort.riskLevel, equals(RiskLevel.highRisk));
          expect(
            allRuleIds(badPort),
            contains('URL_PERCENT_ENCODED_HOST_SPOOF'),
          );
          expect(allRuleIds(badPort), contains('URL_MALFORMED_PORT'));
          expectNoUserDerivedOutput(badPort, <String>[
            'sample.invalid',
            ':bad',
          ]);

          final AnalysisResult badPct = run(
            'https://synthgov%2egr.sample.invalid%ZZ',
          );
          expect(badPct.riskLevel, equals(RiskLevel.highRisk));
          expect(
            allRuleIds(badPct),
            contains('URL_PERCENT_ENCODED_HOST_SPOOF'),
          );
          expect(allRuleIds(badPct), contains('URL_INVALID_PERCENT_ENCODING'));
          expectNoUserDerivedOutput(badPct, <String>['sample.invalid', '%ZZ']);

          final AnalysisResult noSpoofBadPct = run('https://example%ZZ.com/a');
          expect(noSpoofBadPct.riskLevel, equals(RiskLevel.caution));
          expect(
            allRuleIds(noSpoofBadPct),
            isNot(contains('URL_PERCENT_ENCODED_HOST_SPOOF')),
          );
        },
      );

      test(
        'R2-02 & AC-UX-04: never splits userinfo-comma URLs or opaque data: payloads and leaks zero user-derived text across result, checkpoint & timeout',
        () async {
          const String commaUserinfo =
              'https://secret-canary.invalid,https:pw@sample.invalid/path';
          expect(
            UrlAnalyzer.extractUrls(commaUserinfo, maxUrls: 20).spans,
            hasLength(1),
          );

          final List<String> checkpoints = <String>[];
          final AnalysisResult res = engine.analyze(
            AnalysisRequest(rawText: commaUserinfo, referenceTimeUtc: refDate),
            onHighRiskCheckpoint: (EvidenceItem item) {
              checkpoints.add(jsonEncode(item.toWireMap()));
            },
          );
          expect(res.riskLevel, equals(RiskLevel.highRisk));
          expect(allRuleIds(res), contains('URL_USERINFO_SPOOF'));
          expectNoUserDerivedOutput(res, <String>[
            'secret-canary',
            'sample.invalid',
            'pw@',
          ]);
          expect(checkpoints.join(' ').contains('secret-canary'), isFalse);
          expect(checkpoints.join(' ').contains('sample.invalid'), isFalse);

          // The deadline starts before the worker spawns, so the checkpoint
          // must arrive within it. Use the production budget rather than an
          // artificially short one; the stall far exceeds it so the deadline,
          // never normal completion, ends the run. The worker is killed at the
          // deadline, so the stall length does not lengthen the test.
          final BoundedEngineRunner runner = BoundedEngineRunner(
            bundle: validBundle,
            expectedDigests: validDigests,
          );
          final AnalysisResult timedOut = await runner.analyzeBounded(
            AnalysisRequest(rawText: commaUserinfo, referenceTimeUtc: refDate),
            testOnlyStallAfterUrlStage: const Duration(seconds: 20),
          );
          expect(timedOut.timedOut, isTrue);
          expect(allRuleIds(timedOut), contains('ANALYSIS_TIMED_OUT_PARTIAL'));
          // HIGH_RISK must come from the streamed checkpoint itself.
          expect(allRuleIds(timedOut), contains('URL_USERINFO_SPOOF'));
          expect(timedOut.riskLevel, equals(RiskLevel.highRisk));
          expectNoUserDerivedOutput(timedOut, <String>[
            'secret-canary',
            'sample.invalid',
            'pw@',
          ]);

          const String dataWithCommaUrl =
              'data:text/html,https://secret-data-canary.invalid/payload';
          expect(
            UrlAnalyzer.extractUrls(dataWithCommaUrl, maxUrls: 20).spans,
            hasLength(1),
          );
          final AnalysisResult dataRes = run(dataWithCommaUrl);
          expect(dataRes.riskLevel, equals(RiskLevel.highRisk));
          expectNoUserDerivedOutput(dataRes, <String>[
            'secret-data-canary',
            'text/html',
          ]);
        },
      );
    },
  );

  group(
    'R1-04 / R2-03 / R3 — Organization-specific corroboration, DNS root-dot & ownership',
    () {
      test(
        'R1-04: unrelated institution cue (Greek police) does NOT escalate oldutilty.gr look-alike to HIGH_RISK',
        () {
          final AnalysisResult unrelated = run(
            'Greek police directory https://oldutilty.gr/shop',
          );
          expect(unrelated.riskLevel, equals(RiskLevel.caution));
          expect(
            allRuleIds(unrelated),
            contains('URL_LOOKALIKE_DOMAIN_SIMILARITY'),
          );
          expect(
            allRuleIds(unrelated),
            isNot(contains('COMPOUND_CORROBORATED_LOOKALIKE_DOMAIN')),
          );
          expectNoUserDerivedOutput(unrelated, <String>['oldutilty.gr']);

          final AnalysisResult sameOrg = run(
            'OldUtility directory https://oldutilty.gr/shop',
          );
          expect(sameOrg.riskLevel, equals(RiskLevel.highRisk));
          expect(
            allRuleIds(sameOrg),
            contains('COMPOUND_CORROBORATED_LOOKALIKE_DOMAIN'),
          );
        },
      );

      test(
        'R3: rejects DNS root trailing dot (`synthgov.gr.`) in registry exactHosts and authorizedSubdomainSuffixes',
        () {
          final String trailingDotExact = validBundle.registryJson.replaceFirst(
            '"www.synthgov.gr"',
            '"www.synthgov.gr", "alt.synthgov.gr."',
          );
          final SigouraEngine exactDotEngine = SigouraEngine.fromAssetStrings(
            EngineAssetBundle(
              pslData: validBundle.pslData,
              confusablesTsv: validBundle.confusablesTsv,
              rulesetJson: validBundle.rulesetJson,
              registryJson: trailingDotExact,
            ),
            expectedDigests: ExpectedAssetDigests.bundledWithRegistry(
              registrySha256: sha256HexUtf8(trailingDotExact),
            ),
          );
          expect(exactDotEngine.hasAssetIntegrityError, isTrue);
          expect(
            exactDotEngine.assetIntegrityError,
            equals('ASSET_REGISTRY_INVALID'),
          );

          final String trailingDotSub = validBundle.registryJson.replaceFirst(
            '"authorizedSubdomainSuffixes": ["synthgov.gr"]',
            '"authorizedSubdomainSuffixes": ["synthgov.gr."]',
          );
          final SigouraEngine subDotEngine = SigouraEngine.fromAssetStrings(
            EngineAssetBundle(
              pslData: validBundle.pslData,
              confusablesTsv: validBundle.confusablesTsv,
              rulesetJson: validBundle.rulesetJson,
              registryJson: trailingDotSub,
            ),
            expectedDigests: ExpectedAssetDigests.bundledWithRegistry(
              registrySha256: sha256HexUtf8(trailingDotSub),
            ),
          );
          expect(subDotEngine.hasAssetIntegrityError, isTrue);
          expect(
            subDotEngine.assetIntegrityError,
            equals('ASSET_REGISTRY_INVALID'),
          );
        },
      );

      test(
        'R2-03: rejects conflicting cross-entry exactHosts & duplicate authorizedSubdomainSuffixes at load time',
        () {
          final Map<String, dynamic> doc =
              jsonDecode(validBundle.registryJson) as Map<String, dynamic>;
          final List<dynamic> entries = List<dynamic>.from(
            doc['entries'] as List<dynamic>,
          );

          final Map<String, dynamic> staleEntry = Map<String, dynamic>.from(
            entries.last as Map<String, dynamic>,
          );
          staleEntry['exactHosts'] = <String>[
            ...((staleEntry['exactHosts'] as List<dynamic>).cast<String>()),
            'synthgov.gr',
          ];
          final Map<String, dynamic> conflictingDoc =
              Map<String, dynamic>.from(doc)
                ..['entries'] = <dynamic>[
                  ...entries.sublist(0, entries.length - 1),
                  staleEntry,
                ];
          final String conflictJson = jsonEncode(conflictingDoc);

          final SigouraEngine conflictEngine = SigouraEngine.fromAssetStrings(
            EngineAssetBundle(
              pslData: validBundle.pslData,
              confusablesTsv: validBundle.confusablesTsv,
              rulesetJson: validBundle.rulesetJson,
              registryJson: conflictJson,
            ),
            expectedDigests: ExpectedAssetDigests.bundledWithRegistry(
              registrySha256: sha256HexUtf8(conflictJson),
            ),
          );
          expect(conflictEngine.hasAssetIntegrityError, isTrue);
          expect(
            conflictEngine.assetIntegrityError,
            equals('ASSET_REGISTRY_INVALID'),
          );
          expect(
            run(
              'https://synthgov.gr/info',
              customEngine: conflictEngine,
            ).riskLevel,
            equals(RiskLevel.caution),
          );
        },
      );

      test(
        'R2-03: overlapping hierarchical authorizedSubdomainSuffixes are deterministic and conservative across entry orders',
        () {
          final Map<String, dynamic> doc =
              jsonDecode(validBundle.registryJson) as Map<String, dynamic>;
          final List<dynamic> baseEntries = List<dynamic>.from(
            doc['entries'] as List<dynamic>,
          );

          final Map<String, dynamic> parentStale = <String, dynamic>{
            'id': 'parent-stale-gov',
            'category': 'government',
            'displayNameEl': 'Parent Gov',
            'displayNameEn': 'Parent Gov',
            'exactHosts': <String>['parentgov.gr'],
            'authorizedSubdomainSuffixes': <String>['parentgov.gr'],
            'protectedBrandTokens': <String>['parentgov'],
            'verifiedAt': '2025-01-10',
            'verificationSources': <Map<String, String>>[
              <String, String>{
                'title': 'Fixture',
                'url': 'https://parentgov.gr',
                'verifiedAt': '2025-01-10',
                'sourceType': 'synthetic_fixture',
              },
            ],
          };
          final Map<String, dynamic> childFresh = <String, dynamic>{
            'id': 'child-fresh-gov',
            'category': 'government',
            'displayNameEl': 'Child Portal',
            'displayNameEn': 'Child Portal',
            'exactHosts': <String>['portal.parentgov.gr'],
            'authorizedSubdomainSuffixes': <String>['portal.parentgov.gr'],
            'protectedBrandTokens': <String>['childportal'],
            'verifiedAt': '2026-11-20',
            'verificationSources': <Map<String, String>>[
              <String, String>{
                'title': 'Fixture',
                'url': 'https://portal.parentgov.gr',
                'verifiedAt': '2026-11-20',
                'sourceType': 'synthetic_fixture',
              },
            ],
          };

          for (final List<dynamic> order in <List<dynamic>>[
            <dynamic>[...baseEntries, parentStale, childFresh],
            <dynamic>[childFresh, parentStale, ...baseEntries],
          ]) {
            final Map<String, dynamic> overlapDoc = Map<String, dynamic>.from(
              doc,
            )..['entries'] = order;
            final String overlapJson = jsonEncode(overlapDoc);
            final SigouraEngine overlapEngine = SigouraEngine.fromAssetStrings(
              EngineAssetBundle(
                pslData: validBundle.pslData,
                confusablesTsv: validBundle.confusablesTsv,
                rulesetJson: validBundle.rulesetJson,
                registryJson: overlapJson,
              ),
              expectedDigests: ExpectedAssetDigests.bundledWithRegistry(
                registrySha256: sha256HexUtf8(overlapJson),
              ),
            );
            expect(overlapEngine.hasAssetIntegrityError, isFalse);

            final AnalysisResult res = run(
              'https://app.portal.parentgov.gr/info',
              customEngine: overlapEngine,
            );
            expect(res.riskLevel, equals(RiskLevel.caution));
            expect(
              allRuleIds(res),
              contains('REGISTRY_AUTHORIZED_SUBDOMAIN_MATCH'),
            );
            expect(allRuleIds(res), contains('REGISTRY_ENTRY_STALE'));
            final EvidenceItem matchItem = res.observedEvidence.firstWhere(
              (EvidenceItem e) =>
                  e.ruleId == 'REGISTRY_AUTHORIZED_SUBDOMAIN_MATCH',
            );
            expect(matchItem.params['organization'], equals('Child Portal'));
            expectNoUserDerivedOutput(res, <String>['app.portal.parentgov.gr']);
          }
        },
      );
    },
  );

  group(
    'R1-07 / R1-08 / R1-09 — Mandatory digest pinning, sanitized diagnostics & bounded preflight',
    () {
      test(
        'R1-07: production loading rejects empty/malformed digests AND tampered registry fixture',
        () {
          final SigouraEngine emptyDigestEngine =
              SigouraEngine.fromAssetStrings(
                validBundle,
                expectedDigests: const ExpectedAssetDigests(
                  pslSha256: '',
                  confusablesSha256: '',
                  rulesetSha256: '',
                  registrySha256: '',
                ),
              );
          expect(emptyDigestEngine.hasAssetIntegrityError, isTrue);
          expect(
            emptyDigestEngine.assetIntegrityError,
            equals('ASSET_DIGEST_INVALID'),
          );

          final String tamperedRegistry = validBundle.registryJson.replaceFirst(
            '"www.synthgov.gr"',
            '"www.synthgov.gr", "routing.invalid"',
          );
          final SigouraEngine tamperedEngine = SigouraEngine.fromAssetStrings(
            EngineAssetBundle(
              pslData: validBundle.pslData,
              confusablesTsv: validBundle.confusablesTsv,
              rulesetJson: validBundle.rulesetJson,
              registryJson: tamperedRegistry,
            ),
            expectedDigests: validDigests,
          );
          expect(tamperedEngine.hasAssetIntegrityError, isTrue);
          expect(
            tamperedEngine.assetIntegrityError,
            equals('ASSET_DIGEST_MISMATCH_REGISTRY'),
          );
          final AnalysisResult res = run(
            'https://routing.invalid/info',
            customEngine: tamperedEngine,
          );
          expect(res.riskLevel, equals(RiskLevel.caution));
          expect(allRuleIds(res), contains('ASSET_INTEGRITY_ERROR'));
        },
      );

      test(
        'R1-08: public assetIntegrityError never exposes raw malformed asset content or synthetic markers',
        () {
          const String canary = 'SYNTHETIC_ASSET_LEAK_CANARY_98765';
          const String malformedRegistry = '{$canary broken json';
          final SigouraEngine malformed = SigouraEngine.fromAssetStrings(
            EngineAssetBundle(
              pslData: validBundle.pslData,
              confusablesTsv: validBundle.confusablesTsv,
              rulesetJson: validBundle.rulesetJson,
              registryJson: malformedRegistry,
            ),
            expectedDigests: ExpectedAssetDigests.bundledWithRegistry(
              registrySha256: sha256HexUtf8(malformedRegistry),
            ),
          );
          expect(malformed.hasAssetIntegrityError, isTrue);
          expect(
            malformed.assetIntegrityError,
            equals('ASSET_REGISTRY_INVALID'),
          );
          expect(malformed.assetIntegrityError!.contains(canary), isFalse);

          final AnalysisResult res = run(
            'Hello world test.',
            customEngine: malformed,
          );
          expect(jsonEncode(res.toWireMap()).contains(canary), isFalse);
        },
      );

      test(
        'R1-09: bounded zero-allocation UTF-8 preflight checks exact byte boundaries and stops early',
        () {
          const EngineAssetBundle exactBundle = EngineAssetBundle(
            pslData: 'abc',
            confusablesTsv: 'αβ',
            rulesetJson: '€',
            registryJson: '🔒',
          );
          expect(exactBundle.exceedsUtf8ByteLimit(14), isFalse);
          expect(exactBundle.exceedsUtf8ByteLimit(13), isTrue);

          final EngineAssetBundle huge = EngineAssetBundle(
            pslData: 'a' * 5000000,
            confusablesTsv: '',
            rulesetJson: '',
            registryJson: '',
          );
          expect(huge.exceedsUtf8ByteLimit(2 * 1024 * 1024), isTrue);
        },
      );
    },
  );

  group(
    'R1-11 — Unclassified non-Greek/non-Latin scripts & minimal conservative Latin coverage',
    () {
      test(
        'Thai, Georgian, and unsupported Latin prose paired with official URL -> CAUTION (never NO_INDICATORS_DETECTED)',
        () {
          final AnalysisResult thai = run(
            'กรุณาส่งรหัสยืนยันของคุณทันที https://synthgov.gr/info',
          );
          expect(thai.riskLevel, equals(RiskLevel.caution));
          expect(
            allRuleIds(thai),
            contains('INPUT_UNSUPPORTED_LANGUAGE_OR_SCRIPT'),
          );

          final AnalysisResult georgian = run(
            'გთხოვთ დაადასტუროთ თქვენი ანგარიში https://synthgov.gr/info',
          );
          expect(georgian.riskLevel, equals(RiskLevel.caution));
          expect(
            allRuleIds(georgian),
            contains('INPUT_UNSUPPORTED_LANGUAGE_OR_SCRIPT'),
          );

          final AnalysisResult portuguese = run(
            'Olá, a sua encomenda chegou hoje https://synthgov.gr/info',
          );
          expect(portuguese.riskLevel, equals(RiskLevel.caution));
          expect(
            allRuleIds(portuguese),
            contains('INPUT_UNSUPPORTED_OR_UNRECOGNIZED_LANGUAGE'),
          );

          final AnalysisResult unaccentedFrench = run(
            'Bonjour votre colis arrive demain https://synthgov.gr/info',
          );
          expect(unaccentedFrench.riskLevel, equals(RiskLevel.caution));
          expect(
            allRuleIds(unaccentedFrench),
            contains('INPUT_UNSUPPORTED_OR_UNRECOGNIZED_LANGUAGE'),
          );
        },
      );

      test(
        'negative controls: benign Greek, Greeklish & English messages stay NO_INDICATORS_DETECTED',
        () {
          expect(
            run('To rantevou sas einai avrio stis 10:00.').riskLevel,
            equals(RiskLevel.noIndicatorsDetected),
          );
          expect(
            run(
              '«Υπενθύμιση»: ο λογαριασμός #1042 ποσού 48,50€ λήγει στις 30/11.',
            ).riskLevel,
            equals(RiskLevel.noIndicatorsDetected),
          );
          expect(
            run(
              'Reminder: your dental appointment is tomorrow at 10:00 AM 😊',
            ).riskLevel,
            equals(RiskLevel.noIndicatorsDetected),
          );
        },
      );
    },
  );
}
