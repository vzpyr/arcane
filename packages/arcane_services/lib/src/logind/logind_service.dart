import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dbus/dbus.dart';

import '../core/arcane_bus.dart';
import '../core/arcane_exceptions.dart';
import '../core/dbus_values.dart';

enum LogindCapability {
  allowed,
  challenge,
  notAllowed,
  notAvailable,
  unknown,
}

LogindCapability logindCapabilityFromString(String? value) {
  return switch (value) {
    'yes' => LogindCapability.allowed,
    'challenge' => LogindCapability.challenge,
    'no' => LogindCapability.notAllowed,
    'na' => LogindCapability.notAvailable,
    _ => LogindCapability.unknown,
  };
}

class LogindSession {
  final String id;
  final int uid;
  final String user;
  final String seat;
  final String path;

  String get objectPath => path;

  const LogindSession({
    required this.id,
    required this.uid,
    required this.user,
    required this.seat,
    required this.path,
  });

  factory LogindSession._fromStruct(DBusStruct value) {
    final children = value.children;
    return LogindSession(
      id: children.isNotEmpty ? stringValue(children[0]) ?? '' : '',
      uid: children.length > 1 ? intValue(children[1]) ?? 0 : 0,
      user: children.length > 2 ? stringValue(children[2]) ?? '' : '',
      seat: children.length > 3 ? stringValue(children[3]) ?? '' : '',
      path: children.length > 4 ? objectPathValue(children[4]) ?? '' : '',
    );
  }
}

enum LogindInhibitWhat {
  shutdown('shutdown'),
  sleep('sleep'),
  idle('idle'),
  handlePowerKey('handle-power-key'),
  handleSuspendKey('handle-suspend-key'),
  handleHibernateKey('handle-hibernate-key'),
  handleLidSwitch('handle-lid-switch');

  const LogindInhibitWhat(this.value);

  final String value;

  static LogindInhibitWhat? fromValue(String value) {
    for (final item in LogindInhibitWhat.values) {
      if (item.value == value) return item;
    }
    return null;
  }
}

enum LogindInhibitMode {
  block('block'),
  delay('delay');

  const LogindInhibitMode(this.value);

  final String value;

  static LogindInhibitMode fromValue(String value) {
    for (final item in LogindInhibitMode.values) {
      if (item.value == value) return item;
    }
    return LogindInhibitMode.block;
  }
}

class LogindInhibitorInfo {
  final String whatRaw;
  final List<LogindInhibitWhat> what;
  final String who;
  final String why;
  final LogindInhibitMode mode;
  final int uid;
  final int pid;

  const LogindInhibitorInfo({
    required this.whatRaw,
    required this.what,
    required this.who,
    required this.why,
    required this.mode,
    required this.uid,
    required this.pid,
  });

  factory LogindInhibitorInfo._fromStruct(DBusStruct value) {
    final children = value.children;
    final whatRaw = children.isNotEmpty ? stringValue(children[0]) ?? '' : '';
    return LogindInhibitorInfo(
      whatRaw: whatRaw,
      what: whatRaw
          .split(':')
          .map(LogindInhibitWhat.fromValue)
          .whereType<LogindInhibitWhat>()
          .toList(),
      who: children.length > 1 ? stringValue(children[1]) ?? '' : '',
      why: children.length > 2 ? stringValue(children[2]) ?? '' : '',
      mode: LogindInhibitMode.fromValue(
        children.length > 3 ? stringValue(children[3]) ?? '' : '',
      ),
      uid: children.length > 4 ? intValue(children[4]) ?? 0 : 0,
      pid: children.length > 5 ? intValue(children[5]) ?? 0 : 0,
    );
  }
}

class LogindInhibitor {
  LogindInhibitor._({
    required this.what,
    required this.who,
    required this.why,
    required this.mode,
    required RandomAccessFile file,
  }) : _file = file;

  final Set<LogindInhibitWhat> what;
  final String who;
  final String why;
  final LogindInhibitMode mode;
  RandomAccessFile? _file;

  bool get isActive => _file != null;

  Future<void> waitForDelayLock() async {
    final file = _file;
    if (file == null) return;
    final buffer = Uint8List(8);
    try {
      await file.readInto(buffer);
    } catch (_) {}
  }

  Future<void> release() async {
    final file = _file;
    if (file == null) return;
    _file = null;
    try {
      await file.close();
    } catch (_) {}
  }
}

class LogindSeatSession {
  final String id;
  final String path;

  const LogindSeatSession({required this.id, required this.path});
}

class LogindSeatInfo {
  final String path;
  final String id;
  final List<LogindSeatSession> sessions;
  final String activeSession;
  final String activeSessionPath;
  final bool canMultiSession;
  final bool canTty;
  final bool canGraphical;
  final bool idleHint;
  final DateTime? idleSinceHint;

