import 'package:arcane/arcane.dart';
import 'package:flutter/widgets.dart';

void main() {
  runWidget(const ShellRoot());
}

class ShellRoot extends StatelessWidget {
  const ShellRoot({super.key});

  @override
  Widget build(BuildContext context) {
    return ShellApp(
      child: Builder(
        builder: (context) {
          final outputs = ShellOutputs.of(context);
          return ViewCollection(
            views: [
              for (final output in outputs)
                LayerSurface(
                  key: ValueKey(output.id),
                  output: output,
                  namespace: 'arcane-shell',
                  layer: WlLayer.top,
                  anchor: WlEdges.all(),
                  size: const Size(0, 0),
                  exclusiveZone: -1,
                  keyboardInteractivity: WlKeyboardInteractivity.none,
                  captureAllInput: false,
                  child: const SizedBox.shrink(),
                ),
            ],
          );
        },
      ),
    );
  }
}
