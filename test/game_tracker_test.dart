import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:cardvault/data/vault_database.dart';
import 'package:cardvault/data/game_repository.dart';
import 'package:cardvault/data/vault_backup.dart';
import 'package:cardvault/models/game_record.dart';
import 'package:cardvault/models/booster_entry.dart';

GameRecord record(
  String id,
  String kind, {
  int? price,
  int packs = 2,
  int quantity = 1,
  String? box,
  String? opening,
  String game = 'vcard',
  String set = 'Divine Chaos',
  String finish = 'Regular',
  String variant = '',
}) => GameRecord(
  id: id,
  kind: kind,
  game: game,
  set: set,
  edition: 'First Edition',
  date: '2026-12-03',
  price: price,
  packs: packs,
  quantity: quantity,
  boxId: box,
  openingId: opening,
  name: 'Manual card',
  number: '1',
  creator: 'Printed creator',
  finish: finish,
  variant: variant,
  classification: 'Rare',
  counts: kind == 'opening' ? {'Rare': 1, 'Support': 3} : {},
);

void main() {
  sqfliteFfiInit();
  test(
    'box accounting, capacity, graph-safe edits/deletion and game isolation',
    () async {
      final db = await VaultDatabase.open(
        path: inMemoryDatabasePath,
        factory: databaseFactoryFfi,
      );
      final repo = GameRepository(db);
      try {
        final box = record('box', 'box', price: 10001);
        await repo.save(box);
        await repo.save(record('pack', 'opening', packs: 1, box: box.id));
        await repo.save(record('pack2', 'opening', packs: 1, box: box.id));
        await repo.save(record('pull', 'card', opening: 'pack', quantity: 3));
        await repo.save(record('single', 'opening', packs: 1, price: 599));
        await repo.save(record('card-buy', 'card', price: 0));
        await repo.save(
          record('holo', 'card', price: 150, finish: 'Holographic'),
        );
        final stats = GameStats(await repo.load(game: 'vcard'));
        expect(stats.spent, 10750);
        expect(stats.unknownPrices, 0);
        expect(stats.opened(box), 2);
        expect(stats.owned, 5);
        expect(stats.unique, 1);
        expect(stats.variants, 2);
        expect(stats.duplicates, 3);
        expect(stats.loggedPulls, 12);
        await expectLater(
          repo.save(record('too-many', 'opening', packs: 1, box: 'box')),
          throwsFormatException,
        );
        await expectLater(
          repo.save(
            record('bad-price', 'opening', packs: 1, box: 'box', price: 1),
          ),
          throwsFormatException,
        );
        await expectLater(
          repo.save(record('bad-pull', 'card', opening: 'pack', price: 1)),
          throwsFormatException,
        );
        await expectLater(
          repo.save(
            record('box', 'box', packs: 1, price: 10001),
            editing: true,
          ),
          throwsFormatException,
        );
        await expectLater(
          repo.save(
            record('box', 'box', set: 'Fractured Paradox'),
            editing: true,
          ),
          throwsFormatException,
        );
        await expectLater(repo.delete(box), throwsFormatException);
        await expectLater(
          repo.delete(record('pack', 'opening', packs: 1, box: 'box')),
          throwsFormatException,
        );
        await expectLater(
          repo.save(record('wrong', 'card', opening: 'pack', game: 'mtg')),
          throwsFormatException,
        );
        await repo.delete(record('pull', 'card', opening: 'pack'));
        await repo.delete(record('pack', 'opening', packs: 1, box: 'box'));
        expect(GameStats(await repo.load()).opened(box), 1);
        await repo.save(record('mtg', 'box', game: 'mtg', price: 4000));
        expect(GameStats(await repo.load(game: 'vcard')).spent, 10750);
        expect(GameStats(await repo.load(game: 'mtg')).spent, 4000);
      } finally {
        await db.close();
      }
    },
  );
  test('schema 3 migration leaves exact MTG rows intact, vCard ownership survives restart', () async {
    final dir = await Directory.systemTemp.createTemp('cardvault_multi_');
    final path = '${dir.path}/vault.sqlite';
    try {
      final old = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 3,
          onCreate: (db, _) => VaultDatabase.migrate(db, 0, 3),
        ),
      );
      final mtg = BoosterEntry(
        id: 'mtg-old',
        setName: '  Previous set  ',
        boosterType: 'Play Booster',
        openedOn: '2026-12-03',
        priceCents: 0,
        commons: 2,
        uncommons: 0,
        rares: 1,
        mythics: 0,
        foils: 1,
        basicLands: 1,
        tokensOther: 1,
        notes: ' exact ',
        createdAt: '2026-12-03T00:00:00Z',
        updatedAt: '2026-12-03T00:00:00Z',
      );
      await old.insert('booster_entries', {
        ...mtg.toMap(),
        'set_name': mtg.setName,
        'notes': mtg.notes,
      });
      final before = (await old.query('booster_entries')).single;
      await old.close();
      var db = await VaultDatabase.open(
        path: path,
        factory: databaseFactoryFfi,
      );
      expect((await db.database.query('booster_entries')).single, before);
      await GameRepository(db)
          .save(record('owned', 'card', quantity: 4, variant: 'As printed'));
      await db.close();
      db = await VaultDatabase.open(path: path, factory: databaseFactoryFfi);
      expect((await GameRepository(db).load()).single.quantity, 4);
      expect((await db.database.query('booster_entries')).single, before);
      expect(await db.database.getVersion(), 6);
      await db.close();
    } finally {
      await dir.delete(recursive: true);
    }
  });
  test('all-game backups restore ownership/links and reject corrupt graphs without replacing history', () async {
    final db = await VaultDatabase.open(
      path: inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    Uint8ListAlias? recovery;
    final backup = VaultBackup(
      db,
      recoveryWriter: (bytes) async {
        recovery = bytes;
        return '/recovery.json';
      },
    );
    final repo = GameRepository(db);
    try {
      await repo.save(record('box', 'box', price: 999));
      await repo.save(record('pack', 'opening', packs: 1, box: 'box'));
      await repo.save(record('card', 'card', opening: 'pack', quantity: 2));
      final saved = await backup.exportBytes();
      await repo.save(record('extra', 'card', price: 100));
      await backup.restore(VaultBackup.decode(saved));
      expect((await repo.load()).length, 3);
      expect(VaultBackup.decode(recovery!).gameRecords.length, 4);
      expect(GameStats(await repo.load()).spent, 999);
      final json = jsonDecode(utf8.decode(saved)) as Map<String, dynamic>;
      final corrupted = jsonDecode(jsonEncode(json)) as Map<String, dynamic>;
      (corrupted['game_records'] as List).removeWhere((r) => r['id'] == 'box');
      expect(
        () => VaultBackup.decode(utf8.encode(jsonEncode(corrupted))),
        throwsFormatException,
      );
      expect((await repo.load()).length, 3);
      final legacy = {...json, 'schema_version': 3, 'backup_version': 2}
        ..remove('game_records')
        ..remove('collection');
      expect(
        VaultBackup.decode(utf8.encode(jsonEncode(legacy))).gameRecords,
        isEmpty,
      );
      expect(
        () => VaultBackup.decode(
          utf8.encode(
            jsonEncode(
              {...json}
                ..remove('game_records')
                ..remove('collection'),
            ),
          ),
        ),
        throwsFormatException,
      );
    } finally {
      await db.close();
    }
  });
  test('manual provenance, zero/unknown prices, dates and classifications are validated', () {
    expect(record('zero', 'card', price: 0).price, 0);
    expect(record('unknown', 'card').price, isNull);
    expect(
      () => record('zeroqty', 'card', quantity: 0).validate(),
      throwsFormatException,
    );
    expect(
      () => GameRecord(
        kind: 'card',
        set: 'Divine Chaos',
        date: '2026-02-30',
        name: 'Card',
      ).validate(),
      throwsFormatException,
    );
    expect(
      () => GameRecord(
        kind: 'card',
        set: 'Divine Chaos',
        date: '2026-12-03',
        name: 'Card',
        catalogId: 'invented',
      ).validate(),
      throwsFormatException,
    );
    expect(
      () => GameRecord(
        kind: 'opening',
        set: 'Divine Chaos',
        date: '2026-12-03',
        counts: {'Mythic': 1},
      ).validate(),
      throwsFormatException,
    );
  });
}

typedef Uint8ListAlias = List<int>;
