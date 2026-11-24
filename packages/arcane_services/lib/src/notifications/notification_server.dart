import 'dart:async';

import 'package:dbus/dbus.dart';

import '../core/arcane_bus.dart';
import '../core/arcane_exceptions.dart';
import '../core/dbus_values.dart';
import 'notification_models.dart';

const _notificationsInterface = 'org.freedesktop.Notifications';
const _notificationsPath =
    DBusObjectPath.unchecked('/org/freedesktop/Notifications');

class _NotificationsObject extends DBusObject {
  _NotificationsObject(this._server) : super(_notificationsPath);

  final NotificationServer _server;

  @override
  List<DBusIntrospectInterface> introspect() {
    return [
      DBusIntrospectInterface(
        _notificationsInterface,
        methods: [
          DBusIntrospectMethod(
            'GetCapabilities',
            args: [
              DBusIntrospectArgument(
                DBusSignature('as'),
                DBusArgumentDirection.out,
                name: 'capabilities',
              ),
            ],
          ),
          DBusIntrospectMethod(
            'Notify',
            args: [
              DBusIntrospectArgument(
                DBusSignature('s'),
                DBusArgumentDirection.in_,
                name: 'app_name',
              ),
              DBusIntrospectArgument(
                DBusSignature('u'),
                DBusArgumentDirection.in_,
                name: 'replaces_id',
              ),
              DBusIntrospectArgument(
                DBusSignature('s'),
                DBusArgumentDirection.in_,
                name: 'app_icon',
              ),
              DBusIntrospectArgument(
                DBusSignature('s'),
                DBusArgumentDirection.in_,
                name: 'summary',
              ),
              DBusIntrospectArgument(
                DBusSignature('s'),
                DBusArgumentDirection.in_,
                name: 'body',
              ),
              DBusIntrospectArgument(
                DBusSignature('as'),
                DBusArgumentDirection.in_,
                name: 'actions',
              ),
              DBusIntrospectArgument(
                DBusSignature('a{sv}'),
                DBusArgumentDirection.in_,
                name: 'hints',
              ),
              DBusIntrospectArgument(
                DBusSignature('i'),
                DBusArgumentDirection.in_,
                name: 'expire_timeout',
              ),
              DBusIntrospectArgument(
                DBusSignature('u'),
                DBusArgumentDirection.out,
                name: 'id',
              ),
            ],
          ),
          DBusIntrospectMethod(
            'CloseNotification',
            args: [
              DBusIntrospectArgument(
                DBusSignature('u'),
                DBusArgumentDirection.in_,
                name: 'id',
              ),
            ],
          ),
          DBusIntrospectMethod(
            'GetServerInformation',
            args: [
              DBusIntrospectArgument(
                DBusSignature('s'),
                DBusArgumentDirection.out,
                name: 'name',
              ),
              DBusIntrospectArgument(
                DBusSignature('s'),
                DBusArgumentDirection.out,
                name: 'vendor',
              ),
              DBusIntrospectArgument(
                DBusSignature('s'),
                DBusArgumentDirection.out,
                name: 'version',
              ),
              DBusIntrospectArgument(
                DBusSignature('s'),
                DBusArgumentDirection.out,
                name: 'spec_version',
              ),
            ],
          ),
        ],
        signals: [
          DBusIntrospectSignal(
            'NotificationClosed',
            args: [
              DBusIntrospectArgument(
                DBusSignature('u'),
                DBusArgumentDirection.out,
                name: 'id',
              ),
              DBusIntrospectArgument(
                DBusSignature('u'),
                DBusArgumentDirection.out,
                name: 'reason',
              ),
            ],
          ),
          DBusIntrospectSignal(
            'ActionInvoked',
            args: [
              DBusIntrospectArgument(
                DBusSignature('u'),
                DBusArgumentDirection.out,
                name: 'id',
              ),
              DBusIntrospectArgument(
                DBusSignature('s'),
                DBusArgumentDirection.out,
                name: 'action_key',
              ),
            ],
          ),
          DBusIntrospectSignal(
            'ActivationToken',
            args: [
              DBusIntrospectArgument(
                DBusSignature('u'),
                DBusArgumentDirection.out,
                name: 'id',
              ),
              DBusIntrospectArgument(
                DBusSignature('s'),
                DBusArgumentDirection.out,
                name: 'activation_token',
              ),
            ],
          ),
        ],
      ),
    ];
  }

  @override
  Future<DBusMethodResponse> handleMethodCall(DBusMethodCall call) async {
    if (call.interface != _notificationsInterface) {
      return DBusMethodErrorResponse.unknownInterface();
    }
    switch (call.name) {
      case 'GetCapabilities':
        return DBusMethodSuccessResponse([
          DBusArray.string(_server.capabilities),
        ]);
      case 'Notify':
        final id = _server._notify(
          appName: call.values[0].asString(),
          replacesId: call.values[1].asUint32(),
          appIcon: call.values[2].asString(),
          summary: call.values[3].asString(),
          body: call.values[4].asString(),
          actions: call.values[5].asStringArray().toList(),
          hints: call.values[6].asStringVariantDict(),
          expireTimeout: call.values[7].asInt32(),
        );
        return DBusMethodSuccessResponse([DBusUint32(id)]);
      case 'CloseNotification':
        await _server.close(
          call.values[0].asUint32(),
          reason: NotificationCloseReason.closed,
        );
        return DBusMethodSuccessResponse();
      case 'GetServerInformation':
        final info = _server.serverInfo;
        return DBusMethodSuccessResponse([
          DBusString(info.name),
          DBusString(info.vendor),
          DBusString(info.version),
          DBusString(info.specVersion),
        ]);
      default:
        return DBusMethodErrorResponse.unknownMethod();
    }
  }

