import 'package:flutter/material.dart';
import 'input_region.dart';

/// A helper that automatically manages [InputRegionRegistry.captureAllInput]
/// based on whether any overlay routes/entries are active.
///
/// In "headroom" layer surfaces (a surface with a transparent, click-through margin),
/// clicks outside [InputRegion]s normally click through to windows underneath.
/// Wrapping content with [HeadroomScope] ensures that when dropdown menus, popups,
/// or dialogs open, the entire surface takes input until closed.
class HeadroomScope extends StatefulWidget {
  final Widget child;

  const HeadroomScope({
    super.key,
    required this.child,
  });

  static NavigatorObserver createObserver() => _HeadroomNavigatorObserver();

  @override
  State<HeadroomScope> createState() => _HeadroomScopeState();
}

class _HeadroomScopeState extends State<HeadroomScope> {
  @override
  Widget build(BuildContext context) {
    return widget.child;
  }
}

class HeadroomOverlayHelper {
  /// Temporarily sets captureAllInput on the enclosing surface while [fn] runs
  /// or until an entry is removed.
  static void setCaptureAllInput(BuildContext context, bool capture) {
    final registry = InputRegionScope.of(context);
    if (registry != null) {
      registry.captureAllInput = capture;
    }
  }
}

class _HeadroomNavigatorObserver extends NavigatorObserver {
  int _routeCount = 0;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPush(route, previousRoute);
    if (route is PopupRoute || route is DialogRoute) {
      _routeCount++;
      _updateCapture(route.navigator?.context);
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didPop(route, previousRoute);
    if (route is PopupRoute || route is DialogRoute) {
      _routeCount = (_routeCount - 1).clamp(0, 9999);
      _updateCapture(route.navigator?.context);
    }
  }

  void _updateCapture(BuildContext? context) {
    if (context == null) return;
    final registry = InputRegionScope.of(context);
    if (registry != null) {
      registry.captureAllInput = _routeCount > 0;
    }
  }
}
