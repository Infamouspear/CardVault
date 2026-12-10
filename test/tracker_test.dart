import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:cardvault/data/vault_database.dart';
import 'package:cardvault/data/booster_repository.dart';
import 'package:cardvault/models/booster_entry.dart';

BoosterEntry sample(
  String id, {
  String set = 'Alpha',
  String date = '2026-11-02',
  int? price = 599,
  int mythics = 1,
}) => BoosterEntry(
  id: id,
  setName: set,
  boosterType: 'Play Booster',
  openedOn: date,
  priceCents: price,
  commons: 10,
  uncommons: 3,
  rares: 1,
  mythics: mythics,
  foils: 1,
  notes: 'Lucky pack',
  createdAt: '2026-11-02T12:00:00Z',
  updatedAt: '2026-11-02T12:00:00Z',
);
void main() {
  sqfliteFfiInit();
  test('exact cents and unknown versus free prices', () {
    expect(parsePrice(''), isNull);
    expect(parsePrice('0'), 0);
    expect(parsePrice('0.29'), 29);
    expect(parsePrice('5.9'), 590);
    expect(parsePrice('9999999999.99'), 999999999999);
    for (final value in ['-1', '1.001', 'NaN', '1e2', '1,000', '.']) {
      expect(() => parsePrice(value), throwsFormatException);
    }
    expect(money(123456789), '\$1,234,567.89');
  });
  test(
    'repository saves, edits, filters, recalculates and deletes across restart',
    () async {
      final dir = await Directory.systemTemp.createTemp('collector_repo_');
      VaultDatabase? db;
      try {
        db = await VaultDatabase.open(
          path: '${dir.path}/vault.sqlite',
          factory: databaseFactoryFfi,
        );
        var repo = BoosterRepository(db);
        await repo.save(sample('a'));
        await repo.save(
          sample('b', set: 'Beta', date: '2026-10-01', price: null, mythics: 0),
        );
        await repo.save(sample('c', price: 0));
        await db.close();
        db = await VaultDatabase.open(
          path: '${dir.path}/vault.sqlite',
          factory: databaseFactoryFfi,
        );
        repo = BoosterRepository(db);
        var entries = await repo.load();
        var stats = VaultStats.from(entries);
        expect(stats.packs, 3);
        expect(stats.spentCents, 599);
        expect(stats.knownPrices, 2);
        expect(stats.cards, 44);
        expect(stats.counts, [30, 9, 3, 2, 3, 0, 0]);
        final filtered = EntryFilter(
          setName: 'Alpha',
          from: DateTime(2026, 11, 2),
          to: DateTime(2026, 11, 2),
        ).apply(entries);
        expect(filtered.length, 2);
        expect(VaultStats.from(filtered).cards, 30);
        expect(const EntryFilter(search: 'lucky').apply(entries).length, 3);
        expect(
          const EntryFilter(sort: OpeningSort.oldest).apply(entries).first.id,
          'b',
        );
        expect(
          const EntryFilter(sort: OpeningSort.priceLow)
              .apply(entries)
              .map((e) => e.id),
          ['c', 'a', 'b'],
        );
        await repo.save(
          sample('a', set: 'Beta', date: '2026-10-02', price: 1000, mythics: 2),
          editing: true,
        );
        entries = await repo.load();
        stats = VaultStats.from(entries);
        expect(stats.spentCents, 1000);
        expect(stats.counts[3], 3);
        expect(stats.cards, 45);
        expect(const EntryFilter(setName: 'Alpha').apply(entries).length, 1);
        await repo.delete('a');
        stats = VaultStats.from(await repo.load());
        expect(stats.packs, 2);
        expect(stats.spentCents, 0);
        expect(stats.knownPrices, 1);
        expect(stats.counts[3], 1);
        await db.close();
        db = await VaultDatabase.open(
          path: '${dir.path}/vault.sqlite',
          factory: databaseFactoryFfi,
        );
        expect(await db.entryCount(), 2);
        expect(await db.database.getVersion(), 6);
      } finally {
        await db?.close();
        await dir.delete(recursive: true);
      }
    },
  );
  test('invalid dates, excess foils, negatives and missing edit targets fail safely', () async {
    final db = await VaultDatabase.open(
      path: inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    try {
      final repo = BoosterRepository(db);
      expect(
        () => sample('a', date: '2026-02-30').validate(),
        throwsFormatException,
      );
      await expectLater(
        repo.save(sample('missing'), editing: true),
        throwsStateError,
      );
      await expectLater(
        repo.save(sample('a', price: -1)),
        throwsFormatException,
      );
      expect(await db.entryCount(), 0);
    } finally {
      await db.close();
    }
  });
  test('large collections keep deterministic ordering and exact totals', () {
    final entries = List.generate(5000, (i) => sample('$i', price: 29));
    final stats = VaultStats.from(entries);
    expect(stats.packs, 5000);
    expect(stats.spentCents, 145000);
    expect(stats.cards, 75000);
    expect(const EntryFilter(search: 'alpha').apply(entries).length, 5000);
    expect(const EntryFilter(search: 'no match').apply(entries), isEmpty);
  });
}
