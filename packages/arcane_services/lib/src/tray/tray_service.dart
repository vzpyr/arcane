import 'dart:async';

import 'package:dbus/dbus.dart';

import '../core/arcane_bus.dart';
import 'tray_item.dart';
import 'tray_models.dart';
import 'tray_watcher.dart';

class SystemTrayService {
  SystemTrayService({ArcaneBus? bus}) : _bus = bus ?? ArcaneBus();

  final ArcaneBus _bus;
  final Map<String, TrayItem> _items = {};
  final StreamController<List<TrayItem>> _itemsController =
      StreamController<List<TrayItem>>.broadcast();
  final StreamController<TrayItem> _itemAddedController =
      StreamController<TrayItem>.broadcast();
  final StreamController<TrayItem> _itemRemovedController =
      StreamController<TrayItem>.broadcast();

  TrayWatcher? _watcher;
  StreamSubscription<TrayRegistration>? _registeredSubscription;
  StreamSubscription<TrayRegistration>? _unregisteredSubscription;
  bool _started = false;
  bool _available = false;

  TrayWatcher? get watcher => _watcher;

  bool get isWatcher => _watcher?.isStarted ?? false;

  bool get isAvailable => _available;

  List<TrayItem> get items {
    final result = _items.values.toList();
    result.sort((a, b) => a.path.compareTo(b.path));
    return List.unmodifiable(result);
  }

  Stream<List<TrayItem>> get onItemsChanged => _itemsController.stream;

  Stream<TrayItem> get onItemAdded => _itemAddedController.stream;

  Stream<TrayItem> get onItemRemoved => _itemRemovedController.stream;

  Future<void> start({
    bool replaceExisting = false,
    bool becomeHost = true,
  }) async {
    if (_started) return;
    _started = true;
    final watcher = TrayWatcher(bus: _bus);
    try {
      await watcher.start(
        replaceExisting: replaceExisting,
        becomeHost: becomeHost,
      );
    } catch (_) {
      _started = false;
      rethrow;
    }
    _watcher = watcher;
    _available = true;
    _registeredSubscription = watcher.onItemRegistered.listen(
      (registration) => unawaited(_addItem(registration)),
    );
    _unregisteredSubscription = watcher.onItemUnregistered.listen(
      (registration) => unawaited(_removeItem(registration)),
    );
    for (final registration in watcher.registrations) {
      await _addItem(registration);
    }
  }

  Future<void> _addItem(TrayRegistration registration) async {
    if (_items.containsKey(registration.key)) return;
    final item = TrayItem(
      bus: _bus,
      busName: registration.busName,
      path: registration.path,
    );
    try {
      await item.start();
    } on DBusMethodResponseException {
      await item.dispose();
      return;
    }
    if (_items.containsKey(registration.key)) {
      await item.dispose();
      return;
    }
    _items[registration.key] = item;
    _itemAddedController.add(item);
    _emitItems();
  }

  Future<void> _removeItem(TrayRegistration registration) async {
    final item = _items.remove(registration.key);
    if (item == null) return;
    await item.dispose();
    _itemRemovedController.add(item);
    _emitItems();
  }

  void _emitItems() {
    if (!_itemsController.isClosed) {
      _itemsController.add(items);
    }
  }

  Future<void> stop() async {
    if (!_started) return;
    _started = false;
    _available = false;
    await _registeredSubscription?.cancel();
    await _unregisteredSubscription?.cancel();
    _registeredSubscription = null;
    _unregisteredSubscription = null;
    for (final item in _items.values.toList()) {
      await item.dispose();
    }
    _items.clear();
    _emitItems();
    await _watcher?.stop();
    _watcher = null;
  }

  Future<void> dispose() async {
    await stop();
    await _itemsController.close();
    await _itemAddedController.close();
    await _itemRemovedController.close();
  }
}
