import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../models/booster_entry.dart';
import '../models/game_record.dart';
import '../models/collection_card.dart';
import '../models/vcard_catalog.dart';
import '../models/card_inspection.dart';
import 'vault_database.dart';
import 'collection_csv.dart';
import 'vcard_catalog_store.dart';

Future<void> createCollectionSchema(DatabaseExecutor db) async {
  await db.execute(
    'CREATE TABLE card_identities(id TEXT PRIMARY KEY NOT NULL,game TEXT NOT NULL,data TEXT NOT NULL)',
  );
  await db.execute(
    'CREATE TABLE card_printings(id TEXT PRIMARY KEY NOT NULL,identity_id TEXT NOT NULL REFERENCES card_identities(id),game TEXT NOT NULL,set_id TEXT NOT NULL,data TEXT NOT NULL)',
  );
  await db.execute(
    'CREATE TABLE card_variants(id TEXT PRIMARY KEY NOT NULL,printing_id TEXT NOT NULL REFERENCES card_printings(id),finish TEXT NOT NULL,UNIQUE(printing_id,finish))',
  );
  await db.execute(
    'CREATE TABLE card_ownership(id TEXT PRIMARY KEY NOT NULL,variant_id TEXT NOT NULL REFERENCES card_variants(id),quantity INTEGER NOT NULL CHECK(typeof(quantity)=\'integer\' AND quantity>=0 AND quantity<=100000),opening_id TEXT,legacy_id TEXT UNIQUE)',
  );
  await db.execute(
    'CREATE TABLE card_checklists(id TEXT PRIMARY KEY NOT NULL,game TEXT NOT NULL,set_id TEXT NOT NULL,data TEXT NOT NULL)',
  );
  await db.execute(
    'CREATE INDEX collection_printings_set ON card_printings(game,set_id)',
  );
  await db.execute(
    'CREATE INDEX collection_lots_variant ON card_ownership(variant_id)',
  );
  for (final row in await db.query('game_records', where: "kind = 'card'")) {
    await syncLegacyCard(db, GameRecord.fromRow(row));
  }
}

Future<void> putCollectionCard(DatabaseExecutor db, CollectionCard card) async {
  card.validate();
  final existing = await db.query(
    'card_printings',
    where: 'id = ?',
    whereArgs: [card.printingId],
  );
  if (existing.isNotEmpty &&
      (existing.single['identity_id'] != card.identityId ||
          existing.single['game'] != card.game ||
          existing.single['set_id'] != card.setId)) {
    throw const FormatException(
      'Catalog identifiers changed identity or game.',
    );
  }
  final variant = await db.query(
    'card_variants',
    where: 'id = ?',
    whereArgs: [card.variantId],
  );
  if (variant.isNotEmpty &&
      (variant.single['printing_id'] != card.printingId ||
          variant.single['finish'] != card.finish)) {
    throw const FormatException('Catalog variant changed printing or finish.');
  }
  final identity = await db.query(
    'card_identities',
    where: 'id = ?',
    whereArgs: [card.identityId],
  );
  if (identity.isNotEmpty && identity.single['game'] != card.game) {
    throw const FormatException('Conflicting game identity.');
  }
  await db.rawInsert(
    'INSERT INTO card_identities(id,game,data) VALUES(?,?,?) ON CONFLICT(id) DO UPDATE SET data=excluded.data',
    [
      card.identityId,
      card.game,
      jsonEncode({'name': card.name, 'creator': card.creator}),
    ],
  );
  await db.rawInsert(
    'INSERT INTO card_printings(id,identity_id,game,set_id,data) VALUES(?,?,?,?,?) ON CONFLICT(id) DO UPDATE SET data=excluded.data',
    [
      card.printingId,
      card.identityId,
      card.game,
      card.setId,
      jsonEncode(card.metadata()),
    ],
  );
  await db.rawInsert(
    'INSERT INTO card_variants(id,printing_id,finish) VALUES(?,?,?) ON CONFLICT(id) DO UPDATE SET finish=excluded.finish',
    [card.variantId, card.printingId, card.finish],
  );
}

