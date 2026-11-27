import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'hyprland_events.dart';
import 'hyprland_exceptions.dart';
import 'hyprland_models.dart';
import 'hyprland_state.dart';

class HyprlandIpc {
  HyprlandIpc({
    String? runtimeDir,
    String? instanceSignature,
    Duration timeout = const Duration(seconds: 5),
  })  : _runtimeDir = _nonEmpty(
          runtimeDir ?? Platform.environment['XDG_RUNTIME_DIR'],
        ),
        _instanceSignature = _nonEmpty(
          instanceSignature ??
              Platform.environment['HYPRLAND_INSTANCE_SIGNATURE'],
        ),
        _timeout = timeout;

  final String? _runtimeDir;
  final String? _instanceSignature;
  final Duration _timeout;
  final StreamController<HyprlandState> _stateController =
      StreamController<HyprlandState>.broadcast();
  final StreamController<HyprlandEvent> _eventController =
      StreamController<HyprlandEvent>.broadcast();
  final StreamController<HyprlandRawEvent> _rawController =
      StreamController<HyprlandRawEvent>.broadcast();

  Future<void> _queue = Future<void>.value();
  Socket? _eventSocket;
  StreamSubscription<String>? _eventSubscription;
  HyprlandState _state = const HyprlandState.empty();
  List<HyprlandMonitor> _monitors = const [];
  List<HyprlandWorkspace> _workspaces = const [];
  HyprlandWorkspace? _activeWorkspace;
  List<HyprlandClient> _clients = const [];
  HyprlandClient? _activeWindow;
  HyprlandLayerMap _layers = const {};
  HyprlandDevices? _devices;
  List<HyprlandBind> _binds = const [];
  HyprlandVersion? _version;
  String _submap = 'default';
  String? _focusedMonitor;
  String? _activeSpecialWorkspaceName;
  String? _activeSpecialWorkspaceMonitor;
  String? _unavailableReason;
  Object? _unavailableCause;
  bool _started = false;
  bool _available = false;
  bool _disposed = false;

  String? get runtimeDir => _runtimeDir;

  String? get instanceSignature => _instanceSignature;

  String? get socketPath {
    final runtime = _runtimeDir;
    final signature = _instanceSignature;
    if (runtime == null || signature == null) return null;
    return '$runtime/hypr/$signature/.socket.sock';
  }

  String? get eventSocketPath {
    final runtime = _runtimeDir;
    final signature = _instanceSignature;
    if (runtime == null || signature == null) return null;
    return '$runtime/hypr/$signature/.socket2.sock';
  }

  bool get isAvailable => _available;

  String? get unavailableReason => _unavailableReason;

  Object? get unavailableCause => _unavailableCause;

  HyprlandState get state => _state;

  Stream<HyprlandState> get onChanged => _stateController.stream;

  Stream<HyprlandEvent> get onEvent => _eventController.stream;

  Stream<HyprlandRawEvent> get onRawEvent => _rawController.stream;

