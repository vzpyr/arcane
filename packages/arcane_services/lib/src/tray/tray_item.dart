import 'dart:async';

import 'package:dbus/dbus.dart';

import '../core/arcane_bus.dart';
import '../core/dbus_values.dart';
import 'tray_models.dart';

class TrayItem {
  TrayItem({
    required ArcaneBus bus,
    required this.busName,
    required this.path,
  })  : _bus = bus,
        _object = DBusRemoteObject(
          bus.session,
          name: busName,
          path: DBusObjectPath(path),
        );

  static const interfaceName = 'org.kde.StatusNotifierItem';

  final ArcaneBus _bus;
  final String busName;
  final String path;
  final DBusRemoteObject _object;

  String get objectPath => path;

  DBusRemoteObject get rawObject => _object;
  final StreamController<TrayItemInfo> _controller =
      StreamController<TrayItemInfo>.broadcast();
  final List<StreamSubscription<DBusSignal>> _subscriptions = [];

  StreamSubscription<DBusPropertiesChangedSignal>? _propertiesSubscription;
  TrayMenu? _menu;
  TrayItemInfo? _info;
  bool _refreshing = false;
  bool _pendingRefresh = false;
  bool _disposed = false;

  TrayItemInfo? get info => _info;

  TrayMenu? get menu => _menu;

  Stream<TrayItemInfo> get onChanged => _controller.stream;

  Future<void> start() async {
    _propertiesSubscription =
        _object.propertiesChanged.listen((signal) => _scheduleRefresh());
    for (final name in const [
      'NewTitle',
      'NewIcon',
      'NewAttentionIcon',
      'NewOverlayIcon',
      'NewToolTip',
      'NewStatus',
      'NewMenu',
    ]) {
      _subscriptions.add(
        DBusRemoteObjectSignalStream(
          object: _object,
          interface: interfaceName,
          name: name,
        ).listen((signal) => _scheduleRefresh()),
      );
    }
    await refresh();
  }

  Future<void> refresh() async {
    if (_disposed) return;
    final values = nativeMap(await _object.getAllProperties(interfaceName));
    final info = TrayItemInfo.fromNative(values);
    _info = info;
    if (info.menuPath != _menu?.path) {
      await _menu?.dispose();
      _menu = null;
      final menuPath = info.menuPath;
      if (menuPath != null && menuPath.isNotEmpty) {
        final menu = TrayMenu(
          bus: _bus,
          busName: busName,
          path: menuPath,
        );
        try {
          await menu.start();
          _menu = menu;
        } catch (_) {
          await menu.dispose();
        }
      }
    }
    if (!_controller.isClosed) _controller.add(info);
  }

  void _scheduleRefresh() {
    if (_disposed) return;
    _pendingRefresh = true;
    if (_refreshing) return;
    _runScheduledRefresh();
  }

  Future<void> _runScheduledRefresh() async {
    _refreshing = true;
    while (_pendingRefresh && !_disposed) {
      _pendingRefresh = false;
      try {
        await refresh();
      } on DBusMethodResponseException {
        _pendingRefresh = false;
      }
    }
    _refreshing = false;
  }

  Future<void> _call(String method,
      [Iterable<DBusValue> values = const []]) async {
    await _object.callMethod(interfaceName, method, values);
    _scheduleRefresh();
  }

  Future<void> activate({int x = 0, int y = 0}) =>
      _call('Activate', [DBusInt32(x), DBusInt32(y)]);

  Future<void> secondaryActivate({int x = 0, int y = 0}) =>
      _call('SecondaryActivate', [DBusInt32(x), DBusInt32(y)]);

  Future<void> contextMenu({int x = 0, int y = 0}) =>
      _call('ContextMenu', [DBusInt32(x), DBusInt32(y)]);

  Future<void> scroll(int delta, {String orientation = 'vertical'}) =>
      _call('Scroll', [DBusInt32(delta), DBusString(orientation)]);

  Future<void> provideXdgActivationToken(String token) =>
      _call('ProvideXdgActivationToken', [DBusString(token)]);

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _propertiesSubscription?.cancel();
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    await _menu?.dispose();
    await _controller.close();
  }
}

class TrayMenu {
  TrayMenu({
    required ArcaneBus bus,
    required this.busName,
    required this.path,
  }) : _object = DBusRemoteObject(
          bus.session,
          name: busName,
          path: DBusObjectPath(path),
        );

  static const interfaceName = 'com.canonical.dbusmenu';

  final String busName;
  final String path;
  final DBusRemoteObject _object;

  String get objectPath => path;