Future<void> syncLegacyCard(
  DatabaseExecutor db,
  GameRecord r, {
  bool preserveQuantity = false,
}) async {
  if (r.kind != 'card') return;
  final identity = stableKey('${r.game}:legacy-identity', r.baseKey),
      printing = stableKey('${r.game}:legacy-print', [
        r.set,
        r.baseKey,
        r.edition,
        r.number,
        r.variant,
        r.classification,
      ]);
  final finish = r.finish.isEmpty ? 'Unspecified' : r.finish,
      variant = stableKey('$printing:finish', finish);
  final manualCard = CollectionCard(
    identityId: identity,
    printingId: printing,
    variantId: variant,
    game: r.game,
    setId: stableKey('${r.game}:set', r.set),
    setName: r.set,
    name: r.name,
    number: r.number,
    edition: r.edition,
    finish: finish,
    creator: r.creator,
    rarity: r.classification,
    source: 'legacy-manual',
    syncedAt: r.createdAt,
    treatments: r.variant.isEmpty ? [] : [r.variant],
    topper: r.classification == 'Box Topper',
    token: false,
    promo: r.classification == 'Promo',
  );
  await putCollectionCard(db, manualCard);
  final previous = await db.query(
    'card_ownership',
    where: 'legacy_id = ?',
    whereArgs: [r.id],
  );
  var linkedVariant = variant;
  if (previous.isNotEmpty && previous.single['variant_id'] != variant) {
    final p = await db.rawQuery(
      'SELECT p.*,v.id AS variant_id,v.printing_id,v.finish FROM card_printings p JOIN card_variants v ON v.printing_id=p.id WHERE v.id=?',
      [previous.single['variant_id']],
    );
    if (p.isNotEmpty &&
        '${jsonDecode(p.single['data'] as String)['source']}'.startsWith(
          'catalog-',
        ) &&
        conservativeCardMatch(manualCard, CollectionCard.joined(p.single))) {
      linkedVariant = previous.single['variant_id'] as String;
    }
  }
  final quantity = preserveQuantity && previous.isNotEmpty
      ? previous.single['quantity'] as int
      : r.quantity;
  await db.rawInsert(
    'INSERT INTO card_ownership(id,variant_id,quantity,opening_id,legacy_id) VALUES(?,?,?,?,?) ON CONFLICT(legacy_id) DO UPDATE SET variant_id=excluded.variant_id,quantity=excluded.quantity,opening_id=excluded.opening_id',
    ['legacy:${r.id}', linkedVariant, quantity, r.openingId, r.id],
  );
}

