import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sigoura_app/core/app_preferences.dart';
import 'package:sigoura_app/core/clipboard_service.dart';
import 'package:sigoura_app/core/dev_synthetic_registry_fixture.dart';
import 'package:sigoura_app/core/engine_session.dart';
import 'package:sigoura_app/features/analyze/main_input_screen.dart';
import 'package:sigoura_app/features/result/analysis_result_screen.dart';
import 'package:sigoura_app/l10n/generated/app_localizations.dart';
import 'package:sigoura_app/main.dart';
import 'package:sigoura_app/theme/sigoura_theme.dart';
import 'package:sigoura_engine/sigoura_engine.dart';

/// AssetBundle backed directly by the real `app/assets/engine/` files on disk,
/// pre-read in `setUpAll` so `FakeAsync` widget pumps can initialize host
/// verification deterministically while `BoundedEngineRunner` worker `Isolate`s
/// execute inside `tester.runAsync`.
class _RealDiskEngineAssetBundle extends CachingAssetBundle {
  _RealDiskEngineAssetBundle(this._files);

  final Map<String, String> _files;

  @override
  Future<String> loadString(String key, {bool cache = true}) {
    final String? content = _files[key];
    if (content == null) {
      return Future<String>.error(StateError('Missing bundled asset: $key'));
    }
    return Future<String>.value(content);
  }

  @override
  Future<ByteData> load(String key) {
    return Future<ByteData>.error(UnimplementedError());
  }
}

class _StaticClipboardReader implements ClipboardReader {
  const _StaticClipboardReader(this.text);
  final String text;

  @override
  Future<String?> readPlainText() async => text;
}

/// Collects all visible text strings from [Text] and [RichText] widgets in the
/// active widget tree to assert zero user-derived URL or text echoes (`AC-UX-04`).
String _collectAllRenderedText(WidgetTester tester) {
  final StringBuffer buffer = StringBuffer();
  for (final Widget widget in tester.allWidgets) {
    if (widget is Text) {
      if (widget.data != null) {
        buffer.writeln(widget.data);
      } else if (widget.textSpan != null) {
        buffer.writeln(widget.textSpan!.toPlainText());
      }
    } else if (widget is RichText) {
      buffer.writeln(widget.text.toPlainText());
    }
  }
  return buffer.toString();
}

