import 'dart:async';
import 'dart:ui';
import 'bridge.dart';

class ForeignToplevel {
  final int handleId;

  final String title;

  final String appId;

  final List<int> outputIds;

  final bool maximized;

  final bool minimized;

  final bool activated;

  final bool fullscreen;

  final int? parentHandleId;

  const ForeignToplevel({
    required this.handleId,
    required this.title,
    required this.appId,
    required this.outputIds,
    required this.maximized,
    required this.minimized,
    required this.activated,
    required this.fullscreen,
    this.parentHandleId,
  });

  factory ForeignToplevel.fromMap(Map<dynamic, dynamic> map) {
    final rawOutputs = map['outputIds'] as List? ?? [];
    return ForeignToplevel(
      handleId: (map['handleId'] as num).toInt(),
      title: map['title'] as String? ?? '',
      appId: map['appId'] as String? ?? '',
      outputIds: rawOutputs.map((e) => (e as num).toInt()).toList(),
      maximized: map['maximized'] as bool? ?? false,
      minimized: map['minimized'] as bool? ?? false,
      activated: map['activated'] as bool? ?? false,
      fullscreen: map['fullscreen'] as bool? ?? false,
      parentHandleId: (map['parentHandleId'] as num?)?.toInt(),
    );
  }

  Future<void> activate() {
    return ShellBridge.instance.foreignToplevelActivate(handleId);
  }

  Future<void> setMaximized(bool maximized) {
    return ShellBridge.instance
        .foreignToplevelSetMaximized(handleId, maximized);
  }

  Future<void> setMinimized(bool minimized) {
    return ShellBridge.instance
        .foreignToplevelSetMinimized(handleId, minimized);
  }

  Future<void> setFullscreen(bool fullscreen, {int? outputId}) {
    return ShellBridge.instance.foreignToplevelSetFullscreen(
      handleId,
      fullscreen,
      outputId: outputId,
    );
  }

  Future<void> close() {
    return ShellBridge.instance.foreignToplevelClose(handleId);
  }

  Future<void> setRectangle({required int viewId, required Rect rect}) {
    return ShellBridge.instance
        .foreignToplevelSetRectangle(handleId, viewId, rect);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ForeignToplevel &&
          runtimeType == other.runtimeType &&
          handleId == other.handleId &&
          title == other.title &&
          appId == other.appId &&
          maximized == other.maximized &&
          minimized == other.minimized &&
          activated == other.activated &&
          fullscreen == other.fullscreen &&
          parentHandleId == other.parentHandleId;

  @override
  int get hashCode => Object.hash(
        handleId,
        title,
        appId,
        maximized,
        minimized,
        activated,
        fullscreen,
        parentHandleId,
      );

  @override
  String toString() {
    return 'ForeignToplevel(id: $handleId, title: "$title", appId: "$appId", active: $activated)';
  }
}

class ForeignToplevelManager {
  static final ForeignToplevelManager instance = ForeignToplevelManager._();

  final Map<int, ForeignToplevel> _cachedToplevels = {};
  final StreamController<ForeignToplevel> _updatedController =
      StreamController<ForeignToplevel>.broadcast();
  final StreamController<int> _closedController =
      StreamController<int>.broadcast();
  final StreamController<List<ForeignToplevel>> _toplevelsChangedController =
      StreamController<List<ForeignToplevel>>.broadcast();

  bool _initialized = false;

  ForeignToplevelManager._() {
    ShellBridge.instance.onForeignToplevelUpdated.listen((map) {
      final toplevel = ForeignToplevel.fromMap(map);
      _cachedToplevels[toplevel.handleId] = toplevel;
      _updatedController.add(toplevel);
      _toplevelsChangedController.add(toplevels);
    });

    ShellBridge.instance.onForeignToplevelClosed.listen((handleId) {
      _cachedToplevels.remove(handleId);
      _closedController.add(handleId);
      _toplevelsChangedController.add(toplevels);
    });
  }

  List<ForeignToplevel> get toplevels =>
      List.unmodifiable(_cachedToplevels.values);

  Stream<ForeignToplevel> get onToplevelUpdated => _updatedController.stream;

  Stream<int> get onToplevelClosed => _closedController.stream;

  Stream<List<ForeignToplevel>> get onToplevelsChanged =>
      _toplevelsChangedController.stream;

  Future<List<ForeignToplevel>> getToplevels() async {
    final list = await ShellBridge.instance.foreignToplevelGetList();
    _cachedToplevels.clear();
    for (final raw in list) {
      final toplevel = ForeignToplevel.fromMap(raw);
      _cachedToplevels[toplevel.handleId] = toplevel;
    }
    _initialized = true;
    _toplevelsChangedController.add(toplevels);
    return toplevels;
  }

  bool get isInitialized => _initialized;
}
