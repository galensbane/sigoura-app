/// Offline verified organization domain registry loader, exact-host &
/// explicit-subdomain matcher, entry-level freshness evaluator, and
/// order-independent domain impersonation comparator.
///
/// Key safety invariants:
/// - Strict schema versions (`1.1.0` legacy, `1.2.0` explicit host policy)
///   and strict calendar date validation (rejecting invalid calendar dates
///   like `2026-11-99` or `2026-02-30`).
/// - Schema `1.2.0` separates recognition (`exactHosts`) from full identity
///   targets, full-host-only targets and message-claim hosts. Comparators read
///   only filtered views of `exactHosts`, so order and tie-breaks are kept.
/// - Never trusts eTLD+1 membership alone; matches ONLY `exactHosts` or
///   explicitly opt-in `authorizedSubdomainSuffixes`.
/// - Two-pass impersonation matching eliminates registry-order dependence:
///   structural spoofs (homoglyph skeleton collision & misleading brand
///   subdomains) are evaluated across ALL entries before fuzzy similarity.
/// - Misleading brand subdomain detection checks contiguous official-host label
///   sequences across the full host while using ICANN PSL boundaries to
///   establish true domain ownership (catching private-suffix abuse such as
///   `hellasbank.gr.blogspot.com`).
/// - Fuzzy edit-distance is disabled on short labels (< 5 chars).
library;

import 'dart:convert';
import 'dart:math' as math;

import '../text/prose_normalizer.dart';
import 'confusables.dart';
import 'psl.dart';

class VerificationSource {
  const VerificationSource({
    required this.title,
    required this.url,
    required this.verifiedAt,
    required this.sourceType,
  });

  final String title;
  final String url;
  final DateTime verifiedAt;
  final String sourceType;
}

class RegistryEntry {
  /// The four policy fields are required: no path can default a host into a
  /// comparison target or a message-claim host (schema
  /// `1.2.0`). The loader derives the legacy values for schema `1.1.0`.
  RegistryEntry({
    required this.id,
    required this.category,
    required this.displayNameEl,
    required this.displayNameEn,
    required List<String> exactHosts,
    required List<String> authorizedSubdomainSuffixes,
    required List<String> protectedBrandTokens,
    required this.verifiedAt,
    required List<VerificationSource> verificationSources,
    required List<String> impersonationTargetHosts,
    required List<String> fullHostOnlyTargetHosts,
    required List<String> messageClaimHosts,
    required this.senderClaimEligible,
  }) : exactHosts = List<String>.unmodifiable(
         exactHosts.map((String h) => h.toLowerCase()),
       ),
       authorizedSubdomainSuffixes = List<String>.unmodifiable(
         authorizedSubdomainSuffixes.map((String s) => s.toLowerCase()),
       ),
       protectedBrandTokens = List<String>.unmodifiable(
         protectedBrandTokens
             .map((String t) => ProseNormalizer.normalize(t).normalizedProse)
             .where((String t) => t.isNotEmpty),
       ),
       verificationSources = List<VerificationSource>.unmodifiable(
         verificationSources,
       ),
       impersonationTargetHosts = List<String>.unmodifiable(
         impersonationTargetHosts.map((String h) => h.toLowerCase()),
       ),
       fullHostOnlyTargetHosts = List<String>.unmodifiable(
         fullHostOnlyTargetHosts.map((String h) => h.toLowerCase()),
       ),
       messageClaimHosts = List<String>.unmodifiable(
         messageClaimHosts.map((String h) => h.toLowerCase()),
       ),
       fullHostComparisonHosts = _filteredExactHosts(exactHosts, <String>{
         ...impersonationTargetHosts.map((String h) => h.toLowerCase()),
         ...fullHostOnlyTargetHosts.map((String h) => h.toLowerCase()),
       }),
       fullIdentityComparisonHosts = _filteredExactHosts(exactHosts, <String>{
         ...impersonationTargetHosts.map((String h) => h.toLowerCase()),
       });

  final String id;
  final String category;
  final String displayNameEl;
  final String displayNameEn;
  final List<String> exactHosts;
  final List<String> authorizedSubdomainSuffixes;
  final List<String> protectedBrandTokens;
  final DateTime verifiedAt;
  final List<VerificationSource> verificationSources;

  /// Full identity targets T(E): every comparator, names, token anchor and
  /// own-domain exemptions.
  final List<String> impersonationTargetHosts;

  /// Full-host-only targets F(E), disjoint from T(E): full-host skeleton,
  /// misleading-subdomain and Unicode-separator comparisons only.
  final List<String> fullHostOnlyTargetHosts;

  /// Exact hosts M(E) whose official recognition in a message creates a
  /// message-derived sender claim.
  final List<String> messageClaimHosts;

  /// Whether the entry can be claimed by a sender at all.
  final bool senderClaimEligible;

  /// U(E): `exactHosts` filtered to T(E) ∪ F(E), in `exactHosts` order.
  final List<String> fullHostComparisonHosts;

  /// T(E) in `exactHosts` order, for the label-derived comparators.
  final List<String> fullIdentityComparisonHosts;

  /// a(E): first full identity target in `exactHosts` order, or null.
  String? get tokenAnchorHost => fullIdentityComparisonHosts.isEmpty
      ? null
      : fullIdentityComparisonHosts.first;

  static List<String> _filteredExactHosts(
    List<String> exactHosts,
    Set<String> selected,
  ) => List<String>.unmodifiable(<String>[
    for (final String h in exactHosts)
      if (selected.contains(h.toLowerCase())) h.toLowerCase(),
  ]);

  bool isStaleAt(DateTime referenceUtc, int staleThresholdDays) {
    return referenceUtc.difference(verifiedAt).inDays > staleThresholdDays;
  }
}

/// Registry category of verified banking identities.
const String kBankingRegistryCategory = 'banking';

/// Static evidence parameter carried by `REGISTRY_EXACT_HOST_MATCH` and its
/// `REGISTRY_ENTRY_STALE` companion when the matched exact host is not one of
/// the entry's `messageClaimHosts`. Its only value is a compile-time constant;
/// it never contains a host, an entry or user input.
const String kRegistryClaimScopeParam = 'registryClaimScope';
const String kRegistryClaimScopeDestinationOnly = 'destinationOnly';

enum HostMatchKind { exactHost, authorizedSubdomain, unmatched }

