import 'dart:async';
import 'dart:ui';
import 'bridge.dart';

class ForeignToplevelStateEvent {
  final int handleId;
  final List<int> state;

  const ForeignToplevelStateEvent({
    required this.handleId,
    required this.state,
  });
}

class ForeignToplevelOutputEvent {
  final int handleId;
  final int outputId;

  const ForeignToplevelOutputEvent({
    required this.handleId,
    required this.outputId,
  });
}

class ForeignToplevelParentEvent {
  final int handleId;
  final int? parentHandleId;

  const ForeignToplevelParentEvent({
    required this.handleId,
    required this.parentHandleId,
  });
}

class ForeignToplevel {
  final int handleId;
  final String title;
  final String appId;
  final List<int> outputIds;
  final List<int> state;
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
    required this.state,
    required this.maximized,
    required this.minimized,
    required this.activated,
    required this.fullscreen,
    this.parentHandleId,
  });

  factory ForeignToplevel.fromMap(Map<dynamic, dynamic> map) {
    final rawOutputs = map['outputIds'] as List? ?? [];
    final rawState = map['state'] as List? ?? [];
    return ForeignToplevel(
      handleId: (map['handleId'] as num?)?.toInt() ?? 0,
      title: map['title'] as String? ?? '',
      appId: map['appId'] as String? ?? '',
      outputIds: rawOutputs.whereType<num>().map((e) => e.toInt()).toList(),
      state: rawState.whereType<num>().map((e) => e.toInt()).toList(),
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

  Future<void> close() {
    return ShellBridge.instance.foreignToplevelClose(handleId);
  }

  Future<void> setMaximized(bool maximized) {
    return ShellBridge.instance
        .foreignToplevelSetMaximized(handleId, maximized);
  }

  Future<void> unsetMaximized() {
    return ShellBridge.instance.foreignToplevelUnsetMaximized(handleId);
  }

  Future<void> setMinimized(bool minimized) {
    return ShellBridge.instance
        .foreignToplevelSetMinimized(handleId, minimized);
  }

  Future<void> unsetMinimized() {
    return ShellBridge.instance.foreignToplevelUnsetMinimized(handleId);
  }

  Future<void> setFullscreen(bool fullscreen, {int? outputId}) {
    return ShellBridge.instance.foreignToplevelSetFullscreen(
      handleId,
      fullscreen,
      outputId: outputId,
    );
  }

  Future<void> unsetFullscreen() {
    return ShellBridge.instance.foreignToplevelUnsetFullscreen(handleId);
  }

  Future<void> setRectangle({required int viewId, required Rect rect}) {
    return ShellBridge.instance
        .foreignToplevelSetRectangle(handleId, viewId, rect);
  }

  Future<void> destroy() {
    return ShellBridge.instance.foreignToplevelDestroy(handleId);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ForeignToplevel &&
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

  final List<StreamSubscription<dynamic>> _subscriptions = [];

  void _track(StreamSubscription<dynamic> subscription) {
    _subscriptions.add(subscription);
  }

  final Map<int, ForeignToplevel> _cachedToplevels = {};
  final StreamController<ForeignToplevel> _updatedController =
      StreamController<ForeignToplevel>.broadcast();
  final StreamController<int> _closedController =
      StreamController<int>.broadcast();
  final StreamController<List<ForeignToplevel>> _toplevelsChangedController =
      StreamController<List<ForeignToplevel>>.broadcast();
  final StreamController<int> _addedController =
      StreamController<int>.broadcast();
  final StreamController<Map<String, dynamic>> _titleController =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<Map<String, dynamic>> _appIdController =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<ForeignToplevelOutputEvent> _outputEnterController =
      StreamController<ForeignToplevelOutputEvent>.broadcast();
  final StreamController<ForeignToplevelOutputEvent> _outputLeaveController =
      StreamController<ForeignToplevelOutputEvent>.broadcast();
  final StreamController<ForeignToplevelStateEvent> _stateController =
      StreamController<ForeignToplevelStateEvent>.broadcast();
  final StreamController<ForeignToplevelParentEvent> _parentController =
      StreamController<ForeignToplevelParentEvent>.broadcast();
  final StreamController<ForeignToplevel> _doneController =
      StreamController<ForeignToplevel>.broadcast();
  final StreamController<void> _finishedController =
      StreamController<void>.broadcast();

  bool _initialized = false;

  ForeignToplevelManager._() {
    _track(ShellBridge.instance
        .onEventNamed('foreignToplevel.added')
        .listen((event) {
      final handleId = (event.data?['handleId'] as num?)?.toInt() ?? 0;
      _addedController.add(handleId);
    }));

    _track(ShellBridge.instance
        .onEventNamed('foreignToplevel.title')
        .listen((event) {
      final data = event.data ?? const <String, dynamic>{};
      final handleId = (data['handleId'] as num?)?.toInt() ?? 0;
      final title = data['title'] as String? ?? '';
      final current = _cachedToplevels[handleId];
      if (current != null) {
        _cache(ForeignToplevel(
          handleId: current.handleId,
          title: title,
          appId: current.appId,
          outputIds: current.outputIds,
          state: current.state,
          maximized: current.maximized,
          minimized: current.minimized,
          activated: current.activated,
          fullscreen: current.fullscreen,
          parentHandleId: current.parentHandleId,
        ));
      }
      _titleController.add(data);
    }));

    _track(ShellBridge.instance
        .onEventNamed('foreignToplevel.appId')
        .listen((event) {
      final data = event.data ?? const <String, dynamic>{};
      final handleId = (data['handleId'] as num?)?.toInt() ?? 0;
      final appId = data['appId'] as String? ?? '';
      final current = _cachedToplevels[handleId];
      if (current != null) {
        _cache(ForeignToplevel(
          handleId: current.handleId,
          title: current.title,
          appId: appId,
          outputIds: current.outputIds,
          state: current.state,
          maximized: current.maximized,
          minimized: current.minimized,
          activated: current.activated,
          fullscreen: current.fullscreen,
          parentHandleId: current.parentHandleId,
        ));
      }
      _appIdController.add(data);
    }));

    _track(ShellBridge.instance
        .onEventNamed('foreignToplevel.outputEnter')
        .listen((event) {
      final data = event.data ?? const <String, dynamic>{};
      final handleId = (data['handleId'] as num?)?.toInt() ?? 0;
      final outputId = (data['outputId'] as num?)?.toInt() ?? 0;
      final current = _cachedToplevels[handleId];
      if (current != null && !current.outputIds.contains(outputId)) {
        _cache(ForeignToplevel(
          handleId: current.handleId,
          title: current.title,
          appId: current.appId,
          outputIds: [...current.outputIds, outputId],
          state: current.state,
          maximized: current.maximized,
          minimized: current.minimized,
          activated: current.activated,
          fullscreen: current.fullscreen,
          parentHandleId: current.parentHandleId,
        ));
      }
      _outputEnterController.add(
          ForeignToplevelOutputEvent(handleId: handleId, outputId: outputId));
    }));

    _track(ShellBridge.instance
        .onEventNamed('foreignToplevel.outputLeave')
        .listen((event) {
      final data = event.data ?? const <String, dynamic>{};
      final handleId = (data['handleId'] as num?)?.toInt() ?? 0;
      final outputId = (data['outputId'] as num?)?.toInt() ?? 0;
      final current = _cachedToplevels[handleId];
      if (current != null) {
        _cache(ForeignToplevel(
          handleId: current.handleId,
          title: current.title,
          appId: current.appId,
          outputIds: current.outputIds.where((id) => id != outputId).toList(),
          state: current.state,
          maximized: current.maximized,
          minimized: current.minimized,
          activated: current.activated,
          fullscreen: current.fullscreen,
          parentHandleId: current.parentHandleId,
        ));
      }
      _outputLeaveController.add(
          ForeignToplevelOutputEvent(handleId: handleId, outputId: outputId));
    }));

    _track(ShellBridge.instance
        .onEventNamed('foreignToplevel.state')
        .listen((event) {
      final data = event.data ?? const <String, dynamic>{};
      final handleId = (data['handleId'] as num?)?.toInt() ?? 0;
      final state = (data['state'] as List?)
              ?.whereType<num>()
              .map((e) => e.toInt())
              .toList(growable: false) ??
          const <int>[];
      final current = _cachedToplevels[handleId];
      if (current != null) {
        _cache(ForeignToplevel(
          handleId: current.handleId,
          title: current.title,
          appId: current.appId,
          outputIds: current.outputIds,
          state: state,
          maximized: state.contains(0),
          minimized: state.contains(1),
          activated: state.contains(2),
          fullscreen: state.contains(3),
          parentHandleId: current.parentHandleId,
        ));
      }
      _stateController
          .add(ForeignToplevelStateEvent(handleId: handleId, state: state));
    }));

    _track(ShellBridge.instance
        .onEventNamed('foreignToplevel.parent')
        .listen((event) {
      final data = event.data ?? const <String, dynamic>{};
      final handleId = (data['handleId'] as num?)?.toInt() ?? 0;
      final parentHandleId = (data['parentHandleId'] as num?)?.toInt();
      final current = _cachedToplevels[handleId];
      if (current != null) {
        _cache(ForeignToplevel(
          handleId: current.handleId,
          title: current.title,
          appId: current.appId,
          outputIds: current.outputIds,
          state: current.state,
          maximized: current.maximized,
          minimized: current.minimized,
          activated: current.activated,
          fullscreen: current.fullscreen,
          parentHandleId: parentHandleId,
        ));
      }
      _parentController.add(ForeignToplevelParentEvent(
        handleId: handleId,
        parentHandleId: parentHandleId,
      ));
    }));

    _track(ShellBridge.instance
        .onEventNamed('foreignToplevel.done')
        .listen((event) {
      final data = event.data ?? const <String, dynamic>{};
      final toplevel = ForeignToplevel.fromMap(data);
      _cache(toplevel);
      _doneController.add(toplevel);
    }));

    _track(ShellBridge.instance
        .onEventNamed('foreignToplevel.closed')
        .listen((event) {
      final handleId = (event.data?['handleId'] as num?)?.toInt() ?? 0;
      _cachedToplevels.remove(handleId);
      _closedController.add(handleId);
      _toplevelsChangedController.add(toplevels);
    }));

    _track(ShellBridge.instance
        .onEventNamed('foreignToplevel.finished')
        .listen((_) {
      _cachedToplevels.clear();
      _finishedController.add(null);
      _toplevelsChangedController.add(toplevels);
    }));
  }

  void _cache(ForeignToplevel toplevel) {
    _cachedToplevels[toplevel.handleId] = toplevel;
    _updatedController.add(toplevel);
    _toplevelsChangedController.add(toplevels);
  }

  List<ForeignToplevel> get toplevels =>
      List.unmodifiable(_cachedToplevels.values);

  Stream<int> get onToplevelAdded => _addedController.stream;
  Stream<ForeignToplevel> get onToplevelUpdated => _updatedController.stream;
  Stream<int> get onToplevelClosed => _closedController.stream;
  Stream<List<ForeignToplevel>> get onToplevelsChanged =>
      _toplevelsChangedController.stream;
  Stream<Map<String, dynamic>> get onTitle => _titleController.stream;
  Stream<Map<String, dynamic>> get onAppId => _appIdController.stream;
  Stream<ForeignToplevelOutputEvent> get onOutputEnter =>
      _outputEnterController.stream;
  Stream<ForeignToplevelOutputEvent> get onOutputLeave =>
      _outputLeaveController.stream;
  Stream<ForeignToplevelStateEvent> get onState => _stateController.stream;
  Stream<ForeignToplevelParentEvent> get onParent => _parentController.stream;
  Stream<ForeignToplevel> get onDone => _doneController.stream;
  Stream<void> get onFinished => _finishedController.stream;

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

  Future<void> stop() async {
    await ShellBridge.instance.foreignToplevelStop();
  }

  bool get isInitialized => _initialized;

  Future<void> dispose() async {
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    await _updatedController.close();
    await _closedController.close();
    await _toplevelsChangedController.close();
    await _addedController.close();
    await _titleController.close();
    await _appIdController.close();
    await _outputEnterController.close();
    await _outputLeaveController.close();
    await _stateController.close();
    await _parentController.close();
    await _doneController.close();
    await _finishedController.close();
  }
}
