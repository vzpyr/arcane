import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'bridge.dart';

class WindowDragArea extends StatelessWidget {
  final Widget child;

  const WindowDragArea({
    super.key,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (event) {
        if (event.buttons != kPrimaryButton) return;
        final viewId = View.of(context).viewId;
        ShellBridge.instance.startWindowDrag(viewId);
      },
      child: child,
    );
  }
}
