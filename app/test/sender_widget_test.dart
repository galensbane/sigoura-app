// AC-SND-09 (cancellation discard), AC-SND-10 (privacy and zero
// echo) and AC-SND-11 (copy and accessibility) at the widget level. Synthetic
// canaries and inert domains only; nothing is resolved or contacted.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sigoura_app/core/app_preferences.dart';
import 'package:sigoura_app/core/engine_session.dart';
import 'package:sigoura_app/core/privacy_lifecycle.dart';
import 'package:sigoura_app/core/sender/sender_assessment.dart';
import 'package:sigoura_app/features/analyze/analysis_progress_screen.dart';
import 'package:sigoura_app/features/analyze/main_input_screen.dart';
import 'package:sigoura_app/features/disclaimer/disclaimer_screen.dart';
import 'package:sigoura_app/features/result/analysis_result_screen.dart';
import 'package:sigoura_app/features/result/evidence_localizer.dart';
import 'package:sigoura_app/l10n/generated/app_localizations.dart';
import 'package:sigoura_app/main.dart';
import 'package:sigoura_engine/sigoura_engine.dart';

import 'sender_test_support.dart';

const String _canaryDisplay = 'Qzxdisplaycanary';
const String _canaryLocal = 'qzxlocalcanary';
const String _canaryDomain = 'qzxdomaincanary.example';
const String _canarySender = '"$_canaryDisplay" <$_canaryLocal@$_canaryDomain>';
const List<String> _canaries = <String>[
  _canaryDisplay,
  _canaryLocal,
  _canaryDomain,
  'qzxdomaincanary',
];

/// Fake service whose runs complete only when the test says so.
class _PendingService implements AnalysisExecutionService {
  _PendingService({VerifiedEngineSession? session})
    : session = session ?? readyFakeSession();

  final VerifiedEngineSession session;
  final List<
    ({
      AnalysisRequest request,
      AnalysisCancellationToken? token,
      Completer<AnalysisResult> completer,
    })
  >
  runs =
      <
        ({
          AnalysisRequest request,
          AnalysisCancellationToken? token,
          Completer<AnalysisResult> completer,
        })
      >[];

  @override
  Future<VerifiedEngineSession> initialize() async => session;

  @override
  Future<AnalysisResult> analyzeBounded(
    AnalysisRequest request, {
    required VerifiedEngineSession session,
    AnalysisCancellationToken? cancellationToken,
  }) {
    final Completer<AnalysisResult> c = Completer<AnalysisResult>();
    runs.add((request: request, token: cancellationToken, completer: c));
    return c.future;
  }

  void completeAll(AnalysisResult Function(AnalysisRequest r) result) {
    for (final run in runs) {
      if (!run.completer.isCompleted) {
        run.completer.complete(result(run.request));
      }
    }
  }
}

InMemoryPreferencesStore _acceptedStore({String locale = 'en'}) {
  return InMemoryPreferencesStore(
    initialValues: <String, Object?>{
      kPrefDisclaimerAccepted: true,
      kPrefDisclaimerAcceptedVersion: kCurrentDisclaimerVersion,
      kPrefSelectedLocale: locale,
    },
  );
}

String _renderedText(WidgetTester tester) {
  final StringBuffer buffer = StringBuffer();
  for (final Widget widget in tester.allWidgets) {
    if (widget is Text) {
      buffer.writeln(widget.data ?? widget.textSpan?.toPlainText() ?? '');
      buffer.writeln(widget.semanticsLabel ?? '');
    } else if (widget is RichText) {
      buffer.writeln(widget.text.toPlainText());
    } else if (widget is Semantics) {
      buffer.writeln(widget.properties.label ?? '');
      buffer.writeln(widget.properties.hint ?? '');
      buffer.writeln(widget.properties.value ?? '');
    } else if (widget is EditableText) {
      buffer.writeln(widget.controller.text);
    }
  }
  return buffer.toString();
}

String _fieldText(WidgetTester tester, Key key) =>
    tester.widget<TextField>(find.byKey(key)).controller!.text;

AnalysisResult _fakeRun(AnalysisRequest r) {
  if (r.source == 'sender') {
    return syntheticResult(
      items: <EvidenceItem>[
        evidence('URL_UNKNOWN_DOMAIN', localizationKey: 'urlUnknownDomain'),
      ],
    );
  }
  return syntheticResult(riskLevel: RiskLevel.noIndicatorsDetected);
}

