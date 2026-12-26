import 'dart:ui';

import 'package:flutter/widgets.dart';

import 'blur_region.dart';
import 'bridge.dart';
import 'input_region.dart';
import 'types.dart';

class LayerSurfaceConfigureEvent {
  final int viewId;
  final int serial;
  final int newWidth;
  final int newHeight;
  final int width;
  final int height;

  const LayerSurfaceConfigureEvent({
    required this.viewId,
    required this.serial,
    required this.newWidth,
    required this.newHeight,
    required this.width,
    required this.height,
  });
}

class LayerSurfaceController {
  int? _viewId;

  int? get viewId => _viewId;

  void attach(int viewId) => _viewId = viewId;
  void detach() => _viewId = null;

  void dispose() => detach();

  Future<void> setLayer(WlLayer layer) async {
    final id = _viewId;
    if (id == null) return;
    await ShellBridge.instance.layerSetLayer(id, layer.index);
  }

  Future<void> setExclusiveZone(int zone) async {
    final id = _viewId;
    if (id == null) return;
    await ShellBridge.instance.layerSetExclusiveZone(id, zone);
  }

  Future<void> setAnchor(WlEdges anchor) async {
    final id = _viewId;
    if (id == null) return;
    await ShellBridge.instance.layerSetAnchor(id, anchor);
  }

  Future<void> setMargin(EdgeInsets margin) async {
    final id = _viewId;
    if (id == null) return;
    await ShellBridge.instance.layerSetMargin(id, margin);
  }

  Future<void> setKeyboardInteractivity(
    WlKeyboardInteractivity interactivity,
  ) async {
    final id = _viewId;
    if (id == null) return;
    await ShellBridge.instance.layerSetKeyboardInteractivity(id, interactivity);
  }

  Future<void> setSize(Size size) async {
    final id = _viewId;
    if (id == null) return;
    await ShellBridge.instance.layerSetSize(id, size);
  }

  Stream<LayerSurfaceConfigureEvent> get onConfigure => ShellBridge.instance
      .onEventNamed('layer.configure')
      .where((event) => (event.data?['viewId'] as num?)?.toInt() == _viewId)
      .map((event) {
        final data = event.data ?? const <String, dynamic>{};
        return LayerSurfaceConfigureEvent(
          viewId: (data['viewId'] as num?)?.toInt() ?? 0,
          serial: (data['serial'] as num?)?.toInt() ?? 0,
          newWidth: (data['newWidth'] as num?)?.toInt() ?? 0,
          newHeight: (data['newHeight'] as num?)?.toInt() ?? 0,
          width: (data['width'] as num?)?.toInt() ?? 0,
          height: (data['height'] as num?)?.toInt() ?? 0,
        );
      });

  Stream<void> get onClosed => ShellBridge.instance
      .onEventNamed('layer.closed')
      .where((event) => (event.data?['viewId'] as num?)?.toInt() == _viewId)
      .map((_) {});
}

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
  final LayerSurfaceController? controller;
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
    this.controller,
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
    if (!mounted || generation != _generation) {
      ShellBridge.instance.destroySurface(viewId);
      return;
    }

    _viewId = viewId;
    widget.controller?.attach(viewId);
    _registry = InputRegionRegistry(viewId)
      ..captureAllInput = widget.captureAllInput;
    _blurRegistry = BlurRegionRegistry(viewId)
      ..backgroundBlur = widget.backgroundBlur;

    _resolveView();
  }

  void _destroySurface() {
    _generation++;
    final viewId = _viewId;
    widget.controller?.detach();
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
        child: InputRegionScope(registry: _registry!, child: widget.child),
      ),
    );
  }
}

class SolidLayerSurface extends StatefulWidget {
  final WlOutput? output;
  final WlLayer layer;
  final String namespace;
  final WlEdges anchor;
  final Size? size;
  final int exclusiveZone;
  final EdgeInsets margin;
  final Color color;

  const SolidLayerSurface({
    super.key,
    this.output,
    this.layer = WlLayer.top,
    this.namespace = 'arcane-solid-layer',
    this.anchor = const WlEdges.all(),
    this.size,
    this.exclusiveZone = 0,
    this.margin = EdgeInsets.zero,
    this.color = const Color(0x00000000),
  });

  @override
  State<SolidLayerSurface> createState() => _SolidLayerSurfaceState();
}

class _SolidLayerSurfaceState extends State<SolidLayerSurface> {
  int? _viewId;
  int _generation = 0;

  Map<String, dynamic> _makeConfig() {
    final argb = widget.color.toARGB32();
    return {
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
      'color': argb,
    };
  }

  @override
  void initState() {
    super.initState();
    _createSurface();
  }

  Future<void> _createSurface() async {
    final generation = ++_generation;
    final viewId = await ShellBridge.instance.createSolidLayerSurface(
      _makeConfig(),
    );
    if (!mounted || generation != _generation) {
      ShellBridge.instance.destroySurface(viewId);
      return;
    }
    _viewId = viewId;
  }

  void _destroySurface() {
    _generation++;
    final viewId = _viewId;
    _viewId = null;
    if (viewId != null) {
      ShellBridge.instance.destroySurface(viewId);
    }
  }

  @override
  void didUpdateWidget(SolidLayerSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.layer != widget.layer ||
        oldWidget.namespace != widget.namespace ||
        oldWidget.output != widget.output) {
      _destroySurface();
      _createSurface();
      return;
    }
    final viewId = _viewId;
    if (viewId != null &&
        (oldWidget.anchor != widget.anchor ||
            oldWidget.size != widget.size ||
            oldWidget.exclusiveZone != widget.exclusiveZone ||
            oldWidget.margin != widget.margin ||
            oldWidget.color != widget.color)) {
      ShellBridge.instance.updateSolidLayerSurface(viewId, _makeConfig());
    }
  }

  @override
  void dispose() {
    _destroySurface();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return const ViewCollection(views: []);
  }
}
