import 'dart:async';

import 'bridge.dart';

class SessionLockLocked {
  final int lockId;

  const SessionLockLocked({required this.lockId});
}

class SessionLockFinished {
  final int lockId;

  const SessionLockFinished({required this.lockId});
}

class SessionLockSurfaceConfigure {
  final int viewId;
  final int serial;
  final int width;
  final int height;

  const SessionLockSurfaceConfigure({
    required this.viewId,
    required this.serial,
    required this.width,
    required this.height,
  });
}

class SessionLockManager {
  static final SessionLockManager instance = SessionLockManager._();

  SessionLockManager._();

  Future<int> lock() => ShellBridge.instance.acquireSessionLock();

  Future<void> destroy() => ShellBridge.instance.destroySessionLock();

  Future<void> unlock() => ShellBridge.instance.unlockSession();

  Future<int> createSurface(int outputId) =>
      ShellBridge.instance.createLockSurface(outputId);

  Future<void> destroySurface(int viewId) =>
      ShellBridge.instance.destroySurface(viewId);

  Stream<SessionLockLocked> get onLocked =>
      ShellBridge.instance.onEventNamed('sessionLock.locked').map((event) {
        return SessionLockLocked(
          lockId: (event.data?['lockId'] as num?)?.toInt() ?? 0,
        );
      });

  Stream<SessionLockFinished> get onFinished =>
      ShellBridge.instance.onEventNamed('sessionLock.finished').map((event) {
        return SessionLockFinished(
          lockId: (event.data?['lockId'] as num?)?.toInt() ?? 0,
        );
      });

  Stream<SessionLockFinished> get onUnlocked =>
      ShellBridge.instance.onEventNamed('sessionLock.unlocked').map((event) {
        return SessionLockFinished(
          lockId: (event.data?['lockId'] as num?)?.toInt() ?? 0,
        );
      });

  Stream<SessionLockSurfaceConfigure> get onSurfaceConfigure =>
      ShellBridge.instance
          .onEventNamed('sessionLock.surfaceConfigure')
          .map((event) {
        final data = event.data ?? const <String, dynamic>{};
        return SessionLockSurfaceConfigure(
          viewId: (data['viewId'] as num?)?.toInt() ?? 0,
          serial: (data['serial'] as num?)?.toInt() ?? 0,
          width: (data['width'] as num?)?.toInt() ?? 0,
          height: (data['height'] as num?)?.toInt() ?? 0,
        );
      });
}
