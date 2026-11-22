import 'dart:async';

import 'package:dbus/dbus.dart';

import '../core/arcane_bus.dart';
import '../core/arcane_exceptions.dart';
import '../core/dbus_values.dart';

class PowerProfile {
  final String profile;
  final String? driver;
  final String? platformDriver;

  const PowerProfile({
    required this.profile,
    this.driver,
    this.platformDriver,
  });

  factory PowerProfile.fromNative(Map<String, Object?> values) {
    return PowerProfile(
      profile: nativeString(values['Profile']) ?? '',
      driver: nativeString(values['Driver']),
      platformDriver: nativeString(values['PlatformDriver']),
    );
  }
}

class PowerProfileHold {
  final String profile;
  final String? reason;
  final String? applicationId;

  const PowerProfileHold({
    required this.profile,
    this.reason,
    this.applicationId,
  });

  factory PowerProfileHold.fromNative(Map<String, Object?> values) {
    return PowerProfileHold(
      profile: nativeString(values['Profile']) ?? '',
      reason: nativeString(values['Reason']),
      applicationId: nativeString(values['ApplicationId']),
    );
  }
}

class PowerProfilesState {
  final String activeProfile;
  final String? performanceDegraded;
  final List<PowerProfile> profiles;
  final List<String> actions;
  final List<PowerProfileHold> activeProfileHolds;
  final String? version;

  const PowerProfilesState({
    required this.activeProfile,
    this.performanceDegraded,
    this.profiles = const [],
    this.actions = const [],
    this.activeProfileHolds = const [],
    this.version,
  });

  const PowerProfilesState.empty()
      : activeProfile = '',
        performanceDegraded = null,
        profiles = const [],
        actions = const [],
        activeProfileHolds = const [],
        version = null;
}

class PowerProfilesService {
  PowerProfilesService({ArcaneBus? bus}) : _bus = bus ?? ArcaneBus();

  static const busName = 'net.hadess.PowerProfiles';
  static const interfaceName = 'net.hadess.PowerProfiles';
  static const _objectPath =
      DBusObjectPath.unchecked('/net/hadess/PowerProfiles');

  final ArcaneBus _bus;
  final StreamController<PowerProfilesState> _controller =
      StreamController<PowerProfilesState>.broadcast();

  late final DBusRemoteObject _object = DBusRemoteObject(
    _bus.system,
    name: busName,
    path: _objectPath,
  );

  StreamSubscription<DBusPropertiesChangedSignal>? _subscription;
  StreamSubscription<bool>? _nameSubscription;
  PowerProfilesState _state = const PowerProfilesState.empty();
  bool _started = false;
  bool _available = false;
  bool _refreshing = false;
  bool _pendingRefresh = false;

  PowerProfilesState get state => _state;

  String get activeProfile => _state.activeProfile;

  String? get performanceDegraded => _state.performanceDegraded;

  List<PowerProfile> get profiles => _state.profiles;

  List<String> get actions => _state.actions;

  List<PowerProfileHold> get activeProfileHolds => _state.activeProfileHolds;

  String? get version => _state.version;

  Stream<PowerProfilesState> get onChanged => _controller.stream;

  bool get isAvailable => _available;

  Future<void> start() async {
    if (_started) return;
    _started = true;
    _available = await _bus.hasSystemName(busName);
    _nameSubscription = _bus.watchSystemName(busName, (present) {
      _available = present;
      if (present) {
        _scheduleRefresh();
      } else {
        _state = const PowerProfilesState.empty();
        if (!_controller.isClosed) _controller.add(_state);
      }
    });
    _subscription = _object.propertiesChanged.listen(
      (signal) => _scheduleRefresh(),
      onError: (Object error) {},
    );
    if (_available) await refresh();
  }

  Future<void> refresh() async {
    try {
      final values = await _object.getAllProperties(interfaceName);
      _state = PowerProfilesState(
        activeProfile: stringValue(values['ActiveProfile']) ?? '',
        performanceDegraded: stringValue(values['PerformanceDegraded']),
        profiles: variantDictListValue(values['Profiles'])
            .map((value) => PowerProfile.fromNative(nativeMap(value)))
            .toList(),
        actions: stringListValue(values['Actions']),
        activeProfileHolds: variantDictListValue(values['ActiveProfileHolds'])
            .map((value) => PowerProfileHold.fromNative(nativeMap(value)))
            .toList(),
        version: stringValue(values['Version']),
      );
    } on DBusMethodResponseException {
      _state = const PowerProfilesState.empty();
    }
    if (!_controller.isClosed) _controller.add(_state);
  }

  Future<void> setActiveProfile(String profile) async {
    ensureServiceAvailable(_available, busName);
    await _object.setProperty(
      interfaceName,
      'ActiveProfile',
      DBusString(profile),
    );
    _scheduleRefresh();
  }

  Future<int> holdProfile({
    required String profile,
    required String reason,
    required String applicationId,
  }) async {
    ensureServiceAvailable(_available, busName);
    final reply = await _object.callMethod(
      interfaceName,
      'HoldProfile',
      [DBusString(profile), DBusString(reason), DBusString(applicationId)],
      replySignature: DBusSignature('u'),
    );
    _scheduleRefresh();
    return reply.returnValues.isEmpty
        ? 0
        : intValue(reply.returnValues.first) ?? 0;
  }

  Future<void> releaseProfile(int id) async {
    ensureServiceAvailable(_available, busName);
    await _object.callMethod(
      interfaceName,
      'ReleaseProfile',
      [DBusUint32(id)],
    );
    _scheduleRefresh();
  }

  void _scheduleRefresh() {
    if (_refreshing) {
      _pendingRefresh = true;
      return;
    }
    unawaited(_runRefresh());
  }

  Future<void> _runRefresh() async {
    _refreshing = true;
    do {
      _pendingRefresh = false;
      try {
        await refresh();
      } catch (_) {
        _pendingRefresh = false;
      }
    } while (_pendingRefresh);
    _refreshing = false;
  }

  Future<void> stop() async {
    if (!_started) return;
    _started = false;
    await _nameSubscription?.cancel();
    _nameSubscription = null;
    await _subscription?.cancel();
    _subscription = null;
  }

  Future<void> dispose() async {
    await stop();
    await _controller.close();
  }
}
