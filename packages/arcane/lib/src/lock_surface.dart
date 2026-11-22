import 'dart:ui';
import 'package:flutter/widgets.dart';
import 'bridge.dart';
import 'types.dart';

class LockSurface extends StatefulWidget {
  final WlOutput? output;
  final Widget child;

  const LockSurface({
    super.key,
    this.output,
    required this.child,
  });

  @override
  State<LockSurface> createState() => _LockSurfaceState();
}

class _LockSurfaceState extends State<LockSurface> with WidgetsBindingObserver {
  int? _viewId;
  FlutterView? _view;
  int _resolveAttempts = 0;
  bool _failed = false;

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
    try {
      final viewId = await ShellBridge.instance
          .createLockSurface(widget.output?.id ?? 0)
          .timeout(const Duration(seconds: 3));
      if (!mounted) {
        ShellBridge.instance.destroySurface(viewId);
        return;
      }
      _viewId = viewId;
      _resolveAttempts = 0;
      _resolveView();
    } catch (_) {
      if (!mounted || _failed) return;
      _failed = true;
      await ShellBridge.instance.unlockSession();
    }
  }

  void _resolveView() {
    if (_viewId == null || _failed) return;
    final view = PlatformDispatcher.instance.view(id: _viewId!);
    if (view != null) {
      if (mounted) {
        setState(() {
          _view = view;
        });
      }
    } else {
      _resolveAttempts++;
      if (_resolveAttempts > 120) {
        _failed = true;
        ShellBridge.instance.unlockSession();
        return;
      }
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
