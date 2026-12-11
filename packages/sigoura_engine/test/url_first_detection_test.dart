import 'dart:io';

import 'package:sigoura_engine/sigoura_engine.dart';
import 'package:test/test.dart';

/// Permanent regression suite for the approved URL-first detection
/// maintenance checkpoint.
///
/// Every case runs through the production [BoundedEngineRunner] with the
/// production Greek registry. All destinations are inert, synthetic policy
/// examples, never claims about real ownership, and are never visited.
void main() {
  const RiskLevel none = RiskLevel.noIndicatorsDetected;
  const RiskLevel caution = RiskLevel.caution;
  const RiskLevel high = RiskLevel.highRisk;

  const String homoglyph = 'URL_HOMOGLYPH_BRAND_SPOOF';
  const String subdomain = 'URL_MISLEADING_BRAND_SUBDOMAIN';
  const String bankLookAlike = 'URL_BANK_LOOKALIKE_DOMAIN';
  const String brandTerm = 'URL_BRAND_NAME_WITH_SENSITIVE_TERM';
  const String brandName = 'URL_BRAND_NAME_IN_UNLISTED_DOMAIN';
  const String lookAlike = 'URL_LOOKALIKE_DOMAIN_SIMILARITY';
  const String corroborated = 'COMPOUND_CORROBORATED_LOOKALIKE_DOMAIN';
  const String mismatch = 'BRAND_IMPERSONATION_DOMAIN_MISMATCH';
  const String unknown = 'URL_UNKNOWN_DOMAIN';
  const String shortener = 'URL_SHORTENER_OPAQUE';
  const String obscured = 'COMPOUND_OBSCURED_DESTINATION';
  const String official = 'REGISTRY_EXACT_HOST_MATCH';
  const String urgency = 'SE_MANIPULATIVE_URGENCY';
  const String payment = 'SE_SUSPICIOUS_PAYMENT_DEMAND';
  const String remote = 'SE_REMOTE_ACCESS_LURE';

  late BoundedEngineRunner runner;

  setUpAll(() {
    final String registryJson = File(
      '../../app/assets/engine/gr_trusted_domains.v1.json',
    ).readAsStringSync();
    runner = BoundedEngineRunner(
      bundle: EngineAssetBundle(
        pslData: File('data/psl/public_suffix_list.dat').readAsStringSync(),
        confusablesTsv: File(
          'data/unicode/confusables_latin_greek_cyrillic.tsv',
        ).readAsStringSync(),
        rulesetJson: File('data/rules/ruleset.v1.json').readAsStringSync(),
        registryJson: registryJson,
      ),
      expectedDigests: ExpectedAssetDigests.bundledWithRegistry(
        registrySha256: sha256HexUtf8(registryJson),
      ),
      budgets: const ExecutionBudgets(timeout: Duration(seconds: 3)),
    );
  });

  Future<AnalysisResult> run(String text) => runner.analyzeBounded(
    AnalysisRequest(
      rawText: text,
      referenceTimeUtc: DateTime.utc(2026, 11, 30),
    ),
  );

  Set<String> ids(AnalysisResult r) => <EvidenceItem>[
    ...r.observedEvidence,
    ...r.heuristicInferences,
  ].map((EvidenceItem e) => e.ruleId).toSet();

  /// Asserts the classification and the exact set of rule identifiers.
  void cases(List<(String, RiskLevel, Set<String>)> table) {
    for (final (String text, RiskLevel level, Set<String> rules) in table) {
      test(text.replaceAll('\n', r'\n'), () async {
        final AnalysisResult r = await run(text);
        expect(r.hadInternalError, isFalse);
        expect(r.timedOut, isFalse);
        expect(ids(r), equals(rules));
        expect(r.riskLevel, equals(level));
      });
    }
  }

  group('Mandatory HIGH_RISK examples', () {
    cases(const <(String, RiskLevel, Set<String>)>[
      ('nbj.gr', high, <String>{bankLookAlike}),
      ('eur0bank.gr', high, <String>{homoglyph}),
      ('www.eur0bank.gr', high, <String>{homoglyph}),
      ('eurobank-secure.com', high, <String>{brandTerm}),
      ('eurobank.secure-login.example', high, <String>{brandTerm}),
      ('nbg.gr.login.example', high, <String>{subdomain}),
      ('paypa1.com', high, <String>{homoglyph}),
      ('https://nbj.gr/info', high, <String>{bankLookAlike}),
      ('https://eurobank-secure.com/x', high, <String>{brandTerm}),
    ]);
  });

  group('Generalized bank and brand impersonation', () {
    cases(const <(String, RiskLevel, Set<String>)>[
      ('https://www.nbq.gr', high, <String>{bankLookAlike}),
      ('https://piraeusbamk.gr', high, <String>{bankLookAlike}),
      ('https://login.eur0bank.gr', high, <String>{homoglyph}),
      ('https://eur0bank.com', high, <String>{homoglyph}),
      ('https://eur0bank-secure.com', high, <String>{brandTerm}),
      ('https://nbg-login.example', high, <String>{brandTerm}),
      ('https://eurobanklogin.example', high, <String>{brandTerm}),
      // A standalone name never hides a stronger joined match elsewhere.
      ('https://eurobank.eurobanklogin.example', high, <String>{brandTerm}),
      ('https://eurobanklogin.eurobank.example', high, <String>{brandTerm}),
      ('https://nbg.loginnbg.example', high, <String>{brandTerm}),
      ('https://eurobank.neurobanking.example', caution, <String>{brandName}),
      ('https://piraeus-bank-verify.example', high, <String>{brandTerm}),
      ('https://vodafone-payment.example', high, <String>{brandTerm}),
      ('https://speedex-parcel.example', high, <String>{brandTerm}),
      ('https://rnyaade.gov.gr', high, <String>{homoglyph}),
      // Brand name without a sensitive term: explained, context decides.
      ('https://eurobank-news.example', caution, <String>{brandName}),
      ('https://eurobank.portal.example', caution, <String>{brandName}),
      (
        'https://eurobank-online.example/login',
        high,
        <String>{brandName, corroborated},
      ),
      // Short non-bank names never escalate on the domain alone.
      ('https://elta-parcel.example', caution, <String>{brandName}),
      (
        'ΕΛΤΑ: Πληρώστε τέλος εκτελωνισμού https://elta-parcel.example',
        high,
        <String>{
          brandName,
          corroborated,
          payment,
          mismatch,
          'COMPOUND_SUSPICIOUS_PAYMENT_SCAM',
        },
      ),
    ]);
  });

  group('Homoglyph consistency with and without www', () {
    cases(const <(String, RiskLevel, Set<String>)>[
      ('https://оаѕа.gr', high, <String>{homoglyph}),
      (
        'https://www.оаѕа.gr',
        high,
        <String>{'URL_HOMOGLYPH_MIXED_SCRIPT', homoglyph},
      ),
      (
        'https://eurοbank.gr',
        high,
        <String>{'URL_HOMOGLYPH_MIXED_SCRIPT', homoglyph},
      ),
    ]);

    test('a comparison target never becomes a recognized host', () async {
      // `www.bankofgreece.gr` is listed; its bare domain is not.
      final AnalysisResult r = await run('https://bankofgreece.gr');
      expect(ids(r), equals(<String>{unknown}));
      expect(r.riskLevel, equals(caution));
    });
  });

  group('Label and token boundaries', () {
    cases(const <(String, RiskLevel, Set<String>)>[
      ('https://bionova-gr.com', caution, <String>{unknown}),
      ('https://supernova-gr.example', caution, <String>{unknown}),
      ('https://nova-gr.example', high, <String>{subdomain}),
      ('https://gov-gr.example', high, <String>{subdomain}),
      ('https://mygov-gr.example', high, <String>{subdomain}),
      ('https://eurobank-gr.session.example', high, <String>{subdomain}),
      // Embedded inside an unrelated word, or generic host labels.
      ('https://neurobanking.example', caution, <String>{unknown}),
      ('https://startups-login.example', caution, <String>{unknown}),
      ('https://wallet.com', caution, <String>{unknown}),
      ('https://express-login.example', caution, <String>{unknown}),
    ]);
  });

  group('Unrelated, ambiguous and short-name controls', () {
    cases(const <(String, RiskLevel, Set<String>)>[
      ('https://nba.gr', caution, <String>{unknown}),
      ('https://nbc.gr', caution, <String>{unknown}),
      ('https://abg.gr', caution, <String>{unknown}),
      ('https://nbj.com', caution, <String>{unknown}),
      ('https://nbgx.gr', caution, <String>{unknown}),
      ('https://dej.gr', caution, <String>{unknown}),
      ('https://e1ta.com', caution, <String>{unknown}),
      ('https://aloha.gr', caution, <String>{lookAlike}),
      ('https://eurobank.com', caution, <String>{lookAlike}),
      ('https://alpha-login.example', caution, <String>{brandName}),
      ('https://nova-design.example', caution, <String>{unknown}),
      ('https://myshop-patra.gr', caution, <String>{unknown}),
    ]);
  });

  group('Official exact hosts', () {
    cases(const <(String, RiskLevel, Set<String>)>[
      ('https://www.nbg.gr', none, <String>{official}),
      ('https://nbg.gr', none, <String>{official}),
      ('https://eurobank.gr', none, <String>{official}),
      ('https://ebanking.eurobank.gr/login', none, <String>{official}),
      ('https://www.paypal.com', none, <String>{official}),
      (
        'Eurobank: κάντε είσοδο στο https://eurobank.gr/login',
        none,
        <String>{official},
      ),
      (
        'Eurobank: Δείτε τις νέες ώρες λειτουργίας στο https://www.eurobank.gr/el',
        none,
        <String>{official},
      ),
      // No automatic trust or weakened mismatch for unlisted subdomains.
      ('https://promo.eurobank.gr', caution, <String>{unknown}),
      (
        'Εθνική Τράπεζα: https://sample.nbg.gr/login',
        high,
        <String>{unknown, mismatch},
      ),
      (
        'https://www.eurobank.gr https://eur0bank.gr',
        high,
        <String>{official, homoglyph},
      ),
    ]);
  });

  group('Unknown and obscured destinations', () {
    cases(const <(String, RiskLevel, Set<String>)>[
      ('https://zz7.example/Ab3', caution, <String>{unknown}),
      ('https://bit.ly/3abc', caution, <String>{shortener}),
      ('https://tinyurl.com/abc', caution, <String>{shortener}),
      (
        'Eurobank: Δείτε τα νέα μας https://bit.ly/3abc',
        high,
        <String>{shortener, obscured},
      ),
      (
        'Τελευταία προειδοποίηση https://bit.ly/3abc',
        high,
        <String>{shortener, urgency, obscured},
      ),
      (
        'Eurobank: Η κάρτα σας θα απενεργοποιηθεί. Επιβεβαιώστε https://bit.ly/3abc',
        high,
        <String>{shortener, urgency, mismatch, obscured},
      ),
      (
        'Eurobank: Η κάρτα σας θα απενεργοποιηθεί. Επιβεβαιώστε https://zz7.example/Ab3',
        high,
        <String>{unknown, urgency, mismatch},
      ),
      (
        'Eurobank: Πληκτρολογήστε τον κωδικό https://bit.ly/3abc',
        high,
        <String>{
          shortener,
          mismatch,
          obscured,
          'SE_OTP_OR_CREDENTIAL_SOLICITATION',
          'COMPOUND_CREDENTIAL_HARVESTING',
        },
      ),
      (
        'Eurobank: O logariasmos sas tha mplokaristei https://bit.ly/3abc',
        high,
        <String>{shortener, urgency, mismatch, obscured},
      ),
      (
        'Eurobank: your account will be suspended https://tinyurl.com/abc',
        high,
        <String>{shortener, urgency, mismatch, obscured},
      ),
    ]);
  });

  group('Approved shortener policy', () {
    cases(const <(String, RiskLevel, Set<String>)>[
      ('bit.ly/3abc', caution, <String>{shortener}),
      ('https://bit.ly/login', caution, <String>{shortener}),
      ('Eurobank https://bit.ly/3abc', high, <String>{shortener, obscured}),
      (
        'National Bank of Greece https://tinyurl.com/abc',
        high,
        <String>{shortener, obscured},
      ),
      (
        'Εθνική Τράπεζα: Δείτε τις νέες ώρες λειτουργίας https://tinyurl.com/abc',
        high,
        <String>{shortener, obscured},
      ),
      (
        'Final warning https://bit.ly/3abc',
        high,
        <String>{shortener, urgency, obscured},
      ),
      (
        'Teleftaia proeidopoiisi gia to dema sas https://bit.ly/3abc',
        high,
        <String>{shortener, urgency, obscured},
      ),
      (
        'Your account will be suspended https://bit.ly/3abc',
        high,
        <String>{shortener, urgency, obscured},
      ),
      (
        'ΕΛΤΑ: Πληρώστε τέλος εκτελωνισμού https://bit.ly/3abc',
        high,
        <String>{
          shortener,
          payment,
          mismatch,
          'COMPOUND_SUSPICIOUS_PAYMENT_SCAM',
        },
      ),
      // Neither a non-bank name nor an unshortened link triggers the policy.
      (
        'ΕΛΤΑ: Δείτε το δέμα σας https://bit.ly/3abc',
        caution,
        <String>{shortener},
      ),
      (
        'Vodafone: Δείτε τα νέα μας https://bit.ly/3abc',
        caution,
        <String>{shortener},
      ),
      (
        'Final warning https://zz7.example/Ab3',
        caution,
        <String>{unknown, urgency},
      ),
      (
        'Eurobank: Δείτε τα νέα μας https://www.eurobank.gr/el',
        none,
        <String>{official},
      ),
      (
        'Never act immediately https://bit.ly/3abc',
        caution,
        <String>{shortener},
      ),
    ]);

    List<RegistryEntry> banksOf(String registryJson) =>
        TrustedDomainRegistry.fromJsonString(
          registryJson,
          psl: PublicSuffixList.parse(
            File('data/psl/public_suffix_list.dat').readAsStringSync(),
          ),
        ).entries.where((RegistryEntry e) => e.category == 'banking').toList();

    test('historical A+B registry 1.2.0 lists seven banks', () {
      // Historical bytes extracted from 1daa46e, pinned before use.
      final String abRegistryJson = File(
        'test/fixtures/registry_policy/ab_production_registry.v1_2_0.json',
      ).readAsStringSync();
      expect(
        sha256HexUtf8(abRegistryJson),
        '773572f34c8557f1a5b43f9070d60318d3f7e33c65a83f5e5b54f3323d5ca29e',
      );
      expect(banksOf(abRegistryJson), hasLength(7));
    });

    test('every listed banking identity and shortener is covered', () async {
      final String registryJson = File(
        '../../app/assets/engine/gr_trusted_domains.v1.json',
      ).readAsStringSync();
      final List<RegistryEntry> banks = banksOf(registryJson);
      expect(banks.map((RegistryEntry e) => e.id).toList(), <String>[
        'alpha-bank',
        'chaniabank',
        'crediabank',
        'eurobank',
        'national-bank-of-greece',
        'piraeus-bank',
        'revolut',
        'optima-bank',
        'tbi-bank',
        'bank-of-thessaly',
        'bank-of-karditsa',
        'epirus-bank',
      ]);
      final DetectionRuleset ruleset = DetectionRuleset.fromJsonString(
        File('data/rules/ruleset.v1.json').readAsStringSync(),
      );
      expect(ruleset.urlShorteners, isNotEmpty);
      int pairs = 0;
      for (final RegistryEntry bank in banks) {
        expect(bank.protectedBrandTokens, isNotEmpty, reason: bank.id);
        for (final String name in bank.protectedBrandTokens) {
          for (final String host in ruleset.urlShorteners) {
            final AnalysisResult r = await run('$name https://$host/3abc');
            expect(ids(r), contains(obscured), reason: '$name $host');
            expect(r.riskLevel, equals(high), reason: '$name $host');
            pairs++;
          }
        }
      }
      expect(pairs, 270);
      for (final String host in ruleset.urlShorteners) {
        expect(
          (await run('https://$host/a1')).riskLevel,
          equals(caution),
          reason: host,
        );
        expect(
          (await run('Eurobank https://$host/a1')).riskLevel,
          equals(high),
          reason: host,
        );
      }
    });
  });

  group('F-01 whole-word correction in URL-bearing messages', () {
    cases(const <(String, RiskLevel, Set<String>)>[
      (
        'Eurobank: Από αυτή τη στιγμή θα απενεργοποιηθεί η κάρτα σας. https://zz7.example/Ab3',
        high,
        <String>{unknown, urgency, mismatch},
      ),
      (
        'ΕΛΤΑ: Από αυτή τη στιγμή τέλος εκτελωνισμού https://zz7.example/Ab3',
        high,
        <String>{
          unknown,
          payment,
          mismatch,
          'COMPOUND_SUSPICIOUS_PAYMENT_SCAM',
        },
      ),
      (
        'Apo ton admin tha apenergopoiithei i karta sas https://zz7.example/Ab3',
        caution,
        <String>{unknown, urgency},
      ),
      (
        'For admin install AnyDesk https://zz7.example/Ab3',
        caution,
        <String>{unknown, remote},
      ),
      (
        'Από αυτή τη στιγμή θα απενεργοποιηθεί η κάρτα σας. https://www.eurobank.gr/el',
        caution,
        <String>{official, urgency},
      ),
      // The 24-unit window may begin inside a word; that is not a whole word.
      (
        'Με τη γνώμη δεκαεννέα γραμματίων αγοράστε δωροκάρτα https://zz7.example/a',
        high,
        <String>{unknown, payment, 'COMPOUND_SUSPICIOUS_PAYMENT_SCAM'},
      ),
      // Preserved protective negation.
      (
        'Μην αγοράστε δωροκάρτα https://zz7.example/Ab3',
        caution,
        <String>{unknown},
      ),
      (
        'Never install AnyDesk https://zz7.example/Ab3',
        caution,
        <String>{unknown},
      ),
      (
        "Don't buy gift cards https://zz7.example/Ab3",
        caution,
        <String>{unknown},
      ),
    ]);
  });

  group('Zero-content evidence and preserved HIGH_RISK', () {
    test('only registry-owned parameters reach the result', () async {
      for (final String host in <String>[
        'zqxcanary.eurobank-secure.com',
        'eurobank-zqxcanary.example',
        'zqxcanary.nbj.gr',
        'zqxcanary.eur0bank.gr',
      ]) {
        final AnalysisResult r = await run('https://$host/zqxcanary');
        final String wire = r.toWireMap().toString();
        expect(wire, isNot(contains('zqxcanary')), reason: host);
        expect(wire, isNot(contains('eur0bank')), reason: host);
        expect(wire, isNot(contains('nbj')), reason: host);
        for (final EvidenceItem e in <EvidenceItem>[
          ...r.observedEvidence,
          ...r.heuristicInferences,
        ]) {
          expect(
            e.params.keys.toSet().difference(<String>{'organization'}),
            isEmpty,
            reason: host,
          );
        }
      }
    });

    test('domain HIGH_RISK survives truncated analysis', () async {
      final AnalysisResult r = await run(
        'https://nbj.gr ${'your bank ' * 2000}',
      );
      expect(r.isPartialAnalysis, isTrue);
      expect(ids(r), contains(bankLookAlike));
      expect(r.riskLevel, equals(high));
    });

    test('repeated analysis is deterministic', () async {
      const String text = 'https://eurobank-secure.com https://nbj.gr';
      expect(
        (await run(text)).toWireMap(),
        equals((await run(text)).toWireMap()),
      );
    });
  });
}
