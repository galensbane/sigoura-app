import 'package:flutter/material.dart';

import '../../core/app_preferences.dart';
import '../../l10n/generated/app_localizations.dart';
import '../disclaimer/disclaimer_screen.dart' show disclaimerSections;

/// Enumerates all seven offline legal, transparency, and attribution documents
/// shown in the app.
///
/// The texts are the final legal texts (version 1.0,
/// effective from the first official release of version 1.0).
/// Reference URLs are rendered strictly as plain
/// non-interactive text (`AC-UX-06`).
enum LegalDocumentId {
  detectionLimitations,
  userDisclaimer,
  termsOfUse,
  privacyPolicy,
  limitationOfLiability,
  openSourceLicenses,
  vulnerabilityDisclosure,
}

@immutable
class LegalDocumentSection {
  const LegalDocumentSection({
    required this.heading,
    required this.paragraphs,
    this.bullets = const <String>[],
  });

  final String heading;
  final List<String> paragraphs;
  final List<String> bullets;
}

@immutable
class OfflineLegalDocument {
  const OfflineLegalDocument({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.versionStatus,
    required this.sections,
  });

  final LegalDocumentId id;
  final String title;
  final String subtitle;
  final String versionStatus;
  final List<LegalDocumentSection> sections;
}

/// Builds the complete localized set of seven bundled offline documents for
/// Greek (`el`) and English (`en`) without network calls, WebViews, or
/// interactive links.
List<OfflineLegalDocument> buildOfflineLegalDocuments({
  required Locale locale,
  required AppLocalizations l10n,
}) {
  final bool isGreek = locale.languageCode != 'en';
  return <OfflineLegalDocument>[
    _buildDetectionLimitations(isGreek: isGreek, l10n: l10n),
    _buildUserDisclaimer(isGreek: isGreek, l10n: l10n),
    _buildTermsOfUse(isGreek: isGreek, l10n: l10n),
    _buildPrivacyPolicy(isGreek: isGreek, l10n: l10n),
    _buildLimitationOfLiability(isGreek: isGreek, l10n: l10n),
    _buildOpenSourceLicenses(isGreek: isGreek, l10n: l10n),
    _buildVulnerabilityDisclosure(isGreek: isGreek, l10n: l10n),
  ];
}

const String _draftStatusEl =
    'Έκδοση 1.0 · Ισχύει από την πρώτη επίσημη κυκλοφορία της έκδοσης 1.0.';
const String _draftStatusEn =
    'Version 1.0 · Effective from the first official release of version 1.0.';

