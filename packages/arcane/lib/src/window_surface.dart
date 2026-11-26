import 'dart:async';
import 'dart:ui';
import 'package:flutter/widgets.dart';
import 'blur_region.dart';
import 'bridge.dart';
import 'input_region.dart';

enum WlResizeEdge {
  none(0),
  top(1),
  bottom(2),
  left(3),
  topLeft(4),
  bottomLeft(5),
  right(6),
  topRight(7),
  bottomRight(8);

  final int value;
  const WlResizeEdge(this.value);
}

class WindowConfigureEvent {
  final int viewId;
  final int serial;
  final int? newWidth;
  final int? newHeight;
  final Size? suggestedBounds;
  final String decorationMode;
  final int stateBits;
  final int capabilitiesBits;
  final bool maximized;
  final bool fullscreen;
  final bool resizing;
  final bool tiled;
  final bool activated;
  final bool tiledLeft;
  final bool tiledRight;
  final bool tiledTop;
  final bool tiledBottom;

  const WindowConfigureEvent({
    required this.viewId,
    required this.serial,
    required this.newWidth,
    required this.newHeight,
    required this.suggestedBounds,
    required this.decorationMode,
    required this.stateBits,
    required this.capabilitiesBits,
    required this.maximized,
    required this.fullscreen,
    required this.resizing,
    required this.tiled,
    required this.activated,
    required this.tiledLeft,
    required this.tiledRight,
    required this.tiledTop,
    required this.tiledBottom,
  });
}

class WindowSurfaceController {
  int? _viewId;

  int? get viewId => _viewId;

  void attach(int viewId) => _viewId = viewId;
  void detach() => _viewId = null;

  void dispose() => detach();

  Future<void> setTitle(String title) async {
    final id = _viewId;
    if (id == null) return;
    await ShellBridge.instance.updateWindow(id, {'title': title});
  }

  Future<void> setAppId(String appId) async {
    final id = _viewId;
    if (id == null) return;
    await ShellBridge.instance.updateWindow(id, {'appId': appId});
  }

  Future<void> setMinSize(Size? size) async {
    final id = _viewId;
    if (id == null) return;
    await ShellBridge.instance.updateWindow(id, {
      if (size != null) 'minWidth': size.width,
      if (size != null) 'minHeight': size.height,
    });
  }

  Future<void> setMaxSize(Size? size) async {
    final id = _viewId;
    if (id == null) return;
    await ShellBridge.instance.updateWindow(id, {
      if (size != null) 'maxWidth': size.width,
      if (size != null) 'maxHeight': size.height,
    });
  }

  Future<void> setParent(int? parentViewId) async {
    final id = _viewId;
    if (id == null) return;
    await ShellBridge.instance.windowSetParent(id, parentViewId: parentViewId);
  }

  Future<void> showWindowMenu(Offset position, {int? serial}) async {
    final id = _viewId;
    if (id == null) return;
    await ShellBridge.instance.windowShowWindowMenu(
      id,
      position.dx.round(),
      position.dy.round(),
      serial: serial,
    );
  }

  Future<void> move({int? serial}) async {
    final id = _viewId;
    if (id == null) return;
    await ShellBridge.instance.windowMove(id, serial: serial);
  }

  Future<void> resize(WlResizeEdge edge, {int? serial}) async {
    final id = _viewId;
    if (id == null) return;
    await ShellBridge.instance.windowResize(id, edge.value, serial: serial);
  }

  Future<void> setMaximized() async {
    final id = _viewId;
    if (id == null) return;
    await ShellBridge.instance.windowSetMaximized(id);
  }

  Future<void> unsetMaximized() async {
    final id = _viewId;
    if (id == null) return;
    await ShellBridge.instance.windowUnsetMaximized(id);
  }

  Future<void> setMinimized() async {
    final id = _viewId;
    if (id == null) return;
    await ShellBridge.instance.windowSetMinimized(id);
  }

  Future<void> setFullscreen({int? outputId}) async {
    final id = _viewId;
    if (id == null) return;
    await ShellBridge.instance.windowSetFullscreen(id, outputId: outputId);
  }

  Future<void> unsetFullscreen() async {
    final id = _viewId;
    if (id == null) return;
    await ShellBridge.instance.windowUnsetFullscreen(id);
  }

  Future<void> setGeometry(Rect rect) async {
    final id = _viewId;
    if (id == null) return;
    await ShellBridge.instance.windowSetGeometry(id, rect);
  }

  Future<void> requestDecorationMode(String? mode) async {
    final id = _viewId;
    if (id == null) return;
    await ShellBridge.instance.windowRequestDecorationMode(id, mode);
  }

