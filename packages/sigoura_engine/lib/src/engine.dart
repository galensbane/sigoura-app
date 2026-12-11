/// Pure Dart Sigoura detection engine facade and bounded worker-Isolate runner.
///
/// Key safety invariants:
/// - Unambiguous fail-safe asset integrity: [SigouraEngine.fromAssetStrings]
///   and [BoundedEngineRunner] are the sole live loading paths and
///   unconditionally enforce all four non-nullable 64-hex SHA-256 asset pins
///   (PSL, confusables, ruleset, and registry), bounded zero-allocation UTF-8
///   size checking, and strict schema/syntax/calendar-date/ownership validation.
///   Public [SigouraEngine.assetIntegrityError] exposes only static,
///   content-free error codes so raw asset text or markers can never leak.
/// - Zero user-derived echoes (`AC-UX-04`): neither results nor checkpoints
///   emit user-derived URLs or text excerpts.
/// - Bounded execution & cancellation: [BoundedEngineRunner] enforces bounded
///   asset byte limits and input caps BEFORE spawning the worker [Isolate],
///   cleans up cancellation listeners on every terminal path, kills any
///   late-arriving spawned worker if finalization occurred during spawn, and
///   preserves streamed Priority 1 `HIGH_RISK` checkpoints on timeout or kill.
library;

import 'dart:async';
import 'dart:isolate';

import 'assets/confusables.dart';
import 'assets/psl.dart';
import 'assets/registry.dart';
import 'assets/ruleset.dart';
import 'assets/sha256.dart';
import 'models.dart';
import 'scoring/risk_aggregator.dart';

const String kSigouraEngineVersion = '0.6.0';

/// Canonical LF SHA-256 digests of the bundled core datasets matching
/// `data/DATASETS_MANIFEST.json`.
const String kBundledPslSha256 =
    '9015c5fa9b4b4953dbd47b9f7811ed1b3a577aee627f50b202dc9b491250a6c8';
const String kBundledConfusablesSha256 =
    'e21f0749bd8b752b22652609e23e840adc559da903a505be4a926c39af82b9f9';
const String kBundledRulesetSha256 =
    'a48668b76cdf1eb577d91b2b721491f42950df9b373fa2501b979679fc540368';

/// Mandatory SHA-256 digest pins (canonical LF UTF-8) enforced unconditionally
/// by [SigouraEngine.fromAssetStrings] and [BoundedEngineRunner].
///
/// All four digests are required and non-nullable; empty or malformed digest
/// strings are rejected as `ASSET_DIGEST_INVALID`.
class ExpectedAssetDigests {
  const ExpectedAssetDigests({
    required this.pslSha256,
    required this.confusablesSha256,
    required this.rulesetSha256,
    required this.registrySha256,
  });

  /// Pairs the bundled core asset pins with a required pinned registry
  /// SHA-256 digest (a synthetic fixture in tests; the verified Greek
  /// production registry in the app).
  const ExpectedAssetDigests.bundledWithRegistry({required this.registrySha256})
    : pslSha256 = kBundledPslSha256,
      confusablesSha256 = kBundledConfusablesSha256,
      rulesetSha256 = kBundledRulesetSha256;

  final String pslSha256;
  final String confusablesSha256;
  final String rulesetSha256;
  final String registrySha256;
}

/// Immutable raw-string asset bundle passed to [SigouraEngine.fromAssetStrings]
/// or [BoundedEngineRunner] (avoids any `dart:io` filesystem dependency in lib/).
class EngineAssetBundle {
  const EngineAssetBundle({
    required this.pslData,
    required this.confusablesTsv,
    required this.rulesetJson,
    required this.registryJson,
  });

  final String pslData;
  final String confusablesTsv;
  final String rulesetJson;
  final String registryJson;

  /// Checks whether the combined UTF-8 byte size of all four assets exceeds
  /// [maxBytes] WITHOUT allocating full encoded byte lists and stopping
  /// immediately as soon as the limit is exceeded.
  bool exceedsUtf8ByteLimit(int maxBytes) {
    if (maxBytes < 0) {
      return true;
    }
    int total = 0;
    for (final String s in <String>[
      pslData,
      confusablesTsv,
      rulesetJson,
      registryJson,
    ]) {
      if (s.length > maxBytes - total) {
        return true;
      }
      final int len = s.length;
      for (int i = 0; i < len; i++) {
        final int unit = s.codeUnitAt(i);
        if (unit <= 0x7F) {
          total += 1;
        } else if (unit <= 0x7FF) {
          total += 2;
        } else if (unit >= 0xD800 && unit <= 0xDBFF && i + 1 < len) {
          final int next = s.codeUnitAt(i + 1);
          if (next >= 0xDC00 && next <= 0xDFFF) {
            total += 4;
            i++;
          } else {
            total += 3;
          }
        } else {
          total += 3;
        }
        if (total > maxBytes) {
          return true;
        }
      }
    }
    return false;
  }
}

