import 'dart:async';
import 'package:flutter/services.dart';
import 'screencopy.dart';
import 'types.dart';

class ShellBridge {
  static final ShellBridge instance = ShellBridge._();

  final MethodChannel _channel = const MethodChannel(
    'shellhost',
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

  List<WlOutput> _currentOutputs = [];

  List<WlOutput> get outputs => List.unmodifiable(_currentOutputs);
  Stream<List<WlOutput>> get onOutputsChanged => _outputsController.stream;
  Stream<int> get onWindowCloseRequested => _closeRequestsController.stream;
  Stream<Map<String, dynamic>> get onSurfaceError => _errorController.stream;
  Stream<void> get onSessionLocked => _sessionLockedController.stream;
  Stream<void> get onSessionLockFinished => _sessionLockFinishedController.stream;

  ShellBridge._() {
    _channel.setMethodCallHandler(_handleMethodCall);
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
      default:
        break;
    }
  }

  Future<int> createLayerSurface(Map<String, dynamic> config) async {
    final result = await _channel.invokeMethod<int>('createLayerSurface', config);
    return result!;
  }

  Future<void> updateLayerSurface(int viewId, Map<String, dynamic> config) async {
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

  Future<void> startWindowDrag(int viewId) async {
    await _channel.invokeMethod('startWindowDrag', viewId);
  }

  Future<void> setCursorShape(CursorShape shape) async {
    await _channel.invokeMethod('setCursorShape', {
      'shape': shape.shapeName,
    });
  }

  Future<String> requestActivationToken({int? viewId, String? appId}) async {
    final result = await _channel.invokeMethod<String>('requestActivationToken', {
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
}