OfflineLegalDocument _buildDetectionLimitations({
  required bool isGreek,
  required AppLocalizations l10n,
}) {
  if (isGreek) {
    return OfflineLegalDocument(
      id: LegalDocumentId.detectionLimitations,
      title: l10n.legalDocLimitationsTitle,
      subtitle: l10n.legalDocLimitationsSubtitle,
      versionStatus:
          'Έκδοση 1.0 · Ισχύει από την πρώτη επίσημη κυκλοφορία της έκδοσης 1.0.',
      sections: const <LegalDocumentSection>[
        LegalDocumentSection(
          heading: '1. Με απλά λόγια',
          paragraphs: <String>[
            'Το Σίγουρα; έχει σχεδιαστεί κυρίως για τον εντοπισμό ενδείξεων απάτης σε μηνύματα, συνδέσμους και διευθύνσεις αποστολέων, ιδιαίτερα όταν κάποιος προσποιείται ότι εκπροσωπεί τράπεζα, δημόσιο φορέα, εταιρεία ή γνωστή υπηρεσία.',
            'Δεν ελέγχει όλες τις ιστοσελίδες του διαδικτύου, δεν εξετάζει το περιεχόμενό τους και δεν αξιολογεί την εγκυρότητα ειδήσεων. Ο έλεγχος πραγματοποιείται χωρίς σύνδεση στο διαδίκτυο και δεν πιστοποιεί την ασφάλεια ή τη γνησιότητα ενός μηνύματος ή συνδέσμου.',
          ],
          bullets: <String>[
            'Μια νέα ή προσεκτικά γραμμένη απάτη μπορεί να μην εντοπιστεί.',
            'Ένα νόμιμο μήνυμα μπορεί να εμφανιστεί με «Προσοχή» ή «Υψηλό κίνδυνο».',
            'Το «Δεν εντοπίστηκαν ενδείξεις» δεν σημαίνει ότι το μήνυμα είναι σίγουρα ασφαλές.',
            'Επιβεβαιώνετε πάντα ύποπτα αιτήματα μέσω επίσημων στοιχείων επικοινωνίας που βρίσκετε μόνοι σας.',
          ],
        ),
        LegalDocumentSection(
          heading: '2. Τι δεν κάνει η Εφαρμογή',
          paragraphs: <String>[
            'Δεν ανοίγει ιστοσελίδες και δεν ελέγχει πιστοποιητικά, ιούς ή παραβιασμένες ιστοσελίδες. Δεν ελέγχει ιδιοκτησία ή ηλικία domain (DNS, WHOIS), δεν ακολουθεί συντομευμένους συνδέσμους ή ανακατευθύνσεις και δεν συμβουλεύεται διαδικτυακές λίστες απειλών. Δεν επιβεβαιώνει αποστολείς SMS ή email (κεφαλίδες, SPF, DKIM, DMARC). Δεν ελέγχει εικόνες, κωδικούς QR, φωνητικά μηνύματα ή συνημμένα. Δεν χρησιμοποιεί τεχνητή νοημοσύνη ή υπηρεσίες cloud· οι κανόνες αλλάζουν μόνο με νέα έκδοση.',
          ],
        ),
        LegalDocumentSection(
          heading: '3. Γνωστά τυφλά σημεία',
          paragraphs: <String>[
            'Ο έλεγχος εκτός σύνδεσης έχει τα εξής γνωστά όρια:',
          ],
          bullets: <String>[
            '1. Παραβιασμένες νόμιμες ιστοσελίδες: Η αναγνώριση επίσημης διεύθυνσης δεν σημαίνει ασφάλεια.',
            '2. Άγνωστες διευθύνσεις: Οι περισσότερες νόμιμες ιστοσελίδες δεν είναι στη λίστα αναφοράς και εμφανίζονται με «Προσοχή». Αυτό από μόνο του δεν σημαίνει απάτη.',
            '3. Νέες ή προσωπικές απάτες: Απάτες χωρίς συνδέσμους ή με νέα διατύπωση μπορεί να μην εντοπιστούν.',
            '4. Μόνο αριθμός τηλεφώνου: Δεν μπορεί να ελεγχθεί εκτός σύνδεσης.',
            '5. Παλιά δεδομένα: Αν δεν ενημερώνετε την Εφαρμογή, τα δεδομένα παλιώνουν. Οι εκδόσεις και η παλαιότητά τους εμφανίζονται στην Εφαρμογή.',
            '6. Γλώσσες: Η Εφαρμογή έχει σχεδιαστεί για Ελληνικά, Greeklish και Αγγλικά. Η αναγνώριση άλλων γλωσσών είναι περιορισμένη. Κείμενα σε άλλες γλώσσες με λατινικούς χαρακτήρες δεν αναγνωρίζονται πάντα και μπορεί να μην εμφανίσουν προειδοποίηση. Το «Δεν εντοπίστηκαν ενδείξεις» δεν σημαίνει ότι το μήνυμα είναι ασφαλές.',
            '7. Ψευδώς θετικά: Γνήσιες ειδοποιήσεις, ειδήσεις και εκπαιδευτικά μηνύματα που παραθέτουν απάτη μπορεί να επισημανθούν.',
            '8. Συντομευμένοι σύνδεσμοι: Ο τελικός προορισμός δεν φαίνεται. Σύντομος σύνδεσμος μαζί με όνομα τράπεζας ή επείγουσα διατύπωση εμφανίζεται με «Υψηλό κίνδυνο», ακόμη και σε νόμιμα μηνύματα.',
            '9. Λίστα αναφοράς: Περιέχει συγκεκριμένες ακριβείς διευθύνσεις και δεν καλύπτει όλους τους φορείς ή όλες τις διευθύνσεις τους. Για ορισμένους φορείς ο εντοπισμός απομιμήσεων είναι μερικός.',
            '10. Αιτήματα απάντησης με κωδικό: Μήνυμα που ζητά να απαντήσετε με κωδικό OTP και περιέχει σύνδεσμο σε αναγνωρισμένη διεύθυνση μπορεί να εμφανιστεί ως «Δεν εντοπίστηκαν ενδείξεις».',
            '11. Αρνητική διατύπωση: Λέξεις όπως «μην» ή «όχι» κοντά σε μια προειδοποιητική φράση μπορεί μερικές φορές να κρύψουν την προειδοποίηση, ακόμη κι αν αφορούν κάτι άλλο.',
          ],
        ),
        LegalDocumentSection(
          heading: '4. Έλεγχος διεύθυνσης αποστολέα',
          paragraphs: <String>[
            'Ελέγχονται εκτός σύνδεσης μόνο η μορφή και το domain. Το όνομα και το τμήμα πριν από το «@» συγκρίνονται μόνο με ονόματα φορέων της λίστας· το όνομα ελέγχεται επίσης αν περιέχει διαφορετική διεύθυνση.',
          ],
          bullets: <String>[
            'Η διεύθυνση μπορεί να είναι πλαστή· αυτό δεν μπορεί να εντοπιστεί εκτός σύνδεσης. Γι\' αυτό ο έλεγχος αποστολέα μόνος του δεν δίνει ποτέ «Δεν εντοπίστηκαν ενδείξεις».',
            '«Καταγεγραμμένο» domain σημαίνει μόνο ότι ο φορέας δημοσιεύει διευθύνσεις email σε αυτό. Δεν επιβεβαιώνει τον αποστολέα.',
            'Λίγα domain είναι καταγεγραμμένα. Η απουσία από τη λίστα ή η χρήση δημόσιας υπηρεσίας email δεν σημαίνει απάτη.',
            'Συντομογραφίες φορέων μπορεί να μην αναγνωρίζονται. Πολλές διευθύνσεις μαζί, ασυνήθιστες μορφές, πλήρεις κεφαλίδες και διευθύνσεις gov.gr εμφανίζονται με «Προσοχή». Διευθύνσεις μέσα στο κείμενο δεν ελέγχονται ως αποστολείς.',
          ],
        ),
      ],
    );
  }

  return OfflineLegalDocument(
    id: LegalDocumentId.detectionLimitations,
    title: l10n.legalDocLimitationsTitle,
    subtitle: l10n.legalDocLimitationsSubtitle,
    versionStatus:
        'Version 1.0 · Effective from the first official release of version 1.0.',
    sections: const <LegalDocumentSection>[
      LegalDocumentSection(
        heading: '1. In plain words',
        paragraphs: <String>[
          'Sigoura is designed primarily to identify indications of scams in messages, links and sender email addresses, particularly when someone impersonates a bank, public authority, company or familiar service.',
          'It does not check every website on the internet, inspect website content or assess the accuracy of news. Checks are performed offline and do not certify the safety or authenticity of a message or link.',
        ],
        bullets: <String>[
          'A new or carefully written scam may go undetected.',
          'A legitimate message may be shown as "Caution" or "High risk".',
          '"No indicators detected" does not mean the message is guaranteed safe.',
          'Always verify suspicious requests through official contact details you find yourself.',
        ],
      ),
      LegalDocumentSection(
        heading: '2. What the App does not do',
        paragraphs: <String>[
          'It does not open websites or check certificates, malware or hacked websites. It does not check domain ownership or age (DNS, WHOIS), follow shortened links or redirects, or consult online threat lists. It does not verify SMS or email senders (headers, SPF, DKIM, DMARC). It does not check images, QR codes, voice messages or attachments. It uses no artificial intelligence or cloud services; rules change only with a new version.',
        ],
      ),
      LegalDocumentSection(
        heading: '3. Known blind spots',
        paragraphs: <String>['Offline checks have these known limits:'],
        bullets: <String>[
          '1. Compromised legitimate websites: Recognizing an official address does not mean safety.',
          '2. Unknown addresses: Most legitimate websites are not in the reference list and are shown as "Caution". That alone does not mean fraud.',
          '3. New or personal scams: Scams without links or with new wording may be missed.',
          '4. Phone number only: Cannot be checked offline.',
          '5. Outdated data: If you do not update the App, its data become outdated. Versions and data age are shown in the App.',
          '6. Languages: The App is designed for Greek, Greeklish and English. Recognition of other languages is limited. Text in other languages written in Latin characters is not always recognized and may not produce a warning. "No indicators detected" does not mean that the message is safe.',
          '7. False positives: Genuine alerts, news and educational messages that quote a scam may be flagged.',
          '8. Shortened links: The final destination cannot be seen. A short link with a bank name or urgent wording is shown as "High risk", even in legitimate messages.',
          '9. Reference list: It contains specific exact addresses and does not cover all organizations or all their addresses. For some organizations look-alike detection is partial.',
          '10. Requests to reply with a code: A message asking you to reply with an OTP code that links to a recognized address can show "No indicators detected".',
          '11. Negative wording: Words such as "don\'t" or "not" near a warning phrase can sometimes hide that warning, even when they refer to something else.',
        ],
      ),
      LegalDocumentSection(
        heading: '4. Sender address check',
        paragraphs: <String>[
          'Only the format and domain are checked, offline. The display name and the part before the "@" are only compared with organization names in the list; the display name is also checked for a different address.',
        ],
        bullets: <String>[
          'The address may be forged, and this cannot be detected offline. For this reason a sender-only check never gives "No indicators detected".',
          'A "documented" domain means only that the organization publishes email addresses at it. It does not confirm the sender.',
          'Few domains are documented. Absence from the list, or use of a public email service, does not mean fraud.',
          'Abbreviations may not be recognized. Several addresses, unusual formats, full headers and gov.gr addresses are shown as "Caution". Addresses inside the message text are not checked as senders.',
        ],
      ),
    ],
  );
}

