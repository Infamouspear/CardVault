import 'package:flutter/material.dart';

import 'tracker_components.dart';

import '../models/booster_entry.dart';
import 'components.dart';
import '../data/set_catalog.dart';
import '../models/catalog_set.dart';
import 'set_selector.dart';
import 'theme.dart';

class BoosterForm extends StatefulWidget {
  final BoosterEntry? entry;
  final VoidCallback? onSaved;
  final SetCatalog? catalog;
  final Future<void> Function(BoosterEntry) onSave;
  const BoosterForm({
    super.key,
    this.entry,
    this.onSaved,
    this.catalog,
    required this.onSave,
  });
  @override
  State<BoosterForm> createState() => _BoosterFormState();
}

class _BoosterFormState extends State<BoosterForm> {
  final formKey = GlobalKey<FormState>();
  final customSet = TextEditingController(),
      price = TextEditingController(),
      notes = TextEditingController();
  final counters = List.generate(
    rarityLabels.length,
    (_) => TextEditingController(text: '0'),
  );
  SetChoice? selectedSet;
  String type = boosterTypes.first;
  DateTime opened = DateTime.now();
  bool busy = false;
  String? saveError;
  @override
  void initState() {
    super.initState();
    fill();
  }

  void fill() {
    final e = widget.entry;
    selectedSet = e == null
        ? null
        : SetChoice(
            name: e.setName,
            id: e.scryfallSetId,
            code: e.setCode,
            source: e.setSource,
          );
    customSet.text = e?.setSource == 'custom' ? e!.setName : '';
    type = e?.boosterType ?? boosterTypes.first;
    opened = e == null ? DateTime.now() : DateTime.parse(e.openedOn);
    price.text = e?.priceCents == null ? '' : priceInput(e!.priceCents!);
    notes.text = e?.notes ?? '';
    for (var i = 0; i < rarityLabels.length; i++) {
      counters[i].text = '${e?.counts[i] ?? 0}';
    }
    saveError = null;
  }

  @override
  void dispose() {
    for (final c in [customSet, price, notes, ...counters]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> save({bool another = false}) async {
    if (busy || !formKey.currentState!.validate()) return;
    final now = DateTime.now().toUtc().toIso8601String();
    final entry = BoosterEntry(
      id: widget.entry?.id ?? newEntryId(),
      setName: selectedSet!.source == 'custom'
          ? customSet.text.trim()
          : selectedSet!.name,
      setCode: selectedSet!.code,
      scryfallSetId: selectedSet!.id,
      setSource: selectedSet!.source,
      boosterType: type,
      openedOn: calendarDate(opened),
      priceCents: parsePrice(price.text),
      commons: int.parse(counters[0].text),
      uncommons: int.parse(counters[1].text),
      rares: int.parse(counters[2].text),
      mythics: int.parse(counters[3].text),
      foils: int.parse(counters[4].text),
      basicLands: int.parse(counters[5].text),
      tokensOther: int.parse(counters[6].text),
      notes: notes.text,
      createdAt: widget.entry?.createdAt ?? now,
      updatedAt: now,
    );
    try {
      entry.validate();
    } on FormatException catch (e) {
      setState(() => saveError = e.message);
      return;
    }
    setState(() {
      busy = true;
      saveError = null;
    });
    try {
      await widget.onSave(entry);
      if (!mounted) return;
      if (widget.entry == null) {
        if (another) {
          setState(() {
            for (final c in counters) {
              c.text = '0';
            }
            notes.clear();
            opened = DateTime.now();
          });
        } else {
          setState(fill);
          formKey.currentState!.reset();
          widget.onSaved?.call();
        }
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => saveError =
              'Could not save this opening. Your form is retained. Try again.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget counter(int i) => PullCounter(
    label: rarityLabels[i],
    color: VaultColors.rarities[i],
    controller: counters[i],
    busy: busy,
    onChanged: setState,
  );
  @override
  Widget build(BuildContext context) {
    final total = playableCounterIndexes.fold<int>(
      0,
      (sum, i) => sum + (int.tryParse(counters[i].text) ?? 0),
    );
    final tokens = int.tryParse(counters[6].text) ?? 0;
    final details = VaultPanel(
      title: 'Booster details',
      subtitle: 'One pack. Every pull accounted for.',
      child: Column(
        children: [
          SetSelector(
            value: selectedSet,
            catalog: widget.catalog,
            enabled: !busy,
            onChanged: (choice) => setState(() => selectedSet = choice),
          ),
          if (selectedSet?.source == 'custom') ...[
            const SizedBox(height: 16),
            TextFormField(
              controller: customSet,
              enabled: !busy,
              decoration: const InputDecoration(labelText: 'Custom set name'),
              maxLength: 200,
              validator: (v) =>
                  v == null || v.trim().isEmpty ? 'Enter a set name.' : null,
            ),
          ],
          const SizedBox(height: 20),
          DropdownButtonFormField<String>(
            initialValue: type,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Booster type'),
            items: {
              ...boosterTypes,
              type,
            }.map((t) => DropdownMenuItem(value: t, child: Text(t))).toList(),
            onChanged: busy ? null : (v) => setState(() => type = v!),
          ),
          const SizedBox(height: 20),
          OpeningDateButton(
            value: opened,
            busy: busy,
            onChanged: (date) {
              if (mounted) setState(() => opened = date);
            },
          ),
          const SizedBox(height: 20),
          TrackerPriceInput(controller: price, busy: busy),
        ],
      ),
    );
    final pulls = VaultPanel(
      title: 'The pulls',
      subtitle:
          '${integerText(total)} playable cards • ${integerText(tokens)} tokens / other',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Count every item once under C, U, R, M, L or T. Use L only for L-classified basic lands. Lands printed C/U/R/M stay in that rarity, not L. Tokens, Treasure, emblems and nonstandard inserts belong in T.',
            style: TextStyle(color: VaultColors.muted),
          ),
          const SizedBox(height: 12),
          ...List.generate(rarityLabels.length, counter),
          const Text(
            'Foil overlaps these categories: a foil basic land also counts in L; a foil token also counts in T. Foils never add to card or insert totals.',
            style: TextStyle(color: VaultColors.muted),
          ),
        ],
      ),
    );
    return Form(
      key: formKey,
      child: BoosterPanels(
        details: details,
        pulls: pulls,
        notes: CollectorNotes(controller: notes, busy: busy),
        error: saveError,
        footer: BoosterSaveControls(
          busy: busy,
          editing: widget.entry != null,
          onSave: () => save(),
          onAnother: () => save(another: true),
          onReset: () {
            setState(fill);
            formKey.currentState!.reset();
          },
        ),
      ),
    );
  }
}
