import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';

import '../models/collection_card.dart';
import '../data/collection_repository.dart';
import '../data/collection_csv.dart';
import '../data/card_catalog.dart';
import '../data/vcard_catalog_store.dart';
import '../models/vcard_catalog.dart';
import 'vcard_catalog_manager.dart';
import 'card_inspection.dart';
import '../models/card_inspection.dart';
import '../data/card_inspection_repository.dart';
import 'tts_catalog_gallery.dart';
import '../data/tts_catalog_store.dart';
import 'components.dart';
import 'theme.dart';
import 'tracker_components.dart';

class CollectionGallery extends StatefulWidget {
  final String game;
  final bool active;
  final Object? revision;
  final CollectionRepository repository;
  final VoidCallback? onChanged;
  final CardCatalogProvider? provider;
  final CardImageCache? imageCache;
  const CollectionGallery({
    super.key,
    required this.game,
    this.active = true,
    this.revision,
    required this.repository,
    this.provider,
    this.imageCache,
    this.onChanged,
  });
  @override
  State<CollectionGallery> createState() => _CollectionGalleryState();
}

class _CollectionGalleryState extends State<CollectionGallery> {
  List<CollectionCard> cards = [];
  late final inspection = CardInspectionRepository(widget.repository);
  List<List<CollectionCard>> visibleGroups = [];
  List<Map<String, Object?>> checklists = [], openings = [];
  late final CardCatalogProvider provider =
      widget.provider ??
      (widget.game == 'mtg' ? ScryfallCardProvider() : ManualVcardProvider());
  late final CardImageCache images =
      widget.imageCache ??
      CardImageCache(
        Directory(
          p.join(
            p.dirname(widget.repository.vault.database.path),
            'card-images',
          ),
        ),
      );
  String set = '',
      edition = '',
      ownership = 'All',
      view = 'Base Set',
      query = '';
  String classification = '', finishFilter = '', creatorFilter = '';
  bool busy = false, loading = true;
  String? error;
  int page = 0;
  @override
  void initState() {
    super.initState();
    images.localLoader = (id) async {
      final card = cards.where((c) => c.printingId == id).firstOrNull;
      if (card != null) {
        final bytes = await inspection.image(artworkGroup(card));
        if (bytes != null) return bytes;
      }
      return localCardImage(widget.repository.vault.database, id);
    };
    if (widget.active) reload();
  }

