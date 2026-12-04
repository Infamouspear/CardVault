import 'package:flutter/material.dart';

import '../data/game_repository.dart';
import '../models/game_record.dart';
import '../models/booster_entry.dart';
import 'components.dart';
import 'theme.dart';
import 'dashboard.dart';
import 'vault_shell.dart';
import 'tracker_components.dart';
import 'vcard_booster_form.dart';

class GameWorkspace extends StatefulWidget {
  final GameRepository repository;
  final ValueChanged<int> onMtg;
  final int initialTab;
  final bool? desktop;
  final Widget Function() settings;
  const GameWorkspace({
    super.key,
    required this.repository,
    required this.onMtg,
    required this.settings,
    this.initialTab = 0,
    this.desktop,
  });
  @override
  State<GameWorkspace> createState() => _GameWorkspaceState();
}

class _GameWorkspaceState extends State<GameWorkspace> {
  List<GameRecord> records = [];
  bool busy = true;
  String? error;
  int tab = 0;
  String search = '',
      set = '',
      classification = '',
      edition = '',
      finish = '',
      ownership = 'All',
      sort = 'Newest';
  DateTimeRange? dates;
  bool showZero = true;
  final searchController = TextEditingController();
  @override
  void dispose() {
    searchController.dispose();
    super.dispose();
  }

  static const tabs = [
    'Dashboard',
    'Add Booster',
    'History',
    'Collection',
    'Boxes',
    'Settings',
  ];
  @override
  void initState() {
    super.initState();
    tab = widget.initialTab;
    reload();
  }

