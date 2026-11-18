import 'package:flutter/material.dart';
import 'package:shellhost/shellhost.dart';

void main() {
  runWidget(const SpikeApp());
}

class SpikeApp extends StatelessWidget {
  const SpikeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ShellApp(
      child: ViewCollection(
        views: [
          LayerSurface(
            namespace: 'spike-top-bar',
            layer: WlLayer.top,
            anchor: const WlEdges(top: true, left: true, right: true),
            size: const Size(0, 96), // 96px total height (32px bar + 64px headroom)
            exclusiveZone: 32, // Compositor reserves 32px
            captureAllInput: false, // Click-through outside InputRegion
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              home: const SpikeBarView(),
            ),
          ),
        ],
      ),
    );
  }
}

class SpikeBarView extends StatelessWidget {
  const SpikeBarView({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        clipBehavior: Clip.none,
        children: [
          // 32px top bar wrapped in InputRegion
          Align(
            alignment: Alignment.topCenter,
            child: InputRegion(
              child: Container(
                height: 32,
                color: const Color(0xEE1E1E2E),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    const Icon(Icons.rocket_launch, color: Colors.blueAccent, size: 18),
                    const SizedBox(width: 8),
                    const Text(
                      'shellhost spike top bar',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                    Tooltip(
                      message: 'This tooltip paints into the 64px headroom without clipping!',
                      waitDuration: Duration.zero,
                      showDuration: const Duration(seconds: 3),
                      preferBelow: true,
                      child: TextButton.icon(
                        style: TextButton.styleFrom(
                          foregroundColor: Colors.tealAccent,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        onPressed: () {
                          debugPrint('Button clicked in InputRegion!');
                        },
                        icon: const Icon(Icons.info_outline, size: 16),
                        label: const Text('Hover for Tooltip', style: TextStyle(fontSize: 12)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