  @override
  void didUpdateWidget(covariant CollectionGallery oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active &&
        (!oldWidget.active || oldWidget.revision != widget.revision)) {
      reload();
    }
  }

  Future<void> reload() async {
    try {
      final data = await widget.repository.load(widget.game),
          lists = await widget.repository.checklists(widget.game),
          links = await widget.repository.openings(widget.game);
      if (mounted) {
        setState(() {
          cards = data;
          checklists = lists;
          openings = links;
          images.localImages.clear();
          inspection.clearImages();
          if (set.isNotEmpty &&
              !data.any((c) => c.setId == set) &&
              !vcardSetNames.any((s) => vcardSetId(s) == set)) {
            set = '';
          }
          if (!data.any((c) => c.edition == edition)) edition = '';
          if (!data.any((c) => c.rarity == classification)) classification = '';
          if (!data.any((c) => c.finish == finishFilter)) finishFilter = '';
          if (!data.any((c) => c.creatorId == creatorFilter)) {
            creatorFilter = '';
          }
          loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          loading = false;
          error = 'Could not load the local collection. Your saved data has not been reset.';
        });
      }
    }
  }

  Future<void> run(Future<void> Function() operation) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await operation();
      await reload();
      widget.onChanged?.call();
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is FormatException
              ? e.message
              : e is HttpException
              ? e.message
              : 'Could not complete this action. Saved ownership was retained.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> csv() async {
    final pick = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['csv'],
      withData: true,
    );
    if (pick == null) return;
    final file = pick.files.single;
    if (file.size > 10 * 1024 * 1024) {
      throw const FormatException('CSV exceeds 10 MB.');
    }
    final bytes = file.bytes ?? await File(file.path!).readAsBytes();
    final rows = decodeCollectionCsv(utf8.decode(bytes), widget.game);
    if (!mounted) return;
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Import manual collection?'),
        content: Text(
          '${rows.length} rows will be imported as unverified CSV metadata. Reimporting identical row identities updates their quantities instead of adding duplicates. No checklist will be marked complete.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Import'),
          ),
        ],
      ),
    );
    if (yes == true) await widget.repository.importCsv(rows);
  }

  Future<void> refreshChecklist() async {
    final code = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cache MTG set checklist'),
        content: TextField(
          controller: code,
          decoration: const InputDecoration(
            labelText: 'Set code, for example lea',
            helperText: 'Downloads metadata for every English printing and finish. Artwork is cached as you browse.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, code.text.trim()),
            child: const Text('Refresh'),
          ),
        ],
      ),
    );
    if (value == null || value.isEmpty) return;
    final rows = await provider.checklist(value);
    final setIds = rows.map((c) => c.setId).toSet();
    if (setIds.length != 1) {
      throw const FormatException('Checklist contains conflicting sets.');
    }
    await widget.repository.cache(
      rows,
      checklist: {
        'game': widget.game,
        'set_id': setIds.single,
        'set_name': rows.first.setName,
        'source': 'scryfall',
        'verified': true,
        'scope': 'English Scryfall printings; paper eligibility applied in this view',
        'synced_at': DateTime.now().toUtc().toIso8601String(),
        'variants': rows.map((c) => c.variantId).toList(),
      },
    );
    if (mounted) setState(() => set = setIds.single);
  }

  Future<void> manual() async {
    await showDialog<void>(
      context: context,
      builder: (_) => ManualCollectionDialog(
        game: widget.game,
        repository: widget.repository,
        openings: openings,
      ),
    );
    await reload();
    widget.onChanged?.call();
  }

  Future<void> search() async {
    await showDialog<void>(
      context: context,
      builder: (_) => CardSearchDialog(
        provider: provider,
        repository: widget.repository,
        onSelect: (card) async {
          final current = (await widget.repository.load(widget.game))
              .firstWhere((c) => c.variantId == card.variantId);
          if (mounted) await detail(current, adding: true);
        },
      ),
    );
    await reload();
    widget.onChanged?.call();
  }

  Future<void> detail(CollectionCard card, {bool adding = false}) async {
    final all = await widget.repository.load(widget.game);
    if (!mounted) return;
    if (widget.game == 'vcard') {
      final items = await inspection.items(cards: all);
      final ids = visibleGroups.map((g) => artworkGroup(g.first)).toList();
      final filtered = ids
          .map((id) => items.where((i) => i.id == id).firstOrNull)
          .whereType<InspectionItem>()
          .toList();
      final selected = artworkGroup(card);
      final index = filtered.indexWhere((i) => i.id == selected);
      if (index >= 0 && mounted) {
        await showDialog<bool>(
          context: context,
          builder: (_) => CardInspection(
            items: filtered,
            initialIndex: index,
            repository: inspection,
          ),
        );
      }
      await reload();
      widget.onChanged?.call();
      return;
    }
    final variants = all.where((c) => c.identityId == card.identityId).toList();
    if (!variants.any((c) => c.variantId == card.variantId)) variants.add(card);
    await showDialog<void>(
      context: context,
      builder: (_) => CollectionDetail(
        card: card,
        variants: variants,
        images: images,
        openings: openings,
        repository: widget.repository,
        adding: adding,
      ),
    );
    await reload();
    widget.onChanged?.call();
  }

  Widget select(
    String label,
    String value,
    Iterable<String> options,
    ValueChanged<String> change, {
    String? all,
  }) => SizedBox(
    width: 210,
    child: DropdownButtonFormField<String>(
      key: ValueKey('$label$value'),
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(labelText: label),
      items: [
        if (all != null) DropdownMenuItem(value: '', child: Text(all)),
        ...options.toSet().map(
          (s) => DropdownMenuItem(
            value: s,
            child: Text(s, overflow: TextOverflow.ellipsis),
          ),
        ),
      ],
      onChanged: busy
          ? null
          : (v) => setState(() {
              change(v!);
              page = 0;
            }),
    ),
  );
  @override
  Widget build(BuildContext context) {
    final setNames = {
      if (widget.game == 'vcard')
        for (final s in vcardSetNames) vcardSetId(s): s,
      for (final c in cards) c.setId: c.setName,
    };
    final lists = checklists.where((r) => r['set_id'] == set).toList();
    final checklist = lists.isEmpty
        ? null
        : jsonDecode(lists.single['data'] as String) as Map;
    final members = checklist == null
        ? null
        : (checklist['variants'] as List).toSet();
    final setScoped = cards
        .where((c) => set.isEmpty || c.setId == set)
        .toList();
    final scoped = setScoped
        .where((c) => edition.isEmpty || c.edition == edition)
        .toList();
    final completionCards = scoped
        .where((c) => members?.contains(c.variantId) ?? false)
        .toList();
    final verified = checklist?['verified'] == true;
    final rules = CompletionRules.fromJson(checklist?['rules'] as Map? ?? {});
    final completion = Completion.calculate(completionCards, rules);
    final groups = <String, List<CollectionCard>>{};
    for (final c in scoped) {
      if (classification.isNotEmpty && c.rarity != classification ||
          finishFilter.isNotEmpty && c.finish != finishFilter ||
          creatorFilter.isNotEmpty &&
              (!c.creatorVerified || c.creatorId != creatorFilter)) {
        continue;
      }
      final key = widget.game == 'vcard'
          ? artworkGroup(c)
          : view == 'Base Set'
          ? '${c.identityId}|${c.edition}'
          : c.variantId;
      groups.putIfAbsent(key, () => []).add(c);
    }
    final tiles = groups.values.where((group) {
      final qty = group.fold<int>(0, (s, c) => s + c.quantity);
      if (!group.any(
        (c) =>
            '${c.name} ${c.creator} ${c.number} ${c.rarity} ${c.edition} ${c.finish} ${c.treatments.join(' ')}'
                .toLowerCase()
                .contains(query.toLowerCase()),
      )) {
        return false;
      }
      return ownership == 'All' ||
          ownership == 'Owned' && qty > 0 ||
          ownership == 'Missing' && qty == 0 ||
          ownership == 'Duplicate' && group.any((c) => c.quantity > 1);
    }).toList();
    tiles.sort(
      (a, b) => compareCollectorNumbers(a.first.number, b.first.number),
    );
    visibleGroups = tiles;
    final pageCount = (tiles.length / 36).ceil();
    final currentPage = page.clamp(0, pageCount == 0 ? 0 : pageCount - 1);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            if (widget.game == 'mtg')
              FilledButton.icon(
                onPressed: busy ? null : search,
                icon: const Icon(Icons.search),
                label: const Text('Add Card • Scryfall search'),
              ),
            OutlinedButton.icon(
              onPressed: busy ? null : manual,
              icon: const Icon(Icons.add),
              label: const Text('Add manual card'),
            ),
            OutlinedButton(
              onPressed: busy ? null : () => run(csv),
              child: const Text('Import CSV'),
            ),
            if (widget.game == 'vcard')
              FilledButton(
                onPressed: busy
                    ? null
                    : () => run(() async {
                        await Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => TtsCatalogGallery(
                              store: TtsCatalogStore(widget.repository.vault),
                            ),
                          ),
                        );
                      }),
                child: const Text('Search cards / Add from catalog'),
              ),
            if (widget.game == 'vcard')
              OutlinedButton(
                onPressed: busy
                    ? null
                    : () => run(() async {
                        await Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => VcardCatalogManager(
                              store: VcardCatalogStore(widget.repository.vault),
                            ),
                          ),
                        );
                      }),
                child: const Text('Manage catalog'),
              ),
            if (widget.game == 'mtg')
              OutlinedButton(
                onPressed: busy ? null : () => run(refreshChecklist),
                child: const Text('Refresh set checklist'),
              ),
          ],
        ),
        const SizedBox(height: 16),
        const Text(
          'Ownership is independent of booster counts and spending. Catalog refresh never removes owned cards.',
        ),
        if (widget.game == 'vcard')
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              'vCard: local catalog and manual records. Official scraping is disabled pending permission. Coverage is unverified until reviewed against an authorized complete source.',
            ),
          ),
        const SizedBox(height: 20),
        TextField(
          decoration: const InputDecoration(
            labelText: 'Search collection by name, creator or collector number',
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
            SizedBox(
              width: 270,
              child: DropdownButtonFormField<String>(
                key: ValueKey('set$set${setNames.length}'),
                initialValue: set,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Collection set'),
                items: [
                  const DropdownMenuItem(
                    value: '',
                    child: Text('All cached / owned sets'),
                  ),
                  ...setNames.entries.map(
                    (s) => DropdownMenuItem(
                      value: s.key,
                      child: Text(s.value, overflow: TextOverflow.ellipsis),
                    ),
                  ),
                ],
                onChanged: (v) => setState(() {
                  set = v!;
                  edition = '';
                  page = 0;
                }),
              ),
            ),
            select(
              'Edition',
              edition,
              setScoped.map((c) => c.edition).where((s) => s.isNotEmpty),
              (v) => edition = v,
              all: 'All editions',
            ),
            select('Ownership', ownership, [
              'All',
              'Owned',
              'Missing',
              'Duplicate',
            ], (v) => ownership = v),
            if (widget.game == 'mtg')
              select('View', view, [
                'Base Set',
                'All Variants',
              ], (v) => view = v),
            if (widget.game == 'vcard') ...[
              select(
                'Classification',
                classification,
                cards.map((c) => c.rarity).where((s) => s.isNotEmpty),
                (v) => classification = v,
                all: 'All classifications',
              ),
              select(
                'Finish',
                finishFilter,
                cards.map((c) => c.finish).where((s) => s.isNotEmpty),
                (v) => finishFilter = v,
                all: 'All finishes',
              ),
              SizedBox(
                width: 240,
                child: DropdownButtonFormField<String>(
                  key: ValueKey('creator$creatorFilter'),
                  initialValue: creatorFilter,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Verified creator',
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: '',
                      child: Text('All creators'),
                    ),
                    ...{
                      for (final c in cards.where((c) => c.creatorVerified))
                        c.creatorId: c.creator,
                    }.entries.map(
                      (e) => DropdownMenuItem(
                        value: e.key,
                        child: Text(e.value, overflow: TextOverflow.ellipsis),
                      ),
                    ),
                  ],
                  onChanged: (v) => setState(() {
                    creatorFilter = v!;
                    page = 0;
                  }),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 20),
        VaultPanel(
          title: 'Set completion',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (set.isEmpty)
                const Text('Select a cached set to see checklist coverage.')
              else if (!verified)
                const Text(
                  'Completion unavailable • catalog is incomplete or unverified. No percentage is inferred.',
                )
              else ...[
                Text(
                  '${checklist!['scope']}\n${widget.game == 'vcard' ? 'User-reviewed coverage: ${checklist['verification_reference']}' : 'Verified snapshot'}\nCached: ${checklist['synced_at']}',
                ),
                Text(
                  completion.bases == 0
                      ? 'No eligible cards under these inclusion rules.'
                      : 'Base identities: ${completion.ownedBases}/${completion.bases} • ${(100 * completion.ownedBases / completion.bases).toStringAsFixed(1)}%',
                ),
                Text(
                  completion.variants == 0
                      ? 'Master completion unavailable.'
                      : 'Master printing/finish variants: ${completion.ownedVariants}/${completion.variants} • ${(100 * completion.ownedVariants / completion.variants).toStringAsFixed(1)}%',
                ),
                Text(
                  widget.game == 'vcard'
                      ? 'Base counts each eligible identity once across editions. Text and ownership filters do not change completion.'
                      : 'Base counts one identity per edition, using any eligible printing. Filters for text/ownership do not change completion denominators.',
                ),
              ],
              Wrap(
                spacing: 12,
                children: [
                  for (final item in [
                    'Promos',
                    'Tokens / inserts',
                    'Box toppers',
                    'Special treatments',
                    if (widget.game == 'vcard') ...[
                      'Alternate art',
                      'Holo / foil',
                      'Special editions',
                    ],
                  ])
                    FilterChip(
                      label: Text(item),
                      selected: switch (item) {
                        'Promos' => rules.promos,
                        'Tokens / inserts' => rules.tokens,
                        'Box toppers' => rules.toppers,
                        'Alternate art' => rules.alternateArt,
                        'Holo / foil' => rules.holos,
                        'Special editions' => rules.specialEditions,
                        _ => rules.special,
                      },
                      onSelected: busy || checklist == null
                          ? null
                          : (v) => run(
                              () => widget.repository.saveRules(
                                widget.game,
                                set,
                                CompletionRules(
                                  alternateArt: item == 'Alternate art'
                                      ? v
                                      : rules.alternateArt,
                                  holos: item == 'Holo / foil'
                                      ? v
                                      : rules.holos,
                                  specialEditions: item == 'Special editions'
                                      ? v
                                      : rules.specialEditions,
                                  promos: item == 'Promos' ? v : rules.promos,
                                  tokens: item == 'Tokens / inserts'
                                      ? v
                                      : rules.tokens,
                                  toppers: item == 'Box toppers'
                                      ? v
                                      : rules.toppers,
                                  special: item == 'Special treatments'
                                      ? v
                                      : rules.special,
                                ),
                              ),
                            ),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        if (loading && widget.active) const LinearProgressIndicator(),
        if (busy) const LinearProgressIndicator(),
        if (error != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              error!,
              style: const TextStyle(color: VaultColors.error),
            ),
          ),
        Text(
          '${tiles.length} ${view == 'Base Set' ? 'base identities' : 'printing / finish variants'} • ${scoped.fold<int>(0, (s, c) => s + c.quantity)} owned copies',
        ),
        const SizedBox(height: 16),
        if (!loading && tiles.isEmpty)
          const VaultEmpty(
            title: 'Your collection starts here',
            message: 'Search an MTG printing, add a manual card, or import a CSV. Missing cards require cached metadata.',
          ),
        LayoutBuilder(
          builder: (context, box) {
            final columns = (box.maxWidth / 220).floor().clamp(1, 6);
            final width = (box.maxWidth - (columns - 1) * 16) / columns;
            return Wrap(
              spacing: 16,
              runSpacing: 16,
              children: tiles.skip(currentPage * 36).take(36).map((group) {
                final q = group.fold<int>(0, (s, c) => s + c.quantity);
                final c = group.firstWhere(
                  (c) => c.quantity > 0,
                  orElse: () => group.first,
                );
                return SizedBox(
                  width: width,
                  child: Material(
                    color: VaultColors.surface,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(
                        color: q > 0 ? VaultColors.gold : VaultColors.border,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => detail(c),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            CardArtwork(
                              card: c,
                              cache: images,
                              missing: q == 0,
                            ),
                            const SizedBox(height: 10),
                            Text(
                              c.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: displayStyle(23),
                            ),
                            Text(
                              c.setName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              '#${c.number} • ${c.edition.isEmpty ? 'Edition unspecified' : c.edition}',
                              maxLines: 2,
                            ),
                            Text(
                              view == 'Base Set'
                                  ? '${group.length} cached variants'
                                  : '${c.finish} • ${c.treatments.join(', ')}',
                              maxLines: 2,
                            ),
                            if (q == 0)
                              const Text(
                                'Missing',
                                style: TextStyle(color: VaultColors.muted),
                              ),
                            Text(
                              '$q owned${group.any((v) => v.quantity > 1) ? ' • Duplicate' : ''}',
                              style: const TextStyle(color: VaultColors.gold),
                            ),
                            Text(
                              '${c.source} • ${c.rarity}',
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
                );
              }).toList(),
            );
          },
        ),
        if (pageCount > 1)
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            children: [
              TextButton(
                onPressed: currentPage == 0
                    ? null
                    : () => setState(() => page = currentPage - 1),
                child: const Text('Previous'),
              ),
              Text('${currentPage + 1} / $pageCount'),
              TextButton(
                onPressed: currentPage + 1 >= pageCount
                    ? null
                    : () => setState(() => page = currentPage + 1),
                child: const Text('Next'),
              ),
            ],
          ),
        const SizedBox(height: 20),
        Text(
          widget.game == 'mtg'
              ? 'MTG metadata and images: Scryfall. Card artwork © Wizards of the Coast / credited artists. Images are cached locally, not included in releases or JSON backups.'
              : 'vCard metadata: your manual records and CSV imports. Checklists remain unverified until an authorized complete catalog is available.',
          style: TextStyle(color: VaultColors.muted, fontSize: 12),
        ),
      ],
    );
  }
}

class CardArtwork extends StatelessWidget {
  final CollectionCard card;
  final CardImageCache cache;
  final bool missing;
  final int face;
  const CardArtwork({
    super.key,
    required this.card,
    required this.cache,
    this.missing = false,
    this.face = 0,
  });
  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: 0.716,
    child: card.game == 'vcard'
        ? FutureBuilder<Uint8List?>(
            future: cache.local(card.printingId),
            builder: (context, snapshot) {
              if (snapshot.data == null) {
                return const ColoredBox(
                  color: VaultColors.sidebar,
                  child: Center(
                    child: Icon(
                      Icons.style_outlined,
                      size: 48,
                      color: VaultColors.muted,
                    ),
                  ),
                );
              }
              final image = Image.memory(
                snapshot.data!,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) =>
                    const Center(child: Text('Artwork unavailable')),
              );
              return missing
                  ? ColorFiltered(
                      colorFilter: const ColorFilter.matrix([
                        0.2126,
                        0.7152,
                        0.0722,
                        0,
                        0,
                        0.2126,
                        0.7152,
                        0.0722,
                        0,
                        0,
                        0.2126,
                        0.7152,
                        0.0722,
                        0,
                        0,
                        0,
                        0,
                        0,
                        1,
                        0,
                      ]),
                      child: image,
                    )
                  : image;
            },
          )
        : card.images.isEmpty
        ? const ColoredBox(
            color: VaultColors.sidebar,
            child: Center(
              child: Icon(
                Icons.style_outlined,
                size: 48,
                color: VaultColors.muted,
              ),
            ),
          )
        : FutureBuilder<File?>(
            future: cache.image(
              card.images[face.clamp(0, card.images.length - 1)],
            ),
            builder: (context, snapshot) {
              final file = snapshot.data;
              final image = file == null
                  ? const Center(
                      child: Text(
                        'Artwork unavailable offline',
                        textAlign: TextAlign.center,
                      ),
                    )
                  : Image.file(
                      file,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) =>
                          const Center(child: Text('Artwork unavailable')),
                    );
              // Scryfall requires unaltered artwork, including its artist/copyright.
              // Missing status is shown by the neutral frame and text outside the image.
              return image;
            },
          ),
  );
}

