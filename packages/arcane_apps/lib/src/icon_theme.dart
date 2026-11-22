import 'dart:io';

class IconTheme {
  IconTheme({
    List<String>? iconDirs,
    String? themeName,
    List<String>? fallbackThemes,
  })  : _iconDirs = iconDirs ?? _defaultIconDirs(),
        _themeName = themeName ?? detectIconTheme(),
        _fallbackThemes = fallbackThemes ?? const ['hicolor'];

  final List<String> _iconDirs;
  final String _themeName;
  final List<String> _fallbackThemes;
  final Map<String, Future<Map<String, String>>> _indexCache = {};
  final Map<String, Future<List<String>>> _inheritsCache = {};
  final Map<String, String?> _resolvedCache = {};

  String get themeName => _themeName;

  Future<String?> lookup(String name, {int size = 48}) async {
    if (name.isEmpty) return null;
    final cacheKey = '$name|$size';
    if (_resolvedCache.containsKey(cacheKey)) {
      return _resolvedCache[cacheKey];
    }
    final resolved = await _resolve(name, size);
    _resolvedCache[cacheKey] = resolved;
    return resolved;
  }

  Future<String?> lookupAny(List<String> names, {int size = 48}) async {
    for (final name in names) {
      final path = await lookup(name, size: size);
      if (path != null) return path;
    }
    return null;
  }

  Future<String?> _resolve(String name, int size) async {
    if (name.startsWith('/')) {
      return await File(name).exists() ? name : null;
    }
    final chain = await _themeChain();
    for (final candidate in _candidateNames(name)) {
      for (final theme in chain) {
        for (final dir in _iconDirs) {
          final index = await _themeIndex(dir, theme);
          final path = index[candidate];
          if (path != null) return path;
        }
      }
      for (final dir in _iconDirs) {
        final path = '$dir/$candidate';
        if (await File(path).exists()) return path;
      }
    }
    return null;
  }

  Iterable<String> _candidateNames(String name) sync* {
    yield '$name.svg';
    yield '$name-symbolic.svg';
    yield '$name.png';
    yield '$name-symbolic.png';
    yield '$name.xpm';
  }

  Future<List<String>> _themeChain() async {
    final chain = <String>[];
    final visited = <String>{};
    var current = _themeName;
    while (current.isNotEmpty && visited.add(current)) {
      chain.add(current);
      final parents = await _inherits(current);
      current = parents.isEmpty ? '' : parents.first;
    }
    for (final fallback in _fallbackThemes) {
      if (visited.add(fallback)) chain.add(fallback);
    }
    return chain;
  }

  Future<List<String>> _inherits(String theme) {
    return _inheritsCache.putIfAbsent(theme, () => _readInherits(theme));
  }

  Future<List<String>> _readInherits(String theme) async {
    final values = <String>[];
    for (final dir in _iconDirs) {
      final indexTheme = File('$dir/$theme/index.theme');
      if (!await indexTheme.exists()) continue;
      try {
        final content = await indexTheme.readAsString();
        for (final line in content.split('\n')) {
          final trimmed = line.trim();
          if (!trimmed.startsWith('Inherits=')) continue;
          final raw = trimmed.substring('Inherits='.length);
          values.addAll(
            raw
                .split(',')
                .map((item) => item.trim())
                .where((item) => item.isNotEmpty),
          );
        }
      } on FileSystemException {
        continue;
      }
      if (values.isNotEmpty) break;
    }
    return List.unmodifiable(values);
  }

  Future<Map<String, String>> _themeIndex(String iconDir, String theme) {
    final key = '$iconDir/$theme';
    return _indexCache.putIfAbsent(key, () => _readIndex(key));
  }

  Future<Map<String, String>> _readIndex(String key) async {
    final index = <String, String>{};
    final root = Directory(key);
    if (!await root.exists()) return index;
    try {
      await for (final entity in root.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is! File) continue;
        final fileName = entity.path.split('/').last;
        if (!_isIconFile(fileName)) continue;
        final existing = index[fileName];
        if (existing == null || _preferPath(entity.path, existing)) {
          index[fileName] = entity.path;
        }
      }
    } on FileSystemException {
      return index;
    }
    return Map.unmodifiable(index);
  }

  bool _isIconFile(String fileName) {
    return fileName.endsWith('.svg') ||
        fileName.endsWith('.png') ||
        fileName.endsWith('.xpm');
  }

  bool _preferPath(String candidate, String existing) {
    if (candidate.endsWith('.svg') && !existing.endsWith('.svg')) return true;
    if (existing.endsWith('.svg') && !candidate.endsWith('.svg')) return false;
    return candidate.length < existing.length;
  }

  void clearCache() {
    _indexCache.clear();
    _inheritsCache.clear();
    _resolvedCache.clear();
  }
}

String detectIconTheme() {
  final home = Platform.environment['HOME'];
  final candidates = <String>[
    if (home != null) '$home/.config/gtk-4.0/settings.ini',
    if (home != null) '$home/.config/gtk-3.0/settings.ini',
    '/etc/gtk-4.0/settings.ini',
    '/etc/gtk-3.0/settings.ini',
  ];
  for (final candidate in candidates) {
    final file = File(candidate);
    if (!file.existsSync()) continue;
    try {
      for (final line in file.readAsStringSync().split('\n')) {
        final trimmed = line.trim();
        if (!trimmed.startsWith('gtk-icon-theme-name')) continue;
        final separator = trimmed.indexOf('=');
        if (separator < 0) continue;
        final value = trimmed.substring(separator + 1).trim();
        if (value.isNotEmpty) return value;
      }
    } on FileSystemException {
      continue;
    }
  }
  return 'hicolor';
}

List<String> _defaultIconDirs() {
  final dirs = <String>[];
  final dataHome = Platform.environment['XDG_DATA_HOME'];
  final home = Platform.environment['HOME'];
  if (dataHome != null && dataHome.isNotEmpty) {
    dirs.add('$dataHome/icons');
  } else if (home != null && home.isNotEmpty) {
    dirs.add('$home/.local/share/icons');
  }
  final dataDirs = Platform.environment['XDG_DATA_DIRS'];
  if (dataDirs != null && dataDirs.isNotEmpty) {
    for (final dir in dataDirs.split(':')) {
      if (dir.isNotEmpty) dirs.add('$dir/icons');
    }
  } else {
    dirs.add('/usr/local/share/icons');
    dirs.add('/usr/share/icons');
  }
  dirs.add('/usr/share/pixmaps');
  return dirs;
}
