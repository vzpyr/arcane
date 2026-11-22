import 'dart:io';

import 'package:dbus/dbus.dart';

import 'desktop_entry.dart';
import 'exec.dart';
import 'icon_theme.dart';

class AppLaunchException implements Exception {
  const AppLaunchException(this.message, {this.cause});

  final String message;
  final Object? cause;

  @override
  String toString() {
    final detail = cause == null ? '' : ' ($cause)';
    return 'AppLaunchException: $message$detail';
  }
}

class AppLauncher {
  AppLauncher({
    DBusClient? sessionBus,
    IconTheme? icons,
    String? terminal,
  })  : _sessionBus = sessionBus,
        icons = icons ?? IconTheme(),
        terminal = terminal ?? detectTerminal();

  static const _portalBusName = 'org.freedesktop.portal.Desktop';
  static const _portalPath =
      DBusObjectPath.unchecked('/org/freedesktop/portal/desktop');
  static const _portalOpenUri = 'org.freedesktop.portal.OpenURI';
  static const _fileManagerBusName = 'org.freedesktop.FileManager1';
  static const _fileManagerPath =
      DBusObjectPath.unchecked('/org/freedesktop/FileManager1');
  static const _fileManagerInterface = 'org.freedesktop.FileManager1';
  static const _applicationInterface = 'org.freedesktop.Application';

  DBusClient? _sessionBus;
  final IconTheme icons;
  final String? terminal;

  DBusClient get _bus => _sessionBus ??= DBusClient.session();

  Future<void> launch(
    DesktopEntry entry, {
    List<String> files = const [],
    List<String> urls = const [],
    String? action,
    Map<String, Object?> platformData = const {},
  }) async {
    if (entry.dbusActivatable) {
      final activated = await _activate(
        entry,
        files: files,
        urls: urls,
        action: action,
        platformData: platformData,
      );
      if (activated) return;
    }
    final exec = action == null ? entry.exec : entry.action(action)?.exec ?? '';
    if (exec.isEmpty) {
      if (entry.isLink && entry.url.isNotEmpty) {
        if (await openUri(entry.url)) return;
        throw AppLaunchException('No handler for ${entry.url}');
      }
      throw AppLaunchException(
        'Desktop entry ${entry.id} does not define an Exec command',
      );
    }
    LaunchCommand command;
    try {
      command = buildLaunchCommand(
        exec,
        files: files,
        urls: urls,
        icon: entry.icon,
        name: entry.name,
        desktopFile: entry.path,
        workingDirectory:
            entry.workingDirectory.isEmpty ? null : entry.workingDirectory,
      );
    } on ArgumentError catch (error) {
      throw AppLaunchException(
        'Desktop entry ${entry.id} has an invalid Exec command',
        cause: error,
      );
    }
    await runCommand(
      entry.terminal ? _inTerminal(command) : command,
    );
  }

  Future<bool> activate(
    String desktopId, {
    String? action,
    List<String> parameters = const [],
    Map<String, Object?> platformData = const {},
  }) {
    return _callApplication(
      desktopId,
      action: action,
      parameters: parameters,
      platformData: platformData,
      uris: const [],
    );
  }

  Future<bool> _activate(
    DesktopEntry entry, {
    required List<String> files,
    required List<String> urls,
    String? action,
    required Map<String, Object?> platformData,
  }) async {
    final uris = <String>[
      ...urls,
      for (final file in files) Uri.file(file).toString(),
    ];
    return _callApplication(
      entry.id,
      action: action,
      parameters: const [],
      platformData: platformData,
      uris: uris,
    );
  }

  Future<bool> _callApplication(
    String desktopId, {
    String? action,
    required List<String> parameters,
    required Map<String, Object?> platformData,
    required List<String> uris,
  }) async {
    final object = DBusRemoteObject(
      _bus,
      name: desktopId,
      path: _objectPathFor(desktopId),
    );
    try {
      if (action != null) {
        await object.callMethod(
          _applicationInterface,
          'ActivateAction',
          [
            DBusString(action),
            DBusArray.string(parameters),
            _platformData(platformData),
          ],
        );
        return true;
      }
      if (uris.isNotEmpty) {
        await object.callMethod(
          _applicationInterface,
          'Open',
          [DBusArray.string(uris), _platformData(platformData)],
        );
        return true;
      }
      await object.callMethod(
        _applicationInterface,
        'Activate',
        [_platformData(platformData)],
      );
      return true;
    } on DBusMethodResponseException {
      return false;
    }
  }

  Future<bool> openUri(String uri) async {
    final object = DBusRemoteObject(
      _bus,
      name: _portalBusName,
      path: _portalPath,
    );
    try {
      await object.callMethod(
        _portalOpenUri,
        'OpenURI',
        [
          DBusString(''),
          DBusString(uri),
          DBusDict.stringVariant(<String, DBusValue>{}),
        ],
      );
      return true;
    } on DBusMethodResponseException {
      try {
        await _runDetached('xdg-open', [uri]);
        return true;
      } on AppLaunchException {
        return false;
      }
    }
  }

  Future<bool> revealFiles(List<String> paths) {
    return _fileManager('ShowItems', paths);
  }

  Future<bool> showItemProperties(List<String> paths) {
    return _fileManager('ShowItemProperties', paths);
  }

  Future<bool> _fileManager(String method, List<String> paths) async {
    final uris = paths.map((path) => Uri.file(path).toString()).toList();
    final object = DBusRemoteObject(
      _bus,
      name: _fileManagerBusName,
      path: _fileManagerPath,
    );
    try {
      await object.callMethod(
        _fileManagerInterface,
        method,
        [DBusArray.string(uris), DBusString('')],
      );
      return true;
    } on DBusMethodResponseException {
      return false;
    }
  }

  Future<void> runCommand(LaunchCommand command) {
    return _runDetached(
      command.executable,
      command.arguments,
      workingDirectory: command.workingDirectory,
    );
  }

  Future<void> _runDetached(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
  }) async {
    try {
      await Process.start(
        executable,
        arguments,
        mode: ProcessStartMode.detached,
        workingDirectory: workingDirectory,
      );
    } on ProcessException catch (error) {
      throw AppLaunchException(
        'Could not start $executable',
        cause: error,
      );
    }
  }

  LaunchCommand _inTerminal(LaunchCommand command) {
    final name = terminal;
    if (name == null || name.isEmpty) return command;
    final executable = name.split('/').last;
    final wrapper = _terminalWrapper(executable);
    return LaunchCommand(
      executable: name,
      arguments: [...wrapper, ...command.commandLine],
      workingDirectory: command.workingDirectory,
    );
  }

  List<String> _terminalWrapper(String executable) {
    return switch (executable) {
      'alacritty' || 'ghostty' || 'konsole' || 'xterm' => ['-e'],
      'wezterm' => ['start', '--'],
      'gnome-terminal' || 'xfce4-terminal' || 'mate-terminal' => ['--'],
      _ => const [],
    };
  }
}

DBusObjectPath _objectPathFor(String desktopId) {
  return DBusObjectPath.unchecked('/${desktopId.replaceAll('.', '/')}');
}

DBusDict _platformData(Map<String, Object?> values) {
  return DBusDict.stringVariant(
    values.map(
      (key, value) => MapEntry(
        key,
        value is DBusValue ? value : DBusString('$value'),
      ),
    ),
  );
}