class _AssetIntegrityFailure implements Exception {
  const _AssetIntegrityFailure(this.code);
  final String code;
}

class SigouraEngine {
  /// Creates the placeholder facade used by the minimal app shell
  /// before the full UI, disclaimer gate and verified Greek organization
  /// registry were integrated.
  const SigouraEngine.placeholder()
    : _isPlaceholder = true,
      _psl = null,
      _confusables = null,
      _ruleset = null,
      _registry = null,
      _budgets = ExecutionBudgets.defaultMainApp,
      _assetIntegrityError = null;

  /// Creates the default placeholder facade for backwards compatibility with
  /// the original minimal application shell (`const SigouraEngine()`).
  const SigouraEngine() : this.placeholder();

  SigouraEngine._production({
    required PublicSuffixList? psl,
    required ConfusablesTable? confusables,
    required DetectionRuleset? ruleset,
    required TrustedDomainRegistry? registry,
    required ExecutionBudgets budgets,
    required String? assetIntegrityError,
  }) : _isPlaceholder = false,
       _psl = psl,
       _confusables = confusables,
       _ruleset = ruleset,
       _registry = registry,
       _budgets = budgets,
       _assetIntegrityError = assetIntegrityError;

  final bool _isPlaceholder;
  final PublicSuffixList? _psl;
  final ConfusablesTable? _confusables;
  final DetectionRuleset? _ruleset;
  final TrustedDomainRegistry? _registry;
  final ExecutionBudgets _budgets;
  final String? _assetIntegrityError;

  static final RegExp _sha256HexRegex = RegExp(r'^[0-9a-fA-F]{64}$');

  static const EngineMetadata currentMetadata = EngineMetadata(
    engineVersion: '0.1.0-phase1a',
    rulesetVersion: 'unimplemented-phase1a',
    registryVersion: 'unimplemented-phase1a',
    isAnalysisImplemented: false,
  );

  bool get hasAssetIntegrityError => _assetIntegrityError != null;

  /// Sanitized, content-free error code when asset validation fails (never
  /// exposes raw asset content, JSON fragments, or exception strings).
  String? get assetIntegrityError => _assetIntegrityError;

  EngineMetadata get metadata {
    if (_isPlaceholder) {
      return currentMetadata;
    }
    return EngineMetadata(
      engineVersion: kSigouraEngineVersion,
      rulesetVersion: _ruleset?.rulesetVersion ?? 'corrupt-or-missing',
      registryVersion: _registry?.registryVersion ?? 'corrupt-or-missing',
      isAnalysisImplemented: _assetIntegrityError == null,
    );
  }

