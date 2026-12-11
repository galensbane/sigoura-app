// Shared sender test support (not a test file itself).
//
// All domains used by the sender tests are synthetic or inert test inputs.
// They are only ever passed to the offline engine as strings; nothing here
// opens, resolves or contacts any of them.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:sigoura_app/core/engine_session.dart';
import 'package:sigoura_app/core/sender/sender_domain_dataset.dart';
import 'package:sigoura_engine/sigoura_engine.dart';

/// Reference time for staleness decisions in tests (dataset generatedAt).
final DateTime kSenderTestReferenceUtc = DateTime.utc(2026, 12, 2);

/// Reads the real bundled engine assets and the sender dataset from disk.
Map<String, String> readRealBundledFiles({bool includeSenderDataset = true}) {
  String read(String path) => File(path).readAsStringSync();
  return <String, String>{
    kAssetPathPsl: read(kAssetPathPsl),
    kAssetPathConfusables: read(kAssetPathConfusables),
    kAssetPathRuleset: read(kAssetPathRuleset),
    kAssetPathProductionRegistry: read(kAssetPathProductionRegistry),
    if (includeSenderDataset)
      kAssetPathSenderDataset: read(kAssetPathSenderDataset),
  };
}

/// AssetBundle served from an in-memory map of real on-disk asset contents.
class DiskAssetBundle extends CachingAssetBundle {
  DiskAssetBundle(this.files, {this.rawBytes = const <String, List<int>>{}});

  final Map<String, String> files;

  /// Exact asset bytes served by [load] in place of the UTF-8 of [files].
  final Map<String, List<int>> rawBytes;

  @override
  Future<String> loadString(String key, {bool cache = true}) {
    final String? content = files[key];
    if (content == null) {
      return Future<String>.error(StateError('Missing bundled asset: $key'));
    }
    return Future<String>.value(content);
  }

  @override
  Future<ByteData> load(String key) {
    final List<int>? bytes =
        rawBytes[key] ?? (files[key] == null ? null : utf8.encode(files[key]!));
    if (bytes == null) {
      return Future<ByteData>.error(StateError('Missing bundled asset: $key'));
    }
    return Future<ByteData>.value(
      ByteData.sublistView(Uint8List.fromList(bytes)),
    );
  }
}

/// Builds the real production-mode service (verified engine assets, bounded
/// worker isolates) with the requested sender dataset state.
BoundedEngineAnalysisService productionService({
  bool includeSenderDataset = true,
  String? senderDatasetOverride,
  String? senderDatasetSha256Override,
}) {
  return BoundedEngineAnalysisService(
    assetBundle: DiskAssetBundle(
      readRealBundledFiles(includeSenderDataset: includeSenderDataset),
    ),
    environmentMode: EngineEnvironmentMode.productionRelease,
    senderDatasetOverride: senderDatasetOverride,
    senderDatasetSha256Override: senderDatasetSha256Override,
  );
}

/// Verified PSL and registry parsed from the real bundled assets.
({PublicSuffixList psl, TrustedDomainRegistry registry}) realPslAndRegistry() {
  final Map<String, String> files = readRealBundledFiles(
    includeSenderDataset: false,
  );
  final PublicSuffixList psl = PublicSuffixList.parse(files[kAssetPathPsl]!);
  final TrustedDomainRegistry registry = TrustedDomainRegistry.fromJsonString(
    files[kAssetPathProductionRegistry]!,
    psl: psl,
  );
  return (psl: psl, registry: registry);
}

/// Sender reference context built from the real verified assets and dataset.
SenderReferenceContext realSenderContext({bool withDataset = true}) {
  final ({PublicSuffixList psl, TrustedDomainRegistry registry}) base =
      realPslAndRegistry();
  return SenderReferenceContext(
    psl: base.psl,
    registry: base.registry,
    dataset: withDataset
        ? SenderDomainDataset.parse(
            File(kAssetPathSenderDataset).readAsStringSync(),
            registry: base.registry,
            psl: base.psl,
          )
        : null,
  );
}

const EngineMetadata kTestMetadata = EngineMetadata(
  engineVersion: kSigouraEngineVersion,
  rulesetVersion: 'test',
  registryVersion: 'test',
  isAnalysisImplemented: true,
);

EvidenceItem evidence(
  String ruleId, {
  SignalType signalType = SignalType.observedEvidence,
  EvidenceSeverity severity = EvidenceSeverity.medium,
  String localizationKey = 'offlineUnavailableChecks',
  Map<String, String> params = const <String, String>{},
}) {
  return EvidenceItem(
    ruleId: ruleId,
    signalType: signalType,
    severity: severity,
    localizationKey: localizationKey,
    params: params,
  );
}

/// Builds a synthetic engine result for unit-level combination tests.
AnalysisResult syntheticResult({
  RiskLevel riskLevel = RiskLevel.caution,
  List<EvidenceItem> items = const <EvidenceItem>[],
  bool isPartialAnalysis = false,
  bool hadInternalError = false,
  bool timedOut = false,
}) {
  return AnalysisResult(
    riskLevel: riskLevel,
    observedEvidence: <EvidenceItem>[
      for (final EvidenceItem e in items)
        if (e.signalType == SignalType.observedEvidence) e,
    ],
    heuristicInferences: <EvidenceItem>[
      for (final EvidenceItem e in items)
        if (e.signalType == SignalType.heuristicInference) e,
    ],
    unavailableVerifications: <EvidenceItem>[
      for (final EvidenceItem e in items)
        if (e.signalType == SignalType.unavailableVerification) e,
    ],
    isPartialAnalysis: isPartialAnalysis,
    hadInternalError: hadInternalError,
    timedOut: timedOut,
    isOfflineOnly: true,
    metadata: kTestMetadata,
  );
}

Set<String> ruleIdsOf(AnalysisResult result) => <String>{
  for (final EvidenceItem e in <EvidenceItem>[
    ...result.observedEvidence,
    ...result.heuristicInferences,
    ...result.unavailableVerifications,
  ])
    e.ruleId,
};

/// Records every request; each run completes with a caller-chosen result.
class RecordingAnalysisService implements AnalysisExecutionService {
  RecordingAnalysisService(this.respond);

  final Future<AnalysisResult> Function(AnalysisRequest request) respond;
  final List<AnalysisRequest> requests = <AnalysisRequest>[];
  final List<AnalysisCancellationToken?> tokens =
      <AnalysisCancellationToken?>[];

  @override
  Future<VerifiedEngineSession> initialize() =>
      throw UnimplementedError('not used');

  @override
  Future<AnalysisResult> analyzeBounded(
    AnalysisRequest request, {
    required VerifiedEngineSession session,
    AnalysisCancellationToken? cancellationToken,
  }) {
    requests.add(request);
    tokens.add(cancellationToken);
    return respond(request);
  }
}

/// A ready session carrying the real sender reference context, for tests that
/// use a fake [AnalysisExecutionService].
VerifiedEngineSession readyFakeSession({bool withDataset = true}) {
  return VerifiedEngineSession(
    isReadyForChecks: true,
    isMetadataVerified: true,
    isSyntheticDevelopmentData: false,
    isReleaseUnprovisioned: false,
    budgets: ExecutionBudgets.defaultMainApp,
    verifiedOrgDirectory: VerifiedOrganizationDirectory.fromVerifiedRegistry(
      realPslAndRegistry().registry,
    ),
    verifiedMetadata: kTestMetadata,
    senderReference: realSenderContext(withDataset: withDataset),
  );
}
