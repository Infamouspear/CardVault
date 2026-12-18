import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'migration_backup.dart';
import 'collection_repository.dart';
import 'vcard_catalog_store.dart';

/// Sequential schema versions preserve booster IDs for future card relations.
class VaultDatabase {
  static const schemaVersion = 7;
  final Database database;
  VaultDatabase._(this.database);

  static Future<VaultDatabase> open({
    String? path,
    DatabaseFactory? factory,
  }) async {
    if (factory == null && Platform.isWindows) {
      sqfliteFfiInit();
      factory = databaseFactoryFfi;
    }
    final selectedFactory = factory ?? databaseFactory;
    final location =
        path ??
        p.join(
          (await getApplicationSupportDirectory()).path,
          'cardvault.sqlite',
        );
    if (location != inMemoryDatabasePath) {
      await Directory(p.dirname(location)).create(recursive: true);
    }
    final db = await selectedFactory.openDatabase(
      location,
      options: OpenDatabaseOptions(
        version: schemaVersion,
        onConfigure: (db) async => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: (db, version) => migrate(db, 0, version),
        onUpgrade: (db, from, to) async {
          await backupBeforeMigration(db, selectedFactory, location, from, to);
          await migrate(db, from, to);
        },
        onDowngrade: (db, oldVersion, newVersion) async {
          throw StateError('This database requires a newer CardVault version.');
        },
      ),
    );
    return VaultDatabase._(db);
  }

