import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Exhaustive allowlist of persisted non-content preference keys.
const String kPrefDisclaimerAccepted = 'disclaimer_accepted';
const String kPrefDisclaimerAcceptedVersion = 'disclaimer_accepted_version';
const String kPrefSelectedLocale = 'selected_locale';

const Set<String> kApprovedPreferenceKeys = <String>{
  kPrefDisclaimerAccepted,
  kPrefDisclaimerAcceptedVersion,
  kPrefSelectedLocale,
};

/// Current disclaimer version (final texts with the simplified liability
/// wording).
///
/// Material updates to the disclaimer or legal terms must increment this value
/// so previous acknowledgements are invalidated automatically.
const String kCurrentDisclaimerVersion = '1.1.0';

/// Supported application locales. Greek (`el`) is the unconditional default;
/// English (`en`) is activated only when explicitly selected by the user.
const Set<String> kSupportedLocaleCodes = <String>{'el', 'en'};

/// Normalizes any stored or candidate locale code strictly to `'en'` (only on
/// exact opt-in) or `'el'` (unconditional default).
String normalizeSelectedLocaleCode(Object? rawValue) {
  if (rawValue is String && rawValue == 'en') {
    return 'en';
  }
  return 'el';
}

/// Immutable snapshot of the three approved non-content local preferences.
@immutable
class AppPreferencesSnapshot {
  const AppPreferencesSnapshot({
    this.disclaimerAccepted = false,
    this.disclaimerAcceptedVersion,
    String selectedLocaleCode = 'el',
  }) : selectedLocaleCode = selectedLocaleCode == 'en' ? 'en' : 'el';

  static const AppPreferencesSnapshot defaults = AppPreferencesSnapshot();

  final bool disclaimerAccepted;
  final String? disclaimerAcceptedVersion;
  final String selectedLocaleCode;

  Locale get resolvedLocale =>
      selectedLocaleCode == 'en' ? const Locale('en') : const Locale('el');

  /// Returns `true` only when the user has explicitly accepted the exact
  /// [requiredVersion] of the disclaimer.
  bool isDisclaimerCurrent(String requiredVersion) {
    if (requiredVersion.trim().isEmpty) {
      return false;
    }
    return disclaimerAccepted && disclaimerAcceptedVersion == requiredVersion;
  }

  /// Returns `true` when a previous disclaimer version was accepted and a
  /// material version change now requires re-acknowledgement.
  bool isVersionMismatchRePrompt(String requiredVersion) {
    final String? acceptedVersion = disclaimerAcceptedVersion;
    if (!disclaimerAccepted ||
        acceptedVersion == null ||
        acceptedVersion.isEmpty) {
      return false;
    }
    return acceptedVersion != requiredVersion;
  }

  AppPreferencesSnapshot copyWith({
    bool? disclaimerAccepted,
    String? disclaimerAcceptedVersion,
    bool clearAcceptedVersion = false,
    String? selectedLocaleCode,
  }) {
    return AppPreferencesSnapshot(
      disclaimerAccepted: disclaimerAccepted ?? this.disclaimerAccepted,
      disclaimerAcceptedVersion: clearAcceptedVersion
          ? null
          : (disclaimerAcceptedVersion ?? this.disclaimerAcceptedVersion),
      selectedLocaleCode: selectedLocaleCode ?? this.selectedLocaleCode,
    );
  }
}

/// Minimal persistence interface restricted strictly to the three approved
/// non-content preference keys.
abstract class AppPreferencesStore {
  Future<AppPreferencesSnapshot> load();

  Future<void> saveDisclaimerAcceptance({required String version});

  Future<void> clearDisclaimerAcceptance();

  Future<void> saveSelectedLocale(String localeCode);
}

/// Thin platform-channel implementation backed by private Android
/// `SharedPreferences` and iOS `UserDefaults` (`org.sigoura.app/preferences`).
///
/// Fails conservatively to [AppPreferencesSnapshot.defaults] (`el`, disclaimer
/// not accepted) if preferences are absent, corrupted, or unavailable.
class MethodChannelPreferencesStore implements AppPreferencesStore {
  const MethodChannelPreferencesStore({
    this.channel = const MethodChannel(channelName),
    this.channelTimeout = const Duration(seconds: 2),
  });

  static const String channelName = 'org.sigoura.app/preferences';

  final MethodChannel channel;
  final Duration channelTimeout;

