import 'dart:async';
import 'dart:convert';

import 'package:dbus/dbus.dart';

import '../core/arcane_bus.dart';
import '../core/dbus_values.dart';

class FileChooserFilterRule {
  final int type;
  final List<String> patterns;

  const FileChooserFilterRule({
    required this.type,
    required this.patterns,
  });

  const FileChooserFilterRule.glob(List<String> patterns)
      : type = 0,
        patterns = patterns;

  const FileChooserFilterRule.mime(List<String> patterns)
      : type = 1,
        patterns = patterns;
}

class FileChooserFilter {
  final String name;
  final List<FileChooserFilterRule> rules;

  const FileChooserFilter({required this.name, required this.rules});

  factory FileChooserFilter.glob(String name, List<String> patterns) {
    return FileChooserFilter(
      name: name,
      rules: [FileChooserFilterRule.glob(patterns)],
    );
  }

  factory FileChooserFilter.mime(String name, List<String> patterns) {
    return FileChooserFilter(
      name: name,
      rules: [FileChooserFilterRule.mime(patterns)],
    );
  }
}

class FileChooserOptions {
  final String? handleToken;
  final String? acceptLabel;
  final bool? modal;
  final bool? multiple;
  final bool? directory;
  final List<FileChooserFilter> filters;
  final String? currentName;
  final String? currentFolder;
  final List<String> choices;
  final Map<String, Object?> extra;

  const FileChooserOptions({
    this.handleToken,
    this.acceptLabel,
    this.modal,
    this.multiple,
    this.directory,
    this.filters = const [],
    this.currentName,
    this.currentFolder,
    this.choices = const [],
    this.extra = const {},
  });

  Map<String, DBusValue> toVariantMap() {
    return {
      if (handleToken != null) 'handle_token': DBusString(handleToken!),
      if (acceptLabel != null) 'accept_label': DBusString(acceptLabel!),
      if (modal != null) 'modal': DBusBoolean(modal!),
      if (multiple != null) 'multiple': DBusBoolean(multiple!),
      if (directory != null) 'directory': DBusBoolean(directory!),
      if (filters.isNotEmpty)
        'filters': DBusArray(
          DBusSignature('(sa(us))'),
          filters.map(
            (filter) => DBusStruct([
              DBusString(filter.name),
              DBusArray(
                DBusSignature('(us)'),
                [
                  for (final rule in filter.rules)
                    for (final pattern in rule.patterns)
                      DBusStruct([
                        DBusUint32(rule.type),
                        DBusString(pattern),
                      ]),
                ],
              ),
            ]),
          ),
        ),
      if (currentName != null) 'current_name': DBusString(currentName!),
      if (currentFolder != null)
        'current_folder': DBusArray.byte(utf8.encode(currentFolder!)),
      if (choices.isNotEmpty) 'choices': DBusArray.string(choices),
      for (final entry in extra.entries)
        entry.key: dbusValueFromObject(entry.value),
    };
  }
}

class FileChooserResponse {
  final int response;
  final List<String> uris;
  final List<String> choices;
  final Map<String, Object?> results;

  const FileChooserResponse({
    required this.response,
    required this.uris,
    required this.choices,
    required this.results,
  });

  const FileChooserResponse.cancelled()
      : response = 1,
        uris = const [],
        choices = const [],
        results = const {};

  bool get isSuccess => response == 0;

  bool get isCancelled => response == 1;

  String? get firstUri => uris.isEmpty ? null : uris.first;

  factory FileChooserResponse.fromValues(List<DBusValue> values) {
    final response = values.isEmpty ? 2 : intValue(values.first) ?? 2;
    final results = values.length > 1
        ? nativeMap(variantDictValue(values[1]))
        : const <String, Object?>{};
    return FileChooserResponse(
      response: response,
      uris: nativeStringList(results['uris']),
      choices: nativeStringList(results['choices']),
      results: results,
    );
  }
}

class FileChooserRequest {
  FileChooserRequest._({
    required ArcaneBus bus,
    required this.path,
  }) : _bus = bus {
    _subscription = DBusSignalStream(
      _bus.session,
      sender: FileChooserService.busName,
      path: DBusObjectPath(path),
      interface: requestInterfaceName,
      name: 'Response',
    ).listen(
      _handleResponse,
      onError: (Object error) {},
    );
  }

  static const requestInterfaceName = 'org.freedesktop.portal.Request';

  final ArcaneBus _bus;
  final String path;
  final Completer<FileChooserResponse> _completer =
      Completer<FileChooserResponse>();
  final StreamController<FileChooserResponse> _controller =
      StreamController<FileChooserResponse>.broadcast();

