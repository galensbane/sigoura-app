// The icon-only native iOS paste controls
// (`UIPasteControl` platform views) embedded in each field. The native view
// is simulated through the platform-view and per-view method channels; the
// device itself is covered by the physical-device check. Synthetic data only.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sigoura_app/core/app_preferences.dart';
import 'package:sigoura_app/core/clipboard_service.dart';
import 'package:sigoura_app/core/engine_session.dart';
import 'package:sigoura_app/features/analyze/main_input_screen.dart';
import 'package:sigoura_app/main.dart';
import 'package:sigoura_app/widgets/native_paste_control.dart';
import 'package:sigoura_engine/sigoura_engine.dart';

import 'sender_test_support.dart';

/// Records any app-initiated clipboard read; the native path must make none.
class _CountingClipboard implements ClipboardReader {
  int reads = 0;

  @override
  Future<String?> readPlainText() async {
    reads++;
    return 'must not be read';
  }
}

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

const Key _msgKey = MainInputScreen.inputFieldKey;
const Key _sndKey = MainInputScreen.senderFieldKey;
const Key _pasteMsg = MainInputScreen.pasteMessageButtonKey;
const Key _pasteSnd = MainInputScreen.pasteSenderButtonKey;

final TargetPlatformVariant _iOS = TargetPlatformVariant.only(
  TargetPlatform.iOS,
);

/// Fake native side: the newest view id and creation parameters per
/// destination.
class _NativeViews {
  final Map<String, int> idByDestination = <String, int>{};
  final Map<String, Map<Object?, Object?>> paramsByDestination =
      <String, Map<Object?, Object?>>{};

  void install() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform_views, (
          MethodCall call,
        ) async {
          if (call.method == 'create') {
            final Map<Object?, Object?> args =
                call.arguments as Map<Object?, Object?>;
            expect(args['viewType'], kNativePasteControlViewType);
            final Uint8List bytes = args['params']! as Uint8List;
            final Map<Object?, Object?> params =
                const StandardMessageCodec().decodeMessage(
                      ByteData.sublistView(bytes),
                    )
                    as Map<Object?, Object?>;
            final String destination = params['destination']! as String;
            idByDestination[destination] = args['id']! as int;
            paramsByDestination[destination] = params;
          }
          return null;
        });
  }

  void uninstall() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform_views, null);
  }

  /// Delivers a native channel call as if the system control sent it.
  Future<void> send(
    WidgetTester tester,
    String destination,
    String method, [
    Object? arguments,
  ]) async {
    final int id = idByDestination[destination]!;
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      '$kNativePasteControlChannelPrefix$id',
      const StandardMethodCodec().encodeMethodCall(
        MethodCall(method, arguments),
      ),
      (_) {},
    );
    await tester.pump();
  }

  int _nextRequestId = 1;

  /// The user's tap on the system control: native sends `pasteStarted` with a
  /// fresh request identifier, which is returned.
  Future<int> start(WidgetTester tester, String destination) async {
    final int requestId = _nextRequestId++;
    await send(tester, destination, 'pasteStarted', <String, Object?>{
      'requestId': requestId,
    });
    return requestId;
  }

  /// The asynchronous completion of request [requestId] carrying [text].
  Future<void> deliver(
    WidgetTester tester,
    String destination,
    int requestId,
    String? text,
  ) => send(tester, destination, 'pasted', <String, Object?>{
    'requestId': requestId,
    'text': text,
  });

  /// A full user tap on the system control that delivers [text].
  Future<void> paste(
    WidgetTester tester,
    String destination,
    String? text,
  ) async {
    final int requestId = await start(tester, destination);
    await deliver(tester, destination, requestId, text);
  }
}

String _text(WidgetTester tester, Key key) =>
    tester.widget<TextField>(find.byKey(key)).controller!.text;

