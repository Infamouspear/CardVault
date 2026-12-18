import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../data/tts_catalog_store.dart';
import '../models/tts_catalog.dart';
import 'theme.dart';
import '../models/card_inspection.dart';
import '../data/collection_repository.dart';
import '../data/card_inspection_repository.dart';
import '../data/tts_artwork_cache.dart';
import 'card_inspection.dart';

class TtsCatalogGallery extends StatefulWidget {
  final TtsCatalogStore store;
  const TtsCatalogGallery({super.key, required this.store});
  @override
  State<TtsCatalogGallery> createState() => _TtsCatalogGalleryState();
}

class _TtsCatalogGalleryState extends State<TtsCatalogGallery> {
  List<Map<String, dynamic>> cards = [];
  String query = '', set = '', classification = '', level = '', ownership = '';
  List<InspectionItem> entries = [];
  late final inspection = CardInspectionRepository(
    CollectionRepository(widget.store.vault),
  );
  String artworkStatus = '';
  String? error;
  bool busy = false;
  int page = 0;
  TtsCatalog? preview;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final data = await widget.store.load();
    final views = await inspection.items(simulator: data);
    if (mounted) {
      setState(() {
        cards = data;
        entries = views;
      });
    }
  }

  Future<void> run(Future<void> Function() fn) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await fn();
      await load();
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is FormatException ? e.message : 'Could not import the simulator catalog. Existing records were retained.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> pick() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
      withData: true,
    );
    if (picked == null) return;
    final f = picked.files.single;
    if (f.size > 20 * 1024 * 1024) {
      throw const FormatException('Simulator file exceeds 20 MB.');
    }
    final result = TtsCatalog.parse(
      utf8
          .decode(f.bytes ?? await File(f.path!).readAsBytes())
          .replaceFirst('\uFEFF', ''),
    );
    if (mounted) setState(() => preview = result);
  }

  Widget filter(
    String label,
    String value,
    Iterable<String> values,
    void Function(String) change,
  ) => SizedBox(
    width: 220,
    child: DropdownButtonFormField<String>(
      key: ValueKey('$label$value'),
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [
        const DropdownMenuItem(value: '', child: Text('All')),
        ...(values.toSet().toList()..sort()).map(
          (v) => DropdownMenuItem(
            value: v,
            child: Text(v, overflow: TextOverflow.ellipsis),
          ),
        ),
      ],
      onChanged: (v) => setState(() {
        change(v!);
        page = 0;
      }),
    ),
  );
  Future<void> detail(
    InspectionItem item,
    List<InspectionItem> filtered,
  ) async {
    await showDialog<bool>(
      context: context,
      builder: (_) => CardInspection(
        items: filtered,
        initialIndex: filtered.indexOf(item),
        repository: inspection,
      ),
    );
    await load();
  }

  Future<void> artwork() async {
    final home = Platform.environment['USERPROFILE'];
    final candidate = home == null
        ? null
        : '$home/Documents/My Games/Tabletop Simulator/Mods/Images';
    final folder = await FilePicker.platform.getDirectoryPath(
      dialogTitle: 'Choose permitted local TTS image sheets',
      initialDirectory: candidate != null && await Directory(candidate).exists()
          ? candidate
          : null,
    );
    if (folder == null) return;
    final result = await TtsArtworkCache(widget.store.vault).importDirectory(
      Directory(folder),
      cards,
      progress: (done, total) {
        if (mounted && done % 10 == 0) {
          setState(
            () => artworkStatus = 'Caching local artwork: $done / $total',
          );
        }
      },
    );
    inspection.clearImages();
    if (mounted) setState(() => artworkStatus = result.toString());
  }

  Future<void> importDetails() async {
    final pick = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
      withData: true,
    );
    if (pick == null) return;
    final f = pick.files.single;
    if (f.size > 5 * 1024 * 1024) {
      throw const FormatException('Metadata file exceeds 5 MB.');
    }
    final d = jsonDecode(
      utf8.decode(f.bytes ?? await File(f.path!).readAsBytes()),
    );
    if (d is! Map ||
        d['format'] != 'cardvault-vcard-details' ||
        d['version'] != 1 ||
        d['records'] is! List) {
      throw const FormatException(
        'Use a cardvault-vcard-details version 1 export.',
      );
    }
    final rows = List<Map<String, dynamic>>.from(
      (d['records'] as List).map((r) => Map<String, dynamic>.from(r as Map)),
    );
    if (!mounted) return;
    final apply = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Import verified card details?'),
        content: Text(
          '${rows.length} detail records will be checked against this catalog. Source references are required for verified metadata. Existing verified details cannot be replaced with unverified data. Ownership is preserved.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Validate and import'),
          ),
        ],
      ),
    );
    if (apply == true) {
      await inspection.importMetadata(rows, entries.map((e) => e.id).toSet());
    }
  }

  @override
  Widget build(BuildContext context) {
    final matches = entries.where((c) {
      final text =
          '${c.name} ${c.setName} ${c.classification} ${c.pl} ${c.simulator?['card_id']}'
              .toLowerCase();
      return text.contains(query.toLowerCase()) &&
          (set.isEmpty || c.setName == set) &&
          (classification.isEmpty ||
              c.classification.contains(classification)) &&
          (level.isEmpty || c.pl.split('/').contains(level)) &&
          (ownership.isEmpty ||
              ownership == 'Owned' && c.quantity > 0 ||
              ownership == 'Missing' && c.quantity == 0 ||
              ownership == 'Duplicate' &&
                  c.variants.any((v) => v.quantity > 1));
    }).toList()..sort((a, b) => a.name.compareTo(b.name));
    final pages = (matches.length / 36).ceil();
    final current = page.clamp(0, pages == 0 ? 0 : pages - 1);
    return Scaffold(
      appBar: AppBar(title: const Text('vCard simulator catalog')),
      body: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            'Search your local catalog, inspect artwork, and record exact physical versions. Simulator metadata does not establish edition or finish availability. Ownership stays independent of booster totals and spending.',
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton(
              onPressed: busy ? null : () => run(pick),
              child: const Text('Import local TTS JSON'),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              OutlinedButton(
                onPressed: busy ? null : () => run(artwork),
                child: const Text('Cache local artwork'),
              ),
              OutlinedButton(
                onPressed: busy ? null : () => run(importDetails),
                child: const Text('Import authorized card details'),
              ),
            ],
          ),
          if (artworkStatus.isNotEmpty) Text(artworkStatus),
          if (busy) const LinearProgressIndicator(),
          if (error != null)
            Text(error!, style: const TextStyle(color: VaultColors.error)),
          if (preview case final p?)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${p.instances} instances → ${p.cards.length} unique simulator identities\n${p.warnings.length} source conflicts to review. No ownership will be added.',
                    ),
                    for (final w in p.warnings.take(30)) Text(w),
                    FilledButton(
                      onPressed: busy
                          ? null
                          : () => run(() async {
                              await widget.store.apply(p);
                              if (mounted) setState(() => preview = null);
                            }),
                      child: const Text('Apply local simulator catalog'),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 16),
          TextField(
            decoration: const InputDecoration(
              labelText: 'Search simulator name, CardID, PL or classification',
              prefixIcon: Icon(Icons.search),
            ),
            onChanged: (v) => setState(() {
              query = v;
              page = 0;
            }),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              filter(
                'Set claim',
                set,
                entries.map((c) => c.setName),
                (v) => set = v,
              ),
              filter(
                'Classification',
                classification,
                cards.expand(
                  (c) => List<String>.from(c['classifications'] as List),
                ),
                (v) => classification = v,
              ),
              filter(
                'PL',
                level,
                cards.expand(
                  (c) => (c['power_levels'] as List).map((v) => '$v'),
                ),
                (v) => level = v,
              ),
            ],
          ),
          filter('Ownership', ownership, [
            'Owned',
            'Missing',
            'Duplicate',
          ], (v) => ownership = v),
          const SizedBox(height: 16),
          Text(
            '${matches.length} source identities / artwork entries • physical checklist remains provisional unless verified',
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, box) {
              final columns = (box.maxWidth / 220).floor().clamp(1, 6);
              final width = (box.maxWidth - (columns - 1) * 12) / columns;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final c in matches.skip(current * 36).take(36))
                    SizedBox(
                      width: width,
                      child: Card(
                        child: InkWell(
                          onTap: () => detail(c, matches),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                InspectionArtwork(
                                  item: c,
                                  repository: inspection,
                                  missing: c.quantity == 0,
                                ),
                                Text(c.name, style: displayStyle(23)),
                                Text(c.setName),
                                Text(
                                  '${c.classification} • PL ${c.pl.isEmpty ? 'not verified' : c.pl}',
                                ),
                                Text('${c.quantity} copies owned'),
                                Text(
                                  c.complete
                                      ? '${c.verifiedOwned} / ${c.verifiedIds.length} variants owned'
                                      : 'Physical availability unverified',
                                  style: const TextStyle(
                                    color: VaultColors.muted,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
          if (pages > 1)
            Wrap(
              spacing: 16,
              children: [
                TextButton(
                  onPressed: current == 0
                      ? null
                      : () => setState(() => page = current - 1),
                  child: const Text('Previous'),
                ),
                Text('${current + 1} / $pages'),
                TextButton(
                  onPressed: current + 1 >= pages
                      ? null
                      : () => setState(() => page = current + 1),
                  child: const Text('Next'),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
