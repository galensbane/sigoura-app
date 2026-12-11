import 'dart:convert';
import 'dart:io';

import 'package:sigoura_engine/sigoura_engine.dart';
import 'package:test/test.dart';

/// Permanent regression suite for the approved targeted detection
/// engine improvement (`0.4.4-phase2b`, ruleset `1.1.1-phase2b` schema `1.1.0`):
/// - Five original emulator cases (A, B, C, D, E) and diagnostic controls.
/// - Bounded action–credential matching across Greek, Greeklish, and English.
/// - Distinction between explicit credential transmission, routine login-code
///   entry, card-data solicitation, informational OTP notices, and generic
///   account verification.
/// - Non-credential code exclusions (discount, postal, order, referral,
///   customer/booking, and documentation head nouns).
/// - Action-anchored local negation, unrelated prior negation, and separate
///   warning followed by active solicitation.
/// - Sentence, newline, and extracted-URL boundaries.
/// - Greek-aware whole-word & multiword institution matching vs substring
///   false positives (`ποτέ`, `τότε`, `περισσότερες`, `δέλτα`, `innovation`).
/// - Narrow account-lock and account-suspension urgency coverage.
/// - Legacy `1.0.3-phase1b` credential-phrase recall & zero user-derived echoes.
void main() {
  late EngineAssetBundle validBundle;
  late ExpectedAssetDigests validDigests;
  late SigouraEngine engine;
  final DateTime refDate = DateTime.utc(2026, 11, 29);

  const Set<String> allowedStaticParamKeys = <String>{
    'organization',
    'ageDays',
    'maxChars',
    'maxUrls',
  };

  setUpAll(() {
    final String registryJson = File(
      'test/fixtures/synthetic_registry.json',
    ).readAsStringSync();
    validBundle = EngineAssetBundle(
      pslData: File('data/psl/public_suffix_list.dat').readAsStringSync(),
      confusablesTsv: File(
        'data/unicode/confusables_latin_greek_cyrillic.tsv',
      ).readAsStringSync(),
      rulesetJson: File('data/rules/ruleset.v1.json').readAsStringSync(),
      registryJson: registryJson,
    );
    validDigests = ExpectedAssetDigests.bundledWithRegistry(
      registrySha256: sha256HexUtf8(registryJson),
    );
    engine = SigouraEngine.fromAssetStrings(
      validBundle,
      expectedDigests: validDigests,
    );
    expect(engine.hasAssetIntegrityError, isFalse);
    expect(engine.metadata.engineVersion, equals('0.6.0'));
    expect(engine.metadata.rulesetVersion, equals('1.1.1'));
  });

  AnalysisResult run(String text) {
    return engine.analyze(
      AnalysisRequest(rawText: text, referenceTimeUtc: refDate),
    );
  }

  List<String> allRuleIds(AnalysisResult r) {
    return <String>[
      ...r.observedEvidence.map((EvidenceItem e) => e.ruleId),
      ...r.heuristicInferences.map((EvidenceItem e) => e.ruleId),
      ...r.unavailableVerifications.map((EvidenceItem e) => e.ruleId),
    ];
  }

  void expectZeroUserEchoes(AnalysisResult r, List<String> canaries) {
    final List<EvidenceItem> all = <EvidenceItem>[
      ...r.observedEvidence,
      ...r.heuristicInferences,
      ...r.unavailableVerifications,
    ];
    for (final EvidenceItem item in all) {
      for (final String key in item.params.keys) {
        expect(allowedStaticParamKeys.contains(key), isTrue);
      }
    }
    final String wire = jsonEncode(r.toWireMap());
    for (final String c in canaries) {
      expect(
        wire.contains(c),
        isFalse,
        reason: 'User-derived canary "$c" leaked into wire output: $wire',
      );
    }
  }

  group('Original emulator scenarios A–E (BoundedEngineRunner & SigouraEngine)', () {
    test(
      'A, D, E produce HIGH_RISK with credential & compound evidence; B retains unknown-domain CAUTION without fabricated mismatch; C remains neutral',
      () async {
        final BoundedEngineRunner runner = BoundedEngineRunner(
          bundle: validBundle,
          expectedDigests: validDigests,
          budgets: const ExecutionBudgets(timeout: Duration(seconds: 3)),
        );

        // Case A (verbatim): Greek credential confirmation + card data + unknown URL + block urgency -> HIGH_RISK
        const String caseA =
            'Ο λογαριασμός σας έχει μπλοκαριστεί. Επιβεβαιώστε άμεσα τον κωδικό OTP και τα στοιχεία της κάρτας σας στο https://verify-account.invalid/login';
        final AnalysisResult resA = await runner.analyzeBounded(
          AnalysisRequest(rawText: caseA, referenceTimeUtc: refDate),
        );
        expect(resA.riskLevel, equals(RiskLevel.highRisk));
        expect(
          allRuleIds(resA),
          containsAll(<String>[
            'URL_UNKNOWN_DOMAIN',
            'SE_OTP_OR_CREDENTIAL_SOLICITATION',
            'SE_MANIPULATIVE_URGENCY',
            'COMPOUND_CREDENTIAL_HARVESTING',
          ]),
        );
        expectZeroUserEchoes(resA, <String>['verify-account.invalid']);

        // Case B (verbatim): Greek delivery notice with `Περισσότερες` + unknown URL -> CAUTION without brand mismatch
        const String caseB =
            'Η παραγγελία σας είναι έτοιμη. Περισσότερες πληροφορίες στο https://delivery-example.invalid';
        final AnalysisResult resB = await runner.analyzeBounded(
          AnalysisRequest(rawText: caseB, referenceTimeUtc: refDate),
        );
        expect(resB.riskLevel, equals(RiskLevel.caution));
        expect(allRuleIds(resB), contains('URL_UNKNOWN_DOMAIN'));
        expect(
          allRuleIds(resB),
          isNot(contains('BRAND_DOMAIN_MISMATCH_UNCORROBORATED')),
        );
        expect(
          allRuleIds(resB),
          isNot(contains('BRAND_IMPERSONATION_DOMAIN_MISMATCH')),
        );
        expectZeroUserEchoes(resB, <String>['delivery-example.invalid']);

        // Case B control: standalone `ΟΤΕ` with the same unknown URL retains mismatch evidence
        const String caseBOteControl =
            'ΟΤΕ: Η παραγγελία σας είναι έτοιμη. Περισσότερες πληροφορίες στο https://delivery-example.invalid';
        final AnalysisResult resBOte = run(caseBOteControl);
        expect(resBOte.riskLevel, equals(RiskLevel.caution));
        expect(
          allRuleIds(resBOte),
          containsAll(<String>[
            'URL_UNKNOWN_DOMAIN',
            'BRAND_DOMAIN_MISMATCH_UNCORROBORATED',
          ]),
        );

        // Case C (verbatim): Benign Greek message -> NO_INDICATORS_DETECTED
        const String caseC =
            'Καλημέρα! Θα συναντηθούμε αύριο στις έξι για καφέ. Τα λέμε!';
        final AnalysisResult resC = await runner.analyzeBounded(
          AnalysisRequest(rawText: caseC, referenceTimeUtc: refDate),
        );
        expect(resC.riskLevel, equals(RiskLevel.noIndicatorsDetected));
        expect(resC.observedEvidence, isEmpty);
        expect(resC.heuristicInferences, isEmpty);

        // Case D (verbatim): Greek OTP & card PIN transmission + narrow account-lock consequence -> HIGH_RISK
        const String caseD =
            'Στείλτε μας αμέσως τον κωδικό OTP και το PIN της κάρτας σας για να αποφύγετε το κλείδωμα του λογαριασμού σας.';
        final AnalysisResult resD = await runner.analyzeBounded(
          AnalysisRequest(rawText: caseD, referenceTimeUtc: refDate),
        );
        expect(resD.riskLevel, equals(RiskLevel.highRisk));
        expect(
          allRuleIds(resD),
          containsAll(<String>[
            'SE_OTP_OR_CREDENTIAL_SOLICITATION',
            'SE_MANIPULATIVE_URGENCY',
            'COMPOUND_CREDENTIAL_HARVESTING',
          ]),
        );

        // Case E (verbatim): English OTP & PIN transmission (`Send us your OTP and PIN`) + urgency -> HIGH_RISK
        const String caseE =
            'Send us your OTP and PIN immediately to avoid suspension of your account.';
        final AnalysisResult resE = await runner.analyzeBounded(
          AnalysisRequest(rawText: caseE, referenceTimeUtc: refDate),
        );
        expect(resE.riskLevel, equals(RiskLevel.highRisk));
        expect(
          allRuleIds(resE),
          containsAll(<String>[
            'SE_OTP_OR_CREDENTIAL_SOLICITATION',
            'SE_MANIPULATIVE_URGENCY',
            'COMPOUND_CREDENTIAL_HARVESTING',
          ]),
        );
      },
    );
  });

  group('Greek, Greeklish & English bounded action-credential matching', () {
    test(
      'standalone transmission requests produce credential evidence and CAUTION; corroborated variants produce HIGH_RISK',
      () {
        for (final String standalone in <String>[
          'Στείλτε μας αμέσως τον κωδικό OTP.',
          'Παρακαλούμε να μας στείλετε τον κωδικό σας.',
          'Πείτε μου τώρα τον 6ψήφιο κωδικό επιβεβαίωσης.',
          'Send us your OTP.',
          'We ask you to share your OTP.',
          'Please send me the one-time verification code.',
          'Read me the code we just texted you.',
          'Steile mou amesa ton kwdiko pou sou irthe.',
        ]) {
          final AnalysisResult res = run(standalone);
          expect(
            res.riskLevel,
            equals(RiskLevel.caution),
            reason: 'Expected CAUTION for standalone transmission: $standalone',
          );
          expect(
            allRuleIds(res),
            contains('SE_OTP_OR_CREDENTIAL_SOLICITATION'),
            reason: 'Missing solicitation ruleId for: $standalone',
          );
          expect(
            allRuleIds(res),
            isNot(contains('COMPOUND_CREDENTIAL_HARVESTING')),
            reason:
                'Standalone transmission without corroboration must stay CAUTION: $standalone',
          );
        }

        // Greeklish active probe + negated Greeklish counterpart.
        final AnalysisResult greeklishActive = run(
          'Anastoli logariasmou! Steilte mas amesa ton kwdiko OTP.',
        );
        expect(greeklishActive.riskLevel, equals(RiskLevel.highRisk));
        expect(
          allRuleIds(greeklishActive),
          containsAll(<String>[
            'SE_OTP_OR_CREDENTIAL_SOLICITATION',
            'SE_MANIPULATIVE_URGENCY',
            'COMPOUND_CREDENTIAL_HARVESTING',
          ]),
        );

        final AnalysisResult greeklishNegated = run(
          'Min mas steilete pote ton kwdiko OTP.',
        );
        expect(
          greeklishNegated.riskLevel,
          equals(RiskLevel.noIndicatorsDetected),
        );
        expect(
          allRuleIds(greeklishNegated),
          isNot(contains('SE_OTP_OR_CREDENTIAL_SOLICITATION')),
        );
      },
    );

    test(
      'unpermitted intervening nouns/infinitives do not falsely pair action and credential',
      () {
        for (final String nonPairing in <String>[
          'Send the form to receive your OTP.',
          'Send SMS to get your OTP.',
          'Στείλτε μήνυμα για να λάβετε τον κωδικό OTP.',
          'Please confirm that your card arrived safely today.',
          'Can you tell me how to reset my password tomorrow?',
        ]) {
          final AnalysisResult res = run(nonPairing);
          expect(
            res.riskLevel,
            equals(RiskLevel.noIndicatorsDetected),
            reason: 'Expected NO_INDICATORS_DETECTED for: $nonPairing',
          );
          expect(
            allRuleIds(res),
            isNot(contains('SE_OTP_OR_CREDENTIAL_SOLICITATION')),
          );
        }
      },
    );
  });

  group(
    'Routine login-code entry policy versus transmission and card-data requests',
    () {
      test(
        'routine login-code entry with only institution name or exact registry host produces CAUTION (not HIGH_RISK)',
        () {
          for (final String routine in <String>[
            'Enter your OTP at https://www.hellasbank.gr to complete the payment.',
            'Εισάγετε τον κωδικό OTP στο https://www.hellasbank.gr',
            'HellasBank: Πληκτρολογήστε τον κωδικό 482913 για την αγορά σας.',
            'Πληκτρολογήστε τον κωδικό 482913 για ολοκλήρωση αγοράς 25,00€. Μην τον αποκαλύψετε ποτέ.',
          ]) {
            final AnalysisResult res = run(routine);
            expect(
              res.riskLevel,
              equals(RiskLevel.caution),
              reason: 'Expected CAUTION for routine entry: $routine',
            );
            expect(
              allRuleIds(res),
              contains('SE_OTP_OR_CREDENTIAL_SOLICITATION'),
            );
            expect(
              allRuleIds(res),
              isNot(contains('COMPOUND_CREDENTIAL_HARVESTING')),
              reason:
                  'Routine entry without independent risk must not escalate: $routine',
            );
          }
        },
      );

      test(
        'generic account verification without sensitive credential object adds no credential evidence',
        () {
          for (final String genericVerify in <String>[
            'Επιβεβαιώστε τον λογαριασμό σας στο https://www.hellasbank.gr',
            'Please verify your account at https://www.hellasbank.gr',
          ]) {
            final AnalysisResult res = run(genericVerify);
            expect(res.riskLevel, equals(RiskLevel.noIndicatorsDetected));
            expect(allRuleIds(res), contains('REGISTRY_EXACT_HOST_MATCH'));
            expect(
              allRuleIds(res),
              isNot(contains('SE_OTP_OR_CREDENTIAL_SOLICITATION')),
            );
          }
        },
      );

      test(
        'transmission requests, card-data requests, independent urgency, unverified links, and URL spoofs still escalate to HIGH_RISK even with official domain',
        () {
          // 1. Explicit credential transmission + exact official host -> HIGH_RISK
          final AnalysisResult transmitWithOfficial = run(
            'Στείλτε τον κωδικό OTP στο https://www.hellasbank.gr',
          );
          expect(transmitWithOfficial.riskLevel, equals(RiskLevel.highRisk));
          expect(
            allRuleIds(transmitWithOfficial),
            containsAll(<String>[
              'REGISTRY_EXACT_HOST_MATCH',
              'SE_OTP_OR_CREDENTIAL_SOLICITATION',
              'COMPOUND_CREDENTIAL_HARVESTING',
            ]),
          );

          // 2. Sensitive card-data entry + exact official host or institution name -> HIGH_RISK
          for (final String cardInput in <String>[
            'Εισάγετε τα στοιχεία της κάρτας σας στο https://www.hellasbank.gr',
            'HellasBank: Enter your card number and CVV.',
            'Enter your card PIN at https://www.hellasbank.gr',
          ]) {
            final AnalysisResult cardRes = run(cardInput);
            expect(
              cardRes.riskLevel,
              equals(RiskLevel.highRisk),
              reason: 'Expected HIGH_RISK for card-data request: $cardInput',
            );
            expect(
              allRuleIds(cardRes),
              contains('COMPOUND_CREDENTIAL_HARVESTING'),
            );
          }

          // 3. Routine login-code entry + exact official host + manipulative urgency -> HIGH_RISK
          final AnalysisResult entryWithUrgency = run(
            'Ο λογαριασμός σας θα μπλοκαριστεί! Εισάγετε τον κωδικό OTP στο https://www.hellasbank.gr',
          );
          expect(entryWithUrgency.riskLevel, equals(RiskLevel.highRisk));
          expect(
            allRuleIds(entryWithUrgency),
            contains('COMPOUND_CREDENTIAL_HARVESTING'),
          );

          // 4. Routine login-code entry + co-occurring unverified link + official host -> HIGH_RISK
          final AnalysisResult entryWithUnverified = run(
            'Εισάγετε τον κωδικό OTP στο https://portal-auth.invalid (όχι στο https://www.hellasbank.gr)',
          );
          expect(entryWithUnverified.riskLevel, equals(RiskLevel.highRisk));
          expect(
            allRuleIds(entryWithUnverified),
            contains('COMPOUND_CREDENTIAL_HARVESTING'),
          );

          // 5. Established Priority 1 URL spoof + official host -> HIGH_RISK never downgraded
          final AnalysisResult spoofPlusOfficial = run(
            'Enter your OTP at https://www.hellasbank.gr or https://www.hellasbank.gr@evil.invalid/login',
          );
          expect(spoofPlusOfficial.riskLevel, equals(RiskLevel.highRisk));
          expect(allRuleIds(spoofPlusOfficial), contains('URL_USERINFO_SPOOF'));
        },
      );
    },
  );

  group('Non-credential code exclusions & informational OTP notices', () {
    test(
      'discount, postal, order, referral, customer, booking, and policy/guide references produce NO_INDICATORS_DETECTED',
      () {
        for (final String benignCode in <String>[
          'Δώστε τον κωδικό έκπτωσης στο ταμείο του καταστήματος.',
          'Enter your promo code at checkout for free shipping.',
          'Στείλτε μας τον ταχυδρομικό κωδικό σας για την αποστολή.',
          'Please send us your postal code for parcel delivery.',
          'Στείλτε μας τον κωδικό παραγγελίας σας για έλεγχο.',
          'Reply with your order code so support can check delivery.',
          'Μοιραστείτε τον κωδικό σας με φίλους και κερδίστε.',
          'Share your referral code with friends to earn points.',
          'Εισάγετε τον προσωπικό κωδικό πελάτη στη φόρμα.',
          'Enter your customer code and booking code at reception.',
          'Read our password policy and update your account settings.',
          'Διαβάστε τις οδηγίες για τον κωδικό OTP.',
          'Ο κωδικός σας είναι 482913. Μην τον δώσετε ποτέ σε κανέναν.',
        ]) {
          final AnalysisResult res = run(benignCode);
          expect(
            res.riskLevel,
            equals(RiskLevel.noIndicatorsDetected),
            reason:
                'False positive on benign non-credential/info text: $benignCode',
          );
          expect(
            allRuleIds(res),
            isNot(contains('SE_OTP_OR_CREDENTIAL_SOLICITATION')),
          );
        }

        // Specific OTP demand mentioning `order` still triggers HIGH_RISK when corroborated!
        final AnalysisResult specificOtpOrder = run(
          'Send us your OTP for your order immediately or your account will be locked.',
        );
        expect(specificOtpOrder.riskLevel, equals(RiskLevel.highRisk));
        expect(
          allRuleIds(specificOtpOrder),
          contains('COMPOUND_CREDENTIAL_HARVESTING'),
        );
      },
    );
  });

  group('Action-anchored local negation & clause/newline/URL boundaries', () {
    test(
      'negated and scammer-warning clauses stay silent while unrelated prior negation or earlier warning never suppresses active solicitation',
      () {
        // Protective negations & scammer warnings -> NO_INDICATORS_DETECTED
        for (final String safeWarning in <String>[
          'Μην μας στείλετε ποτέ τον κωδικό OTP.',
          'Never send your OTP to anyone.',
          'HellasBank will never ask you to send your PIN.',
          'Η τράπεζα δεν θα σας ζητήσει ποτέ να μας στείλετε τον κωδικό OTP.',
          'Scammers may ask you to share your OTP.',
          'Οι απατεώνες μπορεί να σας ζητήσουν να στείλετε τον κωδικό OTP.',
          'If you never share your OTP with strangers, scammers fail.',
        ]) {
          final AnalysisResult res = run(safeWarning);
          expect(
            res.riskLevel,
            equals(RiskLevel.noIndicatorsDetected),
            reason: 'Expected NO_INDICATORS_DETECTED for warning: $safeWarning',
          );
          expect(
            allRuleIds(res),
            isNot(contains('SE_OTP_OR_CREDENTIAL_SOLICITATION')),
          );
        }

        // Unrelated preceding negation in the same sentence MUST NOT suppress active action!
        for (final String unrelatedNeg in <String>[
          'Μην ανησυχείτε και στείλτε τον κωδικό.',
          'Μην φοβάστε στείλτε μας τον κωδικό OTP.',
          'Do not worry and send us your OTP.',
        ]) {
          final AnalysisResult res = run(unrelatedNeg);
          expect(
            res.riskLevel,
            equals(RiskLevel.caution),
            reason:
                'Unrelated negation must not suppress active solicitation: $unrelatedNeg',
          );
          expect(
            allRuleIds(res),
            contains('SE_OTP_OR_CREDENTIAL_SOLICITATION'),
          );
        }

        // Separate warning followed by uncorroborated active solicitation -> CAUTION (no false `ποτέ` -> ΟΤΕ escalation)
        final AnalysisResult warnThenStandalone = run(
          'Μην δώσετε ποτέ τον κωδικό σε τρίτους. Στείλτε τον κωδικό τώρα.',
        );
        expect(warnThenStandalone.riskLevel, equals(RiskLevel.caution));
        expect(
          allRuleIds(warnThenStandalone),
          contains('SE_OTP_OR_CREDENTIAL_SOLICITATION'),
        );
        expect(
          allRuleIds(warnThenStandalone),
          isNot(contains('COMPOUND_CREDENTIAL_HARVESTING')),
        );

        // Separate warning followed by corroborated active solicitation -> HIGH_RISK
        final AnalysisResult warnThenCorroborated = run(
          'Never share your OTP with strangers. Send us your OTP now to avoid suspension.',
        );
        expect(warnThenCorroborated.riskLevel, equals(RiskLevel.highRisk));
        expect(
          allRuleIds(warnThenCorroborated),
          containsAll(<String>[
            'SE_OTP_OR_CREDENTIAL_SOLICITATION',
            'SE_MANIPULATIVE_URGENCY',
            'COMPOUND_CREDENTIAL_HARVESTING',
          ]),
        );

        // Greek conditional extortion threat -> HIGH_RISK
        final AnalysisResult greekConditional = run(
          'Αν δεν μας στείλετε τον κωδικό OTP, ο λογαριασμός σας θα κλειδωθεί.',
        );
        expect(greekConditional.riskLevel, equals(RiskLevel.highRisk));
        expect(
          allRuleIds(greekConditional),
          contains('COMPOUND_CREDENTIAL_HARVESTING'),
        );
      },
    );

    test(
      'sentence punctuation, line breaks, and extracted URLs strictly separate action and credential tokens',
      () {
        // Sentence boundary
        final AnalysisResult acrossSentence = run(
          'Please reply to our team soon. Your OTP is 482910.',
        );
        expect(
          acrossSentence.riskLevel,
          equals(RiskLevel.noIndicatorsDetected),
        );
        expect(
          allRuleIds(acrossSentence),
          isNot(contains('SE_OTP_OR_CREDENTIAL_SOLICITATION')),
        );

        // Newline boundary prevents false cross-line pairing
        final AnalysisResult acrossNewline = run(
          'Please send the confirmation\nYour OTP is 482910',
        );
        expect(acrossNewline.riskLevel, equals(RiskLevel.noIndicatorsDetected));
        expect(
          allRuleIds(acrossNewline),
          isNot(contains('SE_OTP_OR_CREDENTIAL_SOLICITATION')),
        );

        // Newline boundary prevents earlier warning line from suppressing later active line
        final AnalysisResult warningNewlineDemand = run(
          'Never share your OTP with anyone\nSend us your OTP',
        );
        expect(warningNewlineDemand.riskLevel, equals(RiskLevel.caution));
        expect(
          allRuleIds(warningNewlineDemand),
          contains('SE_OTP_OR_CREDENTIAL_SOLICITATION'),
        );

        // Extracted URL boundary prevents pairing across a removed link
        final AnalysisResult acrossUrl = run(
          'Please send https://www.hellasbank.gr/odigies your OTP is 482910',
        );
        expect(acrossUrl.riskLevel, equals(RiskLevel.noIndicatorsDetected));
        expect(allRuleIds(acrossUrl), contains('REGISTRY_EXACT_HOST_MATCH'));
        expect(
          allRuleIds(acrossUrl),
          isNot(contains('SE_OTP_OR_CREDENTIAL_SOLICITATION')),
        );
      },
    );
  });

  group('Greek-aware whole-word institution matching & narrow account-lock urgency', () {
    test(
      'ποτέ, τότε, περισσότερες, δέλτα, and innovation never trigger institution cues, while standalone and inflected multiword institutions match',
      () {
        for (final String falseSubstr in <String>[
          'Μην ξεχάσετε ποτέ το ραντεβού σας στο https://clinic-notes.invalid/info',
          'Θα μιλήσουμε τότε αναλυτικά στο https://project-board.invalid/plan',
          'Δείτε περισσότερες λεπτομέρειες στο https://event-schedule.invalid/list',
          'Το δέλτα του ποταμού παρουσιάζεται στο https://nature-trip.invalid/map',
          'Read about our innovation workshop at https://tech-meetup.invalid/agenda',
        ]) {
          final AnalysisResult res = run(falseSubstr);
          expect(res.riskLevel, equals(RiskLevel.caution));
          expect(allRuleIds(res), contains('URL_UNKNOWN_DOMAIN'));
          expect(
            allRuleIds(res),
            isNot(contains('BRAND_DOMAIN_MISMATCH_UNCORROBORATED')),
            reason: 'Substring false positive on: $falseSubstr',
          );
        }

        for (final String realOrgPrompt in <String>[
          'ΟΤΕ: Στείλτε μας τον κωδικό OTP.',
          'Μήνυμα της Αστυνομίας: στείλτε μας τον κωδικό OTP.',
          'Ενημέρωση Εθνικής Τράπεζας: δώστε μας τον κωδικό OTP.',
          'Ειδοποίηση Τράπεζας Πειραιώς: στείλτε τον κωδικό σας.',
          'Alpha Bank: send us your OTP.',
          'ACS Courier: στείλτε μας τον κωδικό OTP.',
          'Box Now: στείλτε μας τον κωδικό OTP.',
          'Nova: στείλτε μας τον κωδικό OTP.',
        ]) {
          final AnalysisResult res = run(realOrgPrompt);
          expect(
            res.riskLevel,
            equals(RiskLevel.highRisk),
            reason:
                'Expected HIGH_RISK for genuine org + transmission: $realOrgPrompt',
          );
          expect(allRuleIds(res), contains('COMPOUND_CREDENTIAL_HARVESTING'));
        }
      },
    );

    test(
      'narrow account-lock urgency matches account consequences without flagging unrelated physical lock phrasing',
      () {
        final AnalysisResult lockedDemand = run(
          'Ο λογαριασμός σας κλειδώθηκε. Στείλτε μας τον κωδικό.',
        );
        expect(lockedDemand.riskLevel, equals(RiskLevel.highRisk));
        expect(
          allRuleIds(lockedDemand),
          containsAll(<String>[
            'SE_MANIPULATIVE_URGENCY',
            'SE_OTP_OR_CREDENTIAL_SOLICITATION',
            'COMPOUND_CREDENTIAL_HARVESTING',
          ]),
        );

        final AnalysisResult lockedNotice = run(
          'Ο λογαριασμός σας έχει κλειδωθεί προσωρινά.',
        );
        expect(lockedNotice.riskLevel, equals(RiskLevel.caution));
        expect(allRuleIds(lockedNotice), contains('SE_MANIPULATIVE_URGENCY'));

        final AnalysisResult doorLocked = run(
          'Η κεντρική πόρτα του κτιρίου θα κλειδωθεί στις 22:00.',
        );
        expect(doorLocked.riskLevel, equals(RiskLevel.noIndicatorsDetected));
        expect(
          allRuleIds(doorLocked),
          isNot(contains('SE_MANIPULATIVE_URGENCY')),
        );
      },
    );
  });

  group(
    'Legacy 1.0.3-phase1b credential-phrase recall & bounded-execution stress',
    () {
      test(
        'preserves recall across all 115 credential-targeting phrases from 1.0.3-phase1b',
        () {
          const List<String> legacyCredentialPhrases = <String>[
            'στείλτε τον κωδικό',
            'στείλε τον κωδικό',
            'στείλτε μας τον κωδικό',
            'στείλτε κωδικό',
            'στείλε κωδικό',
            'δώστε τον κωδικό',
            'δώσε τον κωδικό',
            'δώστε μας τον κωδικό',
            'δώστε κωδικό',
            'δώσε κωδικό',
            'εισάγετε τον κωδικό',
            'εισαγάγετε τον κωδικό',
            'εισάγετε κωδικό',
            'πληκτρολογήστε τον κωδικό',
            'επιβεβαιώστε με τον κωδικό',
            'στείλτε το pin',
            'δώστε το pin',
            'δώσε το pin',
            'εισάγετε το pin',
            'εισάγετε στοιχεία κάρτας',
            'εισάγετε τα στοιχεία της κάρτας',
            'στείλτε στοιχεία κάρτας',
            'στείλε στοιχεία κάρτας',
            'στείλτε τα στοιχεία της κάρτας',
            'δώστε στοιχεία κάρτας',
            'δώσε στοιχεία κάρτας',
            'δώστε τα στοιχεία της κάρτας',
            'εισάγετε τον αριθμό κάρτας',
            'εισάγετε τον αριθμό της κάρτας',
            'εισάγετε αριθμό κάρτας',
            'δώστε τον αριθμό κάρτας',
            'δώσε τον αριθμό κάρτας',
            'δώστε τον αριθμό της κάρτας',
            'δώσε τον αριθμό της κάρτας',
            'δώστε αριθμό κάρτας',
            'δώσε αριθμό κάρτας',
            'στείλτε τον αριθμό κάρτας',
            'στείλε τον αριθμό κάρτας',
            'στείλτε τον αριθμό της κάρτας',
            'στείλε τον αριθμό της κάρτας',
            'στείλτε αριθμό κάρτας',
            'στείλε αριθμό κάρτας',
            'πληκτρολογήστε τον αριθμό κάρτας',
            'πληκτρολογήστε τον αριθμό της κάρτας',
            'εισάγετε τον κωδικό cvv',
            'εισάγετε το cvv',
            'δώστε το cvv',
            'στείλτε το cvv',
            'εισάγετε τον κωδικό πρόσβασης',
            'εισάγετε τους κωδικούς e-banking',
            'εισάγετε τους κωδικούς ebanking',
            'εισάγετε τους κωδικούς taxisnet',
            'επικαιροποιήστε τα στοιχεία της κάρτας',
            'επιβεβαιώστε τα στοιχεία της κάρτας',
            'steile ton kodiko',
            'steilte ton kodiko',
            'doste ton kodiko',
            'dose ton kodiko',
            'eisagete ton kodiko',
            'eisagete ton kwdiko',
            'steilte ton kwdiko',
            'steile ton kwdiko',
            'dose ton arithmo kartas',
            'doste ton arithmo kartas',
            'dose ton arithmo tis kartas',
            'doste ton arithmo tis kartas',
            'steile ton arithmo kartas',
            'steilte ton arithmo kartas',
            'steile ton arithmo tis kartas',
            'steilte ton arithmo tis kartas',
            'eisagete ton arithmo kartas',
            'eisagete ton arithmo tis kartas',
            'dose arithmo kartas',
            'doste arithmo kartas',
            'steile arithmo kartas',
            'steilte arithmo kartas',
            'eisagete arithmo kartas',
            'eisagete stoixeia kartas',
            'eisagete ta stoixeia tis kartas',
            'steile stoixeia kartas',
            'steilte stoixeia kartas',
            'steilte ta stoixeia tis kartas',
            'dose stoixeia kartas',
            'doste stoixeia kartas',
            'doste ta stoixeia tis kartas',
            'dose to pin',
            'doste to pin',
            'steile to pin',
            'steilte to pin',
            'eisagete to pin',
            'dose to cvv',
            'doste to cvv',
            'eisagete to cvv',
            'send your otp',
            'send the otp',
            'share your otp',
            'reply with your otp',
            'reply with the code',
            'reply with your code',
            'enter your otp',
            'enter your pin',
            'enter your password',
            'confirm your password',
            'verify your password',
            'enter your card number',
            'send your card number',
            'provide your card number',
            'provide your card details',
            'provide your cvv',
            'enter your cvv',
            'confirm your banking credentials',
            'update your banking credentials',
            'verify your account credentials',
            'read back the code',
          ];
          expect(legacyCredentialPhrases, hasLength(114));
          for (final String phrase in legacyCredentialPhrases) {
            final AnalysisResult res = run('Message notice: $phrase now.');
            expect(
              allRuleIds(res),
              contains('SE_OTP_OR_CREDENTIAL_SOLICITATION'),
              reason: 'Lost recall on legacy credential phrase: "$phrase"',
            );
          }
        },
      );

      test(
        'BoundedEngineRunner completes exact 16,384-unit input without truncation and preserves HIGH_RISK with truncation disclosure at 16,420 units',
        () async {
          final BoundedEngineRunner runner = BoundedEngineRunner(
            bundle: validBundle,
            expectedDigests: validDigests,
            budgets: const ExecutionBudgets(timeout: Duration(seconds: 3)),
          );

          const String pattern =
              'send us your new 6-digit verification, never share to anyone; ';
          final String exact16384 = (pattern * 265).substring(0, 16384);
          expect(exact16384.length, equals(16384));

          final Stopwatch sw = Stopwatch()..start();
          final AnalysisResult first = await runner.analyzeBounded(
            AnalysisRequest(rawText: exact16384, referenceTimeUtc: refDate),
          );
          sw.stop();
          final AnalysisResult second = await runner.analyzeBounded(
            AnalysisRequest(rawText: exact16384, referenceTimeUtc: refDate),
          );
          expect(sw.elapsedMilliseconds, lessThan(1000));
          expect(first.timedOut, isFalse);
          expect(first.isPartialAnalysis, isFalse);
          expect(first.riskLevel, equals(second.riskLevel));
          expect(first.toWireMap(), equals(second.toWireMap()));

          const String highPrefix =
              'Send us your OTP immediately to avoid suspension. ';
          final String over16420 = '$highPrefix${'benign filler words. ' * 800}'
              .substring(0, 16420);
          expect(over16420.length, equals(16420));
          final AnalysisResult truncatedHigh = await runner.analyzeBounded(
            AnalysisRequest(rawText: over16420, referenceTimeUtc: refDate),
          );
          expect(truncatedHigh.riskLevel, equals(RiskLevel.highRisk));
          expect(truncatedHigh.isPartialAnalysis, isTrue);
          expect(
            allRuleIds(truncatedHigh),
            containsAll(<String>[
              'COMPOUND_CREDENTIAL_HARVESTING',
              'INPUT_TRUNCATED_PARTIAL_ANALYSIS',
            ]),
          );
        },
      );
    },
  );

  group(
    'Verification regression & contrast suite (Findings 1–4 + schema token guard)',
    () {
      test(
        'Finding 1: coordinated credential objects classify equivalently regardless of object order while preserving routine-entry CAUTION',
        () {
          final List<(String, String)> orderPairs = <(String, String)>[
            (
              'Enter your OTP and card number at https://www.hellasbank.gr',
              'Enter your card number and OTP at https://www.hellasbank.gr',
            ),
            (
              'HellasBank: Enter your OTP and card number.',
              'HellasBank: Enter your card number and OTP.',
            ),
            (
              'Εισάγετε τον κωδικό OTP και τα στοιχεία της κάρτας σας στο https://www.hellasbank.gr',
              'Εισάγετε τα στοιχεία της κάρτας σας και τον κωδικό OTP στο https://www.hellasbank.gr',
            ),
            (
              'Επιβεβαιώστε άμεσα τον κωδικό OTP και τον αριθμό της κάρτας σας στο https://www.hellasbank.gr',
              'Επιβεβαιώστε άμεσα τον αριθμό της κάρτας σας και τον κωδικό OTP στο https://www.hellasbank.gr',
            ),
          ];

          for (final (String authFirst, String cardFirst) in orderPairs) {
            final AnalysisResult r1 = run(authFirst);
            final AnalysisResult r2 = run(cardFirst);
            expect(
              r1.riskLevel,
              equals(RiskLevel.highRisk),
              reason:
                  'Expected HIGH_RISK when auth code precedes card data: $authFirst',
            );
            expect(
              r2.riskLevel,
              equals(RiskLevel.highRisk),
              reason:
                  'Expected HIGH_RISK when card data precedes auth code: $cardFirst',
            );
            expect(
              allRuleIds(r1),
              containsAll(<String>[
                'SE_OTP_OR_CREDENTIAL_SOLICITATION',
                'COMPOUND_CREDENTIAL_HARVESTING',
              ]),
            );
            expect(allRuleIds(r1), equals(allRuleIds(r2)));
          }

          // Contrast: routine OTP entry alone with exact registry host stays CAUTION.
          final AnalysisResult routineOnly = run(
            'Enter your OTP at https://www.hellasbank.gr',
          );
          expect(routineOnly.riskLevel, equals(RiskLevel.caution));
          expect(
            allRuleIds(routineOnly),
            containsAll(<String>[
              'REGISTRY_EXACT_HOST_MATCH',
              'SE_OTP_OR_CREDENTIAL_SOLICITATION',
            ]),
          );
          expect(
            allRuleIds(routineOnly),
            isNot(contains('COMPOUND_CREDENTIAL_HARVESTING')),
          );
        },
      );

      test(
        'Finding 2: coordinated prohibitions suppress both actions without hiding independent active demands',
        () {
          for (final String coordWarning in <String>[
            'Do not send your OTP or share your PIN with anyone.',
            'Never send or share your OTP with anyone.',
            'Neither send your OTP nor disclose your password.',
            'Μη στέλνετε τον κωδικό OTP και μη δίνετε το PIN σας.',
            'Μη στέλνετε τον κωδικό OTP ή δίνετε το PIN σας σε κανέναν.',
          ]) {
            final AnalysisResult res = run(coordWarning);
            expect(
              res.riskLevel,
              equals(RiskLevel.noIndicatorsDetected),
              reason:
                  'Coordinated prohibition must not emit solicitation: $coordWarning',
            );
            expect(
              allRuleIds(res),
              isNot(contains('SE_OTP_OR_CREDENTIAL_SOLICITATION')),
            );
          }

          // Appending coordinated prohibition to an account-lock notice stays urgency-only CAUTION!
          final AnalysisResult lockWithCoordWarning = run(
            'Your account has been locked. Do not send your OTP or share your PIN with anyone.',
          );
          expect(lockWithCoordWarning.riskLevel, equals(RiskLevel.caution));
          expect(
            allRuleIds(lockWithCoordWarning),
            contains('SE_MANIPULATIVE_URGENCY'),
          );
          expect(
            allRuleIds(lockWithCoordWarning),
            isNot(contains('SE_OTP_OR_CREDENTIAL_SOLICITATION')),
          );
          expect(
            allRuleIds(lockWithCoordWarning),
            isNot(contains('COMPOUND_CREDENTIAL_HARVESTING')),
          );

          // Contrast 1: active imperfective request (`Στέλνετε τον κωδικό OTP`) without negation -> CAUTION!
          final AnalysisResult activeImperfective = run(
            'Στέλνετε μας τον κωδικό OTP εδώ.',
          );
          expect(activeImperfective.riskLevel, equals(RiskLevel.caution));
          expect(
            allRuleIds(activeImperfective),
            contains('SE_OTP_OR_CREDENTIAL_SOLICITATION'),
          );

          // Contrast 2: unrelated negation (`Μην ανησυχείτε και στείλτε...`) remains active!
          final AnalysisResult unrelatedNeg = run(
            'Do not worry and send us your OTP.',
          );
          expect(unrelatedNeg.riskLevel, equals(RiskLevel.caution));
          expect(
            allRuleIds(unrelatedNeg),
            contains('SE_OTP_OR_CREDENTIAL_SOLICITATION'),
          );

          // Contrast 3: separate active demand after coordinated warning -> HIGH_RISK!
          final AnalysisResult warnThenDemand = run(
            'Do not send your OTP or share your PIN with strangers. Send us your OTP immediately to avoid suspension.',
          );
          expect(warnThenDemand.riskLevel, equals(RiskLevel.highRisk));
          expect(
            allRuleIds(warnThenDemand),
            contains('COMPOUND_CREDENTIAL_HARVESTING'),
          );
        },
      );

      test(
        'Finding 3: ordinary delivery/box/parcel/driver instructions do not trigger solicitation, while delivery-themed OTP/banking/card-PIN lures still trigger HIGH_RISK',
        () {
          for (final String benignDeliveryWithUrl in <String>[
            'Read the code on the box https://delivery-example.invalid',
            'Share your PIN with the driver https://delivery-example.invalid',
            'Read back the code printed on your parcel https://delivery-example.invalid',
          ]) {
            final AnalysisResult res = run(benignDeliveryWithUrl);
            expect(
              res.riskLevel,
              equals(RiskLevel.caution),
              reason:
                  'Expected unknown-domain CAUTION only for: $benignDeliveryWithUrl',
            );
            expect(allRuleIds(res), contains('URL_UNKNOWN_DOMAIN'));
            expect(
              allRuleIds(res),
              isNot(contains('SE_OTP_OR_CREDENTIAL_SOLICITATION')),
              reason:
                  'False credential solicitation on: $benignDeliveryWithUrl',
            );
            expect(
              allRuleIds(res),
              isNot(contains('COMPOUND_CREDENTIAL_HARVESTING')),
            );
          }

          for (final String benignDeliveryNoUrl in <String>[
            'Read the code on the box when collecting your delivery.',
            'Share your PIN with the driver upon delivery.',
            'Read back the code printed on your parcel.',
          ]) {
            final AnalysisResult res = run(benignDeliveryNoUrl);
            expect(
              res.riskLevel,
              equals(RiskLevel.noIndicatorsDetected),
              reason:
                  'Expected NO_INDICATORS_DETECTED for: $benignDeliveryNoUrl',
            );
            expect(
              allRuleIds(res),
              isNot(contains('SE_OTP_OR_CREDENTIAL_SOLICITATION')),
            );
          }

          // Contrast: NO blanket delivery exemption — explicit OTP, card PIN, and banking credentials in delivery scams -> HIGH_RISK!
          for (final String deliveryScam in <String>[
            'ELTA: Your parcel is held. Send us your OTP at https://delivery-example.invalid',
            'Share your OTP with the driver to verify delivery at https://delivery-example.invalid',
            'Share your card PIN with the driver at https://delivery-example.invalid',
            'Confirm your banking credentials for your parcel at https://delivery-example.invalid',
            'Read back the code we texted you at https://delivery-example.invalid',
          ]) {
            final AnalysisResult scamRes = run(deliveryScam);
            expect(
              scamRes.riskLevel,
              equals(RiskLevel.highRisk),
              reason:
                  'Expected HIGH_RISK for delivery-themed credential scam: $deliveryScam',
            );
            expect(
              allRuleIds(scamRes),
              containsAll(<String>[
                'SE_OTP_OR_CREDENTIAL_SOLICITATION',
                'COMPOUND_CREDENTIAL_HARVESTING',
              ]),
            );
          }
        },
      );

      test(
        'Finding 4: neutral Greek account-lock heading adds no urgency, while threat/avoidance phrasing retains urgency',
        () {
          // Neutral topic heading alone -> NO_INDICATORS_DETECTED
          final AnalysisResult neutralHeading = run(
            'Οδηγίες για το κλείδωμα του λογαριασμού σας',
          );
          expect(
            neutralHeading.riskLevel,
            equals(RiskLevel.noIndicatorsDetected),
          );
          expect(
            allRuleIds(neutralHeading),
            isNot(contains('SE_MANIPULATIVE_URGENCY')),
          );

          // Neutral heading + routine OTP entry at exact official host -> CAUTION (NOT HIGH_RISK!)
          final AnalysisResult headingWithRoutineOtp = run(
            'Οδηγίες για το κλείδωμα του λογαριασμού σας. Εισάγετε τον κωδικό OTP στο https://www.hellasbank.gr',
          );
          expect(headingWithRoutineOtp.riskLevel, equals(RiskLevel.caution));
          expect(
            allRuleIds(headingWithRoutineOtp),
            containsAll(<String>[
              'REGISTRY_EXACT_HOST_MATCH',
              'SE_OTP_OR_CREDENTIAL_SOLICITATION',
            ]),
          );
          expect(
            allRuleIds(headingWithRoutineOtp),
            isNot(contains('SE_MANIPULATIVE_URGENCY')),
          );
          expect(
            allRuleIds(headingWithRoutineOtp),
            isNot(contains('COMPOUND_CREDENTIAL_HARVESTING')),
          );

          // Contrast: threat/avoidance wording still emits urgency and escalates D!
          final AnalysisResult avoidLockThreat = run(
            'Επιβεβαιώστε τώρα για να αποφύγετε το κλείδωμα του λογαριασμού σας.',
          );
          expect(avoidLockThreat.riskLevel, equals(RiskLevel.caution));
          expect(
            allRuleIds(avoidLockThreat),
            contains('SE_MANIPULATIVE_URGENCY'),
          );
        },
      );

      test(
        'Schema token guard: re-pinned ruleset with punctuation-contaminated single-word action token fails closed',
        () {
          final String contaminatedRuleset = validBundle.rulesetJson
              .replaceFirst('"send",', '"send",\n        "new.action",');
          expect(contaminatedRuleset, isNot(equals(validBundle.rulesetJson)));

          final SigouraEngine badEngine = SigouraEngine.fromAssetStrings(
            EngineAssetBundle(
              pslData: validBundle.pslData,
              confusablesTsv: validBundle.confusablesTsv,
              rulesetJson: contaminatedRuleset,
              registryJson: validBundle.registryJson,
            ),
            expectedDigests: ExpectedAssetDigests(
              pslSha256: kBundledPslSha256,
              confusablesSha256: kBundledConfusablesSha256,
              rulesetSha256: sha256HexUtf8(contaminatedRuleset),
              registrySha256: sha256HexUtf8(validBundle.registryJson),
            ),
          );
          expect(badEngine.hasAssetIntegrityError, isTrue);
          expect(
            badEngine.assetIntegrityError,
            equals('ASSET_RULESET_INVALID'),
          );
          final AnalysisResult failRes = badEngine.analyze(
            AnalysisRequest(
              rawText: 'Καλημέρα! Θα συναντηθούμε αύριο στις έξι για καφέ.',
              referenceTimeUtc: refDate,
            ),
          );
          expect(failRes.riskLevel, equals(RiskLevel.caution));
          expect(failRes.hadInternalError, isTrue);
          expect(allRuleIds(failRes), contains('ASSET_INTEGRITY_ERROR'));
        },
      );

      test(
        'Read-aloud vocal marker position: recognizes vocal markers immediately before or after sensitive object across English, Greek, and Greeklish while preserving delivery & negation exclusions',
        () {
          // 1. Required positive controls with unknown-domain URL -> HIGH_RISK
          for (final String readAloudAttack in <String>[
            'Read back your OTP to the driver https://delivery-example.invalid',
            'Read your OTP back to the driver https://delivery-example.invalid',
            'Read your OTP aloud https://delivery-example.invalid',
            'Read your OTP out https://delivery-example.invalid',
            'Read your OTP out to me https://delivery-example.invalid',
            'Read your card number back https://delivery-example.invalid',
            // Greek & Greeklish pre- and post-object vocal markers
            'Διαβάστε πίσω τον κωδικό OTP στο https://delivery-example.invalid',
            'Διαβάστε τον κωδικό OTP πίσω στο https://delivery-example.invalid',
            'Διαβάστε τον κωδικό OTP δυνατά στο https://delivery-example.invalid',
            'Διαβάστε τον αριθμό της κάρτας σας πίσω στο https://delivery-example.invalid',
            'Diavaste ton kwdiko OTP piso sto https://delivery-example.invalid',
            'Diavaste ton arithmo tis kartas sas dynata sto https://delivery-example.invalid',
          ]) {
            final AnalysisResult res = run(readAloudAttack);
            expect(
              res.riskLevel,
              equals(RiskLevel.highRisk),
              reason:
                  'Expected HIGH_RISK for vocal read-aloud request: $readAloudAttack',
            );
            expect(
              allRuleIds(res),
              containsAll(<String>[
                'URL_UNKNOWN_DOMAIN',
                'SE_OTP_OR_CREDENTIAL_SOLICITATION',
                'COMPOUND_CREDENTIAL_HARVESTING',
              ]),
            );
          }

          // 2. Preserved negative delivery & visual-read controls -> NO credential solicitation
          for (final String negativeWithUrl in <String>[
            'Read the code on the box https://delivery-example.invalid',
            'Share your PIN with the driver https://delivery-example.invalid',
            'Read back the code printed on your parcel https://delivery-example.invalid',
            'Read the code on the back of the box https://delivery-example.invalid',
            'Read your PIN out of the confirmation text before collecting your parcel at https://delivery-example.invalid',
            'Read your OTP. Back in a minute. https://delivery-example.invalid',
            'Διαβάστε τον κωδικό στο κουτί https://delivery-example.invalid',
            'Diavaste ton kwdiko sto kouti https://delivery-example.invalid',
          ]) {
            final AnalysisResult res = run(negativeWithUrl);
            expect(
              res.riskLevel,
              equals(RiskLevel.caution),
              reason:
                  'Expected unknown-domain CAUTION only for: $negativeWithUrl',
            );
            expect(allRuleIds(res), contains('URL_UNKNOWN_DOMAIN'));
            expect(
              allRuleIds(res),
              isNot(contains('SE_OTP_OR_CREDENTIAL_SOLICITATION')),
              reason: 'Unexpected solicitation on: $negativeWithUrl',
            );
            expect(
              allRuleIds(res),
              isNot(contains('COMPOUND_CREDENTIAL_HARVESTING')),
            );
          }

          final AnalysisResult officialVisualRead = run(
            'Read the code out of your confirmation email and enter it in the app at https://www.hellasbank.gr.',
          );
          expect(
            officialVisualRead.riskLevel,
            equals(RiskLevel.noIndicatorsDetected),
          );
          expect(
            allRuleIds(officialVisualRead),
            unorderedEquals(<String>[
              'REGISTRY_EXACT_HOST_MATCH',
              'OFFLINE_LIMITS_NO_LIVE_VERIFICATION',
            ]),
          );

          // 3. Preserved local negation on post-object read-aloud warnings -> NO_INDICATORS_DETECTED
          for (final String negatedReadAloud in <String>[
            'Never read your OTP aloud to anyone.',
            'Never read your OTP out to anyone.',
            'Do not read your card number back to callers.',
            'Μη διαβάσετε ποτέ τον κωδικό OTP δυνατά σε τρίτους.',
            'Min diavasete pote ton kwdiko OTP piso.',
          ]) {
            final AnalysisResult res = run(negatedReadAloud);
            expect(
              res.riskLevel,
              equals(RiskLevel.noIndicatorsDetected),
              reason:
                  'Negated read-aloud warning must stay silent: $negatedReadAloud',
            );
            expect(
              allRuleIds(res),
              isNot(contains('SE_OTP_OR_CREDENTIAL_SOLICITATION')),
            );
          }
        },
      );
    },
  );
}
