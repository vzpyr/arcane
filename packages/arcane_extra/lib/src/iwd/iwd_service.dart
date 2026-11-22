import 'dart:async';

import 'package:dbus/dbus.dart';

import '../core/arcane_bus.dart';
import '../core/dbus_values.dart';

class IwdAdapter {
  IwdAdapter._({
    required ArcaneBus bus,
    required this.path,
    required this.name,
    required this.powered,
    required this.supportedModes,
    required this.model,
    required this.vendor,
  }) : _bus = bus;

  static const interfaceName = 'net.connman.iwd.Adapter';

  final ArcaneBus _bus;
  final String path;
  final String name;
  final bool powered;
  final List<String> supportedModes;
  final String model;
  final String vendor;

  String get objectPath => path;

  late final DBusRemoteObject rawObject = DBusRemoteObject(
    _bus.system,
    name: IwdService.busName,
    path: DBusObjectPath(path),
  );

  Future<void> setPowered(bool value) => rawObject.setProperty(
        interfaceName,
        'Powered',
        DBusBoolean(value),
      );

  Future<void> setProperty(String name, DBusValue value) =>
      rawObject.setProperty(interfaceName, name, value);
}

class IwdDevice {
  IwdDevice._({
    required ArcaneBus bus,
    required this.path,
    required this.name,
    required this.address,
    required this.powered,
    required this.adapter,
    required this.mode,
  }) : _bus = bus;

  static const interfaceName = 'net.connman.iwd.Device';

  final ArcaneBus _bus;
  final String path;
  final String name;
  final String address;
  final bool powered;
  final String adapter;
  final String mode;

  String get objectPath => path;

  late final DBusRemoteObject rawObject = DBusRemoteObject(
    _bus.system,
    name: IwdService.busName,
    path: DBusObjectPath(path),
  );

  Future<void> setPowered(bool value) => rawObject.setProperty(
        interfaceName,
        'Powered',
        DBusBoolean(value),
      );

  Future<void> setMode(String value) => rawObject.setProperty(
        interfaceName,
        'Mode',
        DBusString(value),
      );

  Future<void> setProperty(String name, DBusValue value) =>
      rawObject.setProperty(interfaceName, name, value);
}

class IwdNetwork {
  IwdNetwork._({
    required ArcaneBus bus,
    required this.path,
    required this.name,
    required this.connected,
    required this.device,
    required this.type,
    required this.knownNetwork,
    required this.extendedServiceSet,
  }) : _bus = bus;

  static const interfaceName = 'net.connman.iwd.Network';

  final ArcaneBus _bus;
  final String path;
  final String name;
  final bool connected;
  final String device;
  final String type;
  final String? knownNetwork;
  final List<String> extendedServiceSet;

  String get objectPath => path;

  bool get isSecured => type != 'open';

  late final DBusRemoteObject rawObject = DBusRemoteObject(
    _bus.system,
    name: IwdService.busName,
    path: DBusObjectPath(path),
  );

  late final Stream<DBusPropertiesChangedSignal> _properties =
      rawObject.propertiesChanged;

  Stream<bool> get onConnectedChanged => _properties
      .where(
        (signal) =>
            signal.propertiesInterface == interfaceName &&
            signal.changedProperties.containsKey('Connected'),
      )
      .map(
        (signal) => boolValue(signal.changedProperties['Connected']) ?? false,
      );

  Future<void> connect() =>
      rawObject.callMethod(interfaceName, 'Connect', const []);

  Future<void> setProperty(String name, DBusValue value) =>
      rawObject.setProperty(interfaceName, name, value);
}

class IwdKnownNetwork {
  IwdKnownNetwork._({
    required ArcaneBus bus,
    required this.path,
    required this.name,
    required this.type,
    required this.hidden,
    required this.lastConnectedTime,
    required this.autoConnect,
  }) : _bus = bus;

  static const interfaceName = 'net.connman.iwd.KnownNetwork';

  final ArcaneBus _bus;
  final String path;
  final String name;
  final String type;
  final bool hidden;
  final String? lastConnectedTime;
  final bool autoConnect;

  String get objectPath => path;

  late final DBusRemoteObject rawObject = DBusRemoteObject(
    _bus.system,
    name: IwdService.busName,
    path: DBusObjectPath(path),
  );