  /// Sole live engine loading path: unconditionally enforces bounded UTF-8
  /// size, ALL FOUR SHA-256 digest pins in [expectedDigests] (PSL, confusables,
  /// ruleset, and registry), and strict structural/schema/calendar/ownership
  /// validation. Never throws; fails safe to `RiskLevel.caution` with a
  /// content-free error code.
  factory SigouraEngine.fromAssetStrings(
    EngineAssetBundle bundle, {
    required ExpectedAssetDigests expectedDigests,
    ExecutionBudgets budgets = ExecutionBudgets.defaultMainApp,
  }) {
    try {
      if (bundle.exceedsUtf8ByteLimit(budgets.maxTotalAssetBytes)) {
        throw const _AssetIntegrityFailure('ASSET_SIZE_LIMIT_EXCEEDED');
      }

      _verifyRequiredDigest(
        bundle.pslData,
        expectedDigests.pslSha256,
        mismatchCode: 'ASSET_DIGEST_MISMATCH_PSL',
      );
      _verifyRequiredDigest(
        bundle.confusablesTsv,
        expectedDigests.confusablesSha256,
        mismatchCode: 'ASSET_DIGEST_MISMATCH_CONFUSABLES',
      );
      _verifyRequiredDigest(
        bundle.rulesetJson,
        expectedDigests.rulesetSha256,
        mismatchCode: 'ASSET_DIGEST_MISMATCH_RULESET',
      );
      _verifyRequiredDigest(
        bundle.registryJson,
        expectedDigests.registrySha256,
        mismatchCode: 'ASSET_DIGEST_MISMATCH_REGISTRY',
      );

      final PublicSuffixList psl = _parseOrFail(
        () => PublicSuffixList.parse(bundle.pslData),
        'ASSET_PSL_INVALID',
      );
      final ConfusablesTable confusables = _parseOrFail(
        () => ConfusablesTable.parse(bundle.confusablesTsv),
        'ASSET_CONFUSABLES_INVALID',
      );
      final DetectionRuleset ruleset = _parseOrFail(
        () => DetectionRuleset.fromJsonString(bundle.rulesetJson),
        'ASSET_RULESET_INVALID',
      );
      final TrustedDomainRegistry registry = _parseOrFail(
        () =>
            TrustedDomainRegistry.fromJsonString(bundle.registryJson, psl: psl),
        'ASSET_REGISTRY_INVALID',
      );

      return SigouraEngine._production(
        psl: psl,
        confusables: confusables,
        ruleset: ruleset,
        registry: registry,
        budgets: budgets,
        assetIntegrityError: null,
      );
    } on _AssetIntegrityFailure catch (failure) {
      return SigouraEngine._production(
        psl: null,
        confusables: null,
        ruleset: null,
        registry: null,
        budgets: budgets,
        assetIntegrityError: failure.code,
      );
    } on Object {
      return SigouraEngine._production(
        psl: null,
        confusables: null,
        ruleset: null,
        registry: null,
        budgets: budgets,
        assetIntegrityError: 'ASSET_INTEGRITY_FAILED',
      );
    }
  }

  static T _parseOrFail<T>(T Function() parser, String errorCode) {
    try {
      return parser();
    } on Object {
      throw _AssetIntegrityFailure(errorCode);
    }
  }

  static void _verifyRequiredDigest(
    String content,
    String expectedSha256, {
    required String mismatchCode,
  }) {
    if (!_sha256HexRegex.hasMatch(expectedSha256)) {
      throw const _AssetIntegrityFailure('ASSET_DIGEST_INVALID');
    }
    final String actual = sha256HexUtf8(content);
    if (actual != expectedSha256.toLowerCase()) {
      throw _AssetIntegrityFailure(mismatchCode);
    }
  }

  /// Synchronously evaluates [request] strictly in memory with a fail-safe
  /// exception boundary. For hard timeout/cancellation enforcement against
  /// runaway loops or CPU stalls, use [BoundedEngineRunner].
  AnalysisResult analyze(
    AnalysisRequest request, {
    HighRiskCheckpointCallback? onHighRiskCheckpoint,
    void Function()? testOnlyHookAfterUrlStage,
    void Function()? testOnlyHookInsideEvaluation,
  }) {
    if (_isPlaceholder) {
      return AnalysisResult(
        riskLevel: RiskLevel.caution,
        observedEvidence: const <EvidenceItem>[],
        heuristicInferences: const <EvidenceItem>[],
        unavailableVerifications: <EvidenceItem>[
          EvidenceItem(
            ruleId: 'ENGINE_NOT_IMPLEMENTED_PHASE_1A',
            signalType: SignalType.unavailableVerification,
            severity: EvidenceSeverity.info,
            localizationKey: 'analysisNotImplementedNotice',
          ),
          EvidenceItem(
            ruleId: 'OFFLINE_LIMITS_NO_LIVE_VERIFICATION',
            signalType: SignalType.unavailableVerification,
            severity: EvidenceSeverity.info,
            localizationKey: 'offlineUnavailableChecks',
          ),
        ],
        isPartialAnalysis: true,
        hadInternalError: false,
        isOfflineOnly: true,
        metadata: currentMetadata,
      );
    }

    if (_assetIntegrityError != null ||
        _psl == null ||
        _confusables == null ||
        _ruleset == null ||
        _registry == null) {
      return _buildAssetIntegrityFailureResult(metadata);
    }

    final List<EvidenceItem> streamedHighRisk = <EvidenceItem>[];

    try {
      return RiskAggregator.evaluate(
        request: request,
        psl: _psl,
        confusables: _confusables,
        registry: _registry,
        ruleset: _ruleset,
        budgets: _budgets,
        engineVersion: kSigouraEngineVersion,
        onHighRiskCheckpoint: (EvidenceItem item) {
          streamedHighRisk.add(item);
          onHighRiskCheckpoint?.call(item);
        },
        testOnlyHookAfterUrlStage: testOnlyHookAfterUrlStage,
        testOnlyHookInsideEvaluation: testOnlyHookInsideEvaluation,
      );
    } on Object {
      final bool preserveHigh = streamedHighRisk.isNotEmpty;
      return AnalysisResult(
        riskLevel: preserveHigh ? RiskLevel.highRisk : RiskLevel.caution,
        observedEvidence: streamedHighRisk
            .where(
              (EvidenceItem e) => e.signalType == SignalType.observedEvidence,
            )
            .toList(),
        heuristicInferences: streamedHighRisk
            .where(
              (EvidenceItem e) => e.signalType == SignalType.heuristicInference,
            )
            .toList(),
        unavailableVerifications: <EvidenceItem>[
          EvidenceItem(
            ruleId: 'ENGINE_ERROR_FALLBACK',
            signalType: SignalType.unavailableVerification,
            severity: EvidenceSeverity.medium,
            localizationKey: 'engineInternalErrorFallback',
          ),
          EvidenceItem(
            ruleId: 'OFFLINE_LIMITS_NO_LIVE_VERIFICATION',
            signalType: SignalType.unavailableVerification,
            severity: EvidenceSeverity.info,
            localizationKey: 'offlineUnavailableChecks',
          ),
        ],
        isPartialAnalysis: true,
        hadInternalError: true,
        isOfflineOnly: true,
        metadata: metadata,
      );
    }
  }
}

