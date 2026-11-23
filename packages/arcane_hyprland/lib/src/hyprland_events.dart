abstract class HyprlandEvent {
  const HyprlandEvent({required this.eventName, required this.data});

  final String eventName;
  final String data;

  @override
  String toString() => '$eventName>>$data';
}

class HyprlandRawEvent {
  const HyprlandRawEvent(this.name, this.data);

  final String name;
  final String data;

  @override
  String toString() => '$name>>$data';
}

class HyprlandWorkspaceEvent extends HyprlandEvent {
  HyprlandWorkspaceEvent(String data)
      : name = data,
        super(eventName: 'workspace', data: data);

  final String name;
}

class HyprlandWorkspaceV2Event extends HyprlandEvent {
  HyprlandWorkspaceV2Event(String data) : this._(data, _split(data, 2));

  HyprlandWorkspaceV2Event._(String data, List<String> parts)
      : id = _parseInt(parts[0]),
        name = parts[1],
        super(eventName: 'workspacev2', data: data);

  final int id;
  final String name;
}

class HyprlandFocusedMonitorEvent extends HyprlandEvent {
  HyprlandFocusedMonitorEvent(String data) : this._(data, _split(data, 2));

  HyprlandFocusedMonitorEvent._(String data, List<String> parts)
      : monitor = parts[0],
        workspace = parts[1],
        super(eventName: 'focusedmon', data: data);

  final String monitor;
  final String workspace;
}

class HyprlandFocusedMonitorV2Event extends HyprlandEvent {
  HyprlandFocusedMonitorV2Event(String data) : this._(data, _split(data, 2));

  HyprlandFocusedMonitorV2Event._(String data, List<String> parts)
      : monitor = parts[0],
        workspaceId = _parseInt(parts[1]),
        super(eventName: 'focusedmonv2', data: data);

  final String monitor;
  final int workspaceId;
}

class HyprlandActiveWindowEvent extends HyprlandEvent {
  HyprlandActiveWindowEvent(String data) : this._(data, _split(data, 2));

  HyprlandActiveWindowEvent._(String data, List<String> parts)
      : clientClass = parts[0],
        title = parts[1],
        super(eventName: 'activewindow', data: data);

  final String clientClass;
  final String title;
}

class HyprlandActiveWindowV2Event extends HyprlandEvent {
  HyprlandActiveWindowV2Event(String data)
      : address = data.trim(),
        super(eventName: 'activewindowv2', data: data);

  final String address;
}

class HyprlandOpenWindowEvent extends HyprlandEvent {
  HyprlandOpenWindowEvent(String data) : this._(data, _split(data, 4));

  HyprlandOpenWindowEvent._(String data, List<String> parts)
      : address = parts[0],
        workspace = parts[1],
        clientClass = parts[2],
        title = parts[3],
        super(eventName: 'openwindow', data: data);

  final String address;
  final String workspace;
  final String clientClass;
  final String title;
}

class HyprlandCloseWindowEvent extends HyprlandEvent {
  HyprlandCloseWindowEvent(String data)
      : address = data.trim(),
        super(eventName: 'closewindow', data: data);

  final String address;
}

class HyprlandMoveWindowEvent extends HyprlandEvent {
  HyprlandMoveWindowEvent(String data) : this._(data, _split(data, 2));

  HyprlandMoveWindowEvent._(String data, List<String> parts)
      : address = parts[0],
        workspace = parts[1],
        super(eventName: 'movewindow', data: data);

  final String address;
  final String workspace;
}

class HyprlandMoveWindowV2Event extends HyprlandEvent {
  HyprlandMoveWindowV2Event(String data) : this._(data, _split(data, 3));

  HyprlandMoveWindowV2Event._(String data, List<String> parts)
      : address = parts[0],
        workspaceId = _parseInt(parts[1]),
        workspace = parts[2],
        super(eventName: 'movewindowv2', data: data);

  final String address;
  final int workspaceId;
  final String workspace;
}

class HyprlandSubmapEvent extends HyprlandEvent {
  HyprlandSubmapEvent(String data)
      : name = data,
        super(eventName: 'submap', data: data);

  final String name;
}

class HyprlandActiveLayoutEvent extends HyprlandEvent {
  HyprlandActiveLayoutEvent(String data) : this._(data, _split(data, 2));

  HyprlandActiveLayoutEvent._(String data, List<String> parts)
      : keyboard = parts[0],
        layout = parts[1],
        super(eventName: 'activelayout', data: data);

  final String keyboard;
  final String layout;
}

class HyprlandUrgentEvent extends HyprlandEvent {
  HyprlandUrgentEvent(String data)
      : address = data.trim(),
        super(eventName: 'urgent', data: data);

