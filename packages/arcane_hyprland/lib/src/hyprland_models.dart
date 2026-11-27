int _asInt(Object? value) {
  if (value is num) return value.toInt();
  return int.tryParse('$value') ?? 0;
}

double _asDouble(Object? value) {
  if (value is num) return value.toDouble();
  return double.tryParse('$value') ?? 0;
}

bool _asBool(Object? value) {
  if (value is bool) return value;
  if (value is num) return value != 0;
  final text = '$value'.toLowerCase();
  return text == 'true' || text == '1' || text == 'yes';
}

String _asString(Object? value) => value == null ? '' : '$value';

List<String> _asStrings(Object? value) {
  if (value is! List) return const [];
  return List<String>.unmodifiable(value.map(_asString));
}

List<int> _asInts(Object? value) {
  if (value is! List) return const [];
  return List<int>.unmodifiable(value.map(_asInt));
}

Map<String, dynamic> _asMap(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) {
    return value.map((key, item) => MapEntry('$key', item));
  }
  return const <String, dynamic>{};
}

class HyprlandWorkspaceRef {
  const HyprlandWorkspaceRef({
    required this.address,
    required this.id,
    required this.type,
    required this.name,
    this.raw = const {},
  });

  factory HyprlandWorkspaceRef.fromJson(Map<String, dynamic> json) {
    return HyprlandWorkspaceRef(
      address: _asString(json['address']),
      id: _asInt(json['id']),
      type: _asString(json['type']),
      name: _asString(json['name']),
      raw: json,
    );
  }

  final String address;
  final int id;
  final String type;
  final String name;
  final Map<String, dynamic> raw;

  bool get isSpecial => id < 0 || type == 'special';

  @override
  String toString() => 'HyprlandWorkspaceRef(id: $id, name: $name)';
}

class HyprlandWorkspace {
  const HyprlandWorkspace({
    required this.address,
    required this.id,
    required this.type,
    required this.name,
    required this.monitor,
    required this.monitorId,
    required this.windows,
    required this.hasFullscreen,
    required this.lastWindow,
    required this.lastWindowTitle,
    required this.isPersistent,
    required this.tiledLayout,
    this.raw = const {},
  });

  factory HyprlandWorkspace.fromJson(Map<String, dynamic> json) {
    return HyprlandWorkspace(
      address: _asString(json['address']),
      id: _asInt(json['id']),
      type: _asString(json['type']),
      name: _asString(json['name']),
      monitor: _asString(json['monitor']),
      monitorId: _asInt(json['monitorID']),
      windows: _asInt(json['windows']),
      hasFullscreen: _asBool(json['hasfullscreen']),
      lastWindow: _asString(json['lastwindow']),
      lastWindowTitle: _asString(json['lastwindowtitle']),
      isPersistent: _asBool(json['ispersistent']),
      tiledLayout: _asString(json['tiledLayout']),
      raw: json,
    );
  }

  final String address;
  final int id;
  final String type;
  final String name;
  final String monitor;
  final int monitorId;
  final int windows;
  final bool hasFullscreen;
  final String lastWindow;
  final String lastWindowTitle;
  final bool isPersistent;
  final String tiledLayout;
  final Map<String, dynamic> raw;

  bool get isSpecial => id < 0 || type == 'special';

  HyprlandWorkspaceRef get ref => HyprlandWorkspaceRef(
        address: address,
        id: id,
        type: type,
        name: name,
        raw: raw,
      );

  HyprlandWorkspace copyWith({
    int? id,
    String? name,
    String? monitor,
    int? monitorId,
    int? windows,
  }) {
    return HyprlandWorkspace(
      address: address,
      id: id ?? this.id,
      type: type,
      name: name ?? this.name,
      monitor: monitor ?? this.monitor,
      monitorId: monitorId ?? this.monitorId,
      windows: windows ?? this.windows,
      hasFullscreen: hasFullscreen,
      lastWindow: lastWindow,
      lastWindowTitle: lastWindowTitle,
      isPersistent: isPersistent,
      tiledLayout: tiledLayout,
      raw: raw,
    );
  }

  @override
  String toString() => 'HyprlandWorkspace(id: $id, name: $name)';
}

class HyprlandMonitorHardware {
  const HyprlandMonitorHardware({
    required this.backend,
    required this.hdr,
    required this.chroma,
    required this.bt2020,
    required this.vrrCapable,
    this.raw = const {},
  });

