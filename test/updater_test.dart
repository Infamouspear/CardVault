import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pub_semver/pub_semver.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:cardvault/data/app_updates.dart';
import 'package:cardvault/data/vault_database.dart';
import 'package:cardvault/data/migration_backup.dart';

Map<String, dynamic> release(
  List<int> bytes, {
  String tag = 'v0.1.10',
  String platform = 'windows',
}) {
  final version = tag.substring(1),
      name = platform == 'windows'
          ? 'CardVault-Setup-$version.exe'
          : 'CardVault-$version-android.apk';
  return {
    'tag_name': tag,
    'draft': false,
    'prerelease': false,
    'body': 'Release notes',
    'assets': <Map<String, dynamic>>[
      {
        'name': name,
        'state': 'uploaded',
        'size': bytes.length,
        'digest': 'sha256:${sha256.convert(bytes)}',
        'browser_download_url':
            'https://github.com/Infamouspear/CardVault/releases/download/$tag/$name',
      },
    ],
  };
}

class RoutedClient implements HttpClient {
  final HttpClient client = HttpClient();
  final Uri base;
  RoutedClient(this.base);
  @override
  Future<HttpClientRequest> getUrl(Uri url) =>
      client.getUrl(base.replace(path: url.path, query: url.query));
  @override
  set connectionTimeout(Duration? v) {
    client.connectionTimeout = v;
  }

  @override
  set autoUncompress(bool v) {
    client.autoUncompress = v;
  }

