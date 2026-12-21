import 'dart:convert';
import 'dart:ffi';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'libc_bindings.dart';
import 'pipewire_bindings.dart';
import 'pipewire_exceptions.dart';
import 'pipewire_graph_models.dart';
import 'pipewire_models.dart';
import 'pipewire_pod.dart';

void pipewireWorkerMain(List<Object?> arguments) {
  final sendPort = arguments[0] as SendPort;
  final readFd = arguments[1] as int;
  _PipewireWorker(sendPort, readFd).run();
}

class _NodeRecord {
  _NodeRecord(this.id, this.node, this.hook);

  final int id;
  final Pointer<Void> node;
  final Pointer<SpaHook> hook;

  String name = '';
  String description = '';
  String mediaClass = '';
  String state = '';
  double volume = 1.0;
  bool mute = false;
  List<double> channelVolumes = const [];
  List<String> channelMap = const [];
  String appName = '';
  String appIcon = '';
  int? processId;
  String mediaRole = '';
  bool capturesSink = false;
  bool subscribed = false;
  Map<String, String> properties = const {};

  void applyProps(Map<String, String> props) {
    properties = {...properties, ...props};
    if (props.containsKey('node.name')) name = props['node.name']!;
    if (props.containsKey('node.description')) {
      description = props['node.description']!;
    } else if (props.containsKey('node.nick')) {
      description = props['node.nick']!;
    }
    if (props.containsKey('media.class')) mediaClass = props['media.class']!;
    if (props.containsKey('application.name')) {
      appName = props['application.name']!;
    } else if (props.containsKey('node.nick')) {
      appName = props['node.nick']!;
    }
    if (props.containsKey('application.icon-name')) {
      appIcon = props['application.icon-name']!;
    }
    final processIdValue = props['application.process.id'];
    if (processIdValue != null) {
      processId = int.tryParse(processIdValue) ?? processId;
    }
    if (props.containsKey('media.role')) mediaRole = props['media.role']!;
    if (props.containsKey('stream.capture.sink')) {
      capturesSink = props['stream.capture.sink'] == 'true';
    }
  }

  PipewireNode toModel({required bool isDefault}) {
    return PipewireNode(
      id: id,
      name: name,
      description: description,
      mediaClass: mediaClass,
      state: state,
      volume: volume,
      mute: mute,
      channelVolumes: List.unmodifiable(channelVolumes),
      channelMap: List.unmodifiable(channelMap),
      appName: appName,
      appIcon: appIcon,
      processId: processId,
      isDefault: isDefault,
      mediaRole: mediaRole,
      capturesSink: capturesSink,
      properties: Map.unmodifiable(properties),
    );
  }
}

class _DeviceRecord {
  _DeviceRecord(this.id, this.device, this.hook);

  final int id;
  final Pointer<Void> device;
  final Pointer<SpaHook> hook;

  Map<String, String> properties = const {};
  String name = '';
  String description = '';
  String mediaClass = '';
  final List<PipewireProfile> profiles = [];
  PipewireProfile? activeProfile;
  final List<PipewireRoute> routes = [];
  final List<PipewireRoute> activeRoutes = [];
  bool subscribed = false;

  void applyProps(Map<String, String> props) {
    properties = {...properties, ...props};
    if (props.containsKey('device.name')) name = props['device.name']!;
    if (props.containsKey('device.description')) {
      description = props['device.description']!;
    }
    if (props.containsKey('media.class')) mediaClass = props['media.class']!;
  }

  void upsertProfile(PipewireProfile profile) {
    final index = profiles.indexWhere((item) => item.index == profile.index);
    if (index >= 0) {
      profiles[index] = profile;
    } else {
      profiles.add(profile);
    }
    profiles.sort((left, right) => left.index.compareTo(right.index));
  }

  void upsertRoute(PipewireRoute route) {
    final index = routes.indexWhere((item) => item.index == route.index);
    if (index >= 0) {
      routes[index] = route;
    } else {
      routes.add(route);
    }
    routes.sort((left, right) => left.index.compareTo(right.index));
  }

  void upsertActiveRoute(PipewireRoute route) {
    final index = activeRoutes.indexWhere((item) => item.index == route.index);
    if (index >= 0) {
      activeRoutes[index] = route;
    } else {
      activeRoutes.add(route);
    }
    activeRoutes.sort((left, right) => left.index.compareTo(right.index));
  }

  PipewireDevice toModel() {
    return PipewireDevice(
      id: id,
      name: name,
      description: description,
      mediaClass: mediaClass,
      properties: Map.unmodifiable(properties),
      profiles: List.unmodifiable(profiles),
      activeProfile: activeProfile,
      routes: List.unmodifiable(routes),
      activeRoutes: List.unmodifiable(activeRoutes),
    );
  }
}

class _PortRecord {
  _PortRecord(this.id, this.port, this.hook);

  final int id;
  final Pointer<Void> port;
  final Pointer<SpaHook> hook;

  Map<String, String> properties = const {};
  int nodeId = 0;
  PipewireDirection direction = PipewireDirection.unknown;
  String name = '';
  String alias = '';
  String channel = '';

  void applyProps(Map<String, String> props) {
    properties = {...properties, ...props};
    final nodeIdValue = properties['node.id'];
    if (nodeIdValue != null) {
      nodeId = int.tryParse(nodeIdValue) ?? nodeId;
    }
    if (props.containsKey('port.name')) name = props['port.name']!;
    if (props.containsKey('port.alias')) alias = props['port.alias']!;
    if (props.containsKey('audio.channel')) {
      channel = props['audio.channel']!;
    } else if (props.containsKey('port.channel')) {
      channel = props['port.channel']!;
    }
  }

  PipewirePort toModel() {
    return PipewirePort(
      id: id,
      nodeId: nodeId,
      direction: direction,
      name: name,
      alias: alias,
      channel: channel,
      properties: Map.unmodifiable(properties),
    );
  }
}

class _LinkRecord {
  _LinkRecord(this.id, this.link, this.hook);

  final int id;
  final Pointer<Void> link;
  final Pointer<SpaHook> hook;

  Map<String, String> properties = const {};
  int outputNodeId = 0;
  int outputPortId = 0;
  int inputNodeId = 0;
  int inputPortId = 0;
  PipewireLinkState state = PipewireLinkState.unknown;

  void applyProps(Map<String, String> props) {
    properties = {...properties, ...props};
  }

  PipewireLink toModel() {
    return PipewireLink(
      id: id,
      outputNodeId: outputNodeId,
      outputPortId: outputPortId,
      inputNodeId: inputNodeId,
      inputPortId: inputPortId,
      state: state,
      properties: Map.unmodifiable(properties),
    );
  }
}

class _CaptureRecord {
  _CaptureRecord(this.id, this.stream, this.hook);

  final int id;
  Pointer<Void> stream;
  final Pointer<SpaHook> hook;
  bool nodeIdSent = false;
}

class _PipewireWorker {
  _PipewireWorker(this._sendPort, this._readFd);

  final SendPort _sendPort;
  final int _readFd;

  PipewireBindings? _bindings;
  Pointer<Void> _mainLoop = nullptr;
  Pointer<Void> _loop = nullptr;
  Pointer<Void> _context = nullptr;
  Pointer<Void> _core = nullptr;
  Pointer<Void> _registry = nullptr;

  Pointer<SpaHook> _coreHook = nullptr;
  Pointer<SpaHook> _registryHook = nullptr;

