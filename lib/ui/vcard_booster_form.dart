import 'package:flutter/material.dart';

import '../models/booster_entry.dart';
import '../models/game_record.dart';
import 'components.dart';
import 'theme.dart';
import 'tracker_components.dart';
import 'vcard_edition_selector.dart';

/// The same panel layout, counters, price/date inputs and footer as MTG.
class VcardBoosterForm extends StatefulWidget {
  final List<GameRecord> records;
  final GameRecord? entry;
  final Future<void> Function(GameRecord) onSave;
  final VoidCallback? onSaved;
  const VcardBoosterForm({
    super.key,
    required this.records,
    required this.onSave,
    this.entry,
    this.onSaved,
  });
  @override
  State<VcardBoosterForm> createState() => _VcardBoosterFormState();
}

class _VcardBoosterFormState extends State<VcardBoosterForm> {
  final form = GlobalKey<FormState>();
  late String set;
  final edition = TextEditingController(),
      type = TextEditingController(),
      price = TextEditingController(),
      notes = TextEditingController();
  final counters = {
    for (final c in vcardClasses) c: TextEditingController(text: '0'),
  };
  DateTime opened = DateTime.now();
  String? boxId, error;
  bool gold = false, busy = false;
  @override
  void initState() {
    super.initState();
    fill();
  }

  void fill() {
    final r = widget.entry;
    set = r?.set ?? vcardSets.first;
    edition.text = r?.edition ?? '';
    type.text = r?.boosterType ?? 'Booster Pack';
    price.text = r?.price == null ? '' : priceInput(r!.price!);
    notes.text = r?.notes ?? '';
    boxId = r?.boxId;
    gold = r?.gold ?? false;
    opened = r == null ? DateTime.now() : DateTime.parse(r.date);
    for (final c in vcardClasses) {
      counters[c]!.text = '${r?.counts[c] ?? 0}';
    }
    error = null;
  }

  @override
  void dispose() {
    for (final c in [edition, type, price, notes, ...counters.values]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> customSet() async {
    final controller = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Custom / future set'),
        content: TextField(
          controller: controller,
          decoration: const InputDecoration(labelText: 'Set name'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('Use set'),
          ),
        ],
      ),
    );
    if (mounted && value != null && value.isNotEmpty) {
      setState(() {
        set = value;
        boxId = null;
      });
    }
  }

