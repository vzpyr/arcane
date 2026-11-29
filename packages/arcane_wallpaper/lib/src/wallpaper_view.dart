import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import 'wallpaper_models.dart';
import 'wallpaper_source.dart';

class WallpaperView extends StatefulWidget {
  final WallpaperAssignment? assignment;
  final Color backgroundColor;
  final FilterQuality filterQuality;
  final int? targetWidth;
  final int? targetHeight;

  const WallpaperView({
    super.key,
    required this.assignment,
    this.backgroundColor = const Color(0xFF000000),
    this.filterQuality = FilterQuality.medium,
    this.targetWidth,
    this.targetHeight,
  });

  @override
  State<WallpaperView> createState() => _WallpaperViewState();
}

class _WallpaperViewState extends State<WallpaperView> {
  ImageStream? _stream;
  ImageStreamListener? _listener;
  ui.Image? _image;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(WallpaperView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.assignment?.wallpaperId != widget.assignment?.wallpaperId ||
        oldWidget.targetWidth != widget.targetWidth ||
        oldWidget.targetHeight != widget.targetHeight) {
      _resolve();
    }
  }

  void _resolve() {
    _removeListener();
    _image?.dispose();
    _image = null;
    _error = null;
    final source = widget.assignment?.wallpaperId;
    if (source == null || source.isEmpty) return;
    final provider = wallpaperImageProvider(source);
    final width = widget.targetWidth;
    final height = widget.targetHeight;
    final ImageProvider effective = width != null && height != null
        ? ResizeImage(
            provider,
            width: width,
            height: height,
            policy: ResizeImagePolicy.fit,
          )
        : provider;
    final stream = effective.resolve(ImageConfiguration.empty);
    final listener = ImageStreamListener(
      (info, synchronousCall) {
        final image = info.image.clone();
        info.dispose();
        if (!mounted) {
          image.dispose();
          return;
        }
        setState(() {
          _image?.dispose();
          _image = image;
          _error = null;
        });
      },
      onError: (error, stackTrace) {
        if (mounted) {
          setState(() {
            _error = error;
          });
        }
      },
    );
    stream.addListener(listener);
    _stream = stream;
    _listener = listener;
  }

  void _removeListener() {
    final stream = _stream;
    final listener = _listener;
    if (stream != null && listener != null) {
      stream.removeListener(listener);
    }
    _stream = null;
    _listener = null;
  }

  @override
  void dispose() {
    _removeListener();
    _image?.dispose();
    _image = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final assignment = widget.assignment;
    final image = _image;
    if (assignment == null || image == null || _error != null) {
      return SizedBox.expand(
        child: ColoredBox(color: widget.backgroundColor),
      );
    }
    return SizedBox.expand(
      child: ColoredBox(
        color: widget.backgroundColor,
        child: CustomPaint(
          painter: _WallpaperPainter(
            image: image,
            fit: assignment.fit,
            crop: assignment.crop,
            alignment: assignment.alignment,
            filterQuality: widget.filterQuality,
          ),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

class _WallpaperPainter extends CustomPainter {
  final ui.Image image;
  final WallpaperFit fit;
  final Rect? crop;
  final Alignment alignment;
  final FilterQuality filterQuality;

  const _WallpaperPainter({
    required this.image,
    required this.fit,
    required this.crop,
    required this.alignment,
    required this.filterQuality,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final imageSize = Size(
      image.width.toDouble(),
      image.height.toDouble(),
    );
    var source = crop == null
        ? Offset.zero & imageSize
        : Rect.fromLTRB(
            crop!.left * imageSize.width,
            crop!.top * imageSize.height,
            crop!.right * imageSize.width,
            crop!.bottom * imageSize.height,
          );
    source = source.intersect(Offset.zero & imageSize);
    if (source.isEmpty) return;
    final paint = Paint()..filterQuality = filterQuality;
    if (fit == WallpaperFit.tile) {
      _paintTiled(canvas, size, source, paint);
      return;
    }
    final destination = _destination(size, source.size);
    canvas.drawImageRect(image, source, destination, paint);
  }

  Rect _destination(Size size, Size sourceSize) {
    final scale = switch (fit) {
      WallpaperFit.cover => _max(
          size.width / sourceSize.width,
          size.height / sourceSize.height,
        ),
      WallpaperFit.contain => _min(
          size.width / sourceSize.width,
          size.height / sourceSize.height,
        ),
      WallpaperFit.stretch => 1.0,
      WallpaperFit.center => 1.0,
      WallpaperFit.tile => 1.0,
    };
    final width =
        fit == WallpaperFit.stretch ? size.width : sourceSize.width * scale;
    final height =
        fit == WallpaperFit.stretch ? size.height : sourceSize.height * scale;
    final offset = alignment.alongSize(
      Size(size.width - width, size.height - height),
    );
    return Rect.fromLTWH(offset.dx, offset.dy, width, height);
  }

  void _paintTiled(
    Canvas canvas,
    Size size,
    Rect source,
    Paint paint,
  ) {
    final tileWidth = source.width;
    final tileHeight = source.height;
    if (tileWidth <= 0 || tileHeight <= 0) return;
    final offset = alignment.alongSize(
      Size(size.width - tileWidth, size.height - tileHeight),
    );
    final startX = offset.dx % tileWidth - tileWidth;
    final startY = offset.dy % tileHeight - tileHeight;
    for (var y = startY; y < size.height; y += tileHeight) {
      for (var x = startX; x < size.width; x += tileWidth) {
        canvas.drawImageRect(
          image,
          source,
          Rect.fromLTWH(x, y, tileWidth, tileHeight),
          paint,
        );
      }
    }
  }

  double _max(double a, double b) => a > b ? a : b;

  double _min(double a, double b) => a < b ? a : b;

  @override
  bool shouldRepaint(_WallpaperPainter oldDelegate) {
    return oldDelegate.image != image ||
        oldDelegate.fit != fit ||
        oldDelegate.crop != crop ||
        oldDelegate.alignment != alignment ||
        oldDelegate.filterQuality != filterQuality;
  }
}