class RegistryHostMatch {
  const RegistryHostMatch({
    required this.kind,
    this.entry,
    this.isStale = false,
    this.ageDays = 0,
    this.isMessageClaimHost = true,
  });

  final HostMatchKind kind;
  final RegistryEntry? entry;
  final bool isStale;
  final int ageDays;

  /// False only for an exact match of a host outside the entry's
  /// `messageClaimHosts` (destination-only). Suffix matches keep the legacy
  /// claim behavior.
  final bool isMessageClaimHost;

  bool get isMatched => kind != HostMatchKind.unmatched && entry != null;
}

enum ImpersonationKind {
  homoglyphSkeletonCollision,
  misleadingSubdomain,
  bankLookAlike,
  brandWithSensitiveTerm,
  lookAlikeTypo,
  brandNameInUnlistedDomain,
}

class DomainImpersonationMatch {
  const DomainImpersonationMatch({
    required this.kind,
    required this.targetEntry,
    required this.targetHost,
    required this.editDistance,
  });

  final ImpersonationKind kind;
  final RegistryEntry targetEntry;
  final String targetHost;
  final int editDistance;
}

class RegistryFreshnessSummary {
  const RegistryFreshnessSummary({
    required this.oldestVerifiedAtIso,
    required this.staleEntryCount,
    required this.totalEntryCount,
  });

  final String? oldestVerifiedAtIso;
  final int staleEntryCount;
  final int totalEntryCount;
}

/// Precomputed comparison forms of one listed host. Never used to recognize a
/// host as official.
class _OfficialIdentity {
  const _OfficialIdentity({
    required this.entry,
    required this.host,
    required this.bareHost,
    required this.bareSkeleton,
    required this.registrable,
    required this.registrableSkeleton,
    required this.label,
    required this.labelSkeleton,
    required this.names,
    required this.fullIdentity,
  });

  factory _OfficialIdentity.of(
    RegistryEntry entry,
    String host,
    PublicSuffixList psl,
    ConfusablesTable confusables, {
    required bool fullIdentity,
  }) {
    final String bareHost = TrustedDomainRegistry._withoutWww(host);
    final String? registrable = psl
        .parseHost(bareHost, includePrivate: false)
        ?.registrableDomain
        ?.toLowerCase();
    final String? label = TrustedDomainRegistry._identityLabel(
      registrable,
      psl,
    );
    return _OfficialIdentity(
      entry: entry,
      host: host,
      bareHost: bareHost,
      bareSkeleton: confusables.skeleton(bareHost),
      registrable: registrable,
      registrableSkeleton: registrable == null
          ? null
          : confusables.skeleton(registrable),
      label: label,
      labelSkeleton: label == null ? null : confusables.skeleton(label),
      names: <(String, String)>[
        if (fullIdentity)
          for (final String name in <String>{
            ?label,
            if (host == entry.tokenAnchorHost)
              for (final String token in entry.protectedBrandTokens)
                if (TrustedDomainRegistry._latinName.hasMatch(token))
                  token.replaceAll(' ', '-'),
          })
            if (name.length >= 3)
              (name, confusables.skeleton(name.replaceAll('-', ''))),
      ],
      fullIdentity: fullIdentity,
    );
  }

  final RegistryEntry entry;
  final String host;
  final String bareHost;
  final String bareSkeleton;
  final String? registrable;
  final String? registrableSkeleton;
  final String? label;
  final String? labelSkeleton;

  /// Organization names with their joined comparison form.
  final List<(String, String)> names;

  /// Whether [host] is a full identity target (T(E)). Otherwise it is a
  /// full-host-only target used only for full-host comparisons.
  final bool fullIdentity;
}

class TrustedDomainRegistry {
  TrustedDomainRegistry._({
    required this.schemaVersion,
    required this.registryVersion,
    required List<RegistryEntry> entries,
  }) : entries = List<RegistryEntry>.unmodifiable(entries);

  /// Legacy schema (all exact hosts are full identity targets and message-claim
  /// hosts, every entry claim-eligible) and the explicit policy schema.
  static const String legacySchemaVersion = '1.1.0';
  static const String policySchemaVersion = '1.2.0';
  static const Set<String> supportedSchemaVersions = <String>{
    legacySchemaVersion,
    policySchemaVersion,
  };

  static const String _keyImpersonationTargets = 'impersonationTargetHosts';
  static const String _keyFullHostOnlyTargets = 'fullHostOnlyTargetHosts';
  static const String _keyMessageClaimHosts = 'messageClaimHosts';
  static const String _keySenderClaimEligible = 'senderClaimEligible';
  static const Set<String> _policyKeys = <String>{
    _keyImpersonationTargets,
    _keyFullHostOnlyTargets,
    _keyMessageClaimHosts,
    _keySenderClaimEligible,
  };
  static const Set<String> _legacyEntryKeys = <String>{
    'id',
    'category',
    'displayNameEl',
    'displayNameEn',
    'exactHosts',
    'authorizedSubdomainSuffixes',
    'protectedBrandTokens',
    'verifiedAt',
    'verificationSources',
  };
  static const Set<String> _rootKeys = <String>{
    'schemaVersion',
    'registryVersion',
    'country',
    'generatedAt',
    'entries',
  };
  static final RegExp _categoryFormat = RegExp(r'^[a-z]+(-[a-z]+)*$');

  /// Scanner minimum for protected tokens ([findMentionedOrganizations]).
  static const int _minTokenLength = 3;

  final String schemaVersion;
  final String registryVersion;
  final List<RegistryEntry> entries;

  /// Strictly parses and validates a JSON registry asset.
  ///
  /// Throws [FormatException] on malformed JSON, unsupported schemaVersion,
  /// invalid calendar dates, missing provenance, invalid PSL hosts, or any
  /// schema `1.2.0` policy rule violation (V1–V19). Schema `1.2.0` requires
  /// [psl]; schema `1.1.0` keeps it optional.
  factory TrustedDomainRegistry.fromJsonString(
    String rawJson, {
    PublicSuffixList? psl,
  }) {
    final Object? decoded;
    try {
      decoded = jsonDecode(rawJson);
    } on Object catch (e) {
      throw FormatException('Invalid registry JSON: $e');
    }

    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Registry root must be a JSON object.');
    }

