import 'dart:async';
import 'dart:typed_data';
import 'dart:ui';
import 'dart:ui' as ui;

import 'bridge.dart';

enum ImageCaptureSourceKind { output, foreignToplevel }

class ImageCaptureSource {
  final int sourceId;
  final ImageCaptureSourceKind kind;
  final int targetId;

  const ImageCaptureSource({
    required this.sourceId,
    required this.kind,
    required this.targetId,
  });

  Future<void> destroy() {
    return ShellBridge.instance.imageCaptureDestroySource(sourceId);
  }
}

class ImageCaptureBufferSize {
  final int sessionId;
  final int width;
  final int height;

  const ImageCaptureBufferSize({
    required this.sessionId,
    required this.width,
    required this.height,
  });
}

class ImageCaptureShmFormat {
  final int sessionId;
  final int format;

  const ImageCaptureShmFormat({
    required this.sessionId,
    required this.format,
  });
}

class ImageCaptureDmabufDevice {
  final int sessionId;
  final Uint8List device;

  const ImageCaptureDmabufDevice({
    required this.sessionId,
    required this.device,
  });
}

class ImageCaptureDmabufFormat {
  final int sessionId;
  final int format;
  final Uint8List modifiers;

  const ImageCaptureDmabufFormat({
    required this.sessionId,
    required this.format,
    required this.modifiers,
  });
}

class ImageCaptureSessionStopped {
  final int sessionId;

  const ImageCaptureSessionStopped({required this.sessionId});
}

class ImageCaptureFrameTransform {
  final int frameId;
  final int transform;

  const ImageCaptureFrameTransform({
    required this.frameId,
    required this.transform,
  });
}

class ImageCaptureFrameDamage {
  final int frameId;
  final int x;
  final int y;
  final int width;
  final int height;

  const ImageCaptureFrameDamage({
    required this.frameId,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
  });
}

class ImageCaptureFramePresentationTime {
  final int frameId;
  final int tvSecHi;
  final int tvSecLo;
  final int tvNsec;

  const ImageCaptureFramePresentationTime({
    required this.frameId,
    required this.tvSecHi,
    required this.tvSecLo,
    required this.tvNsec,
  });
}

class ImageCaptureFrameReady {
  final int frameId;
  final int sessionId;
  final int width;
  final int height;
  final int bufferWidth;
  final int bufferHeight;
  final int stride;
  final int format;
  final String formatName;
  final int transform;
  final int tvSecHi;
  final int tvSecLo;
  final int tvNsec;
  final List<Rect> damage;
  final Uint8List pixels;

  const ImageCaptureFrameReady({
    required this.frameId,
    required this.sessionId,
    required this.width,
    required this.height,
    required this.bufferWidth,
    required this.bufferHeight,
    required this.stride,
    required this.format,
    required this.formatName,
    required this.transform,
    required this.tvSecHi,
    required this.tvSecLo,
    required this.tvNsec,
    required this.damage,
    required this.pixels,
  });

