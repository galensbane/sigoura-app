<div align="center">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="media/branding/Sigoura_Wordmark_EL_Dark.png">
  <img src="media/branding/Sigoura_Wordmark_EL_Light.png" alt="Σίγουρα;" width="340">
</picture>
<h3>Before you tap, check.</h3>
<p><a href="README.md">Ελληνικά</a> &nbsp;|&nbsp; <strong>English</strong></p>
<p><a href="#overview">Overview</a> &middot; <a href="#how-it-works">How it works</a> &middot; <a href="#screenshots">Screenshots</a> &middot; <a href="#promotional-video">Video</a> &middot; <a href="#important-limitations">Limitations</a> &middot; <a href="#open-source-and-licensing">Licensing</a> &middot; <a href="docs/MAKING_OF.md">Making of</a></p>
</div>

## Overview

<img src="media/branding/Sigoura_App_Icon_1024.png" alt="Sigoura app icon" width="96" align="right">

**Sigoura (Σίγουρα;)** is a free, non-commercial mobile app that helps you recognize warning signs of scams in suspicious messages, emails, links and sender addresses before you decide what to do. It works entirely on your device, offline.

It is designed primarily for Greek-speaking users, with a clear focus on ease of use, even for people who are not comfortable with technology.

It identifies known warning signs of potential scams, explains them in plain language and guides you through the next steps.

No accounts. No advertisements. No subscriptions. No paid features.

> [!NOTE]
> Sigoura is an educational assistant. It is not a guarantee against fraud, and it is not a security-certified product.

## Main capabilities

| Capability | What it means for you |
| --- | --- |
| Manual entry and paste | You decide what is checked and when. The app never reads your clipboard on its own. |
| Link and impersonation checks | Looks for deceptive web addresses, misleading link structures and look-alike characters. |
| Message checks | Looks for known patterns such as pressure to act fast, requests for codes or passwords, and suspicious payment requests, in Greek, Greeklish and English. |
| Sender address check | Evaluates an email sender address alone or together with the message. It does not verify the true identity of the sender. |
| Official address recognition | Compares links and sender domains against a local list of official addresses of organizations operating in Greece. |
| Clear results | Three assessment levels with practical guidance in plain language. |
| Bilingual, accessible design | Available in Greek and English. Supports larger font sizes and screen readers, in light and dark appearance. |

## How it works

1. Copy the suspicious message or email text **without opening any links**. For an email, you can also copy the sender address.
2. Open Sigoura and paste or type the content into the matching field.
3. Run the check to review the detected warning signs and suggested next steps.
4. Confirm any unexpected request exclusively through official contact details that you find yourself, not those provided in the message.

The result falls into one of three levels:

| Result | What it means |
| --- | --- |
| **High risk** | Strong warning signs of a potential scam were found. |
| **Caution** | Some warning signs were found, or details could not be verified completely offline. |
| **No indicators detected** | No known scam indicators were found in the completed checks. **This does not mean the message is safe.** |

## Offline and privacy-first

- All checks run locally on your device, using predefined rules and reference data bundled with the app.
- The app has no servers, user accounts or analytics services, and does not use artificial intelligence to analyze content.
- Content you check is not intentionally stored or transmitted anywhere.
- These commitments apply to the app itself. Your device's operating system, keyboard, clipboard and backups operate independently outside the app's control.

## Screenshots

<p align="center">
  <img src="media/screenshots/03_EN_Dark_message-and-sender.png" alt="Main input screen with a synthetic message and sender address" width="200">
  <img src="media/screenshots/04_EN_Dark_high-risk_top.png" alt="High risk result with guidance" width="200">
<br>
  <img src="media/screenshots/07_EN_Dark_caution_top.png" alt="Caution result" width="200">
  <img src="media/screenshots/09_EN_Dark_no-indicators_top.png" alt="No indicators detected result, stating that this does not guarantee the message is safe" width="200">
</p>

<sub>Screenshots show synthetic example content from a pre-release build and will be replaced with final release captures.</sub>

## Promotional video

A 30-second promotional video in Greek.

<p align="center">
  <a href="media/promo/Sigoura_Promo_EL_v2_Web.mp4">
    <img src="media/promo/Sigoura_Promo_EL_v2_poster.jpg" alt="Sigoura promotional video (Greek, 30 seconds)" width="240">
  </a>
  <br>
  <a href="media/promo/Sigoura_Promo_EL_v2_Web.mp4">View or download the video (MP4, Greek, 30 s)</a>
</p>

## Important limitations

Sigoura helps you notice known warning signs. It cannot certify that a message, sender or link is safe.

- It does not open, visit or scan websites, and it does not follow shortened links.
- It does not verify the true identity of an email or SMS sender, and it does not read full email headers.
- It does not check images, QR codes, voice messages or attachments.
- A new or carefully written scam may not be detected, and a genuine message may trigger a warning.
- Recognizing an official address does not prove a message is genuine, and an unknown address is not by itself proof of fraud.
- It is designed for Greek, Greeklish and English; text in other languages may not produce a warning.
- Bundled reference data covers specific addresses only and may not reflect recent changes over time.

**No result proves that a message is safe.** When in doubt, contact the organization directly through official details you find yourself.

## Platform availability

The initial release of Sigoura targets iPhone users in Greece.

An Android version will follow at a later stage.

## Open source and licensing

Different materials in this repository are made available under different terms:

| Material | Terms |
| --- | --- |
| Project code and authored detection ruleset | [Apache License 2.0](LICENSE) |
| Public technical documentation | [CC BY 4.0](LICENSE-DOCS.md) |
| *The Making of Sigoura* | All rights reserved. |
| Names, logo, wordmark, app icon, screenshots and promotional media | Not licensed under Apache 2.0 or CC BY 4.0. See [Branding](BRANDING.md). |
| Registry and sender reference datasets | Redistribution terms have not yet been established (`NOASSERTION`). See [NOTICE](NOTICE). |
| Third-party software and data | Subject to their respective licences. See [NOTICE](NOTICE). |

This repository currently hosts the project documentation and presentation material. The application and detection-engine source code is not yet included and will be added with the official source release.

## Contact, support and security

- **Support and security contact:** [mntamoulakis.dev@gmail.com](mailto:mntamoulakis.dev@gmail.com)
- Suspected security vulnerabilities should be reported privately, as described in [Security](SECURITY.md). Use synthetic examples only — never real messages, addresses, codes or personal data.
- Project participation: [Contributing](CONTRIBUTING.md) · [Roadmap](ROADMAP.md)

## How Sigoura was made

Sigoura was developed with the assistance of artificial intelligence. The application itself does not use artificial intelligence to analyze content. Checks are performed locally using predefined rules.

Read the story behind the project in [The Making of Sigoura](docs/MAKING_OF.md).

## Author

Created by **Michael Ntamoulakis**.
Copyright 2026 Michael Ntamoulakis.

---

<p align="center"><strong>Before you tap, check.</strong></p>
