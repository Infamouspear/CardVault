import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:cardvault/data/vault_database.dart';
import 'package:cardvault/data/booster_repository.dart';
import 'package:cardvault/data/vault_backup.dart';
import 'package:cardvault/ui/backup_controls.dart';
import 'package:cardvault/ui/booster_form.dart';
import 'package:cardvault/ui/theme.dart';
import 'package:cardvault/models/booster_entry.dart';

import 'helpers.dart';

class TestFilePicker extends FilePicker {
  Uint8List? saved;
  Uint8List? selected;
  @override
  Future<String?> saveFile({
    String? dialogTitle,
    String? fileName,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Uint8List? bytes,
    bool lockParentWindow = false,
  }) async {
    saved = bytes;
    return '/test/backup.json';
  }

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = false,
    int compressionQuality = 0,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async {
    if (selected == null) return null;
    return FilePickerResult([
      PlatformFile(
        name: 'backup.json',
        size: selected!.length,
        readStream: Stream.value(selected!),
      ),
    ]);
  }
}

BoosterEntry fixture(String id, int lands, int tokens) => BoosterEntry(
  id: id,
  setName: 'Test set',
  setSource: 'custom',
  boosterType: 'Play Booster',
  openedOn: '2026-11-02',
  priceCents: null,
  commons: 0,
  uncommons: 0,
  rares: 0,
  mythics: 0,
  foils: 0,
  basicLands: lands,
  tokensOther: tokens,
  notes: '',
  createdAt: '2026-11-02T00:00:00Z',
  updatedAt: '2026-11-02T00:00:00Z',
);
void main() {
  sqfliteFfiInit();
  testWidgets(
    'manual backup exports L/T and restore requires confirmation then refreshes UI callback',
    (tester) async {
      tester.view.physicalSize = const Size(1000, 1100);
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
      await tester.runAsync(() => repo.save(fixture('original', 1, 2)));
      final picker = TestFilePicker();
      FilePicker.platform = picker;
      var recoveryWrites = 0, refreshed = 0;
      final service = VaultBackup(
        db,
        recoveryWriter: (_) async {
          recoveryWrites++;
          return '/test/recovery.json';
        },
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: collectorTheme(),
          home: Scaffold(
            body: BackupControls(
              backup: service,
              onRestored: () async {
                refreshed++;
              },
            ),
          ),
        ),
      );
      await tester.tap(find.text('Save backup'));
      await settleIo(tester);
      expect(VaultBackup.decode(picker.saved!).entries.single.tokensOther, 2);
      await tester.runAsync(() async {
        await repo.delete('original');
        await repo.save(fixture('replacement', 3, 4));
        picker.selected = await service.exportBytes();
        await repo.delete('replacement');
        await repo.save(fixture('original', 1, 2));
      });
      Future<void> openRestore() async {
        await tester.tap(find.text('Restore backup'));
        for (var i = 0; i < 40; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump(const Duration(milliseconds: 30));
          if (find
              .text('Replace your vault from backup?')
              .evaluate()
              .isNotEmpty) {
            break;
          }
        }
        expect(find.text('Replace your vault from backup?'), findsOneWidget);
      }

      await openRestore();
      await tester.tap(find.text('Cancel'));
      await settleIo(tester);
      expect((await tester.runAsync(repo.load))!.single.id, 'original');
      expect(recoveryWrites, 0);
      await openRestore();
      await tester.tap(find.widgetWithText(FilledButton, 'Restore backup'));
      await settleIo(tester);
      final restored = (await tester.runAsync(repo.load))!.single;
      expect(restored.id, 'replacement');
      expect(restored.basicLands, 3);
      expect(restored.tokensOther, 4);
      expect(recoveryWrites, 1);
      expect(refreshed, 1);
      expect(find.text('/test/recovery.json'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'L-only and T-only additions save independently with overlapping foil',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      BoosterEntry? saved;
      await tester.pumpWidget(
        MaterialApp(
          theme: collectorTheme(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: BoosterForm(onSave: (e) async => saved = e),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Enter custom set'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Custom set name'),
        'Land and token pack',
      );
      for (final label in [
        'Increase Basic Land (L)',
        'Increase Token / Other (T)',
        'Increase Foil',
      ]) {
        await tester.ensureVisible(find.byTooltip(label));
        await tester.tap(find.byTooltip(label));
        await tester.pumpAndSettle();
      }
      await tester.ensureVisible(find.text('Save Booster'));
      await tester.tap(find.text('Save Booster'));
      await tester.pumpAndSettle();
      expect(saved!.commons, 0);
      expect(saved!.basicLands, 1);
      expect(saved!.tokensOther, 1);
      expect(saved!.foils, 1);
      expect(saved!.totalCards, 1);
      expect(saved!.totalItems, 2);
      expect(tester.takeException(), isNull);
    },
  );
}
