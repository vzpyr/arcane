import 'dart:ui';
import 'package:flutter/widgets.dart';
import 'blur_region.dart';
import 'bridge.dart';
import 'input_region.dart';
import 'types.dart';

class LayerSurface extends StatefulWidget {
  final WlOutput? output;
  final WlLayer layer;
  final String namespace;
  final WlEdges anchor;
  final Size? size;
  final int exclusiveZone;
  final EdgeInsets margin;
  final WlKeyboardInteractivity keyboardInteractivity;
  final bool captureAllInput;
  final bool backgroundBlur;
  final Widget child;

  const LayerSurface({
    super.key,
    this.output,
    this.layer = WlLayer.top,
    this.namespace = 'arcane-layer',
    this.anchor = const WlEdges.all(),
    this.size,
    this.exclusiveZone = 0,
    this.margin = EdgeInsets.zero,
    this.keyboardInteractivity = WlKeyboardInteractivity.none,
    this.captureAllInput = true,
    this.backgroundBlur = false,
    required this.child,
  });

  @override
  State<LayerSurface> createState() => _LayerSurfaceState();
}

class _LayerSurfaceState extends State<LayerSurface>
    with WidgetsBindingObserver {
  int? _viewId;
  FlutterView? _view;
  InputRegionRegistry? _registry;
  BlurRegionRegistry? _blurRegistry;
  int _generation = 0;

  Map<String, dynamic> _makeConfig() => {
        'output': widget.output?.id,
        'layer': widget.layer.index,
        'namespace': widget.namespace,
        'anchor': widget.anchor.toMap(),
        'width': widget.size?.width ?? 0.0,
        'height': widget.size?.height ?? 0.0,
        'exclusiveZone': widget.exclusiveZone,
        'margin': {
          'top': widget.margin.top,
          'bottom': widget.margin.bottom,
          'left': widget.margin.left,
          'right': widget.margin.right,
        },
        'keyboardInteractivity': widget.keyboardInteractivity.index,
      };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _createSurface();
  }

  @override
  void didChangeMetrics() {
    if (_view == null && _viewId != null) {
      _resolveView();
    }
  }

  Future<void> _createSurface() async {
    final generation = ++_generation;
    final viewId = await ShellBridge.instance.createLayerSurface(_makeConfig());
    debugPrint('LayerSurface._createSurface viewId=$viewId');
    if (!mounted || generation != _generation) {
      ShellBridge.instance.destroySurface(viewId);
      return;
    }

    _viewId = viewId;
    _registry = InputRegionRegistry(viewId)
      ..captureAllInput = widget.captureAllInput;
    _blurRegistry = BlurRegionRegistry(viewId)
      ..backgroundBlur = widget.backgroundBlur;

    _resolveView();
  }

  void _destroySurface() {
    _generation++;
    final viewId = _viewId;
    _viewId = null;
    _view = null;
    _registry?.dispose();
    _registry = null;
    _blurRegistry?.dispose();
    _blurRegistry = null;
    if (viewId != null) {
      ShellBridge.instance.destroySurface(viewId);
    }
  }

  void _recreateSurface() {
    _destroySurface();
    _createSurface();
  }

  void _resolveView() {
    if (_viewId == null) return;
    final view = PlatformDispatcher.instance.view(id: _viewId!);
    debugPrint(
        'LayerSurface._resolveView viewId=$_viewId found view=$view (all views: ${PlatformDispatcher.instance.views.map((v) => v.viewId).toList()})');
    if (view != null) {
      if (mounted) {
        setState(() {
          _view = view;
        });
      }
    } else {
      WidgetsBinding.instance.scheduleFrame();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _view == null) {
          _resolveView();
        }
      });
    }
  }

  @override
  void didUpdateWidget(LayerSurface oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.layer != widget.layer ||
        oldWidget.namespace != widget.namespace ||
        oldWidget.output != widget.output ||
        oldWidget.keyboardInteractivity != widget.keyboardInteractivity) {
      _recreateSurface();
      return;
    }

    if (_viewId != null) {
      if (oldWidget.captureAllInput != widget.captureAllInput) {
        _registry?.captureAllInput = widget.captureAllInput;
      }
      if (oldWidget.backgroundBlur != widget.backgroundBlur) {
        _blurRegistry?.backgroundBlur = widget.backgroundBlur;
      }
      if (oldWidget.anchor != widget.anchor ||
          oldWidget.size != widget.size ||
          oldWidget.exclusiveZone != widget.exclusiveZone ||
          oldWidget.margin != widget.margin) {
        ShellBridge.instance.updateLayerSurface(_viewId!, _makeConfig());
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _destroySurface();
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
