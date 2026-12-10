import 'dart:convert';
import 'dart:io';

/// PowerShell must be launched normally from Dart on Windows. Detached modes
/// can discard its arguments; PowerShell itself detaches the worker instead.
Future<void> launchWindowsUpdater(File helper, File plan) async {
  final job = jsonDecode(await plan.readAsString()) as Map<String, dynamic>;
  final powershell =
      '${Platform.environment['SystemRoot'] ?? r'C:\Windows'}'
      r'\System32\WindowsPowerShell\v1.0\powershell.exe';
  final process = await Process.run(powershell, [
    '-NoProfile',
    '-NonInteractive',
    '-ExecutionPolicy',
    'Bypass',
    '-WindowStyle',
    'Hidden',
    '-File',
    helper.absolute.path,
    '-Plan',
    plan.absolute.path,
    '-Launch',
  ]).timeout(const Duration(seconds: 20));
  if (process.exitCode != 0) {
    throw StateError('Updater launcher failed: ${process.stderr}');
  }
  final started = File(job['started'] as String);
  final result = File(job['startupResult'] as String);
  for (var attempt = 0; attempt < 100; attempt++) {
    if (await started.exists()) {
      final receipt = jsonDecode(await started.readAsString());
      if (receipt['version'] == job['version'] && receipt['pid'] is int) return;
    }
    if (await result.exists()) {
      final outcome = jsonDecode(await result.readAsString());
      if (outcome['success'] == false) {
        throw StateError('${outcome['message']}');
      }
    }
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }
  throw StateError('Updater did not confirm startup. See updater-startup.log.');
}
