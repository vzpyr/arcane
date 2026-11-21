import 'dart:async';

import 'bridge.dart';

class SurfaceOutputEvent {
  final int viewId;
  final int outputId;

  const SurfaceOutputEvent({required this.viewId, required this.outputId});
}

class SurfaceTransformEvent {
  final int viewId;
  final int transform;
  final String transformName;

  const SurfaceTransformEvent({
    required this.viewId,
    required this.transform,
    required this.transformName,
  });
}

class Surface {
  static final Surface instance = Surface._();

  Surface._();

  Stream<SurfaceOutputEvent> get onEnter =>
      ShellBridge.instance.onEventNamed('surface.enter').map((event) {
        final data = event.data ?? const <String, dynamic>{};
        return SurfaceOutputEvent(
          viewId: (data['viewId'] as num?)?.toInt() ?? 0,
          outputId: (data['outputId'] as num?)?.toInt() ?? 0,
        );
      });

  Stream<SurfaceOutputEvent> get onLeave =>
      ShellBridge.instance.onEventNamed('surface.leave').map((event) {
        final data = event.data ?? const <String, dynamic>{};
        return SurfaceOutputEvent(
          viewId: (data['viewId'] as num?)?.toInt() ?? 0,
          outputId: (data['outputId'] as num?)?.toInt() ?? 0,
        );
      });

  Stream<SurfaceTransformEvent> get onTransform =>
      ShellBridge.instance.onEventNamed('surface.transform').map((event) {
        final data = event.data ?? const <String, dynamic>{};
        return SurfaceTransformEvent(
          viewId: (data['viewId'] as num?)?.toInt() ?? 0,
          transform: (data['transform'] as num?)?.toInt() ?? 0,
          transformName: data['transformName'] as String? ?? 'normal',
        );
      });

  Stream<SurfaceScaleChange> get onScaleChanged =>
      ShellBridge.instance.onSurfaceScaleChanged;
}
