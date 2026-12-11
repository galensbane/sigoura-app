import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:sigoura_engine/sigoura_engine.dart';

import 'dev_synthetic_registry_fixture.dart';
import 'sender/sender_domain_dataset.dart';

const String kAssetPathPsl = 'assets/engine/public_suffix_list.dat';
const String kAssetPathConfusables =
    'assets/engine/confusables_latin_greek_cyrillic.tsv';
const String kAssetPathRuleset = 'assets/engine/ruleset.v1.json';

/// Internal production registry reviewed against primary sources.
/// Release and Profile fail closed when the asset or its digest is invalid.
const String kAssetPathProductionRegistry =
    'assets/engine/gr_trusted_domains.v1.json';
const String kProductionRegistrySha256 =
    'c66060d4136f35e8098063b5b54b7d0052759e6fcce6d303be5d437ea6885dea';

/// Whether this build carries a production registry pin. When true, Release
/// and Profile asset failures are integrity errors, not a pending registry.
bool get isProductionRegistryProvisioned =>
    kProductionRegistrySha256.trim().isNotEmpty;

/// Controls whether the application initializes in production fail-closed mode
/// or debug-only synthetic development mode.
enum EngineEnvironmentMode {
  /// Default runtime policy: uses `developmentSynthetic` ONLY in Debug/test
  /// builds (`kDebugMode == true`), and `productionRelease` in Profile and
  /// Release builds (`kProfileMode || kReleaseMode`).
  auto,

  /// Debug-only synthetic development configuration (still rejected if
  /// `kReleaseMode || kProfileMode`).
  developmentSynthetic,

  /// Enforces Release/Beta fail-closed policy (rejects synthetic data even in
  /// `flutter test` so release-guard behavior can be regression-tested).
  productionRelease,
}

/// Presentation-only lookup directory built strictly from an already
/// SHA-256-verified and schema-validated [TrustedDomainRegistry].
///
/// Guarantees:
/// - Derived solely from verified registry entries via the frozen engine's
///   public `TrustedDomainRegistry.fromJsonString` parser (zero duplicate
///   parsers and zero UI-side detection logic).
/// - Maps `displayNameEn -> displayNameEl` ONLY when the 1-to-1 correspondence
///   is exact and unambiguous across all entries.
/// - Rejects any unknown, unverified, or untrusted string (`null` return ->
///   caller renders static parameterless fallback copy).
@immutable
class VerifiedOrganizationDirectory {
  const VerifiedOrganizationDirectory._({
    required Map<String, String> exactEnToEl,
    required Set<String> verifiedEnglishNames,
  }) : _exactEnToEl = exactEnToEl,
       _verifiedEnglishNames = verifiedEnglishNames;

  static const VerifiedOrganizationDirectory empty =
      VerifiedOrganizationDirectory._(
        exactEnToEl: <String, String>{},
        verifiedEnglishNames: <String>{},
      );

  factory VerifiedOrganizationDirectory.fromVerifiedRegistry(
    TrustedDomainRegistry registry,
  ) {
    final Map<String, String> candidateEnToEl = <String, String>{};
    final Set<String> ambiguousKeys = <String>{};
    final Set<String> verifiedEn = <String>{};

    for (final RegistryEntry entry in registry.entries) {
      final String en = entry.displayNameEn;
      final String el = entry.displayNameEl;
      verifiedEn.add(en);
      final String? existingEl = candidateEnToEl[en];
      if (existingEl == null) {
        candidateEnToEl[en] = el;
      } else if (existingEl != el) {
        ambiguousKeys.add(en);
      }
    }

    for (final String ambiguous in ambiguousKeys) {
      candidateEnToEl.remove(ambiguous);
    }

    return VerifiedOrganizationDirectory._(
      exactEnToEl: Map<String, String>.unmodifiable(candidateEnToEl),
      verifiedEnglishNames: Set<String>.unmodifiable(verifiedEn),
    );
  }

  final Map<String, String> _exactEnToEl;
  final Set<String> _verifiedEnglishNames;

  bool get isNotEmpty => _verifiedEnglishNames.isNotEmpty;

  /// Resolves a verified localized organization display name for [rawParam], or
  /// returns `null` if [rawParam] is absent, unverified, or ambiguous in the
  /// target [locale].
  String? resolveVerifiedName(String? rawParam, {required String localeCode}) {
    if (rawParam == null ||
        rawParam.isEmpty ||
        !_verifiedEnglishNames.contains(rawParam)) {
      return null;
    }
    if (localeCode == 'en') {
      return rawParam;
    }
    return _exactEnToEl[rawParam];
  }
}

/// Abstract bounded analysis execution contract consumed by the UI coordinator.
///
/// Backed in production by [BoundedEngineAnalysisRunner] (delegating directly
/// to the frozen `BoundedEngineRunner`) and injectable in isolated UI lifecycle
/// tests for deterministic stall/interruption/fixture scenarios.
abstract class AnalysisExecutionService {
  Future<VerifiedEngineSession> initialize();

  Future<AnalysisResult> analyzeBounded(
    AnalysisRequest request, {
    required VerifiedEngineSession session,
    AnalysisCancellationToken? cancellationToken,
  });
}

