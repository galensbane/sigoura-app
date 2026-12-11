# Contributing to Sigoura

[Ελληνικά](CONTRIBUTING.md) &nbsp;|&nbsp; **English**

Thank you for your interest in Sigoura, a free, non-commercial app that helps people recognize warning signs of scams before they act. Developers, translators, accessibility specialists and users with practical feedback are all welcome.

## Ways to help

- Report bugs, including missed scams and false warnings.
- Improve accessibility, usability and the Greek or English text.
- Propose corrections to the reference data, with a primary source (see below).
- Contribute focused code changes and tests.
- Improve the documentation.

For larger changes, please open an issue to discuss the idea first. Opening an issue does not mean a proposal will be adopted.

## Use synthetic examples only

Never post real messages, sender addresses, personal information, passwords, one-time codes, screenshots with private data or live suspicious links. Do not open a suspicious link to prepare a report. Write a made-up example that shows the same pattern.

## Reporting bugs

Use this repository's public issue tracker (Issues) for ordinary, non-sensitive problems. If you do not have a GitHub account, you can email mntamoulakis.dev@gmail.com. Please include:

- the app version, platform and operating-system version;
- what you did, what you expected and what happened;
- for detection issues, the ruleset and reference-data versions shown in the app.

Suspected security or privacy problems must **not** go to a public issue. Follow [SECURITY.en.md](SECURITY.en.md).

## Running the checks

The source code has two parts: `packages/sigoura_engine/` (the detection engine, pure Dart) and `app/` (the Flutter app). Each command block starts independently from the root of your checkout:

```sh
cd packages/sigoura_engine
dart pub get
dart format --output=none --set-exit-if-changed lib test
dart analyze --fatal-infos
dart test
```

```sh
cd app
flutter pub get
flutter gen-l10n
dart format --output=none --set-exit-if-changed lib test
flutter analyze --fatal-infos
flutter test
```

Some tests use the project reference datasets; see "Reference data" below. Installing development tools needs internet access; this is separate from the app, which runs its checks offline. In your pull request, report the checks you actually ran and any that failed or that you could not run.

## Submitting changes

1. Fork the repository and create a focused branch.
2. Keep the change to its stated purpose. Avoid unrelated formatting, dependency upgrades or rewrites.
3. Add or update tests. For a reproducible bug, add a test that fails before your fix.
4. Keep Greek and English user-facing text consistent, and update the documentation when behaviour changes.
5. Open a pull request that explains the problem, the change, how you tested it and any trade-offs.

Never include secrets, private logs, personal data or unrelated files.

## Principles every change must respect

- Checks stay on the device: no network communication, runtime AI, telemetry, accounts or saving of what users check.
- The app never opens, follows or resolves content that users enter.
- No wording or colour may suggest that a message is guaranteed safe. An unknown address is not proof of fraud, and a recognized or documented address is not proof that a message or sender is genuine.
- The official app stays free and non-commercial.
- Ideas from the [Roadmap](ROADMAP.en.md) need discussion and review before anyone implements them.

## Reference data

Proposed corrections must name the exact address or fact, the organization's own primary source and the date you checked it. Do not assume that a website domain is also used for email, and do not propose broad trust for whole domains.

The project's compilation of reference data is licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/), not the Apache License 2.0. The licence grants no rights in third-party names, trade marks, domain names or source pages. See [NOTICE](NOTICE). Please propose corrections in an issue or by email.

## Licensing of contributions

Unless you state otherwise:

- contributions to the **source code and detection rules** are provided under the [Apache License 2.0](LICENSE), as described in its section 5;
- contributions to the **reference data** are provided under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/);
- contributions to the **technical documentation** (README files, ROADMAP, CHANGELOG, CONTRIBUTING, SECURITY, BRANDING) are provided under [CC BY 4.0](LICENSE-DOCS.md).

Only submit work you have the right to contribute. Do not include third-party code, data, fonts or images unless their licence allows it, and keep required notices in [NOTICE](NOTICE). The project's name, logo, app icon, artwork and promotional media are not open to contributions under these licences; please discuss any proposal first (see [Branding](BRANDING.en.md)).

## Review and conduct

Contributions are reviewed for relevance, correctness, security, privacy, accessibility and maintainability. Passing automated checks helps, but does not guarantee acceptance. The project is maintained on a best-effort basis, without fixed response times.

Be respectful and constructive. Discuss the issue, not the person. Harassment, discrimination, spam, malicious content and sharing other people's private information are not accepted.

Thank you for helping make Sigoura more useful and trustworthy within its limits.

**Before you tap, check.**

---

[← Back to the README](README.en.md)
