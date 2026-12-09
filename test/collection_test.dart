import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:cardvault/data/card_catalog.dart';
import 'package:cardvault/data/booster_repository.dart';
import 'package:cardvault/data/collection_csv.dart';
import 'package:cardvault/data/collection_repository.dart';
import 'package:cardvault/data/game_repository.dart';
import 'package:cardvault/data/vault_backup.dart';
import 'package:cardvault/data/vault_database.dart';
import 'package:cardvault/models/collection_card.dart';

import 'game_tracker_test.dart' show record;
import 'land_token_backup_test.dart' show entry;
import 'updater_test.dart' show RoutedClient;

Map<String, dynamic> printing({
  String id = '11111111-1111-1111-1111-111111111111',
  String number = '1',
  bool promo = false,
}) => {
  'object': 'card',
  'id': id,
  'oracle_id': '22222222-2222-2222-2222-222222222222',
  'set_id': '33333333-3333-3333-3333-333333333333',
  'set_name': 'Test set',
  'name': 'Test front // Test back',
  'collector_number': number,
  'finishes': ['nonfoil', 'foil'],
  'rarity': 'rare',
  'lang': 'en',
  'games': ['paper'],
  'promo': promo,
  'layout': 'transform',
  'scryfall_uri': 'https://scryfall.com/card/test/$number',
  'card_faces': [
    {
      'name': 'Test front',
      'artist': 'Artist A',
      'image_uris': {
        'normal': 'https://cards.scryfall.io/normal/front/a/a/test.jpg',
      },
    },
    {
      'name': 'Test back',
      'artist': 'Artist B',
      'image_uris': {
        'normal': 'https://cards.scryfall.io/normal/back/a/a/test.jpg',
      },
    },
  ],
};
Map<String, dynamic> checklist(List<CollectionCard> cards) => {
  'game': 'mtg',
  'set_id': cards.first.setId,
  'set_name': 'Test set',
  'source': 'scryfall',
  'verified': true,
  'scope': 'English paper',
  'synced_at': '2026-12-08T00:00:00Z',
  'variants': cards.map((c) => c.variantId).toList(),
};