  @override
  Future<AppPreferencesSnapshot> load() async {
    try {
      final Map<Object?, Object?>? raw = await channel
          .invokeMapMethod<Object?, Object?>('readPreferences')
          .timeout(channelTimeout);
      if (raw == null) {
        return AppPreferencesSnapshot.defaults;
      }

      final Object? rawAccepted = raw[kPrefDisclaimerAccepted];
      final Object? rawVersion = raw[kPrefDisclaimerAcceptedVersion];
      final Object? rawLocale = raw[kPrefSelectedLocale];

      final bool accepted = rawAccepted == true;
      final String? version =
          (rawVersion is String && rawVersion.trim().isNotEmpty)
          ? rawVersion.trim()
          : null;

      return AppPreferencesSnapshot(
        disclaimerAccepted: accepted && version != null,
        disclaimerAcceptedVersion: accepted ? version : null,
        selectedLocaleCode: normalizeSelectedLocaleCode(rawLocale),
      );
    } on MissingPluginException {
      return AppPreferencesSnapshot.defaults;
    } on PlatformException {
      return AppPreferencesSnapshot.defaults;
    } on TimeoutException {
      return AppPreferencesSnapshot.defaults;
    } on Object {
      return AppPreferencesSnapshot.defaults;
    }
  }

  @override
  Future<void> saveDisclaimerAcceptance({required String version}) async {
    final String trimmed = version.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(
        version,
        'version',
        'Disclaimer version must not be empty.',
      );
    }
    try {
      await channel
          .invokeMethod<void>('writeDisclaimerAcceptance', <String, Object>{
            'version': trimmed,
          })
          .timeout(channelTimeout);
    } on MissingPluginException {
      // Unmocked host environment: nothing is persisted, so future launches
      // conservatively re-prompt the mandatory disclaimer.
    } on PlatformException {
      // Storage failure: never crash UI; next launch conservatively re-prompts.
    } on TimeoutException {
      // Timed out: next launch conservatively re-prompts.
    }
  }

  @override
  Future<void> clearDisclaimerAcceptance() async {
    try {
      await channel
          .invokeMethod<void>('clearDisclaimerAcceptance')
          .timeout(channelTimeout);
    } on MissingPluginException {
      // No-op when native channel is absent.
    } on PlatformException {
      // No-op on platform storage failure.
    } on TimeoutException {
      // No-op on timeout.
    }
  }

  @override
  Future<void> saveSelectedLocale(String localeCode) async {
    if (!kSupportedLocaleCodes.contains(localeCode)) {
      throw ArgumentError.value(
        localeCode,
        'localeCode',
        'Only "el" and "en" locale codes are permitted.',
      );
    }
    try {
      await channel
          .invokeMethod<void>('writeSelectedLocale', <String, Object>{
            'locale': localeCode,
          })
          .timeout(channelTimeout);
    } on MissingPluginException {
      // No-op when native channel is absent.
    } on PlatformException {
      // No-op on platform storage failure.
    } on TimeoutException {
      // No-op on timeout.
    }
  }
}

/// Deterministic in-memory preference store for unit and widget tests.
///
/// Enforces the exact same 3-key allowlist and conservative parsing rules as
/// [MethodChannelPreferencesStore].
class InMemoryPreferencesStore implements AppPreferencesStore {
  InMemoryPreferencesStore({Map<String, Object?>? initialValues}) {
    if (initialValues != null) {
      for (final MapEntry<String, Object?> entry in initialValues.entries) {
        if (!kApprovedPreferenceKeys.contains(entry.key)) {
          throw ArgumentError.value(
            entry.key,
            'key',
            'Unapproved preference key rejected by privacy policy.',
          );
        }
        if (entry.value != null) {
          _storage[entry.key] = entry.value;
        }
      }
    }
  }

  final Map<String, Object?> _storage = <String, Object?>{};

  /// Read-only view of raw stored keys for privacy-allowlist assertions.
  Map<String, Object?> get rawStorage =>
      Map<String, Object?>.unmodifiable(_storage);

  @override
  Future<AppPreferencesSnapshot> load() async {
    final Object? rawAccepted = _storage[kPrefDisclaimerAccepted];
    final Object? rawVersion = _storage[kPrefDisclaimerAcceptedVersion];
    final Object? rawLocale = _storage[kPrefSelectedLocale];

    final bool accepted = rawAccepted == true;
    final String? version =
        (rawVersion is String && rawVersion.trim().isNotEmpty)
        ? rawVersion.trim()
        : null;

    return AppPreferencesSnapshot(
      disclaimerAccepted: accepted && version != null,
      disclaimerAcceptedVersion: accepted ? version : null,
      selectedLocaleCode: normalizeSelectedLocaleCode(rawLocale),
    );
  }

  @override
  Future<void> saveDisclaimerAcceptance({required String version}) async {
    final String trimmed = version.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(
        version,
        'version',
        'Disclaimer version must not be empty.',
      );
    }
    _storage[kPrefDisclaimerAccepted] = true;
    _storage[kPrefDisclaimerAcceptedVersion] = trimmed;
  }

  @override
  Future<void> clearDisclaimerAcceptance() async {
    _storage[kPrefDisclaimerAccepted] = false;
    _storage.remove(kPrefDisclaimerAcceptedVersion);
  }

  @override
  Future<void> saveSelectedLocale(String localeCode) async {
    if (!kSupportedLocaleCodes.contains(localeCode)) {
      throw ArgumentError.value(
        localeCode,
        'localeCode',
        'Only "el" and "en" locale codes are permitted.',
      );
    }
    _storage[kPrefSelectedLocale] = localeCode;
  }
}
