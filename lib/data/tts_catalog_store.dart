import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../models/tts_catalog.dart';
import 'vault_database.dart';

class TtsCatalogStore {
  final VaultDatabase vault;
  TtsCatalogStore(this.vault);
  Future<void> apply(TtsCatalog input) async {
    await vault.database.transaction((tx) async {
      for (final c in input.cards) {
        final data = {...c, 'provenance': input.provenance};
        validateTtsCard(data);
        await tx.insert('vcard_simulator_cards', {
          'id': c['id'],
          'game': 'vcard',
          'data': jsonEncode(data),
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      await tx.insert('vcard_simulator_imports', {
        'id': input.provenance['file_sha256'],
        'data': jsonEncode({
          ...input.provenance,
          'instances': input.instances,
          'identities': input.cards.length,
          'warnings': input.warnings,
        }),
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    });
  }

  Future<List<Map<String, dynamic>>> load() async =>
      (await vault.database.query('vcard_simulator_cards'))
          .map((r) => jsonDecode(r['data'] as String) as Map<String, dynamic>)
          .toList();
}