  DBusRemoteObject get rawObject => _object;
  final StreamController<TrayMenuEntry?> _controller =
      StreamController<TrayMenuEntry?>.broadcast();
  final StreamController<int> _layoutUpdatedController =
      StreamController<int>.broadcast();
  final StreamController<TrayItemActivationRequest>
      _activationRequestedController =
      StreamController<TrayItemActivationRequest>.broadcast();
  final StreamController<TrayMenuPropertiesUpdate>
      _propertiesUpdatedController =
      StreamController<TrayMenuPropertiesUpdate>.broadcast();
  final List<StreamSubscription<DBusSignal>> _subscriptions = [];

  TrayMenuEntry? _root;
  int _revision = 0;
  bool _refreshing = false;
  bool _pendingRefresh = false;
  bool _disposed = false;

  TrayMenuEntry? get root => _root;

  int get revision => _revision;

  Stream<TrayMenuEntry?> get onChanged => _controller.stream;

  Stream<int> get onLayoutUpdated => _layoutUpdatedController.stream;

  Stream<TrayItemActivationRequest> get onItemActivationRequested =>
      _activationRequestedController.stream;

  Stream<TrayMenuPropertiesUpdate> get onItemsPropertiesUpdated =>
      _propertiesUpdatedController.stream;

  Future<void> start() async {
    _subscriptions.add(
      DBusRemoteObjectSignalStream(
        object: _object,
        interface: interfaceName,
        name: 'LayoutUpdated',
      ).listen((signal) {
        if (signal.values.isNotEmpty) {
          final revision = intValue(signal.values.first) ?? 0;
          if (!_layoutUpdatedController.isClosed) {
            _layoutUpdatedController.add(revision);
          }
        }
        _scheduleRefresh();
      }),
    );
    _subscriptions.add(
      DBusRemoteObjectSignalStream(
        object: _object,
        interface: interfaceName,
        name: 'ItemsPropertiesUpdated',
      ).listen((signal) {
        _handleItemsPropertiesUpdated(signal);
        _scheduleRefresh();
      }),
    );
    _subscriptions.add(
      DBusRemoteObjectSignalStream(
        object: _object,
        interface: interfaceName,
        name: 'ItemActivationRequested',
      ).listen((signal) {
        if (signal.values.length < 2) return;
        if (!_activationRequestedController.isClosed) {
          _activationRequestedController.add(
            TrayItemActivationRequest(
              id: intValue(signal.values[0]) ?? 0,
              timestamp: intValue(signal.values[1]) ?? 0,
            ),
          );
        }
      }),
    );
    try {
      await aboutToShow(0);
    } on DBusMethodResponseException {}
    await refresh();
  }

  Future<void> refresh() async {
    if (_disposed) return;
    final layout = await getLayout();
    if (layout == null) return;
    _root = layout;
    if (!_controller.isClosed) _controller.add(layout);
  }

  Future<TrayMenuEntry?> getLayout({
    int parentId = 0,
    int recursionDepth = -1,
    List<String> propertyNames = const [],
  }) async {
    final reply = await _object.callMethod(
      interfaceName,
      'GetLayout',
      [
        DBusInt32(parentId),
        DBusInt32(recursionDepth),
        DBusArray.string(propertyNames),
      ],
      replySignature: DBusSignature('(u(ia{sv}av))'),
    );
    final value = reply.returnValues.isEmpty ? null : reply.returnValues.first;
    final unwrapped = unwrapVariant(value);
    if (unwrapped is! DBusStruct || unwrapped.children.length < 2) {
      return null;
    }
    _revision = intValue(unwrapped.children[0]) ?? _revision;
    return TrayMenuEntry.fromNative(nativeValue(unwrapped.children[1]));
  }

  Future<Map<int, Map<String, Object?>>> getGroupProperties(
    List<int> ids, {
    List<String> propertyNames = const [],
  }) async {
    final reply = await _object.callMethod(
      interfaceName,
      'GetGroupProperties',
      [
        DBusArray.int32(ids),
        DBusArray.string(propertyNames),
      ],
      replySignature: DBusSignature('a(ia{sv})'),
    );
    final value = reply.returnValues.isEmpty ? null : reply.returnValues.first;
    if (value is! DBusArray) return const {};
    final result = <int, Map<String, Object?>>{};
    for (final entry in value.children.whereType<DBusStruct>()) {
      final children = entry.children;
      if (children.length < 2) continue;
      result[intValue(children[0]) ?? 0] =
          nativeMap(variantDictValue(children[1]));
    }
    return result;
  }

  Future<Object?> getProperty(int id, String name) async {
    final reply = await _object.callMethod(
      interfaceName,
      'GetProperty',
      [DBusInt32(id), DBusString(name)],
      replySignature: DBusSignature('v'),
    );
    return reply.returnValues.isEmpty
        ? null
        : nativeValue(reply.returnValues.first);
  }

