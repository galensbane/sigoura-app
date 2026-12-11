import 'dart:async';

import 'package:flutter/material.dart';
import 'package:sigoura_engine/sigoura_engine.dart';

import 'core/app_preferences.dart';
import 'core/clipboard_service.dart';
import 'core/engine_session.dart';
import 'core/privacy_lifecycle.dart';
import 'core/sender/sender_assessment.dart';
import 'features/analyze/analysis_progress_screen.dart';
import 'features/analyze/main_input_screen.dart';
import 'features/result/analysis_result_screen.dart';

/// Packaged application version aligned directly with `version:` in
/// `app/pubspec.yaml` (`1.0.0+1`, verified by automated test).
const String kAppVersion = '1.0.0+1';

enum _ShellStage { input, analyzing, result }

/// Post-disclaimer linear coordinator managing `S2` (`MainInputScreen`), `S3`
/// (`AnalysisProgressScreen`), and `S4` (`AnalysisResultScreen`) with simple
/// cancellation and stale-result protection for explicit `Cancel`, `Clear`, and
/// `New Check`.
class SigouraShellScreen extends StatefulWidget {
  const SigouraShellScreen({
    required this.onToggleLocale,
    required this.sessionController,
    required this.analysisService,
    required this.engineSession,
    required this.isEngineInitializing,
    this.clipboardReader = const PlatformClipboardReader(),
    this.disclaimerVersion = kCurrentDisclaimerVersion,
    super.key,
  });

  static const Key legalHubButtonKey = ValueKey<String>(
    'shell_open_legal_hub_button',
  );
  static const Key reviewDisclaimerButtonKey = ValueKey<String>(
    'shell_review_disclaimer_button',
  );

  final VoidCallback onToggleLocale;
  final PrivacySessionController sessionController;
  final AnalysisExecutionService analysisService;
  final VerifiedEngineSession? engineSession;
  final bool isEngineInitializing;
  final ClipboardReader clipboardReader;
  final String disclaimerVersion;

  @override
  State<SigouraShellScreen> createState() => _SigouraShellScreenState();
}

class _SigouraShellScreenState extends State<SigouraShellScreen> {
  _ShellStage _stage = _ShellStage.input;
  AnalysisCancellationToken? _activeCancellationToken;
  AnalysisResult? _activeResult;
  CheckComposition _activeComposition = CheckComposition.messageOnly;
  late int _lastHandledEpoch;
  bool _suppressSelfEpochReset = false;

  @override
  void initState() {
    super.initState();
    _lastHandledEpoch = widget.sessionController.sessionEpoch;
    widget.sessionController.addListener(_onSessionEpochChanged);
  }

