import 'dart:async';
import 'dart:ui';
import 'bridge.dart';

/// Represents an opened Wayland toplevel window managed across the desktop session.
class ForeignToplevel {
  /// Unique identifier of this toplevel window.
  final int handleId;

  /// The title of the toplevel window.
  final String title;

  /// The application ID (e.g. desktop entry or class name) of the toplevel window.
  final String appId;

  /// List of output IDs this toplevel is currently visible on.
  final List<int> outputIds;

  /// Whether the toplevel is currently maximized.
  final bool maximized;

  /// Whether the toplevel is currently minimized.
  final bool minimized;

  /// Whether the toplevel is currently active/focused.
  final bool activated;

  /// Whether the toplevel is currently fullscreen.
  final bool fullscreen;

  /// Handle ID of the parent toplevel, if any.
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

  /// Request that this toplevel be activated and focused by the compositor.
  Future<void> activate() {
    return ShellBridge.instance.foreignToplevelActivate(handleId);
  }

  /// Request that this toplevel be maximized or unmaximized.
  Future<void> setMaximized(bool maximized) {
    return ShellBridge.instance.foreignToplevelSetMaximized(handleId, maximized);
  }

  /// Request that this toplevel be minimized or unminimized.
  Future<void> setMinimized(bool minimized) {
    return ShellBridge.instance.foreignToplevelSetMinimized(handleId, minimized);
  }

  /// Request that this toplevel be fullscreened or unfullscreened.
  Future<void> setFullscreen(bool fullscreen, {int? outputId}) {
    return ShellBridge.instance.foreignToplevelSetFullscreen(
      handleId,
      fullscreen,
      outputId: outputId,
    );
  }

  /// Send a request to the toplevel to close itself.
  Future<void> close() {
    return ShellBridge.instance.foreignToplevelClose(handleId);
  }

  /// Set the rectangle in a surface that represents this toplevel (e.g. for minimize animation).
  Future<void> setRectangle({required int viewId, required Rect rect}) {
    return ShellBridge.instance.foreignToplevelSetRectangle(handleId, viewId, rect);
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

/// Manager for discovering, tracking, and interacting with all opened windows across the Wayland session.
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

  /// Get the currently known list of opened toplevel windows.
  List<ForeignToplevel> get toplevels =>
      List.unmodifiable(_cachedToplevels.values);

  /// Stream of individual toplevel updates.
  Stream<ForeignToplevel> get onToplevelUpdated => _updatedController.stream;

  /// Stream of closed toplevel handle IDs.
  Stream<int> get onToplevelClosed => _closedController.stream;

  /// Broadcast stream emitting the full list of toplevels whenever a window opens, changes state, or closes.
  Stream<List<ForeignToplevel>> get onToplevelsChanged =>
      _toplevelsChangedController.stream;

  /// Query the host for all currently active toplevels and populate the local cache.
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

  /// Whether the initial window list has been loaded.
  bool get isInitialized => _initialized;
}
