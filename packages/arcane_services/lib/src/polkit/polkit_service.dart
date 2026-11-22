import 'dart:async';
import 'dart:io' as io;

import 'package:dbus/dbus.dart';

import '../core/arcane_bus.dart';
import '../core/arcane_exceptions.dart';
import '../core/dbus_values.dart';

class PolkitSubject {
  final String kind;
  final Map<String, Object?> details;

  const PolkitSubject({required this.kind, required this.details});

  factory PolkitSubject.unixProcess({
    required int pid,
    required int startTime,
  }) {
    return PolkitSubject(
      kind: 'unix-process',
      details: {'pid': pid, 'start-time': startTime},
    );
  }

  factory PolkitSubject.unixSession({required String sessionId}) {
    return PolkitSubject(
      kind: 'unix-session',
      details: {'session-id': sessionId},
    );
  }

  factory PolkitSubject.systemBusName({required String name}) {
    return PolkitSubject(
      kind: 'system-bus-name',
      details: {'name': name},
    );
  }

  static Future<PolkitSubject?> currentSession() async {
    final session = io.Platform.environment['XDG_SESSION_ID'];
    if (session == null || session.isEmpty) return null;
    return PolkitSubject.unixSession(sessionId: session);
  }

  static Future<PolkitSubject> current() async {
    final stat = await io.File('/proc/${io.pid}/stat').readAsString();
    final close = stat.lastIndexOf(')');
    final rest = stat.substring(close + 2).split(' ');
    return PolkitSubject.unixProcess(
      pid: io.pid,
      startTime: int.tryParse(rest.length > 19 ? rest[19] : '') ?? 0,
    );
  }

  DBusStruct toDBus() {
    final values = <String, DBusValue>{};
    for (final entry in details.entries) {
      final value = entry.value;
      values[entry.key] = switch (entry.key) {
        'pid' => DBusUint32(nativeInt(value) ?? 0),
        'start-time' => DBusUint64(nativeInt(value) ?? 0),
        _ => DBusString(value?.toString() ?? ''),
      };
    }
    return DBusStruct([DBusString(kind), DBusDict.stringVariant(values)]);
  }
}

class PolkitIdentity {
  final String kind;
  final Map<String, Object?> details;

  const PolkitIdentity({required this.kind, required this.details});

  factory PolkitIdentity.unixUser({required int uid}) {
    return PolkitIdentity(kind: 'unix-user', details: {'uid': uid});
  }

  factory PolkitIdentity.unixGroup({required int gid}) {
    return PolkitIdentity(kind: 'unix-group', details: {'gid': gid});
  }

  factory PolkitIdentity.unixSession({required String sessionId}) {
    return PolkitIdentity(
      kind: 'unix-session',
      details: {'session-id': sessionId},
    );
  }

  factory PolkitIdentity.fromDBus(DBusValue? value) {
    final unwrapped = unwrapVariant(value);
    if (unwrapped is! DBusStruct || unwrapped.children.length < 2) {
      return const PolkitIdentity(kind: 'unix-user', details: {});
    }
    return PolkitIdentity(
      kind: stringValue(unwrapped.children[0]) ?? 'unix-user',
      details: nativeMap(variantDictValue(unwrapped.children[1])),
    );
  }

  DBusStruct toDBus() {
    final values = <String, DBusValue>{};
    for (final entry in details.entries) {
      final value = entry.value;
      values[entry.key] = switch (entry.key) {
        'uid' => DBusUint32(nativeInt(value) ?? 0),
        'gid' => DBusUint32(nativeInt(value) ?? 0),
        _ => DBusString(value?.toString() ?? ''),
      };
    }
    return DBusStruct([DBusString(kind), DBusDict.stringVariant(values)]);
  }
}

class PolkitAuthorizationResult {
  final bool authorized;
  final bool challenge;
  final Map<String, String> details;

