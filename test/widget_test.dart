import 'helpers.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:cardvault/data/vault_database.dart';
import 'package:cardvault/data/booster_repository.dart';
import 'package:cardvault/models/booster_entry.dart';
import 'package:cardvault/main.dart';
import 'package:cardvault/ui/booster_form.dart';
import 'package:cardvault/ui/dashboard.dart';

void main() {
  sqfliteFfiInit();
  for (final size in [
    const Size(2560, 1440),
    const Size(1440, 1000),
    const Size(800, 900),
    const Size(390, 844),
    const Size(320, 700),
  ]) {
    testWidgets('navigation and populated screens fit $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final vault = await tester.runAsync(
        () => VaultDatabase.open(
          path: inMemoryDatabasePath,
          factory: databaseFactoryFfi,
        ),
      );
      final repo = BoosterRepository(vault!);
      addTearDown(() async {
        await vault.close();
      });
      final previousError = FlutterError.onError;
      FlutterError.onError = (details) {
        debugPrint(details.toString());
        previousError?.call(details);
      };
      addTearDown(() => FlutterError.onError = previousError);
      await tester.runAsync(
        () => repo.save(
          BoosterEntry(
            id: 'test',
            setName: 'A very long custom Magic set name that remains legible in narrow windows',
            boosterType: 'Collector Booster',
            openedOn: '2026-11-02',
            priceCents: 0,
            commons: 8,
            uncommons: 3,
            rares: 2,
            mythics: 1,
            foils: 4,
            basicLands: 1,
            tokensOther: 2,
            notes: 'A long note for testing history and details.',
            createdAt: '2026-11-02T12:00:00Z',
            updatedAt: '2026-11-02T12:00:00Z',
          ),
        ),
      );
      await tester.pumpWidget(
        CardVaultApp(
          catalog: await tester.runAsync(() => prepareTestCatalog(vault)),
          repository: repo,
          desktop: size.width >= 800,
        ),
      );
      await settleIo(tester);
      expect(find.byType(Dashboard), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('YOUR PERSONAL VAULT')).dy,
        lessThan(100),
      );
      expect(tester.takeException(), isNull);
      // Select the navigation target outside the scrollable page content.
      for (final label in ['Add Booster', 'History', 'Settings', 'Dashboard']) {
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
  testWidgets(
    'form rejects excess foils and invalid price, saves one real opening',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      BoosterEntry? saved;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: BoosterForm(
                onSave: (e) async {
                  saved = e;
                },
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
      await tester.tap(find.byTooltip('Increase Foil'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Save Booster'));
      await tester.tap(find.text('Save Booster'));
      await tester.pumpAndSettle();
      expect(saved, isNull);
      expect(find.textContaining('cannot exceed'), findsOneWidget);
      await tester.ensureVisible(find.byTooltip('Increase Common'));
      await tester.tap(find.byTooltip('Increase Common'));
      final price = find.widgetWithText(
        TextFormField,
        'Price paid (USD, optional)',
      );
      await tester.enterText(price, '1.999');
      await tester.ensureVisible(find.text('Save Booster'));
      await tester.tap(find.text('Save Booster'));
      await tester.pumpAndSettle();
      expect(saved, isNull);
      await tester.enterText(price, '0');
      await tester.ensureVisible(find.text('Save Booster'));
      await tester.tap(find.text('Save Booster'));
      await tester.pumpAndSettle();
      expect(saved?.priceCents, 0);
      expect(saved?.totalCards, 1);
      expect(saved?.foils, 1);
      expect(saved?.openedOn, calendarDate(DateTime.now()));
      expect(tester.takeException(), isNull);
    },
  );
}
