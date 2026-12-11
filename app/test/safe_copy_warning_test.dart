// Final V1 safe-copy warning on S2: content in Greek and English, Light and
// Dark caution tokens, accessible reading order, layout at 100%-250% text
// size, keyboard behaviour and preserved input controls. Synthetic data only.
import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sigoura_app/app_shell.dart';
import 'package:sigoura_app/core/app_preferences.dart';
import 'package:sigoura_app/core/clipboard_service.dart';
import 'package:sigoura_app/core/engine_session.dart';
import 'package:sigoura_app/features/analyze/main_input_screen.dart';
import 'package:sigoura_app/main.dart';
import 'package:sigoura_app/theme/sigoura_theme.dart';
import 'package:sigoura_app/widgets/sigoura_scaffold_widgets.dart';
import 'package:sigoura_engine/sigoura_engine.dart';

import 'real_font_layout_support.dart';
import 'sender_test_support.dart';

const Key _warningKey = MainInputScreen.safeCopyWarningKey;
const Key _msgKey = MainInputScreen.inputFieldKey;
const Key _sndKey = MainInputScreen.senderFieldKey;

const Map<String, (String, String)> _copy = <String, (String, String)>{
  'el': (
    'Προσοχή πριν από την αντιγραφή',
    'Μην πατήσετε τον ύποπτο σύνδεσμο. Αντιγράψτε ολόκληρο το μήνυμα χωρίς '
        'να τον αγγίξετε.',
  ),
  'en': (
    'Be careful before copying',
    'Do not tap the suspicious link. Copy the entire message without '
        'touching the link.',
  ),
};

const Map<String, String> _instruction = <String, String>{
  'el':
      'Ελέγξτε ένα μήνυμα ή σύνδεσμο, τη διεύθυνση email του αποστολέα ή '
      'και τα δύο.',
  'en': "Check a message or link, the sender's email address, or both.",
};

class _Clipboard implements ClipboardReader {
  _Clipboard(this.text);

  final String? text;

  @override
  Future<String?> readPlainText() async => text;
}

/// Records submitted checks; the analysis never completes.
class _RecordingService implements AnalysisExecutionService {
  final List<AnalysisRequest> requests = <AnalysisRequest>[];

  @override
  Future<VerifiedEngineSession> initialize() async => readyFakeSession();

  @override
  Future<AnalysisResult> analyzeBounded(
    AnalysisRequest request, {
    required VerifiedEngineSession session,
    AnalysisCancellationToken? cancellationToken,
  }) {
    requests.add(request);
    return Completer<AnalysisResult>().future;
  }
}

Future<void> _pumpApp(
  WidgetTester tester, {
  String locale = 'el',
  ClipboardReader? clipboard,
  AnalysisExecutionService? service,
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
      clipboardReader: clipboard ?? _Clipboard(null),
      analysisService: service ?? _RecordingService(),
    ),
  );
  await tester.pumpAndSettle();
}

void _setView(
  WidgetTester tester,
  Size size, {
  double top = 0,
  double bottom = 0,
}) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  tester.view.padding = FakeViewPadding(top: top, bottom: bottom);
  addTearDown(tester.view.reset);
}

Finder _inWarning(Finder matching) =>
    find.descendant(of: find.byKey(_warningKey), matching: matching);