  String get objectPath => path;

  const LogindSeatInfo({
    required this.path,
    required this.id,
    required this.sessions,
    required this.activeSession,
    required this.activeSessionPath,
    required this.canMultiSession,
    required this.canTty,
    required this.canGraphical,
    required this.idleHint,
    required this.idleSinceHint,
  });
}

class LogindSessionInfo {
  final String path;
  final String id;
  final int uid;
  final String user;
  final String name;
  final String seat;
  final String seatPath;
  final int vtnr;
  final String tty;
  final String display;
  final bool remote;
  final String remoteHost;
  final String remoteUser;
  final String service;
  final String desktop;
  final String scope;
  final int leader;
  final int audit;
  final String type;
  final String sessionClass;
  final bool active;
  final String state;
  final bool idleHint;
  final DateTime? idleSinceHint;
  final bool lockedHint;
  final DateTime? timestamp;

  String get objectPath => path;

  const LogindSessionInfo({
    required this.path,
    required this.id,
    required this.uid,
    required this.user,
    required this.name,
    required this.seat,
    required this.seatPath,
    required this.vtnr,
    required this.tty,
    required this.display,
    required this.remote,
    required this.remoteHost,
    required this.remoteUser,
    required this.service,
    required this.desktop,
    required this.scope,
    required this.leader,
    required this.audit,
    required this.type,
    required this.sessionClass,
    required this.active,
    required this.state,
    required this.idleHint,
    required this.idleSinceHint,
    required this.lockedHint,
    required this.timestamp,
  });
}

class LogindService {
  LogindService({ArcaneBus? bus}) : _bus = bus ?? ArcaneBus();

  static const busName = 'org.freedesktop.login1';
  static const interfaceName = 'org.freedesktop.login1.Manager';
  static const _objectPath =
      DBusObjectPath.unchecked('/org/freedesktop/login1');

  final ArcaneBus _bus;
  final StreamController<bool> _prepareForSleepController =
      StreamController<bool>.broadcast();
  final StreamController<bool> _prepareForShutdownController =
      StreamController<bool>.broadcast();

  late final DBusRemoteObject _manager = DBusRemoteObject(
    _bus.system,
    name: busName,
    path: _objectPath,
  );

  StreamSubscription<DBusSignal>? _subscription;
  StreamSubscription<bool>? _nameSubscription;
  bool _started = false;
  bool _available = false;

  Stream<bool> get onPrepareForSleep => _prepareForSleepController.stream;

  Stream<bool> get onPrepareForShutdown => _prepareForShutdownController.stream;

  bool get isAvailable => _available;

  String get objectPath => _objectPath.value;

  DBusRemoteObject get rawObject => _manager;

  Future<void> start() async {
    if (_started) return;
    _started = true;
    _available = await _bus.hasSystemName(busName);
    _nameSubscription = _bus.watchSystemName(busName, (present) {
      _available = present;
    });
    _subscription = DBusSignalStream(
      _bus.system,
      sender: busName,
      path: _objectPath,
      interface: interfaceName,
    ).listen(
      (signal) {
        if (signal.name == 'PrepareForSleep' && signal.values.isNotEmpty) {
          _prepareForSleepController.add(
            boolValue(signal.values.first) ?? false,
          );
        } else if (signal.name == 'PrepareForShutdown' &&
            signal.values.isNotEmpty) {
          _prepareForShutdownController.add(
            boolValue(signal.values.first) ?? false,
          );
        }
      },
      onError: (Object error) {},
    );
  }

  Future<LogindCapability> canPowerOff() => _capability('CanPowerOff');

  Future<LogindCapability> canReboot() => _capability('CanReboot');

  Future<LogindCapability> canSuspend() => _capability('CanSuspend');

  Future<LogindCapability> canHibernate() => _capability('CanHibernate');

  Future<LogindCapability> canHybridSleep() => _capability('CanHybridSleep');

  Future<LogindCapability> canSuspendThenHibernate() =>
      _capability('CanSuspendThenHibernate');

  Future<LogindCapability> _capability(String method) async {
    try {
      final reply = await _manager.callMethod(
        interfaceName,
        method,
        const [],
        replySignature: DBusSignature('s'),
      );
      return logindCapabilityFromString(
        reply.returnValues.isEmpty
            ? null
            : stringValue(reply.returnValues.first),
      );
    } on DBusMethodResponseException {
      return LogindCapability.unknown;
    }
  }

  Future<void> powerOff({bool interactive = true}) =>
      _call('PowerOff', [DBusBoolean(interactive)]);

  Future<void> reboot({bool interactive = true}) =>
      _call('Reboot', [DBusBoolean(interactive)]);

  Future<void> suspend({bool interactive = true}) =>
      _call('Suspend', [DBusBoolean(interactive)]);

