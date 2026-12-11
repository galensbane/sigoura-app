import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:sigoura_engine/sigoura_engine.dart';

/// Separate, app-owned sender-domain dataset.
///
/// It lives outside the frozen engine assets and their manifest, has its own
/// SHA-256 pin and is validated strictly. A documented email domain means only
/// that the organization's own primary source publishes email addresses at
/// that domain. It is not a verified mailbox, an authenticated sender or
/// authorized sending infrastructure.
const String kAssetPathSenderDataset =
    'assets/sender/gr_sender_domains.v1.json';
const String kSenderDatasetSha256 =
    'faeb44279905af5531a46135549a3f3c19a4b5a5d7f439786f1646b5b07055f2';

/// Entries older than this lose documented status (staleness is disclosed).
const int kSenderDatasetStaleDays = 180;
const int kSenderDatasetMaxBytes = 64 * 1024;

const Set<String> kSenderEvidenceTypes = <String>{
  'stated_sender',
  'published_contact',
};

@immutable
class SenderDomainRecord {
  const SenderDomainRecord({
    required this.organizationId,
    required this.domain,
    required this.evidence,
    required this.verifiedAt,
  });

  final String organizationId;
  final String domain;
  final String evidence;
  final DateTime verifiedAt;

  bool isStaleAt(DateTime referenceUtc) =>
      referenceUtc.difference(verifiedAt).inDays > kSenderDatasetStaleDays;
}

@immutable
class SenderDomainDataset {
  const SenderDomainDataset._({
    required this.datasetVersion,
    required Map<String, SenderDomainRecord> byDomain,
  }) : _byDomain = byDomain;

  final String datasetVersion;
  final Map<String, SenderDomainRecord> _byDomain;

  Iterable<SenderDomainRecord> get records => _byDomain.values;

  /// Exact, case-insensitive ASCII domain lookup. No wildcard or suffix logic.
  SenderDomainRecord? lookup(String domain) => _byDomain[domain.toLowerCase()];

  static const Set<String> _topKeys = <String>{
    'schemaVersion',
    'datasetVersion',
    'registryVersion',
    'generatedAt',
    'entries',
  };
  static const Set<String> _entryKeys = <String>{
    'organizationId',
    'emailDomains',
  };
  static const Set<String> _domainKeys = <String>{
    'domain',
    'evidence',
    'verifiedAt',
    'sources',
  };
  static const Set<String> _sourceKeys = <String>{
    'title',
    'url',
    'verifiedAt',
    'sourceType',
  };
  static final RegExp _semver = RegExp(r'^\d+\.\d+\.\d+$');
  static final RegExp _isoDate = RegExp(r'^\d{4}-\d{2}-\d{2}$');
  static final RegExp _asciiDomain = RegExp(
    r'^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)+$',
  );

