import 'dart:async';
import 'dart:io';

import 'package:dbus/dbus.dart';

import '../core/arcane_bus.dart';
import '../core/dbus_values.dart';

class RtkitLimits {
  final int maxRealtimePriority;
  final int minNiceLevel;
  final int rtTimeUSecMax;

  const RtkitLimits({
    required this.maxRealtimePriority,
    required this.minNiceLevel,
    required this.rtTimeUSecMax,
  });

  const RtkitLimits.empty()
      : maxRealtimePriority = 0,
        minNiceLevel = 0,
        rtTimeUSecMax = 0;
}

class RtkitService {
  RtkitService({ArcaneBus? bus}) : _bus = bus ?? ArcaneBus();

  static const busName = 'org.freedesktop.RealtimeKit1';
  static const interfaceName = 'org.freedesktop.RealtimeKit1';
  static const _objectPath =
      DBusObjectPath.unchecked('/org/freedesktop/RealtimeKit1');

  final ArcaneBus _bus;

  late final DBusRemoteObject _object = DBusRemoteObject(
    _bus.system,
    name: busName,
    path: _objectPath,
  );

  RtkitLimits _limits = const RtkitLimits.empty();
  bool _started = false;

  RtkitLimits get limits => _limits;

  int get maxRealtimePriority => _limits.maxRealtimePriority;

  int get minNiceLevel => _limits.minNiceLevel;

  int get rtTimeUSecMax => _limits.rtTimeUSecMax;

  int get processId => pid;

  String get objectPath => _objectPath.value;

  DBusRemoteObject get rawObject => _object;

  Future<bool> get isAvailable => _bus.hasSystemName(busName);

  Future<void> start() async {
    if (_started) return;
    _started = true;
    await refresh();
  }

  Future<void> refresh() async {
    try {
      final properties = await _object.getAllProperties(interfaceName);
      _limits = RtkitLimits(
        maxRealtimePriority: intValue(properties['MaxRealtimePriority']) ?? 0,
        minNiceLevel: intValue(properties['MinNiceLevel']) ?? 0,
        rtTimeUSecMax: intValue(properties['RTTimeUSecMax']) ?? 0,
      );
    } on Exception {
      _limits = const RtkitLimits.empty();
    }
  }

  Future<List<int>> threadIds() async {
    final directory = Directory('/proc/self/task');
    try {
      return await directory
          .list()
          .map((entity) => int.tryParse(entity.path.split('/').last))
          .where((id) => id != null)
          .map((id) => id!)
          .toList();
    } on FileSystemException {
      return const [];
    }
  }

  Future<void> makeThreadRealtime(int threadId, int priority) =>
      _object.callMethod(
        interfaceName,
        'MakeThreadRealtime',
        [DBusUint64(threadId), DBusUint32(priority)],
      );

  Future<void> makeThreadHighPriority(int threadId, int priority) =>
      _object.callMethod(
        interfaceName,
        'MakeThreadHighPriority',
        [DBusUint64(threadId), DBusInt32(priority)],
      );

  Future<void> makeThreadRealtimeWithPid(
    int processId,
    int threadId,
    int priority,
  ) =>
      _object.callMethod(
        interfaceName,
        'MakeThreadRealtimeWithPID',
        [DBusUint64(processId), DBusUint64(threadId), DBusUint32(priority)],
      );

  Future<void> makeThreadHighPriorityWithPid(
    int processId,
    int threadId,
    int priority,
  ) =>
      _object.callMethod(
        interfaceName,
        'MakeThreadHighPriorityWithPID',
        [DBusUint64(processId), DBusUint64(threadId), DBusInt32(priority)],
      );

  Future<void> makeMainThreadRealtime(int priority) =>
      makeThreadRealtime(pid, priority);

  Future<void> makeMainThreadHighPriority(int priority) =>
      makeThreadHighPriority(pid, priority);

  Future<void> resetAll() =>
      _object.callMethod(interfaceName, 'ResetAll', const []);

  Future<void> resetKnown() =>
      _object.callMethod(interfaceName, 'ResetKnown', const []);

  Future<void> suspend() =>
      _object.callMethod(interfaceName, 'Suspend', const []);

  Future<void> resume() =>
      _object.callMethod(interfaceName, 'Resume', const []);

  Future<void> stop() async {
    _started = false;
  }

  Future<void> dispose() => stop();
}

class RtkitException implements Exception {
  final String message;

  const RtkitException(this.message);

  @override
  String toString() => 'RtkitException: $message';
}