  @override
  Future<DBusMethodResponse> getAllProperties(String interface) async {
    if (interface != _notificationsInterface) {
      return DBusMethodErrorResponse.unknownInterface();
    }
    return DBusGetAllPropertiesResponse({});
  }
}

class NotificationServer {
  NotificationServer({
    ArcaneBus? bus,
    Duration? defaultExpireTimeout = const Duration(seconds: 5),
    List<String> capabilities = const [
      'body',
      'body-markup',
      'icon-static',
      'actions',
      'persistence',
    ],
    NotificationServerInfo serverInfo = const NotificationServerInfo(
      name: 'Arcane',
      vendor: 'Arcane',
      version: '1.0',
      specVersion: '1.2',
    ),
  })  : _bus = bus ?? ArcaneBus(),
        _defaultExpireTimeout = defaultExpireTimeout,
        _capabilities = List.unmodifiable(capabilities),
        _serverInfo = serverInfo;

  final ArcaneBus _bus;
  final Duration? _defaultExpireTimeout;
  final List<String> _capabilities;
  final NotificationServerInfo _serverInfo;
  late final _NotificationsObject _object = _NotificationsObject(this);
  final Map<int, Notification> _notifications = {};
  final Map<int, Timer> _timers = {};
  final StreamController<Notification> _notificationController =
      StreamController<Notification>.broadcast();
  final StreamController<List<Notification>> _notificationsController =
      StreamController<List<Notification>>.broadcast();
  final StreamController<NotificationClosed> _closedController =
      StreamController<NotificationClosed>.broadcast();
  final StreamController<NotificationActionInvoked> _actionController =
      StreamController<NotificationActionInvoked>.broadcast();
  final StreamController<NotificationReplied> _replyController =
      StreamController<NotificationReplied>.broadcast();

  int _nextId = 1;
  bool _started = false;

  DBusClient get client => _bus.session;

  bool get isStarted => _started;

  List<String> get capabilities => _capabilities;

  NotificationServerInfo get serverInfo => _serverInfo;

  List<Notification> get notifications {
    final result = _notifications.values.toList();
    result.sort((a, b) => a.timestamp.compareTo(b.timestamp));
    return List.unmodifiable(result);
  }

  Stream<Notification> get onNotification => _notificationController.stream;

  Stream<List<Notification>> get onNotificationsChanged =>
      _notificationsController.stream;

  Stream<NotificationClosed> get onClosed => _closedController.stream;

  Stream<NotificationReplied> get onReplied => _replyController.stream;

  Stream<NotificationActionInvoked> get onActionInvoked =>
      _actionController.stream;

  bool get isAvailable => _started;

  String get objectPath => _notificationsPath.value;

  DBusObject get rawObject => _object;

  Future<void> start({bool replaceExisting = false}) async {
    if (_started) return;
    final flags = <DBusRequestNameFlag>{
      DBusRequestNameFlag.doNotQueue,
      if (replaceExisting) DBusRequestNameFlag.replaceExisting,
    };
    DBusRequestNameReply reply;
    try {
      reply = await client.requestName(
        _notificationsInterface,
        flags: flags,
      );
    } on DBusServiceUnknownException catch (error) {
      throw ArcaneServiceUnavailableException(
        _notificationsInterface,
        cause: error,
      );
    } on DBusClosedException catch (error) {
      throw ArcaneServiceUnavailableException(
        _notificationsInterface,
        cause: error,
      );
    } on DBusMethodResponseException catch (error) {
      throw ArcaneServiceConflictException(
        _notificationsInterface,
        message: 'Could not acquire the notification bus name: '
            '${error.errorName}',
        cause: error,
      );
    }
    if (reply == DBusRequestNameReply.exists) {
      throw const ArcaneServiceConflictException(
        _notificationsInterface,
        message: 'Another notification server already owns '
            'org.freedesktop.Notifications',
      );
    }
    if (reply == DBusRequestNameReply.inQueue) {
      throw const ArcaneServiceConflictException(
        _notificationsInterface,
        message: 'Another notification server owns '
            'org.freedesktop.Notifications',
      );
    }
    try {
      await client.registerObject(_object);
    } catch (error) {
      await client.releaseName(_notificationsInterface);
      throw ArcaneServiceConflictException(
        _notificationsInterface,
        message: 'Could not register the notification object',
        cause: error,
      );
    }
    _started = true;
  }

