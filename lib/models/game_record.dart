import 'dart:convert';

import 'booster_entry.dart';

const vcardSets = [
  'Divine Chaos',
  'Fractured Paradox',
  'Rising Stars',
  'Awakened Worlds',
];
// Official gallery filter labels, not MTG rarities. These classifications mix
// rarity and type; enter each physical card once under its chosen classification.
const vcardClasses = [
  'Uncommon',
  'Rare',
  'Ultra Rare',
  'God Rare',
  'Support',
  'Secret Rare',
  'Mascot',
  'Promo',
  'World',
  'Box Topper',
  'Paradox',
  'Unclassified',
];

/// Local IDs identify ownership records permanently. Catalog IDs are separate,
/// nullable references so future catalogs never replace a user's ownership ID.
class GameRecord {
  final String id, game, kind, set, edition, date, notes, createdAt;
  final int? price;
  final int packs, quantity;
  final String? boxId, openingId, catalogId, variantId;
  final String name,
      creator,
      number,
      classification,
      finish,
      variant,
      baseId,
      boosterType;
  final bool gold;
  final Map<String, int> counts;
  GameRecord({
    String? id,
    this.game = 'vcard',
    required this.kind,
    required this.set,
    this.edition = '',
    required this.date,
    this.notes = '',
    this.price,
    this.packs = 1,
    this.quantity = 1,
    this.boxId,
    this.openingId,
    this.catalogId,
    this.variantId,
    this.name = '',
    this.creator = '',
    this.number = '',
    this.classification = 'Unclassified',
    this.finish = '',
    this.variant = '',
    this.baseId = '',
    this.boosterType = 'Booster Pack',
    this.gold = false,
    Map<String, int> counts = const {},
    String? createdAt,
  }) : id = id ?? newEntryId(),
       createdAt = createdAt ?? DateTime.now().toUtc().toIso8601String(),
       counts = Map.unmodifiable(counts);
  int get cardCount => counts.values.fold(0, (a, b) => a + b);
  Map<String, dynamic> toJson() => {
    'id': id,
    'game': game,
    'kind': kind,
    'set': set,
    'edition': edition,
    'date': date,
    'notes': notes,
    'price': price,
    'packs': packs,
    'quantity': quantity,
    'boxId': boxId,
    'openingId': openingId,
    'catalogId': catalogId,
    'variantId': variantId,
    'name': name,
    'creator': creator,
    'number': number,
    'classification': classification,
    'finish': finish,
    'variant': variant,
    'baseId': baseId,
    'boosterType': boosterType,
    'gold': gold,
    'counts': counts,
    'createdAt': createdAt,
  };
  factory GameRecord.fromJson(Map<String, dynamic> j) => GameRecord(
    id: j['id'] as String,
    game: j['game'] as String,
    kind: j['kind'] as String,
    set: j['set'] as String,
    date: j['date'] as String,
    edition: j['edition'] as String,
    notes: j['notes'] as String,
    price: j['price'] as int?,
    packs: j['packs'] as int,
    quantity: j['quantity'] as int,
    boxId: j['boxId'] as String?,
    openingId: j['openingId'] as String?,
    catalogId: j['catalogId'] as String?,
    variantId: j['variantId'] as String?,
    name: j['name'] as String,
    creator: j['creator'] as String,
    number: j['number'] as String,
    classification: j['classification'] as String,
    finish: j['finish'] as String,
    variant: j['variant'] as String,
    baseId: j['baseId'] as String,
    boosterType: j['boosterType'] as String,
    gold: j['gold'] as bool,
    counts: Map<String, int>.from(j['counts'] as Map),
    createdAt: j['createdAt'] as String,
  );
  Map<String, Object?> toRow() => {
    'id': id,
    'game': game,
    'kind': kind,
    'data': jsonEncode(toJson()),
  };
  factory GameRecord.fromRow(Map<String, Object?> row) {
    final record = GameRecord.fromJson(
      jsonDecode(row['data'] as String) as Map<String, dynamic>,
    );
    if (record.id != row['id'] ||
        record.game != row['game'] ||
        record.kind != row['kind']) {
      throw const FormatException('Record identity does not match.');
    }
    return record;
  }
  String get baseKey => baseId.isNotEmpty
      ? baseId
      : jsonEncode([
          game,
          set,
          number.trim().toLowerCase(),
          name.trim().toLowerCase(),
          creator.trim().toLowerCase(),
        ]);
  String get variantKey =>
      variantId ??
      jsonEncode([baseKey, edition, finish, variant, classification]);
  void validate() {
    final parsed = DateTime.tryParse(date);
    if (id.isEmpty ||
        !['mtg', 'vcard'].contains(game) ||
        !['box', 'opening', 'card'].contains(kind) ||
        set.trim().isEmpty ||
        parsed == null ||
        calendarDate(parsed) != date ||
        DateTime.tryParse(createdAt) == null ||
        (price != null && (price! < 0 || price! > 999999999999)) ||
        packs < 1 ||
        packs > 100000 ||
        quantity < 1 ||
        quantity > 100000 ||
        notes.length > 4000 ||
        [
          set,
          edition,
          name,
          creator,
          number,
          classification,
          finish,
          variant,
          baseId,
          boosterType,
        ].any((s) => s.length > 500)) {
      throw const FormatException(
        'Check required fields, dates, prices and quantities.',
      );
    }
    if ((kind != 'opening' && boxId != null) ||
        (kind != 'card' && openingId != null) ||
        (kind == 'opening' && (packs != 1 || boosterType.trim().isEmpty)) ||
        ((boxId != null || openingId != null) && price != null) ||
        (kind == 'card' && name.trim().isEmpty) ||
        counts.entries.any(
          (e) => !vcardClasses.contains(e.key) || e.value < 0 || e.value > 9999,
        ) ||
        (game == 'vcard' && !vcardClasses.contains(classification)) ||
        catalogId != null ||
        variantId != null) {
      // No verified catalog is shipped yet. Never falsely label manual data verified.
      throw const FormatException(
        'Invalid classification, link or catalog provenance. Linked pulls and packs cannot have a second price.',
      );
    }
  }
}

