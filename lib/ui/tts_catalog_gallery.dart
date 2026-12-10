import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../data/tts_catalog_store.dart';
import '../models/tts_catalog.dart';
import 'theme.dart';

class TtsCatalogGallery extends StatefulWidget {
  final TtsCatalogStore store;
  const TtsCatalogGallery({super.key, required this.store});
  @override
  State<TtsCatalogGallery> createState() => _TtsCatalogGalleryState();
}

class _TtsCatalogGalleryState extends State<TtsCatalogGallery> {
  List<Map<String, dynamic>> cards = [];
  String query = '', set = '', classification = '', level = '';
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
    if (mounted) setState(() => cards = data);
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
  Future<void> detail(Map<String, dynamic> c) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text((c['names'] as List).join(' / '), style: displayStyle(24)),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Simulator CardID ${c['card_id']}\nIdentity: ${c['identity_status']}\nSet claims: ${(c['set_claims'] as List).join(' / ')}\nPL: ${(c['power_levels'] as List).join(' / ')}\nClassifications: ${(c['classifications'] as List).join(', ')}',
                ),
                const SizedBox(height: 12),
                const Text(
                  'Physical collector number, creator identity, edition and finish are unverified. Simulator copies are not owned physical cards. No definitive master completion is calculated.',
                ),
                for (final conflict in c['conflicts'] as List)
                  Text(
                    '$conflict',
                    style: const TextStyle(color: VaultColors.error),
                  ),
                for (final m in c['sheet_mappings'] as List)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: SelectableText(
                      'Sheet ${m['sheet_id']} • slot ${m['index']}\n${m['columns']} columns × ${m['rows']} rows\nColumn ${m['column']}, row ${m['row']} (zero-based)\n${m['status']}\n${m['face_url']}',
                    ),
                  ),
                const SizedBox(height: 12),
                const Text(
                  'Artwork is not downloaded. Grid coordinates identify a possible crop; visual verification and asset-use permission are still required.',
                ),
                Text(
                  'Source occurrences: ${c['instances']} (deduplicated)\n${(c['nicknames'] as List).join('\n')}',
                ),
                const SizedBox(height: 12),
                SelectableText(
                  const JsonEncoder.withIndent('  ').convert(c['provenance']),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final matches =
        cards.where((c) {
          final searchable = jsonEncode([
            c['names'],
            c['nicknames'],
            c['classifications'],
            c['card_id'],
            c['power_levels'],
            c['set_claims'],
          ]).toLowerCase();
          return searchable.contains(query.toLowerCase()) &&
              (set.isEmpty || (c['set_claims'] as List).contains(set)) &&
              (classification.isEmpty ||
                  (c['classifications'] as List).contains(classification)) &&
              (level.isEmpty ||
                  (c['power_levels'] as List).map((v) => '$v').contains(level));
        }).toList()..sort(
          (a, b) => (a['card_id'] as int).compareTo(b['card_id'] as int),
        );
    final pages = (matches.length / 36).ceil();
    final current = page.clamp(0, pages == 0 ? 0 : pages - 1);
    return Scaffold(
      appBar: AppBar(title: const Text('vCard simulator catalog')),
      body: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            'Local source identities only. Verified means checked against this imported file, not authenticated physical printings or a complete set. Ownership and spending remain separate.',
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton(
              onPressed: busy ? null : () => run(pick),
              child: const Text('Import local TTS JSON'),
            ),
          ),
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
                cards.expand((c) => List<String>.from(c['set_claims'] as List)),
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
          const SizedBox(height: 16),
          Text(
            '${matches.length} source identities • physical variants unverified',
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
                          onTap: () => detail(c),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const AspectRatio(
                                  aspectRatio: .716,
                                  child: ColoredBox(
                                    color: VaultColors.sidebar,
                                    child: Center(
                                      child: Icon(
                                        Icons.style_outlined,
                                        size: 48,
                                        color: VaultColors.muted,
                                      ),
                                    ),
                                  ),
                                ),
                                Text(
                                  (c['names'] as List).join(' / '),
                                  style: displayStyle(23),
                                ),
                                Text(
                                  'TTS #${c['card_id']} • PL ${(c['power_levels'] as List).join('/')}',
                                ),
                                Text((c['classifications'] as List).join(', ')),
                                Text((c['set_claims'] as List).join(' / ')),
                                Text(
                                  (c['conflicts'] as List).isEmpty
                                      ? 'Source identity checked'
                                      : 'Source conflict • review',
                                  style: TextStyle(
                                    color: (c['conflicts'] as List).isEmpty
                                        ? VaultColors.muted
                                        : VaultColors.error,
                                  ),
                                ),
                                const Text('Physical edition / finish unknown'),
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
