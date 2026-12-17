import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:cardvault/data/vault_database.dart';
import 'package:cardvault/data/booster_repository.dart';
import 'package:cardvault/data/game_repository.dart';
import 'package:cardvault/main.dart';
import 'package:cardvault/models/game_record.dart';
import 'package:cardvault/ui/vcard_booster_form.dart';
import 'package:cardvault/ui/vcard_edition_selector.dart';
import 'package:cardvault/ui/tracker_components.dart';
import 'package:cardvault/ui/vault_shell.dart';
import 'package:cardvault/ui/theme.dart';

import 'helpers.dart';

Future<void> reveal(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
}

PullCounter counter(WidgetTester t, String label) => t.widget<PullCounter>(
  find.byWidgetPredicate((w) => w is PullCounter && w.label == label),
);
Widget formApp(Widget child) => MaterialApp(
  theme: collectorTheme(),
  home: Scaffold(
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: child,
    ),
  ),
);

void main() {
  sqfliteFfiInit();
  for (final width in [320.0, 1280.0]) {
    testWidgets(
      'all twelve shared counters and booster panels work at $width',
      (t) async {
        t.view.physicalSize = Size(width, 900);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        await t.pumpWidget(
          formApp(VcardBoosterForm(records: const [], onSave: (_) async {})),
        );
        final details = find.text('Booster details'),
            pulls = find.text('The pulls');
        if (width >= 850) {
          expect(t.getTopLeft(details).dy, t.getTopLeft(pulls).dy);
          expect(t.getTopLeft(pulls).dx, greaterThan(t.getTopLeft(details).dx));
        } else {
          expect(t.getTopLeft(pulls).dy, greaterThan(t.getTopLeft(details).dy));
        }
        expect(find.byType(PullCounter), findsNWidgets(12));
        for (final label in vcardClasses) {
          final minus = find.byTooltip('Decrease $label'),
              plus = find.byTooltip('Increase $label');
          await reveal(t, minus);
          await t.tap(minus);
          await t.pump();
          expect(counter(t, label).controller.text, '0');
          await t.tap(plus);
          await t.pump();
          await t.tap(plus);
          await t.pump();
          expect(counter(t, label).controller.text, '2');
          await t.tap(minus);
          await t.pump();
          expect(counter(t, label).controller.text, '1');
        }
        expect(t.takeException(), isNull);
      },
    );
  }
  testWidgets(
    'Save and Add Another retains metadata, resets pulls/gold/notes, and suppresses duplicate submission',
    (t) async {
      final gate = Completer<void>(), saved = <GameRecord>[];
      var completed = 0;
      await t.pumpWidget(
        formApp(
          VcardBoosterForm(
            records: const [],
            onSave: (r) async {
              saved.add(r);
              await gate.future;
            },
            onSaved: () => completed++,
          ),
        ),
      );
      t
          .widget<VcardEditionSelector>(find.byType(VcardEditionSelector))
          .onChanged!('First Edition');
      await t.pump();
      await t.enterText(
        find.widgetWithText(TextFormField, 'Booster type'),
        'Special Booster',
      );
      await reveal(
        t,
        find.widgetWithText(TextFormField, 'Price paid (USD, optional)'),
      );
      await t.enterText(
        find.widgetWithText(TextFormField, 'Price paid (USD, optional)'),
        '5.99',
      );
      await reveal(t, find.text('Gold pack'));
      await t.tap(find.text('Gold pack'));
      await t.pump();
      await reveal(t, find.byTooltip('Increase Paradox'));
      await t.tap(find.byTooltip('Increase Paradox'));
      await t.pump();
      await reveal(t, find.widgetWithText(TextFormField, 'Notes (optional)'));
      await t.enterText(
        find.widgetWithText(TextFormField, 'Notes (optional)'),
        'Lucky pack',
      );
      FocusManager.instance.primaryFocus?.unfocus();
      await t.pumpAndSettle();
      await reveal(t, find.text('Save & Add Another'));
      final controls = t.widget<BoosterSaveControls>(
        find.byType(BoosterSaveControls),
      );
      controls.onAnother!();
      controls.onAnother!();
      await t.pump();
      expect(saved.length, 1);
      expect(saved.single.counts['Paradox'], 1);
      expect(saved.single.gold, isTrue);
      expect(saved.single.price, 599);
      gate.complete();
      await t.pumpAndSettle();
      expect(completed, 0);
      expect(counter(t, 'Paradox').controller.text, '0');
      final edition = t.widget<VcardEditionSelector>(
        find.byType(VcardEditionSelector),
      );
      expect(edition.value, 'First Edition');
      expect(
        t
            .widget<TextFormField>(
              find.widgetWithText(TextFormField, 'Booster type'),
            )
            .controller!
            .text,
        'Special Booster',
      );
      expect(
        t
            .widget<TextFormField>(
              find.widgetWithText(TextFormField, 'Price paid (USD, optional)'),
            )
            .controller!
            .text,
        '5.99',
      );
      expect(
        t
            .widget<TextFormField>(
              find.widgetWithText(TextFormField, 'Notes (optional)'),
            )
            .controller!
            .text,
        isEmpty,
      );
      expect(
        t.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
        isFalse,
      );
      t.widget<BoosterSaveControls>(find.byType(BoosterSaveControls)).onSave();
      await t.pumpAndSettle();
      expect(saved.length, 2);
      expect(saved.last.id, isNot(saved.first.id));
      expect(saved.last.cardCount, 0);
      expect(saved.last.set, saved.first.set);
      expect(completed, 1);
    },
  );
  testWidgets(
    'box link survives Save and Add Another and updates spending once',
    (t) async {
      final db = await t.runAsync(
        () => VaultDatabase.open(
          path: inMemoryDatabasePath,
          factory: databaseFactoryFfi,
        ),
      );
      addTearDown(() => db!.close());
      final repo = GameRepository(db!);
      final box = GameRecord(
        id: 'box-for-ui',
        kind: 'box',
        set: 'Divine Chaos',
        date: '2026-12-03',
        packs: 2,
        price: 1001,
      );
      await t.runAsync(() => repo.save(box));
      await t.pumpWidget(
        formApp(
          VcardBoosterForm(
            records: [box],
            onSave: (r) async {
              await repo.save(r);
            },
          ),
        ),
      );
      final input = find.widgetWithText(
        DropdownButtonFormField<String>,
        'Purchased box (optional)',
      );
      t.widget<DropdownButtonFormField<String>>(input).onChanged!(box.id);
      await t.pump();
      t
          .widget<BoosterSaveControls>(find.byType(BoosterSaveControls))
          .onAnother!();
      await settleIo(t);
      expect(
        t.widget<DropdownButtonFormField<String>>(input).initialValue,
        box.id,
      );
      t
          .widget<BoosterSaveControls>(find.byType(BoosterSaveControls))
          .onAnother!();
      await settleIo(t);
      final rows = await t.runAsync(() => repo.load());
      expect(GameStats(rows!).spent, 1001);
      expect(GameStats(rows).opened(box), 2);
      expect(
        rows
            .where((r) => r.kind == 'opening')
            .every((r) => r.boxId == box.id && r.price == null),
        isTrue,
      );
    },
  );
  testWidgets(
    'game switching shares shell, charts and recents, and preserves current navigation',
    (t) async {
      t.view.physicalSize = const Size(1280, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final db = await t.runAsync(
        () => VaultDatabase.open(
          path: inMemoryDatabasePath,
          factory: databaseFactoryFfi,
        ),
      );
      addTearDown(() => db!.close());
      final repo = GameRepository(db!);
      await t.runAsync(
        () => repo.save(
          GameRecord(
            id: 'chart-opening',
            kind: 'opening',
            set: 'Divine Chaos',
            date: '2026-12-03',
            counts: {'Rare': 1, 'Support': 3},
            price: 0,
            gold: true,
          ),
        ),
      );
      await t.runAsync(
        () => repo.save(
          GameRecord(
            kind: 'card',
            set: 'Divine Chaos',
            date: '2026-12-03',
            name: 'Owned separately',
            quantity: 50,
          ),
        ),
      );
      await t.pumpWidget(
        CardVaultApp(
          repository: BoosterRepository(db),
          catalog: await t.runAsync(() => prepareTestCatalog(db)),
          desktop: true,
        ),
      );
      await settleIo(t);
      expect(find.byType(VaultShell), findsOneWidget);
      await t.tap(find.byType(TcgMenu));
      await t.pumpAndSettle();
      await t.tap(find.text('vCard').last);
      await settleIo(t);
      expect(find.byType(VaultShell), findsOneWidget);
      expect(find.text('YOUR PERSONAL VAULT'), findsOneWidget);
      final bars = t.widgetList<DistributionBar>(find.byType(DistributionBar));
      expect(bars.singleWhere((b) => b.label == 'Rare').count, 1);
      expect(bars.singleWhere((b) => b.label == 'Rare').total, 4);
      expect(find.byType(RecentOpening), findsOneWidget);
      await t.tap(find.byTooltip('Add Booster'));
      await t.pumpAndSettle();
      expect(find.byType(PullCounter), findsNWidgets(12));
      await t.tap(find.byType(TcgMenu));
      await t.pumpAndSettle();
      await t.tap(find.text('Magic: The Gathering').last);
      await settleIo(t);
      expect(find.byType(PullCounter), findsNWidgets(7));
      expect(find.byType(VaultShell), findsOneWidget);
      await t.tap(find.byTooltip('Collection'));
      await settleIo(t);
      await t.tap(find.byType(TcgMenu));
      await t.pumpAndSettle();
      await t.tap(find.text('vCard').last);
      await settleIo(t);
      expect(find.textContaining('50 owned copies'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.tap(find.byType(TcgMenu));
      await t.pumpAndSettle();
      await t.tap(find.text('Magic: The Gathering').last);
      await settleIo(t);
      expect(find.text('Add Card • Scryfall search'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
}
