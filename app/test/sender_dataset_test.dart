// AC-SND-08 dataset integrity. Runs in the existing CI `flutter
// test` step, so an invalid bundled dataset, a stale pin or a manifest
// mismatch fails CI.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sigoura_app/core/dev_synthetic_registry_fixture.dart';
import 'package:sigoura_app/core/sender/sender_domain_dataset.dart';
import 'package:sigoura_engine/sigoura_engine.dart';

import 'sender_test_support.dart';

const String _manifestPath = 'assets/sender/SENDER_DATASETS_MANIFEST.json';

void main() {
  late PublicSuffixList psl;
  late TrustedDomainRegistry registry;
  late String bundledRaw;

  setUpAll(() {
    final ({PublicSuffixList psl, TrustedDomainRegistry registry}) base =
        realPslAndRegistry();
    psl = base.psl;
    registry = base.registry;
    bundledRaw = File(kAssetPathSenderDataset).readAsStringSync();
  });

  Map<String, Object?> decoded() =>
      jsonDecode(bundledRaw) as Map<String, Object?>;

  SenderDomainDataset parse(Object json) =>
      SenderDomainDataset.parse(jsonEncode(json), registry: registry, psl: psl);

  Map<String, Object?> firstDomain(Map<String, Object?> root) {
    final List<Object?> entries = root['entries']! as List<Object?>;
    final Map<String, Object?> entry = entries.first! as Map<String, Object?>;
    return (entry['emailDomains']! as List<Object?>).first!
        as Map<String, Object?>;
  }

  Map<String, Object?> firstSource(Map<String, Object?> root) =>
      (firstDomain(root)['sources']! as List<Object?>).first!
          as Map<String, Object?>;

  group('bundled dataset, pin and manifest', () {
    test('bundled file is LF-only UTF-8 without BOM and matches the pin', () {
      final List<int> bytes = File(kAssetPathSenderDataset).readAsBytesSync();
      expect(bytes.take(3).toList(), isNot(<int>[0xEF, 0xBB, 0xBF]));
      expect(bytes.contains(13), isFalse, reason: 'CR byte found');
      expect(sha256HexUtf8(bundledRaw), kSenderDatasetSha256);
    });

    test('bundled dataset passes strict validation against the verified '
        'production registry', () {
      final SenderDomainDataset dataset = SenderDomainDataset.parse(
        bundledRaw,
        registry: registry,
        psl: psl,
      );
      expect(dataset.records, isNotEmpty);
      expect(
        verifySenderDataset(
          bundledRaw,
          expectedSha256: kSenderDatasetSha256,
          registry: registry,
          psl: psl,
        ),
        isNotNull,
      );
      for (final SenderDomainRecord r in dataset.records) {
        expect(
          r.isStaleAt(kSenderTestReferenceUtc),
          isFalse,
          reason: '${r.domain} must not be stale at the dataset date',
        );
      }
    });

    test('separate manifest matches the pin, path, licence and staleness', () {
      final Map<String, Object?> manifest =
          jsonDecode(File(_manifestPath).readAsStringSync())
              as Map<String, Object?>;
      final List<Object?> datasets = manifest['datasets']! as List<Object?>;
      expect(datasets, hasLength(1));
      final Map<String, Object?> d = datasets.single! as Map<String, Object?>;
      expect(d['sha256'], kSenderDatasetSha256);
      expect(d['localPath'], 'app/$kAssetPathSenderDataset');
      expect(d['licenseId'], 'CC-BY-4.0');
      expect(d['stalenessDays'], kSenderDatasetStaleDays);
      expect(d['reviewCadence'], 'quarterly');
      expect(d['registryVersion'], registry.registryVersion);
      expect(d['version'], decoded()['datasetVersion']);
    });

    test('dataset stays outside the frozen engine manifest and assets', () {
      expect(kAssetPathSenderDataset.startsWith('assets/engine/'), isFalse);
      // SND-07: read the tracked frozen manifest; a missing file must fail.
      final String engineManifest = File(
        '../packages/sigoura_engine/data/DATASETS_MANIFEST.json',
      ).readAsStringSync();
      final Map<String, Object?> parsed =
          jsonDecode(engineManifest) as Map<String, Object?>;
      expect(parsed, isNotEmpty);
      expect(engineManifest.contains('gr_trusted_domains'), isTrue);
      expect(engineManifest.contains('gr_sender_domains'), isFalse);
    });

    test(
      'SND-06 runtime loader verifies asset bytes before decoding',
      () async {
        final List<int> bytes = File(kAssetPathSenderDataset).readAsBytesSync();
        // Same JSON meaning, different bytes: a UTF-8 BOM prefix.
        final List<int> bomPrefixed = <int>[0xEF, 0xBB, 0xBF, ...bytes];
        expect(sha256HexBytes(bomPrefixed), isNot(kSenderDatasetSha256));

        Future<SenderDomainDataset?> loadWith(List<int> raw) =>
            loadBundledSenderDataset(
              DiskAssetBundle(
                <String, String>{kAssetPathSenderDataset: bundledRaw},
                rawBytes: <String, List<int>>{kAssetPathSenderDataset: raw},
              ),
              registry: registry,
              psl: psl,
            );

        expect(await loadWith(bytes), isNotNull);
        expect(await loadWith(bomPrefixed), isNull);
        expect(
          verifySenderDatasetBytes(
            bomPrefixed,
            expectedSha256: kSenderDatasetSha256,
            registry: registry,
            psl: psl,
          ),
          isNull,
        );
      },
    );

    test('pubspec bundles the dataset but not the manifest', () {
      final String pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec.contains(kAssetPathSenderDataset), isTrue);
      expect(pubspec.contains('SENDER_DATASETS_MANIFEST'), isFalse);
    });
  });

  group('AC-SND-08 negative dataset cases are rejected', () {
    test('digest mismatch, missing file and bad pin fail closed', () {
      expect(
        verifySenderDataset(
          '$bundledRaw ',
          expectedSha256: kSenderDatasetSha256,
          registry: registry,
          psl: psl,
        ),
        isNull,
      );
      expect(
        verifySenderDataset(
          null,
          expectedSha256: kSenderDatasetSha256,
          registry: registry,
          psl: psl,
        ),
        isNull,
      );
      expect(
        verifySenderDataset(
          bundledRaw,
          expectedSha256: '',
          registry: registry,
          psl: psl,
        ),
        isNull,
      );
      expect(
        verifySenderDataset(
          bundledRaw,
          expectedSha256: kSenderDatasetSha256.toUpperCase(),
          registry: registry,
          psl: psl,
        ),
        isNull,
      );
    });

    test('malformed JSON is rejected', () {
      expect(
        () => SenderDomainDataset.parse(
          bundledRaw.substring(0, bundledRaw.length ~/ 2),
          registry: registry,
          psl: psl,
        ),
        throwsFormatException,
      );
      expect(
        () => SenderDomainDataset.parse('[]', registry: registry, psl: psl),
        throwsFormatException,
      );
    });

    final Map<String, void Function(Map<String, Object?> root)> mutations =
        <String, void Function(Map<String, Object?> root)>{
          'unknown top-level key': (Map<String, Object?> r) => r['extra'] = 1,
          'wrong schema version': (Map<String, Object?> r) =>
              r['schemaVersion'] = '2.0.0',
          'non-semver dataset version': (Map<String, Object?> r) =>
              r['datasetVersion'] = 'v1',
          'registry version mismatch': (Map<String, Object?> r) =>
              r['registryVersion'] = '9.9.9',
          'empty entries': (Map<String, Object?> r) =>
              r['entries'] = <Object?>[],
          'unknown organization id': (Map<String, Object?> r) =>
              ((r['entries']! as List<Object?>).first!
                      as Map<String, Object?>)['organizationId'] =
                  'no-such-org',
          'duplicate organization': (Map<String, Object?> r) {
            final List<Object?> entries = r['entries']! as List<Object?>;
            entries.add(jsonDecode(jsonEncode(entries.first)));
          },
          'duplicate domain owner': (Map<String, Object?> r) {
            final List<Object?> entries = r['entries']! as List<Object?>;
            final Map<String, Object?> a = entries[0]! as Map<String, Object?>;
            final Map<String, Object?> b = entries[1]! as Map<String, Object?>;
            final Map<String, Object?> copy =
                jsonDecode(
                      jsonEncode((a['emailDomains']! as List<Object?>).first),
                    )
                    as Map<String, Object?>;
            (b['emailDomains']! as List<Object?>).add(copy);
          },
          'wildcard domain': (Map<String, Object?> r) =>
              firstDomain(r)['domain'] = '*.eurobank.gr',
          'uppercase domain': (Map<String, Object?> r) =>
              firstDomain(r)['domain'] = 'BankOfGreece.gr',
          'IDN domain': (Map<String, Object?> r) =>
              firstDomain(r)['domain'] = 'τράπεζα.gr',
          'public suffix domain': (Map<String, Object?> r) =>
              firstDomain(r)['domain'] = 'gov.gr',
          'numeric final label': (Map<String, Object?> r) =>
              firstDomain(r)['domain'] = '10.0.0.1',
          'unknown evidence type': (Map<String, Object?> r) =>
              firstDomain(r)['evidence'] = 'observed_in_mail',
          'bad date': (Map<String, Object?> r) =>
              firstDomain(r)['verifiedAt'] = '2026-02-30',
          'non-ISO date': (Map<String, Object?> r) =>
              firstDomain(r)['verifiedAt'] = '02/12/2026',
          'verifiedAt after generatedAt': (Map<String, Object?> r) =>
              firstDomain(r)['verifiedAt'] = '2027-01-01',
          'missing source': (Map<String, Object?> r) =>
              firstDomain(r)['sources'] = <Object?>[],
          'missing source key': (Map<String, Object?> r) =>
              firstSource(r).remove('title'),
          'non-primary source type': (Map<String, Object?> r) =>
              firstSource(r)['sourceType'] = 'third_party',
          'http source': (Map<String, Object?> r) =>
              firstSource(r)['url'] = (firstSource(r)['url']! as String)
                  .replaceFirst('https://', 'http://'),
          'source with userinfo': (Map<String, Object?> r) =>
              firstSource(r)['url'] = 'https://user@www.bankofgreece.gr/',
          'source with port': (Map<String, Object?> r) =>
              firstSource(r)['url'] = 'https://www.bankofgreece.gr:8443/',
          'source not on organization website': (Map<String, Object?> r) =>
              firstSource(r)['url'] = 'https://lists.example/contacts',
          'missing domain key': (Map<String, Object?> r) =>
              firstDomain(r).remove('evidence'),
        };

    mutations.forEach((
      String name,
      void Function(Map<String, Object?> root) mutate,
    ) {
      test('rejects: $name', () {
        final Map<String, Object?> root = decoded();
        mutate(root);
        expect(() => parse(root), throwsFormatException);
        // And through the pinned runtime loader (digest also differs).
        final String raw = jsonEncode(root);
        expect(
          verifySenderDataset(
            raw,
            expectedSha256: sha256HexUtf8(raw),
            registry: registry,
            psl: psl,
          ),
          isNull,
        );
      });
    });

    test('stale entries are detected at the 180-day boundary', () {
      final SenderDomainRecord record = SenderDomainRecord(
        organizationId: 'eurobank',
        domain: 'eurobank.gr',
        evidence: 'published_contact',
        verifiedAt: DateTime.utc(2026, 1, 1),
      );
      expect(record.isStaleAt(DateTime.utc(2026, 6, 30)), isFalse); // 180 d
      expect(record.isStaleAt(DateTime.utc(2026, 7, 1)), isTrue); // 181 d
    });

    test('incompatible with the synthetic development registry', () {
      // Debug builds use the synthetic registry, so the real dataset is
      // intentionally unavailable there (fail-safe).
      final SyntheticDevelopmentRegistryPayload synth =
          loadDebugOnlySyntheticRegistryPayload()!;
      final TrustedDomainRegistry other = TrustedDomainRegistry.fromJsonString(
        synth.registryJson,
        psl: psl,
      );
      expect(
        verifySenderDataset(
          bundledRaw,
          expectedSha256: kSenderDatasetSha256,
          registry: other,
          psl: psl,
        ),
        isNull,
      );
    });
  });
}
