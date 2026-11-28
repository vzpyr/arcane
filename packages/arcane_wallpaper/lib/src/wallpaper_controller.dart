import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';

import 'wallpaper_models.dart';
import 'wallpaper_source.dart';
import 'wallpaper_store.dart';

class WallpaperController extends ChangeNotifier {
  WallpaperController({
    WallpaperStore? store,
    WallpaperState? initialState,
  })  : _store = store,
        _state = initialState ?? const WallpaperState.empty();

  final WallpaperStore? _store;
  final StreamController<WallpaperState> _changedController =
      StreamController<WallpaperState>.broadcast();

  WallpaperState _state;
  Timer? _slideshowTimer;
  bool _disposed = false;

  WallpaperState get state => _state;

  List<Wallpaper> get wallpapers => _state.wallpapers;

  WallpaperAssignment? get currentAssignment => _state.current;

  Wallpaper? get currentWallpaper => _state.currentWallpaper;

  Map<int, WallpaperAssignment> get outputAssignments =>
      _state.outputAssignments;

  Duration? get slideshowInterval => _state.slideshowInterval;

  Duration get transitionDuration => _state.transitionDuration;

  Stream<WallpaperState> get onChanged => _changedController.stream;

  Future<void> load() async {
    if (_disposed) return;
    final store = _store;
    if (store != null) {
      try {
        _state = await store.load();
      } on WallpaperStoreException {
      } on FileSystemException {}
    }
    _restartSlideshow();
    notifyListeners();
    if (!_changedController.isClosed) _changedController.add(_state);
  }

  Future<void> synchronize({
    Set<String>? bundledAssets,
    String? fallbackSource,
    String? fallbackName,
  }) async {
    if (_disposed) return;
    final stale = <String>[];
    for (final wallpaper in _state.wallpapers) {
      final available = await wallpaperSourceAvailable(
        wallpaper.source,
        bundledAssets: bundledAssets,
      );
      if (!available) stale.add(wallpaper.id);
    }
    for (final id in stale) {
      if (_disposed) return;
      await remove(id);
    }
    if (_state.wallpapers.isEmpty) {
      final source = fallbackSource?.trim() ?? '';
      if (source.isEmpty) return;
      await add(source, name: fallbackName);
      return;
    }
    final currentId = _state.current?.wallpaperId;
    if (currentId == null || _state.wallpaperById(currentId) == null) {
      await select(_state.wallpapers.first.id);
    }
  }