/// Immutable host-verified engine session state.
@immutable
class VerifiedEngineSession {
  const VerifiedEngineSession({
    required this.isReadyForChecks,
    required this.isMetadataVerified,
    required this.isSyntheticDevelopmentData,
    required this.isReleaseUnprovisioned,
    required this.budgets,
    required this.verifiedOrgDirectory,
    this.verifiedMetadata,
    this.assetErrorCode,
    this.runner,
    this.senderReference = SenderReferenceContext.unavailable,
  });

  const VerifiedEngineSession.unavailableFailClosed({
    required this.isReleaseUnprovisioned,
    this.budgets = ExecutionBudgets.defaultMainApp,
    this.assetErrorCode = 'ASSET_INTEGRITY_FAILED',
  }) : isReadyForChecks = false,
       isMetadataVerified = false,
       isSyntheticDevelopmentData = false,
       verifiedOrgDirectory = VerifiedOrganizationDirectory.empty,
       verifiedMetadata = null,
       runner = null,
       senderReference = SenderReferenceContext.unavailable;

  final bool isReadyForChecks;
  final bool isMetadataVerified;
  final bool isSyntheticDevelopmentData;
  final bool isReleaseUnprovisioned;
  final ExecutionBudgets budgets;
  final VerifiedOrganizationDirectory verifiedOrgDirectory;
  final EngineMetadata? verifiedMetadata;
  final String? assetErrorCode;
  final BoundedEngineRunner? runner;

  /// Verified PSL, registry and (optional) sender-domain dataset used only by
  /// the app-layer sender assessment. Its failure never disables
  /// message-only or URL-only checks.
  final SenderReferenceContext senderReference;
}

/// Default [AnalysisExecutionService] that loads bundled core assets, enforces
/// the fail-closed synthetic release guard, verifies all four SHA-256 asset
/// pins in the host isolate via `SigouraEngine.fromAssetStrings`, and executes
/// checks inside a cancellable worker `Isolate` via `BoundedEngineRunner`.
class BoundedEngineAnalysisService implements AnalysisExecutionService {
  const BoundedEngineAnalysisService({
    this.assetBundle,
    this.environmentMode = EngineEnvironmentMode.auto,
    this.budgets = ExecutionBudgets.defaultMainApp,
    this.bundleOverride,
    this.expectedDigestsOverride,
    this.senderDatasetOverride,
    this.senderDatasetSha256Override,
  });

  final AssetBundle? assetBundle;
  final EngineEnvironmentMode environmentMode;
  final ExecutionBudgets budgets;

  /// Optional test-only overrides for negative corrupted-asset / digest-mismatch
  /// regression tests against the real `SigouraEngine` and `BoundedEngineRunner`.
  final EngineAssetBundle? bundleOverride;
  final ExpectedAssetDigests? expectedDigestsOverride;

  /// Optional test-only sender dataset content and pin for negative dataset
  /// tests. When [senderDatasetOverride] is null the bundled asset is used.
  final String? senderDatasetOverride;
  final String? senderDatasetSha256Override;

  bool get _effectiveReleaseMode {
    if (kReleaseMode || kProfileMode) {
      return true;
    }
    return environmentMode == EngineEnvironmentMode.productionRelease;
  }

