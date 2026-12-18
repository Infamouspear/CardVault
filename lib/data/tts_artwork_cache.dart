import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'vault_database.dart';

class ArtworkImportResult {
  final int imported, cached, missing, conflicting;
  final List<String> warnings;
  const ArtworkImportResult(
    this.imported,
    this.cached,
    this.missing,
    this.conflicting, [
    this.warnings = const [],
  ]);
  @override
  String toString() =>
      '$imported artwork thumbnails imported • $cached already cached • $missing sheets missing • $conflicting ambiguous mappings skipped';
}

/// Local files only. No image host or official website is contacted.
class TtsArtworkCache {
  final VaultDatabase vault;
  TtsArtworkCache(this.vault);
  Future<ArtworkImportResult> importDirectory(
    Directory directory,
    List<Map<String, dynamic>> cards, {
    void Function(int, int)? progress,
  }) async {
    final files = await directory
        .list(followLinks: false)
        .where(
          (e) =>
              e is File &&
              [
                '.png',
                '.jpg',
                '.jpeg',
                '.webp',
              ].contains(p.extension(e.path).toLowerCase()),
        )
        .cast<File>()
        .take(5000)
        .toList();
    final cachedRows = await vault.database.query('card_artwork_cache');
    final cached = {
      for (final r in cachedRows)
        r['id']: jsonDecode(r['data'] as String) as Map,
    };
    var totalBytes = cachedRows.fold<int>(
      0,
      (s, r) =>
          s +
          (jsonDecode(r['data'] as String)['size'] as int? ??
              base64Decode(jsonDecode(r['data'] as String)['bytes'] as String)
                  .length),
    );
    var imported = 0, existing = 0, missing = 0, conflicting = 0, done = 0;
    final decoded = <String, ui.Image>{};
    final warnings = <String>[];
    try {
      for (final card in cards) {
        final id = card['id'] as String;
        if (cached[id]?['format'] == 'jpeg' &&
            cached[id]?['quality'] == 82 &&
            jsonEncode(cached[id]?['mapping']) ==
                jsonEncode((card['sheet_mappings'] as List).firstOrNull)) {
          existing++;
          progress?.call(++done, cards.length);
          continue;
        }
        final mappings = card['sheet_mappings'] as List;
        if (mappings.length != 1) {
          conflicting++;
          progress?.call(++done, cards.length);
          continue;
        }
        final m = mappings.single as Map;
        final url = m['face_url'] as String;
        final keys = Uri.parse(url).pathSegments
            .where(
              (s) => s.length > 12 && RegExp(r'^[a-fA-F0-9]+$').hasMatch(s),
            )
            .map((s) => s.toLowerCase())
            .toList();
        final matches = keys.length < 2
            ? <File>[]
            : files
                  .where(
                    (f) => keys.every(
                      (k) => p.basename(f.path).toLowerCase().contains(k),
                    ),
                  )
                  .toList();
        if (matches.length != 1) {
          missing++;
          progress?.call(++done, cards.length);
          continue;
        }
        final file = matches.single;
        ui.Image? sheet = decoded[file.path];
        try {
          if (sheet == null) {
            if (await file.length() > 128 * 1024 * 1024) {
              throw const FormatException('Sheet exceeds 128 MB.');
            }
            final buffer = await ui.ImmutableBuffer.fromUint8List(
              await file.readAsBytes(),
            );
            final desc = await ui.ImageDescriptor.encoded(buffer);
            try {
              if (desc.width * desc.height > 100000000) {
                throw const FormatException(
                  'Sheet dimensions exceed supported size.',
                );
              }
              final scale = (384 * (m['columns'] as int) / desc.width)
                  .clamp(0.0, 1.0)
                  .clamp(
                    0.0,
                    (768 * (m['rows'] as int) / desc.height).clamp(0.0, 1.0),
                  );
              final codec = await desc.instantiateCodec(
                targetWidth: (desc.width * scale).round().clamp(1, desc.width),
                targetHeight: (desc.height * scale).round().clamp(
                  1,
                  desc.height,
                ),
              );
              try {
                sheet = (await codec.getNextFrame()).image;
              } finally {
                codec.dispose();
              }
            } finally {
              desc.dispose();
              buffer.dispose();
            }
            // Bound decoded sheet memory; a new sheet can be read again later.
            if (decoded.length >= 2) {
              decoded.values.first.dispose();
              decoded.remove(decoded.keys.first);
            }
            decoded[file.path] = sheet;
          }
          final bytes = await compute(compressThumbnail, await crop(sheet, m));
          final previousSize = cached[id] == null
              ? 0
              : base64Decode(cached[id]!['bytes'] as String).length;
          if (totalBytes - previousSize + bytes.length > 96 * 1024 * 1024) {
            warnings.add(
              'Thumbnail cache limit reached; remaining artwork was not imported.',
            );
            missing += cards.length - done;
            break;
          }
          await vault.database.insert('card_artwork_cache', {
            'id': id,
            'data': jsonEncode({
              'bytes': base64Encode(bytes),
              'size': bytes.length,
              'format': 'jpeg',
              'quality': 82,
              'sha256': sha256.convert(bytes).toString(),
              'source': 'local-tts-sheet',
              'reference': url,
              'mapping': m,
              'synced_at': DateTime.now().toUtc().toIso8601String(),
            }),
          }, conflictAlgorithm: ConflictAlgorithm.replace);
          totalBytes += bytes.length - previousSize;
          imported++;
        } catch (e) {
          missing++;
          if (warnings.length < 10) {
            warnings.add('CardID ${card['card_id']}: $e');
          }
        }
        progress?.call(++done, cards.length);
      }
    } finally {
      for (final image in decoded.values) {
        image.dispose();
      }
    }
    return ArtworkImportResult(
      imported,
      existing,
      missing,
      conflicting,
      warnings,
    );
  }

  static Future<Uint8List> crop(ui.Image sheet, Map mapping) async {
    final columns = mapping['columns'] as int,
        rows = mapping['rows'] as int,
        column = mapping['column'] as int,
        row = mapping['row'] as int;
    if (columns < 1 ||
        rows < 1 ||
        column < 0 ||
        row < 0 ||
        column >= columns ||
        row >= rows) {
      throw const FormatException('Invalid sheet cell.');
    }
    final w = sheet.width / columns, h = sheet.height / rows;
    final scale = (384 / w)
            .clamp(0.0, 1.0)
            .clamp(0.0, (768 / h).clamp(0.0, 1.0)),
        width = (w * scale).round().clamp(1, 384),
        height = (h * scale).round().clamp(1, 768);
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawImageRect(
      sheet,
      ui.Rect.fromLTWH(column * w, row * h, w, h),
      ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      ui.Paint()..filterQuality = ui.FilterQuality.high,
    );
    final picture = recorder.endRecording();
    final image = await picture.toImage(width, height);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null || data.lengthInBytes > 2 * 1024 * 1024) {
        throw const FormatException('Thumbnail exceeds supported size.');
      }
      return data.buffer.asUint8List();
    } finally {
      image.dispose();
      picture.dispose();
    }
  }
}

Uint8List compressThumbnail(Uint8List png) {
  final image = img.decodePng(png);
  if (image == null) throw const FormatException('Could not encode thumbnail.');
  return img.encodeJpg(image, quality: 82);
}
