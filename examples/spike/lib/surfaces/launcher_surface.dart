import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../state/shell_state.dart';
import '../theme/shell_theme.dart';

class LauncherSurface extends StatefulWidget {
  const LauncherSurface({super.key});

  @override
  State<LauncherSurface> createState() => _LauncherSurfaceState();
}

class _LauncherSurfaceState extends State<LauncherSurface> {
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocusNode = FocusNode();
  final FocusNode _keyboardFocusNode = FocusNode();

  String _searchQuery = '';
  String _selectedCategory = 'All';
  int _selectedIndex = 0;
  bool _isGridView = false;

  final List<_AppItem> _apps = [
    _AppItem(
      id: 'terminal',
      title: 'Terminal',
      command: 'alacritty',
      description: 'GPU-accelerated terminal emulator',
      category: 'Development',
      icon: Icons.terminal,
      iconColor: ShellTheme.accent,
    ),
    _AppItem(
      id: 'code',
      title: 'VS Code',
      command: 'code .',
      description: 'Extensible code editor & IDE',
      category: 'Development',
      icon: Icons.code,
      iconColor: ShellTheme.accentSecondary,
    ),
    _AppItem(
      id: 'browser',
      title: 'Firefox',
      command: 'firefox',
      description: 'Fast, private web browser',
      category: 'Internet',
      icon: Icons.travel_explore,
      iconColor: ShellTheme.accentPeach,
    ),
    _AppItem(
      id: 'files',
      title: 'Files',
      command: 'nautilus',
      description: 'Browse desktop folders and storage',
      category: 'System',
      icon: Icons.folder_open,
      iconColor: ShellTheme.accentYellow,
    ),
    _AppItem(
      id: 'media',
      title: 'Music Player',
      command: 'amberol',
      description: 'Hi-Fi Audio Player & Visualizer',
      category: 'Multimedia',
      icon: Icons.music_note,
      iconColor: ShellTheme.accentPink,
    ),
    _AppItem(
      id: 'monitor',
      title: 'System Monitor',
      command: 'shellhost monitor',
      description: 'Live hardware diagnostics and task manager',
      category: 'System',
      icon: Icons.monitor_heart,
      iconColor: ShellTheme.accentMint,
    ),
    _AppItem(
      id: 'settings',
      title: 'System Settings',
      command: 'shellhost settings',
      description: 'Shellhost appearance, displays & audio',
      category: 'System',
      icon: Icons.settings,
      iconColor: ShellTheme.accentSecondary,
    ),
    _AppItem(
      id: 'chat',
      title: 'Discord',
      command: 'discord',
      description: 'Voice, video, and text communication',
      category: 'Internet',
      icon: Icons.chat,
      iconColor: ShellTheme.accentCyan,
    ),
    _AppItem(
      id: '3d',
      title: 'Blender',
      command: 'blender',
      description: '3D modeling, rendering, and animation',
      category: 'Multimedia',
      icon: Icons.view_in_ar,
      iconColor: ShellTheme.accentPeach,
    ),
    _AppItem(
      id: 'calc',
      title: 'Calculator',
      command: 'gnome-calculator',
      description: 'Standard, scientific, and financial calculator',
      category: 'Utilities',
      icon: Icons.calculate_outlined,
      iconColor: ShellTheme.accentYellow,
    ),
    _AppItem(
      id: 'notes',
      title: 'Notes',
      command: 'gnome-text-editor',
      description: 'Markdown scratchpad and quick logs',
      category: 'Utilities',
      icon: Icons.edit_note,
      iconColor: ShellTheme.accentMint,
    ),
    _AppItem(
      id: 'camera',
      title: 'Camera',
      command: 'snapshot',
      description: 'Wayland PipeWire webcam capture',
      category: 'Multimedia',
      icon: Icons.camera_alt_outlined,
      iconColor: ShellTheme.accentRed,
    ),
  ];

