import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'bridge.dart';

class BlurRegionRegistry extends ChangeNotifier {
  final int viewId;
  bool _backgroundBlur = false;
  final Set<RenderBlurRegion> _regions = {};
  List<Rect>? _lastSentRegions;
  bool _dirty = false;
  bool _postFrameScheduled = false;

  BlurRegionRegistry(this.viewId);

  bool get backgroundBlur => _backgroundBlur;
  set backgroundBlur(bool val) {
    if (_backgroundBlur != val) {
      _backgroundBlur = val;
      _markDirty();
    }
  }

  void register(RenderBlurRegion region) {
    _regions.add(region);
    _markDirty();
  }

  void unregister(RenderBlurRegion region) {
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

    // If explicit regions are registered, use them
    final List<Rect> rects = [];
    for (final region in _regions) {
      if (!region.attached || !region.enabled) continue;
      final size = region.size;
      if (size.isEmpty) continue;
      final offset = region.localToGlobal(Offset.zero);
      rects.add(offset & size);
    }

    if (rects.isNotEmpty) {
      if (!_areRectListsEqual(_lastSentRegions, rects)) {
        _lastSentRegions = List.unmodifiable(rects);
        ShellBridge.instance.setBlurRegions(viewId, rects);
      }
    } else if (_backgroundBlur) {
      // Full surface blur requested and no explicit sub-regions
      final full = [const Rect.fromLTWH(0, 0, 100000, 100000)];
      if (!_areRectListsEqual(_lastSentRegions, full)) {
        _lastSentRegions = List.unmodifiable(full);
        ShellBridge.instance.setBlurRegions(viewId, full);
      }
    } else {
      // No blur
      if (_lastSentRegions != null) {
        _lastSentRegions = null;
        ShellBridge.instance.setBlurRegions(viewId, null);
      }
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

class BlurRegionScope extends InheritedWidget {
  final BlurRegionRegistry registry;

  const BlurRegionScope({
    super.key,
    required this.registry,
    required super.child,
  });

  static BlurRegionRegistry? of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<BlurRegionScope>();
    return scope?.registry;
  }

  @override
  bool updateShouldNotify(BlurRegionScope oldWidget) =>
      registry != oldWidget.registry;
}

class BlurRegion extends SingleChildRenderObjectWidget {
  final bool enabled;

  const BlurRegion({
    super.key,
    this.enabled = true,
    required Widget super.child,
  });

  @override
  RenderBlurRegion createRenderObject(BuildContext context) {
    final registry = BlurRegionScope.of(context);
    return RenderBlurRegion(enabled: enabled, registry: registry);
  }

  @override
  void updateRenderObject(
      BuildContext context, RenderBlurRegion renderObject) {
    renderObject
      ..enabled = enabled
      ..registry = BlurRegionScope.of(context);
  }
}

class RenderBlurRegion extends RenderProxyBox {
  bool _enabled;
  BlurRegionRegistry? _registry;

  RenderBlurRegion({
    bool enabled = true,
    BlurRegionRegistry? registry,
    RenderBox? child,
  })  : _enabled = enabled,
        _registry = registry,
        super(child);

  bool get enabled => _enabled;
  set enabled(bool val) {
    if (_enabled != val) {
      _enabled = val;
      _registry?._markDirty();
    }
  }

  BlurRegionRegistry? get registry => _registry;
  set registry(BlurRegionRegistry? val) {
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
    _registry?.unregister(this);
    super.detach();
  }

  @override
  void performLayout() {
    super.performLayout();
    _registry?._markDirty();
  }
}