OfflineLegalDocument _buildUserDisclaimer({
  required bool isGreek,
  required AppLocalizations l10n,
}) {
  return OfflineLegalDocument(
    id: LegalDocumentId.userDisclaimer,
    title: l10n.legalDocDisclaimerTitle,
    subtitle: l10n.legalDocDisclaimerSubtitle,
    versionStatus: isGreek
        ? 'Έκδοση ενημέρωσης $kCurrentDisclaimerVersion · Ισχύει από την πρώτη επίσημη κυκλοφορία της έκδοσης 1.0.'
        : 'Disclaimer version $kCurrentDisclaimerVersion · Effective from the first official release of version 1.0.',
    sections: <LegalDocumentSection>[
      LegalDocumentSection(
        heading: isGreek
            ? '1. Ενημέρωση πρώτης χρήσης: ${l10n.disclaimerHeading}'
            : '1. First-launch notice: ${l10n.disclaimerHeading}',
        paragraphs: <String>[
          for (final ({String title, String body}) s in disclaimerSections(
            l10n,
          )) ...<String>[s.title, ...s.body.split('\n\n')],
          l10n.disclaimerLegalAvailability,
          l10n.disclaimerContinueStatement,
        ],
      ),
      LegalDocumentSection(
        heading: isGreek ? '2. Αποδοχή' : '2. Acceptance',
        paragraphs: <String>[
          isGreek
              ? 'Τα νομικά κείμενα είναι διαθέσιμα εκτός σύνδεσης πριν από την αποδοχή («${l10n.disclaimerReadLegalButton}»). Επιλογές: «${l10n.disclaimerAcceptButton}» · «${l10n.disclaimerDeclineButton}».'
              : 'The legal documents are available offline before acceptance ("${l10n.disclaimerReadLegalButton}"). Options: "${l10n.disclaimerAcceptButton}" · "${l10n.disclaimerDeclineButton}".',
        ],
      ),
      LegalDocumentSection(
        heading: isGreek
            ? '3. Σημειώσεις στα αποτελέσματα'
            : '3. Notices on results',
        paragraphs: <String>[
          l10n.resultConciseWarning,
          l10n.resultScopeNotice,
          '${l10n.riskNoIndicatorsLabel} — ${l10n.riskNoIndicatorsSupportingBody} ${l10n.riskNoIndicatorsCaveat}',
        ],
      ),
      LegalDocumentSection(
        heading: isGreek
            ? '4. Σημείωση για τον έλεγχο αποστολέα'
            : '4. Sender check notice',
        paragraphs: <String>[
          l10n.evSenderForgeryDisclosure,
          l10n.evSenderDocumentedDomainFallback,
          l10n.evSenderUnlisted,
        ],
      ),
    ],
  );
}

