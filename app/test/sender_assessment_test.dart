// AC-SND-03 to AC-SND-09, AC-SND-11 (mapping coverage) and the
// desktop part of AC-SND-12, using the real frozen engine through the
// production `BoundedEngineAnalysisService` and `BoundedEngineRunner`.
//
// Every domain below is a synthetic or inert test string handed to the
// offline engine. Nothing is opened, resolved, expanded or contacted.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sigoura_app/core/engine_session.dart';
import 'package:sigoura_app/core/sender/sender_address_parser.dart';
import 'package:sigoura_app/core/sender/sender_assessment.dart';
import 'package:sigoura_app/core/sender/sender_domain_dataset.dart';
import 'package:sigoura_engine/sigoura_engine.dart';

import 'sender_test_support.dart';

const List<String> _seRuleIds = <String>[
  'SE_MANIPULATIVE_URGENCY',
  'SE_SUSPICIOUS_PAYMENT_DEMAND',
  'SE_OTP_OR_CREDENTIAL_SOLICITATION',
  'SE_REMOTE_ACCESS_LURE',
];

void main() {
  late BoundedEngineAnalysisService service;
  late VerifiedEngineSession session;
  late SenderReferenceContext context;

  setUpAll(() async {
    service = productionService();
    session = await service.initialize();
    context = session.senderReference;
  });

  Future<CheckOutcome> check(String sender, {String message = ''}) {
    return runCheck(
      service: service,
      session: session,
      message: message,
      sender: sender,
      cancellationToken: AnalysisCancellationToken(),
      referenceTimeUtc: kSenderTestReferenceUtc,
    );
  }

  Future<AnalysisResult> senderRunFor(String domain) {
    return service.analyzeBounded(
      AnalysisRequest(rawText: 'https://$domain/', source: 'sender'),
      session: session,
    );
  }

  ParsedSender parsed(String raw) =>
      SenderAddressParser.parse(raw, psl: context.psl);

  test('production session is ready with a verified sender dataset', () {
    expect(session.isReadyForChecks, isTrue);
    expect(session.isSyntheticDevelopmentData, isFalse);
    expect(context.datasetStatus, SenderReferenceStatus.available);
  });

  group('AC-SND-03 sender-only risk', () {
    test('listed deceptive domains are HIGH_RISK', () async {
      for (final String domain in <String>[
        'eur0bank.gr',
        'nbj.gr',
        'paypa1.com',
        'eurobank-secure.com',
        'nbg.gr.mailer.example',
        'gοv.gr', // mixed script (Greek omicron)
        'eurob\u200Bank.gr', // invisible character
      ]) {
        final CheckOutcome o = await check('alerts@$domain');
        expect(
          o.result.riskLevel,
          RiskLevel.highRisk,
          reason: domain.codeUnits.join(','),
        );
        expect(o.composition.isSenderOnly, isTrue);
        expect(ruleIdsOf(o.result), contains('SENDER_FORGERY_DISCLOSURE'));
      }
    });

    test('mixed-script and invisible domains carry sender-specific '
        'evidence', () async {
      expect(
        ruleIdsOf((await check('a@gοv.gr')).result),
        contains('SENDER_MIXED_SCRIPT'),
      );
      expect(
        ruleIdsOf((await check('a@eurob\u200Bank.gr')).result),
        contains('SENDER_HIDDEN_CHARS'),
      );
    });

    test('unlisted and public-provider senders alone are CAUTION, never '
        'HIGH_RISK', () async {
      for (final String domain in <String>[
        'gmail.com',
        'example.com',
        'mail.example',
      ]) {
        final CheckOutcome o = await check('someone@$domain');
        expect(o.result.riskLevel, RiskLevel.caution, reason: domain);
        expect(ruleIdsOf(o.result), contains('SENDER_UNLISTED'));
      }
    });

    test('website-only and documented domains alone are CAUTION', () async {
      final CheckOutcome websiteOnly = await check('info@cosmote.gr');
      expect(websiteOnly.result.riskLevel, RiskLevel.caution);
      expect(ruleIdsOf(websiteOnly.result), contains('SENDER_WEBSITE_ONLY'));
      expect(
        ruleIdsOf(websiteOnly.result),
        isNot(contains('SENDER_DOCUMENTED_DOMAIN')),
      );

      for (final String domain in <String>[
        'eurobank.gr',
        'nbg.gr',
        'piraeusbank.gr',
        'bankofgreece.gr',
        'efka.gov.gr',
      ]) {
        final CheckOutcome o = await check('contact@$domain');
        expect(o.result.riskLevel, RiskLevel.caution, reason: domain);
        final Set<String> ids = ruleIdsOf(o.result);
        expect(ids, contains('SENDER_DOCUMENTED_DOMAIN'), reason: domain);
        expect(ids, isNot(contains('SENDER_UNLISTED')), reason: domain);
        expect(ids, isNot(contains('SENDER_WEBSITE_ONLY')), reason: domain);
      }
    });

    test('sender-only is never NO_INDICATORS_DETECTED', () async {
      for (final String raw in <String>[
        'a@eurobank.gr',
        'a@gmail.com',
        'a@cosmote.gr',
        'a@eurobank.gr/x',
        'not an address',
      ]) {
        expect(
          (await check(raw)).result.riskLevel,
          isNot(RiskLevel.noIndicatorsDetected),
          reason: raw,
        );
      }
    });
  });

  group('AC-SND-04 mismatch and compounds', () {
    test('ordinary claimed-organization mismatch is CAUTION', () async {
      for (final String raw in <String>[
        'Eurobank <alerts@gmail.com>',
        '"Eurobank" <alerts@example.com>',
        'eurobank@gmail.com',
        '"Εθνική Τράπεζα" <info@example.com>',
        'PayPal <service@example.com>',
      ]) {
        final CheckOutcome o = await check(raw);
        expect(o.result.riskLevel, RiskLevel.caution, reason: raw);
        expect(ruleIdsOf(o.result), contains('SENDER_CLAIM_MISMATCH'));
      }
    });

    test('ordinary mismatch stays CAUTION with generic, non-flagged message '
        'wording', () async {
      final AnalysisResult senderRun = await senderRunFor('gmail.com');
      for (final String ruleId in <String>[
        // Engine evidence that is not in the compound set.
        'URL_UNKNOWN_DOMAIN',
        'OFFLINE_LIMITS_NO_LIVE_VERIFICATION',
      ]) {
        final SenderAssessment a = assessSender(
          sender: parsed('Eurobank <alerts@gmail.com>'),
          senderRun: senderRun,
          messageRun: syntheticResult(
            riskLevel: RiskLevel.caution,
            items: <EvidenceItem>[evidence(ruleId)],
          ),
          context: context,
          referenceTimeUtc: kSenderTestReferenceUtc,
        );
        expect(a.isHighRisk, isFalse);
      }
      // Mismatch (no engine look-alike) with each SE rule: no compound.
      for (final String se in _seRuleIds) {
        final SenderAssessment a = assessSender(
          sender: parsed('Eurobank <alerts@gmail.com>'),
          senderRun: senderRun,
          messageRun: syntheticResult(
            items: <EvidenceItem>[
              evidence(se, signalType: SignalType.heuristicInference),
            ],
          ),
          context: context,
          referenceTimeUtc: kSenderTestReferenceUtc,
        );
        expect(a.isHighRisk, isFalse, reason: se);
        expect(
          a.items.map((EvidenceItem e) => e.ruleId),
          isNot(contains('SENDER_COMPOUND_MESSAGE_SIGNALS')),
        );
      }
    });

    test(
      'engine-named organization in the message establishes a claim',
      () async {
        final SenderAssessment a = assessSender(
          sender: parsed('alerts@gmail.com'),
          senderRun: await senderRunFor('gmail.com'),
          messageRun: syntheticResult(
            items: <EvidenceItem>[
              evidence(
                'REGISTRY_EXACT_HOST_MATCH',
                params: const <String, String>{'organization': 'Eurobank'},
              ),
            ],
          ),
          context: context,
          referenceTimeUtc: kSenderTestReferenceUtc,
        );
        final EvidenceItem mismatch = a.items.firstWhere(
          (EvidenceItem e) => e.ruleId == 'SENDER_CLAIM_MISMATCH',
        );
        expect(mismatch.params['organization'], 'Eurobank');
        expect(a.isHighRisk, isFalse);
      },
    );

    test('own subdomain is not a mismatch and never escalates', () async {
      final CheckOutcome o = await check('Eurobank <news@mail.eurobank.gr>');
      expect(ruleIdsOf(o.result), isNot(contains('SENDER_CLAIM_MISMATCH')));
      expect(o.result.riskLevel, RiskLevel.caution);
      // Own subdomain never overrides independently established HIGH_RISK.
      final AnalysisResult highRun = syntheticResult(
        riskLevel: RiskLevel.highRisk,
        items: <EvidenceItem>[
          evidence('URL_ZERO_WIDTH_OR_BIDI', severity: EvidenceSeverity.high),
        ],
      );
      final SenderAssessment a = assessSender(
        sender: parsed('Eurobank <news@mail.eurobank.gr>'),
        senderRun: highRun,
        messageRun: null,
        context: context,
        referenceTimeUtc: kSenderTestReferenceUtc,
      );
      expect(a.isHighRisk, isTrue);
    });

    test('SND-04 Unicode own-subdomains are not a false mismatch', () async {
      for (final String raw in <String>[
        'Eurobank <a@ειδοποιήσεις.eurobank.gr>',
        'Eurobank <a@mail。eurobank.gr>',
      ]) {
        final CheckOutcome o = await check(raw);
        expect(
          ruleIdsOf(o.result),
          isNot(contains('SENDER_CLAIM_MISMATCH')),
          reason: raw,
        );
        expect(o.result.riskLevel, RiskLevel.caution, reason: raw);
        // Unicode domains never receive documented status.
        expect(
          ruleIdsOf(o.result),
          isNot(contains('SENDER_DOCUMENTED_DOMAIN')),
          reason: raw,
        );
      }
      // Unicode-dot spelling keeps its engine separator warning.
      expect(
        ruleIdsOf((await check('Eurobank <a@mail。eurobank.gr>')).result),
        contains('SENDER_UNUSUAL_SEPARATOR'),
      );
      // Homoglyph and hidden-character spellings keep the mismatch and their
      // HIGH_RISK spoofing evidence.
      for (final String raw in <String>[
        'Eurobank <a@еurobank.gr>',
        'Eurobank <a@eurob\u200Bank.gr>',
      ]) {
        final CheckOutcome o = await check(raw);
        expect(ruleIdsOf(o.result), contains('SENDER_CLAIM_MISMATCH'));
        expect(o.result.riskLevel, RiskLevel.highRisk, reason: raw);
      }
    });

    test('conflicting display-name address is CAUTION', () async {
      final CheckOutcome o = await check(
        '"security@eurobank.gr" <alerts@example.com>',
      );
      expect(o.result.riskLevel, RiskLevel.caution);
      expect(ruleIdsOf(o.result), contains('SENDER_CONFLICTING_NAME'));
    });

    test('look-alike + same claimed organization is HIGH_RISK', () async {
      for (final String raw in <String>[
        '"Skroutz" <orders@skrouts.gr>', // URL_LOOKALIKE_DOMAIN_SIMILARITY
        'Skroutz <orders@skrouts.gr>',
        'skroutz@skrouts.gr',
        'PayPal <service@paypal-mail.com>', // URL_BRAND_NAME_IN_UNLISTED
        'Revolut <team@revolut-mail.com>',
      ]) {
        final CheckOutcome o = await check(raw);
        expect(o.result.riskLevel, RiskLevel.highRisk, reason: raw);
        expect(
          ruleIdsOf(o.result),
          contains('SENDER_COMPOUND_SAME_ORGANIZATION'),
          reason: raw,
        );
      }
    });

    test('look-alike with a different claimed organization, or alone, is '
        'CAUTION', () async {
      for (final String raw in <String>[
        'Eurobank <orders@skrouts.gr>',
        'orders@skrouts.gr',
        'service@paypal-mail.com',
        'Revolut <service@paypal-mail.com>',
      ]) {
        final CheckOutcome o = await check(raw);
        expect(o.result.riskLevel, RiskLevel.caution, reason: raw);
        expect(ruleIdsOf(o.result), contains('SENDER_LOOKALIKE'));
      }
    });

    test('look-alike + each of the four SE rules is HIGH_RISK; with none it '
        'is CAUTION', () async {
      for (final String domain in <String>['skrouts.gr', 'paypal-mail.com']) {
        final AnalysisResult senderRun = await senderRunFor(domain);
        for (final String se in _seRuleIds) {
          final CheckOutcome o = mergeSenderAndMessage(
            sender: assessSender(
              sender: parsed('orders@$domain'),
              senderRun: senderRun,
              messageRun: syntheticResult(
                items: <EvidenceItem>[
                  evidence(se, signalType: SignalType.heuristicInference),
                ],
              ),
              context: context,
              referenceTimeUtc: kSenderTestReferenceUtc,
            ),
            messageRun: syntheticResult(
              items: <EvidenceItem>[
                evidence(se, signalType: SignalType.heuristicInference),
              ],
            ),
            senderRun: senderRun,
            fallbackMetadata: kTestMetadata,
          );
          expect(o.result.riskLevel, RiskLevel.highRisk, reason: '$domain $se');
          expect(
            ruleIdsOf(o.result),
            contains('SENDER_COMPOUND_MESSAGE_SIGNALS'),
          );
        }
        final SenderAssessment none = assessSender(
          sender: parsed('orders@$domain'),
          senderRun: senderRun,
          messageRun: syntheticResult(
            riskLevel: RiskLevel.noIndicatorsDetected,
          ),
          context: context,
          referenceTimeUtc: kSenderTestReferenceUtc,
        );
        expect(none.isHighRisk, isFalse, reason: domain);
      }
    });

    test(
      'partial, substring and misspelled names establish no claim',
      () async {
        for (final String raw in <String>[
          'Skroutz Support <orders@skrouts.gr>',
          'Skrout <orders@skrouts.gr>',
          'Skroutzz <orders@skrouts.gr>',
          'Skroutz.gr <orders@skrouts.gr>',
          'skroutz-orders@skrouts.gr',
          'Euro <orders@example.com>',
          'Eurobnak <orders@example.com>',
          'PayPal Team <service@paypal-mail.com>',
        ]) {
          final CheckOutcome o = await check(raw);
          expect(o.result.riskLevel, RiskLevel.caution, reason: raw);
          final Set<String> ids = ruleIdsOf(o.result);
          expect(ids, isNot(contains('SENDER_CLAIM_MISMATCH')), reason: raw);
          expect(
            ids,
            isNot(contains('SENDER_COMPOUND_SAME_ORGANIZATION')),
            reason: raw,
          );
        }
      },
    );
  });

  group('AC-SND-05 combined checks', () {
    SenderAssessment senderAt(RiskLevel level) => SenderAssessment(
      items: <EvidenceItem>[
        if (level == RiskLevel.highRisk)
          evidence('SENDER_LOOKALIKE', severity: EvidenceSeverity.high),
        if (level == RiskLevel.caution) evidence('SENDER_UNLISTED'),
        evidence(
          'SENDER_FORGERY_DISCLOSURE',
          signalType: SignalType.unavailableVerification,
          severity: EvidenceSeverity.info,
        ),
      ],
      isHighRisk: level == RiskLevel.highRisk,
      hasWarning: level != RiskLevel.noIndicatorsDetected,
      isIncomplete: false,
      timedOut: false,
      hadInternalError: false,
    );

    test('every sender x message combination yields the higher risk', () {
      const List<RiskLevel> levels = RiskLevel.values;
      int rank(RiskLevel l) => switch (l) {
        RiskLevel.highRisk => 2,
        RiskLevel.caution => 1,
        RiskLevel.noIndicatorsDetected => 0,
      };
      for (final RiskLevel s in levels) {
        for (final RiskLevel m in levels) {
          final CheckOutcome o = mergeSenderAndMessage(
            sender: senderAt(s),
            messageRun: syntheticResult(riskLevel: m),
            fallbackMetadata: kTestMetadata,
          );
          final RiskLevel expected = rank(s) >= rank(m) ? s : m;
          expect(o.result.riskLevel, expected, reason: 'sender $s msg $m');
        }
      }
    });

    test('sender and message are never concatenated; both runs start '
        'together and share one cancellation token', () async {
      final List<Completer<AnalysisResult>> completers =
          <Completer<AnalysisResult>>[];
      final RecordingAnalysisService fake = RecordingAnalysisService((_) {
        final Completer<AnalysisResult> c = Completer<AnalysisResult>();
        completers.add(c);
        return c.future;
      });
      final AnalysisCancellationToken token = AnalysisCancellationToken();
      const String message = 'Synthetic body without any address';
      final Future<CheckOutcome> pending = runCheck(
        service: fake,
        session: readyFakeSession(),
        message: message,
        sender: 'Eurobank <alerts@example.com>',
        cancellationToken: token,
        referenceTimeUtc: kSenderTestReferenceUtc,
      );
      await Future<void>.delayed(Duration.zero);
      // Both started before either completed.
      expect(fake.requests, hasLength(2));
      final AnalysisRequest senderReq = fake.requests.firstWhere(
        (AnalysisRequest r) => r.source == 'sender',
      );
      final AnalysisRequest messageReq = fake.requests.firstWhere(
        (AnalysisRequest r) => r.source == 'manual',
      );
      expect(senderReq.rawText, 'https://example.com/');
      expect(messageReq.rawText, message);
      expect(messageReq.rawText.contains('example.com'), isFalse);
      expect(fake.tokens, everyElement(same(token)));
      for (final Completer<AnalysisResult> c in completers) {
        c.complete(syntheticResult(riskLevel: RiskLevel.noIndicatorsDetected));
      }
      expect((await pending).result.riskLevel, RiskLevel.caution);
    });

    test('documented sender with a benign message does not create a false '
        'positive (concatenation probe)', () async {
      const String message = 'Η συνάντηση είναι αύριο στις 10:00.';
      final AnalysisResult direct = await service.analyzeBounded(
        const AnalysisRequest(rawText: message, source: 'manual'),
        session: session,
      );
      final CheckOutcome combined = await check(
        'Eurobank <contact@eurobank.gr>',
        message: message,
      );
      expect(combined.result.riskLevel, direct.riskLevel);
      expect(combined.composition.hasMessage, isTrue);
    });

    test(
      'independently established HIGH_RISK from either run is preserved',
      () async {
        final CheckOutcome highSender = await check(
          'a@eur0bank.gr',
          message: 'Η συνάντηση είναι αύριο στις 10:00.',
        );
        expect(highSender.result.riskLevel, RiskLevel.highRisk);

        final CheckOutcome highMessage = mergeSenderAndMessage(
          sender: senderAt(RiskLevel.noIndicatorsDetected),
          messageRun: syntheticResult(riskLevel: RiskLevel.highRisk),
          fallbackMetadata: kTestMetadata,
        );
        expect(highMessage.result.riskLevel, RiskLevel.highRisk);
      },
    );
  });

  group('AC-SND-06 message-only regression', () {
    const List<String> fixed = <String>[
      'Η συνάντηση είναι αύριο στις 10:00.',
      'https://eurobank.gr/',
      'Επισκεφθείτε https://eur0bank.gr/login τώρα',
      'Δώστε τον κωδικό OTP που λάβατε για να μην κλειδώσει ο λογαριασμός σας.',
      'https://example.com/path?x=1',
      '',
    ];

    Future<void> expectIdentical(BoundedEngineAnalysisService svc) async {
      final VerifiedEngineSession s = await svc.initialize();
      expect(s.isReadyForChecks, isTrue);
      for (final String message in fixed) {
        final AnalysisResult direct = await svc.analyzeBounded(
          AnalysisRequest(rawText: message, source: 'manual'),
          session: s,
        );
        for (final String emptySender in <String>['', '   ']) {
          final CheckOutcome viaCheck = await runCheck(
            service: svc,
            session: s,
            message: message,
            sender: emptySender,
            cancellationToken: AnalysisCancellationToken(),
            referenceTimeUtc: kSenderTestReferenceUtc,
          );
          expect(
            jsonEncode(viaCheck.result.toWireMap()),
            jsonEncode(direct.toWireMap()),
            reason: message,
          );
          expect(viaCheck.composition.hasSender, isFalse);
        }
      }
    }

    test('identical with the sender dataset valid', () async {
      await expectIdentical(productionService());
    });

    test('identical with the sender dataset missing', () async {
      final BoundedEngineAnalysisService svc = productionService(
        includeSenderDataset: false,
      );
      expect(
        (await svc.initialize()).senderReference.datasetStatus,
        SenderReferenceStatus.unavailable,
      );
      await expectIdentical(svc);
    });

    test('identical with the sender dataset corrupt', () async {
      final BoundedEngineAnalysisService svc = productionService(
        senderDatasetOverride: '{"corrupt": true',
      );
      expect(
        (await svc.initialize()).senderReference.datasetStatus,
        SenderReferenceStatus.unavailable,
      );
      await expectIdentical(svc);
    });
  });

  group('AC-SND-07 documented domains', () {
    test('documented sender with a clean message leaves the message '
        'classification unchanged', () {
      final SenderAssessment a = assessSender(
        sender: parsed('Eurobank <contact@eurobank.gr>'),
        senderRun: syntheticResult(
          riskLevel: RiskLevel.noIndicatorsDetected,
          items: <EvidenceItem>[
            evidence(
              'REGISTRY_EXACT_HOST_MATCH',
              severity: EvidenceSeverity.info,
              params: const <String, String>{'organization': 'Eurobank'},
            ),
          ],
        ),
        messageRun: syntheticResult(riskLevel: RiskLevel.noIndicatorsDetected),
        context: context,
        referenceTimeUtc: kSenderTestReferenceUtc,
      );
      expect(a.hasWarning, isFalse);
      final CheckOutcome o = mergeSenderAndMessage(
        sender: a,
        messageRun: syntheticResult(riskLevel: RiskLevel.noIndicatorsDetected),
        fallbackMetadata: kTestMetadata,
      );
      expect(o.result.riskLevel, RiskLevel.noIndicatorsDetected);
    });

    test(
      'documented sender with a HIGH_RISK message stays HIGH_RISK',
      () async {
        final CheckOutcome o = await check(
          'contact@eurobank.gr',
          message: 'Επισκεφθείτε https://eur0bank.gr/login τώρα',
        );
        expect(o.result.riskLevel, RiskLevel.highRisk);
        expect(ruleIdsOf(o.result), contains('SENDER_DOCUMENTED_DOMAIN'));
      },
    );

    test('documented match never suppresses HIGH_RISK sender evidence or an '
        'approved compound', () {
      // Engine HIGH_RISK on a documented domain.
      final SenderAssessment high = assessSender(
        sender: parsed('contact@eurobank.gr'),
        senderRun: syntheticResult(
          riskLevel: RiskLevel.highRisk,
          items: <EvidenceItem>[
            evidence(
              'URL_HOMOGLYPH_BRAND_SPOOF',
              severity: EvidenceSeverity.high,
              params: const <String, String>{'organization': 'Eurobank'},
            ),
          ],
        ),
        messageRun: null,
        context: context,
        referenceTimeUtc: kSenderTestReferenceUtc,
      );
      expect(high.isHighRisk, isTrue);
      expect(
        high.items.map((EvidenceItem e) => e.ruleId),
        containsAll(<String>['SENDER_DOCUMENTED_DOMAIN', 'SENDER_LOOKALIKE']),
      );

      // Documented domain with look-alike evidence for another organization
      // plus an SE rule in the message: compound (b) still applies.
      final SenderAssessment compound = assessSender(
        sender: parsed('contact@eurobank.gr'),
        senderRun: syntheticResult(
          items: <EvidenceItem>[
            evidence(
              'URL_BRAND_NAME_IN_UNLISTED_DOMAIN',
              params: const <String, String>{'organization': 'PayPal'},
            ),
          ],
        ),
        messageRun: syntheticResult(
          items: <EvidenceItem>[
            evidence(
              'SE_OTP_OR_CREDENTIAL_SOLICITATION',
              signalType: SignalType.heuristicInference,
            ),
          ],
        ),
        context: context,
        referenceTimeUtc: kSenderTestReferenceUtc,
      );
      expect(compound.isHighRisk, isTrue);
    });

    test('website-only match is not documented status', () async {
      final CheckOutcome o = await check(
        'info@cosmote.gr',
        message: 'Η συνάντηση είναι αύριο στις 10:00.',
      );
      expect(o.result.riskLevel, RiskLevel.caution);
      expect(ruleIdsOf(o.result), isNot(contains('SENDER_DOCUMENTED_DOMAIN')));
    });
  });

  group('AC-SND-08 dataset availability at runtime', () {
    for (final ({String name, BoundedEngineAnalysisService Function() make})
        variant
        in <({String name, BoundedEngineAnalysisService Function() make})>[
          (
            name: 'missing',
            make: () => productionService(includeSenderDataset: false),
          ),
          (
            name: 'digest mismatch',
            make: () =>
                productionService(senderDatasetSha256Override: '0' * 64),
          ),
          (
            name: 'malformed',
            make: () => productionService(senderDatasetOverride: 'not json'),
          ),
        ]) {
      test('dataset ${variant.name}: checks continue, sender is minimum '
          'CAUTION, unavailable disclosed, HIGH_RISK preserved', () async {
        final BoundedEngineAnalysisService svc = variant.make();
        final VerifiedEngineSession s = await svc.initialize();
        expect(s.isReadyForChecks, isTrue);
        expect(
          s.senderReference.datasetStatus,
          SenderReferenceStatus.unavailable,
        );

        Future<CheckOutcome> run(String sender, String message) => runCheck(
          service: svc,
          session: s,
          message: message,
          sender: sender,
          cancellationToken: AnalysisCancellationToken(),
          referenceTimeUtc: kSenderTestReferenceUtc,
        );

        final CheckOutcome documented = await run(
          'contact@eurobank.gr',
          'Η συνάντηση είναι αύριο στις 10:00.',
        );
        expect(documented.result.riskLevel, RiskLevel.caution);
        final Set<String> ids = ruleIdsOf(documented.result);
        expect(ids, contains('SENDER_REFERENCE_UNAVAILABLE'));
        expect(ids, isNot(contains('SENDER_DOCUMENTED_DOMAIN')));

        expect(
          (await run('a@eur0bank.gr', '')).result.riskLevel,
          RiskLevel.highRisk,
        );
        expect(
          (await run('', 'https://eurobank.gr/')).result.riskLevel,
          isNot(RiskLevel.highRisk),
        );
      });
    }

    test('a stale entry is not treated as documented', () async {
      final AnalysisResult run = await senderRunFor('bankofgreece.gr');
      final SenderAssessment a = assessSender(
        sender: parsed('contact@bankofgreece.gr'),
        senderRun: run,
        messageRun: null,
        context: context,
        referenceTimeUtc: DateTime.utc(2027, 12, 31),
      );
      final List<String> ids = a.items
          .map((EvidenceItem e) => e.ruleId)
          .toList();
      expect(ids, contains('SENDER_REFERENCE_STALE'));
      expect(ids, isNot(contains('SENDER_DOCUMENTED_DOMAIN')));
      expect(ids, contains('SENDER_UNLISTED'));
    });
  });

  group('AC-SND-09 interruption semantics (each run separately)', () {
    AnalysisResult interrupted({
      bool timedOut = false,
      bool error = false,
      bool partial = false,
      RiskLevel level = RiskLevel.caution,
      List<EvidenceItem> items = const <EvidenceItem>[],
    }) => syntheticResult(
      riskLevel: level,
      items: items,
      timedOut: timedOut,
      hadInternalError: error,
      isPartialAnalysis: partial || timedOut || error,
    );

    final Map<String, AnalysisResult Function()> states =
        <String, AnalysisResult Function()>{
          'partial': () => interrupted(partial: true),
          'timeout': () => interrupted(timedOut: true),
          'internal failure': () => interrupted(error: true),
        };

    states.forEach((String name, AnalysisResult Function() make) {
      test(
        'sender run $name: minimum CAUTION, sender part disclosed',
        () async {
          final RecordingAnalysisService fake = RecordingAnalysisService(
            (AnalysisRequest r) async => r.source == 'sender'
                ? make()
                : syntheticResult(riskLevel: RiskLevel.noIndicatorsDetected),
          );
          final CheckOutcome o = await runCheck(
            service: fake,
            session: readyFakeSession(),
            message: 'Synthetic body',
            sender: 'a@example.com',
            cancellationToken: AnalysisCancellationToken(),
            referenceTimeUtc: kSenderTestReferenceUtc,
          );
          expect(o.result.riskLevel, RiskLevel.caution);
          expect(o.composition.senderIncomplete, isTrue);
          expect(o.composition.messageIncomplete, isFalse);
          expect(ruleIdsOf(o.result), contains('SENDER_CHECK_INCOMPLETE'));
        },
      );

      test(
        'message run $name: minimum CAUTION, message part disclosed',
        () async {
          final RecordingAnalysisService fake = RecordingAnalysisService(
            (AnalysisRequest r) async => r.source == 'manual'
                ? make()
                : syntheticResult(
                    riskLevel: RiskLevel.noIndicatorsDetected,
                    items: <EvidenceItem>[
                      evidence(
                        'REGISTRY_EXACT_HOST_MATCH',
                        severity: EvidenceSeverity.info,
                        params: const <String, String>{
                          'organization': 'Eurobank',
                        },
                      ),
                    ],
                  ),
          );
          final CheckOutcome o = await runCheck(
            service: fake,
            session: readyFakeSession(),
            message: 'Synthetic body',
            sender: 'contact@eurobank.gr',
            cancellationToken: AnalysisCancellationToken(),
            referenceTimeUtc: kSenderTestReferenceUtc,
          );
          expect(o.result.riskLevel, RiskLevel.caution);
          expect(o.composition.messageIncomplete, isTrue);
          expect(o.composition.senderIncomplete, isFalse);
        },
      );
    });

    test('HIGH_RISK evidence is preserved when the other run is '
        'interrupted', () async {
      for (final bool senderIsHigh in <bool>[true, false]) {
        final RecordingAnalysisService fake = RecordingAnalysisService((
          AnalysisRequest r,
        ) async {
          final bool isSender = r.source == 'sender';
          if (isSender == senderIsHigh) {
            return syntheticResult(
              riskLevel: RiskLevel.highRisk,
              items: <EvidenceItem>[
                evidence(
                  'URL_HOMOGLYPH_BRAND_SPOOF',
                  severity: EvidenceSeverity.high,
                ),
              ],
            );
          }
          return interrupted(timedOut: true);
        });
        final CheckOutcome o = await runCheck(
          service: fake,
          session: readyFakeSession(),
          message: 'Synthetic body',
          sender: 'a@example.com',
          cancellationToken: AnalysisCancellationToken(),
          referenceTimeUtc: kSenderTestReferenceUtc,
        );
        expect(o.result.riskLevel, RiskLevel.highRisk);
        expect(o.result.timedOut, isTrue);
      }
    });

    test('SND-05 over-limit sender is incomplete, starts no sender run and '
        'preserves message HIGH_RISK', () async {
      for (final RiskLevel messageLevel in <RiskLevel>[
        RiskLevel.highRisk,
        RiskLevel.noIndicatorsDetected,
      ]) {
        final RecordingAnalysisService fake = RecordingAnalysisService(
          (AnalysisRequest r) async => syntheticResult(
            riskLevel: messageLevel,
            items: <EvidenceItem>[
              if (messageLevel == RiskLevel.highRisk)
                evidence(
                  'URL_HOMOGLYPH_BRAND_SPOOF',
                  severity: EvidenceSeverity.high,
                ),
            ],
          ),
        );
        final CheckOutcome o = await runCheck(
          service: fake,
          session: readyFakeSession(),
          message: 'Synthetic body',
          sender: '${'a' * 65}@example.com',
          cancellationToken: AnalysisCancellationToken(),
          referenceTimeUtc: kSenderTestReferenceUtc,
        );
        expect(fake.requests.map((AnalysisRequest r) => r.source), <String>[
          'manual',
        ]);
        expect(
          o.result.riskLevel,
          messageLevel == RiskLevel.highRisk
              ? RiskLevel.highRisk
              : RiskLevel.caution,
        );
        expect(o.composition.senderIncomplete, isTrue);
        expect(o.composition.messageIncomplete, isFalse);
        expect(o.result.isPartialAnalysis, isTrue);
        expect(ruleIdsOf(o.result), contains('SENDER_CHECK_INCOMPLETE'));
      }
    });

    test('a thrown failure in one run never fails the other', () async {
      final RecordingAnalysisService fake = RecordingAnalysisService(
        (AnalysisRequest r) => r.source == 'sender'
            ? Future<AnalysisResult>.error(StateError('synthetic'))
            : Future<AnalysisResult>.value(
                syntheticResult(riskLevel: RiskLevel.highRisk),
              ),
      );
      final CheckOutcome o = await runCheck(
        service: fake,
        session: readyFakeSession(),
        message: 'Synthetic body',
        sender: 'a@example.com',
        cancellationToken: AnalysisCancellationToken(),
        referenceTimeUtc: kSenderTestReferenceUtc,
      );
      expect(o.result.riskLevel, RiskLevel.highRisk);
      expect(o.result.hadInternalError, isTrue);
      expect(o.composition.senderIncomplete, isTrue);
    });

    test('real runner: cancelling the shared token stops both runs', () async {
      final AnalysisCancellationToken token = AnalysisCancellationToken();
      final Future<CheckOutcome> pending = runCheck(
        service: service,
        session: session,
        message: 'Δοκιμή ${'α' * 15000}',
        sender: 'a@example.com',
        cancellationToken: token,
        referenceTimeUtc: kSenderTestReferenceUtc,
      );
      token.cancel();
      final CheckOutcome o = await pending;
      // The app discards cancelled checks (widget tests); here we confirm the
      // runs terminate and never report a clean result.
      expect(o.result.riskLevel, isNot(RiskLevel.noIndicatorsDetected));
    });
  });

  group('AC-SND-11 mapping coverage over every engine rule ID', () {
    late Set<String> engineRuleIds;

    setUpAll(() {
      final RegExp idPattern = RegExp(
        r"'((?:URL|SE|COMPOUND|REGISTRY|INPUT|ENGINE|ANALYSIS|ASSET|OFFLINE|"
        r"OVERSIZED|PROSE|BRAND)_[A-Z0-9_]+)'",
      );
      engineRuleIds = <String>{};
      for (final FileSystemEntity f in Directory(
        '../packages/sigoura_engine/lib',
      ).listSync(recursive: true)) {
        if (f is File && f.path.endsWith('.dart')) {
          for (final RegExpMatch m in idPattern.allMatches(
            f.readAsStringSync(),
          )) {
            engineRuleIds.add(m.group(1)!);
          }
        }
      }
    });

    test('inventory is complete enough to be meaningful', () {
      expect(engineRuleIds.length, greaterThanOrEqualTo(50));
      expect(
        engineRuleIds,
        containsAll(<String>[
          'URL_LOOKALIKE_DOMAIN_SIMILARITY',
          'URL_BRAND_NAME_IN_UNLISTED_DOMAIN',
          'COMPOUND_CORROBORATED_LOOKALIKE_DOMAIN',
          'URL_UNICODE_SEPARATOR_SPOOF',
          'REGISTRY_EXACT_HOST_MATCH',
        ]),
      );
      // Every explicit mapping entry names a real engine rule.
      for (final String mapped in kSenderRunEvidenceMapping.keys) {
        expect(engineRuleIds, contains(mapped), reason: mapped);
      }
    });

    test('every rule ID is mapped or covered by the fail-safe; HIGH '
        'severity is never discarded; sender copy never reuses link '
        'keys', () {
      for (final String ruleId in engineRuleIds) {
        for (final EvidenceSeverity severity in <EvidenceSeverity>[
          EvidenceSeverity.high,
          EvidenceSeverity.medium,
        ]) {
          final SenderAssessment a = assessSender(
            sender: parsed('a@example.com'),
            senderRun: syntheticResult(
              riskLevel: severity == EvidenceSeverity.high
                  ? RiskLevel.highRisk
                  : RiskLevel.caution,
              items: <EvidenceItem>[
                evidence(
                  ruleId,
                  severity: severity,
                  localizationKey: 'urlUnknownDomain',
                ),
              ],
            ),
            messageRun: null,
            context: context,
            referenceTimeUtc: kSenderTestReferenceUtc,
          );
          final SenderEvidenceKind? kind = kSenderRunEvidenceMapping[ruleId];
          if (severity == EvidenceSeverity.high) {
            expect(a.isHighRisk, isTrue, reason: ruleId);
          }
          if (kind == null) {
            expect(
              a.items.any(
                (EvidenceItem e) =>
                    e.ruleId == 'SENDER_GENERIC_WARNING' &&
                    e.severity == severity,
              ),
              isTrue,
              reason: 'fail-safe for $ruleId',
            );
          }
          if (kind != SenderEvidenceKind.omitted ||
              severity == EvidenceSeverity.high) {
            expect(a.hasWarning, isTrue, reason: '$ruleId $severity');
          }
          for (final EvidenceItem e in a.items) {
            if (kind == SenderEvidenceKind.neutralPassThrough &&
                e.ruleId == ruleId) {
              continue; // engine copy is link-neutral (asserted below)
            }
            expect(
              kSenderLocalizationKeys,
              contains(e.localizationKey),
              reason: '$ruleId produced ${e.localizationKey}',
            );
          }
        }
      }
    });

    test('pass-through rules use link-neutral engine copy', () {
      final Set<String> passThrough = <String>{
        for (final MapEntry<String, SenderEvidenceKind> e
            in kSenderRunEvidenceMapping.entries)
          if (e.value == SenderEvidenceKind.neutralPassThrough) e.key,
      };
      expect(passThrough, <String>{
        'REGISTRY_ENTRY_STALE',
        'ASSET_INTEGRITY_ERROR',
      });
    });
  });

  group('AC-SND-12 desktop timing (preliminary evidence only)', () {
    test('worst-case 16 KB message with sender completes within the '
        'deadlines', () async {
      final String message =
          'Επείγον: επιβεβαιώστε τον κωδικό OTP στο https://eur0bank.gr/login '
          '${'λ' * (16 * 1024 - 80)}';
      final Stopwatch watch = Stopwatch()..start();
      final CheckOutcome o = await check(
        'Eurobank <alerts@eur0bank.gr>',
        message: message,
      );
      watch.stop();
      // ignore: avoid_print
      print(
        'AC-SND-12 desktop combined check: ${watch.elapsedMilliseconds} ms '
        '(message ${message.length} UTF-16 units; timedOut=${o.result.timedOut})',
      );
      expect(o.result.riskLevel, RiskLevel.highRisk);
      // Each run has its own 1,500 ms budget and they run concurrently.
      expect(watch.elapsedMilliseconds, lessThan(2 * 1500 + 1000));
    });
  });
}
