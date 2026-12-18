import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:cardvault/data/vault_database.dart';
import 'package:cardvault/data/collection_repository.dart';
import 'package:cardvault/data/card_inspection_repository.dart';
import 'package:cardvault/models/tts_catalog.dart';
import 'package:cardvault/ui/card_inspection.dart';
import 'package:cardvault/ui/theme.dart';

import 'helpers.dart';
import 'card_inspection_test.dart' show verifiedDetails;

List<Map<String, dynamic>> syntheticSources() => TtsCatalog.parse(
  jsonEncode({
    'ObjectStates': [
      {
        'Name': 'Card',
        'CardID': 1200,
        'Nickname': 'Abyssal Guumi (S3 - M)',
        'Tags': ['Mascot'],
      },
      {
        'Name': 'Card',
        'CardID': 1201,
        'Nickname': 'Shylily (S4 - PL10)',
        'Tags': ['PL10'],
      },
    ],
  }),
).cards;

void main() {
  sqfliteFfiInit();
  for (final width in [320.0, 1100.0]) {
    testWidgets(
      'inspection saves independent edition/finish quantities and navigation is draft-safe at $width',
      (t) async {
        t.view.physicalSize = Size(width, 1000);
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
        final repo = CardInspectionRepository(CollectionRepository(db));
        final sources = syntheticSources();
        var items = (await t.runAsync(() => repo.items(simulator: sources)))!;
        await t.runAsync(
          () => repo.saveMetadata(
            items.first.id,
            verifiedDetails(items.first.id),
          ),
        );
        items = (await t.runAsync(() => repo.items(simulator: sources)))!;
        await t.pumpWidget(
          MaterialApp(
            theme: collectorTheme(),
            home: Builder(
              builder: (ctx) => Scaffold(
                body: TextButton(
                  onPressed: () => showDialog<bool>(
                    context: ctx,
                    builder: (_) => CardInspection(
                      items: items,
                      initialIndex: 0,
                      repository: repo,
                    ),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        await t.tap(find.text('Open'));
        await settleIo(t);
        expect(find.text('ABYSSAL GUUMI'), findsOneWidget);
        expect(find.text('WATER'), findsOneWidget);
        Future<void> tap(Finder finder) async {
          await t.ensureVisible(finder);
          await t.pumpAndSettle();
          await t.tap(finder);
          await settleIo(t);
        }

        await tap(find.byTooltip('Increase Quantity owned'));
        await tap(find.widgetWithText(OutlinedButton, 'Holographic'));
        expect(
          find.text('Missing • verified available variant'),
          findsOneWidget,
        );
        await tap(find.byTooltip('Increase Quantity owned'));
        await tap(find.widgetWithText(OutlinedButton, 'Unlimited'));
        await tap(find.widgetWithText(OutlinedButton, 'Regular'));
        await tap(find.byTooltip('Increase Quantity owned'));
        await tap(find.byTooltip('Increase Quantity owned'));
        await tap(find.widgetWithText(OutlinedButton, 'Holographic'));
        await tap(find.byTooltip('Increase Quantity owned'));
        final before = await t.runAsync(() => repo.collection.load('vcard'));
        expect(before, isEmpty);
        await tap(find.byTooltip('Next card'));
        await settleIo(t);
        expect(find.text('SHYLILY'), findsOneWidget);
        expect(find.text('No verified physical editions yet'), findsOneWidget);
        await tap(find.byTooltip('Previous card'));
        await settleIo(t);
        await tap(find.text('Add to Collection'));
        await settleIo(t);
        final saved = (await t.runAsync(() => repo.collection.load('vcard')))!;
        expect(saved.length, 4);
        expect(saved.fold<int>(0, (n, c) => n + c.quantity), 5);
        expect(
          saved
              .singleWhere(
                (c) => c.edition == 'Unlimited' && c.finish == 'Regular',
              )
              .quantity,
          2,
        );
        final refreshed = (await t.runAsync(
          () => repo.items(simulator: sources),
        ))!;
        expect(refreshed.first.verifiedOwned, 4);
        expect(refreshed.last.quantity, 0);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets(
    'keyboard arrows do not create ownership and observed variants require save',
    (t) async {
      final db = (await t.runAsync(
        () => VaultDatabase.open(
          path: inMemoryDatabasePath,
          factory: databaseFactoryFfi,
        ),
      ))!;
      addTearDown(db.close);
      final repo = CardInspectionRepository(CollectionRepository(db));
      final items = (await t.runAsync(
        () => repo.items(simulator: syntheticSources()),
      ))!;
      await t.pumpWidget(
        MaterialApp(
          theme: collectorTheme(),
          home: CardInspection(items: items, initialIndex: 0, repository: repo),
        ),
      );
      await settleIo(t);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await settleIo(t);
      expect(find.text('SHYLILY'), findsOneWidget);
      final action = find.text('Record observed edition / finish');
      await t.ensureVisible(action);
      await t.pumpAndSettle();
      await t.tap(action);
      await t.pumpAndSettle();
      await t.tap(find.text('Use observed version'));
      await t.pumpAndSettle();
      expect(find.text('Regular · observed'), findsOneWidget);
      expect(await t.runAsync(() => repo.collection.load('vcard')), isEmpty);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );
  final qa = Platform.environment['CARDVAULT_INSPECTION_OUTPUT'];
  testWidgets(
    'export private Windows and Android layout screenshots with actual local artwork',
    (t) async {
      final db = (await t.runAsync(
        () => VaultDatabase.open(path: qa!, factory: databaseFactoryFfi),
      ))!;
      addTearDown(db.close);
      final repo = CardInspectionRepository(CollectionRepository(db));
      final raw = (await t.runAsync(
        () => db.database.query('vcard_simulator_cards'),
      ))!;
      final source = raw
          .map((r) => jsonDecode(r['data'] as String) as Map<String, dynamic>)
          .toList();
      final reference = File('${File(qa!).parent.path}/reference-details.json');
      if (await t.runAsync(() => reference.exists()) == true) {
        final json = await t.runAsync(() => reference.readAsString());
        final details = jsonDecode(json!);
        await t.runAsync(
          () async => repo.importMetadata(
            List<Map<String, dynamic>>.from(
              (details['records'] as List).map(
                (r) => Map<String, dynamic>.from(r as Map),
              ),
            ),
            (await repo.items(simulator: source)).map((i) => i.id).toSet(),
          ),
        );
      }
      await t.runAsync(() async {
        final font = FontLoader('CollectorQA')
          ..addFont(
            File('C:/Windows/Fonts/segoeui.ttf')
                .readAsBytes()
                .then((b) => ByteData.sublistView(b)),
          );
        await font.load();
        final icons = FontLoader('MaterialIcons')
          ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
        await icons.load();
      });
      final items = (await t.runAsync(() => repo.items(simulator: source)))!;
      final start = items.indexWhere(
        (i) => i.name.toLowerCase().contains('abyssal guumi'),
      );
      expect(start, greaterThanOrEqualTo(0));
      final boundary = GlobalKey();
      for (final width in [1440.0, 390.0]) {
        t.view.physicalSize = Size(width, 1000);
        t.view.devicePixelRatio = 1;
        await t.pumpWidget(
          RepaintBoundary(
            key: boundary,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: collectorTheme().copyWith(
                textTheme: collectorTheme().textTheme.apply(
                  fontFamily: 'CollectorQA',
                ),
              ),
              home: CardInspection(
                key: ValueKey(width),
                items: items,
                initialIndex: start,
                repository: repo,
              ),
            ),
          ),
        );
        await settleIo(t);
        final bytes = await t.runAsync(
          () => repo.image(
            items[start].id,
            sourceId: items[start].simulator!['id'] as String,
          ),
        );
        await t.runAsync(
          () => precacheImage(MemoryImage(bytes!), boundary.currentContext!),
        );
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        await t.runAsync(() async {
          final image =
              await (boundary.currentContext!.findRenderObject()
                      as RenderRepaintBoundary)
                  .toImage();
          try {
            final png = await image.toByteData(format: ui.ImageByteFormat.png);
            await File(
              '${File(qa).parent.path}/inspection-${width.toInt()}.png',
            ).writeAsBytes(png!.buffer.asUint8List());
          } finally {
            image.dispose();
          }
        });
      }
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
      await t.pumpWidget(const SizedBox());
    },
    skip: qa == null,
  );
}