OfflineLegalDocument _buildTermsOfUse({
  required bool isGreek,
  required AppLocalizations l10n,
}) {
  if (isGreek) {
    return OfflineLegalDocument(
      id: LegalDocumentId.termsOfUse,
      title: l10n.legalDocTermsTitle,
      subtitle: l10n.legalDocTermsSubtitle,
      versionStatus: _draftStatusEl,
      sections: <LegalDocumentSection>[
        const LegalDocumentSection(
          heading: '1. Τι είναι η Εφαρμογή',
          paragraphs: <String>[
            'Το Σίγουρα; είναι ελεύθερο λογισμικό ανοικτού κώδικα, δωρεάν, ανεξάρτητη, μη εμπορική εφαρμογή ενημέρωσης και εκπαίδευσης. Ελέγχει στη συσκευή σας, χωρίς σύνδεση στο διαδίκτυο, μηνύματα, συνδέσμους και διευθύνσεις αποστολέα email που επικολλάτε ή πληκτρολογείτε και επισημαίνει γνωστά προειδοποιητικά σημάδια απάτης. Δεν είναι υπηρεσία ασφαλείας, πιστοποίησης ή επαλήθευσης ταυτότητας και δεν παρέχει νομικές, οικονομικές, επενδυτικές, τραπεζικές ή άλλες επαγγελματικές συμβουλές.',
          ],
        ),
        const LegalDocumentSection(
          heading: '2. Διαθέτης και επικοινωνία',
          paragraphs: <String>[
            'Διαθέτης και δημιουργός: Michael Ntamoulakis. Επικοινωνία (υποστήριξη, απόρρητο, ασφάλεια): mntamoulakis.dev@gmail.com.',
          ],
        ),
        const LegalDocumentSection(
          heading: '3. Αποδοχή',
          paragraphs: <String>[
            'Πριν από τον πρώτο έλεγχο σας ζητείται να διαβάσετε μια σύντομη ενημέρωση. Μπορείτε να διαβάσετε όλα τα νομικά κείμενα πριν αποφασίσετε. Αν δεν συμφωνείτε, μη χρησιμοποιείτε την Εφαρμογή. Η αποδοχή δεν σημαίνει παραίτηση από δικαιώματα που σας δίνει ο νόμος.',
          ],
        ),
        LegalDocumentSection(
          heading: '4. Τι σημαίνουν τα αποτελέσματα',
          paragraphs: <String>[
            'Τα αποτελέσματα είναι αυτόματες προειδοποιητικές ενδείξεις, όχι εγγυήσεις. Μια απάτη μπορεί να μην εντοπιστεί και ένα νόμιμο μήνυμα μπορεί να επισημανθεί. Η διεύθυνση αποστολέα μπορεί να είναι πλαστή. Τα δεδομένα αναφοράς μπορεί να μην είναι επίκαιρα. Λεπτομέρειες: «${l10n.legalDocLimitationsTitle}».',
          ],
        ),
        const LegalDocumentSection(
          heading: '5. Οι αποφάσεις σας',
          paragraphs: <String>[
            'Πριν ενεργήσετε, επιβεβαιώστε ύποπτα ή απρόσμενα αιτήματα μέσω επίσημων στοιχείων επικοινωνίας που βρίσκετε μόνοι σας. Μη δίνετε ποτέ κωδικούς OTP, PIN ή κωδικούς πρόσβασης ως απάντηση σε μήνυμα. Οι αποφάσεις σας παραμένουν δικές σας.',
          ],
        ),
        const LegalDocumentSection(
          heading: '6. Επιτρεπόμενη χρήση',
          paragraphs: <String>[
            'Χρησιμοποιήστε την Εφαρμογή νόμιμα. Μην παρουσιάζετε τα αποτελέσματα ως πιστοποιημένη επαλήθευση.',
          ],
        ),
        const LegalDocumentSection(
          heading: '7. Καμία σχέση με φορείς',
          paragraphs: <String>[
            'Ονόματα οργανισμών, εμπορικά σήματα και ονόματα χώρου αναφέρονται μόνο για ταυτοποίηση και εκπαίδευση· τα δικαιώματα παραμένουν στους δικαιούχους τους. Το Σίγουρα; δεν συνδέεται με τους αναφερόμενους φορείς, δεν έχει την έγκριση ή τη χορηγία τους και δεν ενεργεί για λογαριασμό τους. Η αναγνώριση ενός ονόματος χώρου δεν επιβεβαιώνει τη γνησιότητα μηνύματος, την ταυτότητα αποστολέα, την ασφάλεια ιστοσελίδας ή τη νομιμότητα συναλλαγής.',
          ],
        ),
        LegalDocumentSection(
          heading: '8. Εγγυήσεις και ευθύνη',
          paragraphs: <String>[
            'Ισχύει το έγγραφο «${l10n.legalDocLiabilityTitle}».',
          ],
        ),
        LegalDocumentSection(
          heading: '9. Κώδικας και ονομασία',
          paragraphs: <String>[
            'Βλ. «${l10n.legalDocLicensesTitle}». Η άδεια του κώδικα δεν δίνει δικαίωμα χρήσης της ονομασίας ή του εικονιδίου της Εφαρμογής.',
          ],
        ),
        const LegalDocumentSection(
          heading: '10. Αλλαγές',
          paragraphs: <String>[
            'Αν αλλάξουν ουσιωδώς οι όροι ή η ενημέρωση πρώτης χρήσης, η Εφαρμογή θα σας ζητήσει να τα διαβάσετε ξανά.',
          ],
        ),
        const LegalDocumentSection(
          heading: '11. Εφαρμοστέο δίκαιο',
          paragraphs: <String>[
            'Ελληνικό δίκαιο, με την επιφύλαξη των αναγκαστικών διατάξεων που σας προστατεύουν στη χώρα της συνήθους διαμονής σας.',
          ],
        ),
      ],
    );
  }

  return OfflineLegalDocument(
    id: LegalDocumentId.termsOfUse,
    title: l10n.legalDocTermsTitle,
    subtitle: l10n.legalDocTermsSubtitle,
    versionStatus: _draftStatusEn,
    sections: <LegalDocumentSection>[
      const LegalDocumentSection(
        heading: '1. What the App is',
        paragraphs: <String>[
          'Sigoura is free and open-source software: a free, independent, non-commercial information and education app. On your device, without an internet connection, it checks messages, links and email sender addresses that you paste or type, and highlights known warning signs of scams. It is not a security, certification or identity-verification service and does not give legal, financial, investment, banking or other professional advice.',
        ],
      ),
      const LegalDocumentSection(
        heading: '2. Publisher and contact',
        paragraphs: <String>[
          'Publisher and author: Michael Ntamoulakis. Contact (support, privacy, security): mntamoulakis.dev@gmail.com.',
        ],
      ),
      const LegalDocumentSection(
        heading: '3. Acceptance',
        paragraphs: <String>[
          'Before your first check you are asked to read a short notice. You can read all legal documents before deciding. If you do not agree, do not use the App. Accepting does not mean giving up rights the law gives you.',
        ],
      ),
      LegalDocumentSection(
        heading: '4. What results mean',
        paragraphs: <String>[
          'Results are automated warning indicators, not guarantees. A scam may be missed and a legitimate message may be flagged. A sender address may be forged. Reference data may be out of date. Details: "${l10n.legalDocLimitationsTitle}".',
        ],
      ),
      const LegalDocumentSection(
        heading: '5. Your decisions',
        paragraphs: <String>[
          'Before acting, verify suspicious or unexpected requests through official contact details you find yourself. Never give OTP codes, PINs or passwords in reply to a message. Your decisions remain your own.',
        ],
      ),
      const LegalDocumentSection(
        heading: '6. Permitted use',
        paragraphs: <String>[
          'Use the App lawfully. Do not present results as certified verification.',
        ],
      ),
      const LegalDocumentSection(
        heading: '7. No affiliation',
        paragraphs: <String>[
          'Organization names, trade marks and domain names are referenced only for identification and education; rights remain with their holders. Sigoura is not affiliated with, endorsed or sponsored by, or acting for the referenced organizations. Recognition of a domain name does not confirm message authenticity, sender identity, website safety or transaction legitimacy.',
        ],
      ),
      LegalDocumentSection(
        heading: '8. Warranties and liability',
        paragraphs: <String>[
          'The "${l10n.legalDocLiabilityTitle}" document applies.',
        ],
      ),
      LegalDocumentSection(
        heading: '9. Code and name',
        paragraphs: <String>[
          'See "${l10n.legalDocLicensesTitle}". The code licence gives no right to use the App\'s name or icon.',
        ],
      ),
      const LegalDocumentSection(
        heading: '10. Changes',
        paragraphs: <String>[
          'If these terms or the first-launch notice change materially, the App will ask you to read them again.',
        ],
      ),
      const LegalDocumentSection(
        heading: '11. Governing law',
        paragraphs: <String>[
          'Greek law, without prejudice to mandatory rules that protect you in your country of habitual residence.',
        ],
      ),
    ],
  );
}