Future<void> _pumpApp(
  WidgetTester tester, {
  required ClipboardReader clipboard,
  String locale = 'en',
}) async {
  await tester.pumpWidget(
    SigouraApp(
      key: UniqueKey(),
      preferencesStore: InMemoryPreferencesStore(
        initialValues: <String, Object?>{
          kPrefDisclaimerAccepted: true,
          kPrefDisclaimerAcceptedVersion: kCurrentDisclaimerVersion,
          kPrefSelectedLocale: locale,
        },
      ),
      clipboardReader: clipboard,
      analysisService: _IdleService(),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  late _NativeViews views;
  setUp(() {
    views = _NativeViews()..install();
  });
  tearDown(() => views.uninstall());

  testWidgets(
    'iOS: one 48 dp icon control inside each field, bottom-right of the '
    'message and trailing in the sender, named per destination in EL and EN',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(430, 932);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      for (final (String locale, List<String> expected)
          in <(String, List<String>)>[
            (
              'el',
              <String>[
                'Επικόλληση μηνύματος',
                'Επικολλά το περιεχόμενο του προχείρου στο πεδίο μηνύματος.',
                'Επικόλληση αποστολέα',
                'Επικολλά το περιεχόμενο του προχείρου στο πεδίο αποστολέα.',
              ],
            ),
            (
              'en',
              <String>[
                'Paste message',
                'Pastes the clipboard into the message field.',
                'Paste sender',
                'Pastes the clipboard into the sender field.',
              ],
            ),
          ]) {
        await _pumpApp(tester, clipboard: _CountingClipboard(), locale: locale);

        // No Flutter paste buttons; exactly one native control per field.
        expect(find.widgetWithText(OutlinedButton, expected[0]), findsNothing);
        expect(find.widgetWithText(OutlinedButton, expected[2]), findsNothing);
        expect(find.byType(NativePasteControl), findsNWidgets(2));
        expect(
          views.paramsByDestination['message']!['accessibilityLabel'],
          expected[0],
        );
        expect(
          views.paramsByDestination['message']!['accessibilityHint'],
          expected[1],
        );
        expect(
          views.paramsByDestination['sender']!['accessibilityLabel'],
          expected[2],
        );
        expect(
          views.paramsByDestination['sender']!['accessibilityHint'],
          expected[3],
        );

        for (final Key key in const <Key>[_pasteMsg, _pasteSnd]) {
          final Size size = tester.getSize(find.byKey(key));
          expect(size.width, greaterThanOrEqualTo(48), reason: '$key');
          expect(size.height, greaterThanOrEqualTo(48), reason: '$key');
        }

        final Rect msgField = tester.getRect(
          find.descendant(
            of: find.byKey(_msgKey),
            matching: find.byType(InputDecorator),
          ),
        );
        final Rect msgControl = tester.getRect(find.byKey(_pasteMsg));
        expect(msgField.contains(msgControl.topLeft), isTrue);
        expect(
          msgField.contains(msgControl.bottomRight - const Offset(1, 1)),
          isTrue,
        );
        expect(msgField.right - msgControl.right, lessThanOrEqualTo(8));
        expect(msgField.bottom - msgControl.bottom, lessThanOrEqualTo(8));

        final Rect sndEditor = tester.getRect(
          find.descendant(
            of: find.byKey(_sndKey),
            matching: find.byType(EditableText),
          ),
        );
        final Rect sndControl = tester.getRect(find.byKey(_pasteSnd));
        expect(sndControl.left, greaterThan(sndEditor.right));
        expect(sndControl.center.dy, closeTo(sndEditor.center.dy, 12));

        // Editable text never runs under the message control.
        final Rect msgEditor = tester.getRect(
          find.descendant(
            of: find.byKey(_msgKey),
            matching: find.byType(EditableText),
          ),
        );
        expect(msgEditor.right, lessThanOrEqualTo(msgControl.left));
      }
    },
    variant: _iOS,
  );

  testWidgets(
    'iOS: a tap on a native control replaces only its own field with the raw '
    'text and never triggers an app-initiated clipboard read',
    (WidgetTester tester) async {
      final _CountingClipboard clipboard = _CountingClipboard();
      await _pumpApp(tester, clipboard: clipboard);

      await tester.enterText(find.byKey(_sndKey), 'keep@example.invalid');
      await views.paste(tester, 'message', '  Line one\nLine two  ');
      expect(_text(tester, _msgKey), '  Line one\nLine two  ');
      expect(_text(tester, _sndKey), 'keep@example.invalid');

      await views.paste(tester, 'sender', 'Name <a@example.invalid>\n');
      expect(_text(tester, _sndKey), 'Name <a@example.invalid>\n');
      expect(_text(tester, _msgKey), '  Line one\nLine two  ');

      expect(clipboard.reads, 0);
    },
    variant: _iOS,
  );

  testWidgets(
    'iOS: empty, whitespace or non-text deliveries show the notice under that '
    'field and change nothing',
    (WidgetTester tester) async {
      await _pumpApp(tester, clipboard: _CountingClipboard());
      await tester.enterText(find.byKey(_msgKey), 'Typed');
      for (final String? delivered in <String?>[null, '', '   \n']) {
        await views.paste(tester, 'message', delivered);
        expect(_text(tester, _msgKey), 'Typed');
        expect(find.byKey(MainInputScreen.clipboardNoticeKey), findsOneWidget);
      }
    },
    variant: _iOS,
  );

  testWidgets(
    'iOS: a delivery after Clear, a user edit of the destination or a newer '
    'paste is discarded (stale-completion rule)',
    (WidgetTester tester) async {
      await _pumpApp(tester, clipboard: _CountingClipboard());

      // Clear between the tap and the delivery.
      await tester.enterText(find.byKey(_msgKey), 'Before clear');
      final int cleared = await views.start(tester, 'message');
      await tester.ensureVisible(find.byKey(MainInputScreen.clearButtonKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(MainInputScreen.clearButtonKey));
      await tester.pump();
      await views.deliver(tester, 'message', cleared, 'Late');
      expect(_text(tester, _msgKey), '');

      // The user edits the destination, then restores it.
      await tester.enterText(find.byKey(_msgKey), 'Original');
      final int edited = await views.start(tester, 'message');
      await tester.enterText(find.byKey(_msgKey), 'Original!');
      await tester.enterText(find.byKey(_msgKey), 'Original');
      await views.deliver(tester, 'message', edited, 'Late');
      expect(_text(tester, _msgKey), 'Original');

      // A newer paste into the other field supersedes the first.
      final int older = await views.start(tester, 'message');
      final int newer = await views.start(tester, 'sender');
      await views.deliver(tester, 'message', older, 'Old request');
      expect(_text(tester, _msgKey), 'Original');
      await views.deliver(tester, 'sender', newer, 'new@example.invalid');
      expect(_text(tester, _sndKey), 'new@example.invalid');

      // A delivery without a tap on this control changes nothing.
      await views.deliver(tester, 'message', 999, 'Unrequested');
      expect(_text(tester, _msgKey), 'Original');
    },
    variant: _iOS,
  );

  testWidgets(
    'iOS: overlapping native requests on one field: the older completion '
    'arriving after the newer request started is discarded and the newer '
    'completion is applied (request identity)',
    (WidgetTester tester) async {
      await _pumpApp(tester, clipboard: _CountingClipboard());
      await tester.enterText(find.byKey(_msgKey), 'Typed');

      final int first = await views.start(tester, 'message');
      final int second = await views.start(tester, 'message');
      await views.deliver(tester, 'message', first, 'Stale first');
      expect(_text(tester, _msgKey), 'Typed');
      expect(
        find.byKey(MainInputScreen.pastePendingNoticeKey),
        findsOneWidget,
        reason: 'the newer request must still be pending',
      );

      await views.deliver(tester, 'message', second, 'Fresh second');
      expect(_text(tester, _msgKey), 'Fresh second');
      expect(find.byKey(MainInputScreen.pastePendingNoticeKey), findsNothing);

      // A repeated delivery of either identifier is no longer accepted.
      await views.deliver(tester, 'message', first, 'Stale again');
      await views.deliver(tester, 'message', second, 'Replayed');
      expect(_text(tester, _msgKey), 'Fresh second');
    },
    variant: _iOS,
  );

  testWidgets(
    'iOS: Clear between two native requests on one field: the cleared '
    'request never restores text and the newer completion is applied',
    (WidgetTester tester) async {
      await _pumpApp(tester, clipboard: _CountingClipboard());
      await tester.enterText(find.byKey(_msgKey), 'Before clear');

      final int cleared = await views.start(tester, 'message');
      await tester.ensureVisible(find.byKey(MainInputScreen.clearButtonKey));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(MainInputScreen.clearButtonKey));
      await tester.pump();
      expect(_text(tester, _msgKey), '');

      final int newer = await views.start(tester, 'message');
      await views.deliver(tester, 'message', cleared, 'From cleared request');
      expect(_text(tester, _msgKey), '');
      expect(find.byKey(MainInputScreen.pastePendingNoticeKey), findsOneWidget);

      await views.deliver(tester, 'message', newer, 'After clear');
      expect(_text(tester, _msgKey), 'After clear');
    },
    variant: _iOS,
  );

  testWidgets(
    'iOS: native messages without a valid request identifier start nothing '
    'and change nothing',
    (WidgetTester tester) async {
      await _pumpApp(tester, clipboard: _CountingClipboard());
      await tester.enterText(find.byKey(_msgKey), 'Typed');

      // Start without an identifier: no pending request.
      await views.send(tester, 'message', 'pasteStarted');
      expect(find.byKey(MainInputScreen.pastePendingNoticeKey), findsNothing);

      final int valid = await views.start(tester, 'message');
      for (final Object? malformed in <Object?>[
        null,
        'Bare text',
        <String, Object?>{'text': 'No identifier'},
        <String, Object?>{'requestId': '$valid', 'text': 'String identifier'},
      ]) {
        await views.send(tester, 'message', 'pasted', malformed);
        expect(_text(tester, _msgKey), 'Typed', reason: '$malformed');
        expect(
          find.byKey(MainInputScreen.pastePendingNoticeKey),
          findsOneWidget,
          reason: '$malformed',
        );
      }
      // The same identifier delivered to the other field is not this request.
      await views.deliver(tester, 'sender', valid, 'Wrong field');
      expect(_text(tester, _sndKey), '');

      await views.deliver(tester, 'message', valid, 'Accepted');
      expect(_text(tester, _msgKey), 'Accepted');
    },
    variant: _iOS,
  );

  testWidgets(
    'iOS: a completion with the matching identifier but non-text payload is '
    'rejected without consuming the pending request',
    (WidgetTester tester) async {
      await _pumpApp(tester, clipboard: _CountingClipboard());
      await tester.enterText(find.byKey(_msgKey), 'Typed');

      final int requestId = await views.start(tester, 'message');
      await views.send(tester, 'message', 'pasted', <String, Object?>{
        'requestId': requestId,
        'text': 42,
      });
      expect(_text(tester, _msgKey), 'Typed');
      expect(find.byKey(MainInputScreen.pastePendingNoticeKey), findsOneWidget);
      expect(find.byKey(MainInputScreen.clipboardNoticeKey), findsNothing);

      await views.deliver(tester, 'message', requestId, 'Valid text');
      expect(_text(tester, _msgKey), 'Valid text');
      expect(find.byKey(MainInputScreen.pastePendingNoticeKey), findsNothing);
    },
    variant: _iOS,
  );

  testWidgets(
    'iOS: editor identity, focus and text survive the keyboard opening and '
    'closing, and the pasted value can be undone',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(430, 932);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await _pumpApp(tester, clipboard: _CountingClipboard());

      await tester.tap(find.byKey(_msgKey));
      await tester.enterText(find.byKey(_msgKey), 'Typed first');
      await tester.pump(const Duration(milliseconds: 600));
      await views.paste(tester, 'message', 'Pasted second');
      await tester.pump(const Duration(milliseconds: 600));
      final EditableTextState before = tester.state<EditableTextState>(
        find.descendant(
          of: find.byKey(_msgKey),
          matching: find.byType(EditableText),
        ),
      );
      expect(before.widget.focusNode.hasFocus, isTrue);

      tester.view.viewInsets = const FakeViewPadding(bottom: 336);
      await tester.pumpAndSettle();
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pumpAndSettle();

      final EditableTextState after = tester.state<EditableTextState>(
        find.descendant(
          of: find.byKey(_msgKey),
          matching: find.byType(EditableText),
        ),
      );
      expect(identical(before, after), isTrue);
      expect(after.widget.focusNode.hasFocus, isTrue);
      expect(_text(tester, _msgKey), 'Pasted second');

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
    },
    variant: _iOS,
  );

  testWidgets(
    'iOS: embedding the controls shortens S2 compared with the Flutter '
    'buttons at 100% and at 135% text',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(430, 932);
      tester.view.devicePixelRatio = 1.0;
      tester.view.padding = const FakeViewPadding(top: 59, bottom: 34);
      addTearDown(tester.view.reset);

      Future<double> clearTop(bool native, double scale) async {
        // The Flutter buttons are what non-iOS platforms show.
        debugDefaultTargetPlatformOverride = native
            ? TargetPlatform.iOS
            : TargetPlatform.android;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        await _pumpApp(tester, clipboard: _CountingClipboard(), locale: 'el');
        expect(
          find.byType(NativePasteControl),
          native ? findsNWidgets(2) : findsNothing,
        );
        final double top = tester
            .getRect(find.byKey(MainInputScreen.clearButtonKey))
            .top;
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        return top;
      }

      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      for (final double scale in <double>[1.0, 1.35]) {
        final double flutterTop = await clearTop(false, scale);
        final double nativeTop = await clearTop(true, scale);
        expect(
          nativeTop,
          lessThan(flutterTop - 40),
          reason: 'at x$scale: native $nativeTop vs buttons $flutterTop',
        );
      }
    },
    variant: _iOS,
  );
}
