import 'dart:async';
import 'dart:ui';
import 'package:flutter/widgets.dart';
import 'blur_region.dart';
import 'bridge.dart';
import 'input_region.dart';

class WindowSurface extends StatefulWidget {
  final String title;
  final String appId;
  final Size initialSize;
  final Size? minSize;
  final Size? maxSize;
  final bool decorated;
  final bool backgroundBlur;
  final VoidCallback? onCloseRequested;
  final Widget child;

  const WindowSurface({
    super.key,
    this.title = 'Window',
    this.appId = 'shellhost-window',
    this.initialSize = const Size(800, 600),
    this.minSize,
    this.maxSize,
    this.decorated = true,
    this.backgroundBlur = false,
    this.onCloseRequested,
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
