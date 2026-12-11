import 'dart:convert';
import 'dart:io';

import 'package:sigoura_engine/sigoura_engine.dart';
import 'package:test/test.dart';

void main() {
  group('Official Public Suffix List conformance (test_psl.txt)', () {
    late PublicSuffixList psl;

    setUpAll(() {
      final String rawPsl = File(
        'data/psl/public_suffix_list.dat',
      ).readAsStringSync();
      psl = PublicSuffixList.parse(rawPsl);
    });

    test('loads full official PSL snapshot cleanly', () {
      expect(psl.ruleCount, greaterThan(8000));
    });

    test('passes official publicsuffix.org checkPublicSuffix test vectors', () {
      final List<String> lines = File(
        'test/conformance/vectors/test_psl.txt',
      ).readAsLinesSync();
      final RegExp callRegex = RegExp(
        r"^checkPublicSuffix\((null|'[^']*'),\s*(null|'[^']*')\);$",
      );

      int executed = 0;
      for (final String rawLine in lines) {
        final String line = rawLine.trim();
        if (line.isEmpty || line.startsWith('//')) {
          continue;
        }
        final RegExpMatch? match = callRegex.firstMatch(line);
        if (match == null) {
          continue;
        }

        final String? input = _unquote(match.group(1)!);
        final String? expected = _unquote(match.group(2)!);

        final String? actual = input == null
            ? null
            : psl.parseHost(input)?.registrableDomain;

        expect(
          actual,
          equals(expected),
          reason:
              'PSL mismatch for input=$input (expected=$expected, got=$actual)',
        );
        executed++;
      }

      expect(
        executed,
        greaterThanOrEqualTo(75),
        reason: 'Must execute the full official test_psl.txt vector set',
      );
    });
  });

  group('DATASETS_MANIFEST.json SHA-256 provenance verification', () {
    test(
      'every pinned dataset and conformance vector matches its LF SHA-256 hash and runtime ExpectedAssetDigests',
      () {
        final Map<String, dynamic> manifest =
            jsonDecode(File('data/DATASETS_MANIFEST.json').readAsStringSync())
                as Map<String, dynamic>;

        final List<Object?> datasets = manifest['datasets'] as List<Object?>;
        final List<Object?> vectors =
            manifest['conformanceVectors'] as List<Object?>;

        expect(datasets.length, equals(4));
        expect(vectors.length, equals(3));

        final Map<String, String> hashesById = <String, String>{};
        for (final Object? raw in <Object?>[...datasets, ...vectors]) {
          final Map<String, dynamic> entry = raw! as Map<String, dynamic>;
          final String id = (entry['datasetId'] ?? entry['vectorId']) as String;
          final String path = entry['localPath'] as String;
          final String expectedSha = entry['sha256'] as String;
          final File file = File(path);
          expect(
            file.existsSync(),
            isTrue,
            reason: 'Missing pinned file: $path',
          );
          final List<int> rawBytes = file.readAsBytesSync();
          expect(
            rawBytes.contains(0x0D),
            isFalse,
            reason:
                'Pinned dataset must use deterministic LF line endings: $path',
          );
          final String actualSha = sha256HexBytes(rawBytes);
          expect(
            actualSha,
            equals(expectedSha),
            reason: 'SHA-256 mismatch for $path',
          );
          hashesById[id] = actualSha;
        }

        // Runtime core bundled SHA-256 constants must stay synchronized with
        // DATASETS_MANIFEST.json.
        expect(kBundledPslSha256, equals(hashesById['public_suffix_list']));
        expect(
          kBundledConfusablesSha256,
          equals(hashesById['uts39_confusables_ascii_skeleton']),
        );
        expect(kBundledRulesetSha256, equals(hashesById['sigoura_ruleset_v1']));
      },
    );
  });
}

String? _unquote(String literal) {
  if (literal == 'null') {
    return null;
  }
  return literal.substring(1, literal.length - 1);
}
