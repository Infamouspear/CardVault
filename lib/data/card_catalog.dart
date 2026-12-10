import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../models/collection_card.dart';

class CardPage {
  final List<CollectionCard> cards;
  final Uri? next;
  final int total;
  const CardPage(this.cards, this.next, this.total);
}

abstract interface class CardCatalogProvider {
  String get game;
  Future<CardPage> search(
    String name, {
    String? setCode,
    String? number,
    Uri? next,
  });
  Future<List<CollectionCard>> checklist(String code);
}

class ManualVcardProvider implements CardCatalogProvider {
  @override
  String get game => 'vcard';
  @override
  Future<CardPage> search(
    String name, {
    String? setCode,
    String? number,
    Uri? next,
  }) async => const CardPage([], null, 0);
  @override
  Future<List<CollectionCard>> checklist(String code) async =>
      throw const FormatException(
        'No authorized verified vCard checklist is configured. Use manual entry or CSV.',
      );
}

class ScryfallCardProvider implements CardCatalogProvider {
  @override
  String get game => 'mtg';
  final HttpClient Function() clientFactory;
  ScryfallCardProvider({HttpClient Function()? clientFactory})
    : clientFactory = clientFactory ?? HttpClient.new;
  static Future<void> tail = Future.value();
  static DateTime last = DateTime.fromMillisecondsSinceEpoch(0);
  Future<Map<String, dynamic>> get(Uri uri) async {
    if (uri.scheme != 'https' ||
        uri.host != 'api.scryfall.com' ||
        uri.userInfo.isNotEmpty) {
      throw const FormatException('Invalid Scryfall endpoint.');
    }
    final previous = tail, gate = Completer<void>();
    tail = gate.future;
    await previous;
    final pause = 150 - DateTime.now().difference(last).inMilliseconds;
    if (pause > 0) await Future<void>.delayed(Duration(milliseconds: pause));
    final client = clientFactory()
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      final request = await client.getUrl(uri);
      request.followRedirects = false;
      request.headers.set(
        'User-Agent',
        'CardVault/0.2.0 (https://github.com/Infamouspear/CardVault)',
      );
      request.headers.set('Accept', 'application/json');
      final response = await request.close().timeout(
        const Duration(seconds: 30),
      );
      if (response.statusCode == 404) {
        return {
          'object': 'list',
          'data': [],
          'total_cards': 0,
          'has_more': false,
        };
      }
      if (response.statusCode == 429) {
        throw const HttpException(
          'Scryfall is rate-limiting requests. Please try again later.',
        );
      }
      if (response.statusCode != 200) {
        throw HttpException('Scryfall returned ${response.statusCode}.');
      }
      final bytes = <int>[];
      await for (final chunk in response.timeout(const Duration(seconds: 30))) {
        bytes.addAll(chunk);
        if (bytes.length > 12 * 1024 * 1024) {
          throw const FormatException('Catalog page is too large.');
        }
      }
      return jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
    } finally {
      client.close(force: true);
      last = DateTime.now();
      gate.complete();
    }
  }

  @override
  Future<CardPage> search(
    String name, {
    String? setCode,
    String? number,
    Uri? next,
  }) async {
    if (setCode != null &&
        setCode.isNotEmpty &&
        !RegExp(r'^[a-zA-Z0-9_]{1,12}$').hasMatch(setCode)) {
      throw const FormatException('Enter a valid set code.');
    }
    if (number != null && number.isNotEmpty) {
      if (setCode == null || setCode.isEmpty) {
        throw const FormatException('Collector number needs a set code.');
      }
      final json = await get(
        Uri(
          scheme: 'https',
          host: 'api.scryfall.com',
          pathSegments: ['cards', setCode, number],
        ),
      );
      final cards = json['object'] == 'card'
          ? decodeCard(json)
          : <CollectionCard>[];
      return CardPage(cards, null, cards.length);
    }
    if (next == null && name.trim().isEmpty) {
      throw const FormatException('Enter a card name or search query.');
    }
    final query = [
      name.trim(),
      if (setCode != null && setCode.isNotEmpty) 'set:$setCode',
    ].join(' ');
    final json = await get(
      next ??
          Uri.https('api.scryfall.com', '/cards/search', {
            'q': query,
            'unique': 'prints',
            'include_extras': 'true',
            'include_variations': 'true',
            'order': 'set',
          }),
    );
    if (json['object'] != 'list' ||
        json['data'] is! List ||
        json['total_cards'] is! int ||
        json['has_more'] is! bool) {
      throw const FormatException('Invalid Scryfall page.');
    }
    final cards = (json['data'] as List)
        .expand((r) => decodeCard(Map<String, dynamic>.from(r as Map)))
        .toList();
    final nextPage = json['has_more'] == true
        ? Uri.parse(json['next_page'] as String)
        : null;
    if (nextPage != null &&
        (nextPage.host != 'api.scryfall.com' ||
            nextPage.scheme != 'https' ||
            nextPage.path != '/cards/search')) {
      throw const FormatException('Invalid catalog continuation.');
    }
    return CardPage(cards, nextPage, json['total_cards'] as int);
  }

  @override
  Future<List<CollectionCard>> checklist(String code) async {
    var page = await search('lang:en', setCode: code);
    final all = <CollectionCard>[];
    final visited = <String>{};
    final total = page.total;
    var prints = 0;
    while (true) {
      final printIds = page.cards.map((c) => c.printingId).toSet();
      if (printIds.any(visited.contains) || page.total != total) {
        throw const FormatException(
          'Checklist changed while downloading. Previous cache is preserved.',
        );
      }
      visited.addAll(printIds);
      prints += printIds.length;
      all.addAll(page.cards);
      if (all.length > 30000) {
        throw const FormatException('Checklist exceeds supported set size.');
      }
      if (page.next == null) break;
      page = await search('', next: page.next);
    }
    if (prints != total || prints == 0) {
      throw const FormatException('A complete checklist was not received.');
    }
    return all;
  }

  static List<CollectionCard> decodeCard(Map<String, dynamic> j) {
    if (j['object'] != 'card' ||
        j['id'] is! String ||
        j['set_id'] is! String ||
        j['name'] is! String ||
        j['finishes'] is! List) {
      throw const FormatException('Invalid Scryfall printing.');
    }
    final id = j['id'] as String;
    if (!RegExp(r'^[0-9a-f-]{36}$').hasMatch(id)) {
      throw const FormatException('Invalid printing identifier.');
    }
    final faces = (j['card_faces'] as List?) ?? [];
    final images = <String>[], names = <String>[];
    if (j['image_uris'] is Map) {
      final u =
          ((j['image_uris'] as Map)['normal'] ??
          (j['image_uris'] as Map)['grid']);
      if (u is String) {
        images.add(u);
        names.add(j['name'] as String);
      }
    } else {
      for (final face in faces) {
        final u =
            ((face['image_uris'] as Map?)?['normal'] ??
            (face['image_uris'] as Map?)?['grid']);
        if (u is String) {
          images.add(u);
          names.add(face['name'] as String);
        }
      }
    }
    final effects = List<String>.from(j['frame_effects'] as List? ?? []);
    if (j['border_color'] == 'borderless') effects.add('borderless');
    if (j['full_art'] == true) effects.add('full art');
    final layout = j['layout'] as String? ?? '';
    final result = <CollectionCard>[];
    for (final finish in List<String>.from(j['finishes'] as List)) {
      final card = CollectionCard(
        identityId: 'mtg:oracle:${j['oracle_id'] ?? id}',
        printingId: 'mtg:scryfall:$id',
        variantId: 'mtg:scryfall:$id:$finish',
        game: 'mtg',
        setId: 'mtg:set:${j['set_id']}',
        setName: j['set_name'] as String,
        name: j['name'] as String,
        number: j['collector_number'] as String,
        edition: '',
        finish: finish,
        rarity: j['rarity'] as String,
        creator: '',
        source: 'scryfall',
        syncedAt: DateTime.now().toUtc().toIso8601String(),
        artist:
            j['artist'] as String? ??
            faces.map((f) => f['artist'] ?? '').toSet().join(' / '),
        sourceUrl: j['scryfall_uri'] as String? ?? '',
        language: j['lang'] as String,
        images: images,
        faces: names,
        treatments: effects,
        promo: j['promo'] == true,
        token: [
          'token',
          'double_faced_token',
          'emblem',
          'art_series',
        ].contains(layout),
        topper: (j['promo_types'] as List?)?.contains('boxtopper') ?? false,
        paper: (j['games'] as List).contains('paper'),
      );
      card.validate();
      result.add(card);
    }
    if (result.isEmpty) {
      throw const FormatException('Printing has no supported finishes.');
    }
    return result;
  }
}

