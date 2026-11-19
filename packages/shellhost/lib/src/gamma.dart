import 'dart:math' as math;
import 'dart:typed_data';
import 'bridge.dart';

/// Helper to convert color temperature (Kelvin) to normalized RGB multipliers
/// using Tanner Helland's algorithm.
class ColorTemperature {
  final double r;
  final double g;
  final double b;

  const ColorTemperature({required this.r, required this.g, required this.b});

  /// Calculate RGB channel multipliers for a given Kelvin temperature (1000K to 40000K).
  /// 6500K represents standard neutral daylight (1.0, 1.0, 1.0).
  factory ColorTemperature.fromKelvin(double kelvin) {
    final temp = kelvin.clamp(1000.0, 40000.0) / 100.0;

    double red;
    if (temp <= 66.0) {
      red = 255.0;
    } else {
      red = 329.698727446 * math.pow(temp - 60.0, -0.1332047592);
    }

    double green;
    if (temp <= 66.0) {
      green = 99.4708025861 * math.log(temp) - 161.1195681661;
    } else {
      green = 288.1221695283 * math.pow(temp - 60.0, -0.0755148492);
    }

    double blue;
    if (temp >= 66.0) {
      blue = 255.0;
    } else if (temp <= 19.0) {
      blue = 0.0;
    } else {
      blue = 138.5177312231 * math.log(temp - 10.0) - 305.0447927307;
    }

    return ColorTemperature(
      r: (red.clamp(0.0, 255.0) / 255.0),
      g: (green.clamp(0.0, 255.0) / 255.0),
      b: (blue.clamp(0.0, 255.0) / 255.0),
    );
  }
}

/// Controller for setting output gamma lookup tables (LUTs) and color temperature (e.g. Night Light).
class GammaController {
  static final GammaController instance = GammaController._();

  GammaController._();

  /// Retrieve the gamma ramp size (number of entries per channel) for an output.
  /// Returns 0 if the compositor or output does not support gamma control.
  Future<int> getGammaSize(int outputId) {
    return ShellBridge.instance.gammaGetSize(outputId);
  }

  /// Set raw 16-bit gamma ramps for an output.
  /// [red], [green], and [blue] must all have the length matching [getGammaSize].
  Future<void> setRamps({
    required int outputId,
    required Uint16List red,
    required Uint16List green,
    required Uint16List blue,
  }) async {
    final size = red.length;
    if (green.length != size || blue.length != size) {
      throw ArgumentError('Red, Green, and Blue ramps must have the same length');
    }

    final totalBytes = size * 2 * 3;
    final byteData = ByteData(totalBytes);

    var offset = 0;
    for (var i = 0; i < size; i++) {
      byteData.setUint16(offset, red[i], Endian.host);
      offset += 2;
    }
    for (var i = 0; i < size; i++) {
      byteData.setUint16(offset, green[i], Endian.host);
      offset += 2;
    }
    for (var i = 0; i < size; i++) {
      byteData.setUint16(offset, blue[i], Endian.host);
      offset += 2;
    }

    await ShellBridge.instance.gammaSetRamps(
      outputId,
      byteData.buffer.asUint8List(),
    );
  }

  /// Convenience method to apply a color temperature (Kelvin, e.g. 4500K for Night Light).
  /// Generates linear ramps scaled by the temperature factors.
  Future<void> setTemperature({
    required int outputId,
    required double kelvin,
    double gamma = 1.0,
  }) async {
    final size = await getGammaSize(outputId);
    if (size <= 0) return;

    final temp = ColorTemperature.fromKelvin(kelvin);
    final red = Uint16List(size);
    final green = Uint16List(size);
    final blue = Uint16List(size);

    for (var i = 0; i < size; i++) {
      final normalized = size > 1 ? i / (size - 1) : 1.0;
      final val = math.pow(normalized, 1.0 / gamma);

      red[i] = (val * temp.r * 65535.0).round().clamp(0, 65535);
      green[i] = (val * temp.g * 65535.0).round().clamp(0, 65535);
      blue[i] = (val * temp.b * 65535.0).round().clamp(0, 65535);
    }

    await setRamps(
      outputId: outputId,
      red: red,
      green: green,
      blue: blue,
    );
  }

  /// Reset the gamma tables for the specified output to compositor defaults.
  Future<void> reset(int outputId) {
    return ShellBridge.instance.gammaReset(outputId);
  }
}