  Future<void> forget() =>
      rawObject.callMethod(interfaceName, 'Forget', const []);

  Future<void> setAutoConnect(bool value) => rawObject.setProperty(
        interfaceName,
        'AutoConnect',
        DBusBoolean(value),
      );

  Future<void> setProperty(String name, DBusValue value) =>
      rawObject.setProperty(interfaceName, name, value);
}

class IwdNetworkEntry {
  final IwdNetwork network;
  final int signalStrength;

  const IwdNetworkEntry({
    required this.network,
    required this.signalStrength,
  });

  String get name => network.name;

  String get path => network.path;

  double get signalPercent => (100 + signalStrength / 100).clamp(0, 100) / 100;
}

class IwdStation {
  IwdStation._({
    required ArcaneBus bus,
    required this.path,
    required this.state,
    required this.scanning,
    required this.connectedNetwork,
    required this.connectedAccessPoint,
    required this.networks,
  }) : _bus = bus;

  static const interfaceName = 'net.connman.iwd.Station';

  final ArcaneBus _bus;
  final String path;
  final String state;
  final bool scanning;
  final String? connectedNetwork;
  final String? connectedAccessPoint;
  final List<IwdNetwork> networks;

  String get objectPath => path;

  bool get isConnected => state == 'connected';

  bool get isConnecting => state == 'connecting' || state == 'roaming';

  late final DBusRemoteObject rawObject = DBusRemoteObject(
    _bus.system,
    name: IwdService.busName,
    path: DBusObjectPath(path),
  );

  late final Stream<DBusPropertiesChangedSignal> _properties =
      rawObject.propertiesChanged;

  Stream<String> get onStateChanged => _properties
      .where(
        (signal) =>
            signal.propertiesInterface == interfaceName &&
            signal.changedProperties.containsKey('State'),
      )
      .map((signal) => stringValue(signal.changedProperties['State']) ?? '');

  Stream<bool> get onScanningChanged => _properties
      .where(
        (signal) =>
            signal.propertiesInterface == interfaceName &&
            signal.changedProperties.containsKey('Scanning'),
      )
      .map(
        (signal) => boolValue(signal.changedProperties['Scanning']) ?? false,
      );

  Stream<String?> get onConnectedNetworkChanged => _properties
      .where(
        (signal) =>
            signal.propertiesInterface == interfaceName &&
            signal.changedProperties.containsKey('ConnectedNetwork'),
      )
      .map(
        (signal) => objectPathValue(
          signal.changedProperties['ConnectedNetwork'],
        ),
      );

  Future<void> scan() => rawObject.callMethod(interfaceName, 'Scan', const []);

  Future<void> disconnect() =>
      rawObject.callMethod(interfaceName, 'Disconnect', const []);

  Future<List<IwdNetworkEntry>> orderedNetworks() async {
    final reply = await rawObject.callMethod(
      interfaceName,
      'GetOrderedNetworks',
      const [],
      replySignature: DBusSignature('a(on)'),
    );
    if (reply.returnValues.isEmpty) return const [];
    final value = reply.returnValues.first;
    if (value is! DBusArray) return const [];
    final byPath = {for (final network in networks) network.path: network};
    final entries = <IwdNetworkEntry>[];
    for (final child in value.children) {
      if (child is! DBusStruct || child.children.length < 2) continue;
      final path = objectPathValue(child.children[0]);
      final network = path == null ? null : byPath[path];
      if (network == null) continue;
      entries.add(
        IwdNetworkEntry(
          network: network,
          signalStrength: intValue(child.children[1]) ?? 0,
        ),
      );
    }
    return entries;
  }

  Future<void> connectHiddenNetwork(String ssid) => rawObject.callMethod(
        interfaceName,
        'ConnectHiddenNetwork',
        [DBusString(ssid)],
      );

  Future<void> registerSignalLevelAgent(
    String agentPath,
    List<int> levels,
  ) =>
      rawObject.callMethod(
        interfaceName,
        'RegisterSignalLevelAgent',
        [
          DBusObjectPath(agentPath),
          DBusArray(DBusSignature('n'), levels.map(DBusInt16.new)),
        ],
      );

