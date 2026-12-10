import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:cardvault/data/vault_database.dart';
import 'package:cardvault/data/booster_repository.dart';
import 'package:cardvault/data/vault_backup.dart';
import 'package:cardvault/models/booster_entry.dart';

BoosterEntry entry(
  String id, {
  int l = 0,
  int t = 0,
  int f = 0,
  int c = 0,
  int u = 0,
  int r = 0,
  int? price,
}) => BoosterEntry(
  id: id,
  setName: 'Custom test set',
  setSource: 'custom',
  boosterType: 'Play Booster',
  openedOn: '2026-11-02',
  commons: c,
  uncommons: u,
  rares: r,
  mythics: 0,
  foils: f,
  basicLands: l,
  tokensOther: t,
  priceCents: price,
  notes: 'Treasure / emblem',
  createdAt: '2026-11-02T00:00:00Z',
  updatedAt: '2026-11-02T01:00:00Z',
);
void main() {
  sqfliteFfiInit();
  test('L and T are independent, foil overlaps, and U/R lands are not derived again as L', () {
    final pull = entry('one', c: 8, u: 3, r: 1, l: 1, t: 2, f: 4);
    pull.validate();
    expect(pull.totalCards, 13);
    expect(pull.totalItems, 15);
    final stats = VaultStats.from([pull, entry('only-t', t: 1, f: 1)]);
    expect(stats.cards, 13);
    expect(stats.basicLands, 1);
    expect(stats.tokensOther, 3);
    expect(stats.items, 16);
    expect(stats.counts[4], 5);
    expect(entry('nonbasic', u: 1, r: 1).basicLands, 0);
    expect(entry('zero').totalItems, 0);
    expect(() => entry('bad', l: -1).validate(), throwsFormatException);
    expect(() => entry('bad', t: -1).validate(), throwsFormatException);
    expect(() => entry('bad', t: 1, f: 2).validate(), throwsFormatException);
  });
  test('schema 2 upgrades to 3 with every old field and catalog link intact, L/T zero', () async {
    final dir = await Directory.systemTemp.createTemp('counter_migration_');
    VaultDatabase? db;
    try {
      final path = '${dir.path}/vault.sqlite';
      final old = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 2,
          onConfigure: (db) => db.execute('PRAGMA foreign_keys=ON'),
          onCreate: (db, _) => VaultDatabase.migrate(db, 0, 2),
        ),
      );
      final sets =
          jsonDecode(
                await File('assets/catalog/scryfall-sets.json').readAsString(),
              )['data']
              as List;
      final alpha = sets.singleWhere((s) => s['code'] == 'lea') as Map;
      await old.insert('mtg_sets', {
        'id': alpha['id'],
        'code': 'lea',
        'name': alpha['name'],
        'set_type': alpha['set_type'],
        'released_at': alpha['released_at'],
        'card_count': alpha['card_count'],
        'digital': 0,
      });
      final previous =
          {
              ...entry('old', c: 10, f: 1, price: 0).toMap(),
              'set_name': '  Recorded Alpha name  ',
              'notes': '  Keep exact note  ',
              'set_source': 'catalog',
              'scryfall_set_id': alpha['id'],
              'set_code': 'lea',
            }
            ..remove('basic_lands')
            ..remove('tokens_other');
      await old.insert('booster_entries', previous);
      await old.update('set_catalog_state', {'auto_updates': 0}, where: 'id=1');
      await old.close();
      db = await VaultDatabase.open(path: path, factory: databaseFactoryFfi);
      final migrated = (await db.database.query('booster_entries')).single;
      for (final key in previous.keys) {
        expect(migrated[key], previous[key], reason: key);
      }
      expect(migrated['basic_lands'], 0);
      expect(migrated['tokens_other'], 0);
      expect(
        (await db.database.query('set_catalog_state')).single['auto_updates'],
        0,
      );
      expect(await db.database.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      await db.database.insert(
        'booster_entries',
        entry('land-only', l: 1, f: 1).toMap(),
      );
      await db.database.insert(
        'booster_entries',
        entry('token-only', t: 1, f: 1).toMap(),
      );
      for (final invalid in [
        {'basic_lands': -1},
        {'tokens_other': 0.5},
        {'basic_lands': null},
        {'foils': 2},
      ]) {
        await expectLater(
          db.database.insert('booster_entries', {
            ...entry('invalid', t: 1, f: 1).toMap(),
            ...invalid,
          }),
          throwsA(isA<DatabaseException>()),
        );
      }
      await db.close();
      db = await VaultDatabase.open(path: path, factory: databaseFactoryFfi);
      expect(await db.entryCount(), 3);
      expect(await db.database.getVersion(), 6);
    } finally {
      await db?.close();
      await dir.delete(recursive: true);
    }
  });
  test('L/T persist, edit and delete recalculate filtered totals', () async {
    final db = await VaultDatabase.open(
      path: inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    try {
      final repo = BoosterRepository(db);
      await repo.save(entry('a', c: 10, l: 1, t: 2, f: 2, price: 599));
      await repo.save(entry('b', t: 1, price: 0));
      var stats = VaultStats.from(
        const EntryFilter(search: 'Treasure').apply(await repo.load()),
      );
      expect(stats.cards, 11);
      expect(stats.tokensOther, 3);
      expect(stats.spentCents, 599);
      await repo.save(
        entry('a', c: 10, l: 3, t: 0, f: 3, price: null),
        editing: true,
      );
      stats = VaultStats.from(await repo.load());
      expect(stats.cards, 13);
      expect(stats.tokensOther, 1);
      expect(stats.knownPrices, 1);
      await repo.delete('a');
      stats = VaultStats.from(await repo.load());
      expect(stats.cards, 0);
      expect(stats.basicLands, 0);
      expect(stats.tokensOther, 1);
    } finally {
      await db.close();
    }
  });
  test('backup round trip preserves L/T, unknown/zero prices and raw text; writes recoverable pre-restore copy', () async {
    final dir = await Directory.systemTemp.createTemp('counter_backup_');
    final db = await VaultDatabase.open(
      path: '${dir.path}/vault.sqlite',
      factory: databaseFactoryFfi,
    );
    try {
      final repo = BoosterRepository(db);
      await repo.save(entry('original', c: 10, l: 2, t: 3, f: 4, price: null));
      await repo.save(entry('free', l: 1, price: 0));
      await db.database.update(
        'booster_entries',
        {'notes': '  Keep whitespace  ', 'set_name': '  Original name  '},
        where: 'id=?',
        whereArgs: ['original'],
      );
      final before = await db.database.query('booster_entries', orderBy: 'id');
      final service = VaultBackup(db);
      final bytes = await service.exportBytes();
      await repo.delete('free');
      final recovery = await service.restore(VaultBackup.decode(bytes));
      expect(await File(recovery).exists(), isTrue);
      expect(
        VaultBackup.decode(await File(recovery).readAsBytes()).entries.length,
        1,
      );
      expect(await db.database.query('booster_entries', orderBy: 'id'), before);
      final stats = VaultStats.from(await repo.load());
      expect(stats.cards, 13);
      expect(stats.tokensOther, 3);
      expect(stats.knownPrices, 1);
      final legacy = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      legacy['schema_version'] = 2;
      legacy['backup_version'] = 1;
      for (final e in legacy['entries']) {
        e.remove('basic_lands');
        e.remove('tokens_other');
        e['foils'] = 0;
      }
      final old = VaultBackup.decode(utf8.encode(jsonEncode(legacy)));
      expect(
        old.entries.every((e) => e.basicLands == 0 && e.tokensOther == 0),
        isTrue,
      );
      await service.restore(old);
      expect(
        (await repo.load()).every(
          (e) => e.basicLands == 0 && e.tokensOther == 0,
        ),
        isTrue,
      );
    } finally {
      await db.close();
      await dir.delete(recursive: true);
    }
  });
  test('corrupt/future/current-missing-counter backups and recovery failure cannot replace current history', () async {
    final db = await VaultDatabase.open(
      path: inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    try {
      final repo = BoosterRepository(db);
      await repo.save(entry('keep', l: 1, t: 2));
      final service = VaultBackup(
        db,
        recoveryWriter: (_) async =>
            throw const FileSystemException('disk full'),
      );
      final backup = jsonDecode(
        utf8.decode(await service.exportBytes()),
      ) as Map<String, dynamic>;
      for (final changed in [
        {...backup, 'schema_version': 99},
        {
          ...backup,
          'entries': [entry('bad', l: -1).toMap()],
        },
      ]) {
        expect(
          () => VaultBackup.decode(utf8.encode(jsonEncode(changed))),
          throwsFormatException,
        );
      }
      final missing = jsonDecode(jsonEncode(backup)) as Map<String, dynamic>;
      missing['entries'][0].remove('tokens_other');
      expect(
        () => VaultBackup.decode(utf8.encode(jsonEncode(missing))),
        throwsFormatException,
      );
      expect(
        () => VaultBackup.decode(utf8.encode('not JSON')),
        throwsFormatException,
      );
      final replacement = VaultBackupData([entry('replace', l: 2)], [], false);
      await expectLater(
        service.restore(replacement),
        throwsA(isA<FileSystemException>()),
      );
      expect((await repo.load()).single.id, 'keep');
      expect((await repo.load()).single.tokensOther, 2);
    } finally {
      await db.close();
    }
  });
  test(
    'restore SQL failure rolls back deletion and all inserted entries',
    () async {
      final db = await VaultDatabase.open(
        path: inMemoryDatabasePath,
        factory: databaseFactoryFfi,
      );
      try {
        final repo = BoosterRepository(db);
        await repo.save(entry('keep', l: 1, t: 2));
        await db.database.execute(
          "CREATE TRIGGER reject_restore BEFORE INSERT ON booster_entries WHEN NEW.id='reject' BEGIN SELECT RAISE(ABORT,'simulated failure'); END",
        );
        final service = VaultBackup(
          db,
          recoveryWriter: (_) async => 'test-recovery.json',
        );
        await expectLater(
          service.restore(
            VaultBackupData(
              [entry('first', t: 1), entry('reject', l: 2)],
              [],
              null,
            ),
          ),
          throwsA(isA<DatabaseException>()),
        );
        expect((await repo.load()).single.id, 'keep');
        expect((await repo.load()).single.tokensOther, 2);
      } finally {
        await db.close();
      }
    },
  );
}
