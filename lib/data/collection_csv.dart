import '../models/collection_card.dart';

/// RFC4180 quoted fields, escaped quotes, commas and embedded newlines.
List<List<String>> parseCollectionCsv(String text) {
  if (text.length > 10 * 1024 * 1024) {
    throw const FormatException('CSV exceeds 10 MB.');
  }
  text = text.replaceFirst(RegExp(r'^\uFEFF'), '');
  final rows = <List<String>>[], row = <String>[];
  var field = StringBuffer(), quoted = false, closed = false;
  for (var i = 0; i < text.length; i++) {
    final c = text[i];
    if (quoted) {
      if (c == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          field.write('"');
          i++;
        } else {
          quoted = false;
          closed = true;
        }
      } else {
        field.write(c);
      }
      continue;
    }
    if (c == '"') {
      if (field.isNotEmpty || closed) {
        throw const FormatException('Malformed CSV quote.');
      }
      quoted = true;
    } else if (c == ',') {
      row.add(field.toString());
      field = StringBuffer();
      closed = false;
    } else if (c == '\n' || c == '\r') {
      if (c == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
      row.add(field.toString());
      if (row.any((s) => s.isNotEmpty)) rows.add(List.from(row));
      row.clear();
      field = StringBuffer();
      closed = false;
    } else {
      if (closed) {
        throw const FormatException('Unexpected text after a quoted field.');
      }
      field.write(c);
    }
  }
  if (quoted) throw const FormatException('Unclosed CSV quote.');
  row.add(field.toString());
  if (row.any((s) => s.isNotEmpty)) rows.add(row);
  if (rows.isEmpty || rows.length > 10001) {
    throw const FormatException(
      'CSV must contain a header and up to 10,000 rows.',
    );
  }
  return rows;
}

class CsvCard {
  final CollectionCard card;
  final int quantity;
  final String lotId;
  final String? opening;
  const CsvCard(this.card, this.quantity, this.lotId, this.opening);
}

CollectionCard manualCollectionCard({
  required String game,
  required String set,
  required String name,
  String number = '',
  String edition = '',
  String finish = 'Unspecified',
  String creator = '',
  String rarity = '',
  String treatment = '',
  String group = '',
  String source = 'manual',
}) {
  final setId = stableKey('$game:set', set);
  final identity = stableKey(
    '$game:manual-identity',
    group.isEmpty ? [setId, name, creator, number] : [setId, group],
  );
  final printing = stableKey('$game:manual-print', [
    identity,
    number,
    edition,
    treatment,
    rarity,
  ]);
  final card = CollectionCard(
    identityId: identity,
    printingId: printing,
    variantId: stableKey('$printing:finish', finish),
    game: game,
    setId: setId,
    setName: set,
    name: name,
    number: number,
    edition: edition,
    finish: finish,
    creator: creator,
    rarity: rarity,
    source: source,
    syncedAt: DateTime.now().toUtc().toIso8601String(),
    treatments: treatment.isEmpty ? [] : [treatment],
    promo: rarity.toLowerCase() == 'promo',
    topper: rarity.toLowerCase() == 'box topper',
    token: rarity.toLowerCase() == 'token',
  );
  card.validate();
  return card;
}

List<CsvCard> decodeCollectionCsv(String text, String game) {
  final rows = parseCollectionCsv(text);
  final header = rows.first.map((s) => s.trim().toLowerCase()).toList();
  if (header.toSet().length != header.length ||
      !['name', 'set', 'quantity'].every(header.contains)) {
    throw const FormatException('CSV needs unique headers: name,set,quantity.');
  }
  final result = <CsvCard>[], occurrences = <String, int>{};
  for (var i = 1; i < rows.length; i++) {
    if (rows[i].length != header.length) {
      throw FormatException('CSV row ${i + 1} has the wrong number of fields.');
    }
    final row = {
      for (var j = 0; j < header.length; j++) header[j]: rows[i][j].trim(),
    };
    if (row['game'] != null && row['game']!.isNotEmpty && row['game'] != game) {
      throw FormatException('Row ${i + 1} belongs to a different TCG.');
    }
    final q = int.tryParse(row['quantity']!);
    if (q == null || q < 0 || q > 100000) {
      throw FormatException('Invalid quantity on row ${i + 1}.');
    }
    final card = manualCollectionCard(
      game: game,
      set: row['set']!,
      name: row['name']!,
      number: row['collector_number'] ?? '',
      edition: row['edition'] ?? '',
      finish: (row['finish']?.isNotEmpty ?? false)
          ? row['finish']!
          : 'Unspecified',
      creator: row['creator'] ?? '',
      rarity: row['rarity'] ?? '',
      treatment: row['treatment'] ?? '',
      group: row['identity_key'] ?? '',
      source: 'csv',
    );
    final key = stableKey('csv-row', [card.variantId, row['opening_id'] ?? '']);
    final occurrence = occurrences.update(key, (n) => n + 1, ifAbsent: () => 0);
    result.add(
      CsvCard(
        card,
        q,
        stableKey('csv-lot', [
          game,
          row['external_id']?.isNotEmpty == true
              ? row['external_id']
              : [key, occurrence],
        ]),
        (row['opening_id']?.isNotEmpty ?? false) ? row['opening_id'] : null,
      ),
    );
  }
  if (result.map((r) => r.lotId).toSet().length != result.length) {
    throw const FormatException('Duplicate external IDs in CSV.');
  }
  return result;
}
