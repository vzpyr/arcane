import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'screencopy.dart';
import 'types.dart';

class ArcaneBridgeException implements Exception {
  const ArcaneBridgeException(
    this.message, {
    this.method,
    this.code,
    this.cause,
  });

  final String message;
  final String? method;
  final String? code;
  final Object? cause;

  @override
  String toString() {
    final call = method == null ? '' : ' ($method)';
    final error = code == null ? '' : ' [$code]';
    final detail = cause == null ? '' : ' $cause';
    return 'ArcaneBridgeException$call$error: $message$detail';
  }
}

class ArcaneUnsupportedProtocolException extends ArcaneBridgeException {
  const ArcaneUnsupportedProtocolException(
    String message, {
    String? method,
    Object? cause,
  }) : super(
          message,
          method: method,
          code: 'UNSUPPORTED',
          cause: cause,
        );
}

class ShellMessage {
  final String name;
  final String? payload;
  final Map<String, dynamic>? data;

  const ShellMessage({
    required this.name,
    this.payload,
    this.data,
  });

  String get message => name;

  factory ShellMessage.fromMap(Map<dynamic, dynamic> map) {
    final rawData = map['data'];
    return ShellMessage(
      name: (map['message'] ?? map['name'])?.toString() ?? '',
      payload: map['payload'] as String?,
      data: rawData is Map
          ? Map<String, dynamic>.from(rawData)
          : Map<String, dynamic>.from(map),
    );
  }
}

class SurfaceScaleChange {
  final int viewId;
  final double scale;

  const SurfaceScaleChange({required this.viewId, required this.scale});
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
  final StreamController<ShellMessage> _eventController =
      StreamController<ShellMessage>.broadcast();
  final StreamController<WlOutput> _outputAddedController =
      StreamController<WlOutput>.broadcast();
  final StreamController<WlOutput> _outputUpdatedController =
      StreamController<WlOutput>.broadcast();
  final StreamController<int> _outputRemovedController =
      StreamController<int>.broadcast();
  final StreamController<SurfaceScaleChange> _surfaceScaleController =
      StreamController<SurfaceScaleChange>.broadcast();
  final StreamController<void> _shutdownController =
      StreamController<void>.broadcast();
  Completer<void>? _shutdownAck;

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
  Stream<ShellMessage> get onEvent => _eventController.stream;
  Stream<ShellMessage> onEventNamed(String name) =>
      onEvent.where((m) => m.name == name);
  Stream<WlOutput> get onOutputAdded => _outputAddedController.stream;
  Stream<WlOutput> get onOutputUpdated => _outputUpdatedController.stream;
  Stream<int> get onOutputRemoved => _outputRemovedController.stream;
  Stream<SurfaceScaleChange> get onSurfaceScaleChanged =>
      _surfaceScaleController.stream;
  Stream<void> get onShutdown => _shutdownController.stream;

  ShellBridge._() {
    _channel.setMethodCallHandler(_handleMethodCall);
    getOutputs().then((list) {
      if (list.isNotEmpty) {
        _outputsController.add(list);
      }
    }).catchError((Object _) {});
  }

  Future<dynamic> _handleMethodCall(MethodCall call) async {
    switch (call.method) {
      case 'outputsChanged':
        final list = _asList(call.arguments)
            .whereType<Map>()
            .map(WlOutput.fromMap)
            .toList();
        _currentOutputs = list;
        _outputsController.add(list);
        break;
      case 'outputAdded':
        final map = _asMap(call.arguments);
        if (map.isNotEmpty) {
          _outputAddedController.add(WlOutput.fromMap(map));
        }
        break;
      case 'outputUpdated':
        final map = _asMap(call.arguments);
        if (map.isNotEmpty) {
          _outputUpdatedController.add(WlOutput.fromMap(map));
        }
        break;
      case 'outputRemoved':
        final id = _asInt(_asMap(call.arguments)['id']);
        if (id != null) _outputRemovedController.add(id);
        break;
      case 'surfaceScaleChanged':
        final map = _asMap(call.arguments);
        final viewId = _asInt(map['viewId']);
        final scale = _asDouble(map['scale']);
        if (viewId != null && scale != null) {
          _surfaceScaleController.add(
            SurfaceScaleChange(viewId: viewId, scale: scale),
          );
        }
        break;
      case 'windowCloseRequested':
        final viewId = _asInt(call.arguments);
        if (viewId != null) _closeRequestsController.add(viewId);
        break;
      case 'surfaceError':
        _errorController.add(_asStringMap(call.arguments));
        break;
      case 'sessionLocked':
        _sessionLockedController.add(null);
        break;
      case 'sessionLockFinished':
        _sessionLockFinishedController.add(null);
        break;
      case 'clipboardChanged':
        _clipboardController.add(
          _asList(call.arguments).map((value) => '$value').toList(),
        );
        break;
      case 'foreignToplevelUpdated':
        _foreignToplevelUpdatedController.add(_asMap(call.arguments));
        break;
      case 'foreignToplevelClosed':
        final handleId = _asInt(_asMap(call.arguments)['handleId']);
        if (handleId != null) _foreignToplevelClosedController.add(handleId);
        break;
      case 'shutdown':
        _shutdownController.add(null);
        final ack = _shutdownAck;
        _shutdownAck = null;
        if (ack != null && !ack.isCompleted) ack.complete();
        break;
      case 'customMessage':
      case 'message':
        _messageController.add(ShellMessage.fromMap(_asMap(call.arguments)));
        break;
      default:
        final arguments = call.arguments;
        if (arguments is Map) {
          _eventController.add(ShellMessage(
            name: call.method,
            data: _asStringMap(arguments),
          ));
        } else {
          _eventController.add(ShellMessage(
            name: call.method,
            payload: arguments?.toString(),
          ));
        }
        break;
    }
  }

  Future<void> acknowledgeShutdown() async {
    try {
      await _channel.invokeMethod<void>('shutdownAcknowledged');
    } catch (_) {}
  }

