import 'dart:io';

import 'package:cardvault/data/set_catalog.dart';
import 'package:cardvault/data/vault_database.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Let real asset/SQLite isolate work and the widget test's fake clock advance.
Future<void> settleIo(WidgetTester tester) async {
  for (var attempt = 0; attempt < 80; attempt++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 40)),
    );
    await tester.pump(const Duration(milliseconds: 20));
    final linearBusy = find
        .byType(LinearProgressIndicator)
        .evaluate()
        .any(
          (element) =>
              (element.widget as LinearProgressIndicator).value == null,
        );
    if (find.byType(CircularProgressIndicator).evaluate().isEmpty &&
        !linearBusy) {
      break;
    }
  }
  await tester.pumpAndSettle();
}

Future<SetCatalog> prepareTestCatalog(VaultDatabase db) async {
  final catalog = SetCatalog(
    db,
    loadBundle: () => File('assets/catalog/scryfall-sets.json').readAsString(),
    networkEnabled: false,
  );
  await catalog.initialize();
  return catalog;
}

Future<void> openSetSearch(WidgetTester tester) async {
  await tester.tap(find.text('Search by name or code'));
  for (var i = 0; i < 80; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 40)),
    );
    await tester.pump(const Duration(milliseconds: 20));
    if (find
        .widgetWithText(TextField, 'Search sets by name or code')
        .evaluate()
        .isNotEmpty) {
      break;
    }
  }
  await tester.pumpAndSettle();
}
