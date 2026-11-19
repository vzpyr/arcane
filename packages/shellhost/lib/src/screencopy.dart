import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

class ScreenSnapshot {
  final int width;
  final int height;
  final Uint8List pixels;

  const ScreenSnapshot({
    required this.width,
    required this.height,
    required this.pixels,
  });

  factory ScreenSnapshot.fromMap(Map<dynamic, dynamic> map) {
    return ScreenSnapshot(
      width: map['width'] as int,
      height: map['height'] as int,
      pixels: map['pixels'] as Uint8List,
    );
  }

  /// Decodes raw RGBA8888 pixels directly to a GPU-backed [ui.Image]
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