  Future<ui.Image> toImage({int? targetWidth, int? targetHeight}) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(pixels);
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    try {
      descriptor = ui.ImageDescriptor.raw(
        buffer,
        width: width,
        height: height,
        pixelFormat: ui.PixelFormat.rgba8888,
      );
      codec = await descriptor.instantiateCodec(
        targetWidth: targetWidth,
        targetHeight: targetHeight,
      );
      final frame = await codec.getNextFrame();
      return frame.image;
    } finally {
      codec?.dispose();
      descriptor?.dispose();
      buffer.dispose();
    }
  }

  factory ImageCaptureFrameReady.fromMap(Map<dynamic, dynamic> map) {
    final rawDamage = map['damage'] as List? ?? const [];
    return ImageCaptureFrameReady(
      frameId: (map['frameId'] as num?)?.toInt() ?? 0,
      sessionId: (map['sessionId'] as num?)?.toInt() ?? 0,
      width: (map['width'] as num?)?.toInt() ?? 0,
      height: (map['height'] as num?)?.toInt() ?? 0,
      bufferWidth: (map['bufferWidth'] as num?)?.toInt() ?? 0,
      bufferHeight: (map['bufferHeight'] as num?)?.toInt() ?? 0,
      stride: (map['stride'] as num?)?.toInt() ?? 0,
      format: (map['format'] as num?)?.toInt() ?? 0,
      formatName: map['formatName'] as String? ?? 'unknown',
      transform: (map['transform'] as num?)?.toInt() ?? 0,
      tvSecHi: (map['tvSecHi'] as num?)?.toInt() ?? 0,
      tvSecLo: (map['tvSecLo'] as num?)?.toInt() ?? 0,
      tvNsec: (map['tvNsec'] as num?)?.toInt() ?? 0,
      damage: rawDamage.whereType<Map>().map((entry) {
        return Rect.fromLTWH(
          (entry['x'] as num?)?.toDouble() ?? 0,
          (entry['y'] as num?)?.toDouble() ?? 0,
          (entry['width'] as num?)?.toDouble() ?? 0,
          (entry['height'] as num?)?.toDouble() ?? 0,
        );
      }).toList(growable: false),
      pixels: map['pixels'] as Uint8List? ?? Uint8List(0),
    );
  }
}

class ImageCaptureFrameFailed {
  final int frameId;
  final int reason;

  const ImageCaptureFrameFailed({required this.frameId, required this.reason});
}

class ImageCaptureCursorPosition {
  final int cursorSessionId;
  final int x;
  final int y;

  const ImageCaptureCursorPosition({
    required this.cursorSessionId,
    required this.x,
    required this.y,
  });
}

class ImageCaptureManager {
  static final ImageCaptureManager instance = ImageCaptureManager._();

  final List<StreamSubscription<dynamic>> _subscriptions = [];

  void _track(StreamSubscription<dynamic> subscription) {
    _subscriptions.add(subscription);
  }

  final StreamController<ImageCaptureBufferSize> _bufferSizeController =
      StreamController<ImageCaptureBufferSize>.broadcast();
  final StreamController<ImageCaptureShmFormat> _shmFormatController =
      StreamController<ImageCaptureShmFormat>.broadcast();
  final StreamController<ImageCaptureDmabufDevice> _dmabufDeviceController =
      StreamController<ImageCaptureDmabufDevice>.broadcast();
  final StreamController<ImageCaptureDmabufFormat> _dmabufFormatController =
      StreamController<ImageCaptureDmabufFormat>.broadcast();
  final StreamController<int> _sessionDoneController =
      StreamController<int>.broadcast();
  final StreamController<ImageCaptureSessionStopped> _sessionStoppedController =
      StreamController<ImageCaptureSessionStopped>.broadcast();
  final StreamController<ImageCaptureFrameTransform> _frameTransformController =
      StreamController<ImageCaptureFrameTransform>.broadcast();
  final StreamController<ImageCaptureFrameDamage> _frameDamageController =
      StreamController<ImageCaptureFrameDamage>.broadcast();
  final StreamController<ImageCaptureFramePresentationTime>
      _framePresentationController =
      StreamController<ImageCaptureFramePresentationTime>.broadcast();
  final StreamController<ImageCaptureFrameReady> _frameReadyController =
      StreamController<ImageCaptureFrameReady>.broadcast();
  final StreamController<ImageCaptureFrameFailed> _frameFailedController =
      StreamController<ImageCaptureFrameFailed>.broadcast();
  final StreamController<int> _cursorEnterController =
      StreamController<int>.broadcast();
  final StreamController<int> _cursorLeaveController =
      StreamController<int>.broadcast();
  final StreamController<ImageCaptureCursorPosition> _cursorPositionController =
      StreamController<ImageCaptureCursorPosition>.broadcast();
  final StreamController<ImageCaptureCursorPosition> _cursorHotspotController =
      StreamController<ImageCaptureCursorPosition>.broadcast();

