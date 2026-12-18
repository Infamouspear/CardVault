import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:cardvault/data/vault_database.dart';
import 'package:cardvault/data/vault_backup.dart';
import 'package:cardvault/data/collection_repository.dart';
import 'package:cardvault/data/card_inspection_repository.dart';
import 'package:cardvault/data/tts_catalog_store.dart';
import 'package:cardvault/data/tts_artwork_cache.dart';
import 'package:cardvault/models/tts_catalog.dart';
import 'package:cardvault/models/card_inspection.dart';
import 'package:cardvault/models/collection_card.dart';

import 'tts_catalog_test.dart' show ttsFixture;

Map<String, dynamic> verifiedDetails(String id) => {
  'id': id,
  'reference': 'Synthetic verification fixture, not official card metadata',
  'verified': true,
  'element': 'Water',
  'description': 'Synthetic printed-effect fixture.',
  'artist': 'QA Illustrator',
  'collector_number': '008',
  'official_url': '',
  'availability_complete': true,
  'physical_variants': [
    for (final e in ['First Edition', 'Unlimited'])
      for (final f in ['Regular', 'Holographic'])
        {'edition': e, 'finish': f, 'verified': true},
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  late VaultDatabase db;
  late CollectionRepository collection;
  late CardInspectionRepository repo;
  late List<Map<String, dynamic>> source;
  setUp(() async {
    db = await VaultDatabase.open(
      path: inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );
    collection = CollectionRepository(db);
    repo = CardInspectionRepository(collection);
    source = TtsCatalog.parse(jsonEncode(ttsFixture())).cards;
  });
  tearDown(() async => db.close());
  test('source variants have stable canonical IDs and never merge sets, PL or artwork', () async {
    final card = source.last;
    final first = repo.sourceVariant(
      card,
      edition: '1st Edition',
      finish: 'regular',
      setName: 'Fractured Paradox',
    );
    final same = repo.sourceVariant(
      card,
      edition: 'First Edition',
      finish: 'Regular',
      setName: 'Fractured Paradox',
    );
    final holo = repo.sourceVariant(
      card,
      edition: 'First Edition',
      finish: 'Holographic',
      setName: 'Fractured Paradox',
    );
    final unlimited = repo.sourceVariant(
      card,
      edition: 'Unlimited',
      finish: 'Regular',
      setName: 'Fractured Paradox',
    );
    final otherSet = repo.sourceVariant(
      card,
      edition: 'First Edition',
      finish: 'Regular',
      setName: 'Divine Chaos',
    );
    expect(first.variantId, same.variantId);
    expect(first.printingId, holo.printingId);
    expect(first.identityId, unlimited.identityId);
    expect(first.identityId, isNot(otherSet.identityId));
    expect(artworkGroup(first), isNot(artworkGroup(otherSet)));
    expect(
      physicalVariantFromBase(
        first,
        artworkGroup(first),
        'First Edition',
        'Holographic',
      ).variantId,
      holo.variantId,
    );
    await collection.quantities({first: 1, holo: 0, unlimited: 2, otherSet: 3});
    await collection.quantity(same, 1);
    final rows = await collection.load('vcard');
    expect(rows.length, 4);
    expect(rows.fold<int>(0, (s, c) => s + c.quantity), 6);
    expect(rows.every((c) => c.catalogId == card['id']), isTrue);
    expect(
      (await repo.items()).length,
      2,
    ); // Once per artwork and set, across edition/finish.
    expect(
      Completion.calculate(
        rows.where((c) => c.setName == 'Fractured Paradox').toList(),
        const CompletionRules(),
      ).bases,
      1,
    );
  });
  test(
    'batch ownership saves roll back completely on invalid targets',
    () async {
      final a = repo.sourceVariant(
        source.first,
        edition: 'First Edition',
        finish: 'Regular',
        setName: 'Divine Chaos',
      );
      final b = repo.sourceVariant(
        source.last,
        edition: 'First Edition',
        finish: 'Regular',
        setName: 'Fractured Paradox',
      );
      await expectLater(
        collection.quantities({a: 1, b: -1}),
        throwsFormatException,
      );
      expect(await collection.load('vcard'), isEmpty);
      expect(await db.database.query('card_ownership'), isEmpty);
    },
  );
  test('verified metadata availability is explicit and cannot be downgraded by import', () async {
    final item = (await repo.items(simulator: [source.last])).single;
    expect(item.variants, isEmpty);
    expect(item.complete, isFalse);
    await repo.importMetadata([verifiedDetails(item.id)], {item.id});
    final loaded = (await repo.items(simulator: [source.last])).single;
    expect(loaded.variants.length, 4);
    expect(loaded.verifiedIds.length, 4);
    expect(loaded.complete, isTrue);
    expect(loaded.element, 'Water');
    expect(loaded.quantity, 0);
    await expectLater(
      repo.importMetadata(
        [
          {...verifiedDetails(item.id), 'verified': false},
        ],
        {item.id},
      ),
      throwsFormatException,
    );
    expect((await repo.metadata(item.id))['verified'], isTrue);
    final a = loaded.variants.first;
    await collection.quantity(
      a,
      2,
      notes: 'Preserve note',
      acquisition: 'Gift',
    );
    final backup = VaultBackup(db, recoveryWriter: (_) async => 'qa-recovery');
    final saved = await backup.exportBytes();
    await collection.quantity(a, 0);
    await backup.restore(VaultBackup.decode(saved));
    expect((await collection.load('vcard')).single.quantity, 2);
    expect((await collection.load('vcard')).single.userNotes, 'Preserve note');
    expect((await repo.metadata(item.id))['element'], 'Water');
  });
  test(
    'sheet crop maps to the correct cell and preserves its aspect ratio',
    () async {
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      canvas.drawRect(
        const ui.Rect.fromLTWH(0, 0, 40, 60),
        ui.Paint()..color = const ui.Color(0xffff0000),
      );
      canvas.drawRect(
        const ui.Rect.fromLTWH(20, 30, 20, 30),
        ui.Paint()..color = const ui.Color(0xff0000ff),
      );
      final picture = recorder.endRecording();
      final sheet = await picture.toImage(40, 60);
      final png = await TtsArtworkCache.crop(sheet, {
        'columns': 2,
        'rows': 2,
        'column': 1,
        'row': 1,
      });
      final codec = await ui.instantiateImageCodec(png);
      final frame = await codec.getNextFrame();
      expect(frame.image.width, 20);
      expect(frame.image.height, 30);
      final pixels = await frame.image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      final center = (15 * 20 + 10) * 4;
      expect(pixels!.getUint8(center + 2), 255);
      expect(pixels.getUint8(center), 0);
      frame.image.dispose();
      codec.dispose();
      sheet.dispose();
      picture.dispose();
    },
  );
  final file = Platform.environment['CARDVAULT_INSPECTION_SOURCE'];
  test(
    'actual local TTS artwork and Shylily/Smugalana sources remain private and persistent',
    () async {
      final output = Platform.environment['CARDVAULT_INSPECTION_OUTPUT']!;
      expect(
        output.replaceAll('\\', '/'),
        endsWith('/work/inspection-024/vault.sqlite'),
      );
      var qa = await VaultDatabase.open(
        path: output,
        factory: databaseFactoryFfi,
      );
      final data = TtsCatalog.parse(await File(file!).readAsString());
      await TtsCatalogStore(qa).apply(data);
      final images = Directory(
        Platform.environment['CARDVAULT_INSPECTION_IMAGES']!,
      );
      final result = await TtsArtworkCache(qa)
          .importDirectory(images, data.cards);
      expect(result.imported + result.cached, data.cards.length);
      expect(result.missing, 0);
      expect(result.conflicting, 0);
      var service = CardInspectionRepository(CollectionRepository(qa));
      final items = await service.items(simulator: data.cards);
      expect(
        items.where((i) => i.name.toLowerCase().contains('smugalana')).length,
        7,
      );
      expect(
        items.any((i) => i.name.toLowerCase().contains('abyssal guumi')),
        isTrue,
      );
      final lily = items
          .where((i) => i.name.toLowerCase().contains('shylily'))
          .toList();
      expect(lily.map((i) => i.pl).toSet(), containsAll(['8', '9', '10']));
      for (final item in items.where(
        (i) =>
            i.name.toLowerCase().contains('smugalana') ||
            i.name.toLowerCase().contains('shylily') ||
            i.name.toLowerCase().contains('abyssal guumi'),
      )) {
        expect(
          await service.image(
            item.id,
            sourceId: item.simulator!['id'] as String,
          ),
          isNotNull,
        );
      }
      await qa.close();
      qa = await VaultDatabase.open(path: output, factory: databaseFactoryFfi);
      service = CardInspectionRepository(CollectionRepository(qa));
      expect(
        (await qa.database.query('card_artwork_cache')).length,
        data.cards.length,
      );
      final bytes = await VaultBackup(qa).exportBytes();
      VaultBackup.decode(bytes);
      await qa.close();
    },
    skip: file == null
        ? 'User-owned source/artwork deliberately excluded from the repository.'
        : false,
    timeout: const Timeout(Duration(minutes: 6)),
  );
}
