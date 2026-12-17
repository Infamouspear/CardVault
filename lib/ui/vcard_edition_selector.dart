import 'package:flutter/material.dart';

import '../models/game_record.dart';

const vcardEditions = ['First Edition', 'Limited Edition'];

/// Compare labels without rewriting historical records or associations.
String vcardEditionKey(String value) {
  final key = value.trim().toLowerCase().replaceAll(RegExp(r'[\s_-]+'), '');
  if (['first', 'firstedition', '1st', '1stedition'].contains(key)) {
    return vcardEditions.first;
  }
  if (['limited', 'limitededition'].contains(key)) {
    return vcardEditions.last;
  }
  return value.trim();
}

String purchasedBoxLabel(GameRecord box, List<GameRecord> records) {
  final opened = records
      .where((r) => r.kind == 'opening' && r.boxId == box.id)
      .length;
  final edition = vcardEditionKey(box.edition);
  return '${box.set} • ${edition.isEmpty ? 'Edition not specified' : edition} • ${(box.packs - opened).clamp(0, box.packs)}/${box.packs} packs remaining • ${box.date}';
}

class VcardEditionSelector extends StatelessWidget {
  final String value, emptyLabel;
  final ValueChanged<String>? onChanged;
  const VcardEditionSelector({
    super.key,
    required this.value,
    required this.onChanged,
    this.emptyLabel = 'Not specified',
  });
  @override
  Widget build(BuildContext context) {
    final current = vcardEditionKey(value);
    return DropdownButtonFormField<String>(
      key: ValueKey('vcard-edition-$value'),
      initialValue: current,
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'Edition'),
      items: [
        DropdownMenuItem(value: '', child: Text(emptyLabel)),
        for (final e in vcardEditions)
          DropdownMenuItem(value: e, child: Text(e)),
        if (current.isNotEmpty && !vcardEditions.contains(current))
          DropdownMenuItem(
            value: current,
            child: Text(
              'Saved edition: $current',
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: onChanged == null ? null : (v) => onChanged!(v!),
    );
  }
}
