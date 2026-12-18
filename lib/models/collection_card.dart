import 'dart:convert';

import 'package:crypto/crypto.dart';

String stableKey(String namespace, Object value) =>
    '$namespace:${sha256.convert(utf8.encode(jsonEncode(value)))}';
const collectionTables = [
  'card_identities',
  'card_printings',
  'card_variants',
  'card_ownership',
  'card_checklists',
  'vcard_catalog_sets',
  'vcard_creators',
  'vcard_creator_links',
  'vcard_catalog_runs',
  'vcard_catalog_state',
  'card_user_details',
  'card_local_images',
  'vcard_simulator_cards',
  'vcard_simulator_imports',
  'card_inspection_metadata',
  'card_artwork_cache',
];

class CollectionCard {
  final String identityId,
      printingId,
      variantId,
      game,
      setId,
      setName,
      name,
      number,
      edition,
      finish,
      creator,
      rarity,
      source,
      syncedAt,
      language,
      artist,
      sourceUrl,
      creatorId,
      cardType,
      artworkReference,
      artworkLabel,
      designation,
      userNotes,
      acquisition;
  final String catalogId;
  final List<String> images, faces, treatments;
  final bool promo,
      token,
      topper,
      paper,
      creatorVerified,
      alternateArt,
      specialEdition;
  final int quantity;
  const CollectionCard({
    required this.identityId,
    required this.printingId,
    required this.variantId,
    required this.game,
    required this.setId,
    required this.setName,
    required this.name,
    required this.number,
    required this.edition,
    required this.finish,
    this.creator = '',
    this.rarity = '',
    required this.source,
    required this.syncedAt,
    this.artist = '',
    this.sourceUrl = '',
    this.language = '',
    this.images = const [],
    this.faces = const [],
    this.treatments = const [],
    this.promo = false,
    this.token = false,
    this.topper = false,
    this.paper = true,
    this.quantity = 0,
    this.creatorId = '',
    this.cardType = '',
    this.artworkReference = '',
    this.artworkLabel = '',
    this.designation = '',
    this.userNotes = '',
    this.acquisition = '',
    this.creatorVerified = false,
    this.alternateArt = false,
    this.specialEdition = false,
    this.catalogId = '',
  });
  Map<String, dynamic> metadata() => {
    'set_name': setName,
    'name': name,
    'number': number,
    'edition': edition,
    'creator': creator,
    'rarity': rarity,
    'source': source,
    'synced_at': syncedAt,
    'artist': artist,
    'source_url': sourceUrl,
    'language': language,
    'images': images,
    'faces': faces,
    'treatments': treatments,
    'promo': promo,
    'token': token,
    'topper': topper,
    'paper': paper,
    'creator_id': creatorId,
    'creator_verified': creatorVerified,
    'card_type': cardType,
    'artwork_reference': artworkReference,
    'artwork_label': artworkLabel,
    'designation': designation,
    'alternate_art': alternateArt,
    'special_edition': specialEdition,
    'catalog_id': catalogId,
  };
  factory CollectionCard.joined(Map<String, Object?> row) {
    final m = jsonDecode(row['data'] as String) as Map<String, dynamic>;
    final personal = jsonDecode(row['user_data'] as String? ?? '{}') as Map;
    return CollectionCard(
      identityId: row['identity_id'] as String,
      printingId: row['printing_id'] as String,
      variantId: row['variant_id'] as String,
      game: row['game'] as String,
      setId: row['set_id'] as String,
      setName: m['set_name'] as String,
      name: m['name'] as String,
      number: m['number'] as String,
      edition: m['edition'] as String,
      finish: row['finish'] as String,
      creator: m['creator'] as String,
      rarity: m['rarity'] as String,
      source: m['source'] as String,
      syncedAt: m['synced_at'] as String,
      artist: m['artist'] as String? ?? '',
      sourceUrl: m['source_url'] as String? ?? '',
      language: m['language'] as String,
      images: List<String>.from(m['images'] as List),
      faces: List<String>.from(m['faces'] as List),
      treatments: List<String>.from(m['treatments'] as List),
      promo: m['promo'] as bool,
      token: m['token'] as bool,
      topper: m['topper'] as bool,
      paper: m['paper'] as bool,
      quantity: (row['quantity'] as int?) ?? 0,
      creatorId: m['creator_id'] as String? ?? '',
      creatorVerified: m['creator_verified'] as bool? ?? false,
      cardType: m['card_type'] as String? ?? '',
      artworkReference: m['artwork_reference'] as String? ?? '',
      artworkLabel: m['artwork_label'] as String? ?? '',
      designation: m['designation'] as String? ?? '',
      alternateArt: m['alternate_art'] as bool? ?? false,
      specialEdition: m['special_edition'] as bool? ?? false,
      userNotes: personal['notes'] as String? ?? '',
      acquisition: personal['acquisition'] as String? ?? '',
      catalogId: m['catalog_id'] as String? ?? '',
    );
  }
  void validate() {
    if (!['mtg', 'vcard'].contains(game) ||
        [
          identityId,
          printingId,
          variantId,
          setId,
          setName,
          name,
          finish,
        ].any((s) => s.trim().isEmpty || s.length > 1000) ||
        number.length > 200 ||
        edition.length > 500 ||
        creator.length > 500 ||
        ![
          'scryfall',
          'manual',
          'csv',
          'legacy-manual',
          'catalog-manual',
          'catalog-csv',
          'catalog-snapshot',
        ].contains(source) ||
        DateTime.tryParse(syncedAt) == null ||
        quantity < 0 ||
        quantity > 10000000000 ||
        images.length > 4 ||
        faces.length > 4 ||
        treatments.length > 50) {
      throw const FormatException('Invalid collection metadata.');
    }
    if (sourceUrl.isNotEmpty) {
      final u = Uri.tryParse(sourceUrl);
      if (u == null ||
          u.scheme != 'https' ||
          !(game == 'mtg'
              ? u.host == 'scryfall.com'
              : ['www.vcardtcg.com', 'vcardtcg.com'].contains(u.host)) ||
          u.userInfo.isNotEmpty) {
        throw const FormatException('Invalid attribution link.');
      }
    }
    if (artworkReference.length > 2048 ||
        artworkLabel.length > 500 ||
        designation.length > 500 ||
        cardType.length > 200 ||
        creatorId.length > 1000 ||
        catalogId.length > 1000 ||
        userNotes.length > 8000 ||
        acquisition.length > 2000) {
      throw const FormatException('Oversized card metadata.');
    }
    if (artworkReference.isNotEmpty) {
      final u = Uri.tryParse(artworkReference);
      if (u == null ||
          u.scheme != 'https' ||
          u.host.isEmpty ||
          u.userInfo.isNotEmpty) {
        throw const FormatException('Invalid image reference.');
      }
    }
    for (final image in images) {
      final u = Uri.tryParse(image);
      if (u == null ||
          u.scheme != 'https' ||
          u.host != 'cards.scryfall.io' ||
          u.userInfo.isNotEmpty) {
        throw const FormatException('Unsupported artwork origin.');
      }
    }
  }
}

