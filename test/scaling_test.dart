import 'helpers.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:cardvault/data/vault_database.dart';
import 'package:cardvault/data/booster_repository.dart';
import 'package:cardvault/models/booster_entry.dart';
import 'package:cardvault/main.dart';
import 'package:cardvault/ui/dashboard.dart';

void main() {
  sqfliteFfiInit();
  for (final size in [
    const Size(1440, 1000),
    const Size(800, 900),
    const Size(390, 844),
  ]) {
    testWidgets('150 percent text fits all screens at $size', (tester) async {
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
      addTearDown(() => db!.close());
      final repo = BoosterRepository(db!);
      await tester.runAsync(
        () => repo.save(
          const BoosterEntry(
            id: 'scale',
            setName: 'A long MTG set name for accessible large text',
            boosterType: 'Collector Booster',
            openedOn: '2026-11-02',
            priceCents: 999999999999,
            commons: 9999,
            uncommons: 9999,
            rares: 9999,
            mythics: 9999,
            foils: 9999,
            basicLands: 9999,
            tokensOther: 9999,
            notes: 'Large collection',
            createdAt: '2026-11-02T12:00:00Z',
            updatedAt: '2026-11-02T12:00:00Z',
          ),
        ),
      );
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(size: size, textScaler: TextScaler.linear(1.5)),
          child: CardVaultApp(
            catalog: await tester.runAsync(() => prepareTestCatalog(db)),
            repository: repo,
            desktop: size.width >= 800,
          ),
        ),
      );
      await settleIo(tester);
      expect(
        MediaQuery.textScalerOf(tester.element(find.byType(Dashboard)))
            .scale(10),
        15,
      );
      expect(tester.takeException(), isNull);
      for (final label in ['Add Booster', 'History', 'Settings']) {
        final nav = size.width < 800
            ? find.descendant(
                of: find.byType(NavigationBar),
                matching: find.text(label),
              )
            : find.byTooltip(label);
        await tester.tap(nav);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$label at $size');
      }
      await tester.pumpWidget(const SizedBox());
    });
  }
}
