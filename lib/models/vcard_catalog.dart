import 'dart:convert';

import '../data/collection_csv.dart';
import 'collection_card.dart';

const vcardSetNames = [
  'Rising Stars',
  'Awakened Worlds',
  'Divine Chaos',
  'Fractured Paradox',
];
const vcardReleaseDates = [
  '2025-01-31',
  '2025-08-15',
  '2026-02-27',
  '2026-09-25',
];
const vcardCatalogTables = [
  'vcard_catalog_sets',
  'vcard_creators',
  'vcard_creator_links',
  'vcard_catalog_runs',
  'vcard_catalog_state',
  'card_user_details',
  'card_local_images',
  'vcard_simulator_cards',
  'vcard_simulator_imports',
];
String catalogText(String value) =>
    value.trim().replaceAll(RegExp(r'\s+'), ' ');
String catalogFold(String value) => catalogText(value).toLowerCase();
String canonicalVcardSet(String value) => vcardSetNames.firstWhere(
  (s) => catalogFold(s) == catalogFold(value),
  orElse: () => catalogText(value),
);
String vcardSetId(String name) =>
    stableKey('vcard:set', canonicalVcardSet(name));

class CatalogInput {
  final List<CollectionCard> cards;
  final Map<String, Map<String, dynamic>> sets, creators;
  final List<String> errors, warnings;
  final String version, reference;
  final bool snapshot;
  const CatalogInput(
    this.cards,
    this.sets,
    this.creators,
    this.errors,
    this.warnings,
    this.version,
    this.reference,
    this.snapshot,
  );

  factory CatalogInput.csv(
    String text, {
    String version = 'local',
    String reference = 'User-curated CSV',
    bool snapshot = false,
  }) {
    final parsed = parseCollectionCsv(text),
        header = parsed.first.map((s) => s.trim().toLowerCase()).toList();
    if (header.toSet().length != header.length ||
        ![
          'name',
          'set',
          'collector_number',
          'edition',
          'finish',
        ].every(header.contains)) {
      throw const FormatException(
        'Catalog CSV needs unique name,set,collector_number,edition,finish headers. Ownership quantities are imported separately.',
      );
    }
    if (header.contains('quantity')) {
      throw const FormatException(
        'Catalog imports never change quantities. Use Import CSV for ownership, or remove the quantity column.',
      );
    }
    final rows = <Map<String, dynamic>>[];
    for (var i = 1; i < parsed.length; i++) {
      if (parsed[i].length != header.length) {
        throw FormatException('Row ${i + 1} has the wrong number of fields.');
      }
      rows.add({
        for (var j = 0; j < header.length; j++) header[j]: parsed[i][j],
      });
    }
    return CatalogInput.rows(
      rows,
      version: version,
      reference: reference,
      snapshot: snapshot,
      source: 'catalog-csv',
    );
  }

  factory CatalogInput.json(String text) {
    if (text.length > 20 * 1024 * 1024) {
      throw const FormatException('Catalog exceeds 20 MB.');
    }
    final d = jsonDecode(text) as Map<String, dynamic>;
    if (d['format'] != 'cardvault-vcard-catalog' ||
        d['format_version'] != 1 ||
        d['cards'] is! List) {
      throw const FormatException('Unsupported catalog snapshot.');
    }
    return CatalogInput.rows(
      (d['cards'] as List)
          .map((r) => Map<String, dynamic>.from(r as Map))
          .toList(),
      version: d['version'] as String,
      reference: d['reference'] as String,
      snapshot: d['snapshot'] == true,
      source: 'catalog-snapshot',
      setMetadata: List<Map<String, dynamic>>.from(
        (d['sets'] as List? ?? []).map(
          (r) => Map<String, dynamic>.from(r as Map),
        ),
      ),
    );
  }

