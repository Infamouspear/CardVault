import 'dart:convert';

String normalizedSetName(String text) =>
    text.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();

class CatalogSet {
  final String id, code, name, setType;
  final String? releasedAt, parentSetCode;
  final int cardCount;
  final bool digital;
  const CatalogSet({
    required this.id,
    required this.code,
    required this.name,
    required this.setType,
    required this.cardCount,
    required this.digital,
    this.releasedAt,
    this.parentSetCode,
  });
  factory CatalogSet.fromJson(Map<String, dynamic> json) {
    if (json['object'] != 'set' ||
        json['id'] is! String ||
        !RegExp(r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$')
            .hasMatch(json['id']) ||
        json['code'] is! String ||
        !RegExp(r'^[a-z0-9]{1,32}$').hasMatch(json['code']) ||
        json['name'] is! String ||
        (json['name'] as String).trim().isEmpty ||
        (json['name'] as String).length > 500 ||
        json['set_type'] is! String ||
        json['card_count'] is! int ||
        (json['card_count'] as int) < 0 ||
        json['digital'] is! bool) {
      throw const FormatException('Invalid Scryfall set metadata.');
    }
    final date = json['released_at'];
    if (date != null &&
        (date is! String ||
            !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date) ||
            DateTime.tryParse(date) == null)) {
      throw const FormatException('Invalid set release date.');
    }
    return CatalogSet(
      id: json['id'],
      code: json['code'],
      name: json['name'],
      setType: json['set_type'],
      cardCount: json['card_count'],
      digital: json['digital'],
      releasedAt: date,
      parentSetCode: json['parent_set_code'] as String?,
    );
  }
  factory CatalogSet.fromMap(Map<String, Object?> row) => CatalogSet(
    id: row['id'] as String,
    code: row['code'] as String,
    name: row['name'] as String,
    setType: row['set_type'] as String,
    cardCount: row['card_count'] as int,
    digital: row['digital'] == 1,
    releasedAt: row['released_at'] as String?,
    parentSetCode: row['parent_set_code'] as String?,
  );
  Map<String, Object?> toMap() => {
    'id': id,
    'code': code,
    'name': name,
    'released_at': releasedAt,
    'set_type': setType,
    'card_count': cardCount,
    'digital': digital ? 1 : 0,
    'parent_set_code': parentSetCode,
  };
}

List<CatalogSet> decodeSetCatalog(String body) {
  final json = jsonDecode(body);
  if (json is! Map<String, dynamic> ||
      json['object'] != 'list' ||
      json['has_more'] != false ||
      json['data'] is! List) {
    throw const FormatException('Expected a complete Scryfall set list.');
  }
  final data = json['data'] as List;
  if (data.isEmpty || data.length > 20000) {
    throw const FormatException('Unexpected catalog size.');
  }
  final sets = data
      .map((row) => CatalogSet.fromJson(Map<String, dynamic>.from(row as Map)))
      .toList();
  if (sets.map((s) => s.id).toSet().length != sets.length ||
      sets.map((s) => s.code).toSet().length != sets.length) {
    throw const FormatException('Duplicate set identifiers.');
  }
  return sets;
}

List<CatalogSet> searchSets(List<CatalogSet> sets, String query) {
  final needle = normalizedSetName(query);
  final words = needle.split(' ').where((w) => w.isNotEmpty);
  final result = sets.where((s) {
    final text = normalizedSetName('${s.name} ${s.code}');
    return words.every(text.contains);
  }).toList();
  result.sort((a, b) {
    final exactA = a.code == needle || normalizedSetName(a.name) == needle;
    final exactB = b.code == needle || normalizedSetName(b.name) == needle;
    if (exactA != exactB) return exactA ? -1 : 1;
    final dates = (b.releasedAt ?? '').compareTo(a.releasedAt ?? '');
    return dates != 0 ? dates : a.code.compareTo(b.code);
  });
  return result;
}

class SetChoice {
  final String name, source;
  final String? id, code;
  const SetChoice({
    required this.name,
    this.source = 'legacy',
    this.id,
    this.code,
  });
  factory SetChoice.catalog(CatalogSet set) =>
      SetChoice(name: set.name, source: 'catalog', id: set.id, code: set.code);
  static const custom = SetChoice(name: '', source: 'custom');
}
