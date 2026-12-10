import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../data/vcard_catalog_store.dart';
import '../models/vcard_catalog.dart';
import 'theme.dart';

/// Local-only catalog workflow. No official endpoints or image URLs are fetched.
class VcardCatalogManager extends StatefulWidget {
  final VcardCatalogStore store;
  const VcardCatalogManager({super.key, required this.store});
  @override
  State<VcardCatalogManager> createState() => _VcardCatalogManagerState();
}

class _VcardCatalogManagerState extends State<VcardCatalogManager> {
  List<Map<String, dynamic>> sets = [], logs = [];
  CatalogPreview? preview;
  String? message;
  bool busy = false;
  final version = TextEditingController(text: 'local-1');
  final reference = TextEditingController(text: 'User-curated catalog');
  bool snapshot = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  @override
  void dispose() {
    version.dispose();
    reference.dispose();
    super.dispose();
  }

  Future<void> load() async {
    final data = await widget.store.sets();
    final history = await widget.store.vault.database.query(
      'vcard_catalog_runs',
      orderBy: 'id DESC',
      limit: 10,
    );
    if (mounted) {
      setState(() {
        sets = data;
        logs = history
            .map((r) => jsonDecode(r['data'] as String) as Map<String, dynamic>)
            .toList();
      });
    }
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = null;
    });
    try {
      await action();
      await load();
    } catch (e) {
      final text = e is FormatException
          ? e.message
          : 'Action failed. Saved catalog and ownership were retained.';
      await widget.store.recordFailure(reference.text, text);
      if (mounted) setState(() => message = text);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> importFile() async {
    final pick = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['csv', 'json'],
      withData: true,
    );
    if (pick == null) return;
    final f = pick.files.single;
    if (f.size > 20 * 1024 * 1024) {
      throw const FormatException('Catalog exceeds 20 MB.');
    }
    final text = utf8.decode(f.bytes ?? await File(f.path!).readAsBytes());
    final input = f.name.toLowerCase().endsWith('.json')
        ? CatalogInput.json(text)
        : CatalogInput.csv(
            text,
            version: version.text,
            reference: reference.text,
            snapshot: snapshot,
          );
    final result = await widget.store.preview(input);
    if (mounted) setState(() => preview = result);
  }

  Future<void> manual() async {
    final fields = {
      for (final k in [
        'name',
        'set',
        'collector_number',
        'edition',
        'finish',
        'creator',
        'creator_id',
        'creator_reference',
        'card_type',
        'classification',
        'artwork',
        'designation',
      ])
        k: TextEditingController(),
    };
    fields['set']!.text = vcardSetNames.first;
    final flags = {
      for (final k in [
        'alternate_art',
        'special_edition',
        'promo',
        'box_topper',
        'token',
        'creator_verified',
      ])
        k: false,
    };
    final row = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          title: const Text('Manual catalog variant'),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Catalog metadata only. Add owned quantities from the gallery. Use exact editions and finishes; use Unspecified if unknown.',
                  ),
                  for (final e in fields.entries)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: TextField(
                        key: ValueKey('catalog-${e.key}'),
                        controller: e.value,
                        decoration: InputDecoration(
                          labelText: e.key.replaceAll('_', ' '),
                        ),
                      ),
                    ),
                  for (final e in flags.entries)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(e.key.replaceAll('_', ' ')),
                      value: e.value,
                      onChanged: (v) => update(() => flags[e.key] = v!),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, {
                for (final e in fields.entries) e.key: e.value.text,
                ...flags,
              }),
              child: const Text('Preview'),
            ),
          ],
        ),
      ),
    );
    // Dialog route disposal can be deferred by Flutter; controllers belong to that route.
    if (row == null) return;
    final result = await widget.store.preview(
      CatalogInput.rows(
        [row],
        version: version.text,
        reference: reference.text,
      ),
    );
    if (mounted) setState(() => preview = result);
  }

  Future<void> export() async {
    final bytes = utf8.encode(await widget.store.exportSnapshot());
    final target = await FilePicker.platform.saveFile(
      dialogTitle: 'Export catalog metadata',
      fileName: 'cardvault-vcard-catalog.json',
      type: FileType.custom,
      allowedExtensions: ['json'],
      bytes: bytes,
    );
    if (target == null) return;
    if (Platform.isWindows) await File(target).writeAsBytes(bytes, flush: true);
    if (mounted) {
      setState(
        () => message =
            'Catalog exported without ownership, notes or private images.',
      );
    }
  }

  Future<void> verify(Map<String, dynamic> set) async {
    final base = TextEditingController(),
        variants = TextEditingController(),
        source = TextEditingController();
    final result = await showDialog<List<String>>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Review ${set['name']}'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Only verify after comparing the entire snapshot against an authorized source. Matching counts alone does not prove completeness. This records your review, not official certification.',
                ),
                TextField(
                  controller: base,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Expected identities per edition',
                  ),
                ),
                TextField(
                  controller: variants,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Expected printing / finish variants',
                  ),
                ),
                TextField(
                  controller: source,
                  decoration: const InputDecoration(
                    labelText: 'Verification source / reference',
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(ctx, [base.text, variants.text, source.text]),
            child: const Text('Confirm reviewed coverage'),
          ),
        ],
      ),
    );
    if (result != null) {
      await widget.store.verifyCoverage(
        set['id'] as String,
        int.tryParse(result[0]) ?? -1,
        int.tryParse(result[1]) ?? -1,
        result[2],
      );
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('vCard local catalog')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text(
          'Official automated extraction and artwork downloads are disabled pending express permission. Import only data you are authorized to use. Catalog imports never add owned copies.',
        ),
        const SizedBox(height: 16),
        TextField(
          controller: version,
          decoration: const InputDecoration(
            labelText: 'Catalog version (CSV / manual)',
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: reference,
          decoration: const InputDecoration(
            labelText: 'Source / provenance reference',
          ),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('CSV is a full set snapshot'),
          subtitle: const Text(
            'Off: incremental additions. On: replace checklist membership for included sets; retain all owned records.',
          ),
          value: snapshot,
          onChanged: busy ? null : (v) => setState(() => snapshot = v),
        ),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            FilledButton(
              onPressed: busy ? null : () => run(importFile),
              child: const Text('Preview CSV / JSON'),
            ),
            OutlinedButton(
              onPressed: busy ? null : () => run(manual),
              child: const Text('Add catalog variant'),
            ),
            OutlinedButton(
              onPressed: busy ? null : () => run(export),
              child: const Text('Export catalog snapshot'),
            ),
          ],
        ),
        if (busy) const LinearProgressIndicator(),
        if (message != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(message!),
          ),
        if (preview case final p?)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Import preview', style: displayStyle(24)),
                  Text(
                    '${p.added} new • ${p.changed} changed • ${p.unchanged} unchanged\nVersion: ${p.input.version}\nSource: ${p.input.reference}',
                  ),
                  for (final e in p.errors.take(30))
                    Text(e, style: const TextStyle(color: VaultColors.error)),
                  for (final w in p.input.warnings.take(30)) Text(w),
                  ExpansionTile(
                    title: Text('Review ${p.input.cards.length} variants'),
                    children: [
                      for (final c in p.input.cards.take(200))
                        ListTile(
                          title: Text('${c.name} #${c.number}'),
                          subtitle: Text(
                            '${c.setName} • ${c.edition} • ${c.finish}\n${c.treatments.join(', ')} • ${c.rarity} • ${c.creator}',
                          ),
                        ),
                      if (p.input.cards.length > 200)
                        const Text(
                          'Showing first 200 variants. Review the full source file for larger imports.',
                        ),
                    ],
                  ),
                  FilledButton(
                    onPressed: busy || !p.canApply
                        ? null
                        : () => run(() async {
                            await widget.store.apply(p);
                            if (mounted) {
                              setState(() {
                                preview = null;
                                message =
                                    'Catalog applied. Ownership was preserved.';
                              });
                            }
                          }),
                    child: const Text('Apply catalog changes'),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 24),
        Text('Set coverage', style: displayStyle(26)),
        for (final s in sets)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${s['name']} • ${s['status']}'),
                  Text(
                    'Release: ${s['release_date'] ?? 'unknown'}\nEditions: ${(s['editions'] as List? ?? []).join(', ')}\nLast import: ${s['synced_at'] ?? 'never'}',
                  ),
                  TextButton(
                    onPressed: busy ? null : () => run(() => verify(s)),
                    child: const Text('Review checklist coverage'),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 20),
        Text('Recent import results', style: displayStyle(24)),
        for (final log in logs)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(const JsonEncoder.withIndent('  ').convert(log)),
          ),
      ],
    ),
  );
}
