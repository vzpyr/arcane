import 'dart:async';

import 'package:dbus/dbus.dart';

import '../core/arcane_bus.dart';
import '../core/dbus_values.dart';

enum GeoClueAccuracy {
  none,
  country,
  city,
  neighborhood,
  street,
  exact,
}

int geoClueAccuracyValue(GeoClueAccuracy accuracy) {
  return switch (accuracy) {
    GeoClueAccuracy.none => 0,
    GeoClueAccuracy.country => 1,
    GeoClueAccuracy.city => 2,
    GeoClueAccuracy.neighborhood => 4,
    GeoClueAccuracy.street => 8,
    GeoClueAccuracy.exact => 16,
  };
}

class GeoLocation {
  final String path;
  final double latitude;
  final double longitude;
  final double accuracy;
  final double altitude;
  final double speed;
  final double heading;
  final DateTime? timestamp;

  const GeoLocation({
    required this.path,
    required this.latitude,
    required this.longitude,
    required this.accuracy,
    this.altitude = 0,
    this.speed = 0,
    this.heading = 0,
    this.timestamp,
  });

  String get objectPath => path;

  factory GeoLocation.fromNative(
    String path,
    Map<String, Object?> values,
  ) {
    final timestamp = nativeInt(values['Timestamp']);
    return GeoLocation(
      path: path,
      latitude: nativeDouble(values['Latitude']) ?? 0,
      longitude: nativeDouble(values['Longitude']) ?? 0,
      accuracy: nativeDouble(values['Accuracy']) ?? 0,
      altitude: nativeDouble(values['Altitude']) ?? 0,
      speed: nativeDouble(values['Speed']) ?? 0,
      heading: nativeDouble(values['Heading']) ?? 0,
      timestamp: timestamp == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(timestamp * 1000),
    );
  }
}

class LocationService {
  LocationService({ArcaneBus? bus}) : _bus = bus ?? ArcaneBus();

  static const busName = 'org.freedesktop.GeoClue2';
  static const managerInterface = 'org.freedesktop.GeoClue2.Manager';
  static const clientInterface = 'org.freedesktop.GeoClue2.Client';
  static const locationInterface = 'org.freedesktop.GeoClue2.Location';
  static const _managerPath =
      DBusObjectPath.unchecked('/org/freedesktop/GeoClue2/Manager');

  final ArcaneBus _bus;
  final StreamController<GeoLocation?> _controller =
      StreamController<GeoLocation?>.broadcast();

  late final DBusRemoteObject _manager = DBusRemoteObject(
    _bus.system,
    name: busName,
    path: _managerPath,
  );

  String get objectPath => _managerPath.value;

  DBusRemoteObject get rawObject => _manager;

  DBusRemoteObject? _client;
  StreamSubscription<DBusSignal>? _subscription;
  GeoLocation? _location;
  int? _availableAccuracyLevel;
  bool _inUse = false;
  bool _started = false;

  GeoLocation? get location => _location;

  int? get availableAccuracyLevel => _availableAccuracyLevel;

  bool get inUse => _inUse;

  Stream<GeoLocation?> get onLocationChanged => _controller.stream;

  Future<bool> get isAvailable => _bus.hasSystemName(busName);

  Future<void> start({
    GeoClueAccuracy accuracy = GeoClueAccuracy.street,
    int distanceThreshold = 0,
    int timeThreshold = 0,
    String desktopId = 'arcane',
  }) async {
    if (_started) return;
    try {
      final managerValues = await _manager.getAllProperties(managerInterface);
      _availableAccuracyLevel = intValue(
        managerValues['AvailableAccuracyLevel'],
      );
      _inUse = boolValue(managerValues['InUse']) ?? false;
      final reply = await _manager.callMethod(
        managerInterface,
        'GetClient',
        const [],
        replySignature: DBusSignature('o'),
      );
      final clientPath = reply.returnValues.isEmpty
          ? null
          : objectPathValue(reply.returnValues.first);
      if (clientPath == null) {
        throw StateError('GeoClue did not return a client');
      }
      final client = DBusRemoteObject(
        _bus.system,
        name: busName,
        path: DBusObjectPath(clientPath),
      );
      await client.setProperty(
        clientInterface,
        'DesktopId',
        DBusString(desktopId),
      );
      await client.setProperty(
        clientInterface,
        'RequestedAccuracyLevel',
        DBusUint32(geoClueAccuracyValue(accuracy)),
      );
      await client.setProperty(
        clientInterface,
        'DistanceThreshold',
        DBusUint32(distanceThreshold),
      );
      await client.setProperty(
        clientInterface,
        'TimeThreshold',
        DBusUint32(timeThreshold),
      );
      _client = client;
      _subscription = DBusRemoteObjectSignalStream(
        object: client,
        interface: clientInterface,
        name: 'LocationUpdated',
      ).listen((signal) {
        if (signal.values.length < 2) return;
        final newPath = objectPathValue(signal.values[1]);
        unawaited(_loadLocation(newPath));
      });
      await client.callMethod(clientInterface, 'Start', const []);
      _started = true;
      await _loadLocation(
        objectPathValue(
          await client.getProperty(clientInterface, 'Location'),
        ),
      );
    } on Object {
      _started = false;
      await _subscription?.cancel();
      _subscription = null;
      _client = null;
    }
  }

  Future<void> _loadLocation(String? path) async {
    if (path == null || path == '/') {
      _location = null;
      if (!_controller.isClosed) _controller.add(null);
      return;
    }
    try {
      final values = nativeMap(
        await DBusRemoteObject(
          _bus.system,
          name: busName,
          path: DBusObjectPath(path),
        ).getAllProperties(locationInterface),
      );
      _location = GeoLocation.fromNative(path, values);
      if (!_controller.isClosed) _controller.add(_location);
    } on DBusMethodResponseException {
      _location = null;
      if (!_controller.isClosed) _controller.add(null);
    }
  }

  Future<void> stop() async {
    if (!_started) return;
    _started = false;
    await _subscription?.cancel();
    _subscription = null;
    final client = _client;
    _client = null;
    if (client != null) {
      try {
        await client.callMethod(clientInterface, 'Stop', const []);
      } on DBusMethodResponseException {}
      try {
        await _manager.callMethod(
          managerInterface,
          'DeleteClient',
          [DBusObjectPath(client.path.value)],
        );
      } on DBusMethodResponseException {}
    }
    _location = null;
    if (!_controller.isClosed) _controller.add(null);
  }

  Future<void> dispose() => stop();
}
