import 'dart:typed_data';

Uint8List argb32ToRgba(
  Uint8List data,
  int width,
  int height,
  int rowstride, {
  bool hasAlpha = true,
}) {
  final output = Uint8List(width * height * 4);
  for (var y = 0; y < height; y++) {
    final rowStart = y * rowstride;
    for (var x = 0; x < width; x++) {
      final source = rowStart + x * 4;
      if (source + 3 >= data.length) {
        return output;
      }
      final target = (y * width + x) * 4;
      final alpha = hasAlpha ? data[source] : 255;
      output[target] = data[source + 1];
      output[target + 1] = data[source + 2];
      output[target + 2] = data[source + 3];
      output[target + 3] = alpha;
    }
  }
  return output;
}

Uint8List rgb24ToRgba(
  Uint8List data,
  int width,
  int height,
  int rowstride,
) {
  final output = Uint8List(width * height * 4);
  for (var y = 0; y < height; y++) {
    final rowStart = y * rowstride;
    for (var x = 0; x < width; x++) {
      final source = rowStart + x * 3;
      if (source + 2 >= data.length) {
        return output;
      }
      final target = (y * width + x) * 4;
      output[target] = data[source];
      output[target + 1] = data[source + 1];
      output[target + 2] = data[source + 2];
      output[target + 3] = 255;
    }
  }
  return output;
}
