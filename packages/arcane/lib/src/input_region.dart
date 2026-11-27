import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'bridge.dart';

class InputRegionRegistry extends ChangeNotifier {
  final int viewId;
  bool _captureAllInput = true;
  final Set<RenderInputRegion> _regions = {};
  List<Rect>? _lastSentRegions;
  bool _dirty = false;
  bool _postFrameScheduled = false;

  InputRegionRegistry(this.viewId);

  bool get captureAllInput => _captureAllInput;
  set captureAllInput(bool val) {
    if (_captureAllInput != val) {
      _captureAllInput = val;
      _markDirty();
    }
  }

  void register(RenderInputRegion region) {
    _regions.add(region);
    _markDirty();
  }

  void unregister(RenderInputRegion region) {
    _regions.remove(region);
    _markDirty();
  }

  void _markDirty() {
    _dirty = true;
    if (!_postFrameScheduled) {
      _postFrameScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _postFrameScheduled = false;
        flush();
      });
    }
  }

  void flush() {
    if (!_dirty) return;
    _dirty = false;

    if (_captureAllInput) {
      if (_lastSentRegions != null) {
        _lastSentRegions = null;
        ShellBridge.instance.setInputRegions(viewId, null);
      }
      return;
    }

    final List<Rect> rects = [];
    for (final region in _regions) {
      if (!region.attached || !region.enabled) continue;
      final size = region.size;
      if (size.isEmpty) continue;
      final offset = region.localToGlobal(Offset.zero);
      rects.add(offset & size);
    }

    if (!_areRectListsEqual(_lastSentRegions, rects)) {
      _lastSentRegions = List.unmodifiable(rects);
      ShellBridge.instance.setInputRegions(viewId, rects);
    }
  }

  static bool _areRectListsEqual(List<Rect>? a, List<Rect>? b) {
    if (identical(a, b)) return true;
    if (a == null || b == null) return false;
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

class InputRegionScope extends InheritedWidget {
  final InputRegionRegistry registry;

  const InputRegionScope({
    super.key,
    required this.registry,
    required super.child,
  });

  static InputRegionRegistry? of(BuildContext context) {
    final scope =
        context.dependOnInheritedWidgetOfExactType<InputRegionScope>();
    return scope?.registry;
  }

  @override
  bool updateShouldNotify(InputRegionScope oldWidget) =>
      registry != oldWidget.registry;
}

class InputRegion extends SingleChildRenderObjectWidget {
  final bool enabled;

  const InputRegion({
    super.key,
    this.enabled = true,
    required Widget super.child,
  });

  @override
  RenderInputRegion createRenderObject(BuildContext context) {
    final registry = InputRegionScope.of(context);
    return RenderInputRegion(enabled: enabled, registry: registry);
  }

  @override
  void updateRenderObject(
      BuildContext context, RenderInputRegion renderObject) {
    renderObject
      ..enabled = enabled
      ..registry = InputRegionScope.of(context);
  }
}

class RenderInputRegion extends RenderProxyBox {
  bool _enabled;
  InputRegionRegistry? _registry;
  Rect? _lastPaintedRect;

  RenderInputRegion({
    bool enabled = true,
    InputRegionRegistry? registry,
    RenderBox? child,
  })  : _enabled = enabled,
        _registry = registry,
        super(child);

  bool get enabled => _enabled;
  set enabled(bool val) {
    if (_enabled != val) {
      _enabled = val;
      if (!val) {
        _lastPaintedRect = null;
      }
      _registry?._markDirty();
    }
  }

  InputRegionRegistry? get registry => _registry;
  set registry(InputRegionRegistry? val) {
    if (_registry != val) {
      _registry?.unregister(this);
      _registry = val;
      if (attached) {
        _registry?.register(this);
      }
    }
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _registry?.register(this);
  }

  @override
  void detach() {
    _lastPaintedRect = null;
    _registry?.unregister(this);
    super.detach();
  }

  @override
  void performLayout() {
    super.performLayout();
    _lastPaintedRect = null;
    _registry?._markDirty();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset);
    if (_enabled && attached) {
      final current = localToGlobal(Offset.zero) & size;
      if (_lastPaintedRect != current) {
        _lastPaintedRect = current;
        _registry?._markDirty();
      }
    }
  }
}