  List<_AppItem> get _filteredApps {
    return _apps.where((app) {
      final matchesCat =
          _selectedCategory == 'All' || app.category == _selectedCategory;
      final matchesQuery = _searchQuery.isEmpty ||
          app.title.toLowerCase().contains(_searchQuery.toLowerCase()) ||
          app.description.toLowerCase().contains(_searchQuery.toLowerCase()) ||
          app.command.toLowerCase().contains(_searchQuery.toLowerCase());
      return matchesCat && matchesQuery;
    }).toList();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _searchFocusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocusNode.dispose();
    _keyboardFocusNode.dispose();
    super.dispose();
  }

  void _launchApp(_AppItem app) {
    final state = ShellState.instance;
    state.focusedApp = app.title;
    state.toggleLauncher();

    if (app.id == 'settings') {
      state.showSettings = true;
    } else if (app.id == 'monitor') {
      state.showMonitor = true;
    }
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;

    final state = ShellState.instance;
    final filtered = _filteredApps;

    if (event.logicalKey == LogicalKeyboardKey.escape) {
      state.toggleLauncher();
      return KeyEventResult.handled;
    }

    if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      if (filtered.isNotEmpty) {
        setState(() {
          _selectedIndex = (_selectedIndex + 1) % filtered.length;
        });
      }
      return KeyEventResult.handled;
    }