class CardImageCache {
  Future<Uint8List?> Function(String printingId)? localLoader;
  final Map<String, Future<Uint8List?>> localImages = {};
  Future<Uint8List?> local(String id) => localImages.putIfAbsent(
    id,
    () async => localLoader == null ? null : await localLoader!(id),
  );
  final Directory directory;
  final HttpClient Function() clientFactory;
  CardImageCache(this.directory, {HttpClient Function()? clientFactory})
    : clientFactory = clientFactory ?? HttpClient.new;
  final Map<String, Future<File?>> pending = {};
  Future<void> _tail = Future.value();
  Future<File?> image(String url) => pending.putIfAbsent(url, () async {
    final previous = _tail, done = Completer<void>();
    _tail = done.future;
    await previous;
    try {
      return await fetch(url);
    } catch (_) {
      return null;
    } finally {
      pending.remove(url);
      done.complete();
    }
  });
  Future<void> trimCache(int incoming) async {
    final files = await directory
        .list()
        .where((e) => e is File && e.path.endsWith('.img'))
        .cast<File>()
        .toList();
    final dated = <({File file, FileStat stat})>[];
    var size = incoming;
    for (final file in files) {
      final stat = await file.stat();
      size += stat.size;
      dated.add((file: file, stat: stat));
    }
    dated.sort((a, b) => a.stat.modified.compareTo(b.stat.modified));
    for (final item in dated) {
      if (size <= 256 * 1024 * 1024) break;
      await item.file.delete();
      size -= item.stat.size;
    }
  }

  Future<File?> fetch(String url) async {
    final uri = Uri.parse(url);
    if (uri.scheme != 'https' ||
        uri.host != 'cards.scryfall.io' ||
        uri.userInfo.isNotEmpty) {
      return null;
    }
    final file = File(
      p.join(directory.path, '${sha256.convert(utf8.encode(url))}.img'),
    );
    if (await file.exists()) return file;
    final client = clientFactory()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      await directory.create(recursive: true);
      final request = await client.getUrl(uri);
      request.followRedirects = false;
      request.headers.set('User-Agent', 'CardVault/0.2.0');
      final response = await request.close().timeout(
        const Duration(seconds: 20),
      );
      if (response.statusCode != 200 ||
          !(response.headers.contentType?.mimeType.startsWith('image/') ??
              false)) {
        return null;
      }
      final bytes = <int>[];
      await for (final chunk in response.timeout(const Duration(seconds: 20))) {
        bytes.addAll(chunk);
        if (bytes.length > 12 * 1024 * 1024) return null;
      }
      if (bytes.isEmpty) return null;
      await trimCache(bytes.length);
      final temp = File('${file.path}.partial');
      await temp.writeAsBytes(bytes, flush: true);
      await temp.rename(file.path);
      return file;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }
}