  Future<void> save(bool another) async {
    if (busy || !form.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final old = widget.entry;
      final record = GameRecord(
        id: old?.id,
        createdAt: old?.createdAt,
        kind: 'opening',
        set: set,
        edition: edition.text.trim(),
        boosterType: type.text.trim(),
        date: calendarDate(opened),
        boxId: boxId,
        price: boxId == null ? parsePrice(price.text) : null,
        gold: gold,
        notes: notes.text,
        counts: {for (final c in vcardClasses) c: int.parse(counters[c]!.text)},
        name: old?.name ?? '',
        creator: old?.creator ?? '',
        number: old?.number ?? '',
        classification: old?.classification ?? 'Unclassified',
        finish: old?.finish ?? '',
        variant: old?.variant ?? '',
        baseId: old?.baseId ?? '',
      );
      record.validate();
      await widget.onSave(record);
      if (!mounted) return;
      if (another) {
        setState(() {
          for (final c in counters.values) {
            c.text = '0';
          }
          gold = false;
          notes.clear();
          opened = DateTime.now();
        });
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            another
                ? 'Booster saved. Ready for the next pack.'
                : 'Booster saved to your vault.',
          ),
        ),
      );
      if (!another) widget.onSaved?.call();
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is FormatException ? e.message : 'Could not save this opening. Your form is retained. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final boxes = widget.records
        .where(
          (r) =>
              r.kind == 'box' &&
              r.game == 'vcard' &&
              r.set == set &&
              (edition.text.trim().isEmpty ||
                  vcardEditionKey(r.edition) == vcardEditionKey(edition.text)),
        )
        .toList();
    final total = counters.values.fold<int>(
      0,
      (s, c) => s + (int.tryParse(c.text) ?? 0),
    );
    final details = VaultPanel(
      title: 'Booster details',
      subtitle: 'One pack. Every pull accounted for.',
      child: Column(
        children: [
          DropdownButtonFormField<String>(
            key: ValueKey('set$set'),
            initialValue: set,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Set'),
            items: {...vcardSets, ...widget.records.map((r) => r.set), set}
                .map(
                  (s) => DropdownMenuItem(
                    value: s,
                    child: Text(s, overflow: TextOverflow.ellipsis),
                  ),
                )
                .toList(),
            onChanged: busy
                ? null
                : (v) => setState(() {
                    set = v!;
                    boxId = null;
                  }),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: busy ? null : customSet,
              child: const Text('Custom / future set'),
            ),
          ),
          VcardEditionSelector(
            value: edition.text,
            emptyLabel: 'Any edition / not specified',
            onChanged: busy
                ? null
                : (v) => setState(() {
                    edition.text = v;
                    boxId = null;
                  }),
          ),
          const SizedBox(height: 20),
          TextFormField(
            controller: type,
            enabled: !busy,
            decoration: const InputDecoration(labelText: 'Booster type'),
            validator: (v) =>
                (v ?? '').trim().isEmpty ? 'Enter a booster type.' : null,
          ),
          const SizedBox(height: 20),
          OpeningDateButton(
            value: opened,
            busy: busy,
            onChanged: (v) {
              if (mounted) setState(() => opened = v);
            },
          ),
          const SizedBox(height: 20),
          DropdownButtonFormField<String>(
            key: ValueKey('box$set${edition.text}$boxId'),
            isDense: false,
            itemHeight:
                80 *
                (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(1, 3),
            initialValue: boxes.any((b) => b.id == boxId) ? boxId : null,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'Purchased box (optional)',
              helperText: 'Filtered by set and selected edition. Choosing a box fills its edition.',
              helperMaxLines: 3,
            ),
            items: [
              const DropdownMenuItem<String>(
                value: null,
                child: Text('None / separately purchased'),
              ),
              ...boxes.map(
                (b) => DropdownMenuItem(
                  value: b.id,
                  child: Tooltip(
                    message: purchasedBoxLabel(b, widget.records),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          b.set,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          '${vcardEditionKey(b.edition).isEmpty ? 'Edition not specified' : vcardEditionKey(b.edition)} • ${(b.packs - GameStats(widget.records).opened(b)).clamp(0, b.packs)}/${b.packs} packs left',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          'Purchased ${b.date}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            color: VaultColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
            onChanged: busy
                ? null
                : (v) => setState(() {
                    boxId = v;
                    if (v != null) {
                      edition.text = boxes
                          .singleWhere((b) => b.id == v)
                          .edition;
                    }
                  }),
          ),
          const SizedBox(height: 20),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Gold pack'),
            value: gold,
            onChanged: busy ? null : (v) => setState(() => gold = v!),
          ),
          const SizedBox(height: 20),
          if (boxId == null)
            TrackerPriceInput(controller: price, busy: busy)
          else
            const Text(
              'Included in box purchase. No additional spending is recorded.',
              style: TextStyle(color: VaultColors.muted),
            ),
        ],
      ),
    );
    final pulls = VaultPanel(
      title: 'The pulls',
      subtitle: '${integerText(total)} cards recorded in this opening',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Count each physical card once under its vCard classification. Use Unclassified when unsure. Individual ownership is tracked separately.',
            style: TextStyle(color: VaultColors.muted),
          ),
          const SizedBox(height: 12),
          ...List.generate(
            vcardClasses.length,
            (i) => PullCounter(
              label: vcardClasses[i],
              color: vcardColors[i],
              controller: counters[vcardClasses[i]]!,
              busy: busy,
              onChanged: setState,
            ),
          ),
        ],
      ),
    );
    return Form(
      key: form,
      child: BoosterPanels(
        details: details,
        pulls: pulls,
        notes: CollectorNotes(controller: notes, busy: busy),
        error: error,
        footer: BoosterSaveControls(
          busy: busy,
          editing: widget.entry != null,
          onSave: () => save(false),
          onAnother: () => save(true),
          onReset: () => setState(fill),
        ),
      ),
    );
  }
}
