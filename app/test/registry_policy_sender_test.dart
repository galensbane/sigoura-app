// Sender policy tests (AC-REG-03/04 sender goldens, AC-REG-11 app
// side, AC-REG-12, AC-REG-17 sender parts, AC-REG-18 sender, AC-REG-19 and
// AC-REG-20 sender canaries).
//
// Every organization, domain and message here is synthetic. Strings are only
// passed to the offline engine; nothing is opened, resolved or contacted.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sigoura_app/core/app_preferences.dart';
import 'package:sigoura_app/core/engine_session.dart';
import 'package:sigoura_app/core/sender/sender_address_parser.dart';
import 'package:sigoura_app/core/sender/sender_assessment.dart';
import 'package:sigoura_app/core/sender/sender_domain_dataset.dart';
import 'package:sigoura_app/features/analyze/analysis_progress_screen.dart';
import 'package:sigoura_app/features/analyze/main_input_screen.dart';
import 'package:sigoura_app/features/result/analysis_result_screen.dart';
import 'package:sigoura_app/main.dart';
import 'package:sigoura_engine/sigoura_engine.dart';

import 'sender_test_support.dart';

// --- BEGIN SIGOURA REGISTRY A+B COMPOSITION HARNESS (identical in the baseline
// generator and the candidate test; design section 13.4) ---

/// Mirrors `runCheck` exactly, except that the pinned [referenceTimeUtc] is
/// passed to both engine requests as well as to `assessSender`. Test code
/// only; no production clock control.
Future<CheckOutcome> composeCheckAt({
  required AnalysisExecutionService service,
  required VerifiedEngineSession session,
  required String message,
  required String sender,
  required DateTime referenceTimeUtc,
  AnalysisCancellationToken? cancellationToken,
}) async {
  final AnalysisCancellationToken token =
      cancellationToken ?? AnalysisCancellationToken();
  final SenderReferenceContext context = session.senderReference;
  final ParsedSender parsed = SenderAddressParser.parse(
    sender,
    psl: context.psl,
  );

  if (!parsed.isPresent) {
    final AnalysisResult result = await service.analyzeBounded(
      AnalysisRequest(
        rawText: message,
        source: 'manual',
        referenceTimeUtc: referenceTimeUtc,
      ),
      session: session,
      cancellationToken: token,
    );
    return CheckOutcome(
      result: result,
      composition: CheckComposition.messageOnly,
    );
  }

  Future<AnalysisResult> isolated(Future<AnalysisResult> Function() run) =>
      Future<AnalysisResult>.sync(
        run,
      ).catchError((Object _) => throw StateError('harness run failed'));

  final bool hasMessage = message.trim().isNotEmpty;
  final Future<AnalysisResult>? senderFuture = parsed.isValid
      ? isolated(
          () => service.analyzeBounded(
            AnalysisRequest(
              rawText: parsed.syntheticUrl!,
              source: 'sender',
              referenceTimeUtc: referenceTimeUtc,
            ),
            session: session,
            cancellationToken: token,
          ),
        )
      : null;
  final Future<AnalysisResult>? messageFuture = hasMessage
      ? isolated(
          () => service.analyzeBounded(
            AnalysisRequest(
              rawText: message,
              source: 'manual',
              referenceTimeUtc: referenceTimeUtc,
            ),
            session: session,
            cancellationToken: token,
          ),
        )
      : null;

  final AnalysisResult? senderRun = senderFuture == null
      ? null
      : await senderFuture;
  final AnalysisResult? messageRun = messageFuture == null
      ? null
      : await messageFuture;

  final SenderAssessment assessment = assessSender(
    sender: parsed,
    senderRun: senderRun,
    messageRun: messageRun,
    context: context,
    referenceTimeUtc: referenceTimeUtc.toUtc(),
  );
  return mergeSenderAndMessage(
    sender: assessment,
    messageRun: messageRun,
    senderRun: senderRun,
    fallbackMetadata:
        session.verifiedMetadata ??
        const EngineMetadata(
          engineVersion: kSigouraEngineVersion,
          rulesetVersion: 'corrupt-or-missing',
          registryVersion: 'corrupt-or-missing',
          isAnalysisImplemented: false,
        ),
  );
}

Object? canonicalizeJson(Object? v) {
  if (v is Map) {
    final List<String> keys = v.keys.map((Object? k) => k.toString()).toList()
      ..sort();
    return <String, Object?>{
      for (final String k in keys) k: canonicalizeJson(v[k]),
    };
  }
  if (v is List) {
    return v.map(canonicalizeJson).toList();
  }
  return v;
}

/// Canonical outcome: merged result wire map without the two approved
/// metadata exclusions, plus every `CheckComposition` field.
String canonicalOutcome(CheckOutcome outcome) {
  final Map<String, Object?> wire = outcome.result.toWireMap();
  wire['metadata'] =
      Map<String, Object?>.from(wire['metadata']! as Map<String, Object?>)
        ..remove('engineVersion')
        ..remove('registryVersion');
  // Version-only ruleset relabel since the golden: map exactly the
  // production label back to the historical one; anything else still fails.
  final Map<String, Object?> metadata =
      wire['metadata']! as Map<String, Object?>;
  if (metadata['rulesetVersion'] == _kProductionRulesetVersion) {
    metadata['rulesetVersion'] = _kHistoricalRulesetVersion;
  }
  final CheckComposition c = outcome.composition;
  return jsonEncode(
    canonicalizeJson(<String, Object?>{
      'result': wire,
      'composition': <String, Object?>{
        'hasMessage': c.hasMessage,
        'hasSender': c.hasSender,
        'messageIncomplete': c.messageIncomplete,
        'messageTimedOut': c.messageTimedOut,
        'messageHadError': c.messageHadError,
        'messagePartial': c.messagePartial,
        'senderIncomplete': c.senderIncomplete,
      },
    }),
  );
}
// --- END SIGOURA REGISTRY A+B COMPOSITION HARNESS ---

// ---------------------------------------------------------------------------
// Synthetic claim fixture (Nova-equivalent, design sections 4.2 and 8.2).
// ---------------------------------------------------------------------------

const String _kClaimRegistryVersion = 'claim-test-1.2.0';

/// SHA-256 of the af63372 sender dataset (golden header `senderDataset`).
const String _kProductionRulesetVersion = '1.1.1';
const String _kHistoricalRulesetVersion = '1.1.1-phase2b';
const String _kHistoricalRulesetSha256 =
    '99590c296acda297c38316c819710ebae2b5f1b78c7b1e2b6360b6ddd568e7f2';
const String _kBaselineSenderDatasetSha256 =
    '871fae9c79eec7e3fe35c9849ae27a97de961ae0fc751d8d5f312eeeff48b835';

/// SHA-256 of the af63372 production registry (golden header `registry`).
const String _kBaselineRegistrySha256 =
    '4ab53a5054c06262fec3de5eda0da2aa61259c95fb0e59e06c1d33791b68d788';

/// SHA-256 of the immutable af63372 sender golden fixture.
const String _kSenderGoldenSha256 =
    'a32e714c4c7fedfda1b1013775a55ee39df4d020861111ccc368619116ca91b3';

/// Historical fixtures extracted byte for byte from Git.
/// Each is pinned by SHA-256 before use.
const String _kAbRegistryFixture =
    'test/fixtures/ab_production_registry.v1_2_0.json';
const String _kAbRegistrySha256 =
    '773572f34c8557f1a5b43f9070d60318d3f7e33c65a83f5e5b54f3323d5ca29e';
const String _kAbSenderFixture = 'test/fixtures/ab_sender_domains.v1_0_1.json';
const String _kAbSenderSha256 =
    'e9eac3033ffc099c6f89b5d5147b0c0e3bbc22c9a936cceb78c17d19931cd8f1';
const String _kAf63372SenderFixture =
    'test/fixtures/af63372_sender_domains.v1_0_0.json';

/// Reads a historical fixture and asserts its pinned digest first.
String _pinnedFixture(String path, String sha256) {
  final String json = File(path).readAsStringSync();
  expect(sha256HexUtf8(json), sha256, reason: path);
  return json;
}

