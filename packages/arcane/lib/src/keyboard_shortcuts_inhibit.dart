import 'dart:async';

import 'bridge.dart';

class KeyboardShortcutsInhibitor {
  final int inhibitorId;
  final int viewId;

  bool _active;

  KeyboardShortcutsInhibitor({
    required this.inhibitorId,
    required this.viewId,
    bool active = false,
  }) : _active = active;

  bool get active => _active;

  void _setActive(bool value) {
    _active = value;
  }

  Future<void> destroy() {
    return ShellBridge.instance
        .keyboardShortcutsInhibitDestroyInhibitor(inhibitorId);
  }
}

class KeyboardShortcutsInhibitManager {
  static final KeyboardShortcutsInhibitManager instance =
      KeyboardShortcutsInhibitManager._();

  final List<StreamSubscription<dynamic>> _subscriptions = [];

  final StreamController<KeyboardShortcutsInhibitor> _activeController =
      StreamController<KeyboardShortcutsInhibitor>.broadcast();
  final StreamController<KeyboardShortcutsInhibitor> _inactiveController =
      StreamController<KeyboardShortcutsInhibitor>.broadcast();

  bool _supported = false;
  int _version = 0;
  List<KeyboardShortcutsInhibitor> _inhibitors = const [];
  bool _initialized = false;

  KeyboardShortcutsInhibitManager._() {
    _track(
      ShellBridge.instance
          .onEventNamed('keyboardShortcutsInhibit.active')
          .listen((event) {
        _applyState(event.data, true);
      }),
    );
    _track(
      ShellBridge.instance
          .onEventNamed('keyboardShortcutsInhibit.inactive')
          .listen((event) {
        _applyState(event.data, false);
      }),
    );
    unawaited(refresh());
  }

  void _track(StreamSubscription<dynamic> subscription) {
    _subscriptions.add(subscription);
  }

  bool get supported => _supported;
  int get version => _version;
  List<KeyboardShortcutsInhibitor> get inhibitors =>
      List.unmodifiable(_inhibitors);
  bool get isInitialized => _initialized;

  Stream<KeyboardShortcutsInhibitor> get onActive => _activeController.stream;
  Stream<KeyboardShortcutsInhibitor> get onInactive =>
      _inactiveController.stream;

  KeyboardShortcutsInhibitor? _find(int inhibitorId) {
    for (final inhibitor in _inhibitors) {
      if (inhibitor.inhibitorId == inhibitorId) return inhibitor;
    }
    return null;
  }

  void _applyState(Map<String, dynamic>? data, bool active) {
    final inhibitorId = (data?['inhibitorId'] as num?)?.toInt() ?? 0;
    final viewId = (data?['viewId'] as num?)?.toInt() ?? 0;
    final existing = _find(inhibitorId);
    final inhibitor = existing ??
        KeyboardShortcutsInhibitor(
          inhibitorId: inhibitorId,
          viewId: viewId,
          active: active,
        );
    if (existing == null) {
      _inhibitors = [..._inhibitors, inhibitor];
    }
    inhibitor._setActive(active);
    (active ? _activeController : _inactiveController).add(inhibitor);
  }

  Future<void> refresh() async {
    final info = await ShellBridge.instance.keyboardShortcutsInhibitGetInfo();
    _supported = info['supported'] as bool? ?? false;
    _version = (info['version'] as num?)?.toInt() ?? 0;
    final raw = info['inhibitors'] as List? ?? const [];
    _inhibitors = raw.whereType<Map>().map((map) {
      return KeyboardShortcutsInhibitor(
        inhibitorId: (map['id'] as num?)?.toInt() ?? 0,
        viewId: (map['viewId'] as num?)?.toInt() ?? 0,
        active: map['active'] as bool? ?? false,
      );
    }).toList(growable: false);
    _initialized = true;
  }

  Future<KeyboardShortcutsInhibitor?> inhibitShortcuts(int viewId) async {
    if (!_initialized) {
      await refresh();
    }
    if (!_supported) return null;
    final id =
        await ShellBridge.instance.keyboardShortcutsInhibitInhibitShortcuts(
      viewId,
    );
    if (id == 0) return null;
    final inhibitor = KeyboardShortcutsInhibitor(
      inhibitorId: id,
      viewId: viewId,
    );
    _inhibitors = [..._inhibitors, inhibitor];
    return inhibitor;
  }

  Future<void> destroyManager() async {
    await ShellBridge.instance.keyboardShortcutsInhibitDestroyManager();
    _supported = false;
    _inhibitors = const [];
  }

  Future<void> dispose() async {
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    await _activeController.close();
    await _inactiveController.close();
  }
}
