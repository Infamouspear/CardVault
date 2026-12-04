import '../models/game_record.dart';
import 'vault_database.dart';

class GameRepository {
  final VaultDatabase vault;
  GameRepository(this.vault);
  Future<List<GameRecord>> load({String? game}) async =>
      (await vault.database.query(
        'game_records',
        where: game == null ? null : 'game = ?',
        whereArgs: game == null ? null : [game],
      )).map(GameRecord.fromRow).toList();
  Future<void> save(GameRecord record, {bool editing = false}) async {
    await vault.database.transaction((tx) async {
      final all = (await tx.query('game_records'))
          .map(GameRecord.fromRow)
          .toList();
      final exists = all.any((r) => r.id == record.id);
      if (exists != editing) {
        throw StateError('Record changed. Reload and try again.');
      }
      final next = [...all.where((r) => r.id != record.id), record];
      validateGameRecords(next);
      if (editing) {
        await tx.update(
          'game_records',
          record.toRow(),
          where: 'id = ?',
          whereArgs: [record.id],
        );
      } else {
        await tx.insert('game_records', record.toRow());
      }
    });
  }

  Future<void> delete(GameRecord record) async {
    await vault.database.transaction((tx) async {
      final all = (await tx.query('game_records'))
          .map(GameRecord.fromRow)
          .toList();
      if (all.any((r) => r.boxId == record.id || r.openingId == record.id)) {
        throw const FormatException(
          'Remove or unlink associated openings/cards before deleting this record.',
        );
      }
      await tx.delete('game_records', where: 'id = ?', whereArgs: [record.id]);
    });
  }
}