  factory HyprlandMonitorHardware.fromJson(Map<String, dynamic> json) {
    return HyprlandMonitorHardware(
      backend: _asString(json['backend']),
      hdr: _asBool(json['hdr']),
      chroma: _asBool(json['chroma']),
      bt2020: _asBool(json['bt2020']),
      vrrCapable: _asBool(json['vrrCapable']),
      raw: json,
    );
  }

  final String backend;
  final bool hdr;
  final bool chroma;
  final bool bt2020;
  final bool vrrCapable;
  final Map<String, dynamic> raw;
}

class HyprlandMonitor {
  const HyprlandMonitor({
    required this.id,
    required this.name,
    required this.description,
    required this.make,
    required this.model,
    required this.serial,
    required this.width,
    required this.height,
    required this.physicalWidth,
    required this.physicalHeight,
    required this.refreshRate,
    required this.x,
    required this.y,
    required this.activeWorkspace,
    required this.specialWorkspace,
    required this.reserved,
    required this.scale,
    required this.transform,
    required this.focused,
    required this.dpmsStatus,
    required this.vrr,
    required this.solitary,
    required this.solitaryBlockedBy,
    required this.activelyTearing,
    required this.tearingBlockedBy,
    required this.directScanoutTo,
    required this.directScanoutBlockedBy,
    required this.disabled,
    required this.currentFormat,
    required this.mirrorOf,
    required this.availableModes,
    required this.colorManagementPreset,
    required this.sdrBrightness,
    required this.sdrSaturation,
    required this.sdrMinLuminance,
    required this.sdrMaxLuminance,
    required this.hardwareCursorsInUse,
    required this.hardwareDetails,
    this.raw = const {},
  });

  factory HyprlandMonitor.fromJson(Map<String, dynamic> json) {
    return HyprlandMonitor(
      id: _asInt(json['id']),
      name: _asString(json['name']),
      description: _asString(json['description']),
      make: _asString(json['make']),
      model: _asString(json['model']),
      serial: _asString(json['serial']),
      width: _asInt(json['width']),
      height: _asInt(json['height']),
      physicalWidth: _asInt(json['physicalWidth']),
      physicalHeight: _asInt(json['physicalHeight']),
      refreshRate: _asDouble(json['refreshRate']),
      x: _asInt(json['x']),
      y: _asInt(json['y']),
      activeWorkspace: HyprlandWorkspaceRef.fromJson(
        _asMap(json['activeWorkspace']),
      ),
      specialWorkspace: HyprlandWorkspaceRef.fromJson(
        _asMap(json['specialWorkspace']),
      ),
      reserved: _asInts(json['reserved']),
      scale: _asDouble(json['scale']),
      transform: _asInt(json['transform']),
      focused: _asBool(json['focused']),
      dpmsStatus: _asBool(json['dpmsStatus']),
      vrr: _asBool(json['vrr']),
      solitary: _asString(json['solitary']),
      solitaryBlockedBy: _asStrings(json['solitaryBlockedBy']),
      activelyTearing: _asBool(json['activelyTearing']),
      tearingBlockedBy: _asStrings(json['tearingBlockedBy']),
      directScanoutTo: _asString(json['directScanoutTo']),
      directScanoutBlockedBy: _asStrings(json['directScanoutBlockedBy']),
      disabled: _asBool(json['disabled']),
      currentFormat: _asString(json['currentFormat']),
      mirrorOf: _asString(json['mirrorOf']),
      availableModes: _asStrings(json['availableModes']),
      colorManagementPreset: _asString(json['colorManagementPreset']),
      sdrBrightness: _asDouble(json['sdrBrightness']),
      sdrSaturation: _asDouble(json['sdrSaturation']),
      sdrMinLuminance: _asDouble(json['sdrMinLuminance']),
      sdrMaxLuminance: _asDouble(json['sdrMaxLuminance']),
      hardwareCursorsInUse: _asBool(json['hardwareCursorsInUse']),
      hardwareDetails: HyprlandMonitorHardware.fromJson(
        _asMap(json['hardwareDetails']),
      ),
      raw: json,
    );
  }

