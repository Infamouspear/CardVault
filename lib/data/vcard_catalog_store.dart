import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:sqflite/sqflite.dart';

import '../models/collection_card.dart';
import '../models/vcard_catalog.dart';
import '../models/booster_entry.dart';
import '../models/tts_catalog.dart';
import 'collection_repository.dart';
import 'vault_database.dart';

Future<void> createVcardCatalogSchema(DatabaseExecutor db) async {
  for (final table in [
    'vcard_catalog_sets',
    'vcard_creators',
    'vcard_simulator_cards',
  ]) {
    await db.execute(
      'CREATE TABLE $table(id TEXT PRIMARY KEY NOT NULL,game TEXT NOT NULL,data TEXT NOT NULL)',
    );
  }
  await db.execute(
    'CREATE TABLE vcard_creator_links(id TEXT PRIMARY KEY NOT NULL,identity_id TEXT NOT NULL REFERENCES card_identities(id),creator_id TEXT NOT NULL REFERENCES vcard_creators(id),data TEXT NOT NULL,UNIQUE(identity_id,creator_id))',
  );
  for (final table in [
    'vcard_catalog_runs',
    'vcard_catalog_state',
    'vcard_simulator_imports',
  ]) {
    await db.execute(
      'CREATE TABLE $table(id TEXT PRIMARY KEY NOT NULL,data TEXT NOT NULL)',
    );
  }
  await db.execute(
    'CREATE TABLE card_user_details(id TEXT PRIMARY KEY NOT NULL REFERENCES card_variants(id),data TEXT NOT NULL)',
  );
  await db.execute(
    'CREATE TABLE card_local_images(id TEXT PRIMARY KEY NOT NULL REFERENCES card_printings(id),data TEXT NOT NULL)',
  );
  await ensureVcardCatalogDefaults(db);
}