  Pointer<Void> _metadata = nullptr;
  Pointer<SpaHook> _metadataHook = nullptr;
  int? _metadataId;

  Pointer<SpaSource> _ioSource = nullptr;
  Pointer<SpaSource> _idleSource = nullptr;
  Pointer<Uint8> _ioBuffer = nullptr;

  Pointer<PwCoreEvents> _coreEvents = nullptr;
  Pointer<PwRegistryEvents> _registryEvents = nullptr;
  Pointer<PwNodeEvents> _nodeEvents = nullptr;
  Pointer<PwDeviceEvents> _deviceEvents = nullptr;
  Pointer<PwPortEvents> _portEvents = nullptr;
  Pointer<PwLinkEvents> _linkEvents = nullptr;
  Pointer<PwMetadataEvents> _metadataEvents = nullptr;
  Pointer<PwStreamEvents> _captureEvents = nullptr;

  NativeCallable<SpaSourceIoNative>? _ioCallable;
  NativeCallable<SpaSourceIdleNative>? _idleCallable;
  NativeCallable<PwCoreInfoNative>? _coreInfoCallable;
  NativeCallable<PwCoreDoneNative>? _coreDoneCallable;
  NativeCallable<PwCorePingNative>? _corePingCallable;
  NativeCallable<PwCoreErrorNative>? _coreErrorCallable;
  NativeCallable<PwCoreRemoveIdNative>? _coreRemoveIdCallable;
  NativeCallable<PwCoreBoundIdNative>? _coreBoundIdCallable;
  NativeCallable<PwCoreAddMemNative>? _coreAddMemCallable;
  NativeCallable<PwCoreRemoveMemNative>? _coreRemoveMemCallable;
  NativeCallable<PwCoreBoundPropsNative>? _coreBoundPropsCallable;
  NativeCallable<PwRegistryGlobalNative>? _registryGlobalCallable;
  NativeCallable<PwRegistryGlobalRemoveNative>? _registryGlobalRemoveCallable;
  NativeCallable<PwNodeInfoNative>? _nodeInfoCallable;
  NativeCallable<PwNodeParamNative>? _nodeParamCallable;
  NativeCallable<PwDeviceInfoNative>? _deviceInfoCallable;
  NativeCallable<PwDeviceParamNative>? _deviceParamCallable;
  NativeCallable<PwPortInfoNative>? _portInfoCallable;
  NativeCallable<PwLinkInfoNative>? _linkInfoCallable;
  NativeCallable<PwMetadataPropertyNative>? _metadataPropertyCallable;
  NativeCallable<PwStreamProcessNative>? _captureProcessCallable;
  NativeCallable<PwStreamStateChangedNative>? _captureStateCallable;
  NativeCallable<PwStreamDestroyNative>? _captureDestroyCallable;

  final Map<int, _NodeRecord> _nodes = {};
  final Map<int, _DeviceRecord> _devices = {};
  final Map<int, _PortRecord> _ports = {};
  final Map<int, _LinkRecord> _links = {};
  final Map<int, _CaptureRecord> _captures = {};
  final List<int> _pending = [];

  String _coreVersion = '';
  String _hostName = '';
  String? _defaultSinkName;
  String? _defaultSourceName;

  int _sequence = 0;
  bool _shuttingDown = false;
  bool _readySent = false;

  void run() {
    var initialized = false;
    try {
      _bindings = PipewireBindings();
      _bindings!.init();
      initialized = true;
      _mainLoop = _bindings!.mainLoopNew();
      if (_mainLoop == nullptr) {
        throw const PipewireException('Could not create PipeWire main loop');
      }
      _loop = _bindings!.mainLoopGetLoop(_mainLoop);
      _context = _bindings!.contextNew(_loop);
      if (_context == nullptr) {
        throw const PipewireException('Could not create PipeWire context');
      }
      _core = _bindings!.contextConnect(_context);
      if (_core == nullptr) {
        throw const PipewireException('Could not connect to PipeWire');
      }
      _createCallables();
      _coreHook = calloc<SpaHook>();
      _bindings!.coreAddListener(_core, _coreHook, _coreEvents);
      _registry = _bindings!.coreGetRegistry(_core);
      if (_registry == nullptr) {
        throw const PipewireException('Could not get PipeWire registry');
      }
      _registryHook = calloc<SpaHook>();
      _bindings!.registryAddListener(_registry, _registryHook, _registryEvents);
      _idleSource =
          _bindings!.loopAddIdle(_loop, _idleCallable!.nativeFunction);
      _ioSource = _bindings!.loopAddIo(
        _loop,
        _readFd,
        _ioCallable!.nativeFunction,
      );
      if (_ioSource == nullptr) {
        throw const PipewireException('Could not watch PipeWire command pipe');
      }
      _ioBuffer = calloc<Uint8>(4096);
      _bindings!.coreSync(_core, 0, ++_sequence);
      _bindings!.mainLoopRun(_mainLoop);
    } catch (error) {
      _send({'type': 'unavailable', 'message': '$error'});
    } finally {
      _shutdown(initialized);
    }
  }