  bool _captureSupported = false;
  bool _outputSourceSupported = false;
  bool _toplevelSourceSupported = false;
  bool _initialized = false;

  ImageCaptureManager._() {
    final bridge = ShellBridge.instance;
    _track(bridge.onEventNamed('imageCapture.bufferSize').listen((event) {
      final data = event.data ?? const <String, dynamic>{};
      _bufferSizeController.add(ImageCaptureBufferSize(
        sessionId: (data['sessionId'] as num?)?.toInt() ?? 0,
        width: (data['width'] as num?)?.toInt() ?? 0,
        height: (data['height'] as num?)?.toInt() ?? 0,
      ));
    }));
    _track(bridge.onEventNamed('imageCapture.shmFormat').listen((event) {
      final data = event.data ?? const <String, dynamic>{};
      _shmFormatController.add(ImageCaptureShmFormat(
        sessionId: (data['sessionId'] as num?)?.toInt() ?? 0,
        format: (data['format'] as num?)?.toInt() ?? 0,
      ));
    }));
    _track(bridge.onEventNamed('imageCapture.dmabufDevice').listen((event) {
      final data = event.data ?? const <String, dynamic>{};
      _dmabufDeviceController.add(ImageCaptureDmabufDevice(
        sessionId: (data['sessionId'] as num?)?.toInt() ?? 0,
        device: data['device'] as Uint8List? ?? Uint8List(0),
      ));
    }));
    _track(bridge.onEventNamed('imageCapture.dmabufFormat').listen((event) {
      final data = event.data ?? const <String, dynamic>{};
      _dmabufFormatController.add(ImageCaptureDmabufFormat(
        sessionId: (data['sessionId'] as num?)?.toInt() ?? 0,
        format: (data['format'] as num?)?.toInt() ?? 0,
        modifiers: data['modifiers'] as Uint8List? ?? Uint8List(0),
      ));
    }));
    _track(bridge.onEventNamed('imageCapture.sessionDone').listen((event) {
      final data = event.data ?? const <String, dynamic>{};
      _sessionDoneController.add((data['sessionId'] as num?)?.toInt() ?? 0);
    }));
    _track(bridge.onEventNamed('imageCapture.sessionStopped').listen((event) {
      final data = event.data ?? const <String, dynamic>{};
      _sessionStoppedController.add(ImageCaptureSessionStopped(
        sessionId: (data['sessionId'] as num?)?.toInt() ?? 0,
      ));
    }));
    _track(bridge.onEventNamed('imageCapture.frameTransform').listen((event) {
      final data = event.data ?? const <String, dynamic>{};
      _frameTransformController.add(ImageCaptureFrameTransform(
        frameId: (data['frameId'] as num?)?.toInt() ?? 0,
        transform: (data['transform'] as num?)?.toInt() ?? 0,
      ));
    }));
    _track(bridge.onEventNamed('imageCapture.frameDamage').listen((event) {
      final data = event.data ?? const <String, dynamic>{};
      _frameDamageController.add(ImageCaptureFrameDamage(
        frameId: (data['frameId'] as num?)?.toInt() ?? 0,
        x: (data['x'] as num?)?.toInt() ?? 0,
        y: (data['y'] as num?)?.toInt() ?? 0,
        width: (data['width'] as num?)?.toInt() ?? 0,
        height: (data['height'] as num?)?.toInt() ?? 0,
      ));
    }));
    _track(bridge
        .onEventNamed('imageCapture.framePresentationTime')
        .listen((event) {
      final data = event.data ?? const <String, dynamic>{};
      _framePresentationController.add(ImageCaptureFramePresentationTime(
        frameId: (data['frameId'] as num?)?.toInt() ?? 0,
        tvSecHi: (data['tvSecHi'] as num?)?.toInt() ?? 0,
        tvSecLo: (data['tvSecLo'] as num?)?.toInt() ?? 0,
        tvNsec: (data['tvNsec'] as num?)?.toInt() ?? 0,
      ));
    }));
    _track(bridge.onEventNamed('imageCapture.frameReady').listen((event) {
      _frameReadyController.add(ImageCaptureFrameReady.fromMap(
          event.data ?? const <String, dynamic>{}));
    }));
    _track(bridge.onEventNamed('imageCapture.frameFailed').listen((event) {
      final data = event.data ?? const <String, dynamic>{};
      _frameFailedController.add(ImageCaptureFrameFailed(
        frameId: (data['frameId'] as num?)?.toInt() ?? 0,
        reason: (data['reason'] as num?)?.toInt() ?? 0,
      ));
    }));
    _track(bridge.onEventNamed('imageCapture.cursorEnter').listen((event) {
      _cursorEnterController
          .add((event.data?['cursorSessionId'] as num?)?.toInt() ?? 0);
    }));
    _track(bridge.onEventNamed('imageCapture.cursorLeave').listen((event) {
      _cursorLeaveController
          .add((event.data?['cursorSessionId'] as num?)?.toInt() ?? 0);
    }));
    _track(bridge.onEventNamed('imageCapture.cursorPosition').listen((event) {
      final data = event.data ?? const <String, dynamic>{};
      _cursorPositionController.add(ImageCaptureCursorPosition(
        cursorSessionId: (data['cursorSessionId'] as num?)?.toInt() ?? 0,
        x: (data['x'] as num?)?.toInt() ?? 0,
        y: (data['y'] as num?)?.toInt() ?? 0,
      ));
    }));
    _track(bridge.onEventNamed('imageCapture.cursorHotspot').listen((event) {
      final data = event.data ?? const <String, dynamic>{};
      _cursorHotspotController.add(ImageCaptureCursorPosition(
        cursorSessionId: (data['cursorSessionId'] as num?)?.toInt() ?? 0,
        x: (data['x'] as num?)?.toInt() ?? 0,
        y: (data['y'] as num?)?.toInt() ?? 0,
      ));
    }));
    unawaited(refresh());
  }

