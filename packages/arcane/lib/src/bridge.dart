import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'screencopy.dart';
import 'types.dart';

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
      name: (map['message'] ?? map['name']) as String,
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
      case 'outputAdded':
        _outputAddedController.add(WlOutput.fromMap(call.arguments as Map));
        break;
      case 'outputUpdated':
        _outputUpdatedController.add(WlOutput.fromMap(call.arguments as Map));
        break;
      case 'outputRemoved':
        final map = call.arguments as Map;
        _outputRemovedController.add((map['id'] as num).toInt());
        break;
      case 'surfaceScaleChanged':
        final map = call.arguments as Map;
        _surfaceScaleController.add(SurfaceScaleChange(
          viewId: (map['viewId'] as num).toInt(),
          scale: (map['scale'] as num).toDouble(),
        ));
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
        final arguments = call.arguments;
        if (arguments is Map) {
          _eventController.add(ShellMessage(
            name: call.method,
            data: Map<String, dynamic>.from(arguments),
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

  Future<void> windowSetParent(int viewId, {int? parentViewId}) async {
    await _channel.invokeMethod('windowSetParent', {
      'viewId': viewId,
      if (parentViewId != null) 'parentViewId': parentViewId,
    });
  }

  Future<void> windowShowWindowMenu(
      int viewId, int serial, int x, int y) async {
    await _channel.invokeMethod('windowShowWindowMenu', {
      'viewId': viewId,
      'serial': serial,
      'x': x,
      'y': y,
    });
  }

  Future<void> windowMove(int viewId, int serial) async {
    await _channel.invokeMethod('windowMove', {
      'viewId': viewId,
      'serial': serial,
    });
  }

  Future<void> windowResize(int viewId, int serial, int edge) async {
    await _channel.invokeMethod('windowResize', {
      'viewId': viewId,
      'serial': serial,
      'edge': edge,
    });
  }

  Future<void> windowSetMaximized(int viewId) async {
    await _channel.invokeMethod('windowSetMaximized', {'viewId': viewId});
  }

  Future<void> windowUnsetMaximized(int viewId) async {
    await _channel.invokeMethod('windowUnsetMaximized', {'viewId': viewId});
  }

  Future<void> windowSetMinimized(int viewId) async {
    await _channel.invokeMethod('windowSetMinimized', {'viewId': viewId});
  }

  Future<void> windowSetFullscreen(int viewId, {int? outputId}) async {
    await _channel.invokeMethod('windowSetFullscreen', {
      'viewId': viewId,
      if (outputId != null) 'outputId': outputId,
    });
  }

  Future<void> windowUnsetFullscreen(int viewId) async {
    await _channel.invokeMethod('windowUnsetFullscreen', {'viewId': viewId});
  }

  Future<void> windowSetGeometry(int viewId, Rect rect) async {
    await _channel.invokeMethod('windowSetGeometry', {
      'viewId': viewId,
      'x': rect.left,
      'y': rect.top,
      'width': rect.width,
      'height': rect.height,
    });
  }

  Future<void> windowRequestDecorationMode(int viewId, String? mode) async {
    await _channel.invokeMethod('windowRequestDecorationMode', {
      'viewId': viewId,
      if (mode != null) 'mode': mode,
    });
  }

  Future<void> layerSetLayer(int viewId, int layer) async {
    await _channel.invokeMethod('layerSetLayer', {
      'viewId': viewId,
      'layer': layer,
    });
  }

  Future<void> layerSetExclusiveZone(int viewId, int exclusiveZone) async {
    await _channel.invokeMethod('layerSetExclusiveZone', {
      'viewId': viewId,
      'exclusiveZone': exclusiveZone,
    });
  }

  Future<void> layerSetAnchor(int viewId, WlEdges anchor) async {
    await _channel.invokeMethod('layerSetAnchor', {
      'viewId': viewId,
      'anchor': anchor.toMap(),
    });
  }

  Future<void> layerSetMargin(int viewId, EdgeInsets margin) async {
    await _channel.invokeMethod('layerSetMargin', {
      'viewId': viewId,
      'top': margin.top,
      'right': margin.right,
      'bottom': margin.bottom,
      'left': margin.left,
    });
  }

  Future<void> layerSetKeyboardInteractivity(
      int viewId, WlKeyboardInteractivity interactivity) async {
    await _channel.invokeMethod('layerSetKeyboardInteractivity', {
      'viewId': viewId,
      'keyboardInteractivity': interactivity.index,
    });
  }

  Future<void> layerSetSize(int viewId, Size size) async {
    await _channel.invokeMethod('layerSetSize', {
      'viewId': viewId,
      'width': size.width,
      'height': size.height,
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

  Future<void> popupGrab(int viewId, int serial) async {
    await _channel.invokeMethod('popupGrab', {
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
    await _channel.invokeMethod('popupReposition', {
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

  Future<int> backgroundEffectGet(int viewId) async {
    final result = await _channel.invokeMethod<int>('backgroundEffectGet', {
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
    await _channel.invokeMethod('backgroundEffectSetBlurRegion', {
      'effectId': effectId,
      'regions': serialized,
    });
  }

  Future<void> backgroundEffectDestroy(int effectId) async {
    await _channel.invokeMethod('backgroundEffectDestroy', {
      'effectId': effectId,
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

  Future<int> cursorShapeGetPointerDevice() async {
    final result =
        await _channel.invokeMethod<int>('cursorShapeGetPointerDevice');
    return result ?? 0;
  }

  Future<void> cursorShapeDeviceSetShape(int deviceId, CursorShape shape,
      {int? serial}) async {
    await _channel.invokeMethod('cursorShapeDeviceSetShape', {
      'deviceId': deviceId,
      'shape': shape.shapeName,
      if (serial != null) 'serial': serial,
    });
  }

  Future<void> cursorShapeDeviceDestroy(int deviceId) async {
    await _channel.invokeMethod('cursorShapeDeviceDestroy', {
      'deviceId': deviceId,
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

  Future<int> createActivationToken() async {
    final result = await _channel.invokeMethod<int>('createActivationToken');
    return result ?? 0;
  }

  Future<void> activationTokenSetSerial(int tokenId, int serial) async {
    await _channel.invokeMethod('activationTokenSetSerial', {
      'tokenId': tokenId,
      'serial': serial,
    });
  }

  Future<void> activationTokenSetAppId(int tokenId, String appId) async {
    await _channel.invokeMethod('activationTokenSetAppId', {
      'tokenId': tokenId,
      'appId': appId,
    });
  }

  Future<void> activationTokenSetSurface(int tokenId, int viewId) async {
    await _channel.invokeMethod('activationTokenSetSurface', {
      'tokenId': tokenId,
      'viewId': viewId,
    });
  }

  Future<void> activationTokenCommit(int tokenId) async {
    await _channel.invokeMethod('activationTokenCommit', {
      'tokenId': tokenId,
    });
  }

  Future<void> activationTokenDestroy(int tokenId) async {
    await _channel.invokeMethod('activationTokenDestroy', {
      'tokenId': tokenId,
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

  Future<WlOutput?> getOutput(int outputId) async {
    final result = await _channel.invokeMethod<Map>('getOutput', {
      'outputId': outputId,
    });
    return result == null ? null : WlOutput.fromMap(result);
  }

  Future<int> acquireSessionLock() async {
    final result = await _channel.invokeMethod<int>('acquireSessionLock');
    return result ?? 0;
  }

  Future<void> destroySessionLock() async {
    await _channel.invokeMethod('destroySessionLock');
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

  Future<int> screencopyCaptureOutput(
    int outputId, {
    bool overlayCursor = false,
    bool autoCopy = true,
    bool autoDestroy = true,
  }) async {
    final result = await _channel.invokeMethod<int>('screencopyCaptureOutput', {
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
    final result = await _channel.invokeMethod<int>(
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
    await _channel.invokeMethod('screencopyCopy', {
      'frameId': frameId,
      'withDamage': withDamage,
    });
  }

  Future<void> screencopyDestroy(int frameId) async {
    await _channel.invokeMethod('screencopyDestroy', {
      'frameId': frameId,
    });
  }

  Future<String?> getGlobalClipboardText() async {
    return await _channel.invokeMethod<String>('getGlobalClipboardText');
  }

  Future<void> setGlobalClipboardText(String text) async {
    await _channel.invokeMethod('setGlobalClipboardText', {
      'text': text,
    });
  }

  Future<Uint8List?> getClipboardData(String mimeType) async {
    return await _channel.invokeMethod<Uint8List>('getClipboardData', {
      'mimeType': mimeType,
    });
  }

  Future<List<String>> getClipboardMimeTypes() async {
    final result = await _channel.invokeMethod<List>('getClipboardMimeTypes');
    return result?.map((e) => e.toString()).toList() ?? const [];
  }

  Future<void> setClipboardData(String mimeType, Uint8List bytes) async {
    await _channel.invokeMethod('setClipboardData', {
      'mimeType': mimeType,
      'bytes': bytes,
    });
  }

  Future<void> setClipboardMimeData(Map<String, Uint8List> mimeData) async {
    await _channel.invokeMethod('setClipboardMimeData', {
      'mimeData': mimeData,
    });
  }

  Future<int> dataSourceCreate() async {
    final result = await _channel.invokeMethod<int>('dataSourceCreate');
    return result ?? 0;
  }

  Future<void> dataSourceOffer(int sourceId, String mimeType) async {
    await _channel.invokeMethod('dataSourceOffer', {
      'sourceId': sourceId,
      'mimeType': mimeType,
    });
  }

  Future<void> dataSourceSetData(
      int sourceId, String mimeType, Uint8List bytes) async {
    await _channel.invokeMethod('dataSourceSetData', {
      'sourceId': sourceId,
      'mimeType': mimeType,
      'bytes': bytes,
    });
  }

  Future<void> dataSourceSetActions(int sourceId, int actions) async {
    await _channel.invokeMethod('dataSourceSetActions', {
      'sourceId': sourceId,
      'actions': actions,
    });
  }

  Future<void> dataSourceDestroy(int sourceId) async {
    await _channel.invokeMethod('dataSourceDestroy', {
      'sourceId': sourceId,
    });
  }

  Future<int> dataDeviceGet() async {
    final result = await _channel.invokeMethod<int>('dataDeviceGet');
    return result ?? 0;
  }

  Future<void> dataDeviceStartDrag(
    int deviceId, {
    int? sourceId,
    required int viewId,
    int? iconViewId,
    required int serial,
  }) async {
    await _channel.invokeMethod('dataDeviceStartDrag', {
      'deviceId': deviceId,
      if (sourceId != null) 'sourceId': sourceId,
      'viewId': viewId,
      if (iconViewId != null) 'iconViewId': iconViewId,
      'serial': serial,
    });
  }

  Future<void> dataDeviceSetSelection(int deviceId,
      {int? sourceId, required int serial}) async {
    await _channel.invokeMethod('dataDeviceSetSelection', {
      'deviceId': deviceId,
      if (sourceId != null) 'sourceId': sourceId,
      'serial': serial,
    });
  }

  Future<void> dataDeviceRelease(int deviceId) async {
    await _channel.invokeMethod('dataDeviceRelease', {
      'deviceId': deviceId,
    });
  }

  Future<void> dataOfferAccept(int offerId, int serial,
      {String? mimeType}) async {
    await _channel.invokeMethod('dataOfferAccept', {
      'offerId': offerId,
      'serial': serial,
      if (mimeType != null) 'mimeType': mimeType,
    });
  }

  Future<Uint8List?> dataOfferReceive(int offerId, String mimeType) async {
    return await _channel.invokeMethod<Uint8List>('dataOfferReceive', {
      'offerId': offerId,
      'mimeType': mimeType,
    });
  }

  Future<void> dataOfferDestroy(int offerId) async {
    await _channel.invokeMethod('dataOfferDestroy', {
      'offerId': offerId,
    });
  }

  Future<void> dataOfferFinish(int offerId) async {
    await _channel.invokeMethod('dataOfferFinish', {
      'offerId': offerId,
    });
  }

  Future<void> dataOfferSetActions(int offerId, int actions,
      {int preferredAction = 0}) async {
    await _channel.invokeMethod('dataOfferSetActions', {
      'offerId': offerId,
      'actions': actions,
      'preferredAction': preferredAction,
    });
  }

  Future<int> dataControlCreateSource() async {
    final result = await _channel.invokeMethod<int>('dataControlCreateSource');
    return result ?? 0;
  }

  Future<void> dataControlSourceOffer(int sourceId, String mimeType) async {
    await _channel.invokeMethod('dataControlSourceOffer', {
      'sourceId': sourceId,
      'mimeType': mimeType,
    });
  }

  Future<void> dataControlSourceSetData(
      int sourceId, String mimeType, Uint8List bytes) async {
    await _channel.invokeMethod('dataControlSourceSetData', {
      'sourceId': sourceId,
      'mimeType': mimeType,
      'bytes': bytes,
    });
  }

  Future<void> dataControlSourceDestroy(int sourceId) async {
    await _channel.invokeMethod('dataControlSourceDestroy', {
      'sourceId': sourceId,
    });
  }

  Future<void> dataControlSetSelection(int? sourceId) async {
    await _channel.invokeMethod('dataControlSetSelection', {
      if (sourceId != null) 'sourceId': sourceId,
    });
  }

  Future<void> dataControlSetPrimarySelection(int? sourceId) async {
    await _channel.invokeMethod('dataControlSetPrimarySelection', {
      if (sourceId != null) 'sourceId': sourceId,
    });
  }

  Future<void> dataControlDestroy() async {
    await _channel.invokeMethod('dataControlDestroy');
  }

  Future<Uint8List?> getPrimaryClipboardData(String mimeType) async {
    return await _channel.invokeMethod<Uint8List>('getPrimaryClipboardData', {
      'mimeType': mimeType,
    });
  }

  Future<List<String>> getPrimaryClipboardMimeTypes() async {
    final result =
        await _channel.invokeMethod<List>('getPrimaryClipboardMimeTypes');
    return result?.map((e) => e.toString()).toList() ?? const [];
  }

  Future<Uint8List?> dataControlOfferReceive(
      int offerId, String mimeType) async {
    return await _channel.invokeMethod<Uint8List>('dataControlOfferReceive', {
      'offerId': offerId,
      'mimeType': mimeType,
    });
  }

  Future<void> dataControlOfferDestroy(int offerId) async {
    await _channel.invokeMethod('dataControlOfferDestroy', {
      'offerId': offerId,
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

  Future<void> gammaDestroy(int outputId) async {
    await _channel.invokeMethod('gammaDestroy', {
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

  Future<void> foreignToplevelUnsetMaximized(int handleId) async {
    await _channel.invokeMethod('foreignToplevelUnsetMaximized', {
      'handleId': handleId,
    });
  }

  Future<void> foreignToplevelSetMinimized(int handleId, bool minimized) async {
    await _channel.invokeMethod('foreignToplevelSetMinimized', {
      'handleId': handleId,
      'minimized': minimized,
    });
  }

  Future<void> foreignToplevelUnsetMinimized(int handleId) async {
    await _channel.invokeMethod('foreignToplevelUnsetMinimized', {
      'handleId': handleId,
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

  Future<void> foreignToplevelUnsetFullscreen(int handleId) async {
    await _channel.invokeMethod('foreignToplevelUnsetFullscreen', {
      'handleId': handleId,
    });
  }

  Future<void> foreignToplevelClose(int handleId) async {
    await _channel.invokeMethod('foreignToplevelClose', {
      'handleId': handleId,
    });
  }

  Future<void> foreignToplevelDestroy(int handleId) async {
    await _channel.invokeMethod('foreignToplevelDestroy', {
      'handleId': handleId,
    });
  }

  Future<void> foreignToplevelStop() async {
    await _channel.invokeMethod('foreignToplevelStop');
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

  Future<Map<String, dynamic>> idleGetInfo() async {
    final result = await _channel.invokeMethod<Map>('idleGetInfo');
    return result == null
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(result);
  }

  Future<void> idleDestroyNotifier() async {
    await _channel.invokeMethod('idleDestroyNotifier');
  }

  Future<void> idleDestroyInhibitManager() async {
    await _channel.invokeMethod('idleDestroyInhibitManager');
  }

  Future<int> idleCreateNotification(int timeoutMs,
      {bool inputOnly = false}) async {
    final result = await _channel.invokeMethod<int>('idleCreateNotification', {
      'timeout': timeoutMs,
      'inputOnly': inputOnly,
    });
    return result ?? 0;
  }

  Future<void> idleDestroyNotification(int notificationId) async {
    await _channel.invokeMethod('idleDestroyNotification', {
      'notificationId': notificationId,
    });
  }

  Future<int> idleCreateInhibitor(int viewId) async {
    final result = await _channel.invokeMethod<int>('idleCreateInhibitor', {
      'viewId': viewId,
    });
    return result ?? 0;
  }

  Future<void> idleDestroyInhibitor(int inhibitorId) async {
    await _channel.invokeMethod('idleDestroyInhibitor', {
      'inhibitorId': inhibitorId,
    });
  }

  Future<Map<String, dynamic>> extForeignToplevelGetList() async {
    final result =
        await _channel.invokeMethod<Map>('extForeignToplevelGetList');
    return result == null
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(result);
  }

  Future<void> extForeignToplevelStop() async {
    await _channel.invokeMethod('extForeignToplevelStop');
  }

  Future<void> extForeignToplevelDestroyHandle(int handleId) async {
    await _channel.invokeMethod('extForeignToplevelDestroyHandle', {
      'handleId': handleId,
    });
  }

  Future<void> extForeignToplevelDestroyList() async {
    await _channel.invokeMethod('extForeignToplevelDestroyList');
  }

  Future<Map<String, dynamic>> imageCaptureGetInfo() async {
    final result = await _channel.invokeMethod<Map>('imageCaptureGetInfo');
    return result == null
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(result);
  }

  Future<int> imageCaptureCreateOutputSource(int outputId) async {
    final result =
        await _channel.invokeMethod<int>('imageCaptureCreateOutputSource', {
      'outputId': outputId,
    });
    return result ?? 0;
  }

  Future<int> imageCaptureCreateToplevelSource(int handleId) async {
    final result =
        await _channel.invokeMethod<int>('imageCaptureCreateToplevelSource', {
      'handleId': handleId,
    });
    return result ?? 0;
  }

  Future<void> imageCaptureDestroySource(int sourceId) async {
    await _channel.invokeMethod('imageCaptureDestroySource', {
      'sourceId': sourceId,
    });
  }

  Future<int> imageCaptureCreateSession(
    int sourceId, {
    bool paintCursors = false,
    int? options,
  }) async {
    final result =
        await _channel.invokeMethod<int>('imageCaptureCreateSession', {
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
    await _channel.invokeMethod('imageCaptureDestroyCursorSession', {
      'cursorSessionId': cursorSessionId,
    });
  }

  Future<void> imageCaptureDestroyManager() async {
    await _channel.invokeMethod('imageCaptureDestroyManager');
  }

  Future<void> imageCaptureDestroyOutputSourceManager() async {
    await _channel.invokeMethod('imageCaptureDestroyOutputSourceManager');
  }

  Future<void> imageCaptureDestroyToplevelSourceManager() async {
    await _channel.invokeMethod('imageCaptureDestroyToplevelSourceManager');
  }

  Future<void> imageCaptureDestroySession(int sessionId) async {
    await _channel.invokeMethod('imageCaptureDestroySession', {
      'sessionId': sessionId,
    });
  }

  Future<Map<String, dynamic>> imageCaptureSessionGetInfo(int sessionId) async {
    final result =
        await _channel.invokeMethod<Map>('imageCaptureSessionGetInfo', {
      'sessionId': sessionId,
    });
    return result == null
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(result);
  }

  Future<Map<String, dynamic>> imageCaptureFrameCreate(
    int sessionId, {
    int? format,
  }) async {
    final result = await _channel.invokeMethod<Map>('imageCaptureFrameCreate', {
      'sessionId': sessionId,
      if (format != null) 'format': format,
    });
    return result == null
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(result);
  }

  Future<void> imageCaptureFrameAttachBuffer(int frameId) async {
    await _channel.invokeMethod('imageCaptureFrameAttachBuffer', {
      'frameId': frameId,
    });
  }

  Future<void> imageCaptureFrameDamageBuffer(int frameId, Rect rect) async {
    await _channel.invokeMethod('imageCaptureFrameDamageBuffer', {
      'frameId': frameId,
      'x': rect.left,
      'y': rect.top,
      'width': rect.width,
      'height': rect.height,
    });
  }

  Future<void> imageCaptureFrameCapture(int frameId) async {
    await _channel.invokeMethod('imageCaptureFrameCapture', {
      'frameId': frameId,
    });
  }

  Future<void> imageCaptureFrameDestroy(int frameId) async {
    await _channel.invokeMethod('imageCaptureFrameDestroy', {
      'frameId': frameId,
    });
  }

  Future<Map<String, dynamic>> textInputV3GetState() async {
    final result = await _channel.invokeMethod<Map>('textInputV3GetState');
    return result == null
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(result);
  }

  Future<bool> textInputV3Create() async {
    final result = await _channel.invokeMethod<bool>('textInputV3Create');
    return result ?? false;
  }

  Future<void> textInputV3Enable() async {
    await _channel.invokeMethod('textInputV3Enable');
  }

  Future<void> textInputV3Disable() async {
    await _channel.invokeMethod('textInputV3Disable');
  }

  Future<void> textInputV3SetSurroundingText(
      String text, int cursor, int anchor) async {
    await _channel.invokeMethod('textInputV3SetSurroundingText', {
      'text': text,
      'cursor': cursor,
      'anchor': anchor,
    });
  }

  Future<void> textInputV3SetTextChangeCause(int cause) async {
    await _channel.invokeMethod('textInputV3SetTextChangeCause', {
      'cause': cause,
    });
  }

  Future<void> textInputV3SetContentType(int hint, int purpose) async {
    await _channel.invokeMethod('textInputV3SetContentType', {
      'hint': hint,
      'purpose': purpose,
    });
  }

  Future<void> textInputV3SetCursorRectangle(
      int x, int y, int width, int height) async {
    await _channel.invokeMethod('textInputV3SetCursorRectangle', {
      'x': x,
      'y': y,
      'width': width,
      'height': height,
    });
  }

  Future<void> textInputV3Commit() async {
    await _channel.invokeMethod('textInputV3Commit');
  }

  Future<void> textInputV3SetAvailableActions(List<int> actions) async {
    await _channel.invokeMethod('textInputV3SetAvailableActions', {
      'actions': actions,
    });
  }

  Future<void> textInputV3ShowInputPanel() async {
    await _channel.invokeMethod('textInputV3ShowInputPanel');
  }

  Future<void> textInputV3HideInputPanel() async {
    await _channel.invokeMethod('textInputV3HideInputPanel');
  }

  Future<void> textInputV3Destroy() async {
    await _channel.invokeMethod('textInputV3Destroy');
  }

  Future<void> textInputV3DestroyManager() async {
    await _channel.invokeMethod('textInputV3DestroyManager');
  }

  Future<Map<String, dynamic>> extWorkspaceGetInfo() async {
    final result = await _channel.invokeMethod<Map>('extWorkspaceGetInfo');
    return result == null
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(result);
  }

  Future<void> extWorkspaceCommit() async {
    await _channel.invokeMethod('extWorkspaceCommit');
  }

  Future<void> extWorkspaceStop() async {
    await _channel.invokeMethod('extWorkspaceStop');
  }

  Future<void> extWorkspaceDestroyGroup(int groupId) async {
    await _channel.invokeMethod('extWorkspaceDestroyGroup', {
      'groupId': groupId,
    });
  }

  Future<void> extWorkspaceCreateWorkspace(int groupId, String name) async {
    await _channel.invokeMethod('extWorkspaceCreateWorkspace', {
      'groupId': groupId,
      'name': name,
    });
  }

  Future<void> extWorkspaceDestroyWorkspace(int workspaceId) async {
    await _channel.invokeMethod('extWorkspaceDestroyWorkspace', {
      'workspaceId': workspaceId,
    });
  }

  Future<void> extWorkspaceActivate(int workspaceId) async {
    await _channel.invokeMethod('extWorkspaceActivate', {
      'workspaceId': workspaceId,
    });
  }

  Future<void> extWorkspaceDeactivate(int workspaceId) async {
    await _channel.invokeMethod('extWorkspaceDeactivate', {
      'workspaceId': workspaceId,
    });
  }

  Future<void> extWorkspaceAssign(int workspaceId, int groupId) async {
    await _channel.invokeMethod('extWorkspaceAssign', {
      'workspaceId': workspaceId,
      'groupId': groupId,
    });
  }

  Future<void> extWorkspaceRemove(int workspaceId) async {
    await _channel.invokeMethod('extWorkspaceRemove', {
      'workspaceId': workspaceId,
    });
  }

  Future<Map<String, dynamic>> outputManagementGetInfo() async {
    final result = await _channel.invokeMethod<Map>('outputManagementGetInfo');
    return result == null
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(result);
  }

  Future<void> outputManagementStop() async {
    await _channel.invokeMethod('outputManagementStop');
  }

  Future<void> outputManagementDestroyHead(int headId) async {
    await _channel.invokeMethod('outputManagementDestroyHead', {
      'headId': headId,
    });
  }

  Future<void> outputManagementDestroyMode(int modeId) async {
    await _channel.invokeMethod('outputManagementDestroyMode', {
      'modeId': modeId,
    });
  }

  Future<int> outputManagementCreateConfiguration(int serial) async {
    final result = await _channel.invokeMethod<int>(
        'outputManagementCreateConfiguration', {'serial': serial});
    return result ?? 0;
  }

  Future<int> outputManagementEnableHead(
      int configurationId, int headId) async {
    final result =
        await _channel.invokeMethod<int>('outputManagementEnableHead', {
      'configurationId': configurationId,
      'headId': headId,
    });
    return result ?? 0;
  }

  Future<void> outputManagementDisableHead(
      int configurationId, int headId) async {
    await _channel.invokeMethod('outputManagementDisableHead', {
      'configurationId': configurationId,
      'headId': headId,
    });
  }

  Future<void> outputManagementConfigurationApply(int configurationId) async {
    await _channel.invokeMethod('outputManagementConfigurationApply', {
      'configurationId': configurationId,
    });
  }

  Future<void> outputManagementConfigurationTest(int configurationId) async {
    await _channel.invokeMethod('outputManagementConfigurationTest', {
      'configurationId': configurationId,
    });
  }

  Future<void> outputManagementConfigurationDestroy(int configurationId) async {
    await _channel.invokeMethod('outputManagementConfigurationDestroy', {
      'configurationId': configurationId,
    });
  }

  Future<void> outputManagementConfigurationHeadSetMode(
      int configurationHeadId, int modeId) async {
    await _channel.invokeMethod('outputManagementConfigurationHeadSetMode', {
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
    await _channel.invokeMethod('outputManagementConfigurationHeadSetScale', {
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
    final result = await _channel.invokeMethod<Map>('outputPowerGetInfo');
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
    await _channel.invokeMethod('outputPowerSetMode', {
      'powerId': powerId,
      'mode': mode,
    });
  }

  Future<void> outputPowerDestroy(int powerId) async {
    await _channel.invokeMethod('outputPowerDestroy', {
      'powerId': powerId,
    });
  }

  Future<void> outputPowerDestroyManager() async {
    await _channel.invokeMethod('outputPowerDestroyManager');
  }

  Future<Map<String, dynamic>> primarySelectionGetInfo() async {
    final result = await _channel.invokeMethod<Map>('primarySelectionGetInfo');
    return result == null
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(result);
  }

  Future<void> primarySelectionGetDevice() async {
    await _channel.invokeMethod('primarySelectionGetDevice');
  }

  Future<void> primarySelectionDestroyDevice() async {
    await _channel.invokeMethod('primarySelectionDestroyDevice');
  }

  Future<void> primarySelectionDestroyManager() async {
    await _channel.invokeMethod('primarySelectionDestroyManager');
  }

  Future<int> primarySelectionCreateSource() async {
    final result =
        await _channel.invokeMethod<int>('primarySelectionCreateSource');
    return result ?? 0;
  }

  Future<void> primarySelectionSourceOffer(
      int sourceId, String mimeType) async {
    await _channel.invokeMethod('primarySelectionSourceOffer', {
      'sourceId': sourceId,
      'mimeType': mimeType,
    });
  }

  Future<void> primarySelectionSourceSetData(
      int sourceId, String mimeType, Uint8List bytes) async {
    await _channel.invokeMethod('primarySelectionSourceSetData', {
      'sourceId': sourceId,
      'mimeType': mimeType,
      'bytes': bytes,
    });
  }

  Future<void> primarySelectionSourceDestroy(int sourceId) async {
    await _channel.invokeMethod('primarySelectionSourceDestroy', {
      'sourceId': sourceId,
    });
  }

  Future<void> primarySelectionSetSelection(int? sourceId,
      {required int serial}) async {
    await _channel.invokeMethod('primarySelectionSetSelection', {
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
    await _channel.invokeMethod('primarySelectionOfferDestroy', {
      'offerId': offerId,
    });
  }

  Future<Map<String, dynamic>> extDataControlGetInfo() async {
    final result = await _channel.invokeMethod<Map>('extDataControlGetInfo');
    return result == null
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(result);
  }

  Future<void> extDataControlGetDevice() async {
    await _channel.invokeMethod('extDataControlGetDevice');
  }

  Future<void> extDataControlDestroyDevice() async {
    await _channel.invokeMethod('extDataControlDestroyDevice');
  }

  Future<void> extDataControlDestroyManager() async {
    await _channel.invokeMethod('extDataControlDestroyManager');
  }

  Future<int> extDataControlCreateSource() async {
    final result =
        await _channel.invokeMethod<int>('extDataControlCreateSource');
    return result ?? 0;
  }

  Future<void> extDataControlSourceOffer(int sourceId, String mimeType) async {
    await _channel.invokeMethod('extDataControlSourceOffer', {
      'sourceId': sourceId,
      'mimeType': mimeType,
    });
  }

  Future<void> extDataControlSourceSetData(
      int sourceId, String mimeType, Uint8List bytes) async {
    await _channel.invokeMethod('extDataControlSourceSetData', {
      'sourceId': sourceId,
      'mimeType': mimeType,
      'bytes': bytes,
    });
  }

  Future<void> extDataControlSourceDestroy(int sourceId) async {
    await _channel.invokeMethod('extDataControlSourceDestroy', {
      'sourceId': sourceId,
    });
  }

  Future<void> extDataControlSetSelection(int? sourceId) async {
    await _channel.invokeMethod('extDataControlSetSelection', {
      if (sourceId != null) 'sourceId': sourceId,
    });
  }

  Future<void> extDataControlSetPrimarySelection(int? sourceId) async {
    await _channel.invokeMethod('extDataControlSetPrimarySelection', {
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
    await _channel.invokeMethod('extDataControlOfferDestroy', {
      'offerId': offerId,
    });
  }

  Future<Map<String, dynamic>> pointerWarpGetInfo() async {
    final result = await _channel.invokeMethod<Map>('pointerWarpGetInfo');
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
    await _channel.invokeMethod('pointerWarpWarp', {
      'viewId': viewId,
      'x': x,
      'y': y,
      if (serial != null) 'serial': serial,
    });
  }

  Future<void> pointerWarpDestroy() async {
    await _channel.invokeMethod('pointerWarpDestroy');
  }
}