    final String schemaVersion = _requireNonEmptyString(
      decoded['schemaVersion'],
      'schemaVersion',
    );
    // V1.
    if (!supportedSchemaVersions.contains(schemaVersion)) {
      throw FormatException(
        'Unsupported registry schemaVersion: $schemaVersion',
      );
    }
    final bool isPolicySchema = schemaVersion == policySchemaVersion;
    if (isPolicySchema) {
      // V13: never a silent skip of the PSL-dependent rules.
      if (psl == null) {
        throw const FormatException(
          'Registry policy V13: schema 1.2.0 requires the bundled PSL.',
        );
      }
      // V19 (root).
      if (!_rootKeys.containsAll(decoded.keys)) {
        throw const FormatException('Registry policy V19: unknown root key.');
      }
    }
    final String registryVersion = _requireNonEmptyString(
      decoded['registryVersion'],
      'registryVersion',
    );
    if (decoded['generatedAt'] != null) {
      _requireStrictIsoDate(decoded['generatedAt'], 'generatedAt');
    }

    final Object? rawEntries = decoded['entries'];
    if (rawEntries is! List || rawEntries.isEmpty) {
      throw const FormatException(
        'Registry must contain a non-empty "entries" array.',
      );
    }

    final List<RegistryEntry> parsedEntries = <RegistryEntry>[];
    final Set<String> seenIds = <String>{};
    final Map<String, String> exactHostOwners = <String, String>{};
    final Map<String, String> subdomainSuffixOwners = <String, String>{};

    for (final Object? item in rawEntries) {
      if (item is! Map<String, dynamic>) {
        throw const FormatException('Each registry entry must be an object.');
      }
      if (isPolicySchema) {
        // V19 (entry).
        if (!item.keys.every(
          (String k) => _legacyEntryKeys.contains(k) || _policyKeys.contains(k),
        )) {
          throw const FormatException(
            'Registry policy V19: unknown entry key.',
          );
        }
        // V3.
        if (!_policyKeys.every(item.containsKey)) {
          throw const FormatException(
            'Registry policy V3: missing policy field.',
          );
        }
      } else if (_policyKeys.any(item.containsKey)) {
        // V2.
        throw const FormatException(
          'Registry policy V2: policy field in a schema 1.1.0 entry.',
        );
      }
      final String id = _requireNonEmptyString(item['id'], 'entry.id');
      if (!seenIds.add(id)) {
        throw const FormatException('Duplicate registry entry id.');
      }
      final String category = _requireNonEmptyString(
        item['category'],
        'entry.category',
      );
      final String displayNameEl = _requireNonEmptyString(
        item['displayNameEl'],
        'entry.displayNameEl',
      );
      final String displayNameEn = _requireNonEmptyString(
        item['displayNameEn'],
        'entry.displayNameEn',
      );

      final List<String> exactHosts = _requireStringList(
        item['exactHosts'],
        'entry.exactHosts',
      );
      if (exactHosts.isEmpty) {
        throw const FormatException('Registry entry has empty exactHosts.');
      }
      for (final String host in exactHosts) {
        _validateRegistryHostSyntax(host, id, psl);
        final String normalizedHost = host.toLowerCase();
        final String? existingOwner = exactHostOwners[normalizedHost];
        if (existingOwner != null && existingOwner != id) {
          throw const FormatException(
            'Conflicting exactHosts ownership across registry entries.',
          );
        }
        exactHostOwners[normalizedHost] = id;
      }

      final List<String> subSuffixes = _optionalStringList(
        item['authorizedSubdomainSuffixes'],
        'entry.authorizedSubdomainSuffixes',
      );
      for (final String suffix in subSuffixes) {
        _validateRegistryHostSyntax(suffix, id, psl);
        final String normalizedSuffix = suffix.toLowerCase();
        final String? existingOwner = subdomainSuffixOwners[normalizedSuffix];
        if (existingOwner != null && existingOwner != id) {
          throw const FormatException(
            'Conflicting authorizedSubdomainSuffixes ownership across registry entries.',
          );
        }
        subdomainSuffixOwners[normalizedSuffix] = id;
      }

      final List<String> brandTokens = _optionalStringList(
        item['protectedBrandTokens'],
        'entry.protectedBrandTokens',
      );

      final DateTime verifiedAt = _requireStrictIsoDate(
        item['verifiedAt'],
        'entry.verifiedAt ($id)',
      );

      final Object? rawSources = item['verificationSources'];
      if (rawSources is! List || rawSources.isEmpty) {
        throw FormatException(
          'Registry entry "$id" is missing mandatory verificationSources.',
        );
      }
      final List<VerificationSource> sources = <VerificationSource>[];
      for (final Object? s in rawSources) {
        if (s is! Map<String, dynamic>) {
          throw FormatException('Malformed verificationSource in entry "$id".');
        }
        sources.add(
          VerificationSource(
            title: _requireNonEmptyString(s['title'], 'source.title'),
            url: _requireNonEmptyString(s['url'], 'source.url'),
            verifiedAt: _requireStrictIsoDate(
              s['verifiedAt'],
              'source.verifiedAt',
            ),
            sourceType: _requireNonEmptyString(
              s['sourceType'],
              'source.sourceType',
            ),
          ),
        );
      }

      final List<String> impersonationTargets;
      final List<String> fullHostOnlyTargets;
      final List<String> messageClaimHosts;
      final bool senderClaimEligible;
      if (isPolicySchema) {
        final List<String> lowerExact = <String>[
          for (final String h in exactHosts) h.toLowerCase(),
        ];
        impersonationTargets = _requirePolicyHostList(
          item[_keyImpersonationTargets],
          lowerExact,
        );
        fullHostOnlyTargets = _requirePolicyHostList(
          item[_keyFullHostOnlyTargets],
          lowerExact,
        );
        messageClaimHosts = _requirePolicyHostList(
          item[_keyMessageClaimHosts],
          lowerExact,
        );
        // V8.
        if (impersonationTargets.any(fullHostOnlyTargets.contains)) {
          throw const FormatException(
            'Registry policy V8: host in both target tiers.',
          );
        }
        // V9.
        final Object? eligible = item[_keySenderClaimEligible];
        if (eligible is! bool) {
          throw const FormatException(
            'Registry policy V9: senderClaimEligible must be a boolean.',
          );
        }
        senderClaimEligible = eligible;
        // V10.
        if (!senderClaimEligible && messageClaimHosts.isNotEmpty) {
          throw const FormatException(
            'Registry policy V10: message-claim hosts on an ineligible entry.',
          );
        }
        // V11.
        final List<String> usableTokens = <String>[
          for (final String t in brandTokens)
            ProseNormalizer.normalize(t).normalizedProse,
        ];
        if (usableTokens.any((String t) => t.length < _minTokenLength) ||
            (brandTokens.isNotEmpty && impersonationTargets.isEmpty)) {
          throw const FormatException(
            'Registry policy V11: unusable token or tokens without a full '
            'identity target.',
          );
        }
        // V12.
        if (category == _bankingCategory &&
            (impersonationTargets.isEmpty || usableTokens.isEmpty)) {
          throw const FormatException(
            'Registry policy V12: bank without a full identity target or '
            'a usable token.',
          );
        }
        // V18 checks the raw string: trimming must not conceal padding.
        if (!_categoryFormat.hasMatch(item['category']! as String)) {
          throw const FormatException(
            'Registry policy V18: non-canonical category.',
          );
        }
      } else {
        // Legacy derivation (design section 3.1).
        impersonationTargets = exactHosts;
        fullHostOnlyTargets = const <String>[];
        messageClaimHosts = exactHosts;
        senderClaimEligible = true;
      }

      parsedEntries.add(
        RegistryEntry(
          id: id,
          category: category,
          displayNameEl: displayNameEl,
          displayNameEn: displayNameEn,
          exactHosts: exactHosts,
          authorizedSubdomainSuffixes: subSuffixes,
          protectedBrandTokens: brandTokens,
          verifiedAt: verifiedAt,
          verificationSources: sources,
          impersonationTargetHosts: impersonationTargets,
          fullHostOnlyTargetHosts: fullHostOnlyTargets,
          messageClaimHosts: messageClaimHosts,
          senderClaimEligible: senderClaimEligible,
        ),
      );
    }

