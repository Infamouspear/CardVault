import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/booster_entry.dart';
import 'components.dart';
import 'theme.dart';

class PullCounter extends StatelessWidget {
  final String label;
  final Color color;
  final TextEditingController controller;
  final bool busy;
  final int maximum;
  final void Function(VoidCallback) onChanged;
  const PullCounter({
    super.key,
    required this.label,
    required this.color,
    required this.controller,
    required this.onChanged,
    this.busy = false,
    this.maximum = 9999,
  });
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final small = box.maxWidth < 300;
      final row = Row(
        children: [
          Container(
            width: 8,
            height: 30,
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          const SizedBox(width: 10),
          if (!small) Expanded(child: Text(label)),
          IconButton(
            tooltip: 'Decrease $label',
            onPressed: busy
                ? null
                : () => onChanged(() {
                    controller.text =
                        '${((int.tryParse(controller.text) ?? 0) - 1).clamp(0, maximum)}';
                  }),
            icon: const Icon(Icons.remove_circle_outline),
          ),
          Flexible(
            flex: small ? 1 : 0,
            child: SizedBox(
              width: small ? null : 72,
              child: Semantics(
                label: '$label count',
                child: TextFormField(
                  controller: controller,
                  enabled: !busy,
                  textAlign: TextAlign.center,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(maximum.toString().length),
                  ],
                  decoration: InputDecoration(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 14,
                    ),
                    semanticCounterText: label,
                  ),
                  onChanged: (_) => onChanged(() {}),
                  validator: (v) =>
                      int.tryParse(v ?? '') == null ? 'Required' : null,
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Increase $label',
            onPressed: busy
                ? null
                : () => onChanged(() {
                    controller.text =
                        '${((int.tryParse(controller.text) ?? 0) + 1).clamp(0, maximum)}';
                  }),
            icon: const Icon(Icons.add_circle_outline),
          ),
        ],
      );
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: small
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [Text(label), row],
              )
            : row,
      );
    },
  );
}

class BoosterPanels extends StatelessWidget {
  final Widget details, pulls, notes, footer;
  final String? error;
  const BoosterPanels({
    super.key,
    required this.details,
    required this.pulls,
    required this.notes,
    required this.footer,
    this.error,
  });
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      LayoutBuilder(
        builder: (context, box) => box.maxWidth >= 850
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: details),
                  const SizedBox(width: 20),
                  Expanded(child: pulls),
                ],
              )
            : Column(children: [details, const SizedBox(height: 20), pulls]),
      ),
      const SizedBox(height: 20),
      notes,
      if (error != null)
        Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Semantics(
            liveRegion: true,
            child: Text(
              error!,
              style: const TextStyle(color: VaultColors.error),
            ),
          ),
        ),
      const SizedBox(height: 20),
      footer,
    ],
  );
}

class CollectorNotes extends StatelessWidget {
  final TextEditingController controller;
  final bool busy;
  const CollectorNotes({
    super.key,
    required this.controller,
    this.busy = false,
  });
  @override
  Widget build(BuildContext context) => VaultPanel(
    title: 'Collector’s notes',
    child: TextFormField(
      controller: controller,
      enabled: !busy,
      minLines: 2,
      maxLines: 5,
      maxLength: 4000,
      decoration: const InputDecoration(
        labelText: 'Notes (optional)',
        hintText: 'A memorable pull, a gift, a lucky pack…',
      ),
    ),
  );
}

class OpeningDateButton extends StatelessWidget {
  final DateTime value;
  final ValueChanged<DateTime> onChanged;
  final bool busy;
  const OpeningDateButton({
    super.key,
    required this.value,
    required this.onChanged,
    this.busy = false,
  });
  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: OutlinedButton.icon(
      onPressed: busy
          ? null
          : () async {
              final date = await showDatePicker(
                context: context,
                initialDate: value,
                firstDate: DateTime(1900),
                lastDate: DateTime(2200),
              );
              if (date != null) onChanged(date);
            },
      icon: const Icon(Icons.calendar_today_outlined, size: 18),
      label: Text('Opened ${calendarDate(value)}'),
    ),
  );
}