class CompletionRules {
  final bool promos,
      tokens,
      toppers,
      special,
      alternateArt,
      holos,
      specialEditions;
  const CompletionRules({
    this.promos = false,
    this.tokens = false,
    this.toppers = false,
    this.special = true,
    this.alternateArt = true,
    this.holos = true,
    this.specialEditions = true,
  });
  factory CompletionRules.fromJson(Map data) => CompletionRules(
    promos: data['promos'] as bool? ?? false,
    tokens: data['tokens'] as bool? ?? false,
    toppers: data['toppers'] as bool? ?? false,
    special: data['special'] as bool? ?? true,
    alternateArt: data['alternate_art'] as bool? ?? true,
    holos: data['holos'] as bool? ?? true,
    specialEditions: data['special_editions'] as bool? ?? true,
  );
  Map<String, bool> toJson() => {
    'promos': promos,
    'tokens': tokens,
    'toppers': toppers,
    'special': special,
    if (!alternateArt) 'alternate_art': false,
    if (!holos) 'holos': false,
    if (!specialEditions) 'special_editions': false,
  };
  bool eligible(CollectionCard c) =>
      c.paper &&
      (promos || !c.promo) &&
      (tokens || !c.token) &&
      (toppers || !c.topper) &&
      (special || c.treatments.isEmpty || c.alternateArt) &&
      (alternateArt || !c.alternateArt) &&
      (specialEditions || !c.specialEdition) &&
      (holos ||
          !RegExp(
            r'holo|etched|(?<!non)foil',
            caseSensitive: false,
          ).hasMatch(c.finish));
}

class Completion {
  final int bases, ownedBases, variants, ownedVariants;
  const Completion(
    this.bases,
    this.ownedBases,
    this.variants,
    this.ownedVariants,
  );
  static Completion calculate(
    List<CollectionCard> cards,
    CompletionRules rules,
  ) {
    final eligible = cards.where(rules.eligible).toList();
    String base(CollectionCard c) => jsonEncode(
      c.game == 'vcard' ? [c.identityId] : [c.identityId, c.edition],
    );
    return Completion(
      eligible.map(base).toSet().length,
      eligible.where((c) => c.quantity > 0).map(base).toSet().length,
      eligible.map((c) => c.variantId).toSet().length,
      eligible
          .where((c) => c.quantity > 0)
          .map((c) => c.variantId)
          .toSet()
          .length,
    );
  }
}

int compareCollectorNumbers(String a, String b) {
  final pattern = RegExp(r'\d+|\D+');
  final aa = pattern.allMatches(a).map((m) => m.group(0)!).toList(),
      bb = pattern.allMatches(b).map((m) => m.group(0)!).toList();
  for (var i = 0; i < aa.length && i < bb.length; i++) {
    final n = int.tryParse(aa[i]), m = int.tryParse(bb[i]);
    final result = n != null && m != null
        ? n.compareTo(m)
        : aa[i].toLowerCase().compareTo(bb[i].toLowerCase());
    if (result != 0) return result;
  }
  return aa.length.compareTo(bb.length);
}
