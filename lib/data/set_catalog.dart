import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:sqflite/sqflite.dart';

import '../models/catalog_set.dart';
import 'vault_database.dart';
import 'scryfall_sets_client.dart';

class SetCatalog extends ChangeNotifier {
  final VaultDatabase vault;
  final SetCatalogClient client;
  final DateTime Function() now;
  final Future<String> Function() loadBundle;
  final bool networkEnabled;
  List<CatalogSet> sets = [];
  Map<String, Object?> state = {};
  int unmatched = 0;
  bool refreshing = false;
  bool _disposed = false;
  bool _ready = false;
  Future<bool>? _refresh;
  Timer? _timer;
  SetCatalog(
    this.vault, {
    SetCatalogClient? client,
    DateTime Function()? now,
    Future<String> Function()? loadBundle,
    this.networkEnabled = true,
  }) : client = client ?? ScryfallSetsClient(),
       now = now ?? (() => DateTime.now().toUtc()),
       loadBundle =
           loadBundle ??
           (() => rootBundle.loadString('assets/catalog/scryfall-sets.json'));
  bool get automatic => state['auto_updates'] != 0;
  String get source => state['source'] as String? ?? 'bundled';
  DateTime? get lastSuccess => _date('last_success');
  String? get lastError => state['last_error'] as String?;
  DateTime? _date(String field) =>
      DateTime.tryParse(state[field] as String? ?? '');
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> initialize() async {
    final stored = await vault.database.query('mtg_sets');
    sets = stored.map(CatalogSet.fromMap).toList();
    if (sets.isEmpty) {
      final bundled = decodeSetCatalog(await loadBundle());
      await vault.database.transaction((txn) async {
        await _upsert(txn, bundled);
        await _linkLegacy(txn, bundled);
      });
      sets = bundled;
    } else {
      await vault.database.transaction((txn) => _linkLegacy(txn, sets));
    }
    await _readState();
    _ready = true;
  }

  Future<void> _readState() async {
    state = (await vault.database.query(
      'set_catalog_state',
      where: 'id = 1',
    )).single;
    unmatched =
        (await vault.database.rawQuery(
              "SELECT COUNT(*) AS n FROM booster_entries WHERE set_source = 'legacy' AND scryfall_set_id IS NULL",
            )).single['n']
            as int;
    _notify();
  }

  Future<void> _upsert(DatabaseExecutor txn, List<CatalogSet> incoming) async {
    final batch = txn.batch();
    for (final set in incoming) {
      batch.rawInsert(
        '''INSERT INTO mtg_sets (id,code,name,released_at,set_type,card_count,digital,parent_set_code)
        VALUES(?,?,?,?,?,?,?,?) ON CONFLICT(id) DO UPDATE SET code=excluded.code,name=excluded.name,
        released_at=excluded.released_at,set_type=excluded.set_type,card_count=excluded.card_count,
        digital=excluded.digital,parent_set_code=excluded.parent_set_code''',
        set.toMap().values.toList(),
      );
    }
    await batch.commit(noResult: true);
  }

  Future<void> _linkLegacy(
    DatabaseExecutor txn,
    List<CatalogSet> catalog,
  ) async {
    final byName = <String, List<CatalogSet>>{};
    final byCode = {for (final set in catalog) set.code: set};
    for (final set in catalog) {
      byName.putIfAbsent(normalizedSetName(set.name), () => []).add(set);
    }
    // The previous bundled label for FIN differed from Scryfall's canonical name.
    const aliases = {'magic the gathering final fantasy': 'fin'};
    final rows = await txn.query(
      'booster_entries',
      where: "set_source = 'legacy' AND scryfall_set_id IS NULL",
    );
    final batch = txn.batch();
    for (final row in rows) {
      final name = normalizedSetName(row['set_name'] as String);
      final candidates =
          byName[name] ??
          (aliases.containsKey(name) && byCode[aliases[name]] != null
              ? [byCode[aliases[name]]!]
              : <CatalogSet>[]);
      if (candidates.length != 1) continue;
      final set = candidates.single;
      final oldCode = row['set_code'] as String?;
      if (oldCode != null &&
          oldCode.trim().isNotEmpty &&
          oldCode.trim().toLowerCase() != set.code) {
        continue;
      }
      // Preserve the recorded name, amounts, counters, notes and timestamps.
      batch.update(
        'booster_entries',
        {
          'scryfall_set_id': set.id,
          'set_code': set.code,
          'set_source': 'catalog',
        },
        where: 'id = ?',
        whereArgs: [row['id']],
      );
    }
    await batch.commit(noResult: true);
  }

