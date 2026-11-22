import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'dart:ui';

import 'bridge.dart';

class ScreenSnapshot {
  final int width;
  final int height;
  final Uint8List pixels;
  final int format;
  final String formatName;
  final int flags;
  final bool yInvert;
  final int tvSecHi;
  final int tvSecLo;
  final int tvNsec;
  final List<Rect> damage;

  const ScreenSnapshot({
    required this.width,
    required this.height,
    required this.pixels,
    required this.format,
    required this.formatName,
    required this.flags,
    required this.yInvert,
    required this.tvSecHi,
    required this.tvSecLo,
    required this.tvNsec,
    required this.damage,
  });

  factory ScreenSnapshot.fromMap(Map<dynamic, dynamic> map) {
    final rawDamage = map['damage'] as List? ?? const [];
    return ScreenSnapshot(
      width: (map['width'] as num?)?.toInt() ?? 0,
      height: (map['height'] as num?)?.toInt() ?? 0,
      pixels: map['pixels'] is Uint8List
          ? map['pixels'] as Uint8List
          : Uint8List(0),
      format: (map['format'] as num?)?.toInt() ?? 0,
      formatName: map['formatName'] as String? ?? 'unknown',
      flags: (map['flags'] as num?)?.toInt() ?? 0,
      yInvert: map['yInvert'] as bool? ?? false,
      tvSecHi: (map['tvSecHi'] as num?)?.toInt() ?? 0,
      tvSecLo: (map['tvSecLo'] as num?)?.toInt() ?? 0,
      tvNsec: (map['tvNsec'] as num?)?.toInt() ?? 0,
      damage: rawDamage.whereType<Map>().map((e) {
        return Rect.fromLTWH(
          (e['x'] as num?)?.toDouble() ?? 0,
          (e['y'] as num?)?.toDouble() ?? 0,
          (e['width'] as num?)?.toDouble() ?? 0,
          (e['height'] as num?)?.toDouble() ?? 0,
        );
      }).toList(growable: false),
    );
  }

  Future<ui.Image> toImage() {
    final completer = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      pixels,
      width,
      height,
      ui.PixelFormat.rgba8888,
      completer.complete,
    );
    return completer.future;
  }
}

class ScreencopyBuffer {
  final int frameId;
  final int format;
  final String formatName;
  final int width;
  final int height;
  final int stride;

  const ScreencopyBuffer({
    required this.frameId,
    required this.format,
    required this.formatName,
    required this.width,
    required this.height,
    required this.stride,
  });
}

class ScreencopyFlags {
  final int frameId;
  final int flags;
  final bool yInvert;

  const ScreencopyFlags({
    required this.frameId,
    required this.flags,
    required this.yInvert,
  });
}

class ScreencopyDamage {
  final int frameId;
  final Rect rect;

  const ScreencopyDamage({required this.frameId, required this.rect});
}

class ScreencopyLinuxDmabuf {
  final int frameId;
  final int format;
  final int width;
  final int height;

  const ScreencopyLinuxDmabuf({
    required this.frameId,
    required this.format,
    required this.width,
    required this.height,
  });
}

class ScreencopyFrame {
  final int frameId;

  const ScreencopyFrame(this.frameId);

  Future<void> copy({bool withDamage = false}) =>
      ShellBridge.instance.screencopyCopy(frameId, withDamage: withDamage);

  Future<void> destroy() => ShellBridge.instance.screencopyDestroy(frameId);

  Stream<ScreenSnapshot> get onReady => ScreencopyManager.instance.onReady
      .where((snapshot) => snapshot.$1 == frameId)
      .map((snapshot) => snapshot.$2);

  Stream<void> get onFailed => ScreencopyManager.instance.onFailed
      .where((id) => id == frameId)
      .map((_) {});
}

class ScreencopyManager {
  static final ScreencopyManager instance = ScreencopyManager._();

  ScreencopyManager._();

