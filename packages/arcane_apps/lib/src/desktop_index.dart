import 'dart:io';

import 'desktop_entry.dart';

class DesktopIndex {
  DesktopIndex({
    List<String>? dataDirs,
    String? dataHome,
    String? currentDesktop,
    bool includeNoDisplay = false,
  })  : _dataDirs = dataDirs ?? _xdgDataDirs(),
        _dataHome = dataHome ?? _xdgDataHome(),
        _currentDesktop = currentDesktop ?? _detectCurrentDesktop(),
        _includeNoDisplay = includeNoDisplay;

  final List<String> _dataDirs;
  final String _dataHome;
  final String _currentDesktop;
  final bool _includeNoDisplay;

  List<DesktopEntry> _entries = const [];
  Map<String, DesktopEntry> _byId = const {};

  List<DesktopEntry> get entries => _entries;

  Map<String, DesktopEntry> get byId => _byId;

  bool get isEmpty => _entries.isEmpty;

  Future<void> reload() async {
    final found = <String, DesktopEntry>{};
    final roots = <String>[
      if (_dataHome.isNotEmpty) '$_dataHome/applications',
      for (final dir in _dataDirs) '$dir/applications',
    ];
    for (final root in roots) {
      final directory = Directory(root);
      if (!await directory.exists()) continue;
      final files = <File>[];
      try {
        await for (final entity in directory.list(
          recursive: true,
          followLinks: false,
        )) {
          if (entity is File && entity.path.endsWith('.desktop')) {
            files.add(entity);
          }
        }
      } on FileSystemException {
        continue;
      }
      files.sort((a, b) => a.path.compareTo(b.path));
      for (final file in files) {
        final id = _idFor(root, file.path);
        if (found.containsKey(id)) continue;
        final entry = await DesktopEntry.read(file.path, id: id);
        if (entry == null) continue;
        if (!await _visible(entry)) continue;
        found[id] = entry;
      }
    }
    final entries = found.values.toList()
      ..sort(
        (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      );
    _entries = List.unmodifiable(entries);
    _byId = Map.unmodifiable(found);
  }

  DesktopEntry? entry(String id) => _byId[id];

  List<DesktopEntry> search(
    String query, {
    bool includeKeywords = true,
    bool includeComment = true,
  }) {
    final needle = query.trim().toLowerCase();
    if (needle.isEmpty) return _entries;
    final matches = <DesktopEntry>[];
    for (final entry in _entries) {
      if (_matches(entry, needle, includeKeywords, includeComment)) {
        matches.add(entry);
      }
    }
    matches.sort((a, b) => _score(b, needle).compareTo(_score(a, needle)));
    return matches;
  }

  List<DesktopEntry> byCategory(String category) {
    return _entries
        .where((entry) => entry.categories.contains(category))
        .toList();
  }

  List<DesktopEntry> byMimeType(String mimeType) {
    return _entries
        .where((entry) => entry.mimeTypes.contains(mimeType))
        .toList();
  }

  bool _matches(
    DesktopEntry entry,
    String needle,
    bool includeKeywords,
    bool includeComment,
  ) {
    if (entry.name.toLowerCase().contains(needle)) return true;
    if (entry.genericName.toLowerCase().contains(needle)) return true;
    if (includeComment && entry.comment.toLowerCase().contains(needle)) {
      return true;
    }
    if (includeKeywords &&
        entry.keywords
            .any((keyword) => keyword.toLowerCase().contains(needle))) {
      return true;
    }
    return false;
  }

  int _score(DesktopEntry entry, String needle) {
    final name = entry.name.toLowerCase();
    if (name == needle) return 100;
    if (name.startsWith(needle)) return 80;
    if (name.contains(needle)) return 60;
    if (entry.genericName.toLowerCase().contains(needle)) return 40;
    if (entry.keywords.any(
      (keyword) => keyword.toLowerCase().contains(needle),
    )) {
      return 20;
    }
    return 0;
  }

  Future<bool> _visible(DesktopEntry entry) async {
    if (entry.hidden) return false;
    if (!_includeNoDisplay && entry.noDisplay) return false;
    if (entry.onlyShowIn.isNotEmpty && !_desktopMatches(entry.onlyShowIn)) {
      return false;
    }
    if (entry.notShowIn.isNotEmpty && _desktopMatches(entry.notShowIn)) {
      return false;
    }
    if (entry.tryExec.isNotEmpty && !await _executableExists(entry.tryExec)) {
      return false;
    }
    return true;
  }

  bool _desktopMatches(List<String> values) {
    if (_currentDesktop.isEmpty) return false;
    final desktops = _currentDesktop.split(':');
    for (final desktop in desktops) {
      if (values.contains(desktop)) return true;
    }
    return false;
  }

  String _idFor(String root, String path) {
    var relative = path.substring(root.length);
    while (relative.startsWith('/')) {
      relative = relative.substring(1);
    }
    if (relative.endsWith('.desktop')) {
      relative = relative.substring(0, relative.length - 8);
    }
    return relative.replaceAll('/', '-');
  }
}

Future<bool> _executableExists(String executable) async {
  if (executable.startsWith('/')) return File(executable).exists();
  final path = Platform.environment['PATH'] ?? '';
  for (final dir in path.split(':')) {
    if (dir.isEmpty) continue;
    final candidate = File('$dir/$executable');
    if (await candidate.exists()) return true;
  }
  return false;
}

List<String> _xdgDataDirs() {
  final value = Platform.environment['XDG_DATA_DIRS'];
  if (value == null || value.isEmpty) {
    return const ['/usr/local/share', '/usr/share'];
  }
  return value.split(':').where((dir) => dir.isNotEmpty).toList();
}

String _xdgDataHome() {
  final value = Platform.environment['XDG_DATA_HOME'];
  if (value != null && value.isNotEmpty) return value;
  final home = Platform.environment['HOME'];
  if (home == null || home.isEmpty) return '';
  return '$home/.local/share';
}

String _detectCurrentDesktop() =>
    Platform.environment['XDG_CURRENT_DESKTOP'] ?? '';