  void _createCallables() {
    _ioCallable = NativeCallable<SpaSourceIoNative>.isolateLocal(_onIo);
    _idleCallable = NativeCallable<SpaSourceIdleNative>.isolateLocal(_onIdle);
    _coreInfoCallable =
        NativeCallable<PwCoreInfoNative>.isolateLocal(_onCoreInfo);
    _coreDoneCallable =
        NativeCallable<PwCoreDoneNative>.isolateLocal(_onCoreDone);
    _corePingCallable =
        NativeCallable<PwCorePingNative>.isolateLocal(_onCorePing);
    _coreErrorCallable =
        NativeCallable<PwCoreErrorNative>.isolateLocal(_onCoreError);
    _coreRemoveIdCallable =
        NativeCallable<PwCoreRemoveIdNative>.isolateLocal(_onCoreRemoveId);
    _coreBoundIdCallable =
        NativeCallable<PwCoreBoundIdNative>.isolateLocal(_onCoreBoundId);
    _coreAddMemCallable =
        NativeCallable<PwCoreAddMemNative>.isolateLocal(_onCoreAddMem);
    _coreRemoveMemCallable =
        NativeCallable<PwCoreRemoveMemNative>.isolateLocal(_onCoreRemoveMem);
    _coreBoundPropsCallable =
        NativeCallable<PwCoreBoundPropsNative>.isolateLocal(_onCoreBoundProps);
    _registryGlobalCallable =
        NativeCallable<PwRegistryGlobalNative>.isolateLocal(
      _onRegistryGlobal,
    );
    _registryGlobalRemoveCallable =
        NativeCallable<PwRegistryGlobalRemoveNative>.isolateLocal(
      _onRegistryGlobalRemove,
    );
    _nodeInfoCallable =
        NativeCallable<PwNodeInfoNative>.isolateLocal(_onNodeInfo);
    _nodeParamCallable =
        NativeCallable<PwNodeParamNative>.isolateLocal(_onNodeParam);
    _deviceInfoCallable =
        NativeCallable<PwDeviceInfoNative>.isolateLocal(_onDeviceInfo);
    _deviceParamCallable =
        NativeCallable<PwDeviceParamNative>.isolateLocal(_onDeviceParam);
    _portInfoCallable =
        NativeCallable<PwPortInfoNative>.isolateLocal(_onPortInfo);
    _linkInfoCallable =
        NativeCallable<PwLinkInfoNative>.isolateLocal(_onLinkInfo);
    _metadataPropertyCallable =
        NativeCallable<PwMetadataPropertyNative>.isolateLocal(
      _onMetadataProperty,
      exceptionalReturn: 0,
    );
    _captureProcessCallable =
        NativeCallable<PwStreamProcessNative>.isolateLocal(_onCaptureProcess);
    _captureStateCallable =
        NativeCallable<PwStreamStateChangedNative>.isolateLocal(
      _onCaptureStateChanged,
    );
    _captureDestroyCallable =
        NativeCallable<PwStreamDestroyNative>.isolateLocal(
      _onCaptureDestroy,
    );

    _coreEvents = calloc<PwCoreEvents>();
    _coreEvents.ref
      ..version = 1
      ..info = _coreInfoCallable!.nativeFunction
      ..done = _coreDoneCallable!.nativeFunction
      ..ping = _corePingCallable!.nativeFunction
      ..error = _coreErrorCallable!.nativeFunction
      ..removeId = _coreRemoveIdCallable!.nativeFunction
      ..boundId = _coreBoundIdCallable!.nativeFunction
      ..addMem = _coreAddMemCallable!.nativeFunction
      ..removeMem = _coreRemoveMemCallable!.nativeFunction
      ..boundProps = _coreBoundPropsCallable!.nativeFunction;

    _registryEvents = calloc<PwRegistryEvents>();
    _registryEvents.ref
      ..version = 0
      ..global = _registryGlobalCallable!.nativeFunction
      ..globalRemove = _registryGlobalRemoveCallable!.nativeFunction;

    _nodeEvents = calloc<PwNodeEvents>();
    _nodeEvents.ref
      ..version = 0
      ..info = _nodeInfoCallable!.nativeFunction
      ..param = _nodeParamCallable!.nativeFunction;

    _deviceEvents = calloc<PwDeviceEvents>();
    _deviceEvents.ref
      ..version = 0
      ..info = _deviceInfoCallable!.nativeFunction
      ..param = _deviceParamCallable!.nativeFunction;

    _portEvents = calloc<PwPortEvents>();
    _portEvents.ref
      ..version = 0
      ..info = _portInfoCallable!.nativeFunction
      ..param = nullptr;

    _linkEvents = calloc<PwLinkEvents>();
    _linkEvents.ref
      ..version = 0
      ..info = _linkInfoCallable!.nativeFunction;

    _metadataEvents = calloc<PwMetadataEvents>();
    _metadataEvents.ref
      ..version = 0
      ..property = _metadataPropertyCallable!.nativeFunction;

    _captureEvents = calloc<PwStreamEvents>();
    _captureEvents.ref
      ..version = 0
      ..destroy = _captureDestroyCallable!.nativeFunction
      ..stateChanged = _captureStateCallable!.nativeFunction
      ..process = _captureProcessCallable!.nativeFunction;
  }

  void _shutdown(bool initialized) {
    _shuttingDown = true;
    try {
      _destroyMetadata();
      for (final capture in _captures.values.toList(growable: false)) {
        _captures.remove(capture.id);
        _destroyCapture(capture);
      }
      _captures.clear();
      for (final record in _nodes.values.toList(growable: false)) {
        _nodes.remove(record.id);
        _destroyNode(record);
      }
      _nodes.clear();
      for (final record in _devices.values.toList(growable: false)) {
        _devices.remove(record.id);
        _destroyDevice(record);
      }
      _devices.clear();
      for (final record in _ports.values.toList(growable: false)) {
        _ports.remove(record.id);
        _destroyPort(record);
      }
      _ports.clear();
      for (final record in _links.values.toList(growable: false)) {
        _links.remove(record.id);
        _destroyLink(record);
      }
      _links.clear();
      final bindings = _bindings;
      if (bindings != null) {
        if (_idleSource != nullptr && _loop != nullptr) {
          bindings.loopDestroySource(_loop, _idleSource);
        }
        _idleSource = nullptr;
        if (_ioSource != nullptr && _loop != nullptr) {
          bindings.loopDestroySource(_loop, _ioSource);
        }
        _ioSource = nullptr;
        if (_core != nullptr) bindings.coreDisconnect(_core);
        _core = nullptr;
        _registry = nullptr;
        if (_context != nullptr) bindings.contextDestroy(_context);
        _context = nullptr;
        if (_mainLoop != nullptr) bindings.mainLoopDestroy(_mainLoop);
        _mainLoop = nullptr;
        _loop = nullptr;
      }
      LibcBindings.close(_readFd);
      if (_coreHook != nullptr) calloc.free(_coreHook);
      _coreHook = nullptr;
      if (_registryHook != nullptr) calloc.free(_registryHook);
      _registryHook = nullptr;
      if (_ioBuffer != nullptr) calloc.free(_ioBuffer);
      _ioBuffer = nullptr;
      _freeEvents();
      _closeCallables();
      if (initialized) _bindings?.deinit();
    } catch (_) {
    } finally {
      _bindings = null;
      _send({'type': 'stopped'});
    }
  }

  void _freeEvents() {
    if (_coreEvents != nullptr) calloc.free(_coreEvents);
    _coreEvents = nullptr;
    if (_registryEvents != nullptr) calloc.free(_registryEvents);
    _registryEvents = nullptr;
    if (_nodeEvents != nullptr) calloc.free(_nodeEvents);
    _nodeEvents = nullptr;
    if (_deviceEvents != nullptr) calloc.free(_deviceEvents);
    _deviceEvents = nullptr;
    if (_portEvents != nullptr) calloc.free(_portEvents);
    _portEvents = nullptr;
    if (_linkEvents != nullptr) calloc.free(_linkEvents);
    _linkEvents = nullptr;
    if (_metadataEvents != nullptr) calloc.free(_metadataEvents);
    _metadataEvents = nullptr;
    if (_captureEvents != nullptr) calloc.free(_captureEvents);
    _captureEvents = nullptr;
  }

  void _closeCallables() {
    _ioCallable?.close();
    _ioCallable = null;
    _idleCallable?.close();
    _idleCallable = null;
    _coreInfoCallable?.close();
    _coreInfoCallable = null;
    _coreDoneCallable?.close();
    _coreDoneCallable = null;
    _corePingCallable?.close();
    _corePingCallable = null;
    _coreErrorCallable?.close();
    _coreErrorCallable = null;
    _coreRemoveIdCallable?.close();
    _coreRemoveIdCallable = null;
    _coreBoundIdCallable?.close();
    _coreBoundIdCallable = null;
    _coreAddMemCallable?.close();
    _coreAddMemCallable = null;
    _coreRemoveMemCallable?.close();
    _coreRemoveMemCallable = null;
    _coreBoundPropsCallable?.close();
    _coreBoundPropsCallable = null;
    _registryGlobalCallable?.close();
    _registryGlobalCallable = null;
    _registryGlobalRemoveCallable?.close();
    _registryGlobalRemoveCallable = null;
    _nodeInfoCallable?.close();
    _nodeInfoCallable = null;
    _nodeParamCallable?.close();
    _nodeParamCallable = null;
    _deviceInfoCallable?.close();
    _deviceInfoCallable = null;
    _deviceParamCallable?.close();
    _deviceParamCallable = null;
    _portInfoCallable?.close();
    _portInfoCallable = null;
    _linkInfoCallable?.close();
    _linkInfoCallable = null;
    _metadataPropertyCallable?.close();
    _metadataPropertyCallable = null;
    _captureProcessCallable?.close();
    _captureProcessCallable = null;
    _captureStateCallable?.close();
    _captureStateCallable = null;
    _captureDestroyCallable?.close();
    _captureDestroyCallable = null;
  }