/// Validates the entire graph before writes/restore. No dangling associations or
/// over-opened boxes can be introduced by editing a parent or importing JSON.
void validateGameRecords(List<GameRecord> records) {
  final byId = {for (final r in records) r.id: r};
  if (byId.length != records.length || records.length > 100000) {
    throw const FormatException('Duplicate IDs or too many game records.');
  }
  for (final r in records) {
    r.validate();
    if (r.boxId != null || r.openingId != null) {
      final parent = byId[r.boxId ?? r.openingId];
      if (parent == null ||
          parent.kind != (r.boxId != null ? 'box' : 'opening') ||
          parent.game != r.game ||
          parent.set != r.set ||
          parent.edition != r.edition) {
        throw const FormatException(
          'Linked records must share game, set and edition.',
        );
      }
    }
  }
  final opened = <String, int>{};
  for (final r in records) {
    if (r.boxId != null) {
      opened.update(r.boxId!, (n) => n + 1, ifAbsent: () => 1);
    }
  }
  for (final box in records.where((r) => r.kind == 'box')) {
    if ((opened[box.id] ?? 0) > box.packs) {
      throw const FormatException('This box has no remaining packs.');
    }
  }
}

class GameStats {
  final List<GameRecord> records;
  GameStats(this.records);
  List<GameRecord> ofKind(String kind) =>
      records.where((r) => r.kind == kind).toList();
  int get spent => records
      .where((r) => r.boxId == null && r.openingId == null)
      .fold(0, (s, r) => s + (r.price ?? 0));
  int get unknownPrices => records
      .where((r) => r.boxId == null && r.openingId == null && r.price == null)
      .length;
  int get owned => ofKind('card').fold(0, (s, r) => s + r.quantity);
  int get unique => ofKind('card').map((r) => r.baseKey).toSet().length;
  int get variants => ofKind('card').map((r) => r.variantKey).toSet().length;
  int get duplicates => owned - variants;
  int get loggedPulls => ofKind('opening').fold(0, (s, r) => s + r.cardCount);
  int opened(GameRecord box) => records.where((r) => r.boxId == box.id).length;
  Map<String, int> get rarityTotals {
    final totals = {for (final c in vcardClasses) c: 0};
    for (final r in ofKind('opening')) {
      for (final c in r.counts.entries) {
        totals[c.key] = totals[c.key]! + c.value;
      }
    }
    return totals;
  }
}
