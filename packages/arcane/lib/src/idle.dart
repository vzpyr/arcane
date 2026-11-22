import 'dart:async';

import 'bridge.dart';

class IdleNotification {
  final int notificationId;
  final int timeoutMs;
  final bool inputOnly;

  const IdleNotification({
    required this.notificationId,
    required this.timeoutMs,
    required this.inputOnly,
  });

  Future<void> destroy() {
    return ShellBridge.instance.idleDestroyNotification(notificationId);
  }
}

class IdleInhibitor {
  final int inhibitorId;
  final int viewId;

  const IdleInhibitor({required this.inhibitorId, required this.viewId});

  Future<void> destroy() {
    return ShellBridge.instance.idleDestroyInhibitor(inhibitorId);
  }
}

class IdleNotificationInfo {
  final int notificationId;
  final int timeoutMs;
  final bool inputOnly;
  final bool idle;

  const IdleNotificationInfo({
    required this.notificationId,
    required this.timeoutMs,
    required this.inputOnly,
    required this.idle,
  });

  factory IdleNotificationInfo.fromMap(Map<dynamic, dynamic> map) {
    return IdleNotificationInfo(
      notificationId: (map['id'] as num?)?.toInt() ?? 0,
      timeoutMs: (map['timeout'] as num?)?.toInt() ?? 0,
      inputOnly: map['inputOnly'] as bool? ?? false,
      idle: map['idle'] as bool? ?? false,
    );
  }
}

class IdleManager {
  static final IdleManager instance = IdleManager._();

  final List<StreamSubscription<dynamic>> _subscriptions = [];

  void _track(StreamSubscription<dynamic> subscription) {
    _subscriptions.add(subscription);
  }

  final StreamController<int> _idledController =
      StreamController<int>.broadcast();
  final StreamController<int> _resumedController =
      StreamController<int>.broadcast();

  bool _notificationSupported = false;
  bool _inhibitSupported = false;
  int _notifierVersion = 0;
  List<IdleNotificationInfo> _notifications = const [];
  bool _initialized = false;

  IdleManager._() {
    _track(ShellBridge.instance.onEventNamed('idle.idled').listen((event) {
      final id = (event.data?['notificationId'] as num?)?.toInt() ?? 0;
      _idledController.add(id);
    }));
    _track(ShellBridge.instance.onEventNamed('idle.resumed').listen((event) {
      final id = (event.data?['notificationId'] as num?)?.toInt() ?? 0;
      _resumedController.add(id);
    }));
    unawaited(refresh());
  }

  bool get notificationSupported => _notificationSupported;
  bool get inhibitSupported => _inhibitSupported;
  int get notifierVersion => _notifierVersion;
  List<IdleNotificationInfo> get notifications =>
      List.unmodifiable(_notifications);
  bool get isInitialized => _initialized;

  Stream<int> get onIdled => _idledController.stream;
  Stream<int> get onResumed => _resumedController.stream;

  Future<void> refresh() async {
    final info = await ShellBridge.instance.idleGetInfo();
    _notificationSupported = info['notificationSupported'] as bool? ?? false;
    _inhibitSupported = info['inhibitSupported'] as bool? ?? false;
    _notifierVersion = (info['notifierVersion'] as num?)?.toInt() ?? 0;
    final raw = info['notifications'] as List? ?? const [];
    _notifications = raw
        .whereType<Map>()
        .map(IdleNotificationInfo.fromMap)
        .toList(growable: false);
    _initialized = true;
  }

  Future<IdleNotification?> createNotification(
    Duration timeout, {
    bool inputOnly = false,
  }) async {
    if (!_initialized) {
      await refresh();
    }
    if (!_notificationSupported) return null;
    final id = await ShellBridge.instance.idleCreateNotification(
      timeout.inMilliseconds,
      inputOnly: inputOnly && _notifierVersion >= 2,
    );
    if (id == 0) return null;
    return IdleNotification(
      notificationId: id,
      timeoutMs: timeout.inMilliseconds,
      inputOnly: inputOnly,
    );
  }

  Future<IdleInhibitor?> createInhibitor(int viewId) async {
    if (!_initialized) {
      await refresh();
    }
    if (!_inhibitSupported) return null;
    final id = await ShellBridge.instance.idleCreateInhibitor(viewId);
    if (id == 0) return null;
    return IdleInhibitor(inhibitorId: id, viewId: viewId);
  }

  Future<void> destroyNotifier() async {
    await ShellBridge.instance.idleDestroyNotifier();
    _notificationSupported = false;
  }

  Future<void> destroyInhibitManager() async {
    await ShellBridge.instance.idleDestroyInhibitManager();
    _inhibitSupported = false;
  }

  Future<void> dispose() async {
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    await _idledController.close();
    await _resumedController.close();
  }
}
