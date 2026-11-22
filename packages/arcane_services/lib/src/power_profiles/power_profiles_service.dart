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

class _PowerProfilesTarget {
  final String busName;
  final String interfaceName;
  final DBusObjectPath objectPath;

  const _PowerProfilesTarget({
    required this.busName,
    required this.interfaceName,
    required this.objectPath,
  });
}

class PowerProfilesService {
  PowerProfilesService({ArcaneBus? bus}) : _bus = bus ?? ArcaneBus();

  static const upowerBusName = 'org.freedesktop.UPower.PowerProfiles';
  static const upowerInterfaceName = 'org.freedesktop.UPower.PowerProfiles';
  static const hadessBusName = 'net.hadess.PowerProfiles';
  static const hadessInterfaceName = 'net.hadess.PowerProfiles';
  static const busName = hadessBusName;
  static const interfaceName = hadessInterfaceName;

  static const _upowerTarget = _PowerProfilesTarget(
    busName: upowerBusName,
    interfaceName: upowerInterfaceName,
    objectPath:
        DBusObjectPath.unchecked('/org/freedesktop/UPower/PowerProfiles'),
  );

  static const _hadessTarget = _PowerProfilesTarget(
    busName: hadessBusName,
    interfaceName: hadessInterfaceName,
    objectPath: DBusObjectPath.unchecked('/net/hadess/PowerProfiles'),
  );

  final ArcaneBus _bus;
  final StreamController<PowerProfilesState> _controller =
      StreamController<PowerProfilesState>.broadcast();
  final List<StreamSubscription<bool>> _nameSubscriptions = [];

  DBusRemoteObject? _object;
  _PowerProfilesTarget? _target;
  StreamSubscription<DBusPropertiesChangedSignal>? _subscription;
  PowerProfilesState _state = const PowerProfilesState.empty();
  bool _started = false;
  bool _available = false;
  bool _refreshing = false;
  bool _pendingRefresh = false;
  bool _resolving = false;
  bool _pendingResolve = false;

  PowerProfilesState get state => _state;

  String get activeProfile => _state.activeProfile;

  String? get performanceDegraded => _state.performanceDegraded;

  List<PowerProfile> get profiles => _state.profiles;

  List<String> get actions => _state.actions;

  List<PowerProfileHold> get activeProfileHolds => _state.activeProfileHolds;

  String? get version => _state.version;

  String? get activeBusName => _target?.busName;

  String? get activeInterfaceName => _target?.interfaceName;

  String? get activeObjectPath => _target?.objectPath.value;

  Stream<PowerProfilesState> get onChanged => _controller.stream;

  bool get isAvailable => _available;

  Future<void> start() async {
    if (_started) return;
    _started = true;
    _nameSubscriptions.add(
      _bus.watchSystemName(upowerBusName, (_) {
        unawaited(_scheduleResolve());
      }),
    );
    _nameSubscriptions.add(
      _bus.watchSystemName(hadessBusName, (_) {
        unawaited(_scheduleResolve());
      }),
    );
    await _scheduleResolve();
  }

  Future<void> _scheduleResolve() async {
    if (_resolving) {
      _pendingResolve = true;
      return;
    }
    _resolving = true;
    try {
      do {
        _pendingResolve = false;
        await _resolveTarget();
      } while (_pendingResolve);
    } finally {
      _resolving = false;
    }
  }

  Future<void> _resolveTarget() async {
    if (!_started) return;
    final hasUpower = await _bus.hasSystemName(upowerBusName);
    if (!_started) return;
    final hasHadess =
        hasUpower ? false : await _bus.hasSystemName(hadessBusName);
    if (!_started) return;
    final target = hasUpower
        ? _upowerTarget
        : hasHadess
            ? _hadessTarget
            : null;
    if (target == null) {
      await _clearTarget();
      return;
    }
    if (_target?.busName != target.busName || _object == null) {
      await _subscription?.cancel();
      if (!_started) return;
      _subscription = null;
      _target = target;
      final object = DBusRemoteObject(
        _bus.system,
        name: target.busName,
        path: target.objectPath,
      );
      _object = object;
      _subscription = object.propertiesChanged.listen(
        (signal) {
          if (signal.propertiesInterface == target.interfaceName) {
            _scheduleRefresh();
          }
        },
        onError: (Object error) {},
      );
    } else {
      _target = target;
    }
    _available = true;
    await refresh();
  }

  Future<void> _clearTarget() async {
    await _subscription?.cancel();
    _subscription = null;
    _object = null;
    _target = null;
    _available = false;
    _state = const PowerProfilesState.empty();
    if (!_controller.isClosed) _controller.add(_state);
  }

  Future<void> refresh() async {
    final target = _target;
    final object = _object;
    if (target == null || object == null) {
      _state = const PowerProfilesState.empty();
      if (!_controller.isClosed) _controller.add(_state);
      return;
    }
    try {
      final values = await object.getAllProperties(target.interfaceName);
      if (!identical(target, _target)) return;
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
      if (!identical(target, _target)) return;
      _state = const PowerProfilesState.empty();
    }
    if (!_controller.isClosed) _controller.add(_state);
  }

  Future<void> setActiveProfile(String profile) async {
    final target = _target;
    final object = _object;
    ensureServiceAvailable(
      _available && target != null && object != null,
      target?.busName ?? busName,
    );
    await object!.setProperty(
      target!.interfaceName,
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
    final target = _target;
    final object = _object;
    ensureServiceAvailable(
      _available && target != null && object != null,
      target?.busName ?? busName,
    );
    final reply = await object!.callMethod(
      target!.interfaceName,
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
    final target = _target;
    final object = _object;
    ensureServiceAvailable(
      _available && target != null && object != null,
      target?.busName ?? busName,
    );
    await object!.callMethod(
      target!.interfaceName,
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
    _pendingResolve = false;
    for (final subscription in _nameSubscriptions) {
      await subscription.cancel();
    }
    _nameSubscriptions.clear();
    await _subscription?.cancel();
    _subscription = null;
    _object = null;
    _target = null;
    _available = false;
  }

  Future<void> dispose() async {
    await stop();
    await _controller.close();
  }
}
