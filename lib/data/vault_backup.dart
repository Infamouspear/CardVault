import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/booster_entry.dart';
import '../models/catalog_set.dart';
import '../models/game_record.dart';
import 'vault_database.dart';
import 'collection_repository.dart';
import 'vcard_catalog_store.dart';
import '../models/vcard_catalog.dart';
import '../models/collection_card.dart';

class VaultBackupData {
  final List<BoosterEntry> entries;
  final List<CatalogSet> sets;
  final bool? automaticCatalogUpdates;
  final List<GameRecord> gameRecords;
  final Map<String, List<Map<String, Object?>>> collection;
  const VaultBackupData(
    this.entries,
    this.sets,
    this.automaticCatalogUpdates, [
    this.gameRecords = const [],
    this.collection = const {},
  ]);
}

class VaultBackup {
  static const maxBytes = 200 * 1024 * 1024;
  static const format = 'cardvault-backup';
  final VaultDatabase vault;
  final Future<String> Function(Uint8List bytes)? recoveryWriter;
  VaultBackup(this.vault, {this.recoveryWriter});
  Map<String, Object?> _entryMap(BoosterEntry entry) => {
    ...entry.toMap(),
    'set_name': entry.setName,
    'booster_type': entry.boosterType,
    'notes': entry.notes,
  };

  Future<Uint8List> _snapshot(DatabaseExecutor db) async {
    final entries = await db.query('booster_entries', orderBy: 'id');
    if (entries.length > 100000) {
      throw const FormatException('Backup supports up to 100,000 openings.');
    }
    final sets = await db.query('mtg_sets', orderBy: 'id');
    final preferences = (await db.query(
      'set_catalog_state',
      where: 'id = 1',
    )).single;
    final bytes = Uint8List.fromList(
      utf8.encode(
        jsonEncode({
          'format': format,
          'backup_version': 6,
          'schema_version': VaultDatabase.schemaVersion,
          'created_at': DateTime.now().toUtc().toIso8601String(),
          'entries': entries,
          'collection': {
            for (final table in collectionTables)
              table: await db.query(table, orderBy: 'id'),
          },
          'game_records': (await db.query(
            'game_records',
            orderBy: 'id',
          )).map(GameRecord.fromRow).map((r) => r.toJson()).toList(),
          'catalog_sets': sets,
          'preferences': {
            'automatic_catalog_updates': preferences['auto_updates'] == 1,
          },
        }),
      ),
    );
    if (bytes.length > maxBytes) {
      throw const FormatException('Backup exceeds the 200 MB supported size.');
    }
    return bytes;
  }

  Future<Uint8List> exportBytes() => vault.database.transaction(_snapshot);