/// Verified service over an explicit registry (development-synthetic override
/// path with real PSL, confusables and ruleset) and an explicit sender
/// dataset with its own digest. Used for mixed-version pairs only.
BoundedEngineAnalysisService _overrideService({
  required String registryJson,
  required String senderJson,
}) {
  final Map<String, String> files = readRealBundledFiles(
    includeSenderDataset: false,
  );
  return BoundedEngineAnalysisService(
    environmentMode: EngineEnvironmentMode.developmentSynthetic,
    bundleOverride: EngineAssetBundle(
      pslData: files[kAssetPathPsl]!,
      confusablesTsv: files[kAssetPathConfusables]!,
      rulesetJson: files[kAssetPathRuleset]!,
      registryJson: registryJson,
    ),
    expectedDigestsOverride: ExpectedAssetDigests(
      pslSha256: sha256HexUtf8(files[kAssetPathPsl]!),
      confusablesSha256: sha256HexUtf8(files[kAssetPathConfusables]!),
      rulesetSha256: sha256HexUtf8(files[kAssetPathRuleset]!),
      registrySha256: sha256HexUtf8(registryJson),
    ),
    senderDatasetOverride: senderJson,
    senderDatasetSha256Override: sha256HexUtf8(senderJson),
  );
}

const String _kUrgency =
    'Your account will be suspended today. Verify now at https://account-review.example/login';
const String _kEcareLink = 'https://ecare.synthnova.gr/';
const String _kLegacyLink = 'https://synthnova.gr/';
const String _kNeutralUnrelated = '"Support" <info@unrelated-shop.example>';
const String _kNeutralLookAlike = '"Support" <info@synthnovx.gr>';
const String _kNamedLookAlike = '"Synthnova" <info@synthnovx.gr>';
const String _kNamedUnrelated = '"Synthnova" <info@unrelated-shop.example>';

final DateTime _kFresh = DateTime.utc(2026, 12, 6, 12);
final DateTime _kStale = DateTime.utc(2027, 6, 1, 12);

Map<String, Object?> _claimEntry({
  required String id,
  required String category,
  required String en,
  required String el,
  required List<String> hosts,
  required List<String> targets,
  required List<String> fullHostOnly,
  required List<String> claimHosts,
  required bool eligible,
  required List<String> tokens,
  required String verifiedAt,
}) {
  return <String, Object?>{
    'id': id,
    'category': category,
    'displayNameEl': el,
    'displayNameEn': en,
    'exactHosts': hosts,
    'impersonationTargetHosts': targets,
    'fullHostOnlyTargetHosts': fullHostOnly,
    'messageClaimHosts': claimHosts,
    'senderClaimEligible': eligible,
    'authorizedSubdomainSuffixes': <String>[],
    'protectedBrandTokens': tokens,
    'verifiedAt': verifiedAt,
    'verificationSources': <Map<String, String>>[
      <String, String>{
        'title': 'Synthetic claim fixture source',
        'url': 'https://${hosts.first}/about',
        'verifiedAt': verifiedAt,
        'sourceType': 'synthetic_fixture',
      },
    ],
  };
}

/// Synthetic `1.2.0` registry. `synthnova` mirrors the design's Nova example:
/// T = [synthnova.gr], F = [ecare.synthnova.gr, synthnovatv.gr],
/// recognition-only www.synthnova.gr, M = [synthnova.gr], eligible.
/// `synthmail` is full-host-only and claim-ineligible. With [legacy] the same
/// hosts are written as a `1.1.0` registry (T = M = exactHosts).
String _claimRegistryJson(String verifiedAt, {bool legacy = false}) {
  final List<Map<String, Object?>> entries = <Map<String, Object?>>[
    _claimEntry(
      id: 'synthmail',
      category: 'utility',
      en: 'Synthmail',
      el: 'Σύνθμεηλ',
      hosts: <String>['webmail.synthmail.gr'],
      targets: <String>[],
      fullHostOnly: <String>['webmail.synthmail.gr'],
      claimHosts: <String>[],
      eligible: false,
      tokens: <String>[],
      verifiedAt: verifiedAt,
    ),
    _claimEntry(
      id: 'synthnova',
      category: 'telecom',
      en: 'Synthnova',
      el: 'Σύνθνοβα',
      hosts: <String>[
        'ecare.synthnova.gr',
        'synthnova.gr',
        'synthnovatv.gr',
        'www.synthnova.gr',
      ],
      targets: <String>['synthnova.gr'],
      fullHostOnly: <String>['ecare.synthnova.gr', 'synthnovatv.gr'],
      claimHosts: <String>['synthnova.gr'],
      eligible: true,
      tokens: <String>['Synthnova Account'],
      verifiedAt: verifiedAt,
    ),
  ];
  if (legacy) {
    for (final Map<String, Object?> e in entries) {
      e
        ..remove('impersonationTargetHosts')
        ..remove('fullHostOnlyTargetHosts')
        ..remove('messageClaimHosts')
        ..remove('senderClaimEligible');
    }
  }
  return const JsonEncoder.withIndent('  ').convert(<String, Object?>{
    'schemaVersion': legacy ? '1.1.0' : '1.2.0',
    'registryVersion': _kClaimRegistryVersion,
    'country': 'GR',
    'generatedAt': verifiedAt,
    'entries': entries,
  });
}

/// Synthetic sender dataset bound to the claim registry: one documented
/// domain, `news.synthnova.gr`.
String _claimSenderJson(String verifiedAt) {
  return const JsonEncoder.withIndent('  ').convert(<String, Object?>{
    'schemaVersion': '1.0.0',
    'datasetVersion': '1.0.0',
    'registryVersion': _kClaimRegistryVersion,
    'generatedAt': verifiedAt,
    'entries': <Object?>[
      <String, Object?>{
        'organizationId': 'synthnova',
        'emailDomains': <Object?>[
          <String, Object?>{
            'domain': 'news.synthnova.gr',
            'evidence': 'published_contact',
            'verifiedAt': verifiedAt,
            'sources': <Object?>[
              <String, String>{
                'title': 'Synthetic contact page',
                'url': 'https://www.synthnova.gr/contact',
                'verifiedAt': verifiedAt,
                'sourceType': 'primary_official',
              },
            ],
          },
        ],
      },
    ],
  });
}

String _isoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

/// Real verified service and session over the synthetic claim registry
/// (development-synthetic override path; real PSL, confusables, ruleset,
/// `SigouraEngine` and `BoundedEngineRunner`).
Future<({BoundedEngineAnalysisService service, VerifiedEngineSession session})>
_claimSession(String verifiedAt, {bool legacy = false}) async {
  final Map<String, String> files = readRealBundledFiles(
    includeSenderDataset: false,
  );
  final String registryJson = _claimRegistryJson(verifiedAt, legacy: legacy);
  final String senderJson = _claimSenderJson(verifiedAt);
  final BoundedEngineAnalysisService service = BoundedEngineAnalysisService(
    environmentMode: EngineEnvironmentMode.developmentSynthetic,
    bundleOverride: EngineAssetBundle(
      pslData: files[kAssetPathPsl]!,
      confusablesTsv: files[kAssetPathConfusables]!,
      rulesetJson: files[kAssetPathRuleset]!,
      registryJson: registryJson,
    ),
    expectedDigestsOverride: ExpectedAssetDigests(
      pslSha256: sha256HexUtf8(files[kAssetPathPsl]!),
      confusablesSha256: sha256HexUtf8(files[kAssetPathConfusables]!),
      rulesetSha256: sha256HexUtf8(files[kAssetPathRuleset]!),
      registrySha256: sha256HexUtf8(registryJson),
    ),
    senderDatasetOverride: senderJson,
    senderDatasetSha256Override: sha256HexUtf8(senderJson),
  );
  final VerifiedEngineSession session = await service.initialize();
  expect(session.isReadyForChecks, isTrue);
  expect(session.senderReference.dataset, isNotNull);
  return (service: service, session: session);
}

List<EvidenceItem> _items(AnalysisResult r) => <EvidenceItem>[
  ...r.observedEvidence,
  ...r.heuristicInferences,
  ...r.unavailableVerifications,
];

