import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cardvault/data/windows_updater_launcher.dart';

void main() {
  for (final valid in [true, false]) {
    test(
      'native Windows handoff ${valid ? 'confirms worker before shutdown' : 'reports failure without closing caller'}',
      () async {
        final root = await Directory.systemTemp.createTemp(
          "CardVault launch with spaces ' ",
        );
        int? worker;
        try {
          final target = await Directory('${root.path}/app').create();
          final data = await Directory('${root.path}/data').create();
          final updates = await Directory('${data.path}/updates').create();
          await File('${target.path}/cardvault.exe')
              .writeAsString('QA only; never execute');
          final installer = await File('${updates.path}/installer.exe')
              .writeAsBytes([1, 2, 3]);
          final helper = await File('${updates.path}/windows-update.ps1')
              .writeAsString(
                await File('assets/updater/windows-update.ps1').readAsString(),
              );
          final marker = File('${updates.path}/started.json');
          final result = File('${updates.path}/startup-result.json');
          final backup = Directory('${updates.path}/rollback');
          final plan = await File('${updates.path}/plan.json').writeAsString(
            jsonEncode({
              'pid': pid,
              'installer': installer.path,
              'sha256': valid ? sha256.convert([1, 2, 3]).toString() : '0' * 64,
              'installDir': target.path,
              'dataDir': data.path,
              'backupDir': backup.path,
              'ack': '${updates.path}/ack.json',
              'version': '0.2.1',
              'started': marker.path,
              'startupResult': result.path,
              'result': '${updates.path}/result.json',
            }),
          );
          if (valid) {
            await launchWindowsUpdater(helper, plan);
            final receipt = jsonDecode(await marker.readAsString());
            worker = receipt['pid'] as int;
            expect(worker, isNot(pid));
            expect(receipt['version'], '0.2.1');
            expect(
              await backup.exists(),
              false,
              reason: 'Worker must still wait for the caller to close.',
            );
          } else {
            await expectLater(
              launchWindowsUpdater(helper, plan),
              throwsStateError,
            );
            expect(await marker.exists(), false);
            expect(
              jsonDecode(await result.readAsString())['message'],
              contains('checksum changed'),
            );
            expect(await backup.exists(), false);
          }
        } finally {
          if (worker != null) {
            Process.killPid(worker);
            await Future<void>.delayed(const Duration(milliseconds: 400));
          }
          // The worker can still be closing its transcript after writing a failure receipt.
          for (var attempt = 0; attempt < 20; attempt++) {
            try {
              await root.delete(recursive: true);
              break;
            } on FileSystemException {
              if (attempt == 19) rethrow;
              await Future<void>.delayed(const Duration(milliseconds: 200));
            }
          }
        }
      },
      skip: !Platform.isWindows,
    );
  }
}
