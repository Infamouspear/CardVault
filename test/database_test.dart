import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:cardvault/data/vault_database.dart';

Map<String, Object?> entry(String id, int? price) => {
  'id': id,
  'set_name': 'Test set',
  'booster_type': 'Play Booster',
  'opened_on': '2026-10-26',
  'price_cents': price,
  'commons': 10,
  'uncommons': 3,
  'rares': 1,
  'mythics': 0,
  'foils': 1,
  'created_at': '2026-10-26T12:00:00Z',
  'updated_at': '2026-10-26T12:00:00Z',
};
void main() {
  sqfliteFfiInit();
  test(
    'restart retains entries and distinguishes unknown from free prices',
    () async {
      final dir = await Directory.systemTemp.createTemp('cardvault_test_');
      final path = '${dir.path}/vault.sqlite';
      VaultDatabase? vault;
      try {
        vault = await VaultDatabase.open(
          path: path,
          factory: databaseFactoryFfi,
        );
        await vault.database.insert('booster_entries', entry('unknown', null));
        await vault.database.insert('booster_entries', entry('free', 0));
        await vault.close();
        vault = await VaultDatabase.open(
          path: path,
          factory: databaseFactoryFfi,
        );
        expect(await vault.entryCount(), 2);
        final rows = await vault.database.query(
          'booster_entries',
          orderBy: 'id',
        );
        expect(rows.first['price_cents'], 0);
        expect(rows.last['price_cents'], isNull);
        expect(await vault.database.getVersion(), 6);
      } finally {
        await vault?.close();
        await dir.delete(recursive: true);
      }
    },
  );
  test('rejects excess foils, negative counts and fractional cents', () async {
    final vault = await VaultDatabase.open(
      path: inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    try {
      for (final change in <Map<String, Object?>>[
        {'foils': 15},
        {'commons': -1},
        {'price_cents': 599.5},
      ]) {
        await expectLater(
          vault.database.insert('booster_entries', {
            ...entry('invalid', 599),
            ...change,
          }),
          throwsA(isA<DatabaseException>()),
        );
      }
      expect(await vault.entryCount(), 0);
    } finally {
      await vault.close();
    }
  });
}
