import 'dart:async';

import 'package:dbus/dbus.dart';

import 'arcane_exceptions.dart';

class ArcaneBus {
  ArcaneBus({DBusClient? system, DBusClient? session})
      : _system = system,
        _session = session;

  DBusClient? _system;
  DBusClient? _session;

  DBusClient get system => _system ??= DBusClient.system();

  DBusClient get session => _session ??= DBusClient.session();

  Future<bool> hasSystemName(String name) => _hasName(system, name);

  Future<bool> hasSessionName(String name) => _hasName(session, name);

  Future<void> requireSystemName(String name) async {
    if (!await hasSystemName(name)) {
      throw ArcaneServiceUnavailableException(name);
    }
  }

  Future<void> requireSessionName(String name) async {
    if (!await hasSessionName(name)) {
      throw ArcaneServiceUnavailableException(name);
    }
  }

  Future<bool> _hasName(DBusClient client, String name) async {
    try {
      return await client.nameHasOwner(name);
    } catch (_) {
      return false;
    }
  }

  StreamSubscription<bool> watchSystemName(
    String name,
    void Function(bool present) onChange,
  ) {
    return watchNameOwner(system, name, onChange);
  }

  StreamSubscription<bool> watchSessionName(
    String name,
    void Function(bool present) onChange,
  ) {
    return watchNameOwner(session, name, onChange);
  }

  Future<void> close() async {
    await _system?.close();
    await _session?.close();
    _system = null;
    _session = null;
  }
}

StreamSubscription<bool> watchNameOwner(
  DBusClient client,
  String name,
  void Function(bool present) onChange,
) {
  return DBusSignalStream(
    client,
    sender: 'org.freedesktop.DBus',
    path: const DBusObjectPath.unchecked('/org/freedesktop/DBus'),
    interface: 'org.freedesktop.DBus',
    name: 'NameOwnerChanged',
  )
      .where(
        (signal) =>
            signal.values.isNotEmpty && _asString(signal.values.first) == name,
      )
      .map(
        (signal) =>
            signal.values.length > 2 &&
            (_asString(signal.values[2]) ?? '').isNotEmpty,
      )
      .distinct()
      .listen(onChange, onError: (Object error) {});
}

String? _asString(DBusValue value) {
  final unwrapped = value is DBusVariant ? value.value : value;
  return unwrapped is DBusString ? unwrapped.value : null;
}
