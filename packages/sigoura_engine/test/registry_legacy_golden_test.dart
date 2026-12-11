import 'dart:convert';
import 'dart:io';

import 'package:sigoura_engine/sigoura_engine.dart';
import 'package:test/test.dart';

/// Registry legacy equivalence (AC-REG-02, AC-REG-04, AC-REG-05,
/// AC-REG-06, engine part).
///
/// The goldens were generated once from an extracted `af63372` copy with the
/// frozen `0.5.1-phase2b` engine and the approved schema 1.1.0 registry. They
/// are never regenerated from this implementation. Every case is replayed on
/// the candidate engine with the original schema 1.1.0 registry (embedded in
/// the golden file) and with the migrated schema 1.2.0 production registry,
/// and must produce byte-identical canonical JSON. The only exclusions are the
/// approved `engineVersion` and `registryVersion` metadata, which are asserted
/// separately.
///
/// The migrated A+B registry 1.2.0 is now a historical
/// fixture extracted from `1daa46e`. The production registry 1.3.0 is
/// replayed against the same unchanged goldens and must equal them in every
/// case except the exact reviewed differences in
/// [kStageCApprovedGoldenDifferences]. Unlisted differences fail, and listed
/// differences that do not occur fail.
const String kGoldenPath = 'test/fixtures/legacy_af63372_engine_golden.json';
const String kGoldenSha256 =
    'd5401a0396c43b463f19811c401526147992b26a13a29e462c16585badf9ecaf';
const String kProductionRegistryPath =
    '../../app/assets/engine/gr_trusted_domains.v1.json';
const String kProductionRegistrySha256 =
    'c66060d4136f35e8098063b5b54b7d0052759e6fcce6d303be5d437ea6885dea';
const String kAbRegistryFixturePath =
    'test/fixtures/registry_policy/ab_production_registry.v1_2_0.json';
const String kAbRegistrySha256 =
    '773572f34c8557f1a5b43f9070d60318d3f7e33c65a83f5e5b54f3323d5ca29e';
const String kApprovedEngineVersion = '0.6.0';

/// Production ruleset version. The ruleset content is unchanged
/// since the goldens; only its version label changed from the historical
/// [kHistoricalRulesetVersion] recorded in every golden result.
const String kProductionRulesetVersion = '1.1.1';
const String kHistoricalRulesetVersion = '1.1.1-phase2b';
const String kHistoricalRulesetSha256 =
    '99590c296acda297c38316c819710ebae2b5f1b78c7b1e2b6360b6ddd568e7f2';

/// The two approved engine-golden differences (Nova exact host,
/// `destinationOnly`), keyed by case id and pinned time, with the full
/// expected canonical result.
const Map<String, String> kStageCApprovedGoldenDifferences = <String, String>{
  'E00996 fresh':
      '{"hadInternalError":false,"heuristicInferences":[],"isOfflineOnly":true,'
      '"isPartialAnalysis":false,"metadata":{"isAnalysisImplemented":true,'
      '"oldestRegistryEntryVerifiedAt":"2026-11-29",'
      '"rulesetVersion":"1.1.1-phase2b","staleRegistryEntryCount":0},'
      '"observedEvidence":[{"localizationKey":"registryHostMatchedNotProof",'
      '"params":{"organization":"Nova","registryClaimScope":"destinationOnly"},'
      '"ruleId":"REGISTRY_EXACT_HOST_MATCH","severity":"info",'
      '"signalType":"observedEvidence"}],"riskLevel":"noIndicatorsDetected",'
      '"timedOut":false,"unavailableVerifications":[{"localizationKey":'
      '"offlineUnavailableChecks","params":{},'
      '"ruleId":"OFFLINE_LIMITS_NO_LIVE_VERIFICATION","severity":"info",'
      '"signalType":"unavailableVerification"}]}',
  'E00996 stale':
      '{"hadInternalError":false,"heuristicInferences":[],"isOfflineOnly":true,'
      '"isPartialAnalysis":false,"metadata":{"isAnalysisImplemented":true,'
      '"oldestRegistryEntryVerifiedAt":"2026-11-29",'
      '"rulesetVersion":"1.1.1-phase2b","staleRegistryEntryCount":31},'
      '"observedEvidence":[{"localizationKey":"registryHostMatchedNotProof",'
      '"params":{"organization":"Nova","registryClaimScope":"destinationOnly"},'
      '"ruleId":"REGISTRY_EXACT_HOST_MATCH","severity":"info",'
      '"signalType":"observedEvidence"}],"riskLevel":"caution",'
      '"timedOut":false,"unavailableVerifications":[{"localizationKey":'
      '"offlineUnavailableChecks","params":{},'
      '"ruleId":"OFFLINE_LIMITS_NO_LIVE_VERIFICATION","severity":"info",'
      '"signalType":"unavailableVerification"},{"localizationKey":'
      '"registryEntryStaleCaution","params":{"ageDays":"181",'
      '"organization":"Nova","registryClaimScope":"destinationOnly"},'
      '"ruleId":"REGISTRY_ENTRY_STALE","severity":"medium",'
      '"signalType":"unavailableVerification"}]}',
};
const String kBaselineRegistrySha256 =
    '4ab53a5054c06262fec3de5eda0da2aa61259c95fb0e59e06c1d33791b68d788';