  void _send(Map<String, Object?> message) {
    try {
      _sendPort.send(message);
    } catch (_) {}
  }

  void _sendError(String message) {
    _send({'type': 'error', 'message': message});
  }

  void _markDirty() {
    final bindings = _bindings;
    if (bindings == null || _idleSource == nullptr || _loop == nullptr) {
      _sendState();
      return;
    }
    bindings.loopEnableIdle(_loop, _idleSource, true);
  }

  void _onIdle(Pointer<Void> data) {
    try {
      final bindings = _bindings;
      if (bindings == null || _idleSource == nullptr || _loop == nullptr) {
        return;
      }
      bindings.loopEnableIdle(_loop, _idleSource, false);
      _sendState();
    } catch (error) {
      _sendError('State error: $error');
    }
  }

  void _sendState() {
    _send({'type': 'state', 'state': _buildState()});
  }

  PipewireState _buildState() {
    final records = _nodes.values.toList(growable: false)
      ..sort((left, right) => left.id.compareTo(right.id));
    final defaultNames = <String>{
      if (_defaultSinkName != null) _defaultSinkName!,
      if (_defaultSourceName != null) _defaultSourceName!,
    };
    final nodes = <PipewireNode>[
      for (final record in records)
        if (record.mediaClass.isNotEmpty)
          record.toModel(isDefault: defaultNames.contains(record.name)),
    ];
    PipewireNode? defaultSink;
    PipewireNode? defaultSource;
    for (final node in nodes) {
      if (node.name == _defaultSinkName) defaultSink ??= node;
      if (node.name == _defaultSourceName) defaultSource ??= node;
    }
    final devices = _devices.values.toList(growable: false)
      ..sort((left, right) => left.id.compareTo(right.id));
    final ports = _ports.values.toList(growable: false)
      ..sort((left, right) => left.id.compareTo(right.id));
    final links = _links.values.toList(growable: false)
      ..sort((left, right) => left.id.compareTo(right.id));
    return PipewireState(
      sinks: List.unmodifiable(nodes.where((node) => node.isSink)),
      sources: List.unmodifiable(nodes.where((node) => node.isSource)),
      playbackStreams:
          List.unmodifiable(nodes.where((node) => node.isPlaybackStream)),
      recordingStreams:
          List.unmodifiable(nodes.where((node) => node.isRecordingStream)),
      videoStreams: List.unmodifiable(nodes.where((node) => node.isVideo)),
      defaultSink: defaultSink,
      defaultSource: defaultSource,
      coreVersion: _coreVersion,
      hostName: _hostName,
      devices: List.unmodifiable(devices.map((record) => record.toModel())),
      ports: List.unmodifiable(ports.map((record) => record.toModel())),
      links: List.unmodifiable(links.map((record) => record.toModel())),
    );
  }

  void _onIo(Pointer<Void> data, int fd, int mask) {
    if (_ioBuffer == nullptr) return;
    final read = LibcBindings.read(fd, _ioBuffer, 4096);
    if (read == 0) {
      _quit();
      return;
    }
    if (read < 0) {
      return;
    }
    _pending.addAll(_ioBuffer.asTypedList(read));
    while (true) {
      final index = _pending.indexOf(10);
      if (index < 0) break;
      final line = _pending.sublist(0, index);
      _pending.removeRange(0, index + 1);
      if (line.isEmpty) continue;
      try {
        final decoded = jsonDecode(utf8.decode(line));
        if (decoded is Map) {
          _handleCommand(decoded.cast<String, Object?>());
        }
      } catch (error) {
        _sendError('Invalid command: $error');
      }
    }
    if (_pending.length > 1 << 20) _pending.clear();
  }

  void _handleCommand(Map<String, Object?> command) {
    final name = command['cmd'];
    final commandId = command['commandId'];
    if (name == 'stop') {
      _quit();
      return;
    }
    try {
      switch (name) {
        case 'refresh':
          _sendState();
          break;
        case 'setVolume':
          _setVolume(
            _asInt(command['nodeId']),
            _asDouble(command['value']),
          );
          break;
        case 'setMute':
          _setMute(_asInt(command['nodeId']), command['mute'] == true);
          break;
        case 'setDefault':
          _setDefault(_asInt(command['nodeId']));
          break;
        case 'setDeviceProfile':
          _setDeviceProfile(
            _asInt(command['deviceId']),
            _asInt(command['profileIndex']),
          );
          break;
        case 'setDeviceRoute':
          _setDeviceRoute(
            _asInt(command['deviceId']),
            _asInt(command['routeIndex']),
            _asInt(command['deviceRouteId']),
          );
          break;
        case 'createLink':
          _createLink(
            _asInt(command['outputPortId']),
            _asInt(command['inputPortId']),
          );
          break;
        case 'destroyLink':
          _destroyLinkById(_asInt(command['linkId']));
          break;
        case 'setMetadataProperty':
          _setMetadataProperty(
            _asInt(command['subjectId']),
            command['key'] as String,
            command['type'] as String?,
            command['value'] as String?,
          );
          break;
        case 'startCapture':
          _startCapture(
            _asInt(command['streamId']),
            command['targetNodeId'] == null
                ? null
                : _asInt(command['targetNodeId']),
            command['sinkMonitor'] == true,
            _asInt(command['sampleRate']),
            _asInt(command['channels']),
          );
          break;
        case 'stopCapture':
          _stopCapture(_asInt(command['streamId']));
          break;
        default:
          throw PipewireCommandException('Unknown command: $name');
      }
      if (commandId is int) {
        _send({'type': 'commandDone', 'id': commandId});
      }
    } catch (error) {
      if (commandId is int) {
        _send({
          'type': 'commandError',
          'id': commandId,
          'message': '$error',
        });
      } else {
        _sendError('$error');
      }
    }
  }

  void _setVolume(int id, double value) {
    final record = _nodes[id];
    if (record == null) {
      throw PipewireCommandException('Node $id not found');
    }
    final level = value.clamp(0.0, 1.0).toDouble();
    final gain = _volumeToGain(level);
    final routeMatch = _findActiveRouteForNode(record);
    if (routeMatch != null) {
      final (deviceRecord, route) = routeMatch;
      final channelCount =
          route.channelVolumes != null && route.channelVolumes!.isNotEmpty
              ? route.channelVolumes!.length
              : record.channelVolumes.length;
      final channels =
          channelCount == 0 ? null : List<double>.filled(channelCount, gain);
      final pod = buildRoutePod(
        index: route.index,
        device: route.device,
        volume: channels == null ? gain : null,
        channelVolumes: channels,
      );
      try {
        final result =
            _bindings!.deviceSetParam(deviceRecord.device, spaParamRoute, pod);
        if (result < 0) {
          throw PipewireCommandException(
            'Could not set volume on device ${deviceRecord.id} ($result)',
          );
        }
      } finally {
        malloc.free(pod);
      }
      return;
    }
    final channels = record.channelVolumes.isEmpty
        ? null
        : List<double>.filled(record.channelVolumes.length, gain);
    final pod = buildPropsPod(
      volume: channels == null ? gain : 1.0,
      channelVolumes: channels,
    );
    try {
      final result = _bindings!.nodeSetParam(record.node, spaParamProps, pod);
      if (result < 0) {
        throw PipewireCommandException(
          'Could not set volume on node $id ($result)',
        );
      }
    } finally {
      malloc.free(pod);
    }
  }

