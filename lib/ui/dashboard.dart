import 'package:flutter/material.dart';

import '../models/booster_entry.dart';
import 'components.dart';
import 'theme.dart';
import 'tracker_components.dart';

class OpeningFilters extends StatelessWidget {
  final List<String> sets;
  final String? setName;
  final DateTimeRange? dates;
  final ValueChanged<String?> onSet;
  final ValueChanged<DateTimeRange?> onDates;
  const OpeningFilters({
    super.key,
    required this.sets,
    required this.setName,
    required this.dates,
    required this.onSet,
    required this.onDates,
  });
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => Wrap(
      spacing: 12,
      runSpacing: 12,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        SizedBox(
          width: box.maxWidth < 360 ? box.maxWidth : 280,
          child: DropdownButtonFormField<String>(
            key: ValueKey('filter-$setName'),
            initialValue: setName,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Filter by set'),
            items: [
              const DropdownMenuItem<String>(
                value: null,
                child: Text('All sets'),
              ),
              ...sets.map(
                (s) => DropdownMenuItem(
                  value: s,
                  child: Text(s, overflow: TextOverflow.ellipsis),
                ),
              ),
            ],
            onChanged: onSet,
          ),
        ),
        OutlinedButton.icon(
          onPressed: () async {
            final range = await showDateRangePicker(
              context: context,
              firstDate: DateTime(1900),
              lastDate: DateTime(2200),
              initialDateRange: dates,
              builder: (context, child) => Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: 520,
                    maxHeight: 700,
                  ),
                  child: child!,
                ),
              ),
            );
            if (range != null) onDates(range);
          },
          icon: const Icon(Icons.date_range, size: 18),
          label: Text(
            dates == null
                ? 'All dates'
                : '${calendarDate(dates!.start)} — ${calendarDate(dates!.end)}',
          ),
        ),
        if (setName != null || dates != null)
          TextButton.icon(
            onPressed: () {
              onSet(null);
              onDates(null);
            },
            icon: const Icon(Icons.close, size: 18),
            label: const Text('Clear filters'),
          ),
      ],
    ),
  );
}

class Dashboard extends StatefulWidget {
  final List<BoosterEntry> entries;
  final VoidCallback onAdd;
  final ValueChanged<BoosterEntry> onView;
  const Dashboard({
    super.key,
    required this.entries,
    required this.onAdd,
    required this.onView,
  });
  @override
  State<Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<Dashboard> {
  String? setName;
  DateTimeRange? dates;
  @override
  Widget build(BuildContext context) {
    final sets = widget.entries.map((e) => e.setName).toSet().toList()..sort();
    // Preserve the selection after its last entry is deleted or moved to another set.
    if (setName != null && !sets.contains(setName)) {
      sets.add(setName!);
      sets.sort();
    }
    final filtered = EntryFilter(
      setName: setName,
      from: dates?.start,
      to: dates?.end,
    ).apply(widget.entries);
    final stats = VaultStats.from(filtered);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        OpeningFilters(
          sets: sets,
          setName: setName,
          dates: dates,
          onSet: (v) => setState(() => setName = v),
          onDates: (v) => setState(() => dates = v),
        ),
        const SizedBox(height: 24),
        StatGrid(
          children: [
            StatCard(
              label: 'Packs opened',
              value: integerText(stats.packs),
              detail: '${integerText(stats.cards)} playable cards',
              icon: Icons.inventory_2_outlined,
            ),
            StatCard(
              label: 'Total spent',
              value: stats.knownPrices == 0 ? '—' : money(stats.spentCents),
              detail:
                  '${integerText(stats.knownPrices)} of ${integerText(stats.packs)} packs priced • USD',
              icon: Icons.payments_outlined,
            ),
            StatCard(
              label: 'Mythics pulled',
              value: integerText(stats.counts[3]),
              detail: 'The rarest finds in your vault',
              icon: Icons.auto_awesome_outlined,
            ),
            StatCard(
              label: 'Foils pulled',
              value: integerText(stats.counts[4]),
              detail: 'Overlaps playable cards / inserts',
              icon: Icons.flare_outlined,
            ),
            StatCard(
              label: 'Basic lands (L)',
              value: integerText(stats.basicLands),
              detail: 'Included in playable cards',
              icon: Icons.landscape_outlined,
            ),
            StatCard(
              label: 'Tokens / other (T)',
              value: integerText(stats.tokensOther),
              detail: 'Separate from playable cards',
              icon: Icons.token_outlined,
            ),
          ],
        ),
        const SizedBox(height: 24),
        if (filtered.isEmpty)
          VaultEmpty(
            title: widget.entries.isEmpty
                ? 'Every collection starts with a pack'
                : 'No openings in this view',
            message: widget.entries.isEmpty
                ? 'Log your first booster and start building your personal vault.'
                : 'Try another set or date range, or clear the filters.',
            action: FilledButton.icon(
              onPressed: widget.onAdd,
              icon: const Icon(Icons.add),
              label: const Text('Add Booster'),
            ),
          )
        else ...[
          VaultPanel(
            title: 'Playable card distribution',
            subtitle:
                '${integerText(stats.cards)} playable cards • ${integerText(stats.tokensOther)} tokens / other excluded',
            child: Column(
              children: List.generate(playableCounterIndexes.length, (index) {
                final i = playableCounterIndexes[index];
                return DistributionBar(
                  label: rarityLabels[i],
                  count: stats.counts[i],
                  total: stats.cards,
                  color: VaultColors.rarities[i],
                );
              }),
            ),
          ),
          const SizedBox(height: 24),
          VaultPanel(
            title: 'Recent openings',
            subtitle: 'Your latest five openings in this view',
            child: Column(
              children: filtered
                  .take(5)
                  .map(
                    (entry) => OpeningTile(
                      entry: entry,
                      onTap: () => widget.onView(entry),
                    ),
                  )
                  .toList(),
            ),
          ),
        ],
      ],
    );
  }
}

class OpeningTile extends StatelessWidget {
  final BoosterEntry entry;
  final VoidCallback onTap;
  const OpeningTile({super.key, required this.entry, required this.onTap});
  @override
  Widget build(BuildContext context) => RecentOpening(
    set: entry.setName,
    date: entry.openedOn,
    type: entry.boosterType,
    price: entry.priceCents == null
        ? 'Price unknown'
        : money(entry.priceCents!),
    counts: RarityCounts(entry),
    onTap: onTap,
  );
}
