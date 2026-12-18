import 'dart:convert';
import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

import '../models/collection_card.dart';
import '../models/card_inspection.dart';
import '../models/vcard_catalog.dart';
import 'collection_repository.dart';
import 'vcard_catalog_store.dart';

class CardInspectionRepository {
  final CollectionRepository collection;
  CardInspectionRepository(this.collection);
  final _images = <String, Future<Uint8List?>>{};
  void clearImages() => _images.clear();
  Future<void> importMetadata(
    List<Map<String, dynamic>> rows,
    Set<String> known,
  ) async {
    if (rows.isEmpty ||
        rows.length > 10000 ||
        rows.map((r) => r['id']).toSet().length != rows.length) {
      throw const FormatException('Provide 1–10,000 unique detail records.');
    }
    for (final row in rows) {
      if (!known.contains(row['id'])) {
        throw const FormatException(
          'Unknown catalog identifier in detail import.',
        );
      }
      validateInspectionMetadata(row);
    }
    await collection.vault.database.transaction((tx) async {
      for (final row in rows) {
        final old = await tx.query(
          'card_inspection_metadata',
          where: 'id=?',
          whereArgs: [row['id']],
        );
        if (old.isNotEmpty &&
            jsonDecode(old.single['data'] as String)['verified'] == true &&
            row['verified'] != true) {
          throw const FormatException(
            'Unverified import cannot overwrite verified details.',
          );
        }
        await tx.insert('card_inspection_metadata', {
          'id': row['id'],
          'data': jsonEncode(row),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
    });
  }

  Future<Map<String, dynamic>> metadata(String id) async {
    final rows = await collection.vault.database.query(
      'card_inspection_metadata',
      where: 'id=?',
      whereArgs: [id],
    );
    return rows.isEmpty
        ? {}
        : jsonDecode(rows.single['data'] as String) as Map<String, dynamic>;
  }

  Future<void> saveMetadata(String id, Map<String, dynamic> data) async {
    validateInspectionMetadata(data);
    await collection.vault.database.transaction((tx) async {
      final old = await tx.query(
        'card_inspection_metadata',
        where: 'id=?',
        whereArgs: [id],
      );
      if (old.isNotEmpty &&
          jsonDecode(old.single['data'] as String)['verified'] == true &&
          data['verified'] != true) {
        throw const FormatException(
          'Unverified metadata cannot replace verified metadata.',
        );
      }
      await tx.insert('card_inspection_metadata', {
        'id': id,
        'data': jsonEncode({
          ...data,
          'synced_at': DateTime.now().toUtc().toIso8601String(),
        }),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    });
  }

  Future<List<InspectionItem>> items({
    List<Map<String, dynamic>>? simulator,
    List<CollectionCard>? cards,
  }) async {
    final all = cards ?? await collection.load('vcard');
    final details = {
      for (final r in await collection.vault.database.query(
        'card_inspection_metadata',
      ))
        r['id'] as String:
            jsonDecode(r['data'] as String) as Map<String, dynamic>,
    };
    final verified = <String>{};
    for (final row in await collection.checklists('vcard')) {
      final d = jsonDecode(row['data'] as String);
      if (d['verified'] == true) {
        verified.addAll(List<String>.from(d['variants'] as List));
      }
    }
    final groups = <String, List<CollectionCard>>{};
    for (final c in all) {
      groups.putIfAbsent(artworkGroup(c), () => []).add(c);
    }
    final result = <InspectionItem>[];
    InspectionItem make(
      String id,
      String name,
      String set,
      String classification,
      List<CollectionCard> variants,
      Map<String, dynamic>? sim,
    ) {
      final d = details[id] ?? <String, dynamic>{};
      final rows = <CollectionCard>[...variants];
      if (sim != null) {
        for (final v in d['physical_variants'] as List? ?? []) {
          final c = sourceVariant(
            sim,
            edition: v['edition'] as String,
            finish: v['finish'] as String,
            setName: set,
            metadata: d,
          );
          if (!rows.any((x) => x.variantId == c.variantId)) rows.add(c);
        }
      } else if (variants.isNotEmpty) {
        for (final v in d['physical_variants'] as List? ?? []) {
          if (rows.any(
            (c) =>
                physicalEdition(c.edition) ==
                    physicalEdition(v['edition'] as String) &&
                physicalFinish(c.finish) ==
                    physicalFinish(v['finish'] as String),
          )) {
            continue;
          }
          rows.add(
            physicalVariantFromBase(
              variants.first,
              id,
              v['edition'] as String,
              v['finish'] as String,
            ),
          );
        }
      }
      final ids = <String>{
        ...verified.where((id) => rows.any((c) => c.variantId == id)),
      };
      for (final c in rows) {
        if (c.source == 'scryfall') ids.add(c.variantId);
        if ((d['physical_variants'] as List? ?? []).any(
          (v) =>
              physicalEdition(v['edition'] as String) ==
                  physicalEdition(c.edition) &&
              physicalFinish(v['finish'] as String) ==
                  physicalFinish(c.finish) &&
              v['verified'] == true,
        )) {
          ids.add(c.variantId);
        }
      }
      return InspectionItem(
        id: id,
        name: name,
        setName: set,
        classification: classification,
        variants: rows,
        simulator: sim,
        metadata: d,
        verifiedIds: ids,
        complete:
            rows.isNotEmpty &&
            rows.every((c) => ids.contains(c.variantId)) &&
            (d['availability_complete'] == true ||
                rows.any((c) => verified.contains(c.variantId))),
      );
    }

    for (final s in simulator ?? <Map<String, dynamic>>[]) {
      final setClaims = List<String>.from(s['set_claims'] as List);
      for (final set in setClaims) {
        final id = stableKey('vcard:source-artwork', [
          s['id'],
          vcardSetId(set),
        ]);
        result.add(
          make(
            id,
            (s['names'] as List).join(' / '),
            set,
            simulatorCardType(s),
            groups[id] ?? [],
            s,
          ),
        );
      }
    }
    if (simulator == null) {
      for (final g in groups.entries) {
        final c = g.value.first;
        result.add(
          make(
            g.key,
            c.name,
            c.setName,
            c.cardType.isEmpty ? c.rarity : c.cardType,
            g.value,
            null,
          ),
        );
      }
    }
    return result;
  }

  CollectionCard sourceVariant(
    Map<String, dynamic> source, {
    required String edition,
    required String finish,
    required String setName,
    Map<String, dynamic> metadata = const {},
  }) {
    edition = physicalEdition(edition);
    finish = physicalFinish(finish);
    if (edition.trim().isEmpty ||
        finish.trim().isEmpty ||
        setName.trim().isEmpty ||
        setName == 'Set requires confirmation') {
      throw const FormatException(
        'Confirm set, edition and finish from your physical card.',
      );
    }
    final sid = vcardSetId(setName), id = source['id'] as String;
    final identity = stableKey('vcard:physical-source', [id, sid]),
        printing = stableKey('vcard:physical-print', [
          identity,
          edition.trim(),
        ]);
    return CollectionCard(
      identityId: identity,
      printingId: printing,
      variantId: stableKey('vcard:physical-finish', [printing, finish.trim()]),
      game: 'vcard',
      setId: sid,
      setName: setName,
      name: (source['names'] as List).join(' / '),
      number: '${metadata['collector_number'] ?? ''}',
      edition: edition.trim(),
      finish: finish.trim(),
      rarity: (source['classifications'] as List).join(' / '),
      source: 'manual',
      syncedAt: DateTime.now().toUtc().toIso8601String(),
      catalogId: id,
      cardType: simulatorCardType(source),
      artist: '${metadata['artist'] ?? ''}',
      sourceUrl: '${metadata['official_url'] ?? ''}',
      treatments: List<String>.from(source['suffixes'] as List? ?? []),
    );
  }

  Future<Uint8List?> image(String id, {String? sourceId}) => _images
      .putIfAbsent(sourceId ?? id, () => readImage(id, sourceId: sourceId));
  Future<Uint8List?> readImage(String id, {String? sourceId}) async {
    final rows = await collection.vault.database.query(
      'card_artwork_cache',
      where: 'id=?',
      whereArgs: [sourceId ?? id],
    );
    if (rows.isNotEmpty) {
      return base64Decode(
        jsonDecode(rows.single['data'] as String)['bytes'] as String,
      );
    }
    if (sourceId != null) return null;
    final cards = await collection.load('vcard');
    for (final c in cards.where((c) => artworkGroup(c) == id)) {
      if (c.catalogId.isNotEmpty) {
        final cached = await collection.vault.database.query(
          'card_artwork_cache',
          where: 'id=?',
          whereArgs: [c.catalogId],
        );
        if (cached.isNotEmpty) {
          return base64Decode(
            jsonDecode(cached.single['data'] as String)['bytes'] as String,
          );
        }
      }
      final bytes = await localCardImage(
        collection.vault.database,
        c.printingId,
      );
      if (bytes != null) return bytes;
    }
    return null;
  }
}