  static VaultBackupData decode(List<int> bytes) {
    if (bytes.length > maxBytes) {
      throw const FormatException('Backup exceeds 200 MB.');
    }
    try {
      final json = jsonDecode(utf8.decode(bytes));
      if (json is! Map<String, dynamic> ||
          json['format'] != format ||
          json['backup_version'] is! int ||
          json['backup_version'] < 1 ||
          json['backup_version'] > 6 ||
          json['schema_version'] is! int ||
          json['schema_version'] < 1 ||
          json['schema_version'] > VaultDatabase.schemaVersion ||
          json['entries'] is! List ||
          (json['entries'] as List).length > 100000) {
        throw const FormatException('Unsupported or invalid CardVault backup.');
      }
      final rawSets = json['catalog_sets'] ?? <dynamic>[];
      if (rawSets is! List || rawSets.length > 20000) {
        throw const FormatException('Invalid catalog metadata.');
      }
      final sets = rawSets.map((raw) {
        final row = Map<String, dynamic>.from(raw as Map);
        if (row['digital'] != 0 && row['digital'] != 1) {
          throw const FormatException('Invalid digital set flag.');
        }
        return CatalogSet.fromJson({
          ...row,
          'object': 'set',
          'digital': row['digital'] == 1,
        });
      }).toList();
      if (sets.map((s) => s.id).toSet().length != sets.length ||
          sets.map((s) => s.code).toSet().length != sets.length) {
        throw const FormatException('Duplicate catalog identifiers.');
      }
      final byId = {for (final set in sets) set.id: set};
      final entries = (json['entries'] as List).map((raw) {
        final row = Map<String, Object?>.from(raw as Map);
        // Only absence in an older backup defaults to zero. Null/wrong types fail.
        for (final name in ['basic_lands', 'tokens_other']) {
          if (!row.containsKey(name)) {
            if (json['schema_version'] >= 3) {
              throw const FormatException(
                'Missing L/T counter in a current backup.',
              );
            }
            row[name] = 0;
          }
          if (row[name] is! int) {
            throw const FormatException('Invalid L/T counter.');
          }
        }
        final entry = BoosterEntry.fromMap(row);
        entry.validate();
        if (entry.notes.length > 4000 ||
            DateTime.tryParse(entry.createdAt) == null ||
            DateTime.tryParse(entry.updatedAt) == null) {
          throw const FormatException('Invalid opening details.');
        }
        if (entry.scryfallSetId != null &&
            (byId[entry.scryfallSetId] == null ||
                byId[entry.scryfallSetId]!.code != entry.setCode)) {
          throw const FormatException('Missing or conflicting set metadata.');
        }
        return entry;
      }).toList();
      if (entries.map((e) => e.id).toSet().length != entries.length) {
        throw const FormatException('Duplicate opening IDs.');
      }
      if (json['schema_version'] >= 4 && json['game_records'] is! List) {
        throw const FormatException('Missing multi-TCG records.');
      }
      final rawGames = json['game_records'] ?? <dynamic>[];
      if (rawGames is! List || rawGames.length > 100000) {
        throw const FormatException('Invalid game records.');
      }
      final games = rawGames
          .map((r) => GameRecord.fromJson(Map<String, dynamic>.from(r as Map)))
          .toList();
      validateGameRecords(games);
      final collection = <String, List<Map<String, Object?>>>{};
      if (json['schema_version'] >= 5 && json['collection'] is! Map) {
        throw const FormatException('Missing collection foundation.');
      }
      for (final table in collectionTables) {
        if (json['schema_version'] >=
                ([
                      'card_inspection_metadata',
                      'card_artwork_cache',
                    ].contains(table)
                    ? 7
                    : vcardCatalogTables.contains(table)
                    ? 6
                    : 5) &&
            !(json['collection'] as Map).containsKey(table)) {
          throw const FormatException('Missing collection table.');
        }
        final raw = (json['collection'] as Map?)?[table] ?? <dynamic>[];
        if (raw is! List) {
          throw const FormatException('Invalid collection table.');
        }
        collection[table] = raw
            .map((r) => Map<String, Object?>.from(r as Map))
            .toList();
      }
      validateCollectionSnapshot(collection);
      final variantRows = {
        for (final r in collection['card_variants']!) r['id']: r,
      };
      final printRows = {
        for (final r in collection['card_printings']!) r['id']: r,
      };
      final openingIds = <String, Set<String>>{
        'mtg': {
          ...entries.map((e) => e.id),
          ...games
              .where((g) => g.game == 'mtg' && g.kind == 'opening')
              .map((g) => g.id),
        },
        'vcard': games
            .where((g) => g.game == 'vcard' && g.kind == 'opening')
            .map((g) => g.id)
            .toSet(),
      };
      final legacyIds = {
        for (final g in games.where((g) => g.kind == 'card')) g.id: g.game,
      };
      for (final lot in collection['card_ownership']!) {
        final game =
            printRows[variantRows[lot['variant_id']]?['printing_id']]!['game'];
        if (lot['opening_id'] != null &&
            !openingIds[game]!.contains(lot['opening_id'])) {
          throw const FormatException('Invalid collection opening link.');
        }
        if (lot['legacy_id'] != null && legacyIds[lot['legacy_id']] != game) {
          throw const FormatException('Invalid legacy ownership link.');
        }
      }
      final preferences = json['preferences'];
      final automatic = preferences == null
          ? null
          : (preferences as Map)['automatic_catalog_updates'];
      if (automatic != null && automatic is! bool) {
        throw const FormatException('Invalid preferences.');
      }
      return VaultBackupData(
        List.unmodifiable(entries),
        List.unmodifiable(sets),
        automatic as bool?,
        List.unmodifiable(games),
        collection,
      );
    } on FormatException {
      rethrow;
    } catch (_) {
      throw const FormatException('This file is not a valid CardVault backup.');
    }
  }