  void _setMute(int id, bool muted) {
    final record = _nodes[id];
    if (record == null) {
      throw PipewireCommandException('Node $id not found');
    }
    final routeMatch = _findActiveRouteForNode(record);
    if (routeMatch != null) {
      final (deviceRecord, route) = routeMatch;
      final pod = buildRoutePod(
        index: route.index,
        device: route.device,
        mute: muted,
      );
      try {
        final result =
            _bindings!.deviceSetParam(deviceRecord.device, spaParamRoute, pod);
        if (result < 0) {
          throw PipewireCommandException(
            'Could not set mute on device ${deviceRecord.id} ($result)',
          );
        }
      } finally {
        malloc.free(pod);
      }
      return;
    }
    final pod = buildPropsPod(mute: muted);
    try {
      final result = _bindings!.nodeSetParam(record.node, spaParamProps, pod);
      if (result < 0) {
        throw PipewireCommandException(
          'Could not set mute on node $id ($result)',
        );
      }
    } finally {
      malloc.free(pod);
    }
  }

  (_DeviceRecord, PipewireRoute)? _findActiveRouteForNode(_NodeRecord record) {
    final deviceId = int.tryParse(record.properties['device.id'] ?? '');
    if (deviceId == null) return null;
    final deviceRecord = _devices[deviceId];
    if (deviceRecord == null || deviceRecord.activeRoutes.isEmpty) {
      return null;
    }
    final cardDevice =
        int.tryParse(record.properties['card.profile.device'] ?? '');
    if (cardDevice != null) {
      for (final route in deviceRecord.activeRoutes) {
        if (route.device == cardDevice || route.devices.contains(cardDevice)) {
          return (deviceRecord, route);
        }
      }
    }
    final targetDirection = record.mediaClass == 'Audio/Sink'
        ? PipewireDirection.output
        : record.mediaClass == 'Audio/Source'
            ? PipewireDirection.input
            : null;
    if (targetDirection != null) {
      for (final route in deviceRecord.activeRoutes) {
        if (route.direction == targetDirection) {
          return (deviceRecord, route);
        }
      }
    }
    return null;
  }

  void _setDefault(int id) {
    final record = _nodes[id];
    if (record == null) {
      throw PipewireCommandException('Node $id not found');
    }
    if (record.name.isEmpty) {
      throw PipewireCommandException('Node $id has no name');
    }
    final key = switch (record.mediaClass) {
      'Audio/Sink' => 'default.audio.sink',
      'Audio/Source' => 'default.audio.source',
      _ => throw PipewireCommandException(
          'Node $id is not an audio sink or source',
        ),
    };
    final metadata = _metadata;
    if (metadata == nullptr) {
      throw const PipewireCommandException(
        'PipeWire default metadata is not available',
      );
    }
    final result = _callMetadataSetProperty(
      metadata,
      0,
      key,
      null,
      jsonEncode({'name': record.name}),
    );
    if (result < 0) {
      throw PipewireCommandException('Could not set default $key ($result)');
    }
  }

  void _setDeviceProfile(int deviceId, int profileIndex) {
    final record = _devices[deviceId];
    if (record == null) {
      throw PipewireCommandException('Device $deviceId not found');
    }
    final pod = buildProfilePod(index: profileIndex);
    try {
      final result =
          _bindings!.deviceSetParam(record.device, spaParamProfile, pod);
      if (result < 0) {
        throw PipewireCommandException(
          'Could not set profile $profileIndex on device $deviceId ($result)',
        );
      }
    } finally {
      malloc.free(pod);
    }
  }

  void _setDeviceRoute(
    int deviceId,
    int routeIndex,
    int deviceRouteId,
  ) {
    final record = _devices[deviceId];
    if (record == null) {
      throw PipewireCommandException('Device $deviceId not found');
    }
    final pod = buildRoutePod(index: routeIndex, device: deviceRouteId);
    try {
      final result =
          _bindings!.deviceSetParam(record.device, spaParamRoute, pod);
      if (result < 0) {
        throw PipewireCommandException(
          'Could not set route $routeIndex on device $deviceId ($result)',
        );
      }
    } finally {
      malloc.free(pod);
    }
  }

  void _createLink(int outputPortId, int inputPortId) {
    final output = _ports[outputPortId];
    final input = _ports[inputPortId];
    if (output == null) {
      throw PipewireCommandException('Output port $outputPortId not found');
    }
    if (input == null) {
      throw PipewireCommandException('Input port $inputPortId not found');
    }
    if (output.direction != PipewireDirection.output) {
      throw PipewireCommandException('Port $outputPortId is not an output');
    }
    if (input.direction != PipewireDirection.input) {
      throw PipewireCommandException('Port $inputPortId is not an input');
    }
    final bindings = _bindings;
    if (bindings == null || _core == nullptr) {
      throw const PipewireCommandException('PipeWire core is not available');
    }
    final proxy = bindings.coreCreateObject(
      _core,
      'link-factory',
      pipewireLinkInterface,
      3,
      {
        'link.output.port': '$outputPortId',
        'link.input.port': '$inputPortId',
        'link.output.node': '${output.nodeId}',
        'link.input.node': '${input.nodeId}',
      },
    );
    if (proxy == nullptr) {
      throw const PipewireCommandException('Could not create link');
    }
  }

  void _destroyLinkById(int linkId) {
    final bindings = _bindings;
    if (bindings == null || _registry == nullptr) {
      throw const PipewireCommandException(
          'PipeWire registry is not available');
    }
    final result = bindings.registryDestroy(_registry, linkId);
    if (result < 0) {
      throw PipewireCommandException(
          'Could not destroy link $linkId ($result)');
    }
  }

  void _setMetadataProperty(
    int subjectId,
    String key,
    String? type,
    String? value,
  ) {
    final metadata = _metadata;
    if (metadata == nullptr) {
      throw const PipewireCommandException(
        'PipeWire default metadata is not available',
      );
    }
    final result = _callMetadataSetProperty(
      metadata,
      subjectId,
      key,
      type,
      value,
    );
    if (result < 0) {
      throw PipewireCommandException(
        'Could not set metadata $key on $subjectId ($result)',
      );
    }
  }

  void _startCapture(
    int streamId,
    int? targetNodeId,
    bool sinkMonitor,
    int sampleRate,
    int channels,
  ) {
    final bindings = _bindings;
    if (bindings == null || _core == nullptr) {
      throw const PipewireCommandException('PipeWire core is not available');
    }
    if (_captures.containsKey(streamId)) {
      throw PipewireCommandException('Capture stream $streamId already exists');
    }
    final stream = bindings.streamNew(
      _core,
      'arcane-capture',
      _captureProperties(streamId, sinkMonitor),
    );
    if (stream == nullptr) {
      throw const PipewireCommandException('Could not create capture stream');
    }
    final hook = calloc<SpaHook>();
    final record = _CaptureRecord(streamId, stream, hook);
    _captures[streamId] = record;
    bindings.streamAddListener(
      stream,
      hook,
      _captureEvents,
      streamId,
    );
    final pod = buildAudioFormatPod(
      sampleRate: sampleRate,
      channels: channels,
    );
    final params = calloc<Pointer<SpaPod>>();
    try {
      params.value = pod;
      final result = bindings.streamConnect(
        stream,
        pwDirectionInput,
        targetNodeId ?? pwIdAny,
        pwStreamFlagAutoconnect | pwStreamFlagMapBuffers,
        params,
        1,
      );
      if (result < 0) {
        _captures.remove(streamId);
        _destroyCapture(record);
        throw PipewireCommandException(
          'Could not connect capture stream ($result)',
        );
      }
    } finally {
      malloc.free(pod);
      calloc.free(params);
    }
  }

