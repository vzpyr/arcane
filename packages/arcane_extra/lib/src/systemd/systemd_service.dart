import 'dart:async';

import 'package:dbus/dbus.dart';

import '../core/arcane_bus.dart';
import '../core/dbus_values.dart';

enum SystemdScope { system, session }

class SystemdUnit {
  final String name;
  final String description;
  final String loadState;
  final String activeState;
  final String subState;
  final String following;
  final String path;
  final int jobId;
  final String jobType;
  final String jobPath;

  const SystemdUnit({
    required this.name,
    required this.description,
    required this.loadState,
    required this.activeState,
    required this.subState,
    required this.following,
    required this.path,
    required this.jobId,
    required this.jobType,
    required this.jobPath,
  });

  String get objectPath => path;

  bool get isActive => activeState == 'active';

  bool get isFailed => activeState == 'failed';

  bool get isInactive => activeState == 'inactive';

  bool get hasJob => jobId > 0;

  factory SystemdUnit._fromStruct(DBusStruct value) {
    final children = value.children;
    String text(int index) =>
        children.length > index ? stringValue(children[index]) ?? '' : '';
    return SystemdUnit(
      name: text(0),
      description: text(1),
      loadState: text(2),
      activeState: text(3),
      subState: text(4),
      following: text(5),
      path: children.length > 6 ? objectPathValue(children[6]) ?? '' : '',
      jobId: children.length > 7 ? intValue(children[7]) ?? 0 : 0,
      jobType: text(8),
      jobPath: children.length > 9 ? objectPathValue(children[9]) ?? '' : '',
    );
  }
}

class SystemdUnitFileChange {
  final String type;
  final String file;
  final String destination;

  const SystemdUnitFileChange({
    required this.type,
    required this.file,
    required this.destination,
  });

  factory SystemdUnitFileChange._fromStruct(DBusStruct value) {
    final children = value.children;
    String text(int index) =>
        children.length > index ? stringValue(children[index]) ?? '' : '';
    return SystemdUnitFileChange(
      type: text(0),
      file: text(1),
      destination: text(2),
    );
  }
}

class SystemdSnapshot {
  final List<SystemdUnit> units;
  final String systemState;
  final int failedUnits;
  final String version;
  final String architecture;

  const SystemdSnapshot({
    required this.units,
    required this.systemState,
    required this.failedUnits,
    required this.version,
    required this.architecture,
  });

  const SystemdSnapshot.empty()
      : units = const [],
        systemState = '',
        failedUnits = 0,
        version = '',
        architecture = '';
}

class SystemdService {
  SystemdService({
    ArcaneBus? bus,
    this.scope = SystemdScope.system,
  }) : _bus = bus ?? ArcaneBus();

  static const busName = 'org.freedesktop.systemd1';
  static const managerInterfaceName = 'org.freedesktop.systemd1.Manager';
  static const unitInterfaceName = 'org.freedesktop.systemd1.Unit';
  static const _objectPath =
      DBusObjectPath.unchecked('/org/freedesktop/systemd1');

  final ArcaneBus _bus;
  final SystemdScope scope;
  final StreamController<SystemdSnapshot> _snapshotController =
      StreamController<SystemdSnapshot>.broadcast();
  final StreamController<SystemdUnit> _unitNewController =
      StreamController<SystemdUnit>.broadcast();
  final StreamController<SystemdUnit> _unitRemovedController =
      StreamController<SystemdUnit>.broadcast();

  late final DBusRemoteObject _manager = DBusRemoteObject(
    _client,
    name: busName,
    path: _objectPath,
  );

  String get objectPath => _objectPath.value;

  DBusRemoteObject get rawObject => _manager;

  StreamSubscription<DBusSignal>? _subscription;
  Timer? _refreshTimer;
  SystemdSnapshot _snapshot = const SystemdSnapshot.empty();
  bool _started = false;

  DBusClient get _client =>
      scope == SystemdScope.system ? _bus.system : _bus.session;

  SystemdSnapshot get snapshot => _snapshot;

  List<SystemdUnit> get units => _snapshot.units;

  List<SystemdUnit> get failedUnits =>
      _snapshot.units.where((unit) => unit.isFailed).toList();

  int get failedUnitCount => _snapshot.failedUnits;

  String get systemState => _snapshot.systemState;

  Stream<SystemdSnapshot> get onChanged => _snapshotController.stream;

  Stream<SystemdUnit> get onUnitNew => _unitNewController.stream;

  Stream<SystemdUnit> get onUnitRemoved => _unitRemovedController.stream;

  Future<bool> get isAvailable => scope == SystemdScope.system
      ? _bus.hasSystemName(busName)
      : _bus.hasSessionName(busName);

  Future<void> start() async {
    if (_started) return;
    _started = true;
    try {
      await _manager.callMethod(managerInterfaceName, 'Subscribe', const []);
    } on DBusMethodResponseException {
      return;
    }
    _subscription = DBusSignalStream(
      _client,
      sender: busName,
      path: _objectPath,
      interface: managerInterfaceName,
    ).listen(_handleSignal, onError: (Object error) {});
    await refresh();
  }

  Future<void> refresh() async {
    try {
      final properties = await _manager.getAllProperties(managerInterfaceName);
      final units = await listUnits();
      _snapshot = SystemdSnapshot(
        units: List.unmodifiable(units),
        systemState: stringValue(properties['SystemState']) ?? '',
        failedUnits: intValue(properties['NFailedUnits']) ?? 0,
        version: stringValue(properties['Version']) ?? '',
        architecture: stringValue(properties['Architecture']) ?? '',
      );
      _emit();
    } on DBusMethodResponseException {
      _snapshot = const SystemdSnapshot.empty();
      _emit();
    }
  }

