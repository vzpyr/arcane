import 'dart:async';

import 'package:dbus/dbus.dart';

import '../core/arcane_bus.dart';
import '../core/dbus_values.dart';

class AtspiAccessibleRef {
  final String busName;
  final String path;

  const AtspiAccessibleRef({required this.busName, required this.path});

  @override
  String toString() => '$busName:$path';

  factory AtspiAccessibleRef.fromValue(DBusValue value) {
    if (value is DBusStruct && value.children.length >= 2) {
      return AtspiAccessibleRef(
        busName: stringValue(value.children[0]) ?? '',
        path: objectPathValue(value.children[1]) ?? '',
      );
    }
    return const AtspiAccessibleRef(busName: '', path: '');
  }
}

class AtspiRelation {
  final int type;
  final List<AtspiAccessibleRef> targets;

  const AtspiRelation({required this.type, required this.targets});
}

class AtspiEvent {
  final String interfaceName;
  final String signalName;
  final String kind;
  final int detail1;
  final int detail2;
  final Object? data;
  final Map<String, Object?> properties;
  final String? sender;
  final String path;

  const AtspiEvent({
    required this.interfaceName,
    required this.signalName,
    required this.kind,
    required this.detail1,
    required this.detail2,
    required this.data,
    required this.properties,
    required this.sender,
    required this.path,
  });

  String get eventType => '$interfaceName:$signalName:$kind';
}

class AtspiAccessible {
  AtspiAccessible({
    required this.client,
    required this.busName,
    required this.path,
  });

  static const interfaceName = 'org.a11y.atspi.Accessible';

  final DBusClient client;
  final String busName;
  final String path;

  String get objectPath => path;

  late final DBusRemoteObject rawObject = DBusRemoteObject(
    client,
    name: busName,
    path: DBusObjectPath(path),
  );

  late final Stream<DBusPropertiesChangedSignal> _properties =
      rawObject.propertiesChanged;

  Stream<DBusPropertiesChangedSignal> get onPropertiesChanged => _properties
      .where((signal) => signal.propertiesInterface == interfaceName);

  Future<String> getRoleName() async {
    final reply = await rawObject.callMethod(
      interfaceName,
      'GetRoleName',
      const [],
      replySignature: DBusSignature('s'),
    );
    return reply.returnValues.isEmpty
        ? ''
        : stringValue(reply.returnValues.first) ?? '';
  }

  Future<String> getLocalizedRoleName() async {
    final reply = await rawObject.callMethod(
      interfaceName,
      'GetLocalizedRoleName',
      const [],
      replySignature: DBusSignature('s'),
    );
    return reply.returnValues.isEmpty
        ? ''
        : stringValue(reply.returnValues.first) ?? '';
  }

  Future<int> getRole() async {
    final reply = await rawObject.callMethod(
      interfaceName,
      'GetRole',
      const [],
      replySignature: DBusSignature('u'),
    );
    return reply.returnValues.isEmpty
        ? 0
        : intValue(reply.returnValues.first) ?? 0;
  }

  Future<int> getIndexInParent() async {
    final reply = await rawObject.callMethod(
      interfaceName,
      'GetIndexInParent',
      const [],
      replySignature: DBusSignature('i'),
    );
    return reply.returnValues.isEmpty
        ? -1
        : intValue(reply.returnValues.first) ?? -1;
  }

  Future<List<AtspiAccessibleRef>> getChildren() async {
    final reply = await rawObject.callMethod(
      interfaceName,
      'GetChildren',
      const [],
      replySignature: DBusSignature('a(so)'),
    );
    final value = reply.returnValues.isEmpty ? null : reply.returnValues.first;
    if (value is! DBusArray) return const [];
    return value.children
        .map(AtspiAccessibleRef.fromValue)
        .where((ref) => ref.path.isNotEmpty)
        .toList();
  }

  Future<AtspiAccessibleRef?> getChildAtIndex(int index) async {
    final reply = await rawObject.callMethod(
      interfaceName,
      'GetChildAtIndex',
      [DBusInt32(index)],
      replySignature: DBusSignature('(so)'),
    );
    if (reply.returnValues.isEmpty) return null;
    final ref = AtspiAccessibleRef.fromValue(reply.returnValues.first);
    return ref.path.isEmpty ? null : ref;
  }

  Future<AtspiAccessibleRef?> getApplication() async {
    final reply = await rawObject.callMethod(
      interfaceName,
      'GetApplication',
      const [],
      replySignature: DBusSignature('(so)'),
    );
    if (reply.returnValues.isEmpty) return null;
    final ref = AtspiAccessibleRef.fromValue(reply.returnValues.first);
    return ref.path.isEmpty ? null : ref;
  }

  Future<List<String>> getInterfaces() async {
    final reply = await rawObject.callMethod(
      interfaceName,
      'GetInterfaces',
      const [],
      replySignature: DBusSignature('as'),
    );
    return reply.returnValues.isEmpty
        ? const []
        : stringListValue(reply.returnValues.first);
  }

