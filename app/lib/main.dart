import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'app_shell.dart';
import 'core/app_preferences.dart';
import 'core/clipboard_service.dart';
import 'core/engine_session.dart';
import 'core/privacy_lifecycle.dart';
import 'features/disclaimer/disclaimer_screen.dart';
import 'features/legal/third_party_licenses.dart';
import 'l10n/generated/app_localizations.dart';
import 'theme/sigoura_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  registerBundledThirdPartyLicenses();
  runApp(const SigouraApp());
}

/// Root widget for Sigoura (`Σίγουρα;`) — Core Accessible Flutter UI.
///
/// Enforces:
/// - Unconditional Greek (`el`) default unless `selected_locale == "en"` was
///   explicitly persisted by the user (`AC-A11Y-01`).
/// - Strictly system-adaptive Light & Dark Mode (`ThemeMode.system`) with zero
///   manual theme toggle or persisted theme preference.
/// - Mandatory versioned `DisclaimerGate` (`S1`) before entering `S2` / `S3` /
///   `S4`.
/// - Host-verified bounded `sigoura_engine` execution with fail-closed release
///   guard when verified production registry assets are absent.
/// - Disabled UI state restoration (`RootRestorationScope(restorationId: null)`)
///   so submitted content is never persisted or restored across process
///   restarts.
class SigouraApp extends StatefulWidget {
  const SigouraApp({
    this.preferencesStore = const MethodChannelPreferencesStore(),
    this.clipboardReader = const PlatformClipboardReader(),
    this.analysisService = const BoundedEngineAnalysisService(),
    this.requiredDisclaimerVersion = kCurrentDisclaimerVersion,
    this.sessionController,
    this.onAndroidExitRequested,
    super.key,
  });

  final AppPreferencesStore preferencesStore;
  final ClipboardReader clipboardReader;
  final AnalysisExecutionService analysisService;
  final String requiredDisclaimerVersion;
  final PrivacySessionController? sessionController;

  /// Optional test hook overriding `SystemNavigator.pop` on Android refusal or
  /// system-back from the mandatory disclaimer screen.
  final Future<void> Function()? onAndroidExitRequested;

  @override
  State<SigouraApp> createState() => _SigouraAppState();
}

class _SigouraAppState extends State<SigouraApp> {
  late PrivacySessionController _sessionController;
  late bool _ownsSessionController;

  AppPreferencesSnapshot _preferences = AppPreferencesSnapshot.defaults;
  bool _isPreferenceLoadComplete = false;
  bool _isDeclinedInSession = false;

  VerifiedEngineSession? _engineSession;
  bool _isEngineInitializing = true;

  @override
  void initState() {
    super.initState();
    _ownsSessionController = widget.sessionController == null;
    _sessionController = widget.sessionController ?? PrivacySessionController();
    unawaited(_loadInitialPreferences());
    unawaited(_initializeEngineSession());
  }