  Future<String> _writeRecovery(Uint8List bytes) async {
    if (recoveryWriter != null) return recoveryWriter!(bytes);
    if (vault.database.path == inMemoryDatabasePath) {
      throw StateError(
        'A recovery writer is required for an in-memory database.',
      );
    }
    final directory = Directory(
      p.join(p.dirname(vault.database.path), 'backups'),
    );
    await directory.create(recursive: true);
    final stamp = DateTime.now().toUtc().toIso8601String().replaceAll(':', '-');
    final path = p.join(
      directory.path,
      'cardvault-before-restore-$stamp-${newEntryId()}.json',
    );
    final temporary = File('$path.tmp');
    await temporary.writeAsBytes(bytes, flush: true);
    await temporary.rename(path);
    return path;
  }

  /// Revalidates even caller-supplied data; all DB replacement is transactional.
  Future<String> restore(VaultBackupData data) async {
    final checked = decode(
      utf8.encode(
        jsonEncode({
          'format': format,
          'backup_version': 5,
          'schema_version': VaultDatabase.schemaVersion,
          'entries': data.entries.map(_entryMap).toList(),
          'game_records': data.gameRecords.map((r) => r.toJson()).toList(),
          'collection': {
            for (final table in collectionTables)
              table: data.collection[table] ?? [],
          },
          'catalog_sets': data.sets.map((s) => s.toMap()).toList(),
          'preferences': {
            'automatic_catalog_updates': data.automaticCatalogUpdates,
          },
        }),
      ),
    );
    return vault.database.transaction((txn) async {
      // No destructive write occurs until the recovery snapshot is safely saved.
      final recoveryPath = await _writeRecovery(await _snapshot(txn));
      final setBatch = txn.batch();
      for (final set in checked.sets) {
        setBatch.rawInsert(
          '''INSERT INTO mtg_sets (id,code,name,released_at,set_type,card_count,digital,parent_set_code)
          VALUES(?,?,?,?,?,?,?,?) ON CONFLICT(id) DO UPDATE SET code=excluded.code,name=excluded.name,
          released_at=excluded.released_at,set_type=excluded.set_type,card_count=excluded.card_count,
          digital=excluded.digital,parent_set_code=excluded.parent_set_code''',
          set.toMap().values.toList(),
        );
      }
      await setBatch.commit(noResult: true);
      for (final table in collectionTables.reversed) {
        await txn.delete(table);
      }
      await txn.delete('game_records');
      for (final r in checked.gameRecords) {
        await txn.insert('game_records', r.toRow());
      }
      await txn.delete('booster_entries');
      final batch = txn.batch();
      for (final entry in checked.entries) {
        batch.insert('booster_entries', _entryMap(entry));
      }
      await batch.commit(noResult: true);
      for (final table in collectionTables) {
        for (final row
            in checked.collection[table] ?? <Map<String, Object?>>[]) {
          await txn.insert(table, row);
        }
      }
      final linked = (await txn.query('card_ownership'))
          .map((r) => r['legacy_id'])
          .toSet();
      for (final record in checked.gameRecords.where(
        (r) => r.kind == 'card' && !linked.contains(r.id),
      )) {
        await syncLegacyCard(txn, record);
      }
      await ensureVcardCatalogDefaults(txn);
      await txn.update('set_catalog_state', {
        'source': 'restored',
        'etag': null,
        'last_success': null,
        'last_error': null,
        'retry_after': null,
        if (checked.automaticCatalogUpdates != null)
          'auto_updates': checked.automaticCatalogUpdates! ? 1 : 0,
      }, where: 'id = 1');
      return recoveryPath;
    });
  }
}