    if (isPolicySchema) {
      _validateCrossEntryPolicy(parsedEntries, psl!);
    }

    return TrustedDomainRegistry._(
      schemaVersion: schemaVersion,
      registryVersion: registryVersion,
      entries: parsedEntries,
    );
  }

  /// V4–V7 for one policy host list of an entry whose lowercase exact hosts
  /// are [exactHosts].
  static List<String> _requirePolicyHostList(
    Object? value,
    List<String> exactHosts,
  ) {
    // V4.
    if (value is! List) {
      throw const FormatException('Registry policy V4: host list required.');
    }
    final List<String> hosts = <String>[];
    for (final Object? v in value) {
      if (v is! String ||
          v.length > 253 ||
          !_canonicalRegistryHostRegex.hasMatch(v)) {
        throw const FormatException(
          'Registry policy V4: non-canonical policy host.',
        );
      }
      hosts.add(v);
    }
    int cursor = 0;
    final Set<String> seen = <String>{};
    for (final String host in hosts) {
      // V5.
      if (!exactHosts.contains(host)) {
        throw const FormatException(
          'Registry policy V5: policy host outside the entry exactHosts.',
        );
      }
      // V6.
      if (!seen.add(host)) {
        throw const FormatException('Registry policy V6: duplicate host.');
      }
      // V7.
      final int at = exactHosts.indexOf(host, cursor);
      if (at < 0) {
        throw const FormatException(
          'Registry policy V7: policy list not in exactHosts order.',
        );
      }
      cursor = at + 1;
    }
    return hosts;
  }

  /// V14–V17 across all entries of a schema `1.2.0` registry.
  static void _validateCrossEntryPolicy(
    List<RegistryEntry> entries,
    PublicSuffixList psl,
  ) {
    final Map<String, String> icannOwners = <String, String>{};
    final Map<String, String> privateAwareOwners = <String, String>{};
    final Map<String, String> claimNameOwners = <String, String>{};
    final Set<String> englishNames = <String>{};
    for (final RegistryEntry entry in entries) {
      for (final String host in entry.fullHostComparisonHosts) {
        final PslResult? privateAware = psl.parseHost(host);
        final String? icannReg = psl
            .parseHost(host, includePrivate: false)
            ?.registrableDomain
            ?.toLowerCase();
        final String? privateReg = privateAware?.registrableDomain
            ?.toLowerCase();
        // V15.
        if (privateAware == null ||
            privateAware.isPrivate ||
            icannReg == null ||
            privateReg == null) {
          throw const FormatException(
            'Registry policy V15: target under a private PSL suffix.',
          );
        }
        // V14 (ICANN and private-aware modes).
        if ((icannOwners[icannReg] ?? entry.id) != entry.id ||
            (privateAwareOwners[privateReg] ?? entry.id) != entry.id) {
          throw const FormatException(
            'Registry policy V14: targets of two entries share a registrable '
            'domain.',
          );
        }
        icannOwners[icannReg] = entry.id;
        privateAwareOwners[privateReg] = entry.id;
      }
      // V16.
      if (entry.senderClaimEligible) {
        final Set<String> names = <String>{
          ProseNormalizer.normalize(entry.displayNameEn).normalizedProse,
          ProseNormalizer.normalize(entry.displayNameEl).normalizedProse,
          ...entry.protectedBrandTokens,
        }..remove('');
        for (final String name in names) {
          if ((claimNameOwners[name] ?? entry.id) != entry.id) {
            throw const FormatException(
              'Registry policy V16: claim names of two eligible entries '
              'collide.',
            );
          }
          claimNameOwners[name] = entry.id;
        }
      }
      // V17.
      if (!englishNames.add(entry.displayNameEn)) {
        throw const FormatException(
          'Registry policy V17: duplicate displayNameEn.',
        );
      }
    }
  }

  /// Evaluates entry-level freshness using actual `verifiedAt` dates.
  RegistryFreshnessSummary evaluateFreshness(
    DateTime referenceUtc,
    int staleThresholdDays,
  ) {
    DateTime? oldest;
    int staleCount = 0;
    for (final RegistryEntry entry in entries) {
      if (oldest == null || entry.verifiedAt.isBefore(oldest)) {
        oldest = entry.verifiedAt;
      }
      if (entry.isStaleAt(referenceUtc, staleThresholdDays)) {
        staleCount++;
      }
    }
    final String? oldestIso = oldest == null
        ? null
        : '${oldest.year.toString().padLeft(4, '0')}-'
              '${oldest.month.toString().padLeft(2, '0')}-'
              '${oldest.day.toString().padLeft(2, '0')}';

    return RegistryFreshnessSummary(
      oldestVerifiedAtIso: oldestIso,
      staleEntryCount: staleCount,
      totalEntryCount: entries.length,
    );
  }

  /// Matches [canonicalAsciiHost] ONLY against `exactHosts` or explicitly
  /// authorized subdomain suffixes. Never trusts eTLD+1 membership blindly.
  ///
  /// Deterministic, conservative precedence:
  /// 1. Exact-host match (ownership uniqueness enforced at load time).
  /// 2. Overlapping hierarchical `authorizedSubdomainSuffixes`: selects the
  ///    most specific (longest) matching suffix (tie-broken by `entry.id`),
  ///    and conservatively marks `isStale = true` if ANY overlapping matching
  ///    policy for the host is stale.
  RegistryHostMatch matchHost(
    String canonicalAsciiHost, {
    required DateTime referenceUtc,
    required int staleThresholdDays,
  }) {
    final String host = canonicalAsciiHost.toLowerCase();

    for (final RegistryEntry entry in entries) {
      if (entry.exactHosts.contains(host)) {
        final int age = referenceUtc.difference(entry.verifiedAt).inDays;
        return RegistryHostMatch(
          kind: HostMatchKind.exactHost,
          entry: entry,
          isStale: age > staleThresholdDays,
          ageDays: age,
          isMessageClaimHost: entry.messageClaimHosts.contains(host),
        );
      }
    }

    final List<({RegistryEntry entry, String suffix, int ageDays})>
    subdomainMatches = <({RegistryEntry entry, String suffix, int ageDays})>[];
    for (final RegistryEntry entry in entries) {
      for (final String suffix in entry.authorizedSubdomainSuffixes) {
        if (host.endsWith('.$suffix') && host.length > suffix.length + 1) {
          final int age = referenceUtc.difference(entry.verifiedAt).inDays;
          subdomainMatches.add((entry: entry, suffix: suffix, ageDays: age));
        }
      }
    }

    if (subdomainMatches.isNotEmpty) {
      subdomainMatches.sort((a, b) {
        final int lenCmp = b.suffix.length.compareTo(a.suffix.length);
        if (lenCmp != 0) return lenCmp;
        return a.entry.id.compareTo(b.entry.id);
      });
      final ({RegistryEntry entry, String suffix, int ageDays}) winner =
          subdomainMatches.first;
      int worstAge = winner.ageDays;
      bool anyStale = false;
      for (final m in subdomainMatches) {
        if (m.ageDays > worstAge) {
          worstAge = m.ageDays;
        }
        if (m.ageDays > staleThresholdDays) {
          anyStale = true;
        }
      }
      return RegistryHostMatch(
        kind: HostMatchKind.authorizedSubdomain,
        entry: winner.entry,
        isStale: anyStale,
        ageDays: anyStale ? worstAge : winner.ageDays,
      );
    }

    return const RegistryHostMatch(kind: HostMatchKind.unmatched);
  }

  /// Order-independent two-pass impersonation detector across ALL registry
  /// entries:
  /// - **Pass 1 (Structural `HIGH_RISK` evidence across ALL entries):**
  ///   1. UTS #39 confusable skeleton collision against any official host.
  ///   2. Misleading brand subdomain matching across the full host using ICANN
  ///      PSL ownership boundaries (handles private suffixes such as
  ///      `hellasbank.gr.blogspot.com` cleanly).
  ///   3. Whole-token organization name combined with one of [sensitiveTerms]
  ///      (login, security, payment, ...) under an unlisted domain.
  /// - **Pass 2 (Conservative length-gated fuzzy similarity across ALL entries):**
  ///   Only runs if Pass 1 found zero structural spoofs across all entries.
  ///   Banking identities apply the stricter approved policy.
  DomainImpersonationMatch? detectDomainImpersonation({
    required String canonicalAsciiHost,
    required String unicodeHost,
    required String? registrableDomain,
    required String? subdomain,
    required ConfusablesTable confusables,
    required PublicSuffixList psl,
    Set<String> sensitiveTerms = const <String>{},
  }) {
    final String hostLower = canonicalAsciiHost.toLowerCase();
    final String hostSkeleton = confusables.skeleton(unicodeHost);
    final List<String> hostLabels = hostLower.split('.');

    // ICANN PSL ownership boundary (ignores private suffix splits like
    // `blogspot.com` so `hellasbank.gr.blogspot.com` has ICANN owner
    // `blogspot.com` rather than hiding `gr` inside `gr.blogspot.com`).
    final PslResult? icannPsl = psl.parseHost(hostLower, includePrivate: false);
    final String? icannRegDomain = icannPsl?.registrableDomain?.toLowerCase();
    final String? regDomain = registrableDomain?.toLowerCase();

    // Sort entries by deterministic ID so tie-breaks never depend on JSON order.
    final List<RegistryEntry> orderedEntries = List<RegistryEntry>.of(entries)
      ..sort((RegistryEntry a, RegistryEntry b) => a.id.compareTo(b.id));

    // === PASS 1A: Homoglyph skeleton collision across ALL entries ===
    // Compares the host and its registrable domain without a `www.` prefix.
    // Comparison targets are never treated as recognized hosts.
    final String bareHost = _withoutWww(hostLower);
    final String bareSkeleton = _withoutWww(hostSkeleton);
    final List<String> unicodeLabels = unicodeHost.toLowerCase().split('.');
    final int regLabelCount = icannRegDomain?.split('.').length ?? 0;
    final String? regSkeleton =
        regLabelCount == 0 || regLabelCount > unicodeLabels.length
        ? null
        : confusables.skeleton(
            unicodeLabels
                .sublist(unicodeLabels.length - regLabelCount)
                .join('.'),
          );
    final String? icannLabel = _extractSldLabel(
      icannRegDomain,
      psl,
      includePrivate: false,
    );
    final String? icannLabelSkeleton = regSkeleton?.split('.').first;

    final List<_OfficialIdentity> identities = _identitiesFor(psl, confusables);
    for (final _OfficialIdentity identity in identities) {
      final bool hostCollides =
          bareHost != identity.bareHost &&
          bareSkeleton == identity.bareSkeleton;
      // Registrable and label skeletons are label-derived: full identity
      // targets only. The full-host skeleton uses every target (U(E)).
      final bool domainCollides =
          identity.fullIdentity &&
          identity.registrable != null &&
          icannRegDomain != identity.registrable &&
          regSkeleton == identity.registrableSkeleton;
      final bool labelCollides =
          identity.fullIdentity &&
          identity.label != null &&
          identity.label!.length >= 5 &&
          icannLabel != identity.label &&
          icannLabelSkeleton == identity.labelSkeleton;
      if (hostCollides || domainCollides || labelCollides) {
        return DomainImpersonationMatch(
          kind: ImpersonationKind.homoglyphSkeletonCollision,
          targetEntry: identity.entry,
          targetHost: identity.host,
          editDistance: 0,
        );
      }
    }

    // === PASS 1B: Misleading brand subdomain across ALL entries ===
    // Iterates U(E): `exactHosts` filtered to both target tiers, in order.
    for (final RegistryEntry entry in orderedEntries) {
      for (final String officialHost in entry.fullHostComparisonHosts) {
        final String bareOfficial = officialHost.startsWith('www.')
            ? officialHost.substring(4)
            : officialHost;
        final PslResult? officialIcann = psl.parseHost(
          bareOfficial,
          includePrivate: false,
        );
        final String? officialIcannReg = officialIcann?.registrableDomain
            ?.toLowerCase();

        // If the candidate shares the exact same ICANN registrable domain
        // (e.g., an unauthorized subdomain on an exact-only entry), it is NOT
        // a cross-domain misleading brand subdomain spoof.
        if (icannRegDomain != null &&
            officialIcannReg != null &&
            icannRegDomain == officialIcannReg) {
          continue;
        }

        final List<String> officialLabels = bareOfficial.split('.');

        // Check whether official labels appear as a contiguous prefix/sequence
        // strictly to the left of the rightmost ownership label (catching both
        // `hellasbank.gr.routing.invalid` AND `hellasbank.gr.blogspot.com`!).
        final bool hasContiguousSequence = _containsContiguousSublistBeforeEnd(
          hostLabels,
          officialLabels,
        );
        final bool hasHyphenatedLabel = hostLabels
            .sublist(0, math.max(0, hostLabels.length - 1))
            .any((String lbl) => _hasHyphenatedHost(lbl, officialLabels));

        if (hasContiguousSequence || hasHyphenatedLabel) {
          return DomainImpersonationMatch(
            kind: ImpersonationKind.misleadingSubdomain,
            targetEntry: entry,
            targetHost: bareOfficial,
            editDistance: 0,
          );
        }
      }
    }

    // Names, the own-domain exemption, the bank one-letter rule and fuzzy
    // similarity read full identity targets (T(E)) only.
    final List<_OfficialIdentity> fullIdentities = <_OfficialIdentity>[
      for (final _OfficialIdentity identity in identities)
        if (identity.fullIdentity) identity,
    ];

    // === PASS 1C: Organization name in an unlisted domain ===
    final DomainImpersonationMatch? brandMatch = _findBrandNameInHost(
      identities: fullIdentities,
      hostSkeleton: hostSkeleton,
      icannRegDomain: icannRegDomain,
      publicSuffixLabelCount: icannPsl?.publicSuffix.split('.').length ?? 1,
      confusables: confusables,
      sensitiveTerms: sensitiveTerms,
    );
    if (brandMatch?.kind == ImpersonationKind.brandWithSensitiveTerm) {
      return brandMatch;
    }

    // === PASS 1D: Short banking names differing by one look-alike letter ===
    for (final _OfficialIdentity identity in fullIdentities) {
      final String? officialReg = identity.registrable;
      final String? officialLabel = identity.label;
      if (identity.entry.category == _bankingCategory &&
          officialReg != null &&
          officialLabel != null &&
          icannLabel != null &&
          icannRegDomain ==
              '$icannLabel${officialReg.substring(officialLabel.length)}' &&
          _differsByOneSimilarLetter(icannLabel, officialLabel)) {
        return DomainImpersonationMatch(
          kind: ImpersonationKind.bankLookAlike,
          targetEntry: identity.entry,
          targetHost: officialReg,
          editDistance: 1,
        );
      }
    }

    // === PASS 2: Conservative length-gated look-alike similarity across ALL entries ===
    final String? regLabel = _extractSldLabel(regDomain, psl);
    if (regLabel == null || regLabel.length < 5) {
      return brandMatch;
    }

    DomainImpersonationMatch? bestFuzzy;

    for (final RegistryEntry entry in orderedEntries) {
      for (final String officialHost in entry.fullIdentityComparisonHosts) {
        final String bareOfficial = officialHost.startsWith('www.')
            ? officialHost.substring(4)
            : officialHost;
        final PslResult? officialPsl = psl.parseHost(bareOfficial);
        final String? officialRegDomain = officialPsl?.registrableDomain
            ?.toLowerCase();
        final String? officialLabel = _extractSldLabel(officialRegDomain, psl);
        if (officialLabel == null ||
            officialRegDomain == null ||
            _genericHostLabels.contains(officialLabel) ||
            officialLabel.length < 5) {
          // Length guardrail: fuzzy edit-distance disabled for short brands (<5).
          continue;
        }
        if (regDomain == officialRegDomain) {
          continue;
        }

        final int dist = damerauLevenshtein(regLabel, officialLabel);
        final int maxLen = math.max(regLabel.length, officialLabel.length);
        final int allowedMaxDist = maxLen <= 7 ? 1 : 2;
        final double ratio = dist / maxLen;

        final bool isMatch =
            (dist == 0 && regDomain != officialRegDomain) ||
            (dist > 0 && dist <= allowedMaxDist && ratio <= 0.20);

        if (isMatch) {
          final DomainImpersonationMatch candidate = DomainImpersonationMatch(
            kind:
                dist > 0 &&
                    officialLabel.length >= 8 &&
                    entry.category == _bankingCategory
                ? ImpersonationKind.bankLookAlike
                : ImpersonationKind.lookAlikeTypo,
            targetEntry: entry,
            targetHost: officialRegDomain,
            editDistance: dist,
          );
          if (bestFuzzy == null ||
              candidate.editDistance < bestFuzzy.editDistance) {
            bestFuzzy = candidate;
          }
        }
      }
    }

    return bestFuzzy ?? brandMatch;
  }

  /// Comparison targets derived once per loaded dataset combination.
  List<_OfficialIdentity> _identitiesFor(
    PublicSuffixList psl,
    ConfusablesTable confusables,
  ) {
    final (PublicSuffixList, ConfusablesTable, List<_OfficialIdentity>)?
    cached = _identityCache[this];
    if (cached != null &&
        identical(cached.$1, psl) &&
        identical(cached.$2, confusables)) {
      return cached.$3;
    }
    final List<_OfficialIdentity> identities =
        <_OfficialIdentity>[
          for (final RegistryEntry entry in entries)
            for (final String host in entry.fullHostComparisonHosts)
              _OfficialIdentity.of(
                entry,
                host,
                psl,
                confusables,
                fullIdentity: entry.fullIdentityComparisonHosts.contains(host),
              ),
        ]..sort((_OfficialIdentity a, _OfficialIdentity b) {
          final int byEntry = a.entry.id.compareTo(b.entry.id);
          return byEntry != 0 ? byEntry : a.host.compareTo(b.host);
        });
    _identityCache[this] = (psl, confusables, identities);
    return identities;
  }

  static final Expando<
    (PublicSuffixList, ConfusablesTable, List<_OfficialIdentity>)
  >
  _identityCache =
      Expando<(PublicSuffixList, ConfusablesTable, List<_OfficialIdentity>)>();

  static const String _bankingCategory = kBankingRegistryCategory;

  /// Host labels that identify a service rather than an organization.
  static const Set<String> _genericHostLabels = <String>{
    'www',
    'my',
    'docs',
    'wallet',
    'express',
  };

  /// Registry names that are also common words or other businesses' names.
  static const Set<String> _ambiguousNames = <String>{
    'alpha',
    'nova',
    'viva',
    'heron',
    'telekom',
    'fastpass',
  };

  /// Visually similar letters used by the bounded short bank-name policy.
  static const List<String> _similarLetters = <String>[
    'gjqy9',
    'bd68',
    'mn',
    'uvw',
    'il1',
    'ceo0',
    'sz5',
    'a4',
  ];

  static String _withoutWww(String host) =>
      host.startsWith('www.') ? host.substring(4) : host;

  /// Organization label of an official registrable domain, or `null` when it
  /// only names a generic service.
  static String? _identityLabel(String? registrable, PublicSuffixList psl) {
    final String? label = _extractSldLabel(
      registrable,
      psl,
      includePrivate: false,
    );
    return label == null || _genericHostLabels.contains(label) ? null : label;
  }

  static bool _differsByOneSimilarLetter(String a, String b) {
    if (a.length != b.length) {
      return false;
    }
    int differences = 0;
    for (int i = 0; i < a.length; i++) {
      if (a[i] == b[i]) {
        continue;
      }
      differences++;
      if (!_similarLetters.any(
        (String group) => group.contains(a[i]) && group.contains(b[i]),
      )) {
        return false;
      }
    }
    return differences == 1;
  }

  /// Matches an official host written with hyphens (`nbg-gr`, `mygov-gr`) as
  /// whole hyphen-separated parts of [label], never inside another word.
  static bool _hasHyphenatedHost(String label, List<String> officialLabels) {
    final List<String> parts = label.split('-');
    final String official = officialLabels.join();
    for (int end = 1; end < parts.length; end++) {
      if (parts[end] != officialLabels.last) {
        continue;
      }
      String joined = parts[end];
      for (int start = end - 1; start >= 0; start--) {
        joined = parts[start] + joined;
        if (joined == official) {
          return true;
        }
      }
    }
    return false;
  }

  /// Finds a registry organization name written as whole host tokens, or joined
  /// directly to a sensitive term, outside the organization's own domains.
  /// Short or ambiguous non-banking names never reach the sensitive-term kind.
  DomainImpersonationMatch? _findBrandNameInHost({
    required List<_OfficialIdentity> identities,
    required String hostSkeleton,
    required String? icannRegDomain,
    required int publicSuffixLabelCount,
    required ConfusablesTable confusables,
    required Set<String> sensitiveTerms,
  }) {
    final List<String> labels = hostSkeleton.split('.');
    if (icannRegDomain == null || labels.length <= publicSuffixLabelCount) {
      return null;
    }
    final List<String> tokens = <String>[
      for (final String label in labels.sublist(
        0,
        labels.length - publicSuffixLabelCount,
      ))
        ...label.split('-').where((String t) => t.isNotEmpty),
    ];
    late final Set<String> terms = sensitiveTerms
        .map(confusables.skeleton)
        .toSet();
    DomainImpersonationMatch? nameOnly;

    final Set<RegistryEntry> ownDomain = <RegistryEntry>{
      for (final _OfficialIdentity i in identities)
        if (i.registrable == icannRegDomain) i.entry,
    };

    for (final _OfficialIdentity identity in identities) {
      final RegistryEntry entry = identity.entry;
      if (ownDomain.contains(entry)) {
        continue;
      }
      for (final (String name, String compact) in identity.names) {
        final bool isAmbiguous = _ambiguousNames.contains(name);
        final bool isBanking = entry.category == _bankingCategory;
        final bool isDistinctive =
            !isAmbiguous && (isBanking || name.length >= 5);
        bool hasName = false;
        bool hasTerm = false;
        for (int start = 0; start < tokens.length && !hasTerm; start++) {
          String joined = '';
          for (int end = start; end < tokens.length; end++) {
            joined += tokens[end];
            if (joined.length > compact.length) {
              break;
            }
            if (joined == compact) {
              hasName = true;
              hasTerm = <String>[
                ...tokens.sublist(0, start),
                ...tokens.sublist(end + 1),
              ].any(terms.contains);
              break;
            }
          }
        }
        if (!hasTerm && isDistinctive) {
          for (final String token in tokens) {
            if ((token.startsWith(compact) &&
                    terms.contains(token.substring(compact.length))) ||
                (token.endsWith(compact) &&
                    terms.contains(
                      token.substring(0, token.length - compact.length),
                    ))) {
              hasName = true;
              hasTerm = true;
            }
          }
        }
        if (!hasName || (!isDistinctive && !hasTerm)) {
          continue;
        }
        final DomainImpersonationMatch match = DomainImpersonationMatch(
          kind: isDistinctive && hasTerm
              ? ImpersonationKind.brandWithSensitiveTerm
              : ImpersonationKind.brandNameInUnlistedDomain,
          targetEntry: entry,
          targetHost: entry.tokenAnchorHost!,
          editDistance: 0,
        );
        if (match.kind == ImpersonationKind.brandWithSensitiveTerm) {
          return match;
        }
        nameOnly ??= match;
      }
    }
    return nameOnly;
  }

  static final RegExp _latinName = RegExp(r'^[a-z0-9]+(?:[ -][a-z0-9]+)*$');

  /// Returns registry entries whose normalized `protectedBrandTokens` appear as
  /// whole-word matches inside [normalizedProse].
  List<RegistryEntry> findMentionedOrganizations(String normalizedProse) {
    if (normalizedProse.isEmpty) {
      return const <RegistryEntry>[];
    }
    final List<RegistryEntry> mentioned = <RegistryEntry>[];
    for (final RegistryEntry entry in entries) {
      for (final String token in entry.protectedBrandTokens) {
        if (token.length < 3) {
          continue;
        }
        if (_containsWordBoundary(normalizedProse, token)) {
          mentioned.add(entry);
          break;
        }
      }
    }
    return mentioned;
  }

  static bool _containsContiguousSublistBeforeEnd(
    List<String> hostLabels,
    List<String> needleLabels,
  ) {
    if (needleLabels.isEmpty || hostLabels.length <= needleLabels.length) {
      return false;
    }
    // Must end strictly before the final TLD label.
    final int maxStart = hostLabels.length - needleLabels.length - 1;
    for (int start = 0; start <= maxStart; start++) {
      bool allEqual = true;
      for (int k = 0; k < needleLabels.length; k++) {
        if (hostLabels[start + k] != needleLabels[k]) {
          allEqual = false;
          break;
        }
      }
      if (allEqual) {
        return true;
      }
    }
    return false;
  }

  static String? _extractSldLabel(
    String? domain,
    PublicSuffixList psl, {
    bool includePrivate = true,
  }) {
    if (domain == null || domain.isEmpty) {
      return null;
    }
    final PslResult? res = psl.parseHost(
      domain,
      includePrivate: includePrivate,
    );
    if (res == null || res.registrableDomain == null) {
      return null;
    }
    final String reg = res.registrableDomain!;
    final String suffix = '.${res.publicSuffix}';
    if (!reg.endsWith(suffix)) {
      return null;
    }
    return reg.substring(0, reg.length - suffix.length);
  }

  static bool _containsWordBoundary(String haystack, String needle) {
    return ProseNormalizer.containsWholeWord(haystack, needle);
  }

  static int damerauLevenshtein(String a, String b) {
    final int m = a.length;
    final int n = b.length;
    if (m == 0) return n;
    if (n == 0) return m;

    final List<List<int>> dp = List<List<int>>.generate(
      m + 1,
      (_) => List<int>.filled(n + 1, 0),
    );
    for (int i = 0; i <= m; i++) {
      dp[i][0] = i;
    }
    for (int j = 0; j <= n; j++) {
      dp[0][j] = j;
    }

    for (int i = 1; i <= m; i++) {
      for (int j = 1; j <= n; j++) {
        final int cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
        int best = math.min(
          math.min(dp[i - 1][j] + 1, dp[i][j - 1] + 1),
          dp[i - 1][j - 1] + cost,
        );
        if (i > 1 &&
            j > 1 &&
            a.codeUnitAt(i - 1) == b.codeUnitAt(j - 2) &&
            a.codeUnitAt(i - 2) == b.codeUnitAt(j - 1)) {
          best = math.min(best, dp[i - 2][j - 2] + 1);
        }
        dp[i][j] = best;
      }
    }
    return dp[m][n];
  }

  static String _requireNonEmptyString(Object? value, String field) {
    if (value is! String || value.trim().isEmpty) {
      throw FormatException('Registry missing or invalid "$field".');
    }
    return value.trim();
  }

  static List<String> _requireStringList(Object? value, String field) {
    if (value is! List) {
      throw FormatException('Registry missing list "$field".');
    }
    final List<String> out = <String>[];
    for (final Object? v in value) {
      if (v is! String || v.trim().isEmpty) {
        throw FormatException('Invalid string item in "$field".');
      }
      out.add(v.trim());
    }
    return out;
  }

  static List<String> _optionalStringList(Object? value, String field) {
    if (value == null) {
      return const <String>[];
    }
    return _requireStringList(value, field);
  }

  /// Strict ISO-8601 calendar date validator (`YYYY-MM-DD`).
  ///
  /// Rejects overflowed calendar dates such as `2026-11-99` or `2026-02-30`
  /// that Dart's `DateTime.tryParse` silently rolls forward.
  static DateTime _requireStrictIsoDate(Object? value, String field) {
    final String raw = _requireNonEmptyString(value, field);
    final RegExpMatch? m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(raw);
    if (m == null) {
      throw FormatException('Invalid ISO-8601 date in "$field": "$raw".');
    }
    final int y = int.parse(m.group(1)!);
    final int mo = int.parse(m.group(2)!);
    final int d = int.parse(m.group(3)!);
    final DateTime dt = DateTime.utc(y, mo, d);
    if (dt.year != y || dt.month != mo || dt.day != d) {
      throw FormatException('Non-existent calendar date in "$field": "$raw".');
    }
    return dt;
  }

  /// Canonical lowercase ASCII LDH hostname (no DNS root trailing dot, no
  /// leading dot, no consecutive dots, no ports, schemes, spaces, or `@`).
  static final RegExp _canonicalRegistryHostRegex = RegExp(
    r'^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)+$',
  );

  static void _validateRegistryHostSyntax(
    String host,
    String entryId,
    PublicSuffixList? psl,
  ) {
    final String lower = host.toLowerCase();
    if (lower.length > 253 ||
        lower.endsWith('.') ||
        !_canonicalRegistryHostRegex.hasMatch(lower)) {
      throw const FormatException(
        'Invalid canonical host syntax in registry entry.',
      );
    }
    if (psl != null) {
      final PslResult? res = psl.parseHost(lower);
      if (res == null || res.registrableDomain == null) {
        throw const FormatException('Registry host is not a valid PSL domain.');
      }
    }
  }
}