  @override
  void didUpdateWidget(covariant SigouraApp oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sessionController != widget.sessionController) {
      if (_ownsSessionController) {
        _sessionController.dispose();
      }
      _ownsSessionController = widget.sessionController == null;
      _sessionController =
          widget.sessionController ?? PrivacySessionController();
    }
    if (oldWidget.preferencesStore != widget.preferencesStore ||
        oldWidget.requiredDisclaimerVersion !=
            widget.requiredDisclaimerVersion) {
      _isPreferenceLoadComplete = false;
      _isDeclinedInSession = false;
      unawaited(_loadInitialPreferences());
    }
    if (oldWidget.analysisService != widget.analysisService) {
      _engineSession = null;
      _isEngineInitializing = true;
      unawaited(_initializeEngineSession());
    }
  }

  @override
  void dispose() {
    if (_ownsSessionController) {
      _sessionController.dispose();
    }
    super.dispose();
  }

  Future<void> _loadInitialPreferences() async {
    final AppPreferencesSnapshot loaded = await widget.preferencesStore.load();
    if (!mounted) {
      return;
    }
    setState(() {
      _preferences = loaded;
      _isPreferenceLoadComplete = true;
    });
  }

  Future<void> _initializeEngineSession() async {
    final VerifiedEngineSession session = await widget.analysisService
        .initialize();
    if (!mounted) {
      return;
    }
    setState(() {
      _engineSession = session;
      _isEngineInitializing = false;
    });
  }

  Future<void> _handleToggleLocale() async {
    final String nextCode = _preferences.selectedLocaleCode == 'en'
        ? 'el'
        : 'en';
    setState(() {
      _preferences = _preferences.copyWith(selectedLocaleCode: nextCode);
    });
    await widget.preferencesStore.saveSelectedLocale(nextCode);
  }

  Future<void> _handleAcceptDisclaimer() async {
    final String version = widget.requiredDisclaimerVersion;
    setState(() {
      _isDeclinedInSession = false;
      _preferences = _preferences.copyWith(
        disclaimerAccepted: true,
        disclaimerAcceptedVersion: version,
      );
    });
    await widget.preferencesStore.saveDisclaimerAcceptance(version: version);
  }

  Future<void> _handleDeclineDisclaimer() async {
    _sessionController.invalidateSession();
    setState(() {
      _isDeclinedInSession = true;
      _preferences = _preferences.copyWith(
        disclaimerAccepted: false,
        clearAcceptedVersion: true,
      );
    });
    await widget.preferencesStore.clearDisclaimerAcceptance();
    await _requestExitIfAndroid();
  }

  Future<void> _handleDisclaimerSystemBack() async {
    _sessionController.invalidateSession();
    setState(() {
      _isDeclinedInSession = true;
    });
    await _requestExitIfAndroid();
  }

  void _handleReturnToDisclaimer() {
    setState(() {
      _isDeclinedInSession = false;
    });
  }

  Future<void> _requestExitIfAndroid() async {
    if (defaultTargetPlatform != TargetPlatform.android) {
      return;
    }
    if (widget.onAndroidExitRequested != null) {
      await widget.onAndroidExitRequested!();
      return;
    }
    await SystemNavigator.pop();
  }

  Widget _buildGateDestination() {
    if (!_isPreferenceLoadComplete) {
      return const _StartupGatePlaceholder();
    }

    final bool isCurrentAccepted = _preferences.isDisclaimerCurrent(
      widget.requiredDisclaimerVersion,
    );
    if (isCurrentAccepted) {
      return SigouraShellScreen(
        onToggleLocale: _handleToggleLocale,
        sessionController: _sessionController,
        analysisService: widget.analysisService,
        engineSession: _engineSession,
        isEngineInitializing: _isEngineInitializing,
        clipboardReader: widget.clipboardReader,
        disclaimerVersion: widget.requiredDisclaimerVersion,
      );
    }

    if (_isDeclinedInSession) {
      return DisclaimerDeclinedScreen(
        onReturnToDisclaimer: _handleReturnToDisclaimer,
        onSystemBack: _handleDisclaimerSystemBack,
        onToggleLocale: _handleToggleLocale,
      );
    }

    return DisclaimerScreen(
      disclaimerVersion: widget.requiredDisclaimerVersion,
      isVersionMismatchRePrompt: _preferences.isVersionMismatchRePrompt(
        widget.requiredDisclaimerVersion,
      ),
      onAccept: _handleAcceptDisclaimer,
      onDecline: _handleDeclineDisclaimer,
      onSystemBack: _handleDisclaimerSystemBack,
      onToggleLocale: _handleToggleLocale,
    );
  }

  @override
  Widget build(BuildContext context) {
    final Locale activeLocale = _preferences.resolvedLocale;

    return RootRestorationScope(
      restorationId: null,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: activeLocale,
        supportedLocales: const <Locale>[Locale('el'), Locale('en')],
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        localeResolutionCallback: (Locale? _, Iterable<Locale> _) {
          return activeLocale;
        },
        onGenerateTitle: (BuildContext context) =>
            AppLocalizations.of(context).appTitle,
        theme: SigouraTheme.light(),
        darkTheme: SigouraTheme.dark(),
        themeMode: ThemeMode.system,
        themeAnimationDuration: Duration.zero,
        home: _buildGateDestination(),
      ),
    );
  }
}

class _StartupGatePlaceholder extends StatelessWidget {
  const _StartupGatePlaceholder();

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ThemeData theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Semantics(
            header: true,
            child: Text(l10n.appTitle, style: theme.textTheme.headlineSmall),
          ),
        ),
      ),
    );
  }
}