  @override
  void didUpdateWidget(covariant SigouraShellScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sessionController != widget.sessionController) {
      oldWidget.sessionController.removeListener(_onSessionEpochChanged);
      _cancelAndClearVolatileFlow();
      _lastHandledEpoch = widget.sessionController.sessionEpoch;
      widget.sessionController.addListener(_onSessionEpochChanged);
    }
  }

  @override
  void dispose() {
    widget.sessionController.removeListener(_onSessionEpochChanged);
    _activeCancellationToken?.cancel();
    _activeCancellationToken = null;
    _activeResult = null;
    super.dispose();
  }

  void _onSessionEpochChanged() {
    final int currentEpoch = widget.sessionController.sessionEpoch;
    if (currentEpoch == _lastHandledEpoch) {
      return;
    }
    _lastHandledEpoch = currentEpoch;
    if (_suppressSelfEpochReset) {
      return;
    }
    if (!mounted) {
      _activeCancellationToken?.cancel();
      _activeCancellationToken = null;
      _activeResult = null;
      return;
    }
    if (_stage != _ShellStage.input ||
        _activeCancellationToken != null ||
        _activeResult != null) {
      setState(_cancelAndClearVolatileFlow);
    }
  }

  void _cancelAndClearVolatileFlow() {
    _activeCancellationToken?.cancel();
    _activeCancellationToken = null;
    _activeResult = null;
    _activeComposition = CheckComposition.messageOnly;
    _stage = _ShellStage.input;
  }

  Future<void> _handleStartAnalysis(String rawText, String rawSender) async {
    final VerifiedEngineSession? session = widget.engineSession;
    if (_stage != _ShellStage.input ||
        _activeCancellationToken != null ||
        session == null ||
        !session.isReadyForChecks) {
      return;
    }

    _suppressSelfEpochReset = true;
    final int analysisEpoch = widget.sessionController.invalidateSession();
    _suppressSelfEpochReset = false;

    final AnalysisCancellationToken cancellationToken =
        AnalysisCancellationToken();
    setState(() {
      _activeCancellationToken = cancellationToken;
      _activeResult = null;
      _stage = _ShellStage.analyzing;
    });

    // An empty sender field takes exactly the existing message-only path.
    final CheckOutcome outcome = await runCheck(
      service: widget.analysisService,
      session: session,
      message: rawText,
      sender: rawSender,
      cancellationToken: cancellationToken,
    );

    if (!mounted ||
        cancellationToken.isCancelled ||
        widget.sessionController.sessionEpoch != analysisEpoch) {
      return;
    }

    setState(() {
      _activeCancellationToken = null;
      _activeResult = outcome.result;
      _activeComposition = outcome.composition;
      _stage = _ShellStage.result;
    });
  }

  void _handleCancelInFlightAnalysis() {
    _activeCancellationToken?.cancel();
    widget.sessionController.invalidateSession();
    if (mounted && _stage != _ShellStage.input) {
      setState(_cancelAndClearVolatileFlow);
    }
  }

  void _handleClearResultAndNewCheck() {
    widget.sessionController.invalidateSession();
    if (mounted && _stage != _ShellStage.input) {
      setState(_cancelAndClearVolatileFlow);
    }
  }

  @override
  Widget build(BuildContext context) {
    switch (_stage) {
      case _ShellStage.input:
        return MainInputScreen(
          onToggleLocale: widget.onToggleLocale,
          sessionController: widget.sessionController,
          engineSession: widget.engineSession,
          isEngineInitializing: widget.isEngineInitializing,
          isSubmittingAnalysis: _activeCancellationToken != null,
          onSubmitCheck: _handleStartAnalysis,
          clipboardReader: widget.clipboardReader,
          appVersion: kAppVersion,
          disclaimerVersion: widget.disclaimerVersion,
          legalHubButtonKey: SigouraShellScreen.legalHubButtonKey,
          reviewDisclaimerButtonKey:
              SigouraShellScreen.reviewDisclaimerButtonKey,
        );
      case _ShellStage.analyzing:
        return AnalysisProgressScreen(
          onCancel: _handleCancelInFlightAnalysis,
          onToggleLocale: widget.onToggleLocale,
        );
      case _ShellStage.result:
        final AnalysisResult? result = _activeResult;
        final VerifiedEngineSession session =
            widget.engineSession ??
            const VerifiedEngineSession.unavailableFailClosed(
              isReleaseUnprovisioned: false,
            );
        if (result == null) {
          return MainInputScreen(
            onToggleLocale: widget.onToggleLocale,
            sessionController: widget.sessionController,
            engineSession: widget.engineSession,
            isEngineInitializing: widget.isEngineInitializing,
            isSubmittingAnalysis: false,
            onSubmitCheck: _handleStartAnalysis,
            clipboardReader: widget.clipboardReader,
            appVersion: kAppVersion,
            disclaimerVersion: widget.disclaimerVersion,
            legalHubButtonKey: SigouraShellScreen.legalHubButtonKey,
            reviewDisclaimerButtonKey:
                SigouraShellScreen.reviewDisclaimerButtonKey,
          );
        }
        return AnalysisResultScreen(
          result: result,
          composition: _activeComposition,
          engineSession: session,
          appVersion: kAppVersion,
          onClearAndNewCheck: _handleClearResultAndNewCheck,
          onToggleLocale: widget.onToggleLocale,
        );
    }
  }
}
