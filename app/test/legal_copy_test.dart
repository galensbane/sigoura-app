// Final bilingual legal copy: simplified liability statement,
// disclaimer 1.1.0.
//
// The approved seven-section disclaimer is shown on S1 and reproduced in the
// in-app User Disclaimer document. The final publication values are present,
// the preliminary notices are gone, and every document carries the accepted
// effective-date wording. Users who accepted `1.0.0` (or `1.0.0-draft`) are
// asked again.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sigoura_app/core/app_preferences.dart';
import 'package:sigoura_app/core/engine_session.dart';
import 'package:sigoura_app/features/disclaimer/disclaimer_screen.dart';
import 'package:sigoura_app/features/legal/offline_legal_documents.dart';
import 'package:sigoura_app/l10n/generated/app_localizations.dart';
import 'package:sigoura_app/main.dart';
import 'package:sigoura_engine/sigoura_engine.dart';

import 'sender_test_support.dart';

class _IdleService implements AnalysisExecutionService {
  @override
  Future<VerifiedEngineSession> initialize() async => readyFakeSession();

  @override
  Future<AnalysisResult> analyzeBounded(
    AnalysisRequest request, {
    required VerifiedEngineSession session,
    AnalysisCancellationToken? cancellationToken,
  }) => Completer<AnalysisResult>().future;
}

const String _contact = 'mntamoulakis.dev@gmail.com';
const String _publisher = 'Michael Ntamoulakis';

// The approved liability statement, reproduced exactly.
const Map<String, String> _liabilityStatement = <String, String>{
  'el':
      'Η χρήση της εφαρμογής γίνεται με αποκλειστική ευθύνη του χρήστη. '
      'Η εφαρμογή παρέχεται χωρίς εγγυήσεις. Ο δημιουργός και ο εκδότης δεν '
      'φέρουν ευθύνη για συνέπειες από τη χρήση της.',
  'en':
      "Use of the application is at the user's sole risk. The application is "
      'provided without warranties. The author and publisher shall not be '
      'liable for any consequences arising from its use.',
};

AppLocalizations _l10n(String code) => lookupAppLocalizations(Locale(code));

List<OfflineLegalDocument> _docs(String code) =>
    buildOfflineLegalDocuments(locale: Locale(code), l10n: _l10n(code));

OfflineLegalDocument _doc(String code, LegalDocumentId id) =>
    _docs(code).singleWhere((OfflineLegalDocument d) => d.id == id);

String _text(OfflineLegalDocument d) => <String>[
  d.versionStatus,
  for (final LegalDocumentSection s in d.sections) ...<String>[
    s.heading,
    ...s.paragraphs,
    ...s.bullets,
  ],
].join('\n');

