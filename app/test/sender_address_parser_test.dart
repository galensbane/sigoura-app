// AC-SND-01 (input contract) and AC-SND-02 (safe domain
// extraction). Synthetic and inert inputs only; nothing is resolved or
// contacted.
import 'package:flutter_test/flutter_test.dart';
import 'package:sigoura_app/core/sender/sender_address_parser.dart';
import 'package:sigoura_app/core/sender/sender_assessment.dart';
import 'package:sigoura_engine/sigoura_engine.dart';

import 'sender_test_support.dart';

void main() {
  late PublicSuffixList psl;

  setUpAll(() {
    psl = realPslAndRegistry().psl;
  });

  ParsedSender parse(String raw) => SenderAddressParser.parse(raw, psl: psl);

  group('AC-SND-01 input contract', () {
    test('empty and whitespace-only input equal no sender', () {
      for (final String raw in <String>['', ' ', '   ', '\t', ' \r\n ']) {
        final ParsedSender p = parse(raw);
        expect(p.status, SenderParseStatus.empty, reason: raw);
        expect(p.isPresent, isFalse);
        expect(p.syntheticUrl, isNull);
      }
    });

    test('every accepted form parses to exactly one domain', () {
      const Map<String, String> accepted = <String, String>{
        'user@eurobank.gr': 'eurobank.gr',
        '  user@eurobank.gr  ': 'eurobank.gr',
        '<user@eurobank.gr>': 'eurobank.gr',
        'Eurobank <user@eurobank.gr>': 'eurobank.gr',
        'Eurobank Support <first.last@mail.example>': 'mail.example',
        '"Eurobank, Support" <user@eurobank.gr>': 'eurobank.gr',
        '"Τράπεζα" <user@eurobank.gr>': 'eurobank.gr',
        "o'brien+tag@example.com": 'example.com',
        'USER@EuroBank.GR': 'EuroBank.GR',
      };
      accepted.forEach((String raw, String domain) {
        final ParsedSender p = parse(raw);
        expect(p.status, SenderParseStatus.valid, reason: raw);
        expect(p.domain, domain, reason: raw);
        expect(
          p.syntheticUrl,
          '$kSenderSyntheticUrlPrefix$domain$kSenderSyntheticUrlSuffix',
        );
      });
    });

    test('every unsupported form is rejected without a URL', () {
      const List<String> unsupported = <String>[
        'user',
        '@eurobank.gr',
        'user@',
        'a@b@eurobank.gr',
        'mailto:user@eurobank.gr',
        '=?utf-8?b?RXVyb2Jhbms=?= <user@eurobank.gr>',
        'user@eurobank.gr, other@nbg.gr',
        'user@eurobank.gr; other@nbg.gr',
        'user@eurobank.gr (comment)',
        'Eurobank <user@eurobank.gr> trailing',
        'Eu<ro <user@eurobank.gr>',
        '"Eu\\"ro" <user@eurobank.gr>',
        'user name@eurobank.gr',
        '.user@eurobank.gr',
        'user.@eurobank.gr',
        'us..er@eurobank.gr',
        'χρήστης@eurobank.gr',
        'user@eurobank',
        'user@gr',
        'user@-eurobank.gr',
        'user@eurobank-.gr',
        'user@eurobank..gr',
        'user@.eurobank.gr',
        'user@eurobank.gr.',
        'user@1.2.3.4',
        'user@[1.2.3.4]',
        'user@eurobank.123',
        'user@gov.gr',
        'user@co.uk',
        'line\nbreak@eurobank.gr',
        'tab\t@eurobank.gr',
        'Name\u0007 <user@eurobank.gr>',
      ];
      for (final String raw in unsupported) {
        final ParsedSender p = parse(raw);
        expect(
          p.status,
          SenderParseStatus.unsupported,
          reason: 'expected unsupported: ${raw.codeUnits}',
        );
        expect(p.isPresent, isTrue);
        expect(p.isValid, isFalse);
        expect(p.syntheticUrl, isNull);
        expect(p.domain, isNull);
      }
    });

    test('values at each limit are accepted and above it are over-limit', () {
      // Field: 512 UTF-16 code units.
      const String address = '<a@eurobank.gr>';
      String field(int total) {
        final int nameLength = total - address.length - 3; // quotes + space
        return '"${'N' * nameLength}" $address';
      }

      expect(field(512).length, 512);
      expect(parse(field(512)).status, SenderParseStatus.valid);
      expect(field(513).length, 513);
      expect(parse(field(513)).status, SenderParseStatus.overLimit);

      // Local part: 64.
      expect(parse('${'a' * 64}@eurobank.gr').status, SenderParseStatus.valid);
      expect(
        parse('${'a' * 65}@eurobank.gr').status,
        SenderParseStatus.overLimit,
      );

      // Label: 63.
      expect(parse('a@${'b' * 63}.gr').status, SenderParseStatus.valid);
      expect(parse('a@${'b' * 64}.gr').status, SenderParseStatus.overLimit);

      // Domain: 253.
      final String domain253 =
          '${'a' * 63}.${'b' * 63}.${'c' * 63}.${'d' * 58}.gr';
      expect(domain253.length, 253);
      expect(parse('a@$domain253').status, SenderParseStatus.valid);
      final String domain254 =
          '${'a' * 63}.${'b' * 63}.${'c' * 63}.${'d' * 59}.gr';
      expect(domain254.length, 254);
      expect(parse('a@$domain254').status, SenderParseStatus.overLimit);

      for (final ParsedSender p in <ParsedSender>[
        parse(field(513)),
        parse('${'a' * 65}@eurobank.gr'),
        parse('a@$domain254'),
      ]) {
        expect(p.syntheticUrl, isNull, reason: 'no silent truncation');
        expect(p.domain, isNull);
      }
    });
  });

  group('AC-SND-02 safe domain extraction', () {
    test('ASCII delimiters, ports, userinfo and fragments are rejected', () {
      const List<String> domains = <String>[
        'eurobank.gr/x',
        'eurobank.gr\\x',
        'eurobank.gr?x',
        'eurobank.gr#x',
        'eu%72obank.gr',
        'eurobank.gr:443',
        'eurobank.gr:',
        '[eurobank.gr]',
        'euro bank.gr',
        'eurobank.gr\u0000',
        'eurobank.gr\u007f',
        'evil.example#@eurobank.gr',
        'evil.example/@eurobank.gr',
        'eurobank.gr_',
        'euro_bank.gr',
        'eurobank.gr*',
      ];
      for (final String domain in domains) {
        expect(
          parse('a@$domain').isValid,
          isFalse,
          reason: 'must reject ${domain.codeUnits}',
        );
        expect(
          SenderAddressParser.isValidDomainForTesting(domain, psl: psl),
          isFalse,
          reason: 'domain check must reject ${domain.codeUnits}',
        );
      }
      // userinfo in the address form is a second "@".
      expect(parse('a@user:pass@eurobank.gr').isValid, isFalse);
    });

    test('compatibility look-alikes and normalization-to-delimiter forms '
        'are rejected', () {
      const List<String> lookalikes = <String>[
        '／', // ／
        '＠', // ＠
        '：', // ：
        '？', // ？
        '＃', // ＃
        '％', // ％
        '﹫', // ﹫ (NFKC "@")
        '⒈', // ⒈ (NFKC "1.")
        '℀', // ℀ (NFKC "a/c")
        '∕', // ∕
        '⁄', // ⁄
        '﹟', // ﹟
        '\u00A0', // no-break space
        '\u3000', // ideographic space
      ];
      for (final String c in lookalikes) {
        final String domain = 'eurobank${c}gr.example';
        expect(
          parse('a@$domain').isValid,
          isFalse,
          reason: 'must reject U+${c.codeUnitAt(0).toRadixString(16)}',
        );
      }
    });

    test('IDN, Unicode dots and inner invisible characters produce exactly '
        'one fixed-shape URL candidate', () {
      const List<String> domains = <String>[
        'ευρωτράπεζα.gr',
        'gοv.gr', // Greek omicron: mixed script, left to the engine.
        'eurobank。gr',
        'eurobank.gr。evil.example',
        'eurob\u200Bank.gr',
        'eurob\u202Eank.gr',
      ];
      for (final String domain in domains) {
        final ParsedSender p = parse('a@$domain');
        expect(p.status, SenderParseStatus.valid, reason: domain);
        final String url = p.syntheticUrl!;
        expect(url, 'https://$domain/');
        final List<RawUrlSpan> spans = UrlAnalyzer.extractUrls(
          url,
          maxUrls: 4,
        ).spans;
        expect(spans, hasLength(1), reason: domain);
        expect(spans.single.start, 0);
        expect(spans.single.end, url.length);
        expect(spans.single.rawToken, url);
      }
    });

    test('invisible characters at an edge or in the display name are '
        'rejected', () {
      for (final String raw in <String>[
        '\u200Ba@eurobank.gr',
        'a@eurobank.gr\u200B',
        'a@eurobank.gr\uFEFF',
        '\u202Ea@eurobank.gr',
        'Euro\u200Bbank <a@eurobank.gr>',
        '"Euro\u202Ebank" <a@eurobank.gr>',
      ]) {
        expect(parse(raw).isValid, isFalse, reason: raw.codeUnits.join(','));
      }
    });

    test('SND-02 unsupported hosts are rejected before URL construction', () {
      final String overflowingIdnLabel = 'ά' * 60; // 60 units, A-label > 63.
      for (final String domain in <String>[
        'gov。gr', // Unicode-dot spelling of a public suffix.
        'gov．gr',
        'com｡gr',
        '0x7f.0x1', // Hexadecimal IPv4 forms.
        '0x7f.0.0.0x1',
        'host.0X1',
        'host.0x',
        '127.1',
        'xn--a.example', // Malformed IDNA A-label.
        'xn--.example',
        '$overflowingIdnLabel.example',
        'a.\u200B.example', // Label made only of an invisible character.
      ]) {
        final ParsedSender p = parse('a@$domain');
        expect(p.isValid, isFalse, reason: domain);
        expect(p.syntheticUrl, isNull, reason: domain);
        expect(p.status, SenderParseStatus.unsupported, reason: domain);
      }
    });

    test('SND-02 supported spoofing spellings still reach the engine with '
        'their original spelling', () {
      for (final String domain in <String>[
        'eurob\u200Bank.gr', // Interior zero-width.
        'eurob\u202Eank.gr', // Interior bidi override.
        'eurobank。gr',
        'ευρωτράπεζα.gr',
        'еurobank.gr', // Cyrillic е: mixed script, left to the engine.
      ]) {
        final ParsedSender p = parse('a@$domain');
        expect(p.isValid, isTrue, reason: domain);
        expect(p.syntheticUrl, 'https://$domain/', reason: domain);
      }
    });

    test('SND-04 canonical registrable domain for ownership comparison', () {
      expect(parse('a@eurobank.gr').registrableDomain, 'eurobank.gr');
      expect(parse('a@Mail.EuroBank.GR').registrableDomain, 'eurobank.gr');
      expect(
        parse('a@ειδοποιήσεις.eurobank.gr').registrableDomain,
        'eurobank.gr',
      );
      expect(parse('a@mail。eurobank.gr').registrableDomain, 'eurobank.gr');
      // Hidden characters are never treated as an organization's own domain.
      expect(parse('a@eurob\u200Bank.gr').registrableDomain, isNull);
      // A homoglyph spelling canonicalizes to a different registrable domain.
      expect(parse('a@еurobank.gr').registrableDomain, isNot('eurobank.gr'));
    });

    test('a valid domain is verified as a single candidate before use', () {
      expect(
        SenderAddressParser.buildVerifiedSyntheticUrl('eurobank.gr'),
        'https://eurobank.gr/',
      );
      // Defence in depth: anything that would split into more than one
      // candidate or extend past the fixed suffix is refused.
      expect(
        SenderAddressParser.buildVerifiedSyntheticUrl('a.gr/ https://b.gr'),
        isNull,
      );
      expect(SenderAddressParser.buildVerifiedSyntheticUrl(''), isNull);
    });

    test(
      'disallowed senders start no sender engine run (fake service)',
      () async {
        final RecordingAnalysisService service = RecordingAnalysisService(
          (_) async =>
              syntheticResult(riskLevel: RiskLevel.noIndicatorsDetected),
        );
        for (final String raw in <String>[
          'a@eurobank.gr/x',
          'a@eurobank／gr',
          'a@eurobank.gr:443',
          'not-an-address',
          '${'a' * 65}@eurobank.gr',
          'a@${'b' * 64}.example',
          'a@gov。gr',
          'a@0x7f.0x1',
          'a@xn--a.example',
        ]) {
          service.requests.clear();
          final CheckOutcome outcome = await runCheck(
            service: service,
            session: readyFakeSession(),
            message: '',
            sender: raw,
            cancellationToken: AnalysisCancellationToken(),
            referenceTimeUtc: kSenderTestReferenceUtc,
          );
          expect(service.requests, isEmpty, reason: raw);
          expect(outcome.result.riskLevel, RiskLevel.caution);
          expect(ruleIdsOf(outcome.result), contains('SENDER_UNREADABLE'));
          expect(outcome.composition.isSenderOnly, isTrue);
          // SND-05: only over-limit input is disclosed as incomplete.
          final bool overLimit =
              SenderAddressParser.parse(raw, psl: psl).status ==
              SenderParseStatus.overLimit;
          expect(outcome.composition.senderIncomplete, overLimit, reason: raw);
          expect(outcome.result.isPartialAnalysis, overLimit, reason: raw);
          expect(
            ruleIdsOf(outcome.result).contains('SENDER_CHECK_INCOMPLETE'),
            overLimit,
            reason: raw,
          );

          // With a message, only the message run starts.
          service.requests.clear();
          await runCheck(
            service: service,
            session: readyFakeSession(),
            message: 'Synthetic test message',
            sender: raw,
            cancellationToken: AnalysisCancellationToken(),
            referenceTimeUtc: kSenderTestReferenceUtc,
          );
          expect(service.requests, hasLength(1));
          expect(service.requests.single.rawText, 'Synthetic test message');
          expect(service.requests.single.source, 'manual');
        }
      },
    );
  });
}