  String _captureProperties(int streamId, bool sinkMonitor) {
    return [
      'media.type=Audio',
      'media.category=Capture',
      'media.role=Music',
      'application.name=Arcane',
      'node.name=arcane-capture-$streamId',
      if (sinkMonitor) 'stream.capture.sink=true',
    ].join(' ');
  }

  void _stopCapture(int streamId) {
    final record = _captures.remove(streamId);
    if (record == null) return;
    _destroyCapture(record);
  }

  void _destroyCapture(_CaptureRecord record) {
    final bindings = _bindings;
    final stream = record.stream;
    record.stream = nullptr;
    if (stream != nullptr && bindings != null) {
      bindings.streamDisconnect(stream);
      bindings.streamDestroy(stream);
    }
    calloc.free(record.hook);
  }

  void _onCaptureProcess(Pointer<Void> data) {
    try {
      final record = _captures[data.address];
      final bindings = _bindings;
      if (record == null || bindings == null || record.stream == nullptr) {
        return;
      }
      while (true) {
        final buffer = bindings.streamDequeueBuffer(record.stream);
        if (buffer == nullptr) break;
        try {
          _emitCaptureBuffer(record, buffer);
        } finally {
          bindings.streamQueueBuffer(record.stream, buffer);
        }
      }
    } catch (error) {
      _sendError('Capture process error: $error');
    }
  }

  void _emitCaptureBuffer(_CaptureRecord record, Pointer<PwBuffer> buffer) {
    final spaBufferPointer = buffer.ref.buffer;
    if (spaBufferPointer == nullptr) return;
    final spaBuffer = spaBufferPointer.ref;
    if (spaBuffer.nDatas == 0 || spaBuffer.datas == nullptr) return;
    final data = spaBuffer.datas.ref;
    final dataPointer = data.data;
    final chunkPointer = data.chunk;
    if (dataPointer == nullptr || chunkPointer == nullptr) return;
    final chunk = chunkPointer.ref;
    if (chunk.size < 4) return;
    final offset = data.maxsize == 0 ? 0 : chunk.offset % data.maxsize;
    final available =
        data.maxsize == 0 ? chunk.size ~/ 4 : (data.maxsize - offset) ~/ 4;
    final count = chunk.size ~/ 4 < available ? chunk.size ~/ 4 : available;
    if (count <= 0) return;
    final samples = Float32List.fromList(
      (dataPointer.cast<Uint8>() + offset).cast<Float>().asTypedList(count),
    );
    var peak = 0.0;
    for (var index = 0; index < samples.length; index++) {
      final value = samples[index].abs();
      if (value > peak) peak = value;
    }
    _send({
      'type': 'captureFrame',
      'streamId': record.id,
      'samples': samples,
      'peak': peak,
    });
  }

  void _onCaptureStateChanged(
    Pointer<Void> data,
    int oldState,
    int state,
    Pointer<Utf8> errorPointer,
  ) {
    try {
      final record = _captures[data.address];
      if (record == null) return;
      if ((state == 2 || state == 3) && !record.nodeIdSent) {
        record.nodeIdSent = true;
        final bindings = _bindings;
        if (bindings != null && record.stream != nullptr) {
          _send({
            'type': 'captureReady',
            'streamId': record.id,
            'nodeId': bindings.streamGetNodeId(record.stream),
          });
        }
      }
      _send({
        'type': 'captureState',
        'streamId': record.id,
        'state': _captureStateName(state),
        'error': errorPointer == nullptr ? null : errorPointer.toDartString(),
      });
    } catch (error) {
      _sendError('Capture state error: $error');
    }
  }

  void _onCaptureDestroy(Pointer<Void> data) {}

  String _captureStateName(int state) {
    return switch (state) {
      -1 => 'error',
      0 => 'unconnected',
      1 => 'connecting',
      2 => 'paused',
      3 => 'streaming',
      _ => '$state',
    };
  }

  void _quit() {
    final bindings = _bindings;
    if (bindings == null || _mainLoop == nullptr) return;
    bindings.mainLoopQuit(_mainLoop);
  }

  void _onRegistryGlobal(
    Pointer<Void> data,
    int id,
    int permissions,
    Pointer<Utf8> typePointer,
    int version,
    Pointer<SpaDict> propsPointer,
  ) {
    try {
      final type = typePointer == nullptr ? '' : typePointer.toDartString();
      final props = _readDict(propsPointer);
      if (type == pipewireNodeInterface) {
        final name = props['node.name'];
        if (name != null && name.startsWith('arcane-capture-')) return;
        _bindNode(id, props);
      } else if (type == pipewireDeviceInterface) {
        _bindDevice(id, props);
      } else if (type == pipewirePortInterface) {
        _bindPort(id, props);
      } else if (type == pipewireLinkInterface) {
        _bindLink(id, props);
      } else if (type == pipewireMetadataInterface) {
        if (props['metadata.name'] == 'default') {
          _bindMetadata(id);
        }
      }
    } catch (error) {
      _sendError('Registry error: $error');
    }
  }

  void _onRegistryGlobalRemove(Pointer<Void> data, int id) {
    if (_shuttingDown) return;
    try {
      final record = _nodes.remove(id);
      if (record != null) {
        _destroyNode(record);
        _markDirty();
      }
      final device = _devices.remove(id);
      if (device != null) {
        _destroyDevice(device);
        _markDirty();
      }
      final port = _ports.remove(id);
      if (port != null) {
        _destroyPort(port);
        _markDirty();
      }
      final link = _links.remove(id);
      if (link != null) {
        _destroyLink(link);
        _markDirty();
      }
      if (id == _metadataId) {
        _destroyMetadata();
        _defaultSinkName = null;
        _defaultSourceName = null;
        _markDirty();
      }
    } catch (error) {
      _sendError('Registry remove error: $error');
    }
  }

  void _bindNode(int id, Map<String, String> props) {
    final bindings = _bindings;
    if (bindings == null || _registry == nullptr) return;
    final proxy = bindings.registryBind(
      _registry,
      id,
      pipewireNodeInterface,
      3,
    );
    if (proxy == nullptr) return;
    final hook = calloc<SpaHook>();
    final record = _NodeRecord(id, proxy, hook)..applyProps(props);
    _nodes[id] = record;
    final result = bindings.nodeAddListener(proxy, hook, _nodeEvents, id);
    if (result < 0) {
      _nodes.remove(id);
      bindings.proxyDestroy(proxy);
      calloc.free(hook);
    }
  }

  void _destroyNode(_NodeRecord record) {
    _bindings?.proxyDestroy(record.node);
    calloc.free(record.hook);
  }

