import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:cardvault/data/vault_database.dart';
import 'package:cardvault/data/vault_backup.dart';
import 'package:cardvault/data/tts_catalog_store.dart';
import 'package:cardvault/models/tts_catalog.dart';
import 'package:cardvault/data/collection_repository.dart';
import 'package:cardvault/data/game_repository.dart';

import 'game_tracker_test.dart' show record;

Map<String, dynamic> ttsFixture() => {
  'SaveName': 'Synthetic QA only',
  'ObjectStates': [
    {
      'Name': 'Deck',
      'CustomDeck': {
        '12': {
          'FaceURL': 'https://example.test/qa-sheet.png',
          'NumWidth': 10,
          'NumHeight': 7,
        },
      },
      'ContainedObjects': [
        for (var i = 0; i < 3; i++)
          {
            'Name': 'Card',
            'GUID': 'qa-$i',
            'CardID': 1232,
            'Nickname': 'Alana QA (S3 - PL8)',
            'Tags': ['PL8'],
            'CustomDeck': {
              '99': {
                'FaceURL': 'https://example.test/wrong.png',
                'NumWidth': 1,
                'NumHeight': 1,
              },
            },
          },
        {
          'Name': 'Card',
          'CardID': 1233,
          'Nickname': 'Alana QA (S4 - PL9 P)',
          'Tags': ['PL9'],
        },
        {
          'Name': 'Card',
          'CardID': 1232,
          'Nickname': 'Alana QA (S2 - PL8)',
          'Tags': ['PL8'],
        },
      ],
    },
  ],
};
void main() {
  sqfliteFfiInit();
  test('deduplicates gameplay instances and retains conflicting set claims and contextual sheet', () {
    final c = TtsCatalog.parse(jsonEncode(ttsFixture()));
    expect(c.instances, 5);
    expect(c.cards.length, 2);
    final first = c.cards.first;
    expect(first['instances'], 4);
    expect(first['set_claims'], ['Divine Chaos', 'Awakened Worlds']);
    expect(first['power_levels'], [8]);
    expect(first['conflicts'], contains('Conflicting set labels'));
    expect(first['edition'], isNull);
    expect(first['finish'], isNull);
    expect(first['collector_number'], isNull);
    final sheet = (first['sheet_mappings'] as List).single;
    expect(sheet['sheet_id'], 12);
    expect(sheet['column'], 2);
    expect(sheet['row'], 3);
    expect(sheet['index'], 32);
    expect(c.cards.last['power_levels'], [9]);
    expect(
      c.cards.last['finish'],
      isNull,
    ); // P does not imply a physical finish.
  });
  test('simulator import and backup do not create physical cards or alter purchase data', () async {
    final db = await VaultDatabase.open(
      path: inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    try {
      await GameRepository(db)
          .save(record('existing', 'card', quantity: 3, price: 599));
      final before = await db.database.query('game_records'),
          owned = await db.database.query('card_ownership');
      final store = TtsCatalogStore(db),
          input = TtsCatalog.parse(jsonEncode(ttsFixture()));
      await store.apply(input);
      await store.apply(input);
      expect((await store.load()).length, 2);
      expect((await CollectionRepository(db).load('vcard')).length, 1);
      expect(await db.database.query('game_records'), before);
      expect(await db.database.query('card_ownership'), owned);
      expect(await db.database.query('card_checklists'), isEmpty);
      final backup = VaultBackup(
        db,
        recoveryWriter: (_) async => 'qa-recovery',
      );
      final bytes = await backup.exportBytes();
      await db.database.delete('vcard_simulator_cards');
      await backup.restore(VaultBackup.decode(bytes));
      expect((await store.load()).length, 2);
      expect(await db.database.query('card_ownership'), owned);
    } finally {
      await db.close();
    }
  });
  test('invalid grids remain unresolved and scripts never run', () {
    final f = ttsFixture();
    ((f['ObjectStates'] as List).first['CustomDeck']['12'] as Map)['NumWidth'] =
        1;
    final c = TtsCatalog.parse(jsonEncode(f));
    expect(c.cards.first['sheet_mappings'], isEmpty);
    expect(c.warnings, isNotEmpty);
    expect(
      () => TtsCatalog.parse('{"ObjectStates":[],"LuaScript":"execute code"}'),
      throwsFormatException,
    );
  });
  final source = Platform.environment['CARDVAULT_TTS_SOURCE'];
  test(
    'user-supplied official mod creates private SQLite prototype, stable on restart',
    () async {
      final data = TtsCatalog.parse(
        (await File(source!).readAsString()).replaceFirst('\uFEFF', ''),
      );
      expect(data.instances, 2916);
      expect(data.cards.length, 1264);
      expect(
        data.cards
            .where(
              (c) =>
                  (c['conflicts'] as List).contains('Conflicting set labels'),
            )
            .length,
        7,
      );
      expect(
        data.cards.every((c) => (c['sheet_mappings'] as List).isNotEmpty),
        isTrue,
      );
      final output = Platform.environment['CARDVAULT_TTS_OUTPUT'];
      if (output == null) return;
      expect(
        output.replaceAll('\\', '/'),
        endsWith('/work/vcard-tts-prototype.sqlite'),
      );
      var db = await VaultDatabase.open(
        path: output,
        factory: databaseFactoryFfi,
      );
      await TtsCatalogStore(db).apply(data);
      await db.close();
      db = await VaultDatabase.open(path: output, factory: databaseFactoryFfi);
      try {
        final cards = await TtsCatalogStore(db).load();
        expect(cards.length, 1264);
        expect(
          cards
              .where(
                (c) =>
                    jsonEncode(c['names']).toLowerCase().contains('smugalana'),
              )
              .length,
          7,
        );
        expect(await db.database.query('card_ownership'), isEmpty);
        VaultBackup.decode(await VaultBackup(db).exportBytes());
      } finally {
        await db.close();
      }
    },
    skip: source == null
        ? 'Local source intentionally excluded from repository.'
        : false,
  );
}
