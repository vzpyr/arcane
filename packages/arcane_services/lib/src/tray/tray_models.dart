import 'dart:typed_data';

import '../core/dbus_values.dart';
import '../core/image.dart';

class TrayPixmap {
  final int width;
  final int height;
  final int rowstride;
  final bool hasAlpha;
  final int channels;
  final Uint8List data;

  const TrayPixmap({
    required this.width,
    required this.height,
    required this.rowstride,
    required this.hasAlpha,
    required this.channels,
    required this.data,
  });

  static TrayPixmap? fromNative(Object? value) {
    if (value is! List || value.length < 7) return null;
    return TrayPixmap(
      width: nativeInt(value[0]) ?? 0,
      height: nativeInt(value[1]) ?? 0,
      rowstride: nativeInt(value[2]) ?? 0,
      hasAlpha: nativeBool(value[3]) ?? false,
      channels: nativeInt(value[5]) ?? 4,
      data: Uint8List.fromList(nativeIntList(value[6])),
    );
  }

  static TrayPixmap _fromPixmapList(List<Object?> value) {
    final width = value.isNotEmpty ? nativeInt(value[0]) ?? 0 : 0;
    final height = value.length > 1 ? nativeInt(value[1]) ?? 0 : 0;
    return TrayPixmap(
      width: width,
      height: height,
      rowstride: width * 4,
      hasAlpha: true,
      channels: 4,
      data: value.length > 2
          ? Uint8List.fromList(nativeIntList(value[2]))
          : Uint8List(0),
    );
  }

  static List<TrayPixmap> _listFromNative(Object? value) {
    if (value is! List) return const [];
    return value
        .whereType<List>()
        .map((entry) => _fromPixmapList(entry.cast<Object?>()))
        .toList();
  }

  Uint8List toRgba() {
    if (channels == 4) {
      return argb32ToRgba(
        data,
        width,
        height,
        rowstride,
        hasAlpha: hasAlpha,
      );
    }
    if (channels == 3) {
      return rgb24ToRgba(data, width, height, rowstride);
    }
    return Uint8List(0);
  }
}

class TrayToolTip {
  final String? iconName;
  final List<TrayPixmap> iconPixmaps;
  final String? title;
  final String? text;

  const TrayToolTip({
    this.iconName,
    this.iconPixmaps = const [],
    this.title,
    this.text,
  });

  static TrayToolTip? fromNative(Object? value) {
    if (value is! List || value.length < 4) return null;
    return TrayToolTip(
      iconName: nativeString(value[0]),
      iconPixmaps: TrayPixmap._listFromNative(value[1]),
      title: nativeString(value[2]),
      text: nativeString(value[3]),
    );
  }
}

class TrayItemInfo {
  final String id;
  final String? category;
  final String? title;
  final String? status;
  final int? windowId;
  final String? iconName;
  final List<TrayPixmap> iconPixmaps;
  final String? overlayIconName;
  final List<TrayPixmap> overlayIconPixmaps;
  final String? attentionIconName;
  final List<TrayPixmap> attentionIconPixmaps;
  final String? attentionMovieName;
  final TrayToolTip? toolTip;
  final bool itemIsMenu;
  final String? menuPath;
  final String? iconThemePath;
  final String? xAyatanaLabel;
  final String? xAyatanaLabelGuide;
  final int? xAyatanaOrderingIndex;

  const TrayItemInfo({
    required this.id,
    this.category,
    this.title,
    this.status,
    this.windowId,
    this.iconName,
    this.iconPixmaps = const [],
    this.overlayIconName,
    this.overlayIconPixmaps = const [],
    this.attentionIconName,
    this.attentionIconPixmaps = const [],
    this.attentionMovieName,
    this.toolTip,
    this.itemIsMenu = false,
    this.menuPath,
    this.iconThemePath,
    this.xAyatanaLabel,
    this.xAyatanaLabelGuide,
    this.xAyatanaOrderingIndex,
  });

