/// Core immutable domain models for the Sigoura offline risk engine.
///
/// All collections exposed by these models are defensively wrapped with
/// `List.unmodifiable` / `Map.unmodifiable` so callers cannot mutate engine
/// outputs or evidence records.
library;

/// Conservative three-tier risk classification (never green, never "safe").
enum RiskLevel {
  highRisk('HIGH_RISK'),
  caution('CAUTION'),
  noIndicatorsDetected('NO_INDICATORS_DETECTED');

  const RiskLevel(this.wireValue);
  final String wireValue;
}

/// Separates observed input facts, heuristic inferences, and offline limits.
enum SignalType {
  observedEvidence,
  heuristicInference,
  unavailableVerification,
}

enum EvidenceSeverity { high, medium, info }

class EvidenceItem {
  EvidenceItem({
    required this.ruleId,
    required this.signalType,
    required this.severity,
    required this.localizationKey,
    Map<String, String> params = const <String, String>{},
  }) : params = Map<String, String>.unmodifiable(params);

  final String ruleId;
  final SignalType signalType;
  final EvidenceSeverity severity;
  final String localizationKey;
  final Map<String, String> params;

  Map<String, Object?> toWireMap() {
    return <String, Object?>{
      'ruleId': ruleId,
      'signalType': signalType.name,
      'severity': severity.name,
      'localizationKey': localizationKey,
      'params': Map<String, String>.from(params),
    };
  }

  factory EvidenceItem.fromWireMap(Map<Object?, Object?> map) {
    final Map<Object?, Object?> rawParams =
        (map['params'] as Map<Object?, Object?>?) ?? const <Object?, Object?>{};
    final Map<String, String> parsedParams = <String, String>{
      for (final MapEntry<Object?, Object?> entry in rawParams.entries)
        entry.key.toString(): entry.value.toString(),
    };
    return EvidenceItem(
      ruleId: map['ruleId'].toString(),
      signalType: SignalType.values.byName(map['signalType'].toString()),
      severity: EvidenceSeverity.values.byName(map['severity'].toString()),
      localizationKey: map['localizationKey'].toString(),
      params: parsedParams,
    );
  }
}

class EngineMetadata {
  const EngineMetadata({
    required this.engineVersion,
    required this.rulesetVersion,
    required this.registryVersion,
    required this.isAnalysisImplemented,
    this.oldestRegistryEntryVerifiedAt,
    this.staleRegistryEntryCount = 0,
  });

  final String engineVersion;
  final String rulesetVersion;
  final String registryVersion;
  final bool isAnalysisImplemented;
  final String? oldestRegistryEntryVerifiedAt;
  final int staleRegistryEntryCount;

  Map<String, Object?> toWireMap() {
    return <String, Object?>{
      'engineVersion': engineVersion,
      'rulesetVersion': rulesetVersion,
      'registryVersion': registryVersion,
      'isAnalysisImplemented': isAnalysisImplemented,
      'oldestRegistryEntryVerifiedAt': oldestRegistryEntryVerifiedAt,
      'staleRegistryEntryCount': staleRegistryEntryCount,
    };
  }

  factory EngineMetadata.fromWireMap(Map<Object?, Object?> map) {
    return EngineMetadata(
      engineVersion: map['engineVersion'].toString(),
      rulesetVersion: map['rulesetVersion'].toString(),
      registryVersion: map['registryVersion'].toString(),
      isAnalysisImplemented: map['isAnalysisImplemented'] == true,
      oldestRegistryEntryVerifiedAt:
          map['oldestRegistryEntryVerifiedAt'] as String?,
      staleRegistryEntryCount: (map['staleRegistryEntryCount'] as int?) ?? 0,
    );
  }
}

class ExecutionBudgets {
  const ExecutionBudgets({
    this.maxInputChars = 16384,
    this.maxUrls = 20,
    this.maxSingleUrlChars = 2048,
    this.maxTotalAssetBytes = 2 * 1024 * 1024,
    this.timeout = const Duration(milliseconds: 1500),
    this.registryStaleThresholdDays = 180,
  });

  final int maxInputChars;
  final int maxUrls;
  final int maxSingleUrlChars;
  final int maxTotalAssetBytes;
  final Duration timeout;
  final int registryStaleThresholdDays;

  static const ExecutionBudgets defaultMainApp = ExecutionBudgets();

  static const ExecutionBudgets defaultIosShareExtension = ExecutionBudgets(
    timeout: Duration(milliseconds: 800),
  );
}

class AnalysisRequest {
  const AnalysisRequest({
    required this.rawText,
    this.source = 'manual',
    this.referenceTimeUtc,
  });

  final String rawText;
  final String source;

  /// Optional explicit UTC timestamp for deterministic registry freshness tests.
  final DateTime? referenceTimeUtc;
}

class AnalysisResult {
  AnalysisResult({
    required this.riskLevel,
    required List<EvidenceItem> observedEvidence,
    required List<EvidenceItem> heuristicInferences,
    required List<EvidenceItem> unavailableVerifications,
    required this.isPartialAnalysis,
    required this.hadInternalError,
    required this.isOfflineOnly,
    required this.metadata,
    this.timedOut = false,
  }) : observedEvidence = List<EvidenceItem>.unmodifiable(observedEvidence),
       heuristicInferences = List<EvidenceItem>.unmodifiable(
         heuristicInferences,
       ),
       unavailableVerifications = List<EvidenceItem>.unmodifiable(
         unavailableVerifications,
       );

  final RiskLevel riskLevel;
  final List<EvidenceItem> observedEvidence;
  final List<EvidenceItem> heuristicInferences;
  final List<EvidenceItem> unavailableVerifications;
  final bool isPartialAnalysis;
  final bool hadInternalError;
  final bool timedOut;
  final bool isOfflineOnly;
  final EngineMetadata metadata;

  Map<String, Object?> toWireMap() {
    return <String, Object?>{
      'riskLevel': riskLevel.name,
      'observedEvidence': observedEvidence
          .map((EvidenceItem e) => e.toWireMap())
          .toList(),
      'heuristicInferences': heuristicInferences
          .map((EvidenceItem e) => e.toWireMap())
          .toList(),
      'unavailableVerifications': unavailableVerifications
          .map((EvidenceItem e) => e.toWireMap())
          .toList(),
      'isPartialAnalysis': isPartialAnalysis,
      'hadInternalError': hadInternalError,
      'timedOut': timedOut,
      'isOfflineOnly': isOfflineOnly,
      'metadata': metadata.toWireMap(),
    };
  }

  factory AnalysisResult.fromWireMap(Map<Object?, Object?> map) {
    List<EvidenceItem> parseItems(String key) {
      final List<Object?> raw =
          (map[key] as List<Object?>?) ?? const <Object?>[];
      return raw
          .map(
            (Object? e) => EvidenceItem.fromWireMap(e as Map<Object?, Object?>),
          )
          .toList();
    }

    return AnalysisResult(
      riskLevel: RiskLevel.values.byName(map['riskLevel'].toString()),
      observedEvidence: parseItems('observedEvidence'),
      heuristicInferences: parseItems('heuristicInferences'),
      unavailableVerifications: parseItems('unavailableVerifications'),
      isPartialAnalysis: map['isPartialAnalysis'] == true,
      hadInternalError: map['hadInternalError'] == true,
      timedOut: map['timedOut'] == true,
      isOfflineOnly: map['isOfflineOnly'] == true,
      metadata: EngineMetadata.fromWireMap(
        map['metadata'] as Map<Object?, Object?>,
      ),
    );
  }
}