  Future<void> unregisterSignalLevelAgent(String agentPath) =>
      rawObject.callMethod(
        interfaceName,
        'UnregisterSignalLevelAgent',
        [DBusObjectPath(agentPath)],
      );

  Future<void> setProperty(String name, DBusValue value) =>
      rawObject.setProperty(interfaceName, name, value);
}

class IwdCredentials {
  final String userName;
  final String password;

  const IwdCredentials({required this.userName, required this.password});
}

class IwdAgentHandler {
  IwdAgentHandler({
    this.requestPassphrase,
    this.requestPrivateKeyPassphrase,
    this.requestUserNameAndPassword,
    this.requestUserPassword,
    this.cancel,
    this.release,
  });

  final Future<String?> Function(String networkPath)? requestPassphrase;
  final Future<String?> Function(String networkPath)?
      requestPrivateKeyPassphrase;
  final Future<IwdCredentials?> Function(String networkPath)?
      requestUserNameAndPassword;
  final Future<String?> Function(String networkPath, String userName)?
      requestUserPassword;
  final void Function(String reason)? cancel;
  final void Function()? release;
}

class IwdAgent extends DBusObject {
  IwdAgent({
    String path = '/net/connman/iwd/agent',
    required this.handler,
  }) : super(DBusObjectPath(path));

  static const interfaceName = 'net.connman.iwd.Agent';

  final IwdAgentHandler handler;

  @override
  List<DBusIntrospectInterface> introspect() {
    return [
      DBusIntrospectInterface(
        interfaceName,
        methods: [
          DBusIntrospectMethod(
            'RequestPassphrase',
            args: [
              DBusIntrospectArgument(
                DBusSignature('o'),
                DBusArgumentDirection.in_,
                name: 'network',
              ),
              DBusIntrospectArgument(
                DBusSignature('s'),
                DBusArgumentDirection.out,
              ),
            ],
          ),
          DBusIntrospectMethod(
            'RequestPrivateKeyPassphrase',
            args: [
              DBusIntrospectArgument(
                DBusSignature('o'),
                DBusArgumentDirection.in_,
                name: 'network',
              ),
              DBusIntrospectArgument(
                DBusSignature('s'),
                DBusArgumentDirection.out,
              ),
            ],
          ),
          DBusIntrospectMethod(
            'RequestUserNameAndPassword',
            args: [
              DBusIntrospectArgument(
                DBusSignature('o'),
                DBusArgumentDirection.in_,
                name: 'network',
              ),
              DBusIntrospectArgument(
                DBusSignature('s'),
                DBusArgumentDirection.out,
                name: 'user_name',
              ),
              DBusIntrospectArgument(
                DBusSignature('s'),
                DBusArgumentDirection.out,
                name: 'password',
              ),
            ],
          ),
          DBusIntrospectMethod(
            'RequestUserPassword',
            args: [
              DBusIntrospectArgument(
                DBusSignature('o'),
                DBusArgumentDirection.in_,
                name: 'network',
              ),
              DBusIntrospectArgument(
                DBusSignature('s'),
                DBusArgumentDirection.in_,
                name: 'user_name',
              ),
              DBusIntrospectArgument(
                DBusSignature('s'),
                DBusArgumentDirection.out,
              ),
            ],
          ),
          DBusIntrospectMethod(
            'Cancel',
            args: [
              DBusIntrospectArgument(
                DBusSignature('s'),
                DBusArgumentDirection.in_,
                name: 'reason',
              ),
            ],
          ),
          DBusIntrospectMethod('Release'),
        ],
      ),
    ];
  }

