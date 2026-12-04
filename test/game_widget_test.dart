import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:cardvault/data/vault_database.dart';
import 'package:cardvault/data/game_repository.dart';
import 'package:cardvault/models/game_record.dart';
import 'package:cardvault/ui/game_workspace.dart';
import 'package:cardvault/ui/theme.dart';

import 'helpers.dart';

void main() {
  sqfliteFfiInit();
  for (final size in [
    const Size(320, 700),
    const Size(390, 844),
    const Size(1100, 850),
  ]) {
    testWidgets('vCard saved dashboard history and gallery fit $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final db = await tester.runAsync(
        () => VaultDatabase.open(
          path: inMemoryDatabasePath,
          factory: databaseFactoryFfi,
        ),
      );
      addTearDown(() async {
        await db?.close();
      });
      final repo = GameRepository(db!);
      await tester.runAsync(() async {
        await repo.save(
          GameRecord(
            id: 'box',
            kind: 'box',
            set: 'Fractured Paradox',
            date: '2026-12-03',
            packs: 24,
            price: 10000,
          ),
        );
        await repo.save(
          GameRecord(
            id: 'pack',
            kind: 'opening',
            set: 'Fractured Paradox',
            date: '2026-12-03',
            boxId: 'box',
            gold: true,
            counts: {'Rare': 2, 'Uncommon': 4},
          ),
        );
        await repo.save(
          GameRecord(
            kind: 'card',
            set: 'Fractured Paradox',
            date: '2026-12-03',
            openingId: 'pack',
            name: 'Manually recorded card',
            number: '1',
            quantity: 3,
            finish: 'Holographic',
            classification: 'Rare',
          ),
        );
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: collectorTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(size.width == 390 ? 1.5 : 1),
            ),
            child: child!,
          ),
          home: GameWorkspace(
            repository: repo,
            onMtg: (_) {},
            desktop: size.width >= 800,
            settings: () => const Text('Settings'),
          ),
        ),
      );
      await settleIo(tester);
      expect(find.textContaining('Known spending'), findsOneWidget);
      expect(tester.takeException(), isNull);
      for (final label in [
        'History',
        'Collection',
        'Boxes',
        'Add Booster',
        'Dashboard',
      ]) {
        await tester.tap(
          size.width < 800
              ? find.widgetWithText(NavigationDestination, label)
              : find.byTooltip(label),
        );
        await tester.pumpAndSettle();
        // Framework reports layout errors with widget diagnostics.
      }
      await tester.tap(
        size.width < 800
            ? find.widgetWithText(NavigationDestination, 'Collection')
            : find.byTooltip('Collection'),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Manually recorded card'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('3 owned'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(db.close);
    });
  }
  testWidgets(
    'manual card form saves real metadata and quantity without inferred catalog data',
    (tester) async {
      GameRecord? saved;
      await tester.pumpWidget(
        MaterialApp(
          theme: collectorTheme(),
          home: GameRecordForm(
            kind: 'card',
            records: const [],
            onSave: (r) async {
              saved = r;
            },
          ),
        ),
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Card name'),
        'Printed name',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Creator / VTuber (optional)'),
        'Printed creator',
      );
      await tester.scrollUntilVisible(
        find.widgetWithText(TextFormField, 'Quantity owned'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Quantity owned'),
        '4',
      );
      await tester.scrollUntilVisible(
        find.widgetWithText(FilledButton, 'Save'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      FocusManager.instance.primaryFocus?.unfocus();
      tester.testTextInput.hide();
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      expect(saved!.name, 'Printed name');
      expect(saved!.quantity, 4);
      expect(saved!.catalogId, isNull);
      expect(saved!.price, isNull);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('Save and Add Another persists one pack then resets counters', (
    tester,
  ) async {
    final saved = <GameRecord>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: collectorTheme(),
        home: GameRecordForm(
          kind: 'opening',
          records: const [],
          onSave: (r) async {
            saved.add(r);
          },
        ),
      ),
    );
    await tester.scrollUntilVisible(
      find.byTooltip('Increase Rare'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byTooltip('Increase Rare'));
    await tester.pump();
    await tester.tap(find.byTooltip('Increase Rare'));
    await tester.pump();
    await tester.scrollUntilVisible(
      find.widgetWithText(OutlinedButton, 'Save & Add Another'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Save & Add Another'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save & Add Another'));
    await tester.pumpAndSettle();
    expect(saved.single.counts['Rare'], 2);
    expect(saved.single.packs, 1);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Save & Add Another'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save & Add Another'));
    await tester.pumpAndSettle();
    expect(saved.length, 2);
    expect(saved.last.cardCount, 0);
    expect(saved.last.id, isNot(saved.first.id));
  });
}