  Future<void> start() async {
    _ensureNotDisposed();
    if (_started && _available) return;
    if (_started) await stop();
    _started = true;
    _unavailableReason = null;
    _unavailableCause = null;
    final requestPath = socketPath;
    final eventPath = eventSocketPath;
    if (requestPath == null || eventPath == null) {
      await _markUnavailable(
        'XDG_RUNTIME_DIR or HYPRLAND_INSTANCE_SIGNATURE is not set',
      );
      return;
    }
    if (!_socketExists(requestPath) || !_socketExists(eventPath)) {
      await _markUnavailable(
        'Hyprland IPC sockets are not present at $requestPath',
      );
      return;
    }
    try {
      final socket = await Socket.connect(
        InternetAddress(eventPath, type: InternetAddressType.unix),
        0,
        timeout: _timeout,
      );
      _eventSocket = socket;
      _eventSubscription = socket
          .cast<List<int>>()
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter())
          .listen(
            _handleEventLine,
            onError: _handleEventError,
            onDone: _handleEventDone,
            cancelOnError: false,
          );
      _available = true;
      await refresh();
    } catch (error) {
      await _markUnavailable(
        'Could not initialize Hyprland IPC',
        cause: error,
      );
    }
  }

  Future<void> stop() async {
    _started = false;
    _available = false;
    _unavailableReason = null;
    _unavailableCause = null;
    final subscription = _eventSubscription;
    _eventSubscription = null;
    await subscription?.cancel();
    final socket = _eventSocket;
    _eventSocket = null;
    socket?.destroy();
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await stop();
    await _stateController.close();
    await _eventController.close();
    await _rawController.close();
  }

  Future<void> refresh() {
    _ensureAvailable();
    return _enqueue(_loadState);
  }

  Future<String> request(String rawCommand) async {
    _ensureAvailable();
    final path = socketPath;
    if (path == null) {
      throw HyprlandUnavailableException(
        message: _unavailableReason ?? 'Hyprland IPC is not available',
        cause: _unavailableCause,
      );
    }
    Socket? socket;
    try {
      socket = await Socket.connect(
        InternetAddress(path, type: InternetAddressType.unix),
        0,
        timeout: _timeout,
      );
      socket.add(utf8.encode(rawCommand));
      await socket.flush();
      final bytes = await socket.timeout(_timeout).fold<List<int>>(
        <int>[],
        (buffer, chunk) => buffer..addAll(chunk),
      );
      return utf8.decode(bytes, allowMalformed: true);
    } on HyprlandException {
      rethrow;
    } on SocketException catch (error) {
      throw HyprlandIpcException(
        'Could not send Hyprland IPC command',
        command: rawCommand,
        cause: error,
      );
    } on TimeoutException catch (error) {
      throw HyprlandIpcException(
        'Hyprland IPC command timed out',
        command: rawCommand,
        cause: error,
      );
    } finally {
      socket?.destroy();
    }
  }

  Future<dynamic> requestJson(String command) async {
    final normalized = command.startsWith('j/') ? command : 'j/$command';
    final response = await request(normalized);
    if (response.trim().isEmpty) return null;
    try {
      return jsonDecode(response);
    } on FormatException catch (error) {
      throw HyprlandIpcException(
        'Hyprland returned invalid JSON',
        command: normalized,
        cause: error,
      );
    }
  }

  Future<String> dispatch(String dispatcher, [String args = '']) {
    final command =
        args.isEmpty ? 'dispatch $dispatcher' : 'dispatch $dispatcher $args';
    return request(command);
  }

  Future<String> keyword(String key, String value) {
    return request('keyword $key $value');
  }

  Future<String> batch(List<String> commands) {
    return request('[[BATCH]]${commands.join(';')}');
  }

  Future<List<HyprlandMonitor>> getMonitors() async {
    final data = await requestJson('monitors');
    return _jsonList(data, HyprlandMonitor.fromJson);
  }

  Future<List<HyprlandWorkspace>> getWorkspaces() async {
    final data = await requestJson('workspaces');
    return _jsonList(data, HyprlandWorkspace.fromJson);
  }

  Future<HyprlandWorkspace?> getActiveWorkspace() async {
    final data = await requestJson('activeworkspace');
    final json = _jsonMap(data);
    return json.isEmpty ? null : HyprlandWorkspace.fromJson(json);
  }

  Future<List<HyprlandClient>> getClients() async {
    final data = await requestJson('clients');
    return _jsonList(data, HyprlandClient.fromJson);
  }

  Future<HyprlandClient?> getActiveWindow() async {
    final data = await requestJson('activewindow');
    final json = _jsonMap(data);
    return json.isEmpty ? null : HyprlandClient.fromJson(json);
  }

  Future<HyprlandLayerMap> getLayers() async {
    final data = await requestJson('layers');
    return _parseLayers(data);
  }

  Future<HyprlandDevices> getDevices() async {
    final data = await requestJson('devices');
    return HyprlandDevices.fromJson(_jsonMap(data));
  }

  Future<List<HyprlandBind>> getBinds() async {
    final data = await requestJson('binds');
    return _jsonList(data, HyprlandBind.fromJson);
  }

  Future<HyprlandVersion> getVersion() async {
    final data = await requestJson('version');
    return HyprlandVersion.fromJson(_jsonMap(data));
  }

  Future<String> getSubmap() async {
    final data = await requestJson('submap');
    return data is String ? data : '$data';
  }

  Future<void> _loadState() async {
    final results = await Future.wait<dynamic>([
      requestJson('monitors'),
      requestJson('workspaces'),
      requestJson('activeworkspace'),
      requestJson('clients'),
      requestJson('activewindow'),
      requestJson('layers'),
      requestJson('devices'),
      requestJson('binds'),
      requestJson('version'),
      requestJson('submap'),
    ]);
    _monitors = _jsonList(results[0], HyprlandMonitor.fromJson);
    _workspaces = _jsonList(results[1], HyprlandWorkspace.fromJson);
    final activeWorkspace = _jsonMap(results[2]);
    _activeWorkspace = activeWorkspace.isEmpty
        ? null
        : HyprlandWorkspace.fromJson(activeWorkspace);
    _clients = _jsonList(results[3], HyprlandClient.fromJson);
    final activeWindow = _jsonMap(results[4]);
    _activeWindow =
        activeWindow.isEmpty ? null : HyprlandClient.fromJson(activeWindow);
    _layers = _parseLayers(results[5]);
    _devices = HyprlandDevices.fromJson(_jsonMap(results[6]));
    _binds = _jsonList(results[7], HyprlandBind.fromJson);
    _version = HyprlandVersion.fromJson(_jsonMap(results[8]));
    final submap = results[9];
    _submap = submap is String && submap.isNotEmpty ? submap : 'default';
    _focusedMonitor = _focusedMonitorName(_monitors);
    _updateSpecialWorkspace();
    _emitState();
  }

  Future<void> _refreshMonitors() async {
    final data = await requestJson('monitors');
    _monitors = _jsonList(data, HyprlandMonitor.fromJson);
    _focusedMonitor = _focusedMonitorName(_monitors);
    _updateSpecialWorkspace();
    _emitState();
  }

  Future<void> _refreshWorkspaces() async {
    final data = await requestJson('workspaces');
    _workspaces = _jsonList(data, HyprlandWorkspace.fromJson);
    final active = _activeWorkspace;
    if (active != null) {
      _activeWorkspace =
          _workspaceById(active.id) ?? _workspaceByName(active.name);
    }
    _emitState();
  }

  Future<void> _refreshWorkspaceState() async {
    await _refreshWorkspaces();
    await _refreshActiveWorkspace();
  }

  Future<void> _refreshActiveWorkspace() async {
    final data = await requestJson('activeworkspace');
    final json = _jsonMap(data);
    _activeWorkspace = json.isEmpty ? null : HyprlandWorkspace.fromJson(json);
    _emitState();
  }

  Future<void> _refreshClients() async {
    final data = await requestJson('clients');
    _clients = _jsonList(data, HyprlandClient.fromJson);
    final active = _activeWindow;
    if (active != null) {
      _activeWindow = _clientByAddress(active.address);
    }
    _emitState();
  }

  Future<void> _refreshClientsAndWorkspaces() async {
    final results = await Future.wait<dynamic>([
      requestJson('clients'),
      requestJson('workspaces'),
    ]);
    _clients = _jsonList(results[0], HyprlandClient.fromJson);
    final activeWindow = _activeWindow;
    if (activeWindow != null) {
      _activeWindow = _clientByAddress(activeWindow.address);
    }
    _workspaces = _jsonList(results[1], HyprlandWorkspace.fromJson);
    final activeWorkspace = _activeWorkspace;
    if (activeWorkspace != null) {
      _activeWorkspace = _workspaceById(activeWorkspace.id) ??
          _workspaceByName(activeWorkspace.name);
    }
    _emitState();
  }

  Future<void> _refreshActiveWindow() async {
    final data = await requestJson('activewindow');
    final json = _jsonMap(data);
    _activeWindow = json.isEmpty ? null : HyprlandClient.fromJson(json);
    _emitState();
  }

  Future<void> _refreshLayers() async {
    final data = await requestJson('layers');
    _layers = _parseLayers(data);
    _emitState();
  }

  Future<void> _refreshDevices() async {
    final data = await requestJson('devices');
    _devices = HyprlandDevices.fromJson(_jsonMap(data));
    _emitState();
  }

  void _handleEventLine(String line) {
    if (line.isEmpty) return;
    final separator = line.indexOf('>>');
    if (separator < 0) return;
    final name = line.substring(0, separator);
    final data = line.substring(separator + 2);
    final raw = HyprlandRawEvent(name, data);
    if (!_rawController.isClosed) _rawController.add(raw);
    final event = parseHyprlandEvent(name, data);
    if (event == null) return;
    if (!_eventController.isClosed) _eventController.add(event);
    _applyEvent(event);
  }

  void _handleEventError(Object error, StackTrace stackTrace) {
    if (!_started || _disposed) return;
    unawaited(
      _markUnavailable('Hyprland event socket failed', cause: error),
    );
  }

  void _handleEventDone() {
    if (!_started || _disposed) return;
    unawaited(_markUnavailable('Hyprland event socket closed'));
  }

  void _applyEvent(HyprlandEvent event) {
    if (event is HyprlandWorkspaceEvent) {
      final workspace = _workspaceByName(event.name);
      if (workspace != null) {
        _activeWorkspace = workspace;
        _emitState();
      } else {
        _schedule(_refreshWorkspaceState);
      }
      return;
    }
    if (event is HyprlandWorkspaceV2Event) {
      final workspace =
          _workspaceById(event.id) ?? _workspaceByName(event.name);
      if (workspace != null) {
        _activeWorkspace = workspace;
        _emitState();
      } else {
        _schedule(_refreshWorkspaceState);
      }
      return;
    }
    if (event is HyprlandFocusedMonitorEvent) {
      _focusedMonitor = event.monitor;
      final workspace = _workspaceByName(event.workspace);
      if (workspace != null) _activeWorkspace = workspace;
      _emitState();
      if (workspace == null) _schedule(_refreshWorkspaceState);
      return;
    }
    if (event is HyprlandFocusedMonitorV2Event) {
      _focusedMonitor = event.monitor;
      final workspace = _workspaceById(event.workspaceId);
      if (workspace != null) _activeWorkspace = workspace;
      _emitState();
      if (workspace == null) _schedule(_refreshWorkspaceState);
      return;
    }
    if (event is HyprlandActiveWindowEvent) {
      final client = _clientByClassAndTitle(event.clientClass, event.title) ??
          _clientByClass(event.clientClass);
      if (client != null) {
        _activeWindow = client;
        _emitState();
      } else {
        _schedule(_refreshActiveWindow);
      }
      return;
    }
    if (event is HyprlandActiveWindowV2Event) {
      if (event.address.isEmpty || _normalizeAddress(event.address) == '0x0') {
        _activeWindow = null;
        _emitState();
        return;
      }
      final client = _clientByAddress(event.address);
      if (client != null) {
        _activeWindow = client;
        _emitState();
      } else {
        _schedule(_refreshActiveWindow);
      }
      return;
    }
    if (event is HyprlandOpenWindowEvent) {
      _schedule(_refreshClientsAndWorkspaces);
      return;
    }
    if (event is HyprlandCloseWindowEvent) {
      final address = _normalizeAddress(event.address);
      HyprlandClient? removed;
      final remaining = <HyprlandClient>[];
      for (final client in _clients) {
        if (_normalizeAddress(client.address) == address) {
          removed = client;
        } else {
          remaining.add(client);
        }
      }
      if (_activeWindow != null &&
          _normalizeAddress(_activeWindow!.address) == address) {
        _activeWindow = null;
      }
      if (removed != null) {
        _clients = List<HyprlandClient>.unmodifiable(remaining);
        _adjustWorkspaceWindows(removed.workspace.id, -1);
        _emitState();
        _schedule(_refreshWorkspaces);
      } else {
        _schedule(_refreshClientsAndWorkspaces);
      }
      return;
    }
    if (event is HyprlandMoveWindowEvent) {
      final client = _clientByAddress(event.address);
      if (client == null) {
        _schedule(_refreshClientsAndWorkspaces);
        return;
      }
      final workspace = _workspaceByName(event.workspace);
      if (workspace == null) {
        _schedule(_refreshClientsAndWorkspaces);
        return;
      }
      _adjustWorkspaceWindows(client.workspace.id, -1);
      _adjustWorkspaceWindows(workspace.id, 1);
      _replaceClient(client.copyWith(workspace: workspace.ref));
      _schedule(_refreshWorkspaces);
      return;
    }
    if (event is HyprlandMoveWindowV2Event) {
      final client = _clientByAddress(event.address);
      if (client == null) {
        _schedule(_refreshClientsAndWorkspaces);
        return;
      }
      final workspace = _workspaceById(event.workspaceId) ??
          _workspaceByName(event.workspace);
      _adjustWorkspaceWindows(client.workspace.id, -1);
      _adjustWorkspaceWindows(event.workspaceId, 1);
      _replaceClient(
        client.copyWith(
          workspace: workspace?.ref ??
              HyprlandWorkspaceRef(
                address: '',
                id: event.workspaceId,
                type: '',
                name: event.workspace,
              ),
        ),
      );
      if (workspace == null) {
        _schedule(_refreshClientsAndWorkspaces);
      } else {
        _schedule(_refreshWorkspaces);
      }
      return;
    }
    if (event is HyprlandSubmapEvent) {
      _submap = event.name;
      _emitState();
      return;
    }
    if (event is HyprlandActiveLayoutEvent) {
      _updateKeyboardLayout(event.keyboard, event.layout);
      return;
    }
    if (event is HyprlandKeyboardLayoutEvent) {
      _updateKeyboardLayout(event.keyboard, event.layout);
      return;
    }
    if (event is HyprlandMonitorAddedEvent ||
        event is HyprlandMonitorAddedV2Event ||
        event is HyprlandMonitorRemovedEvent) {
      _schedule(() async {
        await _refreshMonitors();
        await _refreshWorkspaces();
      });
      return;
    }
    if (event is HyprlandCreateWorkspaceEvent ||
        event is HyprlandCreateWorkspaceV2Event ||
        event is HyprlandDestroyWorkspaceEvent ||
        event is HyprlandDestroyWorkspaceV2Event ||
        event is HyprlandRenameWorkspaceEvent) {
      _schedule(_refreshWorkspaceState);
      return;
    }
    if (event is HyprlandMoveWorkspaceEvent ||
        event is HyprlandMoveWorkspaceV2Event) {
      _schedule(_refreshWorkspaces);
      return;
    }
    if (event is HyprlandActiveSpecialEvent) {
      _activeSpecialWorkspaceName = event.workspace;
      _activeSpecialWorkspaceMonitor = event.monitor;
      _emitState();
      _schedule(_refreshMonitors);
      return;
    }
    if (event is HyprlandActiveSpecialV2Event) {
      _activeSpecialWorkspaceName = event.workspace;
      _activeSpecialWorkspaceMonitor = event.monitor;
      _emitState();
      _schedule(_refreshMonitors);
      return;
    }
    if (event is HyprlandFullscreenEvent) {
      final active = _activeWindow;
      if (active == null) {
        _schedule(_refreshActiveWindow);
      } else {
        _replaceClient(active.copyWith(fullscreen: event.mode));
      }
      return;
    }
    if (event is HyprlandPinEvent) {
      final client = _clientByAddress(event.address);
      if (client != null) _replaceClient(client.copyWith(pinned: event.pinned));
      return;
    }
    if (event is HyprlandOpenLayerEvent || event is HyprlandCloseLayerEvent) {
      _schedule(_refreshLayers);
      return;
    }
    if (event is HyprlandConfigReloadedEvent) {
      _schedule(_loadState);
      return;
    }
    if (event is HyprlandChangeFloatingModeEvent) {
      final client = _clientByAddress(event.address);
      if (client != null) {
        _replaceClient(client.copyWith(floating: event.floating));
      }
      return;
    }
    if (event is HyprlandMinimizeEvent) {
      final client = _clientByAddress(event.address);
      if (client != null) {
        _replaceClient(client.copyWith(hidden: event.minimized));
      }
      return;
    }
    if (event is HyprlandWindowTitleEvent) {
      _schedule(_refreshClients);
      return;
    }
    if (event is HyprlandWindowTitleV2Event) {
      final client = _clientByAddress(event.address);
      if (client != null) _replaceClient(client.copyWith(title: event.title));
      return;
    }
    if (event is HyprlandToggleGroupEvent ||
        event is HyprlandMoveIntoGroupEvent ||
        event is HyprlandMoveOutOfGroupEvent ||
        event is HyprlandMoveWindowOrGroupEvent) {
      _schedule(_refreshClients);
    }
  }

  void _updateKeyboardLayout(String keyboard, String layout) {
    final devices = _devices;
    if (devices == null) {
      _schedule(_refreshDevices);
      return;
    }
    final keyboards = List<HyprlandKeyboard>.unmodifiable(
      devices.keyboards.map(
        (item) =>
            item.name == keyboard ? item.copyWith(activeKeymap: layout) : item,
      ),
    );
    _devices = devices.copyWith(keyboards: keyboards);
    _emitState();
  }

  void _adjustWorkspaceWindows(int workspaceId, int delta) {
    if (workspaceId <= 0 || delta == 0) return;
    var changed = false;
    _workspaces = List<HyprlandWorkspace>.unmodifiable(
      _workspaces.map((workspace) {
        if (workspace.id != workspaceId) return workspace;
        changed = true;
        final nextWindows = workspace.windows + delta;
        return workspace.copyWith(windows: nextWindows < 0 ? 0 : nextWindows);
      }),
    );
    if (changed && _activeWorkspace != null) {
      _activeWorkspace =
          _workspaceById(_activeWorkspace!.id) ?? _activeWorkspace;
    }
  }

  void _replaceClient(HyprlandClient updated) {
    _clients = List<HyprlandClient>.unmodifiable(
      _clients.map(
        (client) => client.address == updated.address ? updated : client,
      ),
    );
    if (_activeWindow?.address == updated.address) _activeWindow = updated;
    _emitState();
  }

  HyprlandWorkspace? _workspaceById(int id) {
    for (final workspace in _workspaces) {
      if (workspace.id == id) return workspace;
    }
    return null;
  }

  HyprlandWorkspace? _workspaceByName(String name) {
    for (final workspace in _workspaces) {
      if (workspace.name == name) return workspace;
    }
    return null;
  }

  HyprlandClient? _clientByAddress(String address) {
    final target = _normalizeAddress(address);
    for (final client in _clients) {
      if (_normalizeAddress(client.address) == target) return client;
    }
    return null;
  }

  HyprlandClient? _clientByClassAndTitle(String clientClass, String title) {
    for (final client in _clients) {
      if (client.windowClass == clientClass && client.title == title) {
        return client;
      }
    }
    return null;
  }

  HyprlandClient? _clientByClass(String clientClass) {
    for (final client in _clients) {
      if (client.windowClass == clientClass) return client;
    }
    return null;
  }

  void _updateSpecialWorkspace() {
    _activeSpecialWorkspaceName = null;
    _activeSpecialWorkspaceMonitor = null;
    for (final monitor in _monitors) {
      if (monitor.focused) {
        final name = monitor.specialWorkspace.name;
        _activeSpecialWorkspaceName = name.isEmpty ? null : name;
        _activeSpecialWorkspaceMonitor = name.isEmpty ? null : monitor.name;
        return;
      }
    }
  }

  String? _focusedMonitorName(List<HyprlandMonitor> monitors) {
    for (final monitor in monitors) {
      if (monitor.focused) return monitor.name;
    }
    return null;
  }

  void _emitState() {
    _state = HyprlandState(
      monitors: List<HyprlandMonitor>.unmodifiable(_monitors),
      workspaces: List<HyprlandWorkspace>.unmodifiable(_workspaces),
      activeWorkspace: _activeWorkspace,
      clients: List<HyprlandClient>.unmodifiable(_clients),
      activeWindow: _activeWindow,
      layers: _layers,
      devices: _devices,
      binds: List<HyprlandBind>.unmodifiable(_binds),
      version: _version,
      submap: _submap,
      focusedMonitor: _focusedMonitor,
      activeSpecialWorkspaceName: _activeSpecialWorkspaceName,
      activeSpecialWorkspaceMonitor: _activeSpecialWorkspaceMonitor,
    );
    if (_started && !_stateController.isClosed) _stateController.add(_state);
  }

  Future<void> _markUnavailable(String reason, {Object? cause}) async {
    _available = false;
    _unavailableReason = reason;
    _unavailableCause = cause;
    final subscription = _eventSubscription;
    _eventSubscription = null;
    await subscription?.cancel();
    final socket = _eventSocket;
    _eventSocket = null;
    socket?.destroy();
  }

  Future<void> _enqueue(Future<void> Function() task) {
    final next = _queue.then((_) => task());
    _queue = next.catchError((Object _) {});
    return next;
  }

  void _schedule(Future<void> Function() task) {
    if (!_available || !_started) return;
    unawaited(_enqueue(task).catchError((Object _) {}));
  }

  void _ensureAvailable() {
    _ensureNotDisposed();
    if (!_available) {
      throw HyprlandUnavailableException(
        message: _unavailableReason ?? 'Hyprland IPC is not available',
        cause: _unavailableCause,
      );
    }
  }

  void _ensureNotDisposed() {
    if (_disposed) throw StateError('HyprlandIpc has been disposed');
  }
}