  @override
  Future<DBusMethodResponse> handleMethodCall(DBusMethodCall methodCall) async {
    if (methodCall.interface != interfaceName) {
      return DBusMethodErrorResponse.unknownInterface();
    }
    switch (methodCall.name) {
      case 'RequestPassphrase':
      case 'RequestPrivateKeyPassphrase':
        final networkPath = methodCall.values.isEmpty
            ? null
            : objectPathValue(methodCall.values.first);
        final request = methodCall.name == 'RequestPassphrase'
            ? handler.requestPassphrase
            : handler.requestPrivateKeyPassphrase;
        if (networkPath == null || request == null) {
          return DBusMethodErrorResponse(
            'net.connman.iwd.Agent.Error.Canceled',
          );
        }
        final passphrase = await request(networkPath);
        if (passphrase == null) {
          return DBusMethodErrorResponse(
            'net.connman.iwd.Agent.Error.Canceled',
          );
        }
        return DBusMethodSuccessResponse([DBusString(passphrase)]);
      case 'RequestUserNameAndPassword':
        final networkPath = methodCall.values.isEmpty
            ? null
            : objectPathValue(methodCall.values.first);
        final request = handler.requestUserNameAndPassword;
        if (networkPath == null || request == null) {
          return DBusMethodErrorResponse(
            'net.connman.iwd.Agent.Error.Canceled',
          );
        }
        final credentials = await request(networkPath);
        if (credentials == null) {
          return DBusMethodErrorResponse(
            'net.connman.iwd.Agent.Error.Canceled',
          );
        }
        return DBusMethodSuccessResponse([
          DBusString(credentials.userName),
          DBusString(credentials.password),
        ]);
      case 'RequestUserPassword':
        final networkPath = methodCall.values.isEmpty
            ? null
            : objectPathValue(methodCall.values.first);
        final userName = methodCall.values.length > 1
            ? stringValue(methodCall.values[1]) ?? ''
            : '';
        final request = handler.requestUserPassword;
        if (networkPath == null || request == null) {
          return DBusMethodErrorResponse(
            'net.connman.iwd.Agent.Error.Canceled',
          );
        }
        final password = await request(networkPath, userName);
        if (password == null) {
          return DBusMethodErrorResponse(
            'net.connman.iwd.Agent.Error.Canceled',
          );
        }
        return DBusMethodSuccessResponse([DBusString(password)]);
      case 'Cancel':
        final reason = methodCall.values.isEmpty
            ? ''
            : stringValue(methodCall.values.first) ?? '';
        handler.cancel?.call(reason);
        return DBusMethodSuccessResponse();
      case 'Release':
        handler.release?.call();
        return DBusMethodSuccessResponse();
    }
    return DBusMethodErrorResponse.unknownMethod();
  }
}

class IwdService {
  IwdService({ArcaneBus? bus}) : _bus = bus ?? ArcaneBus();

  static const busName = 'net.connman.iwd';
  static const managerInterfaceName = 'net.connman.iwd.Manager';
  static const agentManagerInterfaceName = 'net.connman.iwd.AgentManager';
  static const _managerPath = '/net/connman/iwd';

  final ArcaneBus _bus;
  final StreamController<List<IwdAdapter>> _adaptersController =
      StreamController<List<IwdAdapter>>.broadcast();
  final StreamController<List<IwdDevice>> _devicesController =
      StreamController<List<IwdDevice>>.broadcast();
  final StreamController<List<IwdStation>> _stationsController =
      StreamController<List<IwdStation>>.broadcast();
  final StreamController<List<IwdNetwork>> _networksController =
      StreamController<List<IwdNetwork>>.broadcast();
  final StreamController<List<IwdKnownNetwork>> _knownNetworksController =
      StreamController<List<IwdKnownNetwork>>.broadcast();
  final StreamController<IwdService> _changedController =
      StreamController<IwdService>.broadcast();

  late final DBusRemoteObjectManager _objects = DBusRemoteObjectManager(
    _bus.system,
    name: busName,
    path: DBusObjectPath.unchecked('/'),
  );

  late final DBusRemoteObject _manager = DBusRemoteObject(
    _bus.system,
    name: busName,
    path: DBusObjectPath.unchecked(_managerPath),
  );

  StreamSubscription<DBusSignal>? _subscription;
  List<IwdAdapter> _adapters = const [];
  List<IwdDevice> _devices = const [];
  List<IwdStation> _stations = const [];
  List<IwdNetwork> _networks = const [];
  List<IwdKnownNetwork> _knownNetworks = const [];
  bool _started = false;
  bool _refreshing = false;
  bool _refreshQueued = false;
  IwdAgent? _agent;

  List<IwdAdapter> get adapters => _adapters;

  List<IwdDevice> get devices => _devices;

  List<IwdStation> get stations => _stations;

  List<IwdNetwork> get networks => _networks;

  List<IwdKnownNetwork> get knownNetworks => _knownNetworks;

