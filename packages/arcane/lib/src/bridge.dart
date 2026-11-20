import 'dart:async';
import 'package:flutter/services.dart';
import 'screencopy.dart';
import 'types.dart';

class ShellMessage {
  final String name;
  final String? payload;

  const ShellMessage({
    required this.name,
    this.payload,
  });

  String get message => name;

  factory ShellMessage.fromMap(Map<dynamic, dynamic> map) {
    return ShellMessage(
      name: (map['message'] ?? map['name']) as String,
      payload: map['payload'] as String?,
    );
  }
}

class ShellBridge {
  static final ShellBridge instance = ShellBridge._();

  final MethodChannel _channel = const MethodChannel(
    'arcane',
    StandardMethodCodec(),
  );

  final StreamController<List<WlOutput>> _outputsController =
      StreamController<List<WlOutput>>.broadcast();
  final StreamController<int> _closeRequestsController =
      StreamController<int>.broadcast();
  final StreamController<Map<String, dynamic>> _errorController =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<void> _sessionLockedController =
      StreamController<void>.broadcast();
  final StreamController<void> _sessionLockFinishedController =
      StreamController<void>.broadcast();
  final StreamController<List<String>> _clipboardController =
      StreamController<List<String>>.broadcast();
  final StreamController<Map<dynamic, dynamic>>
      _foreignToplevelUpdatedController =
      StreamController<Map<dynamic, dynamic>>.broadcast();
  final StreamController<int> _foreignToplevelClosedController =
      StreamController<int>.broadcast();
  final StreamController<ShellMessage> _messageController =
      StreamController<ShellMessage>.broadcast();

  List<WlOutput> _currentOutputs = [];

  List<WlOutput> get outputs => List.unmodifiable(_currentOutputs);
  Stream<List<WlOutput>> get onOutputsChanged => _outputsController.stream;
  Stream<int> get onWindowCloseRequested => _closeRequestsController.stream;
  Stream<Map<String, dynamic>> get onSurfaceError => _errorController.stream;
  Stream<void> get onSessionLocked => _sessionLockedController.stream;
  Stream<void> get onSessionLockFinished =>
      _sessionLockFinishedController.stream;
  Stream<List<String>> get onClipboardChanged => _clipboardController.stream;
  Stream<Map<dynamic, dynamic>> get onForeignToplevelUpdated =>
      _foreignToplevelUpdatedController.stream;
  Stream<int> get onForeignToplevelClosed =>
      _foreignToplevelClosedController.stream;
  Stream<ShellMessage> get onMessage => _messageController.stream;
  Stream<ShellMessage> onMessageNamed(String name) =>
      onMessage.where((m) => m.name == name);

  ShellBridge._() {
    _channel.setMethodCallHandler(_handleMethodCall);
    getOutputs().then((list) {
      if (list.isNotEmpty) {
        _outputsController.add(list);
      }
    });
  }

  Future<dynamic> _handleMethodCall(MethodCall call) async {
    switch (call.method) {
      case 'outputsChanged':
        final list = (call.arguments as List)
            .map((e) => WlOutput.fromMap(e as Map))
            .toList();
        _currentOutputs = list;
        _outputsController.add(list);
        break;
      case 'windowCloseRequested':
        final viewId = call.arguments as int;
        _closeRequestsController.add(viewId);
        break;
      case 'surfaceError':
        final map = Map<String, dynamic>.from(call.arguments as Map);
        _errorController.add(map);
        break;
      case 'sessionLocked':
        _sessionLockedController.add(null);
        break;
      case 'sessionLockFinished':
        _sessionLockFinishedController.add(null);
        break;
      case 'clipboardChanged':
        final list = (call.arguments as List).map((e) => e.toString()).toList();
        _clipboardController.add(list);
        break;
      case 'foreignToplevelUpdated':
        final map = call.arguments as Map<dynamic, dynamic>;
        _foreignToplevelUpdatedController.add(map);
        break;
      case 'foreignToplevelClosed':
        final map = call.arguments as Map<dynamic, dynamic>;
        final handleId = (map['handleId'] as num).toInt();
        _foreignToplevelClosedController.add(handleId);
        break;
      case 'customMessage':
      case 'message':
        final map = call.arguments as Map<dynamic, dynamic>;
        _messageController.add(ShellMessage.fromMap(map));
        break;
      default:
        break;
    }
  }

  Future<int> createLayerSurface(Map<String, dynamic> config) async {
    final result =
        await _channel.invokeMethod<int>('createLayerSurface', config);
    return result!;
  }

  Future<void> updateLayerSurface(
      int viewId, Map<String, dynamic> config) async {
    await _channel.invokeMethod('updateLayerSurface', {
      'viewId': viewId,
      'config': config,
    });
  }

  Future<int> createWindow(Map<String, dynamic> config) async {
    final result = await _channel.invokeMethod<int>('createWindow', config);
    return result!;
  }

  Future<void> updateWindow(int viewId, Map<String, dynamic> config) async {
    await _channel.invokeMethod('updateWindow', {
      'viewId': viewId,
      'config': config,
    });
  }

  Future<int> createPopup(Map<String, dynamic> config) async {
    final result = await _channel.invokeMethod<int>('createPopup', config);
    return result!;
  }

  Future<void> updatePopup(int viewId, Map<String, dynamic> config) async {
    await _channel.invokeMethod('updatePopup', {
      'viewId': viewId,
      'config': config,
    });
  }

  Future<void> destroySurface(int viewId) async {
    await _channel.invokeMethod('destroySurface', viewId);
  }