OfflineLegalDocument _buildPrivacyPolicy({
  required bool isGreek,
  required AppLocalizations l10n,
}) {
  if (isGreek) {
    return OfflineLegalDocument(
      id: LegalDocumentId.privacyPolicy,
      title: l10n.legalDocPrivacyTitle,
      subtitle: l10n.legalDocPrivacySubtitle,
      versionStatus: _draftStatusEl,
      sections: const <LegalDocumentSection>[
        LegalDocumentSection(
          heading: '1. Σύνοψη',
          paragraphs: <String>[
            'Η Εφαρμογή ελέγχει ό,τι πληκτρολογείτε ή επικολλάτε μόνο στη συσκευή σας. Δεν το αποστέλλει πουθενά και δεν το αποθηκεύει σκόπιμα. Δεν έχει λογαριασμούς, διαφημίσεις, εργαλεία στατιστικών ή παρακολούθησης.',
          ],
        ),
        LegalDocumentSection(
          heading: '2. Επεξεργασία στη συσκευή',
          paragraphs: <String>[
            'Κείμενο, σύνδεσμοι και διεύθυνση αποστολέα επεξεργάζονται προσωρινά στη μνήμη της συσκευής με κανόνες και δεδομένα ενσωματωμένα στην Εφαρμογή. Από τη διεύθυνση αποστολέα, το domain ελέγχεται με τους κανόνες εκτός σύνδεσης· το εμφανιζόμενο όνομα και το τμήμα πριν από το «@» συγκρίνονται μόνο με ονόματα φορέων της λίστας αναφοράς, και το όνομα ελέγχεται αν περιέχει διαφορετική διεύθυνση. Η Εφαρμογή δεν επικοινωνεί με τον αποστολέα ή το domain του και δεν διαβάζει κεφαλίδες email. Ό,τι επικολλάτε μπορεί να αφορά άλλα πρόσωπα· δεν φεύγει από τη συσκευή μέσω της Εφαρμογής.',
          ],
        ),
        LegalDocumentSection(
          heading: '3. Πρόχειρο',
          paragraphs: <String>[
            'Η Εφαρμογή διαβάζει το πρόχειρο μόνο όταν το ζητήσετε (κουμπί επικόλλησης ή επικόλληση του συστήματος). Δεν το παρακολουθεί αυτόματα. Το iOS μπορεί να ζητήσει άδεια σε ορισμένους τρόπους επικόλλησης.',
          ],
        ),
        LegalDocumentSection(
          heading: '4. Καθαρισμός πεδίων',
          paragraphs: <String>[
            'Τα πεδία αδειάζουν όταν υποβάλλετε έλεγχο, πατάτε «Καθαρισμός», ακυρώνετε, ξεκινάτε «Νέο έλεγχο» ή δεν αποδέχεστε την ενημέρωση. Μετά το «Καθαρισμός», η συνήθης αναίρεση (Undo) μπορεί να επαναφέρει το κείμενο μόνο όσο μένετε στην ίδια οθόνη. Τα αποτελέσματα δεν εμφανίζουν ό,τι ελέγξατε και τίποτα δεν επανέρχεται μετά από επανεκκίνηση.',
          ],
        ),
        LegalDocumentSection(
          heading: '5. Τι αποθηκεύεται',
          paragraphs: <String>[
            'Μόνο τρεις ρυθμίσεις, χωρίς περιεχόμενο: αν αποδεχτήκατε την ενημέρωση, ποια έκδοσή της και τη γλώσσα εμφάνισης. Χρειάζονται για τη λειτουργία που ζητήσατε και διαγράφονται μαζί με την Εφαρμογή.',
          ],
        ),
        LegalDocumentSection(
          heading: '6. Όρια εκτός Εφαρμογής',
          paragraphs: <String>[
            'Η Εφαρμογή δεν ελέγχει τη συμπεριφορά του συστήματος ή άλλων εφαρμογών, όπως πληκτρολόγια τρίτων, ιστορικό ή συγχρονισμό προχείρου, εικόνες στην εναλλαγή εφαρμογών, αντίγραφα ασφαλείας, τη διαχείριση μνήμης (δεν μπορεί να εγγυηθεί φυσική διαγραφή από τη μνήμη) ή πρόσβαση σε ξεκλείδωτη ή παραβιασμένη συσκευή. Ζητά από το πληκτρολόγιο να μη μαθαίνει λέξεις· το πληκτρολόγιο μπορεί να μην το τηρήσει.',
          ],
        ),
        LegalDocumentSection(
          heading: '7. Apple',
          paragraphs: <String>[
            'Η Apple επεξεργάζεται δεδομένα λογαριασμού και λήψης με δική της ευθύνη. Η ίδια η Εφαρμογή δεν αποστέλλει αναφορές σφαλμάτων ή στατιστικά χρήσης.',
          ],
        ),
        LegalDocumentSection(
          heading: '8. Αν επικοινωνήσετε μαζί μας',
          paragraphs: <String>[
            'Αν στείλετε email, επεξεργαζόμαστε τη διεύθυνσή σας, το όνομα αν το δώσετε και το περιεχόμενο του μηνύματος, για να απαντήσουμε και να εξετάσουμε αναφορές σφαλμάτων ή ασφαλείας, με βάση το έννομο συμφέρον (άρθρο 6 παρ. 1 στ΄ ΓΚΠΔ). Έχετε δικαίωμα πρόσβασης, διόρθωσης, διαγραφής, περιορισμού και εναντίωσης, και δικαίωμα καταγγελίας στην Αρχή Προστασίας Δεδομένων (www.dpa.gr). Μη στέλνετε πραγματικά προσωπικά μηνύματα, κωδικούς ή στοιχεία καρτών.',
            'Υπεύθυνος επεξεργασίας: Michael Ntamoulakis. Επικοινωνία: mntamoulakis.dev@gmail.com. Τα email λαμβάνονται μέσω της υπηρεσίας Gmail της Google, η οποία είναι αποδέκτης τους. Η Google μπορεί να επεξεργάζεται και να αποθηκεύει δεδομένα και σε χώρες εκτός του Ευρωπαϊκού Οικονομικού Χώρου, όπως οι Ηνωμένες Πολιτείες, σύμφωνα με τους δικούς της όρους και την πολιτική απορρήτου της. Διατηρούμε την αλληλογραφία έως 90 ημέρες μετά τη διευθέτηση του θέματος, εκτός αν μεγαλύτερη διατήρηση δικαιολογείται από νομική υποχρέωση ή από τεκμηριωμένη ανάγκη ασφάλειας.',
          ],
        ),
        LegalDocumentSection(
          heading: '9. Ιστοσελίδα',
          paragraphs: <String>[
            'Αν δημοσιευθεί ιστοσελίδα του έργου, η επίσκεψη σε αυτήν θα διέπεται από τη δική της σημείωση απορρήτου.',
          ],
        ),
        LegalDocumentSection(
          heading: '10. Αλλαγές',
          paragraphs: <String>[
            'Ουσιώδεις αλλαγές θα εμφανίζονται με νέα έκδοση και ημερομηνία ισχύος.',
          ],
        ),
      ],
    );
  }

  return OfflineLegalDocument(
    id: LegalDocumentId.privacyPolicy,
    title: l10n.legalDocPrivacyTitle,
    subtitle: l10n.legalDocPrivacySubtitle,
    versionStatus: _draftStatusEn,
    sections: const <LegalDocumentSection>[
      LegalDocumentSection(
        heading: '1. Summary',
        paragraphs: <String>[
          'The App checks what you type or paste only on your device. It does not send it anywhere and does not intentionally store it. It has no accounts, advertising, analytics or tracking tools.',
        ],
      ),
      LegalDocumentSection(
        heading: '2. Processing on your device',
        paragraphs: <String>[
          'Text, links and a sender address are processed temporarily in device memory using rules and data bundled with the App. For a sender address, the domain is checked with the offline rules; the display name and the part before the "@" are only compared with organization names in the reference list, and the display name is checked for a different address. The App never contacts the sender or its domain and does not read email headers. What you paste may relate to other people; it does not leave your device through the App.',
        ],
      ),
      LegalDocumentSection(
        heading: '3. Clipboard',
        paragraphs: <String>[
          'The App reads the clipboard only when you ask (a paste button or the system paste). It never monitors it automatically. iOS may ask for permission for some paste methods.',
        ],
      ),
      LegalDocumentSection(
        heading: '4. Clearing fields',
        paragraphs: <String>[
          'Fields are emptied when you submit a check, tap Clear, cancel, start a New Check or decline the notice. After Clear, the standard Undo can restore the text only while you stay on the same screen. Results never show what you checked, and nothing is restored after a restart.',
        ],
      ),
      LegalDocumentSection(
        heading: '5. What is stored',
        paragraphs: <String>[
          'Only three settings, with no content: whether you accepted the notice, which version, and the display language. They are needed for the function you requested and are deleted with the App.',
        ],
      ),
      LegalDocumentSection(
        heading: '6. Limits outside the App',
        paragraphs: <String>[
          'The App cannot control the operating system or other apps, such as third-party keyboards, clipboard history or syncing, app-switcher snapshots, backups, memory management (it cannot guarantee physical erasure from memory), or access to an unlocked or compromised device. It asks the keyboard not to learn words; a keyboard may ignore this.',
        ],
      ),
      LegalDocumentSection(
        heading: '7. Apple',
        paragraphs: <String>[
          'Apple processes account and download data under its own responsibility. The App itself does not send crash reports or usage statistics.',
        ],
      ),
      LegalDocumentSection(
        heading: '8. If you contact us',
        paragraphs: <String>[
          'If you send an email, we process your address, your name if given and your message, to reply and to look into bug or security reports, on the basis of legitimate interest (GDPR Art. 6(1)(f)). You have the rights of access, rectification, erasure, restriction and objection, and may complain to the Hellenic Data Protection Authority (www.dpa.gr). Please do not send real personal messages, passwords or card details.',
          'Controller: Michael Ntamoulakis. Contact: mntamoulakis.dev@gmail.com. Emails are received through Google\'s Gmail service, which is a recipient of them. Google may process and store data in countries outside the European Economic Area, such as the United States, under its own terms and privacy policy. We keep correspondence for up to 90 days after the matter is resolved, unless longer retention is justified by a legal obligation or a documented security need.',
        ],
      ),
      LegalDocumentSection(
        heading: '9. Website',
        paragraphs: <String>[
          'If a project website is published, visits to it will be covered by its own privacy notice.',
        ],
      ),
      LegalDocumentSection(
        heading: '10. Changes',
        paragraphs: <String>[
          'Material changes will be shown with a new version and effective date.',
        ],
      ),
    ],
  );
}

