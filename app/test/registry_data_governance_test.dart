// AC-REG-13 production data governance.
//
// Recomputes the rules from the raw bundled JSON with the bundled PSL and
// the engine's ProseNormalizer, independently of the registry loader. Pure
// data checks: nothing is opened, resolved or contacted.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sigoura_app/core/engine_session.dart';
import 'package:sigoura_app/core/sender/sender_domain_dataset.dart';
import 'package:sigoura_engine/sigoura_engine.dart';

/// Provisional mailbox address domains (initial list).
const List<String> kMailboxDomains = <String>[
  'gmail.com',
  'googlemail.com',
  'outlook.com',
  'hotmail.com',
  'live.com',
  'msn.com',
  'yahoo.com',
  'yahoo.gr',
  'icloud.com',
  'me.com',
  'mac.com',
  'aol.com',
  'proton.me',
  'protonmail.com',
  'gmx.com',
  'gmx.net',
  // Governance test vocabulary only; runtime lists unchanged.
  'myyahoo.com',
];

/// Frozen legacy baseline exceptions (design section 8.6). Expected empty.
const List<String> kLegacySenderRowExceptions = <String>[];
const List<String> kLegacyEligibleTargetExceptions = <String>[];
const List<String> kLegacyMailboxHostExceptions = <String>[];

/// Approved category vocabulary: the original 11 plus six added
/// categories.
const Set<String> kApprovedCategories = <String>{
  'banking',
  'courier',
  'financial-authority',
  'food-delivery',
  'government',
  'health',
  'marketplace',
  'payments',
  'retail',
  'social-messaging',
  'streaming',
  'technology-accounts',
  'telecom',
  'tolls',
  'transport',
  'travel',
  'utility',
};

/// Recognition-only (R) hosts: exact hosts that are neither full identity nor
/// full-host-only targets, so they contribute no comparison targets.
const Set<String> kRecognitionOnlyHosts = <String>{
  'tbibank.bg',
  'tbibank.com',
  'www.bankofkarditsa.gr',
  'www.epirusbank.com',
  'www.courier.gr',
};

