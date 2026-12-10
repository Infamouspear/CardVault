import 'dart:async';

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:pub_semver/pub_semver.dart';

import 'windows_updater_launcher.dart';

const updateRepository = 'Infamouspear/CardVault';
const _androidChannel = MethodChannel('com.cardvault/updates');

class ReleaseAsset {
  final String name, digest;
  final Uri url;
  final int size;
  const ReleaseAsset(this.name, this.digest, this.url, this.size);
}

class AppRelease {
  final Version version;
  final String notes;
  final ReleaseAsset asset;
  const AppRelease(this.version, this.notes, this.asset);
  static AppRelease? parse(
    Map<String, dynamic> json,
    Version installed,
    String platform,
  ) {
    if (json['draft'] != false || json['prerelease'] != false) return null;
    final tag = json['tag_name'] as String;
    if (!RegExp(r'^v\d+\.\d+\.\d+$').hasMatch(tag)) {
      throw const FormatException('Unsupported release version.');
    }
    final version = Version.parse(tag.substring(1));
    if (version <= installed) return null;
    final name = platform == 'windows'
        ? 'CardVault-Setup-$version.exe'
        : 'CardVault-$version-android.apk';
    final assets = (json['assets'] as List)
        .where((a) => a['name'] == name)
        .toList();
    if (assets.length != 1) {
      throw const FormatException(
        'The release is missing the correct platform installer.',
      );
    }
    final raw = assets.single as Map;
    final digest = raw['digest'];
    final size = raw['size'];
    final uri = Uri.parse(raw['browser_download_url'] as String);
    final expected =
        'https://github.com/$updateRepository/releases/download/$tag/$name';
    if (raw['state'] != 'uploaded' ||
        digest is! String ||
        !RegExp(r'^sha256:[0-9a-f]{64}$').hasMatch(digest) ||
        size is! int ||
        size <= 0 ||
        size > 600 * 1024 * 1024 ||
        uri.toString() != expected) {
      throw const FormatException('The release asset could not be verified.');
    }
    return AppRelease(
      version,
      (json['body'] as String?) ?? '',
      ReleaseAsset(name, digest.substring(7), uri, size),
    );
  }
}

bool allowedDownloadHost(Uri uri) =>
    uri.scheme == 'https' &&
    uri.userInfo.isEmpty &&
    [
      'github.com',
      'release-assets.githubusercontent.com',
      'objects.githubusercontent.com',
      'github-releases.githubusercontent.com',
    ].contains(uri.host);

class UpdateCancelled implements Exception {}

class AppUpdates extends ChangeNotifier {
  final Directory support;
  final String platform;
  final Version installed;
  final String installedBuild;
  final HttpClient Function() clientFactory;
  final Future<File?> Function()? beforeExit;
  final Future<void> Function(File, AppRelease)? installer;
  final Future<void> Function()? closeVault;
  final String? databasePath;
  final String? executablePath;
  final int? applicationPid;
  AppUpdates({
    required this.support,
    required this.platform,
    required this.installed,
    required this.installedBuild,
    this.beforeExit,
    this.installer,
    this.closeVault,
    this.databasePath,
    this.executablePath,
    this.applicationPid,
    HttpClient Function()? clientFactory,
  }) : clientFactory = clientFactory ?? HttpClient.new;
  static Future<AppUpdates> create(
    Directory support, {
    Future<File?> Function()? beforeExit,
    Future<void> Function()? closeVault,
    String? databasePath,
  }) async {
    final info = await PackageInfo.fromPlatform();
    return AppUpdates(
      support: support,
      platform: Platform.isWindows
          ? 'windows'
          : Platform.isAndroid
          ? 'android'
          : 'unsupported',
      installed: Version.parse(info.version),
      installedBuild: info.buildNumber,
      beforeExit: beforeExit,
      closeVault: closeVault,
      databasePath: databasePath,
    );
  }

  bool automatic = true, busy = false, installing = false, cancelled = false;
  String status = 'Not checked yet.';
  String? lastInstallResult;
  AppRelease? latest;
  File? downloaded;
  double progress = 0;
  Timer? timer;
  HttpClient? active;
  DateTime? lastAttempt;
  bool disposed = false;
  File get preferences => File(p.join(support.path, 'update-settings.json'));
  Directory get cache => Directory(p.join(support.path, 'updates'));
  void changed() {
    if (!disposed) notifyListeners();
  }

