<div align="center">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="media/branding/Sigoura_Wordmark_EL_Dark.png">
  <img src="media/branding/Sigoura_Wordmark_EL_Light.png" alt="Σίγουρα;" width="340">
</picture>
<h3>Πριν πατήσεις, έλεγξε.</h3>
<p><em>Before you tap, check.</em></p>
<p><strong>English</strong> &nbsp;|&nbsp; <a href="README.el.md">Ελληνικά</a></p>
<p><a href="#overview">Overview</a> &middot; <a href="#how-it-works">How it works</a> &middot; <a href="#screenshots">Screenshots</a> &middot; <a href="#promotional-video">Video</a> &middot; <a href="#important-limitations">Limitations</a> &middot; <a href="#open-source-and-licensing">Licensing</a> &middot; <a href="docs/MAKING_OF.md">Making of</a></p>
</div>

## Overview

<img src="media/branding/Sigoura_App_Icon_1024.png" alt="Sigoura app icon" width="96" align="right">

**Sigoura (Σίγουρα;)** is a free, non-commercial mobile app that helps you recognize warning signs of scams in suspicious messages, emails, links and sender addresses before you decide what to do. It works offline, on your device.

It is designed first for Greek-speaking users, including people who are not comfortable with technology. It highlights known warning signs, explains them in plain language and suggests what to do next.

No accounts. No advertisements. No subscriptions. No paid features.

> [!NOTE]
> Sigoura is an educational assistant. It is not a guarantee against fraud, and it is not a security-certified product.

## Main capabilities

| Capability | What it means for you |
| --- | --- |
| Manual entry and paste | You decide what is checked and when. The app never reads your clipboard on its own. |
| Link and impersonation checks | Looks for deceptive web addresses, misleading link structures and look-alike characters. |
| Message checks | Looks for known patterns such as pressure to act fast, requests for codes or passwords, and suspicious payment requests, in Greek, Greeklish and English. |
| Sender address check | Looks for warning signs in an email sender address, alone or with the message. It does not confirm who sent the email. |
| Official address recognition | Compares links and sender domains with a local list of official addresses of organizations that people in Greece commonly deal with. |
| Clear results | Three result levels with plain-language guidance. |
| Bilingual, accessible design | Greek first, with English. Designed for large text sizes and screen readers, with light and dark appearance. |

## How it works

1. Copy the suspicious message or email text **without opening its links**. For an email, you can also copy the sender address.
2. Open Sigoura and paste the content into the matching field, or type it in.
3. Start the check, then read the warning signs and the suggested next steps.
4. Confirm any unexpected request through official contact details that you find yourself, not those in the message.

The result is one of three levels:

| Result | What it means |
| --- | --- |
| **High risk** | Strong warning signs were found. |
| **Caution** | Some warning signs, or something the app could not check fully. |
| **No indicators detected** | No known warning signs were found in the checks that were completed. **This does not mean the message is safe.** |

## Offline and privacy-first

- Checks run on your device, using predefined rules and reference data that ship with the app.
- The app has no servers, no accounts, no analytics and does not use artificial intelligence to analyze content.
- What you check is not intentionally saved or sent anywhere.
- These are commitments about the app itself. Your phone's operating system, keyboard, clipboard and backups work outside the app's control.

## Screenshots

<p align="center">
  <img src="media/screenshots/03_EL_Dark_message-and-sender.png" alt="Greek, dark appearance: a synthetic message and sender address ready to be checked" width="200">
  <img src="media/screenshots/04_EL_Dark_high-risk_top.png" alt="Greek, dark appearance: a high risk result with guidance" width="200">
  <img src="media/screenshots/08_EL_Dark_caution_top.png" alt="Greek, dark appearance: a caution result" width="200">
<br>
  <img src="media/screenshots/10_EL_Dark_no-indicators_top.png" alt="Greek, dark appearance: a no indicators detected result, stating that this does not mean the message is safe" width="200">
  <img src="media/screenshots/03_EN_Dark_message-and-sender.png" alt="English: the main input screen with a synthetic message and sender address" width="200">
  <img src="media/screenshots/04_EN_Dark_high-risk_top.png" alt="English: a high risk result with guidance" width="200">
</p>

<sub>Screenshots use synthetic example content and come from a pre-release build. They will be replaced with captures of the final release.</sub>

## Promotional video

A 30-second promotional video in Greek.

<p align="center">
  <a href="media/promo/Sigoura_Promo_EL_v2.mp4">
    <img src="media/promo/Sigoura_Promo_EL_v2_poster.jpg" alt="Sigoura promotional video (Greek, 30 seconds). Select to open the video file." width="240">
  </a>
  <br>
  <a href="media/promo/Sigoura_Promo_EL_v2.mp4">Open the video (MP4, Greek, 30 s)</a>
</p>

## Important limitations

Sigoura helps you notice known warning signs. It cannot certify that a message, sender or link is safe.

- It does not open, visit or scan websites, and it does not follow shortened links.
- It does not confirm who sent an email or SMS, and it does not read full email headers.
- It does not check images, QR codes, voice messages or attachments.
- A new or carefully written scam may not be detected, and a genuine message may be flagged.
- Recognizing an official address does not prove a message is genuine, and an unknown address is not proof of fraud.
- It is designed for Greek, Greeklish and English. Text in other languages may not produce a warning.
- Reference data covers specific addresses only and can become outdated.

**No result proves that a message is safe.** When in doubt, contact the organization through details you find yourself.

## Platform availability

Sigoura has not been released yet. It is planned first for **iPhone, in Greece**. An Android version will follow separately, after its own checks. This page will link to the official release once it is available.

## Open source and licensing

Different materials in this repository are under different terms:

| Material | Terms |
| --- | --- |
| Project code and the authored detection ruleset | [Apache License 2.0](LICENSE) |
| Public technical documentation | [CC BY 4.0](LICENSE-DOCS.md) |
| *The Making of Sigoura* | All rights reserved. |
| Names, logo, wordmark, app icon, screenshots and promotional media | Not licensed under Apache 2.0 or CC BY 4.0. See [Branding](BRANDING.md). |
| Registry and sender reference datasets | Redistribution terms have not yet been established (`NOASSERTION`). See [NOTICE](NOTICE). |
| Third-party material | Its own licences. See [NOTICE](NOTICE). |

The application and detection-engine source code will be added to this repository in a later step.

## Official website, support and security

- **Website:** to be announced.
- **Support and security contact:** [mntamoulakis.dev@gmail.com](mailto:mntamoulakis.dev@gmail.com)
- Please report suspected vulnerabilities privately, as described in [Security](SECURITY.md). Use synthetic examples only; never real messages, addresses, codes or personal data.
- Contributions: [Contributing](CONTRIBUTING.md) · [Roadmap](ROADMAP.md)

## How Sigoura was made

Sigoura was developed with the assistance of artificial intelligence. The application itself does not use artificial intelligence to analyze content. Checks are performed locally using predefined rules.

Read [The Making of Sigoura](docs/MAKING_OF.md), the story behind the project.

## Author

Created by **Michael Ntamoulakis**.
Copyright 2026 Michael Ntamoulakis.

---

<p align="center"><strong>Πριν πατήσεις, έλεγξε.</strong></p>