  final int id;
  final String name;
  final String description;
  final String make;
  final String model;
  final String serial;
  final int width;
  final int height;
  final int physicalWidth;
  final int physicalHeight;
  final double refreshRate;
  final int x;
  final int y;
  final HyprlandWorkspaceRef activeWorkspace;
  final HyprlandWorkspaceRef specialWorkspace;
  final List<int> reserved;
  final double scale;
  final int transform;
  final bool focused;
  final bool dpmsStatus;
  final bool vrr;
  final String solitary;
  final List<String> solitaryBlockedBy;
  final bool activelyTearing;
  final List<String> tearingBlockedBy;
  final String directScanoutTo;
  final List<String> directScanoutBlockedBy;
  final bool disabled;
  final String currentFormat;
  final String mirrorOf;
  final List<String> availableModes;
  final String colorManagementPreset;
  final double sdrBrightness;
  final double sdrSaturation;
  final double sdrMinLuminance;
  final double sdrMaxLuminance;
  final bool hardwareCursorsInUse;
  final HyprlandMonitorHardware hardwareDetails;
  final Map<String, dynamic> raw;

  @override
  String toString() => 'HyprlandMonitor(id: $id, name: $name)';
}

class HyprlandClient {
  const HyprlandClient({
    required this.address,
    required this.mapped,
    required this.hidden,
    required this.visible,
    required this.acceptsInput,
    required this.at,
    required this.size,
    required this.workspace,
    required this.floating,
    required this.monitor,
    required this.windowClass,
    required this.title,
    required this.initialClass,
    required this.initialTitle,
    required this.pid,
    required this.xwayland,
    required this.pinned,
    required this.pinFullscreened,
    required this.fullscreen,
    required this.fullscreenClient,
    required this.fullscreenHandler,
    required this.allowedOverFullscreen,
    required this.grouped,
    required this.tags,
    required this.swallowing,
    required this.focusHistoryId,
    required this.inhibitingIdle,
    required this.xdgTag,
    required this.xdgDescription,
    required this.contentType,
    required this.tearingHint,
    required this.stableId,
    this.raw = const {},
  });

  factory HyprlandClient.fromJson(Map<String, dynamic> json) {
    return HyprlandClient(
      address: _asString(json['address']),
      mapped: _asBool(json['mapped']),
      hidden: _asBool(json['hidden']),
      visible: _asBool(json['visible']),
      acceptsInput: _asBool(json['acceptsInput']),
      at: _asInts(json['at']),
      size: _asInts(json['size']),
      workspace: HyprlandWorkspaceRef.fromJson(_asMap(json['workspace'])),
      floating: _asBool(json['floating']),
      monitor: _asInt(json['monitor']),
      windowClass: _asString(json['class']),
      title: _asString(json['title']),
      initialClass: _asString(json['initialClass']),
      initialTitle: _asString(json['initialTitle']),
      pid: _asInt(json['pid']),
      xwayland: _asBool(json['xwayland']),
      pinned: _asBool(json['pinned']),
      pinFullscreened: _asBool(json['pinFullscreened']),
      fullscreen: _asInt(json['fullscreen']),
      fullscreenClient: _asInt(json['fullscreenClient']),
      fullscreenHandler: _asString(json['fullscreenHandler']),
      allowedOverFullscreen: _asBool(json['allowedOverFullscreen']),
      grouped: _asStrings(json['grouped']),
      tags: _asStrings(json['tags']),
      swallowing: _asString(json['swallowing']),
      focusHistoryId: _asInt(json['focusHistoryID']),
      inhibitingIdle: _asBool(json['inhibitingIdle']),
      xdgTag: _asString(json['xdgTag']),
      xdgDescription: _asString(json['xdgDescription']),
      contentType: _asString(json['contentType']),
      tearingHint: _asBool(json['tearingHint']),
      stableId: _asString(json['stableId']),
      raw: json,
    );
  }

  final String address;
  final bool mapped;
  final bool hidden;
  final bool visible;
  final bool acceptsInput;
  final List<int> at;
  final List<int> size;
  final HyprlandWorkspaceRef workspace;
  final bool floating;
  final int monitor;
  final String windowClass;
  final String title;
  final String initialClass;
  final String initialTitle;
  final int pid;
  final bool xwayland;
  final bool pinned;
  final bool pinFullscreened;
  final int fullscreen;
  final int fullscreenClient;
  final String fullscreenHandler;
  final bool allowedOverFullscreen;
  final List<String> grouped;
  final List<String> tags;
  final String swallowing;
  final int focusHistoryId;
  final bool inhibitingIdle;
  final String xdgTag;
  final String xdgDescription;
  final String contentType;
  final bool tearingHint;
  final String stableId;
  final Map<String, dynamic> raw;

