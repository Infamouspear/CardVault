import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'data/app_updates.dart';
import 'data/migration_backup.dart';
import 'ui/update_controls.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'data/vault_database.dart';
import 'data/booster_repository.dart';
import 'data/set_catalog.dart';
import 'data/vault_backup.dart';
import 'data/game_repository.dart';
import 'ui/game_workspace.dart';
import 'ui/vault_shell.dart';
import 'ui/backup_controls.dart';
import 'ui/set_selector.dart';
import 'models/booster_entry.dart';
import 'ui/theme.dart';
import 'ui/components.dart';
import 'ui/booster_form.dart';
import 'ui/dashboard.dart';
import 'ui/history.dart';
import 'ui/collection_gallery.dart';
import 'data/collection_repository.dart';

void main(List<String> arguments) {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks([
      'Cormorant Garamond',
    ], await rootBundle.loadString('assets/fonts/OFL.txt'));
  });
  String? option(String name) {
    for (final a in arguments) {
      if (a.startsWith('$name=')) return a.substring(name.length + 1);
    }
    return null;
  }

  runApp(
    CardVaultApp(
      vaultPath: option('--vault-path'),
      updateAck: option('--update-ack'),
    ),
  );
}

class CardVaultApp extends StatelessWidget {
  final BoosterRepository? repository;
  final SetCatalog? catalog;
  final bool? desktop;
  final String? vaultPath, updateAck;
  const CardVaultApp({
    super.key,
    this.repository,
    this.catalog,
    this.desktop,
    this.vaultPath,
    this.updateAck,
  });
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'CardVault',
    debugShowCheckedModeBanner: false,
    theme: collectorTheme(),
    home: VaultHome(
      repository: repository,
      catalog: catalog,
      desktop: desktop,
      vaultPath: vaultPath,
      updateAck: updateAck,
    ),
  );
}

class VaultHome extends StatefulWidget {
  final BoosterRepository? repository;
  final SetCatalog? catalog;
  final bool? desktop;
  final String? vaultPath, updateAck;
  const VaultHome({
    super.key,
    this.repository,
    this.catalog,
    this.desktop,
    this.vaultPath,
    this.updateAck,
  });
  @override
  State<VaultHome> createState() => _VaultHomeState();
}

