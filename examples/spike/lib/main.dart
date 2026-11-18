import 'package:flutter/material.dart';
import 'package:shellhost/shellhost.dart';

void main() {
  runWidget(const SpikeApp());
}

class SpikeApp extends StatefulWidget {
  const SpikeApp({super.key});

  @override
  State<SpikeApp> createState() => _SpikeAppState();
}

class _SpikeAppState extends State<SpikeApp> {
  bool _showWindow = true;
  bool _showLayerPopup = false;
  bool _showWindowPopup = false;
  final GlobalKey _layerPopupButtonKey = GlobalKey();
  final GlobalKey _windowPopupButtonKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    return ShellApp(
      child: ViewCollection(
        views: [
          // 1. LayerSurface (Top bar)
          LayerSurface(
            namespace: 'spike-top-bar',
            layer: WlLayer.top,
            anchor: const WlEdges(top: true, left: true, right: true),
            size: const Size(0, 96), // 32px bar + 64px headroom
            exclusiveZone: 32,
            captureAllInput: false,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: ThemeData.dark(),
              home: Scaffold(
                backgroundColor: Colors.transparent,
                body: Stack(
                  clipBehavior: Clip.none,
                  children: [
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
                                'shellhost bar',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(width: 16),
                              // Toggle Window Button
                              TextButton.icon(
                                style: TextButton.styleFrom(
                                  foregroundColor: _showWindow ? Colors.amberAccent : Colors.grey,
                                  padding: const EdgeInsets.symmetric(horizontal: 8),
                                ),
                                onPressed: () {
                                  setState(() {
                                    _showWindow = !_showWindow;
                                  });
                                },
                                icon: Icon(_showWindow ? Icons.check_box : Icons.check_box_outline_blank, size: 16),
                                label: Text(_showWindow ? 'Window Open' : 'Open Window', style: const TextStyle(fontSize: 12)),
                              ),
                              const SizedBox(width: 8),
                              // Layer Popup Anchor & Button
                              ViewAnchor(
                                view: _showLayerPopup
                                    ? PopupSurface(
                                        anchorKey: _layerPopupButtonKey,
                                        gravity: PopupGravity.bottom,
                                        anchor: PopupAnchor.bottomLeft,
                                        size: const Size(220, 160),
                                        offset: const Offset(0, 4),
                                        grab: true,
                                        onDismissed: () {
                                          setState(() => _showLayerPopup = false);
                                        },
                                        child: MaterialApp(
                                          debugShowCheckedModeBanner: false,
                                          theme: ThemeData.dark(),
                                          home: Container(
                                            decoration: BoxDecoration(
                                              color: const Color(0xFF282A36),
                                              borderRadius: BorderRadius.circular(8),
                                              border: Border.all(color: Colors.blueAccent, width: 1.5),
                                              boxShadow: const [
                                                BoxShadow(color: Colors.black54, blurRadius: 10, offset: Offset(0, 4)),
                                              ],
                                            ),
                                            padding: const EdgeInsets.all(12),
                                            child: Column(
                                              mainAxisSize: MainAxisSize.min,
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Row(
                                                  children: [
                                                    const Icon(Icons.layers, size: 16, color: Colors.blueAccent),
                                                    const SizedBox(width: 6),
                                                    const Text('Layer xdg_popup', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                                                    const Spacer(),
                                                    IconButton(
                                                      icon: const Icon(Icons.close, size: 14),
                                                      padding: EdgeInsets.zero,
                                                      constraints: const BoxConstraints(),
                                                      onPressed: () => setState(() => _showLayerPopup = false),
                                                    ),
                                                  ],
                                                ),
                                                const Divider(height: 12),
                                                const Text(
                                                  'Parent: LayerSurface via zwlr_layer_surface.get_popup\nGrab: true (click outside to dismiss)',
                                                  style: TextStyle(fontSize: 11, color: Colors.white70),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      )
                                    : null,
                                child: TextButton.icon(
                                  key: _layerPopupButtonKey,
                                  style: TextButton.styleFrom(
                                    foregroundColor: Colors.purpleAccent,
                                    padding: const EdgeInsets.symmetric(horizontal: 8),
                                  ),
                                  onPressed: () {
                                    setState(() {
                                      _showLayerPopup = !_showLayerPopup;
                                    });
                                  },
                                  icon: const Icon(Icons.arrow_drop_down_circle_outlined, size: 16),
                                  label: const Text('Layer Popup', style: TextStyle(fontSize: 12)),
                                ),
                              ),
                              const Spacer(),
                              // Headroom Tooltip Button
                              Tooltip(
                                message: 'Paints into the 64px headroom without clipping!',
                                waitDuration: Duration.zero,
                                showDuration: const Duration(seconds: 3),
                                preferBelow: true,
                                child: TextButton.icon(
                                  style: TextButton.styleFrom(
                                    foregroundColor: Colors.tealAccent,
                                    padding: const EdgeInsets.symmetric(horizontal: 8),
                                  ),
                                  onPressed: () {},
                                  icon: const Icon(Icons.info_outline, size: 16),
                                  label: const Text('Tooltip', style: TextStyle(fontSize: 12)),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // 2. WindowSurface (xdg_toplevel window)
          if (_showWindow)
            WindowSurface(
              title: 'shellhost Window',
              appId: 'shellhost-spike',
              initialSize: const Size(460, 380),
              minSize: const Size(360, 260),
              decorated: true,
              onCloseRequested: () {
                debugPrint('Window close requested by compositor!');
                setState(() => _showWindow = false);
              },
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: ThemeData.dark(),
                home: Builder(
                  builder: (context) {
                    final outputs = ShellOutputs.of(context);
                    return Scaffold(
                      backgroundColor: const Color(0xFF1E1E2E),
                      body: Column(
                        children: [
                          // Custom Header Drag Area
                          WindowDragArea(
                            child: Container(
                              height: 36,
                              color: const Color(0xFF181825),
                              padding: const EdgeInsets.symmetric(horizontal: 12),
                              child: Row(
                                children: [
                                  const Icon(Icons.drag_indicator, size: 16, color: Colors.blueAccent),
                                  const SizedBox(width: 8),
                                  const Text(
                                    'Drag this title bar to move window',
                                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                                  ),
                                  const Spacer(),
                                  IconButton(
                                    icon: const Icon(Icons.close, size: 16),
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(),
                                    onPressed: () => setState(() => _showWindow = false),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.all(16.0),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Multi-View xdg_toplevel Window',
                                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    'Outputs detected: ${outputs.length} (${outputs.map((o) => '${o.name}: ${o.logicalSize.width.toInt()}x${o.logicalSize.height.toInt()} @${o.scale}x').join(', ')})',
                                    style: const TextStyle(fontSize: 12, color: Colors.white70),
                                  ),
                                  const SizedBox(height: 16),
                                  // Text Input field to verify keyboard focus & text entry
                                  TextField(
                                    decoration: InputDecoration(
                                      labelText: 'Type here to test keyboard input',
                                      hintText: 'Keyboard events from xkbcommon...',
                                      border: const OutlineInputBorder(),
                                      isDense: true,
                                      prefixIcon: const Icon(Icons.keyboard, size: 18),
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  // Window Popup Button with ViewAnchor
                                  ViewAnchor(
                                    view: _showWindowPopup
                                        ? PopupSurface(
                                            anchorKey: _windowPopupButtonKey,
                                            gravity: PopupGravity.bottom,
                                            anchor: PopupAnchor.bottomLeft,
                                            size: const Size(220, 140),
                                            offset: const Offset(0, 4),
                                            grab: true,
                                            onDismissed: () {
                                              setState(() => _showWindowPopup = false);
                                            },
                                            child: MaterialApp(
                                              debugShowCheckedModeBanner: false,
                                              theme: ThemeData.dark(),
                                              home: Container(
                                                decoration: BoxDecoration(
                                                  color: const Color(0xFF313244),
                                                  borderRadius: BorderRadius.circular(8),
                                                  border: Border.all(color: Colors.greenAccent, width: 1.5),
                                                  boxShadow: const [
                                                    BoxShadow(color: Colors.black54, blurRadius: 10, offset: Offset(0, 4)),
                                                  ],
                                                ),
                                                padding: const EdgeInsets.all(12),
                                                child: Column(
                                                  mainAxisSize: MainAxisSize.min,
                                                  crossAxisAlignment: CrossAxisAlignment.start,
                                                  children: [
                                                    Row(
                                                      children: [
                                                        const Icon(Icons.window, size: 16, color: Colors.greenAccent),
                                                        const SizedBox(width: 6),
                                                        const Text('Window xdg_popup', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                                                        const Spacer(),
                                                        IconButton(
                                                          icon: const Icon(Icons.close, size: 14),
                                                          padding: EdgeInsets.zero,
                                                          constraints: const BoxConstraints(),
                                                          onPressed: () => setState(() => _showWindowPopup = false),
                                                        ),
                                                      ],
                                                    ),
                                                    const Divider(height: 12),
                                                    const Text(
                                                      'Parent: WindowSurface xdg_surface\nPositioned with xdg_positioner\nClick outside to dismiss',
                                                      style: TextStyle(fontSize: 11, color: Colors.white70),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          )
                                        : null,
                                    child: ElevatedButton.icon(
                                      key: _windowPopupButtonKey,
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: Colors.green.shade800,
                                        foregroundColor: Colors.white,
                                      ),
                                      onPressed: () {
                                        setState(() {
                                          _showWindowPopup = !_showWindowPopup;
                                        });
                                      },
                                      icon: const Icon(Icons.open_in_new, size: 16),
                                      label: const Text('Open Window Popup'),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }
}