  const PolkitAuthorizationResult({
    required this.authorized,
    required this.challenge,
    this.details = const {},
  });
}

class PolkitActionDescription {
  final String actionId;
  final String description;
  final String message;
  final String vendorName;
  final String vendorUrl;
  final String iconName;
  final int implicitAny;
  final int implicitInactive;
  final int implicitActive;
  final Map<String, String> annotations;

  const PolkitActionDescription({
    required this.actionId,
    required this.description,
    required this.message,
    required this.vendorName,
    required this.vendorUrl,
    required this.iconName,
    required this.implicitAny,
    required this.implicitInactive,
    required this.implicitActive,
    this.annotations = const {},
  });
}

class PolkitAuthenticationRequest {
  final String actionId;
  final String message;
  final String iconName;
  final Map<String, String> details;
  final String cookie;
  final List<PolkitIdentity> identities;

  const PolkitAuthenticationRequest({
    required this.actionId,
    required this.message,
    required this.iconName,
    required this.details,
    required this.cookie,
    required this.identities,
  });
}

class PolkitService {
  PolkitService({ArcaneBus? bus}) : _bus = bus ?? ArcaneBus();

  static const busName = 'org.freedesktop.PolicyKit1';
  static const authorityInterface = 'org.freedesktop.PolicyKit1.Authority';
  static const agentInterface =
      'org.freedesktop.PolicyKit1.AuthenticationAgent';
  static const _authorityPath =
      DBusObjectPath.unchecked('/org/freedesktop/PolicyKit1/Authority');

  final ArcaneBus _bus;
  final StreamController<void> _changedController =
      StreamController<void>.broadcast();

  late final DBusRemoteObject _authority = DBusRemoteObject(
    _bus.system,
    name: busName,
    path: _authorityPath,
  );

  StreamSubscription<DBusSignal>? _subscription;
  StreamSubscription<bool>? _nameSubscription;
  bool _started = false;
  bool _available = false;

  Stream<void> get onChanged => _changedController.stream;

  bool get isAvailable => _available;

  String get objectPath => _authorityPath.value;

  DBusRemoteObject get rawObject => _authority;

  Future<void> start() async {
    if (_started) return;
    _started = true;
    _available = await _bus.hasSystemName(busName);
    _nameSubscription = _bus.watchSystemName(busName, (present) {
      _available = present;
    });
    _subscription = DBusRemoteObjectSignalStream(
      object: _authority,
      interface: authorityInterface,
      name: 'Changed',
    ).listen(
      (signal) => _changedController.add(null),
      onError: (Object error) {},
    );
  }

  Future<PolkitAuthorizationResult> checkAuthorization({
    required PolkitSubject subject,
    required String actionId,
    Map<String, String> details = const {},
    bool allowUserInteraction = false,
    String cancellationId = '',
  }) async {
    ensureServiceAvailable(_available, busName);
    final reply = await _authority.callMethod(
      authorityInterface,
      'CheckAuthorization',
      [
        subject.toDBus(),
        DBusString(actionId),
        _stringDict(details),
        DBusUint32(allowUserInteraction ? 1 : 0),
        DBusString(cancellationId),
      ],
      replySignature: DBusSignature('(bba{ss})'),
    );
    final value = reply.returnValues.isEmpty ? null : reply.returnValues.first;
    final unwrapped = unwrapVariant(value);
    if (unwrapped is! DBusStruct || unwrapped.children.length < 3) {
      return const PolkitAuthorizationResult(
        authorized: false,
        challenge: false,
      );
    }
    return PolkitAuthorizationResult(
      authorized: boolValue(unwrapped.children[0]) ?? false,
      challenge: boolValue(unwrapped.children[1]) ?? false,
      details: _readStringDict(unwrapped.children[2]),
    );
  }

  Future<void> cancelCheckAuthorization(String cancellationId) async {
    ensureServiceAvailable(_available, busName);
    await _authority.callMethod(
      authorityInterface,
      'CancelCheckAuthorization',
      [DBusString(cancellationId)],
    );
  }