  Future<void> initialize({bool network = true}) async {
    try {
      if (await preferences.exists()) {
        final json = jsonDecode(await preferences.readAsString()) as Map;
        automatic = json['automatic'] != false;
      }
    } catch (_) {
      status = 'Update preferences could not be read. Automatic checks use the default.';
    }
    final result = File(p.join(cache.path, 'result.json'));
    if (await result.exists()) {
      try {
        final r = jsonDecode(await result.readAsString()) as Map;
        status = r['message'] as String;
        lastInstallResult = status;
      } catch (_) {}
    }
    changed();
    if (network && platform != 'unsupported') {
      if (automatic) unawaited(check(automaticCheck: true));
      timer = Timer.periodic(const Duration(hours: 6), (_) {
        if (automatic) unawaited(check(automaticCheck: true));
      });
    }
  }

  Future<void> setAutomatic(bool value) async {
    await support.create(recursive: true);
    final tmp = File('${preferences.path}.partial');
    await tmp.writeAsString(jsonEncode({'automatic': value}), flush: true);
    if (await preferences.exists()) await preferences.delete();
    await tmp.rename(preferences.path);
    automatic = value;
    changed();
  }

  Future<void> check({bool automaticCheck = false}) async {
    if (busy || installing || platform == 'unsupported') return;
    if (automaticCheck &&
        lastAttempt != null &&
        DateTime.now().difference(lastAttempt!) < const Duration(hours: 1)) {
      return;
    }
    lastAttempt = DateTime.now();
    busy = true;
    status = 'Checking GitHub Releases…';
    changed();
    final client = clientFactory();
    client.connectionTimeout = const Duration(seconds: 20);
    try {
      final request = await client.getUrl(
        Uri.parse(
          'https://api.github.com/repos/$updateRepository/releases/latest',
        ),
      );
      request.headers.set(HttpHeaders.userAgentHeader, 'CardVault/$installed');
      request.headers.set(
        HttpHeaders.acceptHeader,
        'application/vnd.github+json',
      );
      final response = await request.close().timeout(
        const Duration(seconds: 30),
      );
      if (response.statusCode == 404) {
        status = 'No stable release is published yet.';
        latest = null;
        return;
      }
      if (response.statusCode != 200) {
        throw HttpException('GitHub returned ${response.statusCode}.');
      }
      final buffer = <int>[];
      await for (final chunk in response.timeout(const Duration(seconds: 30))) {
        buffer.addAll(chunk);
        if (buffer.length > 2 * 1024 * 1024) {
          throw const FormatException('Release response is too large.');
        }
      }
      final release = AppRelease.parse(
        jsonDecode(utf8.decode(buffer)) as Map<String, dynamic>,
        installed,
        platform,
      );
      latest = release;
      downloaded = null;
      status = release == null
          ? 'CardVault is up to date.'
          : 'Version ${release.version} is available.';
    } catch (_) {
      status = 'Could not check for updates. Your collection is available offline. Try again later.';
    } finally {
      client.close(force: true);
      busy = false;
      changed();
    }
  }

  void cancel() {
    if (installing) return;
    cancelled = true;
    active?.close(force: true);
  }

  Future<File?> download() async {
    if (busy || installing || latest == null) return null;
    final release = latest!;
    busy = true;
    cancelled = false;
    progress = 0;
    downloaded = null;
    status = 'Downloading ${release.version}…';
    changed();
    final partial = File(p.join(cache.path, '${release.asset.name}.partial'));
    final client = clientFactory();
    active = client;
    client.autoUncompress = false;
    client.connectionTimeout = const Duration(seconds: 20);
    IOSink? sink;
    try {
      await cache.create(recursive: true);
      var uri = release.asset.url;
      HttpClientResponse? response;
      for (var redirects = 0; redirects < 6; redirects++) {
        if (!allowedDownloadHost(uri)) {
          throw const FormatException('Untrusted download location.');
        }
        final request = await client.getUrl(uri);
        request.followRedirects = false;
        request.headers.set(
          HttpHeaders.userAgentHeader,
          'CardVault/$installed',
        );
        response = await request.close().timeout(const Duration(seconds: 30));
        if ([301, 302, 303, 307, 308].contains(response.statusCode)) {
          final location = response.headers.value(HttpHeaders.locationHeader);
          if (location == null) {
            throw const FormatException('Invalid redirect.');
          }
          uri = uri.resolve(location);
          await response.drain<void>();
          response = null;
          continue;
        }
        break;
      }
      if (response == null || response.statusCode != 200) {
        throw const HttpException('Download failed.');
      }
      sink = partial.openWrite();
      var received = 0;
      await for (final chunk in response.timeout(const Duration(seconds: 45))) {
        if (cancelled) throw UpdateCancelled();
        received += chunk.length;
        if (received > release.asset.size) {
          throw const FormatException('Download size does not match.');
        }
        sink.add(chunk);
        progress = received / release.asset.size;
        changed();
      }
      await sink.flush();
      await sink.close();
      sink = null;
      if (cancelled) throw UpdateCancelled();
      if (received != release.asset.size ||
          await sha256
                  .bind(partial.openRead())
                  .first
                  .then((d) => d.toString()) !=
              release.asset.digest) {
        throw const FormatException('Download checksum does not match.');
      }
      final target = File(p.join(cache.path, release.asset.name));
      if (await target.exists()) await target.delete();
      downloaded = await partial.rename(target.path);
      status = 'Download verified. Ready to install.';
      return downloaded;
    } catch (_) {
      status = cancelled ? 'Download cancelled.' : 'Download failed verification or was interrupted. Nothing was installed.';
      return null;
    } finally {
      try {
        await sink?.close();
      } catch (_) {}
      try {
        if (await partial.exists()) await partial.delete();
      } catch (_) {}
      client.close(force: true);
      active = null;
      busy = false;
      changed();
    }
  }

