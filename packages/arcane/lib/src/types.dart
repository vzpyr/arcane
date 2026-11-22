import 'dart:ui';

enum WlLayer {
  background,
  bottom,
  top,
  overlay,
}

enum WlKeyboardInteractivity {
  none,
  exclusive,
  onDemand,
}

class WlEdges {
  final bool top;
  final bool bottom;
  final bool left;
  final bool right;

  const WlEdges({
    this.top = false,
    this.bottom = false,
    this.left = false,
    this.right = false,
  });

  const WlEdges.all()
      : top = true,
        bottom = true,
        left = true,
        right = true;

  Map<String, dynamic> toMap() => {
        'top': top,
        'bottom': bottom,
        'left': left,
        'right': right,
      };

  factory WlEdges.fromMap(Map<dynamic, dynamic> map) => WlEdges(
        top: map['top'] == true,
        bottom: map['bottom'] == true,
        left: map['left'] == true,
        right: map['right'] == true,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is WlEdges &&
          runtimeType == other.runtimeType &&
          top == other.top &&
          bottom == other.bottom &&
          left == other.left &&
          right == other.right;

  @override
  int get hashCode => Object.hash(top, bottom, left, right);
}

class WlOutputMode {
  final int width;
  final int height;
  final int refreshMilliHz;
  final bool current;
  final bool preferred;

  const WlOutputMode({
    required this.width,
    required this.height,
    required this.refreshMilliHz,
    required this.current,
    required this.preferred,
  });

  factory WlOutputMode.fromMap(Map<dynamic, dynamic> map) => WlOutputMode(
        width: (map['width'] as num?)?.toInt() ?? 0,
        height: (map['height'] as num?)?.toInt() ?? 0,
        refreshMilliHz: (map['refreshMilliHz'] as num?)?.toInt() ?? 0,
        current: map['current'] as bool? ?? false,
        preferred: map['preferred'] as bool? ?? false,
      );

  Map<String, dynamic> toMap() => {
        'width': width,
        'height': height,
        'refreshMilliHz': refreshMilliHz,
        'current': current,
        'preferred': preferred,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is WlOutputMode &&
          width == other.width &&
          height == other.height &&
          refreshMilliHz == other.refreshMilliHz &&
          current == other.current &&
          preferred == other.preferred;

  @override
  int get hashCode =>
      Object.hash(width, height, refreshMilliHz, current, preferred);
}

class WlOutput {
  final int id;
  final String? name;
  final String? description;
  final String make;
  final String model;
  final Offset location;
  final Size physicalSize;
  final int subpixel;
  final String subpixelName;
  final int transform;
  final String transformName;
  final int scale;
  final List<WlOutputMode> modes;
  final Offset? logicalPosition;
  final Size? logicalSize;

  const WlOutput({
    required this.id,
    required this.name,
    required this.description,
    required this.make,
    required this.model,
    required this.location,
    required this.physicalSize,
    required this.subpixel,
    required this.subpixelName,
    required this.transform,
    required this.transformName,
    required this.scale,
    required this.modes,
    required this.logicalPosition,
    required this.logicalSize,
  });

