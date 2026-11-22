import 'dart:io';

class LaunchCommand {
  const LaunchCommand({
    required this.executable,
    required this.arguments,
    this.workingDirectory,
  });

  final String executable;
  final List<String> arguments;
  final String? workingDirectory;

  List<String> get commandLine => [executable, ...arguments];

  @override
  String toString() => commandLine.join(' ');
}

List<String> tokenizeExec(String value) {
  final tokens = <String>[];
  final buffer = StringBuffer();
  var inQuotes = false;
  var hasToken = false;
  for (var index = 0; index < value.length; index++) {
    final char = value[index];
    if (inQuotes) {
      if (char == r'\' && index + 1 < value.length) {
        buffer.write(value[++index]);
      } else if (char == '"') {
        inQuotes = false;
      } else {
        buffer.write(char);
      }
      continue;
    }
    if (char == '"') {
      inQuotes = true;
      hasToken = true;
    } else if (char == r'\' && index + 1 < value.length) {
      buffer.write(value[++index]);
      hasToken = true;
    } else if (char == ' ' || char == '\t' || char == '\n') {
      if (hasToken) {
        tokens.add(buffer.toString());
        buffer.clear();
        hasToken = false;
      }
    } else {
      buffer.write(char);
      hasToken = true;
    }
  }
  if (hasToken) tokens.add(buffer.toString());
  return tokens;
}

List<String> expandExec(
  String exec, {
  List<String> files = const [],
  List<String> urls = const [],
  String? icon,
  String? name,
  String? desktopFile,
}) {
  final targets = <String>[...files, ...urls];
  final result = <String>[];
  for (final token in tokenizeExec(exec)) {
    if (token.length == 2 && token.startsWith('%')) {
      final code = token[1];
      switch (code) {
        case '%':
          result.add('%');
        case 'f':
        case 'u':
          if (targets.isNotEmpty) result.add(targets.first);
        case 'F':
        case 'U':
          result.addAll(targets);
        case 'i':
          if (icon != null && icon.isNotEmpty) {
            result.add('--icon');
            result.add(icon);
          }
        case 'c':
          if (name != null) result.add(name);
        case 'k':
          if (desktopFile != null) result.add(desktopFile);
        case 'd':
        case 'D':
        case 'n':
        case 'N':
        case 'v':
        case 'm':
          break;
        default:
          result.add(token);
      }
      continue;
    }
    var expanded = token.replaceAll('%%', '%');
    for (final code in const ['%d', '%D', '%n', '%N', '%v', '%m']) {
      expanded = expanded.replaceAll(code, '');
    }
    if (targets.isNotEmpty) {
      for (final code in const ['%f', '%u', '%F', '%U']) {
        expanded = expanded.replaceAll(code, targets.first);
      }
    } else {
      for (final code in const ['%f', '%u', '%F', '%U']) {
        expanded = expanded.replaceAll(code, '');
      }
    }
    if (expanded.isNotEmpty) result.add(expanded);
  }
  return result;
}

LaunchCommand buildLaunchCommand(
  String exec, {
  List<String> files = const [],
  List<String> urls = const [],
  String? icon,
  String? name,
  String? desktopFile,
  String? workingDirectory,
}) {
  final arguments = expandExec(
    exec,
    files: files,
    urls: urls,
    icon: icon,
    name: name,
    desktopFile: desktopFile,
  );
  if (arguments.isEmpty) {
    throw ArgumentError.value(exec, 'exec', 'Exec produced no command');
  }
  return LaunchCommand(
    executable: arguments.first,
    arguments: arguments.sublist(1),
    workingDirectory: workingDirectory,
  );
}

const _terminalFallbacks = [
  'foot',
  'ghostty',
  'kitty',
  'alacritty',
  'wezterm',
  'konsole',
  'gnome-terminal',
  'xfce4-terminal',
  'xterm',
];

String? detectTerminal() {
  final configured = Platform.environment['TERMINAL'];
  if (configured != null && configured.isNotEmpty) return configured;
  final path = Platform.environment['PATH'] ?? '';
  for (final candidate in _terminalFallbacks) {
    for (final dir in path.split(':')) {
      if (dir.isEmpty) continue;
      if (File('$dir/$candidate').existsSync()) return candidate;
    }
  }
  return null;
}

LaunchCommand withTerminal(LaunchCommand command, {String? terminal}) {
  final resolved = terminal ?? detectTerminal();
  if (resolved == null || resolved.isEmpty) return command;
  return LaunchCommand(
    executable: resolved,
    arguments: command.commandLine,
    workingDirectory: command.workingDirectory,
  );
}