  bool get captureSupported => _captureSupported;
  bool get outputSourceSupported => _outputSourceSupported;
  bool get toplevelSourceSupported => _toplevelSourceSupported;
  bool get isInitialized => _initialized;

  Future<void> refresh() async {
    final info = await ShellBridge.instance.imageCaptureGetInfo();
    _captureSupported = info['captureSupported'] as bool? ?? false;
    _outputSourceSupported = info['outputSourceSupported'] as bool? ?? false;
    _toplevelSourceSupported =
        info['toplevelSourceSupported'] as bool? ?? false;
    _initialized = true;
  }

  Future<ImageCaptureSource?> createOutputSource(int outputId) async {
    if (!_initialized) await refresh();
    if (!_outputSourceSupported) return null;
    final id =
        await ShellBridge.instance.imageCaptureCreateOutputSource(outputId);
    if (id == 0) return null;
    return ImageCaptureSource(
      sourceId: id,
      kind: ImageCaptureSourceKind.output,
      targetId: outputId,
    );
  }

  Future<ImageCaptureSource?> createToplevelSource(int handleId) async {
    if (!_initialized) await refresh();
    if (!_toplevelSourceSupported) return null;
    final id =
        await ShellBridge.instance.imageCaptureCreateToplevelSource(handleId);
    if (id == 0) return null;
    return ImageCaptureSource(
      sourceId: id,
      kind: ImageCaptureSourceKind.foreignToplevel,
      targetId: handleId,
    );
  }

  Future<ImageCaptureSession?> createSession(
    ImageCaptureSource source, {
    bool paintCursors = false,
    int? options,
  }) async {
    if (!_initialized) await refresh();
    if (!_captureSupported) return null;
    final id = await ShellBridge.instance.imageCaptureCreateSession(
      source.sourceId,
      paintCursors: paintCursors,
      options: options,
    );
    if (id == 0) return null;
    return ImageCaptureSession._(id, source.sourceId, this);
  }