  factory WlOutput.fromMap(Map<dynamic, dynamic> map) {
    final location = map['location'] as Map?;
    final physical = map['physicalSize'] as Map?;
    final logicalPosition = map['logicalPosition'] as Map?;
    final logicalSize = map['logicalSize'] as Map?;
    final modes = map['modes'] as List?;
    return WlOutput(
      id: (map['id'] as num?)?.toInt() ?? 0,
      name: map['name'] as String?,
      description: map['description'] as String?,
      make: map['make'] as String? ?? '',
      model: map['model'] as String? ?? '',
      location: location == null
          ? Offset.zero
          : Offset(
              (location['x'] as num?)?.toDouble() ?? 0,
              (location['y'] as num?)?.toDouble() ?? 0,
            ),
      physicalSize: physical == null
          ? Size.zero
          : Size(
              (physical['width'] as num?)?.toDouble() ?? 0,
              (physical['height'] as num?)?.toDouble() ?? 0,
            ),
      subpixel: (map['subpixel'] as num?)?.toInt() ?? 0,
      subpixelName: map['subpixelName'] as String? ?? 'unknown',
      transform: (map['transform'] as num?)?.toInt() ?? 0,
      transformName: map['transformName'] as String? ?? 'normal',
      scale: (map['scale'] as num?)?.toInt() ?? 1,
      modes: modes == null
          ? const []
          : modes
              .whereType<Map>()
              .map(WlOutputMode.fromMap)
              .toList(growable: false),
      logicalPosition: logicalPosition == null
          ? null
          : Offset(
              (logicalPosition['x'] as num?)?.toDouble() ?? 0,
              (logicalPosition['y'] as num?)?.toDouble() ?? 0,
            ),
      logicalSize: logicalSize == null
          ? null
          : Size(
              (logicalSize['width'] as num?)?.toDouble() ?? 0,
              (logicalSize['height'] as num?)?.toDouble() ?? 0,
            ),
    );
  }

  WlOutputMode? get currentMode {
    for (final mode in modes) {
      if (mode.current) return mode;
    }
    return null;
  }

  WlOutputMode? get preferredMode {
    for (final mode in modes) {
      if (mode.preferred) return mode;
    }
    return null;
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'description': description,
        'make': make,
        'model': model,
        'location': {'x': location.dx, 'y': location.dy},
        'physicalSize': {
          'width': physicalSize.width,
          'height': physicalSize.height,
        },
        'subpixel': subpixel,
        'subpixelName': subpixelName,
        'transform': transform,
        'transformName': transformName,
        'scale': scale,
        'modes': modes.map((e) => e.toMap()).toList(),
        'logicalPosition': logicalPosition == null
            ? null
            : {'x': logicalPosition!.dx, 'y': logicalPosition!.dy},
        'logicalSize': logicalSize == null
            ? null
            : {
                'width': logicalSize!.width,
                'height': logicalSize!.height,
              },
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is WlOutput &&
          id == other.id &&
          name == other.name &&
          description == other.description &&
          make == other.make &&
          model == other.model &&
          location == other.location &&
          physicalSize == other.physicalSize &&
          subpixel == other.subpixel &&
          transform == other.transform &&
          scale == other.scale &&
          logicalPosition == other.logicalPosition &&
          logicalSize == other.logicalSize &&
          _modesEqual(modes, other.modes);

  @override
  int get hashCode => Object.hash(
        id,
        name,
        description,
        make,
        model,
        location,
        physicalSize,
        subpixel,
        transform,
        scale,
        logicalPosition,
        logicalSize,
        Object.hashAll(modes),
      );

  static bool _modesEqual(List<WlOutputMode> a, List<WlOutputMode> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

enum CursorShape {
  defaultShape('default'),
  contextMenu('contextMenu'),
  help('help'),
  pointer('pointer'),
  progress('progress'),
  wait('wait'),
  cell('cell'),
  crosshair('crosshair'),
  text('text'),
  verticalText('verticalText'),
  alias('alias'),
  copy('copy'),
  move('move'),
  noDrop('noDrop'),
  notAllowed('notAllowed'),
  grab('grab'),
  grabbing('grabbing'),
  allScroll('allScroll'),
  colResize('colResize'),
  rowResize('rowResize'),
  nResize('nResize'),
  eResize('eResize'),
  sResize('sResize'),
  wResize('wResize'),
  neResize('neResize'),
  nwResize('nwResize'),
  seResize('seResize'),
  swResize('swResize'),
  ewResize('ewResize'),
  nsResize('nsResize'),
  neswResize('neswResize'),
  nwseResize('nwseResize'),
  zoomIn('zoomIn'),
  zoomOut('zoomOut'),
  none('none');

  final String shapeName;
  const CursorShape(this.shapeName);
}
