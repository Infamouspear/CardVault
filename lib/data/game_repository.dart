import '../models/game_record.dart';
import 'vault_database.dart';
import 'collection_repository.dart';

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
      if (record.kind == 'card') {
        await syncLegacyCard(
          tx,
          record,
          preserveQuantity:
              editing &&
              all.singleWhere((r) => r.id == record.id).quantity ==
                  record.quantity,
        );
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
      await tx.update(
        'card_ownership',
        {'opening_id': null},
        where: 'opening_id = ? AND variant_id IN (SELECT v.id FROM card_variants v JOIN card_printings p ON p.id=v.printing_id WHERE p.game=?)',
        whereArgs: [record.id, record.game],
      );
      if (record.kind == 'card') {
        await tx.delete(
          'card_ownership',
          where: 'legacy_id = ?',
          whereArgs: [record.id],
        );
      }
      await tx.delete('game_records', where: 'id = ?', whereArgs: [record.id]);
    });
  }
}
