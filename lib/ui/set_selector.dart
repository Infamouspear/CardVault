import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/set_catalog.dart';
import '../models/catalog_set.dart';
import 'components.dart';
import 'theme.dart';

class SetSelector extends StatelessWidget {
  final SetChoice? value;
  final bool enabled;
  final SetCatalog? catalog;
  final ValueChanged<SetChoice> onChanged;
  const SetSelector({
    super.key,
    required this.value,
    required this.onChanged,
    this.catalog,
    this.enabled = true,
  });
  Future<void> open(BuildContext context) async {
    try {
      final fallback = catalog == null
          ? decodeSetCatalog(
              await rootBundle.loadString('assets/catalog/scryfall-sets.json'),
            )
          : <CatalogSet>[];
      if (!context.mounted) return;
      final choice = await showDialog<SetChoice>(
        context: context,
        builder: (_) => _SetPicker(catalog: catalog, fallback: fallback),
      );
      if (choice != null) onChanged(choice);
    } catch (_) {
      if (context.mounted) {
        notify(
          context,
          'The set catalog could not be loaded. You can still enter a custom set.',
          error: true,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => FormField<SetChoice>(
    key: ValueKey('${value?.source}:${value?.id}:${value?.name}'),
    initialValue: value,
    validator: (_) =>
        value == null ? 'Select an MTG set or enter a custom set.' : null,
    builder: (field) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          onTap: enabled ? () => open(context) : null,
          borderRadius: BorderRadius.circular(10),
          child: Semantics(
            button: true,
            label: 'MTG set',
            child: InputDecorator(
              decoration: InputDecoration(
                labelText: 'MTG set',
                errorText: field.errorText,
                enabled: enabled,
                suffixIcon: const Icon(Icons.search),
              ),
              child: Text(
                value == null
                    ? 'Search by name or code'
                    : value!.source == 'custom'
                    ? 'Custom set'
                    : '${value!.name}${value!.code == null ? '' : ' (${value!.code!.toUpperCase()})'}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: enabled ? () => onChanged(SetChoice.custom) : null,
            child: const Text('Enter custom set'),
          ),
        ),
        if (value?.source == 'legacy')
          const Text(
            'Saved name kept as recorded. Select a catalog match if you know it.',
            style: TextStyle(color: VaultColors.muted, fontSize: 12),
          ),
      ],
    ),
  );
}

class _SetPicker extends StatefulWidget {
  final SetCatalog? catalog;
  final List<CatalogSet> fallback;
  const _SetPicker({required this.catalog, required this.fallback});
  @override
  State<_SetPicker> createState() => _SetPickerState();
}

class _SetPickerState extends State<_SetPicker> {
  String query = '';
  final scroll = ScrollController();
  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Dialog(
    insetPadding: const EdgeInsets.all(16),
    child: SizedBox(
      width: 560,
      height: (MediaQuery.sizeOf(context).height * .8).clamp(280, 620),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Choose an MTG set',
                    style: TextStyle(fontSize: 20),
                  ),
                ),
                IconButton(
                  tooltip: 'Close set catalog',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Search sets by name or code',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (v) {
                setState(() => query = v);
                if (scroll.hasClients) scroll.jumpTo(0);
              },
            ),
            const SizedBox(height: 12),
            Expanded(
              child: ListenableBuilder(
                listenable: widget.catalog ?? const AlwaysStoppedAnimation(0),
                builder: (context, _) {
                  final all = widget.catalog?.sets ?? widget.fallback;
                  final results = searchSets(all, query);
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${integerCount(results.length)} of ${integerCount(all.length)} sets • Available offline',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: VaultColors.muted,
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Expanded(
                        child: results.isEmpty
                            ? const Center(
                                child: Text(
                                  'No matching sets. Try another name/code or enter a custom set.',
                                ),
                              )
                            : Scrollbar(
                                controller: scroll,
                                child: ListView.builder(
                                  controller: scroll,
                                  itemCount: results.length,
                                  itemBuilder: (context, index) {
                                    final set = results[index];
                                    return ListTile(
                                      key: ValueKey(set.id),
                                      title: Text(
                                        set.name,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      subtitle: Text(
                                        '${set.code.toUpperCase()} • ${set.releasedAt ?? 'Date unknown'} • ${set.setType.replaceAll('_', ' ')}${set.digital ? ' • Digital' : ''}',
                                      ),
                                      onTap: () => Navigator.pop(
                                        context,
                                        SetChoice.catalog(set),
                                      ),
                                    );
                                  },
                                ),
                              ),
                      ),
                    ],
                  );
                },
              ),
            ),
            const Divider(),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextButton(
                    onPressed: () => Navigator.pop(context, SetChoice.custom),
                    child: const Text(
                      'Enter custom set',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                if (widget.catalog != null)
                  ListenableBuilder(
                    listenable: widget.catalog!,
                    builder: (context, _) => IconButton(
                      tooltip: widget.catalog!.refreshing
                          ? 'Refreshing catalog'
                          : 'Refresh catalog',
                      onPressed: widget.catalog!.refreshing
                          ? null
                          : () async {
                              final changed = await widget.catalog!.refresh(
                                manual: true,
                              );
                              if (context.mounted) {
                                notify(
                                  context,
                                  changed
                                      ? 'Set catalog refreshed.'
                                      : widget.catalog!.lastError ?? 'Catalog is current or refresh is cooling down.',
                                );
                              }
                            },
                      icon: const Icon(Icons.refresh, size: 18),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

String integerCount(int n) =>
    n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');

class CatalogSettings extends StatelessWidget {
  final SetCatalog catalog;
  const CatalogSettings({super.key, required this.catalog});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: catalog,
    builder: (context, _) => VaultPanel(
      title: 'MTG set catalog',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${integerCount(catalog.sets.length)} sets available offline • ${catalog.source == 'bundled' ? 'Bundled Scryfall snapshot' : 'Cached from Scryfall'}',
          ),
          const SizedBox(height: 8),
          Text(
            catalog.lastSuccess == null
                ? 'No online refresh yet. The bundled catalog includes historical sets.'
                : 'Last refreshed: ${catalog.lastSuccess!.toLocal().toString().split('.').first}',
            style: const TextStyle(color: VaultColors.muted),
          ),
          if (catalog.unmatched > 0)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                '${catalog.unmatched} saved set names remain unmatched. Their opening records are preserved. You can choose a catalog set when editing.',
              ),
            ),
          const SizedBox(height: 12),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('Automatic catalog updates'),
            subtitle: const Text(
              'Check weekly while the app is open. Offline logging always stays available.',
            ),
            value: catalog.automatic,
            onChanged: (value) async {
              try {
                await catalog.setAutomatic(value);
              } catch (_) {
                if (context.mounted) {
                  notify(
                    context,
                    'Could not save this preference.',
                    error: true,
                  );
                }
              }
            },
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: catalog.refreshing
                ? null
                : () async {
                    final changed = await catalog.refresh(manual: true);
                    if (context.mounted) {
                      notify(
                        context,
                        changed
                            ? 'Set catalog refreshed.'
                            : catalog.lastError ?? 'Catalog is current or refresh is cooling down.',
                      );
                    }
                  },
            icon: catalog.refreshing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh),
            label: Text(
              catalog.refreshing ? 'Refreshing…' : 'Refresh set catalog',
            ),
          ),
          if (catalog.lastError != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                catalog.lastError!,
                style: const TextStyle(color: VaultColors.warning),
              ),
            ),
          const SizedBox(height: 16),
          const SelectableText(
            'Set metadata by Scryfall • https://scryfall.com\nOnly set metadata is downloaded. No individual cards or artwork.',
            style: TextStyle(color: VaultColors.muted, fontSize: 12),
          ),
        ],
      ),
    ),
  );
}