  int get x => at.isEmpty ? 0 : at[0];

  int get y => at.length < 2 ? 0 : at[1];

  int get width => size.isEmpty ? 0 : size[0];

  int get height => size.length < 2 ? 0 : size[1];

  HyprlandClient copyWith({
    HyprlandWorkspaceRef? workspace,
    String? title,
    bool? hidden,
    bool? floating,
    bool? pinned,
    int? fullscreen,
    int? fullscreenClient,
  }) {
    return HyprlandClient(
      address: address,
      mapped: mapped,
      hidden: hidden ?? this.hidden,
      visible: visible,
      acceptsInput: acceptsInput,
      at: at,
      size: size,
      workspace: workspace ?? this.workspace,
      floating: floating ?? this.floating,
      monitor: monitor,
      windowClass: windowClass,
      title: title ?? this.title,
      initialClass: initialClass,
      initialTitle: initialTitle,
      pid: pid,
      xwayland: xwayland,
      pinned: pinned ?? this.pinned,
      pinFullscreened: pinFullscreened,
      fullscreen: fullscreen ?? this.fullscreen,
      fullscreenClient: fullscreenClient ?? this.fullscreenClient,
      fullscreenHandler: fullscreenHandler,
      allowedOverFullscreen: allowedOverFullscreen,
      grouped: grouped,
      tags: tags,
      swallowing: swallowing,
      focusHistoryId: focusHistoryId,
      inhibitingIdle: inhibitingIdle,
      xdgTag: xdgTag,
      xdgDescription: xdgDescription,
      contentType: contentType,
      tearingHint: tearingHint,
      stableId: stableId,
      raw: raw,
    );
  }

  @override
  String toString() => 'HyprlandClient(address: $address, class: $windowClass)';
}

class HyprlandLayer {
  const HyprlandLayer({
    required this.address,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    required this.alpha,
    required this.namespace,
    required this.pid,
    this.raw = const {},
  });

  factory HyprlandLayer.fromJson(Map<String, dynamic> json) {
    return HyprlandLayer(
      address: _asString(json['address']),
      x: _asInt(json['x']),
      y: _asInt(json['y']),
      width: _asInt(json['w']),
      height: _asInt(json['h']),
      alpha: _asDouble(json['alpha']),
      namespace: _asString(json['namespace']),
      pid: _asInt(json['pid']),
      raw: json,
    );
  }

  final String address;
  final int x;
  final int y;
  final int width;
  final int height;
  final double alpha;
  final String namespace;
  final int pid;
  final Map<String, dynamic> raw;
}

typedef HyprlandLayerMap = Map<String, Map<int, List<HyprlandLayer>>>;

class HyprlandMouse {
  const HyprlandMouse({
    required this.address,
    required this.name,
    required this.defaultSpeed,
    required this.scrollFactor,
    this.raw = const {},
  });

  factory HyprlandMouse.fromJson(Map<String, dynamic> json) {
    return HyprlandMouse(
      address: _asString(json['address']),
      name: _asString(json['name']),
      defaultSpeed: _asDouble(json['defaultSpeed']),
      scrollFactor: _asDouble(json['scrollFactor']),
      raw: json,
    );
  }

  final String address;
  final String name;
  final double defaultSpeed;
  final double scrollFactor;
  final Map<String, dynamic> raw;
}

class HyprlandKeyboard {
  const HyprlandKeyboard({
    required this.address,
    required this.name,
    required this.rules,
    required this.model,
    required this.layout,
    required this.variant,
    required this.options,
    required this.activeLayoutIndex,
    required this.activeKeymap,
    required this.capsLock,
    required this.numLock,
    required this.main,
    this.raw = const {},
  });

  factory HyprlandKeyboard.fromJson(Map<String, dynamic> json) {
    return HyprlandKeyboard(
      address: _asString(json['address']),
      name: _asString(json['name']),
      rules: _asString(json['rules']),
      model: _asString(json['model']),
      layout: _asString(json['layout']),
      variant: _asString(json['variant']),
      options: _asString(json['options']),
      activeLayoutIndex: _asInt(json['active_layout_index']),
      activeKeymap: _asString(json['active_keymap']),
      capsLock: _asBool(json['capsLock']),
      numLock: _asBool(json['numLock']),
      main: _asBool(json['main']),
      raw: json,
    );
  }