OfflineLegalDocument _buildLimitationOfLiability({
  required bool isGreek,
  required AppLocalizations l10n,
}) {
  if (isGreek) {
    return OfflineLegalDocument(
      id: LegalDocumentId.limitationOfLiability,
      title: l10n.legalDocLiabilityTitle,
      subtitle: l10n.legalDocLiabilitySubtitle,
      versionStatus: _draftStatusEl,
      sections: const <LegalDocumentSection>[
        LegalDocumentSection(
          heading: '1. Σκοπός',
          paragraphs: <String>[
            'Το Σίγουρα; διατίθεται δωρεάν για ενημέρωση, εκπαίδευση και ευαισθητοποίηση. Είναι ελεύθερο λογισμικό ανοικτού κώδικα και δεν παρέχει επαγγελματικές υπηρεσίες ή συμβουλές. Τα αποτελέσματά του είναι αυτόματες προειδοποιητικές ενδείξεις που βασίζονται σε ενσωματωμένους κανόνες και δεδομένα αναφοράς. Δεν αποτελούν εξατομικευμένη συμβουλή, πιστοποίηση ασφάλειας ή επιβεβαίωση ότι ένα μήνυμα, ένας αποστολέας ή μια ιστοσελίδα είναι γνήσια ή ασφαλή.',
          ],
        ),
        LegalDocumentSection(
          heading: '2. Εγγυήσεις και ευθύνη',
          paragraphs: <String>[
            'Η χρήση της εφαρμογής γίνεται με αποκλειστική ευθύνη του χρήστη. Η εφαρμογή παρέχεται χωρίς εγγυήσεις. Ο δημιουργός και ο εκδότης δεν φέρουν ευθύνη για συνέπειες από τη χρήση της.',
          ],
        ),
        LegalDocumentSection(
          heading: '3. Οι αποφάσεις σας',
          paragraphs: <String>[
            'Οι αποφάσεις για ένα μήνυμα, έναν σύνδεσμο, έναν αποστολέα, μια πληρωμή ή έναν κωδικό παραμένουν δικές σας. Πριν ενεργήσετε, επιβεβαιώστε ύποπτα ή απρόσμενα αιτήματα ανεξάρτητα, μέσω επίσημων στοιχείων επικοινωνίας που βρίσκετε μόνοι σας.',
          ],
        ),
        LegalDocumentSection(
          heading: '4. Διάθεση της Εφαρμογής',
          paragraphs: <String>[
            'Δεν αναλαμβάνεται υποχρέωση ενημέρωσης, συντήρησης, υποστήριξης ή διαρκούς διάθεσης της Εφαρμογής.',
          ],
        ),
      ],
    );
  }

  return OfflineLegalDocument(
    id: LegalDocumentId.limitationOfLiability,
    title: l10n.legalDocLiabilityTitle,
    subtitle: l10n.legalDocLiabilitySubtitle,
    versionStatus: _draftStatusEn,
    sections: const <LegalDocumentSection>[
      LegalDocumentSection(
        heading: '1. Purpose',
        paragraphs: <String>[
          'Sigoura is provided free of charge for information, education and awareness. It is free and open-source software and does not provide professional services or advice. Its results are automated warning indicators based on bundled rules and reference data. They are not personalised advice, a security certification or confirmation that a message, sender or website is genuine or safe.',
        ],
      ),
      LegalDocumentSection(
        heading: '2. Warranties and liability',
        paragraphs: <String>[
          "Use of the application is at the user's sole risk. The application is provided without warranties. The author and publisher shall not be liable for any consequences arising from its use.",
        ],
      ),
      LegalDocumentSection(
        heading: '3. Your decisions',
        paragraphs: <String>[
          'Decisions about a message, link, sender, payment or code remain your own. Before acting, verify suspicious or unexpected requests independently through official contact details you find yourself.',
        ],
      ),
      LegalDocumentSection(
        heading: '4. Availability of the App',
        paragraphs: <String>[
          'No undertaking is given to update, maintain, support or keep the App available.',
        ],
      ),
    ],
  );
}

