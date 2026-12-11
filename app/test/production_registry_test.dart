import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sigoura_app/core/engine_session.dart';
import 'package:sigoura_engine/sigoura_engine.dart';

void main() {
  test('production registry manifest records version 1.3.0 and the pin', () {
    final manifest =
        jsonDecode(
              File(
                '../packages/sigoura_engine/data/DATASETS_MANIFEST.json',
              ).readAsStringSync(),
            )
            as Map<String, dynamic>;
    final record = (manifest['datasets'] as List<dynamic>)
        .cast<Map<String, dynamic>>()
        .singleWhere(
          (entry) => entry['datasetId'] == 'sigoura_gr_trusted_domains_v1',
        );
    expect(record['sha256'], kProductionRegistrySha256);
    expect(record['version'], '1.3.0');
    final registryJson = File(kAssetPathProductionRegistry).readAsStringSync();
    expect(sha256HexUtf8(registryJson), kProductionRegistrySha256);
    expect(
      TrustedDomainRegistry.fromJsonString(
        registryJson,
        psl: PublicSuffixList.parse(File(kAssetPathPsl).readAsStringSync()),
      ).registryVersion,
      '1.3.0',
    );
  });

  // The same scope and risk checks run on the production registry and
  // on the historical accepted A+B registry 1.2.0 (extracted from 1daa46e).
  for (final (String label, String path, String sha256, List<int> inventory)
      in <(String, String, String, List<int>)>[
        (
          'production registry 1.3.0',
          kAssetPathProductionRegistry,
          kProductionRegistrySha256,
          <int>[89, 238, 81, 299, 285],
        ),
        (
          'historical A+B registry 1.2.0',
          'test/fixtures/ab_production_registry.v1_2_0.json',
          '773572f34c8557f1a5b43f9070d60318d3f7e33c65a83f5e5b54f3323d5ca29e',
          <int>[45, 125, 73, 195, 191],
        ),
      ]) {
    test('$label preserves the approved scope and risk behavior', () {
      _checkScopeAndRisk(path, sha256, inventory);
    });
  }
}

void _checkScopeAndRisk(String path, String sha256, List<int> inventory) {
  {
    final assets = EngineAssetBundle(
      pslData: File(kAssetPathPsl).readAsStringSync(),
      confusablesTsv: File(kAssetPathConfusables).readAsStringSync(),
      rulesetJson: File(kAssetPathRuleset).readAsStringSync(),
      registryJson: File(path).readAsStringSync(),
    );
    expect(sha256HexUtf8(assets.registryJson), sha256);
    expect(assets.registryJson.contains('\r'), isFalse);
    final registry = TrustedDomainRegistry.fromJsonString(
      assets.registryJson,
      psl: PublicSuffixList.parse(assets.pslData),
    );
    final engine = SigouraEngine.fromAssetStrings(
      assets,
      expectedDigests: ExpectedAssetDigests.bundledWithRegistry(
        registrySha256: sha256,
      ),
    );
    expect(engine.hasAssetIntegrityError, isFalse);
    final verifiedAt = DateTime.utc(2026, 11, 30);
    AnalysisResult analyze(String text, {DateTime? at}) => engine.analyze(
      AnalysisRequest(rawText: text, referenceTimeUtc: at ?? verifiedAt),
    );
    Iterable<String> observed(AnalysisResult result) =>
        result.observedEvidence.map((item) => item.ruleId);
    const exactMatch = 'REGISTRY_EXACT_HOST_MATCH';
    final ids = <String>{};
    final hosts = <String>{};
    final aliases = <String>{};
    final sources = <String>[];
    for (final entry in registry.entries) {
      expect(ids.add(entry.id), isTrue);
      expect(entry.authorizedSubdomainSuffixes, isEmpty);
      for (final alias in entry.protectedBrandTokens) {
        expect(aliases.add(alias), isTrue, reason: alias);
      }
      for (final source in entry.verificationSources) {
        expect(Uri.tryParse(source.url)?.scheme, 'https');
        sources.add(source.url);
      }
      for (final host in entry.exactHosts) {
        expect(hosts.add(host), isTrue, reason: host);
        expect(
          registry
              .matchHost(
                host,
                referenceUtc: verifiedAt,
                staleThresholdDays: 180,
              )
              .entry
              ?.id,
          entry.id,
        );
        expect(
          observed(analyze('See https://$host for more information.')),
          contains(exactMatch),
          reason: host,
        );
        expect(
          observed(
            analyze('See https://sigoura-check.$host for more information.'),
          ),
          isNot(
            contains(anyOf(exactMatch, 'REGISTRY_AUTHORIZED_SUBDOMAIN_MATCH')),
          ),
        );
      }
    }
    expect(<int>[
      ids.length,
      hosts.length,
      aliases.length,
      sources.length,
      sources.toSet().length,
    ], inventory);
    expect(
      analyze(
        'PayPal notice. See https://payment.example.invalid for more information.',
      ).riskLevel,
      RiskLevel.caution,
    );
    expect(
      analyze(
        'Skroutz and DHL Express. See https://www.skroutz.gr and https://delivery.dhl.com for more information.',
      ).riskLevel,
      RiskLevel.noIndicatorsDetected,
    );
    expect(
      analyze(
        'Send your OTP now. See https://www.paypal.com for more information.',
      ).riskLevel,
      RiskLevel.highRisk,
    );
    expect(
      observed(
        analyze('See https://www.paypal.com/checkoutnow for more information.'),
      ),
      contains(exactMatch),
    );
    final stale = analyze(
      'See https://www.gov.gr for more information.',
      at: DateTime.utc(2027, 6, 1),
    );
    expect(stale.riskLevel, RiskLevel.caution);
    expect(
      stale.unavailableVerifications.map((item) => item.ruleId),
      contains('REGISTRY_ENTRY_STALE'),
    );
    expect(stale.metadata.staleRegistryEntryCount, 45);

    final malformed = SigouraEngine.fromAssetStrings(
      EngineAssetBundle(
        pslData: assets.pslData,
        confusablesTsv: assets.confusablesTsv,
        rulesetJson: assets.rulesetJson,
        registryJson: '{}',
      ),
      expectedDigests: ExpectedAssetDigests.bundledWithRegistry(
        registrySha256: sha256HexUtf8('{}'),
      ),
    );
    expect(malformed.hasAssetIntegrityError, isTrue);
    expect(
      malformed
          .analyze(const AnalysisRequest(rawText: 'Sample message'))
          .riskLevel,
      RiskLevel.caution,
    );
  }
}
