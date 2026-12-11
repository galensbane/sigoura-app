// Real-font S2 host for layout assertions (above the fold, wrapping).
//
// The default widget-test font draws every glyph one em wide, roughly twice
// as wide as real Greek or Latin text, so it greatly overstates wrapping and
// height. Above-the-fold checks therefore load the committed Roboto test
// fixture (test/fixtures/fonts/roboto, provenance and licence alongside) under
// a private family and host S2 with that family applied to the text and button
// themes. Synthetic data only.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sigoura_app/app_shell.dart';
import 'package:sigoura_app/core/privacy_lifecycle.dart';
import 'package:sigoura_app/features/analyze/main_input_screen.dart';
import 'package:sigoura_app/l10n/generated/app_localizations.dart';
import 'package:sigoura_app/theme/sigoura_theme.dart';

import 'sender_test_support.dart';

const String kRealTestFontFamily = 'SigouraRealTestText';

/// Directory of the committed test-only Roboto fixture, relative to the app
/// package root (the working directory of `flutter test`).
const String kRealTestFontDirectory = 'test/fixtures/fonts/roboto';

/// Loads Roboto (regular, medium, bold) from the committed test fixture. Fails
/// the test, rather than silently measuring with the test font, when a file
/// is missing.
Future<void> loadRealTestFont() async {
  const String dir = kRealTestFontDirectory;
  final FontLoader loader = FontLoader(kRealTestFontFamily);
  for (final String name in const <String>[
    'roboto-regular.ttf',
    'roboto-medium.ttf',
    'roboto-bold.ttf',
  ]) {
    final File file = File('$dir/$name');
    expect(file.existsSync(), isTrue, reason: 'missing ${file.path}');
    loader.addFont(
      Future<ByteData>.value(ByteData.sublistView(file.readAsBytesSync())),
    );
  }
  await loader.load();
}

ButtonStyle? _withRealFont(ButtonStyle? style) {
  final TextStyle? text = style?.textStyle?.resolve(<WidgetState>{});
  return style?.copyWith(
    textStyle: WidgetStatePropertyAll<TextStyle?>(
      (text ?? const TextStyle()).copyWith(fontFamily: kRealTestFontFamily),
    ),
  );
}

/// [theme] with the real font applied to text and button labels only.
ThemeData withRealTestFont(ThemeData theme) => theme.copyWith(
  textTheme: theme.textTheme.apply(fontFamily: kRealTestFontFamily),
  filledButtonTheme: FilledButtonThemeData(
    style: _withRealFont(theme.filledButtonTheme.style),
  ),
  outlinedButtonTheme: OutlinedButtonThemeData(
    style: _withRealFont(theme.outlinedButtonTheme.style),
  ),
  textButtonTheme: TextButtonThemeData(
    style: _withRealFont(theme.textButtonTheme.style),
  ),
);

/// Pumps S2 alone with the production theme (real font applied), a ready
/// synthetic engine session and the given locale and brightness.
/// [useNativePasteControls] selects the iOS icon-only paste controls.
Future<void> pumpS2WithRealFont(
  WidgetTester tester, {
  required String locale,
  Brightness brightness = Brightness.light,
  bool useNativePasteControls = false,
}) async {
  final ThemeData theme = brightness == Brightness.light
      ? SigouraTheme.light()
      : SigouraTheme.dark();
  await tester.pumpWidget(
    MaterialApp(
      key: UniqueKey(),
      locale: Locale(locale),
      supportedLocales: const <Locale>[Locale('el'), Locale('en')],
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      theme: withRealTestFont(theme),
      home: MainInputScreen(
        onToggleLocale: () {},
        sessionController: PrivacySessionController(),
        engineSession: readyFakeSession(),
        isEngineInitializing: false,
        isSubmittingAnalysis: false,
        onSubmitCheck: (String message, String sender) {},
        appVersion: kAppVersion,
        useNativePasteControls: useNativePasteControls,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Accepts the native paste control's platform-view creation without a
/// native side, so the iOS layout can be measured.
void installNoopPlatformViews() {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        SystemChannels.platform_views,
        (MethodCall call) async => null,
      );
}

void uninstallNoopPlatformViews() {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(SystemChannels.platform_views, null);
}