  void _bindDevice(int id, Map<String, String> props) {
    final bindings = _bindings;
    if (bindings == null || _registry == nullptr) return;
    final proxy = bindings.registryBind(
      _registry,
      id,
      pipewireDeviceInterface,
      3,
    );
    if (proxy == nullptr) return;
    final hook = calloc<SpaHook>();
    final record = _DeviceRecord(id, proxy, hook)..applyProps(props);
    _devices[id] = record;
    final result = bindings.deviceAddListener(proxy, hook, _deviceEvents, id);
    if (result < 0) {
      _devices.remove(id);
      bindings.proxyDestroy(proxy);
      calloc.free(hook);
    }
  }

  void _destroyDevice(_DeviceRecord record) {
    _bindings?.proxyDestroy(record.device);
    calloc.free(record.hook);
  }

  void _bindPort(int id, Map<String, String> props) {
    final bindings = _bindings;
    if (bindings == null || _registry == nullptr) return;
    final proxy = bindings.registryBind(
      _registry,
      id,
      pipewirePortInterface,
      3,
    );
    if (proxy == nullptr) return;
    final hook = calloc<SpaHook>();
    final record = _PortRecord(id, proxy, hook)..applyProps(props);
    _ports[id] = record;
    final result = bindings.portAddListener(proxy, hook, _portEvents, id);
    if (result < 0) {
      _ports.remove(id);
      bindings.proxyDestroy(proxy);
      calloc.free(hook);
    }
  }

  void _destroyPort(_PortRecord record) {
    _bindings?.proxyDestroy(record.port);
    calloc.free(record.hook);
  }

  void _bindLink(int id, Map<String, String> props) {
    final bindings = _bindings;
    if (bindings == null || _registry == nullptr) return;
    final proxy = bindings.registryBind(
      _registry,
      id,
      pipewireLinkInterface,
      3,
    );
    if (proxy == nullptr) return;
    final hook = calloc<SpaHook>();
    final record = _LinkRecord(id, proxy, hook)..applyProps(props);
    _links[id] = record;
    final result = bindings.linkAddListener(proxy, hook, _linkEvents, id);
    if (result < 0) {
      _links.remove(id);
      bindings.proxyDestroy(proxy);
      calloc.free(hook);
    }
  }

  void _destroyLink(_LinkRecord record) {
    _bindings?.proxyDestroy(record.link);
    calloc.free(record.hook);
  }

  void _bindMetadata(int id) {
    final bindings = _bindings;
    if (bindings == null || _registry == nullptr) return;
    _destroyMetadata();
    final proxy = bindings.registryBind(
      _registry,
      id,
      pipewireMetadataInterface,
      3,
    );
    if (proxy == nullptr) return;
    final hook = calloc<SpaHook>();
    final result = _callMetadataAddListener(proxy, hook, _metadataEvents);
    if (result < 0) {
      bindings.proxyDestroy(proxy);
      calloc.free(hook);
      return;
    }
    _metadata = proxy;
    _metadataHook = hook;
    _metadataId = id;
  }

  void _destroyMetadata() {
    final metadata = _metadata;
    _metadata = nullptr;
    _metadataId = null;
    if (metadata != nullptr) {
      _bindings?.proxyDestroy(metadata);
    }
    if (_metadataHook != nullptr) calloc.free(_metadataHook);
    _metadataHook = nullptr;
  }

  int _callMetadataAddListener(
    Pointer<Void> metadata,
    Pointer<SpaHook> hook,
    Pointer<PwMetadataEvents> events,
  ) {
    final iface = metadata.cast<SpaInterface>().ref;
    if (iface.cb.funcs == nullptr) {
      throw const PipewireException('Metadata interface is unavailable');
    }
    final funcs = iface.cb.funcs.cast<PwMetadataMethods>().ref;
    final addListener = funcs.addListener;
    if (addListener == nullptr) {
      throw const PipewireException('Metadata has no add_listener');
    }
    final function = addListener.asFunction<PwMetadataAddListenerDart>();
    return function(iface.cb.data, hook, events, nullptr);
  }

  int _callMetadataSetProperty(
    Pointer<Void> metadata,
    int subject,
    String key,
    String? type,
    String? value,
  ) {
    final iface = metadata.cast<SpaInterface>().ref;
    if (iface.cb.funcs == nullptr) {
      throw const PipewireException('Metadata interface is unavailable');
    }
    final funcs = iface.cb.funcs.cast<PwMetadataMethods>().ref;
    final setProperty = funcs.setProperty;
    if (setProperty == nullptr) {
      throw const PipewireException('Metadata has no set_property');
    }
    final function = setProperty.asFunction<PwMetadataSetPropertyDart>();
    final keyPointer = key.toNativeUtf8();
    final typePointer = type == null ? nullptr : type.toNativeUtf8();
    final valuePointer = value == null ? nullptr : value.toNativeUtf8();
    try {
      return function(
        iface.cb.data,
        subject,
        keyPointer,
        typePointer,
        valuePointer,
      );
    } finally {
      malloc.free(keyPointer);
      if (typePointer != nullptr) malloc.free(typePointer);
      if (valuePointer != nullptr) malloc.free(valuePointer);
    }
  }

  void _onNodeInfo(Pointer<Void> data, Pointer<PwNodeInfo> infoPointer) {
    try {
      final record = _nodes[data.address];
      if (record == null || infoPointer == nullptr) return;
      final info = infoPointer.ref;
      record.state = _nodeStateName(info.state);
      if (info.props != nullptr) {
        record.applyProps(_readDict(info.props));
      }
      if (_hasPropsParam(info)) {
        if (!record.subscribed) {
          record.subscribed = true;
          _bindings!.nodeSubscribeParams(record.node, spaParamProps);
        }
        _bindings!.nodeEnumParams(record.node, ++_sequence, spaParamProps);
      }
      _markDirty();
    } catch (error) {
      _sendError('Node info error: $error');
    }
  }

  void _onNodeParam(
    Pointer<Void> data,
    int seq,
    int id,
    int index,
    int next,
    Pointer<SpaPod> param,
  ) {
    if (id != spaParamProps) return;
    try {
      final record = _nodes[data.address];
      if (record == null) return;
      final props = parsePropsPod(param);
      if (props == null) return;
      if (props.channelVolumes != null) {
        record.channelVolumes = props.channelVolumes!;
      }
      if (record.channelVolumes.isNotEmpty) {
        final average = record.channelVolumes.reduce((a, b) => a + b) /
            record.channelVolumes.length;
        record.volume = _gainToVolume(average);
      } else if (props.volume != null) {
        record.volume = _gainToVolume(props.volume!);
      }
      if (props.mute != null) record.mute = props.mute!;
      if (props.channelMap != null) record.channelMap = props.channelMap!;
      _markDirty();
    } catch (error) {
      _sendError('Node param error: $error');
    }
  }

  void _onDeviceInfo(Pointer<Void> data, Pointer<PwDeviceInfo> infoPointer) {
    try {
      final record = _devices[data.address];
      if (record == null || infoPointer == nullptr) return;
      final info = infoPointer.ref;
      if (info.props != nullptr) {
        record.applyProps(_readDict(info.props));
      }
      final readable = _readableDeviceParams(info);
      if (!record.subscribed && readable.isNotEmpty) {
        record.subscribed = true;
        _bindings!.deviceSubscribeParams(record.device, readable);
      }
      for (final id in readable) {
        _bindings!.deviceEnumParams(record.device, ++_sequence, id);
      }
      _markDirty();
    } catch (error) {
      _sendError('Device info error: $error');
    }
  }

