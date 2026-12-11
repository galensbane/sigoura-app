// Consumer registry expansion and banking tests
// (registry 1.3.0, sender dataset 1.1.0).
//
// Inputs and expected outcomes come from a separately reviewed probe and
// detection-delta ledger. They are never regenerated from
// this implementation. Every URL, address and message is a synthetic string
// passed to the offline engine; nothing is opened, resolved or contacted.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sigoura_app/core/engine_session.dart';
import 'package:sigoura_app/core/sender/sender_address_parser.dart';
import 'package:sigoura_app/core/sender/sender_assessment.dart';
import 'package:sigoura_app/core/sender/sender_domain_dataset.dart';
import 'package:sigoura_engine/sigoura_engine.dart';

import 'sender_test_support.dart';

const String kOffline = 'OFFLINE_LIMITS_NO_LIVE_VERIFICATION';
const String kExact = 'REGISTRY_EXACT_HOST_MATCH';
const String kOtp = 'SE_OTP_OR_CREDENTIAL_SOLICITATION';
const String kHarvest = 'COMPOUND_CREDENTIAL_HARVESTING';
const String kUrgencyRule = 'SE_MANIPULATIVE_URGENCY';
const String kMismatch = 'SENDER_CLAIM_MISMATCH';
const String kCompoundB = 'SENDER_COMPOUND_MESSAGE_SIGNALS';
const String kLookalike = 'SENDER_LOOKALIKE';
const String kWebsiteOnly = 'SENDER_WEBSITE_ONLY';
const String kDocumented = 'SENDER_DOCUMENTED_DOMAIN';
const String kForgery = 'SENDER_FORGERY_DISCLOSURE';
const String kUnlisted = 'SENDER_UNLISTED';

/// Qualifying urgency: emits `SE_MANIPULATIVE_URGENCY` (the C.1 phrase
/// "θα ανασταλεί σήμερα" does not).
const String kQualifyingUrgency =
    'Ο λογαριασμός σας θα μπλοκαριστεί! Επιβεβαιώστε στο '
    'https://account-review.example/login';

const String kAbRegistryFixture =
    'test/fixtures/ab_production_registry.v1_2_0.json';
const String kAbRegistrySha256 =
    '773572f34c8557f1a5b43f9070d60318d3f7e33c65a83f5e5b54f3323d5ca29e';

final DateTime kNow = DateTime.utc(2026, 12, 7, 12);

const RiskLevel none = RiskLevel.noIndicatorsDetected;
const RiskLevel caution = RiskLevel.caution;
const RiskLevel high = RiskLevel.highRisk;