  Future<void> hibernate({bool interactive = true}) =>
      _call('Hibernate', [DBusBoolean(interactive)]);

  Future<void> hybridSleep({bool interactive = true}) =>
      _call('HybridSleep', [DBusBoolean(interactive)]);

  Future<void> suspendThenHibernate({bool interactive = true}) =>
      _call('SuspendThenHibernate', [DBusBoolean(interactive)]);

  Future<void> lockSessions() => _call('LockSessions');

  Future<void> unlockSessions() => _call('UnlockSessions');

  Future<void> lockSession(String id) => _call('LockSession', [DBusString(id)]);

  Future<void> unlockSession(String id) =>
      _call('UnlockSession', [DBusString(id)]);

  Future<void> activateSession(String id) =>
      _call('ActivateSession', [DBusString(id)]);

  Future<void> terminateSession(String id) =>
      _call('TerminateSession', [DBusString(id)]);

  Future<void> setWallMessage(String message, {bool enable = true}) =>
      _call('SetWallMessage', [DBusString(message), DBusBoolean(enable)]);

  Future<List<LogindSession>> listSessions() async {
    try {
      final reply = await _manager.callMethod(
        interfaceName,
        'ListSessions',
        const [],
        replySignature: DBusSignature('a(susso)'),
      );
      final values =
          reply.returnValues.isEmpty ? null : reply.returnValues.first;
      if (values is! DBusArray) return const [];
      return values.children
          .whereType<DBusStruct>()
          .map(LogindSession._fromStruct)
          .toList();
    } on DBusMethodResponseException {
      return const [];
    }
  }

  Future<LogindInhibitor> inhibit({
    required Set<LogindInhibitWhat> what,
    required String who,
    required String why,
    LogindInhibitMode mode = LogindInhibitMode.block,
  }) async {
    ensureServiceAvailable(_available, busName);
    final reply = await _manager.callMethod(
      interfaceName,
      'Inhibit',
      [
        DBusString(what.map((value) => value.value).join(':')),
        DBusString(who),
        DBusString(why),
        DBusString(mode.value),
      ],
      replySignature: DBusSignature('h'),
    );
    final value = reply.returnValues.isEmpty ? null : reply.returnValues.first;
    if (value is! DBusUnixFd) {
      throw StateError('logind did not return an inhibitor file descriptor');
    }
    return LogindInhibitor._(
      what: Set.unmodifiable(what),
      who: who,
      why: why,
      mode: mode,
      file: value.handle.toFile(),
    );
  }

  Future<List<LogindInhibitorInfo>> listInhibitors() async {
    try {
      final reply = await _manager.callMethod(
        interfaceName,
        'ListInhibitors',
        const [],
        replySignature: DBusSignature('a(ssssuu)'),
      );
      final value =
          reply.returnValues.isEmpty ? null : reply.returnValues.first;
      if (value is! DBusArray) return const [];
      return value.children
          .whereType<DBusStruct>()
          .map(LogindInhibitorInfo._fromStruct)
          .toList();
    } on DBusMethodResponseException {
      return const [];
    }
  }

  Future<String?> blockInhibited() => _stringProperty('BlockInhibited');

  Future<String?> delayInhibited() => _stringProperty('DelayInhibited');

  Future<int> inhibitorsMax() => _intProperty('InhibitorsMax');

  Future<int> nCurrentInhibitors() => _intProperty('NCurrentInhibitors');

  Future<List<LogindSeatInfo>> seats() async {
    DBusMethodSuccessResponse reply;
    try {
      reply = await _manager.callMethod(
        interfaceName,
        'ListSeats',
        const [],
        replySignature: DBusSignature('a(so)'),
      );
    } on DBusMethodResponseException {
      return const [];
    }
    final value = reply.returnValues.isEmpty ? null : reply.returnValues.first;
    if (value is! DBusArray) return const [];
    final result = <LogindSeatInfo>[];
    for (final entry in value.children.whereType<DBusStruct>()) {
      if (entry.children.isEmpty) continue;
      final id = stringValue(entry.children.first) ?? '';
      if (id.isEmpty) continue;
      final seat = await seatInfo(id);
      if (seat != null) result.add(seat);
    }
    return result;
  }

