import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:cardvault/data/card_catalog.dart';
import 'package:cardvault/data/collection_repository.dart';
import 'package:cardvault/data/vault_database.dart';
import 'package:cardvault/ui/collection_gallery.dart';
import 'package:cardvault/ui/theme.dart';

import 'helpers.dart';
import 'collection_test.dart' show printing, checklist;

class OfflineImages extends CardImageCache {
  OfflineImages() : super(Directory.systemTemp);
  @override
  Future<File?> image(String url) async => null;
}

void main() {
  sqfliteFfiInit();
  for (final width in [320.0, 1100.0]) {
    testWidgets(
      'collection gallery filters, verified completion and finish details fit $width',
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
        addTearDown(() => db.close());
        final repo = CollectionRepository(db);
        final cards = ScryfallCardProvider.decodeCard(printing());
        await tester.runAsync(() async {
          await repo.cache(cards, checklist: checklist(cards));
          await repo.quantity(cards.first, 3);
        });
        await tester.pumpWidget(
          MaterialApp(
            theme: collectorTheme(),
            builder: (c, child) => MediaQuery(
              data: MediaQuery.of(
                c,
              ).copyWith(textScaler: TextScaler.linear(width == 320 ? 1.5 : 1)),
              child: child!,
            ),
            home: Scaffold(
              body: SingleChildScrollView(
                child: CollectionGallery(
                  game: 'mtg',
                  repository: repo,
                  imageCache: OfflineImages(),
                ),
              ),
            ),
          ),
        );
        await settleIo(tester);
        expect(tester.takeException(), isNull);
        await tester.ensureVisible(
          find.widgetWithText(
            DropdownButtonFormField<String>,
            'Collection set',
          ),
        );
        await tester.tap(
          find.widgetWithText(
            DropdownButtonFormField<String>,
            'Collection set',
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Test set').last);
        await tester.pumpAndSettle();
        expect(find.textContaining('Base identities: 1/1'), findsOneWidget);
        expect(
          find.textContaining('Master printing/finish variants: 1/2'),
          findsOneWidget,
        );
        await tester.ensureVisible(
          find.widgetWithText(DropdownButtonFormField<String>, 'View'),
        );
        await tester.tap(
          find.widgetWithText(DropdownButtonFormField<String>, 'View'),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('All Variants').last);
        await tester.pumpAndSettle();
        expect(find.byType(CardArtwork), findsNWidgets(2));
        // Scryfall artwork remains unaltered; missing status uses a neutral frame/badge.
        expect(
          find.descendant(
            of: find.byType(CardArtwork),
            matching: find.byType(ColorFiltered),
          ),
          findsNothing,
        );
        expect(find.text('Missing'), findsWidgets);
        await tester.ensureVisible(
          find.widgetWithText(DropdownButtonFormField<String>, 'Ownership'),
        );
        await tester.tap(
          find.widgetWithText(DropdownButtonFormField<String>, 'Ownership'),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Duplicate').last);
        await tester.pumpAndSettle();
        expect(find.byType(CardArtwork), findsOneWidget);
        await tester.ensureVisible(find.byType(CardArtwork));
        await tester.tap(find.byType(CardArtwork));
        await settleIo(tester);
        expect(find.text('Exact finish'), findsOneWidget);
        expect(find.text('Printing / alternate artwork'), findsOneWidget);
        await tester.ensureVisible(find.byTooltip('Decrease Quantity owned'));
        await tester.tap(find.byTooltip('Decrease Quantity owned'));
        await tester.pump();
        await tester.tap(find.text('Save quantity'));
        await settleIo(tester);
        final stored = await tester.runAsync(() => repo.load('mtg'));
        expect(
          stored!
              .firstWhere((c) => c.variantId == cards.first.variantId)
              .quantity,
          2,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets(
    'manual vCard quantity uses plus/minus and remains unverified, independent of boosters',
    (tester) async {
      tester.view.physicalSize = const Size(1100, 1000);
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
      final repo = CollectionRepository(db);
      await tester.pumpWidget(
        MaterialApp(
          theme: collectorTheme(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: CollectionGallery(
                game: 'vcard',
                repository: repo,
                imageCache: OfflineImages(),
              ),
            ),
          ),
        ),
      );
      await settleIo(tester);
      expect(
        find.textContaining('No authorized complete catalog'),
        findsOneWidget,
      );
      await tester.tap(find.text('Add manual card'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Name'),
        'Test creator card',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Set'),
        'Fractured Paradox',
      );
      await tester.ensureVisible(find.widgetWithText(TextFormField, 'Edition'));
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Edition'),
        'Unlimited',
      );
      await tester.ensureVisible(find.widgetWithText(TextFormField, 'Finish'));
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Finish'),
        'Holographic',
      );
      await tester.ensureVisible(find.byTooltip('Increase Copies to add'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Increase Copies to add'));
      await tester.pump();
      await tester.tap(find.text('Add Card'));
      await settleIo(tester);
      final cards = await tester.runAsync(() => repo.load('vcard'));
      expect(cards!.single.quantity, 2);
      expect(cards.single.edition, 'Unlimited');
      expect(cards.single.finish, 'Holographic');
      expect(await tester.runAsync(db.entryCount), 0);
      expect(await tester.runAsync(() => repo.checklists('vcard')), isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
