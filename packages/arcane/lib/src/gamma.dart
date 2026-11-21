import 'dart:async';
import 'dart:math';
import 'dart:typed_data';
import 'bridge.dart';

class GammaController {
  static final GammaController instance = GammaController._();

  GammaController._();

  Future<int> getSize(int outputId) =>
      ShellBridge.instance.gammaGetSize(outputId);

  Future<void> setRamps(int outputId, Uint8List ramps) =>
      ShellBridge.instance.gammaSetRamps(outputId, ramps);

  Future<void> setTemperature({
    required int outputId,
    required double kelvin,
    double gamma = 1.0,
  }) async {
    final size = await ShellBridge.instance.gammaGetSize(outputId);
    if (size <= 0) {
      throw StateError('Output $outputId does not support gamma control');
    }
    await ShellBridge.instance.gammaSetRamps(
      outputId,
      _buildRamps(size, kelvin, gamma),
    );
  }

  Future<void> reset(int outputId) {
    return ShellBridge.instance.gammaReset(outputId);
  }

  Future<void> destroy(int outputId) {
    return ShellBridge.instance.gammaDestroy(outputId);
  }

  Stream<int> get onFailed =>
      ShellBridge.instance.onEventNamed('gamma.failed').map((event) {
        return (event.data?['outputId'] as num?)?.toInt() ?? 0;
      });

  Uint8List _buildRamps(int size, double kelvin, double gamma) {
    final (red, green, blue) = _kelvinRgb(kelvin);
    final exponent = 1.0 / gamma.clamp(0.1, 10.0);
    final ramps = Uint8List(size * 6);
    final data = ByteData.view(ramps.buffer);
    var offset = 0;

    for (final channel in [red, green, blue]) {
      for (var index = 0; index < size; index++) {
        final normalized = size > 1 ? index / (size - 1) : 1.0;
        final value = (pow(normalized, exponent) * channel * 65535.0)
            .round()
            .clamp(0, 65535);
        data.setUint16(offset, value, Endian.host);
        offset += 2;
      }
    }

    return ramps;
  }

  (double, double, double) _kelvinRgb(double kelvin) {
    final temp = kelvin.clamp(1000.0, 40000.0) / 100.0;

    final red =
        temp <= 66.0 ? 255.0 : 329.698727446 * pow(temp - 60.0, -0.1332047592);

    final green = temp <= 66.0
        ? 99.4708025861 * log(temp) - 161.1195681661
        : 288.1221695283 * pow(temp - 60.0, -0.0755148492);

    final blue = temp >= 66.0
        ? 255.0
        : temp <= 19.0
            ? 0.0
            : 138.5177312231 * log(temp - 10.0) - 305.0447927307;

    return (
      red.clamp(0.0, 255.0) / 255.0,
      green.clamp(0.0, 255.0) / 255.0,
      blue.clamp(0.0, 255.0) / 255.0,
    );
  }
}
