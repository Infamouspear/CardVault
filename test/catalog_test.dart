import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:cardvault/data/vault_database.dart';
import 'package:cardvault/data/set_catalog.dart';
import 'package:cardvault/data/scryfall_sets_client.dart';
import 'package:cardvault/models/catalog_set.dart';

class FakeSetsClient implements SetCatalogClient {
  int calls = 0;
  String? suppliedEtag;
  Future<CatalogResponse> Function()? response;
  @override
  Future<CatalogResponse> fetch({String? etag}) {
    calls++;
    suppliedEtag = etag;
    return response!();
  }

  @override
  void close() {}
}

Future<String> bundled() =>
    File('assets/catalog/scryfall-sets.json').readAsString();
Map<String, Object?> opening(String id, String name, {String? code}) => {
  'id': id,
  'set_name': name,
  'set_code': code,
  'booster_type': 'Play Booster',
  'opened_on': '2026-11-02',
  'price_cents': 599,
  'commons': 10,
  'uncommons': 3,
  'rares': 1,
  'mythics': 0,
  'foils': 1,
  'notes': 'Retain this note',
  'created_at': '2026-11-02T00:00:00Z',
  'updated_at': '2026-11-02T00:00:00Z',
};
void main() {
  sqfliteFfiInit();
  test('bundled snapshot is complete, includes historical sets and searches name/code locally', () async {
    final sets = decodeSetCatalog(await bundled());
    expect(sets.length, greaterThan(1000));
    expect(searchSets(sets, 'LeA').first.name, 'Limited Edition Alpha');
    expect(searchSets(sets, 'Unlimited Edition').first.code, '2ed');
    expect(searchSets(sets, 'foundations').any((s) => s.code == 'fdn'), isTrue);
    expect(searchSets(sets, 'ZZZZZZnothing'), isEmpty);
  });
  test('real schema 1 database upgrades, links safely and retains every original field', () async {
    final dir = await Directory.systemTemp.createTemp('catalog_migration_');
    VaultDatabase? vault;
    try {
      final path = '${dir.path}/vault.sqlite';
      final old = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (db, version) => VaultDatabase.migrate(db, 0, 1),
        ),
      );
      final originals = [
        opening('match', 'Limited Edition Alpha'),
        opening('alias', 'Magic: The Gathering—FINAL FANTASY'),
        opening('custom', 'My special set'),
        opening('conflict', 'Foundations', code: 'lea'),
      ];
      for (final entry in originals) {
        await old.insert('booster_entries', entry);
      }
      await old.close();
      vault = await VaultDatabase.open(path: path, factory: databaseFactoryFfi);
      final catalog = SetCatalog(
        vault,
        loadBundle: bundled,
        networkEnabled: false,
      );
      await catalog.initialize();
      expect(await vault.database.getVersion(), 4);
      final rows = await vault.database.query('booster_entries');
      for (final original in originals) {
        final migrated = rows.singleWhere((r) => r['id'] == original['id']);
        for (final key in original.keys.where((k) => k != 'set_code')) {
          expect(migrated[key], original[key], reason: key);
        }
      }
      expect(
        rows.singleWhere((r) => r['id'] == 'match')['scryfall_set_id'],
        isNotNull,
      );
      expect(rows.singleWhere((r) => r['id'] == 'alias')['set_code'], 'fin');
      expect(
        rows.singleWhere((r) => r['id'] == 'custom')['scryfall_set_id'],
        isNull,
      );
      expect(
        rows.singleWhere((r) => r['id'] == 'conflict')['scryfall_set_id'],
        isNull,
      );
      expect(catalog.unmatched, 2);
      catalog.dispose();
      await vault.close();
      vault = await VaultDatabase.open(path: path, factory: databaseFactoryFfi);
      final offline = SetCatalog(
        vault,
        loadBundle: () async => throw StateError('bundle not needed'),
        networkEnabled: false,
      );
      await offline.initialize();
      expect(offline.sets.length, greaterThan(1000));
      expect(await vault.entryCount(), 4);
      offline.dispose();
    } finally {
      await vault?.close();
      await dir.delete(recursive: true);
    }
  });
  test('refresh coalesces, preserves cache on failures, respects cooldown/Retry-After and persists opt-out', () async {
    final db = await VaultDatabase.open(
      path: inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    final fake = FakeSetsClient();
    var clock = DateTime.utc(2026, 11, 2);
    final catalog = SetCatalog(
      db,
      client: fake,
      now: () => clock,
      loadBundle: bundled,
    );
    try {
      await catalog.initialize();
      final body = await bundled();
      fake.response = () async =>
          CatalogResponse(body: body, etag: 'catalog-v1');
      expect(
        await Future.wait([
          catalog.refresh(manual: true),
          catalog.refresh(manual: true),
        ]),
        [true, true],
      );
      expect(fake.calls, 1);
      expect(catalog.source, 'scryfall');
      expect(await catalog.refresh(), isFalse);
      expect(fake.calls, 1);
      clock = clock.add(const Duration(days: 8));
      fake.response = () async =>
          throw CatalogHttpException(429, clock.add(const Duration(hours: 2)));
      expect(await catalog.refresh(), isFalse);
      expect(catalog.sets.length, 1066);
      clock = clock.add(const Duration(minutes: 10));
      expect(await catalog.refresh(manual: true), isFalse);
      expect(fake.calls, 2);
      clock = clock.add(const Duration(hours: 3));
      fake.response = () async => const CatalogResponse(body: '{invalid');
      expect(await catalog.refresh(manual: true), isFalse);
      expect(catalog.sets.length, 1066);
      expect(await catalog.refresh(manual: true), isFalse);
      expect(fake.calls, 3);
      clock = clock.add(const Duration(minutes: 2));
      fake.response = () async =>
          const CatalogResponse(notModified: true, etag: 'catalog-v1');
      expect(await catalog.refresh(manual: true), isTrue);
      expect(fake.suppliedEtag, 'catalog-v1');
      await catalog.setAutomatic(false);
      clock = clock.add(const Duration(days: 8));
      expect(await catalog.refresh(), isFalse);
      expect(
        (await db.database.query('set_catalog_state')).single['auto_updates'],
        0,
      );
    } finally {
      catalog.dispose();
      await db.close();
    }
  });
  test('partial, duplicate and transactional-conflict refreshes cannot replace usable catalog or custom choices', () async {
    final db = await VaultDatabase.open(
      path: inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    final fake = FakeSetsClient();
    var clock = DateTime.utc(2026, 11, 2);
    final catalog = SetCatalog(
      db,
      client: fake,
      now: () => clock,
      loadBundle: bundled,
    );
    try {
      await catalog.initialize();
      await db.database.insert('booster_entries', {
        ...opening('explicit', 'Foundations'),
        'set_source': 'custom',
      });
      final json = jsonDecode(await bundled()) as Map<String, dynamic>;
      final originalCount = catalog.sets.length;
      fake.response = () async =>
          CatalogResponse(body: jsonEncode({...json, 'has_more': true}));
      expect(await catalog.refresh(manual: true), isFalse);
      clock = clock.add(const Duration(minutes: 2));
      fake.response = () async => CatalogResponse(
        body: jsonEncode({
          ...json,
          'data': [json['data'][0]],
        }),
      );
      expect(await catalog.refresh(manual: true), isFalse);
      clock = clock.add(const Duration(minutes: 2));
      final conflict = jsonDecode(await bundled()) as Map<String, dynamic>;
      conflict['data'][0]['id'] = '00000000-0000-4000-8000-000000000001';
      fake.response = () async => CatalogResponse(body: jsonEncode(conflict));
      expect(await catalog.refresh(manual: true), isFalse);
      expect((await db.database.query('mtg_sets')).length, originalCount);
      clock = clock.add(const Duration(minutes: 2));
      fake.response = () async => CatalogResponse(body: await bundled());
      expect(await catalog.refresh(manual: true), isTrue);
      final custom = (await db.database.query('booster_entries')).single;
      expect(custom['scryfall_set_id'], isNull);
      expect(custom['set_source'], 'custom');
    } finally {
      catalog.dispose();
      await db.close();
    }
  });
}
