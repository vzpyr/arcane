import 'dart:ui';
import 'package:flutter/widgets.dart';
import 'bridge.dart';
import 'types.dart';

class LockSurface extends StatefulWidget {
  final WlOutput output;
  final Widget child;

  const LockSurface({
    super.key,
    required this.output,
    required this.child,
  });

  @override
  State<LockSurface> createState() => _LockSurfaceState();
}

class _LockSurfaceState extends State<LockSurface> with WidgetsBindingObserver {
  int? _viewId;
  FlutterView? _view;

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
    final viewId =
        await ShellBridge.instance.createLockSurface(widget.output.id);
    if (!mounted) {
      ShellBridge.instance.destroySurface(viewId);
      return;
    }
    _viewId = viewId;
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
    if (_viewId != null) {
      ShellBridge.instance.destroySurface(_viewId!);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_view == null) {
      return const ViewCollection(views: []);
    }
    return View(
      view: _view!,
      child: widget.child,
    );
  }
}
