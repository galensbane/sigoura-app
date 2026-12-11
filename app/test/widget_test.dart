import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sigoura_app/app_shell.dart';
import 'package:sigoura_app/core/app_preferences.dart';
import 'package:sigoura_app/core/clipboard_service.dart';
import 'package:sigoura_app/core/engine_session.dart';
import 'package:sigoura_app/core/privacy_lifecycle.dart';
import 'package:sigoura_app/features/analyze/analysis_progress_screen.dart';
import 'package:sigoura_app/features/analyze/main_input_screen.dart';
import 'package:sigoura_app/features/disclaimer/disclaimer_screen.dart';
import 'package:sigoura_app/features/legal/legal_screens.dart';
import 'package:sigoura_app/features/legal/offline_legal_documents.dart';
import 'package:sigoura_app/features/legal/third_party_licenses.dart';
import 'package:sigoura_app/features/result/analysis_result_screen.dart';
import 'package:sigoura_app/features/result/evidence_localizer.dart';
import 'package:sigoura_app/l10n/generated/app_localizations.dart';
import 'package:sigoura_app/main.dart';
import 'package:sigoura_app/theme/sigoura_theme.dart';
import 'package:sigoura_engine/sigoura_engine.dart';

class _FakeClipboardReader implements ClipboardReader {
  _FakeClipboardReader([this.nextText]);

  String? nextText;
  int readCallCount = 0;

  @override
  Future<String?> readPlainText() async {
    readCallCount += 1;
    return nextText;
  }
}

class _DelayedClipboardReader implements ClipboardReader {
  final List<Completer<String?>> pendingCompleters = <Completer<String?>>[];

  @override
  Future<String?> readPlainText() {
    final Completer<String?> completer = Completer<String?>();
    pendingCompleters.add(completer);
    return completer.future;
  }
}

class _ControlledAnalysisService implements AnalysisExecutionService {
  _ControlledAnalysisService({VerifiedEngineSession? session})
    : _session =
          session ??
          const VerifiedEngineSession(
            isReadyForChecks: true,
            isMetadataVerified: true,
            isSyntheticDevelopmentData: true,
            isReleaseUnprovisioned: false,
            budgets: ExecutionBudgets.defaultMainApp,
            verifiedOrgDirectory: VerifiedOrganizationDirectory.empty,
            verifiedMetadata: EngineMetadata(
              engineVersion: kSigouraEngineVersion,
              rulesetVersion: '1.0.3-phase1b',
              registryVersion: '0.1.0-synthetic-dev',
              isAnalysisImplemented: true,
              oldestRegistryEntryVerifiedAt: '2026-11-01',
              staleRegistryEntryCount: 0,
            ),
          );

  final VerifiedEngineSession _session;
  final List<
    ({
      AnalysisRequest request,
      AnalysisCancellationToken? token,
      Completer<AnalysisResult> completer,
    })
  >
  pendingRuns =
      <
        ({
          AnalysisRequest request,
          AnalysisCancellationToken? token,
          Completer<AnalysisResult> completer,
        })
      >[];

  @override
  Future<VerifiedEngineSession> initialize() async => _session;

  @override
  Future<AnalysisResult> analyzeBounded(
    AnalysisRequest request, {
    required VerifiedEngineSession session,
    AnalysisCancellationToken? cancellationToken,
  }) {
    final Completer<AnalysisResult> completer = Completer<AnalysisResult>();
    pendingRuns.add((
      request: request,
      token: cancellationToken,
      completer: completer,
    ));
    return completer.future;
  }
}

double _contrastRatio(Color a, Color b) {
  final double lumA = a.computeLuminance();
  final double lumB = b.computeLuminance();
  final double brighter = math.max(lumA, lumB);
  final double darker = math.min(lumA, lumB);
  return (brighter + 0.05) / (darker + 0.05);
}