  @override
  Future<VerifiedEngineSession> initialize() async {
    final bool releaseGuardActive = _effectiveReleaseMode;
    final AssetBundle bundleSource = assetBundle ?? rootBundle;

    try {
      final EngineAssetBundle rawBundle;
      final ExpectedAssetDigests expectedDigests;
      final bool usingSyntheticDevData;

      if (bundleOverride != null && expectedDigestsOverride != null) {
        if (releaseGuardActive) {
          return VerifiedEngineSession.unavailableFailClosed(
            isReleaseUnprovisioned: true,
            budgets: budgets,
            assetErrorCode: 'RELEASE_SYNTHETIC_BLOCKED',
          );
        }
        rawBundle = bundleOverride!;
        expectedDigests = expectedDigestsOverride!;
        usingSyntheticDevData = true;
      } else if (releaseGuardActive) {
        // Production / Profile / Release mode: synthetic registry is strictly
        // prohibited and stripped at compile time. Attempt only the verified
        // production registry path + pin; fail closed if unprovisioned.
        if (kProductionRegistrySha256.trim().isEmpty) {
          return VerifiedEngineSession.unavailableFailClosed(
            isReleaseUnprovisioned: true,
            budgets: budgets,
            assetErrorCode: 'PRODUCTION_REGISTRY_UNPROVISIONED',
          );
        }
        final List<String> loaded = await Future.wait<String>(<Future<String>>[
          bundleSource.loadString(kAssetPathPsl, cache: false),
          bundleSource.loadString(kAssetPathConfusables, cache: false),
          bundleSource.loadString(kAssetPathRuleset, cache: false),
          bundleSource.loadString(kAssetPathProductionRegistry, cache: false),
        ]);
        rawBundle = EngineAssetBundle(
          pslData: loaded[0],
          confusablesTsv: loaded[1],
          rulesetJson: loaded[2],
          registryJson: loaded[3],
        );
        expectedDigests = const ExpectedAssetDigests.bundledWithRegistry(
          registrySha256: kProductionRegistrySha256,
        );
        usingSyntheticDevData = false;
      } else {
        final SyntheticDevelopmentRegistryPayload? synth =
            loadDebugOnlySyntheticRegistryPayload();
        if (synth == null) {
          return VerifiedEngineSession.unavailableFailClosed(
            isReleaseUnprovisioned: true,
            budgets: budgets,
            assetErrorCode: 'SYNTHETIC_REGISTRY_UNAVAILABLE',
          );
        }
        final List<String> loaded = await Future.wait<String>(<Future<String>>[
          bundleSource.loadString(kAssetPathPsl, cache: false),
          bundleSource.loadString(kAssetPathConfusables, cache: false),
          bundleSource.loadString(kAssetPathRuleset, cache: false),
        ]);
        rawBundle = EngineAssetBundle(
          pslData: loaded[0],
          confusablesTsv: loaded[1],
          rulesetJson: loaded[2],
          registryJson: synth.registryJson,
        );
        expectedDigests = ExpectedAssetDigests.bundledWithRegistry(
          registrySha256: synth.expectedSha256,
        );
        usingSyntheticDevData = true;
      }

      // Host-process verification via the frozen engine's sole live loading API.
      final SigouraEngine hostVerifiedEngine = SigouraEngine.fromAssetStrings(
        rawBundle,
        expectedDigests: expectedDigests,
        budgets: budgets,
      );
      if (hostVerifiedEngine.hasAssetIntegrityError) {
        return VerifiedEngineSession.unavailableFailClosed(
          isReleaseUnprovisioned: false,
          budgets: budgets,
          assetErrorCode:
              hostVerifiedEngine.assetIntegrityError ??
              'ASSET_INTEGRITY_FAILED',
        );
      }

      // Build presentation-only 1-to-1 Greek organization lookup strictly from
      // the already SHA-256-verified PSL + registry assets using public engine
      // parsers (zero duplicate parsing logic).
      final PublicSuffixList psl = PublicSuffixList.parse(rawBundle.pslData);
      final TrustedDomainRegistry verifiedRegistry =
          TrustedDomainRegistry.fromJsonString(
            rawBundle.registryJson,
            psl: psl,
          );
      final VerifiedOrganizationDirectory orgDirectory =
          VerifiedOrganizationDirectory.fromVerifiedRegistry(verifiedRegistry);

      // Separate sender dataset: isolated failure, never affects the engine.
      final SenderDomainDataset? senderDataset = senderDatasetOverride != null
          ? verifySenderDataset(
              senderDatasetOverride,
              expectedSha256:
                  senderDatasetSha256Override ?? kSenderDatasetSha256,
              registry: verifiedRegistry,
              psl: psl,
            )
          : await loadBundledSenderDataset(
              bundleSource,
              registry: verifiedRegistry,
              psl: psl,
              expectedSha256:
                  senderDatasetSha256Override ?? kSenderDatasetSha256,
            );

      return VerifiedEngineSession(
        isReadyForChecks: true,
        isMetadataVerified: true,
        isSyntheticDevelopmentData: usingSyntheticDevData,
        isReleaseUnprovisioned: false,
        budgets: budgets,
        verifiedOrgDirectory: orgDirectory,
        verifiedMetadata: hostVerifiedEngine.metadata,
        runner: BoundedEngineRunner(
          bundle: rawBundle,
          expectedDigests: expectedDigests,
          budgets: budgets,
        ),
        senderReference: SenderReferenceContext(
          psl: psl,
          registry: verifiedRegistry,
          dataset: senderDataset,
        ),
      );
    } on Object {
      return VerifiedEngineSession.unavailableFailClosed(
        isReleaseUnprovisioned: releaseGuardActive,
        budgets: budgets,
        assetErrorCode: 'ASSET_LOAD_FAILED',
      );
    }
  }

  @override
  Future<AnalysisResult> analyzeBounded(
    AnalysisRequest request, {
    required VerifiedEngineSession session,
    AnalysisCancellationToken? cancellationToken,
  }) async {
    final BoundedEngineRunner? activeRunner = session.runner;
    if (!session.isReadyForChecks || activeRunner == null) {
      // Fail-closed fallback: delegates to SigouraEngine with empty/invalid
      // digests so the frozen engine's own `ASSET_INTEGRITY_ERROR` CAUTION
      // result is returned without inventing parallel risk classifications.
      final SigouraEngine failClosedEngine = SigouraEngine.fromAssetStrings(
        const EngineAssetBundle(
          pslData: '',
          confusablesTsv: '',
          rulesetJson: '',
          registryJson: '',
        ),
        expectedDigests: const ExpectedAssetDigests(
          pslSha256: '',
          confusablesSha256: '',
          rulesetSha256: '',
          registrySha256: '',
        ),
        budgets: session.budgets,
      );
      return failClosedEngine.analyze(request);
    }

    return activeRunner.analyzeBounded(
      request,
      cancellationToken: cancellationToken,
    );
  }
}