  Future<void> event(
    int id,
    String eventId, {
    Object? data,
    int timestamp = 0,
  }) async {
    await _object.callMethod(
      interfaceName,
      'Event',
      [
        DBusInt32(id),
        DBusString(eventId),
        DBusVariant(_eventDataValue(data)),
        DBusUint32(timestamp),
      ],
    );
  }

  DBusValue _eventDataValue(Object? data) {
    final value = dbusValueFromObject(data);
    return value is DBusVariant ? value.value : value;
  }

  Future<List<int>> eventGroup(List<TrayMenuEvent> events) async {
    final reply = await _object.callMethod(
      interfaceName,
      'EventGroup',
      [
        DBusArray(
          DBusSignature('(isvu)'),
          events.map(
            (event) => DBusStruct([
              DBusInt32(event.id),
              DBusString(event.eventId),
              DBusVariant(_eventDataValue(event.data)),
              DBusUint32(event.timestamp),
            ]),
          ),
        ),
      ],
      replySignature: DBusSignature('ai'),
    );
    final value = reply.returnValues.isEmpty ? null : reply.returnValues.first;
    return value is DBusArray ? value.mapInt32().toList() : const [];
  }

  Future<bool> aboutToShow(int id) async {
    final reply = await _object.callMethod(
      interfaceName,
      'AboutToShow',
      [DBusInt32(id)],
      replySignature: DBusSignature('b'),
    );
    return reply.returnValues.isEmpty
        ? false
        : boolValue(reply.returnValues.first) ?? false;
  }

  Future<TrayMenuGroupUpdate> aboutToShowGroup(List<int> ids) async {
    final reply = await _object.callMethod(
      interfaceName,
      'AboutToShowGroup',
      [DBusArray.int32(ids)],
      replySignature: DBusSignature('(aiai)'),
    );
    final value = reply.returnValues.isEmpty ? null : reply.returnValues.first;
    final unwrapped = unwrapVariant(value);
    if (unwrapped is! DBusStruct || unwrapped.children.length < 2) {
      return const TrayMenuGroupUpdate();
    }
    return TrayMenuGroupUpdate(
      updatesNeeded: int32ListValue(unwrapped.children[0]),
      idErrors: int32ListValue(unwrapped.children[1]),
    );
  }

  Future<int> getVersion() async {
    final reply = await _object.callMethod(
      interfaceName,
      'GetVersion',
      const [],
      replySignature: DBusSignature('u'),
    );
    return reply.returnValues.isEmpty
        ? 0
        : intValue(reply.returnValues.first) ?? 0;
  }

  Future<void> click(int id) => event(id, 'clicked');

  Future<void> hover(int id) => event(id, 'hovered');

  Future<void> open(int id) => event(id, 'opened');

  Future<void> close(int id) => event(id, 'closed');

  void _handleItemsPropertiesUpdated(DBusSignal signal) {
    if (signal.values.length < 2) return;
    final updated = <int, Map<String, Object?>>{};
    final removed = <int>[];
    final updatedValue = signal.values[0];
    if (updatedValue is DBusArray) {
      for (final entry in updatedValue.children.whereType<DBusStruct>()) {
        final children = entry.children;
        if (children.length < 2) continue;
        updated[intValue(children[0]) ?? 0] =
            nativeMap(variantDictValue(children[1]));
      }
    }
    final removedValue = signal.values[1];
    if (removedValue is DBusArray) {
      for (final entry in removedValue.children.whereType<DBusStruct>()) {
        final children = entry.children;
        if (children.isEmpty) continue;
        removed.add(intValue(children[0]) ?? 0);
      }
    }
    if (!_propertiesUpdatedController.isClosed) {
      _propertiesUpdatedController.add(
        TrayMenuPropertiesUpdate(
          updated: updated,
          removed: removed,
        ),
      );
    }
  }

  void _scheduleRefresh() {
    if (_disposed) return;
    _pendingRefresh = true;
    if (_refreshing) return;
    _runScheduledRefresh();
  }

  Future<void> _runScheduledRefresh() async {
    _refreshing = true;
    while (_pendingRefresh && !_disposed) {
      _pendingRefresh = false;
      try {
        await refresh();
      } on DBusMethodResponseException {
        _pendingRefresh = false;
      }
    }
    _refreshing = false;
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    await _controller.close();
    await _layoutUpdatedController.close();
    await _activationRequestedController.close();
    await _propertiesUpdatedController.close();
  }
}

class TrayMenuEvent {
  final int id;
  final String eventId;
  final Object? data;
  final int timestamp;

  const TrayMenuEvent({
    required this.id,
    required this.eventId,
    this.data,
    this.timestamp = 0,
  });
}

class TrayMenuGroupUpdate {
  final List<int> updatesNeeded;
  final List<int> idErrors;

  const TrayMenuGroupUpdate({
    this.updatesNeeded = const [],
    this.idErrors = const [],
  });
}