  String get objectPath => _objects.path.value;

  DBusRemoteObject get rawObject => _objects;

  Stream<List<IwdAdapter>> get onAdaptersChanged => _adaptersController.stream;

  Stream<List<IwdDevice>> get onDevicesChanged => _devicesController.stream;

  Stream<List<IwdStation>> get onStationsChanged => _stationsController.stream;

  Stream<List<IwdNetwork>> get onNetworksChanged => _networksController.stream;

  Stream<List<IwdKnownNetwork>> get onKnownNetworksChanged =>
      _knownNetworksController.stream;

  Stream<IwdService> get onChanged => _changedController.stream;

  Future<bool> get isAvailable => _bus.hasSystemName(busName);

  Future<void> start() async {
    if (_started) return;
    _started = true;
    _subscription = _objects.signals.listen(
      (signal) {
        if (signal is DBusObjectManagerInterfacesAddedSignal ||
            signal is DBusObjectManagerInterfacesRemovedSignal ||
            signal is DBusPropertiesChangedSignal) {
          unawaited(_scheduleRefresh());
        }
      },
      onError: (Object error) {},
    );
    await refresh();
  }

  Future<void> refresh() async {
    if (_refreshing) {
      _refreshQueued = true;
      return;
    }
    _refreshing = true;
    try {
      do {
        _refreshQueued = false;
        await _load();
      } while (_refreshQueued);
    } finally {
      _refreshing = false;
    }
  }

  Future<void> _load() async {
    try {
      final objects = await _objects.getManagedObjects();
      final adapters = <IwdAdapter>[];
      final devices = <IwdDevice>[];
      final networks = <IwdNetwork>[];
      final knownNetworks = <IwdKnownNetwork>[];
      final networksByDevice = <String, List<IwdNetwork>>{};
      for (final entry in objects.entries) {
        final path = entry.key.value;
        final interfaces = entry.value;
        final adapter = interfaces[IwdAdapter.interfaceName];
        if (adapter != null) {
          final values = nativeMap(adapter);
          adapters.add(
            IwdAdapter._(
              bus: _bus,
              path: path,
              name: nativeString(values['Name']) ?? '',
              powered: nativeBool(values['Powered']) ?? false,
              supportedModes: nativeStringList(values['SupportedModes']),
              model: nativeString(values['Model']) ?? '',
              vendor: nativeString(values['Vendor']) ?? '',
            ),
          );
        }
        final device = interfaces[IwdDevice.interfaceName];
        if (device != null) {
          final values = nativeMap(device);
          devices.add(
            IwdDevice._(
              bus: _bus,
              path: path,
              name: nativeString(values['Name']) ?? '',
              address: nativeString(values['Address']) ?? '',
              powered: nativeBool(values['Powered']) ?? false,
              adapter: nativeString(values['Adapter']) ?? '',
              mode: nativeString(values['Mode']) ?? '',
            ),
          );
        }
        final network = interfaces[IwdNetwork.interfaceName];
        if (network != null) {
          final values = nativeMap(network);
          final parsed = IwdNetwork._(
            bus: _bus,
            path: path,
            name: nativeString(values['Name']) ?? '',
            connected: nativeBool(values['Connected']) ?? false,
            device: nativeString(values['Device']) ?? '',
            type: nativeString(values['Type']) ?? '',
            knownNetwork: nativeString(values['KnownNetwork']),
            extendedServiceSet: nativeStringList(values['ExtendedServiceSet']),
          );
          networks.add(parsed);
          networksByDevice.putIfAbsent(parsed.device, () => []).add(parsed);
        }
        final knownNetwork = interfaces[IwdKnownNetwork.interfaceName];
        if (knownNetwork != null) {
          final values = nativeMap(knownNetwork);
          knownNetworks.add(
            IwdKnownNetwork._(
              bus: _bus,
              path: path,
              name: nativeString(values['Name']) ?? '',
              type: nativeString(values['Type']) ?? '',
              hidden: nativeBool(values['Hidden']) ?? false,
              lastConnectedTime: nativeString(values['LastConnectedTime']),
              autoConnect: nativeBool(values['AutoConnect']) ?? false,
            ),
          );
        }
      }
      final stations = <IwdStation>[];
      for (final entry in objects.entries) {
        final path = entry.key.value;
        final station = entry.value[IwdStation.interfaceName];
        if (station == null) continue;
        final values = nativeMap(station);
        stations.add(
          IwdStation._(
            bus: _bus,
            path: path,
            state: nativeString(values['State']) ?? 'disconnected',
            scanning: nativeBool(values['Scanning']) ?? false,
            connectedNetwork: nativeString(values['ConnectedNetwork']),
            connectedAccessPoint: nativeString(values['ConnectedAccessPoint']),
            networks: List.unmodifiable(networksByDevice[path] ?? const []),
          ),
        );
      }
      adapters.sort((a, b) => a.path.compareTo(b.path));
      devices.sort((a, b) => a.path.compareTo(b.path));
      stations.sort((a, b) => a.path.compareTo(b.path));
      networks.sort((a, b) => a.path.compareTo(b.path));
      knownNetworks.sort((a, b) => a.path.compareTo(b.path));
      _adapters = List.unmodifiable(adapters);
      _devices = List.unmodifiable(devices);
      _stations = List.unmodifiable(stations);
      _networks = List.unmodifiable(networks);
      _knownNetworks = List.unmodifiable(knownNetworks);
      _emit();
    } on Exception {
      _adapters = const [];
      _devices = const [];
      _stations = const [];
      _networks = const [];
      _knownNetworks = const [];
      _emit();
    }
  }