const List<String> kLegacyEntryKeys = <String>[
  'id',
  'category',
  'displayNameEl',
  'displayNameEn',
  'exactHosts',
  'authorizedSubdomainSuffixes',
  'protectedBrandTokens',
  'verifiedAt',
  'verificationSources',
];

Object? _canonicalize(Object? v) {
  if (v is Map) {
    final List<String> keys = v.keys.map((Object? k) => k.toString()).toList()
      ..sort();
    return <String, Object?>{
      for (final String k in keys) k: _canonicalize(v[k]),
    };
  }
  if (v is List) {
    return v.map(_canonicalize).toList();
  }
  return v;
}

/// Same canonicalization as the baseline generator (golden header).
String canonicalResult(AnalysisResult r) {
  final Map<String, Object?> wire = r.toWireMap();
  wire['metadata'] =
      Map<String, Object?>.from(wire['metadata']! as Map<String, Object?>)
        ..remove('engineVersion')
        ..remove('registryVersion');
  // The production ruleset carries a version-only relabel of the golden
  // ruleset (asserted byte for byte in AC-REG-01/02). Map exactly that label
  // back; any other value still fails the comparison.
  final Map<String, Object?> metadata =
      wire['metadata']! as Map<String, Object?>;
  expect(metadata['rulesetVersion'], kProductionRulesetVersion);
  metadata['rulesetVersion'] = kHistoricalRulesetVersion;
  return jsonEncode(_canonicalize(wire));
}