class CollectionDetail extends StatefulWidget {
  final CollectionCard card;
  final List<CollectionCard> variants;
  final CardImageCache images;
  final List<Map<String, Object?>> openings;
  final CollectionRepository repository;
  final bool adding;
  const CollectionDetail({
    super.key,
    required this.card,
    required this.variants,
    required this.images,
    required this.openings,
    required this.repository,
    this.adding = false,
  });
  @override
  State<CollectionDetail> createState() => _CollectionDetailState();
}

class _CollectionDetailState extends State<CollectionDetail> {
  late CollectionCard card = widget.card;
  late final count = TextEditingController(
    text: '${card.quantity + (widget.adding ? 1 : 0)}',
  );
  int face = 0;
  late final notes = TextEditingController(text: card.userNotes);
  late final acquisition = TextEditingController(text: card.acquisition);
  late Future<List<Map<String, String>>> oldNotes = widget.repository
      .legacyNotes(card.variantId);
  void selected() {
    notes.text = card.userNotes;
    acquisition.text = card.acquisition;
    oldNotes = widget.repository.legacyNotes(card.variantId);
    opening = null;
  }

  Future<void> attachArt() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final pick = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['png', 'jpg', 'jpeg', 'webp'],
        withData: true,
      );
      if (pick == null) return;
      final f = pick.files.single;
      if (f.size > 10 * 1024 * 1024) {
        throw const FormatException('Choose an image under 10 MB.');
      }
      final bytes = f.bytes ?? await File(f.path!).readAsBytes();
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      try {
        if (descriptor.width * descriptor.height > 40000000) {
          throw const FormatException('Image dimensions are too large.');
        }
        final scale = (488 / descriptor.width).clamp(0.0, 1.0);
        final heightScale = (1024 / descriptor.height).clamp(0.0, 1.0);
        final ratio = scale < heightScale ? scale : heightScale;
        final codec = await descriptor.instantiateCodec(
          targetWidth: (descriptor.width * ratio).round().clamp(1, 488),
          targetHeight: (descriptor.height * ratio).round().clamp(1, 1024),
        );
        try {
          final frame = await codec.getNextFrame();
          try {
            final png = await frame.image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            if (png == null) {
              throw const FormatException('Could not encode image.');
            }
            await saveLocalCardImage(
              widget.repository.vault.database,
              card.printingId,
              png.buffer.asUint8List(),
            );
            widget.images.localImages.remove(card.printingId);
          } finally {
            frame.image.dispose();
          }
        } finally {
          codec.dispose();
        }
      } finally {
        descriptor.dispose();
        buffer.dispose();
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is FormatException
              ? e.message
              : 'Could not import this image.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> matchManual() async {
    final store = VcardCatalogStore(widget.repository.vault);
    final matches = await store.manualMatches(card);
    if (!mounted) return;
    final from = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Confirm existing manual record'),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Choose the exact record to link. Ownership lots and opening links move to this catalog variant; purchase history stays intact. No fuzzy matching is used.',
                ),
                if (matches.isEmpty)
                  const Text(
                    'No exact manual matches found. Correct the manual metadata before linking.',
                  ),
                for (final m in matches)
                  ListTile(
                    title: Text('${m.name} #${m.number}'),
                    subtitle: Text(
                      '${m.setName} • ${m.edition} • ${m.finish}\n${m.quantity} copies • ${m.variantId}',
                    ),
                    onTap: () => Navigator.pop(ctx, m.variantId),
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
        ],
      ),
    );
    if (from == null) return;
    setState(() => busy = true);
    try {
      await store.linkManual(from, card.variantId);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is FormatException
              ? e.message
              : 'Could not link the manual record.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String? opening, error;
  bool busy = false;
  @override
  void dispose() {
    count.dispose();
    notes.dispose();
    acquisition.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await widget.repository.quantity(
        card,
        int.parse(count.text),
        openingId: opening,
        notes: notes.text,
        acquisition: acquisition.text,
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is FormatException
              ? e.message
              : 'Could not save ownership. Reload and retry.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(card.name, style: displayStyle(26)),
    content: SizedBox(
      width: 620,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 240,
              child: CardArtwork(card: card, cache: widget.images, face: face),
            ),
            if (card.images.length > 1)
              DropdownButton<int>(
                isExpanded: true,
                value: face,
                items: List.generate(
                  card.images.length,
                  (i) => DropdownMenuItem(
                    value: i,
                    child: Text(
                      i < card.faces.length ? card.faces[i] : 'Face ${i + 1}',
                    ),
                  ),
                ),
                onChanged: (v) => setState(() => face = v!),
              ),
            Text(
              '${card.setName} • #${card.number}\n${card.creator}${card.artist.isEmpty ? '' : '\nArtist: ${card.artist}'}\n${card.rarity} • ${card.edition}\n${card.treatments.join(', ')}\nSource: ${card.source}\nCached: ${card.syncedAt}',
            ),
            if (card.game == 'vcard') ...[
              Text(
                'Type: ${card.cardType}\nCreator association: ${card.creatorVerified ? 'verified reference supplied' : 'unverified'}\n${card.artworkReference.isEmpty ? '' : 'Artwork reference (not downloaded): ${card.artworkReference}'}',
              ),
              OutlinedButton(
                onPressed: busy ? null : attachArt,
                child: const Text('Attach permitted local artwork'),
              ),
              if (card.source.startsWith('catalog-'))
                TextButton(
                  onPressed: busy ? null : matchManual,
                  child: const Text('Link an existing manual card'),
                ),
            ],
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              key: ValueKey('printing${card.printingId}'),
              initialValue: card.printingId,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Printing / alternate artwork',
              ),
              items: {for (final v in widget.variants) v.printingId: v}.values
                  .map(
                    (v) => DropdownMenuItem(
                      value: v.printingId,
                      child: Text(
                        '${v.setName} #${v.number} • ${v.edition} ${v.treatments.join(", ")}',
                      ),
                    ),
                  )
                  .toList(),
              onChanged: busy
                  ? null
                  : (v) => setState(() {
                      card = widget.variants.firstWhere(
                        (c) => c.printingId == v,
                      );
                      count.text = '${card.quantity + (widget.adding ? 1 : 0)}';
                      face = 0;
                      selected();
                    }),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              key: ValueKey(card.variantId),
              initialValue: card.variantId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Exact finish'),
              items: widget.variants
                  .where((v) => v.printingId == card.printingId)
                  .map(
                    (v) => DropdownMenuItem(
                      value: v.variantId,
                      child: Text(
                        v.finish,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  )
                  .toList(),
              onChanged: busy
                  ? null
                  : (v) => setState(() {
                      card = widget.variants.firstWhere(
                        (c) => c.variantId == v,
                      );
                      count.text = '${card.quantity + (widget.adding ? 1 : 0)}';
                      selected();
                    }),
            ),
            const SizedBox(height: 16),
            PullCounter(
              label: 'Quantity owned',
              maximum: (card.quantity + 100000).clamp(100000, 10000000000),
              color: VaultColors.gold,
              controller: count,
              busy: busy,
              onChanged: setState,
            ),
            DropdownButtonFormField<String>(
              initialValue: null,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'New copies from opening (optional)',
              ),
              items: [
                const DropdownMenuItem<String>(
                  value: null,
                  child: Text('No opening association'),
                ),
                ...widget.openings.map(
                  (r) => DropdownMenuItem(
                    value: r['id'] as String,
                    child: Text(
                      '${r['date']} • ${r['name']}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
              onChanged: busy ? null : (v) => opening = v,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: notes,
              maxLength: 8000,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Private card notes',
              ),
              enabled: !busy,
            ),
            TextField(
              controller: acquisition,
              maxLength: 2000,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Acquisition details (optional)',
              ),
              enabled: !busy,
            ),
            FutureBuilder<List<Map<String, String>>>(
              future: oldNotes,
              builder: (_, snapshot) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final n in snapshot.data ?? <Map<String, String>>[])
                    Text('Original record ${n['date']}: ${n['notes']}'),
                ],
              ),
            ),
            const Text(
              'Adjusting ownership does not alter pack counts or purchase spending. Existing opening links are retained.',
            ),
            if (card.sourceUrl.isNotEmpty)
              TextButton(
                onPressed: () async {
                  await launchUrl(
                    Uri.parse(card.sourceUrl),
                    mode: LaunchMode.externalApplication,
                  );
                },
                child: Text(
                  card.game == 'mtg'
                      ? 'View this printing on Scryfall'
                      : 'View source reference',
                ),
              ),
            if (error != null)
              Text(error!, style: const TextStyle(color: VaultColors.error)),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: busy ? null : () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      TextButton(
        onPressed: busy
            ? null
            : () {
                count.text = '0';
                save();
              },
        child: const Text('Remove Card'),
      ),
      FilledButton(
        onPressed: busy ? null : save,
        child: const Text('Save quantity'),
      ),
    ],
  );
}