OfflineLegalDocument _buildOpenSourceLicenses({
  required bool isGreek,
  required AppLocalizations l10n,
}) {
  if (isGreek) {
    return OfflineLegalDocument(
      id: LegalDocumentId.openSourceLicenses,
      title: l10n.legalDocLicensesTitle,
      subtitle: l10n.legalDocLicensesSubtitle,
      versionStatus: _draftStatusEl,
      sections: const <LegalDocumentSection>[
        LegalDocumentSection(
          heading: '1. Κώδικας',
          paragraphs: <String>[
            'Copyright 2026 Michael Ntamoulakis. Το Σίγουρα; είναι ελεύθερο λογισμικό ανοικτού κώδικα. Ο κώδικας της Εφαρμογής διατίθεται με την άδεια Apache License 2.0 και ο πηγαίος κώδικας δημοσιεύεται με την πρώτη επίσημη κυκλοφορία της έκδοσης 1.0.',
          ],
        ),
        LegalDocumentSection(
          heading: '2. Ονομασία και εικονίδιο',
          paragraphs: <String>[
            'Η Apache License 2.0 δεν παρέχει δικαίωμα χρήσης των ονομασιών «Σίγουρα;» και «Sigoura» ή του εικονιδίου (άρθρο 6 της άδειας). Τροποποιημένες εκδόσεις μπορούν να διανέμονται σύμφωνα με την άδεια, αλλά όχι με την επίσημη ονομασία ή το εικονίδιο, ούτε ως επίσημη Εφαρμογή. Τα εκδοτικά κείμενα, τα στοιχεία ταυτότητας και το προωθητικό υλικό δεν καλύπτονται από την άδεια του κώδικα.',
          ],
        ),
        LegalDocumentSection(
          heading: '3. Εκδόσεις στοιχείων της Εφαρμογής',
          paragraphs: <String>[
            'Μηχανή ελέγχου 0.6.0 · Κανόνες 1.1.1 · Λίστα αναφοράς φορέων 1.3.0 (σχήμα 1.2.0· 89 φορείς, 238 ακριβείς διευθύνσεις, 12 τράπεζες) · Στοιχεία αποστολέων 1.1.0 (14 καταγεγραμμένα domain email).',
          ],
        ),
        LegalDocumentSection(
          heading: '4. Δεδομένα του έργου',
          paragraphs: <String>[
            'Τα δεδομένα αναφοράς του έργου περιλαμβάνονται στην Εφαρμογή:',
          ],
          bullets: <String>[
            'Κανόνες ελέγχου — Apache License 2.0.',
            'Λίστα αναφοράς φορέων — ανεξάρτητα καταρτισμένη από δημόσιες πηγές που καταγράφονται για κάθε εγγραφή. Η συλλογή του έργου διατίθεται με την άδεια CC BY 4.0.',
            'Στοιχεία αποστολέων — domain email που δημοσιεύουν οι ίδιοι οι φορείς στις σελίδες τους. Η συλλογή του έργου διατίθεται με την άδεια CC BY 4.0.',
            'Η άδεια CC BY 4.0 καλύπτει μόνο την επιλογή, τη διάταξη και τις περιγραφές του έργου και δεν παραχωρεί δικαιώματα σε ονόματα, εμπορικά σήματα, ονόματα τομέα ή σελίδες πηγών τρίτων. Ονόματα και διευθύνσεις φορέων αναφέρονται μόνο για ταυτοποίηση και εκπαίδευση· τα δικαιώματα τρίτων παραμένουν στους δικαιούχους τους. Η Εφαρμογή δεν συνδέεται με τους φορείς ούτε έχει την έγκρισή τους.',
            'Μια επίσημη διεύθυνση στη λίστα δεν αποδεικνύει ότι ένα μήνυμα προέρχεται πράγματι από τον φορέα.',
          ],
        ),
        LegalDocumentSection(
          heading: '5. Δεδομένα τρίτων',
          paragraphs: <String>[
            'Τα δεδομένα τρίτων παρέχονται με τους όρους των αδειών τους:',
          ],
          bullets: <String>[
            'Public Suffix List (snapshot 2026-11-25) — Mozilla Public License 2.0 · publicsuffix.org · περιλαμβάνεται αμετάβλητο.',
            'Unicode confusables (UTS #39), Unicode 18.0.0 — Unicode License v3 · unicode.org · περιλαμβάνεται παράγωγη εξαγωγή.',
          ],
        ),
        LegalDocumentSection(
          heading: '6. Λογισμικό τρίτων',
          paragraphs: <String>[
            'Το λογισμικό τρίτων παρέχεται με τους όρους των αδειών του:',
          ],
          bullets: <String>[
            'Flutter και Dart SDK (μαζί με flutter_localizations, intl, characters, collection, meta, path) — BSD-3-Clause.',
            'vector_math — BSD-3-Clause, με τμήμα κώδικα υπό την άδεια zlib.',
            'material_color_utilities, clock — Apache License 2.0.',
            'punycoder 0.3.0 — MIT.',
            'unorm_dart 0.3.3 — MIT.',
            'Γραμματοσειρά Material Icons (μέσω Flutter SDK) — Creative Commons Attribution 4.0.',
            'Τα πλήρη κείμενα και οι σημειώσεις των αδειών εμφανίζονται, χωρίς σύνδεση, με το κουμπί «Προβολή αδειών τρίτων» παρακάτω.',
          ],
        ),
      ],
    );
  }

  return OfflineLegalDocument(
    id: LegalDocumentId.openSourceLicenses,
    title: l10n.legalDocLicensesTitle,
    subtitle: l10n.legalDocLicensesSubtitle,
    versionStatus: _draftStatusEn,
    sections: const <LegalDocumentSection>[
      LegalDocumentSection(
        heading: '1. Code',
        paragraphs: <String>[
          'Copyright 2026 Michael Ntamoulakis. Sigoura is free and open-source software. The App\'s code is licensed under the Apache License 2.0, and the source code is published with the first official release of version 1.0.',
        ],
      ),
      LegalDocumentSection(
        heading: '2. Name and icon',
        paragraphs: <String>[
          'The Apache License 2.0 does not grant permission to use the names "Σίγουρα;" and "Sigoura" or the icon (section 6 of the licence). Modified versions may be distributed under the licence, but not under the official name or icon, or as the official App. Editorial content, brand assets and promotional material are not covered by the code licence.',
        ],
      ),
      LegalDocumentSection(
        heading: '3. Component versions',
        paragraphs: <String>[
          'Engine 0.6.0 · Rules 1.1.1 · Organization reference list 1.3.0 (schema 1.2.0; 89 organizations, 238 exact hosts, 12 banks) · Sender reference data 1.1.0 (14 documented email domains).',
        ],
      ),
      LegalDocumentSection(
        heading: '4. Project data',
        paragraphs: <String>[
          'The project\'s reference data are included in the App:',
        ],
        bullets: <String>[
          'Detection rules — Apache License 2.0.',
          'Organization reference list — independently curated from public sources recorded for each entry. The project\'s compilation is licensed under CC BY 4.0.',
          'Sender reference data — email domains that the organizations publish on their own pages. The project\'s compilation is licensed under CC BY 4.0.',
          'CC BY 4.0 covers only the project\'s own selection, arrangement and descriptions and grants no rights in third-party names, trade marks, domain names or source pages. Organization names and addresses are referenced only for identification and education; third-party rights remain with their holders. The App is not affiliated with or endorsed by these organizations.',
          'An official address in the list does not prove that a message really comes from the organization.',
        ],
      ),
      LegalDocumentSection(
        heading: '5. Third-party data',
        paragraphs: <String>[
          'Third-party data are provided under their licence terms:',
        ],
        bullets: <String>[
          'Public Suffix List (snapshot 2026-11-25) — Mozilla Public License 2.0 · publicsuffix.org · included unmodified.',
          'Unicode confusables (UTS #39), Unicode 18.0.0 — Unicode License v3 · unicode.org · a derived extraction is included.',
        ],
      ),
      LegalDocumentSection(
        heading: '6. Third-party software',
        paragraphs: <String>[
          'Third-party software is provided under its licence terms:',
        ],
        bullets: <String>[
          'Flutter and Dart SDK (including flutter_localizations, intl, characters, collection, meta, path) — BSD-3-Clause.',
          'vector_math — BSD-3-Clause, with part of the code under the zlib licence.',
          'material_color_utilities, clock — Apache License 2.0.',
          'punycoder 0.3.0 — MIT.',
          'unorm_dart 0.3.3 — MIT.',
          'Material Icons font (via the Flutter SDK) — Creative Commons Attribution 4.0.',
          'The full licence texts and notices are available offline through the "View third-party licences" button below.',
        ],
      ),
    ],
  );
}

