# `sigoura_app`

The Flutter mobile app of [Sigoura (Σίγουρα;)](../README.en.md) for iOS (16.0+) and Android (API 26+). It provides the interface, explicit paste, the optional email sender check and the offline legal documents, and runs the [detection engine](../packages/sigoura_engine/README.md) on the device.

## What the app guarantees, and what it cannot

- **No network use for checks.** The Android release build removes the Internet permission. iOS has no equivalent operating-system switch; the app is built without networking, analytics or crash-reporting libraries.
- **No saved content.** Text you check is not intentionally stored or sent and is not shown back on result screens. State restoration is disabled for input.
- **Three stored settings only:** `disclaimer_accepted`, `disclaimer_accepted_version`, `selected_locale`.
- **Explicit paste only.** The clipboard is read only when you tap a paste control. On iOS the app uses the system paste control.

The operating system, keyboards, clipboard sync, screenshots and backups are outside the app's control.

## Structure

| Path | Role |
| --- | --- |
| `lib/main.dart`, `lib/app_shell.dart` | Start-up, first-launch notice gate, navigation |
| `lib/core/engine_session.dart` | Loads and verifies bundled assets, runs the engine in a bounded worker |
| `lib/core/sender/` | Optional sender check: strict address parsing, domain assessment through a separate bounded engine run, sender reference data |
| `lib/core/clipboard_service.dart`, `lib/widgets/native_paste_control.dart` | User-initiated paste into the message or sender field |
| `lib/core/privacy_lifecycle.dart`, `lib/core/app_preferences.dart` | Discarding in-flight checks and results after an explicit reset (Cancel, Clear, New check); the three stored settings |
| `lib/features/` | Screens: first-launch notice, input, progress, result, legal reader |
| `lib/features/legal/offline_legal_documents.dart` | The legal and limitation texts shown in the app, offline, in Greek and English |
| `lib/features/legal/third_party_licenses.dart` | Third-party licence notices shown in the app |
| `lib/l10n/` | Greek (default) and English strings |
| `lib/theme/` | Light and dark themes and risk colours (red, amber, neutral gray; never green) |
| `assets/engine/`, `assets/sender/` | Bundled rules, PSL, confusables and reference data, verified by SHA-256 at start-up |

The sender address and the message are always checked in **separate** engine runs and combined afterwards; a sender-only check never returns "No indicators detected".

## Build and test

From the repository root:

```sh
cd app
flutter pub get
flutter gen-l10n
dart format --output=none --set-exit-if-changed lib test
flutter analyze --fatal-infos
flutter test
```

The App Store build 1.0.0 (1) was built with Flutter 3.41.5 (stable). The automated tests run with Flutter 3.41.4, which includes Dart 3.11.1.

- Debug and test builds can use a clearly marked synthetic development registry; release and profile builds verify the bundled production reference data and stop checks if verification fails.
- The bundled reference data files are required to build and run the app. They are licensed under CC BY 4.0, not under the Apache License 2.0; see the root [NOTICE](../NOTICE).
- Several assets and test fixtures are pinned by SHA-256. Run the tests on a checkout with LF line endings (on Windows, for example, clone with `git config core.autocrlf false`); CRLF conversion makes some fixture checks fail.
- These commands do not sign the app. The Android release configuration uses debug signing; Android production signing is not set up, and Android is a future release.
- iOS builds require Xcode on macOS.

## Accessibility

The interface is designed to work with the system's larger text sizes and with screen readers (TalkBack and VoiceOver labels), uses large touch targets and high-contrast colours, with every risk level shown by text, icon and colour together. Device testing continues; this is not an accessibility certification.

## Limitations

See [Important limitations](../README.en.md#important-limitations) in the root README and the [detection limitations](https://galensbane.github.io/sigoura-app/en/limitations/) on the official website. System sharing from other apps is not part of the first version.

## Licence

Source code: [Apache License 2.0](../LICENSE). Third-party components and reference data: [NOTICE](../NOTICE). The app icon and launch artwork are not covered by the Apache License 2.0; see [Branding](../BRANDING.en.md). This README: [CC BY 4.0](../LICENSE-DOCS.md).
