import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/card_inspection.dart';
import '../models/collection_card.dart';
import '../data/card_inspection_repository.dart';
import 'theme.dart';
import 'tracker_components.dart';

class InspectionArtwork extends StatelessWidget {
  final InspectionItem item;
  final CardInspectionRepository repository;
  final bool missing;
  const InspectionArtwork({
    super.key,
    required this.item,
    required this.repository,
    this.missing = false,
  });
  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: .716,
    child: FutureBuilder<Uint8List?>(
      future: repository.image(
        item.id,
        sourceId: item.simulator?['id'] as String?,
      ),
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.data == null) {
          return const ColoredBox(
            color: VaultColors.sidebar,
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.style_outlined,
                    size: 48,
                    color: VaultColors.muted,
                  ),
                  SizedBox(height: 12),
                  Text('Artwork not cached', textAlign: TextAlign.center),
                ],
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
                  .2126,
                  .7152,
                  .0722,
                  0,
                  0,
                  .2126,
                  .7152,
                  .0722,
                  0,
                  0,
                  .2126,
                  .7152,
                  .0722,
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
    ),
  );
}

class CardInspection extends StatefulWidget {
  final List<InspectionItem> items;
  final int initialIndex;
  final CardInspectionRepository repository;
  const CardInspection({
    super.key,
    required this.items,
    required this.initialIndex,
    required this.repository,
  });
  @override
  State<CardInspection> createState() => _CardInspectionState();
}

class _CardInspectionState extends State<CardInspection> {
  late List<InspectionItem> items = [...widget.items];
  late int index = widget.initialIndex;
  final extras = <String, List<CollectionCard>>{};
  final drafts = <String, int>{};
  final changedCards = <String, CollectionCard>{};
  final count = TextEditingController(text: '0');
  String edition = '', finish = '', error = '';
  bool busy = false, changed = false;
  InspectionItem get item => items[index];
  List<CollectionCard> get variants => [
    ...item.variants,
    ...extras[item.id] ?? [],
  ];
  CollectionCard? get selected {
    for (final c in variants) {
      if (c.edition == edition && c.finish == finish) return c;
    }
    return null;
  }

  int quantity(CollectionCard c) => drafts[c.variantId] ?? c.quantity;
  @override
  void initState() {
    super.initState();
    selectInitial();
  }

  @override
  void dispose() {
    count.dispose();
    super.dispose();
  }

  void selectInitial() {
    final rows = variants;
    final c =
        rows.where((c) => quantity(c) > 0).firstOrNull ?? rows.firstOrNull;
    edition = c?.edition ?? '';
    finish = c?.finish ?? '';
    count.text = '${c == null ? 0 : quantity(c)}';
  }

  void selectSafely(VoidCallback action) {
    try {
      stash();
      action();
    } catch (e) {
      setState(
        () => error = e is FormatException
            ? e.message
            : 'Could not switch version.',
      );
    }
  }

  void chooseEdition(String value) {
    setState(() {
      edition = value;
      final rows = variants.where((c) => c.edition == value);
      finish = rows.any((c) => c.finish == finish)
          ? finish
          : rows.firstOrNull?.finish ?? '';
      count.text = '${selected == null ? 0 : quantity(selected!)}';
    });
  }

  void chooseFinish(String value) {
    setState(() {
      finish = value;
      count.text = '${quantity(selected!)}';
    });
  }

  void stash() {
    final c = selected;
    if (c == null) return;
    final value = int.tryParse(count.text);
    if (value == null || value < 0 || value > 10000000000) {
      throw const FormatException('Enter a valid whole-number quantity.');
    }
    if (value != c.quantity || drafts.containsKey(c.variantId)) {
      drafts[c.variantId] = value;
      changedCards[c.variantId] = c;
    }
  }

  void navigate(int delta) {
    if (busy) return;
    try {
      stash();
      setState(() {
        index = (index + delta) % items.length;
        error = '';
        selectInitial();
      });
    } catch (e) {
      setState(() => error = (e as FormatException).message);
    }
  }