OfflineLegalDocument _buildVulnerabilityDisclosure({
  required bool isGreek,
  required AppLocalizations l10n,
}) {
  if (isGreek) {
    return OfflineLegalDocument(
      id: LegalDocumentId.vulnerabilityDisclosure,
      title: l10n.legalDocSecurityTitle,
      subtitle: l10n.legalDocSecuritySubtitle,
      versionStatus: _draftStatusEl,
      sections: const <LegalDocumentSection>[
        LegalDocumentSection(
          heading: '1. Τι μας ενδιαφέρει',
          paragraphs: <String>[
            'Αναφορές για αιτήματα δικτύου ή αποθήκευση κειμένου χρήστη, καταρρεύσεις ή υπερβολική καθυστέρηση με ειδική είσοδο, παρακάμψεις του ελέγχου (για παράδειγμα Punycode, ομογλυφικά, «@», χαρακτήρες κατεύθυνσης), ανακρίβειες στα δεδομένα αναφοράς και παράκαμψη της ενημέρωσης πρώτης χρήσης.',
          ],
        ),
        LegalDocumentSection(
          heading: '2. Πώς να αναφέρετε',
          paragraphs: <String>[
            'Ιδιωτικά, όχι σε δημόσιο ζήτημα. Στείλτε email στο mntamoulakis.dev@gmail.com. Περιλάβετε τις εκδόσεις της Εφαρμογής και του λειτουργικού, περιγραφή και βήματα αναπαραγωγής. Χρησιμοποιήστε μόνο συνθετικά παραδείγματα· μη στέλνετε πραγματικά μηνύματα, κωδικούς ή στοιχεία άλλων προσώπων.',
          ],
        ),
        LegalDocumentSection(
          heading: '3. Τι να περιμένετε',
          paragraphs: <String>[
            'Το έργο είναι δωρεάν και μη εμπορικό. Οι αναφορές εξετάζονται όσο το επιτρέπουν οι δυνατότητες του έργου, χωρίς δεσμευτικές προθεσμίες. Με τη συναίνεσή σας μπορούμε να σας αναφέρουμε στις σημειώσεις έκδοσης.',
          ],
        ),
        LegalDocumentSection(
          heading: '4. Έρευνα καλής πίστης',
          paragraphs: <String>[
            'Η Εφαρμογή δεν έχει διακομιστές. Έρευνα στο δικό σας αντίγραφο, με συνθετικά δεδομένα και χωρίς πρόσβαση σε συστήματα ή δεδομένα τρίτων, είναι ευπρόσδεκτη και δεν σκοπεύουμε να κινηθούμε νομικά εναντίον της. Η δήλωση αυτή δεν εξουσιοδοτεί ενέργειες σε συστήματα τρίτων.',
          ],
        ),
      ],
    );
  }

  return OfflineLegalDocument(
    id: LegalDocumentId.vulnerabilityDisclosure,
    title: l10n.legalDocSecurityTitle,
    subtitle: l10n.legalDocSecuritySubtitle,
    versionStatus: _draftStatusEn,
    sections: const <LegalDocumentSection>[
      LegalDocumentSection(
        heading: '1. What we are interested in',
        paragraphs: <String>[
          'Reports about network requests or storage of user text, crashes or excessive delay with crafted input, detection bypasses (for example Punycode, homoglyphs, "@", direction characters), inaccuracies in the reference data, and bypassing the first-launch notice.',
        ],
      ),
      LegalDocumentSection(
        heading: '2. How to report',
        paragraphs: <String>[
          'Privately, not in a public issue. Email mntamoulakis.dev@gmail.com. Include the App and operating-system versions, a description and reproduction steps. Use synthetic examples only; do not send real messages, codes or other people\'s data.',
        ],
      ),
      LegalDocumentSection(
        heading: '3. What to expect',
        paragraphs: <String>[
          'The project is free and non-commercial. Reports are looked at as the project\'s capacity allows, without binding deadlines. With your consent we can credit you in the release notes.',
        ],
      ),
      LegalDocumentSection(
        heading: '4. Good-faith research',
        paragraphs: <String>[
          'The App has no servers. Research on your own copy, with synthetic data and without accessing third-party systems or data, is welcome, and we do not intend to take legal action against it. This statement does not authorize actions on third-party systems.',
        ],
      ),
    ],
  );
}