Iterable<EvidenceItem> _withRule(CheckOutcome o, String ruleId) =>
    _items(o.result).where((EvidenceItem e) => e.ruleId == ruleId);

bool _hasMismatch(CheckOutcome o, [String org = 'Synthnova']) => _withRule(
  o,
  'SENDER_CLAIM_MISMATCH',
).any((EvidenceItem e) => e.params['organization'] == org);

bool _hasCompoundA(CheckOutcome o) =>
    _withRule(o, 'SENDER_COMPOUND_SAME_ORGANIZATION').isNotEmpty;

bool _hasCompoundB(CheckOutcome o) =>
    _withRule(o, 'SENDER_COMPOUND_MESSAGE_SIGNALS').isNotEmpty;

String? _markerOf(CheckOutcome o, String ruleId) {
  final Iterable<EvidenceItem> found = _withRule(o, ruleId);
  expect(found, isNotEmpty, reason: '$ruleId expected');
  return found.first.params[kRegistryClaimScopeParam];
}

/// Delegates to the session's real bounded runner and stalls the selected
/// run after its URL stage so its existing deadline expires.
class _StallingService implements AnalysisExecutionService {
  _StallingService(this.stallSources);

  final Set<String> stallSources;

  @override
  Future<VerifiedEngineSession> initialize() =>
      throw UnimplementedError('not used');

  @override
  Future<AnalysisResult> analyzeBounded(
    AnalysisRequest request, {
    required VerifiedEngineSession session,
    AnalysisCancellationToken? cancellationToken,
  }) {
    return session.runner!.analyzeBounded(
      request,
      cancellationToken: cancellationToken,
      testOnlyStallAfterUrlStage: stallSources.contains(request.source)
          ? const Duration(seconds: 3)
          : null,
    );
  }
}

/// App-shell fake: runs complete only when the test says so.
class _PendingService implements AnalysisExecutionService {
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
  Future<VerifiedEngineSession> initialize() async => readyFakeSession();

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
}

AnalysisResult _highRun() => syntheticResult(
  riskLevel: RiskLevel.highRisk,
  items: <EvidenceItem>[
    evidence('URL_BANK_LOOKALIKE_DOMAIN', severity: EvidenceSeverity.high),
    evidence(
      'REGISTRY_EXACT_HOST_MATCH',
      params: <String, String>{
        'organization': 'Eurobank',
        kRegistryClaimScopeParam: kRegistryClaimScopeDestinationOnly,
      },
    ),
  ],
);

AnalysisResult _cautionRun(AnalysisRequest r) => r.source == 'sender'
    ? syntheticResult(
        items: <EvidenceItem>[
          evidence('URL_UNKNOWN_DOMAIN', localizationKey: 'urlUnknownDomain'),
        ],
      )
    : syntheticResult(riskLevel: RiskLevel.noIndicatorsDetected);

Future<void> _enterBoth(
  WidgetTester tester,
  String message,
  String sender,
) async {
  await tester.enterText(find.byKey(MainInputScreen.inputFieldKey), message);
  await tester.enterText(find.byKey(MainInputScreen.senderFieldKey), sender);
  await tester.pumpAndSettle();
}

Future<void> _tapCheck(WidgetTester tester) async {
  final Finder check = find.byKey(MainInputScreen.checkButtonKey);
  await tester.ensureVisible(check);
  await tester.pumpAndSettle();
  await tester.tap(check);
  await tester.pump();
}

