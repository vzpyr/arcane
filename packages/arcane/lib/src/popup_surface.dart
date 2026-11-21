import 'dart:async';
import 'dart:ui';
import 'package:flutter/widgets.dart';
import 'bridge.dart';
import 'input_region.dart';

enum PopupAnchor {
  none,
  top,
  bottom,
  left,
  right,
  topLeft,
  bottomLeft,
  topRight,
  bottomRight,
}

enum PopupGravity {
  none,
  top,
  bottom,
  left,
  right,
  topLeft,
  bottomLeft,
  topRight,
  bottomRight,
}

class PopupConfigureEvent {
  final int viewId;
  final int serial;
  final int x;
  final int y;
  final int width;
  final int height;
  final String kind;

  const PopupConfigureEvent({
    required this.viewId,
    required this.serial,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    required this.kind,
  });
}

class PopupSurfaceController {
  int? _viewId;

  int? get viewId => _viewId;

  void attach(int viewId) => _viewId = viewId;
  void detach() => _viewId = null;

  Future<void> grab(int serial) async {
    final id = _viewId;
    if (id == null) return;
    await ShellBridge.instance.popupGrab(id, serial);
  }

  Future<void> reposition({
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
    final id = _viewId;
    if (id == null) return;
    await ShellBridge.instance.popupReposition(
      id,
      token: token,
      size: size,
      anchorRect: anchorRect,
      anchor: anchor,
      gravity: gravity,
      offset: offset,
      constraintAdjustment: constraintAdjustment,
      reactive: reactive,
      parentSize: parentSize,
      parentConfigure: parentConfigure,
    );
  }

  Stream<PopupConfigureEvent> get onConfigure => ShellBridge.instance
          .onEventNamed('popup.configure')
          .where((event) => (event.data?['viewId'] as num?)?.toInt() == _viewId)
          .map((event) {
        final data = event.data ?? const <String, dynamic>{};
        return PopupConfigureEvent(
          viewId: (data['viewId'] as num?)?.toInt() ?? 0,
          serial: (data['serial'] as num?)?.toInt() ?? 0,
          x: (data['x'] as num?)?.toInt() ?? 0,
          y: (data['y'] as num?)?.toInt() ?? 0,
          width: (data['width'] as num?)?.toInt() ?? 0,
          height: (data['height'] as num?)?.toInt() ?? 0,
          kind: data['kind'] as String? ?? 'initial',
        );
      });

  Stream<void> get onDone => ShellBridge.instance
      .onEventNamed('popup.done')
      .where((event) => (event.data?['viewId'] as num?)?.toInt() == _viewId)
      .map((_) {});
}

class PopupSurface extends StatefulWidget {
  final int? parentViewId;
  final Rect? anchorRect;
  final GlobalKey? anchorKey;
  final PopupGravity gravity;
  final PopupAnchor anchor;
  final Size size;
  final Offset offset;
  final bool grab;
  final VoidCallback? onDismissed;
  final PopupSurfaceController? controller;
  final Widget child;

  const PopupSurface({
    super.key,
    this.parentViewId,
    this.anchorRect,
    this.anchorKey,
    this.gravity = PopupGravity.bottom,
    this.anchor = PopupAnchor.bottomLeft,
    this.size = const Size(200, 200),
    this.offset = Offset.zero,
    this.grab = true,
    this.onDismissed,
    this.controller,
    required this.child,
  }) : assert(anchorRect != null || anchorKey != null,
            'Either anchorRect or anchorKey must be provided');

  @override
  State<PopupSurface> createState() => _PopupSurfaceState();
}

class _PopupSurfaceState extends State<PopupSurface>
    with WidgetsBindingObserver {
  int? _viewId;
  FlutterView? _view;
  InputRegionRegistry? _registry;
  StreamSubscription<int>? _closeSub;

  Rect get _effectiveAnchorRect {
    if (widget.anchorRect != null) return widget.anchorRect!;
    if (widget.anchorKey != null) {
      final box =
          widget.anchorKey!.currentContext?.findRenderObject() as RenderBox?;
      if (box != null && box.hasSize) {
        final origin = box.localToGlobal(Offset.zero);
        return origin & box.size;
      }
    }
    return Rect.zero;
  }

  Map<String, dynamic> _makeConfig(int parentViewId) {
    final rect = _effectiveAnchorRect;
    return {
      'parentViewId': parentViewId,
      'anchorX': rect.left,
      'anchorY': rect.top,
      'anchorWidth': rect.width,
      'anchorHeight': rect.height,
      'gravity': widget.gravity.index,
      'anchor': widget.anchor.index,
      'width': widget.size.width,
      'height': widget.size.height,
      'offsetX': widget.offset.dx,
      'offsetY': widget.offset.dy,
      'grab': widget.grab,
    };
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _closeSub = ShellBridge.instance.onWindowCloseRequested.listen((viewId) {
      if (viewId == _viewId) {
        debugPrint('PopupSurface: dismiss requested for viewId=$_viewId');
        widget.onDismissed?.call();
      }
    });
  }

  @override
  void didChangeMetrics() {
    if (_view == null && _viewId != null) {
      _resolveView();
    }
  }

  int _resolveParentViewId() {
    if (widget.parentViewId != null) {
      return widget.parentViewId!;
    }
    int? resolvedId;
    context.visitAncestorElements((element) {
      if (element.widget is View) {
        resolvedId = (element.widget as View).view.viewId;
        return false;
      }
      return true;
    });
    if (resolvedId != null) {
      return resolvedId!;
    }
    try {
      final v = View.maybeOf(context);
      if (v != null) return v.viewId;
    } catch (_) {}
    return PlatformDispatcher.instance.views.firstOrNull?.viewId ?? 1;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_viewId == null) {
      final parentViewId = _resolveParentViewId();
      _createPopup(parentViewId);
    }
  }

  Future<void> _createPopup(int parentViewId) async {
    final cfg = _makeConfig(parentViewId);
    debugPrint(
        'PopupSurface: creating popup parentViewId=$parentViewId config=$cfg');
    final viewId = await ShellBridge.instance.createPopup(cfg);
    debugPrint('PopupSurface: created popup viewId=$viewId');
    if (!mounted) {
      ShellBridge.instance.destroySurface(viewId);
      return;
    }

    _viewId = viewId;
    widget.controller?.attach(viewId);
    _registry = InputRegionRegistry(viewId)..captureAllInput = true;
    _resolveView();
  }

  void _resolveView() {
    if (_viewId == null) return;
    final view = PlatformDispatcher.instance.view(id: _viewId!);
    debugPrint(
        'PopupSurface._resolveView viewId=$_viewId found view=$view (all views: ${PlatformDispatcher.instance.views.map((v) => v.viewId).toList()})');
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
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _closeSub?.cancel();
    widget.controller?.detach();
    if (_viewId != null) {
      debugPrint('PopupSurface: disposing viewId=$_viewId');
      ShellBridge.instance.destroySurface(_viewId!);
    }
    _registry?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_view == null || _registry == null) {
      return const ViewCollection(views: []);
    }

    return View(
      view: _view!,
      child: InputRegionScope(
        registry: _registry!,
        child: widget.child,
      ),
    );
  }
}
