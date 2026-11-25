import 'dart:async';

import 'bridge.dart';
import 'image_capture.dart';

class ExtForeignToplevel {
  final int handleId;
  final String? title;
  final String? appId;
  final String? identifier;

  const ExtForeignToplevel({
    required this.handleId,
    this.title,
    this.appId,
    this.identifier,
  });

  factory ExtForeignToplevel.fromMap(Map<dynamic, dynamic> map) {
    return ExtForeignToplevel(
      handleId: (map['handleId'] as num?)?.toInt() ?? 0,
      title: map['title'] as String?,
      appId: map['appId'] as String?,
      identifier: map['identifier'] as String?,
    );
  }

  Future<void> destroy() {
    return ShellBridge.instance.extForeignToplevelDestroyHandle(handleId);
  }

  Future<ImageCaptureSource?> createImageCaptureSource() {
    return ImageCaptureManager.instance.createToplevelSource(handleId);
  }

  Future<ImageCaptureFrameReady?> capture({
    bool paintCursors = false,
    int? options,
    int? maxWidth,
    int? maxHeight,
    Duration timeout = const Duration(seconds: 10),
  }) {
    return ImageCaptureManager.instance.captureToplevel(
      handleId,
      paintCursors: paintCursors,
      options: options,
      maxWidth: maxWidth,
      maxHeight: maxHeight,
      timeout: timeout,
    );
  }

  @override
  String toString() {
    return 'ExtForeignToplevel(id: $handleId, title: "$title", appId: "$appId", identifier: "$identifier")';
  }
}

class ExtForeignToplevelList {
  static final ExtForeignToplevelList instance = ExtForeignToplevelList._();

  final List<StreamSubscription<dynamic>> _subscriptions = [];

  void _track(StreamSubscription<dynamic> subscription) {
    _subscriptions.add(subscription);
  }

  final Map<int, ExtForeignToplevel> _cache = {};
  final StreamController<int> _addedController =
      StreamController<int>.broadcast();
  final StreamController<ExtForeignToplevel> _doneController =
      StreamController<ExtForeignToplevel>.broadcast();
  final StreamController<ExtForeignToplevel> _updatedController =
      StreamController<ExtForeignToplevel>.broadcast();
  final StreamController<int> _closedController =
      StreamController<int>.broadcast();
  final StreamController<Map<String, dynamic>> _titleController =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<Map<String, dynamic>> _appIdController =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<Map<String, dynamic>> _identifierController =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<void> _finishedController =
      StreamController<void>.broadcast();
  final StreamController<List<ExtForeignToplevel>> _changedController =
      StreamController<List<ExtForeignToplevel>>.broadcast();

  bool _supported = false;
  bool _finished = false;
  bool _initialized = false;

  ExtForeignToplevelList._() {
    _track(ShellBridge.instance
        .onEventNamed('extForeignToplevel.toplevel')
        .listen((event) {
      final id = (event.data?['handleId'] as num?)?.toInt() ?? 0;
      _cache.putIfAbsent(id, () => ExtForeignToplevel(handleId: id));
      _addedController.add(id);
    }));

    _track(ShellBridge.instance
        .onEventNamed('extForeignToplevel.title')
        .listen((event) {
      final data = event.data ?? const <String, dynamic>{};
      final id = (data['handleId'] as num?)?.toInt() ?? 0;
      final current = _cache[id];
      if (current != null) {
        _cache[id] = ExtForeignToplevel(
          handleId: id,
          title: data['title'] as String?,
          appId: current.appId,
          identifier: current.identifier,
        );
      }
      _titleController.add(Map<String, dynamic>.from(data));
    }));

    _track(ShellBridge.instance
        .onEventNamed('extForeignToplevel.appId')
        .listen((event) {
      final data = event.data ?? const <String, dynamic>{};
      final id = (data['handleId'] as num?)?.toInt() ?? 0;
      final current = _cache[id];
      if (current != null) {
        _cache[id] = ExtForeignToplevel(
          handleId: id,
          title: current.title,
          appId: data['appId'] as String?,
          identifier: current.identifier,
        );
      }
      _appIdController.add(Map<String, dynamic>.from(data));
    }));

    _track(ShellBridge.instance
        .onEventNamed('extForeignToplevel.identifier')
        .listen((event) {
      final data = event.data ?? const <String, dynamic>{};
      final id = (data['handleId'] as num?)?.toInt() ?? 0;
      final current = _cache[id];
      if (current != null) {
        _cache[id] = ExtForeignToplevel(
          handleId: id,
          title: current.title,
          appId: current.appId,
          identifier: data['identifier'] as String?,
        );
      }
      _identifierController.add(Map<String, dynamic>.from(data));
    }));

    _track(ShellBridge.instance
        .onEventNamed('extForeignToplevel.done')
        .listen((event) {
      final toplevel = ExtForeignToplevel.fromMap(event.data ?? const {});
      _cache[toplevel.handleId] = toplevel;
      _doneController.add(toplevel);
      _updatedController.add(toplevel);
      _changedController.add(toplevels);
    }));

    _track(ShellBridge.instance
        .onEventNamed('extForeignToplevel.closed')
        .listen((event) {
      final id = (event.data?['handleId'] as num?)?.toInt() ?? 0;
      _cache.remove(id);
      _closedController.add(id);
      _changedController.add(toplevels);
    }));

    _track(ShellBridge.instance
        .onEventNamed('extForeignToplevel.finished')
        .listen((_) {
      _finished = true;
      _finishedController.add(null);
    }));
    unawaited(refresh());
  }

  bool get supported => _supported;
  bool get finished => _finished;
  bool get isInitialized => _initialized;
  List<ExtForeignToplevel> get toplevels => List.unmodifiable(_cache.values);

  Stream<int> get onToplevelAdded => _addedController.stream;
  Stream<ExtForeignToplevel> get onToplevelDone => _doneController.stream;
  Stream<ExtForeignToplevel> get onToplevelUpdated => _updatedController.stream;
  Stream<int> get onToplevelClosed => _closedController.stream;
  Stream<Map<String, dynamic>> get onTitle => _titleController.stream;
  Stream<Map<String, dynamic>> get onAppId => _appIdController.stream;
  Stream<Map<String, dynamic>> get onIdentifier => _identifierController.stream;
  Stream<List<ExtForeignToplevel>> get onToplevelsChanged =>
      _changedController.stream;
  Stream<void> get onFinished => _finishedController.stream;

  Future<List<ExtForeignToplevel>> refresh() async {
    final info = await ShellBridge.instance.extForeignToplevelGetList();
    _supported = info['supported'] as bool? ?? false;
    _finished = info['finished'] as bool? ?? false;
    final raw = info['toplevels'] as List? ?? const [];
    _cache
      ..clear()
      ..addEntries(raw
          .whereType<Map>()
          .map(ExtForeignToplevel.fromMap)
          .map((toplevel) => MapEntry(toplevel.handleId, toplevel)));
    _initialized = true;
    _changedController.add(toplevels);
    return toplevels;
  }

  Future<void> stop() async {
    await ShellBridge.instance.extForeignToplevelStop();
  }

  Future<void> destroyList() async {
    await ShellBridge.instance.extForeignToplevelDestroyList();
    _cache.clear();
    _finished = false;
    _changedController.add(toplevels);
  }

  Future<void> dispose() async {
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    await _addedController.close();
    await _doneController.close();
    await _updatedController.close();
    await _closedController.close();
    await _titleController.close();
    await _appIdController.close();
    await _identifierController.close();
    await _finishedController.close();
    await _changedController.close();
  }
}
