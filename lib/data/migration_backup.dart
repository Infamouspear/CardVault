import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

String _quoted(String name) => '"${name.replaceAll('"', '""')}"';

/// A complete logical SQLite snapshot while onUpgrade holds the source
/// transaction. Works with Android's older SQLite too (no VACUUM INTO required).
Future<File?> backupBeforeMigration(
  DatabaseExecutor source,
  DatabaseFactory factory,
  String location,
  int from,
  int to,
) async {
  if (location == inMemoryDatabasePath) return null;
  final directory = Directory(
    p.join(p.dirname(location), 'backups', 'migrations'),
  );
  await directory.create(recursive: true);
  final name =
      'schema-$from-before-$to-${DateTime.now().microsecondsSinceEpoch}.sqlite';
  final temporary = p.join(directory.path, '$name.partial');
  final snapshot = await factory.openDatabase(
    temporary,
    options: OpenDatabaseOptions(singleInstance: false),
  );
  try {
    final objects = await source.rawQuery(
      "SELECT type,name,sql FROM sqlite_master WHERE sql IS NOT NULL AND name NOT LIKE 'sqlite_%' ORDER BY rowid",
    );
    await snapshot.transaction((tx) async {
      for (final table in objects.where((o) => o['type'] == 'table')) {
        final exists = await tx.rawQuery(
          'SELECT name FROM sqlite_master WHERE type = ? AND name = ?',
          ['table', table['name']],
        );
        if (exists.isEmpty) {
          await tx.execute(table['sql'] as String);
        } else if (table['name'] == 'android_metadata') {
          // Android creates this locale table when opening a SQLite file.
          // Copy the source locale rather than trying to create it twice.
          await tx.delete('android_metadata');
        } else {
          throw StateError('Unexpected table in a new recovery database.');
        }
        final rows = await source.rawQuery(
          'SELECT * FROM ${_quoted(table['name'] as String)}',
        );
        for (final row in rows) {
          await tx.insert(table['name'] as String, row);
        }
      }
      for (final object in objects.where((o) => o['type'] != 'table')) {
        await tx.execute(object['sql'] as String);
      }
      await tx.execute('PRAGMA user_version = $from');
    });
    if ((await snapshot.rawQuery('PRAGMA integrity_check'))
            .single
            .values
            .single !=
        'ok') {
      throw StateError('Migration backup integrity check failed.');
    }
  } finally {
    await snapshot.close();
  }
  return File(temporary).rename(p.join(directory.path, name));
}