  Future<List<int>> getState() async {
    final reply = await rawObject.callMethod(
      interfaceName,
      'GetState',
      const [],
      replySignature: DBusSignature('au'),
    );
    final value = reply.returnValues.isEmpty ? null : reply.returnValues.first;
    if (value is! DBusArray) return const [];
    return value.children.map(intValue).whereType<int>().toList();
  }

  Future<Map<String, String>> getAttributes() async {
    final reply = await rawObject.callMethod(
      interfaceName,
      'GetAttributes',
      const [],
      replySignature: DBusSignature('a{ss}'),
    );
    final value = reply.returnValues.isEmpty ? null : reply.returnValues.first;
    final native = nativeStringMap(nativeValue(value));
    return native.map((key, child) => MapEntry(key, '$child'));
  }

  Future<List<AtspiRelation>> getRelationSet() async {
    final reply = await rawObject.callMethod(
      interfaceName,
      'GetRelationSet',
      const [],
      replySignature: DBusSignature('a(ua(so))'),
    );
    final value = reply.returnValues.isEmpty ? null : reply.returnValues.first;
    if (value is! DBusArray) return const [];
    final relations = <AtspiRelation>[];
    for (final child in value.children) {
      if (child is! DBusStruct || child.children.length < 2) continue;
      final type = intValue(child.children[0]) ?? 0;
      final targets = <AtspiAccessibleRef>[];
      final rawTargets = child.children[1];
      if (rawTargets is DBusArray) {
        for (final target in rawTargets.children) {
          final ref = AtspiAccessibleRef.fromValue(target);
          if (ref.path.isNotEmpty) targets.add(ref);
        }
      }
      relations.add(AtspiRelation(type: type, targets: targets));
    }
    return relations;
  }

  Future<String?> getProperty(String name) async {
    final value = await rawObject.getProperty(interfaceName, name);
    return stringValue(value);
  }

  Future<String> getName() async => await getProperty('Name') ?? '';

  Future<String> getDescription() async =>
      await getProperty('Description') ?? '';

  Future<String> getLocale() async => await getProperty('Locale') ?? '';

  Future<String> getAccessibleId() async =>
      await getProperty('AccessibleId') ?? '';

  Future<String> getHelpText() async => await getProperty('HelpText') ?? '';

  Future<int> getChildCount() async {
    final value = await rawObject.getProperty(interfaceName, 'ChildCount');
    return intValue(value) ?? 0;
  }

  Future<AtspiAccessibleRef?> getParent() async {
    final value = await rawObject.getProperty(interfaceName, 'Parent');
    final ref = AtspiAccessibleRef.fromValue(value);
    return ref.path.isEmpty ? null : ref;
  }

  AtspiAccessible resolve(AtspiAccessibleRef ref) {
    return AtspiAccessible(
      client: client,
      busName: ref.busName.isEmpty ? busName : ref.busName,
      path: ref.path,
    );
  }

  Future<List<AtspiAccessible>> children() async {
    final refs = await getChildren();
    return refs.map(resolve).toList();
  }

  Future<AtspiAccessible?> childAt(int index) async {
    final ref = await getChildAtIndex(index);
    return ref == null ? null : resolve(ref);
  }
}

class AtspiEventListener {
  final String bus;
  final String event;

  const AtspiEventListener({required this.bus, required this.event});
}

class AtspiRegistry {
  AtspiRegistry({required this.client});

  static const busName = 'org.a11y.atspi.Registry';
  static const interfaceName = 'org.a11y.atspi.Registry';
  static const path = '/org/a11y/atspi/registry';
  static const _eventInterfaces = [
    'org.a11y.atspi.Event.Object',
    'org.a11y.atspi.Event.Window',
    'org.a11y.atspi.Event.Focus',
    'org.a11y.atspi.Event.Keyboard',
    'org.a11y.atspi.Event.Mouse',
    'org.a11y.atspi.Event.Document',
    'org.a11y.atspi.Event.Terminal',
  ];

  final DBusClient client;
  final StreamController<AtspiEvent> _eventsController =
      StreamController<AtspiEvent>.broadcast();
  final List<StreamSubscription<DBusSignal>> _subscriptions = [];
  bool _started = false;

  String get objectPath => path;

  late final DBusRemoteObject rawObject = DBusRemoteObject(
    client,
    name: busName,
    path: DBusObjectPath(path),
  );

  Stream<AtspiEvent> get onEvent => _eventsController.stream;

  Future<void> start() async {
    if (_started) return;
    _started = true;
    for (final interface in _eventInterfaces) {
      _subscriptions.add(
        DBusSignalStream(client, interface: interface).listen(
          _handleEvent,
          onError: (Object error) {},
        ),
      );
    }
  }

  void _handleEvent(DBusSignal signal) {
    if (signal.values.length < 4) return;
    final properties = signal.values.length > 4
        ? nativeMap(variantDictValue(signal.values[4]))
        : const <String, Object?>{};
    final event = AtspiEvent(
      interfaceName: signal.interface,
      signalName: signal.name,
      kind: stringValue(signal.values[0]) ?? '',
      detail1: intValue(signal.values[1]) ?? 0,
      detail2: intValue(signal.values[2]) ?? 0,
      data: nativeValue(signal.values[3]),
      properties: properties,
      sender: signal.sender,
      path: signal.path.value,
    );
    if (!_eventsController.isClosed) _eventsController.add(event);
  }