  Future<List<SystemdUnit>> listUnits() async {
    final reply = await _manager.callMethod(
      managerInterfaceName,
      'ListUnits',
      const [],
      replySignature: DBusSignature('a(ssssssouso)'),
    );
    final value = reply.returnValues.isEmpty ? null : reply.returnValues.first;
    if (value is! DBusArray) return const [];
    return value.children
        .whereType<DBusStruct>()
        .map(SystemdUnit._fromStruct)
        .toList();
  }

  Future<SystemdUnit?> unit(String name) async {
    final reply = await _manager.callMethod(
      managerInterfaceName,
      'GetUnit',
      [DBusString(name)],
      replySignature: DBusSignature('o'),
    );
    final path = objectPathValue(
      reply.returnValues.isEmpty ? null : reply.returnValues.first,
    );
    if (path == null) return null;
    final object = DBusRemoteObject(
      _client,
      name: busName,
      path: DBusObjectPath(path),
    );
    final properties = await object.getAllProperties(unitInterfaceName);
    return SystemdUnit(
      name: name,
      description: stringValue(properties['Description']) ?? '',
      loadState: stringValue(properties['LoadState']) ?? '',
      activeState: stringValue(properties['ActiveState']) ?? '',
      subState: stringValue(properties['SubState']) ?? '',
      following: stringValue(properties['Following']) ?? '',
      path: path,
      jobId: 0,
      jobType: '',
      jobPath: '',
    );
  }

  Future<String?> unitFileState(String name) async {
    final reply = await _manager.callMethod(
      managerInterfaceName,
      'GetUnitFileState',
      [DBusString(name)],
      replySignature: DBusSignature('s'),
    );
    return stringValue(
      reply.returnValues.isEmpty ? null : reply.returnValues.first,
    );
  }

  Future<void> startUnit(String name, {String mode = 'replace'}) =>
      _call('StartUnit', [DBusString(name), DBusString(mode)]);

  Future<void> stopUnit(String name, {String mode = 'replace'}) =>
      _call('StopUnit', [DBusString(name), DBusString(mode)]);

  Future<void> restartUnit(String name, {String mode = 'replace'}) =>
      _call('RestartUnit', [DBusString(name), DBusString(mode)]);

  Future<void> reloadUnit(String name, {String mode = 'replace'}) =>
      _call('ReloadUnit', [DBusString(name), DBusString(mode)]);

  Future<void> resetFailedUnit(String name) =>
      _call('ResetFailedUnit', [DBusString(name)]);

  Future<void> resetFailed() => _call('ResetFailed');

  Future<void> reload() => _call('Reload');

  Future<List<SystemdUnitFileChange>> enableUnitFiles(
    List<String> names, {
    bool runtime = false,
    bool force = true,
  }) async {
    final reply = await _manager.callMethod(
      managerInterfaceName,
      'EnableUnitFiles',
      [
        DBusArray.string(names),
        DBusBoolean(runtime),
        DBusBoolean(force),
      ],
      replySignature: DBusSignature('ba(sss)'),
    );
    return _changesFromReply(reply, 1);
  }

  Future<List<SystemdUnitFileChange>> disableUnitFiles(
    List<String> names, {
    bool runtime = false,
  }) async {
    final reply = await _manager.callMethod(
      managerInterfaceName,
      'DisableUnitFiles',
      [DBusArray.string(names), DBusBoolean(runtime)],
      replySignature: DBusSignature('a(sss)'),
    );
    return _changesFromReply(reply, 0);
  }

  Future<void> _call(
    String method, [
    Iterable<DBusValue> values = const [],
  ]) async {
    await _manager.callMethod(managerInterfaceName, method, values);
  }

  List<SystemdUnitFileChange> _changesFromReply(
    DBusMethodSuccessResponse reply,
    int index,
  ) {
    if (reply.returnValues.length <= index) return const [];
    final value = reply.returnValues[index];
    if (value is! DBusArray) return const [];
    return value.children
        .whereType<DBusStruct>()
        .map(SystemdUnitFileChange._fromStruct)
        .toList();
  }

  Future<void> _handleSignal(DBusSignal signal) async {
    if (signal.name == 'UnitNew' || signal.name == 'UnitRemoved') {
      final path = objectPathValue(
        signal.values.length > 1 ? signal.values[1] : null,
      );
      final name = stringValue(
        signal.values.isEmpty ? null : signal.values.first,
      );
      if (path != null && name != null) {
        final unit = SystemdUnit(
          name: name,
          description: '',
          loadState: '',
          activeState: '',
          subState: '',
          following: '',
          path: path,
          jobId: 0,
          jobType: '',
          jobPath: '',
        );
        if (signal.name == 'UnitNew') {
          if (!_unitNewController.isClosed) _unitNewController.add(unit);
        } else if (!_unitRemovedController.isClosed) {
          _unitRemovedController.add(unit);
        }
      }
    }
    _scheduleRefresh();
  }

  void _scheduleRefresh() {
    if (!_started) return;
    if (_refreshTimer?.isActive ?? false) return;
    _refreshTimer = Timer(const Duration(milliseconds: 250), () {
      _refreshTimer = null;
      unawaited(refresh());
    });
  }

  void _emit() {
    if (!_snapshotController.isClosed) _snapshotController.add(_snapshot);
  }

  Future<void> stop() async {
    if (!_started) return;
    _started = false;
    _refreshTimer?.cancel();
    _refreshTimer = null;
    await _subscription?.cancel();
    _subscription = null;
    try {
      await _manager.callMethod(
        managerInterfaceName,
        'Unsubscribe',
        const [],
      );
    } on DBusMethodResponseException {}
  }

  Future<void> dispose() => stop();
}