  Future<LogindSeatInfo?> seatInfo(String id) async {
    final object = DBusRemoteObject(
      _bus.system,
      name: busName,
      path: DBusObjectPath('/org/freedesktop/login1/seat/$id'),
    );
    try {
      final properties = await object.getAllProperties(
        'org.freedesktop.login1.Seat',
      );
      final values = nativeMap(properties);
      final sessions = <LogindSeatSession>[];
      final rawSessions = nativeValue(properties['Sessions']);
      if (rawSessions is List) {
        for (final entry in rawSessions) {
          if (entry is! List || entry.isEmpty) continue;
          sessions.add(
            LogindSeatSession(
              id: '${entry[0]}',
              path: entry.length > 1 ? '${entry[1]}' : '',
            ),
          );
        }
      }
      final active = nativeValue(properties['ActiveSession']);
      return LogindSeatInfo(
        path: object.path.value,
        id: nativeString(values['Id']) ?? id,
        sessions: List.unmodifiable(sessions),
        activeSession:
            active is List && active.isNotEmpty ? '${active[0]}' : '',
        activeSessionPath:
            active is List && active.length > 1 ? '${active[1]}' : '',
        canMultiSession: nativeBool(values['CanMultiSession']) ?? false,
        canTty: nativeBool(values['CanTTY']) ?? false,
        canGraphical: nativeBool(values['CanGraphical']) ?? false,
        idleHint: nativeBool(values['IdleHint']) ?? false,
        idleSinceHint: _microseconds(nativeInt(values['IdleSinceHint'])),
      );
    } on DBusMethodResponseException {
      return null;
    }
  }

  Future<LogindSessionInfo?> sessionInfo(String id) async {
    final object = DBusRemoteObject(
      _bus.system,
      name: busName,
      path: DBusObjectPath('/org/freedesktop/login1/session/$id'),
    );
    try {
      final properties = await object.getAllProperties(
        'org.freedesktop.login1.Session',
      );
      final values = nativeMap(properties);
      final user = nativeValue(properties['User']);
      final seat = nativeValue(properties['Seat']);
      return LogindSessionInfo(
        path: object.path.value,
        id: nativeString(values['Id']) ?? id,
        uid: user is List && user.isNotEmpty ? nativeInt(user[0]) ?? 0 : 0,
        user: user is List && user.length > 1 ? '${user[1]}' : '',
        name: nativeString(values['Name']) ?? '',
        seat: seat is List && seat.isNotEmpty ? '${seat[0]}' : '',
        seatPath: seat is List && seat.length > 1 ? '${seat[1]}' : '',
        vtnr: nativeInt(values['VTNr']) ?? 0,
        tty: nativeString(values['TTY']) ?? '',
        display: nativeString(values['Display']) ?? '',
        remote: nativeBool(values['Remote']) ?? false,
        remoteHost: nativeString(values['RemoteHost']) ?? '',
        remoteUser: nativeString(values['RemoteUser']) ?? '',
        service: nativeString(values['Service']) ?? '',
        desktop: nativeString(values['Desktop']) ?? '',
        scope: nativeString(values['Scope']) ?? '',
        leader: nativeInt(values['Leader']) ?? 0,
        audit: nativeInt(values['Audit']) ?? 0,
        type: nativeString(values['Type']) ?? '',
        sessionClass: nativeString(values['Class']) ?? '',
        active: nativeBool(values['Active']) ?? false,
        state: nativeString(values['State']) ?? '',
        idleHint: nativeBool(values['IdleHint']) ?? false,
        idleSinceHint: _microseconds(nativeInt(values['IdleSinceHint'])),
        lockedHint: nativeBool(values['LockedHint']) ?? false,
        timestamp: _microseconds(nativeInt(values['Timestamp'])),
      );
    } on DBusMethodResponseException {
      return null;
    }
  }

  Future<void> terminateSeat(String id) async {
    final object = DBusRemoteObject(
      _bus.system,
      name: busName,
      path: DBusObjectPath('/org/freedesktop/login1/seat/$id'),
    );
    await object
        .callMethod('org.freedesktop.login1.Seat', 'Terminate', const []);
  }

  Future<void> activateSeatSession(String seatId, String sessionId) async {
    final object = DBusRemoteObject(
      _bus.system,
      name: busName,
      path: DBusObjectPath('/org/freedesktop/login1/seat/$seatId'),
    );
    await object.callMethod(
      'org.freedesktop.login1.Seat',
      'ActivateSession',
      [DBusString(sessionId)],
    );
  }

  Future<String?> _stringProperty(String name) async {
    try {
      final properties = await _manager.getAllProperties(interfaceName);
      return stringValue(properties[name]);
    } on DBusMethodResponseException {
      return null;
    }
  }

  Future<int> _intProperty(String name) async {
    try {
      final properties = await _manager.getAllProperties(interfaceName);
      return intValue(properties[name]) ?? 0;
    } on DBusMethodResponseException {
      return 0;
    }
  }

  Future<void> _call(
    String method, [
    Iterable<DBusValue> values = const [],
  ]) async {
    await _manager.callMethod(interfaceName, method, values);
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
    await _prepareForSleepController.close();
    await _prepareForShutdownController.close();
  }
}

DateTime? _microseconds(int? value) {
  if (value == null || value <= 0) return null;
  return DateTime.fromMicrosecondsSinceEpoch(value);
}
