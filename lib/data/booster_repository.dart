import 'vault_database.dart';
import '../models/booster_entry.dart';

class BoosterRepository {
  final VaultDatabase vault;
  BoosterRepository(this.vault);
  Future<List<BoosterEntry>> load() async => (await vault.database.query(
    'booster_entries',
    orderBy: 'opened_on DESC, created_at DESC',
  )).map(BoosterEntry.fromMap).toList();
  Future<void> save(BoosterEntry entry, {bool editing = false}) async {
    entry.validate();
    final values = entry.toMap();
    // An editor may have opened before a background legacy-name link finished.
    // Keep that link when the user has not changed the recorded set selection.
    if (editing && entry.setSource == 'legacy' && entry.scryfallSetId == null) {
      final rows = await vault.database.query(
        'booster_entries',
        where: 'id = ?',
        whereArgs: [entry.id],
      );
      if (rows.length == 1 &&
          rows.single['set_name'] == entry.setName &&
          rows.single['scryfall_set_id'] != null) {
        for (final key in ['scryfall_set_id', 'set_code', 'set_source']) {
          values[key] = rows.single[key];
        }
      }
    }
    if (editing) {
      final changed = await vault.database.update(
        'booster_entries',
        values,
        where: 'id = ?',
        whereArgs: [entry.id],
      );
      if (changed != 1) throw StateError('This opening no longer exists.');
    } else {
      await vault.database.insert('booster_entries', values);
    }
  }

  Future<void> delete(String id) async {
    await vault.database.transaction((tx) async {
      await tx.update(
        'card_ownership',
        {'opening_id': null},
        where: 'opening_id = ? AND variant_id IN (SELECT v.id FROM card_variants v JOIN card_printings p ON p.id=v.printing_id WHERE p.game=?)',
        whereArgs: [id, 'mtg'],
      );
      final changed = await tx.delete(
        'booster_entries',
        where: 'id = ?',
        whereArgs: [id],
      );
      if (changed != 1) throw StateError('This opening no longer exists.');
    });
  }
}
