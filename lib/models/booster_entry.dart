import 'dart:math';

const boosterTypes = [
  'Play Booster',
  'Draft Booster',
  'Set Booster',
  'Collector Booster',
  'Jumpstart Booster',
  'Other',
];
// Preserve the existing C/U/R/M/F indexes; L and T are distinct categories.
const rarityLabels = [
  'Common',
  'Uncommon',
  'Rare',
  'Mythic Rare',
  'Foil',
  'Basic Land (L)',
  'Token / Other (T)',
];
const counterCodes = ['C', 'U', 'R', 'M', 'F', 'L', 'T'];
const playableCounterIndexes = [0, 1, 2, 3, 5];

String calendarDate(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
String newEntryId() {
  final random = Random.secure();
  return List.generate(
    16,
    (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}

String integerText(int value) => value.toString().replaceAllMapped(
  RegExp(r'\B(?=(\d{3})+(?!\d))'),
  (_) => ',',
);
String money(int cents) =>
    '\$${integerText(cents ~/ 100)}.${(cents % 100).toString().padLeft(2, '0')}';
String priceInput(int cents) =>
    '${cents ~/ 100}.${(cents % 100).toString().padLeft(2, '0')}';
int? parsePrice(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return null;
  if (!RegExp(r'^\d{1,10}(\.\d{1,2})?$').hasMatch(text)) {
    throw const FormatException(
      'Use a positive amount with up to two decimal places, such as 5.99.',
    );
  }
  final parts = text.split('.');
  return int.parse(parts.first) * 100 +
      (parts.length == 2 ? int.parse(parts.last.padRight(2, '0')) : 0);
}

class BoosterEntry {
  final String id, setName, boosterType, openedOn, notes, createdAt, updatedAt;
  final String? setCode, scryfallSetId;
  final String setSource;
  final int? priceCents;
  final int commons, uncommons, rares, mythics, foils, basicLands, tokensOther;
  const BoosterEntry({
    required this.id,
    required this.setName,
    required this.boosterType,
    required this.openedOn,
    required this.priceCents,
    required this.commons,
    required this.uncommons,
    required this.rares,
    required this.mythics,
    required this.foils,
    this.basicLands = 0,
    this.tokensOther = 0,
    required this.notes,
    required this.createdAt,
    required this.updatedAt,
    this.setCode,
    this.scryfallSetId,
    this.setSource = 'legacy',
  });
  int get totalCards => commons + uncommons + rares + mythics + basicLands;
  int get totalItems => totalCards + tokensOther;
  List<int> get counts => [
    commons,
    uncommons,
    rares,
    mythics,
    foils,
    basicLands,
    tokensOther,
  ];
  void validate() {
    if (id.isEmpty || setName.trim().isEmpty || boosterType.trim().isEmpty) {
      throw const FormatException('Set and booster type are required.');
    }
    if (!['legacy', 'catalog', 'custom'].contains(setSource) ||
        (setSource == 'catalog' &&
            (scryfallSetId == null || setCode == null)) ||
        (setSource == 'custom' && scryfallSetId != null)) {
      throw const FormatException('Invalid set selection.');
    }
    final date = DateTime.tryParse(openedOn);
    if (date == null || calendarDate(date) != openedOn) {
      throw const FormatException('Choose a valid opening date.');
    }
    if (counts.any((count) => count < 0 || count > 9999)) {
      throw const FormatException('Counts must be between 0 and 9,999.');
    }
    if (foils > totalItems) {
      throw const FormatException(
        'Foils overlap C/U/R/M/L/T counts and cannot exceed the total recorded items.',
      );
    }
    if (priceCents != null && (priceCents! < 0 || priceCents! > 999999999999)) {
      throw const FormatException('Price is outside the supported range.');
    }
  }

  factory BoosterEntry.fromMap(Map<String, Object?> row) => BoosterEntry(
    id: row['id'] as String,
    setName: row['set_name'] as String,
    setCode: row['set_code'] as String?,
    scryfallSetId: row['scryfall_set_id'] as String?,
    setSource: row['set_source'] as String? ?? 'legacy',
    boosterType: row['booster_type'] as String,
    openedOn: row['opened_on'] as String,
    priceCents: row['price_cents'] as int?,
    commons: row['commons'] as int,
    uncommons: row['uncommons'] as int,
    rares: row['rares'] as int,
    mythics: row['mythics'] as int,
    foils: row['foils'] as int,
    basicLands: row['basic_lands'] as int? ?? 0,
    tokensOther: row['tokens_other'] as int? ?? 0,
    notes: row['notes'] as String,
    createdAt: row['created_at'] as String,
    updatedAt: row['updated_at'] as String,
  );
  Map<String, Object?> toMap() => {
    'id': id,
    'set_name': setName.trim(),
    'set_code': setCode,
    'scryfall_set_id': scryfallSetId,
    'set_source': setSource,
    'booster_type': boosterType.trim(),
    'opened_on': openedOn,
    'price_cents': priceCents,
    'commons': commons,
    'uncommons': uncommons,
    'rares': rares,
    'mythics': mythics,
    'foils': foils,
    'basic_lands': basicLands,
    'tokens_other': tokensOther,
    'notes': notes.trim(),
    'created_at': createdAt,
    'updated_at': updatedAt,
  };
}

enum OpeningSort { newest, oldest, setName, priceHigh, priceLow }

class EntryFilter {
  final String search;
  final String? setName;
  final DateTime? from, to;
  final OpeningSort sort;
  const EntryFilter({
    this.search = '',
    this.setName,
    this.from,
    this.to,
    this.sort = OpeningSort.newest,
  });
  List<BoosterEntry> apply(List<BoosterEntry> entries) {
    final query = search.trim().toLowerCase();
    final result = entries
        .where(
          (e) =>
              (setName == null || e.setName == setName) &&
              (from == null ||
                  e.openedOn.compareTo(calendarDate(from!)) >= 0) &&
              (to == null || e.openedOn.compareTo(calendarDate(to!)) <= 0) &&
              (query.isEmpty ||
                  '${e.setName} ${e.setCode ?? ''} ${e.boosterType} ${e.notes} ${e.openedOn}'
                      .toLowerCase()
                      .contains(query)),
        )
        .toList();
    result.sort((a, b) {
      int order;
      switch (sort) {
        case OpeningSort.newest:
          order = b.openedOn.compareTo(a.openedOn);
        case OpeningSort.oldest:
          order = a.openedOn.compareTo(b.openedOn);
        case OpeningSort.setName:
          order = a.setName.toLowerCase().compareTo(b.setName.toLowerCase());
        case OpeningSort.priceHigh:
        case OpeningSort.priceLow:
          if (a.priceCents == null || b.priceCents == null) {
            order = a.priceCents == b.priceCents
                ? 0
                : (a.priceCents == null ? 1 : -1);
          } else {
            order = sort == OpeningSort.priceHigh
                ? b.priceCents!.compareTo(a.priceCents!)
                : a.priceCents!.compareTo(b.priceCents!);
          }
      }
      if (order != 0) return order;
      final created = b.createdAt.compareTo(a.createdAt);
      return created != 0 ? created : a.id.compareTo(b.id);
    });
    return result;
  }
}

class VaultStats {
  final int packs, spentCents, knownPrices, cards;
  final List<int> counts;
  int get basicLands => counts[5];
  int get tokensOther => counts[6];
  int get items => cards + tokensOther;
  const VaultStats(
    this.packs,
    this.spentCents,
    this.knownPrices,
    this.cards,
    this.counts,
  );
  factory VaultStats.from(List<BoosterEntry> entries) {
    var spent = 0, known = 0, cards = 0;
    final counts = List.filled(rarityLabels.length, 0);
    for (final entry in entries) {
      cards += entry.totalCards;
      if (entry.priceCents != null) {
        spent += entry.priceCents!;
        known++;
      }
      for (var i = 0; i < counts.length; i++) {
        counts[i] += entry.counts[i];
      }
    }
    return VaultStats(entries.length, spent, known, cards, counts);
  }
}