  factory TrayItemInfo.fromNative(Map<String, Object?> values) {
    return TrayItemInfo(
      id: nativeString(values['Id']) ?? '',
      category: nativeString(values['Category']),
      title: nativeString(values['Title']),
      status: nativeString(values['Status']),
      windowId: nativeInt(values['WindowId']),
      iconName: nativeString(values['IconName']),
      iconPixmaps: TrayPixmap._listFromNative(values['IconPixmap']),
      overlayIconName: nativeString(values['OverlayIconName']),
      overlayIconPixmaps:
          TrayPixmap._listFromNative(values['OverlayIconPixmap']),
      attentionIconName: nativeString(values['AttentionIconName']),
      attentionIconPixmaps:
          TrayPixmap._listFromNative(values['AttentionIconPixmap']),
      attentionMovieName: nativeString(values['AttentionMovieName']),
      toolTip: TrayToolTip.fromNative(values['ToolTip']),
      itemIsMenu: nativeBool(values['ItemIsMenu']) ?? false,
      menuPath: nativeString(values['Menu']),
      iconThemePath: nativeString(values['IconThemePath']),
      xAyatanaLabel: nativeString(values['XAyatanaLabel']),
      xAyatanaLabelGuide: nativeString(values['XAyatanaLabelGuide']),
      xAyatanaOrderingIndex: nativeInt(values['XAyatanaOrderingIndex']),
    );
  }

  bool get isActive => status == 'Active';

  bool get needsAttention => status == 'NeedsAttention';

  TrayPixmap? get bestPixmap {
    if (iconPixmaps.isEmpty) return null;
    final sorted = [...iconPixmaps]
      ..sort((a, b) => (b.width * b.height).compareTo(a.width * a.height));
    return sorted.first;
  }
}

class TrayMenuEntry {
  final int id;
  final Map<String, Object?> _properties;
  final List<TrayMenuEntry> children;

  const TrayMenuEntry._({
    required this.id,
    required Map<String, Object?> properties,
    this.children = const [],
  }) : _properties = properties;

  Map<String, Object?> get properties => _properties;

  static TrayMenuEntry? fromNative(Object? value) {
    if (value is! List || value.length < 3) return null;
    final id = nativeInt(value[0]) ?? 0;
    final properties = nativeStringMap(value[1]);
    final childEntries = <TrayMenuEntry>[];
    if (value[2] is List) {
      for (final child in value[2] as List) {
        final entry = fromNative(child);
        if (entry != null) childEntries.add(entry);
      }
    }
    return TrayMenuEntry._(
      id: id,
      properties: properties,
      children: List.unmodifiable(childEntries),
    );
  }

  String? get label => nativeString(_properties['label']);

  bool get enabled => nativeBool(_properties['enabled']) ?? true;

  bool get visible => nativeBool(_properties['visible']) ?? true;

  String? get type => nativeString(_properties['type']);

  bool get isSeparator => type == 'separator';

  String? get iconName => nativeString(_properties['icon-name']);

  TrayPixmap? get iconPixmap => TrayPixmap.fromNative(_properties['icon-data']);

  String? get childrenDisplay => nativeString(_properties['children-display']);

  bool get hasSubmenu => childrenDisplay == 'submenu';

  String? get toggleType => nativeString(_properties['toggle-type']);

  int? get toggleState => nativeInt(_properties['toggle-state']);

  String? get shortcut => nativeString(_properties['shortcut']);

  String? get disposition => nativeString(_properties['disposition']);

  TrayMenuEntry? find(int entryId) {
    if (id == entryId) return this;
    for (final child in children) {
      final found = child.find(entryId);
      if (found != null) return found;
    }
    return null;
  }
}

class TrayRegistration {
  final String registration;
  final String busName;
  final String path;

  const TrayRegistration({
    required this.registration,
    required this.busName,
    required this.path,
  });

  String get key => '$busName|$path';
}

class TrayItemActivationRequest {
  final int id;
  final int timestamp;

  const TrayItemActivationRequest({
    required this.id,
    required this.timestamp,
  });
}

class TrayMenuPropertiesUpdate {
  final Map<int, Map<String, Object?>> updated;
  final List<int> removed;

  const TrayMenuPropertiesUpdate({
    required this.updated,
    required this.removed,
  });
}