  final String address;
  final String name;
  final String rules;
  final String model;
  final String layout;
  final String variant;
  final String options;
  final int activeLayoutIndex;
  final String activeKeymap;
  final bool capsLock;
  final bool numLock;
  final bool main;
  final Map<String, dynamic> raw;

  HyprlandKeyboard copyWith({
    int? activeLayoutIndex,
    String? activeKeymap,
  }) {
    return HyprlandKeyboard(
      address: address,
      name: name,
      rules: rules,
      model: model,
      layout: layout,
      variant: variant,
      options: options,
      activeLayoutIndex: activeLayoutIndex ?? this.activeLayoutIndex,
      activeKeymap: activeKeymap ?? this.activeKeymap,
      capsLock: capsLock,
      numLock: numLock,
      main: main,
      raw: raw,
    );
  }
}

class HyprlandTablet {
  const HyprlandTablet({
    required this.address,
    required this.type,
    required this.name,
    this.raw = const {},
  });

  factory HyprlandTablet.fromJson(Map<String, dynamic> json) {
    return HyprlandTablet(
      address: _asString(json['address']),
      type: _asString(json['type']),
      name: _asString(json['name']),
      raw: json,
    );
  }

  final String address;
  final String type;
  final String name;
  final Map<String, dynamic> raw;
}

class HyprlandTouch {
  const HyprlandTouch({
    required this.address,
    required this.name,
    this.raw = const {},
  });

  factory HyprlandTouch.fromJson(Map<String, dynamic> json) {
    return HyprlandTouch(
      address: _asString(json['address']),
      name: _asString(json['name']),
      raw: json,
    );
  }

  final String address;
  final String name;
  final Map<String, dynamic> raw;
}

class HyprlandSwitch {
  const HyprlandSwitch({
    required this.address,
    required this.name,
    this.raw = const {},
  });

  factory HyprlandSwitch.fromJson(Map<String, dynamic> json) {
    return HyprlandSwitch(
      address: _asString(json['address']),
      name: _asString(json['name']),
      raw: json,
    );
  }

  final String address;
  final String name;
  final Map<String, dynamic> raw;
}

class HyprlandDevices {
  const HyprlandDevices({
    required this.mice,
    required this.keyboards,
    required this.tablets,
    required this.touch,
    required this.switches,
  });

  const HyprlandDevices.empty()
      : mice = const [],
        keyboards = const [],
        tablets = const [],
        touch = const [],
        switches = const [];

  factory HyprlandDevices.fromJson(Map<String, dynamic> json) {
    return HyprlandDevices(
      mice: _parseList(json['mice'], HyprlandMouse.fromJson),
      keyboards: _parseList(json['keyboards'], HyprlandKeyboard.fromJson),
      tablets: _parseList(json['tablets'], HyprlandTablet.fromJson),
      touch: _parseList(json['touch'], HyprlandTouch.fromJson),
      switches: _parseList(json['switches'], HyprlandSwitch.fromJson),
    );
  }

  final List<HyprlandMouse> mice;
  final List<HyprlandKeyboard> keyboards;
  final List<HyprlandTablet> tablets;
  final List<HyprlandTouch> touch;
  final List<HyprlandSwitch> switches;

  HyprlandKeyboard? get mainKeyboard {
    for (final keyboard in keyboards) {
      if (keyboard.main) return keyboard;
    }
    return keyboards.isEmpty ? null : keyboards.first;
  }

  HyprlandDevices copyWith({List<HyprlandKeyboard>? keyboards}) {
    return HyprlandDevices(
      mice: mice,
      keyboards: keyboards ?? this.keyboards,
      tablets: tablets,
      touch: touch,
      switches: switches,
    );
  }
}

class HyprlandBind {
  const HyprlandBind({
    required this.locked,
    required this.mouse,
    required this.release,
    required this.repeat,
    required this.longPress,
    required this.nonConsuming,
    required this.autoConsuming,
    required this.hasDescription,
    required this.modmask,
    required this.submap,
    required this.submapUniversal,
    required this.key,
    required this.keycode,
    required this.catchAll,
    required this.description,
    required this.allowInputCapture,
    required this.dispatcher,
    required this.arg,
    this.raw = const {},
  });

