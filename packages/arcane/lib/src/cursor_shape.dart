import 'bridge.dart';
import 'types.dart';

class CursorShapeDevice {
  final int deviceId;

  const CursorShapeDevice(this.deviceId);

  Future<void> setShape(CursorShape shape, {int? serial}) =>
      ShellBridge.instance
          .cursorShapeDeviceSetShape(deviceId, shape, serial: serial);

  Future<void> destroy() =>
      ShellBridge.instance.cursorShapeDeviceDestroy(deviceId);
}

class CursorShapeManager {
  static final CursorShapeManager instance = CursorShapeManager._();

  CursorShapeManager._();

  Future<CursorShapeDevice?> getPointerDevice() async {
    final id = await ShellBridge.instance.cursorShapeGetPointerDevice();
    return id == 0 ? null : CursorShapeDevice(id);
  }

  Future<void> setShape(CursorShape shape) =>
      ShellBridge.instance.setCursorShape(shape);
}