  @override
  void didUpdateWidget(covariant GameWorkspace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository != widget.repository) reload();
  }

  Future<void> reload() async {
    try {
      final data = await widget.repository.load(game: 'vcard');
      if (mounted) {
        setState(() {
          records = data;
          busy = false;
          error = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = false;
          error = 'Could not load vCard records. Your data has not been reset.';
        });
      }
    }
  }

  void message(Object e) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e is FormatException
                ? e.message
                : 'Could not save this change. Please try again.',
          ),
        ),
      );
    }
  }

  List<GameRecord> get filtered {
    final list = records
        .where(
          (r) =>
              (set.isEmpty || r.set == set) &&
              (classification.isEmpty || r.classification == classification) &&
              (edition.isEmpty || r.edition == edition) &&
              (finish.isEmpty || r.finish == finish) &&
              (dates == null ||
                  (r.date.compareTo(calendarDate(dates!.start)) >= 0 &&
                      r.date.compareTo(calendarDate(dates!.end)) <= 0)) &&
              '${r.set} ${r.name} ${r.creator} ${r.number} ${r.notes} ${r.boosterType} ${r.edition} ${r.variant}'
                  .toLowerCase()
                  .contains(search.toLowerCase()),
        )
        .toList();
    list.sort(
      (a, b) => sort == 'Oldest'
          ? a.date.compareTo(b.date)
          : sort == 'Name'
          ? a.name.compareTo(b.name)
          : b.date.compareTo(a.date),
    );
    return list;
  }

  Future<void> form(String kind, {GameRecord? entry}) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => GameRecordForm(
          records: records,
          kind: kind,
          entry: entry,
          onSave: (r) async {
            await widget.repository.save(r, editing: entry != null);
            await reload();
          },
        ),
      ),
    );
    if (mounted) await reload();
  }

  Future<void> remove(GameRecord r) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this record?'),
        content: const Text(
          'This permanently removes the saved record. Linked cards or openings must be unlinked first.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (yes == true) {
      try {
        await widget.repository.delete(r);
        await reload();
      } catch (e) {
        message(e);
      }
    }
  }

  Future<void> detail(GameRecord r) async {
    final pulls = records.where((c) => c.openingId == r.id).toList();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(r.kind == 'card' ? r.name : r.set, style: displayStyle(28)),
        content: SizedBox(
          width: 500,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${r.set} • ${r.edition.isEmpty ? 'Edition not specified' : r.edition}\n${r.date}',
                ),
                if (r.kind == 'card')
                  Text(
                    '${r.creator}\n#${r.number} • ${r.classification}\n${r.finish} • ${r.variant}\nQuantity: ${r.quantity}\nSource: manually entered',
                  ),
                if (r.kind == 'opening') ...[
                  Text(
                    '${r.boosterType}${r.gold ? ' • Gold pack' : ''}\n${r.cardCount} classified cards',
                  ),
                  ...r.counts.entries
                      .where((c) => c.value > 0)
                      .map((c) => Text('${c.key}: ${c.value}')),
                  Text(
                    r.boxId == null
                        ? 'Separately purchased pack'
                        : 'Purchase included in linked box',
                  ),
                  const SizedBox(height: 12),
                  Text('Associated card pulls: ${pulls.length} records'),
                  ...pulls.map(
                    (c) => Text(
                      '${c.name} ×${c.quantity} • ${c.finish} ${c.variant}',
                    ),
                  ),
                ],
                if (r.kind == 'box') Text(boxText(r)),
                Text(
                  r.price == null
                      ? 'Price unknown / included in box'
                      : 'Purchase: ${money(r.price!)} USD',
                ),
                if (r.openingId != null)
                  const Text('Associated with a saved opening'),
                const SizedBox(height: 12),
                SelectableText(r.notes),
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

  String boxText(GameRecord b) {
    final n = GameStats(records).opened(b);
    final cost = b.price == null
        ? 'Unknown pack cost'
        : '${(b.price! / b.packs / 100).toStringAsFixed(4)} USD / pack (effective average)';
    return '$n opened • ${b.packs - n} remaining of ${b.packs}\n$cost';
  }

  Widget choice(
    String label,
    String value,
    Iterable<String> options,
    ValueChanged<String> change,
  ) => SizedBox(
    width: 190,
    child: DropdownButtonFormField<String>(
      key: ValueKey('$label$value${options.join()}'),
      initialValue: value,
      decoration: InputDecoration(labelText: label),
      isExpanded: true,
      items: [
        DropdownMenuItem(value: '', child: Text('All $label')),
        ...options
            .toSet()
            .where((s) => s.isNotEmpty)
            .map(
              (s) => DropdownMenuItem(
                value: s,
                child: Text(s, overflow: TextOverflow.ellipsis),
              ),
            ),
      ],
      onChanged: (v) => setState(() => change(v ?? '')),
    ),
  );
  Widget filters() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      OpeningFilters(
        sets: {...records.map((r) => r.set), if (set.isNotEmpty) set}.toList()
          ..sort(),
        setName: set.isEmpty ? null : set,
        dates: dates,
        onSet: (v) => setState(() => set = v ?? ''),
        onDates: (v) => setState(() => dates = v),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: searchController,
        decoration: const InputDecoration(
          labelText: 'Search saved records',
          prefixIcon: Icon(Icons.search),
        ),
        onChanged: (v) => setState(() => search = v),
      ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          if (tab == 3) ...[
            choice('classifications', classification, {
              ...records
                  .where((r) => r.kind == 'card')
                  .map((r) => r.classification),
              if (classification.isNotEmpty) classification,
            }, (v) => classification = v),
            choice('editions', edition, {
              ...records.map((r) => r.edition),
              if (edition.isNotEmpty) edition,
            }, (v) => edition = v),
            choice('finishes', finish, {
              ...records.where((r) => r.kind == 'card').map((r) => r.finish),
              if (finish.isNotEmpty) finish,
            }, (v) => finish = v),
            SizedBox(
              width: 190,
              child: DropdownButtonFormField<String>(
                initialValue: ownership,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Ownership'),
                items: ['All', 'Owned', 'Duplicates', 'Missing']
                    .map((v) => DropdownMenuItem(value: v, child: Text(v)))
                    .toList(),
                onChanged: (v) => setState(() => ownership = v!),
              ),
            ),
          ],
          SizedBox(
            width: 190,
            child: DropdownButtonFormField<String>(
              initialValue: sort,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Sort'),
              items: [
                'Newest',
                'Oldest',
                'Name',
              ].map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
              onChanged: (v) => setState(() => sort = v!),
            ),
          ),
          if (tab == 3)
            TextButton(
              onPressed: () => setState(() {
                classification = '';
                edition = '';
                finish = '';
                ownership = 'All';
              }),
              child: const Text('Clear collection filters'),
            ),
        ],
      ),
      const SizedBox(height: 24),
    ],
  );
  Widget dashboard() {
    final s = GameStats(filtered);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        filters(),
        StatGrid(
          children: [
            StatCard(
              label: 'Packs opened',
              value: integerText(s.ofKind('opening').length),
              detail: 'One pack per saved opening',
              icon: Icons.inventory_2_outlined,
            ),
            StatCard(
              label: 'Boxes purchased',
              value: integerText(s.ofKind('box').length),
              detail: 'Purchases tracked separately',
              icon: Icons.inventory_2_outlined,
            ),
            StatCard(
              label: 'Known spending',
              value: money(s.spent),
              detail: 'Box-linked packs included • USD',
              icon: Icons.payments_outlined,
            ),
            StatCard(
              label: 'Cards recorded in openings',
              value: integerText(s.loggedPulls),
              detail: 'Classification counts from packs',
              icon: Icons.style_outlined,
            ),
            StatCard(
              label: 'Individually owned cards',
              value: integerText(s.owned),
              detail: 'Separate from pack counts',
              icon: Icons.collections_bookmark_outlined,
            ),
            StatCard(
              label: 'Unique cards / versions',
              value: '${s.unique} / ${s.variants}',
              detail: 'Base cards and distinct versions',
              icon: Icons.auto_awesome_outlined,
            ),
            StatCard(
              label: 'Duplicate copies',
              value: integerText(s.duplicates),
              detail: 'Copies beyond the first per version',
              icon: Icons.copy_outlined,
            ),
          ],
        ),
        const SizedBox(height: 12),
        Text(
          '${s.unknownPrices} purchases with unknown price. Box-linked pack costs are included only in the box purchase. Date filters use each purchase/opening date.',
        ),
        const SizedBox(height: 20),
        VaultPanel(
          title: 'Opening classification distribution',
          subtitle:
              '${s.loggedPulls} cards recorded in openings • Individual ownership excluded',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Show zero-count classifications'),
                value: showZero,
                onChanged: (v) => setState(() => showZero = v),
              ),
              ...List.generate(vcardClasses.length, (i) {
                final c = vcardClasses[i];
                final count = s.rarityTotals[c]!;
                return !showZero && count == 0
                    ? const SizedBox.shrink()
                    : DistributionBar(
                        label: c,
                        count: count,
                        total: s.loggedPulls,
                        color: vcardColors[i],
                      );
              }),
            ],
          ),
        ),
        const SizedBox(height: 20),
        const Text(
          'Base / master completion unavailable — no verified complete checklist installed.',
        ),
        const SizedBox(height: 20),
        VaultPanel(
          title: 'Recent openings',
          subtitle: 'Your latest five openings in this view',
          child: Column(
            children: filtered
                .where((r) => r.kind == 'opening')
                .take(5)
                .map(
                  (r) => RecentOpening(
                    set: r.set,
                    date: r.date,
                    type: r.boosterType,
                    gold: r.gold,
                    price: r.boxId != null
                        ? 'Included in box purchase'
                        : r.price == null
                        ? 'Price unknown'
                        : money(r.price!),
                    counts: Wrap(
                      spacing: 12,
                      runSpacing: 6,
                      children: r.counts.entries
                          .where((c) => c.value > 0)
                          .map((c) => Text('${c.key}: ${c.value}'))
                          .toList(),
                    ),
                    onTap: () => detail(r),
                  ),
                )
                .toList(),
          ),
        ),
      ],
    );
  }

  Widget recordTile(GameRecord r) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: VaultPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(r.kind == 'card' ? r.name : r.set, style: displayStyle(24)),
          Text('${r.kind} • ${r.date} • ${r.edition}'),
          Text(
            r.kind == 'box'
                ? boxText(r)
                : r.kind == 'card'
                ? '${r.quantity} owned • ${r.classification} • ${r.finish} ${r.variant}'
                : '${r.cardCount} cards${r.gold ? ' • Gold pack' : ''} • ${r.boxId == null ? (r.price == null ? 'Price unknown' : money(r.price!)) : 'Included in box'}',
          ),
          Wrap(
            spacing: 8,
            children: [
              TextButton(onPressed: () => detail(r), child: const Text('View')),
              TextButton(
                onPressed: () => form(r.kind, entry: r),
                child: const Text('Edit'),
              ),
              TextButton(
                onPressed: () => remove(r),
                child: const Text('Delete'),
              ),
            ],
          ),
        ],
      ),
    ),
  );
  Widget gallery() {
    final cards = filtered.where((r) => r.kind == 'card').toList();
    final groups = <String, List<GameRecord>>{};
    for (final c in cards) {
      groups.putIfAbsent(c.baseKey, () => []).add(c);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FilledButton.icon(
          onPressed: () => form('card'),
          icon: const Icon(Icons.add),
          label: const Text('Add card / topper'),
        ),
        const SizedBox(height: 16),
        filters(),
        const Text(
          'Manual collection • Artwork and missing-card lists unavailable until an authorized checklist is installed. No completion percentage is inferred.',
        ),
        const SizedBox(height: 16),
        if (ownership == 'Missing')
          const Text(
            'Missing cards unavailable: no verified complete checklist.',
          ),
        if (ownership != 'Missing')
          LayoutBuilder(
            builder: (context, box) => Wrap(
              spacing: 12,
              runSpacing: 12,
              children: groups.values
                  .where(
                    (g) =>
                        ownership != 'Duplicates' ||
                        g.any(
                          (r) =>
                              GameStats(records)
                                  .ofKind('card')
                                  .where((c) => c.variantKey == r.variantKey)
                                  .fold<int>(0, (s, c) => s + c.quantity) >
                              1,
                        ),
                  )
                  .map(
                    (g) => SizedBox(
                      width: box.maxWidth < 420 ? box.maxWidth : 260,
                      child: VaultPanel(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Center(
                              child: Padding(
                                padding: EdgeInsets.all(24),
                                child: Icon(
                                  Icons.style_outlined,
                                  size: 48,
                                  color: VaultColors.gold,
                                ),
                              ),
                            ),
                            Text(g.first.name, style: displayStyle(24)),
                            Text('${g.first.set} • #${g.first.number}'),
                            Text(
                              '${g.fold<int>(0, (s, r) => s + r.quantity)} owned • Manual metadata',
                              style: const TextStyle(color: VaultColors.gold),
                            ),
                            ...g.map(
                              (r) => ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  '${r.edition} • ${r.finish}\n${r.variant.isEmpty ? 'Standard / unspecified art' : r.variant}',
                                ),
                                subtitle: Text(
                                  '×${r.quantity} • ${r.classification}',
                                ),
                                onTap: () => detail(r),
                                trailing: IconButton(
                                  tooltip: 'Edit card',
                                  onPressed: () => form('card', entry: r),
                                  icon: const Icon(Icons.edit_outlined),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
        if (cards.isEmpty && ownership != 'Missing')
          const Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'No saved cards match these filters. Add a card to start your collection.',
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => VaultShell(
    game: 'vcard',
    selected: tab,
    desktop: widget.desktop,
    onGame: (g) {
      if (g == 'mtg') widget.onMtg(tab);
    },
    onSelected: (i) => setState(() {
      tab = i;
      classification = '';
      edition = '';
      finish = '';
    }),
    labels: tabs,
    subtitles: const [
      'Your collection, one pack at a time.',
      'Record the moment. Keep every detail.',
      'Every opening has a story.',
      'Your saved cards and alternate versions.',
      'Purchases, one box at a time.',
      'Made for your collection. Built to stay local.',
    ],
    icons: const [
      Icons.dashboard_outlined,
      Icons.add_box_outlined,
      Icons.history,
      Icons.collections_bookmark_outlined,
      Icons.inventory_2_outlined,
      Icons.settings_outlined,
    ],
    loading: busy,
    error: error,
    onRetry: reload,
    pages: [
      dashboard(),
      VcardBoosterForm(
        records: records,
        onSave: (r) async {
          await widget.repository.save(r);
          await reload();
        },
        onSaved: () => setState(() => tab = 2),
      ),
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          filters(),
          ...filtered.map(recordTile),
          if (filtered.isEmpty) const Text('No matching saved records.'),
        ],
      ),
      gallery(),
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FilledButton(
            onPressed: () => form('box'),
            child: const Text('Register booster box'),
          ),
          const SizedBox(height: 16),
          filters(),
          ...filtered.where((r) => r.kind == 'box').map(recordTile),
        ],
      ),
      Builder(builder: (_) => widget.settings()),
    ],
  );
}

class GameRecordForm extends StatefulWidget {
  final String kind;
  final GameRecord? entry;
  final List<GameRecord> records;
  final Future<void> Function(GameRecord) onSave;
  const GameRecordForm({
    super.key,
    required this.kind,
    required this.records,
    required this.onSave,
    this.entry,
  });
  @override
  State<GameRecordForm> createState() => _GameRecordFormState();
}

class _GameRecordFormState extends State<GameRecordForm> {
  final key = GlobalKey<FormState>();
  final fields = <String, TextEditingController>{};
  late String set, classification;
  String? link;
  bool gold = false, busy = false;
  String? error;
  bool get isCard => widget.kind == 'card';
  bool get isBox => widget.kind == 'box';
  @override
  void initState() {
    super.initState();
    final r = widget.entry;
    set = r?.set ?? vcardSets.first;
    classification = r?.classification ?? 'Unclassified';
    gold = r?.gold ?? false;
    link = r?.boxId ?? r?.openingId;
    final values = {
      'edition': r?.edition ?? '',
      'date': r?.date ?? calendarDate(DateTime.now()),
      'notes': r?.notes ?? '',
      'price': r?.price == null ? '' : priceInput(r!.price!),
      'packs': r == null ? '' : '${r.packs}',
      'quantity': '${r?.quantity ?? 1}',
      'name': r?.name ?? '',
      'creator': r?.creator ?? '',
      'number': r?.number ?? '',
      'finish': r?.finish ?? '',
      'variant': r?.variant ?? '',
      'baseId': r?.baseId ?? '',
      'boosterType': r?.boosterType ?? 'Booster Pack',
      for (final c in vcardClasses) 'count:$c': '${r?.counts[c] ?? 0}',
    };
    for (final e in values.entries) {
      fields[e.key] = TextEditingController(text: e.value);
    }
  }

  @override
  void dispose() {
    for (final c in fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  String value(String k) => fields[k]!.text.trim();
  Widget field(
    String k,
    String label, {
    bool required = false,
    bool numeric = false,
    bool price = false,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: TextFormField(
      controller: fields[k],
      decoration: InputDecoration(labelText: label),
      keyboardType: numeric || price
          ? const TextInputType.numberWithOptions(decimal: true)
          : null,
      maxLength: k == 'notes' ? 4000 : null,
      maxLines: k == 'notes' ? 3 : 1,
      validator: (v) {
        if (required && (v ?? '').trim().isEmpty) return 'Required';
        if (numeric &&
            (int.tryParse((v ?? '').trim()) == null ||
                int.parse(v!.trim()) < 0)) {
          return 'Use a whole number, zero or greater';
        }
        if (price) {
          try {
            parsePrice(v ?? '');
          } catch (_) {
            return 'Use 5.99, 0, or leave blank';
          }
        }
        return null;
      },
    ),
  );
  Future<void> save(bool another) async {
    if (busy || !key.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final old = widget.entry;
      final r = GameRecord(
        id: old?.id,
        createdAt: old?.createdAt,
        kind: widget.kind,
        set: set,
        edition: value('edition'),
        date: value('date'),
        notes: value('notes'),
        price: link != null ? null : parsePrice(value('price')),
        packs: isBox ? int.parse(value('packs')) : 1,
        quantity: isCard ? int.parse(value('quantity')) : 1,
        boxId: !isCard ? link : null,
        openingId: isCard ? link : null,
        name: value('name'),
        creator: value('creator'),
        number: value('number'),
        classification: classification,
        finish: value('finish'),
        variant: value('variant'),
        baseId: value('baseId'),
        boosterType: value('boosterType'),
        gold: gold,
        counts: !isCard && !isBox
            ? {for (final c in vcardClasses) c: int.parse(value('count:$c'))}
            : {},
      );
      await widget.onSave(r);
      if (!mounted) return;
      if (another) {
        setState(() {
          busy = false;
          for (final c in vcardClasses) {
            fields['count:$c']!.text = '0';
          }
          fields['notes']!.clear();
          gold = false;
          fields['date']!.text = calendarDate(DateTime.now());
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Pack saved. Ready for the next opening.'),
          ),
        );
      } else {
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          error = e is FormatException
              ? e.message
              : 'Could not save. Check links and try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.kind == 'opening') {
      return Scaffold(
        appBar: AppBar(
          title: Text(widget.entry == null ? 'Add Booster' : 'Edit opening'),
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1300),
              child: VcardBoosterForm(
                records: widget.records,
                entry: widget.entry,
                onSave: widget.onSave,
                onSaved: () => Navigator.pop(context),
              ),
            ),
          ),
        ),
      );
    }
    final parents = widget.records
        .where(
          (r) =>
              r.kind == (isCard ? 'opening' : 'box') &&
              r.set == set &&
              r.edition == value('edition'),
        )
        .toList();
    return Scaffold(
      appBar: AppBar(
        title: Text(
          '${widget.entry == null ? 'Add' : 'Edit'} vCard ${widget.kind}',
        ),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Form(
              key: key,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Manual metadata • Enter only details printed on your cards/product. No variants are inferred.',
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    initialValue: set,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Set'),
                    items:
                        {...vcardSets, ...widget.records.map((r) => r.set), set}
                            .map(
                              (s) => DropdownMenuItem(value: s, child: Text(s)),
                            )
                            .toList(),
                    onChanged: busy
                        ? null
                        : (s) => setState(() {
                            set = s!;
                            link = null;
                          }),
                  ),
                  TextButton(
                    onPressed: busy
                        ? null
                        : () async {
                            final c = TextEditingController();
                            final custom = await showDialog<String>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                title: const Text('Custom / future set'),
                                content: TextField(
                                  controller: c,
                                  decoration: const InputDecoration(
                                    labelText: 'Set name',
                                  ),
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(ctx),
                                    child: const Text('Cancel'),
                                  ),
                                  FilledButton(
                                    onPressed: () =>
                                        Navigator.pop(ctx, c.text.trim()),
                                    child: const Text('Use set'),
                                  ),
                                ],
                              ),
                            );
                            if (mounted &&
                                custom != null &&
                                custom.isNotEmpty) {
                              setState(() {
                                set = custom;
                                link = null;
                              });
                            }
                          },
                    child: const Text('Custom / future set'),
                  ),
                  TextFormField(
                    controller: fields['edition'],
                    decoration: const InputDecoration(
                      labelText: 'Edition (as printed, optional)',
                    ),
                    onChanged: (_) => setState(() => link = null),
                  ),
                  const SizedBox(height: 16),
                  field(
                    'date',
                    isBox ? 'Purchase date (YYYY-MM-DD)' : 'Date (YYYY-MM-DD)',
                    required: true,
                  ),
                  if (!isBox) ...[
                    DropdownButtonFormField<String>(
                      key: ValueKey('link$set${value('edition')}$link'),
                      initialValue: parents.any((p) => p.id == link)
                          ? link
                          : null,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: isCard
                            ? 'Associated opening (optional)'
                            : 'Purchased box (optional)',
                      ),
                      items: [
                        const DropdownMenuItem<String>(
                          value: null,
                          child: Text('None / separately purchased'),
                        ),
                        ...parents.map(
                          (p) => DropdownMenuItem(
                            value: p.id,
                            child: Text(
                              '${p.set} • ${p.date} • ${p.id.substring(0, p.id.length < 8 ? p.id.length : 8)}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                      onChanged: busy ? null : (v) => setState(() => link = v),
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (isCard) ...[
                    field('name', 'Card name', required: true),
                    field('creator', 'Creator / VTuber (optional)'),
                    field('number', 'Collector number (optional)'),
                    DropdownButtonFormField<String>(
                      initialValue: classification,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Classification',
                      ),
                      items: vcardClasses
                          .map(
                            (c) => DropdownMenuItem(value: c, child: Text(c)),
                          )
                          .toList(),
                      onChanged: (c) => classification = c!,
                    ),
                    const SizedBox(height: 16),
                    field('finish', 'Finish (as printed, optional)'),
                    field('variant', 'Artwork / special variant (optional)'),
                    field(
                      'baseId',
                      'Group alternate versions (optional shared label)',
                    ),
                    field(
                      'quantity',
                      'Quantity owned',
                      numeric: true,
                      required: true,
                    ),
                    const Text(
                      'Box toppers: use Box Topper classification. Log separately from packs; they do not consume a box pack.',
                    ),
                  ] else if (isBox)
                    field(
                      'packs',
                      'Number of packs in box',
                      numeric: true,
                      required: true,
                    ),
                  if (link == null)
                    field(
                      'price',
                      isBox
                          ? 'Total box price (USD, optional)'
                          : isCard
                          ? 'Separate card purchase price (USD, optional)'
                          : 'Pack price (USD, optional)',
                      price: true,
                    )
                  else
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        'Included in linked purchase. No additional spending is recorded.',
                      ),
                    ),
                  if (isCard && link != null)
                    const Text(
                      'Linked card pulls inherit their purchase cost. To record a separate card purchase, select None as the opening association.',
                    ),
                  field('notes', 'Notes'),
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Text(
                        error!,
                        style: const TextStyle(color: VaultColors.error),
                      ),
                    ),
                  if (busy) const LinearProgressIndicator(),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      FilledButton(
                        onPressed: busy ? null : () => save(false),
                        child: const Text('Save'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 30),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
