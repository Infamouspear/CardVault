import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:cardvault/data/vault_database.dart';
import 'package:cardvault/data/vault_backup.dart';
import 'package:cardvault/data/vcard_catalog_store.dart';
import 'package:cardvault/data/collection_repository.dart';
import 'package:cardvault/data/game_repository.dart';
import 'package:cardvault/models/vcard_catalog.dart';
import 'package:cardvault/models/collection_card.dart';

import 'game_tracker_test.dart' show record;

// Synthetic examples, not extracted official vCard data.
Map<String, dynamic> row({
  String set = 'Rising Stars',
  String finish = 'Regular',
  String edition = 'First Edition',
  String artwork = '',
  String number = '001a',
}) => {
  'name': 'Alana QA fixture',
  'set': set,
  'collector_number': number,
  'edition': edition,
  'finish': finish,
  'creator': 'QA creator',
  'creator_id': 'fixture-creator',
  'creator_verified': true,
  'creator_reference': 'Synthetic QA reference',
  'card_type': 'Character',
  'classification': 'Rare',
  'artwork': artwork,
  'alternate_art': artwork.isNotEmpty,
};
CatalogInput input(List<Map<String, dynamic>> rows, {bool snapshot = false}) =>
    CatalogInput.rows(
      rows,
      version: 'fixture-1',
      reference: 'Synthetic QA only',
      snapshot: snapshot,
    );