  final String address;
}

class HyprlandMonitorAddedEvent extends HyprlandEvent {
  HyprlandMonitorAddedEvent(String data)
      : monitor = data,
        super(eventName: 'monitoradded', data: data);

  final String monitor;
}

class HyprlandMonitorAddedV2Event extends HyprlandEvent {
  HyprlandMonitorAddedV2Event(String data) : this._(data, _split(data, 3));

  HyprlandMonitorAddedV2Event._(String data, List<String> parts)
      : id = _parseInt(parts[0]),
        monitor = parts[1],
        description = parts[2],
        super(eventName: 'monitoraddedv2', data: data);

  final int id;
  final String monitor;
  final String description;
}

class HyprlandMonitorRemovedEvent extends HyprlandEvent {
  HyprlandMonitorRemovedEvent(String data)
      : monitor = data,
        super(eventName: 'monitorremoved', data: data);

  final String monitor;
}

class HyprlandCreateWorkspaceEvent extends HyprlandEvent {
  HyprlandCreateWorkspaceEvent(String data)
      : name = data,
        super(eventName: 'createworkspace', data: data);

  final String name;
}

class HyprlandCreateWorkspaceV2Event extends HyprlandEvent {
  HyprlandCreateWorkspaceV2Event(String data) : this._(data, _split(data, 2));

  HyprlandCreateWorkspaceV2Event._(String data, List<String> parts)
      : id = _parseInt(parts[0]),
        name = parts[1],
        super(eventName: 'createworkspacev2', data: data);

  final int id;
  final String name;
}

class HyprlandDestroyWorkspaceEvent extends HyprlandEvent {
  HyprlandDestroyWorkspaceEvent(String data)
      : name = data,
        super(eventName: 'destroyworkspace', data: data);

  final String name;
}

class HyprlandDestroyWorkspaceV2Event extends HyprlandEvent {
  HyprlandDestroyWorkspaceV2Event(String data) : this._(data, _split(data, 2));

  HyprlandDestroyWorkspaceV2Event._(String data, List<String> parts)
      : id = _parseInt(parts[0]),
        name = parts[1],
        super(eventName: 'destroyworkspacev2', data: data);

  final int id;
  final String name;
}

class HyprlandMoveWorkspaceEvent extends HyprlandEvent {
  HyprlandMoveWorkspaceEvent(String data) : this._(data, _splitLast(data, 2));

  HyprlandMoveWorkspaceEvent._(String data, List<String> parts)
      : workspace = parts[0],
        monitor = parts[1],
        super(eventName: 'moveworkspace', data: data);

  final String workspace;
  final String monitor;
}

class HyprlandMoveWorkspaceV2Event extends HyprlandEvent {
  HyprlandMoveWorkspaceV2Event(String data)
      : this._(data, _splitIdThenLast(data));

  HyprlandMoveWorkspaceV2Event._(String data, List<String> parts)
      : id = _parseInt(parts[0]),
        workspace = parts[1],
        monitor = parts[2],
        super(eventName: 'moveworkspacev2', data: data);

  final int id;
  final String workspace;
  final String monitor;
}

class HyprlandRenameWorkspaceEvent extends HyprlandEvent {
  HyprlandRenameWorkspaceEvent(String data) : this._(data, _split(data, 2));

  HyprlandRenameWorkspaceEvent._(String data, List<String> parts)
      : id = _parseInt(parts[0]),
        name = parts[1],
        super(eventName: 'renameworkspace', data: data);

  final int id;
  final String name;
}

class HyprlandActiveSpecialEvent extends HyprlandEvent {
  HyprlandActiveSpecialEvent(String data) : this._(data, _splitLast(data, 2));

  HyprlandActiveSpecialEvent._(String data, List<String> parts)
      : workspace = parts[0],
        monitor = parts[1],
        super(eventName: 'activespecial', data: data);

  final String workspace;
  final String monitor;
}

class HyprlandActiveSpecialV2Event extends HyprlandEvent {
  HyprlandActiveSpecialV2Event(String data)
      : this._(data, _splitIdThenLast(data));

  HyprlandActiveSpecialV2Event._(String data, List<String> parts)
      : id = _parseInt(parts[0]),
        workspace = parts[1],
        monitor = parts[2],
        super(eventName: 'activespecialv2', data: data);

  final int id;
  final String workspace;
  final String monitor;
}

class HyprlandFullscreenEvent extends HyprlandEvent {
  HyprlandFullscreenEvent(String data)
      : mode = _parseInt(data),
        super(eventName: 'fullscreen', data: data);

  final int mode;
}

