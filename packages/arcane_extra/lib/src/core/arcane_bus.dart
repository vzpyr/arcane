import 'package:dbus/dbus.dart';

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

  Future<bool> _hasName(DBusClient client, String name) async {
    try {
      return await client.nameHasOwner(name);
    } catch (_) {
      return false;
    }
  }

  Future<void> close() async {
    await _system?.close();
    await _session?.close();
    _system = null;
    _session = null;
  }
}
