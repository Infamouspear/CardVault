import 'helpers.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:cardvault/data/vault_database.dart';
import 'package:cardvault/data/booster_repository.dart';
import 'package:cardvault/models/booster_entry.dart';
import 'package:cardvault/main.dart';
import 'package:cardvault/ui/booster_form.dart';

void main() {
  sqfliteFfiInit();
  testWidgets(
    'edit and confirmed deletion update persisted data and visible totals',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final db = await tester.runAsync(
        () => VaultDatabase.open(
          path: inMemoryDatabasePath,
          factory: databaseFactoryFfi,
        ),
      );
      addTearDown(() => db!.close());
      final repo = BoosterRepository(db!);
      await tester.runAsync(
        () => repo.save(
          const BoosterEntry(
            id: 'fixture',
            setName: 'Foundations',
            boosterType: 'Play Booster',
            openedOn: '2026-11-02',
            priceCents: 599,
            commons: 10,
            uncommons: 3,
            rares: 1,
            mythics: 0,
            foils: 1,
            basicLands: 2,
            tokensOther: 3,
            notes: 'Fixture',
            createdAt: '2026-11-02T12:00:00Z',
            updatedAt: '2026-11-02T12:00:00Z',
          ),
        ),
      );
      await tester.pumpWidget(
        CardVaultApp(
          catalog: await tester.runAsync(() => prepareTestCatalog(db)),
          repository: repo,
          desktop: true,
        ),
      );
      await settleIo(tester);
      expect(find.text('\$5.99'), findsWidgets);
      await tester.tap(find.byTooltip('History'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Edit opening'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Price paid (USD, optional)'),
        '9.99',
      );
      await tester.tap(find.byTooltip('Increase Mythic Rare'));
      await tester.ensureVisible(find.byTooltip('Increase Basic Land (L)'));
      await tester.tap(find.byTooltip('Increase Basic Land (L)'));
      await tester.ensureVisible(find.byTooltip('Increase Token / Other (T)'));
      await tester.tap(find.byTooltip('Increase Token / Other (T)'));
      await tester.ensureVisible(find.text('Save Changes'));
      await tester.tap(find.text('Save Changes'));
      await settleIo(tester);
      final updated = await tester.runAsync(repo.load);
      expect(updated!.single.priceCents, 999);
      expect(updated.single.mythics, 1);
      expect(updated.single.basicLands, 3);
      expect(updated.single.tokensOther, 4);
      await tester.tap(find.byTooltip('Dashboard'));
      await tester.pumpAndSettle();
      expect(find.text('\$9.99'), findsWidgets);
      expect(find.text('18 playable cards'), findsOneWidget);
      await tester.tap(find.byTooltip('History'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Delete opening'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Keep opening'));
      await tester.pumpAndSettle();
      expect((await tester.runAsync(repo.load))!.length, 1);
      await tester.tap(find.byTooltip('Delete opening'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete opening'));
      await settleIo(tester);
      expect(await tester.runAsync(repo.load), isEmpty);
      await tester.tap(find.byTooltip('Dashboard'));
      await tester.pumpAndSettle();
      expect(find.text('0 playable cards'), findsOneWidget);
      expect(find.text('Every collection starts with a pack'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('save failure retains form and offers retry', (tester) async {
    tester.view.physicalSize = const Size(1200, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: BoosterForm(
              onSave: (_) async => throw StateError('disk unavailable'),
            ),
          ),
        ),
      ),
    );
    await openSetSearch(tester);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Search sets by name or code'),
      'tla',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Avatar: The Last Airbender').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Save Booster'));
    await tester.tap(find.text('Save Booster'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Your form is retained'), findsOneWidget);
    expect(find.text('Avatar: The Last Airbender (TLA)'), findsOneWidget);
    expect(find.text('Save Booster'), findsOneWidget);
  });
}