  static Future<void> migrate(Database db, int from, int to) async {
    if (from < 1) {
      await db.execute('''
        CREATE TABLE booster_entries (
          id TEXT PRIMARY KEY NOT NULL,
          set_name TEXT NOT NULL CHECK(length(trim(set_name)) > 0),
          set_code TEXT,
          booster_type TEXT NOT NULL CHECK(length(trim(booster_type)) > 0),
          opened_on TEXT NOT NULL CHECK(length(opened_on) = 10),
          price_cents INTEGER CHECK(price_cents IS NULL OR
            (typeof(price_cents) = 'integer' AND price_cents >= 0)),
          commons INTEGER NOT NULL CHECK(typeof(commons) = 'integer' AND commons >= 0),
          uncommons INTEGER NOT NULL CHECK(typeof(uncommons) = 'integer' AND uncommons >= 0),
          rares INTEGER NOT NULL CHECK(typeof(rares) = 'integer' AND rares >= 0),
          mythics INTEGER NOT NULL CHECK(typeof(mythics) = 'integer' AND mythics >= 0),
          foils INTEGER NOT NULL CHECK(typeof(foils) = 'integer' AND foils >= 0
            AND foils <= commons + uncommons + rares + mythics),
          notes TEXT NOT NULL DEFAULT '',
          created_at TEXT NOT NULL,
          updated_at TEXT NOT NULL
        )
      ''');
      await db.execute(
        'CREATE INDEX entries_date ON booster_entries(opened_on)',
      );
      await db.execute('CREATE INDEX entries_set ON booster_entries(set_name)');
    }
    if (from < 2 && to >= 2) {
      await db.execute('''CREATE TABLE mtg_sets (
        id TEXT PRIMARY KEY NOT NULL, code TEXT UNIQUE NOT NULL,
        name TEXT NOT NULL, released_at TEXT, set_type TEXT NOT NULL,
        card_count INTEGER NOT NULL, digital INTEGER NOT NULL,
        parent_set_code TEXT
      )''');
      await db.execute('''CREATE TABLE set_catalog_state (
        id INTEGER PRIMARY KEY CHECK(id = 1), source TEXT NOT NULL,
        last_success TEXT, last_attempt TEXT, retry_after TEXT, etag TEXT,
        auto_updates INTEGER NOT NULL DEFAULT 1, last_error TEXT
      )''');
      await db.execute(
        "INSERT INTO set_catalog_state(id, source) VALUES(1, 'bundled')",
      );
      await db.execute(
        'ALTER TABLE booster_entries ADD COLUMN scryfall_set_id TEXT REFERENCES mtg_sets(id)',
      );
      await db.execute(
        "ALTER TABLE booster_entries ADD COLUMN set_source TEXT NOT NULL DEFAULT 'legacy' CHECK(set_source IN ('legacy', 'catalog', 'custom'))",
      );
      await db.execute(
        'CREATE INDEX entries_scryfall_set ON booster_entries(scryfall_set_id)',
      );
    }
    if (from < 3 && to >= 3) {
      // SQLite cannot replace the old foil CHECK in place. Copy all rows within
      // the migration transaction, keeping IDs, names and catalog foreign keys.
      await db.execute('''CREATE TABLE booster_entries_v3 (
        id TEXT PRIMARY KEY NOT NULL,
        set_name TEXT NOT NULL CHECK(length(trim(set_name)) > 0),
        set_code TEXT, booster_type TEXT NOT NULL CHECK(length(trim(booster_type)) > 0),
        opened_on TEXT NOT NULL CHECK(length(opened_on) = 10),
        price_cents INTEGER CHECK(price_cents IS NULL OR (typeof(price_cents) = 'integer' AND price_cents >= 0)),
        commons INTEGER NOT NULL CHECK(typeof(commons) = 'integer' AND commons >= 0),
        uncommons INTEGER NOT NULL CHECK(typeof(uncommons) = 'integer' AND uncommons >= 0),
        rares INTEGER NOT NULL CHECK(typeof(rares) = 'integer' AND rares >= 0),
        mythics INTEGER NOT NULL CHECK(typeof(mythics) = 'integer' AND mythics >= 0),
        basic_lands INTEGER NOT NULL DEFAULT 0 CHECK(typeof(basic_lands) = 'integer' AND basic_lands >= 0),
        tokens_other INTEGER NOT NULL DEFAULT 0 CHECK(typeof(tokens_other) = 'integer' AND tokens_other >= 0),
        foils INTEGER NOT NULL CHECK(typeof(foils) = 'integer' AND foils >= 0 AND foils <= commons + uncommons + rares + mythics + basic_lands + tokens_other),
        notes TEXT NOT NULL DEFAULT '', created_at TEXT NOT NULL, updated_at TEXT NOT NULL,
        scryfall_set_id TEXT REFERENCES mtg_sets(id),
        set_source TEXT NOT NULL DEFAULT 'legacy' CHECK(set_source IN ('legacy','catalog','custom'))
      )''');
      await db.execute(
        '''INSERT INTO booster_entries_v3
        (id,set_name,set_code,booster_type,opened_on,price_cents,commons,uncommons,rares,mythics,foils,notes,created_at,updated_at,scryfall_set_id,set_source)
        SELECT id,set_name,set_code,booster_type,opened_on,price_cents,commons,uncommons,rares,mythics,foils,notes,created_at,updated_at,scryfall_set_id,set_source FROM booster_entries''',
      );
      await db.execute('DROP TABLE booster_entries');
      await db.execute(
        'ALTER TABLE booster_entries_v3 RENAME TO booster_entries',
      );
      await db.execute(
        'CREATE INDEX entries_date ON booster_entries(opened_on)',
      );
      await db.execute('CREATE INDEX entries_set ON booster_entries(set_name)');
      await db.execute(
        'CREATE INDEX entries_scryfall_set ON booster_entries(scryfall_set_id)',
      );
    }
    if (from < 4 && to >= 4) {
      await db.execute('''CREATE TABLE game_records (
        id TEXT PRIMARY KEY NOT NULL,
        game TEXT NOT NULL CHECK(game IN ('mtg','vcard')),
        kind TEXT NOT NULL CHECK(kind IN ('box','opening','card')),
        data TEXT NOT NULL
      )''');
      await db.execute(
        'CREATE INDEX game_records_game ON game_records(game,kind)',
      );
    }
    if (from < 5 && to >= 5) {
      await createCollectionSchema(db);
    }
    if (from < 6 && to >= 6) {
      await createVcardCatalogSchema(db);
    }
    if (from < 7 && to >= 7) {
      for (final table in ['card_inspection_metadata', 'card_artwork_cache']) {
        await db.execute(
          'CREATE TABLE $table(id TEXT PRIMARY KEY NOT NULL,data TEXT NOT NULL)',
        );
      }
    }
  }

  Future<int> entryCount() async =>
      Sqflite.firstIntValue(
        await database.rawQuery('SELECT COUNT(*) FROM booster_entries'),
      ) ??
      0;
  Future<void> close() => database.close();
}