  factory HyprlandBind.fromJson(Map<String, dynamic> json) {
    return HyprlandBind(
      locked: _asBool(json['locked']),
      mouse: _asBool(json['mouse']),
      release: _asBool(json['release']),
      repeat: _asBool(json['repeat']),
      longPress: _asBool(json['longPress']),
      nonConsuming: _asBool(json['non_consuming']),
      autoConsuming: _asBool(json['auto_consuming']),
      hasDescription: _asBool(json['has_description']),
      modmask: _asInt(json['modmask']),
      submap: _asString(json['submap']),
      submapUniversal: _asString(json['submap_universal']),
      key: _asString(json['key']),
      keycode: _asInt(json['keycode']),
      catchAll: _asBool(json['catch_all']),
      description: _asString(json['description']),
      allowInputCapture: _asBool(json['allow_input_capture']),
      dispatcher: _asString(json['dispatcher']),
      arg: _asString(json['arg']),
      raw: json,
    );
  }

  final bool locked;
  final bool mouse;
  final bool release;
  final bool repeat;
  final bool longPress;
  final bool nonConsuming;
  final bool autoConsuming;
  final bool hasDescription;
  final int modmask;
  final String submap;
  final String submapUniversal;
  final String key;
  final int keycode;
  final bool catchAll;
  final String description;
  final bool allowInputCapture;
  final String dispatcher;
  final String arg;
  final Map<String, dynamic> raw;
}

class HyprlandVersion {
  const HyprlandVersion({
    required this.branch,
    required this.commit,
    required this.version,
    required this.dirty,
    required this.commitMessage,
    required this.commitDate,
    required this.tag,
    required this.commits,
    required this.buildAquamarine,
    required this.buildHyprlang,
    required this.buildHyprutils,
    required this.buildHyprcursor,
    required this.buildHyprgraphics,
    required this.systemAquamarine,
    required this.systemHyprlang,
    required this.systemHyprutils,
    required this.systemHyprcursor,
    required this.systemHyprgraphics,
    required this.abiHash,
    required this.flags,
    this.raw = const {},
  });

  factory HyprlandVersion.fromJson(Map<String, dynamic> json) {
    return HyprlandVersion(
      branch: _asString(json['branch']),
      commit: _asString(json['commit']),
      version: _asString(json['version']),
      dirty: _asBool(json['dirty']),
      commitMessage: _asString(json['commit_message']),
      commitDate: _asString(json['commit_date']),
      tag: _asString(json['tag']),
      commits: _asInt(json['commits']),
      buildAquamarine: _asString(json['buildAquamarine']),
      buildHyprlang: _asString(json['buildHyprlang']),
      buildHyprutils: _asString(json['buildHyprutils']),
      buildHyprcursor: _asString(json['buildHyprcursor']),
      buildHyprgraphics: _asString(json['buildHyprgraphics']),
      systemAquamarine: _asString(json['systemAquamarine']),
      systemHyprlang: _asString(json['systemHyprlang']),
      systemHyprutils: _asString(json['systemHyprutils']),
      systemHyprcursor: _asString(json['systemHyprcursor']),
      systemHyprgraphics: _asString(json['systemHyprgraphics']),
      abiHash: _asString(json['abiHash']),
      flags: _asStrings(json['flags']),
      raw: json,
    );
  }

  final String branch;
  final String commit;
  final String version;
  final bool dirty;
  final String commitMessage;
  final String commitDate;
  final String tag;
  final int commits;
  final String buildAquamarine;
  final String buildHyprlang;
  final String buildHyprutils;
  final String buildHyprcursor;
  final String buildHyprgraphics;
  final String systemAquamarine;
  final String systemHyprlang;
  final String systemHyprutils;
  final String systemHyprcursor;
  final String systemHyprgraphics;
  final String abiHash;
  final List<String> flags;
  final Map<String, dynamic> raw;
}

List<T> _parseList<T>(
  Object? value,
  T Function(Map<String, dynamic>) parse,
) {
  if (value is! List) return const [];
  return List<T>.unmodifiable(
    value.whereType<Map<String, dynamic>>().map(parse),
  );
}