class CollectionRepository {
  final VaultDatabase vault;
  CollectionRepository(this.vault);
  Future<List<CollectionCard>> load(String game) async =>
      (await vault.database.rawQuery(
        '''SELECT p.id AS printing_id,p.identity_id,p.game,p.set_id,p.data,u.data AS user_data,v.id AS variant_id,v.finish,COALESCE(SUM(o.quantity),0) AS quantity
 FROM card_printings p JOIN card_variants v ON v.printing_id=p.id LEFT JOIN card_ownership o ON o.variant_id=v.id LEFT JOIN card_user_details u ON u.id=v.id WHERE p.game=? GROUP BY v.id''',
        [game],
      )).map(CollectionCard.joined).toList();
  Future<List<Map<String, Object?>>> checklists(String game) => vault.database
      .query('card_checklists', where: 'game = ?', whereArgs: [game]);
  Future<void> cache(
    List<CollectionCard> cards, {
    Map<String, dynamic>? checklist,
  }) async {
    await vault.database.transaction((tx) async {
      for (final c in cards) {
        await putCollectionCard(tx, c);
      }
      if (checklist != null) {
        if (cards.isEmpty ||
            cards.any(
              (c) =>
                  c.game != checklist['game'] || c.setId != checklist['set_id'],
            ) ||
            checklist['variants'] is! List ||
            (checklist['variants'] as List).toSet().length != cards.length ||
            !(checklist['variants'] as List).toSet().containsAll(
              cards.map((c) => c.variantId),
            ) ||
            checklist['verified'] is! bool ||
            DateTime.tryParse(checklist['synced_at'] as String? ?? '') ==
                null) {
          throw const FormatException('Invalid checklist snapshot.');
        }
        final old = await tx.query(
          'card_checklists',
          where: 'id = ?',
          whereArgs: ['${checklist['game']}:${checklist['set_id']}'],
        );
        final savedRules = old.isEmpty
            ? null
            : (jsonDecode(old.single['data'] as String) as Map)['rules'];
        await tx.insert('card_checklists', {
          'id': '${checklist['game']}:${checklist['set_id']}',
          'game': checklist['game'],
          'set_id': checklist['set_id'],
          'data': jsonEncode({...checklist, 'rules': ?savedRules}),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });
  }

  Future<void> saveRules(
    String game,
    String setId,
    CompletionRules rules,
  ) async {
    await vault.database.transaction((tx) async {
      final rows = await tx.query(
        'card_checklists',
        where: 'id = ? AND game = ?',
        whereArgs: ['$game:$setId', game],
      );
      if (rows.isEmpty) {
        throw const FormatException(
          'Download a verified checklist before changing completion rules.',
        );
      }
      final data =
          jsonDecode(rows.single['data'] as String) as Map<String, dynamic>;
      await tx.update(
        'card_checklists',
        {
          'data': jsonEncode({...data, 'rules': rules.toJson()}),
        },
        where: 'id = ?',
        whereArgs: ['$game:$setId'],
      );
    });
  }

  Future<void> quantity(
    CollectionCard card,
    int target, {
    String? openingId,
    String? notes,
    String? acquisition,
  }) async {
    await vault.database.transaction(
      (tx) => writeCollectionQuantity(
        tx,
        card,
        target,
        openingId: openingId,
        notes: notes,
        acquisition: acquisition,
      ),
    );
  }

  Future<void> quantities(Map<CollectionCard, int> changes) async {
    await vault.database.transaction((tx) async {
      for (final e in changes.entries) {
        await writeCollectionQuantity(tx, e.key, e.value);
      }
    });
  }

  Future<List<Map<String, String>>> legacyNotes(String variantId) async {
    final rows = await vault.database.rawQuery(
      'SELECT g.data FROM game_records g JOIN card_ownership o ON o.legacy_id=g.id WHERE o.variant_id=? ORDER BY g.id',
      [variantId],
    );
    return rows
        .map((r) {
          final g = GameRecord.fromJson(
            jsonDecode(r['data'] as String) as Map<String, dynamic>,
          );
          return {'id': g.id, 'notes': g.notes, 'date': g.date};
        })
        .where((r) => r['notes']!.isNotEmpty)
        .toList();
  }

  Future<void> savePersonalDetails(
    String variantId,
    String notes,
    String acquisition,
  ) async {
    if (notes.length > 8000 || acquisition.length > 2000) {
      throw const FormatException('Notes or acquisition details are too long.');
    }
    await vault.database.insert('card_user_details', {
      'id': variantId,
      'data': jsonEncode({'notes': notes, 'acquisition': acquisition}),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> importCsv(List<CsvCard> rows) async {
    await vault.database.transaction((tx) async {
      for (final row in rows) {
        if (row.opening != null) {
          await validateOpening(tx, row.card.game, row.opening!);
        }
        await putCollectionCard(tx, row.card);
        await tx.rawInsert(
          'INSERT INTO card_ownership(id,variant_id,quantity,opening_id) VALUES(?,?,?,?) ON CONFLICT(id) DO UPDATE SET variant_id=excluded.variant_id,quantity=excluded.quantity,opening_id=excluded.opening_id',
          [row.lotId, row.card.variantId, row.quantity, row.opening],
        );
      }
    });
  }

  Future<List<Map<String, Object?>>> openings(String game) async {
    final rows = <Map<String, Object?>>[
      if (game == 'mtg')
        ...await vault.database.rawQuery(
          'SELECT id,set_name AS name,opened_on AS date FROM booster_entries',
        ),
      ...(await vault.database.query(
        'game_records',
        where: "game = ? AND kind = 'opening'",
        whereArgs: [game],
      )).map((r) {
        final g = GameRecord.fromRow(r);
        return <String, Object?>{'id': g.id, 'name': g.set, 'date': g.date};
      }),
    ];
    final unique = {for (final row in rows) row['id']: row}.values.toList();
    unique.sort((a, b) => (b['date'] as String).compareTo(a['date'] as String));
    return unique;
  }
}

Future<void> validateOpening(
  DatabaseExecutor tx,
  String game,
  String id,
) async {
  final rows = await tx.query(
    'game_records',
    where: "id = ? AND game = ? AND kind = 'opening'",
    whereArgs: [id, game],
  );
  if (game == 'mtg' &&
      rows.isEmpty &&
      (await tx.query(
        'booster_entries',
        where: 'id = ?',
        whereArgs: [id],
      )).isNotEmpty) {
    return;
  }

  if (rows.isEmpty) {
    throw const FormatException(
      'Opening link is missing or belongs to another game.',
    );
  }
}

/// Backups validate the whole normalized graph before any replacement occurs.
void validateCollectionSnapshot(
  Map<String, List<Map<String, Object?>>> tables,
) {
  for (final table in collectionTables) {
    final columns = switch (table) {
      'card_identities' => {'id', 'game', 'data'},
      'card_printings' => {'id', 'identity_id', 'game', 'set_id', 'data'},
      'card_variants' => {'id', 'printing_id', 'finish'},
      'card_ownership' => {
        'id',
        'variant_id',
        'quantity',
        'opening_id',
        'legacy_id',
      },
      'card_checklists' => {'id', 'game', 'set_id', 'data'},
      'vcard_catalog_sets' ||
      'vcard_creators' ||
      'vcard_simulator_cards' => {'id', 'game', 'data'},
      'vcard_creator_links' => {'id', 'identity_id', 'creator_id', 'data'},
      _ => {'id', 'data'},
    };
    final rows = tables[table];
    if (rows != null &&
        rows.any((r) => r.keys.any((k) => !columns.contains(k)))) {
      throw const FormatException('Unknown collection column.');
    }

    if (rows == null || rows.length > 300000) {
      throw const FormatException('Missing or oversized collection table.');
    }
    if (rows.map((r) => r['id']).toSet().length != rows.length ||
        rows.any((r) => r['id'] is! String || (r['id'] as String).isEmpty)) {
      throw const FormatException('Invalid collection IDs.');
    }
  }
  validateVcardCatalogTables(tables);
  validateInspectionTables(tables);
  final ids = {for (final r in tables['card_identities']!) r['id']: r};
  final prints = {for (final r in tables['card_printings']!) r['id']: r};
  final variants = {for (final r in tables['card_variants']!) r['id']: r};
  for (final r in ids.values) {
    if (!['mtg', 'vcard'].contains(r['game'])) {
      throw const FormatException('Invalid game.');
    }
    if (jsonDecode(r['data'] as String) is! Map) {
      throw const FormatException('Invalid card identity.');
    }
  }
  final printingsWithVariants = variants.values
      .map((v) => v['printing_id'])
      .toSet();
  for (final r in prints.values) {
    if (ids[r['identity_id']]?['game'] != r['game'] ||
        r['set_id'] is! String ||
        (r['set_id'] as String).isEmpty ||
        !printingsWithVariants.contains(r['id'])) {
      throw const FormatException('Invalid printing identity.');
    }
  }
  final finishKeys = <String>{};
  for (final v in variants.values) {
    final pr = prints[v['printing_id']];
    if (pr == null || !finishKeys.add('${v['printing_id']}|${v['finish']}')) {
      throw const FormatException('Invalid finish association.');
    }
    CollectionCard.joined({
      ...pr,
      'printing_id': pr['id'],
      'variant_id': v['id'],
      'finish': v['finish'],
    }).validate();
  }
  final legacy = <Object>{};
  for (final o in tables['card_ownership']!) {
    if (variants[o['variant_id']] == null ||
        o['quantity'] is! int ||
        (o['quantity'] as int) < 0 ||
        (o['quantity'] as int) > 100000 ||
        (o['opening_id'] != null && o['opening_id'] is! String) ||
        (o['legacy_id'] != null &&
            (o['legacy_id'] is! String || !legacy.add(o['legacy_id']!)))) {
      throw const FormatException('Invalid ownership.');
    }
  }
  for (final row in tables['card_checklists']!) {
    final d = jsonDecode(row['data'] as String) as Map;
    final members = List<String>.from(d['variants'] as List);
    if (d['rules'] != null) {
      CompletionRules.fromJson(d['rules'] as Map);
    }
    if (row['id'] != '${row['game']}:${row['set_id']}' ||
        !['mtg', 'vcard'].contains(row['game']) ||
        members.isEmpty ||
        d['game'] != row['game'] ||
        d['set_id'] != row['set_id'] ||
        d['verified'] is! bool ||
        DateTime.tryParse(d['synced_at'] as String) == null ||
        members.toSet().length != members.length ||
        members.any(
          (id) =>
              prints[variants[id]?['printing_id']]?['game'] != row['game'] ||
              prints[variants[id]?['printing_id']]?['set_id'] != row['set_id'],
        )) {
      throw const FormatException('Invalid checklist.');
    }
  }
}

Future<void> writeCollectionQuantity(
  DatabaseExecutor tx,
  CollectionCard card,
  int target, {
  String? openingId,
  String? notes,
  String? acquisition,
}) async {
  if ((notes?.length ?? 0) > 8000 || (acquisition?.length ?? 0) > 2000) {
    throw const FormatException('Notes or acquisition details are too long.');
  }
  if (target < 0 || target > 10000000000) {
    throw const FormatException(
      'Quantity must be between 0 and 10,000,000,000.',
    );
  }
  card.validate();
  final existing = await tx.rawQuery(
    'SELECT v.printing_id,v.finish,p.identity_id,p.game,p.set_id FROM card_variants v JOIN card_printings p ON p.id=v.printing_id WHERE v.id=?',
    [card.variantId],
  );
  if (existing.isEmpty) {
    await putCollectionCard(tx, card);
  } else if (existing.single['game'] != card.game ||
      existing.single['printing_id'] != card.printingId ||
      existing.single['identity_id'] != card.identityId ||
      existing.single['set_id'] != card.setId ||
      existing.single['finish'] != card.finish) {
    throw const FormatException('Ownership variant identity mismatch.');
  }
  if (openingId != null) {
    await validateOpening(tx, card.game, openingId);
  }
  if (notes != null && acquisition != null) {
    await tx.insert('card_user_details', {
      'id': card.variantId,
      'data': jsonEncode({'notes': notes, 'acquisition': acquisition}),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }
  final rows = await tx.query(
    'card_ownership',
    where: 'variant_id = ?',
    whereArgs: [card.variantId],
    orderBy: 'id',
  );
  final total = rows.fold<int>(0, (s, r) => s + (r['quantity'] as int));
  if (target - total > 100000) {
    throw const FormatException('Add at most 100,000 new copies at a time.');
  }
  if (target > total) {
    await tx.insert('card_ownership', {
      'id': newEntryId(),
      'variant_id': card.variantId,
      'quantity': target - total,
      'opening_id': openingId,
    });
  } else {
    var remove = total - target;
    for (final row in rows.reversed) {
      final q = row['quantity'] as int;
      final take = remove.clamp(0, q);
      await tx.update(
        'card_ownership',
        {'quantity': q - take},
        where: 'id = ?',
        whereArgs: [row['id']],
      );
      remove -= take;
    }
  }
}
