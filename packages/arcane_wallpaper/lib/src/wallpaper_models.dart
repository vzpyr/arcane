import 'package:flutter/widgets.dart';

enum WallpaperFit { cover, contain, stretch, center, tile }

class Wallpaper {
  final String source;
  final String name;
  final DateTime addedAt;

  const Wallpaper({
    required this.source,
    required this.name,
    required this.addedAt,
  });

  String get id => source;

  Map<String, Object?> toJson() {
    return {
      'source': source,
      'name': name,
      'addedAt': addedAt.toIso8601String(),
    };
  }

  factory Wallpaper.fromJson(Map<String, dynamic> json) {
    final source = json['source'] as String? ?? '';
    return Wallpaper(
      source: source,
      name: json['name'] as String? ?? source.split('/').last,
      addedAt:
          DateTime.tryParse(json['addedAt'] as String? ?? '') ?? DateTime.now(),
    );
  }
}

class WallpaperAssignment {
  final String wallpaperId;
  final WallpaperFit fit;
  final Rect? crop;
  final Alignment alignment;

  const WallpaperAssignment({
    required this.wallpaperId,
    this.fit = WallpaperFit.cover,
    this.crop,
    this.alignment = Alignment.center,
  });

  WallpaperAssignment copyWith({
    String? wallpaperId,
    WallpaperFit? fit,
    Rect? crop,
    Alignment? alignment,
    bool clearCrop = false,
  }) {
    return WallpaperAssignment(
      wallpaperId: wallpaperId ?? this.wallpaperId,
      fit: fit ?? this.fit,
      crop: clearCrop ? null : crop ?? this.crop,
      alignment: alignment ?? this.alignment,
    );
  }

  Map<String, Object?> toJson() {
    return {
      'wallpaperId': wallpaperId,
      'fit': fit.name,
      'crop': crop == null
          ? null
          : [crop!.left, crop!.top, crop!.right, crop!.bottom],
      'alignment': [alignment.x, alignment.y],
    };
  }

  factory WallpaperAssignment.fromJson(Map<String, dynamic> json) {
    final fitName = json['fit'] as String? ?? WallpaperFit.cover.name;
    final fit = WallpaperFit.values.firstWhere(
      (value) => value.name == fitName,
      orElse: () => WallpaperFit.cover,
    );
    final cropValue = json['crop'];
    Rect? crop;
    if (cropValue is List && cropValue.length >= 4) {
      final left = (cropValue[0] as num?)?.toDouble() ?? 0;
      final top = (cropValue[1] as num?)?.toDouble() ?? 0;
      final right = (cropValue[2] as num?)?.toDouble() ?? 1;
      final bottom = (cropValue[3] as num?)?.toDouble() ?? 1;
      crop = Rect.fromLTRB(left, top, right, bottom);
    }
    final alignmentValue = json['alignment'];
    var alignment = Alignment.center;
    if (alignmentValue is List && alignmentValue.length >= 2) {
      alignment = Alignment(
        (alignmentValue[0] as num?)?.toDouble() ?? 0,
        (alignmentValue[1] as num?)?.toDouble() ?? 0,
      );
    }
    return WallpaperAssignment(
      wallpaperId: json['wallpaperId'] as String? ?? '',
      fit: fit,
      crop: crop,
      alignment: alignment,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is WallpaperAssignment &&
        other.wallpaperId == wallpaperId &&
        other.fit == fit &&
        other.crop == crop &&
        other.alignment == alignment;
  }

  @override
  int get hashCode => Object.hash(wallpaperId, fit, crop, alignment);
}

class WallpaperState {
  final List<Wallpaper> wallpapers;
  final WallpaperAssignment? current;
  final Map<int, WallpaperAssignment> outputAssignments;
  final Duration? slideshowInterval;
  final Duration transitionDuration;

  const WallpaperState({
    required this.wallpapers,
    required this.current,
    required this.outputAssignments,
    required this.slideshowInterval,
    required this.transitionDuration,
  });

  const WallpaperState.empty()
      : wallpapers = const [],
        current = null,
        outputAssignments = const {},
        slideshowInterval = null,
        transitionDuration = const Duration(milliseconds: 300);

  Wallpaper? get currentWallpaper {
    final assignment = current;
    if (assignment == null) return null;
    for (final wallpaper in wallpapers) {
      if (wallpaper.id == assignment.wallpaperId) return wallpaper;
    }
    return null;
  }

  Wallpaper? wallpaperById(String id) {
    for (final wallpaper in wallpapers) {
      if (wallpaper.id == id) return wallpaper;
    }
    return null;
  }

  Map<String, Object?> toJson() {
    return {
      'wallpapers': wallpapers.map((wallpaper) => wallpaper.toJson()).toList(),
      'current': current?.toJson(),
      'outputAssignments': outputAssignments.map(
        (key, value) => MapEntry('$key', value.toJson()),
      ),
      'slideshowMs': slideshowInterval?.inMilliseconds,
      'transitionMs': transitionDuration.inMilliseconds,
    };
  }

  factory WallpaperState.fromJson(Map<String, dynamic> json) {
    final wallpapers = <Wallpaper>[];
    final rawWallpapers = json['wallpapers'];
    if (rawWallpapers is List) {
      for (final entry in rawWallpapers.whereType<Map>()) {
        wallpapers.add(
          Wallpaper.fromJson(Map<String, dynamic>.from(entry)),
        );
      }
    }
    final rawCurrent = json['current'];
    final current = rawCurrent is Map
        ? WallpaperAssignment.fromJson(
            Map<String, dynamic>.from(rawCurrent),
          )
        : null;
    final outputAssignments = <int, WallpaperAssignment>{};
    final rawOutputs = json['outputAssignments'];
    if (rawOutputs is Map) {
      for (final entry in rawOutputs.entries) {
        final outputId = int.tryParse(entry.key.toString());
        if (outputId == null || entry.value is! Map) continue;
        outputAssignments[outputId] = WallpaperAssignment.fromJson(
          Map<String, dynamic>.from(entry.value as Map),
        );
      }
    }
    final slideshowMs = json['slideshowMs'];
    final transitionMs = json['transitionMs'];
    return WallpaperState(
      wallpapers: List.unmodifiable(wallpapers),
      current: current,
      outputAssignments: Map.unmodifiable(outputAssignments),
      slideshowInterval: slideshowMs is num && slideshowMs > 0
          ? Duration(milliseconds: slideshowMs.toInt())
          : null,
      transitionDuration: transitionMs is num
          ? Duration(milliseconds: transitionMs.toInt())
          : const Duration(milliseconds: 300),
    );
  }
}
