import 'dart:convert';
import 'dart:io';

import 'package:sigoura_engine/sigoura_engine.dart';
import 'package:test/test.dart';

/// Registry schema 1.2.0 host policy.
///
/// AC-REG-08 loader rejection, AC-REG-09 participation levels, AC-REG-10
/// ordering and union, AC-REG-11 claim marker (engine side), AC-REG-17 and
/// AC-REG-18 (registry parts) and AC-REG-20 (engine canaries).
///
/// Every host and string is synthetic and only ever passed to the offline
/// engine. Nothing is opened, resolved or contacted.
const String kPolicyFixture =
    'test/fixtures/registry_policy/policy_registry.v1_2_0.json';
const String kProductionRegistry =
    '../../app/assets/engine/gr_trusted_domains.v1.json';

/// Historical accepted A+B production registry 1.2.0, extracted byte for byte
/// from commit 1daa46e and pinned by SHA-256 before every use.
const String kAbRegistryFixture =
    'test/fixtures/registry_policy/ab_production_registry.v1_2_0.json';
const String kAbRegistrySha256 =
    '773572f34c8557f1a5b43f9070d60318d3f7e33c65a83f5e5b54f3323d5ca29e';

String abRegistryJson() {
  final String json = File(kAbRegistryFixture).readAsStringSync();
  expect(sha256HexUtf8(json), kAbRegistrySha256);
  return json;
}

final DateTime kFresh = DateTime.utc(2026, 12, 6, 12);
final DateTime kAllStale = DateTime.utc(2027, 6, 1, 12);

enum Level { fullIdentity, fullHostOnly, recognitionOnly }

final String pslData = File(
  'data/psl/public_suffix_list.dat',
).readAsStringSync();
final String confusablesTsv = File(
  'data/unicode/confusables_latin_greek_cyrillic.tsv',
).readAsStringSync();
final String rulesetJson = File(
  'data/rules/ruleset.v1.json',
).readAsStringSync();
final PublicSuffixList psl = PublicSuffixList.parse(pslData);

Map<String, Object?> fixture() =>
    jsonDecode(File(kPolicyFixture).readAsStringSync()) as Map<String, Object?>;

List<Map<String, Object?>> entriesOf(Map<String, Object?> doc) =>
    (doc['entries']! as List<Object?>).cast<Map<String, Object?>>();

Map<String, Object?> entryOf(Map<String, Object?> doc, String id) =>
    entriesOf(doc).singleWhere((Map<String, Object?> e) => e['id'] == id);

List<String> strings(Object? v) => (v! as List<Object?>).cast<String>();

/// Puts [host] of entry [id] at [level], keeping every list in `exactHosts`
/// order. Message-claim hosts are left unchanged.
void setLevel(Map<String, Object?> doc, String id, String host, Level level) {
  final Map<String, Object?> e = entryOf(doc, id);
  final List<String> exact = strings(e['exactHosts']);
  final Set<String> t = strings(e['impersonationTargetHosts']).toSet()
    ..remove(host);
  final Set<String> f = strings(e['fullHostOnlyTargetHosts']).toSet()
    ..remove(host);
  if (level == Level.fullIdentity) t.add(host);
  if (level == Level.fullHostOnly) f.add(host);
  e['impersonationTargetHosts'] = exact.where(t.contains).toList();
  e['fullHostOnlyTargetHosts'] = exact.where(f.contains).toList();
}

TrustedDomainRegistry load(Map<String, Object?> doc, {bool withPsl = true}) =>
    TrustedDomainRegistry.fromJsonString(
      jsonEncode(doc),
      psl: withPsl ? psl : null,
    );

SigouraEngine engineFor(String registryJson, {String? pinnedSha256}) =>
    SigouraEngine.fromAssetStrings(
      EngineAssetBundle(
        pslData: pslData,
        confusablesTsv: confusablesTsv,
        rulesetJson: rulesetJson,
        registryJson: registryJson,
      ),
      expectedDigests: ExpectedAssetDigests.bundledWithRegistry(
        registrySha256: pinnedSha256 ?? sha256HexUtf8(registryJson),
      ),
    );

SigouraEngine engineOf(Map<String, Object?> doc) {
  final SigouraEngine engine = engineFor(jsonEncode(doc));
  expect(engine.hasAssetIntegrityError, isFalse);
  return engine;
}

AnalysisResult run(SigouraEngine engine, String text, {DateTime? at}) => engine
    .analyze(AnalysisRequest(rawText: text, referenceTimeUtc: at ?? kFresh));

List<EvidenceItem> itemsOf(AnalysisResult r) => <EvidenceItem>[
  ...r.observedEvidence,
  ...r.heuristicInferences,
  ...r.unavailableVerifications,
];

/// Rule IDs attributed to [organization].
Set<String> attributed(AnalysisResult r, String organization) => <String>{
  for (final EvidenceItem e in itemsOf(r))
    if (e.params['organization'] == organization) e.ruleId,
};

Set<String> ruleIds(AnalysisResult r) => <String>{
  for (final EvidenceItem e in itemsOf(r)) e.ruleId,
};

const String levelco = 'Levelco Telecom';
const String synthBank = 'Synth Bank';

