import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:image/image.dart' as img;

import 'collection_card.dart';

String physicalEdition(String value) {
  final key = value.trim().toLowerCase().replaceAll(RegExp(r'[\s_-]+'), '');
  return switch (key) {
    'first' || 'firstedition' || '1st' || '1stedition' => 'First Edition',
    'limited' || 'limitededition' => 'Limited Edition',
    'unlimited' || 'unlimitededition' => 'Unlimited',
    _ => value.trim(),
  };
}

String physicalFinish(String value) => switch (value.trim().toLowerCase()) {
  'regular' => 'Regular',
  'holo' || 'holographic' => 'Holographic',
  _ => value.trim(),
};

String simulatorCardType(Map<String, dynamic> source) {
  final tags = List<String>.from(source['classifications'] as List);
  if (tags.contains('Mascot')) return 'Mascot';
  if (tags.contains('Support')) {
    return tags.where((t) => t != 'Support').isEmpty
        ? 'Support'
        : 'Support · ${tags.where((t) => t != 'Support').join(', ')}';
  }
  if (tags.contains('World')) return 'World';
  if (tags.any((t) => RegExp(r'^PL\d+$').hasMatch(t))) return 'VTuber';
  return tags.join(' • ');
}

CollectionCard physicalVariantFromBase(
  CollectionCard base,
  String group,
  String edition,
  String finish,
) {
  edition = physicalEdition(edition);
  finish = physicalFinish(finish);
  if (edition.isEmpty || finish.isEmpty) {
    throw const FormatException('Edition and finish are required.');
  }
  final printing = base.catalogId.isEmpty
      ? stableKey('vcard:observed-print', [group, edition])
      : stableKey('vcard:physical-print', [base.identityId, edition]);
  return CollectionCard(
    identityId: base.identityId,
    printingId: printing,
    variantId: stableKey(
      base.catalogId.isEmpty
          ? 'vcard:observed-finish'
          : 'vcard:physical-finish',
      [printing, finish],
    ),
    game: base.game,
    setId: base.setId,
    setName: base.setName,
    name: base.name,
    number: base.number,
    edition: edition,
    finish: finish,
    source: 'manual',
    syncedAt: DateTime.now().toUtc().toIso8601String(),
    creator: base.creator,
    rarity: base.rarity,
    cardType: base.cardType,
    treatments: base.treatments,
    images: base.images,
    artist: base.artist,
    catalogId: base.catalogId,
  );
}

String artworkGroup(CollectionCard c) => c.catalogId.isNotEmpty
    ? stableKey('vcard:source-artwork', [c.catalogId, c.setId])
    : stableKey('artwork', [
        c.game,
        c.setId,
        c.identityId,
        c.number,
        c.treatments,
        c.images,
      ]);

class InspectionItem {
  final String id, name, setName, classification;
  final List<CollectionCard> variants;
  final Map<String, dynamic>? simulator;
  final Map<String, dynamic> metadata;
  final Set<String> verifiedIds;
  final bool complete;
  const InspectionItem({
    required this.id,
    required this.name,
    required this.setName,
    required this.classification,
    required this.variants,
    this.simulator,
    this.metadata = const {},
    this.verifiedIds = const {},
    this.complete = false,
  });
  int get quantity => variants.fold(0, (sum, c) => sum + c.quantity);
  int get verifiedOwned => variants
      .where((c) => verifiedIds.contains(c.variantId) && c.quantity > 0)
      .length;
  String get element => '${metadata['element'] ?? ''}';
  String get description => '${metadata['description'] ?? ''}';
  String get artist =>
      '${metadata['artist'] ?? (variants.isEmpty ? '' : variants.first.artist)}';
  String get pl =>
      '${metadata['power_level'] ?? (simulator?['power_levels'] as List? ?? []).join('/')}';
}