  Future<T?> _invoke<T>(String method, [dynamic arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on ArcaneBridgeException {
      rethrow;
    } on MissingPluginException catch (error) {
      throw ArcaneBridgeException(
        'The Arcane host is not attached',
        method: method,
        cause: error,
      );
    } on PlatformException catch (error) {
      if (error.code == 'UNSUPPORTED') {
        throw ArcaneUnsupportedProtocolException(
          error.message ?? 'The compositor does not support this protocol',
          method: method,
          cause: error,
        );
      }
      throw ArcaneBridgeException(
        error.message ?? 'Bridge call failed',
        method: method,
        code: error.code,
        cause: error,
      );
    }
  }

  T _require<T>(T? value, String method) {
    if (value == null) {
      throw ArcaneBridgeException(
        'The host returned no result',
        method: method,
      );
    }
    return value;
  }

  Map<dynamic, dynamic> _asMap(Object? value) =>
      value is Map ? value : const <dynamic, dynamic>{};

  Map<String, dynamic> _asStringMap(Object? value) =>
      value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

  List<dynamic> _asList(Object? value) =>
      value is List ? value : const <dynamic>[];

  int? _asInt(Object? value) => value is num ? value.toInt() : null;

  double? _asDouble(Object? value) => value is num ? value.toDouble() : null;

  Future<int> createLayerSurface(Map<String, dynamic> config) async {
    final result = await _invoke<int>('createLayerSurface', config);
    return _require(result, 'createLayerSurface');
  }

  Future<void> updateLayerSurface(
      int viewId, Map<String, dynamic> config) async {
    await _invoke('updateLayerSurface', {
      'viewId': viewId,
      'config': config,
    });
  }

  Future<int> createWindow(Map<String, dynamic> config) async {
    final result = await _invoke<int>('createWindow', config);
    return _require(result, 'createWindow');
  }

  Future<void> updateWindow(int viewId, Map<String, dynamic> config) async {
    await _invoke('updateWindow', {
      'viewId': viewId,
      'config': config,
    });
  }

  Future<void> windowSetParent(int viewId, {int? parentViewId}) async {
    await _invoke('windowSetParent', {
      'viewId': viewId,
      if (parentViewId != null) 'parentViewId': parentViewId,
    });
  }

  Future<void> windowShowWindowMenu(int viewId, int x, int y,
      {int? serial}) async {
    await _invoke('windowShowWindowMenu', {
      'viewId': viewId,
      if (serial != null) 'serial': serial,
      'x': x,
      'y': y,
    });
  }

  Future<void> windowMove(int viewId, {int? serial}) async {
    await _invoke('windowMove', {
      'viewId': viewId,
      if (serial != null) 'serial': serial,
    });
  }

  Future<void> windowResize(int viewId, int edge, {int? serial}) async {
    await _invoke('windowResize', {
      'viewId': viewId,
      if (serial != null) 'serial': serial,
      'edge': edge,
    });
  }

  Future<void> windowSetMaximized(int viewId) async {
    await _invoke('windowSetMaximized', {'viewId': viewId});
  }

  Future<void> windowUnsetMaximized(int viewId) async {
    await _invoke('windowUnsetMaximized', {'viewId': viewId});
  }

  Future<void> windowSetMinimized(int viewId) async {
    await _invoke('windowSetMinimized', {'viewId': viewId});
  }

  Future<void> windowSetFullscreen(int viewId, {int? outputId}) async {
    await _invoke('windowSetFullscreen', {
      'viewId': viewId,
      if (outputId != null) 'outputId': outputId,
    });
  }

  Future<void> windowUnsetFullscreen(int viewId) async {
    await _invoke('windowUnsetFullscreen', {'viewId': viewId});
  }

  Future<void> windowSetGeometry(int viewId, Rect rect) async {
    await _invoke('windowSetGeometry', {
      'viewId': viewId,
      'x': rect.left,
      'y': rect.top,
      'width': rect.width,
      'height': rect.height,
    });
  }

  Future<void> windowRequestDecorationMode(int viewId, String? mode) async {
    await _invoke('windowRequestDecorationMode', {
      'viewId': viewId,
      if (mode != null) 'mode': mode,
    });
  }

  Future<void> layerSetLayer(int viewId, int layer) async {
    await _invoke('layerSetLayer', {
      'viewId': viewId,
      'layer': layer,
    });
  }

  Future<void> layerSetExclusiveZone(int viewId, int exclusiveZone) async {
    await _invoke('layerSetExclusiveZone', {
      'viewId': viewId,
      'exclusiveZone': exclusiveZone,
    });
  }

  Future<void> layerSetAnchor(int viewId, WlEdges anchor) async {
    await _invoke('layerSetAnchor', {
      'viewId': viewId,
      'anchor': anchor.toMap(),
    });
  }

  Future<void> layerSetMargin(int viewId, EdgeInsets margin) async {
    await _invoke('layerSetMargin', {
      'viewId': viewId,
      'top': margin.top,
      'right': margin.right,
      'bottom': margin.bottom,
      'left': margin.left,
    });
  }

  Future<void> layerSetKeyboardInteractivity(
      int viewId, WlKeyboardInteractivity interactivity) async {
    await _invoke('layerSetKeyboardInteractivity', {
      'viewId': viewId,
      'keyboardInteractivity': interactivity.index,
    });
  }

  Future<void> layerSetSize(int viewId, Size size) async {
    await _invoke('layerSetSize', {
      'viewId': viewId,
      'width': size.width,
      'height': size.height,
    });
  }

  Future<int> createPopup(Map<String, dynamic> config) async {
    final result = await _invoke<int>('createPopup', config);
    return _require(result, 'createPopup');
  }

  Future<void> updatePopup(int viewId, Map<String, dynamic> config) async {
    await _invoke('updatePopup', {
      'viewId': viewId,
      'config': config,
    });
  }

  Future<void> popupGrab(int viewId, int serial) async {
    await _invoke('popupGrab', {
      'viewId': viewId,
      'serial': serial,
    });
  }

  Future<void> popupReposition(
    int viewId, {
    required int token,
    required Size size,
    required Rect anchorRect,
    int anchor = 6,
    int gravity = 2,
    Offset offset = Offset.zero,
    int constraintAdjustment = 0,
    bool reactive = false,
    Size? parentSize,
    int? parentConfigure,
  }) async {
    await _invoke('popupReposition', {
      'viewId': viewId,
      'token': token,
      'width': size.width,
      'height': size.height,
      'anchorX': anchorRect.left,
      'anchorY': anchorRect.top,
      'anchorWidth': anchorRect.width,
      'anchorHeight': anchorRect.height,
      'anchor': anchor,
      'gravity': gravity,
      'offsetX': offset.dx,
      'offsetY': offset.dy,
      'constraintAdjustment': constraintAdjustment,
      'reactive': reactive,
      if (parentSize != null) 'parentWidth': parentSize.width,
      if (parentSize != null) 'parentHeight': parentSize.height,
      if (parentConfigure != null) 'parentConfigure': parentConfigure,
    });
  }

  Future<void> destroySurface(int viewId) async {
    await _invoke('destroySurface', viewId);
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
    await _invoke('setInputRegions', {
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
    await _invoke('setBlurRegions', {
      'viewId': viewId,
      'regions': serialized,
    });
  }

  Future<int> backgroundEffectGet(int viewId) async {
    final result = await _invoke<int>('backgroundEffectGet', {
      'viewId': viewId,
    });
    return result ?? 0;
  }

  Future<void> backgroundEffectSetBlurRegion(
      int effectId, List<Rect>? rects) async {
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
    await _invoke('backgroundEffectSetBlurRegion', {
      'effectId': effectId,
      'regions': serialized,
    });
  }

  Future<void> backgroundEffectDestroy(int effectId) async {
    await _invoke('backgroundEffectDestroy', {
      'effectId': effectId,
    });
  }

  Future<void> startWindowDrag(int viewId) async {
    await _invoke('startWindowDrag', viewId);
  }

  Future<void> setCursorShape(CursorShape shape) async {
    await _invoke('setCursorShape', {
      'shape': shape.shapeName,
    });
  }

  Future<int> cursorShapeGetPointerDevice() async {
    final result = await _invoke<int>('cursorShapeGetPointerDevice');
    return result ?? 0;
  }

  Future<void> cursorShapeDeviceSetShape(int deviceId, CursorShape shape,
      {int? serial}) async {
    await _invoke('cursorShapeDeviceSetShape', {
      'deviceId': deviceId,
      'shape': shape.shapeName,
      if (serial != null) 'serial': serial,
    });
  }

  Future<void> cursorShapeDeviceDestroy(int deviceId) async {
    await _invoke('cursorShapeDeviceDestroy', {
      'deviceId': deviceId,
    });
  }

  Future<String> requestActivationToken({int? viewId, String? appId}) async {
    final result = await _invoke<String>('requestActivationToken', {
      if (viewId != null) 'viewId': viewId,
      if (appId != null) 'appId': appId,
    });
    return _require(result, 'requestActivationToken');
  }

  Future<void> activateSurface(int viewId, String token) async {
    await _invoke('activateSurface', {
      'viewId': viewId,
      'token': token,
    });
  }

  Future<int> createActivationToken() async {
    final result = await _invoke<int>('createActivationToken');
    return result ?? 0;
  }

  Future<void> activationTokenSetSerial(int tokenId, int serial) async {
    await _invoke('activationTokenSetSerial', {
      'tokenId': tokenId,
      'serial': serial,
    });
  }

  Future<void> activationTokenSetAppId(int tokenId, String appId) async {
    await _invoke('activationTokenSetAppId', {
      'tokenId': tokenId,
      'appId': appId,
    });
  }

  Future<void> activationTokenSetSurface(int tokenId, int viewId) async {
    await _invoke('activationTokenSetSurface', {
      'tokenId': tokenId,
      'viewId': viewId,
    });
  }

  Future<void> activationTokenCommit(int tokenId) async {
    await _invoke('activationTokenCommit', {
      'tokenId': tokenId,
    });
  }

  Future<void> activationTokenDestroy(int tokenId) async {
    await _invoke('activationTokenDestroy', {
      'tokenId': tokenId,
    });
  }

  Future<List<WlOutput>> getOutputs() async {
    final result = await _invoke<List>('getOutputs');
    if (result != null) {
      final list =
          result.whereType<Map>().map(WlOutput.fromMap).toList(growable: false);
      _currentOutputs = list;
      return list;
    }
    return _currentOutputs;
  }

  Future<WlOutput?> getOutput(int outputId) async {
    final result = await _invoke<Map>('getOutput', {
      'outputId': outputId,
    });
    return result == null ? null : WlOutput.fromMap(result);
  }

  Future<int> acquireSessionLock() async {
    final result = await _invoke<int>('acquireSessionLock');
    return result ?? 0;
  }

  Future<void> destroySessionLock() async {
    await _invoke('destroySessionLock');
  }

  Future<int> createLockSurface(int outputId) async {
    final result = await _invoke<int>('createLockSurface', {
      'output': outputId,
    });
    return _require(result, 'createLockSurface');
  }

  Future<void> unlockSession() async {
    await _invoke('unlockSession');
  }

  Future<ScreenSnapshot> captureOutput(
    int outputId, {
    bool overlayCursor = false,
    bool cacheForLock = false,
    Rect? region,
  }) async {
    final result = await _invoke<Map>('captureOutput', {
      'output': outputId,
      'overlayCursor': overlayCursor,
      if (cacheForLock) 'cacheForLock': true,
      if (region != null)
        'region': {
          'x': region.left,
          'y': region.top,
          'width': region.width,
          'height': region.height,
        },
    });
    return ScreenSnapshot.fromMap(_require(result, 'captureOutput'));
  }

  Future<int> screencopyCaptureOutput(
    int outputId, {
    bool overlayCursor = false,
    bool autoCopy = true,
    bool autoDestroy = true,
  }) async {
    final result = await _invoke<int>('screencopyCaptureOutput', {
      'output': outputId,
      'overlayCursor': overlayCursor,
      'autoCopy': autoCopy,
      'autoDestroy': autoDestroy,
    });
    return result ?? 0;
  }

  Future<int> screencopyCaptureOutputRegion(
    int outputId, {
    required Rect region,
    bool overlayCursor = false,
    bool autoCopy = true,
    bool autoDestroy = true,
  }) async {
    final result = await _invoke<int>(
      'screencopyCaptureOutputRegion',
      {
        'output': outputId,
        'overlayCursor': overlayCursor,
        'autoCopy': autoCopy,
        'autoDestroy': autoDestroy,
        'region': {
          'x': region.left,
          'y': region.top,
          'width': region.width,
          'height': region.height,
        },
      },
    );
    return result ?? 0;
  }

  Future<void> screencopyCopy(int frameId, {bool withDamage = false}) async {
    await _invoke('screencopyCopy', {
      'frameId': frameId,
      'withDamage': withDamage,
    });
  }

  Future<void> screencopyDestroy(int frameId) async {
    await _invoke('screencopyDestroy', {
      'frameId': frameId,
    });
  }

  Future<String?> getGlobalClipboardText() async {
    return await _invoke<String>('getGlobalClipboardText');
  }

  Future<void> setGlobalClipboardText(String text) async {
    await _invoke('setGlobalClipboardText', {
      'text': text,
    });
  }

  Future<Uint8List?> getClipboardData(String mimeType) async {
    return await _invoke<Uint8List>('getClipboardData', {
      'mimeType': mimeType,
    });
  }

  Future<List<String>> getClipboardMimeTypes() async {
    final result = await _invoke<List>('getClipboardMimeTypes');
    return result?.map((e) => e.toString()).toList() ?? const [];
  }

  Future<void> setClipboardData(String mimeType, Uint8List bytes) async {
    await _invoke('setClipboardData', {
      'mimeType': mimeType,
      'bytes': bytes,
    });
  }

  Future<void> setClipboardMimeData(Map<String, Uint8List> mimeData) async {
    await _invoke('setClipboardMimeData', {
      'mimeData': mimeData,
    });
  }

  Future<int> dataSourceCreate() async {
    final result = await _invoke<int>('dataSourceCreate');
    return result ?? 0;
  }

  Future<void> dataSourceOffer(int sourceId, String mimeType) async {
    await _invoke('dataSourceOffer', {
      'sourceId': sourceId,
      'mimeType': mimeType,
    });
  }

  Future<void> dataSourceSetData(
      int sourceId, String mimeType, Uint8List bytes) async {
    await _invoke('dataSourceSetData', {
      'sourceId': sourceId,
      'mimeType': mimeType,
      'bytes': bytes,
    });
  }

  Future<void> dataSourceSetActions(int sourceId, int actions) async {
    await _invoke('dataSourceSetActions', {
      'sourceId': sourceId,
      'actions': actions,
    });
  }

  Future<void> dataSourceDestroy(int sourceId) async {
    await _invoke('dataSourceDestroy', {
      'sourceId': sourceId,
    });
  }

  Future<int> dataDeviceGet() async {
    final result = await _invoke<int>('dataDeviceGet');
    return result ?? 0;
  }

  Future<void> dataDeviceStartDrag(
    int deviceId, {
    int? sourceId,
    required int viewId,
    int? iconViewId,
    required int serial,
  }) async {
    await _invoke('dataDeviceStartDrag', {
      'deviceId': deviceId,
      if (sourceId != null) 'sourceId': sourceId,
      'viewId': viewId,
      if (iconViewId != null) 'iconViewId': iconViewId,
      'serial': serial,
    });
  }

  Future<void> dataDeviceSetSelection(int deviceId,
      {int? sourceId, required int serial}) async {
    await _invoke('dataDeviceSetSelection', {
      'deviceId': deviceId,
      if (sourceId != null) 'sourceId': sourceId,
      'serial': serial,
    });
  }

  Future<void> dataDeviceRelease(int deviceId) async {
    await _invoke('dataDeviceRelease', {
      'deviceId': deviceId,
    });
  }

  Future<void> dataOfferAccept(int offerId, int serial,
      {String? mimeType}) async {
    await _invoke('dataOfferAccept', {
      'offerId': offerId,
      'serial': serial,
      if (mimeType != null) 'mimeType': mimeType,
    });
  }

  Future<Uint8List?> dataOfferReceive(int offerId, String mimeType) async {
    return await _invoke<Uint8List>('dataOfferReceive', {
      'offerId': offerId,
      'mimeType': mimeType,
    });
  }

  Future<void> dataOfferDestroy(int offerId) async {
    await _invoke('dataOfferDestroy', {
      'offerId': offerId,
    });
  }

  Future<void> dataOfferFinish(int offerId) async {
    await _invoke('dataOfferFinish', {
      'offerId': offerId,
    });
  }

  Future<void> dataOfferSetActions(int offerId, int actions,
      {int preferredAction = 0}) async {
    await _invoke('dataOfferSetActions', {
      'offerId': offerId,
      'actions': actions,
      'preferredAction': preferredAction,
    });
  }

  Future<int> dataControlCreateSource() async {
    final result = await _invoke<int>('dataControlCreateSource');
    return result ?? 0;
  }

  Future<void> dataControlSourceOffer(int sourceId, String mimeType) async {
    await _invoke('dataControlSourceOffer', {
      'sourceId': sourceId,
      'mimeType': mimeType,
    });
  }

  Future<void> dataControlSourceSetData(
      int sourceId, String mimeType, Uint8List bytes) async {
    await _invoke('dataControlSourceSetData', {
      'sourceId': sourceId,
      'mimeType': mimeType,
      'bytes': bytes,
    });
  }

  Future<void> dataControlSourceDestroy(int sourceId) async {
    await _invoke('dataControlSourceDestroy', {
      'sourceId': sourceId,
    });
  }

  Future<void> dataControlSetSelection(int? sourceId) async {
    await _invoke('dataControlSetSelection', {
      if (sourceId != null) 'sourceId': sourceId,
    });
  }

  Future<void> dataControlSetPrimarySelection(int? sourceId) async {
    await _invoke('dataControlSetPrimarySelection', {
      if (sourceId != null) 'sourceId': sourceId,
    });
  }

  Future<void> dataControlDestroy() async {
    await _invoke('dataControlDestroy');
  }

  Future<Uint8List?> getPrimaryClipboardData(String mimeType) async {
    return await _invoke<Uint8List>('getPrimaryClipboardData', {
      'mimeType': mimeType,
    });
  }

  Future<List<String>> getPrimaryClipboardMimeTypes() async {
    final result = await _invoke<List>('getPrimaryClipboardMimeTypes');
    return result?.map((e) => e.toString()).toList() ?? const [];
  }

  Future<Uint8List?> dataControlOfferReceive(
      int offerId, String mimeType) async {
    return await _invoke<Uint8List>('dataControlOfferReceive', {
      'offerId': offerId,
      'mimeType': mimeType,
    });
  }

  Future<void> dataControlOfferDestroy(int offerId) async {
    await _invoke('dataControlOfferDestroy', {
      'offerId': offerId,
    });
  }

  Future<int> gammaGetSize(int outputId) async {
    final result = await _invoke<int>('gammaGetSize', {
      'outputId': outputId,
    });
    return result ?? 0;
  }

  Future<void> gammaSetRamps(int outputId, Uint8List ramps) async {
    await _invoke('gammaSetRamps', {
      'outputId': outputId,
      'ramps': ramps,
    });
  }

  Future<void> gammaReset(int outputId) async {
    await _invoke('gammaReset', {
      'outputId': outputId,
    });
  }

  Future<void> gammaDestroy(int outputId) async {
    await _invoke('gammaDestroy', {
      'outputId': outputId,
    });
  }

  Future<List<Map<dynamic, dynamic>>> foreignToplevelGetList() async {
    final result = await _invoke<List>('foreignToplevelGetList');
    if (result == null) return [];
    return result.whereType<Map<dynamic, dynamic>>().toList(growable: false);
  }

  Future<void> foreignToplevelActivate(int handleId) async {
    await _invoke('foreignToplevelActivate', {
      'handleId': handleId,
    });
  }

  Future<void> foreignToplevelSetMaximized(int handleId, bool maximized) async {
    await _invoke('foreignToplevelSetMaximized', {
      'handleId': handleId,
      'maximized': maximized,
    });
  }

  Future<void> foreignToplevelUnsetMaximized(int handleId) async {
    await _invoke('foreignToplevelUnsetMaximized', {
      'handleId': handleId,
    });
  }

  Future<void> foreignToplevelSetMinimized(int handleId, bool minimized) async {
    await _invoke('foreignToplevelSetMinimized', {
      'handleId': handleId,
      'minimized': minimized,
    });
  }

  Future<void> foreignToplevelUnsetMinimized(int handleId) async {
    await _invoke('foreignToplevelUnsetMinimized', {
      'handleId': handleId,
    });
  }

  Future<void> foreignToplevelSetFullscreen(int handleId, bool fullscreen,
      {int? outputId}) async {
    await _invoke('foreignToplevelSetFullscreen', {
      'handleId': handleId,
      'fullscreen': fullscreen,
      if (outputId != null) 'outputId': outputId,
    });
  }

  Future<void> foreignToplevelUnsetFullscreen(int handleId) async {
    await _invoke('foreignToplevelUnsetFullscreen', {
      'handleId': handleId,
    });
  }

  Future<void> foreignToplevelClose(int handleId) async {
    await _invoke('foreignToplevelClose', {
      'handleId': handleId,
    });
  }

  Future<void> foreignToplevelDestroy(int handleId) async {
    await _invoke('foreignToplevelDestroy', {
      'handleId': handleId,
    });
  }

  Future<void> foreignToplevelStop() async {
    await _invoke('foreignToplevelStop');
  }

  Future<void> foreignToplevelSetRectangle(
      int handleId, int viewId, Rect rect) async {
    await _invoke('foreignToplevelSetRectangle', {
      'handleId': handleId,
      'viewId': viewId,
      'x': rect.left,
      'y': rect.top,
      'width': rect.width,
      'height': rect.height,
    });
  }

  Future<void> setScrollSpeedMultiplier(double multiplier) async {
    await _invoke('setScrollSpeedMultiplier', {
      'multiplier': multiplier,
    });
  }

  Future<Map<String, dynamic>> idleGetInfo() async {
    final result = await _invoke<Map>('idleGetInfo');
    return result == null
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(result);
  }

  Future<void> idleDestroyNotifier() async {
    await _invoke('idleDestroyNotifier');
  }

  Future<void> idleDestroyInhibitManager() async {
    await _invoke('idleDestroyInhibitManager');
  }

  Future<int> idleCreateNotification(int timeoutMs,
      {bool inputOnly = false}) async {
    final result = await _invoke<int>('idleCreateNotification', {
      'timeout': timeoutMs,
      'inputOnly': inputOnly,
    });
    return result ?? 0;
  }

  Future<void> idleDestroyNotification(int notificationId) async {
    await _invoke('idleDestroyNotification', {
      'notificationId': notificationId,
    });
  }

  Future<int> idleCreateInhibitor(int viewId) async {
    final result = await _invoke<int>('idleCreateInhibitor', {
      'viewId': viewId,
    });
    return result ?? 0;
  }

  Future<void> idleDestroyInhibitor(int inhibitorId) async {
    await _invoke('idleDestroyInhibitor', {
      'inhibitorId': inhibitorId,
    });
  }

  Future<Map<String, dynamic>> extForeignToplevelGetList() async {
    final result = await _invoke<Map>('extForeignToplevelGetList');
    return result == null
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(result);
  }

  Future<void> extForeignToplevelStop() async {
    await _invoke('extForeignToplevelStop');
  }

  Future<void> extForeignToplevelDestroyHandle(int handleId) async {
    await _invoke('extForeignToplevelDestroyHandle', {
      'handleId': handleId,
    });
  }

  Future<void> extForeignToplevelDestroyList() async {
    await _invoke('extForeignToplevelDestroyList');
  }

  Future<Map<String, dynamic>> imageCaptureGetInfo() async {
    final result = await _invoke<Map>('imageCaptureGetInfo');
    return result == null
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(result);
  }

  Future<int> imageCaptureCreateOutputSource(int outputId) async {
    final result = await _invoke<int>('imageCaptureCreateOutputSource', {
      'outputId': outputId,
    });
    return result ?? 0;
  }

  Future<int> imageCaptureCreateToplevelSource(int handleId) async {
    final result = await _invoke<int>('imageCaptureCreateToplevelSource', {
      'handleId': handleId,
    });
    return result ?? 0;
  }

  Future<void> imageCaptureDestroySource(int sourceId) async {
    await _invoke('imageCaptureDestroySource', {
      'sourceId': sourceId,
    });
  }

  Future<int> imageCaptureCreateSession(
    int sourceId, {
    bool paintCursors = false,
    int? options,
  }) async {
    final result = await _invoke<int>('imageCaptureCreateSession', {
      'sourceId': sourceId,
      'options': options ?? (paintCursors ? 1 : 0),
    });
    return result ?? 0;
  }

  Future<int> imageCaptureCreatePointerCursorSession(int sourceId) async {
    final result = await _channel
        .invokeMethod<int>('imageCaptureCreatePointerCursorSession', {
      'sourceId': sourceId,
    });
    return result ?? 0;
  }

  Future<int> imageCaptureCursorSessionGetSession(int cursorSessionId) async {
    final result = await _channel
        .invokeMethod<int>('imageCaptureCursorSessionGetSession', {
      'cursorSessionId': cursorSessionId,
    });
    return result ?? 0;
  }

  Future<void> imageCaptureDestroyCursorSession(int cursorSessionId) async {
    await _invoke('imageCaptureDestroyCursorSession', {
      'cursorSessionId': cursorSessionId,
    });
  }

  Future<void> imageCaptureDestroyManager() async {
    await _invoke('imageCaptureDestroyManager');
  }

  Future<void> imageCaptureDestroyOutputSourceManager() async {
    await _invoke('imageCaptureDestroyOutputSourceManager');
  }

  Future<void> imageCaptureDestroyToplevelSourceManager() async {
    await _invoke('imageCaptureDestroyToplevelSourceManager');
  }

  Future<void> imageCaptureDestroySession(int sessionId) async {
    await _invoke('imageCaptureDestroySession', {
      'sessionId': sessionId,
    });
  }

  Future<Map<String, dynamic>> imageCaptureSessionGetInfo(int sessionId) async {
    final result = await _invoke<Map>('imageCaptureSessionGetInfo', {
      'sessionId': sessionId,
    });
    return result == null
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(result);
  }

  Future<Map<String, dynamic>> imageCaptureFrameCreate(
    int sessionId, {
    int? format,
    int? maxWidth,
    int? maxHeight,
  }) async {
    final result = await _invoke<Map>('imageCaptureFrameCreate', {
      'sessionId': sessionId,
      if (format != null) 'format': format,
      if (maxWidth != null) 'maxWidth': maxWidth,
      if (maxHeight != null) 'maxHeight': maxHeight,
    });
    return result == null
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(result);
  }

  Future<void> imageCaptureFrameAttachBuffer(int frameId) async {
    await _invoke('imageCaptureFrameAttachBuffer', {
      'frameId': frameId,
    });
  }

  Future<void> imageCaptureFrameDamageBuffer(int frameId, Rect rect) async {
    await _invoke('imageCaptureFrameDamageBuffer', {
      'frameId': frameId,
      'x': rect.left.round(),
      'y': rect.top.round(),
      'width': rect.width.round(),
      'height': rect.height.round(),
    });
  }

  Future<void> imageCaptureFrameCapture(int frameId) async {
    await _invoke('imageCaptureFrameCapture', {
      'frameId': frameId,
    });
  }

  Future<void> imageCaptureFrameDestroy(int frameId) async {
    await _invoke('imageCaptureFrameDestroy', {
      'frameId': frameId,
    });
  }

  Future<Map<String, dynamic>> textInputV3GetState() async {
    final result = await _invoke<Map>('textInputV3GetState');
    return result == null
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(result);
  }

  Future<bool> textInputV3Create() async {
    final result = await _invoke<bool>('textInputV3Create');
    return result ?? false;
  }

  Future<void> textInputV3Enable() async {
    await _invoke('textInputV3Enable');
  }

  Future<void> textInputV3Disable() async {
    await _invoke('textInputV3Disable');
  }

  Future<void> textInputV3SetSurroundingText(
      String text, int cursor, int anchor) async {
    await _invoke('textInputV3SetSurroundingText', {
      'text': text,
      'cursor': cursor,
      'anchor': anchor,
    });
  }

  Future<void> textInputV3SetTextChangeCause(int cause) async {
    await _invoke('textInputV3SetTextChangeCause', {
      'cause': cause,
    });
  }

  Future<void> textInputV3SetContentType(int hint, int purpose) async {
    await _invoke('textInputV3SetContentType', {
      'hint': hint,
      'purpose': purpose,
    });
  }

  Future<void> textInputV3SetCursorRectangle(
      int x, int y, int width, int height) async {
    await _invoke('textInputV3SetCursorRectangle', {
      'x': x,
      'y': y,
      'width': width,
      'height': height,
    });
  }

  Future<void> textInputV3Commit() async {
    await _invoke('textInputV3Commit');
  }

  Future<void> textInputV3SetAvailableActions(List<int> actions) async {
    await _invoke('textInputV3SetAvailableActions', {
      'actions': actions,
    });
  }

  Future<void> textInputV3ShowInputPanel() async {
    await _invoke('textInputV3ShowInputPanel');
  }

  Future<void> textInputV3HideInputPanel() async {
    await _invoke('textInputV3HideInputPanel');
  }

  Future<void> textInputV3Destroy() async {
    await _invoke('textInputV3Destroy');
  }

  Future<void> textInputV3DestroyManager() async {
    await _invoke('textInputV3DestroyManager');
  }

  Future<Map<String, dynamic>> extWorkspaceGetInfo() async {
    final result = await _invoke<Map>('extWorkspaceGetInfo');
    return result == null
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(result);
  }

  Future<void> extWorkspaceCommit() async {
    await _invoke('extWorkspaceCommit');
  }

  Future<void> extWorkspaceStop() async {
    await _invoke('extWorkspaceStop');
  }

  Future<void> extWorkspaceDestroyGroup(int groupId) async {
    await _invoke('extWorkspaceDestroyGroup', {
      'groupId': groupId,
    });
  }

  Future<void> extWorkspaceCreateWorkspace(int groupId, String name) async {
    await _invoke('extWorkspaceCreateWorkspace', {
      'groupId': groupId,
      'name': name,
    });
  }

  Future<void> extWorkspaceDestroyWorkspace(int workspaceId) async {
    await _invoke('extWorkspaceDestroyWorkspace', {
      'workspaceId': workspaceId,
    });
  }

  Future<void> extWorkspaceActivate(int workspaceId) async {
    await _invoke('extWorkspaceActivate', {
      'workspaceId': workspaceId,
    });
  }

  Future<void> extWorkspaceDeactivate(int workspaceId) async {
    await _invoke('extWorkspaceDeactivate', {
      'workspaceId': workspaceId,
    });
  }

  Future<void> extWorkspaceAssign(int workspaceId, int groupId) async {
    await _invoke('extWorkspaceAssign', {
      'workspaceId': workspaceId,
      'groupId': groupId,
    });
  }

  Future<void> extWorkspaceRemove(int workspaceId) async {
    await _invoke('extWorkspaceRemove', {
      'workspaceId': workspaceId,
    });
  }

  Future<Map<String, dynamic>> outputManagementGetInfo() async {
    final result = await _invoke<Map>('outputManagementGetInfo');
    return result == null
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(result);
  }

  Future<void> outputManagementStop() async {
    await _invoke('outputManagementStop');
  }

  Future<void> outputManagementDestroyHead(int headId) async {
    await _invoke('outputManagementDestroyHead', {
      'headId': headId,
    });
  }

  Future<void> outputManagementDestroyMode(int modeId) async {
    await _invoke('outputManagementDestroyMode', {
      'modeId': modeId,
    });
  }

  Future<int> outputManagementCreateConfiguration(int serial) async {
    final result = await _invoke<int>(
        'outputManagementCreateConfiguration', {'serial': serial});
    return result ?? 0;
  }

  Future<int> outputManagementEnableHead(
      int configurationId, int headId) async {
    final result = await _invoke<int>('outputManagementEnableHead', {
      'configurationId': configurationId,
      'headId': headId,
    });
    return result ?? 0;
  }

  Future<void> outputManagementDisableHead(
      int configurationId, int headId) async {
    await _invoke('outputManagementDisableHead', {
      'configurationId': configurationId,
      'headId': headId,
    });
  }

  Future<void> outputManagementConfigurationApply(int configurationId) async {
    await _invoke('outputManagementConfigurationApply', {
      'configurationId': configurationId,
    });
  }

  Future<void> outputManagementConfigurationTest(int configurationId) async {
    await _invoke('outputManagementConfigurationTest', {
      'configurationId': configurationId,
    });
  }

  Future<void> outputManagementConfigurationDestroy(int configurationId) async {
    await _invoke('outputManagementConfigurationDestroy', {
      'configurationId': configurationId,
    });
  }

  Future<void> outputManagementConfigurationHeadSetMode(
      int configurationHeadId, int modeId) async {
    await _invoke('outputManagementConfigurationHeadSetMode', {
      'configurationHeadId': configurationHeadId,
      'modeId': modeId,
    });
  }

  Future<void> outputManagementConfigurationHeadSetCustomMode(
    int configurationHeadId, {
    required int width,
    required int height,
    int refresh = 0,
  }) async {
    await _channel
        .invokeMethod('outputManagementConfigurationHeadSetCustomMode', {
      'configurationHeadId': configurationHeadId,
      'width': width,
      'height': height,
      'refresh': refresh,
    });
  }

  Future<void> outputManagementConfigurationHeadSetPosition(
      int configurationHeadId, int x, int y) async {
    await _channel
        .invokeMethod('outputManagementConfigurationHeadSetPosition', {
      'configurationHeadId': configurationHeadId,
      'x': x,
      'y': y,
    });
  }

  Future<void> outputManagementConfigurationHeadSetTransform(
      int configurationHeadId, int transform) async {
    await _channel
        .invokeMethod('outputManagementConfigurationHeadSetTransform', {
      'configurationHeadId': configurationHeadId,
      'transform': transform,
    });
  }

  Future<void> outputManagementConfigurationHeadSetScale(
      int configurationHeadId, double scale) async {
    await _invoke('outputManagementConfigurationHeadSetScale', {
      'configurationHeadId': configurationHeadId,
      'scale': scale,
    });
  }

  Future<void> outputManagementConfigurationHeadSetAdaptiveSync(
      int configurationHeadId, int state) async {
    await _channel
        .invokeMethod('outputManagementConfigurationHeadSetAdaptiveSync', {
      'configurationHeadId': configurationHeadId,
      'state': state,
    });
  }

  Future<Map<String, dynamic>> outputPowerGetInfo() async {
    final result = await _invoke<Map>('outputPowerGetInfo');
    return result == null
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(result);
  }

  Future<int> outputPowerGetOutputPower(int outputId) async {
    final result = await _channel
        .invokeMethod<int>('outputPowerGetOutputPower', {'outputId': outputId});
    return result ?? 0;
  }

  Future<void> outputPowerSetMode(int powerId, int mode) async {
    await _invoke('outputPowerSetMode', {
      'powerId': powerId,
      'mode': mode,
    });
  }

  Future<void> outputPowerDestroy(int powerId) async {
    await _invoke('outputPowerDestroy', {
      'powerId': powerId,
    });
  }

  Future<void> outputPowerDestroyManager() async {
    await _invoke('outputPowerDestroyManager');
  }

  Future<Map<String, dynamic>> primarySelectionGetInfo() async {
    final result = await _invoke<Map>('primarySelectionGetInfo');
    return result == null
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(result);
  }

  Future<void> primarySelectionGetDevice() async {
    await _invoke('primarySelectionGetDevice');
  }

  Future<void> primarySelectionDestroyDevice() async {
    await _invoke('primarySelectionDestroyDevice');
  }

  Future<void> primarySelectionDestroyManager() async {
    await _invoke('primarySelectionDestroyManager');
  }

  Future<int> primarySelectionCreateSource() async {
    final result = await _invoke<int>('primarySelectionCreateSource');
    return result ?? 0;
  }

  Future<void> primarySelectionSourceOffer(
      int sourceId, String mimeType) async {
    await _invoke('primarySelectionSourceOffer', {
      'sourceId': sourceId,
      'mimeType': mimeType,
    });
  }

  Future<void> primarySelectionSourceSetData(
      int sourceId, String mimeType, Uint8List bytes) async {
    await _invoke('primarySelectionSourceSetData', {
      'sourceId': sourceId,
      'mimeType': mimeType,
      'bytes': bytes,
    });
  }

  Future<void> primarySelectionSourceDestroy(int sourceId) async {
    await _invoke('primarySelectionSourceDestroy', {
      'sourceId': sourceId,
    });
  }

  Future<void> primarySelectionSetSelection(int? sourceId,
      {required int serial}) async {
    await _invoke('primarySelectionSetSelection', {
      if (sourceId != null) 'sourceId': sourceId,
      'serial': serial,
    });
  }

  Future<Uint8List?> primarySelectionOfferReceive(
      int offerId, String mimeType) async {
    return await _channel
        .invokeMethod<Uint8List>('primarySelectionOfferReceive', {
      'offerId': offerId,
      'mimeType': mimeType,
    });
  }

  Future<void> primarySelectionOfferDestroy(int offerId) async {
    await _invoke('primarySelectionOfferDestroy', {
      'offerId': offerId,
    });
  }

  Future<Map<String, dynamic>> extDataControlGetInfo() async {
    final result = await _invoke<Map>('extDataControlGetInfo');
    return result == null
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(result);
  }

  Future<void> extDataControlGetDevice() async {
    await _invoke('extDataControlGetDevice');
  }

  Future<void> extDataControlDestroyDevice() async {
    await _invoke('extDataControlDestroyDevice');
  }

  Future<void> extDataControlDestroyManager() async {
    await _invoke('extDataControlDestroyManager');
  }

  Future<int> extDataControlCreateSource() async {
    final result = await _invoke<int>('extDataControlCreateSource');
    return result ?? 0;
  }

  Future<void> extDataControlSourceOffer(int sourceId, String mimeType) async {
    await _invoke('extDataControlSourceOffer', {
      'sourceId': sourceId,
      'mimeType': mimeType,
    });
  }

  Future<void> extDataControlSourceSetData(
      int sourceId, String mimeType, Uint8List bytes) async {
    await _invoke('extDataControlSourceSetData', {
      'sourceId': sourceId,
      'mimeType': mimeType,
      'bytes': bytes,
    });
  }

  Future<void> extDataControlSourceDestroy(int sourceId) async {
    await _invoke('extDataControlSourceDestroy', {
      'sourceId': sourceId,
    });
  }

  Future<void> extDataControlSetSelection(int? sourceId) async {
    await _invoke('extDataControlSetSelection', {
      if (sourceId != null) 'sourceId': sourceId,
    });
  }

  Future<void> extDataControlSetPrimarySelection(int? sourceId) async {
    await _invoke('extDataControlSetPrimarySelection', {
      if (sourceId != null) 'sourceId': sourceId,
    });
  }

  Future<Uint8List?> extDataControlOfferReceive(
      int offerId, String mimeType) async {
    return await _channel
        .invokeMethod<Uint8List>('extDataControlOfferReceive', {
      'offerId': offerId,
      'mimeType': mimeType,
    });
  }

  Future<void> extDataControlOfferDestroy(int offerId) async {
    await _invoke('extDataControlOfferDestroy', {
      'offerId': offerId,
    });
  }

  Future<Map<String, dynamic>> pointerWarpGetInfo() async {
    final result = await _invoke<Map>('pointerWarpGetInfo');
    return result == null
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(result);
  }

  Future<void> pointerWarpWarp(
    int viewId,
    double x,
    double y, {
    int? serial,
  }) async {
    await _invoke('pointerWarpWarp', {
      'viewId': viewId,
      'x': x,
      'y': y,
      if (serial != null) 'serial': serial,
    });
  }

  Future<void> pointerWarpDestroy() async {
    await _invoke('pointerWarpDestroy');
  }

  Future<Map<String, dynamic>> keyboardShortcutsInhibitGetInfo() async {
    final result = await _invoke<Map>('keyboardShortcutsInhibitGetInfo');
    return result == null
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(result);
  }

  Future<int> keyboardShortcutsInhibitInhibitShortcuts(int viewId) async {
    final result = await _invoke<int>(
      'keyboardShortcutsInhibitInhibitShortcuts',
      {
        'viewId': viewId,
      },
    );
    return result ?? 0;
  }

  Future<void> keyboardShortcutsInhibitDestroyInhibitor(int inhibitorId) async {
    await _invoke('keyboardShortcutsInhibitDestroyInhibitor', {
      'inhibitorId': inhibitorId,
    });
  }

  Future<void> keyboardShortcutsInhibitDestroyManager() async {
    await _invoke('keyboardShortcutsInhibitDestroyManager');
  }

  bool _disposed = false;

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _channel.setMethodCallHandler(null);
    await _outputsController.close();
    await _closeRequestsController.close();
    await _errorController.close();
    await _sessionLockedController.close();
    await _sessionLockFinishedController.close();
    await _clipboardController.close();
    await _foreignToplevelUpdatedController.close();
    await _foreignToplevelClosedController.close();
    await _messageController.close();
    await _eventController.close();
    await _outputAddedController.close();
    await _outputUpdatedController.close();
    await _outputRemovedController.close();
    await _surfaceScaleController.close();
  }
}