void main() {
  group('AC-REG-08 loader rejection (V1–V19)', () {
    test('the synthetic fixture and the migrated A+B asset load', () {
      final TrustedDomainRegistry r = load(fixture());
      expect(r.schemaVersion, '1.2.0');
      final RegistryEntry e = r.entries.first;
      expect(e.fullHostComparisonHosts, <String>['levelco.gr', 'levelcotv.gr']);
      expect(e.fullIdentityComparisonHosts, <String>['levelco.gr']);
      expect(e.tokenAnchorHost, 'levelco.gr');
      expect(
        TrustedDomainRegistry.fromJsonString(
          abRegistryJson(),
          psl: psl,
        ).entries,
        hasLength(45),
      );
    });

    test('the production registry 1.3.0 loads', () {
      final TrustedDomainRegistry r = TrustedDomainRegistry.fromJsonString(
        File(kProductionRegistry).readAsStringSync(),
        psl: psl,
      );
      expect(r.schemaVersion, '1.2.0');
      expect(r.entries, hasLength(89));
      expect(
        r.entries.expand((RegistryEntry e) => e.exactHosts),
        hasLength(238),
      );
    });

    // Each case mutates a fresh copy of the fixture and names the rule whose
    // message the loader must report, so every case fails for its own rule.
    final List<(String, String, void Function(Map<String, Object?>))> cases =
        <(String, String, void Function(Map<String, Object?>))>[
          (
            'unsupported schema',
            'schemaVersion',
            (d) {
              d['schemaVersion'] = '9.9.9';
            },
          ),
          (
            'policy key in a 1.1.0 entry',
            'V2',
            (d) {
              d['schemaVersion'] = '1.1.0';
            },
          ),
          for (final String key in <String>[
            'impersonationTargetHosts',
            'fullHostOnlyTargetHosts',
            'messageClaimHosts',
            'senderClaimEligible',
          ])
            (
              'missing $key',
              'V3',
              (d) {
                entryOf(d, 'levelco').remove(key);
              },
            ),
          (
            'policy list is not an array',
            'V4',
            (d) {
              entryOf(d, 'levelco')['impersonationTargetHosts'] = 'levelco.gr';
            },
          ),
          (
            'non-string policy host',
            'V4',
            (d) {
              entryOf(d, 'levelco')['messageClaimHosts'] = <Object?>[7];
            },
          ),
          (
            'empty target string',
            'V4',
            (d) {
              entryOf(d, 'levelco')['fullHostOnlyTargetHosts'] = <String>[''];
            },
          ),
          (
            'uppercase duplicate',
            'V4',
            (d) {
              entryOf(d, 'levelco')['impersonationTargetHosts'] = <String>[
                'levelco.gr',
                'LEVELCO.gr',
              ];
            },
          ),
          (
            'target outside exactHosts',
            'V5',
            (d) {
              entryOf(d, 'levelco')['fullHostOnlyTargetHosts'] = <String>[
                'levelcotv.gr',
                'portal.levelco.gr',
              ];
            },
          ),
          (
            "another entry's host",
            'V5',
            (d) {
              entryOf(d, 'levelco')['fullHostOnlyTargetHosts'] = <String>[
                'synthbank.gr',
              ];
            },
          ),
          (
            'target equal to a suffix',
            'V5',
            (d) {
              final Map<String, Object?> e = entryOf(d, 'synthgov');
              e['authorizedSubdomainSuffixes'] = <String>['portal.synthgov.gr'];
              e['fullHostOnlyTargetHosts'] = <String>['portal.synthgov.gr'];
            },
          ),
          (
            'message-claim host outside exactHosts',
            'V5',
            (d) {
              entryOf(d, 'levelco')['messageClaimHosts'] = <String>[
                'levelco.gr',
                'ecare.levelco.gr',
              ];
            },
          ),
          (
            'duplicate within a list',
            'V6',
            (d) {
              entryOf(d, 'levelco')['messageClaimHosts'] = <String>[
                'levelco.gr',
                'levelco.gr',
              ];
            },
          ),
          (
            'list out of exactHosts order',
            'V7',
            (d) {
              entryOf(d, 'levelco')['messageClaimHosts'] = <String>[
                'levelcotv.gr',
                'levelco.gr',
              ];
            },
          ),
          (
            'host in both tiers',
            'V8',
            (d) {
              entryOf(d, 'levelco')['impersonationTargetHosts'] = <String>[
                'levelco.gr',
                'levelcotv.gr',
              ];
            },
          ),
          (
            'non-boolean eligibility',
            'V9',
            (d) {
              entryOf(d, 'levelco')['senderClaimEligible'] = 'true';
            },
          ),
          (
            'message-claim hosts on an ineligible entry',
            'V10',
            (d) {
              entryOf(d, 'levelco')['senderClaimEligible'] = false;
            },
          ),
          (
            'token under three normalized characters',
            'V11',
            (d) {
              entryOf(d, 'levelco')['protectedBrandTokens'] = <String>[
                'Levelco Plus',
                'L.',
              ];
            },
          ),
          (
            'tokens without a full identity target',
            'V11',
            (d) {
              final Map<String, Object?> e = entryOf(d, 'synthmail');
              e['protectedBrandTokens'] = <String>['Synthmail'];
            },
          ),
          (
            "bank whose only token normalizes under 3 characters",
            'V11',
            (d) {
              entryOf(d, 'synth-bank')['protectedBrandTokens'] = <String>['SB'];
            },
          ),
          (
            'bank without tokens',
            'V12',
            (d) {
              entryOf(d, 'synth-bank')['protectedBrandTokens'] = <String>[];
            },
          ),
          (
            'bank without a full identity target',
            'V12',
            (d) {
              final Map<String, Object?> e = entryOf(d, 'synth-bank');
              e['protectedBrandTokens'] = <String>[];
              e['fullHostOnlyTargetHosts'] = e['impersonationTargetHosts'];
              e['impersonationTargetHosts'] = <String>[];
            },
          ),
          (
            'targets of two entries on one registrable domain',
            'V14',
            (d) {
              final Map<String, Object?> e = entryOf(d, 'synthshop');
              e['exactHosts'] = <String>['shop.levelco.gr', 'www.synthshop.gr'];
              e['fullHostOnlyTargetHosts'] = <String>['shop.levelco.gr'];
            },
          ),
          (
            'full-host-only target under a private suffix',
            'V15',
            (d) {
              final Map<String, Object?> e = entryOf(d, 'synthshop');
              e['exactHosts'] = <String>[
                'synthshop.blogspot.com',
                'www.synthshop.gr',
              ];
              e['fullHostOnlyTargetHosts'] = <String>['synthshop.blogspot.com'];
            },
          ),
          (
            'two eligible entries whose names normalize equal',
            'V16',
            (d) {
              entryOf(d, 'synthgov')['displayNameEl'] = 'LÉVELCO TELECOM';
            },
          ),
          (
            'duplicate displayNameEn',
            'V17',
            (d) {
              entryOf(d, 'synthshop')['displayNameEn'] = 'Synthmail';
            },
          ),
          (
            'non-canonical category',
            'V18',
            (d) {
              entryOf(d, 'synthshop')['category'] = 'Retail_Chain';
            },
          ),
          (
            'unknown entry key',
            'V19',
            (d) {
              entryOf(d, 'synthshop')['notes'] = 'x';
            },
          ),
          (
            'unknown root key',
            'V19',
            (d) {
              d['comment'] = 'x';
            },
          ),
        ];

    for (final (
          String name,
          String rule,
          void Function(Map<String, Object?>) mutate,
        )
        in cases) {
      test('$rule: $name throws and fails closed', () {
        final Map<String, Object?> doc = fixture();
        mutate(doc);
        expect(
          () => load(doc),
          throwsA(
            isA<FormatException>().having(
              (FormatException e) => e.message,
              'message',
              contains(rule),
            ),
          ),
        );
        final SigouraEngine engine = engineFor(jsonEncode(doc));
        expect(engine.hasAssetIntegrityError, isTrue);
        expect(engine.assetIntegrityError, 'ASSET_REGISTRY_INVALID');
        final AnalysisResult r = run(engine, 'https://levelco.gr/');
        expect(r.riskLevel, RiskLevel.caution);
        expect(r.hadInternalError, isTrue);
        expect(ruleIds(r), contains('ASSET_INTEGRITY_ERROR'));
        expect(ruleIds(r), isNot(contains('REGISTRY_EXACT_HOST_MATCH')));
      });
    }

    group('V18 validates the raw category string (AB-01)', () {
      test('a canonical category loads unchanged', () {
        final TrustedDomainRegistry r = load(fixture());
        expect(r.entries.first.id, 'levelco');
        expect(r.entries.first.category, 'telecom');
      });

      final List<(String, String)> invalid = <(String, String)>[
        ('leading whitespace', ' telecom'),
        ('trailing whitespace', 'telecom '),
        ('leading and trailing whitespace', ' telecom '),
        ('uppercase control', 'Telecom'),
      ];
      for (final (String name, String category) in invalid) {
        test('$name is rejected by the parser and fails closed with a '
            'matching digest', () {
          final Map<String, Object?> doc = fixture();
          entryOf(doc, 'levelco')['category'] = category;
          expect(
            () => load(doc),
            throwsA(
              isA<FormatException>().having(
                (FormatException e) => e.message,
                'message',
                contains('V18'),
              ),
            ),
          );
          final String json = jsonEncode(doc);
          final SigouraEngine engine = engineFor(
            json,
            pinnedSha256: sha256HexUtf8(json),
          );
          expect(engine.hasAssetIntegrityError, isTrue);
          expect(engine.assetIntegrityError, 'ASSET_REGISTRY_INVALID');
          final AnalysisResult r = run(engine, 'https://levelco.gr/');
          expect(r.riskLevel, RiskLevel.caution);
          expect(r.hadInternalError, isTrue);
          expect(r.isPartialAnalysis, isTrue);
          expect(ruleIds(r), contains('ASSET_INTEGRITY_ERROR'));
          expect(ruleIds(r), isNot(contains('REGISTRY_EXACT_HOST_MATCH')));
          expect(attributed(r, levelco), isEmpty);
        });
      }

      test('schema 1.1.0 keeps its whitespace normalization', () {
        final Map<String, Object?> doc =
            jsonDecode(
                  File(
                    'test/fixtures/synthetic_registry.json',
                  ).readAsStringSync(),
                )
                as Map<String, Object?>;
        final Map<String, Object?> first = entriesOf(doc).first;
        expect(first['category'], 'government');
        first['category'] = ' government ';
        final TrustedDomainRegistry legacy =
            TrustedDomainRegistry.fromJsonString(jsonEncode(doc));
        expect(legacy.schemaVersion, '1.1.0');
        expect(legacy.entries.first.category, 'government');
        final SigouraEngine engine = engineFor(jsonEncode(doc));
        expect(engine.hasAssetIntegrityError, isFalse);
      });
    });

    test('V13: schema 1.2.0 without the PSL is rejected, never skipped', () {
      expect(
        () => load(fixture(), withPsl: false),
        throwsA(
          isA<FormatException>().having(
            (FormatException e) => e.message,
            'message',
            contains('V13'),
          ),
        ),
      );
    });

    test('schema 1.1.0 keeps its optional PSL and legacy derivation', () {
      final TrustedDomainRegistry legacy = TrustedDomainRegistry.fromJsonString(
        File('test/fixtures/synthetic_registry.json').readAsStringSync(),
      );
      for (final RegistryEntry e in legacy.entries) {
        expect(e.impersonationTargetHosts, e.exactHosts);
        expect(e.fullHostOnlyTargetHosts, isEmpty);
        expect(e.messageClaimHosts, e.exactHosts);
        expect(e.senderClaimEligible, isTrue);
      }
    });

    test('allowed: recognition-only hosts on a shared registrable domain or '
        'a private suffix, and name overlap with an ineligible entry', () {
      final Map<String, Object?> doc = fixture();
      final Map<String, Object?> shop = entryOf(doc, 'synthshop');
      shop['exactHosts'] = <String>[
        'shop.levelco.gr',
        'synthshop.blogspot.com',
        'www.synthshop.gr',
      ];
      shop['displayNameEl'] = 'Levelco Telecom';
      expect(load(doc).entries, hasLength(5));
    });
  });

  group('AC-REG-09 participation levels', () {
    SigouraEngine at(String id, String host, Level level) {
      final Map<String, Object?> doc = fixture();
      setLevel(doc, id, host, level);
      return engineOf(doc);
    }

    // (probe, organization, rule IDs, level → fires)
    final List<(String, String, String, String, Set<String>, Set<Level>)>
    table = <(String, String, String, String, Set<String>, Set<Level>)>[
      (
        'full-host skeleton',
        'levelcotv.gr',
        'https://lеvelcotv.gr/login',
        levelco,
        <String>{'URL_HOMOGLYPH_BRAND_SPOOF'},
        <Level>{Level.fullIdentity, Level.fullHostOnly},
      ),
      (
        'misleading subdomain (sequence)',
        'levelcotv.gr',
        'https://levelcotv.gr.verify.example/login',
        levelco,
        <String>{'URL_MISLEADING_BRAND_SUBDOMAIN'},
        <Level>{Level.fullIdentity, Level.fullHostOnly},
      ),
      (
        'misleading subdomain (hyphenated)',
        'levelcotv.gr',
        'https://levelcotv-gr.example/login',
        levelco,
        <String>{'URL_MISLEADING_BRAND_SUBDOMAIN'},
        <Level>{Level.fullIdentity, Level.fullHostOnly},
      ),
      (
        'registrable skeleton',
        'levelcotv.gr',
        'https://secure.lеvelcotv.gr/login',
        levelco,
        <String>{'URL_HOMOGLYPH_BRAND_SPOOF'},
        <Level>{Level.fullIdentity},
      ),
      (
        'label skeleton (5+)',
        'levelcotv.gr',
        'https://lеvelcotv.com/login',
        levelco,
        <String>{'URL_HOMOGLYPH_BRAND_SPOOF'},
        <Level>{Level.fullIdentity},
      ),
      (
        'name + term',
        'levelcotv.gr',
        'https://levelcotv-login.example/',
        levelco,
        <String>{'URL_BRAND_NAME_WITH_SENSITIVE_TERM'},
        <Level>{Level.fullIdentity},
      ),
      (
        'name only',
        'levelcotv.gr',
        'https://levelcotv.parcels.example/',
        levelco,
        <String>{'URL_BRAND_NAME_IN_UNLISTED_DOMAIN'},
        <Level>{Level.fullIdentity},
      ),
      (
        'fuzzy',
        'levelcotv.gr',
        'https://levelcotx.gr/login',
        levelco,
        <String>{'URL_LOOKALIKE_DOMAIN_SIMILARITY'},
        <Level>{Level.fullIdentity},
      ),
      (
        'bank one-letter',
        'sbank.gr',
        'https://sbamk.gr/login',
        synthBank,
        <String>{'URL_BANK_LOOKALIKE_DOMAIN'},
        <Level>{Level.fullIdentity},
      ),
      (
        'long-bank fuzzy',
        'synthcredit.gr',
        'https://synthcredjt.gr/login',
        synthBank,
        <String>{'URL_BANK_LOOKALIKE_DOMAIN'},
        <Level>{Level.fullIdentity},
      ),
    ];

    for (final (
          String comparator,
          String host,
          String probe,
          String org,
          Set<String> rules,
          Set<Level> fires,
        )
        in table) {
      for (final Level level in Level.values) {
        test(
          '$comparator: ${level.name} ${fires.contains(level) ? 'fires' : 'is silent'}',
          () {
            final String id = org == levelco ? 'levelco' : 'synth-bank';
            final AnalysisResult r = run(at(id, host, level), probe);
            final Set<String> got = attributed(r, org).intersection(<String>{
              'URL_HOMOGLYPH_BRAND_SPOOF',
              'URL_MISLEADING_BRAND_SUBDOMAIN',
              'URL_BRAND_NAME_WITH_SENSITIVE_TERM',
              'URL_BRAND_NAME_IN_UNLISTED_DOMAIN',
              'URL_LOOKALIKE_DOMAIN_SIMILARITY',
              'URL_BANK_LOOKALIKE_DOMAIN',
            });
            if (fires.contains(level)) {
              expect(got, rules, reason: probe);
            } else {
              expect(got, isEmpty, reason: probe);
            }
          },
        );
      }
    }

    for (final Level level in Level.values) {
      test('Unicode-separator promotion: ${level.name}', () {
        final AnalysisResult r = run(
          at('levelco', 'levelcotv.gr', level),
          'https://levelcotv。gr/login',
        );
        final bool promoted = level != Level.recognitionOnly;
        expect(
          ruleIds(r),
          contains(
            promoted ? 'URL_UNICODE_SEPARATOR_SPOOF' : 'URL_UNICODE_SEPARATOR',
          ),
        );
        expect(ruleIds(r).contains('URL_UNICODE_SEPARATOR_SPOOF'), promoted);
        expect(r.riskLevel, promoted ? RiskLevel.highRisk : RiskLevel.caution);
      });

      test('own-registrable name exemption: ${level.name}', () {
        // An unlisted sibling on the probe host's registrable domain that
        // carries the entry's name and a sensitive term.
        final AnalysisResult r = run(
          at('levelco', 'levelcotv.gr', level),
          'https://levelco-login.levelcotv.gr/',
        );
        expect(
          attributed(r, levelco).contains('URL_BRAND_NAME_WITH_SENSITIVE_TERM'),
          level != Level.fullIdentity,
        );
      });

      test('exact recognition and unauthorized sibling: ${level.name}', () {
        final SigouraEngine engine = at('levelco', 'levelcotv.gr', level);
        final AnalysisResult exact = run(engine, 'https://levelcotv.gr/');
        expect(
          attributed(exact, levelco),
          contains('REGISTRY_EXACT_HOST_MATCH'),
        );
        expect(exact.riskLevel, RiskLevel.noIndicatorsDetected);
        // Sibling success = no official recognition (not a fixed risk level).
        for (final String sibling in <String>[
          'https://sigoura-check.levelcotv.gr/',
          'https://www.levelcotv.gr/',
        ]) {
          final Set<String> ids = ruleIds(run(engine, sibling));
          expect(ids, isNot(contains('REGISTRY_EXACT_HOST_MATCH')));
          expect(ids, isNot(contains('REGISTRY_AUTHORIZED_SUBDOMAIN_MATCH')));
        }
      });
    }

    test(
      'mixed script stays HIGH_RISK at every level (registry-independent)',
      () {
        for (final Level level in Level.values) {
          final AnalysisResult r = run(
            at('levelco', 'levelcotv.gr', level),
            'https://lеvelcotv.gr/login',
          );
          expect(ruleIds(r), contains('URL_HOMOGLYPH_MIXED_SCRIPT'));
          expect(r.riskLevel, RiskLevel.highRisk);
        }
      },
    );

    test('recognition-only and full-host-only entries carry no names', () {
      final SigouraEngine engine = engineOf(fixture());
      for (final String probe in <String>[
        'https://synthmail-login.example/',
        'https://synthshop-login.example/',
        'https://synthmajl.gr/login',
      ]) {
        final AnalysisResult r = run(engine, probe);
        expect(attributed(r, 'Synthmail'), isEmpty, reason: probe);
        expect(attributed(r, 'Synthshop'), isEmpty, reason: probe);
      }
      // Full-host-only entry: full-host protection only.
      expect(
        attributed(
          run(engine, 'https://webmail.synthmail.gr.verify.example/'),
          'Synthmail',
        ),
        contains('URL_MISLEADING_BRAND_SUBDOMAIN'),
      );
      // Recognition-only entry: recognized, never a comparison target.
      final SigouraEngine e2 = engine;
      expect(
        attributed(run(e2, 'https://www.synthshop.gr/'), 'Synthshop'),
        contains('REGISTRY_EXACT_HOST_MATCH'),
      );
      expect(
        attributed(
          run(e2, 'https://www.synthshop.gr.verify.example/'),
          'Synthshop',
        ),
        isEmpty,
      );
    });
  });

  group('AC-REG-10 ordering and union', () {
    test('U(E) and T(E) follow exactHosts order for interleaved tiers', () {
      final Map<String, Object?> doc = fixture();
      final Map<String, Object?> e = entryOf(doc, 'levelco');
      e['impersonationTargetHosts'] = <String>['levelco.gr', 'www.levelco.gr'];
      e['fullHostOnlyTargetHosts'] = <String>[
        'account.levelco.gr',
        'levelcotv.gr',
      ];
      final RegistryEntry entry = load(doc).entries.first;
      expect(entry.exactHosts.first, 'account.levelco.gr');
      expect(entry.fullHostComparisonHosts, entry.exactHosts);
      expect(entry.fullIdentityComparisonHosts, <String>[
        'levelco.gr',
        'www.levelco.gr',
      ]);
      // Token anchor is the first full identity target, not exactHosts.first.
      expect(entry.tokenAnchorHost, 'levelco.gr');
      final AnalysisResult r = run(
        engineOf(doc),
        'https://levelcoplus-login.example/',
      );
      expect(
        attributed(r, levelco),
        contains('URL_BRAND_NAME_WITH_SENSITIVE_TERM'),
      );
    });

    test('competing misleading-subdomain winner is unchanged when unrelated '
        'full-host-only or recognition-only hosts are added', () {
      const String probe =
          'https://levelco.gr.synthbank.gr.verify.example/login';
      final AnalysisResult before = run(engineOf(fixture()), probe);
      final Map<String, Object?> doc = fixture();
      final Map<String, Object?> bank = entryOf(doc, 'synth-bank');
      bank['exactHosts'] = <String>[
        'aaa.synthbank.gr',
        ...strings(bank['exactHosts']),
      ];
      bank['fullHostOnlyTargetHosts'] = <String>['aaa.synthbank.gr'];
      final Map<String, Object?> lv = entryOf(doc, 'levelco');
      lv['exactHosts'] = <String>[
        ...strings(lv['exactHosts']),
        'zzz.levelco.gr',
      ];
      final AnalysisResult after = run(engineOf(doc), probe);
      expect(
        attributed(before, levelco),
        contains('URL_MISLEADING_BRAND_SUBDOMAIN'),
      );
      expect(
        jsonEncode(after.toWireMap()['observedEvidence']),
        jsonEncode(before.toWireMap()['observedEvidence']),
      );
      expect(after.riskLevel, before.riskLevel);
    });

    test('competing fuzzy winner is unchanged by added non-target hosts', () {
      // `levelcotx` is one edit from Levelco's `levelcotv` (full identity in
      // this variant). A closer `levelcotx.com` added to Synthshop changes the
      // winner only when it is a full identity target.
      const String probe = 'https://levelcotx.gr/login';
      Map<String, Object?> variant(Level? shopLevel) {
        final Map<String, Object?> doc = fixture();
        setLevel(doc, 'levelco', 'levelcotv.gr', Level.fullIdentity);
        if (shopLevel != null) {
          entryOf(doc, 'synthshop')['exactHosts'] = <String>[
            'levelcotx.com',
            'www.synthshop.gr',
          ];
          setLevel(doc, 'synthshop', 'levelcotx.com', shopLevel);
        }
        return doc;
      }

      // The fuzzy winner and its attribution live in heuristicInferences
      // (AB-04): assert them there, not via observedEvidence or severity.
      List<Object?> fuzzyWinners(AnalysisResult r) => <Object?>[
        for (final EvidenceItem e in r.heuristicInferences)
          if (e.ruleId == 'URL_LOOKALIKE_DOMAIN_SIMILARITY')
            e.params['organization'],
      ];

      final AnalysisResult before = run(engineOf(variant(null)), probe);
      expect(fuzzyWinners(before), <Object?>[levelco]);
      for (final Level level in <Level>[
        Level.fullHostOnly,
        Level.recognitionOnly,
      ]) {
        final AnalysisResult after = run(engineOf(variant(level)), probe);
        expect(fuzzyWinners(after), <Object?>[levelco], reason: level.name);
        expect(
          jsonEncode(after.toWireMap()['heuristicInferences']),
          jsonEncode(before.toWireMap()['heuristicInferences']),
          reason: level.name,
        );
        expect(
          jsonEncode(after.toWireMap()['observedEvidence']),
          jsonEncode(before.toWireMap()['observedEvidence']),
          reason: level.name,
        );
        expect(after.riskLevel, before.riskLevel);
      }
      // Non-vacuity: as a full identity target the closer host wins.
      final AnalysisResult changed = run(
        engineOf(variant(Level.fullIdentity)),
        probe,
      );
      expect(fuzzyWinners(changed), <Object?>['Synthshop']);
    });

    test('prose mentions are unaffected by host order', () {
      final Map<String, Object?> doc = fixture();
      final TrustedDomainRegistry a = load(doc);
      final Map<String, Object?> e = entryOf(doc, 'levelco');
      e['exactHosts'] = strings(e['exactHosts']).reversed.toList();
      for (final String k in <String>[
        'impersonationTargetHosts',
        'fullHostOnlyTargetHosts',
        'messageClaimHosts',
      ]) {
        e[k] = strings(e['exactHosts']).where(strings(e[k]).contains).toList();
      }
      final TrustedDomainRegistry b = load(doc);
      const String prose = 'levelco plus και synth bank';
      expect(
        b.findMentionedOrganizations(prose).map((RegistryEntry x) => x.id),
        a.findMentionedOrganizations(prose).map((RegistryEntry x) => x.id),
      );
      expect(
        a.findMentionedOrganizations(prose).map((RegistryEntry x) => x.id),
        <String>['levelco', 'synth-bank'],
      );
    });
  });

  group('AC-REG-11 claim marker (engine)', () {
    Map<String, String>? paramsOf(AnalysisResult r, String ruleId) {
      for (final EvidenceItem e in itemsOf(r)) {
        if (e.ruleId == ruleId) return e.params;
      }
      return null;
    }

    const Map<String, String> marker = <String, String>{
      kRegistryClaimScopeParam: kRegistryClaimScopeDestinationOnly,
    };

    test('constant name and value', () {
      expect(kRegistryClaimScopeParam, 'registryClaimScope');
      expect(kRegistryClaimScopeDestinationOnly, 'destinationOnly');
    });

    test('emitted exactly for exact hosts outside messageClaimHosts, on the '
        'match and its stale companion', () {
      final SigouraEngine engine = engineOf(fixture());
      final Map<String, (String, bool)> hosts = <String, (String, bool)>{
        'levelco.gr': (levelco, false),
        'levelcotv.gr': (levelco, true), // full-host-only
        'account.levelco.gr': (levelco, true), // recognition-only
        'synthbank.gr': (synthBank, false),
        'webmail.synthmail.gr': ('Synthmail', true),
        'www.synthshop.gr': ('Synthshop', true),
        'synthgov.gr': ('Synthgov Portal', true),
      };
      for (final MapEntry<String, (String, bool)> h in hosts.entries) {
        final (String org, bool destinationOnly) = h.value;
        for (final DateTime at in <DateTime>[kFresh, kAllStale]) {
          final AnalysisResult r = run(engine, 'https://${h.key}/', at: at);
          expect(paramsOf(r, 'REGISTRY_EXACT_HOST_MATCH'), <String, String>{
            'organization': org,
            if (destinationOnly) ...marker,
          }, reason: h.key);
          final Map<String, String>? stale = paramsOf(
            r,
            'REGISTRY_ENTRY_STALE',
          );
          if (at == kFresh) {
            expect(stale, isNull);
          } else {
            expect(stale, isNotNull, reason: h.key);
            expect(
              stale![kRegistryClaimScopeParam],
              destinationOnly ? kRegistryClaimScopeDestinationOnly : null,
            );
            expect(stale.keys.toSet(), <String>{
              'organization',
              'ageDays',
              if (destinationOnly) kRegistryClaimScopeParam,
            });
          }
        }
      }
    });

    test('never on suffix matches or impersonation evidence', () {
      final SigouraEngine engine = engineOf(fixture());
      final AnalysisResult suffix = run(
        engine,
        'https://portal.synthgov.gr/',
        at: kAllStale,
      );
      expect(
        paramsOf(suffix, 'REGISTRY_AUTHORIZED_SUBDOMAIN_MATCH'),
        <String, String>{'organization': 'Synthgov Portal'},
      );
      expect(
        paramsOf(
          suffix,
          'REGISTRY_ENTRY_STALE',
        )!.containsKey(kRegistryClaimScopeParam),
        isFalse,
      );
      for (final String probe in <String>[
        'https://levelcotv.gr.verify.example/',
        'https://lеvelcotv.gr/',
        'https://levelcoplus-login.example/',
        'https://synthbamk.gr/',
        'https://webmail.synthmail.gr.verify.example/',
      ]) {
        for (final EvidenceItem e in itemsOf(run(engine, probe))) {
          expect(e.params.containsKey(kRegistryClaimScopeParam), isFalse);
        }
      }
    });

    test('never on legacy data (migrated A+B production and schema 1.1.0)', () {
      final String production = abRegistryJson();
      final SigouraEngine engine = engineFor(production);
      expect(engine.hasAssetIntegrityError, isFalse);
      final TrustedDomainRegistry registry =
          TrustedDomainRegistry.fromJsonString(production, psl: psl);
      int matches = 0;
      for (final RegistryEntry e in registry.entries) {
        for (final String host in e.exactHosts) {
          for (final DateTime at in <DateTime>[kFresh, kAllStale]) {
            final AnalysisResult r = run(engine, 'https://$host/login', at: at);
            expect(ruleIds(r), contains('REGISTRY_EXACT_HOST_MATCH'));
            matches++;
            for (final EvidenceItem item in itemsOf(r)) {
              expect(
                item.params.containsKey(kRegistryClaimScopeParam),
                isFalse,
              );
            }
          }
        }
      }
      expect(matches, 250);
      final String legacy = File(
        'test/fixtures/synthetic_registry.json',
      ).readAsStringSync();
      final SigouraEngine legacyEngine = engineFor(legacy);
      for (final RegistryEntry e in TrustedDomainRegistry.fromJsonString(
        legacy,
        psl: psl,
      ).entries) {
        for (final String host in e.exactHosts) {
          for (final EvidenceItem item in itemsOf(
            run(legacyEngine, 'https://$host/', at: kAllStale),
          )) {
            expect(item.params.containsKey(kRegistryClaimScopeParam), isFalse);
          }
        }
      }
    });

    test('Production registry: legacy hosts unmarked, every added host '
        'destinationOnly', () {
      final String production = File(kProductionRegistry).readAsStringSync();
      final SigouraEngine engine = engineFor(production);
      expect(engine.hasAssetIntegrityError, isFalse);
      final Set<String> legacyHosts = TrustedDomainRegistry.fromJsonString(
        abRegistryJson(),
        psl: psl,
      ).entries.expand((RegistryEntry e) => e.exactHosts).toSet();
      expect(legacyHosts, hasLength(125));
      final Set<String> addedSeen = <String>{};
      int legacyMatches = 0;
      int addedMatches = 0;
      for (final RegistryEntry e in TrustedDomainRegistry.fromJsonString(
        production,
        psl: psl,
      ).entries) {
        for (final String host in e.exactHosts) {
          final bool legacy = legacyHosts.contains(host);
          expect(e.messageClaimHosts.contains(host), legacy, reason: host);
          for (final DateTime at in <DateTime>[kFresh, kAllStale]) {
            final AnalysisResult r = run(engine, 'https://$host/login', at: at);
            final List<EvidenceItem> exact = itemsOf(r)
                .where(
                  (EvidenceItem i) => i.ruleId == 'REGISTRY_EXACT_HOST_MATCH',
                )
                .toList();
            expect(exact, hasLength(1), reason: host);
            if (legacy) {
              legacyMatches++;
              for (final EvidenceItem item in itemsOf(r)) {
                expect(
                  item.params.containsKey(kRegistryClaimScopeParam),
                  isFalse,
                  reason: host,
                );
              }
            } else {
              addedMatches++;
              addedSeen.add(host);
              expect(
                exact.single.params[kRegistryClaimScopeParam],
                kRegistryClaimScopeDestinationOnly,
                reason: host,
              );
              for (final EvidenceItem item in itemsOf(r)) {
                if (item.params.containsKey(kRegistryClaimScopeParam)) {
                  expect(
                    item.params[kRegistryClaimScopeParam],
                    kRegistryClaimScopeDestinationOnly,
                    reason: host,
                  );
                }
              }
            }
          }
        }
      }
      expect(legacyMatches, 250);
      expect(addedSeen, hasLength(113));
      expect(addedMatches, 226);
      expect(
        addedSeen,
        containsAll(<String>['1521.aade.gr', 'webchannel.1521.aade.gr']),
      );
    });
  });

  group('AC-REG-17 integrity versus stale valid data (registry)', () {
    test('corrupted bytes and digest mismatch fail closed', () {
      final String good = jsonEncode(fixture());
      final String corrupted = good.substring(0, good.length - 7);
      final SigouraEngine a = engineFor(corrupted);
      expect(a.assetIntegrityError, 'ASSET_REGISTRY_INVALID');
      final SigouraEngine b = engineFor(
        good,
        pinnedSha256: sha256HexUtf8(corrupted),
      );
      expect(b.assetIntegrityError, 'ASSET_DIGEST_MISMATCH_REGISTRY');
      for (final SigouraEngine e in <SigouraEngine>[a, b]) {
        final AnalysisResult r = run(e, 'https://levelco.gr/');
        expect(r.riskLevel, RiskLevel.caution);
        expect(ruleIds(r), contains('ASSET_INTEGRITY_ERROR'));
        expect(r.hadInternalError, isTrue);
      }
    });

    test('stale valid data stays operational for every level and claim '
        'scope, with exact recognition intact', () {
      final SigouraEngine engine = engineOf(fixture());
      for (final String host in <String>[
        'synthbank.gr', // full identity, claim host
        'levelco.gr', // full identity, claim host
        'levelcotv.gr', // full-host-only, destination-only
        'account.levelco.gr', // recognition-only, destination-only
        'webmail.synthmail.gr', // full-host-only entry
        'www.synthshop.gr', // recognition-only entry
      ]) {
        final AnalysisResult r = run(engine, 'https://$host/', at: kAllStale);
        expect(r.hadInternalError, isFalse);
        expect(r.riskLevel, RiskLevel.caution, reason: host);
        expect(
          ruleIds(r),
          containsAll(<String>[
            'REGISTRY_EXACT_HOST_MATCH',
            'REGISTRY_ENTRY_STALE',
          ]),
        );
        expect(r.metadata.staleRegistryEntryCount, 5);
      }
      // Structural protection is unaffected by staleness.
      expect(
        run(
          engine,
          'https://levelcotv.gr.verify.example/',
          at: kAllStale,
        ).riskLevel,
        RiskLevel.highRisk,
      );
    });
  });

  group('AC-REG-18 180/181-day registry boundary', () {
    test('verifiedAt + 180 days is fresh; + 181 days is stale', () {
      final SigouraEngine engine = engineOf(fixture());
      final DateTime verified = DateTime.utc(2026, 11, 30); // levelco
      final AnalysisResult day180 = run(
        engine,
        'https://levelco.gr/',
        at: verified.add(const Duration(days: 180)),
      );
      final AnalysisResult day181 = run(
        engine,
        'https://levelco.gr/',
        at: verified.add(const Duration(days: 181)),
      );
      expect(ruleIds(day180), isNot(contains('REGISTRY_ENTRY_STALE')));
      expect(day180.riskLevel, RiskLevel.noIndicatorsDetected);
      expect(ruleIds(day181), contains('REGISTRY_ENTRY_STALE'));
      expect(day181.riskLevel, RiskLevel.caution);
      final TrustedDomainRegistry r = load(fixture());
      final RegistryEntry e = r.entries.first;
      expect(
        e.isStaleAt(verified.add(const Duration(days: 180)), 180),
        isFalse,
      );
      expect(e.isStaleAt(verified.add(const Duration(days: 181)), 180), isTrue);
    });
  });

  group('AC-REG-20 zero user-content echo (engine)', () {
    test('new evidence paths carry only static keys and registry names', () {
      final SigouraEngine engine = engineOf(fixture());
      final Set<String> names = <String>{
        for (final RegistryEntry e in load(fixture()).entries) e.displayNameEn,
      };
      const List<String> canaryInputs = <String>[
        'https://levelcotv.gr/qzxpathcanary?q=qzxquerycanary#qzxfrag',
        'https://account.levelco.gr/qzxpathcanary',
        'https://user:qzxsecretcanary@levelcotv.gr/',
        'https://qzxsubcanary.levelcotv.gr/',
        'https://levelcotv.gr.qzxhostcanary.example/',
        'https://levelcotv-gr.qzxhostcanary.example/',
        'https://lеvelcotv.gr/qzxpathcanary',
        'https://levelcotv。gr/qzxpathcanary',
        'https://webmail.synthmail.gr.qzxhostcanary.example/',
        'https://www.synthshop.gr/qzxpathcanary',
        'Qzxprosecanary https://levelcotv.gr/ https://levelco.gr/qzxpathcanary',
      ];
      for (final String input in canaryInputs) {
        for (final DateTime at in <DateTime>[kFresh, kAllStale]) {
          final AnalysisResult r = run(engine, input, at: at);
          final String wire = jsonEncode(r.toWireMap()).toLowerCase();
          expect(wire.contains('qzx'), isFalse, reason: input);
          for (final EvidenceItem e in itemsOf(r)) {
            for (final MapEntry<String, String> p in e.params.entries) {
              switch (p.key) {
                case 'organization':
                  expect(names, contains(p.value));
                case 'ageDays':
                  expect(p.value, matches(RegExp(r'^\d+$')));
                case kRegistryClaimScopeParam:
                  expect(p.value, kRegistryClaimScopeDestinationOnly);
                  expect(
                    e.ruleId,
                    anyOf('REGISTRY_EXACT_HOST_MATCH', 'REGISTRY_ENTRY_STALE'),
                  );
                default:
                  fail('unexpected parameter ${p.key} on ${e.ruleId}');
              }
            }
          }
        }
      }
    });
  });

  group('Independent HIGH_RISK preservation and L-1 (preserved)', () {
    test('multi-link inputs with destination-only links keep HIGH_RISK', () {
      final SigouraEngine engine = engineOf(fixture());
      for (final String input in <String>[
        'Bill https://levelcotv.gr/ or https://user@levelco.gr@spoof.example/login',
        'Bill https://account.levelco.gr/ https://levelcotv.gr/ '
            'https://levelcotv.gr.verify.example/login',
        'Bill https://levelcotv.gr/ https://ebanking.synthbank.gr/ '
            'https://sbamk.gr/login',
      ]) {
        final AnalysisResult r = run(engine, input);
        expect(r.riskLevel, RiskLevel.highRisk, reason: input);
        expect(
          itemsOf(r).any(
            (EvidenceItem e) =>
                e.params[kRegistryClaimScopeParam] ==
                kRegistryClaimScopeDestinationOnly,
          ),
          isTrue,
          reason: 'destination-only recognition present: $input',
        );
      }
    });

    test('explicit credential transmission stays HIGH_RISK on a '
        'destination-only host', () {
      final SigouraEngine engine = engineOf(fixture());
      final AnalysisResult r = run(
        engine,
        'Levelco: Send your OTP code to us by reply to complete '
        'verification at https://levelcotv.gr',
      );
      expect(r.riskLevel, RiskLevel.highRisk);
      expect(ruleIds(r), contains('COMPOUND_CREDENTIAL_HARVESTING'));
      expect(ruleIds(r), contains('REGISTRY_EXACT_HOST_MATCH'));
    });

    test('L-1 alternate-suffix sibling keeps the existing dist-0 CAUTION '
        '(migrated production data)', () {
      final SigouraEngine engine = engineFor(
        File(kProductionRegistry).readAsStringSync(),
      );
      expect(engine.hasAssetIntegrityError, isFalse);
      for (final String host in <String>[
        'sigoura-check.acscourier.net',
        'sigoura-check.acscourier.gr',
      ]) {
        final AnalysisResult r = run(engine, 'https://$host/');
        expect(r.riskLevel, RiskLevel.caution, reason: host);
        expect(
          attributed(r, 'ACS Courier'),
          contains('URL_LOOKALIKE_DOMAIN_SIMILARITY'),
          reason: host,
        );
        expect(ruleIds(r), isNot(contains('REGISTRY_EXACT_HOST_MATCH')));
      }
    });
  });
}