  /// Strictly parses and validates [rawJson] against the verified [registry]
  /// and [psl]. Throws [FormatException] on any violation.
  factory SenderDomainDataset.parse(
    String rawJson, {
    required TrustedDomainRegistry registry,
    required PublicSuffixList psl,
  }) {
    final Object? decoded = jsonDecode(rawJson);
    if (decoded is! Map<String, Object?>) {
      throw const FormatException('root');
    }
    _requireExactKeys(decoded, _topKeys, 'root');
    if (decoded['schemaVersion'] != '1.0.0') {
      throw const FormatException('schemaVersion');
    }
    final String datasetVersion = _string(decoded['datasetVersion'], 'version');
    if (!_semver.hasMatch(datasetVersion)) {
      throw const FormatException('datasetVersion');
    }
    if (decoded['registryVersion'] != registry.registryVersion) {
      throw const FormatException('registryVersion');
    }
    final DateTime generatedAt = _date(decoded['generatedAt'], 'generatedAt');

    final Map<String, RegistryEntry> entriesById = <String, RegistryEntry>{
      for (final RegistryEntry e in registry.entries) e.id: e,
    };

    final Object? rawEntries = decoded['entries'];
    if (rawEntries is! List<Object?> || rawEntries.isEmpty) {
      throw const FormatException('entries');
    }
    final Set<String> seenOrganizations = <String>{};
    final Map<String, SenderDomainRecord> byDomain =
        <String, SenderDomainRecord>{};

    for (final Object? rawEntry in rawEntries) {
      if (rawEntry is! Map<String, Object?>) {
        throw const FormatException('entry');
      }
      _requireExactKeys(rawEntry, _entryKeys, 'entry');
      final String organizationId = _string(
        rawEntry['organizationId'],
        'organizationId',
      );
      final RegistryEntry? organization = entriesById[organizationId];
      if (organization == null) {
        throw const FormatException('unknown organizationId');
      }
      if (!seenOrganizations.add(organizationId)) {
        throw const FormatException('duplicate organizationId');
      }
      final Set<String> officialRegistrables = <String>{
        for (final String host in organization.exactHosts)
          ?psl.parseHost(host)?.registrableDomain?.toLowerCase(),
      };

      final Object? rawDomains = rawEntry['emailDomains'];
      if (rawDomains is! List<Object?> || rawDomains.isEmpty) {
        throw const FormatException('emailDomains');
      }
      for (final Object? rawDomain in rawDomains) {
        if (rawDomain is! Map<String, Object?>) {
          throw const FormatException('emailDomain');
        }
        _requireExactKeys(rawDomain, _domainKeys, 'emailDomain');
        final String domain = _string(rawDomain['domain'], 'domain');
        if (domain.length > 253 ||
            !_asciiDomain.hasMatch(domain) ||
            RegExp(r'^[0-9]+$').hasMatch(domain.split('.').last)) {
          throw const FormatException('domain syntax');
        }
        final String? registrable = psl
            .parseHost(domain)
            ?.registrableDomain
            ?.toLowerCase();
        if (registrable == null) {
          throw const FormatException('public suffix');
        }
        if (byDomain.containsKey(domain)) {
          throw const FormatException('duplicate domain owner');
        }
        final String evidence = _string(rawDomain['evidence'], 'evidence');
        if (!kSenderEvidenceTypes.contains(evidence)) {
          throw const FormatException('evidence');
        }
        final DateTime verifiedAt = _date(
          rawDomain['verifiedAt'],
          'verifiedAt',
        );
        if (verifiedAt.isAfter(generatedAt)) {
          throw const FormatException('verifiedAt after generatedAt');
        }

        final Object? rawSources = rawDomain['sources'];
        if (rawSources is! List<Object?> || rawSources.isEmpty) {
          throw const FormatException('sources');
        }
        for (final Object? rawSource in rawSources) {
          if (rawSource is! Map<String, Object?>) {
            throw const FormatException('source');
          }
          _requireExactKeys(rawSource, _sourceKeys, 'source');
          _string(rawSource['title'], 'source.title');
          if (rawSource['sourceType'] != 'primary_official') {
            throw const FormatException('source.sourceType');
          }
          final DateTime sourceDate = _date(
            rawSource['verifiedAt'],
            'source.verifiedAt',
          );
          if (sourceDate.isAfter(generatedAt)) {
            throw const FormatException('source.verifiedAt');
          }
          final Uri? url = Uri.tryParse(_string(rawSource['url'], 'url'));
          if (url == null ||
              url.scheme != 'https' ||
              url.host.isEmpty ||
              url.userInfo.isNotEmpty ||
              url.hasPort) {
            throw const FormatException('source.url');
          }
          // Primary source: served from the organization's own registry
          // website (registrable domain of one of its listed hosts).
          final String? sourceRegistrable = psl
              .parseHost(url.host.toLowerCase())
              ?.registrableDomain
              ?.toLowerCase();
          if (sourceRegistrable == null ||
              !officialRegistrables.contains(sourceRegistrable)) {
            throw const FormatException('source not primary');
          }
        }

        byDomain[domain] = SenderDomainRecord(
          organizationId: organizationId,
          domain: domain,
          evidence: evidence,
          verifiedAt: verifiedAt,
        );
      }
    }

    return SenderDomainDataset._(
      datasetVersion: datasetVersion,
      byDomain: Map<String, SenderDomainRecord>.unmodifiable(byDomain),
    );
  }