void main() {
  final PublicSuffixList psl = PublicSuffixList.parse(
    File(kAssetPathPsl).readAsStringSync(),
  );
  final Map<String, Object?> registry =
      jsonDecode(File(kAssetPathProductionRegistry).readAsStringSync())
          as Map<String, Object?>;
  final List<Map<String, Object?>> entries =
      (registry['entries']! as List<Object?>).cast<Map<String, Object?>>();
  final Map<String, Object?> sender =
      jsonDecode(File(kAssetPathSenderDataset).readAsStringSync())
          as Map<String, Object?>;

  List<String> list(Map<String, Object?> e, String key) =>
      (e[key]! as List<Object?>).cast<String>();
  String? icann(String host) => psl
      .parseHost(host, includePrivate: false)
      ?.registrableDomain
      ?.toLowerCase();
  String? privateAware(String host) =>
      psl.parseHost(host)?.registrableDomain?.toLowerCase();
  bool onMailboxList(String host) =>
      kMailboxDomains.contains(icann(host)) ||
      kMailboxDomains.contains(privateAware(host));

  test('production data is the 1.3.0 registry with 89 entries', () {
    expect(registry['schemaVersion'], '1.2.0');
    expect(registry['registryVersion'], '1.3.0');
    expect(entries, hasLength(89));
    expect(<String>[
      for (final e in entries) ...list(e, 'exactHosts'),
    ], hasLength(238));
    expect(sender['registryVersion'], '1.3.0');
    for (final String d in kMailboxDomains) {
      expect(icann(d), d, reason: 'list entry is a registrable domain');
    }
  });

  test('historical A+B registry fixture is the migrated 1.2.0 registry with '
      '45 entries', () {
    final String json = File(
      'test/fixtures/ab_production_registry.v1_2_0.json',
    ).readAsStringSync();
    expect(
      sha256HexUtf8(json),
      '773572f34c8557f1a5b43f9070d60318d3f7e33c65a83f5e5b54f3323d5ca29e',
    );
    final Map<String, Object?> ab = jsonDecode(json) as Map<String, Object?>;
    expect(ab['schemaVersion'], '1.2.0');
    expect(ab['registryVersion'], '1.2.0');
    expect(ab['entries'], hasLength(45));
  });

  group('AC-REG-13 mailbox rules (section 8.6)', () {
    test('rule 1: no sender dataset row uses a listed mailbox domain', () {
      final List<String> violations = <String>[
        for (final Map<String, Object?> e
            in (sender['entries']! as List<Object?>)
                .cast<Map<String, Object?>>())
          for (final Map<String, Object?> d
              in (e['emailDomains']! as List<Object?>)
                  .cast<Map<String, Object?>>())
            if (onMailboxList(d['domain']! as String)) d['domain']! as String,
      ];
      expect(violations, kLegacySenderRowExceptions);
    });

    test('rule 2: no claim-eligible entry has a full identity target whose '
        'registrable domain (ICANN or private-aware) is listed', () {
      final List<String> violations = <String>[
        for (final Map<String, Object?> e in entries)
          if (e['senderClaimEligible'] == true)
            for (final String h in list(e, 'impersonationTargetHosts'))
              if (onMailboxList(h)) '${e['id']}:$h',
      ];
      expect(violations, kLegacyEligibleTargetExceptions);
    });

    test('rule 3: mailbox hosts are recognition-only or full-host-only and '
        'not message-claim hosts', () {
      final List<String> violations = <String>[
        for (final Map<String, Object?> e in entries)
          for (final String h in list(e, 'exactHosts'))
            if (onMailboxList(h) &&
                (list(e, 'impersonationTargetHosts').contains(h) ||
                    list(e, 'messageClaimHosts').contains(h)))
              '${e['id']}:$h',
      ];
      expect(violations, kLegacyMailboxHostExceptions);
    });

    test('non-vacuity: the rule predicate detects a listed domain', () {
      expect(onMailboxList('mail.gmail.com'), isTrue);
      expect(onMailboxList('outlook.com'), isTrue);
      expect(onMailboxList('eurobank.gr'), isFalse);
    });
  });

  test('AC-REG-13 categories equal the approved 17', () {
    final Set<String> categories = <String>{
      for (final Map<String, Object?> e in entries) e['category']! as String,
    };
    expect(categories.difference(kApprovedCategories), isEmpty);
    expect(categories, kApprovedCategories);
    expect(categories, hasLength(17));
  });

  test('AC-REG-13 V16 with ProseNormalizer: claim names of eligible entries '
      'are pairwise disjoint; V17 English names unique', () {
    final Map<String, String> owners = <String, String>{};
    final List<String> collisions = <String>[];
    final Set<String> english = <String>{};
    for (final Map<String, Object?> e in entries) {
      expect(english.add(e['displayNameEn']! as String), isTrue);
      if (e['senderClaimEligible'] != true) {
        continue;
      }
      final Set<String> names = <String>{
        for (final String raw in <String>[
          e['displayNameEn']! as String,
          e['displayNameEl']! as String,
          ...list(e, 'protectedBrandTokens'),
        ])
          ProseNormalizer.normalize(raw).normalizedProse,
      }..remove('');
      for (final String n in names) {
        final String? prior = owners[n];
        if (prior != null && prior != e['id']) {
          collisions.add('$n: $prior/${e['id']}');
        }
        owners[n] = e['id']! as String;
      }
    }
    expect(collisions, isEmpty);
    expect(owners, isNotEmpty);
  });

  test('AC-REG-13 V14 and V15 with the bundled PSL', () {
    final Map<String, String> icannOwner = <String, String>{};
    final Map<String, String> privateOwner = <String, String>{};
    final List<String> shared = <String>[];
    final List<String> privateTargets = <String>[];
    int targets = 0;
    final Set<String> recognitionOnly = <String>{};
    for (final Map<String, Object?> e in entries) {
      for (final String h in list(e, 'exactHosts')) {
        if (!list(e, 'impersonationTargetHosts').contains(h) &&
            !list(e, 'fullHostOnlyTargetHosts').contains(h)) {
          recognitionOnly.add(h);
        }
      }
      for (final String h in <String>[
        ...list(e, 'impersonationTargetHosts'),
        ...list(e, 'fullHostOnlyTargetHosts'),
      ]) {
        targets++;
        final PslResult? parsed = psl.parseHost(h);
        if (parsed == null || parsed.isPrivate) {
          privateTargets.add(h);
        }
        final String id = e['id']! as String;
        for (final (Map<String, String> owners, String? reg)
            in <(Map<String, String>, String?)>[
              (icannOwner, icann(h)),
              (privateOwner, privateAware(h)),
            ]) {
          expect(reg, isNotNull, reason: h);
          if ((owners[reg!] ?? id) != id) {
            shared.add('$reg: ${owners[reg]}/$id');
          }
          owners[reg] = id;
        }
      }
    }
    // T ∪ F only: recognition-only hosts are excluded by design.
    expect(targets, 233);
    expect(recognitionOnly, kRecognitionOnlyHosts);
    expect(icannOwner, hasLength(127));
    expect(privateOwner, hasLength(127));
    expect(shared, isEmpty);
    expect(privateTargets, isEmpty);
  });
}