    if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      if (filtered.isNotEmpty) {
        setState(() {
          _selectedIndex =
              (_selectedIndex - 1 + filtered.length) % filtered.length;
        });
      }
      return KeyEventResult.handled;
    }

    if (event.logicalKey == LogicalKeyboardKey.enter) {
      if (filtered.isNotEmpty && _selectedIndex < filtered.length) {
        _launchApp(filtered[_selectedIndex]);
      }
      return KeyEventResult.handled;
    }

    if (event.logicalKey == LogicalKeyboardKey.tab) {
      const cats = [
        'All',
        'Development',
        'Internet',
        'Multimedia',
        'System',
        'Utilities'
      ];
      final nextIdx = (cats.indexOf(_selectedCategory) + 1) % cats.length;
      setState(() {
        _selectedCategory = cats[nextIdx];
        _selectedIndex = 0;
      });
      return KeyEventResult.handled;
    }

    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ShellState.instance,
      builder: (context, _) {
        final state = ShellState.instance;
        final filtered = _filteredApps;

        if (_selectedIndex >= filtered.length) {
          _selectedIndex = (filtered.length - 1).clamp(0, 999);
        }

        return MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ShellTheme.createTheme(),
          home: Scaffold(
            backgroundColor: Colors.transparent,
            body: Focus(
              focusNode: _keyboardFocusNode,
              onKeyEvent: _handleKeyEvent,
              child: GestureDetector(
                onTap: state.toggleLauncher,
                behavior: HitTestBehavior.opaque,
                child: Container(
                  width: double.infinity,
                  height: double.infinity,
                  color: const Color(0x99000000),
                  alignment: Alignment.center,
                  child: GestureDetector(
                    onTap: () {},
                    child: Container(
                      width: 640,
                      constraints: const BoxConstraints(maxHeight: 540),
                      margin: const EdgeInsets.symmetric(horizontal: 24),
                      decoration: BoxDecoration(
                        color: ShellTheme.bgDark.withValues(alpha: 0.95),
                        borderRadius: ShellTheme.radiusLg,
                        border: Border.all(
                          color: ShellTheme.borderLight,
                          width: 1.2,
                        ),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0xCC000000),
                            blurRadius: 36,
                            offset: Offset(0, 12),
                          ),
                          BoxShadow(
                            color: Color(0x3389B4FA),
                            blurRadius: 20,
                            offset: Offset(0, 0),
                          ),
                        ],
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: ShellTheme.bgSurface,
                              border: Border(
                                bottom: BorderSide(
                                    color: ShellTheme.border, width: 1.0),
                              ),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(8),
                                  decoration: BoxDecoration(
                                    color: ShellTheme.accent
                                        .withValues(alpha: 0.15),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    Icons.search,
                                    size: 18,
                                    color: ShellTheme.accent,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: TextField(
                                    controller: _searchController,
                                    focusNode: _searchFocusNode,
                                    autofocus: true,
                                    onChanged: (v) {
                                      setState(() {
                                        _searchQuery = v;
                                        _selectedIndex = 0;
                                      });
                                    },
                                    style: const TextStyle(
                                      color: ShellTheme.textPrimary,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w500,
                                    ),
                                    decoration: InputDecoration(
                                      isDense: true,
                                      border: InputBorder.none,
                                      hintText:
                                          'Type to search applications, utilities...',
                                      hintStyle: const TextStyle(
                                        color: ShellTheme.textMuted,
                                        fontSize: 14,
                                      ),
                                      suffixIcon: _searchQuery.isNotEmpty
                                          ? IconButton(
                                              icon: const Icon(Icons.clear,
                                                  size: 16),
                                              color: ShellTheme.textMuted,
                                              onPressed: () {
                                                setState(() {
                                                  _searchController.clear();
                                                  _searchQuery = '';
                                                  _selectedIndex = 0;
                                                });
                                              },
                                            )
                                          : null,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Tooltip(
                                  message: _isGridView
                                      ? 'Switch to List view'
                                      : 'Switch to Grid view',
                                  child: IconButton(
                                    icon: Icon(
                                      _isGridView
                                          ? Icons.view_list
                                          : Icons.grid_view,
                                      size: 18,
                                    ),
                                    color: ShellTheme.textSecondary,
                                    onPressed: () {
                                      setState(
                                          () => _isGridView = !_isGridView);
                                    },
                                  ),
                                ),
                                const SizedBox(width: 4),
                                Tooltip(
                                  message: 'Close (Esc)',
                                  child: IconButton(
                                    icon: const Icon(Icons.close, size: 18),
                                    color: ShellTheme.textMuted,
                                    onPressed: state.toggleLauncher,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 8),
                            color: ShellTheme.bgDark,
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: [
                                  'All',
                                  'Development',
                                  'Internet',
                                  'Multimedia',
                                  'System',
                                  'Utilities',
                                ].map((cat) {
                                  final isSelected = _selectedCategory == cat;
                                  return Padding(
                                    padding: const EdgeInsets.only(right: 8),
                                    child: FilterChip(
                                      label: Text(cat),
                                      selected: isSelected,
                                      onSelected: (_) {
                                        setState(() {
                                          _selectedCategory = cat;
                                          _selectedIndex = 0;
                                        });
                                      },
                                      backgroundColor: ShellTheme.bgSurface,
                                      selectedColor: ShellTheme.accent
                                          .withValues(alpha: 0.2),
                                      labelStyle: TextStyle(
                                        color: isSelected
                                            ? ShellTheme.accent
                                            : ShellTheme.textSecondary,
                                        fontSize: 11,
                                        fontWeight: isSelected
                                            ? FontWeight.w600
                                            : FontWeight.normal,
                                      ),
                                      side: BorderSide(
                                        color: isSelected
                                            ? ShellTheme.accent
                                            : ShellTheme.border,
                                        width: 1,
                                      ),
                                      shape: const RoundedRectangleBorder(
                                        borderRadius: ShellTheme.radiusPill,
                                      ),
                                    ),
                                  );
                                }).toList(),
                              ),
                            ),
                          ),
                          Expanded(
                            child: filtered.isEmpty
                                ? Center(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: const [
                                        Icon(Icons.search_off,
                                            size: 36,
                                            color: ShellTheme.textMuted),
                                        SizedBox(height: 8),
                                        Text(
                                          'No matching applications',
                                          style: TextStyle(
                                              color: ShellTheme.textMuted,
                                              fontSize: 13),
                                        ),
                                      ],
                                    ),
                                  )
                                : _isGridView
                                    ? _buildGridView(filtered)
                                    : _buildListView(filtered),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 8),
                            decoration: BoxDecoration(
                              color: ShellTheme.bgSurface,
                              border: Border(
                                top: BorderSide(
                                    color: ShellTheme.border, width: 1.0),
                              ),
                            ),
                            child: Row(
                              children: [
                                _buildKeyHint('↑/↓', 'Navigate'),
                                const SizedBox(width: 12),
                                _buildKeyHint('Enter', 'Launch'),
                                const SizedBox(width: 12),
                                _buildKeyHint('Tab', 'Category'),
                                const SizedBox(width: 12),
                                _buildKeyHint('Esc', 'Close'),
                                const Spacer(),
                                Text(
                                  '${filtered.length} apps',
                                  style: const TextStyle(
                                    color: ShellTheme.textMuted,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildListView(List<_AppItem> filtered) {
    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      itemCount: filtered.length,
      itemBuilder: (context, index) {
        final app = filtered[index];
        final isSelected = index == _selectedIndex;

        return GestureDetector(
          onTap: () => _launchApp(app),
          child: MouseRegion(
            onEnter: (_) => setState(() => _selectedIndex = index),
            cursor: SystemMouseCursors.click,
            child: AnimatedContainer(
              duration: ShellTheme.animFast,
              margin: const EdgeInsets.symmetric(vertical: 3),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: isSelected
                    ? ShellTheme.accent.withValues(alpha: 0.15)
                    : Colors.transparent,
                borderRadius: ShellTheme.radiusMd,
                border: Border.all(
                  color: isSelected
                      ? ShellTheme.accent.withValues(alpha: 0.6)
                      : Colors.transparent,
                  width: 1,
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: app.iconColor.withValues(alpha: 0.15),
                      borderRadius: ShellTheme.radiusSm,
                    ),
                    child: Center(
                      child: Icon(app.icon, size: 20, color: app.iconColor),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              app.title,
                              style: TextStyle(
                                color: isSelected
                                    ? ShellTheme.textPrimary
                                    : ShellTheme.textSecondary,
                                fontSize: 13,
                                fontWeight: isSelected
                                    ? FontWeight.bold
                                    : FontWeight.w600,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              app.command,
                              style: TextStyle(
                                color: ShellTheme.textMuted,
                                fontSize: 11,
                                fontFamily: 'monospace',
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          app.description,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: ShellTheme.textMuted,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: ShellTheme.bgCard,
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: ShellTheme.border, width: 0.5),
                    ),
                    child: Text(
                      app.category,
                      style: const TextStyle(
                        color: ShellTheme.textMuted,
                        fontSize: 9,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  if (isSelected) ...[
                    const SizedBox(width: 8),
                    Icon(
                      Icons.keyboard_return,
                      size: 14,
                      color: ShellTheme.accent,
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildGridView(List<_AppItem> filtered) {
    return GridView.builder(
      padding: const EdgeInsets.all(12),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
        childAspectRatio: 2.3,
      ),
      itemCount: filtered.length,
      itemBuilder: (context, index) {
        final app = filtered[index];
        final isSelected = index == _selectedIndex;

        return GestureDetector(
          onTap: () => _launchApp(app),
          child: MouseRegion(
            onEnter: (_) => setState(() => _selectedIndex = index),
            cursor: SystemMouseCursors.click,
            child: AnimatedContainer(
              duration: ShellTheme.animFast,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: isSelected
                    ? ShellTheme.accent.withValues(alpha: 0.15)
                    : ShellTheme.bgSurface,
                borderRadius: ShellTheme.radiusMd,
                border: Border.all(
                  color: isSelected ? ShellTheme.accent : ShellTheme.border,
                  width: 1,
                ),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: app.iconColor.withValues(alpha: 0.15),
                      borderRadius: ShellTheme.radiusSm,
                    ),
                    child: Icon(app.icon, size: 20, color: app.iconColor),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          app.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: isSelected
                                ? ShellTheme.textPrimary
                                : ShellTheme.textSecondary,
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          app.command,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: ShellTheme.textMuted,
                            fontSize: 10,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildKeyHint(String key, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
          decoration: BoxDecoration(
            color: ShellTheme.bgCard,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: ShellTheme.borderLight, width: 0.8),
          ),
          child: Text(
            key,
            style: const TextStyle(
              color: ShellTheme.textPrimary,
              fontSize: 10,
              fontFamily: 'monospace',
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: const TextStyle(
            color: ShellTheme.textMuted,
            fontSize: 10,
          ),
        ),
      ],
    );
  }
}

class _AppItem {
  final String id;
  final String title;
  final String command;
  final String description;
  final String category;
  final IconData icon;
  final Color iconColor;

  _AppItem({
    required this.id,
    required this.title,
    required this.command,
    required this.description,
    required this.category,
    required this.icon,
    required this.iconColor,
  });
}