  Future<void> install() async {
    if (busy || installing || downloaded == null || latest == null) return;
    installing = true;
    status = 'Preparing update…';
    changed();
    try {
      final file = downloaded!, release = latest!;
      if (await file.length() != release.asset.size ||
          (await sha256.bind(file.openRead()).first).toString() !=
              release.asset.digest) {
        downloaded = null;
        throw const FormatException(
          'The verified file has changed. Download it again.',
        );
      }
      if (installer != null) {
        await installer!(file, release);
        return;
      }
      if (platform == 'android') {
        status = 'Saving recovery copy…';
        changed();
        await beforeExit?.call();
        final outcome = await _androidChannel.invokeMethod<String>(
          'installApk',
          {'path': file.path},
        );
        status = outcome == 'permission'
            ? 'Allow CardVault to install updates in Android Settings, then press Install again.'
            : 'Android is asking you to confirm installation.';
      } else if (platform == 'windows') {
        if (beforeExit == null) {
          throw StateError('Safe shutdown is unavailable.');
        }
        final plan = await stageWindowsInstall(file, release);
        final helper = File(p.join(cache.path, 'windows-update.ps1'));
        await launchWindowsUpdater(helper, plan);
        await closeVault?.call();
        exit(0);
      }
    } catch (e) {
      status = e is PlatformException
          ? 'Android could not start installation: ${e.message ?? e.code}'
          : e is FormatException
          ? e.message
          : 'Could not start the updater. CardVault stays open and your vault is unchanged. Details are in updates/updater-startup.log.';
    } finally {
      installing = false;
      changed();
    }
  }

  /// Stages the production handoff without terminating the caller. The test
  /// launcher supplies an isolated executable; ordinary installs use this app.
  Future<File> stageWindowsInstall(File file, AppRelease release) async {
    if (beforeExit == null || databasePath == null) {
      throw StateError('Safe vault recovery is unavailable.');
    }
    if (await file.length() != release.asset.size ||
        (await sha256.bind(file.openRead()).first).toString() !=
            release.asset.digest) {
      throw const FormatException('Installer verification failed.');
    }
    // Recovery snapshot must succeed before a separate installer is launched.
    final databaseBackup = await beforeExit!();
    if (databaseBackup == null || !await databaseBackup.exists()) {
      throw StateError('Recovery snapshot was not saved.');
    }
    final helper = File(p.join(cache.path, 'windows-update.ps1'));
    await helper.writeAsString(
      await rootBundle.loadString('assets/updater/windows-update.ps1'),
      flush: true,
    );
    final executable = File(executablePath ?? Platform.resolvedExecutable)
        .absolute
        .path;
    final plan = File(p.join(cache.path, 'install-plan.json'));
    await plan.writeAsString(
      jsonEncode({
        'pid': applicationPid ?? pid,
        'installer': file.absolute.path,
        'sha256': release.asset.digest,
        'database': databasePath,
        'databaseBackup': databaseBackup.path,
        'installDir': p.dirname(executable),
        'dataDir': support.absolute.path,
        'version': release.version.toString(),
        'started': p.join(
          cache.path,
          'started-${DateTime.now().microsecondsSinceEpoch}.json',
        ),
        'startupResult': p.join(
          cache.path,
          'startup-result-${DateTime.now().microsecondsSinceEpoch}.json',
        ),
        'backupDir': p.join(
          cache.path,
          'rollback-${DateTime.now().microsecondsSinceEpoch}',
        ),
        'result': p.join(cache.path, 'result.json'),
        'ack': p.join(
          cache.path,
          'ack-${DateTime.now().microsecondsSinceEpoch}.json',
        ),
      }),
      flush: true,
    );
    return plan;
  }

  @override
  void dispose() {
    disposed = true;
    timer?.cancel();
    active?.close(force: true);
    super.dispose();
  }
}