AnalysisResult _buildAssetIntegrityFailureResult(EngineMetadata metadata) {
  return AnalysisResult(
    riskLevel: RiskLevel.caution,
    observedEvidence: const <EvidenceItem>[],
    heuristicInferences: const <EvidenceItem>[],
    unavailableVerifications: <EvidenceItem>[
      EvidenceItem(
        ruleId: 'ASSET_INTEGRITY_ERROR',
        signalType: SignalType.unavailableVerification,
        severity: EvidenceSeverity.medium,
        localizationKey: 'assetIntegrityError',
      ),
      EvidenceItem(
        ruleId: 'OFFLINE_LIMITS_NO_LIVE_VERIFICATION',
        signalType: SignalType.unavailableVerification,
        severity: EvidenceSeverity.info,
        localizationKey: 'offlineUnavailableChecks',
      ),
    ],
    isPartialAnalysis: true,
    hadInternalError: true,
    isOfflineOnly: true,
    metadata: metadata,
  );
}

/// Cancellation handle for an in-flight [BoundedEngineRunner] invocation.
class AnalysisCancellationToken {
  bool _isCancelled = false;
  final List<void Function()> _listeners = <void Function()>[];

  bool get isCancelled => _isCancelled;

  /// Exposed strictly for resource-leak verification tests.
  int get debugListenerCount => _listeners.length;

  void cancel() {
    if (_isCancelled) return;
    _isCancelled = true;
    for (final void Function() listener in List<void Function()>.of(
      _listeners,
    )) {
      listener();
    }
    _listeners.clear();
  }

  void _addListener(void Function() listener) {
    if (_isCancelled) {
      listener();
    } else {
      _listeners.add(listener);
    }
  }

  void _removeListener(void Function() listener) {
    _listeners.remove(listener);
  }
}

/// Executes [SigouraEngine] inside a cancellable worker [Isolate] with
/// mandatory [ExpectedAssetDigests] pinning, bounded zero-allocation preflight
/// asset sizing, pre-spawn input capping, spawn-race cleanup, listener
/// lifecycle cleanup, and streaming `HIGH_RISK` checkpoint survival.
class BoundedEngineRunner {
  const BoundedEngineRunner({
    required this.bundle,
    required this.expectedDigests,
    this.budgets = ExecutionBudgets.defaultMainApp,
  });

  final EngineAssetBundle bundle;
  final ExpectedAssetDigests expectedDigests;
  final ExecutionBudgets budgets;