  Future<CursorCaptureSession?> createPointerCursorSession(
      ImageCaptureSource source) async {
    if (!_initialized) await refresh();
    if (!_captureSupported) return null;
    final id = await ShellBridge.instance
        .imageCaptureCreatePointerCursorSession(source.sourceId);
    if (id == 0) return null;
    return CursorCaptureSession._(id, source.sourceId, this);
  }

  ImageCaptureSession sessionFromId(int sessionId, int sourceId) {
    return ImageCaptureSession._(sessionId, sourceId, this);
  }

  Future<void> destroyManager() async {
    await ShellBridge.instance.imageCaptureDestroyManager();
  }

  Future<void> destroyOutputSourceManager() async {
    await ShellBridge.instance.imageCaptureDestroyOutputSourceManager();
    _outputSourceSupported = false;
  }

  Future<void> destroyToplevelSourceManager() async {
    await ShellBridge.instance.imageCaptureDestroyToplevelSourceManager();
    _toplevelSourceSupported = false;
  }

  Future<ImageCaptureFrameReady?> captureToplevel(
    int handleId, {
    bool paintCursors = false,
    int? options,
    int? maxWidth,
    int? maxHeight,
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final source = await createToplevelSource(handleId);
    if (source == null) return null;
    try {
      return await _captureSource(
        source,
        paintCursors: paintCursors,
        options: options,
        maxWidth: maxWidth,
        maxHeight: maxHeight,
        timeout: timeout,
      );
    } finally {
      await source.destroy();
    }
  }

  Future<ImageCaptureFrameReady?> captureOutput(
    int outputId, {
    bool paintCursors = false,
    int? options,
    int? maxWidth,
    int? maxHeight,
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final source = await createOutputSource(outputId);
    if (source == null) return null;
    try {
      return await _captureSource(
        source,
        paintCursors: paintCursors,
        options: options,
        maxWidth: maxWidth,
        maxHeight: maxHeight,
        timeout: timeout,
      );
    } finally {
      await source.destroy();
    }
  }

  Future<ImageCaptureFrameReady?> _captureSource(
    ImageCaptureSource source, {
    required bool paintCursors,
    required int? options,
    required int? maxWidth,
    required int? maxHeight,
    required Duration timeout,
  }) async {
    final session = await createSession(
      source,
      paintCursors: paintCursors,
      options: options,
    );
    if (session == null) return null;
    try {
      await session.waitForDone(timeout: timeout);
      final frame = await session.createFrame(
        maxWidth: maxWidth,
        maxHeight: maxHeight,
      );
      if (frame == null) return null;
      final readyCompleter = Completer<ImageCaptureFrameReady>();
      final readySubscription = frame.onReady.listen((event) {
        if (!readyCompleter.isCompleted) readyCompleter.complete(event);
      });
      final failedSubscription = frame.onFailed.listen((event) {
        if (!readyCompleter.isCompleted) {
          readyCompleter.completeError(
              StateError('Image capture failed with reason ${event.reason}'));
        }
      });
      try {
        await frame.damageBuffer(
          Rect.fromLTWH(0, 0, frame.width.toDouble(), frame.height.toDouble()),
        );
        await frame.capture();
        return await readyCompleter.future.timeout(timeout);
      } finally {
        await readySubscription.cancel();
        await failedSubscription.cancel();
        await frame.destroy();
      }
    } finally {
      await session.destroy();
    }
  }

  Future<void> dispose() async {
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    await _bufferSizeController.close();
    await _shmFormatController.close();
    await _dmabufDeviceController.close();
    await _dmabufFormatController.close();
    await _sessionDoneController.close();
    await _sessionStoppedController.close();
    await _frameTransformController.close();
    await _frameDamageController.close();
    await _framePresentationController.close();
    await _frameReadyController.close();
    await _frameFailedController.close();
    await _cursorEnterController.close();
    await _cursorLeaveController.close();
    await _cursorPositionController.close();
    await _cursorHotspotController.close();
  }
}

class ImageCaptureSession {
  final int sessionId;
  final int sourceId;
  final ImageCaptureManager _manager;

  final StreamController<ImageCaptureBufferSize> _bufferSizeController =
      StreamController<ImageCaptureBufferSize>.broadcast();
  final StreamController<ImageCaptureShmFormat> _shmFormatController =
      StreamController<ImageCaptureShmFormat>.broadcast();
  final StreamController<ImageCaptureDmabufDevice> _dmabufDeviceController =
      StreamController<ImageCaptureDmabufDevice>.broadcast();
  final StreamController<ImageCaptureDmabufFormat> _dmabufFormatController =
      StreamController<ImageCaptureDmabufFormat>.broadcast();
  final StreamController<void> _doneController =
      StreamController<void>.broadcast();
  final StreamController<void> _stoppedController =
      StreamController<void>.broadcast();

  final List<StreamSubscription<dynamic>> _subscriptions = [];

  int width = 0;
  int height = 0;
  final List<int> shmFormats = [];
  final List<ImageCaptureDmabufFormat> dmabufFormats = [];
  Uint8List? dmabufDevice;
  bool isDone = false;
  bool isStopped = false;

  ImageCaptureSession._(this.sessionId, this.sourceId, this._manager) {
    _subscriptions.add(_manager._bufferSizeController.stream
        .where((e) => e.sessionId == sessionId)
        .listen((event) {
      width = event.width;
      height = event.height;
      _bufferSizeController.add(event);
    }));
    _subscriptions.add(_manager._shmFormatController.stream
        .where((e) => e.sessionId == sessionId)
        .listen((event) {
      if (!shmFormats.contains(event.format)) shmFormats.add(event.format);
      _shmFormatController.add(event);
    }));
    _subscriptions.add(_manager._dmabufDeviceController.stream
        .where((e) => e.sessionId == sessionId)
        .listen((event) {
      dmabufDevice = event.device;
      _dmabufDeviceController.add(event);
    }));
    _subscriptions.add(_manager._dmabufFormatController.stream
        .where((e) => e.sessionId == sessionId)
        .listen((event) {
      dmabufFormats.add(event);
      _dmabufFormatController.add(event);
    }));
    _subscriptions.add(_manager._sessionDoneController.stream
        .where((id) => id == sessionId)
        .listen((_) {
      isDone = true;
      _doneController.add(null);
    }));
    _subscriptions.add(_manager._sessionStoppedController.stream
        .where((e) => e.sessionId == sessionId)
        .listen((event) {
      isStopped = true;
      _stoppedController.add(null);
    }));
  }

  Stream<ImageCaptureBufferSize> get onBufferSize =>
      _bufferSizeController.stream;
  Stream<ImageCaptureShmFormat> get onShmFormat => _shmFormatController.stream;
  Stream<ImageCaptureDmabufDevice> get onDmabufDevice =>
      _dmabufDeviceController.stream;
  Stream<ImageCaptureDmabufFormat> get onDmabufFormat =>
      _dmabufFormatController.stream;
  Stream<void> get onDone => _doneController.stream;
  Stream<void> get onStopped => _stoppedController.stream;

  Future<void> refresh() async {
    final info =
        await ShellBridge.instance.imageCaptureSessionGetInfo(sessionId);
    width = (info['width'] as num?)?.toInt() ?? width;
    height = (info['height'] as num?)?.toInt() ?? height;
    isDone = info['done'] as bool? ?? isDone;
    isStopped = info['stopped'] as bool? ?? isStopped;
    final rawDevice = info['dmabufDevice'];
    if (rawDevice is Uint8List) dmabufDevice = rawDevice;
    final rawShm = info['shmFormats'] as List? ?? const [];
    shmFormats.clear();
    for (final value in rawShm.whereType<num>()) {
      final format = value.toInt();
      if (!shmFormats.contains(format)) shmFormats.add(format);
    }
    final rawDmabuf = info['dmabufFormats'] as List? ?? const [];
    dmabufFormats.clear();
    for (final entry in rawDmabuf.whereType<Map>()) {
      dmabufFormats.add(ImageCaptureDmabufFormat(
        sessionId: sessionId,
        format: (entry['format'] as num?)?.toInt() ?? 0,
        modifiers: entry['modifiers'] as Uint8List? ?? Uint8List(0),
      ));
    }
  }

  Future<void> waitForDone(
      {Duration timeout = const Duration(seconds: 10)}) async {
    if (isDone) return;
    final completer = Completer<void>();
    final subscription = _doneController.stream.listen((_) {
      if (!completer.isCompleted) completer.complete();
    });
    try {
      await refresh();
      if (isDone && !completer.isCompleted) completer.complete();
      await completer.future.timeout(timeout);
    } finally {
      await subscription.cancel();
    }
  }

  Future<ImageCaptureFrame?> createFrame({
    int? format,
    int? maxWidth,
    int? maxHeight,
  }) async {
    final info = await ShellBridge.instance.imageCaptureFrameCreate(
      sessionId,
      format: format,
      maxWidth: maxWidth,
      maxHeight: maxHeight,
    );
    final frameId = (info['frameId'] as num?)?.toInt() ?? 0;
    if (frameId == 0) return null;
    return ImageCaptureFrame._(frameId, sessionId, info, _manager);
  }

  Future<void> destroy() async {
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    await _bufferSizeController.close();
    await _shmFormatController.close();
    await _dmabufDeviceController.close();
    await _dmabufFormatController.close();
    await _doneController.close();
    await _stoppedController.close();
    await ShellBridge.instance.imageCaptureDestroySession(sessionId);
  }
}

class ImageCaptureFrame {
  final int frameId;
  final int sessionId;
  final int width;
  final int height;
  final int stride;
  final int format;
  final String formatName;
  final ImageCaptureManager _manager;

  final StreamController<ImageCaptureFrameTransform> _transformController =
      StreamController<ImageCaptureFrameTransform>.broadcast();
  final StreamController<ImageCaptureFrameDamage> _damageController =
      StreamController<ImageCaptureFrameDamage>.broadcast();
  final StreamController<ImageCaptureFramePresentationTime>
      _presentationController =
      StreamController<ImageCaptureFramePresentationTime>.broadcast();
  final StreamController<ImageCaptureFrameReady> _readyController =
      StreamController<ImageCaptureFrameReady>.broadcast();
  final StreamController<ImageCaptureFrameFailed> _failedController =
      StreamController<ImageCaptureFrameFailed>.broadcast();

  final List<StreamSubscription<dynamic>> _subscriptions = [];

  ImageCaptureFrame._(
    this.frameId,
    this.sessionId,
    Map<String, dynamic> info,
    this._manager,
  )   : width = (info['width'] as num?)?.toInt() ?? 0,
        height = (info['height'] as num?)?.toInt() ?? 0,
        stride = (info['stride'] as num?)?.toInt() ?? 0,
        format = (info['format'] as num?)?.toInt() ?? 0,
        formatName = info['formatName'] as String? ?? 'unknown' {
    _subscriptions.add(_manager._frameTransformController.stream
        .where((e) => e.frameId == frameId)
        .listen(_transformController.add));
    _subscriptions.add(_manager._frameDamageController.stream
        .where((e) => e.frameId == frameId)
        .listen(_damageController.add));
    _subscriptions.add(_manager._framePresentationController.stream
        .where((e) => e.frameId == frameId)
        .listen(_presentationController.add));
    _subscriptions.add(_manager._frameReadyController.stream
        .where((e) => e.frameId == frameId)
        .listen(_readyController.add));
    _subscriptions.add(_manager._frameFailedController.stream
        .where((e) => e.frameId == frameId)
        .listen(_failedController.add));
  }

  Stream<ImageCaptureFrameTransform> get onTransform =>
      _transformController.stream;
  Stream<ImageCaptureFrameDamage> get onDamage => _damageController.stream;
  Stream<ImageCaptureFramePresentationTime> get onPresentationTime =>
      _presentationController.stream;
  Stream<ImageCaptureFrameReady> get onReady => _readyController.stream;
  Stream<ImageCaptureFrameFailed> get onFailed => _failedController.stream;

  Future<void> attachBuffer() {
    return ShellBridge.instance.imageCaptureFrameAttachBuffer(frameId);
  }

  Future<void> damageBuffer(Rect rect) {
    return ShellBridge.instance.imageCaptureFrameDamageBuffer(frameId, rect);
  }

  Future<void> capture() {
    return ShellBridge.instance.imageCaptureFrameCapture(frameId);
  }

  Future<void> destroy() async {
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    await _transformController.close();
    await _damageController.close();
    await _presentationController.close();
    await _readyController.close();
    await _failedController.close();
    await ShellBridge.instance.imageCaptureFrameDestroy(frameId);
  }
}

class CursorCaptureSession {
  final int cursorSessionId;
  final int sourceId;
  final ImageCaptureManager _manager;

  final StreamController<void> _enterController =
      StreamController<void>.broadcast();
  final StreamController<void> _leaveController =
      StreamController<void>.broadcast();
  final StreamController<ImageCaptureCursorPosition> _positionController =
      StreamController<ImageCaptureCursorPosition>.broadcast();
  final StreamController<ImageCaptureCursorPosition> _hotspotController =
      StreamController<ImageCaptureCursorPosition>.broadcast();

  final List<StreamSubscription<dynamic>> _subscriptions = [];

  bool isEntered = false;
  int x = 0;
  int y = 0;
  int hotspotX = 0;
  int hotspotY = 0;

  CursorCaptureSession._(this.cursorSessionId, this.sourceId, this._manager) {
    _subscriptions.add(_manager._cursorEnterController.stream
        .where((id) => id == cursorSessionId)
        .listen((_) {
      isEntered = true;
      _enterController.add(null);
    }));
    _subscriptions.add(_manager._cursorLeaveController.stream
        .where((id) => id == cursorSessionId)
        .listen((_) {
      isEntered = false;
      _leaveController.add(null);
    }));
    _subscriptions.add(_manager._cursorPositionController.stream
        .where((e) => e.cursorSessionId == cursorSessionId)
        .listen((event) {
      x = event.x;
      y = event.y;
      _positionController.add(event);
    }));
    _subscriptions.add(_manager._cursorHotspotController.stream
        .where((e) => e.cursorSessionId == cursorSessionId)
        .listen((event) {
      hotspotX = event.x;
      hotspotY = event.y;
      _hotspotController.add(event);
    }));
  }

  Stream<void> get onEnter => _enterController.stream;
  Stream<void> get onLeave => _leaveController.stream;
  Stream<ImageCaptureCursorPosition> get onPosition =>
      _positionController.stream;
  Stream<ImageCaptureCursorPosition> get onHotspot => _hotspotController.stream;

  Future<ImageCaptureSession?> getCaptureSession() async {
    final id = await ShellBridge.instance
        .imageCaptureCursorSessionGetSession(cursorSessionId);
    if (id == 0) return null;
    return _manager.sessionFromId(id, sourceId);
  }

  Future<void> destroy() async {
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    await _enterController.close();
    await _leaveController.close();
    await _positionController.close();
    await _hotspotController.close();
    await ShellBridge.instance
        .imageCaptureDestroyCursorSession(cursorSessionId);
  }
}