  int _notify({
    required String appName,
    required int replacesId,
    required String appIcon,
    required String summary,
    required String body,
    required List<String> actions,
    required Map<String, DBusValue> hints,
    required int expireTimeout,
  }) {
    final notificationActions = <NotificationAction>[];
    for (var index = 0; index + 1 < actions.length; index += 2) {
      notificationActions.add(
        NotificationAction(
          key: actions[index],
          label: actions[index + 1],
        ),
      );
    }
    final nativeHints = nativeMap(hints);
    final image =
        NotificationImage.fromNative(nativeValue(hints['image-data'])) ??
            NotificationImage.fromNative(nativeValue(hints['icon_data']));
    final resident = boolValue(hints['resident']) ?? false;
    final transient = boolValue(hints['transient']) ?? false;
    final id = replacesId != 0 && _notifications.containsKey(replacesId)
        ? replacesId
        : _nextId++;
    _timers.remove(id)?.cancel();
    final notification = Notification(
      id: id,
      appName: appName,
      appIcon: appIcon,
      summary: summary,
      body: body,
      actions: List.unmodifiable(notificationActions),
      hints: Map.unmodifiable(nativeHints),
      expireTimeout: expireTimeout,
      timestamp: DateTime.now(),
      urgency: notificationUrgencyFromValue(
        nativeValue(hints['urgency']),
      ),
      category: stringValue(hints['category']),
      desktopEntry: stringValue(hints['desktop-entry']),
      resident: resident,
      transient: transient,
      image: image,
      imagePath: stringValue(hints['image-path']) ??
          stringValue(hints['image_path']) ??
          stringValue(hints['icon-name']),
      sound: stringValue(hints['sound-name']) ?? stringValue(hints['sound']),
      senderPid: intValue(hints['sender-pid']),
      replacesId: replacesId == 0 ? null : replacesId,
    );
    _notifications[id] = notification;
    _notificationController.add(notification);
    _emitNotifications();
    _scheduleExpiry(notification);
    return id;
  }

  void _scheduleExpiry(Notification notification) {
    if (notification.resident) return;
    if (notification.expireTimeout == 0) return;
    final timeout = notification.expireTimeout > 0
        ? Duration(milliseconds: notification.expireTimeout)
        : _defaultExpireTimeout;
    if (timeout == null) return;
    _timers[notification.id] = Timer(
      timeout,
      () => close(
        notification.id,
        reason: NotificationCloseReason.expired,
      ),
    );
  }

  Future<bool> close(
    int id, {
    NotificationCloseReason reason = NotificationCloseReason.closed,
  }) async {
    final notification = _notifications.remove(id);
    _timers.remove(id)?.cancel();
    if (notification == null) return false;
    final reasonValue = switch (reason) {
      NotificationCloseReason.expired => 1,
      NotificationCloseReason.dismissed => 2,
      NotificationCloseReason.closed => 3,
      NotificationCloseReason.undefined => 4,
      NotificationCloseReason.unknown => 4,
    };
    if (_started) {
      await _object.emitSignal(
        _notificationsInterface,
        'NotificationClosed',
        [DBusUint32(id), DBusUint32(reasonValue)],
      );
    }
    final closed = NotificationClosed(id: id, reason: reason);
    _closedController.add(closed);
    _emitNotifications();
    return true;
  }

  Future<void> invokeAction(int id, String actionKey) async {
    final notification = _notifications[id];
    if (_started) {
      await _object.emitSignal(
        _notificationsInterface,
        'ActionInvoked',
        [DBusUint32(id), DBusString(actionKey)],
      );
    }
    _actionController.add(
      NotificationActionInvoked(id: id, actionKey: actionKey),
    );
    if (notification != null && !notification.resident) {
      await close(id, reason: NotificationCloseReason.dismissed);
    }
  }

  Future<void> reply(int id, String text) async {
    final notification = _notifications[id];
    if (!_started) return;
    await _object.emitSignal(
      _notificationsInterface,
      'NotificationReplied',
      [DBusUint32(id), DBusString(text)],
    );
    _replyController.add(NotificationReplied(id: id, text: text));
    if (notification != null && !notification.resident) {
      await close(id, reason: NotificationCloseReason.dismissed);
    }
  }

  Future<void> emitActivationToken(int id, String token) async {
    if (!_started) return;
    await _object.emitSignal(
      _notificationsInterface,
      'ActivationToken',
      [DBusUint32(id), DBusString(token)],
    );
  }

  void _emitNotifications() {
    if (!_notificationsController.isClosed) {
      _notificationsController.add(notifications);
    }
  }

  Future<void> stop() async {
    if (!_started) return;
    for (final id in _notifications.keys.toList()) {
      await close(id, reason: NotificationCloseReason.undefined);
    }
    for (final timer in _timers.values) {
      timer.cancel();
    }
    _timers.clear();
    _started = false;
    await client.unregisterObject(_object);
    await client.releaseName(_notificationsInterface);
  }

  Future<void> dispose() async {
    await stop();
    await _notificationController.close();
    await _notificationsController.close();
    await _closedController.close();
    await _actionController.close();
    await _replyController.close();
  }
}