void validateInspectionMetadata(Map<String, dynamic> d) {
  if (d['reference'] is! String ||
      d['verified'] is! bool ||
      d['availability_complete'] is! bool ||
      d['physical_variants'] is! List) {
    throw const FormatException('Invalid inspection metadata.');
  }
  if ((d['verified'] == true || d['availability_complete'] == true) &&
      '${d['reference']}'.trim().isEmpty) {
    throw const FormatException(
      'Verified metadata requires a source reference.',
    );
  }
  for (final k in [
    'element',
    'artist',
    'collector_number',
    'official_url',
    'reference',
  ]) {
    if ('${d[k] ?? ''}'.length > 2000) {
      throw const FormatException('Metadata field too long.');
    }
  }
  if ('${d['description'] ?? ''}'.length > 12000) {
    throw const FormatException('Description too long.');
  }
  final editions = d['editions'];
  if (editions != null &&
      (editions is! List ||
          editions.length > 20 ||
          editions.any(
            (e) => e is! String || e.trim().isEmpty || e.length > 200,
          ))) {
    throw const FormatException('Invalid edition availability.');
  }
  final url = '${d['official_url'] ?? ''}';
  if (url.isNotEmpty) {
    final u = Uri.tryParse(url);
    if (u == null ||
        u.scheme != 'https' ||
        ![
          'vcardtcg.com',
          'www.vcardtcg.com',
          'scryfall.com',
        ].contains(u.host) ||
        u.userInfo.isNotEmpty) {
      throw const FormatException('Use an official card-page URL.');
    }
  }
  final keys = <String>{};
  for (final v in d['physical_variants'] as List) {
    if (v is! Map ||
        v['edition'] is! String ||
        v['finish'] is! String ||
        '${v['edition']}'.trim().isEmpty ||
        '${v['finish']}'.trim().isEmpty ||
        v['verified'] is! bool ||
        !keys.add(jsonEncode([v['edition'], v['finish']])) ||
        '${v['edition']}'.length > 200 ||
        '${v['finish']}'.length > 200) {
      throw const FormatException('Invalid or duplicate physical variant.');
    }
    if (v['verified'] == true &&
        ('${v['reference'] ?? d['reference'] ?? ''}'.isEmpty ||
            d['verified'] != true)) {
      throw const FormatException(
        'Verified variants need verified source metadata.',
      );
    }
  }
  if (d['availability_complete'] == true &&
      ((d['physical_variants'] as List).isEmpty ||
          (d['physical_variants'] as List).any(
            (v) => (v as Map)['verified'] != true,
          ))) {
    throw const FormatException(
      'Complete availability requires verified variants.',
    );
  }
  if (d['availability_complete'] == true &&
      editions is List &&
      editions.any(
        (e) => !(d['physical_variants'] as List).any(
          (v) =>
              physicalEdition(v['edition'] as String) ==
              physicalEdition(e as String),
        ),
      )) {
    throw const FormatException(
      'Finish availability is missing for a listed edition.',
    );
  }
}

void validateInspectionTables(Map<String, List<Map<String, Object?>>> tables) {
  for (final row in tables['card_inspection_metadata']!) {
    validateInspectionMetadata(
      Map<String, dynamic>.from(jsonDecode(row['data'] as String) as Map),
    );
  }
  var size = 0;
  for (final row in tables['card_artwork_cache']!) {
    final d = jsonDecode(row['data'] as String) as Map;
    final bytes = base64Decode(d['bytes'] as String);
    size += bytes.length;
    if (bytes.length < 8 ||
        bytes.length > 2 * 1024 * 1024 ||
        !((bytes[0] == 137 &&
                bytes[1] == 80 &&
                bytes[2] == 78 &&
                bytes[3] == 71) ||
            (bytes[0] == 255 && bytes[1] == 216 && bytes[2] == 255)) ||
        d['size'] != bytes.length ||
        d['sha256'] != sha256.convert(bytes).toString() ||
        d['source'] != 'local-tts-sheet' ||
        d['reference'] is! String) {
      throw const FormatException('Invalid cached card artwork.');
    }
    final info = img.findDecoderForData(bytes)?.startDecode(bytes);
    if (info == null ||
        info.width < 1 ||
        info.height < 1 ||
        info.width > 2048 ||
        info.height > 2048) {
      throw const FormatException('Invalid artwork dimensions.');
    }
  }
  if (size > 96 * 1024 * 1024) {
    throw const FormatException('Artwork cache exceeds supported backup size.');
  }
}
