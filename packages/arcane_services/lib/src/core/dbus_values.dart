import 'dart:typed_data';

import 'package:dbus/dbus.dart';

DBusValue? unwrapVariant(DBusValue? value) =>
    value is DBusVariant ? value.value : value;

String? stringValue(DBusValue? value) {
  final unwrapped = unwrapVariant(value);
  return unwrapped is DBusString ? unwrapped.value : null;
}

bool? boolValue(DBusValue? value) {
  final unwrapped = unwrapVariant(value);
  return unwrapped is DBusBoolean ? unwrapped.value : null;
}

int? intValue(DBusValue? value) {
  final unwrapped = unwrapVariant(value);
  if (unwrapped is DBusByte) return unwrapped.value;
  if (unwrapped is DBusInt16) return unwrapped.value;
  if (unwrapped is DBusUint16) return unwrapped.value;
  if (unwrapped is DBusInt32) return unwrapped.value;
  if (unwrapped is DBusUint32) return unwrapped.value;
  if (unwrapped is DBusInt64) return unwrapped.value;
  if (unwrapped is DBusUint64) return unwrapped.value;
  return null;
}

double? doubleValue(DBusValue? value) {
  final unwrapped = unwrapVariant(value);
  if (unwrapped is DBusDouble) return unwrapped.value;
  return intValue(unwrapped)?.toDouble();
}

String? objectPathValue(DBusValue? value) {
  final unwrapped = unwrapVariant(value);
  return unwrapped is DBusObjectPath ? unwrapped.value : null;
}

List<String> stringListValue(DBusValue? value) {
  final unwrapped = unwrapVariant(value);
  if (unwrapped is! DBusArray) return const [];
  return unwrapped.mapString().toList();
}

List<DBusObjectPath> objectPathListValue(DBusValue? value) {
  final unwrapped = unwrapVariant(value);
  if (unwrapped is! DBusArray) return const [];
  return unwrapped.mapObjectPath().toList();
}

List<int> int32ListValue(DBusValue? value) {
  final unwrapped = unwrapVariant(value);
  if (unwrapped is! DBusArray) return const [];
  return unwrapped.mapInt32().toList();
}

List<int> byteListValue(DBusValue? value) {
  final unwrapped = unwrapVariant(value);
  if (unwrapped is! DBusArray) return const [];
  return unwrapped.mapByte().toList();
}

Uint8List byteDataValue(DBusValue? value) =>
    Uint8List.fromList(byteListValue(value));

List<DBusValue> arrayValue(DBusValue? value) {
  final unwrapped = unwrapVariant(value);
  return unwrapped is DBusArray ? unwrapped.children : const [];
}

Map<String, DBusValue> variantDictValue(DBusValue? value) {
  final unwrapped = unwrapVariant(value);
  return unwrapped is DBusDict ? unwrapped.mapStringVariant() : const {};
}

List<Map<String, DBusValue>> variantDictListValue(DBusValue? value) {
  final unwrapped = unwrapVariant(value);
  if (unwrapped is! DBusArray) return const [];
  return unwrapped.children
      .whereType<DBusDict>()
      .map((dict) => dict.mapStringVariant())
      .toList();
}

Object? nativeValue(DBusValue? value) {
  if (value == null) return null;
  if (value is DBusVariant) return nativeValue(value.value);
  if (value is DBusObjectPath) return value.value;
  if (value is DBusArray) {
    return value.children.map(nativeValue).toList();
  }
  if (value is DBusDict) {
    return value.children.map(
      (key, child) => MapEntry(nativeValue(key), nativeValue(child)),
    );
  }
  if (value is DBusStruct) {
    return value.children.map(nativeValue).toList();
  }
  return value.toNative();
}

DBusValue dbusValueFromObject(Object? value) {
  if (value == null) return const DBusString('');
  if (value is DBusValue) return value;
  if (value is String) return DBusString(value);
  if (value is bool) return DBusBoolean(value);
  if (value is int) return DBusInt64(value);
  if (value is double) return DBusDouble(value);
  if (value is Uint8List) return DBusArray.byte(value);
  if (value is List<int>) return DBusArray.byte(value);
  if (value is List<String>) return DBusArray.string(value);
  if (value is List) {
    return DBusArray.variant(value.map(dbusValueFromObject));
  }
  if (value is Map) {
    return DBusDict.stringVariant(
      value.map(
        (key, child) => MapEntry(key.toString(), dbusValueFromObject(child)),
      ),
    );
  }
  return DBusString(value.toString());
}

DBusDict dbusSettings(Map<String, Map<String, DBusValue>> settings) {
  return DBusDict(
    DBusSignature('s'),
    DBusSignature('a{sv}'),
    settings.map(
      (key, properties) => MapEntry(
        DBusString(key),
        DBusDict.stringVariant(properties),
      ),
    ),
  );
}

DBusValue? valueFor(Map<String, DBusValue> values, String key) {
  final value = values[key];
  return value == null ? null : unwrapVariant(value);
}

Map<String, Object?> nativeMap(Map<String, DBusValue> values) {
  return values.map((key, value) => MapEntry(key, nativeValue(value)));
}

String? nativeString(Object? value) => value is String ? value : null;

bool? nativeBool(Object? value) => value is bool ? value : null;

int? nativeInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return null;
}

double? nativeDouble(Object? value) {
  if (value is num) return value.toDouble();
  return null;
}

List<String> nativeStringList(Object? value) =>
    value is List ? value.whereType<String>().toList() : const [];

List<int> nativeIntList(Object? value) =>
    value is List ? value.map(nativeInt).whereType<int>().toList() : const [];

Uint8List nativeByteList(Object? value) {
  if (value is Uint8List) return value;
  if (value is! List) return Uint8List(0);
  return Uint8List.fromList(
    value.map(nativeInt).whereType<int>().toList(growable: false),
  );
}

Map<int, Uint8List> nativeIntBytesMap(Object? value) {
  if (value is! Map || value.isEmpty) return const {};
  final result = <int, Uint8List>{};
  for (final entry in value.entries) {
    final key = nativeInt(entry.key);
    if (key == null) continue;
    result[key] = nativeByteList(entry.value);
  }
  return Map.unmodifiable(result);
}

Map<String, Uint8List> nativeStringBytesMap(Object? value) {
  if (value is! Map || value.isEmpty) return const {};
  final result = <String, Uint8List>{};
  for (final entry in value.entries) {
    final key = nativeString(entry.key);
    if (key == null) continue;
    result[key] = nativeByteList(entry.value);
  }
  return Map.unmodifiable(result);
}

Map<String, Object?> nativeStringMap(Object? value) {
  if (value is! Map) return const {};
  return value.map((key, child) => MapEntry(key.toString(), child));
}

List<Map<String, Object?>> nativeStringMapList(Object? value) {
  if (value is! List) return const [];
  return value.whereType<Map>().map(nativeStringMap).toList();
}