  Future<void> scan() async {
    for (final station in _stations) {
      try {
        await station.scan();
      } on DBusMethodResponseException {}
    }
  }

  Future<void> disconnect() async {
    for (final station in _stations) {
      try {
        await station.disconnect();
      } on DBusMethodResponseException {}
    }
  }

  Future<void> connect(String ssid) async {
    final network = _networks.firstWhere(
      (item) => item.name == ssid,
      orElse: () => throw IwdException('Network "$ssid" was not found'),
    );
    await network.connect();
  }

  Future<void> forget(String ssid) async {
    final network = _knownNetworks.firstWhere(
      (item) => item.name == ssid,
      orElse: () => throw IwdException('Known network "$ssid" was not found'),
    );
    await network.forget();
  }

  IwdNetwork? networkForSsid(String ssid) {
    for (final network in _networks) {
      if (network.name == ssid) return network;
    }
    return null;
  }

  Future<void> registerAgent(IwdAgent agent) async {
    await _bus.system.registerObject(agent);
    await _manager.callMethod(
      agentManagerInterfaceName,
      'RegisterAgent',
      [DBusObjectPath(agent.path.value)],
    );
    _agent = agent;
  }

  Future<void> unregisterAgent([IwdAgent? agent]) async {
    final target = agent ?? _agent;
    if (target == null) return;
    try {
      await _manager.callMethod(
        agentManagerInterfaceName,
        'UnregisterAgent',
        [DBusObjectPath(target.path.value)],
      );
    } on DBusMethodResponseException {}
    await _bus.system.unregisterObject(target);
    if (identical(target, _agent)) _agent = null;
  }

  void _emit() {
    if (!_adaptersController.isClosed) _adaptersController.add(_adapters);
    if (!_devicesController.isClosed) _devicesController.add(_devices);
    if (!_stationsController.isClosed) _stationsController.add(_stations);
    if (!_networksController.isClosed) _networksController.add(_networks);
    if (!_knownNetworksController.isClosed) {
      _knownNetworksController.add(_knownNetworks);
    }
    if (!_changedController.isClosed) _changedController.add(this);
  }

  Future<void> _scheduleRefresh() async {
    if (!_started) return;
    await refresh();
  }

  Future<void> stop() async {
    if (!_started) return;
    _started = false;
    await _subscription?.cancel();
    _subscription = null;
  }

  Future<void> dispose() async {
    await stop();
    final agent = _agent;
    if (agent != null) await unregisterAgent(agent);
    await _adaptersController.close();
    await _devicesController.close();
    await _stationsController.close();
    await _networksController.close();
    await _knownNetworksController.close();
    await _changedController.close();
  }
}

class IwdException implements Exception {
  final String message;

  const IwdException(this.message);

  @override
  String toString() => 'IwdException: $message';
}