class HyprlandPinEvent extends HyprlandEvent {
  HyprlandPinEvent(String data) : this._(data, _split(data, 2));

  HyprlandPinEvent._(String data, List<String> parts)
      : address = parts[0],
        pinned = _parseBool(parts[1]),
        super(eventName: 'pin', data: data);

  final String address;
  final bool pinned;
}

class HyprlandOpenLayerEvent extends HyprlandEvent {
  HyprlandOpenLayerEvent(String data)
      : namespace = data,
        super(eventName: 'openlayer', data: data);

  final String namespace;
}

class HyprlandCloseLayerEvent extends HyprlandEvent {
  HyprlandCloseLayerEvent(String data)
      : namespace = data,
        super(eventName: 'closelayer', data: data);

  final String namespace;
}

class HyprlandConfigReloadedEvent extends HyprlandEvent {
  HyprlandConfigReloadedEvent(String data)
      : super(eventName: 'configreloaded', data: data);
}

class HyprlandChangeFloatingModeEvent extends HyprlandEvent {
  HyprlandChangeFloatingModeEvent(String data) : this._(data, _split(data, 2));

  HyprlandChangeFloatingModeEvent._(String data, List<String> parts)
      : address = parts[0],
        floating = _parseBool(parts[1]),
        super(eventName: 'changefloatingmode', data: data);

  final String address;
  final bool floating;
}

class HyprlandMinimizeEvent extends HyprlandEvent {
  HyprlandMinimizeEvent(String data) : this._(data, _split(data, 2));

  HyprlandMinimizeEvent._(String data, List<String> parts)
      : address = parts[0],
        minimized = _parseBool(parts[1]),
        super(eventName: 'minimize', data: data);

  final String address;
  final bool minimized;
}

class HyprlandScreencastEvent extends HyprlandEvent {
  HyprlandScreencastEvent(String data) : this._(data, _split(data, 2));

  HyprlandScreencastEvent._(String data, List<String> parts)
      : owner = parts[0],
        active = _parseBool(parts[1]),
        super(eventName: 'screencast', data: data);

  final String owner;
  final bool active;
}

class HyprlandWindowTitleEvent extends HyprlandEvent {
  HyprlandWindowTitleEvent(String data)
      : address = data.trim(),
        super(eventName: 'windowtitle', data: data);

  final String address;
}

class HyprlandWindowTitleV2Event extends HyprlandEvent {
  HyprlandWindowTitleV2Event(String data) : this._(data, _split(data, 2));

  HyprlandWindowTitleV2Event._(String data, List<String> parts)
      : address = parts[0],
        title = parts[1],
        super(eventName: 'windowtitlev2', data: data);

  final String address;
  final String title;
}

class HyprlandToggleGroupEvent extends HyprlandEvent {
  HyprlandToggleGroupEvent(String data)
      : address = data.trim(),
        super(eventName: 'togglegroup', data: data);

  final String address;
}

class HyprlandMoveIntoGroupEvent extends HyprlandEvent {
  HyprlandMoveIntoGroupEvent(String data)
      : address = data.trim(),
        super(eventName: 'moveintogroup', data: data);

  final String address;
}

class HyprlandMoveOutOfGroupEvent extends HyprlandEvent {
  HyprlandMoveOutOfGroupEvent(String data)
      : address = data.trim(),
        super(eventName: 'moveoutofgroup', data: data);

  final String address;
}

class HyprlandMoveWindowOrGroupEvent extends HyprlandEvent {
  HyprlandMoveWindowOrGroupEvent(String data)
      : address = data.trim(),
        super(eventName: 'movewindoworgroup', data: data);

  final String address;
}

class HyprlandLockGroupsEvent extends HyprlandEvent {
  HyprlandLockGroupsEvent(String data)
      : locked = _parseBool(data),
        super(eventName: 'lockgroups', data: data);

  final bool locked;
}

class HyprlandIgnoreGroupLockEvent extends HyprlandEvent {
  HyprlandIgnoreGroupLockEvent(String data)
      : ignored = _parseBool(data),
        super(eventName: 'ignoregrouplock', data: data);

  final bool ignored;
}

class HyprlandKeyboardLayoutEvent extends HyprlandEvent {
  HyprlandKeyboardLayoutEvent(String data) : this._(data, _split(data, 2));

  HyprlandKeyboardLayoutEvent._(String data, List<String> parts)
      : keyboard = parts[0],
        layout = parts[1],
        super(eventName: 'keyboardlayout', data: data);

  final String keyboard;
  final String layout;
}