void main() {
  group('SigouraRiskTokens & system-adaptive theme invariants', () {
    void verifyTokens(String modeName, SigouraRiskTokens tokens) {
      final Map<String, RiskTierStyle> tiers = <String, RiskTierStyle>{
        'highRisk': tokens.highRisk,
        'caution': tokens.caution,
        'noIndicatorsDetected': tokens.noIndicatorsDetected,
      };
      for (final MapEntry<String, RiskTierStyle> entry in tiers.entries) {
        final double ratio = _contrastRatio(
          entry.value.foreground,
          entry.value.surface,
        );
        expect(
          ratio,
          greaterThanOrEqualTo(7.0),
          reason:
              '$modeName ${entry.key} contrast ratio ($ratio) must exceed 7:1',
        );
        expect(entry.value.icon, isNot(Icons.check));
        expect(entry.value.icon, isNot(Icons.check_circle));
        expect(entry.value.icon, isNot(Icons.check_circle_outline));
        expect(entry.value.icon, isNot(Icons.verified));
      }

      final double badgeRatio = _contrastRatio(
        tokens.offlineBadgeForeground,
        tokens.offlineBadgeSurface,
      );
      expect(
        badgeRatio,
        greaterThanOrEqualTo(7.0),
        reason:
            '$modeName offline badge contrast ($badgeRatio) must exceed 7:1',
      );
    }

    test('Light Mode tokens meet WCAG AAA (>= 7:1) and forbid checkmarks', () {
      verifyTokens('Light', SigouraRiskTokens.light);
    });

    test('Dark Mode tokens meet WCAG AAA (>= 7:1) and forbid checkmarks', () {
      verifyTokens('Dark', SigouraRiskTokens.dark);
    });

    testWidgets(
      'uses strictly system-adaptive Light and Dark Mode without manual theme toggle',
      (WidgetTester tester) async {
        tester.platformDispatcher.platformBrightnessTestValue =
            Brightness.light;
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

        await tester.pumpWidget(
          SigouraApp(preferencesStore: InMemoryPreferencesStore()),
        );
        await tester.pumpAndSettle();

        Scaffold scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
        expect(
          Theme.of(tester.element(find.byType(Scaffold))).brightness,
          Brightness.light,
        );
        expect(
          Theme.of(
            tester.element(find.byType(Scaffold)),
          ).scaffoldBackgroundColor,
          const Color(0xFFFAF8FF),
        );
        expect(find.byIcon(Icons.dark_mode), findsNothing);
        expect(find.byIcon(Icons.light_mode), findsNothing);

        tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
        tester.binding.handlePlatformBrightnessChanged();
        await tester.pumpAndSettle();

        scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
        expect(scaffold, isNotNull);
        expect(
          Theme.of(tester.element(find.byType(Scaffold))).brightness,
          Brightness.dark,
        );
        expect(
          Theme.of(
            tester.element(find.byType(Scaffold)),
          ).scaffoldBackgroundColor,
          const Color(0xFF191625),
        );
      },
    );
  });

  group('ARB localization completeness & safety copy audit (AC-UX-01/03)', () {
    /// Contextual copy validator per `AC-UX-01`: rejects misleading affirmative
    /// safety claims and fabricated percentages while permitting honest
    /// negative caveats and false-positive educational explanations.
    bool hasForbiddenAffirmativeSafetyClaim(String text) {
      final List<RegExp> unconditionalBans = <RegExp>[
        RegExp(r'\bverified safe\b', caseSensitive: false),
        RegExp(r'\btrusted message\b', caseSensitive: false),
        RegExp(r'\bscam-free\b', caseSensitive: false),
        RegExp(r'\b100%\s*secure\b', caseSensitive: false),
        RegExp(
          r'\b\d{1,3}%\s*(safe|scam|accurate|ασφαλές|απάτη)\b',
          caseSensitive: false,
        ),
        RegExp(r'επιβεβαιωμένα ασφαλές', caseSensitive: false),
        RegExp(r'αξιόπιστο μήνυμα', caseSensitive: false),
        RegExp(r'γνήσιο μήνυμα', caseSensitive: false),
        RegExp(r'χωρίς απάτη', caseSensitive: false),
        RegExp(r'100%\s*ασφαλές', caseSensitive: false),
        RegExp(r'εγγυημένα ασφαλές', caseSensitive: false),
        RegExp(
          r'^\s*(safe|ασφαλές|ασφαλές μήνυμα|νόμιμο μήνυμα|legitimate message)\s*[.!]*$',
          caseSensitive: false,
        ),
      ];
      for (final RegExp pattern in unconditionalBans) {
        if (pattern.hasMatch(text)) {
          return true;
        }
      }

      // Context-sensitive check for "legitimate message" / "νόμιμο μήνυμα" /
      // "ασφαλές μήνυμα": permitted only in false-positive warnings ("ως ύποπτο
      // ένα νόμιμο μήνυμα" / "warnings on legitimate messages") or explicit
      // negations ("δεν ... ασφαλές").
      final RegExp contextualPhrases = RegExp(
        r'(\blegitimate message\b|νόμιμο μήνυμα|ασφαλές μήνυμα)',
        caseSensitive: false,
      );
      final RegExp wronglyFlagObject = RegExp(
        r'(\bwrongly flag (a |an )?|επισημάνει εσφαλμένα (ένα )?)$',
        caseSensitive: false,
      );
      for (final RegExpMatch match in contextualPhrases.allMatches(text)) {
        final int start = math.max(0, match.start - 45);
        final int end = math.min(text.length, match.end + 45);
        final String window = text.substring(start, end).toLowerCase();
        final bool isNegatedOrFalsePositiveExplanation =
            window.contains('δεν ') ||
            window.contains('ούτε ') ||
            window.contains('μην ') ||
            window.contains('ύποπτο') ||
            window.contains('ψευδώς θετικ') ||
            window.contains('not ') ||
            window.contains('never ') ||
            window.contains('false positive') ||
            window.contains('warnings on') ||
            window.contains('may be flagged') ||
            window.contains('may be shown as') ||
            window.contains('επισημανθεί') ||
            window.contains('να εμφανιστεί με');
        // Disclaimer wording: allowed only when the phrase is the
        // direct object of the false-positive verb ("may wrongly flag a
        // legitimate message"), not anywhere within the window.
        final bool isObjectOfWronglyFlag = wronglyFlagObject.hasMatch(
          text.substring(0, match.start),
        );
        if (!isNegatedOrFalsePositiveExplanation && !isObjectOfWronglyFlag) {
          return true;
        }
      }
      return false;
    }

    test(
      'contextual AC-UX-01 validator catches affirmative claims and allows negative caveats',
      () {
        expect(hasForbiddenAffirmativeSafetyClaim('Ασφαλές μήνυμα'), isTrue);
        expect(
          hasForbiddenAffirmativeSafetyClaim('Αυτό είναι νόμιμο μήνυμα.'),
          isTrue,
        );
        expect(
          hasForbiddenAffirmativeSafetyClaim('This is a legitimate message.'),
          isTrue,
        );
        expect(hasForbiddenAffirmativeSafetyClaim('Verified safe'), isTrue);
        expect(hasForbiddenAffirmativeSafetyClaim('98% safe'), isTrue);

        expect(
          hasForbiddenAffirmativeSafetyClaim(
            'Αυτό δεν σημαίνει ότι το μήνυμα είναι σίγουρα ασφαλές.',
          ),
          isFalse,
        );
        expect(
          hasForbiddenAffirmativeSafetyClaim(
            'επισημανθεί ως ύποπτο ένα νόμιμο μήνυμα (ψευδώς θετικό αποτέλεσμα)',
          ),
          isFalse,
        );
        // Approved disclaimer wording (false-positive explanation).
        expect(
          hasForbiddenAffirmativeSafetyClaim(
            'Η εφαρμογή ενδέχεται να μην αναγνωρίσει μια απάτη ή να επισημάνει εσφαλμένα ένα νόμιμο μήνυμα, σύνδεσμο ή αποστολέα.',
          ),
          isFalse,
        );
        expect(
          hasForbiddenAffirmativeSafetyClaim(
            'The app may fail to recognise a scam or may wrongly flag a legitimate message, link or sender.',
          ),
          isFalse,
        );
        expect(
          hasForbiddenAffirmativeSafetyClaim('Αυτό είναι νόμιμο μήνυμα.'),
          isTrue,
        );
        // The false-positive wording elsewhere in the window does
        // not excuse an unrelated affirmative claim.
        expect(
          hasForbiddenAffirmativeSafetyClaim(
            'This is a legitimate message. Apps can wrongly flag it.',
          ),
          isTrue,
        );
        expect(
          hasForbiddenAffirmativeSafetyClaim(
            'Αυτό είναι νόμιμο μήνυμα. Μπορεί να το επισημάνει εσφαλμένα.',
          ),
          isTrue,
        );
      },
    );

    test('Greek and English ARB files have matching keys and safe copy', () {
      final Map<String, dynamic> elDecoded =
          jsonDecode(File('lib/l10n/app_el.arb').readAsStringSync())
              as Map<String, dynamic>;
      final Map<String, dynamic> enDecoded =
          jsonDecode(File('lib/l10n/app_en.arb').readAsStringSync())
              as Map<String, dynamic>;

      final Set<String> elKeys = elDecoded.keys
          .where((String k) => !k.startsWith('@'))
          .toSet();
      final Set<String> enKeys = enDecoded.keys
          .where((String k) => !k.startsWith('@'))
          .toSet();
      expect(elKeys, equals(enKeys));

      for (final MapEntry<String, Map<String, dynamic>> bundle
          in <String, Map<String, dynamic>>{
            'app_el.arb': elDecoded,
            'app_en.arb': enDecoded,
          }.entries) {
        for (final String key in elKeys) {
          final Object? rawVal = bundle.value[key];
          expect(rawVal, isA<String>(), reason: '${bundle.key} -> $key');
          final String value = (rawVal as String).trim();
          expect(value, isNotEmpty, reason: '${bundle.key} -> $key is empty');
          expect(
            hasForbiddenAffirmativeSafetyClaim(value),
            isFalse,
            reason:
                '${bundle.key} key "$key" contains forbidden affirmative safety claim: $value',
          );
        }
      }

      // Mandatory honest negative caveats remain preserved.
      expect(
        elDecoded['riskNoIndicatorsCaveat'],
        'Αυτό δεν σημαίνει ότι το μήνυμα είναι σίγουρα ασφαλές.',
      );
      expect(
        enDecoded['riskNoIndicatorsCaveat'],
        'This does not mean the message is guaranteed safe.',
      );
    });

    test(
      'all 7 offline legal documents exist in EL & EN with the accepted LEG-02 structure, manifest-matched notices and safe copy',
      () async {
        const Map<LegalDocumentId, int> expectedSectionCounts =
            <LegalDocumentId, int>{
              LegalDocumentId.detectionLimitations: 4,
              LegalDocumentId.userDisclaimer: 4,
              LegalDocumentId.termsOfUse: 11,
              LegalDocumentId.privacyPolicy: 10,
              LegalDocumentId.limitationOfLiability: 4,
              LegalDocumentId.openSourceLicenses: 6,
              LegalDocumentId.vulnerabilityDisclosure: 4,
            };

        for (final Locale locale in const <Locale>[
          Locale('el'),
          Locale('en'),
        ]) {
          final AppLocalizations l10n = await AppLocalizations.delegate.load(
            locale,
          );
          final List<OfflineLegalDocument> docs = buildOfflineLegalDocuments(
            locale: locale,
            l10n: l10n,
          );
          expect(docs, hasLength(7));
          expect(
            docs.map((OfflineLegalDocument d) => d.id).toList(),
            equals(LegalDocumentId.values),
          );
          for (final OfflineLegalDocument doc in docs) {
            expect(doc.title.trim(), isNotEmpty);
            expect(doc.versionStatus.trim(), isNotEmpty);
            expect(
              doc.sections,
              hasLength(expectedSectionCounts[doc.id]),
              reason: '${locale.languageCode} ${doc.id} section count mismatch',
            );
            for (final LegalDocumentSection section in doc.sections) {
              expect(section.heading.trim(), isNotEmpty);
              expect(section.paragraphs, isNotEmpty);
              for (final String paragraph in <String>[
                ...section.paragraphs,
                ...section.bullets,
              ]) {
                expect(
                  hasForbiddenAffirmativeSafetyClaim(paragraph),
                  isFalse,
                  reason:
                      '${locale.languageCode} ${doc.id} contains forbidden affirmative safety claim: $paragraph',
                );
              }
            }
          }

          // Verify the accepted LEG-02 document structure.
          final OfflineLegalDocument limitations = docs.firstWhere(
            (OfflineLegalDocument d) =>
                d.id == LegalDocumentId.detectionLimitations,
          );
          expect(limitations.sections[2].bullets, hasLength(11));
          expect(limitations.sections[3].bullets, hasLength(4));

          // Unsupported languages: Latin-script text in an unsupported
          // language is not always recognized and need not produce a warning
          // (reproduction: "No tengo noticias." ->
          // NO_INDICATORS_DETECTED). The copy must not promise "Caution".
          final String languageBullet = limitations.sections[2].bullets[5];
          final bool isGreekDoc = locale.languageCode == 'el';
          expect(
            languageBullet,
            contains(
              isGreekDoc
                  ? 'δεν αναγνωρίζονται πάντα και μπορεί να μην εμφανίσουν προειδοποίηση'
                  : 'is not always recognized and may not produce a warning',
            ),
          );
          expect(
            languageBullet,
            contains(isGreekDoc ? 'λατινικούς χαρακτήρες' : 'Latin characters'),
          );
          expect(
            languageBullet,
            isNot(contains(isGreekDoc ? 'συντηρητικά' : 'conservatively')),
          );

          final OfflineLegalDocument privacy = docs.firstWhere(
            (OfflineLegalDocument d) => d.id == LegalDocumentId.privacyPolicy,
          );
          expect(
            privacy.sections[7].paragraphs.join(' ').contains('dpa.gr'),
            isTrue,
          );

          // LS-5: specific obsolete or inaccurate claims are absent (exact
          // phrases only; no blanket word bans) and no bracketed placeholder
          // is shown in runtime legal text.
          final String allText = docs
              .expand(
                (OfflineLegalDocument d) => <String>[
                  d.title,
                  d.subtitle,
                  d.versionStatus,
                  for (final LegalDocumentSection s in d.sections) ...<String>[
                    s.heading,
                    ...s.paragraphs,
                    ...s.bullets,
                  ],
                ],
              )
              .join('\n');
          for (final String obsolete in const <String>[
            'Share Extension',
            'ACTION_SEND',
            'Share-Entry',
            'Εισόδου Κοινοποίησης',
            'διεπαφών κοινοποίησης συστήματος',
            'system share interfaces',
            '1.1.0 — 45',
            'Our Commitment',
            'Δέσμευση & Ενδεικτικοί Χρόνοι',
            'Within 5 business days',
            'Εντός 5 εργάσιμων ημερών',
            'crash telemetry',
            'τηλεμετρία καταρρεύσεων',
            'PGP',
            'bundle/package identifier',
            'αναγνωριστικό πακέτου',
          ]) {
            expect(
              allText.contains(obsolete),
              isFalse,
              reason: '${locale.languageCode} still contains "$obsolete"',
            );
          }
          expect(
            RegExp(r'\[[^\]]*\]').hasMatch(allText),
            isFalse,
            reason: '${locale.languageCode} contains a bracketed placeholder',
          );

          // LS-6: the licences document matches the bundled manifests.
          final OfflineLegalDocument licences = docs.firstWhere(
            (OfflineLegalDocument d) =>
                d.id == LegalDocumentId.openSourceLicenses,
          );
          final String licencesText = licences.sections
              .expand(
                (LegalDocumentSection s) => <String>[
                  ...s.paragraphs,
                  ...s.bullets,
                ],
              )
              .join(' ');
          final Map<String, dynamic> registry =
              jsonDecode(
                    File(
                      'assets/engine/gr_trusted_domains.v1.json',
                    ).readAsStringSync(),
                  )
                  as Map<String, dynamic>;
          final List<dynamic> entries = registry['entries'] as List<dynamic>;
          final int hostCount = entries.fold<int>(
            0,
            (int sum, dynamic e) =>
                sum +
                ((e as Map<String, dynamic>)['exactHosts'] as List).length,
          );
          final int bankCount = entries
              .where(
                (dynamic e) =>
                    (e as Map<String, dynamic>)['category'] == 'banking',
              )
              .length;
          final Map<String, dynamic> senderManifest =
              (jsonDecode(
                        File(
                          'assets/sender/SENDER_DATASETS_MANIFEST.json',
                        ).readAsStringSync(),
                      )
                      as Map<String, dynamic>)['datasets'][0]
                  as Map<String, dynamic>;
          final Map<String, dynamic> sender =
              jsonDecode(
                    File(
                      'assets/sender/gr_sender_domains.v1.json',
                    ).readAsStringSync(),
                  )
                  as Map<String, dynamic>;
          final List<dynamic> engineDatasets =
              (jsonDecode(
                        File(
                          '../packages/sigoura_engine/data/DATASETS_MANIFEST.json',
                        ).readAsStringSync(),
                      )
                      as Map<String, dynamic>)['datasets']
                  as List<dynamic>;
          Map<String, dynamic> dataset(String id) =>
              engineDatasets.firstWhere(
                    (dynamic d) =>
                        (d as Map<String, dynamic>)['datasetId'] == id,
                  )
                  as Map<String, dynamic>;
          for (final String fact in <String>[
            kSigouraEngineVersion,
            dataset('sigoura_ruleset_v1')['version'] as String,
            dataset('sigoura_gr_trusted_domains_v1')['version'] as String,
            registry['registryVersion'] as String,
            registry['schemaVersion'] as String,
            '${entries.length}',
            '$hostCount',
            '$bankCount',
            senderManifest['version'] as String,
            sender['datasetVersion'] as String,
            '${(sender['entries'] as List<dynamic>).length}',
          ]) {
            expect(
              licencesText.contains(fact),
              isTrue,
              reason: '${locale.languageCode} licences lacks "$fact"',
            );
          }
          // The project's dataset compilation is CC BY 4.0,
          // with the third-party rights carve-out stated once.
          expect(
            dataset('sigoura_gr_trusted_domains_v1')['licenseId'],
            'CC-BY-4.0',
          );
          expect(senderManifest['licenseId'], 'CC-BY-4.0');
          expect(licencesText.contains('NOASSERTION'), isFalse);
          expect(RegExp('CC BY 4.0').allMatches(licencesText).length, 3);
          expect(licencesText.contains('Michael Ntamoulakis'), isTrue);
        }
      },
    );

    test(
      'displayed kAppVersion matches packaged pubspec.yaml version and iOS PrivacyInfo.xcprivacy is wired into Runner resources',
      () {
        final String pubspecContent = File('pubspec.yaml').readAsStringSync();
        final RegExpMatch? versionMatch = RegExp(
          r'^version:\s*(\S+)',
          multiLine: true,
        ).firstMatch(pubspecContent);
        expect(versionMatch, isNotNull);
        expect(kAppVersion, equals(versionMatch!.group(1)));

        final File xcprivacyFile = File('ios/Runner/PrivacyInfo.xcprivacy');
        expect(xcprivacyFile.existsSync(), isTrue);
        final String xcprivacyXml = xcprivacyFile.readAsStringSync();
        expect(xcprivacyXml.contains('<key>NSPrivacyTracking</key>'), isTrue);
        expect(
          xcprivacyXml.contains('NSPrivacyAccessedAPICategoryUserDefaults'),
          isTrue,
        );
        expect(xcprivacyXml.contains('<string>CA92.1</string>'), isTrue);

        final String pbxproj = File(
          'ios/Runner.xcodeproj/project.pbxproj',
        ).readAsStringSync();
        expect(
          pbxproj.contains(
            'PrivacyInfo.xcprivacy in Resources */ = {isa = PBXBuildFile;',
          ),
          isTrue,
        );
        expect(
          pbxproj.contains(
            '/* PrivacyInfo.xcprivacy */ = {isa = PBXFileReference;',
          ),
          isTrue,
        );
        expect(
          RegExp(
            r'97C146F01CF9000F007C117D /\* Runner \*/ = \{[\s\S]*?PrivacyInfo\.xcprivacy[\s\S]*?\};',
          ).hasMatch(pbxproj),
          isTrue,
        );
        expect(
          RegExp(
            r'97C146EC1CF9000F007C117D /\* Resources \*/ = \{[\s\S]*?PrivacyInfo\.xcprivacy in Resources[\s\S]*?\};',
          ).hasMatch(pbxproj),
          isTrue,
        );
      },
    );

    test('initial iOS release targets iPhone only in every build configuration '
        '(Debug, Release and Profile)', () {
      final String pbxproj = File(
        'ios/Runner.xcodeproj/project.pbxproj',
      ).readAsStringSync();
      final List<String> families = RegExp(
        r'TARGETED_DEVICE_FAMILY = ([^;]+);',
      ).allMatches(pbxproj).map((RegExpMatch m) => m.group(1)!).toList();
      // Debug, Release and Profile project configurations.
      expect(families, <String>['1', '1', '1']);
      expect(
        RegExp(r'IPHONEOS_DEPLOYMENT_TARGET = 16\.0;').allMatches(pbxproj),
        hasLength(3),
      );
      final String infoPlist = File('ios/Runner/Info.plist').readAsStringSync();
      expect(infoPlist.contains('~ipad'), isFalse);
      expect(infoPlist.contains('<key>LSRequiresIPhoneOS</key>'), isTrue);
    });
  });

  group('Three-key preference persistence & MethodChannel fail-closed tests', () {
    test(
      'InMemoryPreferencesStore enforces strict 3-key allowlist and valid locales',
      () async {
        expect(
          () => InMemoryPreferencesStore(
            initialValues: <String, Object?>{'user_message': 'forbidden'},
          ),
          throwsArgumentError,
        );

        final InMemoryPreferencesStore store = InMemoryPreferencesStore();
        final AppPreferencesSnapshot initial = await store.load();
        expect(initial.disclaimerAccepted, isFalse);
        expect(initial.disclaimerAcceptedVersion, isNull);
        expect(initial.selectedLocaleCode, 'el');

        expect(() => store.saveSelectedLocale('fr'), throwsArgumentError);
        expect(
          () => store.saveDisclaimerAcceptance(version: '   '),
          throwsArgumentError,
        );

        await store.saveSelectedLocale('en');
        await store.saveDisclaimerAcceptance(version: '1.0.0-draft');
        expect(store.rawStorage.keys.toSet(), equals(kApprovedPreferenceKeys));

        final AppPreferencesSnapshot saved = await store.load();
        expect(saved.isDisclaimerCurrent('1.0.0-draft'), isTrue);
        expect(saved.isDisclaimerCurrent('1.1.0-draft'), isFalse);
        expect(saved.isVersionMismatchRePrompt('1.1.0-draft'), isTrue);
        expect(saved.selectedLocaleCode, 'en');

        await store.clearDisclaimerAcceptance();
        final AppPreferencesSnapshot cleared = await store.load();
        expect(cleared.disclaimerAccepted, isFalse);
        expect(cleared.disclaimerAcceptedVersion, isNull);
        expect(cleared.selectedLocaleCode, 'en');
      },
    );

    test(
      'MethodChannelPreferencesStore round-trips approved keys and fails closed on errors/corruption',
      () async {
        TestWidgetsFlutterBinding.ensureInitialized();
        const MethodChannel channel = MethodChannel(
          MethodChannelPreferencesStore.channelName,
        );
        final Map<String, Object?> mockNativeMap = <String, Object?>{};
        bool throwPlatformError = false;

        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, (MethodCall call) async {
              if (throwPlatformError) {
                throw PlatformException(
                  code: 'IO_ERROR',
                  message: 'disk error',
                );
              }
              switch (call.method) {
                case 'readPreferences':
                  return Map<String, Object?>.of(mockNativeMap);
                case 'writeDisclaimerAcceptance':
                  final Map<Object?, Object?> args =
                      call.arguments as Map<Object?, Object?>;
                  mockNativeMap[kPrefDisclaimerAccepted] = true;
                  mockNativeMap[kPrefDisclaimerAcceptedVersion] =
                      args['version'];
                  return null;
                case 'clearDisclaimerAcceptance':
                  mockNativeMap[kPrefDisclaimerAccepted] = false;
                  mockNativeMap.remove(kPrefDisclaimerAcceptedVersion);
                  return null;
                case 'writeSelectedLocale':
                  final Map<Object?, Object?> args =
                      call.arguments as Map<Object?, Object?>;
                  mockNativeMap[kPrefSelectedLocale] = args['locale'];
                  return null;
                default:
                  return null;
              }
            });
        addTearDown(() {
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(channel, null);
        });

        const MethodChannelPreferencesStore store =
            MethodChannelPreferencesStore();

        // Corrupted state: accepted=true without version + invalid locale + unexpected key.
        mockNativeMap[kPrefDisclaimerAccepted] = true;
        mockNativeMap[kPrefDisclaimerAcceptedVersion] = '';
        mockNativeMap[kPrefSelectedLocale] = 'de';
        mockNativeMap['unapproved_extra'] = 'ignored';

        final AppPreferencesSnapshot corrupted = await store.load();
        expect(corrupted.disclaimerAccepted, isFalse);
        expect(corrupted.disclaimerAcceptedVersion, isNull);
        expect(corrupted.selectedLocaleCode, 'el');

        // Valid writes round-trip cleanly.
        mockNativeMap.clear();
        await store.saveDisclaimerAcceptance(version: '1.0.0-draft');
        await store.saveSelectedLocale('en');
        expect(mockNativeMap.keys.toSet(), equals(kApprovedPreferenceKeys));

        final AppPreferencesSnapshot valid = await store.load();
        expect(valid.isDisclaimerCurrent('1.0.0-draft'), isTrue);
        expect(valid.selectedLocaleCode, 'en');

        // Platform error fails closed to conservative defaults (never bypasses gate).
        throwPlatformError = true;
        final AppPreferencesSnapshot onError = await store.load();
        expect(onError.disclaimerAccepted, isFalse);
        expect(onError.selectedLocaleCode, 'el');
      },
    );
  });

  group('Mandatory DisclaimerGate, version mismatch, refusal & locale flows', () {
    testWidgets(
      'launches unconditionally in Greek even when OS locale is English, blocks shell until accepted, and exposes no working analysis path',
      (WidgetTester tester) async {
        tester.platformDispatcher.localesTestValue = const <Locale>[
          Locale('en', 'US'),
        ];
        addTearDown(tester.platformDispatcher.clearLocalesTestValue);

        final InMemoryPreferencesStore store = InMemoryPreferencesStore();
        await tester.pumpWidget(
          SigouraApp(
            preferencesStore: store,
            analysisService: _ControlledAnalysisService(),
          ),
        );
        await tester.pumpAndSettle();

        // Greek-first unconditional default on S1 Disclaimer screen.
        expect(find.byType(DisclaimerScreen), findsOneWidget);
        expect(find.byType(SigouraShellScreen), findsNothing);
        expect(
          find.text('Ενημέρωση χρήστη και αποποίηση ευθύνης'),
          findsOneWidget,
        );
        expect(find.textContaining('Προκαταρκτικό'), findsNothing);

        // Toggle to English on S1 and verify persistence of selected_locale only.
        await tester.tap(find.text('EN'));
        await tester.pumpAndSettle();
        expect(find.text('User information and disclaimer'), findsOneWidget);
        expect(store.rawStorage, <String, Object?>{'selected_locale': 'en'});

        // Toggle back to Greek (`ΕΛ`).
        await tester.tap(find.text('ΕΛ'));
        await tester.pumpAndSettle();
        expect(
          find.text('Ενημέρωση χρήστη και αποποίηση ευθύνης'),
          findsOneWidget,
        );
        expect(store.rawStorage, <String, Object?>{'selected_locale': 'el'});

        // Explicitly accept the disclaimer.
        final Finder acceptBtn = find.byKey(DisclaimerScreen.acceptButtonKey);
        await tester.ensureVisible(acceptBtn);
        await tester.pumpAndSettle();
        await tester.tap(acceptBtn);
        await tester.pumpAndSettle();

        // Transitions to Modern Trust S2 Main Input Screen; persists only approved 3 keys.
        expect(find.byType(SigouraShellScreen), findsOneWidget);
        expect(find.byType(MainInputScreen), findsOneWidget);
        expect(find.text('Πριν πατήσεις, έλεγξε.'), findsOneWidget);
        expect(
          find.text('Μη παραγωγικά συνθετικά δεδομένα ανάπτυξης'),
          findsOneWidget,
        );
        // Check CTA is disabled while input is empty and no placeholder check exists.
        final FilledButton checkButton = tester.widget<FilledButton>(
          find.byKey(MainInputScreen.checkButtonKey),
        );
        expect(checkButton.onPressed, isNull);
        expect(
          find.text('Δοκιμή ελέγχου (προσωρινή λειτουργία)'),
          findsNothing,
        );
        expect(store.rawStorage.keys.toSet(), equals(kApprovedPreferenceKeys));
        expect(store.rawStorage[kPrefDisclaimerAccepted], isTrue);
        expect(
          store.rawStorage[kPrefDisclaimerAcceptedVersion],
          kCurrentDisclaimerVersion,
        );
      },
    );

    testWidgets(
      'invalidates prior acceptance and shows version-update notice when disclaimer version changes',
      (WidgetTester tester) async {
        final InMemoryPreferencesStore store = InMemoryPreferencesStore(
          initialValues: <String, Object?>{
            kPrefDisclaimerAccepted: true,
            kPrefDisclaimerAcceptedVersion: '0.9.0-draft',
            kPrefSelectedLocale: 'el',
          },
        );

        await tester.pumpWidget(
          SigouraApp(
            preferencesStore: store,
            requiredDisclaimerVersion: '1.0.0-draft',
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(DisclaimerScreen), findsOneWidget);
        expect(find.byType(SigouraShellScreen), findsNothing);
        expect(find.text('Η ενημέρωση άλλαξε'), findsOneWidget);
        expect(find.textContaining('1.0.0-draft'), findsWidgets);
      },
    );

    testWidgets(
      'handles explicit refusal and system Back without bypassing gate on Android and iOS',
      (WidgetTester tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        int androidExitCalls = 0;
        final PrivacySessionController sessionController =
            PrivacySessionController();
        final InMemoryPreferencesStore store = InMemoryPreferencesStore(
          initialValues: <String, Object?>{
            kPrefDisclaimerAccepted: true,
            kPrefDisclaimerAcceptedVersion: '0.9.0-draft',
            kPrefSelectedLocale: 'en',
          },
        );

        await tester.pumpWidget(
          SigouraApp(
            preferencesStore: store,
            requiredDisclaimerVersion: '1.0.0-draft',
            sessionController: sessionController,
            onAndroidExitRequested: () async {
              androidExitCalls += 1;
            },
          ),
        );
        await tester.pumpAndSettle();
        expect(sessionController.sessionEpoch, 0);

        // Tap Decline on Android -> clears prior version acceptance, preserves
        // selected_locale, increments sessionEpoch, shows refusal notice, and
        // requests Activity exit.
        final Finder declineBtn = find.byKey(DisclaimerScreen.declineButtonKey);
        await tester.ensureVisible(declineBtn);
        await tester.pumpAndSettle();
        await tester.tap(declineBtn);
        await tester.pumpAndSettle();

        expect(find.byType(DisclaimerDeclinedScreen), findsOneWidget);
        expect(find.byType(SigouraShellScreen), findsNothing);
        expect(
          find.text('Acknowledgement needed to use Sigoura'),
          findsOneWidget,
        );
        expect(androidExitCalls, 1);
        expect(sessionController.sessionEpoch, 1);
        expect(store.rawStorage[kPrefDisclaimerAccepted], isFalse);
        expect(
          store.rawStorage.containsKey(kPrefDisclaimerAcceptedVersion),
          isFalse,
        );
        expect(store.rawStorage[kPrefSelectedLocale], 'en');

        // Return to disclaimer and simulate system Back on iOS -> no exit call,
        // stays blocked on refusal screen.
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        await tester.tap(find.byKey(DisclaimerDeclinedScreen.returnButtonKey));
        await tester.pumpAndSettle();
        expect(find.byType(DisclaimerScreen), findsOneWidget);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byType(DisclaimerDeclinedScreen), findsOneWidget);
        expect(find.byType(SigouraShellScreen), findsNothing);
        expect(androidExitCalls, 1);
        expect(sessionController.sessionEpoch, 2);

        debugDefaultTargetPlatformOverride = null;
      },
    );
  });

  group('Offline Legal & Limitations access before and after acceptance (S5)', () {
    testWidgets(
      'opens full offline legal documents before disclaimer acceptance and returns cleanly without accepting',
      (WidgetTester tester) async {
        final InMemoryPreferencesStore store = InMemoryPreferencesStore();
        await tester.pumpWidget(SigouraApp(preferencesStore: store));
        await tester.pumpAndSettle();

        final Finder readLegalBtn = find.byKey(
          DisclaimerScreen.readLegalButtonKey,
        );
        await tester.ensureVisible(readLegalBtn);
        await tester.pumpAndSettle();
        await tester.tap(readLegalBtn);
        await tester.pumpAndSettle();

        expect(find.byType(LegalHubScreen), findsOneWidget);
        expect(
          find.text('Τι δεν μπορεί να ελέγξει η εφαρμογή'),
          findsOneWidget,
        );
        expect(find.text('Όροι Χρήσης'), findsOneWidget);
        expect(find.text('Πολιτική Απορρήτου'), findsOneWidget);

        // Open Detection Limitations document and switch language live to EN.
        await tester.tap(find.text('Τι δεν μπορεί να ελέγξει η εφαρμογή'));
        await tester.pumpAndSettle();
        expect(find.byType(LegalDocumentReaderScreen), findsOneWidget);
        expect(find.text('2. Τι δεν κάνει η Εφαρμογή'), findsOneWidget);

        await tester.tap(find.text('EN'));
        await tester.pumpAndSettle();
        expect(find.text('2. What the App does not do'), findsOneWidget);

        // Pop back to Hub and back to S1 Disclaimer -> still NOT accepted!
        await tester.tap(find.byIcon(Icons.arrow_back_rounded));
        await tester.pumpAndSettle();
        expect(find.byType(LegalHubScreen), findsOneWidget);

        await tester.tap(find.byIcon(Icons.arrow_back_rounded));
        await tester.pumpAndSettle();
        expect(find.byType(DisclaimerScreen), findsOneWidget);
        expect(find.byType(SigouraShellScreen), findsNothing);
        expect(store.rawStorage[kPrefDisclaimerAccepted], isNull);
      },
    );

    testWidgets(
      'opens the offline third-party licence page from Licences & Notices before and after acceptance without changing the gate',
      (WidgetTester tester) async {
        registerBundledThirdPartyLicenses();
        final InMemoryPreferencesStore store = InMemoryPreferencesStore();
        await tester.pumpWidget(
          SigouraApp(
            preferencesStore: store,
            analysisService: _ControlledAnalysisService(),
          ),
        );
        await tester.pumpAndSettle();

        Future<void> openLicencesAndReturnToHub() async {
          expect(find.byType(LegalHubScreen), findsOneWidget);
          await tester.ensureVisible(find.text('Άδειες & Σημειώσεις'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Άδειες & Σημειώσεις'));
          await tester.pumpAndSettle();
          expect(find.byType(LegalDocumentReaderScreen), findsOneWidget);

          final Finder licencesBtn = find.byKey(
            LegalDocumentReaderScreen.thirdPartyLicensesButtonKey,
          );
          await tester.ensureVisible(licencesBtn);
          await tester.pumpAndSettle();
          expect(find.text('Προβολή αδειών τρίτων'), findsOneWidget);
          await tester.tap(licencesBtn);
          await tester.pumpAndSettle();
          expect(find.byType(LicensePage), findsOneWidget);

          // Return from the licence page to the same legal document.
          await tester.tap(find.byType(BackButton));
          await tester.pumpAndSettle();
          expect(find.byType(LicensePage), findsNothing);
          expect(find.byType(LegalDocumentReaderScreen), findsOneWidget);

          await tester.tap(find.byIcon(Icons.arrow_back_rounded));
          await tester.pumpAndSettle();
          expect(find.byType(LegalHubScreen), findsOneWidget);
        }

        // Before acceptance: S1 -> legal hub -> licences -> licence page.
        final Finder readLegalBtn = find.byKey(
          DisclaimerScreen.readLegalButtonKey,
        );
        await tester.ensureVisible(readLegalBtn);
        await tester.pumpAndSettle();
        await tester.tap(readLegalBtn);
        await tester.pumpAndSettle();
        await openLicencesAndReturnToHub();

        await tester.tap(find.byIcon(Icons.arrow_back_rounded));
        await tester.pumpAndSettle();
        expect(find.byType(DisclaimerScreen), findsOneWidget);
        expect(find.byType(SigouraShellScreen), findsNothing);
        expect(store.rawStorage[kPrefDisclaimerAccepted], isNull);

        // Accept, then reach the same page from the shell.
        final Finder acceptBtn = find.byKey(DisclaimerScreen.acceptButtonKey);
        await tester.ensureVisible(acceptBtn);
        await tester.pumpAndSettle();
        await tester.tap(acceptBtn);
        await tester.pumpAndSettle();
        expect(find.byType(SigouraShellScreen), findsOneWidget);

        final Finder legalBtn = find.byKey(
          SigouraShellScreen.legalHubButtonKey,
        );
        await tester.ensureVisible(legalBtn);
        await tester.pumpAndSettle();
        await tester.tap(legalBtn);
        await tester.pumpAndSettle();
        await openLicencesAndReturnToHub();

        await tester.tap(find.byIcon(Icons.arrow_back_rounded));
        await tester.pumpAndSettle();
        expect(find.byType(SigouraShellScreen), findsOneWidget);
        expect(store.rawStorage[kPrefDisclaimerAccepted], isTrue);
        expect(
          store.rawStorage[kPrefDisclaimerAcceptedVersion],
          kCurrentDisclaimerVersion,
        );
        expect(
          store.rawStorage.keys.toSet().difference(<String>{
            kPrefDisclaimerAccepted,
            kPrefDisclaimerAcceptedVersion,
            kPrefSelectedLocale,
          }),
          isEmpty,
        );
      },
    );

    test(
      'registers offline notices for the bundled PSL, Unicode confusables and Material Icons font',
      () async {
        registerBundledThirdPartyLicenses();
        registerBundledThirdPartyLicenses();
        final List<LicenseEntry> entries = await LicenseRegistry.licenses
            .where(
              (LicenseEntry e) => e.packages.any(
                (String p) => const <String>{
                  'Public Suffix List',
                  'Unicode confusables (UTS #39)',
                  'Material Icons font',
                }.contains(p),
              ),
            )
            .toList();
        expect(entries, hasLength(3));

        // The MPL-2.0 header and snapshot must match the bundled PSL file.
        final String psl = File(
          'assets/engine/public_suffix_list.dat',
        ).readAsStringSync();
        final RegExpMatch? version = RegExp(
          r'^// VERSION: (\S+)$',
          multiLine: true,
        ).firstMatch(psl);
        final RegExpMatch? commit = RegExp(
          r'^// COMMIT: (\S+)$',
          multiLine: true,
        ).firstMatch(psl);
        expect(psl, contains('Mozilla Public'));
        expect(kPublicSuffixListNotice, contains('Mozilla Public'));
        expect(
          kPublicSuffixListNotice,
          contains('https://mozilla.org/MPL/2.0/'),
        );
        expect(kPublicSuffixListNotice, contains(version!.group(1)));
        expect(kPublicSuffixListNotice, contains(commit!.group(1)));

        // Unicode version and licence must match the bundled extraction.
        final String confusables = File(
          'assets/engine/confusables_latin_greek_cyrillic.tsv',
        ).readAsStringSync();
        expect(confusables, contains('Unicode 18.0.0'));
        expect(kUnicodeConfusablesNotice, contains('Version 18.0.0'));
        expect(kUnicodeConfusablesNotice, contains('UNICODE LICENSE V3'));
        expect(
          kUnicodeConfusablesNotice,
          contains(
            'this copyright and permission notice appear with all copies',
          ),
        );

        expect(kMaterialIconsNotice, contains('Attribution 4.0 International'));
      },
    );
  });

  group(
    'Privacy safeguards, zero automatic clipboard reads & in-memory lifecycle',
    () {
      testWidgets(
        'disables state restoration, makes zero automatic clipboard reads, and preserves ordinary in-memory editing across backgrounding',
        (WidgetTester tester) async {
          int clipboardGetDataCount = 0;
          int clipboardSetDataCount = 0;
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.platform, (
                MethodCall call,
              ) async {
                if (call.method == 'Clipboard.getData') {
                  clipboardGetDataCount += 1;
                  return <String, Object?>{'text': 'Platform canary'};
                }
                if (call.method == 'Clipboard.setData') {
                  clipboardSetDataCount += 1;
                }
                if (call.method == 'Clipboard.hasStrings') {
                  return <String, Object?>{'value': false};
                }
                return null;
              });
          addTearDown(() {
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
                .setMockMethodCallHandler(SystemChannels.platform, null);
          });

          final PrivacySessionController sessionController =
              PrivacySessionController();
          final InMemoryPreferencesStore store = InMemoryPreferencesStore(
            initialValues: <String, Object?>{
              kPrefDisclaimerAccepted: true,
              kPrefDisclaimerAcceptedVersion: kCurrentDisclaimerVersion,
              kPrefSelectedLocale: 'el',
            },
          );

          await tester.pumpWidget(
            SigouraApp(
              preferencesStore: store,
              sessionController: sessionController,
              analysisService: _ControlledAnalysisService(),
            ),
          );
          await tester.pumpAndSettle();

          // UI state restoration is explicitly disabled across the app subtree.
          final BuildContext shellContext = tester.element(
            find.byType(SigouraShellScreen),
          );
          expect(RestorationScope.maybeOf(shellContext), isNull);

          // Enter synthetic text, then transition through OS background/resume:
          // ordinary in-memory editing state stays intact (no forced wipe or
          // editor recreation) and zero automatic clipboard reads occur.
          await tester.enterText(
            find.byKey(MainInputScreen.inputFieldKey),
            'Συνθετικό κείμενο που διατηρείται στη μνήμη',
          );
          await tester.pump();

          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.inactive,
          );
          await tester.pump();
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.hidden,
          );
          await tester.pump();
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.paused,
          );
          await tester.pump();
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.hidden,
          );
          await tester.pump();
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.inactive,
          );
          await tester.pump();
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
          await tester.pumpAndSettle();

          expect(sessionController.sessionEpoch, 0);
          expect(
            tester
                .widget<TextField>(find.byKey(MainInputScreen.inputFieldKey))
                .controller!
                .text,
            'Συνθετικό κείμενο που διατηρείται στη μνήμη',
          );
          expect(clipboardGetDataCount, 0);
          expect(clipboardSetDataCount, 0);

          // User-initiated Paste button invokes Clipboard.getData once.
          final Finder pasteBtn = find.byKey(
            MainInputScreen.pasteMessageButtonKey,
          );
          await tester.ensureVisible(pasteBtn);
          await tester.pumpAndSettle();
          await tester.tap(pasteBtn);
          await tester.pumpAndSettle();
          expect(clipboardGetDataCount, 1);
        },
      );
    },
  );

  group('Accessibility guidelines, reduced motion & 100%-250% scaling', () {
    testWidgets(
      'meets tap-target, label, and contrast guidelines across Disclaimer, Shell, and Legal screens in Light & Dark Mode',
      (WidgetTester tester) async {
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

        for (final Brightness brightness in const <Brightness>[
          Brightness.light,
          Brightness.dark,
        ]) {
          tester.platformDispatcher.platformBrightnessTestValue = brightness;
          tester.binding.handlePlatformBrightnessChanged();

          final SemanticsHandle handle = tester.ensureSemantics();
          final InMemoryPreferencesStore store = InMemoryPreferencesStore();

          // 1. S1 Disclaimer screen.
          await tester.pumpWidget(
            SigouraApp(
              key: UniqueKey(),
              preferencesStore: store,
              analysisService: _ControlledAnalysisService(),
            ),
          );
          await tester.pumpAndSettle();
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(textContrastGuideline));

          // 2. Accept -> Post-disclaimer Shell screen.
          final Finder acceptBtn = find.byKey(DisclaimerScreen.acceptButtonKey);
          await tester.ensureVisible(acceptBtn);
          await tester.pumpAndSettle();
          await tester.tap(acceptBtn);
          await tester.pumpAndSettle();
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(textContrastGuideline));

          // 3. S5 Legal Hub screen.
          final Finder legalBtn = find.byKey(
            SigouraShellScreen.legalHubButtonKey,
          );
          await tester.ensureVisible(legalBtn);
          await tester.pumpAndSettle();
          await tester.tap(legalBtn);
          await tester.pumpAndSettle();
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(textContrastGuideline));

          handle.dispose();
        }
      },
    );

    testWidgets(
      'renders without overflow at 100%, 150%, 200%, and 250% text scaling on 360x640 dp in Greek & English',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        for (final String localeCode in const <String>['el', 'en']) {
          for (final double scale in const <double>[1.0, 1.5, 2.0, 2.5]) {
            // Disclaimer screen at compact 360x640 dp.
            final InMemoryPreferencesStore disclaimerStore =
                InMemoryPreferencesStore(
                  initialValues: <String, Object?>{
                    kPrefSelectedLocale: localeCode,
                  },
                );
            await tester.pumpWidget(
              MediaQuery(
                key: UniqueKey(),
                data: MediaQueryData(
                  size: const Size(360, 640),
                  textScaler: TextScaler.linear(scale),
                  disableAnimations: true,
                ),
                child: SigouraApp(
                  preferencesStore: disclaimerStore,
                  analysisService: _ControlledAnalysisService(),
                ),
              ),
            );
            await tester.pumpAndSettle();
            expect(
              tester.takeException(),
              isNull,
              reason: 'Disclaimer overflow at ${scale}x ($localeCode)',
            );

            // Shell & Legal Hub at compact 360x640 dp (also exercises reduced-motion zero-duration route).
            final Finder acceptBtn = find.byKey(
              DisclaimerScreen.acceptButtonKey,
            );
            await tester.ensureVisible(acceptBtn);
            await tester.pumpAndSettle();
            await tester.tap(acceptBtn);
            await tester.pumpAndSettle();
            expect(
              tester.takeException(),
              isNull,
              reason: 'Shell overflow at ${scale}x ($localeCode)',
            );

            final Finder legalBtn = find.byKey(
              SigouraShellScreen.legalHubButtonKey,
            );
            await tester.ensureVisible(legalBtn);
            await tester.pumpAndSettle();
            await tester.tap(legalBtn);
            await tester.pump();
            expect(find.byType(LegalHubScreen), findsOneWidget);
            expect(
              tester.takeException(),
              isNull,
              reason: 'LegalHub overflow at ${scale}x ($localeCode)',
            );
          }
        }
      },
    );
  });

  group('Main Input Screen (S2) — input, clipboard & lifecycle', () {
    InMemoryPreferencesStore acceptedStore({String locale = 'el'}) {
      return InMemoryPreferencesStore(
        initialValues: <String, Object?>{
          kPrefDisclaimerAccepted: true,
          kPrefDisclaimerAcceptedVersion: kCurrentDisclaimerVersion,
          kPrefSelectedLocale: locale,
        },
      );
    }

    testWidgets(
      'enforces non-learning IME flags, non-clickable URLs, EL/EN localization, and Check readiness gating',
      (WidgetTester tester) async {
        final InMemoryPreferencesStore store = acceptedStore();
        await tester.pumpWidget(
          SigouraApp(
            preferencesStore: store,
            analysisService: _ControlledAnalysisService(),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(MainInputScreen), findsOneWidget);
        expect(
          find.text(
            'Ελέγξτε ένα μήνυμα ή σύνδεσμο, τη διεύθυνση email του αποστολέα ή και τα δύο.',
          ),
          findsOneWidget,
        );
        expect(find.text('Επικόλληση μηνύματος'), findsOneWidget);
        expect(find.text('Επικόλληση αποστολέα'), findsOneWidget);
        expect(find.text('Καθαρισμός'), findsOneWidget);
        expect(find.text('Έλεγχος'), findsOneWidget);

        // Verify standard Flutter editing + IME privacy hints + non-restorable configuration.
        final TextField inputField = tester.widget<TextField>(
          find.byKey(MainInputScreen.inputFieldKey),
        );
        expect(inputField.autocorrect, isFalse);
        expect(inputField.enableSuggestions, isFalse);
        expect(inputField.enableIMEPersonalizedLearning, isFalse);
        expect(inputField.contextMenuBuilder, isNotNull);
        expect(inputField.inputFormatters, isNull);
        expect(inputField.restorationId, isNull);
        expect(inputField.smartDashesType, SmartDashesType.disabled);
        expect(inputField.smartQuotesType, SmartQuotesType.disabled);
        expect(find.textContaining(kAppVersion), findsOneWidget);

        // Verify standard Undo / Redo actions work on the focused TextField.
        await tester.tap(find.byKey(MainInputScreen.inputFieldKey));
        await tester.pump();
        await tester.enterText(
          find.byKey(MainInputScreen.inputFieldKey),
          'Πρώτη πρόταση',
        );
        await tester.pump(const Duration(milliseconds: 600));
        await tester.enterText(
          find.byKey(MainInputScreen.inputFieldKey),
          'Πρώτη πρόταση και δεύτερη',
        );
        await tester.pump(const Duration(milliseconds: 600));
        final BuildContext innerEditorContext = tester.element(
          find
              .descendant(
                of: _messageEditable(),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        Actions.invoke(
          innerEditorContext,
          const UndoTextIntent(SelectionChangedCause.keyboard),
        );
        await tester.pump();
        expect(inputField.controller!.text, 'Πρώτη πρόταση');
        Actions.invoke(
          innerEditorContext,
          const RedoTextIntent(SelectionChangedCause.keyboard),
        );
        await tester.pump();
        expect(inputField.controller!.text, 'Πρώτη πρόταση και δεύτερη');
        inputField.controller!.clear();
        await tester.pumpAndSettle();

        // Check button is disabled when empty or whitespace-only.
        expect(
          tester
              .widget<FilledButton>(find.byKey(MainInputScreen.checkButtonKey))
              .onPressed,
          isNull,
        );
        await tester.enterText(find.byKey(MainInputScreen.inputFieldKey), '  ');
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<FilledButton>(find.byKey(MainInputScreen.checkButtonKey))
              .onPressed,
          isNull,
        );

        // Enter synthetic message with URL -> Check becomes enabled when engine
        // is ready, and tapping the URL text itself triggers no navigation.
        await tester.enterText(
          find.byKey(MainInputScreen.inputFieldKey),
          'Συνθετική δοκιμή συνδέσμου https://synthetic-phish.invalid/verify',
        );
        await tester.pumpAndSettle();

        final FilledButton checkAfterInput = tester.widget<FilledButton>(
          find.byKey(MainInputScreen.checkButtonKey),
        );
        expect(checkAfterInput.onPressed, isNotNull);

        await tester.tap(find.byKey(MainInputScreen.inputFieldKey));
        await tester.pumpAndSettle();
        expect(find.byType(MainInputScreen), findsOneWidget);

        // Switch to English -> localized S2 strings update cleanly.
        await tester.tap(find.text('EN'));
        await tester.pumpAndSettle();
        expect(find.text('Before you tap, check.'), findsOneWidget);
        expect(
          find.text(
            "Check a message or link, the sender's email address, or both.",
          ),
          findsOneWidget,
        );
        expect(find.text('Paste message'), findsOneWidget);
        expect(find.text('Paste sender'), findsOneWidget);
        expect(find.text('Clear'), findsOneWidget);
        expect(find.text('Check'), findsOneWidget);

        // Fail-closed release configuration keeps Check disabled even with input.
        await tester.pumpWidget(
          SigouraApp(
            key: UniqueKey(),
            preferencesStore: acceptedStore(),
            analysisService: _ControlledAnalysisService(
              session: const VerifiedEngineSession.unavailableFailClosed(
                isReleaseUnprovisioned: true,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(MainInputScreen.inputFieldKey),
          'Συνθετική δοκιμή σε διαμόρφωση παραγωγής',
        );
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<FilledButton>(find.byKey(MainInputScreen.checkButtonKey))
              .onPressed,
          isNull,
        );
        // This build pins a production
        // registry, so an asset failure must not show the outdated
        // "production registry pending" wording; it reports the integrity
        // error instead. Fail-closed gating above is unchanged.
        expect(isProductionRegistryProvisioned, isTrue);
        expect(
          find.text(
            'Ο έλεγχος είναι απενεργοποιημένος — εκκρεμεί το μητρώο παραγωγής',
          ),
          findsNothing,
        );
        expect(
          find.text(
            'Τα ενσωματωμένα στοιχεία κανόνων ή διευθύνσεων δεν επαληθεύτηκαν επιτυχώς. Ο έλεγχος δεν πραγματοποιήθηκε — ενημερώστε ή επανεγκαταστήστε την εφαρμογή.',
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'filters selection menu to local Cut, Copy, Paste, and Select All while excluding Share, Search Web, Look Up, and external PROCESS_TEXT actions',
      (WidgetTester tester) async {
        String clipboardText = 'Επικολλημένο κείμενο';
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.platform, (
              MethodCall call,
            ) async {
              switch (call.method) {
                case 'Clipboard.hasStrings':
                  return <String, Object?>{'value': true};
                case 'Clipboard.getData':
                  return <String, Object?>{'text': clipboardText};
                case 'Clipboard.setData':
                  final Map<Object?, Object?> args =
                      call.arguments as Map<Object?, Object?>;
                  clipboardText = (args['text'] as String?) ?? '';
                  return null;
                case 'ContextMenu.showSystemContextMenu':
                case 'ContextMenu.hideSystemContextMenu':
                  return null;
                default:
                  return null;
              }
            });
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(SystemChannels.processText, (
              MethodCall call,
            ) async {
              if (call.method == 'ProcessText.queryTextActions') {
                return <String, String>{
                  'ext.translate': 'ExternalTranslateApp',
                  'ext.browser': 'OpenExternally',
                };
              }
              return null;
            });
        addTearDown(() {
          debugDefaultTargetPlatformOverride = null;
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.platform, null);
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
              .setMockMethodCallHandler(SystemChannels.processText, null);
        });

        // 1. Android AdaptiveTextSelectionToolbar: external Share, Search Web,
        //    and PROCESS_TEXT actions exist on EditableTextState raw items, but
        //    are excluded from the rendered selection toolbar.
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        final SemanticsHandle semanticsHandle = tester.ensureSemantics();

        await tester.pumpWidget(
          SigouraApp(
            key: UniqueKey(),
            preferencesStore: acceptedStore(locale: 'en'),
            analysisService: _ControlledAnalysisService(),
          ),
        );
        await tester.pumpAndSettle();

        final Finder fieldFinder = find.byKey(MainInputScreen.inputFieldKey);
        await tester.tap(fieldFinder);
        await tester.pumpAndSettle();

        final TextEditingController controller = tester
            .widget<TextField>(fieldFinder)
            .controller!;
        controller.value = const TextEditingValue(
          text: 'Suspicious synthetic message body',
          selection: TextSelection(baseOffset: 0, extentOffset: 10),
        );
        await tester.pumpAndSettle();

        final EditableTextState androidEditable = tester
            .state<EditableTextState>(_messageEditable());
        await androidEditable.clipboardStatus.update();
        await tester.pumpAndSettle();

        // Confirm Flutter's unfiltered items on Android include Share and
        // mocked external PROCESS_TEXT items.
        final List<ContextMenuButtonItem> rawAndroidItems =
            androidEditable.contextMenuButtonItems;
        expect(
          rawAndroidItems.map((ContextMenuButtonItem i) => i.type),
          containsAll(<ContextMenuButtonType>[
            ContextMenuButtonType.cut,
            ContextMenuButtonType.copy,
            ContextMenuButtonType.paste,
            ContextMenuButtonType.selectAll,
            ContextMenuButtonType.share,
            ContextMenuButtonType.custom,
          ]),
        );
        expect(
          rawAndroidItems.map((ContextMenuButtonItem i) => i.label),
          containsAll(<String?>['ExternalTranslateApp', 'OpenExternally']),
        );

        expect(androidEditable.showToolbar(), isTrue);
        await tester.pumpAndSettle();

        final AdaptiveTextSelectionToolbar androidToolbar = tester
            .widget<AdaptiveTextSelectionToolbar>(
              find.byType(AdaptiveTextSelectionToolbar),
            );
        final List<ContextMenuButtonType> renderedTypes = androidToolbar
            .buttonItems!
            .map((ContextMenuButtonItem item) => item.type)
            .toList();
        expect(
          renderedTypes,
          containsAll(<ContextMenuButtonType>[
            ContextMenuButtonType.cut,
            ContextMenuButtonType.copy,
            ContextMenuButtonType.paste,
            ContextMenuButtonType.selectAll,
          ]),
        );
        expect(renderedTypes, isNot(contains(ContextMenuButtonType.share)));
        expect(renderedTypes, isNot(contains(ContextMenuButtonType.searchWeb)));
        expect(renderedTypes, isNot(contains(ContextMenuButtonType.lookUp)));
        expect(
          renderedTypes,
          isNot(contains(ContextMenuButtonType.liveTextInput)),
        );
        expect(renderedTypes, isNot(contains(ContextMenuButtonType.custom)));
        expect(find.text('ExternalTranslateApp'), findsNothing);
        expect(find.text('OpenExternally'), findsNothing);

        // Verify accessibility editing actions remain exposed on the focused field.
        final SemanticsNode editableSemantics = tester.getSemantics(
          _messageEditable(),
        );
        final SemanticsData semanticsData = editableSemantics
            .getSemanticsData();
        expect(semanticsData.label, 'Message or link to check');
        expect(semanticsData.hasAction(SemanticsAction.copy), isTrue);
        expect(semanticsData.hasAction(SemanticsAction.cut), isTrue);
        expect(semanticsData.hasAction(SemanticsAction.paste), isTrue);
        expect(semanticsData.hasAction(SemanticsAction.setSelection), isTrue);
        expect(semanticsData.hasAction(SemanticsAction.setText), isTrue);

        // Verify keyboard/Intent editing actions (Copy, Cut, Paste, Select All,
        // Undo, Redo) continue to work normally.
        final BuildContext innerContext = tester.element(
          find
              .descendant(
                of: _messageEditable(),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        Actions.invoke(innerContext, CopySelectionTextIntent.copy);
        await tester.pump();
        expect(clipboardText, 'Suspicious');

        Actions.invoke(
          innerContext,
          const CopySelectionTextIntent.cut(SelectionChangedCause.keyboard),
        );
        await tester.pump(const Duration(milliseconds: 600));
        expect(controller.text, ' synthetic message body');

        Actions.invoke(
          innerContext,
          const SelectAllTextIntent(SelectionChangedCause.keyboard),
        );
        await tester.pump();
        expect(
          controller.selection,
          TextSelection(baseOffset: 0, extentOffset: controller.text.length),
        );

        Actions.invoke(
          innerContext,
          const PasteTextIntent(SelectionChangedCause.keyboard),
        );
        await tester.pump(const Duration(milliseconds: 600));
        expect(controller.text, 'Suspicious');

        Actions.invoke(
          innerContext,
          const UndoTextIntent(SelectionChangedCause.keyboard),
        );
        await tester.pump();
        expect(controller.text, ' synthetic message body');

        Actions.invoke(
          innerContext,
          const RedoTextIntent(SelectionChangedCause.keyboard),
        );
        await tester.pump();
        expect(controller.text, 'Suspicious');

        semanticsHandle.dispose();

        // 2. iOS Flutter-rendered AdaptiveTextSelectionToolbar path (where
        //    raw items include Look Up, Search Web, and Share) AND iOS 16+
        //    SystemContextMenu path: both exclude all external actions.
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData.fromView(
              tester.view,
            ).copyWith(supportsShowingSystemContextMenu: false),
            child: SigouraApp(
              key: UniqueKey(),
              preferencesStore: acceptedStore(locale: 'en'),
              analysisService: _ControlledAnalysisService(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final Finder iosFallbackFieldFinder = find.byKey(
          MainInputScreen.inputFieldKey,
        );
        await tester.tap(iosFallbackFieldFinder);
        await tester.pumpAndSettle();

        tester
            .widget<TextField>(iosFallbackFieldFinder)
            .controller!
            .value = const TextEditingValue(
          text: 'Suspicious synthetic iOS link',
          selection: TextSelection(baseOffset: 0, extentOffset: 10),
        );
        await tester.pumpAndSettle();

        final EditableTextState iosFallbackEditable = tester
            .state<EditableTextState>(_messageEditable());
        await iosFallbackEditable.clipboardStatus.update();
        await tester.pumpAndSettle();

        expect(
          iosFallbackEditable.contextMenuButtonItems.map(
            (ContextMenuButtonItem i) => i.type,
          ),
          containsAll(<ContextMenuButtonType>[
            ContextMenuButtonType.cut,
            ContextMenuButtonType.copy,
            ContextMenuButtonType.paste,
            ContextMenuButtonType.lookUp,
            ContextMenuButtonType.searchWeb,
            ContextMenuButtonType.share,
            ContextMenuButtonType.custom,
          ]),
        );

        expect(iosFallbackEditable.showToolbar(), isTrue);
        await tester.pumpAndSettle();

        final List<ContextMenuButtonType> iosAdaptiveTypes = tester
            .widget<AdaptiveTextSelectionToolbar>(
              find.byType(AdaptiveTextSelectionToolbar),
            )
            .buttonItems!
            .map((ContextMenuButtonItem item) => item.type)
            .toList();
        expect(
          iosAdaptiveTypes,
          equals(<ContextMenuButtonType>[
            ContextMenuButtonType.cut,
            ContextMenuButtonType.copy,
            ContextMenuButtonType.paste,
          ]),
        );

        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData.fromView(
              tester.view,
            ).copyWith(supportsShowingSystemContextMenu: true),
            child: SigouraApp(
              key: UniqueKey(),
              preferencesStore: acceptedStore(locale: 'en'),
              analysisService: _ControlledAnalysisService(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final Finder iosFieldFinder = find.byKey(MainInputScreen.inputFieldKey);
        await tester.tap(iosFieldFinder);
        await tester.pumpAndSettle();

        final TextEditingController iosController = tester
            .widget<TextField>(iosFieldFinder)
            .controller!;
        iosController.value = const TextEditingValue(
          text: 'Suspicious synthetic iOS link',
          selection: TextSelection(baseOffset: 0, extentOffset: 10),
        );
        await tester.pumpAndSettle();

        final EditableTextState iosEditable = tester.state<EditableTextState>(
          _messageEditable(),
        );
        await iosEditable.clipboardStatus.update();
        await tester.pumpAndSettle();

        expect(
          SystemContextMenu.getDefaultItems(iosEditable).any(
            (IOSSystemContextMenuItem i) =>
                i is IOSSystemContextMenuItemLookUp ||
                i is IOSSystemContextMenuItemSearchWeb ||
                i is IOSSystemContextMenuItemShare,
          ),
          isTrue,
        );

        expect(iosEditable.showToolbar(), isTrue);
        await tester.pumpAndSettle();

        final SystemContextMenu iosMenu = tester.widget<SystemContextMenu>(
          find.byType(SystemContextMenu),
        );
        expect(
          iosMenu.items,
          equals(const <IOSSystemContextMenuItem>[
            IOSSystemContextMenuItemCut(),
            IOSSystemContextMenuItemCopy(),
            IOSSystemContextMenuItemPaste(),
          ]),
        );
        expect(
          iosMenu.items.any(
            (IOSSystemContextMenuItem item) =>
                item is IOSSystemContextMenuItemLookUp ||
                item is IOSSystemContextMenuItemSearchWeb ||
                item is IOSSystemContextMenuItemShare ||
                item is IOSSystemContextMenuItemLiveText ||
                item is IOSSystemContextMenuItemCustom,
          ),
          isFalse,
        );

        // Collapsed caret on iOS preserves Select All + Paste.
        iosEditable.hideToolbar(false);
        iosController.value = const TextEditingValue(
          text: 'Suspicious synthetic iOS link',
          selection: TextSelection.collapsed(offset: 0),
        );
        await tester.pumpAndSettle();
        expect(iosEditable.showToolbar(), isTrue);
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<SystemContextMenu>(find.byType(SystemContextMenu))
              .items,
          containsAll(const <IOSSystemContextMenuItem>[
            IOSSystemContextMenuItemPaste(),
            IOSSystemContextMenuItemSelectAll(),
          ]),
        );

        debugDefaultTargetPlatformOverride = null;
      },
    );

    testWidgets(
      'clears text and focus on explicit Clear without persisting content',
      (WidgetTester tester) async {
        final InMemoryPreferencesStore store = acceptedStore();
        final PrivacySessionController sessionController =
            PrivacySessionController();

        await tester.pumpWidget(
          SigouraApp(
            preferencesStore: store,
            sessionController: sessionController,
            analysisService: _ControlledAnalysisService(),
          ),
        );
        await tester.pumpAndSettle();

        // Clear button starts disabled when input is empty and idle.
        expect(
          tester
              .widget<OutlinedButton>(
                find.byKey(MainInputScreen.clearButtonKey),
              )
              .onPressed,
          isNull,
        );

        await tester.enterText(
          find.byKey(MainInputScreen.inputFieldKey),
          'Συνθετικός κωδικός δοκιμής 000000',
        );
        await tester.pumpAndSettle();

        expect(
          tester
              .widget<TextField>(find.byKey(MainInputScreen.inputFieldKey))
              .controller!
              .text,
          'Συνθετικός κωδικός δοκιμής 000000',
        );
        expect(
          tester
              .widget<OutlinedButton>(
                find.byKey(MainInputScreen.clearButtonKey),
              )
              .onPressed,
          isNotNull,
        );

        final Finder clearBtn = find.byKey(MainInputScreen.clearButtonKey);
        await tester.ensureVisible(clearBtn);
        await tester.pumpAndSettle();
        await tester.tap(clearBtn);
        await tester.pumpAndSettle();

        // Text and focus are cleared; sessionEpoch incremented; zero content persisted.
        final TextField clearedField = tester.widget<TextField>(
          find.byKey(MainInputScreen.inputFieldKey),
        );
        expect(clearedField.controller!.text, isEmpty);
        expect(clearedField.focusNode!.hasFocus, isFalse);
        expect(sessionController.sessionEpoch, 1);
        expect(store.rawStorage.keys.toSet(), equals(kApprovedPreferenceKeys));
      },
    );

    testWidgets(
      'reads clipboard exclusively on explicit Paste tap and shows calm inline notice when clipboard is empty',
      (WidgetTester tester) async {
        final _FakeClipboardReader clipboard = _FakeClipboardReader(null);
        final InMemoryPreferencesStore store = acceptedStore();

        await tester.pumpWidget(
          SigouraApp(
            preferencesStore: store,
            clipboardReader: clipboard,
            analysisService: _ControlledAnalysisService(),
          ),
        );
        await tester.pumpAndSettle();

        // Zero clipboard reads on launch.
        expect(clipboard.readCallCount, 0);
        expect(find.byKey(MainInputScreen.clipboardNoticeKey), findsNothing);

        // Tap Paste with empty/null clipboard -> shows accessible inline notice.
        final Finder pasteBtn = find.byKey(
          MainInputScreen.pasteMessageButtonKey,
        );
        await tester.ensureVisible(pasteBtn);
        await tester.pumpAndSettle();
        await tester.tap(pasteBtn);
        await tester.pumpAndSettle();

        expect(clipboard.readCallCount, 1);
        expect(find.byKey(MainInputScreen.clipboardNoticeKey), findsOneWidget);
        expect(
          find.text('Δεν βρέθηκε κείμενο στο πρόχειρο για επικόλληση.'),
          findsOneWidget,
        );

        // Tap Paste with synthetic plain text -> populates input and hides notice.
        clipboard.nextText =
            'Συνθετικό μήνυμα προχείρου https://example.invalid';
        await tester.tap(pasteBtn);
        await tester.pumpAndSettle();

        expect(clipboard.readCallCount, 2);
        expect(find.byKey(MainInputScreen.clipboardNoticeKey), findsNothing);
        expect(
          tester
              .widget<TextField>(find.byKey(MainInputScreen.inputFieldKey))
              .controller!
              .text,
          'Συνθετικό μήνυμα προχείρου https://example.invalid',
        );
      },
    );

    testWidgets(
      'discards delayed Paste-button completion after explicit Clear or Check submission',
      (WidgetTester tester) async {
        final _DelayedClipboardReader delayedClipboard =
            _DelayedClipboardReader();
        final PrivacySessionController sessionController =
            PrivacySessionController();
        final _ControlledAnalysisService controlled =
            _ControlledAnalysisService();
        final InMemoryPreferencesStore store = acceptedStore();

        await tester.pumpWidget(
          SigouraApp(
            preferencesStore: store,
            clipboardReader: delayedClipboard,
            sessionController: sessionController,
            analysisService: controlled,
          ),
        );
        await tester.pumpAndSettle();

        // 1. Start an async Paste-button read, then tap explicit Clear before completion.
        final Finder pasteBtn = find.byKey(
          MainInputScreen.pasteMessageButtonKey,
        );
        await tester.ensureVisible(pasteBtn);
        await tester.pumpAndSettle();
        await tester.tap(pasteBtn);
        await tester.pump();
        expect(delayedClipboard.pendingCompleters, hasLength(1));

        final Finder clearBtn = find.byKey(MainInputScreen.clearButtonKey);
        await tester.ensureVisible(clearBtn);
        await tester.pumpAndSettle();
        await tester.tap(clearBtn);
        await tester.pump();

        delayedClipboard.pendingCompleters[0].complete(
          'Καθυστερημένο περιεχόμενο 1 (πρέπει να απορριφθεί)',
        );
        await tester.pumpAndSettle();

        expect(
          tester
              .widget<TextField>(find.byKey(MainInputScreen.inputFieldKey))
              .controller!
              .text,
          isEmpty,
        );

        // 2. Seed text, start an async Paste-button read, then submit Check and Cancel:
        //    the stale clipboard read never repopulates S2.
        await tester.enterText(
          find.byKey(MainInputScreen.inputFieldKey),
          'Συνθετικό κείμενο προς έλεγχο',
        );
        await tester.pump();
        await tester.ensureVisible(pasteBtn);
        await tester.pumpAndSettle();
        await tester.tap(pasteBtn);
        await tester.pump();
        expect(delayedClipboard.pendingCompleters, hasLength(2));

        final Finder checkBtn = find.byKey(MainInputScreen.checkButtonKey);
        await tester.ensureVisible(checkBtn);
        await tester.pumpAndSettle();
        await tester.tap(checkBtn);
        await tester.pump();
        expect(find.byType(AnalysisProgressScreen), findsOneWidget);

        delayedClipboard.pendingCompleters[1].complete(
          'Καθυστερημένο περιεχόμενο 2 (πρέπει να απορριφθεί)',
        );
        await tester.pump();
        await tester.tap(find.byKey(AnalysisProgressScreen.cancelButtonKey));
        await tester.pumpAndSettle();

        expect(
          tester
              .widget<TextField>(find.byKey(MainInputScreen.inputFieldKey))
              .controller!
              .text,
          isEmpty,
        );
      },
    );

    testWidgets(
      'meets accessibility guidelines and 100%-250% scaling when populated and displaying clipboard notice',
      (WidgetTester tester) async {
        addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
        final _FakeClipboardReader emptyClipboard = _FakeClipboardReader('');

        for (final Brightness brightness in const <Brightness>[
          Brightness.light,
          Brightness.dark,
        ]) {
          tester.platformDispatcher.platformBrightnessTestValue = brightness;
          tester.binding.handlePlatformBrightnessChanged();

          final SemanticsHandle handle = tester.ensureSemantics();
          await tester.pumpWidget(
            SigouraApp(
              key: UniqueKey(),
              preferencesStore: acceptedStore(),
              clipboardReader: emptyClipboard,
              analysisService: _ControlledAnalysisService(),
            ),
          );
          await tester.pumpAndSettle();

          // Trigger empty-clipboard notice, then check guidelines.
          final Finder pasteBtn = find.byKey(
            MainInputScreen.pasteMessageButtonKey,
          );
          await tester.ensureVisible(pasteBtn);
          await tester.pumpAndSettle();
          await tester.tap(pasteBtn);
          await tester.pumpAndSettle();

          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(textContrastGuideline));

          // Populate multiline synthetic text and re-check guidelines.
          await tester.enterText(
            find.byKey(MainInputScreen.inputFieldKey),
            'Συνθετικό μήνυμα πολλαπλών γραμμών\nhttps://synthetic.invalid/check',
          );
          await tester.pumpAndSettle();

          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
          await expectLater(tester, meetsGuideline(textContrastGuideline));

          handle.dispose();
        }

        // Verify Paste/Clear vertical reflow and zero overflow at 150%, 200%,
        // and 250% text scaling on compact 360x640 dp viewport.
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        for (final double scale in const <double>[1.0, 1.5, 2.0, 2.5]) {
          await tester.pumpWidget(
            MediaQuery(
              key: UniqueKey(),
              data: MediaQueryData(
                size: const Size(360, 640),
                textScaler: TextScaler.linear(scale),
                disableAnimations: true,
              ),
              child: SigouraApp(
                preferencesStore: acceptedStore(),
                analysisService: _ControlledAnalysisService(),
              ),
            ),
          );
          await tester.pumpAndSettle();
          await tester.enterText(
            find.byKey(MainInputScreen.inputFieldKey),
            'Συνθετική δοκιμή κλιμάκωσης κειμένου ${scale}x',
          );
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason: 'S2 populated overflow at ${scale}x',
          );

          if (scale >= 1.5) {
            final Offset clearPos = tester.getTopLeft(
              find.byKey(MainInputScreen.clearButtonKey),
            );
            final Offset checkPos = tester.getTopLeft(
              find.byKey(MainInputScreen.checkButtonKey),
            );
            expect(
              checkPos.dy,
              greaterThan(clearPos.dy),
              reason: 'Clear and Check must stack vertically at ${scale}x',
            );
            for (final Key pasteKey in const <Key>[
              MainInputScreen.pasteMessageButtonKey,
              MainInputScreen.pasteSenderButtonKey,
            ]) {
              expect(
                tester.getSize(find.byKey(pasteKey)).width,
                greaterThan(300),
                reason: 'Paste controls take the full width at ${scale}x',
              );
            }
          }
        }
      },
    );
  });

  group(
    'Isolated result-flow UI — S3 progress, S4 result hierarchy, 46 keys & lifecycle',
    () {
      InMemoryPreferencesStore acceptedStore({String locale = 'el'}) {
        return InMemoryPreferencesStore(
          initialValues: <String, Object?>{
            kPrefDisclaimerAccepted: true,
            kPrefDisclaimerAcceptedVersion: kCurrentDisclaimerVersion,
            kPrefSelectedLocale: locale,
          },
        );
      }

      AnalysisResult buildFixtureResult({
        required RiskLevel level,
        List<EvidenceItem> observed = const <EvidenceItem>[],
        List<EvidenceItem> heuristics = const <EvidenceItem>[],
        List<EvidenceItem> unavailable = const <EvidenceItem>[],
        bool isPartialAnalysis = false,
        bool hadInternalError = false,
        bool timedOut = false,
        EngineMetadata metadata = const EngineMetadata(
          engineVersion: kSigouraEngineVersion,
          rulesetVersion: '1.0.3-phase1b',
          registryVersion: '0.1.0-synthetic-dev',
          isAnalysisImplemented: true,
          oldestRegistryEntryVerifiedAt: '2026-11-01',
          staleRegistryEntryCount: 0,
        ),
      }) {
        return AnalysisResult(
          riskLevel: level,
          observedEvidence: observed,
          heuristicInferences: heuristics,
          unavailableVerifications: unavailable.isEmpty
              ? <EvidenceItem>[
                  EvidenceItem(
                    ruleId: 'OFFLINE_LIMITS_NO_LIVE_VERIFICATION',
                    signalType: SignalType.unavailableVerification,
                    severity: EvidenceSeverity.info,
                    localizationKey: 'offlineUnavailableChecks',
                  ),
                ]
              : unavailable,
          isPartialAnalysis: isPartialAnalysis,
          hadInternalError: hadInternalError,
          timedOut: timedOut,
          isOfflineOnly: true,
          metadata: metadata,
        );
      }

      test(
        'covers all 46 engine localization keys in EL & EN and safely rejects unknown keys and untrusted parameters',
        () async {
          expect(kAll46EngineLocalizationKeys, hasLength(46));
          expect(kAll46EngineLocalizationKeys.toSet(), hasLength(46));

          // Verify every localizationKey literal in packages/sigoura_engine/lib
          // is included in kAll46EngineLocalizationKeys.
          final RegExp engineKeyRegex = RegExp(
            r"localizationKey:\s*'([A-Za-z0-9_]+)'",
          );
          final Set<String> discoveredEngineKeys = <String>{};
          for (final FileSystemEntity entity in Directory(
            '../packages/sigoura_engine/lib',
          ).listSync(recursive: true)) {
            if (entity is File && entity.path.endsWith('.dart')) {
              final String src = entity.readAsStringSync();
              for (final RegExpMatch m in engineKeyRegex.allMatches(src)) {
                discoveredEngineKeys.add(m.group(1)!);
              }
            }
          }
          expect(
            discoveredEngineKeys,
            equals(kAll46EngineLocalizationKeys.toSet()),
          );

          for (final Locale locale in const <Locale>[
            Locale('el'),
            Locale('en'),
          ]) {
            final AppLocalizations l10n = await AppLocalizations.delegate.load(
              locale,
            );
            for (final String key in kAll46EngineLocalizationKeys) {
              final String rendered = localizeEvidenceItem(
                item: EvidenceItem(
                  ruleId: 'TEST_RULE_ID',
                  signalType: SignalType.observedEvidence,
                  severity: EvidenceSeverity.medium,
                  localizationKey: key,
                  params: const <String, String>{
                    'organization': 'UNTRUSTED_ORG_CANARY',
                    'ageDays': 'bad<script>',
                    'maxChars': 'evil_chars',
                    'maxUrls': '-99',
                  },
                ),
                l10n: l10n,
                localeCode: locale.languageCode,
                verifiedOrgDirectory: VerifiedOrganizationDirectory.empty,
              );
              expect(
                rendered.trim(),
                isNotEmpty,
                reason: 'Empty copy for $key',
              );
              expect(rendered.contains(key), isFalse);
              expect(rendered.contains('TEST_RULE_ID'), isFalse);
              expect(rendered.contains('UNTRUSTED_ORG_CANARY'), isFalse);
              expect(rendered.contains('bad<script>'), isFalse);
              expect(rendered.contains('evil_chars'), isFalse);
              expect(rendered.contains('-99'), isFalse);
            }

            // Unknown key falls back cleanly without leaking raw key or ruleId.
            final String unknownRendered = localizeEvidenceItem(
              item: EvidenceItem(
                ruleId: 'RAW_INTERNAL_ID_99',
                signalType: SignalType.heuristicInference,
                severity: EvidenceSeverity.medium,
                localizationKey: 'futureUnknownEngineKey99',
                params: const <String, String>{'secret': 'LEAK_CANARY'},
              ),
              l10n: l10n,
              localeCode: locale.languageCode,
              verifiedOrgDirectory: VerifiedOrganizationDirectory.empty,
            );
            expect(unknownRendered, equals(l10n.evUnknownKeySafeFallback));
            expect(
              unknownRendered.contains('futureUnknownEngineKey99'),
              isFalse,
            );
            expect(unknownRendered.contains('RAW_INTERNAL_ID_99'), isFalse);
            expect(unknownRendered.contains('LEAK_CANARY'), isFalse);
          }
        },
      );

      test(
        'routes evidence strictly by runtime SignalType (including dual urlNumericOrIpHost) and deduplicates per section',
        () async {
          final AppLocalizations elL10n = await AppLocalizations.delegate.load(
            const Locale('el'),
          );
          final AnalysisResult dualSignalResult = buildFixtureResult(
            level: RiskLevel.highRisk,
            observed: <EvidenceItem>[
              EvidenceItem(
                ruleId: 'URL_NUMERIC_OR_IP_HOST',
                signalType: SignalType.observedEvidence,
                severity: EvidenceSeverity.medium,
                localizationKey: 'urlNumericOrIpHost',
              ),
              // Duplicate observed bullet from a second numeric URL -> deduped!
              EvidenceItem(
                ruleId: 'URL_NUMERIC_OR_IP_HOST',
                signalType: SignalType.observedEvidence,
                severity: EvidenceSeverity.medium,
                localizationKey: 'urlNumericOrIpHost',
              ),
            ],
            heuristics: <EvidenceItem>[
              // Same localizationKey emitted as heuristicInference on compound phishing!
              EvidenceItem(
                ruleId: 'COMPOUND_IP_HOST_PHISHING',
                signalType: SignalType.heuristicInference,
                severity: EvidenceSeverity.high,
                localizationKey: 'urlNumericOrIpHost',
              ),
            ],
          );

          final PartitionedLocalizedEvidence partitioned =
              partitionAndLocalizeEvidence(
                result: dualSignalResult,
                l10n: elL10n,
                localeCode: 'el',
                verifiedOrgDirectory: VerifiedOrganizationDirectory.empty,
              );
          expect(partitioned.observedLines, <String>[
            elL10n.evUrlNumericOrIpHost,
          ]);
          expect(partitioned.heuristicLines, <String>[
            elL10n.evUrlNumericOrIpHost,
          ]);
          expect(partitioned.unavailableLines, <String>[
            elL10n.offlineUnavailableChecks,
          ]);
        },
      );

      testWidgets(
        'manages S3 reduced motion, Cancel, duplicate-request guard, late-completion rejection, and Clear / New Check',
        (WidgetTester tester) async {
          final _ControlledAnalysisService controlled =
              _ControlledAnalysisService();
          final PrivacySessionController sessionController =
              PrivacySessionController();

          await tester.pumpWidget(
            MediaQuery(
              data: const MediaQueryData(disableAnimations: true),
              child: SigouraApp(
                preferencesStore: acceptedStore(),
                analysisService: controlled,
                sessionController: sessionController,
              ),
            ),
          );
          await tester.pumpAndSettle();

          await tester.enterText(
            find.byKey(MainInputScreen.inputFieldKey),
            'Συνθετικό μήνυμα δοκιμής ακύρωσης',
          );
          await tester.pumpAndSettle();

          final Finder checkBtn = find.byKey(MainInputScreen.checkButtonKey);
          await tester.ensureVisible(checkBtn);
          await tester.pumpAndSettle();
          await tester.tap(checkBtn);
          await tester.pump();

          // S3 progress screen with static reduced-motion icon (no spinner).
          expect(find.byType(AnalysisProgressScreen), findsOneWidget);
          expect(
            find.byKey(AnalysisProgressScreen.staticProgressIconKey),
            findsOneWidget,
          );
          expect(
            find.byKey(AnalysisProgressScreen.animatedSpinnerKey),
            findsNothing,
          );
          expect(controlled.pendingRuns, hasLength(1));

          // Tap Cancel on S3 -> cancels token, returns to clean empty S2, and
          // discards late completion from the cancelled run!
          await tester.tap(find.byKey(AnalysisProgressScreen.cancelButtonKey));
          await tester.pumpAndSettle();
          expect(controlled.pendingRuns[0].token!.isCancelled, isTrue);
          expect(find.byType(MainInputScreen), findsOneWidget);
          expect(
            tester
                .widget<TextField>(find.byKey(MainInputScreen.inputFieldKey))
                .controller!
                .text,
            isEmpty,
          );

          controlled.pendingRuns[0].completer.complete(
            buildFixtureResult(level: RiskLevel.highRisk),
          );
          await tester.pumpAndSettle();
          expect(find.byType(AnalysisResultScreen), findsNothing);
          expect(find.byType(MainInputScreen), findsOneWidget);

          // Start a second run, let it complete -> arrives on S4 with focus on
          // the Risk Classification Banner, remains intact across normal
          // inactive/resumed lifecycle transitions, and clears cleanly on
          // explicit Clear / New Check!
          await tester.enterText(
            find.byKey(MainInputScreen.inputFieldKey),
            'Δεύτερο συνθετικό μήνυμα',
          );
          await tester.pumpAndSettle();
          await tester.ensureVisible(checkBtn);
          await tester.pumpAndSettle();
          await tester.tap(checkBtn);
          await tester.pump();
          expect(controlled.pendingRuns, hasLength(2));

          controlled.pendingRuns[1].completer.complete(
            buildFixtureResult(level: RiskLevel.noIndicatorsDetected),
          );
          await tester.pumpAndSettle();
          expect(find.byType(AnalysisResultScreen), findsOneWidget);

          final AnalysisResultScreenState resultState = tester
              .state<AnalysisResultScreenState>(
                find.byType(AnalysisResultScreen),
              );
          expect(resultState.debugRiskBannerFocusNode.hasFocus, isTrue);
          final Finder risk = find.byKey(AnalysisResultScreen.riskBannerKey);
          final Finder guidance = find.byKey(
            AnalysisResultScreen.nextStepsCardKey,
          );
          final Finder newCheck = find.byKey(
            AnalysisResultScreen.clearNewCheckButtonKey,
          );
          final Finder explanation = find.text(
            'Γιατί εμφανίστηκε αυτό το αποτέλεσμα;',
          );
          expect(
            tester.getBottomLeft(risk).dy,
            lessThan(tester.getTopLeft(guidance).dy),
          );
          expect(
            tester.getBottomLeft(guidance).dy,
            lessThan(tester.getTopLeft(newCheck).dy),
          );
          expect(
            tester.getBottomLeft(newCheck).dy,
            lessThan(tester.getTopLeft(explanation).dy),
          );
          expect(find.text('Νέος έλεγχος'), findsOneWidget);

          // Normal app switching does NOT forcibly wipe S4.
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.inactive,
          );
          await tester.pump();
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
          await tester.pumpAndSettle();
          expect(find.byType(AnalysisResultScreen), findsOneWidget);

          // Explicit Clear / New Check wipes S4 and returns to empty S2.
          final Finder clearNewBtn = find.byKey(
            AnalysisResultScreen.clearNewCheckButtonKey,
          );
          await tester.ensureVisible(clearNewBtn);
          await tester.pumpAndSettle();
          await tester.tap(clearNewBtn);
          await tester.pumpAndSettle();
          expect(find.byType(AnalysisResultScreen), findsNothing);
          expect(find.byType(MainInputScreen), findsOneWidget);
        },
      );

      testWidgets(
        'renders completion-aware empty states, unverified metadata, and passes accessibility & 250% scaling on S3 and S4',
        (WidgetTester tester) async {
          addTearDown(
            tester.platformDispatcher.clearPlatformBrightnessTestValue,
          );

          // Unverified / failed check displays incomplete empty states +
          // `Unverified data` + `Registry freshness: Unavailable`.
          final AnalysisResult failedUnverified = buildFixtureResult(
            level: RiskLevel.caution,
            hadInternalError: true,
            isPartialAnalysis: true,
            unavailable: <EvidenceItem>[
              EvidenceItem(
                ruleId: 'ASSET_INTEGRITY_ERROR',
                signalType: SignalType.unavailableVerification,
                severity: EvidenceSeverity.medium,
                localizationKey: 'assetIntegrityError',
              ),
            ],
            metadata: const EngineMetadata(
              engineVersion: kSigouraEngineVersion,
              rulesetVersion: 'corrupt-or-missing',
              registryVersion: 'corrupt-or-missing',
              isAnalysisImplemented: false,
            ),
          );

          await tester.pumpWidget(
            MaterialApp(
              locale: const Locale('el'),
              supportedLocales: const <Locale>[Locale('el'), Locale('en')],
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              theme: SigouraTheme.light(),
              home: AnalysisResultScreen(
                result: failedUnverified,
                engineSession:
                    const VerifiedEngineSession.unavailableFailClosed(
                      isReleaseUnprovisioned: false,
                    ),
                appVersion: '0.2.0-test',
                onClearAndNewCheck: () {},
                onToggleLocale: () {},
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(
            find.text(
              'Δεν υπάρχουν διαθέσιμα στοιχεία, επειδή ο έλεγχος δεν ολοκληρώθηκε.',
            ),
            findsOneWidget,
          );
          expect(
            find.text(
              'Δεν υπάρχουν διαθέσιμες ενδείξεις, επειδή ο έλεγχος δεν ολοκληρώθηκε.',
            ),
            findsOneWidget,
          );
          expect(
            find.textContaining('Μη επαληθευμένα δεδομένα'),
            findsOneWidget,
          );
          expect(
            find.text('Ενημερότητα μητρώου: Μη διαθέσιμη'),
            findsOneWidget,
          );

          // Accessibility guidelines across S3 and all 3 S4 tiers in Light & Dark Mode.
          const VerifiedEngineSession readySession = VerifiedEngineSession(
            isReadyForChecks: true,
            isMetadataVerified: true,
            isSyntheticDevelopmentData: true,
            isReleaseUnprovisioned: false,
            budgets: ExecutionBudgets.defaultMainApp,
            verifiedOrgDirectory: VerifiedOrganizationDirectory.empty,
            verifiedMetadata: EngineMetadata(
              engineVersion: kSigouraEngineVersion,
              rulesetVersion: '1.0.3-phase1b',
              registryVersion: '0.1.0-synthetic-dev',
              isAnalysisImplemented: true,
              oldestRegistryEntryVerifiedAt: '2026-11-01',
              staleRegistryEntryCount: 0,
            ),
          );

          for (final Brightness brightness in const <Brightness>[
            Brightness.light,
            Brightness.dark,
          ]) {
            final SemanticsHandle handle = tester.ensureSemantics();
            final ThemeData activeTheme = brightness == Brightness.dark
                ? SigouraTheme.dark()
                : SigouraTheme.light();

            // S3 Progress Screen (reduced-motion static icon so pumpAndSettle settles).
            await tester.pumpWidget(
              MediaQuery(
                data: const MediaQueryData(disableAnimations: true),
                child: MaterialApp(
                  key: UniqueKey(),
                  locale: const Locale('el'),
                  supportedLocales: const <Locale>[Locale('el'), Locale('en')],
                  localizationsDelegates:
                      AppLocalizations.localizationsDelegates,
                  theme: activeTheme,
                  home: AnalysisProgressScreen(
                    onCancel: () {},
                    onToggleLocale: () {},
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            await expectLater(
              tester,
              meetsGuideline(androidTapTargetGuideline),
            );
            await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
            await expectLater(
              tester,
              meetsGuideline(labeledTapTargetGuideline),
            );
            await expectLater(tester, meetsGuideline(textContrastGuideline));

            // S4 Result Screen across all 3 RiskLevels.
            for (final RiskLevel level in RiskLevel.values) {
              await tester.pumpWidget(
                MaterialApp(
                  key: UniqueKey(),
                  locale: const Locale('el'),
                  supportedLocales: const <Locale>[Locale('el'), Locale('en')],
                  localizationsDelegates:
                      AppLocalizations.localizationsDelegates,
                  theme: activeTheme,
                  home: AnalysisResultScreen(
                    result: buildFixtureResult(level: level),
                    engineSession: readySession,
                    appVersion: '0.2.0-test',
                    onClearAndNewCheck: () {},
                    onToggleLocale: () {},
                  ),
                ),
              );
              await tester.pumpAndSettle();
              await expectLater(
                tester,
                meetsGuideline(androidTapTargetGuideline),
              );
              await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
              await expectLater(
                tester,
                meetsGuideline(labeledTapTargetGuideline),
              );
              await expectLater(tester, meetsGuideline(textContrastGuideline));
            }
            handle.dispose();
          }

          // 100%, 150%, 200%, 250% scaling on 360x640 dp across S3 & all 3 S4 tiers in EL & EN.
          tester.view.physicalSize = const Size(360, 640);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          for (final Locale locale in const <Locale>[
            Locale('el'),
            Locale('en'),
          ]) {
            for (final double scale in const <double>[1.0, 1.5, 2.0, 2.5]) {
              await tester.pumpWidget(
                MediaQuery(
                  key: UniqueKey(),
                  data: MediaQueryData(
                    size: const Size(360, 640),
                    textScaler: TextScaler.linear(scale),
                    disableAnimations: true,
                  ),
                  child: MaterialApp(
                    locale: locale,
                    supportedLocales: const <Locale>[
                      Locale('el'),
                      Locale('en'),
                    ],
                    localizationsDelegates:
                        AppLocalizations.localizationsDelegates,
                    theme: SigouraTheme.light(),
                    home: AnalysisProgressScreen(
                      onCancel: () {},
                      onToggleLocale: () {},
                    ),
                  ),
                ),
              );
              await tester.pumpAndSettle();
              expect(
                tester.takeException(),
                isNull,
                reason: 'S3 overflow at ${scale}x (${locale.languageCode})',
              );

              for (final ThemeData theme in <ThemeData>[
                SigouraTheme.light(),
                SigouraTheme.dark(),
              ]) {
                for (final RiskLevel level in RiskLevel.values) {
                  await tester.pumpWidget(
                    MediaQuery(
                      key: UniqueKey(),
                      data: MediaQueryData(
                        size: const Size(360, 640),
                        textScaler: TextScaler.linear(scale),
                        disableAnimations: true,
                      ),
                      child: MaterialApp(
                        locale: locale,
                        supportedLocales: const <Locale>[
                          Locale('el'),
                          Locale('en'),
                        ],
                        localizationsDelegates:
                            AppLocalizations.localizationsDelegates,
                        theme: theme,
                        home: AnalysisResultScreen(
                          result: buildFixtureResult(
                            level: level,
                            isPartialAnalysis: level == RiskLevel.highRisk,
                          ),
                          engineSession: readySession,
                          appVersion: '0.2.0-test',
                          onClearAndNewCheck: () {},
                          onToggleLocale: () {},
                        ),
                      ),
                    ),
                  );
                  await tester.pumpAndSettle();
                  expect(
                    tester.takeException(),
                    isNull,
                    reason:
                        'S4 $level overflow at ${scale}x (${locale.languageCode}, ${theme.brightness.name})',
                  );
                }
              }
            }
          }
        },
      );
    },
  );
}

/// S2 now has two text fields (message and optional sender), so
/// message-field assertions scope EditableText to the message input.
Finder _messageEditable() => find.descendant(
  of: find.byKey(MainInputScreen.inputFieldKey),
  matching: find.byType(EditableText),
);