  Future<AnalysisResult> analyzeBounded(
    AnalysisRequest request, {
    AnalysisCancellationToken? cancellationToken,
    Duration? testOnlyStallBeforeUrlStage,
    Duration? testOnlyStallAfterUrlStage,
    bool testOnlyThrowAfterUrlStage = false,
    Completer<void>? testOnlyWorkerExitCompleter,
  }) async {
    if (bundle.exceedsUtf8ByteLimit(budgets.maxTotalAssetBytes)) {
      return _buildAssetIntegrityFailureResult(
        const EngineMetadata(
          engineVersion: kSigouraEngineVersion,
          rulesetVersion: 'corrupt-or-missing',
          registryVersion: 'corrupt-or-missing',
          isAnalysisImplemented: false,
        ),
      );
    }

    final int maxTransferChars = budgets.maxInputChars + 1;
    final String boundedRawText = request.rawText.length > maxTransferChars
        ? request.rawText.substring(0, maxTransferChars)
        : request.rawText;

    final ReceivePort receivePort = ReceivePort();
    final ReceivePort? exitPort = testOnlyWorkerExitCompleter != null
        ? ReceivePort()
        : null;
    final Completer<AnalysisResult> completer = Completer<AnalysisResult>();
    final List<EvidenceItem> streamedHighRisk = <EvidenceItem>[];

    Isolate? worker;
    Timer? deadlineTimer;
    bool isFinished = false;
    bool spawnedWorker = false;
    void Function()? cancelListener;

    if (exitPort != null) {
      unawaited(
        exitPort.first.then((_) {
          exitPort.close();
          if (!testOnlyWorkerExitCompleter!.isCompleted) {
            testOnlyWorkerExitCompleter.complete();
          }
        }),
      );
    }

    void finalize(AnalysisResult result) {
      if (isFinished) return;
      isFinished = true;
      deadlineTimer?.cancel();
      deadlineTimer = null;
      if (cancelListener != null) {
        cancellationToken?._removeListener(cancelListener);
      }
      worker?.kill(priority: Isolate.immediate);
      worker = null;
      receivePort.close();
      if (!spawnedWorker && exitPort != null) {
        exitPort.close();
      }
      if (!completer.isCompleted) {
        completer.complete(result);
      }
    }

    AnalysisResult buildInterruptedResult({
      required String ruleId,
      required String localizationKey,
      required bool timedOut,
      required bool hadError,
    }) {
      final bool preserveHigh = streamedHighRisk.isNotEmpty;
      return AnalysisResult(
        riskLevel: preserveHigh ? RiskLevel.highRisk : RiskLevel.caution,
        observedEvidence: streamedHighRisk
            .where(
              (EvidenceItem e) => e.signalType == SignalType.observedEvidence,
            )
            .toList(),
        heuristicInferences: streamedHighRisk
            .where(
              (EvidenceItem e) => e.signalType == SignalType.heuristicInference,
            )
            .toList(),
        unavailableVerifications: <EvidenceItem>[
          EvidenceItem(
            ruleId: ruleId,
            signalType: SignalType.unavailableVerification,
            severity: EvidenceSeverity.medium,
            localizationKey: localizationKey,
          ),
          EvidenceItem(
            ruleId: 'OFFLINE_LIMITS_NO_LIVE_VERIFICATION',
            signalType: SignalType.unavailableVerification,
            severity: EvidenceSeverity.info,
            localizationKey: 'offlineUnavailableChecks',
          ),
        ],
        isPartialAnalysis: true,
        hadInternalError: hadError,
        timedOut: timedOut,
        isOfflineOnly: true,
        metadata: const EngineMetadata(
          engineVersion: kSigouraEngineVersion,
          rulesetVersion: 'bounded-worker-interrupted',
          registryVersion: 'bounded-worker-interrupted',
          isAnalysisImplemented: true,
        ),
      );
    }

    if (cancellationToken != null) {
      cancelListener = () {
        finalize(
          buildInterruptedResult(
            ruleId: 'ANALYSIS_CANCELLED_PARTIAL',
            localizationKey: 'analysisCancelledPartial',
            timedOut: false,
            hadError: false,
          ),
        );
      };
      cancellationToken._addListener(cancelListener);
    }

    if (isFinished) {
      return completer.future;
    }

    receivePort.listen((Object? message) {
      if (isFinished || message is! Map<Object?, Object?>) {
        return;
      }
      final String type = message['type'].toString();
      if (type == 'checkpoint') {
        final EvidenceItem item = EvidenceItem.fromWireMap(
          message['item'] as Map<Object?, Object?>,
        );
        streamedHighRisk.add(item);
      } else if (type == 'done') {
        final AnalysisResult res = AnalysisResult.fromWireMap(
          message['result'] as Map<Object?, Object?>,
        );
        finalize(res);
      } else if (type == 'error') {
        finalize(
          buildInterruptedResult(
            ruleId: 'ENGINE_ERROR_FALLBACK',
            localizationKey: 'engineInternalErrorFallback',
            timedOut: false,
            hadError: true,
          ),
        );
      }
    });

    deadlineTimer = Timer(budgets.timeout, () {
      finalize(
        buildInterruptedResult(
          ruleId: 'ANALYSIS_TIMED_OUT_PARTIAL',
          localizationKey: 'analysisTimedOutPartial',
          timedOut: true,
          hadError: false,
        ),
      );
    });

    try {
      spawnedWorker = true;
      final Isolate spawned = await Isolate.spawn<_WorkerArgs>(
        _workerEntryPoint,
        _WorkerArgs(
          sendPort: receivePort.sendPort,
          bundle: bundle,
          budgets: budgets,
          expectedDigests: expectedDigests,
          rawText: boundedRawText,
          source: request.source,
          referenceTimeUtcIso: request.referenceTimeUtc
              ?.toUtc()
              .toIso8601String(),
          testOnlyStallBeforeMs: testOnlyStallBeforeUrlStage?.inMilliseconds,
          testOnlyStallAfterMs: testOnlyStallAfterUrlStage?.inMilliseconds,
          testOnlyThrowAfterUrlStage: testOnlyThrowAfterUrlStage,
        ),
        onExit: exitPort?.sendPort,
        errorsAreFatal: true,
      );
      if (isFinished) {
        spawned.kill(priority: Isolate.immediate);
      } else {
        worker = spawned;
      }
    } on Object {
      spawnedWorker = false;
      finalize(
        buildInterruptedResult(
          ruleId: 'ENGINE_WORKER_SPAWN_FAILED',
          localizationKey: 'engineInternalErrorFallback',
          timedOut: false,
          hadError: true,
        ),
      );
    }

    return completer.future;
  }
}

