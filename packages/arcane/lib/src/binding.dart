import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

class _ViewPipelineManifold implements PipelineManifold {
  _ViewPipelineManifold(this._parent, this._onDirty);

  final PipelineManifold _parent;
  final VoidCallback _onDirty;

  @override
  bool get semanticsEnabled => _parent.semanticsEnabled;

  @override
  void addListener(VoidCallback listener) => _parent.addListener(listener);

  @override
  void removeListener(VoidCallback listener) =>
      _parent.removeListener(listener);

  @override
  void requestVisualUpdate() {
    _onDirty();
    _parent.requestVisualUpdate();
  }
}

final class _ArcaneRootPipelineOwner extends PipelineOwner {
  _ArcaneRootPipelineOwner({super.onNeedVisualUpdate});

  PipelineManifold? _parentManifold;
  final Set<PipelineOwner> _trackedChildren = <PipelineOwner>{};
  final Set<int> _dirtyViewIds = <int>{};
  bool _allDirty = false;

  void _wrapChild(PipelineOwner child) {
    final parent = _parentManifold;
    if (parent == null) return;
    child.detach();
    child.attach(_ViewPipelineManifold(parent, () => _markChildDirty(child)));
  }

  void _markChildDirty(PipelineOwner child) {
    final root = child.rootNode;
    if (root is RenderView) {
      _dirtyViewIds.add(root.flutterView.viewId);
    } else {
      _allDirty = true;
    }
  }

  void markAllDirty() {
    _allDirty = true;
  }

  void forgetView(int viewId) {
    _dirtyViewIds.remove(viewId);
  }

  bool get allDirty => _allDirty;

  Set<int> takeDirtyViewIds() {
    final dirty = Set<int>.from(_dirtyViewIds);
    _dirtyViewIds.clear();
    _allDirty = false;
    return dirty;
  }

  @override
  void attach(PipelineManifold manifold) {
    _parentManifold = manifold;
    super.attach(manifold);
    for (final child in _trackedChildren) {
      _wrapChild(child);
    }
  }

  @override
  void detach() {
    _parentManifold = null;
    super.detach();
  }

  @override
  void adoptChild(PipelineOwner child) {
    super.adoptChild(child);
    _trackedChildren.add(child);
    if (_parentManifold != null) {
      _wrapChild(child);
    }
    _markChildDirty(child);
  }

  @override
  void dropChild(PipelineOwner child) {
    _trackedChildren.remove(child);
    final root = child.rootNode;
    if (root is RenderView) {
      _dirtyViewIds.remove(root.flutterView.viewId);
    }
    super.dropChild(child);
  }
}

mixin _ArcaneDirtyViewBinding on RendererBinding {
  late final _ArcaneRootPipelineOwner _arcaneRootOwner;
  final Set<int> _compositedViewIds = <int>{};
  bool _didSendFirstFrame = false;

  @override
  PipelineOwner createRootPipelineOwner() {
    _arcaneRootOwner = _ArcaneRootPipelineOwner(
      onNeedVisualUpdate: ensureVisualUpdate,
    );
    return _arcaneRootOwner;
  }

  @override
  void removeRenderView(RenderView view) {
    final viewId = view.flutterView.viewId;
    _compositedViewIds.remove(viewId);
    _arcaneRootOwner.forgetView(viewId);
    super.removeRenderView(view);
  }

  @override
  void resetFirstFrameSent() {
    _didSendFirstFrame = false;
    _arcaneRootOwner.markAllDirty();
    super.resetFirstFrameSent();
  }

  @override
  void handleMetricsChanged() {
    _arcaneRootOwner.markAllDirty();
    super.handleMetricsChanged();
  }

  @override
  Future<void> performReassemble() async {
    _arcaneRootOwner.markAllDirty();
    await super.performReassemble();
  }

  @override
  void drawFrame() {
    if (!_didSendFirstFrame) {
      _arcaneRootOwner.takeDirtyViewIds();
      super.drawFrame();
      if (sendFramesToEngine) {
        for (final RenderView renderView in renderViews) {
          _compositedViewIds.add(renderView.flutterView.viewId);
        }
        _didSendFirstFrame = true;
      }
      return;
    }

    rootPipelineOwner.flushLayout();
    rootPipelineOwner.flushCompositingBits();
    rootPipelineOwner.flushPaint();
    if (sendFramesToEngine) {
      final allDirty = _arcaneRootOwner.allDirty;
      final dirty = _arcaneRootOwner.takeDirtyViewIds();
      for (final RenderView renderView in renderViews) {
        final viewId = renderView.flutterView.viewId;
        if (allDirty ||
            dirty.contains(viewId) ||
            !_compositedViewIds.contains(viewId)) {
          _compositedViewIds.add(viewId);
          renderView.compositeFrame();
        }
      }
      rootPipelineOwner.flushSemantics();
    }
  }
}

class ArcaneWidgetsFlutterBinding extends BindingBase
    with
        GestureBinding,
        SchedulerBinding,
        ServicesBinding,
        PaintingBinding,
        SemanticsBinding,
        RendererBinding,
        _ArcaneDirtyViewBinding,
        WidgetsBinding {
  static WidgetsBinding ensureInitialized() {
    try {
      return WidgetsBinding.instance;
    } catch (_) {
      return ArcaneWidgetsFlutterBinding();
    }
  }
}
