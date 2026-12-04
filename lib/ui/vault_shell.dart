import 'dart:io';

import 'package:flutter/material.dart';

import 'components.dart';
import 'theme.dart';

/// One navigation, header and page layout for every supported game.
class VaultShell extends StatefulWidget {
  final String game;
  final int selected;
  final ValueChanged<int> onSelected;
  final ValueChanged<String> onGame;
  final List<String> labels, subtitles;
  final List<IconData> icons;
  final List<Widget> pages;
  final bool loading;
  final String? error;
  final VoidCallback? onRetry;
  final bool? desktop;
  const VaultShell({
    super.key,
    required this.game,
    required this.selected,
    required this.onSelected,
    required this.onGame,
    required this.labels,
    required this.subtitles,
    required this.icons,
    required this.pages,
    this.loading = false,
    this.error,
    this.onRetry,
    this.desktop,
  });
  @override
  State<VaultShell> createState() => _VaultShellState();
}

class _VaultShellState extends State<VaultShell> {
  late final scrollControllers = List.generate(
    widget.pages.length,
    (_) => ScrollController(),
  );
  @override
  void dispose() {
    for (final c in scrollControllers) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final desktop = widget.desktop ?? Platform.isWindows;
      final sidebar = desktop || box.maxWidth >= 900;
      final expanded = box.maxWidth >= 1000;
      final selected = widget.selected, game = widget.game;
      final labels = widget.labels,
          subtitles = widget.subtitles,
          icons = widget.icons,
          pages = widget.pages;
      final loading = widget.loading, error = widget.error;
      return Scaffold(
        appBar: sidebar
            ? null
            : AppBar(
                title: const VaultBrand(),
                actions: [TcgMenu(game: game, onChanged: widget.onGame)],
              ),
        bottomNavigationBar: sidebar
            ? null
            : NavigationBar(
                selectedIndex: selected,
                onDestinationSelected: (i) => widget.onSelected(i),
                destinations: List.generate(
                  labels.length,
                  (i) => NavigationDestination(
                    icon: Icon(icons[i]),
                    label: labels[i],
                  ),
                ),
              ),
        body: SafeArea(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (sidebar)
                _CollectorSidebar(
                  expanded: expanded,
                  selected: selected,
                  labels: labels,
                  icons: icons,
                  onSelected: widget.onSelected,
                  game: game,
                  onGame: widget.onGame,
                ),
              Expanded(
                child: loading
                    ? const Center(
                        child: CircularProgressIndicator(
                          semanticsLabel: 'Opening your local vault',
                        ),
                      )
                    : error != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: VaultEmpty(
                            title: 'Your vault needs attention',
                            message: error,
                            action: FilledButton(
                              onPressed: widget.onRetry,
                              child: const Text('Retry loading'),
                            ),
                          ),
                        ),
                      )
                    : IndexedStack(
                        index: selected,
                        children: List.generate(
                          labels.length,
                          (i) => Scrollbar(
                            controller: scrollControllers[i],
                            child: SingleChildScrollView(
                              controller: scrollControllers[i],
                              padding: EdgeInsets.all(
                                box.maxWidth < 550 ? 16 : 28,
                              ),
                              child: Center(
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 1300,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'YOUR PERSONAL VAULT',
                                        style: const TextStyle(
                                          fontSize: 10,
                                          letterSpacing: 2,
                                          color: VaultColors.gold,
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                      Wrap(
                                        alignment: WrapAlignment.spaceBetween,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        spacing: 20,
                                        runSpacing: 12,
                                        children: [
                                          Text(
                                            labels[i],
                                            style: displayStyle(
                                              box.maxWidth < 550 ? 30 : 36,
                                            ),
                                          ),
                                          SizedBox(
                                            width: 240,
                                            child: DropdownButton<String>(
                                              value: game,
                                              isExpanded: true,
                                              items: const [
                                                DropdownMenuItem(
                                                  value: 'mtg',
                                                  child: Text(
                                                    'Magic: The Gathering',
                                                  ),
                                                ),
                                                DropdownMenuItem(
                                                  value: 'vcard',
                                                  child: Text('vCard'),
                                                ),
                                              ],
                                              onChanged: (value) =>
                                                  widget.onGame(value!),
                                            ),
                                          ),
                                          if (i == 0)
                                            FilledButton.icon(
                                              onPressed: () =>
                                                  widget.onSelected(1),
                                              icon: const Icon(
                                                Icons.add,
                                                size: 19,
                                              ),
                                              label: const Text('Add Booster'),
                                            ),
                                        ],
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        subtitles[i],
                                        style: const TextStyle(
                                          color: VaultColors.muted,
                                        ),
                                      ),
                                      const SizedBox(height: 28),
                                      pages[i],
                                      const SizedBox(height: 24),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class TcgMenu extends StatelessWidget {
  final String game;
  final ValueChanged<String> onChanged;
  final bool compact;
  const TcgMenu({
    super.key,
    required this.game,
    required this.onChanged,
    this.compact = false,
  });
  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    tooltip: 'Select trading card game',
    initialValue: game,
    onSelected: onChanged,
    itemBuilder: (_) => const [
      PopupMenuItem(value: 'mtg', child: Text('Magic: The Gathering')),
      PopupMenuItem(value: 'vcard', child: Text('vCard')),
    ],
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!compact)
            Text(
              game == 'mtg' ? 'MTG' : 'vCard',
              style: const TextStyle(color: VaultColors.gold),
            ),
          const Icon(Icons.arrow_drop_down, color: VaultColors.gold),
        ],
      ),
    ),
  );
}

class _CollectorSidebar extends StatelessWidget {
  final bool expanded;
  final int selected;
  final List<String> labels;
  final List<IconData> icons;
  final ValueChanged<int> onSelected;
  final String game;
  final ValueChanged<String> onGame;
  const _CollectorSidebar({
    required this.expanded,
    required this.selected,
    required this.labels,
    required this.icons,
    required this.onSelected,
    required this.game,
    required this.onGame,
  });
  @override
  Widget build(BuildContext context) => Container(
    width: expanded ? 224 : 72,
    decoration: const BoxDecoration(
      color: VaultColors.sidebar,
      border: Border(right: BorderSide(color: VaultColors.border)),
    ),
    child: Column(
      children: [
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: expanded ? 20 : 12,
            vertical: 28,
          ),
          child: expanded ? const VaultBrand() : const VaultEmblem(),
        ),
        TcgMenu(game: game, onChanged: onGame, compact: !expanded),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(vertical: 12),
            children: List.generate(
              labels.length,
              (i) => Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Tooltip(
                  message: labels[i],
                  child: Material(
                    color: selected == i
                        ? VaultColors.border
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => onSelected(i),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 16,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              icons[i],
                              size: 22,
                              color: selected == i
                                  ? VaultColors.gold
                                  : VaultColors.muted,
                            ),
                            if (expanded) ...[
                              const SizedBox(width: 14),
                              Expanded(
                                child: Text(
                                  labels[i],
                                  style: TextStyle(
                                    color: selected == i
                                        ? VaultColors.hoverGold
                                        : VaultColors.muted,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (expanded)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'LOCAL VAULT • THE COLLECTOR',
              style: TextStyle(
                color: VaultColors.muted,
                fontSize: 10,
                letterSpacing: 1,
              ),
            ),
          ),
      ],
    ),
  );
}