class _VaultHomeState extends State<VaultHome> with WidgetsBindingObserver {
  AppUpdates? updates;
  bool notifiedUpdate = false;
  int selected = 0;
  String game = 'mtg';
  VaultDatabase? ownedVault;
  BoosterRepository? repository;
  SetCatalog? catalog;
  bool catalogReady = false;
  DateTime? catalogRevision;
  List<BoosterEntry> entries = [];
  bool loading = true;
  String? error;
  static const labels = [
    'Dashboard',
    'Add Booster',
    'History',
    'Collection',
    'Settings',
  ];
  static const subtitles = [
    'Your collection, one pack at a time.',
    'Record the moment. Keep every detail.',
    'Every opening has a story.',
    'Every card. Every printing. Your collection.',
    'Made for your collection. Built to stay local.',
  ];
  static const icons = [
    Icons.dashboard_outlined,
    Icons.add_box_outlined,
    Icons.history,
    Icons.collections_bookmark_outlined,
    Icons.settings_outlined,
  ];
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    initialize();
  }

  Future<void> initialize() async {
    setState(() {
      error = null;
      loading = true;
    });
    try {
      if (repository == null) {
        if (widget.repository != null) {
          repository = widget.repository;
        } else {
          ownedVault = await VaultDatabase.open(path: widget.vaultPath);
          repository = BoosterRepository(ownedVault!);
        }
      }
      catalog ??=
          widget.catalog ??
          SetCatalog(
            repository!.vault,
            networkEnabled: widget.repository == null,
          );
      if (!catalogReady) {
        if (widget.catalog == null) await catalog!.initialize();
        catalogReady = true;
        catalogRevision = catalog!.lastSuccess;
        catalog!.addListener(onCatalogChanged);
      }
      final data = await repository!.load();
      if (mounted) {
        setState(() {
          entries = data;
          loading = false;
        });
        catalog!.startPeriodicChecks();
        if (widget.repository == null && updates == null) {
          updates = await AppUpdates.create(
            Directory(p.dirname(repository!.vault.database.path)),
            databasePath: repository!.vault.database.path,
            beforeExit: () async => repository!.vault.database.transaction(
              (tx) => backupBeforeMigration(
                tx,
                Platform.isWindows ? databaseFactoryFfi : databaseFactory,
                repository!.vault.database.path,
                VaultDatabase.schemaVersion,
                VaultDatabase.schemaVersion,
              ),
            ),
            closeVault: () async {
              catalog?.dispose();
              await ownedVault?.close();
            },
          );
          updates!.addListener(onUpdateChanged);
          await updates!.initialize();
          if (mounted) setState(() {});
          if (widget.updateAck != null) {
            await GameRepository(repository!.vault).load();
            final ack = File(widget.updateAck!);
            final safeRoot = p.join(
              p.dirname(repository!.vault.database.path),
              'updates',
            );
            if (p.isWithin(p.absolute(safeRoot), p.absolute(ack.path))) {
              await ack.writeAsString(
                jsonEncode({
                  'version': updates!.installed.toString(),
                  'schema': VaultDatabase.schemaVersion,
                }),
                flush: true,
              );
            }
          }
        }
      } else {
        catalog?.dispose();
        await ownedVault?.close();
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          loading = false;
          error = 'Your local vault could not be opened. Your data has not been reset. Close other CardVault windows and try again.';
        });
      }
    }
  }

  Future<void> refreshAfterWrite() async {
    try {
      final data = await repository!.load();
      if (mounted) setState(() => entries = data);
      try {
        await catalog?.reloadStatus();
      } catch (_) {}
    } catch (_) {
      if (mounted) {
        setState(
          () => error = 'Your change was saved, but the view could not refresh. Retry loading your vault.',
        );
      }
    }
  }

  void onUpdateChanged() {
    if (!mounted) return;
    if (updates?.latest != null && !notifiedUpdate) {
      notifiedUpdate = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'CardVault ${updates!.latest!.version} is available.',
              ),
              action: SnackBarAction(
                label: 'Updates',
                onPressed: () {
                  setState(() {
                    game = 'mtg';
                    selected = 4;
                  });
                },
              ),
            ),
          );
        }
      });
    }
  }

  void onCatalogChanged() {
    final revision = catalog?.lastSuccess;
    if (mounted && revision != null && revision != catalogRevision) {
      catalogRevision = revision;
      unawaited(refreshAfterWrite());
    }
  }

  Future<void> save(BoosterEntry entry, {bool editing = false}) async {
    await repository!.save(entry, editing: editing);
    await refreshAfterWrite();
    if (mounted) {
      notify(
        context,
        editing ? 'Opening updated.' : 'Booster saved to your vault.',
      );
    }
  }

  Future<void> edit(BoosterEntry entry) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (routeContext) => Scaffold(
          appBar: AppBar(title: const Text('Edit opening')),
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1150),
                child: BoosterForm(
                  entry: entry,
                  catalog: catalog,
                  onSave: (updated) async {
                    await save(updated, editing: true);
                    if (routeContext.mounted) Navigator.of(routeContext).pop();
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> delete(BoosterEntry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this opening?'),
        content: Text(
          '${entry.setName}\n${entry.openedOn}\n\nThis removes one booster and its pulls from your statistics. This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep opening'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete opening'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await repository!.delete(entry.id);
      await refreshAfterWrite();
      if (mounted) notify(context, 'Opening deleted. Statistics updated.');
    } catch (_) {
      if (mounted) {
        notify(
          context,
          'Could not delete this opening. Try again.',
          error: true,
        );
      }
    }
  }

  Future<void> view(BoosterEntry entry) => showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(entry.setName, style: displayStyle(26)),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${entry.boosterType}\nOpened ${entry.openedOn}'),
              const SizedBox(height: 16),
              Text(
                entry.priceCents == null
                    ? 'Price unknown'
                    : '${money(entry.priceCents!)} USD',
              ),
              const SizedBox(height: 16),
              ...List.generate(
                rarityLabels.length,
                (i) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    children: [
                      Icon(
                        Icons.circle,
                        color: VaultColors.rarities[i],
                        size: 9,
                      ),
                      const SizedBox(width: 10),
                      Expanded(child: Text(rarityLabels[i])),
                      Text(integerText(entry.counts[i])),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                '${integerText(entry.totalCards)} playable cards • ${integerText(entry.tokensOther)} tokens / other • Foils overlap',
              ),
              if (entry.notes.isNotEmpty) ...[
                const SizedBox(height: 20),
                const Text('Notes', style: TextStyle(color: VaultColors.muted)),
                const SizedBox(height: 8),
                SelectableText(entry.notes),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('Close'),
        ),
        OutlinedButton(
          onPressed: () {
            Navigator.pop(dialogContext);
            edit(entry);
          },
          child: const Text('Edit opening'),
        ),
      ],
    ),
  );
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    updates?.dispose();
    catalog?.dispose();
    ownedVault?.close();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      catalog?.refresh();
    }
  }

  Widget settings() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const VaultPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            VaultBrand(large: true),
            SizedBox(height: 16),
            Text(
              'THE COLLECTOR',
              style: TextStyle(
                color: VaultColors.gold,
                letterSpacing: 3,
                fontSize: 12,
              ),
            ),
            SizedBox(height: 16),
            Text('CardVault • MTG & vCard'),
            SizedBox(height: 8),
            Text('A local-first MTG and vCard collection journal.'),
          ],
        ),
      ),
      const SizedBox(height: 20),
      VaultPanel(
        title: 'Your vault stays with you',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Stored locally with SQLite. Your tracker works without an internet connection.',
            ),
            const SizedBox(height: 12),
            Text(
              '${integerText(entries.length)} boosters saved • Database schema ${VaultDatabase.schemaVersion}',
              style: const TextStyle(color: VaultColors.muted),
            ),
            if (ownedVault != null) ...[
              const SizedBox(height: 12),
              SelectableText(
                ownedVault!.database.path,
                style: const TextStyle(color: VaultColors.muted, fontSize: 12),
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: 20),
      if (catalog != null) ...[
        CatalogSettings(catalog: catalog!),
        const SizedBox(height: 20),
      ],
      BackupControls(
        backup: VaultBackup(repository!.vault),
        onRestored: () async {
          await catalog?.initialize();
          await refreshAfterWrite();
        },
      ),
      const SizedBox(height: 20),
      if (updates != null) UpdateControls(updates: updates!),
      const SizedBox(height: 20),
      const VaultPanel(
        title: 'Release distribution',
        child: Text(
          'Official releases and update downloads come from Infamouspear/CardVault. Your collection remains outside replaceable installation files.',
        ),
      ),
      const SizedBox(height: 20),
      const Text(
        'Independent fan-made tracker. Not affiliated with Wizards of the Coast.',
        style: TextStyle(color: VaultColors.muted, fontSize: 12),
      ),
    ],
  );
  @override
  Widget build(BuildContext context) {
    if (game == 'vcard' && repository != null && !loading && error == null) {
      return GameWorkspace(
        repository: GameRepository(repository!.vault),
        initialTab: selected == 4 ? 5 : selected,
        desktop: widget.desktop,
        onMtg: (index) => setState(() {
          game = 'mtg';
          selected = index == 5
              ? 4
              : index < 4
              ? index
              : 0;
        }),
        settings: settings,
      );
    }
    return VaultShell(
      game: game,
      selected: selected,
      onSelected: (i) => setState(() => selected = i),
      onGame: (v) => setState(() => game = v),
      labels: labels,
      subtitles: subtitles,
      icons: icons,
      desktop: widget.desktop,
      loading: loading,
      error: error,
      onRetry: initialize,
      pages: [
        Dashboard(
          entries: entries,
          onAdd: () => setState(() => selected = 1),
          onView: view,
        ),
        BoosterForm(
          catalog: catalog,
          onSave: (entry) => save(entry),
          onSaved: () => setState(() => selected = 2),
        ),
        OpeningHistory(
          entries: entries,
          onView: view,
          onEdit: edit,
          onDelete: delete,
        ),
        if (repository != null)
          CollectionGallery(
            game: 'mtg',
            active: selected == 3,
            revision: entries,
            repository: CollectionRepository(repository!.vault),
          ),
        if (repository == null) const SizedBox.shrink(),
        if (repository != null) settings() else const SizedBox.shrink(),
      ],
    );
  }
}