  Future<List<PolkitActionDescription>> enumerateActions({
    String locale = 'en_US.UTF-8',
  }) async {
    if (!_available) return const [];
    final reply = await _authority.callMethod(
      authorityInterface,
      'EnumerateActions',
      [DBusString(locale)],
      replySignature: DBusSignature('a(ssssssuuua{ss})'),
    );
    final value = reply.returnValues.isEmpty ? null : reply.returnValues.first;
    if (value is! DBusArray) return const [];
    return value.children.whereType<DBusStruct>().map((entry) {
      final children = entry.children;
      String text(int index) =>
          children.length > index ? stringValue(children[index]) ?? '' : '';
      int number(int index) =>
          children.length > index ? intValue(children[index]) ?? 0 : 0;
      return PolkitActionDescription(
        actionId: text(0),
        description: text(1),
        message: text(2),
        vendorName: text(3),
        vendorUrl: text(4),
        iconName: text(5),
        implicitAny: number(6),
        implicitInactive: number(7),
        implicitActive: number(8),
        annotations:
            children.length > 9 ? _readStringDict(children[9]) : const {},
      );
    }).toList();
  }

  Future<void> registerAuthenticationAgent({
    required PolkitSubject subject,
    required String locale,
    required String objectPath,
  }) async {
    ensureServiceAvailable(_available, busName);
    await _authority.callMethod(
      authorityInterface,
      'RegisterAuthenticationAgent',
      [
        subject.toDBus(),
        DBusString(locale),
        DBusString(objectPath),
      ],
    );
  }

  Future<void> unregisterAuthenticationAgent({
    required PolkitSubject subject,
    required String objectPath,
  }) async {
    ensureServiceAvailable(_available, busName);
    await _authority.callMethod(
      authorityInterface,
      'UnregisterAuthenticationAgent',
      [subject.toDBus(), DBusString(objectPath)],
    );
  }

  Future<void> authenticationAgentResponse({
    required String cookie,
    required PolkitIdentity identity,
  }) async {
    ensureServiceAvailable(_available, busName);
    await _authority.callMethod(
      authorityInterface,
      'AuthenticationAgentResponse',
      [DBusString(cookie), identity.toDBus()],
    );
  }

  Future<void> authenticationAgentResponse2({
    required int uid,
    required String cookie,
    required PolkitIdentity identity,
  }) async {
    ensureServiceAvailable(_available, busName);
    await _authority.callMethod(
      authorityInterface,
      'AuthenticationAgentResponse2',
      [DBusUint32(uid), DBusString(cookie), identity.toDBus()],
    );
  }

  Future<void> authenticationAgentResponse3({
    required String cookie,
    required PolkitIdentity identity,
    required PolkitSubject subject,
  }) async {
    ensureServiceAvailable(_available, busName);
    await _authority.callMethod(
      authorityInterface,
      'AuthenticationAgentResponse3',
      [DBusString(cookie), identity.toDBus(), subject.toDBus()],
    );
  }

  Future<Map<String, Object?>> get properties async {
    if (!_available) return const {};
    try {
      return nativeMap(
        await _authority.getAllProperties(authorityInterface),
      );
    } on DBusMethodResponseException {
      return const {};
    }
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
    await _changedController.close();
  }
}

DBusDict _stringDict(Map<String, String> values) {
  return DBusDict(
    DBusSignature('s'),
    DBusSignature('s'),
    values.map(
      (key, value) => MapEntry(DBusString(key), DBusString(value)),
    ),
  );
}

Map<String, String> _readStringDict(DBusValue? value) {
  final unwrapped = unwrapVariant(value);
  if (unwrapped is! DBusDict) return const {};
  return unwrapped.children.map(
    (key, child) => MapEntry(key.asString(), child.asString()),
  );
}
