import 'package:flutter/material.dart';

import '../models/booster_entry.dart';
import 'components.dart';
import 'dashboard.dart';
import 'theme.dart';

class OpeningHistory extends StatefulWidget {
  final List<BoosterEntry> entries;
  final ValueChanged<BoosterEntry> onView, onEdit, onDelete;
  const OpeningHistory({
    super.key,
    required this.entries,
    required this.onView,
    required this.onEdit,
    required this.onDelete,
  });
  @override
  State<OpeningHistory> createState() => _OpeningHistoryState();
}

class _OpeningHistoryState extends State<OpeningHistory> {
  String? setName;
  DateTimeRange? dates;
  String search = '';
  OpeningSort sort = OpeningSort.newest;
  int page = 0;
  static const pageSize = 20;
  @override
  Widget build(BuildContext context) {
    final sets = widget.entries.map((e) => e.setName).toSet().toList()..sort();
    if (setName != null && !sets.contains(setName)) {
      sets.add(setName!);
      sets.sort();
    }
    final matches = EntryFilter(
      search: search,
      setName: setName,
      from: dates?.start,
      to: dates?.end,
      sort: sort,
    ).apply(widget.entries);
    final pages = (matches.length / pageSize).ceil();
    final current = page.clamp(0, pages == 0 ? 0 : pages - 1);
    final rows = matches.skip(current * pageSize).take(pageSize).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          decoration: const InputDecoration(
            labelText: 'Search openings',
            hintText: 'Set, booster type, notes or date',
            prefixIcon: Icon(Icons.search),
          ),
          onChanged: (v) => setState(() {
            search = v;
            page = 0;
          }),
        ),
        const SizedBox(height: 16),
        OpeningFilters(
          sets: sets,
          setName: setName,
          dates: dates,
          onSet: (v) => setState(() {
            setName = v;
            page = 0;
          }),
          onDates: (v) => setState(() {
            dates = v;
            page = 0;
          }),
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: 280,
          child: DropdownButtonFormField<OpeningSort>(
            initialValue: sort,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Sort openings'),
            items: const [
              DropdownMenuItem(
                value: OpeningSort.newest,
                child: Text('Newest first'),
              ),
              DropdownMenuItem(
                value: OpeningSort.oldest,
                child: Text('Oldest first'),
              ),
              DropdownMenuItem(
                value: OpeningSort.setName,
                child: Text('Set name A–Z'),
              ),
              DropdownMenuItem(
                value: OpeningSort.priceHigh,
                child: Text('Price: high to low'),
              ),
              DropdownMenuItem(
                value: OpeningSort.priceLow,
                child: Text('Price: low to high'),
              ),
            ],
            onChanged: (v) => setState(() {
              sort = v!;
              page = 0;
            }),
          ),
        ),
        const SizedBox(height: 20),
        Text(
          '${integerText(matches.length)} openings',
          style: const TextStyle(color: VaultColors.muted),
        ),
        const SizedBox(height: 12),
        if (matches.isEmpty)
          const VaultEmpty(
            title: 'No openings found',
            message: 'Log a booster or adjust your search and filters.',
          )
        else
          LayoutBuilder(
            builder: (context, box) {
              if (box.maxWidth <
                  1050 * (MediaQuery.textScalerOf(context).scale(14) / 14)) {
                return Column(
                  children: rows
                      .map(
                        (entry) => Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: VaultPanel(
                            child: Column(
                              children: [
                                OpeningTile(
                                  entry: entry,
                                  onTap: () => widget.onView(entry),
                                ),
                                if (entry.notes.isNotEmpty)
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: Text(
                                      entry.notes,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: VaultColors.muted,
                                      ),
                                    ),
                                  ),
                                Wrap(
                                  alignment: WrapAlignment.end,
                                  children: [
                                    TextButton.icon(
                                      onPressed: () => widget.onEdit(entry),
                                      icon: const Icon(
                                        Icons.edit_outlined,
                                        size: 18,
                                      ),
                                      label: const Text('Edit'),
                                    ),
                                    TextButton.icon(
                                      onPressed: () => widget.onDelete(entry),
                                      icon: const Icon(
                                        Icons.delete_outline,
                                        size: 18,
                                      ),
                                      label: const Text('Delete'),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      )
                      .toList(),
                );
              }
              return VaultPanel(
                child: SizedBox(
                  width: double.infinity,
                  child: DataTable(
                    horizontalMargin: 0,
                    columnSpacing: 16,
                    dataRowMinHeight: 86,
                    dataRowMaxHeight: 110,
                    headingTextStyle: const TextStyle(
                      color: VaultColors.muted,
                      fontWeight: FontWeight.w500,
                    ),
                    columns: const [
                      DataColumn(label: Text('Opened')),
                      DataColumn(label: Text('Set / booster')),
                      DataColumn(label: Text('Price')),
                      DataColumn(label: Text('Pulls')),
                      DataColumn(label: Text('Actions')),
                    ],
                    rows: rows
                        .map(
                          (entry) => DataRow(
                            cells: [
                              DataCell(
                                Text(entry.openedOn),
                                onTap: () => widget.onView(entry),
                              ),
                              DataCell(
                                SizedBox(
                                  width: (box.maxWidth * .25).clamp(160, 280),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        entry.setName,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        entry.boosterType,
                                        style: const TextStyle(
                                          color: VaultColors.muted,
                                          fontSize: 12,
                                        ),
                                      ),
                                      if (entry.notes.isNotEmpty)
                                        Text(
                                          entry.notes,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: VaultColors.muted,
                                            fontSize: 12,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                onTap: () => widget.onView(entry),
                              ),
                              DataCell(
                                Text(
                                  entry.priceCents == null
                                      ? 'Unknown'
                                      : money(entry.priceCents!),
                                ),
                              ),
                              DataCell(
                                SizedBox(
                                  width: 170,
                                  child: RarityCounts(entry),
                                ),
                              ),
                              DataCell(
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      tooltip: 'View opening',
                                      onPressed: () => widget.onView(entry),
                                      icon: const Icon(
                                        Icons.visibility_outlined,
                                        size: 19,
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: 'Edit opening',
                                      onPressed: () => widget.onEdit(entry),
                                      icon: const Icon(
                                        Icons.edit_outlined,
                                        size: 19,
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: 'Delete opening',
                                      onPressed: () => widget.onDelete(entry),
                                      icon: const Icon(
                                        Icons.delete_outline,
                                        size: 19,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        )
                        .toList(),
                  ),
                ),
              );
            },
          ),
        if (matches.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  tooltip: 'Previous page',
                  onPressed: current == 0
                      ? null
                      : () => setState(() => page = current - 1),
                  icon: const Icon(Icons.chevron_left),
                ),
                Flexible(
                  child: Text(
                    'Page ${current + 1} of $pages • Up to $pageSize per page',
                    textAlign: TextAlign.center,
                  ),
                ),
                IconButton(
                  tooltip: 'Next page',
                  onPressed: current + 1 >= pages
                      ? null
                      : () => setState(() => page = current + 1),
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
