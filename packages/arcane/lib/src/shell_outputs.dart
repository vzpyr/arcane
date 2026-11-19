import 'package:flutter/widgets.dart';
import 'bridge.dart';
import 'types.dart';

class ShellOutputs extends InheritedWidget {
  final List<WlOutput> outputs;

  const ShellOutputs({
    super.key,
    required this.outputs,
    required super.child,
  });

  static List<WlOutput> of(BuildContext context) {
    final widget = context.dependOnInheritedWidgetOfExactType<ShellOutputs>();
    return widget?.outputs ?? ShellBridge.instance.outputs;
  }

  @override
  bool updateShouldNotify(ShellOutputs oldWidget) =>
      outputs != oldWidget.outputs;
}

class ShellApp extends StatefulWidget {
  final Widget child;

  const ShellApp({
    super.key,
    required this.child,
  });

  @override
  State<ShellApp> createState() => _ShellAppState();
}

class _ShellAppState extends State<ShellApp> {
  List<WlOutput> _outputs = ShellBridge.instance.outputs;

  @override
  void initState() {
    super.initState();
    ShellBridge.instance.onOutputsChanged.listen((outputs) {
      if (mounted) {
        setState(() {
          _outputs = outputs;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return ShellOutputs(
      outputs: _outputs,
      child: widget.child,
    );
  }
}