void main() {
  late Map<String, String> realBundledAssets;
  late _RealDiskEngineAssetBundle realAssetBundle;

  InMemoryPreferencesStore acceptedStore({String locale = 'el'}) {
    return InMemoryPreferencesStore(
      initialValues: <String, Object?>{
        kPrefDisclaimerAccepted: true,
        kPrefDisclaimerAcceptedVersion: kCurrentDisclaimerVersion,
        kPrefSelectedLocale: locale,
      },
    );
  }

  setUpAll(() {
    realBundledAssets = <String, String>{
      kAssetPathPsl: File(kAssetPathPsl).readAsStringSync(),
      kAssetPathConfusables: File(kAssetPathConfusables).readAsStringSync(),
      kAssetPathRuleset: File(kAssetPathRuleset).readAsStringSync(),
      kAssetPathProductionRegistry: File(
        kAssetPathProductionRegistry,
      ).readAsStringSync(),
    };
    realAssetBundle = _RealDiskEngineAssetBundle(realBundledAssets);
  });

  group('Real Bundled Assets, SHA-256 Pins & Synthetic Release Guard', () {
    test(
      'bundled app/assets/engine files match frozen engine SHA-256 pins and contain zero synthetic files',
      () {
        expect(
          sha256HexUtf8(realBundledAssets[kAssetPathPsl]!),
          equals(kBundledPslSha256),
        );
        expect(
          sha256HexUtf8(realBundledAssets[kAssetPathConfusables]!),
          equals(kBundledConfusablesSha256),
        );
        expect(
          sha256HexUtf8(realBundledAssets[kAssetPathRuleset]!),
          equals(kBundledRulesetSha256),
        );

        // Verify zero synthetic files exist under app/assets/ or pubspec.yaml.
        final List<FileSystemEntity> assetEntities = Directory(
          'assets',
        ).listSync(recursive: true).whereType<File>().toList();
        // 4 frozen engine assets + the separate sender dataset and its
        // manifest under assets/sender/.
        expect(assetEntities, hasLength(6));
        expect(
          sha256HexUtf8(realBundledAssets[kAssetPathProductionRegistry]!),
          kProductionRegistrySha256,
        );
        for (final FileSystemEntity entity in assetEntities) {
          expect(
            entity.path.toLowerCase().contains('synth'),
            isFalse,
            reason: 'Synthetic file must never sit under app/assets/: $entity',
          );
        }

        final String pubspecRaw = File('pubspec.yaml').readAsStringSync();
        expect(pubspecRaw.toLowerCase().contains('synth'), isFalse);
      },
    );

    test(
      'synthetic development registry fails closed in simulated release mode and rejects digest tampering',
      () async {
        expect(
          loadDebugOnlySyntheticRegistryPayload(simulateReleaseMode: true),
          isNull,
        );

        final BoundedEngineAnalysisService releaseService =
            BoundedEngineAnalysisService(
              assetBundle: _RealDiskEngineAssetBundle(
                <String, String>{...realBundledAssets}
                  ..remove(kAssetPathProductionRegistry),
              ),
              environmentMode: EngineEnvironmentMode.productionRelease,
            );
        final VerifiedEngineSession releaseSession = await releaseService
            .initialize();
        expect(releaseSession.isReadyForChecks, isFalse);
        expect(releaseSession.isReleaseUnprovisioned, isTrue);
        expect(releaseSession.isSyntheticDevelopmentData, isFalse);
        expect(releaseSession.isMetadataVerified, isFalse);
        expect(releaseSession.verifiedMetadata, isNull);

        // Even if analyzeBounded is invoked directly on a fail-closed release
        // session, it returns conservative CAUTION + ASSET_INTEGRITY_ERROR.
        final AnalysisResult fallbackRes = await releaseService.analyzeBounded(
          const AnalysisRequest(rawText: 'Test message'),
          session: releaseSession,
        );
        expect(fallbackRes.riskLevel, RiskLevel.caution);
        expect(fallbackRes.hadInternalError, isTrue);
        expect(fallbackRes.isPartialAnalysis, isTrue);
        expect(
          fallbackRes.unavailableVerifications.map(
            (EvidenceItem e) => e.ruleId,
          ),
          contains('ASSET_INTEGRITY_ERROR'),
        );

        for (final String invalid in <String>[
          '{}',
          '${realBundledAssets[kAssetPathProductionRegistry]} ',
        ]) {
          final service = BoundedEngineAnalysisService(
            assetBundle: _RealDiskEngineAssetBundle(<String, String>{
              ...realBundledAssets,
              kAssetPathProductionRegistry: invalid,
            }),
            environmentMode: EngineEnvironmentMode.productionRelease,
          );
          final session = await service.initialize();
          expect(session.isReadyForChecks, isFalse);
          expect(session.isSyntheticDevelopmentData, isFalse);
          expect(session.assetErrorCode, 'ASSET_DIGEST_MISMATCH_REGISTRY');
          expect(
            (await service.analyzeBounded(
              const AnalysisRequest(rawText: 'Sample message'),
              session: session,
            )).riskLevel,
            RiskLevel.caution,
          );
        }

        // Digest mismatch on synthetic registry fails closed.
        final SyntheticDevelopmentRegistryPayload synth =
            loadDebugOnlySyntheticRegistryPayload()!;
        final BoundedEngineAnalysisService
        tamperedService = BoundedEngineAnalysisService(
          bundleOverride: EngineAssetBundle(
            pslData: realBundledAssets[kAssetPathPsl]!,
            confusablesTsv: realBundledAssets[kAssetPathConfusables]!,
            rulesetJson: realBundledAssets[kAssetPathRuleset]!,
            registryJson: synth.registryJson,
          ),
          expectedDigestsOverride: const ExpectedAssetDigests.bundledWithRegistry(
            registrySha256:
                '0000000000000000000000000000000000000000000000000000000000000000',
          ),
        );
        final VerifiedEngineSession tamperedSession = await tamperedService
            .initialize();
        expect(tamperedSession.isReadyForChecks, isFalse);
        expect(
          tamperedSession.assetErrorCode,
          'ASSET_DIGEST_MISMATCH_REGISTRY',
        );
      },
    );
  });

  group('Real BoundedEngineRunner End-to-End S2 -> S3 -> S4 Integration', () {
    Future<void> submitAndWaitRealEngine(
      WidgetTester tester,
      String inputText,
    ) async {
      await tester.enterText(
        find.byKey(MainInputScreen.inputFieldKey),
        inputText,
      );
      await tester.pumpAndSettle();

      final Finder checkBtn = find.byKey(MainInputScreen.checkButtonKey);
      await tester.ensureVisible(checkBtn);
      await tester.pumpAndSettle();

      await tester.runAsync(() async {
        await tester.tap(checkBtn);
        await tester.pump();
        final Stopwatch sw = Stopwatch()..start();
        while (find.byType(AnalysisResultScreen).evaluate().isEmpty &&
            sw.elapsed < const Duration(seconds: 10)) {
          await Future<void>.delayed(const Duration(milliseconds: 25));
          await tester.pump();
        }
      });
      await tester.pumpAndSettle();
    }

    testWidgets(
      'production worker shows bilingual evidence without the synthetic warning',
      (tester) async {
        await tester.pumpWidget(
          SigouraApp(
            preferencesStore: acceptedStore(),
            analysisService: BoundedEngineAnalysisService(
              assetBundle: realAssetBundle,
              environmentMode: EngineEnvironmentMode.productionRelease,
            ),
          ),
        );
        await tester.pumpAndSettle();
        await submitAndWaitRealEngine(
          tester,
          'See https://www.astynomia.gr for more information.',
        );
        expect(find.textContaining('Ελληνική Αστυνομία'), findsWidgets);
        expect(find.textContaining('1.3.0'), findsWidgets);
        expect(
          find.byKey(AnalysisResultScreen.syntheticNoticeKey),
          findsNothing,
        );
        await tester.tap(find.text('EN'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Hellenic Police'), findsWidgets);
        expect(
          find.byKey(AnalysisResultScreen.syntheticNoticeKey),
          findsNothing,
        );
      },
    );

    testWidgets(
      'evaluates real HIGH_RISK, CAUTION, and NO_INDICATORS_DETECTED outcomes with Greek org lookup and zero user-derived echoes',
      (WidgetTester tester) async {
        final BoundedEngineAnalysisService service =
            BoundedEngineAnalysisService(assetBundle: realAssetBundle);

        await tester.pumpWidget(
          SigouraApp(
            preferencesStore: acceptedStore(locale: 'el'),
            analysisService: service,
          ),
        );
        await tester.pumpAndSettle();

        // === 1. Real HIGH_RISK outcome (misleading brand subdomain + OTP urgency) ===
        const String highRiskInput =
            'Συνθετική Τράπεζα: Ο λογαριασμός σας θα μπλοκαριστεί εντός 2 ωρών. '
            'Εισάγετε τον κωδικό OTP στο https://hellasbank.gr.phish-portal.invalid/login?secret=CANARY_TOKEN_8842';
        await submitAndWaitRealEngine(tester, highRiskInput);

        expect(find.byType(AnalysisResultScreen), findsOneWidget);
        expect(find.text('Υψηλός κίνδυνος'), findsOneWidget);
        expect(find.byIcon(Icons.gpp_bad_outlined), findsOneWidget);
        // Verified Greek 1-to-1 organization name lookup!
        expect(
          find.textContaining('Συνθετική Τράπεζα (hellasbank.gr)'),
          findsWidgets,
        );
        // Zero user-derived URL, host, query, or canary echoes on S4!
        final String highRendered = _collectAllRenderedText(tester);
        expect(highRendered.contains('CANARY_TOKEN_8842'), isFalse);
        expect(highRendered.contains('phish-portal.invalid'), isFalse);

        // Switch live to English -> organization name & tier localize cleanly.
        await tester.tap(find.text('EN'));
        await tester.pumpAndSettle();
        expect(find.text('High risk'), findsOneWidget);
        expect(
          find.textContaining('Synthetic Bank (hellasbank.gr)'),
          findsWidgets,
        );

        // Switch back to Greek and tap Clear / New Check -> returns to clean empty S2.
        await tester.tap(find.text('ΕΛ'));
        await tester.pumpAndSettle();
        final Finder clearNewBtn = find.byKey(
          AnalysisResultScreen.clearNewCheckButtonKey,
        );
        await tester.ensureVisible(clearNewBtn);
        await tester.pumpAndSettle();
        await tester.tap(clearNewBtn);
        await tester.pumpAndSettle();
        expect(find.byType(MainInputScreen), findsOneWidget);
        expect(
          tester
              .widget<TextField>(find.byKey(MainInputScreen.inputFieldKey))
              .controller!
              .text,
          isEmpty,
        );

        // === 2. Real CAUTION outcome (unknown unlisted domain + stale registry entry) ===
        await submitAndWaitRealEngine(
          tester,
          'Δείτε το πρόγραμμα εκδηλώσεων στο https://unknown-cultural-club.gr/events?u=USER_ID_551',
        );
        expect(find.byType(AnalysisResultScreen), findsOneWidget);
        expect(find.text('Προσοχή'), findsOneWidget);
        expect(find.byIcon(Icons.warning_amber_rounded), findsWidgets);
        final String cautionRendered = _collectAllRenderedText(tester);
        expect(cautionRendered.contains('USER_ID_551'), isFalse);
        expect(cautionRendered.contains('unknown-cultural-club.gr'), isFalse);

        await tester.ensureVisible(clearNewBtn);
        await tester.pumpAndSettle();
        await tester.tap(clearNewBtn);
        await tester.pumpAndSettle();

        // === 3. Real NO_INDICATORS_DETECTED outcome (Neutral Gray + mandatory caveat) ===
        await submitAndWaitRealEngine(
          tester,
          'Υπενθύμιση: το προγραμματισμένο ραντεβού σας είναι αύριο στις 10:00 π.μ. '
          'Πληροφορίες στη σελίδα https://www.synthgov.gr/info',
        );
        expect(find.byType(AnalysisResultScreen), findsOneWidget);
        expect(find.text('Δεν εντοπίστηκαν ενδείξεις'), findsOneWidget);
        expect(
          find.textContaining(
            'Αυτό δεν σημαίνει ότι το μήνυμα είναι σίγουρα ασφαλές.',
          ),
          findsWidgets,
        );
        // Verified Greek org lookup on registryHostMatchedNotProof.
        expect(
          find.textContaining('Συνθετική Πύλη Δημοσίου (synthgov.gr)'),
          findsOneWidget,
        );
        // Verify Neutral Gray banner surface (never green, never checkmark).
        // The runtime neutral tokens in both themes, with
        // the lighter 1.5-unit neutral stroke.
        final Container bannerContainer = tester.widget<Container>(
          find.byKey(AnalysisResultScreen.riskBannerKey),
        );
        final BoxDecoration decoration =
            bannerContainer.decoration! as BoxDecoration;
        expect(decoration.color, const Color(0xFFF3F4F6));
        expect(
          (decoration.border! as Border).top,
          const BorderSide(color: Color(0xFF4B5563), width: 1.5),
        );
        expect(find.byIcon(Icons.check), findsNothing);
        expect(find.byIcon(Icons.check_circle), findsNothing);
        // Stale registry reminder surfaces oldest verified entry (`2025-01-15`).
        expect(
          find.byKey(AnalysisResultScreen.staleReminderBannerKey),
          findsOneWidget,
        );
        expect(find.textContaining('2025-01-15'), findsWidgets);
      },
    );

    testWidgets(
      'delegates truncation strictly to BoundedEngineRunner without silent editor clipping, produces CAUTION on oversized benign input, and preserves HIGH_RISK across truncation and timeout',
      (WidgetTester tester) async {
        final BoundedEngineAnalysisService service =
            BoundedEngineAnalysisService(assetBundle: realAssetBundle);
        final VerifiedEngineSession verifiedSession = await service
            .initialize();
        expect(verifiedSession.isReadyForChecks, isTrue);

        // 1. Short/ambiguous, unsupported script, oversized benign, oversized
        //    HIGH_RISK, and worker timeout inputs via real BoundedEngineRunner.
        late AnalysisResult shortRes;
        late AnalysisResult cyrillicRes;
        late AnalysisResult staleEntryRes;
        late AnalysisResult oversizedBenignRes;
        late AnalysisResult truncatedHighRes;
        late AnalysisResult timedOutHighRes;

        await tester.runAsync(() async {
          shortRes = await service.analyzeBounded(
            const AnalysisRequest(rawText: 'OK'),
            session: verifiedSession,
          );
          cyrillicRes = await service.analyzeBounded(
            const AnalysisRequest(rawText: 'Здравствуйте уважаемый клиент'),
            session: verifiedSession,
          );
          staleEntryRes = await service.analyzeBounded(
            const AnalysisRequest(
              rawText:
                  'Ενημέρωση λογαριασμού στη διεύθυνση https://www.oldutility.gr/info',
            ),
            session: verifiedSession,
          );
          oversizedBenignRes = await service.analyzeBounded(
            AnalysisRequest(
              rawText:
                  'Υπενθύμιση: το προγραμματισμένο ραντεβού σας είναι αύριο στις 10:00 π.μ. ' *
                  300,
            ),
            session: verifiedSession,
          );
          truncatedHighRes = await service.analyzeBounded(
            AnalysisRequest(
              rawText:
                  'https://synthgov.gr@evil.invalid/login ${'αβγδε ' * 6000}',
            ),
            session: verifiedSession,
          );

          // Simulate worker timeout AFTER URL stage already streamed Priority 1 HIGH_RISK!
          final BoundedEngineRunner shortTimeoutRunner = BoundedEngineRunner(
            bundle: verifiedSession.runner!.bundle,
            expectedDigests: verifiedSession.runner!.expectedDigests,
            budgets: const ExecutionBudgets(
              timeout: Duration(milliseconds: 120),
            ),
          );
          timedOutHighRes = await shortTimeoutRunner.analyzeBounded(
            const AnalysisRequest(
              rawText: 'https://synthgov.gr@evil.invalid/login',
            ),
            testOnlyStallAfterUrlStage: const Duration(milliseconds: 500),
          );
        });

        expect(shortRes.riskLevel, RiskLevel.caution);
        expect(cyrillicRes.riskLevel, RiskLevel.caution);
        expect(staleEntryRes.riskLevel, RiskLevel.caution);
        expect(
          staleEntryRes.unavailableVerifications.map(
            (EvidenceItem e) => e.localizationKey,
          ),
          contains('registryEntryStaleCaution'),
        );

        // Oversized benign (> 16,384 chars) -> CAUTION + partialAnalysisTruncated!
        expect(oversizedBenignRes.riskLevel, RiskLevel.caution);
        expect(oversizedBenignRes.isPartialAnalysis, isTrue);
        expect(
          oversizedBenignRes.unavailableVerifications.map(
            (EvidenceItem e) => e.localizationKey,
          ),
          contains('partialAnalysisTruncated'),
        );

        // Oversized adversarial (> 36,000 chars) -> HIGH_RISK survives + isPartialAnalysis!
        expect(truncatedHighRes.riskLevel, RiskLevel.highRisk);
        expect(truncatedHighRes.isPartialAnalysis, isTrue);
        expect(
          truncatedHighRes.unavailableVerifications.map(
            (EvidenceItem e) => e.localizationKey,
          ),
          contains('partialAnalysisTruncated'),
        );

        // Worker timeout after Priority 1 checkpoint preserves HIGH_RISK + sets timedOut!
        expect(timedOutHighRes.riskLevel, RiskLevel.highRisk);
        expect(timedOutHighRes.timedOut, isTrue);
        expect(timedOutHighRes.isPartialAnalysis, isTrue);
        expect(
          timedOutHighRes.metadata.rulesetVersion,
          'bounded-worker-interrupted',
        );

        // Render timedOutHighRes on S4 -> preserves HIGH_RISK + incomplete banner,
        // recovers host-verified ruleset/registry versions, and marks freshness Unavailable!
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('el'),
            supportedLocales: const <Locale>[Locale('el'), Locale('en')],
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            theme: SigouraTheme.light(),
            home: AnalysisResultScreen(
              result: timedOutHighRes,
              engineSession: verifiedSession,
              appVersion: '0.1.0+1',
              onClearAndNewCheck: () {},
              onToggleLocale: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Υψηλός κίνδυνος'), findsOneWidget);
        expect(
          find.text(
            'Μη ολοκληρωμένος έλεγχος — Είχαν ήδη εντοπιστεί ισχυρές ενδείξεις κινδύνου',
          ),
          findsOneWidget,
        );
        expect(find.textContaining('Κανόνες: 1.1.1 •'), findsOneWidget);
        expect(find.textContaining('0.1.0-synthetic-dev'), findsOneWidget);
        expect(find.text('Ενημερότητα μητρώου: Μη διαθέσιμη'), findsOneWidget);

        // 2. End-to-end UI truncation verification:
        //    (a) Pasting > 32,768 chars does NOT silently truncate inside S2 editor;
        //    (b) Submitting that oversized benign message via S2 -> S3 -> S4
        //        lets BoundedEngineRunner apply & disclose its 16,384-char limit
        //        (CAUTION + Partial check callout);
        //    (c) Pasting > 32,768 chars and editing down to a complete short
        //        benign message submits the exact edited text without any stale
        //        editor-truncation provenance floor.
        final String oversizedBenignPaste =
            'Υπενθύμιση: το προγραμματισμένο ραντεβού σας είναι αύριο στις 10:00 π.μ. ' *
            600;
        expect(oversizedBenignPaste.length, greaterThan(40000));

        await tester.pumpWidget(
          SigouraApp(
            key: UniqueKey(),
            preferencesStore: acceptedStore(),
            analysisService: service,
            clipboardReader: _StaticClipboardReader(oversizedBenignPaste),
          ),
        );
        await tester.pumpAndSettle();

        final Finder pasteBtn = find.byKey(
          MainInputScreen.pasteMessageButtonKey,
        );
        await tester.ensureVisible(pasteBtn);
        await tester.pumpAndSettle();
        await tester.tap(pasteBtn);
        await tester.pumpAndSettle();

        // Standard editor retains full 43,800-char string without silent clipping!
        expect(
          tester
              .widget<TextField>(find.byKey(MainInputScreen.inputFieldKey))
              .controller!
              .text
              .length,
          equals(oversizedBenignPaste.length),
        );

        // Submit oversized benign input -> BoundedEngineRunner returns CAUTION + Partial check!
        final Finder checkBtn = find.byKey(MainInputScreen.checkButtonKey);
        await tester.ensureVisible(checkBtn);
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          await tester.tap(checkBtn);
          await tester.pump();
          final Stopwatch sw = Stopwatch()..start();
          while (find.byType(AnalysisResultScreen).evaluate().isEmpty &&
              sw.elapsed < const Duration(seconds: 10)) {
            await Future<void>.delayed(const Duration(milliseconds: 25));
            await tester.pump();
          }
        });
        await tester.pumpAndSettle();

        expect(find.text('Προσοχή'), findsOneWidget);
        expect(find.text('Δεν εντοπίστηκαν ενδείξεις'), findsNothing);
        expect(
          find.byKey(AnalysisResultScreen.incompleteCalloutKey),
          findsOneWidget,
        );
        expect(find.textContaining('16384'), findsOneWidget);

        // Tap Clear / New Check, paste oversized text again, then edit down to a
        // complete benign reminder (< 16,384 chars) -> exact edited text is analyzed!
        final Finder clearNewBtn = find.byKey(
          AnalysisResultScreen.clearNewCheckButtonKey,
        );
        await tester.ensureVisible(clearNewBtn);
        await tester.pumpAndSettle();
        await tester.tap(clearNewBtn);
        await tester.pumpAndSettle();

        await tester.ensureVisible(pasteBtn);
        await tester.pumpAndSettle();
        await tester.tap(pasteBtn);
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<TextField>(find.byKey(MainInputScreen.inputFieldKey))
              .controller!
              .text
              .length,
          equals(oversizedBenignPaste.length),
        );

        await tester.enterText(
          find.byKey(MainInputScreen.inputFieldKey),
          'Υπενθύμιση: το προγραμματισμένο ραντεβού σας είναι αύριο στις 10:00 π.μ.',
        );
        await tester.pumpAndSettle();

        await tester.ensureVisible(checkBtn);
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          await tester.tap(checkBtn);
          await tester.pump();
          final Stopwatch sw = Stopwatch()..start();
          while (find.byType(AnalysisResultScreen).evaluate().isEmpty &&
              sw.elapsed < const Duration(seconds: 10)) {
            await Future<void>.delayed(const Duration(milliseconds: 25));
            await tester.pump();
          }
        });
        await tester.pumpAndSettle();

        expect(find.text('Δεν εντοπίστηκαν ενδείξεις'), findsOneWidget);
        expect(
          find.byKey(AnalysisResultScreen.incompleteCalloutKey),
          findsNothing,
        );
      },
    );
  });
}