  void _onDeviceParam(
    Pointer<Void> data,
    int seq,
    int id,
    int index,
    int next,
    Pointer<SpaPod> param,
  ) {
    try {
      final record = _devices[data.address];
      if (record == null || param == nullptr) return;
      if (id == spaParamEnumProfile || id == spaParamProfile) {
        final profile = parseProfilePod(param);
        if (profile == null) return;
        if (id == spaParamEnumProfile) {
          record.upsertProfile(profile);
        } else {
          record.activeProfile = profile;
        }
        _markDirty();
      } else if (id == spaParamEnumRoute || id == spaParamRoute) {
        final route = parseRoutePod(param);
        if (route == null) return;
        if (id == spaParamEnumRoute) {
          record.upsertRoute(route);
        } else {
          record.upsertActiveRoute(route);
        }
        _markDirty();
      }
    } catch (error) {
      _sendError('Device param error: $error');
    }
  }

  void _onPortInfo(Pointer<Void> data, Pointer<PwPortInfo> infoPointer) {
    try {
      final record = _ports[data.address];
      if (record == null || infoPointer == nullptr) return;
      final info = infoPointer.ref;
      record.direction = pipewireDirectionFromCode(info.direction);
      if (info.props != nullptr) {
        record.applyProps(_readDict(info.props));
      }
      _markDirty();
    } catch (error) {
      _sendError('Port info error: $error');
    }
  }

  void _onLinkInfo(Pointer<Void> data, Pointer<PwLinkInfo> infoPointer) {
    try {
      final record = _links[data.address];
      if (record == null || infoPointer == nullptr) return;
      final info = infoPointer.ref;
      record.outputNodeId = info.outputNodeId;
      record.outputPortId = info.outputPortId;
      record.inputNodeId = info.inputNodeId;
      record.inputPortId = info.inputPortId;
      record.state = pipewireLinkStateFromCode(info.state);
      if (info.props != nullptr) {
        record.applyProps(_readDict(info.props));
      }
      _markDirty();
    } catch (error) {
      _sendError('Link info error: $error');
    }
  }

  List<int> _readableDeviceParams(PwDeviceInfo info) {
    final result = <int>[];
    if (info.params == nullptr || info.nParams == 0) return result;
    for (var index = 0; index < info.nParams; index++) {
      final param = (info.params + index).ref;
      if ((param.flags & spaParamInfoRead) == 0) continue;
      if (param.id == spaParamEnumProfile ||
          param.id == spaParamProfile ||
          param.id == spaParamEnumRoute ||
          param.id == spaParamRoute) {
        result.add(param.id);
      }
    }
    return result;
  }

  void _onCoreInfo(Pointer<Void> data, Pointer<PwCoreInfo> infoPointer) {
    try {
      if (infoPointer == nullptr) return;
      final info = infoPointer.ref;
      _coreVersion = info.version == nullptr ? '' : info.version.toDartString();
      _hostName = info.hostName == nullptr ? '' : info.hostName.toDartString();
      _markDirty();
    } catch (error) {
      _sendError('Core info error: $error');
    }
  }

  void _onCoreDone(Pointer<Void> data, int id, int seq) {
    try {
      if (_shuttingDown || _readySent) return;
      final bindings = _bindings;
      if (bindings == null) return;
      _readySent = true;
      _send({'type': 'ready', 'version': bindings.libraryVersion});
    } catch (error) {
      _send({'type': 'unavailable', 'message': '$error'});
      _quit();
    }
  }

  void _onCorePing(Pointer<Void> data, int id, int seq) {
    try {
      final bindings = _bindings;
      if (bindings == null || _core == nullptr) return;
      bindings.corePong(_core, id, seq);
    } catch (error) {
      _sendError('Core ping error: $error');
    }
  }

  void _onCoreError(
    Pointer<Void> data,
    int id,
    int seq,
    int res,
    Pointer<Utf8> messagePointer,
  ) {
    try {
      if (_shuttingDown) return;
      final message = messagePointer == nullptr
          ? 'PipeWire error $res'
          : messagePointer.toDartString();
      if (id == 0 || res == -32) {
        if (res == -2 && message.startsWith('unknown resource')) {
          _sendError(message);
          return;
        }
        _send({'type': 'unavailable', 'message': message});
        _quit();
      } else {
        _sendError(message);
      }
    } catch (error) {
      _sendError('Core error: $error');
    }
  }

  void _onCoreRemoveId(Pointer<Void> data, int id) {}

  void _onCoreBoundId(Pointer<Void> data, int id, int globalId) {}

  void _onCoreAddMem(
    Pointer<Void> data,
    int id,
    int type,
    int fd,
    int flags,
  ) {}

  void _onCoreRemoveMem(Pointer<Void> data, int id) {}

  void _onCoreBoundProps(
    Pointer<Void> data,
    int id,
    int globalId,
    Pointer<SpaDict> props,
  ) {}

  int _onMetadataProperty(
    Pointer<Void> data,
    int subject,
    Pointer<Utf8> keyPointer,
    Pointer<Utf8> typePointer,
    Pointer<Utf8> valuePointer,
  ) {
    try {
      final key = keyPointer == nullptr ? '' : keyPointer.toDartString();
      if (key != 'default.audio.sink' && key != 'default.audio.source') {
        return 0;
      }
      String? name;
      if (valuePointer != nullptr) {
        final value = valuePointer.toDartString();
        if (value.isNotEmpty) {
          final decoded = jsonDecode(value);
          if (decoded is Map && decoded['name'] is String) {
            name = decoded['name'] as String;
          }
        }
      }
      if (key == 'default.audio.sink') {
        _defaultSinkName = name;
      } else {
        _defaultSourceName = name;
      }
      _markDirty();
    } catch (error) {
      _sendError('Metadata error: $error');
    }
    return 0;
  }

  bool _hasPropsParam(PwNodeInfo info) {
    if (info.params == nullptr || info.nParams == 0) return false;
    for (var index = 0; index < info.nParams; index++) {
      final param = (info.params + index).ref;
      if (param.id == spaParamProps && (param.flags & spaParamInfoRead) != 0) {
        return true;
      }
    }
    return false;
  }

  Map<String, String> _readDict(Pointer<SpaDict> pointer) {
    if (pointer == nullptr) return const {};
    final dict = pointer.ref;
    if (dict.items == nullptr || dict.nItems <= 0) return const {};
    final result = <String, String>{};
    for (var index = 0; index < dict.nItems; index++) {
      final item = (dict.items + index).ref;
      if (item.key == nullptr) continue;
      final key = item.key.toDartString();
      final value = item.value == nullptr ? '' : item.value.toDartString();
      result[key] = value;
    }
    return result;
  }

  String _nodeStateName(int state) {
    return switch (state) {
      -1 => 'error',
      0 => 'creating',
      1 => 'suspended',
      2 => 'idle',
      3 => 'running',
      _ => '$state',
    };
  }
}

double _volumeToGain(double volume) =>
    volume <= 0.0 ? 0.0 : volume * volume * volume;

double _gainToVolume(double gain) =>
    gain <= 0.0 ? 0.0 : math.pow(gain, 1.0 / 3.0).toDouble();

int _asInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) {
    final parsed = int.tryParse(value);
    if (parsed != null) return parsed;
  }
  throw const PipewireCommandException('Expected an integer');
}

double _asDouble(Object? value) {
  if (value is num) return value.toDouble();
  if (value is String) {
    final parsed = double.tryParse(value);
    if (parsed != null) return parsed;
  }
  throw const PipewireCommandException('Expected a number');
}
