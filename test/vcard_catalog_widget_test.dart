import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:cardvault/data/vault_database.dart';
import 'package:cardvault/data/vcard_catalog_store.dart';
import 'package:cardvault/ui/vcard_catalog_manager.dart';
import 'package:cardvault/ui/theme.dart';

import 'helpers.dart';

void main() {
  sqfliteFfiInit();
  for (final width in [320.0, 1100.0]) {
    testWidgets(
      'manual catalog preview applies without adding ownership at $width',
      (tester) async {
        tester.view.physicalSize = Size(width, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final db = (await tester.runAsync(
          () => VaultDatabase.open(
            path: inMemoryDatabasePath,
            factory: databaseFactoryFfi,
          ),
        ))!;
        addTearDown(db.close);
        final store = VcardCatalogStore(db);
        await tester.pumpWidget(
          MaterialApp(
            theme: collectorTheme(),
            home: VcardCatalogManager(store: store),
          ),
        );
        await settleIo(tester);
        await tester.ensureVisible(find.text('Add catalog variant'));
        await tester.tap(find.text('Add catalog variant'));
        await tester.pump(const Duration(milliseconds: 400));
        for (final e in {
          'name': 'Alana QA fixture',
          'collector_number': '001a',
          'edition': 'First Edition',
          'finish': 'Regular',
        }.entries) {
          final field = find.byKey(ValueKey('catalog-${e.key}'));
          await tester.ensureVisible(field);
          await tester.enterText(field, e.value);
        }
        await tester.tap(find.text('Preview'));
        await settleIo(tester);
        expect(find.textContaining('1 new'), findsOneWidget);
        await tester.ensureVisible(find.text('Apply catalog changes'));
        await tester.tap(find.text('Apply catalog changes'));
        await settleIo(tester);
        final cards = await tester.runAsync(
          () => store.collection.load('vcard'),
        );
        expect(cards!.single.number, '001a');
        expect(cards.single.quantity, 0);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