class ManualCollectionDialog extends StatefulWidget {
  final String game;
  final CollectionRepository repository;
  final List<Map<String, Object?>> openings;
  const ManualCollectionDialog({
    super.key,
    required this.game,
    required this.repository,
    required this.openings,
  });
  @override
  State<ManualCollectionDialog> createState() => _ManualCollectionDialogState();
}

class _ManualCollectionDialogState extends State<ManualCollectionDialog> {
  final form = GlobalKey<FormState>();
  final fields = {
    for (final n in [
      'Name',
      'Set',
      'Collector number',
      'Edition',
      'Finish',
      'Creator / VTuber',
      'Classification',
      'Treatment / alternate art',
      'Identity group (optional)',
    ])
      n: TextEditingController(),
  };
  final quantity = TextEditingController(text: '1');
  String? opening, error;
  bool busy = false;
  @override
  void dispose() {
    for (final c in [...fields.values, quantity]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> save() async {
    if (busy || !form.currentState!.validate()) return;
    setState(() => busy = true);
    try {
      String v(String k) => fields[k]!.text.trim();
      final card = manualCollectionCard(
        game: widget.game,
        set: v('Set'),
        name: v('Name'),
        number: v('Collector number'),
        edition: v('Edition'),
        finish: v('Finish').isEmpty ? 'Unspecified' : v('Finish'),
        creator: v('Creator / VTuber'),
        rarity: v('Classification'),
        treatment: v('Treatment / alternate art'),
        group: v('Identity group (optional)'),
      );
      final existing = (await widget.repository.load(widget.game))
          .where((c) => c.variantId == card.variantId)
          .toList();
      await widget.repository.quantity(
        card,
        (existing.isEmpty ? 0 : existing.single.quantity) +
            int.parse(quantity.text),
        openingId: opening,
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is FormatException
              ? e.message
              : 'Could not save this card.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Add manual card'),
    content: SizedBox(
      width: 540,
      child: SingleChildScrollView(
        child: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Manual metadata. Enter only known details; unknown edition/finish stays unspecified. A shared identity group joins alternate printings explicitly.',
              ),
              const SizedBox(height: 12),
              ...fields.entries.map(
                (e) => Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: TextFormField(
                    controller: e.value,
                    enabled: !busy,
                    maxLength: 200,
                    decoration: InputDecoration(labelText: e.key),
                    validator: (v) =>
                        ['Name', 'Set'].contains(e.key) &&
                            (v ?? '').trim().isEmpty
                        ? 'Required'
                        : null,
                  ),
                ),
              ),
              PullCounter(
                label: 'Copies to add',
                maximum: 100000,
                color: VaultColors.gold,
                controller: quantity,
                busy: busy,
                onChanged: setState,
              ),
              DropdownButtonFormField<String>(
                initialValue: null,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Opening (optional)',
                ),
                items: [
                  const DropdownMenuItem<String>(
                    value: null,
                    child: Text('No association'),
                  ),
                  ...widget.openings.map(
                    (r) => DropdownMenuItem(
                      value: r['id'] as String,
                      child: Text(
                        '${r['date']} • ${r['name']}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
                onChanged: (v) => opening = v,
              ),
              if (error != null)
                Text(error!, style: const TextStyle(color: VaultColors.error)),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: busy ? null : () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: busy ? null : save,
        child: const Text('Add Card'),
      ),
    ],
  );
}

class CardSearchDialog extends StatefulWidget {
  final CardCatalogProvider provider;
  final CollectionRepository repository;
  final Future<void> Function(CollectionCard) onSelect;
  const CardSearchDialog({
    super.key,
    required this.provider,
    required this.repository,
    required this.onSelect,
  });
  @override
  State<CardSearchDialog> createState() => _CardSearchDialogState();
}

class _CardSearchDialogState extends State<CardSearchDialog> {
  final name = TextEditingController(),
      set = TextEditingController(),
      number = TextEditingController();
  List<CollectionCard> results = [];
  Uri? next;
  bool busy = false;
  String? error;
  @override
  void dispose() {
    name.dispose();
    set.dispose();
    number.dispose();
    super.dispose();
  }

  Future<void> search({bool more = false}) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final page = await widget.provider.search(
        name.text,
        setCode: set.text.trim().isEmpty ? null : set.text.trim(),
        number: number.text.trim().isEmpty ? null : number.text.trim(),
        next: more ? next : null,
      );
      await widget.repository.cache(page.cards);
      if (mounted) {
        setState(() {
          results = more ? [...results, ...page.cards] : page.cards;
          next = page.next;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is FormatException ? e.message : 'Search failed. Cached collection data remains available offline.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final unique = {for (final c in results) c.printingId: c};
    return AlertDialog(
      title: const Text('Add MTG card'),
      content: SizedBox(
        width: 740,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                decoration: const InputDecoration(
                  labelText: 'Card name / Scryfall query',
                ),
                onSubmitted: (_) => search(),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: set,
                decoration: const InputDecoration(
                  labelText: 'Set code (optional)',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: number,
                decoration: const InputDecoration(
                  labelText: 'Exact collector number (with set code)',
                ),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: busy ? null : () => search(),
                child: const Text('Search Scryfall'),
              ),
              if (busy) const LinearProgressIndicator(),
              if (error != null) Text(error!),
              if (!busy && results.isEmpty)
                const Text(
                  'Search returns exact printings. Select a result, then choose its available finish.',
                ),
              ...unique.values.map(
                (c) => ListTile(
                  title: Text(c.name),
                  subtitle: Text(
                    '${c.setName} #${c.number} • ${c.rarity}\n${results.where((v) => v.printingId == c.printingId).map((v) => v.finish).join(', ')}',
                  ),
                  onTap: busy
                      ? null
                      : () async {
                          await widget.onSelect(c);
                        },
                ),
              ),
              if (next != null)
                TextButton(
                  onPressed: busy ? null : () => search(more: true),
                  child: const Text('Load more printings'),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
