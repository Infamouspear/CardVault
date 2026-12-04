import 'package:flutter/material.dart';

import '../data/app_updates.dart';
import 'components.dart';
import 'theme.dart';

class UpdateControls extends StatelessWidget {
  final AppUpdates updates;
  const UpdateControls({super.key, required this.updates});
  Future<void> install(BuildContext context) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Install CardVault ${updates.latest!.version}?',
          style: displayStyle(26),
        ),
        content: Text(
          updates.platform == 'windows'
              ? 'Save any unfinished entry first. CardVault will save a recovery snapshot, close, install the verified update and reopen. Your collection stays in its current data folder.'
              : 'Android will ask you to confirm installation. Keep CardVault installed; updating preserves its data.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Install update'),
          ),
        ],
      ),
    );
    if (yes == true) await updates.install();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: updates,
    builder: (context, _) => VaultPanel(
      title: 'Updates',
      subtitle: 'Official release source: Infamouspear/CardVault',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Installed version: ${updates.installed} (build ${updates.installedBuild})',
          ),
          const SizedBox(height: 8),
          Text(
            'Latest available: ${updates.latest?.version ?? 'No newer version found'}',
          ),
          const SizedBox(height: 8),
          Semantics(
            liveRegion: true,
            child: Text(
              updates.status,
              style: const TextStyle(color: VaultColors.muted),
            ),
          ),
          if (updates.lastInstallResult != null) ...[
            const SizedBox(height: 8),
            Text(
              'Last installation: ${updates.lastInstallResult}',
              style: const TextStyle(color: VaultColors.muted),
            ),
          ],
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Automatically check for updates'),
            subtitle: const Text(
              'Checks at launch and periodically. Installation always needs confirmation.',
            ),
            value: updates.automatic,
            onChanged: updates.busy || updates.installing
                ? null
                : (value) async {
                    try {
                      await updates.setAutomatic(value);
                    } catch (_) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Could not save update preference. Try again.',
                            ),
                          ),
                        );
                      }
                    }
                  },
          ),
          if (updates.latest != null) ...[
            const SizedBox(height: 12),
            Text('Release notes', style: displayStyle(22)),
            const SizedBox(height: 8),
            SelectableText(
              updates.latest!.notes.isEmpty
                  ? 'No release notes supplied.'
                  : updates.latest!.notes,
            ),
          ],
          if (updates.busy) ...[
            const SizedBox(height: 16),
            LinearProgressIndicator(
              value: updates.status.startsWith('Downloading')
                  ? updates.progress
                  : null,
            ),
            const SizedBox(height: 8),
            if (updates.status.startsWith('Downloading'))
              Text('${(updates.progress * 100).toStringAsFixed(0)}%'),
          ],
          const SizedBox(height: 16),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              OutlinedButton(
                onPressed: updates.busy || updates.installing
                    ? null
                    : () => updates.check(),
                child: const Text('Check for Updates'),
              ),
              if (updates.latest != null && updates.downloaded == null)
                FilledButton.icon(
                  onPressed: updates.busy || updates.installing
                      ? null
                      : () => updates.download(),
                  icon: const Icon(Icons.download_outlined),
                  label: const Text('Download update'),
                ),
              if (updates.downloaded != null)
                FilledButton.icon(
                  onPressed: updates.busy || updates.installing
                      ? null
                      : () => install(context),
                  icon: const Icon(Icons.system_update_outlined),
                  label: const Text('Install update'),
                ),
              if (updates.busy && updates.status.startsWith('Downloading'))
                TextButton(
                  onPressed: updates.cancel,
                  child: const Text('Cancel download'),
                ),
            ],
          ),
        ],
      ),
    ),
  );
}
