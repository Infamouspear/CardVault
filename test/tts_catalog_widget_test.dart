import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:cardvault/data/vault_database.dart';
import 'package:cardvault/data/tts_catalog_store.dart';
import 'package:cardvault/models/tts_catalog.dart';
import 'package:cardvault/ui/tts_catalog_gallery.dart';
import 'package:cardvault/ui/theme.dart';

import 'helpers.dart';
import 'tts_catalog_test.dart' show ttsFixture;

void main() {
  sqfliteFfiInit();
  for (final width in [320.0, 1100.0]) {
    testWidgets(
      'simulator search and source details fit $width without physical ownership',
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
        final store = TtsCatalogStore(db);
        await tester.runAsync(
          () => store.apply(TtsCatalog.parse(jsonEncode(ttsFixture()))),
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: collectorTheme(),
            home: TtsCatalogGallery(store: store),
          ),
        );
        await settleIo(tester);
        await tester.enterText(find.byType(TextField), '1233');
        tester.testTextInput.hide();
        await tester.pumpAndSettle();
        expect(find.textContaining('1 source identities'), findsOneWidget);
        await tester.ensureVisible(find.text('Alana QA'));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Alana QA'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Alana QA'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Simulator CardID 1233'), findsOneWidget);
        expect(
          find.textContaining('Physical collector number'),
          findsOneWidget,
        );
        expect(find.textContaining('Column 3, row 3'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