void main() {
  sqfliteFfiInit();
  late VaultDatabase db;
  late VcardCatalogStore store;
  late CollectionRepository repo;
  setUp(() async {
    db = await VaultDatabase.open(
      path: inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    store = VcardCatalogStore(db);
    repo = CollectionRepository(db);
  });
  tearDown(() async => db.close());
  test(
    'exact identities separate editions, finishes, artwork and four sets',
    () async {
      final i = input([
        row(),
        row(finish: 'Holographic'),
        row(edition: 'Unlimited'),
        row(artwork: 'Alternate A'),
        for (final set in vcardSetNames.skip(1)) row(set: set),
      ]);
      expect(i.errors, isEmpty);
      expect(i.cards.map((c) => c.identityId).toSet().length, 4);
      expect(i.cards.map((c) => c.printingId).toSet().length, 6);
      expect(i.cards.map((c) => c.variantId).toSet().length, 7);
      final p = await store.preview(i);
      expect(p.added, 7);
      expect(await repo.load('vcard'), isEmpty);
      await store.apply(p);
      expect((await repo.load('vcard')).every((c) => c.quantity == 0), isTrue);
      expect((await store.search('001a')).length, 7);
      expect(
        (await store.search('QA creator', finish: 'Holographic')).length,
        1,
      );
      expect((await store.sets()).length, 4);
    },
  );
  test(
    'duplicates, errors and stale previews cannot silently overwrite',
    () async {
      expect(input([row(), row()]).warnings, isNotEmpty);
      final conflict = input([
        row(),
        {...row(), 'classification': 'Other'},
      ]);
      final p = await store.preview(conflict);
      expect(p.canApply, isFalse);
      await expectLater(store.apply(p), throwsFormatException);
      expect(await repo.load('vcard'), isEmpty);
      final a = await store.preview(input([row()])),
          b = await store.preview(input([row(set: 'Divine Chaos')]));
      await store.apply(a);
      await expectLater(store.apply(b), throwsFormatException);
      final existing = (await repo.load('vcard')).single;
      final invalid = input([
        {
          ...row(set: 'Divine Chaos'),
          'internal_identity_id': existing.identityId,
        },
      ]);
      expect((await store.preview(invalid)).canApply, isFalse);
    },
  );
  test('refresh and backup retain ownership, notes, creator and portable local image', () async {
    await store.apply(await store.preview(input([row()], snapshot: true)));
    var card = (await repo.load('vcard')).single;
    await repo.quantity(card, 3, notes: 'Private note', acquisition: 'Gift');
    final png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jX1kAAAAASUVORK5CYII=',
    );
    await saveLocalCardImage(db.database, card.printingId, png);
    final lots = await db.database.query('card_ownership');
    final next = await store.preview(input([row()], snapshot: true));
    expect(next.unchanged, 1);
    await store.apply(next);
    expect(await db.database.query('card_ownership'), lots);
    card = (await repo.load('vcard')).single;
    expect(card.quantity, 3);
    expect(card.userNotes, 'Private note');
    final exported = await store.exportSnapshot();
    expect(exported, isNot(contains('Private note')));
    expect(exported, isNot(contains('quantity')));
    expect(CatalogInput.json(exported).cards.single.variantId, card.variantId);
    final backup = VaultBackup(
      db,
      recoveryWriter: (_) async => 'test-recovery',
    );
    final bytes = await backup.exportBytes();
    await repo.quantity(card, 0, notes: 'Changed', acquisition: '');
    await backup.restore(VaultBackup.decode(bytes));
    card = (await repo.load('vcard')).single;
    expect(card.quantity, 3);
    expect(card.userNotes, 'Private note');
    expect(card.acquisition, 'Gift');
    expect(
      await localCardImage(db.database, card.printingId),
      Uint8List.fromList(png),
    );
    expect((await store.creators()).single['name'], 'QA creator');
  });
  test(
    'coverage requires full reviewed snapshot and invalidates on change',
    () async {
      await store.apply(await store.preview(input([row()])));
      final id = vcardSetId('Rising Stars');
      await expectLater(
        store.verifyCoverage(id, 1, 1, 'QA'),
        throwsFormatException,
      );
      await store.apply(
        await store.preview(
          input([row(), row(finish: 'Holographic')], snapshot: true),
        ),
      );
      await expectLater(
        store.verifyCoverage(id, 1, 3, 'QA'),
        throwsFormatException,
      );
      await store.verifyCoverage(id, 1, 2, 'Reviewed synthetic QA coverage');
      var list = jsonDecode(
        (await repo.checklists('vcard')).single['data'] as String,
      );
      expect(list['verified'], isTrue);
      await store.apply(
        await store.preview(
          input([
            {...row(), 'classification': 'Uncommon'},
            {...row(finish: 'Holographic'), 'classification': 'Uncommon'},
          ], snapshot: true),
        ),
      );
      list = jsonDecode(
        (await repo.checklists('vcard')).single['data'] as String,
      );
      expect(list['verified'], isFalse);
      final rules = CompletionRules(
        holos: false,
        alternateArt: false,
        specialEditions: false,
      );
      expect(CompletionRules.fromJson(rules.toJson()).holos, isFalse);
    },
  );
  test('confirmed manual linkage preserves purchase and later price edits retain link', () async {
    final games = GameRepository(db);
    await games.save(record('box', 'box', price: 5000));
    await games.save(record('pack', 'opening', box: 'box', packs: 1));
    await games.save(record('manual', 'card', opening: 'pack', quantity: 2));
    final before = await db.database.query('game_records', orderBy: 'id');
    final old = (await repo.load('vcard')).single;
    final i = input([
      {
        'name': old.name,
        'set': old.setName,
        'collector_number': old.number,
        'edition': old.edition,
        'finish': old.finish,
        'creator': old.creator,
      },
    ]);
    await store.apply(await store.preview(i));
    final target = (await repo.load('vcard'))
        .singleWhere((c) => c.source.startsWith('catalog-'));
    expect((await store.manualMatches(target)).single.variantId, old.variantId);
    expect(target.quantity, 0); // Nothing merged until explicit confirmation.
    await store.linkManual(old.variantId, target.variantId);
    expect(await db.database.query('game_records', orderBy: 'id'), before);
    await games.save(
      record('manual', 'card', opening: 'pack', quantity: 2),
      editing: true,
    );
    final after = (await repo.load('vcard'))
        .singleWhere((c) => c.variantId == target.variantId);
    expect(after.quantity, 2);
    expect(
      (await db.database.query('card_ownership')).single['opening_id'],
      'pack',
    );
  });
  test('catalog CSV rejects ownership and incomplete variants', () {
    expect(
      () => CatalogInput.csv(
        'name,set,collector_number,edition,finish,quantity\nQA,Rising Stars,001,First,Regular,2',
      ),
      throwsFormatException,
    );
    expect(
      input([
        {...row(), 'finish': ''},
      ]).errors,
      isNotEmpty,
    );
  });
}