void main() {
  group('AC-REG-03/04 sender goldens (immutable af63372 baseline)', () {
    test('provenance: header, pinned times and asset digests', () {
      final Map<String, Object?> golden =
          jsonDecode(
                _pinnedFixture(
                  'test/fixtures/legacy_af63372_sender_golden.json',
                  _kSenderGoldenSha256,
                ),
              )
              as Map<String, Object?>;
      final Map<String, Object?> header =
          golden['header']! as Map<String, Object?>;
      expect(header['kind'], 'sigoura-registry-legacy-sender-golden');
      expect(
        header['sourceCommit'],
        'af63372cff65f5e42623791b74dc3eb21755530d',
      );
      expect(header['baselineEngineVersion'], '0.5.1-phase2b');
      expect(header['baselineRegistryVersion'], '1.1.0');
      expect(header['baselineSenderDatasetVersion'], '1.0.0');
      expect(header['referenceTimesUtc'], <String, String>{
        'fresh': '2026-12-06T12:00:00.000Z',
        'stale': '2027-06-01T12:00:00.000Z',
      });
      final Map<String, Object?> digests =
          header['assetSha256']! as Map<String, Object?>;
      final Map<String, String> files = readRealBundledFiles();
      // PSL and confusables are unchanged; the ruleset differs only in its
      // version label; registry and sender dataset are the migrated
      // candidates.
      expect(digests['psl'], sha256HexUtf8(files[kAssetPathPsl]!));
      expect(
        digests['confusables'],
        sha256HexUtf8(files[kAssetPathConfusables]!),
      );
      expect(digests['ruleset'], _kHistoricalRulesetSha256);
      const String productionLabel =
          '"rulesetVersion": "$_kProductionRulesetVersion"';
      final String ruleset = files[kAssetPathRuleset]!;
      expect(productionLabel.allMatches(ruleset), hasLength(1));
      expect(
        sha256HexUtf8(
          ruleset.replaceFirst(
            productionLabel,
            '"rulesetVersion": "$_kHistoricalRulesetVersion"',
          ),
        ),
        _kHistoricalRulesetSha256,
      );
      expect(digests['registry'], _kBaselineRegistrySha256);
      expect(digests['senderDataset'], _kBaselineSenderDatasetSha256);
      expect(
        sha256HexUtf8(files[kAssetPathProductionRegistry]!),
        isNot(_kBaselineRegistrySha256),
      );
      final List<Object?> cases = golden['cases']! as List<Object?>;
      expect(cases, hasLength(header['caseCount']));
      expect(
        (golden['results']! as List<Object?>).length,
        header['distinctResultCount'],
      );
      final Set<String> groups = <String>{
        for (final Object? c in cases)
          ((c! as Map<String, Object?>)['group']! as String).split(':').first,
      };
      expect(
        groups,
        containsAll(<String>[
          'name',
          'message-claim',
          'website-only',
          'name-only-lookalike',
          'dataset-unavailable',
          'existing-sender',
          'compound-b',
          'compound-ab',
          'documented',
          'unlisted',
        ]),
      );
    });

    test('candidate composition equals the baseline for every case at both '
        'pinned times (registry 1.3.0 + sender dataset 1.1.0; no '
        'reviewed differences)', () async {
      final Map<String, Object?> golden =
          jsonDecode(
                File(
                  'test/fixtures/legacy_af63372_sender_golden.json',
                ).readAsStringSync(),
              )
              as Map<String, Object?>;
      final List<String> results = (golden['results']! as List<Object?>)
          .cast<String>();
      final Map<String, DateTime> times = <String, DateTime>{
        'fresh': _kFresh,
        'stale': _kStale,
      };
      final BoundedEngineAnalysisService withDataset = productionService();
      final BoundedEngineAnalysisService withoutDataset = productionService(
        includeSenderDataset: false,
      );
      final VerifiedEngineSession sessionA = await withDataset.initialize();
      final VerifiedEngineSession sessionB = await withoutDataset.initialize();
      expect(sessionA.isReadyForChecks, isTrue);
      expect(sessionA.senderReference.dataset, isNotNull);
      expect(sessionA.senderReference.registry!.registryVersion, '1.3.0');
      expect(sessionA.senderReference.dataset!.datasetVersion, '1.1.0');
      expect(sessionB.senderReference.dataset, isNull);

      final List<String> mismatches = <String>[];
      int runs = 0;
      for (final Object? raw in golden['cases']! as List<Object?>) {
        final Map<String, Object?> c = raw! as Map<String, Object?>;
        final bool ds = c['dataset']! as bool;
        final Map<String, Object?> byTime =
            c['results']! as Map<String, Object?>;
        for (final MapEntry<String, DateTime> t in times.entries) {
          final CheckOutcome outcome = await composeCheckAt(
            service: ds ? withDataset : withoutDataset,
            session: ds ? sessionA : sessionB,
            message: c['message']! as String,
            sender: c['sender']! as String,
            referenceTimeUtc: t.value,
          );
          runs++;
          expect(outcome.result.metadata.engineVersion, '0.6.0');
          expect(outcome.result.metadata.registryVersion, '1.3.0');
          if (canonicalOutcome(outcome) != results[byTime[t.key]! as int]) {
            mismatches.add('${c['id']}@${t.key}');
          }
        }
      }
      expect(runs, (golden['cases']! as List<Object?>).length * 2);
      expect(mismatches, isEmpty, reason: 'differing cases: $mismatches');
    }, timeout: const Timeout(Duration(minutes: 30)));

    test('harness mirrors runCheck: same runs, sources and outcome', () async {
      final VerifiedEngineSession session = readyFakeSession();
      Future<AnalysisResult> respond(AnalysisRequest r) async =>
          r.source == 'sender'
          ? syntheticResult(
              items: <EvidenceItem>[
                evidence(
                  'URL_LOOKALIKE_DOMAIN_SIMILARITY',
                  signalType: SignalType.heuristicInference,
                  params: <String, String>{'organization': 'Eurobank'},
                ),
              ],
            )
          : syntheticResult(
              items: <EvidenceItem>[
                evidence(
                  'SE_MANIPULATIVE_URGENCY',
                  signalType: SignalType.heuristicInference,
                ),
                evidence(
                  'REGISTRY_EXACT_HOST_MATCH',
                  params: <String, String>{'organization': 'Eurobank'},
                ),
              ],
            );
      final List<(String, String)> inputs = <(String, String)>[
        ('Synthetic message', ''),
        ('Synthetic message', '"Eurobank" <info@eurobamk.gr>'),
        ('', 'info@eurobamk.gr'),
        ('Synthetic message', 'not-an-address'),
        ('', '"Name" <broken@>'),
      ];
      for (final (String message, String sender) in inputs) {
        final RecordingAnalysisService a = RecordingAnalysisService(respond);
        final RecordingAnalysisService b = RecordingAnalysisService(respond);
        final CheckOutcome viaRunCheck = await runCheck(
          service: a,
          session: session,
          message: message,
          sender: sender,
          cancellationToken: AnalysisCancellationToken(),
          referenceTimeUtc: _kFresh,
        );
        final CheckOutcome viaHarness = await composeCheckAt(
          service: b,
          session: session,
          message: message,
          sender: sender,
          referenceTimeUtc: _kFresh,
        );
        expect(
          <(String, String?)>[
            for (final AnalysisRequest r in b.requests) (r.rawText, r.source),
          ],
          <(String, String?)>[
            for (final AnalysisRequest r in a.requests) (r.rawText, r.source),
          ],
        );
        for (final AnalysisRequest r in b.requests) {
          expect(r.referenceTimeUtc, _kFresh);
        }
        expect(canonicalOutcome(viaHarness), canonicalOutcome(viaRunCheck));
      }
    });
  });

  group('Sender dataset 1.0.1 metadata reissue (historical)', () {
    test('versions and binding agree; records are byte-identical to '
        'af63372', () {
      final String reissue = _pinnedFixture(
        _kAbSenderFixture,
        _kAbSenderSha256,
      );
      final Map<String, Object?> doc =
          jsonDecode(reissue) as Map<String, Object?>;
      expect(doc['schemaVersion'], '1.0.0');
      expect(doc['datasetVersion'], '1.0.1');
      expect(doc['registryVersion'], '1.2.0');
      expect(doc['generatedAt'], '2026-12-06');
      // Reverting only the three header values reproduces the af63372 bytes.
      final String reverted = reissue
          .replaceFirst(
            '"datasetVersion": "1.0.1"',
            '"datasetVersion": "1.0.0"',
          )
          .replaceFirst(
            '"registryVersion": "1.2.0"',
            '"registryVersion": "1.1.0"',
          )
          .replaceFirst(
            '"generatedAt": "2026-12-06"',
            '"generatedAt": "2026-12-02"',
          );
      expect(sha256HexUtf8(reverted), _kBaselineSenderDatasetSha256);
      expect(
        reverted,
        _pinnedFixture(_kAf63372SenderFixture, _kBaselineSenderDatasetSha256),
      );
      final PublicSuffixList psl = PublicSuffixList.parse(
        File(kAssetPathPsl).readAsStringSync(),
      );
      final SenderDomainDataset parsed = SenderDomainDataset.parse(
        reissue,
        registry: TrustedDomainRegistry.fromJsonString(
          _pinnedFixture(_kAbRegistryFixture, _kAbRegistrySha256),
          psl: psl,
        ),
        psl: psl,
      );
      expect(parsed.datasetVersion, '1.0.1');
      expect(parsed.records, hasLength(5));
    });
  });

  group('Sender dataset 1.1.0', () {
    test('versions, binding, manifest and digest pin agree', () {
      final String current = File(kAssetPathSenderDataset).readAsStringSync();
      expect(sha256HexUtf8(current), kSenderDatasetSha256);
      expect(
        kSenderDatasetSha256,
        'faeb44279905af5531a46135549a3f3c19a4b5a5d7f439786f1646b5b07055f2',
      );
      final Map<String, Object?> doc =
          jsonDecode(current) as Map<String, Object?>;
      expect(doc['schemaVersion'], '1.0.0');
      expect(doc['datasetVersion'], '1.1.0');
      expect(doc['registryVersion'], '1.3.0');
      final Map<String, Object?> manifest =
          jsonDecode(
                File(
                  'assets/sender/SENDER_DATASETS_MANIFEST.json',
                ).readAsStringSync(),
              )
              as Map<String, Object?>;
      final Map<String, Object?> record =
          (manifest['datasets']! as List<Object?>).single!
              as Map<String, Object?>;
      expect(record['version'], '1.1.0');
      expect(record['schemaVersion'], '1.0.0');
      expect(record['registryVersion'], '1.3.0');
      expect(record['sha256'], kSenderDatasetSha256);
      final SenderDomainDataset parsed = realSenderContext().dataset!;
      expect(parsed.datasetVersion, '1.1.0');
      expect(parsed.records, hasLength(14));
    });

    test('the five legacy records are identical; the nine added records are '
        'exactly the reviewed ones', () {
      List<Map<String, Object?>> entries(String json) =>
          ((jsonDecode(json) as Map<String, Object?>)['entries']!
                  as List<Object?>)
              .cast<Map<String, Object?>>();
      final Map<String, Map<String, Object?>> legacy =
          <String, Map<String, Object?>>{
            for (final Map<String, Object?> e in entries(
              _pinnedFixture(_kAbSenderFixture, _kAbSenderSha256),
            ))
              e['organizationId']! as String: e,
          };
      expect(legacy.keys, <String>[
        'bank-of-greece',
        'e-efka',
        'eurobank',
        'national-bank-of-greece',
        'piraeus-bank',
      ]);
      final List<(String, String, String, String)> added =
          <(String, String, String, String)>[];
      for (final Map<String, Object?> e in entries(
        File(kAssetPathSenderDataset).readAsStringSync(),
      )) {
        final String id = e['organizationId']! as String;
        if (legacy.containsKey(id)) {
          expect(jsonEncode(e), jsonEncode(legacy[id]), reason: id);
          continue;
        }
        for (final Map<String, Object?> d
            in (e['emailDomains']! as List<Object?>)
                .cast<Map<String, Object?>>()) {
          added.add((
            id,
            d['domain']! as String,
            d['evidence']! as String,
            d['verifiedAt']! as String,
          ));
        }
      }
      expect(added, const <(String, String, String, String)>[
        ('aegean-airlines', 'aegeanair.com', 'published_contact', '2026-12-07'),
        (
          'aegean-motorway',
          'aegeanmotorway.gr',
          'published_contact',
          '2026-12-07',
        ),
        ('athens-airport', 'aia.gr', 'published_contact', '2026-12-07'),
        (
          'bank-of-thessaly',
          'bankofthessaly.gr',
          'published_contact',
          '2026-12-07',
        ),
        ('efood', 'e-food.gr', 'published_contact', '2026-12-07'),
        (
          'fysiko-aerio',
          'fysikoaerioellados.gr',
          'published_contact',
          '2026-12-07',
        ),
        ('idika', 'idika.gr', 'published_contact', '2026-12-07'),
        ('wolt', 'wolt.com', 'published_contact', '2026-12-07'),
        ('xe', 'xe.gr', 'published_contact', '2026-12-07'),
      ]);
    });
  });

  group('AC-REG-11 claim marker, app side', () {
    late TrustedDomainRegistry registry;
    late PublicSuffixList psl;
    setUpAll(() {
      psl = PublicSuffixList.parse(File(kAssetPathPsl).readAsStringSync());
      registry = TrustedDomainRegistry.fromJsonString(
        _claimRegistryJson('2026-11-30'),
        psl: psl,
      );
    });

    Set<String> claims(String sender, List<EvidenceItem> items) =>
        claimedOrganizationIds(
          sender: SenderAddressParser.parse(sender, psl: psl),
          messageRun: syntheticResult(items: items),
          registry: registry,
        );

    EvidenceItem rec(String ruleId, String org, [String? marker]) => evidence(
      ruleId,
      params: <String, String>{
        'organization': org,
        kRegistryClaimScopeParam: ?marker,
      },
    );

    test('a marked recognition item creates no claim; unmarked claims', () {
      for (final String rule in <String>[
        'REGISTRY_EXACT_HOST_MATCH',
        'REGISTRY_ENTRY_STALE',
      ]) {
        expect(
          claims(_kNeutralUnrelated, <EvidenceItem>[
            rec(rule, 'Synthnova', kRegistryClaimScopeDestinationOnly),
          ]),
          isEmpty,
        );
        expect(
          claims(_kNeutralUnrelated, <EvidenceItem>[rec(rule, 'Synthnova')]),
          <String>{'synthnova'},
        );
      }
    });

    test('an unknown marker value, or the key on another rule, is treated '
        'as unmarked (claim retained)', () {
      expect(
        claims(_kNeutralUnrelated, <EvidenceItem>[
          rec('REGISTRY_EXACT_HOST_MATCH', 'Synthnova', 'otherScope'),
        ]),
        <String>{'synthnova'},
      );
      for (final String rule in <String>[
        'URL_BRAND_NAME_IN_UNLISTED_DOMAIN',
        'URL_HOMOGLYPH_BRAND_SPOOF',
        'REGISTRY_AUTHORIZED_SUBDOMAIN_MATCH',
      ]) {
        expect(
          claims(_kNeutralUnrelated, <EvidenceItem>[
            rec(rule, 'Synthnova', kRegistryClaimScopeDestinationOnly),
          ]),
          <String>{'synthnova'},
          reason: rule,
        );
      }
    });

    test('an ineligible entry is never claimed on either channel', () {
      expect(
        claims(_kNeutralUnrelated, <EvidenceItem>[
          rec('REGISTRY_EXACT_HOST_MATCH', 'Synthmail'),
          rec('URL_BRAND_NAME_IN_UNLISTED_DOMAIN', 'Synthmail'),
        ]),
        isEmpty,
      );
      expect(
        claims('"Synthmail" <info@unrelated-shop.example>', const []),
        isEmpty,
      );
      expect(claims('synthmail@unrelated-shop.example', const []), isEmpty);
      expect(claims(_kNamedUnrelated, const []), <String>{'synthnova'});
      expect(
        claims('"Synthnova Account" <x@unrelated-shop.example>', const []),
        <String>{'synthnova'},
      );
    });

    test('legacy A+B production data never carries the marker (app pin)', () {
      final TrustedDomainRegistry ab = TrustedDomainRegistry.fromJsonString(
        _pinnedFixture(_kAbRegistryFixture, _kAbRegistrySha256),
        psl: psl,
      );
      expect(ab.entries, hasLength(45));
      for (final RegistryEntry e in ab.entries) {
        expect(e.senderClaimEligible, isTrue, reason: e.id);
        expect(e.messageClaimHosts, e.exactHosts, reason: e.id);
      }
    });

    test('Production registry: legacy hosts keep their claim policy; every '
        'added host carries destinationOnly', () {
      final Set<String> legacyHosts = <String>{
        for (final RegistryEntry e in TrustedDomainRegistry.fromJsonString(
          _pinnedFixture(_kAbRegistryFixture, _kAbRegistrySha256),
          psl: psl,
        ).entries)
          ...e.exactHosts,
      };
      final Map<String, String> files = readRealBundledFiles(
        includeSenderDataset: false,
      );
      final SigouraEngine engine = SigouraEngine.fromAssetStrings(
        EngineAssetBundle(
          pslData: files[kAssetPathPsl]!,
          confusablesTsv: files[kAssetPathConfusables]!,
          rulesetJson: files[kAssetPathRuleset]!,
          registryJson: files[kAssetPathProductionRegistry]!,
        ),
        expectedDigests: const ExpectedAssetDigests.bundledWithRegistry(
          registrySha256: kProductionRegistrySha256,
        ),
      );
      expect(engine.hasAssetIntegrityError, isFalse);
      final Set<String> added = <String>{};
      for (final RegistryEntry e in realPslAndRegistry().registry.entries) {
        for (final String host in e.exactHosts) {
          final List<EvidenceItem> exact = _items(
            engine.analyze(
              AnalysisRequest(
                rawText: 'https://$host/',
                referenceTimeUtc: _kFresh,
              ),
            ),
          ).where((i) => i.ruleId == 'REGISTRY_EXACT_HOST_MATCH').toList();
          expect(exact, hasLength(1), reason: host);
          if (legacyHosts.contains(host)) {
            expect(e.messageClaimHosts, contains(host), reason: host);
            expect(
              exact.single.params.containsKey(kRegistryClaimScopeParam),
              isFalse,
              reason: host,
            );
          } else {
            added.add(host);
            expect(e.messageClaimHosts, isNot(contains(host)), reason: host);
            expect(
              exact.single.params[kRegistryClaimScopeParam],
              kRegistryClaimScopeDestinationOnly,
              reason: host,
            );
          }
        }
      }
      expect(added, hasLength(113));
      expect(
        added,
        containsAll(<String>['1521.aade.gr', 'webchannel.1521.aade.gr']),
      );
    });
  });

  group('AC-REG-12 claims and compounds (N1-N9, pinned-time harness)', () {
    late BoundedEngineAnalysisService service;
    late VerifiedEngineSession session;
    setUpAll(() async {
      final ({
        BoundedEngineAnalysisService service,
        VerifiedEngineSession session,
      })
      s = await _claimSession('2026-11-30');
      service = s.service;
      session = s.session;
    });

    Future<CheckOutcome> at(String message, String sender, [DateTime? t]) =>
        composeCheckAt(
          service: service,
          session: session,
          message: message,
          sender: sender,
          referenceTimeUtc: t ?? _kFresh,
        );

    test('look-alike sender fixture is a genuine same-organization '
        'look-alike (non-vacuity)', () async {
      final CheckOutcome o = await at('', _kNeutralLookAlike);
      expect(
        _withRule(o, 'SENDER_LOOKALIKE').map((e) => e.params['organization']),
        contains('Synthnova'),
      );
      expect(o.result.riskLevel, RiskLevel.caution);
    });

    test('N1 eCare link only, unrelated sender, neutral name: no claim, '
        'no mismatch, sender CAUTION (unlisted)', () async {
      final CheckOutcome o = await at(
        'Please view your bill at $_kEcareLink',
        _kNeutralUnrelated,
      );
      expect(
        _markerOf(o, 'REGISTRY_EXACT_HOST_MATCH'),
        kRegistryClaimScopeDestinationOnly,
      );
      expect(_hasMismatch(o), isFalse);
      expect(ruleIdsOf(o.result), contains('SENDER_UNLISTED'));
      expect(o.result.riskLevel, RiskLevel.caution);
    });

    test('N2 eCare link, same-organization look-alike sender, neutral name: '
        'no compound (a), CAUTION look-alike', () async {
      final CheckOutcome o = await at(
        'Please view your bill at $_kEcareLink',
        _kNeutralLookAlike,
      );
      expect(_hasCompoundA(o), isFalse);
      expect(_hasMismatch(o), isFalse);
      expect(ruleIdsOf(o.result), contains('SENDER_LOOKALIKE'));
      expect(o.result.riskLevel, RiskLevel.caution);
    });

    test('N3 eCare link, "Synthnova" display name, look-alike sender: '
        'compound (a) HIGH_RISK', () async {
      final CheckOutcome o = await at(
        'Please view your bill at $_kEcareLink',
        _kNamedLookAlike,
      );
      expect(_hasCompoundA(o), isTrue);
      expect(o.result.riskLevel, RiskLevel.highRisk);
    });

    test('N4 legacy claim-host link, look-alike sender, neutral name: '
        'compound (a) HIGH_RISK', () async {
      final CheckOutcome o = await at(
        'Please view your bill at $_kLegacyLink',
        _kNeutralLookAlike,
      );
      expect(_markerOf(o, 'REGISTRY_EXACT_HOST_MATCH'), isNull);
      expect(_hasCompoundA(o), isTrue);
      expect(o.result.riskLevel, RiskLevel.highRisk);
    });

    test('N5 N1 and N4 beyond 180 days: same claim outcomes; the stale '
        'companion carries the same marker decision', () async {
      final CheckOutcome n1 = await at(
        'Please view your bill at $_kEcareLink',
        _kNeutralUnrelated,
        _kStale,
      );
      expect(
        _markerOf(n1, 'REGISTRY_ENTRY_STALE'),
        kRegistryClaimScopeDestinationOnly,
      );
      expect(
        _markerOf(n1, 'REGISTRY_EXACT_HOST_MATCH'),
        kRegistryClaimScopeDestinationOnly,
      );
      expect(_hasMismatch(n1), isFalse);
      expect(n1.result.riskLevel, RiskLevel.caution);

      final CheckOutcome n4 = await at(
        'Please view your bill at $_kLegacyLink',
        _kNeutralLookAlike,
        _kStale,
      );
      expect(_markerOf(n4, 'REGISTRY_ENTRY_STALE'), isNull);
      expect(_hasCompoundA(n4), isTrue);
      expect(n4.result.riskLevel, RiskLevel.highRisk);
    });

    test('N6 legacy + eCare links, look-alike sender: compound (a) '
        'HIGH_RISK (claim from the legacy link retained)', () async {
      final CheckOutcome o = await at(
        'Bill: $_kEcareLink account: $_kLegacyLink',
        _kNeutralLookAlike,
      );
      expect(_hasCompoundA(o), isTrue);
      expect(o.result.riskLevel, RiskLevel.highRisk);
    });

    test('N7 eCare link + qualifying SE_* urgency, look-alike sender: '
        'compound (b) HIGH_RISK, independent of claims', () async {
      final CheckOutcome o = await at(
        '$_kUrgency $_kEcareLink',
        _kNeutralLookAlike,
      );
      expect(_hasCompoundA(o), isFalse);
      expect(_hasCompoundB(o), isTrue);
      expect(o.result.riskLevel, RiskLevel.highRisk);
    });

    test('N8 independent HIGH_RISK is preserved (message userinfo spoof; '
        'sender-run homoglyph)', () async {
      final CheckOutcome message = await at(
        'Bill: $_kEcareLink and https://synthnova.gr@evil.example/login',
        _kNeutralUnrelated,
      );
      expect(message.result.riskLevel, RiskLevel.highRisk);
      final CheckOutcome sender = await at(
        'Please view your bill at $_kEcareLink',
        '"Support" <info@synthnоva.gr>',
      );
      expect(sender.result.riskLevel, RiskLevel.highRisk);
      expect(_hasCompoundA(sender), isFalse);
    });

    test('N9 eCare link, unrelated sender, "Synthnova" display name: '
        'mismatch CAUTION (channel 1 unchanged)', () async {
      final CheckOutcome o = await at(
        'Please view your bill at $_kEcareLink',
        _kNamedUnrelated,
      );
      expect(_hasMismatch(o), isTrue);
      expect(_hasCompoundA(o), isFalse);
      expect(o.result.riskLevel, RiskLevel.caution);
    });

    test('eligible versus ineligible entries on both channels', () async {
      // Channel 2, eligible claim host: mismatch.
      expect(
        _hasMismatch(await at('Account: $_kLegacyLink', _kNeutralUnrelated)),
        isTrue,
      );
      // Channel 2, ineligible entry: no claim.
      final CheckOutcome mail = await at(
        'Mail: https://webmail.synthmail.gr/',
        _kNeutralUnrelated,
      );
      expect(_withRule(mail, 'SENDER_CLAIM_MISMATCH'), isEmpty);
      // Channel 1, ineligible display name and local part: no claim.
      expect(
        _withRule(
          await at('', '"Synthmail" <info@unrelated-shop.example>'),
          'SENDER_CLAIM_MISMATCH',
        ),
        isEmpty,
      );
      expect(
        _withRule(
          await at('', 'synthmail@unrelated-shop.example'),
          'SENDER_CLAIM_MISMATCH',
        ),
        isEmpty,
      );
      // Channel 1, eligible display name: mismatch.
      expect(_hasMismatch(await at('', _kNamedUnrelated)), isTrue);
    });

    test('full-host-only look-alike sender with a qualifying SE_* rule: '
        'HIGH_RISK preserved', () async {
      final CheckOutcome o = await at(
        _kUrgency,
        '"Support" <info@synthnovatv.gr.account-mail.example>',
      );
      expect(
        _withRule(o, 'SENDER_LOOKALIKE').map((e) => e.params['organization']),
        contains('Synthnova'),
      );
      expect(o.result.riskLevel, RiskLevel.highRisk);
      // Recorded behavior: the unchanged compound (b) definition
      // (kSenderLookAlikeRuleIds) contains no full-host-only rule ID, so the
      // HIGH_RISK comes from the HIGH sender-run item, not from the compound.
      expect(_hasCompoundB(o), isFalse);
    });

    test('website-only and mismatch coexist for a non-full-identity host '
        'of the claimed entry', () async {
      final CheckOutcome o = await at('', '"Synthnova" <info@synthnovatv.gr>');
      expect(
        _withRule(
          o,
          'SENDER_WEBSITE_ONLY',
        ).map((EvidenceItem e) => e.params['organization']),
        contains('Synthnova'),
      );
      expect(_hasMismatch(o), isTrue);
      expect(o.result.riskLevel, RiskLevel.caution);
    });

    test('own-domain exemption comes from full identity targets only '
        '(private-aware PSL)', () async {
      // Under the full identity target registrable: exempt.
      expect(
        _hasMismatch(await at('', '"Synthnova" <info@mail.synthnova.gr>')),
        isFalse,
      );
      final CheckOutcome ecare = await at(
        '',
        '"Synthnova" <info@ecare.synthnova.gr>',
      );
      expect(_hasMismatch(ecare), isFalse);
      expect(ruleIdsOf(ecare.result), contains('SENDER_WEBSITE_ONLY'));
      // Registrable of a full-host-only host: not exempt.
      expect(
        _hasMismatch(await at('', '"Synthnova" <info@x.synthnovatv.gr>')),
        isTrue,
      );
      // Documented sender of the claimed entry: exempt.
      final CheckOutcome documented = await at(
        '',
        '"Synthnova" <info@news.synthnova.gr>',
      );
      expect(
        ruleIdsOf(documented.result),
        contains('SENDER_DOCUMENTED_DOMAIN'),
      );
      expect(_hasMismatch(documented), isFalse);
    });

    test('private-suffix sender keeps the legacy result (mismatch with both '
        '1.2.0 policy data and the same hosts as legacy 1.1.0)', () async {
      const String sender = '"Synthnova" <info@synthnova.blogspot.com>';
      final CheckOutcome candidate = await at('', sender);
      expect(_hasMismatch(candidate), isTrue);
      final ({
        BoundedEngineAnalysisService service,
        VerifiedEngineSession session,
      })
      legacy = await _claimSession('2026-11-30', legacy: true);
      expect(legacy.session.senderReference.registry!.schemaVersion, '1.1.0');
      final CheckOutcome legacyOutcome = await composeCheckAt(
        service: legacy.service,
        session: legacy.session,
        message: '',
        sender: sender,
        referenceTimeUtc: _kFresh,
      );
      expect(_hasMismatch(legacyOutcome), isTrue);
    });
  });

  group('AC-REG-12 targeted runCheck path (real clock, real services)', () {
    final DateTime now = DateTime.now().toUtc();
    late ({BoundedEngineAnalysisService service, VerifiedEngineSession session})
    fresh;
    late ({BoundedEngineAnalysisService service, VerifiedEngineSession session})
    stale;
    setUpAll(() async {
      fresh = await _claimSession(_isoDate(now));
      stale = await _claimSession(
        _isoDate(now.subtract(const Duration(days: 400))),
      );
    });

    Future<CheckOutcome> run(
      ({BoundedEngineAnalysisService service, VerifiedEngineSession session}) s,
      String message,
      String sender,
    ) => runCheck(
      service: s.service,
      session: s.session,
      message: message,
      sender: sender,
      cancellationToken: AnalysisCancellationToken(),
    );

    test('destination-only claim: eCare link creates no claim', () async {
      final CheckOutcome o = await run(
        fresh,
        'Please view your bill at $_kEcareLink',
        _kNeutralUnrelated,
      );
      expect(
        _markerOf(o, 'REGISTRY_EXACT_HOST_MATCH'),
        kRegistryClaimScopeDestinationOnly,
      );
      expect(ruleIdsOf(o.result), isNot(contains('REGISTRY_ENTRY_STALE')));
      expect(_hasMismatch(o), isFalse);
      expect(o.result.riskLevel, RiskLevel.caution);
    });

    test('stale companion evidence keeps the marker decision', () async {
      final CheckOutcome ecare = await run(
        stale,
        'Please view your bill at $_kEcareLink',
        _kNeutralUnrelated,
      );
      expect(
        _markerOf(ecare, 'REGISTRY_ENTRY_STALE'),
        kRegistryClaimScopeDestinationOnly,
      );
      expect(_hasMismatch(ecare), isFalse);
      final CheckOutcome legacy = await run(
        stale,
        'Account: $_kLegacyLink',
        _kNeutralUnrelated,
      );
      expect(_markerOf(legacy, 'REGISTRY_ENTRY_STALE'), isNull);
      expect(_hasMismatch(legacy), isTrue);
    });

    test(
      'mixed legacy and destination-only links keep the legacy claim',
      () async {
        final CheckOutcome o = await run(
          fresh,
          'Bill: $_kEcareLink account: $_kLegacyLink',
          _kNeutralLookAlike,
        );
        expect(_hasCompoundA(o), isTrue);
        expect(o.result.riskLevel, RiskLevel.highRisk);
      },
    );

    test('both compounds together', () async {
      final CheckOutcome o = await run(
        fresh,
        '$_kUrgency $_kEcareLink',
        _kNamedLookAlike,
      );
      expect(_hasCompoundA(o), isTrue);
      expect(_hasCompoundB(o), isTrue);
      expect(o.result.riskLevel, RiskLevel.highRisk);
    });
  });

  group('AC-REG-17 sender parts: corrupted or incompatible sender data', () {
    const String spoof = 'Sign in: https://user:pw@sample.invalid/login';

    Future<void> expectUnavailableButMessageKept(
      BoundedEngineAnalysisService service, {
      String expectedRegistryVersion = '1.3.0',
    }) async {
      final VerifiedEngineSession session = await service.initialize();
      expect(session.isReadyForChecks, isTrue);
      expect(
        session.senderReference.registry!.registryVersion,
        expectedRegistryVersion,
      );
      expect(session.senderReference.dataset, isNull);
      final CheckOutcome o = await composeCheckAt(
        service: service,
        session: session,
        message: spoof,
        sender: 'info@unrelated-shop.example',
        referenceTimeUtc: _kFresh,
      );
      expect(ruleIdsOf(o.result), contains('SENDER_REFERENCE_UNAVAILABLE'));
      expect(o.result.riskLevel, RiskLevel.highRisk);
      expect(o.composition.messageHadError, isFalse);
    }

    test('old af63372 dataset (1.0.0 bound to 1.1.0) with registry 1.3.0, '
        'correct old digest supplied', () async {
      await expectUnavailableButMessageKept(
        productionService(
          senderDatasetOverride: _pinnedFixture(
            _kAf63372SenderFixture,
            _kBaselineSenderDatasetSha256,
          ),
          senderDatasetSha256Override: _kBaselineSenderDatasetSha256,
        ),
      );
    });

    test('A+B dataset (1.0.1 bound to 1.2.0) with registry 1.3.0, correct '
        'old digest supplied', () async {
      await expectUnavailableButMessageKept(
        productionService(
          senderDatasetOverride: _pinnedFixture(
            _kAbSenderFixture,
            _kAbSenderSha256,
          ),
          senderDatasetSha256Override: _kAbSenderSha256,
        ),
      );
    });

    test('A+B registry 1.2.0 with the sender dataset (1.1.0 bound to '
        '1.3.0), correct digest supplied', () async {
      await expectUnavailableButMessageKept(
        _overrideService(
          registryJson: _pinnedFixture(_kAbRegistryFixture, _kAbRegistrySha256),
          senderJson: File(kAssetPathSenderDataset).readAsStringSync(),
        ),
        expectedRegistryVersion: '1.2.0',
      );
    });

    test('positive control: the matching A+B pair binds', () async {
      final VerifiedEngineSession session = await _overrideService(
        registryJson: _pinnedFixture(_kAbRegistryFixture, _kAbRegistrySha256),
        senderJson: _pinnedFixture(_kAbSenderFixture, _kAbSenderSha256),
      ).initialize();
      expect(session.isReadyForChecks, isTrue);
      expect(session.senderReference.dataset!.datasetVersion, '1.0.1');
    });

    test('sender dataset digest mismatch', () async {
      await expectUnavailableButMessageKept(
        productionService(senderDatasetSha256Override: 'f' * 64),
      );
    });

    test(
      'same-version sender bytes are rejected by the digest pin alone',
      () async {
        // Same 1.1.0 → 1.3.0 binding, different bytes.
        final String sameVersion =
            '${File(kAssetPathSenderDataset).readAsStringSync()}\n';
        expect(sha256HexUtf8(sameVersion), isNot(kSenderDatasetSha256));
        // Positive control: with its own digest the binding alone accepts it.
        final VerifiedEngineSession accepted = await productionService(
          senderDatasetOverride: sameVersion,
          senderDatasetSha256Override: sha256HexUtf8(sameVersion),
        ).initialize();
        expect(accepted.senderReference.dataset!.datasetVersion, '1.1.0');
        // Under the compiled production pin it is unavailable; message kept.
        await expectUnavailableButMessageKept(
          productionService(senderDatasetOverride: sameVersion),
        );
      },
    );

    test(
      'same-version registry bytes fail closed under the production pin',
      () async {
        final Map<String, String> files = readRealBundledFiles();
        final String sameVersion = '${files[kAssetPathProductionRegistry]!}\n';
        expect(
          TrustedDomainRegistry.fromJsonString(
            sameVersion,
            psl: PublicSuffixList.parse(files[kAssetPathPsl]!),
          ).registryVersion,
          '1.3.0',
        );
        files[kAssetPathProductionRegistry] = sameVersion;
        final VerifiedEngineSession session =
            await BoundedEngineAnalysisService(
              assetBundle: DiskAssetBundle(files),
              environmentMode: EngineEnvironmentMode.productionRelease,
            ).initialize();
        expect(session.isReadyForChecks, isFalse);
        final VerifiedEngineSession control = await productionService()
            .initialize();
        expect(control.isReadyForChecks, isTrue);
      },
    );
  });

  group('AC-REG-18 sender dataset 180/181-day boundary', () {
    test('isStaleAt on every bundled record', () {
      for (final SenderDomainRecord r in realSenderContext().dataset!.records) {
        final DateTime base = r.verifiedAt;
        expect(r.isStaleAt(base.add(const Duration(days: 180))), isFalse);
        expect(r.isStaleAt(base.add(const Duration(days: 181))), isTrue);
      }
    });

    test(
      'documented status through the composition at day 180 and 181',
      () async {
        final ({
          BoundedEngineAnalysisService service,
          VerifiedEngineSession session,
        })
        s = await _claimSession('2026-11-30');
        Future<Set<String>> idsAt(DateTime t) async => ruleIdsOf(
          (await composeCheckAt(
            service: s.service,
            session: s.session,
            message: '',
            sender: 'info@news.synthnova.gr',
            referenceTimeUtc: t,
          )).result,
        );
        final Set<String> day180 = await idsAt(DateTime.utc(2027, 5, 29, 12));
        expect(day180, contains('SENDER_DOCUMENTED_DOMAIN'));
        expect(day180, isNot(contains('SENDER_REFERENCE_STALE')));
        final Set<String> day181 = await idsAt(DateTime.utc(2027, 5, 30, 12));
        expect(day181, isNot(contains('SENDER_DOCUMENTED_DOMAIN')));
        expect(day181, contains('SENDER_REFERENCE_STALE'));
      },
    );
  });

  group('AC-REG-19 timeout and cancellation', () {
    late VerifiedEngineSession session;
    setUpAll(() async {
      session = (await _claimSession('2026-11-30')).session;
      expect(session.budgets.timeout, ExecutionBudgets.defaultMainApp.timeout);
    });

    Future<CheckOutcome> stalled(
      Set<String> sources,
      String message,
      String sender,
    ) => runCheck(
      service: _StallingService(sources),
      session: session,
      message: message,
      sender: sender,
      cancellationToken: AnalysisCancellationToken(),
    );

    const String spoof = 'Bill: https://synthnova.gr@evil.example/login';
    const String homoglyphSender = '"Support" <info@synthnоva.gr>';

    test('message run times out after a HIGH_RISK URL checkpoint', () async {
      final CheckOutcome o = await stalled(
        <String>{'manual'},
        spoof,
        _kNeutralUnrelated,
      );
      expect(o.composition.messageTimedOut, isTrue);
      expect(o.result.timedOut, isTrue);
      expect(o.result.riskLevel, RiskLevel.highRisk);
    });

    test('sender run times out after a HIGH_RISK URL checkpoint', () async {
      final CheckOutcome o = await stalled(
        <String>{'sender'},
        'Hello, see you tomorrow.',
        homoglyphSender,
      );
      expect(o.composition.senderIncomplete, isTrue);
      expect(ruleIdsOf(o.result), contains('SENDER_CHECK_INCOMPLETE'));
      expect(o.result.riskLevel, RiskLevel.highRisk);
    });

    test('both runs time out; HIGH_RISK preserved', () async {
      final CheckOutcome o = await stalled(
        <String>{'sender', 'manual'},
        spoof,
        homoglyphSender,
      );
      expect(o.composition.messageTimedOut, isTrue);
      expect(o.composition.senderIncomplete, isTrue);
      expect(o.result.riskLevel, RiskLevel.highRisk);
    });

    testWidgets('app shell: cancel discards both runs; a completion arriving '
        'after cancellation and after a newer check started is rejected', (
      WidgetTester tester,
    ) async {
      final _PendingService service = _PendingService();
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: SigouraApp(
            preferencesStore: InMemoryPreferencesStore(
              initialValues: <String, Object?>{
                kPrefDisclaimerAccepted: true,
                kPrefDisclaimerAcceptedVersion: kCurrentDisclaimerVersion,
                kPrefSelectedLocale: 'en',
              },
            ),
            analysisService: service,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await _enterBoth(tester, 'Synthetic first message', _kNeutralUnrelated);
      await _tapCheck(tester);
      expect(service.runs, hasLength(2));
      await tester.tap(find.byKey(AnalysisProgressScreen.cancelButtonKey));
      await tester.pumpAndSettle();
      expect(service.runs.every((r) => r.token!.isCancelled), isTrue);
      expect(find.byType(MainInputScreen), findsOneWidget);
      expect(find.byType(AnalysisResultScreen), findsNothing);

      // A newer check starts while the cancelled runs are still pending.
      await _enterBoth(tester, 'Synthetic second message', _kNeutralUnrelated);
      await _tapCheck(tester);
      expect(service.runs, hasLength(4));
      expect(service.runs[2].token!.isCancelled, isFalse);

      // Late HIGH_RISK completions of the cancelled check are rejected.
      for (final run in service.runs.sublist(0, 2)) {
        run.completer.complete(_highRun());
      }
      await tester.pump();
      await tester.pump();
      expect(find.byType(AnalysisResultScreen), findsNothing);
      expect(find.byType(AnalysisProgressScreen), findsOneWidget);

      // The newer check's own result is shown.
      for (final run in service.runs.sublist(2)) {
        run.completer.complete(_cautionRun(run.request));
      }
      await tester.pumpAndSettle();
      final AnalysisResultScreen shown = tester.widget<AnalysisResultScreen>(
        find.byType(AnalysisResultScreen),
      );
      expect(shown.result.riskLevel, RiskLevel.caution);
      expect(
        ruleIdsOf(shown.result),
        isNot(contains('URL_BANK_LOOKALIKE_DOMAIN')),
      );
    });
  });

  group('AC-REG-20 sender canaries across the new paths', () {
    const List<String> canaries = <String>[
      'qzxdisplaycanary',
      'qzxlocalcanary',
      'qzxdomaincanary',
      'qzxpathcanary',
      'qzxotpcanary',
      'qzxhostcanary',
      'ecare.synthnova',
      'synthnovatv.gr',
      'synthnovx',
      'synthnova.gr',
      'webmail.synthmail',
    ];

    test('zero user-content echo; only static parameter keys', () async {
      final ({
        BoundedEngineAnalysisService service,
        VerifiedEngineSession session,
      })
      s = await _claimSession('2026-11-30');
      final List<(String, String)> inputs = <(String, String)>[
        (
          'Bill https://ecare.synthnova.gr/qzxpathcanary?otp=qzxotpcanary',
          '"Qzxdisplaycanary" <qzxlocalcanary@qzxdomaincanary.example>',
        ),
        (
          '$_kUrgency https://ecare.synthnova.gr/qzxpathcanary https://synthnova.gr/qzxpathcanary',
          '"Synthnova" <qzxlocalcanary@synthnovx.gr>',
        ),
        (
          'https://webmail.synthmail.gr/qzxpathcanary https://qzxhostcanary.example/',
          '"Qzxdisplaycanary" <qzxlocalcanary@synthnovatv.gr>',
        ),
        (
          'https://synthnova.gr@qzxhostcanary.example/qzxpathcanary',
          'qzxlocalcanary@synthnovatv.gr.qzxdomaincanary.example',
        ),
      ];
      int marked = 0;
      for (final (String message, String sender) in inputs) {
        for (final DateTime t in <DateTime>[_kFresh, _kStale]) {
          final CheckOutcome o = await composeCheckAt(
            service: s.service,
            session: s.session,
            message: message,
            sender: sender,
            referenceTimeUtc: t,
          );
          final String wire = jsonEncode(o.result.toWireMap()).toLowerCase();
          for (final String c in canaries) {
            expect(wire.contains(c), isFalse, reason: c);
          }
          for (final EvidenceItem e in _items(o.result)) {
            expect(
              e.params.keys.toSet().difference(<String>{
                'organization',
                'ageDays',
                kRegistryClaimScopeParam,
              }),
              isEmpty,
              reason: e.ruleId,
            );
            final String? scope = e.params[kRegistryClaimScopeParam];
            if (scope != null) {
              marked++;
              expect(scope, kRegistryClaimScopeDestinationOnly);
            }
          }
        }
      }
      expect(marked, greaterThan(0), reason: 'marker path exercised');
    });
  });
}
