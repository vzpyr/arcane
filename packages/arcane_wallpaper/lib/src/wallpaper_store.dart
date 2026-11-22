import 'dart:convert';
import 'dart:io';

import 'wallpaper_models.dart';

class WallpaperStoreException implements Exception {
  const WallpaperStoreException(this.message, {this.cause});

  final String message;
  final Object? cause;

  @override
  String toString() {
    final detail = cause == null ? '' : ' ($cause)';
    return 'WallpaperStoreException: $message$detail';
  }
}

abstract interface class WallpaperStore {
  Future<WallpaperState> load();
  Future<void> save(WallpaperState state);
}

class JsonWallpaperStore implements WallpaperStore {
  JsonWallpaperStore({required this.path});

  final String path;

  File get file => File(path);

  @override
  Future<WallpaperState> load() async {
    final target = file;
    if (!await target.exists()) return const WallpaperState.empty();
    try {
      final text = await target.readAsString();
      if (text.trim().isEmpty) return const WallpaperState.empty();
      final decoded = jsonDecode(text);
      if (decoded is! Map) return const WallpaperState.empty();
      return WallpaperState.fromJson(Map<String, dynamic>.from(decoded));
    } on FormatException {
      return const WallpaperState.empty();
    } on FileSystemException {
      return const WallpaperState.empty();
    }
  }

  @override
  Future<void> save(WallpaperState state) async {
    final target = file;
    final parent = target.parent;
    if (!await parent.exists()) {
      await parent.create(recursive: true);
    }
    final temporary = File('${target.path}.tmp');
    try {
      await temporary.writeAsString(
        const JsonEncoder.withIndent('  ').convert(state.toJson()),
        flush: true,
      );
      await temporary.rename(target.path);
    } on FileSystemException catch (error) {
      if (await temporary.exists()) {
        try {
          await temporary.delete();
        } on FileSystemException {}
      }
      throw WallpaperStoreException(
        'Could not persist wallpaper state to ${target.path}',
        cause: error,
      );
    }
  }
}