  Future<ScreencopyFrame> captureOutput(
    int outputId, {
    bool overlayCursor = false,
    bool autoCopy = true,
    bool autoDestroy = true,
  }) async {
    final id = await ShellBridge.instance.screencopyCaptureOutput(
      outputId,
      overlayCursor: overlayCursor,
      autoCopy: autoCopy,
      autoDestroy: autoDestroy,
    );
    return ScreencopyFrame(id);
  }

  Future<ScreencopyFrame> captureOutputRegion(
    int outputId, {
    required Rect region,
    bool overlayCursor = false,
    bool autoCopy = true,
    bool autoDestroy = true,
  }) async {
    final id = await ShellBridge.instance.screencopyCaptureOutputRegion(
      outputId,
      region: region,
      overlayCursor: overlayCursor,
      autoCopy: autoCopy,
      autoDestroy: autoDestroy,
    );
    return ScreencopyFrame(id);
  }

  Stream<ScreencopyBuffer> get onBuffer =>
      ShellBridge.instance.onEventNamed('screencopy.buffer').map((event) {
        final data = event.data ?? const <String, dynamic>{};
        return ScreencopyBuffer(
          frameId: (data['frameId'] as num?)?.toInt() ?? 0,
          format: (data['format'] as num?)?.toInt() ?? 0,
          formatName: data['formatName'] as String? ?? 'unknown',
          width: (data['width'] as num?)?.toInt() ?? 0,
          height: (data['height'] as num?)?.toInt() ?? 0,
          stride: (data['stride'] as num?)?.toInt() ?? 0,
        );
      });

  Stream<ScreencopyFlags> get onFlags =>
      ShellBridge.instance.onEventNamed('screencopy.flags').map((event) {
        final data = event.data ?? const <String, dynamic>{};
        return ScreencopyFlags(
          frameId: (data['frameId'] as num?)?.toInt() ?? 0,
          flags: (data['flags'] as num?)?.toInt() ?? 0,
          yInvert: data['yInvert'] as bool? ?? false,
        );
      });

  Stream<ScreencopyDamage> get onDamage =>
      ShellBridge.instance.onEventNamed('screencopy.damage').map((event) {
        final data = event.data ?? const <String, dynamic>{};
        return ScreencopyDamage(
          frameId: (data['frameId'] as num?)?.toInt() ?? 0,
          rect: Rect.fromLTWH(
            (data['x'] as num?)?.toDouble() ?? 0,
            (data['y'] as num?)?.toDouble() ?? 0,
            (data['width'] as num?)?.toDouble() ?? 0,
            (data['height'] as num?)?.toDouble() ?? 0,
          ),
        );
      });

  Stream<ScreencopyLinuxDmabuf> get onLinuxDmabuf =>
      ShellBridge.instance.onEventNamed('screencopy.linuxDmabuf').map((event) {
        final data = event.data ?? const <String, dynamic>{};
        return ScreencopyLinuxDmabuf(
          frameId: (data['frameId'] as num?)?.toInt() ?? 0,
          format: (data['format'] as num?)?.toInt() ?? 0,
          width: (data['width'] as num?)?.toInt() ?? 0,
          height: (data['height'] as num?)?.toInt() ?? 0,
        );
      });

  Stream<int> get onBufferDone => ShellBridge.instance
      .onEventNamed('screencopy.bufferDone')
      .map((event) => (event.data?['frameId'] as num?)?.toInt() ?? 0);

  Stream<(int, ScreenSnapshot)> get onReady =>
      ShellBridge.instance.onEventNamed('screencopy.ready').map((event) {
        final data = event.data ?? const <String, dynamic>{};
        final frameId = (data['frameId'] as num?)?.toInt() ?? 0;
        return (frameId, ScreenSnapshot.fromMap(data));
      });

  Stream<int> get onFailed => ShellBridge.instance
      .onEventNamed('screencopy.failed')
      .map((event) => (event.data?['frameId'] as num?)?.toInt() ?? 0);
}
