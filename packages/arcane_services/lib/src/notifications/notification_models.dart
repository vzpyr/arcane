import 'dart:typed_data';

import '../core/dbus_values.dart';
import '../core/image.dart';

enum NotificationUrgency { low, normal, critical, unknown }

NotificationUrgency notificationUrgencyFromValue(Object? value) {
  return switch (nativeInt(value)) {
    0 => NotificationUrgency.low,
    1 => NotificationUrgency.normal,
    2 => NotificationUrgency.critical,
    _ => NotificationUrgency.unknown,
  };
}

int notificationUrgencyToValue(NotificationUrgency urgency) {
  return switch (urgency) {
    NotificationUrgency.low => 0,
    NotificationUrgency.normal => 1,
    NotificationUrgency.critical => 2,
    NotificationUrgency.unknown => 1,
  };
}

enum NotificationCloseReason { expired, dismissed, closed, undefined, unknown }

NotificationCloseReason notificationCloseReasonFromValue(int value) {
  return switch (value) {
    1 => NotificationCloseReason.expired,
    2 => NotificationCloseReason.dismissed,
    3 => NotificationCloseReason.closed,
    4 => NotificationCloseReason.undefined,
    _ => NotificationCloseReason.unknown,
  };
}

class NotificationAction {
  final String key;
  final String label;

  const NotificationAction({required this.key, required this.label});
}

class NotificationImage {
  final int width;
  final int height;
  final int rowstride;
  final bool hasAlpha;
  final int bitsPerSample;
  final int channels;
  final Uint8List data;

  const NotificationImage({
    required this.width,
    required this.height,
    required this.rowstride,
    required this.hasAlpha,
    required this.bitsPerSample,
    required this.channels,
    required this.data,
  });

  static NotificationImage? fromNative(Object? value) {
    if (value is! List || value.length < 7) return null;
    return NotificationImage(
      width: nativeInt(value[0]) ?? 0,
      height: nativeInt(value[1]) ?? 0,
      rowstride: nativeInt(value[2]) ?? 0,
      hasAlpha: nativeBool(value[3]) ?? false,
      bitsPerSample: nativeInt(value[4]) ?? 0,
      channels: nativeInt(value[5]) ?? 0,
      data: Uint8List.fromList(nativeIntList(value[6])),
    );
  }

  Uint8List toRgba() {
    if (bitsPerSample != 8) return Uint8List(0);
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

class Notification {
  final int id;
  final String appName;
  final String appIcon;
  final String summary;
  final String body;
  final List<NotificationAction> actions;
  final Map<String, Object?> hints;
  final int expireTimeout;
  final DateTime timestamp;
  final NotificationUrgency urgency;
  final String? category;
  final String? desktopEntry;
  final bool resident;
  final bool transient;
  final NotificationImage? image;
  final String? imagePath;
  final String? sound;
  final int? senderPid;
  final int? replacesId;

  const Notification({
    required this.id,
    required this.appName,
    required this.appIcon,
    required this.summary,
    required this.body,
    required this.actions,
    required this.hints,
    required this.expireTimeout,
    required this.timestamp,
    required this.urgency,
    this.category,
    this.desktopEntry,
    this.resident = false,
    this.transient = false,
    this.image,
    this.imagePath,
    this.sound,
    this.senderPid,
    this.replacesId,
  });

  bool get hasImage =>
      image != null || (imagePath != null && imagePath!.isNotEmpty);

  Notification copyWith({
    int? id,
    String? appName,
    String? appIcon,
    String? summary,
    String? body,
    List<NotificationAction>? actions,
    Map<String, Object?>? hints,
    int? expireTimeout,
    DateTime? timestamp,
    NotificationUrgency? urgency,
    String? category,
    String? desktopEntry,
    bool? resident,
    bool? transient,
    NotificationImage? image,
    String? imagePath,
    String? sound,
    int? senderPid,
    int? replacesId,
  }) {
    return Notification(
      id: id ?? this.id,
      appName: appName ?? this.appName,
      appIcon: appIcon ?? this.appIcon,
      summary: summary ?? this.summary,
      body: body ?? this.body,
      actions: actions ?? this.actions,
      hints: hints ?? this.hints,
      expireTimeout: expireTimeout ?? this.expireTimeout,
      timestamp: timestamp ?? this.timestamp,
      urgency: urgency ?? this.urgency,
      category: category ?? this.category,
      desktopEntry: desktopEntry ?? this.desktopEntry,
      resident: resident ?? this.resident,
      transient: transient ?? this.transient,
      image: image ?? this.image,
      imagePath: imagePath ?? this.imagePath,
      sound: sound ?? this.sound,
      senderPid: senderPid ?? this.senderPid,
      replacesId: replacesId ?? this.replacesId,
    );
  }
}

class NotificationClosed {
  final int id;
  final NotificationCloseReason reason;

  const NotificationClosed({required this.id, required this.reason});
}

class NotificationReplied {
  final int id;
  final String text;

  const NotificationReplied({required this.id, required this.text});
}

class NotificationActionInvoked {
  final int id;
  final String actionKey;

  const NotificationActionInvoked({
    required this.id,
    required this.actionKey,
  });
}

class NotificationServerInfo {
  final String name;
  final String vendor;
  final String version;
  final String specVersion;

  const NotificationServerInfo({
    required this.name,
    required this.vendor,
    required this.version,
    required this.specVersion,
  });
}