bool _socketExists(String path) {
  final type = FileSystemEntity.typeSync(path);
  return type == FileSystemEntityType.unixDomainSock ||
      type == FileSystemEntityType.file;
}

String? _nonEmpty(String? value) {
  if (value == null || value.isEmpty) return null;
  return value;
}

String _normalizeAddress(String address) {
  final value = address.trim().toLowerCase();
  if (value.isEmpty || value.startsWith('0x')) return value;
  return '0x$value';
}

Map<String, dynamic> _jsonMap(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) {
    return value.map((key, item) => MapEntry('$key', item));
  }
  return const <String, dynamic>{};
}

List<T> _jsonList<T>(
  Object? value,
  T Function(Map<String, dynamic>) parse,
) {
  if (value is! List) return const [];
  return List<T>.unmodifiable(
    value.whereType<Map<String, dynamic>>().map(parse),
  );
}

HyprlandLayerMap _parseLayers(Object? value) {
  if (value is! Map) return const {};
  final result = <String, Map<int, List<HyprlandLayer>>>{};
  value.forEach((key, item) {
    final levels = <int, List<HyprlandLayer>>{};
    if (item is Map) {
      final rawLevels = item['levels'];
      if (rawLevels is Map) {
        rawLevels.forEach((levelKey, layerList) {
          final level = int.tryParse('$levelKey') ?? 0;
          final layers = <HyprlandLayer>[];
          if (layerList is List) {
            for (final layer in layerList) {
              if (layer is Map) {
                layers.add(HyprlandLayer.fromJson(_jsonMap(layer)));
              }
            }
          }
          levels[level] = List<HyprlandLayer>.unmodifiable(layers);
        });
      }
    }
    result['$key'] = Map<int, List<HyprlandLayer>>.unmodifiable(levels);
  });
  return Map<String, Map<int, List<HyprlandLayer>>>.unmodifiable(result);
}
