import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:cardvault/data/vault_database.dart';
import 'package:cardvault/ui/set_selector.dart';
import 'package:cardvault/ui/booster_form.dart';
import 'package:cardvault/ui/theme.dart';
import 'package:cardvault/models/catalog_set.dart';
import 'package:cardvault/models/booster_entry.dart';

import 'helpers.dart';

void main() {
  sqfliteFfiInit();
  for (final width in [1000.0, 390.0, 320.0]) {
    testWidgets(
      'catalog search is compact and local at $width with keyboard and large text',
      (tester) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final db = await tester.runAsync(
          () => VaultDatabase.open(
            path: inMemoryDatabasePath,
            factory: databaseFactoryFfi,
          ),
        );
        final catalog = await tester.runAsync(() => prepareTestCatalog(db!));
        addTearDown(() async {
          catalog!.dispose();
          await db!.close();
        });
        SetChoice? choice;
        await tester.pumpWidget(
          MaterialApp(
            theme: collectorTheme(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(1.5),
                viewInsets: const EdgeInsets.only(bottom: 280),
              ),
              child: child!,
            ),
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(16),
                child: SetSelector(
                  value: null,
                  catalog: catalog,
                  onChanged: (v) => choice = v,
                ),
              ),
            ),
          ),
        );
        await openSetSearch(tester);
        final search = find.widgetWithText(
          TextField,
          'Search sets by name or code',
        );
        await tester.enterText(search, 'LeA');
        await tester.pumpAndSettle();
        expect(find.text('Limited Edition Alpha'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Limited Edition Alpha'));
        await tester.pumpAndSettle();
        expect(choice!.code, 'lea');
        expect(choice!.id, '288bd996-960e-448b-a187-9504c1930c2c');
        expect(choice!.source, 'catalog');
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets('custom set path remains available without catalog or internet', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    BoosterEntry? saved;
    await tester.pumpWidget(
      MaterialApp(
        theme: collectorTheme(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: BoosterForm(
              onSave: (entry) async {
                saved = entry;
              },
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Enter custom set'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Custom set name'),
      'My custom MTG set',
    );
    await tester.ensureVisible(find.text('Save Booster'));
    await tester.tap(find.text('Save Booster'));
    await tester.pumpAndSettle();
    expect(saved!.setName, 'My custom MTG set');
    expect(saved!.setSource, 'custom');
    expect(saved!.scryfallSetId, isNull);
  });
}
