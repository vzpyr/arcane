import 'dart:async';

import 'package:dbus/dbus.dart';

import '../core/arcane_bus.dart';
import '../core/arcane_exceptions.dart';
import '../core/dbus_values.dart';
import 'notification_models.dart';

class NotificationClient {
  NotificationClient({ArcaneBus? bus}) : _bus = bus ?? ArcaneBus();

  static const interfaceName = 'org.freedesktop.Notifications';
  static const objectPath = '/org/freedesktop/Notifications';
  static const _objectPath =
      DBusObjectPath.unchecked('/org/freedesktop/Notifications');

  final ArcaneBus _bus;
  final StreamController<NotificationActionInvoked> _actionController =
      StreamController<NotificationActionInvoked>.broadcast();
  final StreamController<NotificationClosed> _closedController =
      StreamController<NotificationClosed>.broadcast();

  StreamSubscription<DBusSignal>? _actionSubscription;
  StreamSubscription<DBusSignal>? _closedSubscription;
  StreamSubscription<bool>? _nameSubscription;
  bool _available = false;
  bool _started = false;

  DBusRemoteObject get _object => DBusRemoteObject(
        _bus.session,
        name: interfaceName,
        path: _objectPath,
      );

  bool get isAvailable => _available;

  Future<void> start() async {
    if (_started) return;
    _started = true;
    _available = await _bus.hasSessionName(interfaceName);
    _nameSubscription = _bus.watchSessionName(interfaceName, (present) {
      _available = present;
    });
  }

  Future<void> _ensure() async {
    if (_available) return;
    _available = await _bus.hasSessionName(interfaceName);
    ensureServiceAvailable(_available, interfaceName);
  }

  Stream<NotificationActionInvoked> get onActionInvoked {
    _actionSubscription ??= DBusRemoteObjectSignalStream(
      object: _object,
      interface: interfaceName,
      name: 'ActionInvoked',
    ).listen((signal) {
      if (signal.values.length < 2) return;
      _actionController.add(
        NotificationActionInvoked(
          id: intValue(signal.values[0]) ?? 0,
          actionKey: stringValue(signal.values[1]) ?? '',
        ),
      );
    });
    return _actionController.stream;
  }

  Stream<NotificationClosed> get onClosed {
    _closedSubscription ??= DBusRemoteObjectSignalStream(
      object: _object,
      interface: interfaceName,
      name: 'NotificationClosed',
    ).listen((signal) {
      if (signal.values.length < 2) return;
      _closedController.add(
        NotificationClosed(
          id: intValue(signal.values[0]) ?? 0,
          reason: notificationCloseReasonFromValue(
            intValue(signal.values[1]) ?? 4,
          ),
        ),
      );
    });
    return _closedController.stream;
  }

  Future<List<String>> getCapabilities() async {
    await _ensure();
    final result = await _object.callMethod(
      interfaceName,
      'GetCapabilities',
      const [],
      replySignature: DBusSignature('as'),
    );
    if (result.returnValues.isEmpty) return const [];
    return stringListValue(result.returnValues.first);
  }

  Future<NotificationServerInfo> getServerInformation() async {
    await _ensure();
    final result = await _object.callMethod(
      interfaceName,
      'GetServerInformation',
      const [],
      replySignature: DBusSignature('ssss'),
    );
    final values = result.returnValues;
    return NotificationServerInfo(
      name: values.isNotEmpty ? stringValue(values[0]) ?? '' : '',
      vendor: values.length > 1 ? stringValue(values[1]) ?? '' : '',
      version: values.length > 2 ? stringValue(values[2]) ?? '' : '',
      specVersion: values.length > 3 ? stringValue(values[3]) ?? '' : '',
    );
  }

  Future<int> notify({
    required String appName,
    required String summary,
    String body = '',
    String appIcon = '',
    List<NotificationAction> actions = const [],
    NotificationUrgency? urgency,
    String? category,
    String? desktopEntry,
    bool? resident,
    bool? transient,
    String? imagePath,
    String? sound,
    int? x,
    int? y,
    int? senderPid,
    Map<String, Object?> hints = const {},
    Duration? expireTimeout,
    int replacesId = 0,
  }) async {
    await _ensure();
    final hintValues = <String, DBusValue>{};
    if (urgency != null) {
      hintValues['urgency'] = DBusByte(notificationUrgencyToValue(urgency));
    }
    if (category != null) hintValues['category'] = DBusString(category);
    if (desktopEntry != null) {
      hintValues['desktop-entry'] = DBusString(desktopEntry);
    }
    if (resident != null) hintValues['resident'] = DBusBoolean(resident);
    if (transient != null) hintValues['transient'] = DBusBoolean(transient);
    if (imagePath != null) hintValues['image-path'] = DBusString(imagePath);
    if (sound != null) hintValues['sound-name'] = DBusString(sound);
    if (x != null) hintValues['x'] = DBusInt32(x);
    if (y != null) hintValues['y'] = DBusInt32(y);
    if (senderPid != null) hintValues['sender-pid'] = DBusInt32(senderPid);
    for (final entry in hints.entries) {
      hintValues[entry.key] = dbusValueFromObject(entry.value);
    }
    final flatActions = <String>[];
    for (final action in actions) {
      flatActions
        ..add(action.key)
        ..add(action.label);
    }
    final result = await _object.callMethod(
      interfaceName,
      'Notify',
      [
        DBusString(appName),
        DBusUint32(replacesId),
        DBusString(appIcon),
        DBusString(summary),
        DBusString(body),
        DBusArray.string(flatActions),
        DBusDict.stringVariant(hintValues),
        DBusInt32(expireTimeout?.inMilliseconds ?? -1),
      ],
      replySignature: DBusSignature('u'),
    );
    return result.returnValues.isEmpty
        ? 0
        : intValue(result.returnValues.first) ?? 0;
  }

  Future<void> close(int id) async {
    await _ensure();
    await _object.callMethod(
      interfaceName,
      'CloseNotification',
      [DBusUint32(id)],
    );
  }

  Future<void> dispose() async {
    await _nameSubscription?.cancel();
    await _actionSubscription?.cancel();
    await _closedSubscription?.cancel();
    await _actionController.close();
    await _closedController.close();
  }
}