  Future<void> registerEvent(
    String event, {
    List<String> properties = const [],
    String appBusName = '',
  }) =>
      rawObject.callMethod(
        interfaceName,
        'RegisterEvent',
        [
          DBusString(event),
          DBusArray.string(properties),
          DBusString(appBusName),
        ],
      );

  Future<void> deregisterEvent(
    String event, {
    String appBusName = '',
  }) =>
      rawObject.callMethod(
        interfaceName,
        'DeregisterEvent',
        [DBusString(event), DBusString(appBusName)],
      );

  Future<List<AtspiEventListener>> getRegisteredEvents() async {
    final reply = await rawObject.callMethod(
      interfaceName,
      'GetRegisteredEvents',
      const [],
      replySignature: DBusSignature('a(ss)'),
    );
    final value = reply.returnValues.isEmpty ? null : reply.returnValues.first;
    if (value is! DBusArray) return const [];
    final events = <AtspiEventListener>[];
    for (final child in value.children) {
      if (child is! DBusStruct || child.children.length < 2) continue;
      events.add(
        AtspiEventListener(
          bus: stringValue(child.children[0]) ?? '',
          event: stringValue(child.children[1]) ?? '',
        ),
      );
    }
    return events;
  }

  Future<int> getVersion() async {
    final value = await rawObject.getProperty(interfaceName, 'version');
    return intValue(value) ?? 0;
  }

  Future<void> stop() async {
    if (!_started) return;
    _started = false;
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
  }

  Future<void> dispose() async {
    await stop();
    await _eventsController.close();
  }
}

class AtspiService {
  AtspiService({ArcaneBus? bus}) : _bus = bus ?? ArcaneBus();

  static const busName = 'org.a11y.Bus';
  static const interfaceName = 'org.a11y.Bus';
  static const _busPath = DBusObjectPath.unchecked('/org/a11y/bus');
  static const _rootPath = '/org/a11y/atspi/accessible/root';

  final ArcaneBus _bus;

  DBusClient? _client;
  AtspiRegistry? _registry;
  AtspiAccessible? _root;
  String? _address;
  bool _started = false;
  bool _available = false;

  String? get address => _address;

  AtspiRegistry? get registry => _registry;

  AtspiAccessible? get root => _root;

  String? get objectPath => _registry?.objectPath;

  DBusRemoteObject? get rawObject => _registry?.rawObject;

  Stream<AtspiEvent> get onEvent =>
      _registry?.onEvent ?? const Stream<AtspiEvent>.empty();

  Future<bool> get isAvailable async {
    if (_started) return _available;
    return _bus.hasSessionName(busName);
  }

  Future<void> start() async {
    if (_started) return;
    _started = true;
    try {
      final reply = await _bus.session.callMethod(
        destination: busName,
        path: _busPath,
        interface: interfaceName,
        name: 'GetAddress',
        replySignature: DBusSignature('s'),
      );
      final address = reply.returnValues.isEmpty
          ? ''
          : stringValue(reply.returnValues.first) ?? '';
      if (address.isEmpty) return;
      _address = address;
      final client = DBusClient(DBusAddress(address));
      await client.nameHasOwner(AtspiRegistry.busName);
      _client = client;
      final registry = AtspiRegistry(client: client);
      await registry.start();
      _registry = registry;
      _root = AtspiAccessible(
        client: client,
        busName: AtspiRegistry.busName,
        path: _rootPath,
      );
      _available = true;
    } on Exception {
      _available = false;
      _address = null;
      _registry = null;
      _root = null;
      await _client?.close();
      _client = null;
    }
  }

  Future<void> registerEvent(
    String event, {
    List<String> properties = const [],
    String appBusName = '',
  }) async {
    final registry = _registry;
    if (registry == null) throw const AtspiException('AT-SPI is not started');
    await registry.registerEvent(
      event,
      properties: properties,
      appBusName: appBusName,
    );
  }

  Future<void> deregisterEvent(
    String event, {
    String appBusName = '',
  }) async {
    final registry = _registry;
    if (registry == null) throw const AtspiException('AT-SPI is not started');
    await registry.deregisterEvent(event, appBusName: appBusName);
  }

  AtspiAccessible accessible(String busName, String path) {
    final client = _client;
    if (client == null) throw const AtspiException('AT-SPI is not started');
    return AtspiAccessible(client: client, busName: busName, path: path);
  }

  Future<void> stop() async {
    if (!_started) return;
    _started = false;
    _available = false;
    final registry = _registry;
    _registry = null;
    _root = null;
    if (registry != null) await registry.dispose();
    await _client?.close();
    _client = null;
  }

  Future<void> dispose() => stop();
}

class AtspiException implements Exception {
  final String message;

  const AtspiException(this.message);

  @override
  String toString() => 'AtspiException: $message';
}
