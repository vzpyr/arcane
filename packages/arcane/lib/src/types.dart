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

class WlOutput {
  final int id;
  final String name;
  final Size logicalSize;
  final double scale;

  const WlOutput({
    required this.id,
    required this.name,
    required this.logicalSize,
    required this.scale,
  });

  factory WlOutput.fromMap(Map<dynamic, dynamic> map) => WlOutput(
        id: map['id'] as int,
        name: map['name'] as String,
        logicalSize: Size(
          (map['width'] as num).toDouble(),
          (map['height'] as num).toDouble(),
        ),
        scale: (map['scale'] as num).toDouble(),
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'width': logicalSize.width,
        'height': logicalSize.height,
        'scale': scale,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is WlOutput &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          name == other.name &&
          logicalSize == other.logicalSize &&
          scale == other.scale;

  @override
  int get hashCode => Object.hash(id, name, logicalSize, scale);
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
