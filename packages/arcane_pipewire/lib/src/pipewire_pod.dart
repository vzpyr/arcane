import 'dart:ffi';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'pipewire_bindings.dart';
import 'pipewire_graph_models.dart';

const int _spaTypeBool = 2;
const int _spaTypeId = 3;
const int _spaTypeInt = 4;
const int _spaTypeFloat = 6;
const int _spaTypeString = 8;
const int _spaTypeArray = 13;
const int _spaTypeStruct = 14;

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

PipewireProfile? parseProfilePod(Pointer<SpaPod> pod) {
  if (pod == nullptr) return null;
  final header = pod.ref;
  if (header.type != spaTypeObject || header.size < 8) return null;
  final base = pod.cast<Uint8>();
  final bodyEnd = 8 + header.size;
  if (_readUint32(base, 8) != spaTypeObjectParamProfile) return null;
  var index = 0;
  var name = '';
  var description = '';
  var priority = 0;
  var available = false;
  var info = const <String, String>{};
  var offset = 16;
  while (offset + 16 <= bodyEnd) {
    final key = _readUint32(base, offset);
    final valueSize = _readUint32(base, offset + 8);
    final valueType = _readUint32(base, offset + 12);
    final valueBody = offset + 16;
    if (valueBody + valueSize > bodyEnd) break;
    if (key == 1 && valueType == _spaTypeInt) {
      index = _readInt32(base, valueBody);
    } else if (key == 2 && valueType == _spaTypeString) {
      name = _readString(base, valueBody);
    } else if (key == 3 && valueType == _spaTypeString) {
      description = _readString(base, valueBody);
    } else if (key == 4 && valueType == _spaTypeInt) {
      priority = _readInt32(base, valueBody);
    } else if (key == 5 && valueType == _spaTypeId) {
      available = _readUint32(base, valueBody) == 2;
    } else if (key == 6 && valueType == _spaTypeStruct) {
      info = _parseInfo(base, valueBody, valueSize);
    }
    offset += _align8(16 + valueSize);
  }
  return PipewireProfile(
    index: index,
    name: name,
    description: description,
    priority: priority,
    available: available,
    info: Map.unmodifiable(info),
  );
}

PipewireRoute? parseRoutePod(Pointer<SpaPod> pod) {
  if (pod == nullptr) return null;
  final header = pod.ref;
  if (header.type != spaTypeObject || header.size < 8) return null;
  final base = pod.cast<Uint8>();
  final bodyEnd = 8 + header.size;
  if (_readUint32(base, 8) != spaTypeObjectParamRoute) return null;
  var index = 0;
  var direction = PipewireDirection.unknown;
  var device = 0;
  var name = '';
  var description = '';
  var priority = 0;
  var available = false;
  var info = const <String, String>{};
  var profiles = const <int>[];
  var devices = const <int>[];
  int? profile;
  double? volume;
  bool? mute;
  List<double>? channelVolumes;
  List<String>? channelMap;
  var offset = 16;
  while (offset + 16 <= bodyEnd) {
    final key = _readUint32(base, offset);
    final valueSize = _readUint32(base, offset + 8);
    final valueType = _readUint32(base, offset + 12);
    final valueBody = offset + 16;
    if (valueBody + valueSize > bodyEnd) break;
    if (key == 1 && valueType == _spaTypeInt) {
      index = _readInt32(base, valueBody);
    } else if (key == 2 && valueType == _spaTypeId) {
      direction = pipewireDirectionFromCode(_readUint32(base, valueBody));
    } else if (key == 3 && valueType == _spaTypeInt) {
      device = _readInt32(base, valueBody);
    } else if (key == 4 && valueType == _spaTypeString) {
      name = _readString(base, valueBody);
    } else if (key == 5 && valueType == _spaTypeString) {
      description = _readString(base, valueBody);
    } else if (key == 6 && valueType == _spaTypeInt) {
      priority = _readInt32(base, valueBody);
    } else if (key == 7 && valueType == _spaTypeId) {
      available = _readUint32(base, valueBody) == 2;
    } else if (key == 8 && valueType == _spaTypeStruct) {
      info = _parseInfo(base, valueBody, valueSize);
    } else if (key == 9 && valueType == _spaTypeArray) {
      profiles = _readIntArray(base, valueBody, valueSize) ?? const [];
    } else if (key == 10 && valueType == spaTypeObject) {
      final props = parsePropsPod((base + offset + 8).cast<SpaPod>());
      if (props != null) {
        mute = props.mute;
        channelVolumes = props.channelVolumes;
        channelMap = props.channelMap;
        if (channelVolumes != null && channelVolumes.isNotEmpty) {
          final average =
              channelVolumes.reduce((a, b) => a + b) / channelVolumes.length;
          volume = _gainToVolume(average);
        } else if (props.volume != null) {
          volume = _gainToVolume(props.volume!);
        }
      }
    } else if (key == 11 && valueType == _spaTypeArray) {
      devices = _readIntArray(base, valueBody, valueSize) ?? const [];
    } else if (key == 12 && valueType == _spaTypeInt) {
      profile = _readInt32(base, valueBody);
    }
    offset += _align8(16 + valueSize);
  }
  return PipewireRoute(
    index: index,
    direction: direction,
    device: device,
    name: name,
    description: description,
    priority: priority,
    available: available,
    profiles: List.unmodifiable(profiles),
    devices: List.unmodifiable(devices),
    profile: profile,
    info: Map.unmodifiable(info),
    volume: volume,
    mute: mute,
    channelVolumes:
        channelVolumes == null ? null : List.unmodifiable(channelVolumes),
    channelMap: channelMap == null ? null : List.unmodifiable(channelMap),
  );
}