  Future<void> close() async {
    if (busy) return;
    try {
      stash();
    } catch (_) {}
    if (drafts.isNotEmpty) {
      final discard = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Discard unsaved quantities?'),
          content: const Text('Your saved collection has not changed.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Keep editing'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Discard'),
            ),
          ],
        ),
      );
      if (discard != true) return;
    }
    if (mounted) Navigator.pop(context, changed);
  }

  Future<void> save() async {
    if (busy) return;
    try {
      stash();
    } catch (e) {
      setState(() => error = (e as FormatException).message);
      return;
    }
    setState(() => busy = true);
    try {
      await widget.repository.collection.quantities({
        for (final e in drafts.entries) changedCards[e.key]!: e.value,
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is FormatException
              ? e.message
              : 'Could not save. Quantities were retained for retry.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> observed() async {
    final current = item;
    var ed = ['First Edition', 'Limited Edition', 'Unlimited'].contains(edition)
            ? edition
            : 'First Edition',
        fi = 'Regular';
    final custom = TextEditingController();
    final result = await showDialog<List<String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          title: const Text('Record observed physical version'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Choose only details you observed on your physical card. This does not verify official availability or completeness.',
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: ed,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Edition'),
                    items: [
                      for (final e in [
                        'First Edition',
                        'Limited Edition',
                        'Unlimited',
                      ])
                        DropdownMenuItem(value: e, child: Text(e)),
                    ],
                    onChanged: (v) => update(() => ed = v!),
                  ),
                  DropdownButtonFormField<String>(
                    initialValue: fi,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Finish'),
                    items: [
                      for (final f in [
                        'Regular',
                        'Holographic',
                        'Other observed finish',
                      ])
                        DropdownMenuItem(value: f, child: Text(f)),
                    ],
                    onChanged: (v) => update(() => fi = v!),
                  ),
                  if (fi == 'Other observed finish')
                    TextField(
                      controller: custom,
                      decoration: const InputDecoration(
                        labelText: 'Exact observed finish',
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
              onPressed: () => Navigator.pop(ctx, [
                ed,
                fi == 'Other observed finish' ? custom.text.trim() : fi,
              ]),
              child: const Text('Use observed version'),
            ),
          ],
        ),
      ),
    );
    if (result == null || !mounted) return;
    try {
      final existing = variants
          .where((c) => c.edition == result[0] && c.finish == result[1])
          .firstOrNull;
      CollectionCard card;
      if (existing != null) {
        card = existing;
      } else if (current.simulator != null) {
        card = widget.repository.sourceVariant(
          current.simulator!,
          edition: result[0],
          finish: result[1],
          setName: current.setName,
          metadata: current.metadata,
        );
      } else {
        final base = current.variants.first;
        card = physicalVariantFromBase(base, current.id, result[0], result[1]);
      }
      stash();
      setState(() {
        if (existing == null) {
          extras.putIfAbsent(current.id, () => []).add(card);
          drafts[card.variantId] = card.quantity;
          changedCards[card.variantId] = card;
        }
        edition = card.edition;
        finish = card.finish;
        count.text = '${quantity(card)}';
        error = '';
      });
    } catch (e) {
      setState(
        () => error = e is FormatException
            ? e.message
            : 'Could not record this version.',
      );
    }
  }

  Future<void> editMetadata() async {
    final fields = {
      for (final k in [
        'element',
        'description',
        'artist',
        'collector_number',
        'official_url',
        'reference',
      ])
        k: TextEditingController(text: '${item.metadata[k] ?? ''}'),
    };
    var verified = item.metadata['verified'] == true;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          title: const Text('Card details and source'),
          content: SizedBox(
            width: 480,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Enter details from an authorized export or your own source verification. Simulator artwork does not verify physical finishes.',
                  ),
                  for (final e in fields.entries)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: TextField(
                        controller: e.value,
                        maxLines: e.key == 'description' ? 4 : 1,
                        decoration: InputDecoration(
                          labelText: e.key.replaceAll('_', ' '),
                        ),
                      ),
                    ),
                  CheckboxListTile(
                    value: verified,
                    title: const Text(
                      'I verified these details against the reference',
                    ),
                    onChanged: (v) => update(() => verified = v!),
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
                for (final e in fields.entries) e.key: e.value.text.trim(),
                'verified': verified,
              }),
              child: const Text('Save card details'),
            ),
          ],
        ),
      ),
    );
    if (result == null || !mounted) return;
    try {
      final data = {
        ...item.metadata,
        ...result,
        'physical_variants': item.metadata['physical_variants'] ?? [],
        'availability_complete':
            item.metadata['availability_complete'] ?? false,
      };
      await widget.repository.saveMetadata(item.id, data);
      final old = item;
      setState(() {
        items[index] = InspectionItem(
          id: old.id,
          name: old.name,
          setName: old.setName,
          classification: old.classification,
          variants: old.variants,
          simulator: old.simulator,
          metadata: data,
          verifiedIds: old.verifiedIds,
          complete: old.complete,
        );
        changed = true;
      });
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is FormatException
              ? e.message
              : 'Could not save details.',
        );
      }
    }
  }

  Widget heading(String text) => Padding(
    padding: const EdgeInsets.only(top: 22, bottom: 8),
    child: Text(
      text,
      style: const TextStyle(
        color: VaultColors.muted,
        fontSize: 12,
        letterSpacing: 1.0,
      ),
    ),
  );
  Widget tag(
    String text, {
    required bool owned,
    required bool selected,
    required VoidCallback onTap,
  }) => Semantics(
    selected: selected,
    button: true,
    label: '$text, ${owned ? 'owned' : 'zero saved copies'}',
    child: OutlinedButton(
      style: OutlinedButton.styleFrom(
        backgroundColor: owned
            ? VaultColors.gold.withValues(alpha: .2)
            : VaultColors.sidebar,
        foregroundColor: owned ? VaultColors.hoverGold : VaultColors.muted,
        side: BorderSide(
          color: selected ? VaultColors.hoverGold : VaultColors.border,
          width: selected ? 2 : 1,
        ),
      ),
      onPressed: busy ? null : onTap,
      child: Text(text),
    ),
  );
  Widget artwork() => Column(
    children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Stack(
          alignment: Alignment.center,
          children: [
            InspectionArtwork(
              item: item,
              repository: widget.repository,
              missing: false,
            ),
            if (items.length > 1) ...[
              Align(
                alignment: Alignment.centerLeft,
                child: IconButton.filledTonal(
                  tooltip: 'Previous card',
                  onPressed: busy ? null : () => navigate(-1),
                  icon: const Icon(Icons.chevron_left),
                ),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: IconButton.filledTonal(
                  tooltip: 'Next card',
                  onPressed: busy ? null : () => navigate(1),
                  icon: const Icon(Icons.chevron_right),
                ),
              ),
            ],
          ],
        ),
      ),
      heading('EDITION'),
      Wrap(
        alignment: WrapAlignment.center,
        spacing: 10,
        runSpacing: 8,
        children: [
          for (final e in {
            ...variants.map((c) => c.edition),
            if (item.metadata['verified'] == true)
              ...List<String>.from(item.metadata['editions'] as List? ?? []),
          })
            tag(
              e,
              owned: variants.any((c) => c.edition == e && c.quantity > 0),
              selected: edition == e,
              onTap: () => selectSafely(() => chooseEdition(e)),
            ),
        ],
      ),
      if (variants.isEmpty)
        const Text(
          'No verified physical editions yet',
          style: TextStyle(color: VaultColors.muted),
        ),
    ],
  );
  Widget information() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        item.name.toUpperCase(),
        style: const TextStyle(
          fontSize: 28,
          fontWeight: FontWeight.w700,
          color: VaultColors.text,
        ),
      ),
      const SizedBox(height: 8),
      Text(
        '${item.classification.isEmpty ? 'Classification unverified' : item.classification} • ${item.pl.isEmpty ? 'PL not verified' : 'PL ${item.pl}'}',
        style: const TextStyle(color: VaultColors.muted),
      ),
      heading('ELEMENT'),
      Row(
        children: [
          Icon(
            switch (item.element.toLowerCase()) {
              'water' => Icons.water_drop_outlined,
              'fire' => Icons.local_fire_department_outlined,
              'electric' => Icons.bolt,
              'grass' => Icons.eco_outlined,
              _ => Icons.help_outline,
            },
            size: 20,
            color: VaultColors.gold,
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              item.element.isEmpty
                  ? 'Not verified'
                  : item.element.toUpperCase(),
            ),
          ),
        ],
      ),
      heading('SET'),
      Text(item.setName),
      if (item.simulator != null)
        const Text(
          'Set association from simulator • unverified physical checklist',
          style: TextStyle(color: VaultColors.muted, fontSize: 12),
        ),
      heading('FINISHES · OWNERSHIP'),
      Wrap(
        spacing: 10,
        runSpacing: 8,
        children: [
          for (final c in variants.where((c) => c.edition == edition))
            tag(
              '${c.finish}${item.verifiedIds.contains(c.variantId) ? '' : ' · observed'}',
              owned: c.quantity > 0,
              selected: finish == c.finish,
              onTap: () => selectSafely(() => chooseFinish(c.finish)),
            ),
        ],
      ),
      if (!variants.any((c) => c.edition == edition))
        const Text(
          'Finish availability not verified for this edition. Record a version you physically observed.',
        ),
      if (selected case final c?) ...[
        const SizedBox(height: 16),
        Text(
          item.verifiedIds.contains(c.variantId)
              ? (c.quantity > 0
                    ? 'Owned • verified available variant'
                    : 'Missing • verified available variant')
              : 'Observed version • official availability unverified',
          style: TextStyle(
            color: c.quantity > 0 ? VaultColors.hoverGold : VaultColors.muted,
          ),
        ),
        heading('OWNED COPIES'),
        PullCounter(
          label: 'Quantity owned',
          maximum: (c.quantity + 100000).clamp(100000, 10000000000),
          color: VaultColors.gold,
          controller: count,
          busy: busy,
          onChanged: (fn) {
            setState(fn);
          },
        ),
        if (int.tryParse(count.text) != c.quantity)
          const Text(
            'Quantity changes are unsaved.',
            style: TextStyle(color: VaultColors.warning),
          ),
      ],
      TextButton.icon(
        onPressed: busy ? null : observed,
        icon: const Icon(Icons.add),
        label: const Text('Record observed edition / finish'),
      ),
      Text(
        item.complete
            ? '${item.verifiedOwned} / ${item.verifiedIds.length} verified physical variants owned'
            : 'Variant checklist incomplete • completion provisional',
        style: const TextStyle(color: VaultColors.muted, fontSize: 12),
      ),
      heading('DESCRIPTION'),
      SelectableText(
        item.description.isEmpty
            ? 'Printed effects have not been verified.'
            : item.description,
      ),
      heading('ILLUSTRATOR'),
      Text(item.artist.isEmpty ? 'Not verified' : item.artist),
      const SizedBox(height: 20),
      const Divider(),
      ExpansionTile(
        tilePadding: EdgeInsets.zero,
        title: const Text(
          'Source and verification',
          style: TextStyle(fontSize: 13),
        ),
        children: [
          SelectableText(
            '${item.metadata['verified'] == true ? 'Verified reference' : 'Unverified catalog details'}: ${item.metadata['reference'] ?? 'No verified reference supplied'}\nCatalog scope: ${item.id}\n${item.simulator == null ? '' : 'Simulator identity: ${item.simulator!['id']}'}',
            style: const TextStyle(fontSize: 12, color: VaultColors.muted),
          ),
        ],
      ),
      TextButton(
        onPressed: busy ? null : editMetadata,
        child: const Text('Card details / source verification'),
      ),
      if (error.isNotEmpty)
        Text(error, style: const TextStyle(color: VaultColors.error)),
    ],
  );
  Widget actionButtons() => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      const SizedBox(height: 16),
      SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          onPressed: '${item.metadata['official_url'] ?? ''}'.isEmpty
              ? null
              : () async {
                  await launchUrl(
                    Uri.parse(item.metadata['official_url'] as String),
                    mode: LaunchMode.externalApplication,
                  );
                },
          icon: const Icon(Icons.open_in_new),
          label: const Text('Visit Official Card Page'),
        ),
      ),
      const SizedBox(height: 12),
      SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          onPressed: busy
              ? null
              : selected == null && drafts.isEmpty
              ? observed
              : save,
          icon: const Icon(Icons.check),
          label: Text(
            item.quantity > 0 ? 'Update Collection' : 'Add to Collection',
          ),
        ),
      ),
    ],
  );
  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context), mobile = size.width < 760;
    final content = Focus(
      autofocus: true,
      onKeyEvent: (node, event) {
        if (event is! KeyDownEvent) return KeyEventResult.ignored;
        final focus = FocusManager.instance.primaryFocus?.context;
        if (focus?.findAncestorWidgetOfExactType<EditableText>() != null) {
          return KeyEventResult.ignored;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
          navigate(-1);
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
          navigate(1);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: Column(
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'CARDVAULT · COLLECTION',
                  style: TextStyle(
                    color: VaultColors.gold,
                    fontSize: 11,
                    letterSpacing: 1,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Close inspection',
                onPressed: busy ? null : close,
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          if (busy) const LinearProgressIndicator(),
          Expanded(
            child: mobile
                ? SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        artwork(),
                        const SizedBox(height: 28),
                        information(),
                      ],
                    ),
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 5,
                        child: SingleChildScrollView(
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 420),
                              child: artwork(),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 40),
                      Expanded(
                        flex: 5,
                        child: Column(
                          children: [
                            Expanded(
                              child: SingleChildScrollView(
                                child: information(),
                              ),
                            ),
                            actionButtons(),
                          ],
                        ),
                      ),
                    ],
                  ),
          ),
          if (mobile) actionButtons(),
        ],
      ),
    );
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) close();
      },
      child: Dialog(
        insetPadding: EdgeInsets.all(mobile ? 8 : 28),
        backgroundColor: VaultColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1120),
          child: SizedBox(
            height: size.height * (mobile ? 0.98 : 0.90),
            child: Padding(
              padding: EdgeInsets.all(mobile ? 16 : 28),
              child: content,
            ),
          ),
        ),
      ),
    );
  }
}
