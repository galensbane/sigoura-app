# Sigoura — Product Roadmap

[Ελληνικά](ROADMAP.md) &nbsp;|&nbsp; **English**

> **A focused first release. A responsible path forward.**
>
> Before you tap, check.

## Our direction

Sigoura (Σίγουρα;) is a free, non-commercial mobile scam-awareness assistant designed to help people recognize warning signs before acting on suspicious messages, emails and links.

The roadmap reflects a commitment to building a useful, accessible and maintainable product rather than accumulating features. Privacy, clarity and responsible risk communication guide its evolution.

This document describes product direction, not a delivery schedule. Future capabilities are candidates, not commitments.

## Version 1 — The Foundation

**Offline. Private. Accessible.**

The first version focuses on a simple everyday workflow: copy suspicious content, paste it into Sigoura, review the warning signs and consider the suggested next steps.

### Core capabilities

- Manual entry and user-initiated paste of messages and links.
- Optional email sender address assessment, independently or together with the message.
- On-device analysis of known warning signs using defined rules, with emphasis on suspicious links, domain impersonation and relevant message context.
- Local, versioned reference data listing documented addresses of organizations commonly encountered by people in Greece, and the email domains some of them publish, with primary-source references.
- Scoped analysis of Greek, Greeklish and English text.
- Clear risk classifications and practical, plain-language guidance.
- Greek-first interface with English localization, system-adaptive light and dark themes, and a design intended for large text and screen-reader use (screen-reader use is not yet fully verified).

### Deliberate design choices

Version 1 does not require a backend, runtime AI, accounts or an internet connection for analysis. Submitted content is not intentionally stored or transmitted by Sigoura. The application does not open or visit submitted links.

The absence of detected indicators does not establish safety. A documented email domain does not authenticate a sender, establish that a mailbox exists or prove authorization to send email. Recognizing an official address does not prove that a message is genuine, and unknown domains are not, by themselves, evidence of fraud. Sigoura looks for known signs of scams and impersonation; it does not check every website on the internet, judge website content or fact-check news. It is designed for Greek, Greeklish and English, and text in other languages may not produce a warning. Offline analysis has limited coverage and may produce false positives and false negatives.

### Platform availability

| Platform | Release direction | Minimum OS target |
| --- | --- | --- |
| iOS | First public release, for iPhone, initially in Greece, subject to validation and approval | iOS 16 |
| Android | Follows iOS publication, subject to its own validation and approval | Android 8 (API 26) |

Both platforms require appropriate physical-device, privacy, security, accessibility, licensing, legal and store-compliance checks. The planned order does not imply a release date or that either platform has already passed these requirements.

## Continuous Improvement — A Sustainable Product

The first release is a foundation to maintain, not a finished product to abandon.

Ongoing priorities include maintaining the accuracy and freshness of local reference datasets, addressing confirmed defects, protecting existing behaviour against regressions, improving clarity and accessibility, and maintaining platform compatibility.

Changes will be evaluated against their practical benefit, reliability, privacy impact and maintenance cost. Feedback can inform priorities without requiring the collection of message content or the introduction of telemetry.

## Version 2 — Beyond the Foundation

**Potential capabilities, not promised features.**

Some capabilities were deliberately excluded from Version 1 because they require further engineering, validation and, where applicable, legal and privacy assessment.

**Planned: sharing to Sigoura.** Direct sharing of messages and links to Sigoura from the operating system's Share menu (the iOS Share Extension and Android system sharing in the table below) is planned for Version 2. Its goal is to reduce manual copying and pasting, the step in which a suspicious link can be opened by accident. It is not available in Version 1, it will be offered only after the feasibility, privacy and security assessment described below, and it may not work with every messaging app.

| Candidate | Potential user benefit | Why it was deferred |
| --- | --- | --- |
| Android system sharing | Send selected content to Sigoura directly from compatible apps. | Native integration, untrusted input handling and lifecycle validation. |
| iOS Share Extension | Check selected content without manually copying and pasting it into the main app. | Extension lifecycle and resource constraints, privacy boundaries and device validation. |
| Full email header analysis | Provide more context about a suspicious email. | Reliable parsing and interpretation of complex, potentially incomplete or untrusted header data. |
| EML and MIME/HTML processing | Support additional email formats and structured message content. | Safe processing of untrusted data, greater parsing complexity and resource requirements. |
| SPF, DKIM and DMARC assessment | Help explain available email authentication evidence. | Reliable interpretation and verification may require evidence or network access that is unavailable offline. |
| Optional online domain intelligence | Offer additional information that offline reference datasets cannot provide. | External dependencies, data freshness, privacy, security, legal obligations and ongoing operating costs. |

System sharing is deferred, not implemented in Version 1 or established as production-ready. No future feature should be understood as already validated or available.

Optional online intelligence, if pursued, would require a separately assessed, explicitly opt-in design with transparent data handling. It would not be a silent background service or a feature of Version 1.

## How future capabilities will be selected

Version 2 is adoption-driven. A candidate will be considered based on demonstrated user needs, meaningful usability improvements, technical feasibility, privacy and security implications, legal and licensing requirements, and sustainable maintenance costs.

Not all candidates may be implemented. Their order and scope may change as the product evolves. There are no committed delivery dates.

## What will not change

Sigoura remains committed to being free and non-commercial, without advertisements, user accounts, subscriptions, paid features or monetization. Accessibility, respect for privacy, honest communication of limitations and human accountability remain fundamental principles.

The application is an educational and advisory tool, not a guarantee against fraud or a security certification. Users should independently verify unexpected requests through official contact details they obtain themselves.

**Built for people. Designed for privacy. Engineered with purpose.**

---

[← Back to the README](README.en.md)
