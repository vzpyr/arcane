import 'dart:async';
import 'dart:ui';

import 'bridge.dart';

class BackgroundEffectCapabilities {
  final int flags;
  final bool blur;

  const BackgroundEffectCapabilities({required this.flags, required this.blur});
}

class BackgroundEffect {
  final int effectId;

  const BackgroundEffect(this.effectId);

  Future<void> setBlurRegion(List<Rect>? regions) =>
      ShellBridge.instance.backgroundEffectSetBlurRegion(effectId, regions);

  Future<void> destroy() =>
      ShellBridge.instance.backgroundEffectDestroy(effectId);
}

class BackgroundEffectManager {
  static final BackgroundEffectManager instance = BackgroundEffectManager._();

  BackgroundEffectManager._();

  Future<BackgroundEffect?> getEffect(int viewId) async {
    final id = await ShellBridge.instance.backgroundEffectGet(viewId);
    return id == 0 ? null : BackgroundEffect(id);
  }

  Stream<BackgroundEffectCapabilities> get onCapabilities =>
      ShellBridge.instance
          .onEventNamed('backgroundEffect.capabilities')
          .map((event) {
        final data = event.data ?? const <String, dynamic>{};
        return BackgroundEffectCapabilities(
          flags: (data['flags'] as num?)?.toInt() ?? 0,
          blur: data['blur'] as bool? ?? false,
        );
      });
}
