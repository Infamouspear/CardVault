import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:cardvault/data/game_repository.dart';
import 'package:cardvault/data/vault_database.dart';
import 'package:cardvault/models/game_record.dart';
import 'package:cardvault/ui/vcard_booster_form.dart';
import 'package:cardvault/ui/vcard_edition_selector.dart';
import 'package:cardvault/ui/tracker_components.dart';
import 'package:cardvault/ui/game_workspace.dart';

import 'parity_test.dart' show formApp;
import 'helpers.dart';

void main() {
  sqfliteFfiInit();
  test('box label is readable and counts saved openings without exposing IDs or notes', () {
    final box = GameRecord(
      id: 'ef91cddc-private-id',
      kind: 'box',
      set: 'Fractured Paradox',
      edition: 'first',
      date: '2026-12-16',
      packs: 32,
      notes: 'unrelated private notes',
    );
    final opening = GameRecord(
      id: 'opening',
      kind: 'opening',
      set: box.set,
      edition: box.edition,
      date: box.date,
      boxId: box.id,
    );
    final label = purchasedBoxLabel(box, [box, opening]);
    expect(label, contains('First Edition'));
    expect(label, contains('31/32 packs remaining'));
    expect(label, isNot(contains(box.id)));
    expect(label, isNot(contains(box.notes)));
    expect(vcardEditionKey(' LIMITED edition '), 'Limited Edition');
  });
  testWidgets('new purchased box offers only the two editions without typing', (
    t,
  ) async {
    await t.pumpWidget(
      MaterialApp(
        home: GameRecordForm(
          kind: 'box',
          records: const [],
          onSave: (_) async {},
        ),
      ),
    );
    final selector = find.byType(VcardEditionSelector);
    final dropdown = t.widget<DropdownButton<String>>(
      find.descendant(
        of: selector,
        matching: find.byType(DropdownButton<String>),
      ),
    );
    expect(dropdown.items!.map((i) => i.value), [
      '',
      'First Edition',
      'Limited Edition',
    ]);
    expect(find.widgetWithText(TextFormField, 'Edition'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });
  for (final width in [320.0, 1280.0]) {
    testWidgets(
      'saved box appears before entering edition and persists correct link at $width',
      (t) async {
        t.view.physicalSize = Size(width, 900);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        final db = (await t.runAsync(
          () => VaultDatabase.open(
            path: inMemoryDatabasePath,
            factory: databaseFactoryFfi,
          ),
        ))!;
        addTearDown(db.close);
        final repo = GameRepository(db);
        final box = GameRecord(
          id: 'purchased-box',
          kind: 'box',
          set: 'Fractured Paradox',
          edition: width == 320 ? 'First' : 'First Edition',
          date: '2026-12-16',
          packs: 24,
          price: 9999,
        );
        final other = GameRecord(
          id: 'other-set',
          kind: 'box',
          set: 'Rising Stars',
          date: '2026-12-16',
          packs: 24,
        );
        final limited = GameRecord(
          id: 'limited-box',
          kind: 'box',
          set: box.set,
          edition: 'Limited Edition',
          date: '2026-12-16',
          packs: 32,
          price: 0,
        );
        await t.runAsync(() async {
          await repo.save(box);
          await repo.save(other);
          await repo.save(limited);
        });
        await t.pumpWidget(
          formApp(
            VcardBoosterForm(records: [box, other, limited], onSave: repo.save),
          ),
        );
        final setField = find.widgetWithText(
          DropdownButtonFormField<String>,
          'Set',
        );
        t.widget<DropdownButtonFormField<String>>(setField).onChanged!(box.set);
        await t.pumpAndSettle();
        final edition = find.byType(VcardEditionSelector);
        expect(t.widget<VcardEditionSelector>(edition).value, isEmpty);
        final selector = find.widgetWithText(
          DropdownButtonFormField<String>,
          'Purchased box (optional)',
        );
        List<String?> boxValues() => t
            .widget<DropdownButton<String>>(
              find.descendant(
                of: selector,
                matching: find.byType(DropdownButton<String>),
              ),
            )
            .items!
            .map((i) => i.value)
            .toList();
        expect(boxValues(), [null, box.id, limited.id]);
        t.widget<VcardEditionSelector>(edition).onChanged!('Limited Edition');
        await t.pumpAndSettle();
        expect(boxValues(), [null, limited.id]);
        t.widget<VcardEditionSelector>(edition).onChanged!('First Edition');
        await t.pumpAndSettle();
        expect(boxValues(), [null, box.id]);
        await t.ensureVisible(selector);
        await t.pumpAndSettle();
        await t.tap(selector);
        await t.pumpAndSettle();
        await t.tap(find.textContaining('First Edition •').last);
        await t.pumpAndSettle();
        expect(
          vcardEditionKey(t.widget<VcardEditionSelector>(edition).value),
          'First Edition',
        );
        expect(
          t.widget<DropdownButtonFormField<String>>(selector).initialValue,
          box.id,
        );
        t
            .widget<BoosterSaveControls>(find.byType(BoosterSaveControls))
            .onAnother!();
        await settleIo(t);
        final saved = (await t.runAsync(() => repo.load()))!;
        final opening = saved.singleWhere((r) => r.kind == 'opening');
        expect(opening.boxId, box.id);
        expect(opening.edition, box.edition);
        expect(opening.price, isNull);
        expect(GameStats(saved).spent, 9999);
        expect(GameStats(saved).opened(box), 1);
        await t.ensureVisible(edition);
        await t.pumpAndSettle();
        t.widget<VcardEditionSelector>(edition).onChanged!('Limited Edition');
        await t.pumpAndSettle();
        expect(
          t.widget<DropdownButtonFormField<String>>(selector).initialValue,
          isNull,
        );
        expect(boxValues(), [null, limited.id]);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
      },
    );
  }
}