void main() {
  setUpAll(loadRealTestFont);

  group('Safe-copy warning content and placement', () {
    for (final String locale in <String>['el', 'en']) {
      for (final Brightness brightness in Brightness.values) {
        testWidgets('$locale ${brightness.name}: exact approved copy with the '
            'caution tokens and warning icon, below the hero and before the '
            'instruction and fields', (WidgetTester tester) async {
          tester.platformDispatcher.platformBrightnessTestValue = brightness;
          addTearDown(
            tester.platformDispatcher.clearPlatformBrightnessTestValue,
          );
          await _pumpApp(tester, locale: locale);

          final (String title, String body) = _copy[locale]!;
          expect(_inWarning(find.text(title)), findsOneWidget);
          expect(_inWarning(find.text(body)), findsOneWidget);
          expect(find.text(_instruction[locale]!), findsOneWidget);

          final SigouraRiskTokens tokens = brightness == Brightness.light
              ? SigouraRiskTokens.light
              : SigouraRiskTokens.dark;
          final BoxDecoration box =
              tester
                      .widget<Container>(
                        find
                            .descendant(
                              of: find.byKey(_warningKey),
                              matching: find.byType(Container),
                            )
                            .first,
                      )
                      .decoration!
                  as BoxDecoration;
          expect(box.color, tokens.caution.surface);
          expect(
            box.border,
            Border.all(color: tokens.caution.border, width: 1.5),
          );
          final Icon icon = tester.widget<Icon>(_inWarning(find.byType(Icon)));
          expect(icon.icon, Icons.warning_amber_rounded);
          expect(icon.color, tokens.caution.foreground);
          for (final String text in <String>[title, body]) {
            expect(
              tester.widget<Text>(_inWarning(find.text(text))).style?.color,
              tokens.caution.foreground,
            );
          }

          // Non-interactive: no button, field or gesture inside.
          expect(_inWarning(find.byType(ButtonStyleButton)), findsNothing);
          expect(_inWarning(find.byType(InkWell)), findsNothing);
          expect(_inWarning(find.byType(GestureDetector)), findsNothing);

          final Rect hero = tester.getRect(find.byType(SigouraTaglineHero));
          final Rect warning = tester.getRect(find.byKey(_warningKey));
          final Rect instruction = tester.getRect(
            find.text(_instruction[locale]!),
          );
          expect(warning.top, greaterThan(hero.bottom));
          expect(warning.top - hero.bottom, lessThanOrEqualTo(16));
          expect(instruction.top, greaterThan(warning.bottom));
          expect(
            tester.getRect(find.byKey(_msgKey)).top,
            greaterThan(instruction.bottom),
          );
          expect(tester.takeException(), isNull);
        });
      }
    }
  });

  group('Safe-copy warning accessibility', () {
    testWidgets('one non-actionable node, read after the tagline and before '
        'the instruction and the message editor (EL and EN)', (
      WidgetTester tester,
    ) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      for (final String locale in <String>['el', 'en']) {
        await _pumpApp(tester, locale: locale);
        final (String title, String body) = _copy[locale]!;

        final SemanticsNode node = tester.getSemantics(
          _inWarning(find.text(title)),
        );
        expect(node.label, contains(title));
        expect(node.label, contains(body));
        expect(node.label.indexOf(title), lessThan(node.label.indexOf(body)));
        final SemanticsData data = node.getSemanticsData();
        expect(data.actions, 0, reason: 'warning must not be actionable');
        expect(data.flagsCollection.isButton, isFalse);
        expect(data.flagsCollection.isFocused, Tristate.none);
        expect(data.flagsCollection.isTextField, isFalse);

        final List<String> order = tester.semantics
            .simulatedAccessibilityTraversal()
            .map((SemanticsNode n) => n.label)
            .toList();
        int indexOf(String text) =>
            order.indexWhere((String label) => label.contains(text));
        final int tagline = indexOf(
          locale == 'el' ? 'Πριν πατήσεις, έλεγξε.' : 'Before you tap, check.',
        );
        final int warning = indexOf(title);
        final int instruction = indexOf(_instruction[locale]!);
        final int editor = indexOf(
          locale == 'el' ? 'Μήνυμα ή σύνδεσμος προς έλεγχο' : 'Message or link',
        );
        expect(tagline, isNonNegative);
        expect(warning, greaterThan(tagline), reason: order.join(' | '));
        expect(instruction, greaterThan(warning), reason: order.join(' | '));
        expect(editor, greaterThan(instruction), reason: order.join(' | '));
        // The body is part of the same node, not a separate stop.
        expect(order.where((String l) => l.contains(body)), hasLength(1));
      }
      handle.dispose();
    });

    for (final Brightness brightness in Brightness.values) {
      testWidgets('${brightness.name}: text contrast, tap-target and label '
          'guidelines pass with the warning shown', (
        WidgetTester tester,
      ) async {
        tester.platformDispatcher.platformBrightnessTestValue = brightness;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
        final SemanticsHandle handle = tester.ensureSemantics();
        for (final String locale in <String>['el', 'en']) {
          await _pumpApp(tester, locale: locale);
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        }
        handle.dispose();
      });
    }
  });

  group('Safe-copy warning layout (real font)', () {
    // Shipping iPhone configuration: native paste controls inside the fields.
    // Logical sizes with top and bottom safe areas.
    const List<(String, Size, double, double)> iPhones =
        <(String, Size, double, double)>[
          ('iPhone 14 Pro Max', Size(430, 932), 59, 34),
          ('iPhone 15/16', Size(393, 852), 59, 34),
          ('iPhone 12-14', Size(390, 844), 47, 34),
          ('iPhone 13 mini', Size(375, 812), 50, 34),
        ];

    testWidgets('100%: both fields, paste controls, Clear and Check stay '
        'above the fold on supported iPhone sizes in EL and EN, both themes', (
      WidgetTester tester,
    ) async {
      installNoopPlatformViews();
      addTearDown(uninstallNoopPlatformViews);
      for (final (String name, Size size, double top, double bottom)
          in iPhones) {
        _setView(tester, size, top: top, bottom: bottom);
        for (final String locale in <String>['el', 'en']) {
          for (final Brightness brightness in Brightness.values) {
            await pumpS2WithRealFont(
              tester,
              locale: locale,
              brightness: brightness,
              useNativePasteControls: true,
            );
            final String where = '$name $locale ${brightness.name}';
            expect(find.byKey(_warningKey), findsOneWidget);
            for (final Key key in const <Key>[
              _warningKey,
              MainInputScreen.pasteMessageButtonKey,
              _msgKey,
              MainInputScreen.pasteSenderButtonKey,
              _sndKey,
              MainInputScreen.clearButtonKey,
              MainInputScreen.checkButtonKey,
            ]) {
              final Rect r = tester.getRect(find.byKey(key));
              expect(
                r.bottom,
                lessThanOrEqualTo(size.height - bottom),
                reason: '$key below the fold at $where',
              );
              expect(r.top, greaterThanOrEqualTo(top), reason: '$key $where');
            }
            expect(tester.takeException(), isNull, reason: where);
          }
        }
      }
    });

    testWidgets('100%-250% on 360 x 640 and 375 x 667: no overflow, the '
        'warning is never truncated or scaled down, and Check is reached by '
        'scrolling', (WidgetTester tester) async {
      for (final Size size in const <Size>[Size(360, 640), Size(375, 667)]) {
        _setView(tester, size);
        for (final double scale in const <double>[1.0, 1.35, 1.5, 2.0, 2.5]) {
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          for (final String locale in <String>['el', 'en']) {
            await pumpS2WithRealFont(tester, locale: locale);
            final String where = '${size.width}x${size.height} x$scale $locale';
            expect(tester.takeException(), isNull, reason: where);
            final (String title, String body) = _copy[locale]!;
            for (final String text in <String>[title, body]) {
              final Finder f = _inWarning(find.text(text));
              final Text widget = tester.widget<Text>(f);
              expect(widget.maxLines, isNull, reason: where);
              expect(widget.overflow, isNull, reason: where);
              final RenderParagraph p = tester.renderObject<RenderParagraph>(
                find.descendant(of: f, matching: find.byType(RichText)),
              );
              expect(p.didExceedMaxLines, isFalse, reason: where);
              expect(p.textScaler.scale(10), closeTo(10 * scale, 0.001));
            }
            await tester.ensureVisible(
              find.byKey(MainInputScreen.checkButtonKey),
            );
            await tester.pumpAndSettle();
            final Rect check = tester.getRect(
              find.byKey(MainInputScreen.checkButtonKey),
            );
            expect(check.bottom, lessThanOrEqualTo(size.height), reason: where);
            expect(check.height, greaterThanOrEqualTo(56), reason: where);
          }
        }
      }
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });
  });

  group('Preserved S2 behaviour with the warning', () {
    testWidgets('Paste message, Paste sender, Clear and Check still work; the '
        'warning stays and the editors keep their identity with the keyboard '
        'open', (WidgetTester tester) async {
      _setView(tester, const Size(430, 932), top: 59, bottom: 34);
      final _RecordingService service = _RecordingService();
      await _pumpApp(
        tester,
        locale: 'en',
        clipboard: _Clipboard('Synthetic message https://example.invalid/x'),
        service: service,
      );

      final Element editorBefore = tester.element(find.byKey(_msgKey));
      final Element senderBefore = tester.element(find.byKey(_sndKey));

      // Keyboard open: the hero yields, the warning stays, editors persist.
      await tester.showKeyboard(find.byKey(_msgKey));
      tester.view.viewInsets = const FakeViewPadding(bottom: 336);
      await tester.pumpAndSettle();
      expect(find.byType(SigouraTaglineHero), findsNothing);
      expect(find.byKey(_warningKey), findsOneWidget);
      expect(find.byKey(MainInputScreen.keyboardActionStripKey), findsOne);
      expect(
        identical(tester.element(find.byKey(_msgKey)), editorBefore),
        isTrue,
      );
      expect(
        identical(tester.element(find.byKey(_sndKey)), senderBefore),
        isTrue,
      );
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(MainInputScreen.hideKeyboardButtonKey));
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pumpAndSettle();
      expect(
        identical(tester.element(find.byKey(_msgKey)), editorBefore),
        isTrue,
      );

      String textOf(Key key) =>
          tester.widget<TextField>(find.byKey(key)).controller!.text;
      const String pasted = 'Synthetic message https://example.invalid/x';

      // Paste sender (only the sender changes), then Clear empties both.
      await tester.tap(find.byKey(MainInputScreen.pasteSenderButtonKey));
      await tester.pumpAndSettle();
      expect(textOf(_sndKey), pasted);
      expect(textOf(_msgKey), isEmpty);
      await tester.tap(find.byKey(MainInputScreen.clearButtonKey));
      await tester.pumpAndSettle();
      expect(textOf(_sndKey), isEmpty);
      expect(find.byKey(_warningKey), findsOneWidget);

      // Paste message (only the message changes), then Check submits it.
      await tester.tap(find.byKey(MainInputScreen.pasteMessageButtonKey));
      await tester.pumpAndSettle();
      expect(textOf(_msgKey), pasted);
      expect(textOf(_sndKey), isEmpty);
      await tester.tap(find.byKey(MainInputScreen.checkButtonKey));
      await tester.pump();
      expect(service.requests, hasLength(1));
      expect(find.byKey(_warningKey), findsNothing, reason: 'S3 shown');
    });
  });

  test('release candidate version is 1.0.0 build 2', () {
    // widget_test.dart also pins kAppVersion to pubspec.yaml.
    expect(kAppVersion, '1.0.0+2');
  });
}