  Future<Wallpaper> add(String source, {String? name}) async {
    final trimmed = source.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(source, 'source', 'Must not be empty');
    }
    for (final wallpaper in _state.wallpapers) {
      if (wallpaper.source == trimmed) return wallpaper;
    }
    final wallpaper = Wallpaper(
      source: trimmed,
      name: name?.trim().isNotEmpty == true ? name!.trim() : _basename(trimmed),
      addedAt: DateTime.now(),
    );
    final wallpapers = [..._state.wallpapers, wallpaper];
    final current =
        _state.current ?? WallpaperAssignment(wallpaperId: wallpaper.id);
    _state = WallpaperState(
      wallpapers: List.unmodifiable(wallpapers),
      current: current,
      outputAssignments: _state.outputAssignments,
      slideshowInterval: _state.slideshowInterval,
      transitionDuration: _state.transitionDuration,
    );
    await _commit(restartSlideshow: true);
    return wallpaper;
  }

  Future<void> remove(String id) async {
    final wallpapers =
        _state.wallpapers.where((wallpaper) => wallpaper.id != id).toList();
    if (wallpapers.length == _state.wallpapers.length) return;
    var current = _state.current;
    if (current?.wallpaperId == id) {
      current = wallpapers.isEmpty
          ? null
          : WallpaperAssignment(
              wallpaperId: wallpapers.first.id,
              fit: current?.fit ?? WallpaperFit.cover,
              crop: current?.crop,
              alignment: current?.alignment ?? Alignment.center,
            );
    }
    final outputAssignments = <int, WallpaperAssignment>{};
    for (final entry in _state.outputAssignments.entries) {
      if (entry.value.wallpaperId != id) {
        outputAssignments[entry.key] = entry.value;
      }
    }
    _state = WallpaperState(
      wallpapers: List.unmodifiable(wallpapers),
      current: current,
      outputAssignments: Map.unmodifiable(outputAssignments),
      slideshowInterval: _state.slideshowInterval,
      transitionDuration: _state.transitionDuration,
    );
    await _commit(restartSlideshow: true);
  }

  Future<void> select(String id) async {
    if (_state.wallpaperById(id) == null) {
      throw ArgumentError.value(id, 'id', 'Unknown wallpaper');
    }
    final current = (_state.current ?? WallpaperAssignment(wallpaperId: id))
        .copyWith(wallpaperId: id);
    _state = WallpaperState(
      wallpapers: _state.wallpapers,
      current: current,
      outputAssignments: _state.outputAssignments,
      slideshowInterval: _state.slideshowInterval,
      transitionDuration: _state.transitionDuration,
    );
    await _commit(restartSlideshow: true);
  }

  Future<void> setFit(WallpaperFit fit, {int? outputId}) {
    return _updateAssignment(
      outputId: outputId,
      update: (assignment) => assignment.copyWith(fit: fit),
    );
  }

  Future<void> setCrop(Rect? crop, {int? outputId}) {
    final normalized = _normalizeCrop(crop);
    return _updateAssignment(
      outputId: outputId,
      update: (assignment) => assignment.copyWith(
        crop: normalized,
        clearCrop: normalized == null,
      ),
    );
  }

  Future<void> setAlignment(Alignment alignment, {int? outputId}) {
    final normalized = Alignment(
      alignment.x.clamp(-1, 1),
      alignment.y.clamp(-1, 1),
    );
    return _updateAssignment(
      outputId: outputId,
      update: (assignment) => assignment.copyWith(alignment: normalized),
    );
  }

  Future<void> assignToOutput(int outputId, String wallpaperId) async {
    if (_state.wallpaperById(wallpaperId) == null) {
      throw ArgumentError.value(
          wallpaperId, 'wallpaperId', 'Unknown wallpaper');
    }
    final base = _state.outputAssignments[outputId] ??
        _state.current ??
        WallpaperAssignment(wallpaperId: wallpaperId);
    final outputAssignments = <int, WallpaperAssignment>{
      ..._state.outputAssignments,
      outputId: base.copyWith(wallpaperId: wallpaperId),
    };
    _state = WallpaperState(
      wallpapers: _state.wallpapers,
      current: _state.current,
      outputAssignments: Map.unmodifiable(outputAssignments),
      slideshowInterval: _state.slideshowInterval,
      transitionDuration: _state.transitionDuration,
    );
    await _commit();
  }

  Future<void> clearOutputAssignment(int outputId) async {
    if (!_state.outputAssignments.containsKey(outputId)) return;
    final outputAssignments = Map<int, WallpaperAssignment>.from(
      _state.outputAssignments,
    )..remove(outputId);
    _state = WallpaperState(
      wallpapers: _state.wallpapers,
      current: _state.current,
      outputAssignments: Map.unmodifiable(outputAssignments),
      slideshowInterval: _state.slideshowInterval,
      transitionDuration: _state.transitionDuration,
    );
    await _commit();
  }

  Future<void> setSlideshow(Duration? interval) async {
    final normalized =
        interval == null || interval <= Duration.zero ? null : interval;
    _state = WallpaperState(
      wallpapers: _state.wallpapers,
      current: _state.current,
      outputAssignments: _state.outputAssignments,
      slideshowInterval: normalized,
      transitionDuration: _state.transitionDuration,
    );
    await _commit(restartSlideshow: true);
  }

  Future<void> setTransitionDuration(Duration duration) async {
    final normalized = duration < Duration.zero ? Duration.zero : duration;
    _state = WallpaperState(
      wallpapers: _state.wallpapers,
      current: _state.current,
      outputAssignments: _state.outputAssignments,
      slideshowInterval: _state.slideshowInterval,
      transitionDuration: normalized,
    );
    await _commit();
  }

  Future<void> next() async {
    final wallpapers = _state.wallpapers;
    if (wallpapers.isEmpty) return;
    final currentId = _state.current?.wallpaperId;
    final index = wallpapers.indexWhere(
      (wallpaper) => wallpaper.id == currentId,
    );
    final nextIndex = index < 0 ? 0 : (index + 1) % wallpapers.length;
    await select(wallpapers[nextIndex].id);
  }

  Future<void> previous() async {
    final wallpapers = _state.wallpapers;
    if (wallpapers.isEmpty) return;
    final currentId = _state.current?.wallpaperId;
    final index = wallpapers.indexWhere(
      (wallpaper) => wallpaper.id == currentId,
    );
    final previousIndex =
        index <= 0 ? wallpapers.length - 1 : (index - 1) % wallpapers.length;
    await select(wallpapers[previousIndex].id);
  }

  WallpaperAssignment? assignmentForOutput(int? outputId) {
    if (outputId == null) return _state.current;
    return _state.outputAssignments[outputId] ?? _state.current;
  }

  Future<void> _updateAssignment({
    required WallpaperAssignment Function(WallpaperAssignment assignment)
        update,
    int? outputId,
  }) async {
    final base = outputId == null
        ? _state.current
        : _state.outputAssignments[outputId] ?? _state.current;
    if (base == null) return;
    final updated = update(base);
    if (outputId == null) {
      _state = WallpaperState(
        wallpapers: _state.wallpapers,
        current: updated,
        outputAssignments: _state.outputAssignments,
        slideshowInterval: _state.slideshowInterval,
        transitionDuration: _state.transitionDuration,
      );
    } else {
      final outputAssignments = <int, WallpaperAssignment>{
        ..._state.outputAssignments,
        outputId: updated,
      };
      _state = WallpaperState(
        wallpapers: _state.wallpapers,
        current: _state.current,
        outputAssignments: Map.unmodifiable(outputAssignments),
        slideshowInterval: _state.slideshowInterval,
        transitionDuration: _state.transitionDuration,
      );
    }
    await _commit();
  }

  Future<void> _commit({bool restartSlideshow = false}) async {
    if (_disposed) return;
    if (restartSlideshow) _restartSlideshow();
    notifyListeners();
    if (!_changedController.isClosed) _changedController.add(_state);
    final store = _store;
    if (store != null) {
      try {
        await store.save(_state);
      } on WallpaperStoreException {
      } on FileSystemException {}
    }
  }

  void _restartSlideshow() {
    if (_disposed) return;
    _slideshowTimer?.cancel();
    _slideshowTimer = null;
    final interval = _state.slideshowInterval;
    if (interval == null ||
        interval <= Duration.zero ||
        _state.wallpapers.length < 2) {
      return;
    }
    _slideshowTimer = Timer.periodic(interval, (_) {
      unawaited(next());
    });
  }

  Rect? _normalizeCrop(Rect? crop) {
    if (crop == null) return null;
    final left = crop.left.clamp(0.0, 1.0);
    final top = crop.top.clamp(0.0, 1.0);
    final right = crop.right.clamp(0.0, 1.0);
    final bottom = crop.bottom.clamp(0.0, 1.0);
    if (right <= left || bottom <= top) return null;
    return Rect.fromLTRB(left, top, right, bottom);
  }

  String _basename(String source) {
    final uri = Uri.tryParse(source);
    if (uri != null && uri.scheme == 'file' && uri.pathSegments.isNotEmpty) {
      return uri.pathSegments.last;
    }
    final parts = source.split(RegExp(r'[/\\]'));
    return parts.isEmpty ? source : parts.last;
  }

  @override
  void dispose() {
    _disposed = true;
    _slideshowTimer?.cancel();
    _slideshowTimer = null;
    _changedController.close();
    super.dispose();
  }
}
