// D-01 clipboard permission delay, the two
// destination-specific paste controls, stale-completion protection and the
// compact S2 layout. Synthetic data only.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sigoura_app/core/app_preferences.dart';
import 'package:sigoura_app/core/clipboard_service.dart';
import 'package:sigoura_app/core/engine_session.dart';
import 'package:sigoura_app/core/privacy_lifecycle.dart';
import 'package:sigoura_app/core/sender/sender_address_parser.dart';
import 'package:sigoura_app/features/analyze/analysis_progress_screen.dart';
import 'package:sigoura_app/features/analyze/main_input_screen.dart';
import 'package:sigoura_app/main.dart';
import 'package:sigoura_engine/sigoura_engine.dart';

import 'real_font_layout_support.dart';
import 'sender_test_support.dart';

/// Clipboard reads complete only when the test says so.
class _PendingClipboard implements ClipboardReader {
  final List<Completer<String?>> reads = <Completer<String?>>[];

  @override
  Future<String?> readPlainText() {
    final Completer<String?> c = Completer<String?>();
    reads.add(c);
    return c.future;
  }
}

/// Fake service whose analysis never completes (S3 stays visible).
class _IdleService implements AnalysisExecutionService {
  @override
  Future<VerifiedEngineSession> initialize() async => readyFakeSession();

  @override
  Future<AnalysisResult> analyzeBounded(
    AnalysisRequest request, {
    required VerifiedEngineSession session,
    AnalysisCancellationToken? cancellationToken,
  }) => Completer<AnalysisResult>().future;
}

InMemoryPreferencesStore _store({String locale = 'en'}) =>
    InMemoryPreferencesStore(
      initialValues: <String, Object?>{
        kPrefDisclaimerAccepted: true,
        kPrefDisclaimerAcceptedVersion: kCurrentDisclaimerVersion,
        kPrefSelectedLocale: locale,
      },
    );

const Key _msgKey = MainInputScreen.inputFieldKey;
const Key _sndKey = MainInputScreen.senderFieldKey;
const Key _pasteMsg = MainInputScreen.pasteMessageButtonKey;
const Key _pasteSnd = MainInputScreen.pasteSenderButtonKey;

String _text(WidgetTester tester, Key key) =>
    tester.widget<TextField>(find.byKey(key)).controller!.text;

Future<void> _pumpApp(
  WidgetTester tester,
  ClipboardReader clipboard, {
  PrivacySessionController? session,
  String locale = 'en',
}) async {
  await tester.pumpWidget(
    SigouraApp(
      preferencesStore: _store(locale: locale),
      clipboardReader: clipboard,
      sessionController: session,
      analysisService: _IdleService(),
    ),
  );
  await tester.pumpAndSettle();
}

bool _hasFocus(WidgetTester tester, Key key) =>
    tester.widget<TextField>(find.byKey(key)).focusNode!.hasFocus;

Future<void> _tap(WidgetTester tester, Key key) async {
  await tester.ensureVisible(find.byKey(key));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(key));
  await tester.pump();
}

