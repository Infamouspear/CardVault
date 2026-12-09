import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../data/vault_backup.dart';
import '../models/booster_entry.dart';
import 'components.dart';
import 'theme.dart';

class BackupControls extends StatefulWidget {
  final VaultBackup backup;
  final Future<void> Function() onRestored;
  const BackupControls({
    super.key,
    required this.backup,
    required this.onRestored,
  });
  @override
  State<BackupControls> createState() => _BackupControlsState();
}

class _BackupControlsState extends State<BackupControls> {
  bool busy = false;
  String? recoveryPath;
  Future<void> exportBackup() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final bytes = await widget.backup.exportBytes();
      final path = await FilePicker.platform.saveFile(
        dialogTitle: 'Save CardVault backup',
        fileName: 'CardVault-backup-${calendarDate(DateTime.now())}.json',
        type: FileType.custom,
        allowedExtensions: ['json'],
        bytes: bytes,
        lockParentWindow: true,
      );
      if (path != null && mounted) {
        notify(
          context,
          'Backup saved. Includes collection identities, variants, quantities, checklists, booster history and purchases.',
        );
      }
    } catch (_) {
      if (mounted) {
        notify(
          context,
          'Could not save the backup. Your vault is unchanged.',
          error: true,
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> importBackup() async {
    if (busy) return;
    setState(() => busy = true);
    try {
      final selection = await FilePicker.platform.pickFiles(
        dialogTitle: 'Choose a CardVault backup',
        type: FileType.custom,
        allowedExtensions: ['json'],
        withData: false,
        withReadStream: true,
        lockParentWindow: true,
      );
      if (selection == null || !mounted) return;
      final file = selection.files.single;
      if (file.size > VaultBackup.maxBytes) {
        throw const FormatException('Backup exceeds 200 MB.');
      }
      final stream =
          file.readStream ??
          (file.path == null ? null : File(file.path!).openRead());
      if (stream == null) {
        throw const FormatException('Could not read the selected backup.');
      }
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in stream) {
        if (bytes.length + chunk.length > VaultBackup.maxBytes) {
          throw const FormatException('Backup exceeds 200 MB.');
        }
        bytes.add(chunk);
      }
      final data = VaultBackup.decode(bytes.takeBytes());
      if (!mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Replace your vault from backup?'),
          content: Text(
            'Restore ${integerText(data.entries.length)} MTG openings and ${integerText(data.gameRecords.length)} multi-TCG records? This replaces history and ownership for ALL games. A recovery backup of your current vault will be saved first. Individual card ownership and catalog metadata are included. Cached artwork can be downloaded again. Older backups retain their original booster and purchase records.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Restore backup'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      final path = await widget.backup.restore(data);
      if (!mounted) return;
      setState(() => recoveryPath = path);
      await widget.onRestored();
      if (mounted) notify(context, 'Backup restored. Statistics refreshed.');
    } on FormatException catch (error) {
      if (mounted) notify(context, error.message, error: true);
    } catch (_) {
      if (mounted) {
        notify(
          context,
          'Restore failed. Reload your vault to check its status. A failed database transaction leaves the original history intact.',
          error: true,
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => VaultPanel(
    title: 'Backup and restore',
    subtitle: 'Save a portable JSON backup of all games, ownership, boxes, openings and set metadata.',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            OutlinedButton.icon(
              onPressed: busy ? null : exportBackup,
              icon: const Icon(Icons.save_alt),
              label: const Text('Save backup'),
            ),
            OutlinedButton.icon(
              onPressed: busy ? null : importBackup,
              icon: const Icon(Icons.restore),
              label: const Text('Restore backup'),
            ),
          ],
        ),
        if (busy)
          const Padding(
            padding: EdgeInsets.only(top: 16),
            child: LinearProgressIndicator(
              semanticsLabel: 'Backup operation in progress',
            ),
          ),
        if (recoveryPath != null) ...[
          const SizedBox(height: 16),
          const Text(
            'Pre-restore recovery backup',
            style: TextStyle(color: VaultColors.muted),
          ),
          const SizedBox(height: 8),
          SelectableText(recoveryPath!),
        ],
      ],
    ),
  );
}
