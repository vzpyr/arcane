import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'pipewire_bindings.dart';

const int _spaTypeBool = 2;
const int _spaTypeId = 3;
const int _spaTypeFloat = 6;
const int _spaTypeArray = 13;

const List<String> _channelNames = [
  'UNKNOWN',
  'NA',
  'MONO',
  'FL',
  'FR',
  'FC',
  'LFE',
  'SL',
  'SR',
  'FLC',
  'FRC',
  'RC',
  'RL',
  'RR',
  'TC',
  'TFL',
  'TFC',
  'TFR',
  'TRL',
  'TRC',
  'TRR',
  'RLC',
  'RRC',
  'FLW',
  'FRW',
  'LFE2',
  'FLH',
  'FCH',
  'FRH',
  'TFLC',
  'TFRC',
  'TSL',
  'TSR',
  'LLFE',
  'RLFE',
  'BC',
  'BLC',
  'BRC',
];

class SpaProps {
  double? volume;
  bool? mute;
  List<double>? channelVolumes;
  List<String>? channelMap;
}

SpaProps? parsePropsPod(Pointer<SpaPod> pod) {
  if (pod == nullptr) return null;
  final header = pod.ref;
  if (header.type != spaTypeObject || header.size < 8) return null;
  final base = pod.cast<Uint8>();
  final bodyEnd = 8 + header.size;
  if (_readUint32(base, 8) != spaTypeObjectProps) return null;
  if (_readUint32(base, 12) != spaParamProps) return null;
  final result = SpaProps();
  var offset = 16;
  while (offset + 16 <= bodyEnd) {
    final key = _readUint32(base, offset);
    final valueSize = _readUint32(base, offset + 8);
    final valueType = _readUint32(base, offset + 12);
    final valueBody = offset + 16;
    if (valueBody + valueSize > bodyEnd) break;
    if (key == spaPropVolume) {
      if (valueType == _spaTypeFloat && valueSize >= 4) {
        result.volume = _readFloat(base, valueBody);
      }
    } else if (key == spaPropMute) {
      if (valueType == _spaTypeBool && valueSize >= 4) {
        result.mute = _readInt32(base, valueBody) != 0;
      }
    } else if (key == spaPropChannelVolumes) {
      if (valueType == _spaTypeArray) {
        final values = _readFloatArray(base, valueBody, valueSize);
        if (values != null) result.channelVolumes = values;
      }
    } else if (key == spaPropChannelMap) {
      if (valueType == _spaTypeArray) {
        final values = _readIdArray(base, valueBody, valueSize);
        if (values != null) {
          result.channelMap = values.map(_channelName).toList(growable: false);
        }
      }
    }
    offset += _align8(16 + valueSize);
  }
  return result;
}

Pointer<SpaPod> buildPropsPod({
  double? volume,
  bool? mute,
  List<double>? channelVolumes,
}) {
  final props = BytesBuilder();
  if (volume != null) _addFloatProp(props, spaPropVolume, volume);
  if (mute != null) _addBoolProp(props, spaPropMute, mute);
  if (channelVolumes != null && channelVolumes.isNotEmpty) {
    _addFloatArrayProp(props, spaPropChannelVolumes, channelVolumes);
  }
  final body = BytesBuilder();
  _writeUint32(body, spaTypeObjectProps);
  _writeUint32(body, spaParamProps);
  body.add(props.takeBytes());
  final bodyBytes = body.takeBytes();
  final total = 8 + bodyBytes.length;
  final pointer = malloc.allocate<Uint8>(total);
  final data = ByteData.sublistView(pointer.asTypedList(total));
  data.setUint32(0, bodyBytes.length, Endian.host);
  data.setUint32(4, spaTypeObject, Endian.host);
  pointer.asTypedList(total).setAll(8, bodyBytes);
  return pointer.cast<SpaPod>();
}

void _addFloatProp(BytesBuilder props, int key, double value) {
  _writeUint32(props, key);
  _writeUint32(props, 0);
  _writeUint32(props, 4);
  _writeUint32(props, _spaTypeFloat);
  _writeFloat(props, value);
  _pad(props);
}

void _addBoolProp(BytesBuilder props, int key, bool value) {
  _writeUint32(props, key);
  _writeUint32(props, 0);
  _writeUint32(props, 4);
  _writeUint32(props, _spaTypeBool);
  _writeInt32(props, value ? 1 : 0);
  _pad(props);
}

void _addFloatArrayProp(
  BytesBuilder props,
  int key,
  List<double> values,
) {
  _writeUint32(props, key);
  _writeUint32(props, 0);
  _writeUint32(props, 8 + values.length * 4);
  _writeUint32(props, _spaTypeArray);
  _writeUint32(props, 4);
  _writeUint32(props, _spaTypeFloat);
  for (final value in values) {
    _writeFloat(props, value);
  }
  _pad(props);
}

void _pad(BytesBuilder builder) {
  while (builder.length % 8 != 0) {
    builder.addByte(0);
  }
}

void _writeUint32(BytesBuilder builder, int value) {
  final data = ByteData(4)..setUint32(0, value, Endian.host);
  builder.add(data.buffer.asUint8List());
}

void _writeInt32(BytesBuilder builder, int value) {
  final data = ByteData(4)..setInt32(0, value, Endian.host);
  builder.add(data.buffer.asUint8List());
}

void _writeFloat(BytesBuilder builder, double value) {
  final data = ByteData(4)..setFloat32(0, value, Endian.host);
  builder.add(data.buffer.asUint8List());
}

int _align8(int value) => (value + 7) & ~7;

int _readUint32(Pointer<Uint8> base, int offset) =>
    (base + offset).cast<Uint32>().value;

int _readInt32(Pointer<Uint8> base, int offset) =>
    (base + offset).cast<Int32>().value;

double _readFloat(Pointer<Uint8> base, int offset) =>
    (base + offset).cast<Float>().value;

List<double>? _readFloatArray(
  Pointer<Uint8> base,
  int bodyOffset,
  int valueSize,
) {
  final childSize = _readUint32(base, bodyOffset);
  final childType = _readUint32(base, bodyOffset + 4);
  if (childType != _spaTypeFloat || childSize != 4 || valueSize < 8) {
    return null;
  }
  final count = (valueSize - 8) ~/ childSize;
  final values = <double>[];
  for (var index = 0; index < count; index++) {
    values.add(_readFloat(base, bodyOffset + 8 + index * childSize));
  }
  return values;
}

List<int>? _readIdArray(
  Pointer<Uint8> base,
  int bodyOffset,
  int valueSize,
) {
  final childSize = _readUint32(base, bodyOffset);
  final childType = _readUint32(base, bodyOffset + 4);
  if (childType != _spaTypeId || childSize != 4 || valueSize < 8) {
    return null;
  }
  final count = (valueSize - 8) ~/ childSize;
  final values = <int>[];
  for (var index = 0; index < count; index++) {
    values.add(_readUint32(base, bodyOffset + 8 + index * childSize));
  }
  return values;
}

String _channelName(int channel) {
  if (channel >= 0 && channel < _channelNames.length) {
    return _channelNames[channel];
  }
  if (channel >= 0x1000 && channel <= 0x1010) {
    return 'AUX${channel - 0x1000}';
  }
  return '$channel';
}
