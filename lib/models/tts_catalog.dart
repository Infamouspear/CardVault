import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'collection_card.dart';
import 'vcard_catalog.dart';

/// Parses data only: Lua, XML, URLs and other embedded content are never executed.
class TtsCatalog {
  final List<Map<String, dynamic>> cards;
  final Map<String, dynamic> provenance;
  final List<String> warnings;
  final int instances;
  const TtsCatalog(this.cards, this.provenance, this.warnings, this.instances);
  factory TtsCatalog.parse(String text, {String workshopId = '3453295840'}) {
    if (text.length > 20 * 1024 * 1024) {
      throw const FormatException('Simulator file exceeds 20 MB.');
    }
    if (!RegExp(r'^\d{1,20}$').hasMatch(workshopId)) {
      throw const FormatException('Invalid Workshop ID.');
    }
    final root = jsonDecode(text);
    if (root is! Map || root['ObjectStates'] is! List) {
      throw const FormatException(
        'Expected a Tabletop Simulator save with ObjectStates.',
      );
    }
    final groups = <int, List<Map<String, dynamic>>>{};
    final warnings = <String>[];
    var instances = 0, nodes = 0;
    void walk(
      dynamic node,
      Map<String, dynamic> inherited,
      String path,
      int depth,
    ) {
      if (depth > 64 || ++nodes > 100000) {
        throw const FormatException(
          'Simulator file nesting or object count is too large.',
        );
      }
      if (node is List) {
        for (var i = 0; i < node.length; i++) {
          walk(node[i], inherited, '$path/$i', depth + 1);
        }
      } else if (node is Map) {
        final local = node['CustomDeck'];
        final sheets = <String, dynamic>{
          ...inherited,
          if (local is Map) ...Map<String, dynamic>.from(local),
        };
        if (['Card', 'CardCustom'].contains(node['Name'])) {
          instances++;
          final id = node['CardID'], nickname = node['Nickname'];
          if (id is! int ||
              id < 0 ||
              id > 2147483647 ||
              nickname is! String ||
              nickname.trim().isEmpty ||
              nickname.length > 1000) {
            throw FormatException('Invalid card at $path.');
          }
          final tags = node['Tags'] is List
              ? (node['Tags'] as List).whereType<String>().toList()
              : <String>[];
          final suffix =
              RegExp(r'\(([^()]*)\)\s*$').firstMatch(nickname)?.group(1) ?? '';
          final name = nickname
              .replaceFirst(RegExp(r'\s*\([^()]*\)\s*$'), '')
              .trim();
          final sm = RegExp(r'^S([1-4])\s*-').firstMatch(suffix);
          // The unprefixed group is conventionally set 1; retain as a claim.
          final setIndex = sm == null
              ? (RegExp(r'^(?:PL\d+|S|M)(?:\s|$)').hasMatch(suffix) ? 0 : null)
              : int.parse(sm.group(1)!) - 1;
          final pl = RegExp(r'\bPL(\d+)\b').firstMatch(suffix)?.group(1);
          final sheet = sheets['${id ~/ 100}'];
          Map<String, dynamic>? mapping;
          if (sheet is Map &&
              sheet['NumWidth'] is int &&
              sheet['NumHeight'] is int) {
            final w = sheet['NumWidth'] as int,
                h = sheet['NumHeight'] as int,
                index = id % 100;
            final url = sheet['FaceURL'];
            final uri = url is String ? Uri.tryParse(url) : null;
            if (w > 0 &&
                w <= 100 &&
                h > 0 &&
                h <= 100 &&
                index < w * h &&
                uri != null &&
                uri.scheme == 'https' &&
                uri.userInfo.isEmpty) {
              mapping = {
                'sheet_id': id ~/ 100,
                'index': index,
                'columns': w,
                'rows': h,
                'column': index % w,
                'row': index ~/ w,
                'face_url': url,
                'unique_back': sheet['UniqueBack'] == true,
                'status': 'source-grid-resolved; crop not visually verified',
              };
            }
          }
          groups.putIfAbsent(id, () => []).add({
            'name': name,
            'nickname': nickname,
            'set_claim': setIndex == null
                ? 'Unverified set'
                : vcardSetNames[setIndex],
            'set_evidence': sm == null
                ? 'Unprefixed nickname convention; unverified'
                : 'Nickname S${setIndex! + 1} marker; unverified physical mapping',
            'power_level': pl == null ? null : int.parse(pl),
            'classifications': tags,
            'suffix': suffix,
            'sheet': mapping,
            'object_path': path,
            'guid': node['GUID'] is String ? node['GUID'] : null,
          });
        }
        for (final key in ['ObjectStates', 'ContainedObjects', 'States']) {
          final child = node[key];
          if (child is Map && key == 'States') {
            for (final e in child.entries) {
              walk(e.value, sheets, '$path/States/${e.key}', depth + 1);
            }
          } else if (child != null) {
            walk(child, sheets, '$path/$key', depth + 1);
          }
        }
      }
    }

    walk(root, {}, 'root', 0);
    if (groups.isEmpty) {
      throw const FormatException('No named simulator cards found.');
    }
    final cards = <Map<String, dynamic>>[];
    for (final e in groups.entries) {
      final rows = e.value;
      List<dynamic> unique(String key) {
        final seen = <String, dynamic>{};
        for (final r in rows) {
          final v = r[key];
          if (v != null) seen[jsonEncode(v)] = v;
        }
        return seen.values.toList();
      }

      final names = unique('name'),
          sets = unique('set_claim'),
          levels = unique('power_level'),
          sheets = unique('sheet');
      final conflicts = <String>[
        if (names.length != 1) 'Conflicting names',
        if (sets.length != 1) 'Conflicting set labels',
        if (levels.length > 1) 'Conflicting PL levels',
        if (sheets.length != 1) 'Multiple or missing sheet mappings',
      ];
      if (conflicts.isNotEmpty) {
        warnings.add('CardID ${e.key}: ${conflicts.join(', ')}.');
      }
      cards.add({
        'id': stableKey('vcard:tts-card', [workshopId, e.key]),
        'card_id': e.key,
        'workshop_id': workshopId,
        'names': names,
        'nicknames': unique('nickname'),
        'set_claims': sets,
        'set_evidence': unique('set_evidence'),
        'power_levels': levels,
        'classifications': rows
            .expand((r) => (r['classifications'] as List))
            .toSet()
            .toList(),
        'suffixes': unique('suffix'),
        'sheet_mappings': sheets,
        'instances': rows.length,
        'object_paths': unique('object_path'),
        'guids': unique('guid'),
        'conflicts': conflicts,
        'identity_status': names.length == 1
            ? 'verified-against-local-source'
            : 'conflicting-source-identity',
        'physical_metadata': 'unverified',
        'collector_number': null,
        'edition': null,
        'finish': null,
        'creator_id': null,
      });
    }
    cards.sort((a, b) => (a['card_id'] as int).compareTo(b['card_id'] as int));
    return TtsCatalog(
      cards,
      {
        'workshop_id': workshopId,
        'workshop_url':
            'https://steamcommunity.com/sharedfiles/filedetails/?id=$workshopId',
        'file_sha256': sha256.convert(utf8.encode(text)).toString(),
        'save_name': root['SaveName'] is String ? root['SaveName'] : '',
        'save_version': root['VersionNumber'] is String
            ? root['VersionNumber']
            : '',
        'save_date': root['Date'] is String ? root['Date'] : '',
        'imported_at': DateTime.now().toUtc().toIso8601String(),
        'rights': 'Local user-supplied source; redistribution permission not established',
      },
      warnings,
      instances,
    );
  }
}

