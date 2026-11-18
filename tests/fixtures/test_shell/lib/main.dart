import 'package:flutter/material.dart';
import 'package:shellhost/shellhost.dart';

void main() {
  runWidget(const TestShellApp());
}

class TestShellApp extends StatelessWidget {
  const TestShellApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ShellApp(
      child: ViewCollection(
        views: [
          LayerSurface(
            namespace: 'test-shell',
            layer: WlLayer.top,
            anchor: const WlEdges(top: true, right: true),
            size: const Size(200, 40),
            exclusiveZone: 0,
            captureAllInput: false,
            keyboardInteractivity: WlKeyboardInteractivity.none,
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Container(
                width: 200,
                height: 40,
                color: const Color(0x99223344),
                alignment: Alignment.center,
                child: const Text(
                  'Test Shell v1',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    decoration: TextDecoration.none,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