void main() {
  final String goldenRaw = File(kGoldenPath).readAsStringSync();
  final Map<String, Object?> golden =
      jsonDecode(goldenRaw) as Map<String, Object?>;
  final Map<String, Object?> header = golden['header']! as Map<String, Object?>;
  final List<String> results = (golden['results']! as List<Object?>)
      .cast<String>();
  final List<Map<String, Object?>> cases = (golden['cases']! as List<Object?>)
      .cast<Map<String, Object?>>();
  final Map<String, DateTime> times = <String, DateTime>{
    for (final MapEntry<String, Object?> e
        in (header['referenceTimesUtc']! as Map<String, Object?>).entries)
      e.key: DateTime.parse(e.value! as String),
  };
  final String baselineRegistryJson = golden['baselineRegistryJson']! as String;

  final String pslData = File(
    'data/psl/public_suffix_list.dat',
  ).readAsStringSync();
  final String confusablesTsv = File(
    'data/unicode/confusables_latin_greek_cyrillic.tsv',
  ).readAsStringSync();
  final String rulesetJson = File(
    'data/rules/ruleset.v1.json',
  ).readAsStringSync();
  // Historical migrated A+B registry 1.2.0 (extracted from 1daa46e).
  final String migratedRegistryJson = File(
    kAbRegistryFixturePath,
  ).readAsStringSync();
  final String productionRegistryJson = File(
    kProductionRegistryPath,
  ).readAsStringSync();

  SigouraEngine engineWith(String registryJson) {
    final SigouraEngine engine = SigouraEngine.fromAssetStrings(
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
    return engine;
  }

  group('AC-REG-01/02 golden provenance', () {
    test('goldens come from the extracted af63372 baseline', () {
      expect(sha256HexUtf8(goldenRaw), kGoldenSha256);
      expect(sha256HexUtf8(migratedRegistryJson), kAbRegistrySha256);
      expect(
        header['sourceCommit'],
        'af63372cff65f5e42623791b74dc3eb21755530d',
      );
      expect(header['baselineEngineVersion'], '0.5.1-phase2b');
      expect(header['baselineRegistryVersion'], '1.1.0');
      final Map<String, Object?> digests =
          header['assetSha256']! as Map<String, Object?>;
      expect(digests['registry'], kBaselineRegistrySha256);
      expect(sha256HexUtf8(baselineRegistryJson), kBaselineRegistrySha256);
      // PSL and confusables are unchanged since the baseline. The ruleset
      // differs only in its version label: restoring the historical label
      // reproduces the golden ruleset digest byte for byte.
      expect(digests['psl'], kBundledPslSha256);
      expect(digests['confusables'], kBundledConfusablesSha256);
      expect(digests['ruleset'], kHistoricalRulesetSha256);
      expect(kBundledRulesetSha256, isNot(kHistoricalRulesetSha256));
      const String productionLabel =
          '"rulesetVersion": "$kProductionRulesetVersion"';
      expect(productionLabel.allMatches(rulesetJson), hasLength(1));
      expect(
        sha256HexUtf8(
          rulesetJson.replaceFirst(
            productionLabel,
            '"rulesetVersion": "$kHistoricalRulesetVersion"',
          ),
        ),
        kHistoricalRulesetSha256,
      );
      expect(sha256HexUtf8(pslData), kBundledPslSha256);
      expect(sha256HexUtf8(confusablesTsv), kBundledConfusablesSha256);
      expect(sha256HexUtf8(rulesetJson), kBundledRulesetSha256);
      expect(cases, hasLength(header['caseCount']! as int));
      expect(results, hasLength(header['distinctResultCount']! as int));
      expect(times.keys, containsAll(<String>['fresh', 'stale']));
      // Corpus coverage (AC-REG-02): every exact host and token, multi-link,
      // both caps and the existing test inputs.
      final Set<String> groups = <String>{
        for (final Map<String, Object?> c in cases)
          (c['group']! as String).split(':').first,
      };
      expect(groups, <String>{'host', 'token', 'multi', 'cap', 'existing'});
      expect(
        cases
            .where((c) => c['group'] == 'cap:chars')
            .every((c) => (c['input']! as String).length > 16384),
        isTrue,
      );
      // Host chunks of 24 links; the last chunk is the remainder.
      final Iterable<Map<String, Object?>> overCap = cases.where(
        (c) =>
            c['group'] == 'cap:urls' &&
            'https://'.allMatches(c['input']! as String).length > 20,
      );
      expect(overCap.length, greaterThanOrEqualTo(5));
      // Non-vacuity: the baseline really recorded both caps.
      bool recorded(Iterable<Map<String, Object?>> group, String ruleId) =>
          group.every(
            (c) => (c['results']! as Map<String, Object?>).values.every(
              (Object? i) => results[i! as int].contains('"$ruleId"'),
            ),
          );
      expect(recorded(overCap, 'URL_COUNT_CAPPED_PARTIAL_ANALYSIS'), isTrue);
      expect(
        recorded(
          cases.where((c) => c['group'] == 'cap:chars'),
          'INPUT_TRUNCATED_PARTIAL_ANALYSIS',
        ),
        isTrue,
      );
    });
  });

  for (final (
        String label,
        String registryJson,
        String version,
        Map<String, String> approved,
      )
      in <(String, String, String, Map<String, String>)>[
        (
          'original schema 1.1.0 registry',
          baselineRegistryJson,
          '1.1.0',
          <String, String>{},
        ),
        (
          'migrated A+B schema 1.2.0 registry',
          migratedRegistryJson,
          '1.2.0',
          <String, String>{},
        ),
        (
          'production registry 1.3.0',
          productionRegistryJson,
          '1.3.0',
          kStageCApprovedGoldenDifferences,
        ),
      ]) {
    test(
      'AC-REG-04 candidate engine with the $label equals the baseline goldens'
      '${approved.isEmpty ? '' : ' except the ${approved.length} approved differences'}',
      () {
        final SigouraEngine engine = engineWith(registryJson);
        final List<String> mismatches = <String>[];
        final Set<String> approvedSeen = <String>{};
        int runs = 0;
        for (final Map<String, Object?> c in cases) {
          final Map<String, Object?> expected =
              c['results']! as Map<String, Object?>;
          for (final MapEntry<String, DateTime> t in times.entries) {
            final AnalysisResult r = engine.analyze(
              AnalysisRequest(
                rawText: c['input']! as String,
                referenceTimeUtc: t.value,
              ),
            );
            runs++;
            expect(r.metadata.engineVersion, kApprovedEngineVersion);
            expect(r.metadata.registryVersion, version);
            final String actual = canonicalResult(r);
            final String key = '${c['id']} ${t.key}';
            final String golden = results[expected[t.key]! as int];
            final String? reviewed = approved[key];
            if (reviewed != null) {
              // The reviewed difference must really differ from the golden.
              expect(reviewed, isNot(golden), reason: key);
              approvedSeen.add(key);
            }
            final String want = reviewed ?? golden;
            if (actual != want) {
              mismatches.add('$key\n  want $want\n  got  $actual');
            }
          }
        }
        expect(runs, header['runCount']);
        expect(approvedSeen, approved.keys.toSet());
        expect(mismatches, isEmpty, reason: mismatches.take(5).join('\n'));
      },
      timeout: const Timeout(Duration(minutes: 10)),
    );
  }

  test('AC-REG-04 sensitivity: a policy-only perturbation of the migrated '
      'registry is detected by the golden comparison', () {
    final Map<String, Object?> doc =
        jsonDecode(migratedRegistryJson) as Map<String, Object?>;
    Map<String, Object?> entry(String id) => (doc['entries']! as List<Object?>)
        .cast<Map<String, Object?>>()
        .singleWhere((Map<String, Object?> e) => e['id'] == id);
    // Destination-only host: removed from M(E) only.
    (entry('eurobank')['messageClaimHosts']! as List<Object?>).remove(
      'ebanking.eurobank.gr',
    );
    // Full identity host demoted to full-host-only.
    final Map<String, Object?> skroutz = entry('skroutz');
    (skroutz['impersonationTargetHosts']! as List<Object?>).remove(
      'help.skroutz.gr',
    );
    skroutz['fullHostOnlyTargetHosts'] = <String>['help.skroutz.gr'];
    final SigouraEngine engine = engineWith(jsonEncode(doc));

    int compared = 0;
    int differing = 0;
    bool markerSeen = false;
    for (final Map<String, Object?> c in cases) {
      final String input = c['input']! as String;
      if (!input.contains('eurobank') && !input.contains('skroutz')) {
        continue;
      }
      final Map<String, Object?> expected =
          c['results']! as Map<String, Object?>;
      for (final MapEntry<String, DateTime> t in times.entries) {
        final String actual = canonicalResult(
          engine.analyze(
            AnalysisRequest(rawText: input, referenceTimeUtc: t.value),
          ),
        );
        compared++;
        if (actual != results[expected[t.key]! as int]) {
          differing++;
          markerSeen |= actual.contains('"$kRegistryClaimScopeParam"');
        }
      }
    }
    expect(compared, greaterThan(0));
    expect(differing, greaterThan(0));
    expect(markerSeen, isTrue);
  });

  group('AC-REG-05 versions and digests', () {
    test('engine, registry and manifest versions and digests', () {
      expect(kSigouraEngineVersion, kApprovedEngineVersion);
      expect(sha256HexUtf8(productionRegistryJson), kProductionRegistrySha256);
      final TrustedDomainRegistry registry =
          TrustedDomainRegistry.fromJsonString(
            productionRegistryJson,
            psl: PublicSuffixList.parse(pslData),
          );
      expect(registry.schemaVersion, '1.2.0');
      expect(registry.registryVersion, '1.3.0');
      final Map<String, Object?> manifest =
          jsonDecode(File('data/DATASETS_MANIFEST.json').readAsStringSync())
              as Map<String, Object?>;
      final List<Map<String, Object?>> datasets =
          (manifest['datasets']! as List<Object?>).cast<Map<String, Object?>>();
      Map<String, Object?> record(String id) => datasets.singleWhere(
        (Map<String, Object?> d) => d['datasetId'] == id,
      );
      final Map<String, Object?> reg = record('sigoura_gr_trusted_domains_v1');
      expect(reg['version'], '1.3.0');
      expect(reg['sha256'], kProductionRegistrySha256);
      expect(record('public_suffix_list')['sha256'], kBundledPslSha256);
      expect(
        record('uts39_confusables_ascii_skeleton')['sha256'],
        kBundledConfusablesSha256,
      );
      expect(record('sigoura_ruleset_v1')['sha256'], kBundledRulesetSha256);
      expect(
        record('sigoura_ruleset_v1')['version'],
        kProductionRulesetVersion,
      );
    });
  });

  group('AC-REG-06 mechanical data migration', () {
    test('legacy fields unchanged; T = M = exactHosts, F = [], C = true', () {
      expect(migratedRegistryJson.contains('\r'), isFalse);
      final Map<String, Object?> before =
          jsonDecode(baselineRegistryJson) as Map<String, Object?>;
      final Map<String, Object?> after =
          jsonDecode(migratedRegistryJson) as Map<String, Object?>;
      expect(after.keys.toList(), before.keys.toList());
      expect(after['country'], before['country']);
      expect(after['schemaVersion'], '1.2.0');
      expect(after['registryVersion'], '1.2.0');
      final List<Map<String, Object?>> a = (before['entries']! as List<Object?>)
          .cast<Map<String, Object?>>();
      final List<Map<String, Object?>> b = (after['entries']! as List<Object?>)
          .cast<Map<String, Object?>>();
      expect(b, hasLength(a.length));
      final Set<String> hosts = <String>{};
      final Set<String> tokens = <String>{};
      final Set<String> categories = <String>{};
      final Set<String> urls = <String>{};
      int sources = 0;
      int suffixes = 0;
      for (int i = 0; i < a.length; i++) {
        expect(a[i].keys.toList(), kLegacyEntryKeys);
        expect(
          b[i].keys.where(kLegacyEntryKeys.contains).toList(),
          kLegacyEntryKeys,
        );
        for (final String k in kLegacyEntryKeys) {
          expect(b[i][k], a[i][k], reason: '${a[i]['id']} $k');
        }
        expect(b[i]['impersonationTargetHosts'], a[i]['exactHosts']);
        expect(b[i]['fullHostOnlyTargetHosts'], isEmpty);
        expect(b[i]['messageClaimHosts'], a[i]['exactHosts']);
        expect(b[i]['senderClaimEligible'], isTrue);
        hosts.addAll((a[i]['exactHosts']! as List<Object?>).cast<String>());
        tokens.addAll(
          (a[i]['protectedBrandTokens']! as List<Object?>).cast<String>(),
        );
        categories.add(a[i]['category']! as String);
        suffixes +=
            (a[i]['authorizedSubdomainSuffixes']! as List<Object?>).length;
        for (final Object? s in a[i]['verificationSources']! as List<Object?>) {
          sources++;
          urls.add((s! as Map<String, Object?>)['url']! as String);
        }
      }
      expect(
        <int>[
          a.length,
          hosts.length,
          tokens.length,
          categories.length,
          suffixes,
          sources,
          urls.length,
        ],
        <int>[45, 125, 73, 11, 0, 195, 191],
      );
      final TrustedDomainRegistry registry =
          TrustedDomainRegistry.fromJsonString(
            migratedRegistryJson,
            psl: PublicSuffixList.parse(pslData),
          );
      int t = 0;
      int f = 0;
      int m = 0;
      int eligible = 0;
      for (final RegistryEntry e in registry.entries) {
        expect(e.impersonationTargetHosts, e.exactHosts);
        expect(e.fullHostComparisonHosts, e.exactHosts);
        expect(e.fullIdentityComparisonHosts, e.exactHosts);
        expect(e.messageClaimHosts, e.exactHosts);
        expect(e.tokenAnchorHost, e.exactHosts.first);
        t += e.impersonationTargetHosts.length;
        f += e.fullHostOnlyTargetHosts.length;
        m += e.messageClaimHosts.length;
        if (e.senderClaimEligible) eligible++;
      }
      expect(<int>[t, f, m, eligible], <int>[125, 0, 125, 45]);
    });

    test('every A+B entry is a preserved prefix of 1.3.0', () {
      final List<Map<String, Object?>> a =
          ((jsonDecode(migratedRegistryJson)
                      as Map<String, Object?>)['entries']!
                  as List<Object?>)
              .cast<Map<String, Object?>>();
      final Map<String, Object?> doc =
          jsonDecode(productionRegistryJson) as Map<String, Object?>;
      expect(doc['schemaVersion'], '1.2.0');
      expect(doc['registryVersion'], '1.3.0');
      final List<Map<String, Object?>> b = (doc['entries']! as List<Object?>)
          .cast<Map<String, Object?>>();
      expect(a, hasLength(45));
      expect(b, hasLength(89));
      List<Object?> list(Map<String, Object?> e, String k) =>
          e[k]! as List<Object?>;
      for (int i = 0; i < a.length; i++) {
        final String id = a[i]['id']! as String;
        // Same organization at the same position.
        expect(b[i]['id'], id);
        for (final String k in <String>[
          'category',
          'displayNameEl',
          'displayNameEn',
          'authorizedSubdomainSuffixes',
          'protectedBrandTokens',
          'verifiedAt',
          'messageClaimHosts',
          'senderClaimEligible',
        ]) {
          expect(b[i][k], a[i][k], reason: '$id $k');
        }
        // Hosts, targets and sources may only be extended, never changed.
        for (final String k in <String>[
          'exactHosts',
          'impersonationTargetHosts',
          'fullHostOnlyTargetHosts',
          'verificationSources',
        ]) {
          final List<Object?> before = list(a[i], k);
          final List<Object?> after = list(b[i], k);
          expect(after.length, greaterThanOrEqualTo(before.length));
          expect(after.sublist(0, before.length), before, reason: '$id $k');
        }
      }
    });
  });
}
