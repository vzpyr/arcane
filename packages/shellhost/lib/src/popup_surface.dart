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

class PopupSurface extends StatefulWidget {
  final Rect anchorRect;
  final PopupGravity gravity;
  final PopupAnchor anchor;
  final Size size;
  final Offset offset;
  final bool grab;
  final Widget child;

  const PopupSurface({
    super.key,
    required this.anchorRect,
    this.gravity = PopupGravity.bottom,
    this.anchor = PopupAnchor.bottomLeft,
    this.size = const Size(200, 200),
    this.offset = Offset.zero,
    this.grab = true,
    required this.child,
  });

  @override
  State<PopupSurface> createState() => _PopupSurfaceState();
}

class _PopupSurfaceState extends State<PopupSurface> {
  int? _viewId;
  FlutterView? _view;
  InputRegionRegistry? _registry;

  Map<String, dynamic> _makeConfig(int parentViewId) => {
        'parentViewId': parentViewId,
        'anchorX': widget.anchorRect.left,
        'anchorY': widget.anchorRect.top,
        'anchorWidth': widget.anchorRect.width,
        'anchorHeight': widget.anchorRect.height,
        'gravity': widget.gravity.index,
        'anchor': widget.anchor.index,
        'width': widget.size.width,
        'height': widget.size.height,
        'offsetX': widget.offset.dx,
        'offsetY': widget.offset.dy,
        'grab': widget.grab,
      };

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_viewId == null) {
      final parentView = View.of(context);
      _createPopup(parentView.viewId);
    }
  }

  Future<void> _createPopup(int parentViewId) async {
    final viewId = await ShellBridge.instance.createPopup(_makeConfig(parentViewId));
    if (!mounted) {
      ShellBridge.instance.destroySurface(viewId);
      return;
    }

    _viewId = viewId;
    _registry = InputRegionRegistry(viewId)..captureAllInput = true;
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
  void dispose() {
    if (_viewId != null) {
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
