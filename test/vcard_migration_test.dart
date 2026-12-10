import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:cardvault/data/vault_database.dart';
import 'package:cardvault/data/vcard_catalog_store.dart';

import 'game_tracker_test.dart' show record;

Future<void> verifyMigration(String path) async {
  final old = await databaseFactoryFfi.openDatabase(path);
  final names = (await old.rawQuery(
    "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' ORDER BY name",
  )).map((r) => r['name'] as String).toList();
  final before = {for (final t in names) t: await old.query(t, orderBy: 'id')};
  final version = await old.getVersion();
  expect(version, 5);
  await old.close();
  final next = await VaultDatabase.open(
    path: path,
    factory: databaseFactoryFfi,
  );
  try {
    expect(await next.database.getVersion(), 6);
    for (final t in names) {
      expect(
        await next.database.query(t, orderBy: 'id'),
        before[t],
        reason: 'Migration altered existing $t records',
      );
    }
    expect((await VcardCatalogStore(next).sets()).length, 4);
    expect(await next.database.rawQuery('PRAGMA foreign_key_check'), isEmpty);
  } finally {
    await next.close();
  }
}

void main() {
  sqfliteFfiInit();
  test(
    'schema 5 adds catalog tables without changing any prior rows',
    () async {
      final dir = await Directory.systemTemp.createTemp('vcard-schema6-');
      try {
        final path = '${dir.path}/vault.sqlite';
        final old = await databaseFactoryFfi.openDatabase(
          path,
          options: OpenDatabaseOptions(
            version: 5,
            onCreate: (d, _) async {
              await VaultDatabase.migrate(d, 0, 4);
              await d.insert(
                'game_records',
                record('box', 'box', price: 5999).toRow(),
              );
              await d.insert(
                'game_records',
                record('pack', 'opening', box: 'box', packs: 1).toRow(),
              );
              await d.insert(
                'game_records',
                record('owned', 'card', opening: 'pack', quantity: 3).toRow(),
              );
              await VaultDatabase.migrate(d, 4, 5);
            },
          ),
        );
        await old.close();
        await verifyMigration(path);
      } finally {
        await dir.delete(recursive: true);
      }
    },
  );
  final copy = Platform.environment['CARDVAULT_MIGRATION_COPY'];
  test(
    'private copy of existing vault retains every row',
    () async {
      await verifyMigration(copy!);
    },
    skip: copy == null
        ? 'Set CARDVAULT_MIGRATION_COPY to an expendable private copy; never point at the live vault.'
        : false,
  );
}