class TrackerPriceInput extends StatelessWidget {
  final TextEditingController controller;
  final bool busy;
  const TrackerPriceInput({
    super.key,
    required this.controller,
    this.busy = false,
  });
  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    enabled: !busy,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    decoration: const InputDecoration(
      labelText: 'Price paid (USD, optional)',
      prefixText: '\$ ',
      helperText: 'Leave blank if unknown. Enter 0 for a free pack.',
    ),
    validator: (v) {
      try {
        parsePrice(v ?? '');
        return null;
      } on FormatException {
        return 'Enter an amount such as 5.99 (up to 2 decimals).';
      }
    },
  );
}

class BoosterSaveControls extends StatelessWidget {
  final bool busy, editing;
  final VoidCallback onSave;
  final VoidCallback? onAnother, onReset;
  const BoosterSaveControls({
    super.key,
    required this.busy,
    required this.onSave,
    this.editing = false,
    this.onAnother,
    this.onReset,
  });
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 12,
    runSpacing: 12,
    children: [
      FilledButton.icon(
        onPressed: busy ? null : onSave,
        icon: busy
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.check),
        label: Text(
          busy
              ? 'Saving…'
              : editing
              ? 'Save Changes'
              : 'Save Booster',
        ),
      ),
      if (!editing && onAnother != null)
        OutlinedButton(
          onPressed: busy ? null : onAnother,
          child: const Text('Save & Add Another'),
        ),
      if (onReset != null)
        OutlinedButton(
          onPressed: busy ? null : onReset,
          child: Text(editing ? 'Reset changes' : 'Clear form'),
        ),
    ],
  );
}

class StatGrid extends StatelessWidget {
  final List<Widget> children;
  const StatGrid({super.key, required this.children});
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final maxColumns = box.maxWidth >= 1000
          ? 4
          : box.maxWidth >= 550
          ? 2
          : 1;
      final rows = (children.length / maxColumns).ceil();
      return Column(
        children: List.generate(rows, (row) {
          final start = row * maxColumns;
          final count = (children.length - start).clamp(0, maxColumns);
          final width = (box.maxWidth - (count - 1) * 16) / count;
          return Padding(
            padding: EdgeInsets.only(bottom: row == rows - 1 ? 0 : 16),
            child: Wrap(
              spacing: 16,
              runSpacing: 16,
              children: children
                  .skip(start)
                  .take(count)
                  .map((c) => SizedBox(width: width, child: c))
                  .toList(),
            ),
          );
        }),
      );
    },
  );
}

class DistributionBar extends StatelessWidget {
  final String label;
  final int count, total;
  final Color color;
  const DistributionBar({
    super.key,
    required this.label,
    required this.count,
    required this.total,
    required this.color,
  });
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Column(
      children: [
        Row(
          children: [
            Expanded(child: Text(label)),
            Text(integerText(count)),
            const SizedBox(width: 16),
            Text(
              total == 0
                  ? '0%'
                  : '${(count * 100 / total).toStringAsFixed(1)}%',
              style: const TextStyle(color: VaultColors.muted),
            ),
          ],
        ),
        const SizedBox(height: 9),
        LinearProgressIndicator(
          value: total == 0 ? 0 : count / total,
          color: color,
          backgroundColor: VaultColors.sidebar,
          minHeight: 7,
          borderRadius: BorderRadius.circular(4),
        ),
      ],
    ),
  );
}

class RecentOpening extends StatelessWidget {
  final String set, date, type, price;
  final Widget counts;
  final bool gold;
  final VoidCallback onTap;
  const RecentOpening({
    super.key,
    required this.set,
    required this.date,
    required this.type,
    required this.price,
    required this.counts,
    required this.onTap,
    this.gold = false,
  });
  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: const EdgeInsets.symmetric(vertical: 8),
    onTap: onTap,
    title: Text(set, maxLines: 2, overflow: TextOverflow.ellipsis),
    subtitle: Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$date • $type${gold ? ' • Gold pack' : ''}',
            style: const TextStyle(color: VaultColors.muted),
          ),
          const SizedBox(height: 8),
          counts,
          const SizedBox(height: 8),
          Text(price),
        ],
      ),
    ),
    trailing: const Icon(Icons.chevron_right, color: VaultColors.gold),
  );
}

const vcardColors = [
  Color(0xFFAEB9C4),
  Color(0xFFD5B65C),
  Color(0xFF9B8BD0),
  Color(0xFFE0C38B),
  Color(0xFF83AF91),
  Color(0xFFC87542),
  Color(0xFF95A7C2),
  Color(0xFFD08DAA),
  Color(0xFF70B7B4),
  Color(0xFFB9A380),
  Color(0xFF869CDA),
  Color(0xFF84909B),
];