void main() {
  sqfliteFfiInit();
  late VaultDatabase db;
  late CollectionRepository repo;
  setUp(() async {
    db = await VaultDatabase.open(
      path: inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    repo = CollectionRepository(db);
  });
  tearDown(() async {
    await db.close();
  });

  test('v4 migration preserves exact spending/history rows, migrates only explicit card ownership, survives restart', () async {
    final dir = await Directory.systemTemp.createTemp('collection-upgrade-');
    try {
      final path = '${dir.path}/vault.sqlite';
      final old = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 4,
          onCreate: (d, _) => VaultDatabase.migrate(d, 0, 4),
        ),
      );
      await old.insert(
        'booster_entries',
        entry('mtg', c: 10, r: 2, l: 1, t: 2, f: 3, price: 599).toMap(),
      );
      final gameRows = [
        record('box', 'box', price: 10000),
        record('pack', 'opening', box: 'box'),
        record(
          'pull',
          'card',
          opening: 'pack',
          quantity: 3,
          variant: 'Alternate art',
        ),
        record('buy', 'card', price: 250, finish: 'Foil', quantity: 2),
      ];
      for (final r in gameRows) {
        await old.insert('game_records', r.toRow());
      }
      final beforeMtg = await old.query('booster_entries'),
          beforeGames = await old.query('game_records', orderBy: 'id');
      await old.close();
      var upgraded = await VaultDatabase.open(
        path: path,
        factory: databaseFactoryFfi,
      );
      expect(await upgraded.database.query('booster_entries'), beforeMtg);
      expect(
        await upgraded.database.query('game_records', orderBy: 'id'),
        beforeGames,
      );
      expect(await CollectionRepository(upgraded).load('mtg'), isEmpty);
      final cards = await CollectionRepository(upgraded).load('vcard');
      expect(cards.fold<int>(0, (s, c) => s + c.quantity), 5);
      expect(cards.every((c) => c.source == 'legacy-manual'), true);
      expect(
        (await upgraded.database.query(
          'card_ownership',
          where: 'legacy_id = ?',
          whereArgs: ['pull'],
        )).single['opening_id'],
        'pack',
      );
      final pre = Directory('${dir.path}/backups/migrations')
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.sqlite'))
          .single;
      final snap = await databaseFactoryFfi.openDatabase(
        pre.path,
        options: OpenDatabaseOptions(readOnly: true),
      );
      expect(await snap.getVersion(), 4);
      expect(await snap.query('game_records', orderBy: 'id'), beforeGames);
      await snap.close();
      await upgraded.close();
      upgraded = await VaultDatabase.open(
        path: path,
        factory: databaseFactoryFfi,
      );
      expect(
        (await CollectionRepository(upgraded).load('vcard'))
            .fold<int>(0, (s, c) => s + c.quantity),
        5,
      );
      await upgraded.close();
    } finally {
      await dir.delete(recursive: true);
    }
  });

  test('identity, alternate printings and finishes remain separate; complete snapshot refresh retains owned variants', () async {
    final cards = [
      ...ScryfallCardProvider.decodeCard(printing()),
      ...ScryfallCardProvider.decodeCard(
        printing(id: '44444444-4444-4444-4444-444444444444', number: '2'),
      ),
    ];
    await repo.cache(cards, checklist: checklist(cards));
    await repo.quantity(cards.first, 3);
    await repo.quantity(cards.last, 1);
    var stored = await repo.load('mtg');
    expect(stored.length, 4);
    expect(stored.map((c) => c.identityId).toSet().length, 1);
    expect(stored.map((c) => c.printingId).toSet().length, 2);
    final result = Completion.calculate(stored, const CompletionRules());
    expect(
      [result.bases, result.ownedBases, result.variants, result.ownedVariants],
      [1, 1, 4, 2],
    );
    await repo.cache(
      cards.take(2).toList(),
      checklist: checklist(cards.take(2).toList()),
    );
    stored = await repo.load('mtg');
    expect(
      stored.firstWhere((c) => c.variantId == cards.last.variantId).quantity,
      1,
    );
    expect(
      (jsonDecode(
                (await repo.checklists('mtg')).single['data'] as String,
              )['variants']
              as List)
          .length,
      2,
    );
    await expectLater(
      repo.cache([
        CollectionCard(
          identityId: 'wrong',
          printingId: cards.first.printingId,
          variantId: cards.first.variantId,
          game: 'mtg',
          setId: cards.first.setId,
          setName: 'Changed',
          name: 'Wrong',
          number: '1',
          edition: '',
          finish: 'foil',
          source: 'manual',
          syncedAt: '2026-12-08',
        ),
      ]),
      throwsFormatException,
    );
    expect(
      (await repo.load('mtg'))
          .firstWhere((c) => c.variantId == cards.first.variantId)
          .quantity,
      3,
    );
  });

  test('quantity edits preserve purchases and booster totals; opening deletion detaches rather than destroys cards', () async {
    final games = GameRepository(db);
    await games.save(record('pack', 'opening', packs: 1, price: 599));
    final card = manualCollectionCard(
      game: 'vcard',
      set: 'Rising Stars',
      name: 'A',
      finish: 'Holo',
      edition: 'First Edition',
    );
    await repo.quantity(card, 3, openingId: 'pack');
    final before = await db.database.query('game_records');
    await repo.quantity(card, 1);
    await repo.quantity(card, 4);
    expect(await db.database.query('game_records'), before);
    expect((await repo.load('vcard')).single.quantity, 4);
    expect(await repo.load('mtg'), isEmpty);
    await expectLater(
      repo.quantity(
        ScryfallCardProvider.decodeCard(printing()).first,
        1,
        openingId: 'pack',
      ),
      throwsFormatException,
    );
    await games.delete(record('pack', 'opening'));
    expect((await repo.load('vcard')).single.quantity, 4);
    expect(
      (await db.database.query('card_ownership'))
          .every((r) => r['opening_id'] == null),
      true,
    );
    await repo.quantity(card, 0);
    expect((await repo.load('vcard')).single.quantity, 0);
    await expectLater(repo.quantity(card, -1), throwsFormatException);
  });

  test('editing a legacy purchase price does not resurrect cards removed in the gallery', () async {
    final games = GameRepository(db);
    await games.save(record('purchase', 'card', price: 123, quantity: 3));
    final card = (await repo.load('vcard')).single;
    await repo.quantity(card, 0);
    await games.save(
      record('purchase', 'card', price: 199, quantity: 3),
      editing: true,
    );
    expect((await repo.load('vcard')).single.quantity, 0);
    expect((await games.load()).single.price, 199);
  });

  test('CSV supports quoted multiline records, exact editions and repeat import; bad links roll back all rows', () async {
    const csv =
        'external_id,game,name,set,quantity,collector_number,edition,finish,creator,treatment,identity_key\r\nfirst,vcard,"Creator, A\nHero",Rising Stars,3,001,First Edition,Holo,Creator A,Alternate,hero\r\nsecond,vcard,"Creator, A\nHero",Rising Stars,1,001,Unlimited,Regular,Creator A,,hero\r\n';
    final rows = decodeCollectionCsv(csv, 'vcard');
    expect(rows.first.card.name, 'Creator, A\nHero');
    await repo.importCsv(rows);
    await repo.importCsv(rows);
    final cards = await repo.load('vcard');
    expect(cards.fold<int>(0, (s, c) => s + c.quantity), 4);
    expect(cards.map((c) => c.edition).toSet(), {'First Edition', 'Unlimited'});
    expect(await repo.checklists('vcard'), isEmpty);
    final completion = Completion.calculate(cards, const CompletionRules());
    expect(completion.bases, 2);
    final before = await db.database.query('card_ownership');
    await expectLater(
      repo.importCsv([
        CsvCard(rows.first.card, 99, 'new', null),
        CsvCard(rows.last.card, 2, 'bad', 'missing'),
      ]),
      throwsFormatException,
    );
    expect(await db.database.query('card_ownership'), before);
    expect(() => decodeCollectionCsv(csv, 'mtg'), throwsFormatException);
    expect(
      () => decodeCollectionCsv('name,set,quantity\nBad,Test,-1', 'vcard'),
      throwsFormatException,
    );
    expect(
      () => parseCollectionCsv('name,set,quantity\n"bad'),
      throwsFormatException,
    );
  });

  test('normalized ownership and checklists round-trip backups; malformed graph is rejected before writes', () async {
    final cards = ScryfallCardProvider.decodeCard(printing());
    await repo.cache(cards, checklist: checklist(cards));
    await repo.quantity(cards.last, 7);
    final backup = VaultBackup(
      db,
      recoveryWriter: (_) async => 'recovery.json',
    );
    final bytes = await backup.exportBytes();
    final exported = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    final before = {
      for (final table in collectionTables)
        table: await db.database.query(table, orderBy: 'id'),
    };
    await repo.quantity(cards.last, 0);
    await backup.restore(VaultBackup.decode(bytes));
    for (final table in collectionTables) {
      expect(await db.database.query(table, orderBy: 'id'), before[table]);
    }
    final bad = jsonDecode(jsonEncode(exported)) as Map<String, dynamic>;
    (bad['collection']['card_ownership'] as List).first['variant_id'] =
        'missing';
    expect(
      () => VaultBackup.decode(utf8.encode(jsonEncode(bad))),
      throwsFormatException,
    );
    (bad['collection'] as Map).remove('card_ownership');
    expect(
      () => VaultBackup.decode(utf8.encode(jsonEncode(bad))),
      throwsFormatException,
    );
    expect(
      (await repo.load('mtg'))
          .firstWhere((c) => c.variantId == cards.last.variantId)
          .quantity,
      7,
    );
  });

  test(
    'Scryfall double faces, attribution, natural numbers and inclusion rules',
    () {
      final cards = ScryfallCardProvider.decodeCard(printing());
      expect(cards.first.images.length, 2);
      expect(cards.first.faces, ['Test front', 'Test back']);
      expect(cards.first.artist, 'Artist A / Artist B');
      expect(cards.map((c) => c.finish), ['nonfoil', 'foil']);
      final promo = ScryfallCardProvider.decodeCard(printing(promo: true));
      expect(Completion.calculate(promo, const CompletionRules()).bases, 0);
      expect(
        Completion.calculate(
          promo,
          const CompletionRules(promos: true),
        ).variants,
        2,
      );
      final numbers = ['10', '2a', '2', '100', '9'];
      numbers.sort(compareCollectorNumbers);
      expect(numbers, ['2', '2a', '9', '10', '100']);
    },
  );

  test(
    'large imported ownership can decrement without clamping away other lots',
    () async {
      final card = manualCollectionCard(
        game: 'vcard',
        set: 'Rising Stars',
        name: 'Large QA lot',
      );
      await repo.importCsv([
        CsvCard(card, 100000, 'lot-a', null),
        CsvCard(card, 100000, 'lot-b', null),
      ]);
      final current = (await repo.load('vcard')).single;
      expect(current.quantity, 200000);
      await repo.quantity(current, 199999);
      expect((await repo.load('vcard')).single.quantity, 199999);
      await expectLater(repo.quantity(current, 999999), throwsFormatException);
      expect((await repo.load('vcard')).single.quantity, 199999);
    },
  );

  test('opening links remain game-specific when legacy IDs collide; old MTG record links survive backup', () async {
    final mtg = BoosterRepository(db), games = GameRepository(db);
    await mtg.save(entry('same-id', c: 1));
    await games.save(record('same-id', 'opening', packs: 1));
    final mc = ScryfallCardProvider.decodeCard(printing()).first;
    final vc = manualCollectionCard(
      game: 'vcard',
      set: 'Rising Stars',
      name: 'Owned card',
    );
    await repo.quantity(mc, 1, openingId: 'same-id');
    await repo.quantity(vc, 1, openingId: 'same-id');
    await mtg.delete('same-id');
    final lots = await db.database.query('card_ownership');
    expect(
      lots.singleWhere((r) => r['variant_id'] == vc.variantId)['opening_id'],
      'same-id',
    );
    expect(
      lots.singleWhere((r) => r['variant_id'] == mc.variantId)['opening_id'],
      isNull,
    );
    await games.save(record('mtg-old', 'opening', game: 'mtg', packs: 1));
    await games.save(
      record('mtg-card', 'card', game: 'mtg', opening: 'mtg-old'),
    );
    expect((await repo.openings('mtg')).any((r) => r['id'] == 'mtg-old'), true);
    final backup = VaultBackup(
      db,
      recoveryWriter: (_) async => 'recovery.json',
    );
    await backup.restore(VaultBackup.decode(await backup.exportBytes()));
    expect((await repo.load('mtg')).fold<int>(0, (s, c) => s + c.quantity), 2);
  });

  test(
    'completion inclusion rules stay set-specific through refresh and backup',
    () async {
      final cards = ScryfallCardProvider.decodeCard(printing());
      await repo.cache(cards, checklist: checklist(cards));
      await repo.saveRules(
        'mtg',
        cards.first.setId,
        const CompletionRules(promos: true, tokens: true, special: false),
      );
      await repo.cache(cards, checklist: checklist(cards));
      final saved = jsonDecode(
        (await repo.checklists('mtg')).single['data'] as String,
      ) as Map;
      expect(saved['rules'], {
        'promos': true,
        'tokens': true,
        'toppers': false,
        'special': false,
      });
      final backup = VaultBackup(
        db,
        recoveryWriter: (_) async => 'recovery.json',
      );
      final bytes = await backup.exportBytes();
      await backup.restore(VaultBackup.decode(bytes));
      expect(
        jsonDecode(
          (await repo.checklists('mtg')).single['data'] as String,
        )['rules'],
        saved['rules'],
      );
      await expectLater(
        repo.saveRules('vcard', 'unknown', const CompletionRules()),
        throwsFormatException,
      );
    },
  );

  test('downloaded artwork is reused offline and never fetched from an untrusted origin', () async {
    final dir = await Directory.systemTemp.createTemp('card-image-cache-');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    var count = 0;
    server.listen((r) async {
      count++;
      r.response.headers.contentType = ContentType('image', 'png');
      r.response.add([137, 80, 78, 71]);
      await r.response.close();
    });
    try {
      final cache = CardImageCache(
        dir,
        clientFactory: () =>
            RoutedClient(Uri.parse('http://127.0.0.1:${server.port}')),
      );
      const url = 'https://cards.scryfall.io/normal/front/a/a/test.jpg';
      final first = await cache.image(url);
      expect(await first!.readAsBytes(), [137, 80, 78, 71]);
      await server.close(force: true);
      final cached = await CardImageCache(dir).image(url);
      expect(cached!.path, first.path);
      expect(count, 1);
      expect(await cache.image('https://example.com/card.png'), isNull);
    } finally {
      await server.close(force: true);
      await dir.delete(recursive: true);
    }
  });

  test('Scryfall paging is throttled, exact collector URL encoded once, partial/checklist errors never replace cache', () async {
    final requests = <Uri>[], times = <DateTime>[];
    var failSecond = false;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((r) async {
      requests.add(r.uri);
      times.add(DateTime.now());
      expect(r.headers.value('user-agent'), contains('CardVault/0.2.0'));
      expect(r.headers.value('accept'), 'application/json');
      r.response.headers.contentType = ContentType.json;
      if (r.uri.path.startsWith('/cards/test/')) {
        r.response.write(jsonEncode(printing(number: '2★')));
      } else if (r.uri.queryParameters['page'] == '2') {
        if (failSecond) {
          r.response.statusCode = 429;
        } else {
          r.response.write(
            jsonEncode({
              'object': 'list',
              'data': [
                printing(
                  id: '44444444-4444-4444-4444-444444444444',
                  number: '2',
                ),
              ],
              'has_more': false,
              'total_cards': 2,
            }),
          );
        }
      } else {
        r.response.write(
          jsonEncode({
            'object': 'list',
            'data': [printing()],
            'has_more': true,
            'total_cards': 2,
            'next_page': 'https://api.scryfall.com/cards/search?page=2',
          }),
        );
      }
      await r.response.close();
    });
    try {
      final provider = ScryfallCardProvider(
        clientFactory: () =>
            RoutedClient(Uri.parse('http://127.0.0.1:${server.port}')),
      );
      final exact = await provider.search('', setCode: 'test', number: '2★');
      expect(exact.cards.first.number, '2★');
      expect(requests.first.pathSegments.last, '2★');
      expect(requests.first.toString(), isNot(contains('%25')));
      final cards = await provider.checklist('test');
      expect(cards.length, 4);
      expect(
        times[2].difference(times[1]).inMilliseconds,
        greaterThanOrEqualTo(140),
      );
      await repo.cache(cards, checklist: checklist(cards));
      await repo.quantity(cards.last, 2);
      final before = await repo.checklists('mtg');
      failSecond = true;
      await expectLater(
        provider.checklist('test'),
        throwsA(isA<HttpException>()),
      );
      expect(await repo.checklists('mtg'), before);
      expect(
        (await repo.load('mtg'))
            .firstWhere((c) => c.variantId == cards.last.variantId)
            .quantity,
        2,
      );
    } finally {
      await server.close(force: true);
    }
  });
}
