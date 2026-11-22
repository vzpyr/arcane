import 'bridge.dart';

class PointerWarp {
  static final PointerWarp instance = PointerWarp._();

  PointerWarp._();

  bool _supported = false;
  int _version = 0;
  bool _initialized = false;

  bool get supported => _supported;
  int get version => _version;
  bool get isInitialized => _initialized;

  Future<void> refresh() async {
    final info = await ShellBridge.instance.pointerWarpGetInfo();
    _supported = info['supported'] as bool? ?? false;
    _version = (info['version'] as num?)?.toInt() ?? 0;
    _initialized = true;
  }

  Future<void> warp(int viewId, double x, double y, {int? serial}) async {
    if (!_initialized) {
      await refresh();
    }
    if (!_supported) {
      throw StateError('wp_pointer_warp_v1 is not supported');
    }
    await ShellBridge.instance.pointerWarpWarp(viewId, x, y, serial: serial);
  }

  Future<void> destroy() async {
    await ShellBridge.instance.pointerWarpDestroy();
    _supported = false;
  }
}