  Future<void> setAutomatic(bool value) async {
    await vault.database.update('set_catalog_state', {
      'auto_updates': value ? 1 : 0,
    }, where: 'id = 1');
    await _readState();
  }

  Future<void> reloadStatus() => _readState();

  void startPeriodicChecks() {
    if (!networkEnabled || _disposed) return;
    unawaited(refresh());
    _timer ??= Timer.periodic(
      const Duration(hours: 1),
      (_) => unawaited(refresh()),
    );
  }

  Future<bool> refresh({bool manual = false}) {
    if (_refresh != null) return _refresh!;
    final pending = _performRefresh(manual);
    _refresh = pending;
    pending.whenComplete(() {
      _refresh = null;
    });
    return pending;
  }

  Future<bool> _performRefresh(bool manual) async {
    if (_disposed || !_ready || !networkEnabled || (!manual && !automatic)) {
      return false;
    }
    final time = now().toUtc();
    final retryAfter = _date('retry_after');
    if (retryAfter != null && time.isBefore(retryAfter)) return false;
    final lastAttempt = _date('last_attempt');
    final wait = manual
        ? const Duration(minutes: 1)
        : const Duration(hours: 24);
    if (lastAttempt != null && time.difference(lastAttempt) < wait) {
      return false;
    }
    if (!manual &&
        lastSuccess != null &&
        time.difference(lastSuccess!) < const Duration(days: 7)) {
      return false;
    }
    refreshing = true;
    _notify();
    try {
      await vault.database.update('set_catalog_state', {
        'last_attempt': time.toIso8601String(),
      }, where: 'id = 1');
      state = {...state, 'last_attempt': time.toIso8601String()};
      final response = await client.fetch(etag: state['etag'] as String?);
      if (_disposed) return false;
      final incoming = response.notModified
          ? sets
          : decodeSetCatalog(response.body!);
      if (response.notModified && state['etag'] == null) {
        throw const FormatException('Unexpected cache response.');
      }
      if (incoming.length < sets.length * .8) {
        throw const FormatException('Incomplete catalog response.');
      }
      await vault.database.transaction((txn) async {
        if (!response.notModified) await _upsert(txn, incoming);
        final all = (await txn.query('mtg_sets'))
            .map(CatalogSet.fromMap)
            .toList();
        await _linkLegacy(txn, all);
        await txn.update('set_catalog_state', {
          'source': 'scryfall',
          'last_success': time.toIso8601String(),
          'retry_after': null,
          'etag': response.etag,
          'last_error': null,
        }, where: 'id = 1');
      });
      sets = (await vault.database.query('mtg_sets'))
          .map(CatalogSet.fromMap)
          .toList();
      await _readState();
      return true;
    } catch (error) {
      if (_disposed) return false;
      final retry = error is CatalogHttpException ? error.retryAfter : null;
      final message = error is CatalogHttpException && error.status == 429
          ? 'Scryfall is busy. Your offline catalog is still available.'
          : 'Catalog refresh failed. Your offline catalog and openings are unchanged.';
      try {
        await vault.database.update('set_catalog_state', {
          'last_error': message,
          'retry_after': retry?.toIso8601String(),
        }, where: 'id = 1');
        await _readState();
      } catch (_) {
        /* Storage failure must not break offline logging. */
      }
      return false;
    } finally {
      refreshing = false;
      _notify();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    client.close();
    super.dispose();
  }
}
