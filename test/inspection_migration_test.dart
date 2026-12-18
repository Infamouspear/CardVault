import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:cardvault/data/vault_database.dart';
import 'package:cardvault/data/vault_backup.dart';

import 'game_tracker_test.dart' show record;

Future<void> verifyInspectionMigration(String path) async {
  final old = await databaseFactoryFfi.openDatabase(path);
  expect(await old.getVersion(), 6);
  final names = (await old.rawQuery(
    "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' ORDER BY name",
  )).map((r) => r['name'] as String).toList();
  final before = <String, List<Map<String, Object?>>>{};
  for (final name in names) {
    final columns = await old.rawQuery('PRAGMA table_info("$name")');
    before[name] = await old.query(
      name,
      orderBy: columns.any((r) => r['name'] == 'id') ? 'id' : null,
    );
  }
  await old.close();
  final upgraded = await VaultDatabase.open(
    path: path,
    factory: databaseFactoryFfi,
  );
  try {
    expect(await upgraded.database.getVersion(), 7);
    for (final name in names) {
      final columns = await upgraded.database.rawQuery(
        'PRAGMA table_info("$name")',
      );
      expect(
        await upgraded.database.query(
          name,
          orderBy: columns.any((r) => r['name'] == 'id') ? 'id' : null,
        ),
        before[name],
        reason: 'Existing $name data changed',
      );
    }
    expect(
      await upgraded.database.rawQuery('PRAGMA foreign_key_check'),
      isEmpty,
    );
    VaultBackup.decode(await VaultBackup(upgraded).exportBytes());
  } finally {
    await upgraded.close();
  }
}

void main() {
  sqfliteFfiInit();
  test('schema 6 to 7 migration preserves all collection, purchase and ownership rows', () async {
    final dir = await Directory.systemTemp.createTemp('inspection-schema7-');
    try {
      final path = '${dir.path}/vault.sqlite';
      final old = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 6,
          onCreate: (d, _) async {
            await VaultDatabase.migrate(d, 0, 4);
            await d.insert(
              'game_records',
              record('box', 'box', price: 5999).toRow(),
            );
            await d.insert(
              'game_records',
              record('opening', 'opening', box: 'box', packs: 1).toRow(),
            );
            await d.insert(
              'game_records',
              record('card', 'card', opening: 'opening', quantity: 3).toRow(),
            );
            await VaultDatabase.migrate(d, 4, 6);
          },
        ),
      );
      await old.close();
      await verifyInspectionMigration(path);
    } finally {
      await dir.delete(recursive: true);
    }
  });
  final copy = Platform.environment['CARDVAULT_INSPECTION_MIGRATION_COPY'];
  test(
    'private copy of the actual vault migrates without altering any existing row',
    () async {
      await verifyInspectionMigration(copy!);
    },
    skip: copy == null
        ? 'Only run against an expendable copy, never the live vault.'
        : false,
  );
}