  static void _requireExactKeys(
    Map<String, Object?> map,
    Set<String> keys,
    String field,
  ) {
    if (map.length != keys.length || !map.keys.toSet().containsAll(keys)) {
      throw FormatException('keys:$field');
    }
  }

  static String _string(Object? value, String field) {
    if (value is! String || value.trim().isEmpty) {
      throw FormatException(field);
    }
    return value;
  }

  static DateTime _date(Object? value, String field) {
    if (value is! String || !_isoDate.hasMatch(value)) {
      throw FormatException(field);
    }
    final List<int> parts = value.split('-').map(int.parse).toList();
    final DateTime parsed = DateTime.utc(parts[0], parts[1], parts[2]);
    if (parsed.year != parts[0] ||
        parsed.month != parts[1] ||
        parsed.day != parts[2]) {
      throw FormatException(field);
    }
    return parsed;
  }
}

enum SenderReferenceStatus { available, unavailable }

/// Verified sender reference context attached to a ready engine session.
///
/// [psl] and [registry] come from the already SHA-256-verified engine assets
/// (frozen public parsers only). [dataset] is null when the separate sender
/// dataset is missing, corrupt, fails its pin or is incompatible; message-only
/// and URL-only checks never depend on it.
@immutable
class SenderReferenceContext {
  const SenderReferenceContext({
    required this.psl,
    required this.registry,
    required this.dataset,
  });

  static const SenderReferenceContext unavailable = SenderReferenceContext(
    psl: null,
    registry: null,
    dataset: null,
  );

  final PublicSuffixList? psl;
  final TrustedDomainRegistry? registry;
  final SenderDomainDataset? dataset;

  SenderReferenceStatus get datasetStatus => dataset == null
      ? SenderReferenceStatus.unavailable
      : SenderReferenceStatus.available;
}

/// Verifies byte size and the SHA-256 pin over the exact asset [bytes]
/// before decoding, then strict UTF-8 decoding and schema. Returns null on any
/// failure (never throws).
SenderDomainDataset? verifySenderDatasetBytes(
  List<int>? bytes, {
  required String expectedSha256,
  required TrustedDomainRegistry registry,
  required PublicSuffixList psl,
}) {
  try {
    if (bytes == null || bytes.length > kSenderDatasetMaxBytes) {
      return null;
    }
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(expectedSha256) ||
        sha256HexBytes(bytes) != expectedSha256) {
      return null;
    }
    final String rawJson = utf8.decode(bytes);
    return SenderDomainDataset.parse(rawJson, registry: registry, psl: psl);
  } on Object {
    return null;
  }
}

/// Verifies an in-memory dataset string (test and override path) through the
/// same byte-level check as the bundled asset. Never throws.
SenderDomainDataset? verifySenderDataset(
  String? rawJson, {
  required String expectedSha256,
  required TrustedDomainRegistry registry,
  required PublicSuffixList psl,
}) {
  return verifySenderDatasetBytes(
    rawJson == null ? null : utf8.encode(rawJson),
    expectedSha256: expectedSha256,
    registry: registry,
    psl: psl,
  );
}

/// Loads the bundled dataset bytes from [bundle] and verifies them before
/// decoding. Never throws.
Future<SenderDomainDataset?> loadBundledSenderDataset(
  AssetBundle bundle, {
  required TrustedDomainRegistry registry,
  required PublicSuffixList psl,
  String expectedSha256 = kSenderDatasetSha256,
}) async {
  try {
    final ByteData data = await bundle.load(kAssetPathSenderDataset);
    return verifySenderDatasetBytes(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      expectedSha256: expectedSha256,
      registry: registry,
      psl: psl,
    );
  } on Object {
    return null;
  }
}