HyprlandEvent? parseHyprlandEvent(String name, String data) {
  return switch (name) {
    'workspace' => HyprlandWorkspaceEvent(data),
    'workspacev2' => HyprlandWorkspaceV2Event(data),
    'focusedmon' => HyprlandFocusedMonitorEvent(data),
    'focusedmonv2' => HyprlandFocusedMonitorV2Event(data),
    'activewindow' => HyprlandActiveWindowEvent(data),
    'activewindowv2' => HyprlandActiveWindowV2Event(data),
    'openwindow' => HyprlandOpenWindowEvent(data),
    'closewindow' => HyprlandCloseWindowEvent(data),
    'movewindow' => HyprlandMoveWindowEvent(data),
    'movewindowv2' => HyprlandMoveWindowV2Event(data),
    'submap' => HyprlandSubmapEvent(data),
    'activelayout' => HyprlandActiveLayoutEvent(data),
    'urgent' => HyprlandUrgentEvent(data),
    'monitoradded' => HyprlandMonitorAddedEvent(data),
    'monitoraddedv2' => HyprlandMonitorAddedV2Event(data),
    'monitorremoved' => HyprlandMonitorRemovedEvent(data),
    'createworkspace' => HyprlandCreateWorkspaceEvent(data),
    'createworkspacev2' => HyprlandCreateWorkspaceV2Event(data),
    'destroyworkspace' => HyprlandDestroyWorkspaceEvent(data),
    'destroyworkspacev2' => HyprlandDestroyWorkspaceV2Event(data),
    'moveworkspace' => HyprlandMoveWorkspaceEvent(data),
    'moveworkspacev2' => HyprlandMoveWorkspaceV2Event(data),
    'renameworkspace' => HyprlandRenameWorkspaceEvent(data),
    'activespecial' => HyprlandActiveSpecialEvent(data),
    'activespecialv2' => HyprlandActiveSpecialV2Event(data),
    'fullscreen' => HyprlandFullscreenEvent(data),
    'pin' => HyprlandPinEvent(data),
    'openlayer' => HyprlandOpenLayerEvent(data),
    'closelayer' => HyprlandCloseLayerEvent(data),
    'configreloaded' => HyprlandConfigReloadedEvent(data),
    'changefloatingmode' => HyprlandChangeFloatingModeEvent(data),
    'minimize' => HyprlandMinimizeEvent(data),
    'screencast' => HyprlandScreencastEvent(data),
    'windowtitle' => HyprlandWindowTitleEvent(data),
    'windowtitlev2' => HyprlandWindowTitleV2Event(data),
    'togglegroup' => HyprlandToggleGroupEvent(data),
    'moveintogroup' => HyprlandMoveIntoGroupEvent(data),
    'moveoutofgroup' => HyprlandMoveOutOfGroupEvent(data),
    'movewindoworgroup' => HyprlandMoveWindowOrGroupEvent(data),
    'lockgroups' => HyprlandLockGroupsEvent(data),
    'ignoregrouplock' => HyprlandIgnoreGroupLockEvent(data),
    'keyboardlayout' => HyprlandKeyboardLayoutEvent(data),
    _ => null,
  };
}

List<String> _split(String data, int count) {
  final parts = <String>[];
  var start = 0;
  for (var index = 0; index < count - 1; index++) {
    final separator = data.indexOf(',', start);
    if (separator < 0) {
      parts.add(data.substring(start));
      start = data.length;
      break;
    }
    parts.add(data.substring(start, separator));
    start = separator + 1;
  }
  parts.add(start >= data.length ? '' : data.substring(start));
  while (parts.length < count) {
    parts.add('');
  }
  return parts;
}

List<String> _splitLast(String data, int count) {
  final parts = <String>[];
  var end = data.length;
  for (var index = 0; index < count - 1; index++) {
    final separator = data.lastIndexOf(',', end - 1);
    if (separator < 0) {
      parts.insert(0, data.substring(0, end));
      end = -1;
      break;
    }
    parts.insert(0, data.substring(separator + 1, end));
    end = separator;
  }
  if (end >= 0) {
    parts.insert(0, data.substring(0, end));
  }
  while (parts.length < count) {
    parts.add('');
  }
  return parts;
}

List<String> _splitIdThenLast(String data) {
  final first = data.indexOf(',');
  if (first < 0) return [data, '', ''];
  final id = data.substring(0, first);
  final rest = data.substring(first + 1);
  final last = rest.lastIndexOf(',');
  if (last < 0) return [id, rest, ''];
  return [id, rest.substring(0, last), rest.substring(last + 1)];
}

int _parseInt(String value) => int.tryParse(value.trim()) ?? 0;

bool _parseBool(String value) {
  final text = value.trim().toLowerCase();
  return text == '1' || text == 'true' || text == 'yes';
}