void main() {
  group('D-01 PlatformClipboardReader', () {
    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    void mockGetData(Future<Object?> Function() respond) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (
            MethodCall call,
          ) async {
            if (call.method == 'Clipboard.getData') {
              return respond();
            }
            return null;
          });
    }

    testWidgets('waits for a permission answer given long after the previous '
        '2 s timeout and returns the text', (WidgetTester tester) async {
      final Completer<Object?> userAnswer = Completer<Object?>();
      mockGetData(() => userAnswer.future);

      String? result = 'unset';
      bool done = false;
      unawaited(
        const PlatformClipboardReader().readPlainText().then((String? t) {
          result = t;
          done = true;
        }),
      );
      // The user takes 8 s to tap "Allow Paste": still pending, not "empty".
      await tester.pump(const Duration(seconds: 8));
      expect(done, isFalse);

      userAnswer.complete(<String, Object?>{'text': 'Synthetic delayed text'});
      await tester.pump();
      expect(done, isTrue);
      expect(result, 'Synthetic delayed text');
    });

    testWidgets('immediate success, empty, denied and failed reads', (
      WidgetTester tester,
    ) async {
      mockGetData(() async => <String, Object?>{'text': 'Immediate'});
      expect(
        await const PlatformClipboardReader().readPlainText(),
        'Immediate',
      );

      mockGetData(() async => null);
      expect(await const PlatformClipboardReader().readPlainText(), isNull);

      mockGetData(
        () async => throw PlatformException(code: 'denied', message: 'x'),
      );
      expect(await const PlatformClipboardReader().readPlainText(), isNull);
    });
  });

  group('S2 destination-specific paste controls', () {
    testWidgets('two labelled controls in EL and EN, each next to its field', (
      WidgetTester tester,
    ) async {
      await _pumpApp(tester, _PendingClipboard(), locale: 'el');
      expect(find.text('Επικόλληση μηνύματος'), findsOneWidget);
      expect(find.text('Επικόλληση αποστολέα'), findsOneWidget);
      expect(find.byKey(MainInputScreen.clearButtonKey), findsOneWidget);
      expect(find.byKey(MainInputScreen.checkButtonKey), findsOneWidget);

      await tester.tap(find.text('EN'));
      await tester.pumpAndSettle();
      expect(find.text('Paste message'), findsOneWidget);
      expect(find.text('Paste sender'), findsOneWidget);

      // Order: message paste -> message field -> sender paste -> sender field
      // -> Clear/Check.
      double top(Key k) => tester.getTopLeft(find.byKey(k)).dy;
      expect(top(_pasteMsg), lessThan(top(_msgKey)));
      expect(top(_msgKey), lessThan(top(_pasteSnd)));
      expect(top(_pasteSnd), lessThan(top(_sndKey)));
      expect(top(_sndKey), lessThan(top(MainInputScreen.checkButtonKey)));
    });

    testWidgets('immediate paste fills only its destination, independent of '
        'focus, with whole-field raw replacement', (WidgetTester tester) async {
      final _PendingClipboard clip = _PendingClipboard();
      await _pumpApp(tester, clip);

      await tester.enterText(find.byKey(_msgKey), 'Old message');
      await tester.enterText(find.byKey(_sndKey), 'old@example.com');
      // Focus is in the sender field; Paste message still targets the message.
      // The field is scrolled into view first so the tap reaches it.
      await _tap(tester, _sndKey);
      expect(_hasFocus(tester, _sndKey), isTrue);
      expect(_hasFocus(tester, _msgKey), isFalse);

      await _tap(tester, _pasteMsg);
      clip.reads.single.complete('  New raw message\n  line 2  ');
      await tester.pumpAndSettle();
      expect(_text(tester, _msgKey), '  New raw message\n  line 2  ');
      expect(_text(tester, _sndKey), 'old@example.com');

      // Focus in the message field; Paste sender targets only the sender.
      await _tap(tester, _msgKey);
      expect(_hasFocus(tester, _msgKey), isTrue);
      expect(_hasFocus(tester, _sndKey), isFalse);
      await _tap(tester, _pasteSnd);
      clip.reads.last.complete('Name <new@example.com>');
      await tester.pumpAndSettle();
      expect(_text(tester, _sndKey), 'Name <new@example.com>');
      expect(_text(tester, _msgKey), '  New raw message\n  line 2  ');
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets(
      'delayed completion after a long permission wait still pastes',
      (WidgetTester tester) async {
        final _PendingClipboard clip = _PendingClipboard();
        await _pumpApp(tester, clip);

        await _tap(tester, _pasteSnd);
        await tester.pump(const Duration(seconds: 10));
        // While pending the screen stays usable: Clear is enabled.
        expect(
          tester
              .widget<OutlinedButton>(
                find.byKey(MainInputScreen.clearButtonKey),
              )
              .onPressed,
          isNotNull,
        );
        expect(find.byKey(MainInputScreen.clipboardNoticeKey), findsNothing);

        clip.reads.single.complete('late@example.com');
        await tester.pumpAndSettle();
        expect(_text(tester, _sndKey), 'late@example.com');
        expect(_text(tester, _msgKey), isEmpty);
      },
    );

    testWidgets('empty, whitespace or unavailable clipboard shows the notice '
        'under the destination and changes nothing', (
      WidgetTester tester,
    ) async {
      final _PendingClipboard clip = _PendingClipboard();
      await _pumpApp(tester, clip);
      await tester.enterText(find.byKey(_msgKey), 'Keep me');
      await tester.enterText(find.byKey(_sndKey), 'keep@example.com');

      for (final String? value in <String?>[null, '', ' \n ']) {
        await _tap(tester, _pasteSnd);
        clip.reads.last.complete(value);
        await tester.pumpAndSettle();
        expect(find.byKey(MainInputScreen.clipboardNoticeKey), findsOneWidget);
        expect(_text(tester, _msgKey), 'Keep me');
        expect(_text(tester, _sndKey), 'keep@example.com');
        // The notice sits below the sender field, not the message field.
        expect(
          tester.getTopLeft(find.byKey(MainInputScreen.clipboardNoticeKey)).dy,
          greaterThan(tester.getTopLeft(find.byKey(_sndKey)).dy),
        );
      }
    });

    testWidgets('late completion after Clear, session invalidation or Check '
        'never refills the editors', (WidgetTester tester) async {
      final _PendingClipboard clip = _PendingClipboard();
      final PrivacySessionController session = PrivacySessionController();
      await _pumpApp(tester, clip, session: session);

      // After Clear.
      await tester.enterText(find.byKey(_msgKey), 'Before clear');
      await _tap(tester, _pasteMsg);
      await _tap(tester, MainInputScreen.clearButtonKey);
      clip.reads[0].complete('STALE-1');
      await tester.pumpAndSettle();
      expect(_text(tester, _msgKey), isEmpty);
      expect(_text(tester, _sndKey), isEmpty);

      // After an external session invalidation.
      await _tap(tester, _pasteSnd);
      session.invalidateSession();
      await tester.pump();
      clip.reads[1].complete('stale2@example.com');
      await tester.pumpAndSettle();
      expect(_text(tester, _sndKey), isEmpty);
      expect(find.byKey(MainInputScreen.clipboardNoticeKey), findsNothing);

      // After Check (S2 disposed): no exception, no restored content.
      await tester.enterText(find.byKey(_msgKey), 'Submitted message');
      await _tap(tester, _pasteSnd);
      await _tap(tester, MainInputScreen.checkButtonKey);
      expect(find.byType(AnalysisProgressScreen), findsOneWidget);
      clip.reads[2].complete('stale3@example.com');
      await tester.pump();
      await tester.tap(find.byKey(AnalysisProgressScreen.cancelButtonKey));
      await tester.pumpAndSettle();
      expect(_text(tester, _msgKey), isEmpty);
      expect(_text(tester, _sndKey), isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('overlapping requests: only the newest applies, and newer '
        'user input is never overwritten', (WidgetTester tester) async {
      final _PendingClipboard clip = _PendingClipboard();
      await _pumpApp(tester, clip);

      // Two overlapping requests: the older one is superseded.
      await _tap(tester, _pasteMsg);
      await _tap(tester, _pasteSnd);
      clip.reads[0].complete('OLDER-MESSAGE');
      await tester.pumpAndSettle();
      expect(_text(tester, _msgKey), isEmpty);
      clip.reads[1].complete('newer@example.com');
      await tester.pumpAndSettle();
      expect(_text(tester, _sndKey), 'newer@example.com');
      expect(_text(tester, _msgKey), isEmpty);

      // User types into the destination while the read is pending.
      await _tap(tester, _pasteMsg);
      await tester.enterText(find.byKey(_msgKey), 'Typed meanwhile');
      clip.reads[2].complete('LATE-CLIPBOARD');
      await tester.pumpAndSettle();
      expect(_text(tester, _msgKey), 'Typed meanwhile');
      expect(find.byKey(MainInputScreen.clipboardNoticeKey), findsNothing);

      // Typing in the other field does not cancel a pending paste.
      await _tap(tester, _pasteMsg);
      await tester.enterText(find.byKey(_sndKey), 'other@example.com');
      clip.reads[3].complete('Applied message');
      await tester.pumpAndSettle();
      expect(_text(tester, _msgKey), 'Applied message');
      expect(_text(tester, _sndKey), 'other@example.com');
    });

    // Regression: an edit that is later undone by
    // hand (field back to its original text) must still invalidate the
    // pending paste. Selection-only changes and edits to the other field must
    // not.
    for (final PasteDestination destination in PasteDestination.values) {
      final bool isMsg = destination == PasteDestination.message;
      final Key target = isMsg ? _msgKey : _sndKey;
      final Key other = isMsg ? _sndKey : _msgKey;
      final Key paste = isMsg ? _pasteMsg : _pasteSnd;

      testWidgets('${destination.name}: edit then delete back to the original '
          'text discards the pending paste', (WidgetTester tester) async {
        final _PendingClipboard clip = _PendingClipboard();
        await _pumpApp(tester, clip);
        await tester.enterText(find.byKey(other), 'Other field keeps');

        // Exact reproduction: empty editor, draft typed, draft deleted.
        await _tap(tester, paste);
        await tester.enterText(find.byKey(target), 'Synthetic draft');
        await tester.enterText(find.byKey(target), '');
        clip.reads[0].complete('STALE-CLIPBOARD');
        await tester.pumpAndSettle();
        expect(_text(tester, target), isEmpty);
        expect(_text(tester, other), 'Other field keeps');

        // A stale empty result shows no obsolete notice either.
        await _tap(tester, paste);
        await tester.enterText(find.byKey(target), 'x');
        await tester.enterText(find.byKey(target), '');
        clip.reads[1].complete('   ');
        await tester.pumpAndSettle();
        expect(find.byKey(MainInputScreen.clipboardNoticeKey), findsNothing);

        // A newer request after an invalidated one still applies.
        await _tap(tester, paste);
        clip.reads[2].complete('Fresh synthetic value');
        await tester.pumpAndSettle();
        expect(_text(tester, target), 'Fresh synthetic value');
        expect(_text(tester, other), 'Other field keeps');
      });

      testWidgets('${destination.name}: selection-only changes and edits to '
          'the other field keep the paste valid', (WidgetTester tester) async {
        final _PendingClipboard clip = _PendingClipboard();
        await _pumpApp(tester, clip);
        await tester.enterText(find.byKey(target), 'Original text');

        await _tap(tester, paste);
        final TextEditingController controller = tester
            .widget<TextField>(find.byKey(target))
            .controller!;
        controller.selection = const TextSelection.collapsed(offset: 2);
        controller.selection = const TextSelection(
          baseOffset: 0,
          extentOffset: 8,
        );
        await tester.enterText(find.byKey(other), 'Other edited');
        await tester.pump();
        clip.reads.single.complete('Replaced synthetic value');
        await tester.pumpAndSettle();
        expect(_text(tester, target), 'Replaced synthetic value');
        expect(_text(tester, other), 'Other edited');
      });
    }

    testWidgets('sender paste keeps a line break visible for the parser to '
        'reject, and malformed input is not normalized', (
      WidgetTester tester,
    ) async {
      final _PendingClipboard clip = _PendingClipboard();
      await _pumpApp(tester, clip);
      final ({PublicSuffixList psl, TrustedDomainRegistry registry}) assets =
          realPslAndRegistry();

      for (final String raw in <String>[
        'lo\ncal@example.com',
        'user@exa\nmple.com',
        'Name <user@@example.com>',
      ]) {
        await _tap(tester, _pasteSnd);
        clip.reads.last.complete(raw);
        await tester.pumpAndSettle();
        expect(_text(tester, _sndKey), raw);
        expect(
          SenderAddressParser.parse(
            _text(tester, _sndKey),
            psl: assets.psl,
          ).status,
          SenderParseStatus.unsupported,
        );
      }
    });

    testWidgets('a pasted value can be undone and redone with the standard '
        'editor history', (WidgetTester tester) async {
      final _PendingClipboard clip = _PendingClipboard();
      await _pumpApp(tester, clip);
      await tester.tap(find.byKey(_msgKey));
      await tester.enterText(find.byKey(_msgKey), 'Typed first');
      await tester.pump(const Duration(milliseconds: 600));

      await _tap(tester, _pasteMsg);
      clip.reads.single.complete('Pasted second');
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 600));
      expect(_text(tester, _msgKey), 'Pasted second');

      await tester.tap(find.byKey(_msgKey));
      await tester.pump();
      final BuildContext editor = tester.element(
        find
            .descendant(
              of: find.byKey(_msgKey),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      Actions.invoke(
        editor,
        const UndoTextIntent(SelectionChangedCause.keyboard),
      );
      await tester.pump();
      expect(_text(tester, _msgKey), 'Typed first');
      Actions.invoke(
        editor,
        const RedoTextIntent(SelectionChangedCause.keyboard),
      );
      await tester.pump();
      expect(_text(tester, _msgKey), 'Pasted second');
    });
  });

  group('Compact S2 layout', () {
    testWidgets('iPhone 14 Pro Max portrait at 100%: both fields, both paste '
        'controls, Clear and Check visible without scrolling', (
      WidgetTester tester,
    ) async {
      // 430 x 932 pt minus the 59 pt top and 34 pt bottom safe areas.
      tester.view.physicalSize = const Size(430, 932);
      tester.view.devicePixelRatio = 1.0;
      tester.view.padding = const FakeViewPadding(top: 59, bottom: 34);
      addTearDown(tester.view.reset);
      // Measured with a real font: the one-em test glyphs roughly double
      // text width and no longer represent the fold once the safe-copy
      // warning is shown (real_font_layout_support.dart).
      await loadRealTestFont();

      for (final String locale in <String>['el', 'en']) {
        await pumpS2WithRealFont(tester, locale: locale);
        for (final Key key in const <Key>[
          MainInputScreen.safeCopyWarningKey,
          _pasteMsg,
          _msgKey,
          _pasteSnd,
          _sndKey,
          MainInputScreen.clearButtonKey,
          MainInputScreen.checkButtonKey,
        ]) {
          final Rect r = tester.getRect(find.byKey(key));
          expect(
            r.bottom,
            lessThanOrEqualTo(932 - 34),
            reason: '$key below the fold ($locale)',
          );
          expect(r.top, greaterThanOrEqualTo(59), reason: '$key ($locale)');
        }
        expect(
          tester.getSize(find.byKey(MainInputScreen.checkButtonKey)).height,
          greaterThanOrEqualTo(56),
        );
        expect(
          tester.getSize(find.byKey(MainInputScreen.clearButtonKey)).height,
          greaterThanOrEqualTo(48),
        );
      }
    });

    testWidgets('paste controls meet tap-target, label and contrast '
        'guidelines and keep 48 dp at 100%-250% without overflow', (
      WidgetTester tester,
    ) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      await _pumpApp(tester, _PendingClipboard(), locale: 'el');
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      expect(
        tester.getSemantics(find.byKey(_pasteMsg)),
        matchesSemantics(
          label: 'Επικόλληση μηνύματος',
          isButton: true,
          hasTapAction: true,
          isEnabled: true,
          hasEnabledState: true,
          isFocusable: true,
          hasFocusAction: true,
        ),
      );
      handle.dispose();

      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      for (final double scale in const <double>[1.0, 1.5, 2.0, 2.5]) {
        for (final String locale in <String>['el', 'en']) {
          await tester.pumpWidget(
            MediaQuery(
              key: UniqueKey(),
              data: MediaQueryData(
                size: const Size(360, 640),
                textScaler: TextScaler.linear(scale),
              ),
              child: SigouraApp(
                preferencesStore: _store(locale: locale),
                clipboardReader: _PendingClipboard(),
                analysisService: _IdleService(),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '$scale $locale');
          for (final Key k in const <Key>[_pasteMsg, _pasteSnd]) {
            expect(
              tester.getSize(find.byKey(k)).height,
              greaterThanOrEqualTo(48),
            );
          }
          // Text scaling is passed through, never clamped.
          expect(
            MediaQuery.textScalerOf(
              tester.element(find.byKey(_pasteMsg)),
            ).scale(10),
            closeTo(10 * scale, 0.001),
          );
        }
      }
    });
  });
}