void main() {
  test('disclaimer version 1.1.0 is active', () {
    expect(kCurrentDisclaimerVersion, '1.1.0');
  });

  for (final String code in <String>['el', 'en']) {
    final bool el = code == 'el';
    group('[$code]', () {
      final AppLocalizations l10n = _l10n(code);

      test('notice has the seven approved sections in order', () {
        final List<({String title, String body})> sections = disclaimerSections(
          l10n,
        );
        expect(sections, hasLength(7));
        for (int i = 0; i < 7; i++) {
          expect(sections[i].title, startsWith('${i + 1}. '));
          expect(sections[i].body.trim(), isNotEmpty);
        }
        expect(l10n.disclaimerSection4Body, _liabilityStatement[code]);
        // The detection-limit sentences stay in the notice.
        expect(
          l10n.disclaimerSection3Body,
          el
              ? startsWith('Η εφαρμογή ενδέχεται να μην αναγνωρίσει μια απάτη')
              : startsWith('The app may fail to recognise a scam'),
        );
        expect(
          l10n.disclaimerSection5Body,
          el
              ? startsWith('Ο χρήστης οφείλει να αξιολογεί ανεξάρτητα')
              : startsWith('Users must independently assess'),
        );
        // The optional statutory-rights sentence is not in the notice.
        final String all = sections
            .map((s) => '${s.title}\n${s.body}')
            .join('\n');
        expect(
          all,
          isNot(
            contains(
              el ? 'Τα δικαιώματά σας από τον νόμο' : 'Your statutory rights',
            ),
          ),
        );
      });

      test('User Disclaimer document reproduces the notice verbatim', () {
        final String doc = _text(_doc(code, LegalDocumentId.userDisclaimer));
        for (final ({String title, String body}) s in disclaimerSections(
          l10n,
        )) {
          expect(doc, contains(s.title));
          for (final String p in s.body.split('\n\n')) {
            expect(doc, contains(p));
          }
        }
        expect(doc, contains(l10n.disclaimerLegalAvailability));
        expect(doc, contains(l10n.disclaimerContinueStatement));
      });

      test('final publication values are present and nothing is pending', () {
        final String terms = _text(_doc(code, LegalDocumentId.termsOfUse));
        final String privacy = _text(_doc(code, LegalDocumentId.privacyPolicy));
        final String security = _text(
          _doc(code, LegalDocumentId.vulnerabilityDisclosure),
        );
        for (final String t in <String>[terms, privacy, security]) {
          expect(t, contains(_contact));
        }
        expect(terms, contains(_publisher));
        expect(privacy, contains(_publisher));
        expect(privacy, contains('Gmail'));
        expect(privacy, contains(el ? '90 ημέρες' : '90 days'));
        for (final OfflineLegalDocument d in _docs(code)) {
          final String t = _text(d);
          expect(t, isNot(contains('[')), reason: '${d.id}');
          expect(
            t,
            isNot(contains(el ? 'σε αυτό το προσχέδιο' : 'in this draft')),
            reason: '${d.id}',
          );
          expect(
            t,
            isNot(contains(el ? 'ΠΡΟΚΑΤΑΡΚΤΙΚΟ' : 'PRELIMINARY')),
            reason: '${d.id}',
          );
        }
      });

      test('every document carries the accepted effective-date wording', () {
        for (final OfflineLegalDocument d in _docs(code)) {
          expect(
            d.versionStatus,
            endsWith(
              el
                  ? 'Ισχύει από την πρώτη επίσημη κυκλοφορία της έκδοσης 1.0.'
                  : 'Effective from the first official release of version 1.0.',
            ),
          );
        }
        expect(
          _doc(code, LegalDocumentId.userDisclaimer).versionStatus,
          contains('1.1.0'),
        );
      });

      test('open-source statements are consistent', () {
        final String marker = el
            ? 'ελεύθερο λογισμικό ανοικτού κώδικα'
            : 'free and open-source software';
        expect(l10n.disclaimerSection1Body, contains(marker));
        for (final LegalDocumentId id in <LegalDocumentId>[
          LegalDocumentId.termsOfUse,
          LegalDocumentId.limitationOfLiability,
          LegalDocumentId.openSourceLicenses,
        ]) {
          expect(_text(_doc(code, id)), contains(marker), reason: '$id');
        }
        expect(
          _text(_doc(code, LegalDocumentId.openSourceLicenses)),
          isNot(contains(el ? 'δεν είναι ακόμη' : 'not yet publicly')),
        );
      });

      test('liability document uses the approved statement, without '
          'enumerated exceptions or section references', () {
        final OfflineLegalDocument liability = _doc(
          code,
          LegalDocumentId.limitationOfLiability,
        );
        expect(liability.sections, hasLength(4));
        // The subtitle describes the remaining
        // sections and no longer names the removed statutory-rights section.
        expect(
          liability.subtitle,
          el
              ? 'Όρια ευθύνης και εγγυήσεων, ανεξάρτητη επαλήθευση και διάθεση της εφαρμογής.'
              : 'Limits of liability and warranties, independent verification, and availability of the app.',
        );
        expect(
          liability.subtitle,
          isNot(
            contains(el ? 'δικαιώματά σας από τον νόμο' : 'statutory rights'),
          ),
        );
        expect(
          liability.sections[1].paragraphs.single,
          _liabilityStatement[code],
        );
        for (final OfflineLegalDocument d in _docs(code)) {
          final String t = _text(d);
          for (final String removed
              in el
                  ? <String>[
                      'ενότητας 5',
                      'δόλο',
                      'βαριά αμέλεια',
                      'βλάβη της ζωής',
                      'μέγιστο βαθμό',
                    ]
                  : <String>[
                      'section 5',
                      'intent or gross negligence',
                      'injury to life',
                      'maximum extent',
                    ]) {
            expect(t, isNot(contains(removed)), reason: '${d.id}: $removed');
          }
        }
        // Free, non-commercial, no professional advice: preserved.
        expect(
          _text(liability),
          contains(
            el
                ? 'δεν παρέχει επαγγελματικές υπηρεσίες ή συμβουλές'
                : 'does not provide professional services or advice',
          ),
        );
      });
    });
  }

  testWidgets('S1 shows the seven sections without a preliminary banner; '
      'accepting stores 1.1.0', (WidgetTester tester) async {
    final InMemoryPreferencesStore store = InMemoryPreferencesStore(
      initialValues: <String, Object?>{kPrefSelectedLocale: 'el'},
    );
    await tester.pumpWidget(
      SigouraApp(preferencesStore: store, analysisService: _IdleService()),
    );
    await tester.pumpAndSettle();
    final AppLocalizations l10n = _l10n('el');
    expect(find.byType(DisclaimerScreen), findsOneWidget);
    expect(
      find.textContaining('Προκαταρκτικό', skipOffstage: false),
      findsNothing,
    );
    for (final ({String title, String body}) s in disclaimerSections(l10n)) {
      expect(find.text(s.title, skipOffstage: false), findsOneWidget);
    }
    expect(
      find.text('Έκδοση ενημέρωσης: 1.1.0', skipOffstage: false),
      findsOneWidget,
    );
    final Finder accept = find.byKey(DisclaimerScreen.acceptButtonKey);
    await tester.ensureVisible(accept);
    await tester.pumpAndSettle();
    await tester.tap(accept);
    await tester.pumpAndSettle();
    expect(find.byType(DisclaimerScreen), findsNothing);
    expect(store.rawStorage[kPrefDisclaimerAcceptedVersion], '1.1.0');
  });

  testWidgets('an acceptance of 1.0.0 is not valid for 1.1.0: the gate '
      'reappears with the version-update notice', (WidgetTester tester) async {
    final InMemoryPreferencesStore store = InMemoryPreferencesStore(
      initialValues: <String, Object?>{
        kPrefDisclaimerAccepted: true,
        kPrefDisclaimerAcceptedVersion: '1.0.0',
        kPrefSelectedLocale: 'en',
      },
    );
    await tester.pumpWidget(
      SigouraApp(preferencesStore: store, analysisService: _IdleService()),
    );
    await tester.pumpAndSettle();
    expect(find.byType(DisclaimerScreen), findsOneWidget);
    expect(find.text('The notice has changed'), findsOneWidget);
    final Finder accept = find.byKey(DisclaimerScreen.acceptButtonKey);
    await tester.ensureVisible(accept);
    await tester.pumpAndSettle();
    await tester.tap(accept);
    await tester.pumpAndSettle();
    expect(find.byType(DisclaimerScreen), findsNothing);
    expect(store.rawStorage[kPrefDisclaimerAcceptedVersion], '1.1.0');
  });
}