  factory CatalogInput.rows(
    List<Map<String, dynamic>> rows, {
    String version = 'local',
    String reference = 'User-curated metadata',
    bool snapshot = false,
    String source = 'catalog-manual',
    List<Map<String, dynamic>> setMetadata = const [],
  }) {
    if (rows.isEmpty ||
        rows.length > 10000 ||
        version.trim().isEmpty ||
        version.length > 200 ||
        reference.trim().isEmpty ||
        reference.length > 2000) {
      throw const FormatException(
        'Provide 1–10,000 catalog rows, a version and a source reference.',
      );
    }
    final cards = <String, CollectionCard>{},
        sets = <String, Map<String, dynamic>>{},
        creators = <String, Map<String, dynamic>>{},
        errors = <String>[],
        warnings = <String>[];
    for (var index = 0; index < rows.length; index++) {
      final row = rows[index];
      try {
        String field(String key) => catalogText('${row[key] ?? ''}');
        bool flag(String key) {
          final v = field(key).toLowerCase();
          if (v.isEmpty || v == 'false' || v == '0') return false;
          if (v == 'true' || v == '1') return true;
          throw FormatException('Invalid $key flag.');
        }

        final name = field('name'),
            set = canonicalVcardSet(field('set')),
            number = field('collector_number'),
            edition = field('edition'),
            finish = field('finish');
        if (name.isEmpty ||
            set.isEmpty ||
            !RegExp(r'^[A-Za-z0-9][A-Za-z0-9./#★☆_-]{0,63}$')
                .hasMatch(number)) {
          throw const FormatException(
            'Name, set and an exact collector number are required. Leading zeros and suffixes must be retained.',
          );
        }
        if (edition.isEmpty || finish.isEmpty) {
          throw const FormatException(
            'Edition and finish are required; use Unspecified when genuinely unknown.',
          );
        }
        if ([edition, finish].any((s) => catalogFold(s) == 'unspecified')) {
          warnings.add(
            'Row ${index + 2}: unspecified edition/finish prevents verified coverage.',
          );
        }
        final sid = vcardSetId(set),
            creator = field('creator'),
            externalCreator = field('creator_id');
        final cid = externalCreator.isEmpty
            ? ''
            : stableKey('vcard:creator', externalCreator);
        final identity = field('internal_identity_id').isNotEmpty
            ? field('internal_identity_id')
            : stableKey('vcard:catalog-card', [
                sid,
                field('card_id').isEmpty
                    ? [number, catalogFold(name), catalogFold(creator)]
                    : field('card_id'),
              ]);
        final art = field('artwork'), designation = field('designation');
        final printing = field('internal_printing_id').isNotEmpty
            ? field('internal_printing_id')
            : stableKey('vcard:catalog-print', [
                identity,
                number,
                edition,
                art,
                designation,
                field('printing_id'),
              ]);
        final variant = field('internal_variant_id').isNotEmpty
            ? field('internal_variant_id')
            : stableKey('vcard:catalog-variant', [printing, finish]);
        if (!identity.startsWith('vcard:catalog-card:') ||
            !printing.startsWith('vcard:catalog-print:') ||
            !variant.startsWith('vcard:catalog-variant:')) {
          throw const FormatException('Invalid internal catalog identifier.');
        }
        final verifiedCreator = flag('creator_verified');
        if (verifiedCreator &&
            (cid.isEmpty ||
                creator.isEmpty ||
                field('creator_reference').isEmpty)) {
          throw const FormatException(
            'Verified creator associations need an ID, name and verification reference.',
          );
        }
        if (cid.isNotEmpty) {
          final cr = {
            'external_id': externalCreator,
            'name': creator,
            'verified': verifiedCreator,
            'reference': field('creator_reference'),
          };
          if (creator.isEmpty) {
            throw const FormatException('Creator ID needs a name.');
          }
          if (creators[cid] != null &&
              jsonEncode(creators[cid]) != jsonEncode(cr)) {
            throw const FormatException('Conflicting creator ID.');
          }
          creators[cid] = cr;
        } else if (creator.isNotEmpty) {
          warnings.add(
            'Row ${index + 2}: creator name has no verified identifier; it is searchable text only.',
          );
        }
        final card = CollectionCard(
          identityId: identity,
          printingId: printing,
          variantId: variant,
          game: 'vcard',
          setId: sid,
          setName: set,
          name: name,
          number: number,
          edition: edition,
          finish: finish,
          creator: creator,
          creatorId: cid,
          creatorVerified: verifiedCreator,
          cardType: field('card_type'),
          rarity: field('classification'),
          source: source,
          syncedAt: DateTime.now().toUtc().toIso8601String(),
          sourceUrl: field('official_reference'),
          artworkReference: field('image_reference'),
          artworkLabel: art,
          designation: designation,
          treatments: [
            if (art.isNotEmpty) art,
            if (designation.isNotEmpty) designation,
          ],
          alternateArt: flag('alternate_art'),
          specialEdition: flag('special_edition'),
          promo: flag('promo'),
          topper: flag('box_topper'),
          token: flag('token'),
        );
        card.validate();
        if (cards[variant] != null) {
          if (catalogFingerprint(cards[variant]!) != catalogFingerprint(card)) {
            throw const FormatException(
              'Conflicting duplicate printing/finish.',
            );
          }
          warnings.add('Row ${index + 2}: exact duplicate ignored.');
          continue;
        }
        cards[variant] = card;
        sets.putIfAbsent(
          sid,
          () => {
            'name': set,
            'number': !vcardSetNames.contains(set)
                ? null
                : vcardSetNames.indexOf(set) + 1,
            'release_date': vcardSetNames.contains(set)
                ? vcardReleaseDates[vcardSetNames.indexOf(set)]
                : null,
            'status': 'unverified',
            'editions': <String>[],
          },
        );
        (sets[sid]!['editions'] as List).add(edition);
      } catch (e) {
        errors.add(
          'Row ${index + 2}: ${e is FormatException ? e.message : 'Invalid field type.'}',
        );
      }
    }
    for (final s in sets.values) {
      s['editions'] = (s['editions'] as List).toSet().toList();
    }
    for (final s in setMetadata) {
      final sid = vcardSetId(s['name'] as String);
      if (!sets.containsKey(sid)) continue;
      if (s['number'] != null && (s['number'] is! int || s['number'] < 1)) {
        throw const FormatException('Invalid set number.');
      }
      if (s['release_date'] != null &&
          !RegExp(r'^\d{4}-\d{2}-\d{2}$')
              .hasMatch(s['release_date'] as String)) {
        throw const FormatException('Invalid release date.');
      }
      sets[sid]!['number'] = s['number'];
      sets[sid]!['release_date'] = s['release_date'];
    }
    return CatalogInput(
      cards.values.toList(),
      sets,
      creators,
      errors.take(200).toList(),
      warnings.take(200).toList(),
      version,
      reference,
      snapshot,
    );
  }
}

String catalogFingerprint(CollectionCard c) {
  final data = c.metadata()
    ..remove('synced_at')
    ..remove('source');
  return jsonEncode([c.identityId, c.printingId, c.variantId, c.finish, data]);
}

bool conservativeCardMatch(CollectionCard a, CollectionCard b) =>
    a.game == b.game &&
    [
          a.setName,
          a.name,
          a.number,
          a.edition,
          a.finish,
          a.creator,
          ...a.treatments,
        ].map(catalogFold).join('|') ==
        [
          b.setName,
          b.name,
          b.number,
          b.edition,
          b.finish,
          b.creator,
          ...b.treatments,
        ].map(catalogFold).join('|');

class CatalogPreview {
  final CatalogInput input;
  final int revision, added, changed, unchanged;
  final List<String> errors;
  const CatalogPreview(
    this.input,
    this.revision,
    this.added,
    this.changed,
    this.unchanged,
    this.errors,
  );
  bool get canApply => errors.isEmpty && input.errors.isEmpty;
}