  Future<void> setInputRegions(int viewId, List<Rect>? rects) async {
    List<Map<String, double>>? serialized;
    if (rects != null) {
      serialized = rects
          .map((r) => {
                'x': r.left,
                'y': r.top,
                'width': r.width,
                'height': r.height,
              })
          .toList();
    }
    await _channel.invokeMethod('setInputRegions', {
      'viewId': viewId,
      'regions': serialized,
    });
  }

  Future<void> setBlurRegions(int viewId, List<Rect>? rects) async {
    List<Map<String, double>>? serialized;
    if (rects != null) {
      serialized = rects
          .map((r) => {
                'x': r.left,
                'y': r.top,
                'width': r.width,
                'height': r.height,
              })
          .toList();
    }
    await _channel.invokeMethod('setBlurRegions', {
      'viewId': viewId,
      'regions': serialized,
    });
  }

  Future<void> startWindowDrag(int viewId) async {
    await _channel.invokeMethod('startWindowDrag', viewId);
  }

  Future<void> setCursorShape(CursorShape shape) async {
    await _channel.invokeMethod('setCursorShape', {
      'shape': shape.shapeName,
    });
  }

  Future<String> requestActivationToken({int? viewId, String? appId}) async {
    final result =
        await _channel.invokeMethod<String>('requestActivationToken', {
      if (viewId != null) 'viewId': viewId,
      if (appId != null) 'appId': appId,
    });
    return result!;
  }

  Future<void> activateSurface(int viewId, String token) async {
    await _channel.invokeMethod('activateSurface', {
      'viewId': viewId,
      'token': token,
    });
  }

  Future<List<WlOutput>> getOutputs() async {
    final result = await _channel.invokeMethod<List>('getOutputs');
    if (result != null) {
      final list = result.map((e) => WlOutput.fromMap(e as Map)).toList();
      _currentOutputs = list;
      return list;
    }
    return _currentOutputs;
  }

  Future<void> acquireSessionLock() async {
    await _channel.invokeMethod('acquireSessionLock');
  }

  Future<int> createLockSurface(int outputId) async {
    final result = await _channel.invokeMethod<int>('createLockSurface', {
      'output': outputId,
    });
    return result!;
  }

  Future<void> unlockSession() async {
    await _channel.invokeMethod('unlockSession');
  }

  Future<ScreenSnapshot> captureOutput(
    int outputId, {
    bool overlayCursor = false,
    Rect? region,
  }) async {
    final result = await _channel.invokeMethod<Map>('captureOutput', {
      'output': outputId,
      'overlayCursor': overlayCursor,
      if (region != null)
        'region': {
          'x': region.left,
          'y': region.top,
          'width': region.width,
          'height': region.height,
        },
    });
    return ScreenSnapshot.fromMap(result!);
  }

  Future<String?> getGlobalClipboardText() async {
    return await _channel.invokeMethod<String>('getGlobalClipboardText');
  }

  Future<void> setGlobalClipboardText(String text) async {
    await _channel.invokeMethod('setGlobalClipboardText', {
      'text': text,
    });
  }

  Future<int> gammaGetSize(int outputId) async {
    final result = await _channel.invokeMethod<int>('gammaGetSize', {
      'outputId': outputId,
    });
    return result ?? 0;
  }

  Future<void> gammaSetRamps(int outputId, Uint8List ramps) async {
    await _channel.invokeMethod('gammaSetRamps', {
      'outputId': outputId,
      'ramps': ramps,
    });
  }

  Future<void> gammaReset(int outputId) async {
    await _channel.invokeMethod('gammaReset', {
      'outputId': outputId,
    });
  }

  Future<List<Map<dynamic, dynamic>>> foreignToplevelGetList() async {
    final result = await _channel.invokeMethod<List>('foreignToplevelGetList');
    if (result == null) return [];
    return result.cast<Map<dynamic, dynamic>>();
  }

  Future<void> foreignToplevelActivate(int handleId) async {
    await _channel.invokeMethod('foreignToplevelActivate', {
      'handleId': handleId,
    });
  }

  Future<void> foreignToplevelSetMaximized(int handleId, bool maximized) async {
    await _channel.invokeMethod('foreignToplevelSetMaximized', {
      'handleId': handleId,
      'maximized': maximized,
    });
  }

  Future<void> foreignToplevelSetMinimized(int handleId, bool minimized) async {
    await _channel.invokeMethod('foreignToplevelSetMinimized', {
      'handleId': handleId,
      'minimized': minimized,
    });
  }

  Future<void> foreignToplevelSetFullscreen(int handleId, bool fullscreen,
      {int? outputId}) async {
    await _channel.invokeMethod('foreignToplevelSetFullscreen', {
      'handleId': handleId,
      'fullscreen': fullscreen,
      if (outputId != null) 'outputId': outputId,
    });
  }

  Future<void> foreignToplevelClose(int handleId) async {
    await _channel.invokeMethod('foreignToplevelClose', {
      'handleId': handleId,
    });
  }

  Future<void> foreignToplevelSetRectangle(
      int handleId, int viewId, Rect rect) async {
    await _channel.invokeMethod('foreignToplevelSetRectangle', {
      'handleId': handleId,
      'viewId': viewId,
      'x': rect.left,
      'y': rect.top,
      'width': rect.width,
      'height': rect.height,
    });
  }

  Future<void> setScrollSpeedMultiplier(double multiplier) async {
    await _channel.invokeMethod('setScrollSpeedMultiplier', {
      'multiplier': multiplier,
    });
  }
}
