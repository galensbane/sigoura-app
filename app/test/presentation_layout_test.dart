// Keyboard-aware S2 action layout, stable editor
// identity, pending-paste status, named header controls, the compact hero,
// result scope and privacy lines, and Light/Dark contrast. Synthetic data
// only.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sigoura_app/core/app_preferences.dart';
import 'package:sigoura_app/core/clipboard_service.dart';
import 'package:sigoura_app/core/engine_session.dart';
import 'package:sigoura_app/core/sender/sender_assessment.dart';
import 'package:sigoura_app/features/analyze/analysis_progress_screen.dart';
import 'package:sigoura_app/features/analyze/main_input_screen.dart';
import 'package:sigoura_app/features/legal/offline_legal_documents.dart';
import 'package:sigoura_app/features/result/analysis_result_screen.dart';
import 'package:sigoura_app/l10n/generated/app_localizations.dart';
import 'package:sigoura_app/main.dart';
import 'package:sigoura_app/theme/sigoura_theme.dart';
import 'package:sigoura_app/widgets/sigoura_scaffold_widgets.dart';
import 'package:sigoura_engine/sigoura_engine.dart';

import 'sender_test_support.dart';

class _PendingClipboard implements ClipboardReader {
  final List<Completer<String?>> reads = <Completer<String?>>[];

  @override
  Future<String?> readPlainText() {
    final Completer<String?> c = Completer<String?>();
    reads.add(c);
    return c.future;
  }
}

/// Analysis never completes, so S3 stays visible after a Check.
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
const Key _checkKey = MainInputScreen.checkButtonKey;
const Key _stripKey = MainInputScreen.keyboardActionStripKey;
const Key _hideKey = MainInputScreen.hideKeyboardButtonKey;

/// Sets an iPhone 14 Pro Max-like logical viewport (430 x 932, DPR 1).
void _setPhone(WidgetTester tester, {Size size = const Size(430, 932)}) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  tester.view.padding = const FakeViewPadding(top: 59, bottom: 34);
  addTearDown(tester.view.reset);
}

void _showKeyboard(WidgetTester tester, double height) {
  tester.view.viewInsets = FakeViewPadding(bottom: height);
  tester.view.padding = const FakeViewPadding(top: 59);
}

void _hideKeyboardInset(WidgetTester tester) {
  tester.view.viewInsets = FakeViewPadding.zero;
  tester.view.padding = const FakeViewPadding(top: 59, bottom: 34);
}

Future<void> _pumpApp(
  WidgetTester tester, {
  ClipboardReader? clipboard,
  String locale = 'en',
  double textScale = 1.0,
}) async {
  final Widget app = SigouraApp(
    preferencesStore: _store(locale: locale),
    clipboardReader: clipboard ?? _PendingClipboard(),
    analysisService: _IdleService(),
  );
  await tester.pumpWidget(
    textScale == 1.0
        ? app
        : Builder(
            builder: (BuildContext context) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(textScale)),
              child: app,
            ),
          ),
  );
  await tester.pumpAndSettle();
}

EditableTextState _editorState(WidgetTester tester, Key key) =>
    tester.state<EditableTextState>(
      find.descendant(of: find.byKey(key), matching: find.byType(EditableText)),
    );

FocusNode _editorFocus(WidgetTester tester, Key key) =>
    tester.widget<TextField>(find.byKey(key)).focusNode!;

String _text(WidgetTester tester, Key key) =>
    tester.widget<TextField>(find.byKey(key)).controller!.text;

Finder _inStrip(Key key) =>
    find.descendant(of: find.byKey(_stripKey), matching: find.byKey(key));

/// Global rect of the active caret in the editor with [key].
Rect _caretRect(WidgetTester tester, Key key) {
  final EditableTextState state = _editorState(tester, key);
  final RenderEditable editable = state.renderEditable;
  final Rect local = editable.getLocalRectForCaret(
    TextPosition(offset: state.textEditingValue.selection.extentOffset),
  );
  return MatrixUtils.transformRect(editable.getTransformTo(null), local);
}

