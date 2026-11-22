import 'dart:io';

class DesktopAction {
  const DesktopAction({
    required this.id,
    required this.name,
    required this.icon,
    required this.exec,
  });

  final String id;
  final String name;
  final String icon;
  final String exec;
}

class DesktopEntry {
  DesktopEntry._({
    required this.id,
    required this.path,
    required this.groups,
  });

  final String id;
  final String path;
  final Map<String, Map<String, String>> groups;

  Map<String, String> get _main => groups['Desktop Entry'] ?? const {};

  String get type => _main['Type'] ?? '';

  String get name => _localized('Name') ?? '';

  String get genericName => _localized('GenericName') ?? '';

  String get comment => _localized('Comment') ?? '';

  String get icon => _main['Icon'] ?? '';

  String get exec => _main['Exec'] ?? '';

  String get tryExec => _main['TryExec'] ?? '';

  String get workingDirectory => _main['Path'] ?? '';

  String get url => _main['URL'] ?? '';

  String get startupWMClass => _main['StartupWMClass'] ?? '';

  bool get terminal => _bool('Terminal');

  bool get noDisplay => _bool('NoDisplay');

  bool get hidden => _bool('Hidden');

  bool get dbusActivatable => _bool('DBusActivatable');

  bool get startupNotify => _bool('StartupNotify');

  bool get preferNonDefaultGpu => _bool('PrefersNonDefaultGPU');

  bool get singleMainWindow => _bool('SingleMainWindow');

  bool get isApplication => type == 'Application';

  bool get isLink => type == 'Link';

  bool get isDirectory => type == 'Directory';

  List<String> get categories => _list('Categories');

  List<String> get keywords => _list('Keywords');

  List<String> get mimeTypes => _list('MimeType');

  List<String> get onlyShowIn => _list('OnlyShowIn');

  List<String> get notShowIn => _list('NotShowIn');

  List<String> get actionIds => _list('Actions');

  List<DesktopAction> get actions {
    return [
      for (final actionId in actionIds)
        if (groups['Desktop Action $actionId'] case final group?)
          DesktopAction(
            id: actionId,
            name: group['Name'] ?? actionId,
            icon: group['Icon'] ?? '',
            exec: group['Exec'] ?? '',
          ),
    ];
  }

  DesktopAction? action(String actionId) {
    for (final item in actions) {
      if (item.id == actionId) return item;
    }
    return null;
  }

  String? localizedValue(String key, {String? locale}) {
    final main = _main;
    if (main.isEmpty) return null;
    final language = locale ?? _systemLocale();
    if (language.isNotEmpty) {
      final exact = main['$key[$language]'];
      if (exact != null) return exact;
      final short = language.split('.').first.split('@').first;
      final base = short.split('_').first;
      final shortValue = main['$key[$short]'];
      if (shortValue != null) return shortValue;
      if (base != short) {
        final baseValue = main['$key[$base]'];
        if (baseValue != null) return baseValue;
      }
    }
    return main[key];
  }

  String? _localized(String key) => localizedValue(key);

  bool _bool(String key) => _main[key] == 'true';

  List<String> _list(String key) {
    final value = _main[key] ?? '';
    return value
        .split(';')
        .map((item) => item.trim())
        .where((item) => item.isNotEmpty)
        .toList();
  }

  static DesktopEntry? parse({
    required String id,
    required String path,
    required String content,
  }) {
    final groups = _parseKeyFile(content);
    if (!groups.containsKey('Desktop Entry')) return null;
    final entry = DesktopEntry._(id: id, path: path, groups: groups);
    if (!entry.isApplication && !entry.isLink && !entry.isDirectory) {
      return null;
    }
    return entry;
  }

  static Future<DesktopEntry?> read(String path, {String? id}) async {
    try {
      final file = File(path);
      final content = await file.readAsString();
      final resolvedId = id ?? desktopFileId(path);
      return parse(id: resolvedId, path: path, content: content);
    } on FileSystemException {
      return null;
    } on FormatException {
      return null;
    }
  }

  static String desktopFileId(String path) {
    final fileName = path.split('/').last;
    final base = fileName.endsWith('.desktop')
        ? fileName.substring(0, fileName.length - 8)
        : fileName;
    return base;
  }
}

Map<String, Map<String, String>> _parseKeyFile(String content) {
  final groups = <String, Map<String, String>>{};
  Map<String, String>? current;
  for (final rawLine in content.split('\n')) {
    final line = rawLine.trimRight();
    if (line.isEmpty || line.startsWith('#')) continue;
    if (line.startsWith('[') && line.endsWith(']')) {
      final name = line.substring(1, line.length - 1).trim();
      current = groups.putIfAbsent(name, () => <String, String>{});
      continue;
    }
    final separator = line.indexOf('=');
    if (separator <= 0 || current == null) continue;
    final key = line.substring(0, separator).trim();
    final value = _unescape(line.substring(separator + 1).trimLeft());
    current[key] = value;
  }
  return groups;
}

String _unescape(String value) {
  if (!value.contains(r'\')) return value;
  final buffer = StringBuffer();
  for (var index = 0; index < value.length; index++) {
    final char = value[index];
    if (char != r'\' || index + 1 >= value.length) {
      buffer.write(char);
      continue;
    }
    final next = value[++index];
    switch (next) {
      case 's':
        buffer.write(' ');
      case 'n':
        buffer.write('\n');
      case 't':
        buffer.write('\t');
      case 'r':
        buffer.write('\r');
      case r'\':
        buffer.write(r'\');
      default:
        buffer.write(next);
    }
  }
  return buffer.toString();
}

String _systemLocale() {
  const variables = ['LC_ALL', 'LC_MESSAGES', 'LANG', 'LANGUAGE'];
  for (final variable in variables) {
    final value = Platform.environment[variable];
    if (value == null || value.isEmpty) continue;
    final first = value.split(':').first;
    if (first == 'C' || first == 'POSIX') return '';
    return first;
  }
  return '';
}