double _gainToVolume(double gain) =>
    gain <= 0.0 ? 0.0 : math.pow(gain, 1.0 / 3.0).toDouble();

Map<String, String> _parseInfo(
  Pointer<Uint8> base,
  int bodyOffset,
  int valueSize,
) {
  final end = bodyOffset + valueSize;
  var offset = bodyOffset;
  final values = <String>[];
  while (offset + 8 <= end) {
    final size = _readUint32(base, offset);
    final type = _readUint32(base, offset + 4);
    final body = offset + 8;
    if (body + size > end) break;
    if (type == _spaTypeString) {
      values.add(_readString(base, body));
    }
    offset += _align8(8 + size);
  }
  final result = <String, String>{};
  for (var index = 0; index + 1 < values.length; index += 2) {
    result[values[index]] = values[index + 1];
  }
  return result;
}

List<int>? _readIntArray(
  Pointer<Uint8> base,
  int bodyOffset,
  int valueSize,
) {
  final childSize = _readUint32(base, bodyOffset);
  final childType = _readUint32(base, bodyOffset + 4);
  if ((childType != _spaTypeInt && childType != _spaTypeId) ||
      childSize != 4 ||
      valueSize < 8) {
    return null;
  }
  final count = (valueSize - 8) ~/ childSize;
  final values = <int>[];
  for (var index = 0; index < count; index++) {
    values.add(_readInt32(base, bodyOffset + 8 + index * childSize));
  }
  return values;
}

String _readString(Pointer<Uint8> base, int offset) =>
    (base + offset).cast<Utf8>().toDartString();

Pointer<SpaPod> buildPropsPod({
  double? volume,
  bool? mute,
  List<double>? channelVolumes,
}) {
  final props = _buildPropsContent(
    volume: volume,
    mute: mute,
    channelVolumes: channelVolumes,
  );
  return _buildObjectPod(spaTypeObjectProps, spaParamProps, props);
}

BytesBuilder _buildPropsContent({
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
  return props;
}

Pointer<SpaPod> buildProfilePod({
  required int index,
  bool save = true,
}) {
  final props = BytesBuilder();
  _addIntProp(props, 1, index);
  if (save) _addBoolProp(props, 8, true);
  return _buildObjectPod(spaTypeObjectParamProfile, spaParamProfile, props);
}

Pointer<SpaPod> buildRoutePod({
  required int index,
  required int device,
  double? volume,
  bool? mute,
  List<double>? channelVolumes,
  bool save = true,
}) {
  final props = BytesBuilder();
  _addIntProp(props, 1, index);
  _addIntProp(props, 3, device);
  if (volume != null ||
      mute != null ||
      (channelVolumes != null && channelVolumes.isNotEmpty)) {
    final inner = _buildPropsContent(
      volume: volume,
      mute: mute,
      channelVolumes: channelVolumes,
    );
    _addObjectProp(props, 10, spaTypeObjectProps, spaParamProps, inner);
  }
  if (save) _addBoolProp(props, 13, true);
  return _buildObjectPod(spaTypeObjectParamRoute, spaParamRoute, props);
}

Pointer<SpaPod> buildAudioFormatPod({
  required int sampleRate,
  required int channels,
}) {
  final props = BytesBuilder();
  _addIdProp(props, spaFormatMediaType, spaMediaTypeAudio);
  _addIdProp(props, spaFormatMediaSubtype, spaMediaSubtypeRaw);
  _addIdProp(
    props,
    spaFormatAudioFormat,
    Endian.host == Endian.little ? spaAudioFormatF32Le : spaAudioFormatF32Be,
  );
  _addIntProp(props, spaFormatAudioRate, sampleRate);
  _addIntProp(props, spaFormatAudioChannels, channels);
  return _buildObjectPod(spaTypeObjectFormat, spaParamEnumFormat, props);
}

Pointer<SpaPod> _buildObjectPod(
  int objectType,
  int objectId,
  BytesBuilder props,
) {
  final body = BytesBuilder();
  _writeUint32(body, objectType);
  _writeUint32(body, objectId);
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

void _addIdProp(BytesBuilder props, int key, int value) {
  _writeUint32(props, key);
  _writeUint32(props, 0);
  _writeUint32(props, 4);
  _writeUint32(props, _spaTypeId);
  _writeUint32(props, value);
  _pad(props);
}

void _addIntProp(BytesBuilder props, int key, int value) {
  _writeUint32(props, key);
  _writeUint32(props, 0);
  _writeUint32(props, 4);
  _writeUint32(props, _spaTypeInt);
  _writeInt32(props, value);
  _pad(props);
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

void _addObjectProp(
  BytesBuilder props,
  int key,
  int objectType,
  int objectId,
  BytesBuilder innerProps,
) {
  final body = BytesBuilder();
  _writeUint32(body, objectType);
  _writeUint32(body, objectId);
  body.add(innerProps.takeBytes());
  final bodyBytes = body.takeBytes();
  _writeUint32(props, key);
  _writeUint32(props, 0);
  _writeUint32(props, bodyBytes.length);
  _writeUint32(props, spaTypeObject);
  props.add(bodyBytes);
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