Future<void> _enterBoth(
  WidgetTester tester, {
  String message = 'Synthetic test message body',
  String sender = _canarySender,
}) async {
  await tester.enterText(find.byKey(MainInputScreen.inputFieldKey), message);
  await tester.enterText(find.byKey(MainInputScreen.senderFieldKey), sender);
  await tester.pumpAndSettle();
}

const SelectionChangedCause _kb = SelectionChangedCause.keyboard;

/// Focuses the field identified by [key] and invokes a standard editing
/// [intent] on its editor, exactly as a keyboard shortcut would.
Future<void> _undoRedo(WidgetTester tester, Key key, Intent intent) async {
  final Finder field = find.byKey(key);
  await tester.ensureVisible(field);
  await tester.pumpAndSettle();
  await tester.tap(field);
  await tester.pump();
  final BuildContext editorContext = tester.element(
    find
        .descendant(
          of: find.descendant(of: field, matching: find.byType(EditableText)),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  Actions.invoke(editorContext, intent);
  await tester.pump();
}

Future<void> _tapCheck(WidgetTester tester) async {
  final Finder check = find.byKey(MainInputScreen.checkButtonKey);
  await tester.ensureVisible(check);
  await tester.pumpAndSettle();
  await tester.tap(check);
  await tester.pump();
}

void main() {
  group('S2 sender field', () {
    testWidgets('has its own label, email keyboard and non-learning settings, '
        'sits between the message editor and Check, and enables Check alone', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        SigouraApp(
          preferencesStore: _acceptedStore(),
          analysisService: _PendingService(),
        ),
      );
      await tester.pumpAndSettle();

      final Finder senderFinder = find.byKey(MainInputScreen.senderFieldKey);
      expect(senderFinder, findsOneWidget);
      final TextField field = tester.widget<TextField>(senderFinder);
      expect(field.keyboardType, TextInputType.emailAddress);
      // SND-01: one line for ordinary input, never `maxLines: 1` (whose
      // formatter silently strips pasted line breaks). The email keyboard
      // and Done action never insert a line break themselves.
      expect(field.minLines, 1);
      expect(field.maxLines, 3);
      expect(field.textInputAction, TextInputAction.done);
      expect(field.keyboardType, isNot(TextInputType.multiline));
      expect(field.autofillHints, isNull);
      expect(field.autocorrect, isFalse);
      expect(field.enableSuggestions, isFalse);
      expect(field.enableIMEPersonalizedLearning, isFalse);
      expect(field.restorationId, isNull);
      // DR-04: short visible label and qualifier; the full accessible name
      // stays on the editor.
      expect(find.text('Sender email (Optional)'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Sender email address (optional)'),
        findsOneWidget,
      );
      expect(find.text('Check'), findsOneWidget);

      // Order: message editor -> sender field -> Check.
      final double messageTop = tester
          .getTopLeft(find.byKey(MainInputScreen.inputFieldKey))
          .dy;
      final double senderTop = tester.getTopLeft(senderFinder).dy;
      final double checkTop = tester
          .getTopLeft(find.byKey(MainInputScreen.checkButtonKey))
          .dy;
      expect(messageTop, lessThan(senderTop));
      expect(senderTop, lessThan(checkTop));
      expect(tester.getSize(senderFinder).height, greaterThanOrEqualTo(48));

      FilledButton checkButton() => tester.widget<FilledButton>(
        find.byKey(MainInputScreen.checkButtonKey),
      );
      expect(checkButton().onPressed, isNull);
      await tester.enterText(senderFinder, 'someone@example.com');
      await tester.pumpAndSettle();
      expect(checkButton().onPressed, isNotNull);
      // Done finishes editing without adding a line break; ordinary input
      // stays one line high.
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(senderFinder).controller!.text,
        'someone@example.com',
      );
      expect(tester.getSize(senderFinder).height, lessThan(80));
    });

    testWidgets('Greek labels', (WidgetTester tester) async {
      await tester.pumpWidget(
        SigouraApp(
          preferencesStore: _acceptedStore(locale: 'el'),
          analysisService: _PendingService(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Email αποστολέα (Προαιρετικό)'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Διεύθυνση email αποστολέα (προαιρετικό)'),
        findsOneWidget,
      );
      expect(find.text('Έλεγχος'), findsOneWidget);
    });
  });

  group('AC-SND-10 privacy, zero echo and clearing', () {
    testWidgets('canaries never appear in results, wire maps, widget tree, '
        'preferences or logs; both fields clear at Check and New Check', (
      WidgetTester tester,
    ) async {
      final List<String> logs = <String>[];
      final DebugPrintCallback originalPrint = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) {
        logs.add(message ?? '');
      };

      final _PendingService service = _PendingService();
      final InMemoryPreferencesStore store = _acceptedStore();
      await tester.pumpWidget(
        SigouraApp(preferencesStore: store, analysisService: service),
      );
      await tester.pumpAndSettle();

      await _enterBoth(tester);
      await _tapCheck(tester);

      // Cleared at Check, before any result exists.
      expect(find.byType(AnalysisProgressScreen), findsOneWidget);
      expect(service.runs, hasLength(2));
      final AnalysisRequest senderReq = service.runs
          .firstWhere((r) => r.request.source == 'sender')
          .request;
      expect(senderReq.rawText, 'https://$_canaryDomain/');
      for (final run in service.runs) {
        expect(run.request.rawText.contains(_canaryDisplay), isFalse);
        expect(run.request.rawText.contains(_canaryLocal), isFalse);
      }

      service.completeAll(_fakeRun);
      await tester.pumpAndSettle();
      expect(find.byType(AnalysisResultScreen), findsOneWidget);

      final String rendered = _renderedText(tester);
      final AnalysisResult shown = tester
          .widget<AnalysisResultScreen>(find.byType(AnalysisResultScreen))
          .result;
      final String wire = jsonEncode(shown.toWireMap());
      final String prefs = jsonEncode(store.rawStorage);
      for (final String canary in _canaries) {
        expect(rendered.contains(canary), isFalse, reason: 'widget $canary');
        expect(wire.contains(canary), isFalse, reason: 'wire $canary');
        expect(prefs.contains(canary), isFalse, reason: 'prefs $canary');
        expect(
          logs.any((String l) => l.contains(canary)),
          isFalse,
          reason: 'logs $canary',
        );
      }
      expect(
        shown.observedEvidence.map((EvidenceItem e) => e.ruleId),
        contains('SENDER_UNLISTED'),
      );

      // New Check -> empty S2, no restoration.
      final Finder newCheck = find.byKey(
        AnalysisResultScreen.clearNewCheckButtonKey,
      );
      await tester.ensureVisible(newCheck);
      await tester.pumpAndSettle();
      await tester.tap(newCheck);
      await tester.pumpAndSettle();
      expect(find.byType(MainInputScreen), findsOneWidget);
      expect(_fieldText(tester, MainInputScreen.inputFieldKey), isEmpty);
      expect(_fieldText(tester, MainInputScreen.senderFieldKey), isEmpty);
      expect(_renderedText(tester).contains(_canaryDomain), isFalse);
      debugPrint = originalPrint;
      expect(
        logs.any((String l) => _canaries.any(l.contains)),
        isFalse,
        reason: 'logs after New Check',
      );
    });

    testWidgets('Clear empties both fields', (WidgetTester tester) async {
      await tester.pumpWidget(
        SigouraApp(
          preferencesStore: _acceptedStore(),
          analysisService: _PendingService(),
        ),
      );
      await tester.pumpAndSettle();
      await _enterBoth(tester);
      final Finder clear = find.byKey(MainInputScreen.clearButtonKey);
      await tester.ensureVisible(clear);
      await tester.pumpAndSettle();
      await tester.tap(clear);
      await tester.pumpAndSettle();
      expect(_fieldText(tester, MainInputScreen.inputFieldKey), isEmpty);
      expect(_fieldText(tester, MainInputScreen.senderFieldKey), isEmpty);

      // Clear also works with only a sender entered.
      await tester.enterText(
        find.byKey(MainInputScreen.senderFieldKey),
        _canarySender,
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(clear);
      await tester.pumpAndSettle();
      await tester.tap(clear);
      await tester.pumpAndSettle();
      expect(_fieldText(tester, MainInputScreen.senderFieldKey), isEmpty);
    });

    testWidgets('SND-03 ordinary Undo/Redo after Clear on the same '
        'input screen; no recovery after Check, Cancel or New Check', (
      WidgetTester tester,
    ) async {
      final _PendingService service = _PendingService();
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: SigouraApp(
            preferencesStore: _acceptedStore(),
            analysisService: service,
          ),
        ),
      );
      await tester.pumpAndSettle();

      const String message = 'Synthetic undo message';
      Future<void> enterSlowly() async {
        await tester.enterText(
          find.byKey(MainInputScreen.inputFieldKey),
          message,
        );
        await tester.pump(const Duration(milliseconds: 600));
        await tester.enterText(
          find.byKey(MainInputScreen.senderFieldKey),
          _canarySender,
        );
        await tester.pump(const Duration(milliseconds: 600));
      }

      await enterSlowly();
      final Finder clear = find.byKey(MainInputScreen.clearButtonKey);
      await tester.ensureVisible(clear);
      await tester.pumpAndSettle();
      await tester.tap(clear);
      await tester.pumpAndSettle();
      expect(_fieldText(tester, MainInputScreen.inputFieldKey), isEmpty);
      expect(_fieldText(tester, MainInputScreen.senderFieldKey), isEmpty);
      expect(find.byType(AnalysisResultScreen), findsNothing);

      // Same live input screen: standard editor Undo/Redo in both fields.
      for (final (Key key, String expected) in <(Key, String)>[
        (MainInputScreen.inputFieldKey, message),
        (MainInputScreen.senderFieldKey, _canarySender),
      ]) {
        await _undoRedo(tester, key, const UndoTextIntent(_kb));
        expect(_fieldText(tester, key), expected, reason: '$key undo');
        await _undoRedo(tester, key, const RedoTextIntent(_kb));
        expect(_fieldText(tester, key), isEmpty, reason: '$key redo');
      }

      Future<void> expectNoRecovery(String boundary) async {
        expect(find.byType(MainInputScreen), findsOneWidget);
        for (final Key key in <Key>[
          MainInputScreen.inputFieldKey,
          MainInputScreen.senderFieldKey,
        ]) {
          expect(_fieldText(tester, key), isEmpty, reason: boundary);
          await _undoRedo(tester, key, const UndoTextIntent(_kb));
          expect(_fieldText(tester, key), isEmpty, reason: '$boundary $key');
        }
        expect(_renderedText(tester).contains(_canaryDomain), isFalse);
      }

      // Check -> Cancel: the editors are new; history is not recoverable.
      await enterSlowly();
      await _tapCheck(tester);
      await tester.tap(find.byKey(AnalysisProgressScreen.cancelButtonKey));
      await tester.pumpAndSettle();
      await expectNoRecovery('Cancel');

      // Check -> result -> New Check.
      await enterSlowly();
      await _tapCheck(tester);
      service.completeAll(_fakeRun);
      await tester.pumpAndSettle();
      expect(find.byType(AnalysisResultScreen), findsOneWidget);
      final Finder newCheck = find.byKey(
        AnalysisResultScreen.clearNewCheckButtonKey,
      );
      await tester.ensureVisible(newCheck);
      await tester.pumpAndSettle();
      await tester.tap(newCheck);
      await tester.pumpAndSettle();
      await expectNoRecovery('New Check');
    });

    testWidgets('SND-01 pasting a sender with an embedded line break is not '
        'silently altered and starts no sender run', (
      WidgetTester tester,
    ) async {
      const String pasted = 'lo\ncal@example.com';
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (
            MethodCall call,
          ) async {
            switch (call.method) {
              case 'Clipboard.hasStrings':
                return <String, Object?>{'value': true};
              case 'Clipboard.getData':
                return <String, Object?>{'text': pasted};
              default:
                return null;
            }
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, null),
      );

      final _PendingService service = _PendingService();
      await tester.pumpWidget(
        SigouraApp(
          preferencesStore: _acceptedStore(),
          analysisService: service,
        ),
      );
      await tester.pumpAndSettle();

      // Both the selection-toolbar Paste and the keyboard Paste intent.
      final Finder senderEditable = find.descendant(
        of: find.byKey(MainInputScreen.senderFieldKey),
        matching: find.byType(EditableText),
      );
      await tester.tap(find.byKey(MainInputScreen.senderFieldKey));
      await tester.pump();
      await tester
          .state<EditableTextState>(senderEditable)
          .pasteText(SelectionChangedCause.toolbar);
      await tester.pumpAndSettle();
      expect(_fieldText(tester, MainInputScreen.senderFieldKey), pasted);

      tester
          .widget<TextField>(find.byKey(MainInputScreen.senderFieldKey))
          .controller!
          .clear();
      await tester.pump();
      await _undoRedo(
        tester,
        MainInputScreen.senderFieldKey,
        const PasteTextIntent(_kb),
      );
      await tester.pumpAndSettle();
      expect(_fieldText(tester, MainInputScreen.senderFieldKey), pasted);

      await _tapCheck(tester);
      await tester.pumpAndSettle();
      expect(service.runs.where((r) => r.request.source == 'sender'), isEmpty);
      final AnalysisResultScreen result = tester.widget<AnalysisResultScreen>(
        find.byType(AnalysisResultScreen),
      );
      expect(result.result.riskLevel, RiskLevel.caution);
      expect(ruleIdsOf(result.result), contains('SENDER_UNREADABLE'));
    });

    testWidgets('AC-SND-09 Cancel discards the whole check, shows no result '
        'and ignores stale completions (before and after HIGH_RISK)', (
      WidgetTester tester,
    ) async {
      final _PendingService service = _PendingService();
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: SigouraApp(
            preferencesStore: _acceptedStore(),
            analysisService: service,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Case 1: cancel before any run completes.
      await _enterBoth(tester);
      await _tapCheck(tester);
      expect(service.runs, hasLength(2));
      await tester.tap(find.byKey(AnalysisProgressScreen.cancelButtonKey));
      await tester.pumpAndSettle();
      expect(service.runs.every((r) => r.token!.isCancelled), isTrue);
      expect(find.byType(MainInputScreen), findsOneWidget);
      expect(_fieldText(tester, MainInputScreen.inputFieldKey), isEmpty);
      expect(_fieldText(tester, MainInputScreen.senderFieldKey), isEmpty);
      service.completeAll(
        (_) => syntheticResult(
          riskLevel: RiskLevel.highRisk,
          items: <EvidenceItem>[
            evidence(
              'URL_BANK_LOOKALIKE_DOMAIN',
              severity: EvidenceSeverity.high,
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AnalysisResultScreen), findsNothing);

      // Case 2: cancel after the sender run already returned HIGH_RISK
      // evidence while the message run is still pending.
      await _enterBoth(tester);
      await _tapCheck(tester);
      expect(service.runs, hasLength(4));
      service.runs
          .sublist(2)
          .firstWhere((r) => r.request.source == 'sender')
          .completer
          .complete(
            syntheticResult(
              riskLevel: RiskLevel.highRisk,
              items: <EvidenceItem>[
                evidence(
                  'URL_BANK_LOOKALIKE_DOMAIN',
                  severity: EvidenceSeverity.high,
                ),
              ],
            ),
          );
      await tester.pump();
      expect(find.byType(AnalysisProgressScreen), findsOneWidget);
      await tester.tap(find.byKey(AnalysisProgressScreen.cancelButtonKey));
      await tester.pumpAndSettle();
      service.completeAll(_fakeRun);
      await tester.pumpAndSettle();
      expect(find.byType(AnalysisResultScreen), findsNothing);
      expect(find.byType(MainInputScreen), findsOneWidget);
      expect(_fieldText(tester, MainInputScreen.senderFieldKey), isEmpty);
    });

    testWidgets('session invalidation (the Decline / privacy-lifecycle path) '
        'clears both fields; a declined session restarts with empty fields', (
      WidgetTester tester,
    ) async {
      final PrivacySessionController sessionController =
          PrivacySessionController();
      await tester.pumpWidget(
        SigouraApp(
          preferencesStore: _acceptedStore(),
          analysisService: _PendingService(),
          sessionController: sessionController,
        ),
      );
      await tester.pumpAndSettle();
      await _enterBoth(tester);

      // Decline and system Back on the gate call invalidateSession().
      sessionController.invalidateSession();
      await tester.pumpAndSettle();
      expect(_fieldText(tester, MainInputScreen.inputFieldKey), isEmpty);
      expect(_fieldText(tester, MainInputScreen.senderFieldKey), isEmpty);
      expect(_renderedText(tester).contains(_canaryDomain), isFalse);

      // Full Decline -> Return -> Accept flow starts a fresh, empty S2.
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final InMemoryPreferencesStore store = InMemoryPreferencesStore(
        initialValues: <String, Object?>{kPrefSelectedLocale: 'en'},
      );
      await tester.pumpWidget(
        SigouraApp(
          key: UniqueKey(),
          preferencesStore: store,
          analysisService: _PendingService(),
        ),
      );
      await tester.pumpAndSettle();
      final Finder decline = find.byKey(DisclaimerScreen.declineButtonKey);
      await tester.ensureVisible(decline);
      await tester.pumpAndSettle();
      await tester.tap(decline);
      await tester.pumpAndSettle();
      expect(find.byType(DisclaimerDeclinedScreen), findsOneWidget);
      await tester.tap(find.byKey(DisclaimerDeclinedScreen.returnButtonKey));
      await tester.pumpAndSettle();
      final Finder accept = find.byKey(DisclaimerScreen.acceptButtonKey);
      await tester.ensureVisible(accept);
      await tester.pumpAndSettle();
      await tester.tap(accept);
      await tester.pumpAndSettle();
      debugDefaultTargetPlatformOverride = null;
      expect(find.byType(MainInputScreen), findsOneWidget);
      expect(_fieldText(tester, MainInputScreen.inputFieldKey), isEmpty);
      expect(_fieldText(tester, MainInputScreen.senderFieldKey), isEmpty);
    });

    test(
      'real engine: sender canaries never reach the result wire map',
      () async {
        final BoundedEngineAnalysisService svc = productionService();
        final VerifiedEngineSession s = await svc.initialize();
        for (final String sender in <String>[
          _canarySender,
          '"Eurobank" <$_canaryLocal@$_canaryDomain>',
          '$_canaryLocal@eur0bank.gr',
          '"$_canaryDisplay" <$_canaryLocal@nbg.gr>',
        ]) {
          final CheckOutcome o = await runCheck(
            service: svc,
            session: s,
            message: 'Synthetic message $_canaryDisplay',
            sender: sender,
            cancellationToken: AnalysisCancellationToken(),
            referenceTimeUtc: kSenderTestReferenceUtc,
          );
          final String wire = jsonEncode(o.result.toWireMap());
          for (final String canary in _canaries) {
            expect(wire.contains(canary), isFalse, reason: '$sender / $canary');
          }
        }
      },
    );
  });

  group('AC-SND-11 copy and accessibility', () {
    late VerifiedOrganizationDirectory directory;

    setUpAll(() {
      directory = VerifiedOrganizationDirectory.fromVerifiedRegistry(
        realPslAndRegistry().registry,
      );
    });

    const List<String> prohibitedEn = <String>[
      'is safe',
      'is genuine',
      'is legitimate',
      'is authentic',
      'verified sender',
      'authenticated',
      'trusted sender',
      'official sender',
      'safe to',
      'link in your message',
      'the link',
      'this link',
    ];
    const List<String> prohibitedEl = <String>[
      'είναι ασφαλ',
      'είναι γνήσι',
      'είναι αυθεντικ',
      'επαληθευμένος αποστολέας',
      'πιστοποιημένος',
      'ο σύνδεσμος',
      'τον σύνδεσμο',
    ];

    for (final String localeCode in <String>['en', 'el']) {
      test('every sender key localizes ($localeCode) with and without a '
          'verified organization, with no prohibited claims and no link '
          'wording', () {
        final AppLocalizations l10n = lookupAppLocalizations(
          Locale(localeCode),
        );
        for (final String key in kSenderLocalizationKeys) {
          for (final Map<String, String> params in <Map<String, String>>[
            const <String, String>{},
            const <String, String>{'organization': 'Eurobank'},
            const <String, String>{'organization': 'Not A Registry Name'},
          ]) {
            final String text = localizeEvidenceItem(
              item: evidence(
                key.toUpperCase(),
                localizationKey: key,
                params: params,
              ),
              l10n: l10n,
              localeCode: localeCode,
              verifiedOrgDirectory: directory,
            );
            expect(text.trim(), isNotEmpty, reason: key);
            expect(text.contains(key), isFalse, reason: key);
            expect(text.contains('Not A Registry Name'), isFalse);
            expect(text.contains('{organization}'), isFalse);
            // The approved, negated incomplete-check sentence (UI spec 5.5)
            // is not an affirmative claim.
            final String lower = text.toLowerCase().replaceAll(
              'do not assume the sender is safe',
              '',
            );
            for (final String p
                in localeCode == 'en' ? prohibitedEn : prohibitedEl) {
              expect(lower.contains(p), isFalse, reason: '$key: "$p"');
            }
            expect(
              lower.contains(localeCode == 'en' ? 'link' : 'σύνδεσμ'),
              isFalse,
              reason: '$key must describe the sender domain, not a link',
            );
          }
        }
        // Unlisted is stated not to mean fraud.
        final String unlisted = localizeEvidenceItem(
          item: evidence('SENDER_UNLISTED', localizationKey: 'senderUnlisted'),
          l10n: l10n,
          localeCode: localeCode,
          verifiedOrgDirectory: directory,
        );
        expect(
          unlisted,
          contains(localeCode == 'en' ? 'does not mean fraud' : 'δεν σημαίνει'),
        );
      });
    }

    Future<void> pumpResult(
      WidgetTester tester, {
      required String locale,
      required double scale,
      required String sender,
      required AnalysisResult Function(AnalysisRequest r) respond,
      String message = '',
    }) async {
      final _PendingService service = _PendingService();
      await tester.pumpWidget(
        MediaQuery(
          key: UniqueKey(),
          data: MediaQueryData(
            size: const Size(360, 640),
            textScaler: TextScaler.linear(scale),
            disableAnimations: true,
          ),
          child: SigouraApp(
            preferencesStore: _acceptedStore(locale: locale),
            analysisService: service,
          ),
        ),
      );
      await tester.pumpAndSettle();
      if (message.isNotEmpty) {
        await tester.enterText(
          find.byKey(MainInputScreen.inputFieldKey),
          message,
        );
      }
      await tester.enterText(
        find.byKey(MainInputScreen.senderFieldKey),
        sender,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'S2 at ${scale}x');
      await _tapCheck(tester);
      service.completeAll(respond);
      await tester.pumpAndSettle();
      expect(find.byType(AnalysisResultScreen), findsOneWidget);
    }

    AnalysisResult highLookAlike(AnalysisRequest r) => syntheticResult(
      riskLevel: RiskLevel.highRisk,
      items: <EvidenceItem>[
        evidence(
          'URL_BANK_LOOKALIKE_DOMAIN',
          severity: EvidenceSeverity.high,
          localizationKey: 'urlBankLookalikeDomain',
          params: const <String, String>{'organization': 'Eurobank'},
        ),
      ],
    );

    AnalysisResult timedOut(AnalysisRequest r) =>
        syntheticResult(timedOut: true, isPartialAnalysis: true);

    AnalysisResult partialSender(AnalysisRequest r) => r.source == 'sender'
        ? syntheticResult(isPartialAnalysis: true)
        : _fakeRun(r);

    AnalysisResult partialMessage(AnalysisRequest r) => r.source == 'sender'
        ? _fakeRun(r)
        : syntheticResult(
            riskLevel: RiskLevel.caution,
            isPartialAnalysis: true,
          );

    String emptyHeuristic(WidgetTester tester) {
      final Finder section = find.byKey(
        AnalysisResultScreen.heuristicSectionKey,
      );
      expect(section, findsOneWidget);
      return find
          .descendant(of: section, matching: find.byType(Text))
          .evaluate()
          .map((Element e) => (e.widget as Text).data ?? '')
          .join('\n');
    }

    for (final String locale in <String>['en', 'el']) {
      testWidgets('incomplete sender part never uses partial-message empty '
          'state copy; message parts keep it ($locale)', (
        WidgetTester tester,
      ) async {
        final AppLocalizations l10n = lookupAppLocalizations(Locale(locale));
        Future<String> run(
          String sender,
          AnalysisResult Function(AnalysisRequest) respond, {
          String message = '',
        }) async {
          await pumpResult(
            tester,
            locale: locale,
            scale: 1.0,
            sender: sender,
            message: message,
            respond: respond,
          );
          return emptyHeuristic(tester);
        }

        final String overLimit = '${'a' * 65}@example.com';

        // Sender-only over-limit: sender-incomplete wording, CAUTION.
        String text = await run(overLimit, _fakeRun);
        expect(text, contains(l10n.evSenderCheckIncomplete));
        expect(text, isNot(contains(l10n.emptyHeuristicPartial)));
        expect(
          tester
              .widget<AnalysisResultScreen>(find.byType(AnalysisResultScreen))
              .result
              .riskLevel,
          RiskLevel.caution,
        );

        // Combined: complete message, incomplete sender.
        text = await run(overLimit, _fakeRun, message: 'Synthetic body');
        expect(text, contains(l10n.evSenderCheckIncomplete));
        expect(text, isNot(contains(l10n.emptyHeuristicPartial)));
        text = await run(
          'a@example.com',
          partialSender,
          message: 'Synthetic body',
        );
        expect(text, contains(l10n.evSenderCheckIncomplete));

        // Combined with a partial message keeps the message-portion wording.
        text = await run(
          'a@example.com',
          partialMessage,
          message: 'Synthetic body',
        );
        expect(text, contains(l10n.emptyHeuristicPartial));
      });
    }

    testWidgets('sender-only results contain no message or link wording and '
        'no overflow at 100%-250% on 360x640 in Greek and English', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      for (final String locale in <String>['en', 'el']) {
        for (final double scale in <double>[1.0, 2.5]) {
          for (final ({
                String sender,
                AnalysisResult Function(AnalysisRequest) run,
              })
              c
              in <
                ({String sender, AnalysisResult Function(AnalysisRequest) run})
              >[
                (sender: 'a@eurobnak.gr', run: highLookAlike),
                (sender: 'Eurobank <a@example.com>', run: _fakeRun),
                (sender: 'a@example.com', run: timedOut),
                (sender: 'not an address', run: _fakeRun),
                // Over-limit (no sender run) and a partial sender run are
                // incomplete without a timeout or internal error.
                (sender: '${'a' * 65}@example.com', run: _fakeRun),
                (sender: 'a@example.com', run: partialSender),
              ]) {
            await pumpResult(
              tester,
              locale: locale,
              scale: scale,
              sender: c.sender,
              respond: c.run,
            );
            expect(
              tester.takeException(),
              isNull,
              reason: 'S4 overflow ${c.sender} at ${scale}x ($locale)',
            );
            final String body = _renderedText(tester).toLowerCase();
            // Phrases that would state or imply that a message or a link was
            // entered. Generic advice about links in an email (for example
            // "do not tap any links") is not a presence claim.
            final List<String> banned = locale == 'en'
                ? <String>[
                    'the message',
                    'this message',
                    'your message',
                    'in the text',
                    'the link',
                    'this link',
                    'link in your',
                    'link in the message',
                    'links in the message',
                    'website name in',
                  ]
                : <String>[
                    'το μήνυμα',
                    'του μηνύματος',
                    'στο μήνυμα',
                    'αυτό το μήνυμα',
                    'ο σύνδεσμος',
                    'τον σύνδεσμο',
                    'στον σύνδεσμο',
                    'του συνδέσμου',
                  ];
            for (final String word in banned) {
              expect(
                body.contains(word),
                isFalse,
                reason:
                    'sender-only S4 (${c.sender}, $locale) contains "$word": '
                    '${body.split('\n').where((String l) => l.contains(word)).toSet().join(' | ')}',
              );
            }
          }
        }
      }
    });

    testWidgets('sender-only and combined results meet tap-target, label and '
        'contrast guidelines; incomplete parts are named separately', (
      WidgetTester tester,
    ) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      await pumpResult(
        tester,
        locale: 'en',
        scale: 1.0,
        sender: 'a@example.com',
        respond: timedOut,
      );
      expect(
        find.byKey(AnalysisResultScreen.senderIncompleteCalloutKey),
        findsOneWidget,
      );
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));

      // Combined: message incomplete, sender complete.
      await pumpResult(
        tester,
        locale: 'en',
        scale: 1.0,
        sender: 'a@example.com',
        message: 'Synthetic body',
        respond: (AnalysisRequest r) =>
            r.source == 'manual' ? timedOut(r) : _fakeRun(r),
      );
      expect(
        find.byKey(AnalysisResultScreen.incompleteCalloutKey),
        findsOneWidget,
      );
      expect(
        find.byKey(AnalysisResultScreen.senderIncompleteCalloutKey),
        findsNothing,
      );
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      handle.dispose();
    });
  });
}
