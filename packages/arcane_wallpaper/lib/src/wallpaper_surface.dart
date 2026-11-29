import 'dart:async';

import 'package:arcane/arcane.dart';
import 'package:flutter/widgets.dart';

import 'wallpaper_controller.dart';
import 'wallpaper_view.dart';

class WallpaperLayer extends StatelessWidget {
  final WlOutput output;
  final WallpaperController controller;
  final String namespace;
  final Color backgroundColor;
  final FilterQuality filterQuality;
  final bool useOutputAssignment;

  const WallpaperLayer({
    super.key,
    required this.output,
    required this.controller,
    this.namespace = 'arcane-wallpaper',
    this.backgroundColor = const Color(0xFF000000),
    this.filterQuality = FilterQuality.medium,
    this.useOutputAssignment = true,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, child) {
        final assignment = controller.assignmentForOutput(
          useOutputAssignment ? output.id : null,
        );
        final logical = output.logicalSize;
        final scale = output.scale > 0 ? output.scale : 1;
        final targetWidth = logical != null && logical.width > 0
            ? (logical.width * scale).round()
            : null;
        final targetHeight = logical != null && logical.height > 0
            ? (logical.height * scale).round()
            : null;
        return LayerSurface(
          output: output,
          layer: WlLayer.background,
          namespace: namespace,
          anchor: const WlEdges.all(),
          exclusiveZone: 0,
          keyboardInteractivity: WlKeyboardInteractivity.none,
          captureAllInput: false,
          child: AnimatedSwitcher(
            duration: controller.transitionDuration,
            child: WallpaperView(
              key: ValueKey(assignment?.wallpaperId),
              assignment: assignment,
              backgroundColor: backgroundColor,
              filterQuality: filterQuality,
              targetWidth: targetWidth,
              targetHeight: targetHeight,
            ),
          ),
        );
      },
    );
  }
}

class WallpaperSurface extends StatefulWidget {
  final WallpaperController controller;
  final String namespace;
  final Color backgroundColor;
  final FilterQuality filterQuality;
  final bool useOutputAssignments;

  const WallpaperSurface({
    super.key,
    required this.controller,
    this.namespace = 'arcane-wallpaper',
    this.backgroundColor = const Color(0xFF000000),
    this.filterQuality = FilterQuality.medium,
    this.useOutputAssignments = true,
  });

  @override
  State<WallpaperSurface> createState() => _WallpaperSurfaceState();
}

class _WallpaperSurfaceState extends State<WallpaperSurface> {
  StreamSubscription<List<WlOutput>>? _outputsSubscription;

  @override
  void initState() {
    super.initState();
    _outputsSubscription = ShellBridge.instance.onOutputsChanged.listen((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _outputsSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final outputs = ShellOutputs.of(context);
    return ViewCollection(
      views: [
        for (final output in outputs)
          WallpaperLayer(
            key: ValueKey(output.id),
            output: output,
            controller: widget.controller,
            namespace: widget.namespace,
            backgroundColor: widget.backgroundColor,
            filterQuality: widget.filterQuality,
            useOutputAssignment: widget.useOutputAssignments,
          ),
      ],
    );
  }
}