  Stream<WindowConfigureEvent> get onConfigure => ShellBridge.instance
          .onEventNamed('window.configure')
          .where((event) => (event.data?['viewId'] as num?)?.toInt() == _viewId)
          .map((event) {
        final data = event.data ?? const <String, dynamic>{};
        final bounds = data['suggestedBounds'] as Map?;
        return WindowConfigureEvent(
          viewId: (data['viewId'] as num?)?.toInt() ?? 0,
          serial: (data['serial'] as num?)?.toInt() ?? 0,
          newWidth: (data['newWidth'] as num?)?.toInt(),
          newHeight: (data['newHeight'] as num?)?.toInt(),
          suggestedBounds: bounds == null
              ? null
              : Size(
                  (bounds['width'] as num?)?.toDouble() ?? 0,
                  (bounds['height'] as num?)?.toDouble() ?? 0,
                ),
          decorationMode: data['decorationMode'] as String? ?? 'client',
          stateBits: (data['stateBits'] as num?)?.toInt() ?? 0,
          capabilitiesBits: (data['capabilitiesBits'] as num?)?.toInt() ?? 0,
          maximized: data['maximized'] as bool? ?? false,
          fullscreen: data['fullscreen'] as bool? ?? false,
          resizing: data['resizing'] as bool? ?? false,
          tiled: data['tiled'] as bool? ?? false,
          activated: data['activated'] as bool? ?? false,
          tiledLeft: data['tiledLeft'] as bool? ?? false,
          tiledRight: data['tiledRight'] as bool? ?? false,
          tiledTop: data['tiledTop'] as bool? ?? false,
          tiledBottom: data['tiledBottom'] as bool? ?? false,
        );
      });

  Stream<void> get onCloseRequested =>
      ShellBridge.instance.onWindowCloseRequested
          .where((viewId) => viewId == _viewId)
          .map((_) {});
}

class WindowSurface extends StatefulWidget {
  final String title;
  final String appId;
  final Size initialSize;
  final Size? minSize;
  final Size? maxSize;
  final bool decorated;
  final bool backgroundBlur;
  final VoidCallback? onCloseRequested;
  final WindowSurfaceController? controller;
  final Widget child;

  const WindowSurface({
    super.key,
    this.title = 'Window',
    this.appId = 'arcane-window',
    this.initialSize = const Size(800, 600),
    this.minSize,
    this.maxSize,
    this.decorated = true,
    this.backgroundBlur = false,
    this.onCloseRequested,
    this.controller,
    required this.child,
  });

  @override
  State<WindowSurface> createState() => _WindowSurfaceState();
}

class _WindowSurfaceState extends State<WindowSurface> {
  int? _viewId;
  FlutterView? _view;
  InputRegionRegistry? _registry;
  BlurRegionRegistry? _blurRegistry;
  StreamSubscription<int>? _closeSub;

  Map<String, dynamic> _makeConfig() => {
        'title': widget.title,
        'appId': widget.appId,
        'width': widget.initialSize.width,
        'height': widget.initialSize.height,
        'minWidth': widget.minSize?.width,
        'minHeight': widget.minSize?.height,
        'maxWidth': widget.maxSize?.width,
        'maxHeight': widget.maxSize?.height,
        'decorated': widget.decorated,
      };

  @override
  void initState() {
    super.initState();
    _createWindow();
    _closeSub = ShellBridge.instance.onWindowCloseRequested.listen((viewId) {
      if (viewId == _viewId) {
        widget.onCloseRequested?.call();
      }
    });
  }

  Future<void> _createWindow() async {
    final viewId = await ShellBridge.instance.createWindow(_makeConfig());
    if (!mounted) {
      ShellBridge.instance.destroySurface(viewId);
      return;
    }

    _viewId = viewId;
    widget.controller?.attach(viewId);
    _registry = InputRegionRegistry(viewId)..captureAllInput = true;
    _blurRegistry = BlurRegionRegistry(viewId)
      ..backgroundBlur = widget.backgroundBlur;
    _resolveView();
  }

  void _resolveView() {
    if (_viewId == null) return;
    final view = PlatformDispatcher.instance.view(id: _viewId!);
    if (view != null) {
      if (mounted) {
        setState(() {
          _view = view;
        });
      }
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _view == null) {
          _resolveView();
        }
      });
    }
  }

  @override
  void didUpdateWidget(WindowSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_viewId != null) {
      if (oldWidget.backgroundBlur != widget.backgroundBlur) {
        _blurRegistry?.backgroundBlur = widget.backgroundBlur;
      }
      if (oldWidget.title != widget.title ||
          oldWidget.appId != widget.appId ||
          oldWidget.decorated != widget.decorated ||
          oldWidget.minSize != widget.minSize ||
          oldWidget.maxSize != widget.maxSize) {
        ShellBridge.instance.updateWindow(_viewId!, _makeConfig());
      }
    }
  }

  @override
  void dispose() {
    _closeSub?.cancel();
    widget.controller?.detach();
    if (_viewId != null) {
      ShellBridge.instance.destroySurface(_viewId!);
    }
    _registry?.dispose();
    _blurRegistry?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_view == null || _registry == null || _blurRegistry == null) {
      return const ViewCollection(views: []);
    }

    return View(
      view: _view!,
      child: BlurRegionScope(
        registry: _blurRegistry!,
        child: InputRegionScope(
          registry: _registry!,
          child: widget.child,
        ),
      ),
    );
  }
}