  @override
  void close({bool force = false}) => client.close(force: force);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class AndroidMetadataFactory implements DatabaseFactory {
  @override
  Future<Database> openDatabase(
    String path, {
    OpenDatabaseOptions? options,
  }) async {
    final db = await databaseFactoryFfi.openDatabase(path, options: options);
    await db.execute('CREATE TABLE android_metadata(locale TEXT)');
    await db.insert('android_metadata', {'locale': 'fresh_destination'});
    return db;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final payload = utf8.encode('verified installer fixture');
  test('semantic versions, stable releases, strict platform and GitHub digest validation', () {
    expect(
      AppRelease.parse(
        release(payload),
        Version.parse('0.1.9'),
        'windows',
      )!.version,
      Version.parse('0.1.10'),
    );
    expect(
      AppRelease.parse(release(payload), Version.parse('0.1.10'), 'windows'),
      isNull,
    );
    expect(
      AppRelease.parse(release(payload), Version.parse('1.0.0'), 'windows'),
      isNull,
    );
    expect(
      AppRelease.parse(
        {...release(payload), 'prerelease': true},
        Version.parse('0.1.0'),
        'windows',
      ),
      isNull,
    );
    expect(
      () =>
          AppRelease.parse(release(payload), Version.parse('0.1.0'), 'android'),
      throwsFormatException,
    );
    for (final patch in [
      {'digest': null},
      {'size': 0},
      {'browser_download_url': 'https://evil.example/update.exe'},
    ]) {
      final json = release(payload);
      (json['assets'] as List).single.addAll(patch);
      expect(
        () => AppRelease.parse(json, Version.parse('0.1.0'), 'windows'),
        throwsFormatException,
      );
    }
    expect(
      allowedDownloadHost(Uri.parse('https://github.com.evil.test/a')),
      isFalse,
    );
    expect(allowedDownloadHost(Uri.parse('http://github.com/a')), isFalse);
  });
  test('real streamed download verifies length and hash, rejects corruption and rechecks before install', () async {
    final dir = await Directory.systemTemp.createTemp('cardvault-update-test');
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    var mode = 'ok', checks = 0, installs = 0;
    server.listen((r) async {
      if (r.uri.path.endsWith('/latest')) {
        checks++;
        r.response.write(jsonEncode(release(payload)));
      } else if (mode == 'redirect') {
        r.response.statusCode = 302;
        r.response.headers.set('location', 'https://evil.example/file');
      } else if (mode == 'bad') {
        r.response.add(List.filled(payload.length, 0));
      } else if (mode == 'short') {
        r.response.add(payload.take(3).toList());
      } else {
        r.response.add(payload);
      }
      await r.response.close();
    });
    final updates = AppUpdates(
      support: dir,
      platform: 'windows',
      installed: Version.parse('0.1.9'),
      installedBuild: '1',
      clientFactory: () =>
          RoutedClient(Uri.parse('http://127.0.0.1:${server.port}')),
      installer: (_, _) async {
        installs++;
      },
    );
    try {
      await Future.wait([updates.check(), updates.check()]);
      expect(checks, 1);
      expect(updates.latest, isNotNull);
      final verified = await updates.download();
      expect(await verified!.readAsBytes(), payload);
      expect(updates.progress, 1);
      await verified.writeAsBytes([0]);
      await updates.install();
      expect(installs, 0);
      expect(updates.downloaded, isNull);
      for (final invalid in ['bad', 'short', 'redirect']) {
        mode = invalid;
        expect(await updates.download(), isNull);
        expect(updates.busy, isFalse);
      }
      mode = 'ok';
      await updates.download();
      await updates.install();
      expect(installs, 1);
      await updates.setAutomatic(false);
      final restarted = AppUpdates(
        support: dir,
        platform: 'windows',
        installed: Version.parse('0.1.9'),
        installedBuild: '1',
      );
      await restarted.initialize(network: false);
      expect(restarted.automatic, isFalse);
      restarted.dispose();
    } finally {
      updates.dispose();
      await server.close(force: true);
      await dir.delete(recursive: true);
    }
  });
  test('cancelled or failed download never becomes installable; simultaneous install guarded', () async {
    final dir = await Directory.systemTemp.createTemp(
      'cardvault-update-cancel',
    );
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final sent = Completer<void>();
    server.listen((r) async {
      r.response.add(payload.take(2).toList());
      await r.response.flush();
      if (!sent.isCompleted) sent.complete();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      try {
        r.response.add(payload.skip(2).toList());
        await r.response.close();
      } catch (_) {}
    });
    var calls = 0;
    final gate = Completer<void>();
    final u = AppUpdates(
      support: dir,
      platform: 'windows',
      installed: Version.parse('0.1.0'),
      installedBuild: '1',
      clientFactory: () =>
          RoutedClient(Uri.parse('http://127.0.0.1:${server.port}')),
      installer: (_, _) async {
        calls++;
        await gate.future;
      },
    );
    u.latest = AppRelease.parse(release(payload), u.installed, 'windows');
    try {
      final pending = u.download();
      await sent.future;
      u.cancel();
      expect(await pending, isNull);
      expect(u.downloaded, isNull);
      expect(u.busy, isFalse);
      await u.download();
      final first = u.install();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await u.install();
      expect(calls, 1);
      gate.complete();
      await first;
    } finally {
      u.dispose();
      await server.close(force: true);
      await dir.delete(recursive: true);
    }
  });
  test(
    'schema migration saves an independently readable SQLite recovery image',
    () async {
      sqfliteFfiInit();
      final dir = await Directory.systemTemp.createTemp(
        'cardvault-migration-snapshot',
      );
      try {
        final path = '${dir.path}/vault.sqlite';
        final old = await databaseFactoryFfi.openDatabase(
          path,
          options: OpenDatabaseOptions(
            version: 3,
            onCreate: (db, _) => VaultDatabase.migrate(db, 0, 3),
          ),
        );
        await old.execute("UPDATE set_catalog_state SET auto_updates=0");
        await old.close();
        final current = await VaultDatabase.open(
          path: path,
          factory: databaseFactoryFfi,
        );
        await current.close();
        final backups = Directory('${dir.path}/backups/migrations')
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.sqlite'))
            .toList();
        expect(backups.length, 1);
        final copy = await databaseFactoryFfi.openDatabase(
          backups.single.path,
          options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
        );
        expect(await copy.getVersion(), 3);
        expect(
          (await copy.query('set_catalog_state')).single['auto_updates'],
          0,
        );
        expect(
          (await copy.rawQuery('PRAGMA integrity_check')).single.values.single,
          'ok',
        );
        await copy.close();
      } finally {
        await dir.delete(recursive: true);
      }
    },
  );
  test('Android automatic locale metadata survives recovery snapshots without duplicate-table failure', () async {
    sqfliteFfiInit();
    final dir = await Directory.systemTemp.createTemp('android-locale-backup');
    final db = await VaultDatabase.open(
      path: '${dir.path}/vault.sqlite',
      factory: databaseFactoryFfi,
    );
    try {
      await db.database.execute('CREATE TABLE android_metadata(locale TEXT)');
      await db.database.insert('android_metadata', {'locale': 'en_US'});
      final saved = await db.database.transaction(
        (tx) => backupBeforeMigration(
          tx,
          AndroidMetadataFactory(),
          db.database.path,
          4,
          4,
        ),
      );
      final copy = await databaseFactoryFfi.openDatabase(
        saved!.path,
        options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
      );
      expect((await copy.query('android_metadata')).single['locale'], 'en_US');
      expect(
        (await copy.rawQuery('PRAGMA integrity_check')).single.values.single,
        'ok',
      );
      await copy.close();
    } finally {
      await db.close();
      await dir.delete(recursive: true);
    }
  });
  test('a failed pre-migration backup leaves the original schema and settings intact', () async {
    sqfliteFfiInit();
    final dir = await Directory.systemTemp.createTemp(
      'blocked-migration-backup',
    );
    try {
      final path = '${dir.path}/vault.sqlite';
      final old = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 3,
          onCreate: (db, _) => VaultDatabase.migrate(db, 0, 3),
        ),
      );
      await old.execute('UPDATE set_catalog_state SET auto_updates=0');
      await old.close();
      await File('${dir.path}/backups').writeAsString('Not a directory');
      await expectLater(
        VaultDatabase.open(path: path, factory: databaseFactoryFfi),
        throwsA(anything),
      );
      final untouched = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
      );
      expect(await untouched.getVersion(), 3);
      expect(
        (await untouched.query('set_catalog_state')).single['auto_updates'],
        0,
      );
      await untouched.close();
    } finally {
      await dir.delete(recursive: true);
    }
  });
  test(
    'installation recovery result remains visible after later update checks',
    () async {
      final dir = await Directory.systemTemp.createTemp('update-last-result');
      final u = AppUpdates(
        support: dir,
        platform: 'unsupported',
        installed: Version.parse('0.1.5'),
        installedBuild: '9',
      );
      try {
        await Directory('${dir.path}/updates').create();
        await File('${dir.path}/updates/result.json')
            .writeAsString(jsonEncode({'message': 'Previous app restored.'}));
        await u.initialize(network: false);
        await u.check();
        expect(u.lastInstallResult, 'Previous app restored.');
      } finally {
        u.dispose();
        await dir.delete(recursive: true);
      }
    },
  );
}