Future<void> ensureVcardCatalogDefaults(DatabaseExecutor db) async {
  await db.insert('vcard_catalog_state', {
    'id': 'vcard',
    'data': jsonEncode({'revision': 0}),
  }, conflictAlgorithm: ConflictAlgorithm.ignore);
  for (var i = 0; i < vcardSetNames.length; i++) {
    final name = vcardSetNames[i];
    await db.insert('vcard_catalog_sets', {
      'id': vcardSetId(name),
      'game': 'vcard',
      'data': jsonEncode({
        'name': name,
        'number': i + 1,
        'release_date': vcardReleaseDates[i],
        'editions': [],
        'status': 'unverified',
        'source': 'Built-in set labels; no official card catalog',
        'synced_at': null,
      }),
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
  }
}

class VcardCatalogStore {
  final VaultDatabase vault;
  VcardCatalogStore(this.vault);
  CollectionRepository get collection => CollectionRepository(vault);
  Future<int> revision([DatabaseExecutor? db]) async =>
      jsonDecode(
            (await (db ?? vault.database).query(
                  'vcard_catalog_state',
                  where: 'id = ?',
                  whereArgs: ['vcard'],
                )).single['data']
                as String,
          )['revision']
          as int;
  Future<List<Map<String, dynamic>>> sets() async =>
      (await vault.database.query('vcard_catalog_sets', orderBy: 'id'))
          .map(
            (r) => <String, dynamic>{
              'id': r['id'],
              ...jsonDecode(r['data'] as String) as Map<String, dynamic>,
            },
          )
          .toList()
        ..sort(
          (a, b) => (a['number'] as int? ?? 1000).compareTo(
            b['number'] as int? ?? 1000,
          ),
        );
  Future<List<Map<String, dynamic>>> creators() async =>
      (await vault.database.query('vcard_creators'))
          .map(
            (r) => <String, dynamic>{
              'id': r['id'],
              ...jsonDecode(r['data'] as String) as Map<String, dynamic>,
            },
          )
          .toList();
  Future<List<CollectionCard>> search(
    String query, {
    String? setId,
    String? creatorId,
    String? classification,
    String? edition,
    String? finish,
  }) async {
    final cards = await collection.load('vcard');
    final q = catalogFold(query);
    return cards
        .where(
          (c) =>
              (setId == null || c.setId == setId) &&
              (creatorId == null ||
                  c.creatorVerified && c.creatorId == creatorId) &&
              (classification == null || c.rarity == classification) &&
              (edition == null || c.edition == edition) &&
              (finish == null || c.finish == finish) &&
              catalogFold('${c.name} ${c.creator} ${c.number} ${c.cardType}')
                  .contains(q),
        )
        .toList()
      ..sort((a, b) => compareCollectorNumbers(a.number, b.number));
  }

  Future<CatalogPreview> preview(CatalogInput input) async {
    final old = {
      for (final c in await collection.load('vcard')) c.variantId: c,
    };
    final errors = <String>[...input.errors];
    var added = 0, changed = 0, unchanged = 0;
    final identityKeys = {
          for (final c in old.values) c.identityId: jsonEncode([c.setId]),
        },
        printingKeys = {
          for (final c in old.values)
            c.printingId: jsonEncode([
              c.identityId,
              c.number,
              c.edition,
              c.treatments,
            ]),
        },
        finishKeys = {
          for (final c in old.values)
            jsonEncode([c.printingId, c.finish]): c.variantId,
        };
    final printingMetadata = <String, String>{};
    for (final c in input.cards) {
      final metadata = c.metadata()
        ..remove('source')
        ..remove('synced_at');
      final fingerprint = jsonEncode(metadata);
      if (printingMetadata.containsKey(c.printingId) &&
          printingMetadata[c.printingId] != fingerprint) {
        errors.add('Conflicting metadata across finishes of ${c.name}.');
      }
      printingMetadata[c.printingId] = fingerprint;
      final identityKey = jsonEncode([c.setId]);
      final printKey = jsonEncode([
        c.identityId,
        c.number,
        c.edition,
        c.treatments,
      ]);
      if (identityKeys.containsKey(c.identityId) &&
          identityKeys[c.identityId] != identityKey) {
        errors.add('Conflicting identity/collector number: ${c.name}.');
      }
      if (printingKeys.containsKey(c.printingId) &&
          printingKeys[c.printingId] != printKey) {
        errors.add('Conflicting edition/artwork: ${c.name}.');
      }
      final fk = jsonEncode([c.printingId, c.finish]);
      if (finishKeys.containsKey(fk) && finishKeys[fk] != c.variantId) {
        errors.add('Duplicate printing/finish identifiers: ${c.name}.');
      }
      identityKeys[c.identityId] = identityKey;
      printingKeys[c.printingId] = printKey;
      finishKeys[fk] = c.variantId;
      final prev = old[c.variantId];
      if (prev == null) {
        added++;
      } else if (prev.identityId != c.identityId ||
          prev.printingId != c.printingId ||
          prev.finish != c.finish ||
          prev.setId != c.setId) {
        errors.add('Stable identifier changed association: ${c.name}.');
      } else if (catalogFingerprint(prev) == catalogFingerprint(c)) {
        unchanged++;
      } else {
        changed++;
      }
    }
    if (errors.isNotEmpty) {
      await _log(vault.database, input, 'rejected', errors);
    }
    return CatalogPreview(
      input,
      await revision(),
      added,
      changed,
      unchanged,
      errors.take(200).toList(),
    );
  }

  Future<void> recordFailure(String reference, String message) async {
    await vault.database.insert('vcard_catalog_runs', {
      'id': newEntryId(),
      'data': jsonEncode({
        'version': 'unknown',
        'reference': reference,
        'status': 'rejected',
        'timestamp': DateTime.now().toUtc().toIso8601String(),
        'errors': [message],
        'warnings': [],
        'rows': 0,
      }),
    });
  }

  Future<void> _log(
    DatabaseExecutor db,
    CatalogInput input,
    String status,
    List<String> errors,
  ) async {
    await db.insert('vcard_catalog_runs', {
      'id': newEntryId(),
      'data': jsonEncode({
        'version': input.version,
        'reference': input.reference,
        'status': status,
        'timestamp': DateTime.now().toUtc().toIso8601String(),
        'errors': errors.take(200).toList(),
        'warnings': input.warnings,
        'rows': input.cards.length,
      }),
    });
  }

  Future<void> apply(CatalogPreview preview) async {
    if (!preview.canApply) {
      throw const FormatException(
        'Resolve all preview errors before applying this catalog.',
      );
    }
    final input = preview.input;
    await vault.database.transaction((tx) async {
      if (await revision(tx) != preview.revision) {
        throw const FormatException(
          'Catalog changed after this preview. Preview the file again.',
        );
      }
      final oldRows = await tx.rawQuery(
        'SELECT p.*,v.id AS variant_id,v.printing_id,v.finish FROM card_printings p JOIN card_variants v ON v.printing_id=p.id WHERE p.game=?',
        ['vcard'],
      );
      final old = {
        for (final r in oldRows)
          (r['variant_id'] as String): CollectionCard.joined(r),
      };
      for (final entry in input.creators.entries) {
        final existing = await tx.query(
          'vcard_creators',
          where: 'id = ?',
          whereArgs: [entry.key],
        );
        final prior = existing.isEmpty
            ? null
            : jsonDecode(existing.single['data'] as String) as Map;
        if (prior?['verified'] == true &&
            prior?['external_id'] != entry.value['external_id']) {
          throw const FormatException('Verified creator identity changed.');
        }
        await tx.insert('vcard_creators', {
          'id': entry.key,
          'game': 'vcard',
          'data': jsonEncode(entry.value),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      final changedSets = <String>{};
      for (final c in input.cards) {
        if (old[c.variantId] != null &&
            catalogFingerprint(old[c.variantId]!) == catalogFingerprint(c)) {
          continue;
        }
        await putCollectionCard(tx, c);
        await tx.delete(
          'vcard_creator_links',
          where: 'identity_id = ? AND creator_id != ?',
          whereArgs: [c.identityId, c.creatorId],
        );
        changedSets.add(c.setId);
        if (c.creatorId.isNotEmpty) {
          await tx.insert('vcard_creator_links', {
            'id': stableKey('vcard:creator-link', [c.identityId, c.creatorId]),
            'identity_id': c.identityId,
            'creator_id': c.creatorId,
            'data': jsonEncode({
              'reference': input.reference,
              'verified': c.creatorVerified,
            }),
          }, conflictAlgorithm: ConflictAlgorithm.replace);
        }
      }
      final now = DateTime.now().toUtc().toIso8601String();
      for (final entry in input.sets.entries) {
        final previous = await tx.query(
          'card_checklists',
          where: 'id = ?',
          whereArgs: ['vcard:${entry.key}'],
        );
        final prior = previous.isEmpty
            ? <String, dynamic>{}
            : jsonDecode(previous.single['data'] as String)
                  as Map<String, dynamic>;
        final incoming = input.cards
            .where((c) => c.setId == entry.key)
            .map((c) => c.variantId)
            .toSet();
        final members = input.snapshot
            ? incoming
            : {
                ...List<String>.from(prior['variants'] as List? ?? []),
                ...incoming,
              };
        final oldMembers = List<String>.from(prior['variants'] as List? ?? [])
            .toSet();
        final changed =
            changedSets.contains(entry.key) ||
            oldMembers.length != members.length ||
            !oldMembers.containsAll(members);
        final verified = !changed && prior['verified'] == true;
        final checklist = {
          ...prior,
          'game': 'vcard',
          'set_id': entry.key,
          'set_name': entry.value['name'],
          'source': 'user-curated',
          'scope': 'User-curated vCard checklist; editions and inclusion rules apply',
          'verified': verified,
          'synced_at': now,
          'variants': members.toList()..sort(),
          'snapshot': input.snapshot,
        };
        await tx.insert('card_checklists', {
          'id': 'vcard:${entry.key}',
          'game': 'vcard',
          'set_id': entry.key,
          'data': jsonEncode(checklist),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
        await tx.insert('vcard_catalog_sets', {
          'id': entry.key,
          'game': 'vcard',
          'data': jsonEncode({
            ...entry.value,
            'status': verified ? 'user-verified' : 'partial',
            'synced_at': now,
            'version': input.version,
            'source': input.reference,
          }),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      await _log(tx, input, 'applied', []);
      await tx.update(
        'vcard_catalog_state',
        {
          'data': jsonEncode({
            'revision': preview.revision + 1,
            'synced_at': now,
            'version': input.version,
          }),
        },
        where: 'id = ?',
        whereArgs: ['vcard'],
      );
    });
  }

  Future<void> verifyCoverage(
    String setId,
    int expectedBases,
    int expectedVariants,
    String reference,
  ) async {
    if (reference.trim().isEmpty || reference.length > 2000) {
      throw const FormatException(
        'Provide the source/reference used to verify checklist coverage.',
      );
    }
    final all = await collection.load('vcard');
    await vault.database.transaction((tx) async {
      final rows = await tx.query(
        'card_checklists',
        where: 'id = ?',
        whereArgs: ['vcard:$setId'],
      );
      if (rows.isEmpty) {
        throw const FormatException('Import a catalog snapshot first.');
      }
      final d =
          jsonDecode(rows.single['data'] as String) as Map<String, dynamic>;
      if (d['snapshot'] != true) {
        throw const FormatException(
          'Coverage review requires a full snapshot, not an incremental fragment.',
        );
      }
      final ids = List<String>.from(d['variants'] as List).toSet(),
          cards = all.where((c) => ids.contains(c.variantId)).toList();
      if (cards.isEmpty ||
          cards.any(
            (c) =>
                catalogFold(c.edition) == 'unspecified' ||
                catalogFold(c.finish) == 'unspecified',
          )) {
        throw const FormatException(
          'Resolve unknown editions and finishes before verifying.',
        );
      }
      final bases = cards
          .map((c) => jsonEncode([c.identityId, c.edition]))
          .toSet()
          .length;
      if (bases != expectedBases || cards.length != expectedVariants) {
        throw const FormatException(
          'Expected counts do not match this checklist. Coverage remains unverified.',
        );
      }
      d.addAll({
        'verified': true,
        'verification': 'user-reviewed',
        'verification_reference': reference,
        'verified_at': DateTime.now().toUtc().toIso8601String(),
      });
      await tx.update(
        'card_checklists',
        {'data': jsonEncode(d)},
        where: 'id = ?',
        whereArgs: ['vcard:$setId'],
      );
      final set = await tx.query(
        'vcard_catalog_sets',
        where: 'id = ?',
        whereArgs: [setId],
      );
      final meta =
          jsonDecode(set.single['data'] as String) as Map<String, dynamic>;
      await tx.update(
        'vcard_catalog_sets',
        {
          'data': jsonEncode({...meta, 'status': 'user-verified'}),
        },
        where: 'id = ?',
        whereArgs: [setId],
      );
      await tx.update(
        'vcard_catalog_state',
        {
          'data': jsonEncode({'revision': await revision(tx) + 1}),
        },
        where: 'id = ?',
        whereArgs: ['vcard'],
      );
    });
  }

  Future<List<CollectionCard>> manualMatches(CollectionCard target) async =>
      (await collection.load('vcard'))
          .where(
            (c) =>
                !c.source.startsWith('catalog-') &&
                conservativeCardMatch(c, target),
          )
          .toList();
  Future<void> linkManual(String from, String to) async {
    await vault.database.transaction((tx) async {
      final rows = await tx.rawQuery(
        'SELECT p.*,v.id AS variant_id,v.printing_id,v.finish FROM card_printings p JOIN card_variants v ON p.id=v.printing_id WHERE v.id IN (?,?)',
        [from, to],
      );
      if (rows.length != 2) {
        throw const FormatException(
          'Matching record changed; reopen the card.',
        );
      }
      final cards = rows.map(CollectionCard.joined).toList(),
          a = cards.singleWhere((c) => c.variantId == from),
          b = cards.singleWhere((c) => c.variantId == to);
      if (a.source.startsWith('catalog-') ||
          !b.source.startsWith('catalog-') ||
          !conservativeCardMatch(a, b)) {
        throw const FormatException(
          'Set, name, number, edition, finish, artwork and creator must match exactly.',
        );
      }
      await tx.update(
        'card_ownership',
        {'variant_id': to},
        where: 'variant_id = ?',
        whereArgs: [from],
      );
      final notes = await tx.query(
        'card_user_details',
        where: 'id IN (?,?)',
        whereArgs: [from, to],
      );
      final old = notes.where((r) => r['id'] == from).toList(),
          current = notes.where((r) => r['id'] == to).toList();
      if (old.isNotEmpty) {
        final x = jsonDecode(old.single['data'] as String) as Map,
            y = current.isEmpty
                ? <String, dynamic>{}
                : jsonDecode(current.single['data'] as String) as Map;
        String merge(String k) => {
          if ('${y[k] ?? ''}'.isNotEmpty) '${y[k]}',
          if ('${x[k] ?? ''}'.isNotEmpty) '${x[k]}',
        }.join('\n');
        if (merge('notes').length > 8000 ||
            merge('acquisition').length > 2000) {
          throw const FormatException(
            'Combined private details exceed the supported length. Shorten them before linking.',
          );
        }
        await tx.insert('card_user_details', {
          'id': to,
          'data': jsonEncode({
            'notes': merge('notes'),
            'acquisition': merge('acquisition'),
          }),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      final art = await tx.query(
        'card_local_images',
        where: 'id = ?',
        whereArgs: [a.printingId],
      );
      if (art.isNotEmpty &&
          (await tx.query(
            'card_local_images',
            where: 'id = ?',
            whereArgs: [b.printingId],
          )).isEmpty) {
        await tx.insert('card_local_images', {
          'id': b.printingId,
          'data': art.single['data'],
        });
      }
    });
  }

  Future<String> exportSnapshot() async {
    final cards = (await collection.load('vcard'))
        .where((c) => c.source.startsWith('catalog-'))
        .toList();
    final creatorsById = {for (final c in await creators()) c['id']: c};
    return jsonEncode({
      'format': 'cardvault-vcard-catalog',
      'format_version': 1,
      'version': 'local-${await revision()}',
      'reference':
          'User-curated local catalog; not an official licensed catalog',
      'snapshot': true,
      'sets': await sets(),
      'cards': cards
          .map(
            (c) => {
              'internal_identity_id': c.identityId,
              'internal_printing_id': c.printingId,
              'internal_variant_id': c.variantId,
              'name': c.name,
              'set': c.setName,
              'collector_number': c.number,
              'edition': c.edition,
              'finish': c.finish,
              'creator': c.creator,
              'creator_id': creatorsById[c.creatorId]?['external_id'] ?? '',
              'creator_verified': c.creatorVerified,
              'creator_reference':
                  creatorsById[c.creatorId]?['reference'] ?? '',
              'card_type': c.cardType,
              'classification': c.rarity,
              'artwork': c.artworkLabel,
              'designation': c.designation,
              'alternate_art': c.alternateArt,
              'special_edition': c.specialEdition,
              'promo': c.promo,
              'box_topper': c.topper,
              'token': c.token,
              'official_reference': c.sourceUrl,
              'image_reference': c.artworkReference,
            },
          )
          .toList(),
    });
  }
}

Future<Uint8List?> localCardImage(
  DatabaseExecutor db,
  String printingId,
) async {
  final rows = await db.query(
    'card_local_images',
    where: 'id = ?',
    whereArgs: [printingId],
  );
  return rows.isEmpty
      ? null
      : base64Decode(
          jsonDecode(rows.single['data'] as String)['bytes'] as String,
        );
}

Future<void> saveLocalCardImage(
  DatabaseExecutor db,
  String printingId,
  Uint8List bytes,
) async {
  if (bytes.length > 2 * 1024 * 1024 ||
      bytes.length < 8 ||
      bytes[0] != 137 ||
      bytes[1] != 80 ||
      bytes[2] != 78 ||
      bytes[3] != 71) {
    throw const FormatException('Use a PNG thumbnail of at most 2 MB.');
  }
  if ((await db.query(
    'card_printings',
    where: 'id = ? AND game = ?',
    whereArgs: [printingId, 'vcard'],
  )).isEmpty) {
    throw const FormatException('Unknown vCard printing.');
  }
  await db.insert('card_local_images', {
    'id': printingId,
    'data': jsonEncode({
      'bytes': base64Encode(bytes),
      'sha256': sha256.convert(bytes).toString(),
      'source': 'user-supplied',
    }),
  }, conflictAlgorithm: ConflictAlgorithm.replace);
}

void validateVcardCatalogTables(
  Map<String, List<Map<String, Object?>>> tables,
) {
  Map read(Map<String, Object?> r) => jsonDecode(r['data'] as String) as Map;
  final identities = {for (final r in tables['card_identities']!) r['id']: r},
      prints = {for (final r in tables['card_printings']!) r['id']: r},
      variants = {for (final r in tables['card_variants']!) r['id']: r},
      creators = {for (final r in tables['vcard_creators']!) r['id']: r};
  for (final row in tables['vcard_simulator_cards']!) {
    final data = Map<String, dynamic>.from(read(row));
    if (row['game'] != 'vcard' || row['id'] != data['id']) {
      throw const FormatException('Invalid simulator game or identity.');
    }
    validateTtsCard(data);
  }
  for (final row in tables['vcard_simulator_imports']!) {
    final data = read(row);
    if (row['id'] != data['file_sha256'] ||
        data['identities'] is! int ||
        data['instances'] is! int ||
        data['warnings'] is! List) {
      throw const FormatException('Invalid simulator import provenance.');
    }
  }
  for (final row in tables['vcard_catalog_sets']!) {
    final d = read(row);
    if (row['game'] != 'vcard' ||
        d['name'] is! String ||
        !['unverified', 'partial', 'user-verified'].contains(d['status']) ||
        d['editions'] is! List) {
      throw const FormatException('Invalid vCard set metadata.');
    }
  }
  for (final row in creators.values) {
    final d = read(row);
    if (row['game'] != 'vcard' ||
        d['name'] is! String ||
        d['external_id'] is! String ||
        d['verified'] is! bool ||
        d['verified'] == true && '${d['reference'] ?? ''}'.isEmpty) {
      throw const FormatException('Invalid creator identity.');
    }
  }
  for (final row in tables['vcard_creator_links']!) {
    if (identities[row['identity_id']]?['game'] != 'vcard' ||
        creators[row['creator_id']] == null) {
      throw const FormatException('Invalid creator/card association.');
    }
    read(row);
  }
  for (final row in tables['vcard_catalog_state']!) {
    if (row['id'] != 'vcard' ||
        read(row)['revision'] is! int ||
        read(row)['revision'] < 0) {
      throw const FormatException('Invalid catalog revision.');
    }
  }
  for (final row in tables['vcard_catalog_runs']!) {
    final d = read(row);
    if (!['applied', 'rejected'].contains(d['status']) ||
        d['errors'] is! List ||
        d['warnings'] is! List) {
      throw const FormatException('Invalid catalog import log.');
    }
  }
  for (final row in tables['card_user_details']!) {
    final d = read(row);
    if (variants[row['id']] == null ||
        d['notes'] is! String ||
        d['acquisition'] is! String ||
        (d['notes'] as String).length > 8000 ||
        (d['acquisition'] as String).length > 2000) {
      throw const FormatException('Invalid personal card notes.');
    }
  }
  for (final row in tables['card_local_images']!) {
    final d = read(row);
    final bytes = base64Decode(d['bytes'] as String);
    if (prints[row['id']]?['game'] != 'vcard' ||
        bytes.length > 2 * 1024 * 1024 ||
        bytes.length < 8 ||
        bytes[0] != 137 ||
        bytes[1] != 80 ||
        bytes[2] != 78 ||
        bytes[3] != 71 ||
        d['sha256'] != sha256.convert(bytes).toString() ||
        d['source'] != 'user-supplied') {
      throw const FormatException('Invalid local artwork backup.');
    }
  }
}
