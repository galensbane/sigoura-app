# `sigoura_engine`

The offline detection engine of [Sigoura (Σίγουρα;)](../../README.en.md). It is a pure Dart package with no Flutter dependency, so it can be read, tested and reasoned about on its own.

The engine looks for known warning signs of scams and impersonation in text and links. It does not decide that anything is safe.

## Design principles

- **Offline only.** No network APIs, no `dart:io` in `lib/`, no persistence.
- **Defined rules, no AI.** Checks use explicit rules and versioned reference data bundled with the app.
- **No echo of user content.** Results contain static message keys, organization names from the reference data and non-sensitive numbers, never excerpts of the input.
- **Conservative failure.** Unsupported, ambiguous or incomplete input, corrupted assets and internal errors produce at least `CAUTION`. Strong (`HIGH_RISK`) evidence found before a timeout is kept and the incomplete check is disclosed.

## Architecture

| Component | File | Role |
| --- | --- | --- |
| Public API | `lib/sigoura_engine.dart` | Exports the engine, models and the bounded runner |
| Engine | `lib/src/engine.dart` | Separates links from prose, runs the analyzers, applies input limits |
| URL analysis | `lib/src/url/url_analyzer.dart` | Structural spoof checks (`@` userinfo, encoded separators, zero-width and bidirectional characters, executable schemes), supported HTTP/HTTPS parsing, IDNA/Punycode validation, look-alike and misleading-subdomain checks |
| Prose normalization | `lib/src/text/prose_normalizer.dart` | Normalizes message text for rule matching without ever changing link tokens |
| Rules | `lib/src/assets/ruleset.dart` | Loads `data/rules/ruleset.v1.json`: Greek, Greeklish and English patterns (urgency, credential and code requests, payment demands, remote-access lures) |
| Reference data | `lib/src/assets/registry.dart` | Exact-host recognition of official organization addresses and impersonation targets, with verification dates |
| Public Suffix List | `lib/src/assets/psl.dart` | In-repository matcher over the bundled PSL snapshot |
| Confusables | `lib/src/assets/confusables.dart` | Unicode UTS #39 skeletons and mixed-script detection (Latin, Greek, Cyrillic) |
| Integrity | `lib/src/assets/sha256.dart` | SHA-256 verification of bundled assets before use |
| Scoring | `lib/src/scoring/risk_aggregator.dart` | Combines evidence into `HIGH_RISK`, `CAUTION` or `NO_INDICATORS_DETECTED` with conservative precedence |
| Models | `lib/src/models.dart` | Results, evidence items and signal types |

**Bounded execution.** The engine runs in a worker isolate with limits on input length, number of links, link length and wall-clock time, and supports cancellation. A cancelled check returns no result.

## Dependencies

| Package / data | Licence | Purpose |
| --- | --- | --- |
| [`punycoder`](https://pub.dev/packages/punycoder) | MIT | RFC 3492 Punycode |
| [`unorm_dart`](https://pub.dev/packages/unorm_dart) | MIT | Unicode normalization |
| `data/psl/public_suffix_list.dat` | MPL-2.0 (unmodified upstream file) | Registrable-domain resolution |
| `data/unicode/confusables_latin_greek_cyrillic.tsv` | Unicode-3.0 (derived from `confusables.txt`) | Look-alike characters |
| `data/rules/ruleset.v1.json` | Apache-2.0 (project work) | Detection rules |
| `test` (dev) | BSD-3-Clause | Test runner |

Each bundled data file is pinned by SHA-256 in `data/DATASETS_MANIFEST.json`. The organization reference data used by the app, its earlier versions and the test fixtures derived from it are licensed under CC BY 4.0, not under the Apache License 2.0; see the root [NOTICE](../../NOTICE).

## Build and test

From the repository root:

```sh
cd packages/sigoura_engine
dart pub get
dart format --output=none --set-exit-if-changed lib test
dart analyze --fatal-infos
dart test
```

The App Store build 1.0.0 (1) was built with Flutter 3.41.5. The automated tests run with the Dart SDK included in Flutter 3.41.4 (Dart 3.11.1). Run the tests on a checkout with LF line endings (on Windows, for example, clone with `git config core.autocrlf false`); several fixtures are pinned by SHA-256 and CRLF conversion makes those checks fail.

The tests use synthetic test cases and historical reference-data fixtures that pin earlier behaviour. The suite also includes conformance subsets from official sources: the Public Suffix List test file, Unicode IDNA test vectors and WHATWG URL test vectors (see `test/conformance/`). Passing them confirms defined behaviour, not real-world detection accuracy.

## Limitations

- Only a supported subset of HTTP/HTTPS links is fully parsed; unusual or malformed forms are reported conservatively instead of being interpreted like a browser. Full UTS #46 and WHATWG URL conformance is not claimed.
- Recognition covers only the exact addresses in the bundled reference data; data ages between releases.
- Language rules target Greek, Greeklish and English. Text in other languages written in Latin characters may not produce a warning.
- Negation handling is local: words such as "don't" near a warning phrase can sometimes hide a signal.
- No live lookups of any kind: no DNS, WHOIS, redirects, page content or reputation services.

The user-facing list of limitations is on the official website: [detection limitations](https://galensbane.github.io/sigoura-app/en/limitations/).

## Licence

Source code and the detection rules: [Apache License 2.0](../../LICENSE). Third-party data and packages: see [NOTICE](../../NOTICE). This README: [CC BY 4.0](../../LICENSE-DOCS.md).