void validateTtsCard(Map<String, dynamic> card) {
  final id = card['card_id'], workshop = card['workshop_id'];
  if (id is! int ||
      id < 0 ||
      id > 2147483647 ||
      workshop is! String ||
      !RegExp(r'^\d{1,20}$').hasMatch(workshop) ||
      card['id'] != stableKey('vcard:tts-card', [workshop, id]) ||
      card['instances'] is! int ||
      card['instances'] < 1 ||
      card['physical_metadata'] != 'unverified' ||
      card['collector_number'] != null ||
      card['edition'] != null ||
      card['finish'] != null ||
      ![
        'verified-against-local-source',
        'conflicting-source-identity',
      ].contains(card['identity_status'])) {
    throw const FormatException('Invalid simulator identity.');
  }
  for (final k in [
    'names',
    'nicknames',
    'set_claims',
    'set_evidence',
    'classifications',
    'suffixes',
    'object_paths',
    'guids',
    'conflicts',
  ]) {
    final list = card[k];
    if (list is! List ||
        list.length > 100000 ||
        list.any((v) => v is! String || v.length > 2000)) {
      throw const FormatException('Invalid simulator metadata.');
    }
  }
  if ((card['names'] as List).isEmpty ||
      card['power_levels'] is! List ||
      (card['power_levels'] as List).any(
        (v) => v is! int || v < 0 || v > 1000,
      ) ||
      card['sheet_mappings'] is! List) {
    throw const FormatException('Invalid simulator name, PL or sheet.');
  }
  for (final m in card['sheet_mappings'] as List) {
    if (m is! Map ||
        [
          'sheet_id',
          'index',
          'columns',
          'rows',
          'column',
          'row',
        ].any((k) => m[k] is! int)) {
      throw const FormatException('Invalid sheet mapping.');
    }
    final w = m['columns'] as int,
        h = m['rows'] as int,
        index = m['index'] as int,
        url = Uri.tryParse('${m['face_url']}');
    if (w < 1 ||
        w > 100 ||
        h < 1 ||
        h > 100 ||
        index < 0 ||
        index >= w * h ||
        m['sheet_id'] != id ~/ 100 ||
        index != id % 100 ||
        m['column'] != index % w ||
        m['row'] != index ~/ w ||
        url == null ||
        url.scheme != 'https' ||
        url.host.isEmpty ||
        url.userInfo.isNotEmpty) {
      throw const FormatException('Invalid sheet grid coordinates.');
    }
  }
  final p = card['provenance'];
  if (p is! Map ||
      p['workshop_id'] != workshop ||
      !RegExp(r'^[0-9a-f]{64}$').hasMatch('${p['file_sha256']}')) {
    throw const FormatException('Invalid simulator provenance.');
  }
}