/// Visible part of the S2 scroll body (between any fixed header and strip).
Rect _scrollViewport(WidgetTester tester) => tester.getRect(
  find
      .descendant(
        of: find.byKey(const ValueKey<String>('s2_scroll_body')),
        matching: find.byType(Scrollable),
      )
      .first,
);

void main() {
  group('Keyboard-aware S2 actions (D2)', () {
    testWidgets('message keyboard: hero yields, the single Check moves to the '
        'strip beside Hide, the editor keeps its identity and focus, and '
        'Check submits', (WidgetTester tester) async {
      _setPhone(tester);
      await _pumpApp(tester);
      expect(find.byType(SigouraTaglineHero), findsOneWidget);
      expect(find.byKey(_stripKey), findsNothing);

      await tester.enterText(find.byKey(_msgKey), 'Synthetic typed text');
      await tester.pumpAndSettle();
      final EditableTextState before = _editorState(tester, _msgKey);
      expect(_editorFocus(tester, _msgKey).hasFocus, isTrue);

      _showKeyboard(tester, 336);
      await tester.pumpAndSettle();

      expect(find.byType(SigouraTaglineHero), findsNothing);
      expect(find.byKey(_stripKey), findsOneWidget);
      expect(_inStrip(_hideKey), findsOneWidget);
      expect(_inStrip(_checkKey), findsOneWidget);
      expect(find.byKey(_checkKey), findsOneWidget, reason: 'one Check only');
      expect(_inStrip(MainInputScreen.clearButtonKey), findsNothing);
      expect(find.byKey(MainInputScreen.clearButtonKey), findsOneWidget);

      // Same editor element and state: no recreation, focus and text kept.
      expect(identical(_editorState(tester, _msgKey), before), isTrue);
      expect(_editorFocus(tester, _msgKey).hasFocus, isTrue);
      expect(_text(tester, _msgKey), 'Synthetic typed text');

      // The strip sits above the keyboard and below the focused editor.
      final Rect strip = tester.getRect(find.byKey(_stripKey));
      expect(strip.bottom, lessThanOrEqualTo(932 - 336 + 0.01));
      final Rect editor = tester.getRect(find.byKey(_msgKey));
      expect(editor.top, lessThan(strip.top));
      expect(tester.getSize(find.byKey(_checkKey)).height, greaterThan(55.9));
      expect(tester.getSize(find.byKey(_hideKey)).height, greaterThan(55.9));
      expect(tester.takeException(), isNull);

      await tester.tap(find.byKey(_checkKey));
      await tester.pump();
      expect(find.byType(AnalysisProgressScreen), findsOneWidget);
    });

    testWidgets('sender (email) keyboard: strip shown, sender identity kept, '
        'Done dismisses without submitting or adding a line break', (
      WidgetTester tester,
    ) async {
      _setPhone(tester);
      await _pumpApp(tester, locale: 'el');
      await tester.enterText(find.byKey(_sndKey), 'someone@example.invalid');
      await tester.pumpAndSettle();
      final EditableTextState before = _editorState(tester, _sndKey);

      _showKeyboard(tester, 300);
      await tester.pumpAndSettle();
      expect(_inStrip(_checkKey), findsOneWidget);
      expect(identical(_editorState(tester, _sndKey), before), isTrue);
      expect(_editorFocus(tester, _sndKey).hasFocus, isTrue);
      final Rect sender = tester.getRect(find.byKey(_sndKey));
      expect(sender.top, lessThan(tester.getRect(find.byKey(_stripKey)).top));

      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(_editorFocus(tester, _sndKey).hasFocus, isFalse);
      expect(_text(tester, _sndKey), 'someone@example.invalid');
      expect(find.byType(AnalysisProgressScreen), findsNothing);
    });

    testWidgets('Hide dismisses the keyboard without changing input, moves '
        'focus to Clear, and closing the keyboard restores the default '
        'layout with the same editor', (WidgetTester tester) async {
      _setPhone(tester);
      await _pumpApp(tester);
      await tester.enterText(find.byKey(_msgKey), 'Synthetic kept text');
      await tester.pumpAndSettle();
      final EditableTextState before = _editorState(tester, _msgKey);
      _showKeyboard(tester, 336);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(_hideKey));
      await tester.pumpAndSettle();
      expect(_editorFocus(tester, _msgKey).hasFocus, isFalse);
      expect(_editorFocus(tester, _sndKey).hasFocus, isFalse);
      expect(
        FocusManager.instance.primaryFocus?.debugLabel,
        'S2ClearButton',
        reason: 'focus returns to the input action group',
      );
      expect(_text(tester, _msgKey), 'Synthetic kept text');
      expect(find.byType(AnalysisProgressScreen), findsNothing);

      _hideKeyboardInset(tester);
      await tester.pumpAndSettle();
      expect(find.byKey(_stripKey), findsNothing);
      expect(find.byType(SigouraTaglineHero), findsOneWidget);
      expect(find.byKey(_checkKey), findsOneWidget);
      expect(identical(_editorState(tester, _msgKey), before), isTrue);
    });

    testWidgets('Hide with empty fields only dismisses the keyboard', (
      WidgetTester tester,
    ) async {
      _setPhone(tester);
      await _pumpApp(tester);
      await tester.tap(find.byKey(_msgKey));
      await tester.pumpAndSettle();
      _showKeyboard(tester, 336);
      await tester.pumpAndSettle();
      final FilledButton check = tester.widget<FilledButton>(
        find.byKey(_checkKey),
      );
      expect(check.onPressed, isNull, reason: 'whitespace/empty stays off');
      await tester.tap(find.byKey(_hideKey));
      await tester.pumpAndSettle();
      expect(_editorFocus(tester, _msgKey).hasFocus, isFalse);
      expect(
        FocusManager.instance.primaryFocus?.debugLabel,
        isNot('S2ClearButton'),
      );
    });

    testWidgets('fallback at 200% text and on short viewports: the strip '
        'keeps Hide only and Check stays reachable by scrolling', (
      WidgetTester tester,
    ) async {
      for (final ({Size size, double scale, double keyboard}) c
          in const <({Size size, double scale, double keyboard})>[
            (size: Size(360, 640), scale: 2.0, keyboard: 260),
            (size: Size(360, 640), scale: 2.5, keyboard: 260),
            (size: Size(430, 700), scale: 1.0, keyboard: 420),
          ]) {
        _setPhone(tester, size: c.size);
        for (final String locale in <String>['el', 'en']) {
          await _pumpApp(tester, locale: locale, textScale: c.scale);
          await tester.enterText(find.byKey(_msgKey), 'Synthetic fallback');
          await tester.pumpAndSettle();
          final EditableTextState before = _editorState(tester, _msgKey);
          _showKeyboard(tester, c.keyboard);
          await tester.pumpAndSettle();
          final String reason = '${c.size} ${c.scale}x $locale';
          expect(tester.takeException(), isNull, reason: reason);
          expect(_inStrip(_hideKey), findsOneWidget, reason: reason);
          expect(_inStrip(_checkKey), findsNothing, reason: reason);
          expect(find.byKey(_checkKey), findsOneWidget, reason: reason);
          expect(identical(_editorState(tester, _msgKey), before), isTrue);

          await tester.ensureVisible(find.byKey(_checkKey));
          await tester.pumpAndSettle();
          final Rect check = tester.getRect(find.byKey(_checkKey));
          expect(
            check.bottom,
            lessThanOrEqualTo(tester.getRect(find.byKey(_stripKey)).top + 0.01),
            reason: 'Check is not under the strip ($reason)',
          );
          // S3 appears while the keyboard is still closing.
          await tester.tap(find.byKey(_checkKey));
          await tester.pump();
          expect(find.byType(AnalysisProgressScreen), findsOneWidget);
          expect(tester.takeException(), isNull, reason: 'S3 $reason');
          _hideKeyboardInset(tester);
          // The S3 spinner animates, so pump a fixed time instead of settling.
          await tester.pump(const Duration(milliseconds: 500));
          expect(tester.takeException(), isNull, reason: 'S3 $reason');
          await tester.pumpWidget(const SizedBox());
        }
      }
    });
  });

  // Regression: at 360 x 640, 190% text, a
  // 280-unit keyboard and a 59-unit top inset, the docked header and strip
  // left too little editing space and the active caret could be hidden.
  testWidgets('compact large-text keyboard: the active caret stays visible '
      'in both editors and Check stays reachable', (WidgetTester tester) async {
    for (final ({double scale, double keyboard}) c
        in const <({double scale, double keyboard})>[
          (scale: 1.9, keyboard: 280), // reproduced geometry
          (scale: 1.7, keyboard: 280), // nearby breakpoint
          (scale: 1.9, keyboard: 250),
        ]) {
      _setPhone(tester, size: const Size(360, 640));
      for (final String locale in <String>['el', 'en']) {
        for (final (Key key, String text) in const <(Key, String)>[
          (_msgKey, 'Synthetic line one\nSynthetic line two\nline three'),
          (_sndKey, 'someone@example.invalid'),
        ]) {
          final String reason = '${c.scale}x kb ${c.keyboard} $locale $key';
          await _pumpApp(tester, locale: locale, textScale: c.scale);
          await tester.showKeyboard(find.byKey(key));
          _showKeyboard(tester, c.keyboard);
          await tester.pumpAndSettle();
          tester.testTextInput.enterText(text);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: reason);

          final Rect viewport = _scrollViewport(tester);
          final Rect caret = _caretRect(tester, key);
          expect(
            caret.top,
            greaterThanOrEqualTo(viewport.top - 0.01),
            reason: 'caret above the visible area ($reason)',
          );
          expect(
            caret.bottom,
            lessThanOrEqualTo(viewport.bottom + 0.01),
            reason: 'caret below the visible area ($reason)',
          );

          await tester.ensureVisible(find.byKey(_checkKey));
          await tester.pumpAndSettle();
          final Rect check = tester.getRect(find.byKey(_checkKey));
          expect(
            check.top,
            greaterThanOrEqualTo(viewport.top - 0.01),
            reason: 'Check reachable ($reason)',
          );
          expect(
            check.bottom,
            lessThanOrEqualTo(640 - c.keyboard + 0.01),
            reason: 'Check above the keyboard ($reason)',
          );
          await tester.pumpWidget(const SizedBox());
          _hideKeyboardInset(tester);
        }
      }
    }
  });

  group('Named controls, labels and paste status', () {
    testWidgets('Info and Hide show short labels with full accessible names; '
        'field labels are short with full editor names', (
      WidgetTester tester,
    ) async {
      final SemanticsHandle handle = tester.ensureSemantics();
      _setPhone(tester);
      await _pumpApp(tester, locale: 'el');
      expect(
        find.descendant(
          of: find.byKey(SigouraTopBar.legalInfoButtonKey),
          matching: find.text('Πληροφορίες'),
        ),
        findsOneWidget,
      );
      expect(
        tester.getSemantics(find.byKey(SigouraTopBar.legalInfoButtonKey)),
        matchesSemantics(
          label: 'Πληροφορίες, Όρια & Νομικά κείμενα',
          isButton: true,
          hasTapAction: true,
          isEnabled: true,
          hasEnabledState: true,
          isFocusable: true,
          hasFocusAction: true,
        ),
      );
      expect(find.text('Μήνυμα ή σύνδεσμος'), findsOneWidget);
      expect(find.text('Email αποστολέα (Προαιρετικό)'), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp('^Μήνυμα ή σύνδεσμος προς έλεγχο')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(_msgKey));
      await tester.pumpAndSettle();
      _showKeyboard(tester, 336);
      await tester.pumpAndSettle();
      expect(find.text('Απόκρυψη'), findsOneWidget);
      expect(
        tester.getSemantics(find.byKey(_hideKey)).label,
        'Απόκρυψη πληκτρολογίου',
      );
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      handle.dispose();
    });

    testWidgets('pending paste text appears only under its destination and '
        'leaves when the read completes or Clear runs', (
      WidgetTester tester,
    ) async {
      _setPhone(tester);
      final _PendingClipboard clipboard = _PendingClipboard();
      await _pumpApp(tester, clipboard: clipboard);

      await tester.tap(find.byKey(MainInputScreen.pasteSenderButtonKey));
      await tester.pump();
      final Finder pending = find.byKey(MainInputScreen.pastePendingNoticeKey);
      expect(pending, findsOneWidget);
      expect(find.text('Waiting to paste…'), findsOneWidget);
      final double noticeTop = tester.getTopLeft(pending).dy;
      expect(noticeTop, greaterThan(tester.getRect(find.byKey(_sndKey)).top));
      expect(noticeTop, lessThan(tester.getTopLeft(find.byKey(_checkKey)).dy));
      expect(find.byKey(MainInputScreen.clipboardNoticeKey), findsNothing);

      clipboard.reads.single.complete('  raw@example.invalid\n');
      await tester.pump();
      expect(pending, findsNothing);
      expect(_text(tester, _sndKey), '  raw@example.invalid\n');
      expect(_text(tester, _msgKey), isEmpty);

      await tester.tap(find.byKey(MainInputScreen.pasteMessageButtonKey));
      await tester.pump();
      expect(pending, findsOneWidget);
      await tester.ensureVisible(find.byKey(MainInputScreen.clearButtonKey));
      await tester.tap(find.byKey(MainInputScreen.clearButtonKey));
      await tester.pump();
      expect(pending, findsNothing);
      clipboard.reads.last.complete('late text');
      await tester.pump();
      expect(_text(tester, _msgKey), isEmpty, reason: 'stale read discarded');
    });

    testWidgets('hero illustration shows at default text and yields at larger '
        'sizes, with the tagline kept', (WidgetTester tester) async {
      _setPhone(tester);
      await _pumpApp(tester, locale: 'el');
      expect(find.byKey(SigouraTaglineHero.illustrationKey), findsOneWidget);
      expect(find.text('Πριν πατήσεις, έλεγξε.'), findsOneWidget);

      await _pumpApp(tester, locale: 'el', textScale: 1.5);
      expect(find.byKey(SigouraTaglineHero.illustrationKey), findsNothing);
      expect(find.text('Πριν πατήσεις, έλεγξε.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    // Regressions: Simulator (iPhone 16 Plus, Greek, 100%) showed the fixed
    // 10:18 split breaking "Καθαρισμός"; a later review found the
    // later scale-down rendering Greek Check below the requested text size.
    // Each S2 action label must render whole, on one line, at exactly the
    // requested size (no ancestor scaling), in the body row and the strip.
    testWidgets('S2 action labels render whole at the requested text size, '
        'side by side at 100% on 430 x 932', (WidgetTester tester) async {
      void expectFullSizeOneLine(Finder button, String label, String where) {
        final Finder text = find.descendant(
          of: button,
          matching: find.text(label),
        );
        expect(text, findsOneWidget, reason: where);
        final RenderParagraph p = tester.renderObject<RenderParagraph>(
          find.descendant(of: text, matching: find.byType(RichText)),
        );
        final double requested = tester
            .element(text)
            .getInheritedWidgetOfExactType<MediaQuery>()!
            .data
            .textScaler
            .scale(1);
        expect(p.textScaler.scale(1), requested, reason: '$label $where');
        // Horizontal and vertical scale of the paragraph on screen (the
        // test view's device pixel ratio is 1), including any ancestor
        // transform such as a scale-down box.
        final Matrix4 m = p.getTransformTo(null);
        expect(
          m.getColumn(0).xyz.length,
          closeTo(1.0, 1e-6),
          reason: '$label scaled horizontally at $where',
        );
        expect(
          m.getColumn(1).xyz.length,
          closeTo(1.0, 1e-6),
          reason: '$label scaled vertically at $where',
        );
        final TextPainter oneLine = TextPainter(
          text: p.text,
          textScaler: p.textScaler,
          textDirection: TextDirection.ltr,
          maxLines: 1,
        )..layout();
        expect(
          p.size.height,
          closeTo(oneLine.height, 0.5),
          reason: '$label wrapped at $where',
        );
        oneLine.dispose();
      }

      for (final Size size in const <Size>[
        Size(430, 932),
        Size(393, 852),
        Size(375, 812),
        Size(360, 640),
      ]) {
        for (final double scale in const <double>[1.0, 1.15, 1.3, 1.9]) {
          for (final (String locale, String clear, String check, String hide)
              in const <(String, String, String, String)>[
                ('el', 'Καθαρισμός', 'Έλεγχος', 'Απόκρυψη'),
                ('en', 'Clear', 'Check', 'Hide'),
              ]) {
            _setPhone(tester, size: size);
            await _pumpApp(tester, locale: locale, textScale: scale);
            final String where = '$locale ${size.width}pt x$scale';
            final Finder clearB = find.byKey(MainInputScreen.clearButtonKey);
            final Finder checkB = find.byKey(_checkKey);
            expectFullSizeOneLine(clearB, clear, where);
            expectFullSizeOneLine(checkB, check, where);
            if (size == const Size(430, 932) && scale == 1.0) {
              expect(
                tester.getCenter(clearB).dy,
                tester.getCenter(checkB).dy,
                reason: 'Clear and Check share a row at $where',
              );
            }

            // Keyboard open: Hide, and Check wherever it is placed.
            await tester.showKeyboard(find.byKey(_msgKey));
            _showKeyboard(tester, size.height * 0.4);
            await tester.pumpAndSettle();
            final String kb = '$where keyboard';
            expectFullSizeOneLine(find.byKey(_hideKey), hide, kb);
            expectFullSizeOneLine(checkB, check, kb);
            expectFullSizeOneLine(clearB, clear, kb);
            expect(tester.takeException(), isNull, reason: kb);
            await tester.pumpWidget(const SizedBox());
            _hideKeyboardInset(tester);
          }
        }
      }
    });
  });

  group('S4 scope, guidance and disclosures', () {
    Future<void> pumpResult(
      WidgetTester tester, {
      required AnalysisResult result,
      required CheckComposition composition,
      Brightness brightness = Brightness.light,
      String locale = 'en',
      double textScale = 1.0,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          builder: (BuildContext context, Widget? child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          locale: Locale(locale),
          supportedLocales: const <Locale>[Locale('el'), Locale('en')],
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: brightness == Brightness.light
              ? SigouraTheme.light()
              : SigouraTheme.dark(),
          home: AnalysisResultScreen(
            result: result,
            composition: composition,
            engineSession: readyFakeSession(),
            appVersion: '0.0.0-test',
            onClearAndNewCheck: () {},
            onToggleLocale: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('scope line names the requested inputs with the existing '
        'overall status', (WidgetTester tester) async {
      await pumpResult(
        tester,
        result: syntheticResult(riskLevel: RiskLevel.caution),
        composition: const CheckComposition(hasMessage: false, hasSender: true),
      );
      expect(
        find.text('Check scope: sender email address · Completed check'),
        findsOneWidget,
      );

      await pumpResult(
        tester,
        result: syntheticResult(riskLevel: RiskLevel.highRisk),
        composition: const CheckComposition(hasMessage: true, hasSender: true),
      );
      expect(
        find.text(
          'Check scope: message and sender email address · Completed check',
        ),
        findsOneWidget,
      );

      await pumpResult(
        tester,
        result: syntheticResult(isPartialAnalysis: true),
        composition: CheckComposition.messageOnly,
        locale: 'el',
      );
      expect(
        find.text('Πεδίο ελέγχου: μήνυμα ή σύνδεσμος · Μερικός έλεγχος'),
        findsOneWidget,
      );
      expect(
        find.byKey(AnalysisResultScreen.incompleteCalloutKey),
        findsOneWidget,
      );
    });

    testWidgets('numbered guidance keeps full approved sentences; privacy '
        'line, advisory and legal access remain', (WidgetTester tester) async {
      await pumpResult(
        tester,
        result: syntheticResult(riskLevel: RiskLevel.caution),
        composition: CheckComposition.messageOnly,
      );
      expect(
        find.text(
          'Pause before tapping any link or replying.',
          findRichText: true,
        ),
        findsOneWidget,
      );
      expect(find.text('1.'), findsOneWidget);
      expect(find.byKey(AnalysisResultScreen.privacyLineKey), findsOneWidget);
      expect(
        find.text(
          'The app does not intentionally save or send the content you check.',
        ),
        findsOneWidget,
      );
      expect(
        find.byKey(AnalysisResultScreen.advisoryWarningKey),
        findsOneWidget,
      );
      expect(
        find.byKey(AnalysisResultScreen.legalInfoButtonKey),
        findsOneWidget,
      );
      expect(find.byKey(SigouraTopBar.legalInfoButtonKey), findsOneWidget);
    });

    // Regression: at 200% and 250% the fixed
    // 22-unit number column split "1." across two lines.
    testWidgets('step numbers stay on one line beside their step at large '
        'text sizes', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      for (final double scale in const <double>[1.0, 2.0, 2.5]) {
        for (final String locale in const <String>['el', 'en']) {
          await pumpResult(
            tester,
            result: syntheticResult(riskLevel: RiskLevel.caution),
            composition: CheckComposition.messageOnly,
            locale: locale,
            textScale: scale,
          );
          final String where = '$locale x$scale';
          expect(tester.takeException(), isNull, reason: where);
          for (final String marker in const <String>['1.', '2.', '3.']) {
            final Finder f = find.text(marker);
            expect(f, findsOneWidget, reason: '$marker $where');
            final double fontSize =
                (tester.widget<Text>(f).style?.fontSize ?? 14) * scale;
            expect(
              tester.getSize(f).height,
              lessThan(fontSize * 1.6),
              reason: '$marker wrapped at $where',
            );
            final Finder row = find.ancestor(of: f, matching: find.byType(Row));
            final Finder step = find.descendant(
              of: row.first,
              matching: find.byType(RichText),
            );
            expect(
              tester.getTopLeft(step.last).dx,
              greaterThanOrEqualTo(tester.getTopRight(f).dx),
              reason: 'step text beside $marker at $where',
            );
          }
        }
      }
    });

    testWidgets('all three tiers use the unmodified runtime risk tokens in '
        'Light and Dark and meet text contrast', (WidgetTester tester) async {
      for (final Brightness b in Brightness.values) {
        final SigouraRiskTokens tokens = b == Brightness.light
            ? SigouraRiskTokens.light
            : SigouraRiskTokens.dark;
        for (final RiskLevel level in RiskLevel.values) {
          final SemanticsHandle handle = tester.ensureSemantics();
          await pumpResult(
            tester,
            result: syntheticResult(riskLevel: level),
            composition: CheckComposition.messageOnly,
            brightness: b,
            locale: 'el',
          );
          final BoxDecoration d =
              tester
                      .widget<Container>(
                        find.byKey(AnalysisResultScreen.riskBannerKey),
                      )
                      .decoration!
                  as BoxDecoration;
          final RiskTierStyle style = tokens.styleFor(level);
          expect(d.color, style.surface, reason: '$b $level');
          expect(
            (d.border! as Border).top,
            BorderSide(
              color: style.border,
              width: level == RiskLevel.noIndicatorsDetected ? 1.5 : 2,
            ),
            reason: '$b $level',
          );
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          handle.dispose();
        }
      }
    });
    testWidgets('approved scope notice appears for every risk level and '
        'check composition in Greek and English, beside the existing '
        'disclosures', (WidgetTester tester) async {
      const Map<String, String> notice = <String, String>{
        'el':
            'Ο έλεγχος εστιάζει σε γνωστές ενδείξεις απάτης και '
            'πλαστοπροσωπίας. Δεν καλύπτει όλες τις ιστοσελίδες του '
            'διαδικτύου ούτε πιστοποιεί την ασφάλειά τους.',
        'en':
            'The check focuses on known indications of scams and '
            'impersonation. It does not cover every website on the internet '
            'or certify website safety.',
      };
      const List<CheckComposition> compositions = <CheckComposition>[
        CheckComposition.messageOnly,
        CheckComposition(hasMessage: false, hasSender: true),
        CheckComposition(hasMessage: true, hasSender: true),
      ];
      for (final String locale in const <String>['el', 'en']) {
        for (final RiskLevel level in RiskLevel.values) {
          for (final CheckComposition composition in compositions) {
            final String reason =
                '$locale $level sender=${composition.hasSender} '
                'message=${composition.hasMessage}';
            await pumpResult(
              tester,
              result: syntheticResult(riskLevel: level),
              composition: composition,
              locale: locale,
            );
            final Finder scope = find.byKey(
              AnalysisResultScreen.scopeNoticeKey,
            );
            expect(scope, findsOneWidget, reason: reason);
            expect(
              tester.widget<Text>(scope).data,
              notice[locale],
              reason: reason,
            );
            for (final Key key in const <Key>[
              AnalysisResultScreen.advisoryWarningKey,
              AnalysisResultScreen.privacyLineKey,
              AnalysisResultScreen.legalInfoButtonKey,
              AnalysisResultScreen.versionFooterKey,
            ]) {
              expect(find.byKey(key), findsOneWidget, reason: '$reason $key');
            }
            // Placed after the advisory warning and before the privacy line.
            expect(
              tester
                  .getTopLeft(
                    find.byKey(AnalysisResultScreen.advisoryWarningKey),
                  )
                  .dy,
              lessThan(tester.getTopLeft(scope).dy),
              reason: reason,
            );
            expect(
              tester.getTopLeft(scope).dy,
              lessThan(
                tester
                    .getTopLeft(find.byKey(AnalysisResultScreen.privacyLineKey))
                    .dy,
              ),
              reason: reason,
            );
          }
        }
      }
    });

    test('Detection Limitations opens with the approved full scope '
        'clarification in Greek and English', () async {
      const Map<String, List<String>> full = <String, List<String>>{
        'el': <String>[
          'Το Σίγουρα; έχει σχεδιαστεί κυρίως για τον εντοπισμό ενδείξεων '
              'απάτης σε μηνύματα, συνδέσμους και διευθύνσεις αποστολέων, '
              'ιδιαίτερα όταν κάποιος προσποιείται ότι εκπροσωπεί τράπεζα, '
              'δημόσιο φορέα, εταιρεία ή γνωστή υπηρεσία.',
          'Δεν ελέγχει όλες τις ιστοσελίδες του διαδικτύου, δεν εξετάζει το '
              'περιεχόμενό τους και δεν αξιολογεί την εγκυρότητα ειδήσεων. Ο '
              'έλεγχος πραγματοποιείται χωρίς σύνδεση στο διαδίκτυο και δεν '
              'πιστοποιεί την ασφάλεια ή τη γνησιότητα ενός μηνύματος ή '
              'συνδέσμου.',
        ],
        'en': <String>[
          'Sigoura is designed primarily to identify indications of scams in '
              'messages, links and sender email addresses, particularly when '
              'someone impersonates a bank, public authority, company or '
              'familiar service.',
          'It does not check every website on the internet, inspect website '
              'content or assess the accuracy of news. Checks are performed '
              'offline and do not certify the safety or authenticity of a '
              'message or link.',
        ],
      };
      for (final String code in const <String>['el', 'en']) {
        final Locale locale = Locale(code);
        final AppLocalizations l10n = await AppLocalizations.delegate.load(
          locale,
        );
        final OfflineLegalDocument limitations =
            buildOfflineLegalDocuments(locale: locale, l10n: l10n).firstWhere(
              (OfflineLegalDocument d) =>
                  d.id == LegalDocumentId.detectionLimitations,
            );
        expect(
          limitations.sections.first.paragraphs.take(2).toList(),
          full[code],
          reason: code,
        );
      }
    });
  });

  group('Light and Dark appearance', () {
    testWidgets('S2 meets text contrast and tap-target guidelines in both '
        'themes and locales', (WidgetTester tester) async {
      _setPhone(tester);
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      for (final Brightness b in Brightness.values) {
        tester.platformDispatcher.platformBrightnessTestValue = b;
        for (final String locale in <String>['el', 'en']) {
          final SemanticsHandle handle = tester.ensureSemantics();
          await tester.pumpWidget(const SizedBox());
          await _pumpApp(tester, locale: locale);
          expect(
            Theme.of(tester.element(find.byType(MainInputScreen))).brightness,
            b,
          );
          await expectLater(tester, meetsGuideline(textContrastGuideline));
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          handle.dispose();
        }
      }
    });
  });
}