void main() {
  late SigouraEngine engine;
  late TrustedDomainRegistry registry;
  late SenderReferenceContext context;
  late Set<String> legacyHosts;

  setUpAll(() {
    final Map<String, String> files = readRealBundledFiles(
      includeSenderDataset: false,
    );
    expect(
      sha256HexUtf8(files[kAssetPathProductionRegistry]!),
      kProductionRegistrySha256,
    );
    expect(
      sha256HexUtf8(File(kAssetPathSenderDataset).readAsStringSync()),
      kSenderDatasetSha256,
    );
    engine = SigouraEngine.fromAssetStrings(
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
    context = realSenderContext();
    registry = context.registry!;
    expect(registry.registryVersion, '1.3.0');
    expect(context.dataset!.datasetVersion, '1.1.0');
    final String ab = File(kAbRegistryFixture).readAsStringSync();
    expect(sha256HexUtf8(ab), kAbRegistrySha256);
    legacyHosts = <String>{
      for (final Object? e
          in (jsonDecode(ab) as Map<String, Object?>)['entries']!
              as List<Object?>)
        ...((e! as Map<String, Object?>)['exactHosts']! as List<Object?>)
            .cast<String>(),
    };
  });

  List<EvidenceItem> itemsOf(AnalysisResult r) => <EvidenceItem>[
    ...r.observedEvidence,
    ...r.heuristicInferences,
    ...r.unavailableVerifications,
  ];
  Set<String> rulesOf(AnalysisResult r) =>
      <String>{for (final EvidenceItem e in itemsOf(r)) e.ruleId}
        ..remove(kOffline);
  Set<String> orgsOf(AnalysisResult r) => <String>{
    for (final EvidenceItem e in itemsOf(r))
      if (e.params['organization'] != null) e.params['organization']!,
  };

  AnalysisResult analyze(String text) =>
      engine.analyze(AnalysisRequest(rawText: text, referenceTimeUtc: kNow));

  /// Same composition as `runCheck`, single-threaded at the pinned time.
  AnalysisResult check(String sender, [String message = '']) {
    final ParsedSender parsed = SenderAddressParser.parse(
      sender,
      psl: context.psl,
    );
    expect(parsed.isValid, isTrue, reason: sender);
    final AnalysisResult senderRun = engine.analyze(
      AnalysisRequest(
        rawText: parsed.syntheticUrl!,
        source: 'sender',
        referenceTimeUtc: kNow,
      ),
    );
    final AnalysisResult? messageRun = message.trim().isEmpty
        ? null
        : analyze(message);
    final SenderAssessment assessment = assessSender(
      sender: parsed,
      senderRun: senderRun,
      messageRun: messageRun,
      context: context,
      referenceTimeUtc: kNow,
    );
    return mergeSenderAndMessage(
      sender: assessment,
      messageRun: messageRun,
      senderRun: senderRun,
      fallbackMetadata: engine.metadata,
    ).result;
  }

  void expectOutcome(
    AnalysisResult r,
    RiskLevel level,
    Set<String> rules, {
    Set<String>? orgs,
    String? reason,
  }) {
    expect(r.hadInternalError, isFalse, reason: reason);
    expect(rulesOf(r), rules, reason: reason);
    expect(r.riskLevel, level, reason: reason);
    if (orgs != null) expect(orgsOf(r), orgs, reason: reason);
  }

  group('Exact and sibling coverage', () {
    test('all 113 added hosts are exact at root and /login with '
        'destinationOnly; a synthetic child is unrecognized', () {
      int added = 0;
      for (final RegistryEntry e in registry.entries) {
        for (final String host in e.exactHosts) {
          if (legacyHosts.contains(host)) continue;
          added++;
          for (final String path in <String>['/', '/login']) {
            final List<EvidenceItem> exact = itemsOf(
              analyze('https://$host$path'),
            ).where((EvidenceItem i) => i.ruleId == kExact).toList();
            expect(exact, hasLength(1), reason: '$host$path');
            expect(exact.single.params['organization'], e.displayNameEn);
            expect(
              exact.single.params[kRegistryClaimScopeParam],
              kRegistryClaimScopeDestinationOnly,
              reason: host,
            );
          }
          expect(
            rulesOf(analyze('https://sigoura-check.$host/')),
            isNot(
              anyOf(
                contains(kExact),
                contains('REGISTRY_AUTHORIZED_SUBDOMAIN_MATCH'),
              ),
            ),
            reason: host,
          );
        }
      }
      expect(added, 113);
    });

    test('listed unlisted siblings receive no exact recognition', () {
      for (final String host in <String>[
        'www.tbibank.bg',
        'www.tbibank.com',
        'bankofkarditsa.gr',
        'epirusbank.com',
        'boe.com.gr',
        'www.myegnatiapass.gr',
        'concession.neodos.gr',
        'account.live.com',
        'x.1521.aade.gr',
        'myaccount.fysikoaerioellados.gr',
        'www.egnatia.eu',
      ]) {
        for (final String path in <String>['/', '/login']) {
          final AnalysisResult r = analyze('https://$host$path');
          expect(rulesOf(r), isNot(contains(kExact)), reason: host);
          expect(r.riskLevel, isNot(none), reason: host);
        }
      }
    });
  });

  group('Recognition-only (R) tier', () {
    const Set<String> rHosts = <String>{
      'tbibank.bg',
      'tbibank.com',
      'www.bankofkarditsa.gr',
      'www.epirusbank.com',
      'www.courier.gr',
    };

    test('R hosts are recognized and contribute no comparison targets', () {
      final Set<String> targets = <String>{
        for (final RegistryEntry e in registry.entries)
          ...e.fullHostComparisonHosts,
      };
      expect(targets, hasLength(233));
      for (final String host in rHosts) {
        expect(targets, isNot(contains(host)), reason: host);
        expectOutcome(analyze('https://$host/login'), none, <String>{kExact});
      }
    });

    test('a look-alike of an R-only organization host gets no spoof-target '
        'evidence', () {
      for (final String url in <String>[
        'https://courier.gr.account-check.example/login',
        'https://courier-gr.example/login',
        'https://couxier.gr/login',
        'https://sigoura-check.www.courier.gr/',
      ]) {
        expectOutcome(
          analyze(url),
          caution,
          <String>{'URL_UNKNOWN_DOMAIN'},
          orgs: <String>{},
          reason: url,
        );
      }
    });

    test('E00506 keeps the ELTA Courier attribution at CAUTION', () {
      expectOutcome(
        analyze('https://elta-courier-gr.example/'),
        caution,
        <String>{'URL_BRAND_NAME_IN_UNLISTED_DOMAIN'},
        orgs: <String>{'ELTA Courier'},
      );
    });
  });

  group('Per bank (12 exact identities)', () {
    const String bankLookAlike = 'URL_BANK_LOOKALIKE_DOMAIN';
    const String corroborated = 'COMPOUND_CORROBORATED_LOOKALIKE_DOMAIN';
    const String subdomain = 'URL_MISLEADING_BRAND_SUBDOMAIN';
    // (id, attributed name, one-letter URL, one-letter rules, long-typo URL,
    //  long-typo qualifies, misleading-subdomain URL)
    const List<(String, String, String, Set<String>, String, bool, String)>
    banks = <(String, String, String, Set<String>, String, bool, String)>[
      (
        'alpha-bank',
        'Alpha Bank',
        'https://4lpha.gr/login',
        <String>{bankLookAlike, corroborated},
        'https://alxha.gr/',
        false,
        'https://alpha.gr.verify-account.example/',
      ),
      (
        'chaniabank',
        'Cooperative Bank of Chania',
        'https://ehaniabank.gr/login',
        <String>{bankLookAlike, corroborated},
        'https://cxanixbank.gr/',
        true,
        'https://chaniabank.gr.verify-account.example/',
      ),
      (
        'crediabank',
        'CrediaBank',
        'https://erediabank.com/login',
        <String>{bankLookAlike, corroborated},
        'https://cxedixbank.com/',
        true,
        'https://crediabank.com.verify-account.example/',
      ),
      (
        'eurobank',
        'Eurobank',
        'https://ourobank.gr/login',
        <String>{bankLookAlike, corroborated},
        'https://euroxank.gr/',
        true,
        'https://ebanking.eurobank.gr.verify-account.example/',
      ),
      (
        'national-bank-of-greece',
        'National Bank of Greece',
        'https://mbg.gr/login',
        <String>{bankLookAlike, corroborated},
        'https://nxg.gr/',
        false,
        'https://ebanking.nbg.gr.verify-account.example/',
      ),
      (
        'piraeus-bank',
        'Piraeus Bank',
        'https://plraeusbank.gr/login',
        <String>{bankLookAlike, corroborated},
        'https://pxraexsbank.gr/',
        true,
        'https://ebanking.piraeusbank.gr.verify-account.example/',
      ),
      (
        'revolut',
        'Revolut',
        'https://rovolut.com/login',
        <String>{bankLookAlike, corroborated},
        'https://revxlut.com/',
        false,
        'https://app.revolut.com.verify-account.example/',
      ),
      (
        'optima-bank',
        'Optima bank',
        // Qualifying similar character (digit zero for "o").
        'https://0ptimabank.gr/login',
        <String>{'URL_HOMOGLYPH_BRAND_SPOOF'},
        'https://oxtimxbank.gr/',
        true,
        'https://www.optimabank.gr.verify-account.example/',
      ),
      (
        'tbi-bank',
        'TBI Bank',
        'https://tdibank.gr/login',
        <String>{bankLookAlike, corroborated},
        // 7-character label: outside the long-bank typo branch.
        'https://tbixank.gr/',
        false,
        'https://tbibank.gr.verify-account.example/',
      ),
      (
        'bank-of-thessaly',
        'Cooperative Bank of Thessaly',
        'https://dankofthessaly.gr/login',
        <String>{bankLookAlike, corroborated},
        'https://bxnkoftxessaly.gr/',
        true,
        'https://www.bankofthessaly.gr.verify-account.example/',
      ),
      (
        'bank-of-karditsa',
        'Cooperative Bank of Karditsa',
        'https://dankofkarditsa.com.gr/login',
        <String>{bankLookAlike, corroborated},
        'https://bxnkofkxrditsa.com.gr/',
        true,
        'https://www.bankofkarditsa.com.gr.verify-account.example/',
      ),
      (
        'epirus-bank',
        'Epirus Bank',
        'https://opirusbank.com/login',
        <String>{bankLookAlike, corroborated},
        'https://exiruxbank.com/',
        true,
        'https://ebanking.epirusbank.com.verify-account.example/',
      ),
    ];

    test('the table covers exactly the 12 banking entries in order', () {
      expect(
        <String>[for (final b in banks) b.$1],
        <String>[
          for (final RegistryEntry e in registry.entries)
            if (e.category == 'banking') e.id,
        ],
      );
    });

    for (final (
          String id,
          String name,
          String oneLetter,
          Set<String> oneLetterRules,
          String longTypo,
          bool longQualifies,
          String misleading,
        )
        in banks) {
      test('$id: rule-specific positives name the bank', () {
        expectOutcome(analyze(oneLetter), high, oneLetterRules, orgs: {name});
        expectOutcome(
          analyze(misleading),
          high,
          <String>{subdomain},
          orgs: <String>{name},
        );
        final AnalysisResult typo = analyze(longTypo);
        if (longQualifies) {
          expectOutcome(typo, high, <String>{bankLookAlike}, orgs: {name});
        } else {
          // Excluded from the long-bank branch: no bank look-alike HIGH.
          expect(rulesOf(typo), isNot(contains(bankLookAlike)));
          expect(typo.riskLevel, caution);
        }
      });

      test('$id: token plus first exact destination is clean', () {
        final RegistryEntry e = registry.entries.singleWhere(
          (RegistryEntry x) => x.id == id,
        );
        final String first = e.impersonationTargetHosts.first;
        expect(e.protectedBrandTokens, isNotEmpty);
        for (final String token in e.protectedBrandTokens) {
          expectOutcome(
            analyze('$token: ενημέρωση λογαριασμού https://$first/'),
            none,
            <String>{kExact},
            orgs: <String>{name},
            reason: token,
          );
        }
      });
    }

    test('standalone and non-bank shorteners stay CAUTION', () {
      final List<String> shorteners =
          ((jsonDecode(File(kAssetPathRuleset).readAsStringSync())
                      as Map<String, Object?>)['urlShorteners']!
                  as List<Object?>)
              .cast<String>();
      expect(shorteners, hasLength(15));
      for (final String sh in shorteners) {
        for (final String text in <String>[
          'Ενημέρωση λογαριασμού https://$sh/3xYz9Q',
          'Το δέμα σας περιμένει https://$sh/3xYz9Q',
        ]) {
          final AnalysisResult r = analyze(text);
          expect(r.riskLevel, caution, reason: text);
          expect(rulesOf(r), contains('URL_SHORTENER_OPAQUE'), reason: text);
          expect(rulesOf(r), isNot(contains('COMPOUND_OBSCURED_DESTINATION')));
        }
      }
    });
  });

  group('OTP policy on newly exact destinations', () {
    const Map<String, String> destinations = <String, String>{
      'web.bankofkarditsa.gr': 'Cooperative Bank of Karditsa',
      'www.bankofkarditsa.com.gr': 'Cooperative Bank of Karditsa',
      'ebanking.epirusbank.com': 'Epirus Bank',
      'pay.tbibank.gr': 'TBI Bank',
      'ebanking.optimabank.gr': 'Optima bank',
      'www.e-thesbank.gr': 'Cooperative Bank of Thessaly',
      'login.live.com': 'Microsoft',
      'myegnatiapass.gr': 'Nea Egnatia Odos',
      'www.vodafonecu.gr': 'Vodafone Greece',
    };

    test('routine entry is CAUTION with the solicitation and no '
        'credential-harvesting compound (Greek and English)', () {
      destinations.forEach((String host, String org) {
        for (final String text in <String>[
          'Εισάγετε τον κωδικό OTP στο https://$host/',
          'Enter your OTP at https://$host/ to complete the payment.',
        ]) {
          expectOutcome(
            analyze(text),
            caution,
            <String>{kExact, kOtp},
            orgs: <String>{org},
            reason: text,
          );
        }
      });
    });

    test('explicit transmission is HIGH_RISK with credential harvesting', () {
      destinations.forEach((String host, String org) {
        expectOutcome(
          analyze('Στείλτε τον κωδικό OTP στο https://$host/'),
          high,
          <String>{kExact, kOtp, kHarvest},
          orgs: <String>{org},
          reason: host,
        );
      });
    });

    test('card data stays HIGH_RISK', () {
      destinations.forEach((String host, String org) {
        expectOutcome(
          analyze('Εισάγετε τα στοιχεία της κάρτας σας στο https://$host/'),
          high,
          <String>{kExact, kOtp, kHarvest},
          orgs: <String>{org},
          reason: host,
        );
      });
    });

    test('routine entry plus account-lock urgency stays HIGH_RISK', () {
      destinations.forEach((String host, String org) {
        expectOutcome(
          analyze(
            'Ο λογαριασμός σας θα μπλοκαριστεί! Εισάγετε τον κωδικό OTP '
            'στο https://$host/',
          ),
          high,
          <String>{kExact, kOtp, kHarvest, kUrgencyRule},
          orgs: <String>{org},
          reason: host,
        );
      });
    });
  });

  group('Banking exceptions (TBI, Karditsa, Epirus: claim-ineligible)', () {
    const Map<String, List<String>> names = <String, List<String>>{
      'tbi-bank': <String>['TBI Bank'],
      'bank-of-karditsa': <String>[
        'Cooperative Bank of Karditsa',
        'Τράπεζα Καρδίτσας',
      ],
      'epirus-bank': <String>['Epirus Bank', 'Τράπεζα Ηπείρου'],
    };
    const Map<String, List<String>> ownRegistrables = <String, List<String>>{
      'tbi-bank': <String>['tbibank.gr', 'tbibank.bg', 'tbibank.com'],
      'bank-of-karditsa': <String>['bankofkarditsa.com.gr'],
      'epirus-bank': <String>['epirusbank.com', 'boe.com.gr'],
    };

    test('the three entries are claim-ineligible', () {
      for (final String id in names.keys) {
        expect(
          registry.entries
              .singleWhere((RegistryEntry e) => e.id == id)
              .senderClaimEligible,
          isFalse,
          reason: id,
        );
      }
    });

    test('a named sender on each listed host and own registrable is not '
        'HIGH_RISK and creates no claim mismatch', () {
      names.forEach((String id, List<String> displayNames) {
        final RegistryEntry e = registry.entries.singleWhere(
          (RegistryEntry x) => x.id == id,
        );
        for (final String domain in <String>{
          ...e.exactHosts,
          ...ownRegistrables[id]!,
        }) {
          for (final String n in displayNames) {
            final AnalysisResult r = check('"$n" <info@$domain>');
            expect(r.riskLevel, isNot(high), reason: '$n $domain');
            expect(rulesOf(r), isNot(contains(kMismatch)), reason: domain);
          }
        }
      });
    });

    test('exact R hosts as sender domains are website-only CAUTION, even with '
        'qualifying urgency', () {
      for (final String domain in <String>['tbibank.bg', 'tbibank.com']) {
        expectOutcome(
          check('"TBI Bank" <info@$domain>'),
          caution,
          <String>{kForgery, kWebsiteOnly},
          orgs: <String>{'TBI Bank'},
        );
        expectOutcome(
          check('"TBI Bank" <info@$domain>', kQualifyingUrgency),
          caution,
          <String>{kForgery, kWebsiteOnly, kUrgencyRule, 'URL_UNKNOWN_DOMAIN'},
          orgs: <String>{'TBI Bank'},
        );
      }
    });

    test('non-exact own or alternate registrables: look-alike CAUTION, and '
        'HIGH_RISK through compound (b) with qualifying urgency', () {
      for (final (String sender, String org) in <(String, String)>[
        (
          '"Cooperative Bank of Karditsa" <info@bankofkarditsa.gr>',
          'Cooperative Bank of Karditsa',
        ),
        ('"TBI Bank" <info@mail.tbibank.bg>', 'TBI Bank'),
        ('"TBI Bank" <info@mail.tbibank.com>', 'TBI Bank'),
        ('"TBI Bank" <info@tbibank.ro>', 'TBI Bank'),
        ('"Epirus Bank" <info@epirusbank.gr>', 'Epirus Bank'),
      ]) {
        expectOutcome(
          check(sender),
          caution,
          <String>{kForgery, kLookalike},
          orgs: <String>{org},
          reason: sender,
        );
        expectOutcome(
          check(sender, kQualifyingUrgency),
          high,
          <String>{
            kForgery,
            kLookalike,
            kCompoundB,
            kUrgencyRule,
            'URL_UNKNOWN_DOMAIN',
          },
          orgs: <String>{org},
          reason: sender,
        );
      }
    });

    test('a strong typo sender keeps SENDER_LOOKALIKE HIGH_RISK', () {
      for (final (String sender, String org) in <(String, String)>[
        ('"TBI Bank" <info@tbibamk.gr>', 'TBI Bank'),
        (
          '"Cooperative Bank of Karditsa" <info@bankofkarditza.com.gr>',
          'Cooperative Bank of Karditsa',
        ),
        ('"Epirus Bank" <info@epirusbamk.com>', 'Epirus Bank'),
      ]) {
        expectOutcome(
          check(sender),
          high,
          <String>{kForgery, kLookalike},
          orgs: <String>{org},
          reason: sender,
        );
      }
    });

    test('token plus unlisted credential link, and token plus shortener plus '
        'account lock, stay HIGH_RISK', () {
      names.forEach((String id, List<String> displayNames) {
        for (final String n in displayNames) {
          expectOutcome(
            analyze(
              '$n: επιβεβαιώστε τα στοιχεία σας στο '
              'https://secure-update.example/login',
            ),
            high,
            <String>{
              'BRAND_IMPERSONATION_DOMAIN_MISMATCH',
              'URL_UNKNOWN_DOMAIN',
            },
            reason: n,
          );
          expectOutcome(
            analyze(
              '$n: ο λογαριασμός σας κλειδώθηκε. Επιβεβαιώστε εδώ '
              'https://bit.ly/3xYz9Q',
            ),
            high,
            <String>{
              'BRAND_IMPERSONATION_DOMAIN_MISMATCH',
              'COMPOUND_OBSCURED_DESTINATION',
              kUrgencyRule,
              'URL_SHORTENER_OPAQUE',
              'URL_SHORTENER_REDIRECT_UNAVAILABLE',
            },
            reason: n,
          );
        }
      });
    });

    test('documented trade-off: an unrelated named sender yields no claim '
        'mismatch', () {
      names.forEach((String id, List<String> displayNames) {
        for (final String n in displayNames) {
          for (final String domain in <String>['example.com', 'gmail.com']) {
            expectOutcome(
              check('"$n" <alerts@$domain>'),
              caution,
              <String>{kForgery, kUnlisted},
              orgs: <String>{},
              reason: '$n $domain',
            );
          }
        }
      });
    });
  });

  group('Claim-eligible new banks (Optima, Thessaly)', () {
    test('entries are claim-eligible', () {
      for (final String id in <String>['optima-bank', 'bank-of-thessaly']) {
        expect(
          registry.entries
              .singleWhere((RegistryEntry e) => e.id == id)
              .senderClaimEligible,
          isTrue,
        );
      }
    });

    test('named sender on own registrables is not HIGH_RISK', () {
      for (final String sender in <String>[
        '"Optima bank" <info@optimabank.gr>',
        '"Cooperative Bank of Thessaly" <info@bankofthessaly.gr>',
        '"Τράπεζα Θεσσαλίας" <info@bankofthessaly.gr>',
        '"Cooperative Bank of Thessaly" <info@e-thesbank.gr>',
        '"Τράπεζα Θεσσαλίας" <info@e-thesbank.gr>',
      ]) {
        final AnalysisResult r = check(sender);
        expect(r.riskLevel, caution, reason: sender);
        expect(rulesOf(r), isNot(contains(kMismatch)), reason: sender);
      }
    });

    test('documented-sender wording on bankofthessaly.gr', () {
      expectOutcome(
        check('"Cooperative Bank of Thessaly" <info@bankofthessaly.gr>'),
        caution,
        <String>{kDocumented, kForgery},
        orgs: <String>{'Cooperative Bank of Thessaly'},
      );
    });

    test('named sender on an unrelated domain yields a claim mismatch', () {
      for (final (String sender, String org) in <(String, String)>[
        (
          '"Τράπεζα Θεσσαλίας" <info@example.com>',
          'Cooperative Bank of Thessaly',
        ),
        (
          '"Cooperative Bank of Thessaly" <alerts@gmail.com>',
          'Cooperative Bank of Thessaly',
        ),
      ]) {
        expectOutcome(
          check(sender),
          caution,
          <String>{kMismatch, kForgery, kUnlisted},
          orgs: <String>{org},
          reason: sender,
        );
      }
    });

    test('named look-alike is HIGH_RISK', () {
      for (final (String sender, String org) in <(String, String)>[
        ('"Optima bank" <info@optimabamk.gr>', 'Optima bank'),
        ('"Optima bank" <info@optima-bank.gr>', 'Optima bank'),
        (
          '"Cooperative Bank of Thessaly" <info@bankofthesaly.gr>',
          'Cooperative Bank of Thessaly',
        ),
        (
          '"Cooperative Bank of Thessaly" <info@e-thesbamk.gr>',
          'Cooperative Bank of Thessaly',
        ),
      ]) {
        expectOutcome(
          check(sender),
          high,
          <String>{kMismatch, kForgery, kLookalike},
          orgs: <String>{org},
          reason: sender,
        );
      }
    });
  });

  group('Vodafone CU correction', () {
    test('/login is NO_INDICATORS_DETECTED with exact recognition', () {
      expectOutcome(
        analyze('https://www.vodafonecu.gr/login'),
        none,
        <String>{kExact},
        orgs: <String>{'Vodafone Greece'},
      );
    });

    test('userinfo spoof, literal IP and OTP transmission keep HIGH_RISK', () {
      expectOutcome(
        analyze(
          'https://www.vodafonecu.gr/login και '
          'https://www.vodafonecu.gr@login-check.example/',
        ),
        high,
        <String>{kExact, 'URL_UNKNOWN_DOMAIN', 'URL_USERINFO_SPOOF'},
      );
      expectOutcome(
        analyze('https://www.vodafonecu.gr/login https://192.0.2.44/login'),
        high,
        <String>{kExact, 'URL_IP_HOST_CREDENTIAL_LURE'},
      );
      expectOutcome(
        analyze('Στείλτε τον κωδικό OTP στο https://www.vodafonecu.gr/login'),
        high,
        <String>{kExact, kOtp, kHarvest},
      );
    });
  });

  group('Approved recognition and structural deltas', () {
    test('Nea Egnatia Odos hosts are exact; the former operator host and the '
        'held myAccount host are unrecognized', () {
      for (final String url in <String>[
        'https://www.neodos.gr/login',
        'https://neodos.gr/login',
        'https://myegnatiapass.gr/',
      ]) {
        expectOutcome(
          analyze(url),
          none,
          <String>{kExact},
          orgs: <String>{'Nea Egnatia Odos'},
          reason: url,
        );
      }
      for (final String url in <String>[
        'https://www.egnatia.eu/',
        'https://www.egnatia.eu/login',
        'https://myaccount.fysikoaerioellados.gr/',
        'https://myaccount.fysikoaerioellados.gr/login',
      ]) {
        expectOutcome(
          analyze(url),
          caution,
          <String>{'URL_UNKNOWN_DOMAIN'},
          orgs: <String>{},
          reason: url,
        );
      }
    });

    test('the 18 reviewed misleading-subdomain gains on inert hosts', () {
      for (final (String url, String org) in <(String, String)>[
        ('https://boe.com.gr.account-check.example/login', 'Epirus Bank'),
        ('https://boe-com-gr.example/login', 'Epirus Bank'),
        ('https://www.boe.com.gr.account-check.example/login', 'Epirus Bank'),
        ('https://www-boe-com-gr.example/login', 'Epirus Bank'),
        ('https://seajets.com.account-check.example/login', 'Seajets'),
        ('https://seajets-com.example/login', 'Seajets'),
        ('https://ferryhopper.com.account-check.example/login', 'Ferryhopper'),
        ('https://ferryhopper-com.example/login', 'Ferryhopper'),
        ('https://neodos.gr.account-check.example/login', 'Nea Egnatia Odos'),
        ('https://neodos-gr.example/login', 'Nea Egnatia Odos'),
        (
          'https://www.neodos.gr.account-check.example/login',
          'Nea Egnatia Odos',
        ),
        ('https://www-neodos-gr.example/login', 'Nea Egnatia Odos'),
        (
          'https://myegnatiapass.gr.account-check.example/login',
          'Nea Egnatia Odos',
        ),
        ('https://myegnatiapass-gr.example/login', 'Nea Egnatia Odos'),
        ('https://plaisio.gr.account-check.example/login', 'Plaisio'),
        ('https://plaisio-gr.example/login', 'Plaisio'),
        ('https://login.live.com.account-check.example/login', 'Microsoft'),
        ('https://login-live-com.example/login', 'Microsoft'),
      ]) {
        expectOutcome(
          analyze(url),
          high,
          <String>{'URL_MISLEADING_BRAND_SUBDOMAIN'},
          orgs: <String>{org},
          reason: url,
        );
      }
    });
  });

  group('Sender dataset scope', () {
    const Map<String, String> added = <String, String>{
      'aegeanair.com': 'AEGEAN',
      'aegeanmotorway.gr': 'Aegean Motorway',
      'aia.gr': 'Athens International Airport',
      'bankofthessaly.gr': 'Cooperative Bank of Thessaly',
      'e-food.gr': 'efood',
      'fysikoaerioellados.gr': 'Fysiko Aerio Hellenic Energy Company',
      'idika.gr': 'e-Government Center for Social Security (IDIKA)',
      'wolt.com': 'Wolt',
      'xe.gr': 'XE.gr',
    };

    test('the nine added domains are published_contact records', () {
      final SenderDomainDataset dataset = context.dataset!;
      for (final String domain in added.keys) {
        final SenderDomainRecord r = dataset.records.singleWhere(
          (SenderDomainRecord x) => x.domain == domain,
        );
        expect(r.evidence, 'published_contact', reason: domain);
      }
    });

    test('exact domain is documented with forgery disclosure and stays '
        'CAUTION; a child is undocumented', () {
      added.forEach((String domain, String org) {
        expectOutcome(
          check('info@$domain'),
          caution,
          <String>{kDocumented, kForgery},
          orgs: <String>{org},
          reason: domain,
        );
        expectOutcome(
          check('info@sub.$domain'),
          caution,
          <String>{kForgery, kUnlisted},
          orgs: <String>{},
          reason: domain,
        );
      });
    });
  });
}