  StreamSubscription<DBusSignal>? _subscription;
  bool _finished = false;

  Future<FileChooserResponse> get response => _completer.future;

  Stream<FileChooserResponse> get onResponse => _controller.stream;

  String get objectPath => path;

  late final DBusRemoteObject rawObject = DBusRemoteObject(
    _bus.session,
    name: FileChooserService.busName,
    path: DBusObjectPath(path),
  );

  void _handleResponse(DBusSignal signal) {
    _finish(FileChooserResponse.fromValues(signal.values));
  }

  void _finish(FileChooserResponse result) {
    if (_finished) return;
    _finished = true;
    if (!_completer.isCompleted) _completer.complete(result);
    if (!_controller.isClosed) {
      _controller.add(result);
      _controller.close();
    }
  }

  Future<void> close() async {
    if (_finished) return;
    try {
      await rawObject.callMethod(
        requestInterfaceName,
        'Close',
        const [],
      );
    } on DBusMethodResponseException {}
    _finish(const FileChooserResponse.cancelled());
  }

  Future<void> dispose() async {
    await _subscription?.cancel();
    _subscription = null;
    if (!_finished) _finish(const FileChooserResponse.cancelled());
    if (!_controller.isClosed) await _controller.close();
  }
}

class FileChooserService {
  FileChooserService({ArcaneBus? bus}) : _bus = bus ?? ArcaneBus();

  static const busName = 'org.freedesktop.portal.Desktop';
  static const interfaceName = 'org.freedesktop.portal.FileChooser';
  static const _objectPath =
      DBusObjectPath.unchecked('/org/freedesktop/portal/desktop');

  final ArcaneBus _bus;
  final Set<FileChooserRequest> _requests = {};
  int _tokenCounter = 0;

  String get objectPath => _objectPath.value;

  late final DBusRemoteObject rawObject = DBusRemoteObject(
    _bus.session,
    name: busName,
    path: _objectPath,
  );

  Future<bool> get isAvailable => _bus.hasSessionName(busName);

  Future<void> start() async {
    await _bus.hasSessionName(busName);
  }

  Future<FileChooserRequest> openFile({
    String parentWindow = '',
    String title = '',
    FileChooserOptions options = const FileChooserOptions(),
  }) =>
      _request('OpenFile', parentWindow, title, options);

  Future<FileChooserRequest> saveFile({
    String parentWindow = '',
    String title = '',
    FileChooserOptions options = const FileChooserOptions(),
  }) =>
      _request('SaveFile', parentWindow, title, options);

  Future<FileChooserRequest> saveFiles({
    String parentWindow = '',
    String title = '',
    FileChooserOptions options = const FileChooserOptions(),
  }) =>
      _request('SaveFiles', parentWindow, title, options);

  Future<FileChooserRequest> _request(
    String method,
    String parentWindow,
    String title,
    FileChooserOptions options,
  ) async {
    await start();
    final token = options.handleToken ?? _nextToken();
    final requestPath = _requestPath(token);
    final request = FileChooserRequest._(bus: _bus, path: requestPath);
    _requests.add(request);
    unawaited(request.response.whenComplete(() {
      _requests.remove(request);
    }));
    final variantOptions = FileChooserOptions(
      handleToken: token,
      acceptLabel: options.acceptLabel,
      modal: options.modal,
      multiple: options.multiple,
      directory: options.directory,
      filters: options.filters,
      currentName: options.currentName,
      currentFolder: options.currentFolder,
      choices: options.choices,
      extra: options.extra,
    ).toVariantMap();
    try {
      await rawObject.callMethod(
        interfaceName,
        method,
        [
          DBusString(parentWindow),
          DBusString(title),
          DBusDict.stringVariant(variantOptions),
        ],
        replySignature: DBusSignature('o'),
      );
    } on Exception {
      await request.dispose();
      rethrow;
    }
    return request;
  }

  String _nextToken() {
    _tokenCounter += 1;
    return 'arcane_${DateTime.now().microsecondsSinceEpoch}_$_tokenCounter';
  }

  String _requestPath(String token) {
    final sender =
        _bus.session.uniqueName.replaceFirst(':', '').replaceAll('.', '_');
    return '/org/freedesktop/portal/desktop/request/$sender/$token';
  }

  Future<void> stop() async {
    final requests = _requests.toList();
    _requests.clear();
    for (final request in requests) {
      await request.close();
      await request.dispose();
    }
  }

  Future<void> dispose() => stop();
}

class FileChooserException implements Exception {
  final String message;

  const FileChooserException(this.message);

  @override
  String toString() => 'FileChooserException: $message';
}