class _WorkerArgs {
  const _WorkerArgs({
    required this.sendPort,
    required this.bundle,
    required this.budgets,
    required this.expectedDigests,
    required this.rawText,
    required this.source,
    required this.referenceTimeUtcIso,
    required this.testOnlyStallBeforeMs,
    required this.testOnlyStallAfterMs,
    required this.testOnlyThrowAfterUrlStage,
  });

  final SendPort sendPort;
  final EngineAssetBundle bundle;
  final ExecutionBudgets budgets;
  final ExpectedAssetDigests expectedDigests;
  final String rawText;
  final String source;
  final String? referenceTimeUtcIso;
  final int? testOnlyStallBeforeMs;
  final int? testOnlyStallAfterMs;
  final bool testOnlyThrowAfterUrlStage;
}

void _busyStall(int milliseconds) {
  final Stopwatch sw = Stopwatch()..start();
  while (sw.elapsedMilliseconds < milliseconds) {
    // Intentional synchronous CPU stall used exclusively in timeout/kill tests.
  }
}

void _workerEntryPoint(_WorkerArgs args) {
  try {
    final SigouraEngine engine = SigouraEngine.fromAssetStrings(
      args.bundle,
      expectedDigests: args.expectedDigests,
      budgets: args.budgets,
    );
    final DateTime? refTime = args.referenceTimeUtcIso == null
        ? null
        : DateTime.parse(args.referenceTimeUtcIso!).toUtc();

    final AnalysisResult result = engine.analyze(
      AnalysisRequest(
        rawText: args.rawText,
        source: args.source,
        referenceTimeUtc: refTime,
      ),
      onHighRiskCheckpoint: (EvidenceItem item) {
        args.sendPort.send(<String, Object?>{
          'type': 'checkpoint',
          'item': item.toWireMap(),
        });
      },
      testOnlyHookInsideEvaluation: args.testOnlyStallBeforeMs == null
          ? null
          : () => _busyStall(args.testOnlyStallBeforeMs!),
      testOnlyHookAfterUrlStage: () {
        if (args.testOnlyStallAfterMs != null) {
          _busyStall(args.testOnlyStallAfterMs!);
        }
        if (args.testOnlyThrowAfterUrlStage) {
          throw StateError('Injected post-URL stage failure');
        }
      },
    );

    args.sendPort.send(<String, Object?>{
      'type': 'done',
      'result': result.toWireMap(),
    });
  } on Object {
    args.sendPort.send(<String, Object?>{'type': 'error'});
  }
}
