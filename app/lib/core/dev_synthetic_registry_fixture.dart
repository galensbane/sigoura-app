import 'package:flutter/foundation.dart';

/// Non-production synthetic development registry payload used strictly during
/// local Debug / `flutter test` execution before the primary-source-verified
/// production Greek domain registry is curated under separate authorization.
///
/// Artifact-exclusion & fail-closed design:
/// 1. Zero synthetic registry files exist under `app/assets/` or in
///    `pubspec.yaml` `flutter.assets`, so Flutter's asset packager never copies
///    synthetic registry files into `flutter_assets/` in any APK, AAB, or IPA.
/// 2. Both [_kDebugOnlySyntheticRegistryJson] and
///    [_kDebugOnlySyntheticRegistrySha256] are referenced EXCLUSIVELY inside an
///    `assert(...)` closure in [loadDebugOnlySyntheticRegistryPayload]. In Dart
///    Release (`--release`) and Profile (`--profile`) AOT builds, assertions
///    are stripped at compile time and `gen_snapshot` tree-shakes these private
///    constants out of the compiled binary (`libapp.so` / `App.framework`).
/// 3. Contains exclusively fictional entities (`GR-SYNTH`,
///    `synthetic_development_fixture`, `.invalid` provenance URLs) with zero
///    real-world verification claims.
@immutable
class SyntheticDevelopmentRegistryPayload {
  const SyntheticDevelopmentRegistryPayload({
    required this.registryJson,
    required this.expectedSha256,
  });

  final String registryJson;
  final String expectedSha256;
}

/// Returns the pinned synthetic development registry ONLY when running in Debug
/// / test mode with Dart assertions enabled AND [simulateReleaseMode] is false.
///
/// Returns `null` unconditionally in Release mode, Profile mode, or whenever
/// [simulateReleaseMode] is `true`.
SyntheticDevelopmentRegistryPayload? loadDebugOnlySyntheticRegistryPayload({
  bool simulateReleaseMode = false,
}) {
  if (kReleaseMode || kProfileMode || simulateReleaseMode) {
    return null;
  }
  SyntheticDevelopmentRegistryPayload? debugPayload;
  assert(() {
    debugPayload = const SyntheticDevelopmentRegistryPayload(
      registryJson: _kDebugOnlySyntheticRegistryJson,
      expectedSha256: _kDebugOnlySyntheticRegistrySha256,
    );
    return true;
  }());
  return debugPayload;
}

const String _kDebugOnlySyntheticRegistrySha256 =
    '87dee8dda32f0fb9872c0cdd53cb5a44a2a8eeee65fc376597351056c042e6dc';

const String _kDebugOnlySyntheticRegistryJson =
    '{\n'
    '  "schemaVersion": "1.1.0",\n'
    '  "registryVersion": "0.1.0-synthetic-dev",\n'
    '  "country": "GR-SYNTH",\n'
    '  "generatedAt": "2026-11-28",\n'
    '  "disclaimer": "NON-PRODUCTION SYNTHETIC DEVELOPMENT FIXTURE ONLY. Fictional entities for local UI/engine verification; excluded from release builds.",\n'
    '  "entries": [\n'
    '    {\n'
    '      "id": "synth-gov-portal",\n'
    '      "category": "government",\n'
    '      "displayNameEl": "Συνθετική Πύλη Δημοσίου (synthgov.gr)",\n'
    '      "displayNameEn": "Synthetic Public Portal (synthgov.gr)",\n'
    '      "exactHosts": ["synthgov.gr", "www.synthgov.gr"],\n'
    '      "authorizedSubdomainSuffixes": ["synthgov.gr"],\n'
    '      "protectedBrandTokens": ["synthgov", "synthgov.gr", "συνθετικη πυλη"],\n'
    '      "verifiedAt": "2026-11-01",\n'
    '      "verificationSources": [\n'
    '        {\n'
    '          "title": "Non-Production Synthetic Fixture",\n'
    '          "url": "https://synthetic-fixture.invalid",\n'
    '          "verifiedAt": "2026-11-01",\n'
    '          "sourceType": "synthetic_development_fixture"\n'
    '        }\n'
    '      ]\n'
    '    },\n'
    '    {\n'
    '      "id": "synth-exact-bank",\n'
    '      "category": "banking",\n'
    '      "displayNameEl": "Συνθετική Τράπεζα (hellasbank.gr)",\n'
    '      "displayNameEn": "Synthetic Bank (hellasbank.gr)",\n'
    '      "exactHosts": ["hellasbank.gr", "www.hellasbank.gr", "ebanking.hellasbank.gr"],\n'
    '      "authorizedSubdomainSuffixes": [],\n'
    '      "protectedBrandTokens": ["hellasbank", "συνθετικη τραπεζα"],\n'
    '      "verifiedAt": "2026-11-10",\n'
    '      "verificationSources": [\n'
    '        {\n'
    '          "title": "Non-Production Synthetic Fixture",\n'
    '          "url": "https://synthetic-fixture.invalid",\n'
    '          "verifiedAt": "2026-11-10",\n'
    '          "sourceType": "synthetic_development_fixture"\n'
    '        }\n'
    '      ]\n'
    '    },\n'
    '    {\n'
    '      "id": "synth-short-brand",\n'
    '      "category": "courier",\n'
    '      "displayNameEl": "Συνθετική Εταιρεία (abx.gr)",\n'
    '      "displayNameEn": "Synthetic Short Brand (abx.gr)",\n'
    '      "exactHosts": ["abx.gr", "www.abx.gr"],\n'
    '      "authorizedSubdomainSuffixes": [],\n'
    '      "protectedBrandTokens": ["abx courier"],\n'
    '      "verifiedAt": "2026-11-15",\n'
    '      "verificationSources": [\n'
    '        {\n'
    '          "title": "Non-Production Synthetic Fixture",\n'
    '          "url": "https://synthetic-fixture.invalid",\n'
    '          "verifiedAt": "2026-11-15",\n'
    '          "sourceType": "synthetic_development_fixture"\n'
    '        }\n'
    '      ]\n'
    '    },\n'
    '    {\n'
    '      "id": "synth-stale-utility",\n'
    '      "category": "utility",\n'
    '      "displayNameEl": "Συνθετικός Πάροχος (oldutility.gr)",\n'
    '      "displayNameEn": "Synthetic Stale Utility (oldutility.gr)",\n'
    '      "exactHosts": ["oldutility.gr", "www.oldutility.gr"],\n'
    '      "authorizedSubdomainSuffixes": [],\n'
    '      "protectedBrandTokens": ["oldutility"],\n'
    '      "verifiedAt": "2025-01-15",\n'
    '      "verificationSources": [\n'
    '        {\n'
    '          "title": "Non-Production Synthetic Fixture",\n'
    '          "url": "https://synthetic-fixture.invalid",\n'
    '          "verifiedAt": "2025-01-15",\n'
    '          "sourceType": "synthetic_development_fixture"\n'
    '        }\n'
    '      ]\n'
    '    }\n'
    '  ]\n'
    '}';
