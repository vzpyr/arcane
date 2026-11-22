import 'dart:async';

import 'bridge.dart';

class ExtWorkspaceGroup {
  final int groupId;
  final int capabilities;
  final List<int> outputIds;
  final List<int> workspaceIds;

  const ExtWorkspaceGroup({
    required this.groupId,
    this.capabilities = 0,
    this.outputIds = const [],
    this.workspaceIds = const [],
  });

  factory ExtWorkspaceGroup.fromMap(Map<dynamic, dynamic> map) {
    final rawOutputs = map['outputIds'] as List? ?? const [];
    final rawWorkspaces = map['workspaceIds'] as List? ?? const [];
    return ExtWorkspaceGroup(
      groupId: (map['groupId'] as num?)?.toInt() ?? 0,
      capabilities: (map['capabilities'] as num?)?.toInt() ?? 0,
      outputIds:
          rawOutputs.whereType<num>().map((value) => value.toInt()).toList(),
      workspaceIds:
          rawWorkspaces.whereType<num>().map((value) => value.toInt()).toList(),
    );
  }

  Future<void> createWorkspace(String name) =>
      ShellBridge.instance.extWorkspaceCreateWorkspace(groupId, name);

  Future<void> destroy() =>
      ShellBridge.instance.extWorkspaceDestroyGroup(groupId);

  Stream<int> get onOutputEnter => ShellBridge.instance
      .onEventNamed('extWorkspaceGroup.outputEnter')
      .where((event) => (event.data?['groupId'] as num?)?.toInt() == groupId)
      .map((event) => (event.data?['outputId'] as num?)?.toInt() ?? 0);

  Stream<int> get onOutputLeave => ShellBridge.instance
      .onEventNamed('extWorkspaceGroup.outputLeave')
      .where((event) => (event.data?['groupId'] as num?)?.toInt() == groupId)
      .map((event) => (event.data?['outputId'] as num?)?.toInt() ?? 0);

  Stream<int> get onWorkspaceEnter => ShellBridge.instance
      .onEventNamed('extWorkspaceGroup.workspaceEnter')
      .where((event) => (event.data?['groupId'] as num?)?.toInt() == groupId)
      .map((event) => (event.data?['workspaceId'] as num?)?.toInt() ?? 0);

  Stream<int> get onWorkspaceLeave => ShellBridge.instance
      .onEventNamed('extWorkspaceGroup.workspaceLeave')
      .where((event) => (event.data?['groupId'] as num?)?.toInt() == groupId)
      .map((event) => (event.data?['workspaceId'] as num?)?.toInt() ?? 0);
}

class ExtWorkspace {
  final int workspaceId;
  final String? id;
  final String? name;
  final List<int> coordinates;
  final int state;
  final int capabilities;

  const ExtWorkspace({
    required this.workspaceId,
    this.id,
    this.name,
    this.coordinates = const [],
    this.state = 0,
    this.capabilities = 0,
  });

  factory ExtWorkspace.fromMap(Map<dynamic, dynamic> map) {
    final rawCoordinates = map['coordinates'] as List? ?? const [];
    return ExtWorkspace(
      workspaceId: (map['workspaceId'] as num?)?.toInt() ?? 0,
      id: map['id'] as String?,
      name: map['name'] as String?,
      coordinates: rawCoordinates
          .whereType<num>()
          .map((value) => value.toInt())
          .toList(),
      state: (map['state'] as num?)?.toInt() ?? 0,
      capabilities: (map['capabilities'] as num?)?.toInt() ?? 0,
    );
  }

  Future<void> activate() =>
      ShellBridge.instance.extWorkspaceActivate(workspaceId);

  Future<void> deactivate() =>
      ShellBridge.instance.extWorkspaceDeactivate(workspaceId);

  Future<void> assign(int groupId) =>
      ShellBridge.instance.extWorkspaceAssign(workspaceId, groupId);

  Future<void> remove() => ShellBridge.instance.extWorkspaceRemove(workspaceId);

  Future<void> destroy() =>
      ShellBridge.instance.extWorkspaceDestroyWorkspace(workspaceId);
}

class ExtWorkspaceDone {
  final List<ExtWorkspaceGroup> groups;
  final List<ExtWorkspace> workspaces;

  const ExtWorkspaceDone({required this.groups, required this.workspaces});
}

class ExtWorkspaceGroupEvent {
  final int groupId;
  final int? outputId;
  final int? workspaceId;
  final int? capabilities;

  const ExtWorkspaceGroupEvent({
    required this.groupId,
    this.outputId,
    this.workspaceId,
    this.capabilities,
  });
}

class ExtWorkspaceEvent {
  final int workspaceId;
  final String? id;
  final String? name;
  final List<int>? coordinates;
  final int? state;
  final int? capabilities;

  const ExtWorkspaceEvent({
    required this.workspaceId,
    this.id,
    this.name,
    this.coordinates,
    this.state,
    this.capabilities,
  });
}

class ExtWorkspaceManager {
  static final ExtWorkspaceManager instance = ExtWorkspaceManager._();

  final List<StreamSubscription<dynamic>> _subscriptions = [];

  void _track(StreamSubscription<dynamic> subscription) {
    _subscriptions.add(subscription);
  }

  final Map<int, ExtWorkspaceGroup> _groups = {};
  final Map<int, ExtWorkspace> _workspaces = {};
  final StreamController<int> _groupAddedController =
      StreamController<int>.broadcast();
  final StreamController<int> _workspaceAddedController =
      StreamController<int>.broadcast();
  final StreamController<int> _groupRemovedController =
      StreamController<int>.broadcast();
  final StreamController<int> _workspaceRemovedController =
      StreamController<int>.broadcast();
  final StreamController<ExtWorkspaceDone> _doneController =
      StreamController<ExtWorkspaceDone>.broadcast();
  final StreamController<void> _finishedController =
      StreamController<void>.broadcast();
  final StreamController<List<ExtWorkspaceGroup>> _groupsChangedController =
      StreamController<List<ExtWorkspaceGroup>>.broadcast();
  final StreamController<List<ExtWorkspace>> _workspacesChangedController =
      StreamController<List<ExtWorkspace>>.broadcast();
  final StreamController<ExtWorkspaceGroupEvent> _groupCapabilitiesController =
      StreamController<ExtWorkspaceGroupEvent>.broadcast();
  final StreamController<ExtWorkspaceGroupEvent> _groupOutputEnterController =
      StreamController<ExtWorkspaceGroupEvent>.broadcast();
  final StreamController<ExtWorkspaceGroupEvent> _groupOutputLeaveController =
      StreamController<ExtWorkspaceGroupEvent>.broadcast();
  final StreamController<ExtWorkspaceGroupEvent>
      _groupWorkspaceEnterController =
      StreamController<ExtWorkspaceGroupEvent>.broadcast();
  final StreamController<ExtWorkspaceGroupEvent>
      _groupWorkspaceLeaveController =
      StreamController<ExtWorkspaceGroupEvent>.broadcast();
  final StreamController<ExtWorkspaceEvent> _workspaceIdController =
      StreamController<ExtWorkspaceEvent>.broadcast();
  final StreamController<ExtWorkspaceEvent> _workspaceNameController =
      StreamController<ExtWorkspaceEvent>.broadcast();
  final StreamController<ExtWorkspaceEvent> _workspaceCoordinatesController =
      StreamController<ExtWorkspaceEvent>.broadcast();
  final StreamController<ExtWorkspaceEvent> _workspaceStateController =
      StreamController<ExtWorkspaceEvent>.broadcast();
  final StreamController<ExtWorkspaceEvent> _workspaceCapabilitiesController =
      StreamController<ExtWorkspaceEvent>.broadcast();

  bool _supported = false;
  int _version = 0;
  bool _finished = false;
  bool _initialized = false;

  ExtWorkspaceManager._() {
    _track(ShellBridge.instance
        .onEventNamed('extWorkspace.workspaceGroup')
        .listen((event) {
      final groupId = (event.data?['groupId'] as num?)?.toInt() ?? 0;
      _groups.putIfAbsent(groupId, () => ExtWorkspaceGroup(groupId: groupId));
      _groupAddedController.add(groupId);
      _groupsChangedController.add(groups);
    }));

    _track(ShellBridge.instance
        .onEventNamed('extWorkspace.workspace')
        .listen((event) {
      final workspaceId = (event.data?['workspaceId'] as num?)?.toInt() ?? 0;
      _workspaces.putIfAbsent(
          workspaceId, () => ExtWorkspace(workspaceId: workspaceId));
      _workspaceAddedController.add(workspaceId);
      _workspacesChangedController.add(workspaces);
    }));

    _track(
        ShellBridge.instance.onEventNamed('extWorkspace.done').listen((event) {
      final data = event.data ?? const <String, dynamic>{};
      final rawGroups = data['groups'] as List? ?? const [];
      final rawWorkspaces = data['workspaces'] as List? ?? const [];
      _groups
        ..clear()
        ..addEntries(rawGroups
            .whereType<Map>()
            .map(ExtWorkspaceGroup.fromMap)
            .map((group) => MapEntry(group.groupId, group)));
      _workspaces
        ..clear()
        ..addEntries(rawWorkspaces
            .whereType<Map>()
            .map(ExtWorkspace.fromMap)
            .map((workspace) => MapEntry(workspace.workspaceId, workspace)));
      _doneController.add(
        ExtWorkspaceDone(groups: groups, workspaces: workspaces),
      );
      _groupsChangedController.add(groups);
      _workspacesChangedController.add(workspaces);
    }));

    _track(
        ShellBridge.instance.onEventNamed('extWorkspace.finished').listen((_) {
      _finished = true;
      _finishedController.add(null);
    }));

    _listenGroupFields();
    _listenWorkspaceFields();
    unawaited(refresh());
  }

  void _listenGroupFields() {
    for (final name in [
      'capabilities',
      'outputEnter',
      'outputLeave',
      'workspaceEnter',
      'workspaceLeave',
    ]) {
      _track(ShellBridge.instance
          .onEventNamed('extWorkspaceGroup.$name')
          .listen((event) {
        final data = event.data ?? const <String, dynamic>{};
        final groupId = (data['groupId'] as num?)?.toInt() ?? 0;
        final current = _groups[groupId];
        if (current == null) return;
        _groups[groupId] = _applyGroupField(current, name, data);
        _groupsChangedController.add(groups);
        _emitGroupEvent(name, data);
      }));
    }
    _track(ShellBridge.instance
        .onEventNamed('extWorkspaceGroup.removed')
        .listen((event) {
      final groupId = (event.data?['groupId'] as num?)?.toInt() ?? 0;
      _groups.remove(groupId);
      _groupRemovedController.add(groupId);
      _groupsChangedController.add(groups);
    }));
  }

  ExtWorkspaceGroup _applyGroupField(
    ExtWorkspaceGroup group,
    String name,
    Map<String, dynamic> data,
  ) {
    switch (name) {
      case 'capabilities':
        return ExtWorkspaceGroup(
          groupId: group.groupId,
          capabilities: (data['capabilities'] as num?)?.toInt() ?? 0,
          outputIds: group.outputIds,
          workspaceIds: group.workspaceIds,
        );
      case 'outputEnter':
        final outputId = (data['outputId'] as num?)?.toInt() ?? 0;
        return ExtWorkspaceGroup(
          groupId: group.groupId,
          capabilities: group.capabilities,
          outputIds: group.outputIds.contains(outputId)
              ? group.outputIds
              : [...group.outputIds, outputId],
          workspaceIds: group.workspaceIds,
        );
      case 'outputLeave':
        final outputId = (data['outputId'] as num?)?.toInt() ?? 0;
        return ExtWorkspaceGroup(
          groupId: group.groupId,
          capabilities: group.capabilities,
          outputIds:
              group.outputIds.where((value) => value != outputId).toList(),
          workspaceIds: group.workspaceIds,
        );
      case 'workspaceEnter':
        final workspaceId = (data['workspaceId'] as num?)?.toInt() ?? 0;
        return ExtWorkspaceGroup(
          groupId: group.groupId,
          capabilities: group.capabilities,
          outputIds: group.outputIds,
          workspaceIds: group.workspaceIds.contains(workspaceId)
              ? group.workspaceIds
              : [...group.workspaceIds, workspaceId],
        );
      case 'workspaceLeave':
        final workspaceId = (data['workspaceId'] as num?)?.toInt() ?? 0;
        return ExtWorkspaceGroup(
          groupId: group.groupId,
          capabilities: group.capabilities,
          outputIds: group.outputIds,
          workspaceIds: group.workspaceIds
              .where((value) => value != workspaceId)
              .toList(),
        );
      default:
        return group;
    }
  }

  void _listenWorkspaceFields() {
    for (final name in [
      'id',
      'name',
      'coordinates',
      'state',
      'capabilities',
    ]) {
      _track(ShellBridge.instance
          .onEventNamed('extWorkspaceHandle.$name')
          .listen((event) {
        final data = event.data ?? const <String, dynamic>{};
        final workspaceId = (data['workspaceId'] as num?)?.toInt() ?? 0;
        final current = _workspaces[workspaceId];
        if (current == null) return;
        _workspaces[workspaceId] = _applyWorkspaceField(current, name, data);
        _workspacesChangedController.add(workspaces);
        _emitWorkspaceEvent(name, data);
      }));
    }
    _track(ShellBridge.instance
        .onEventNamed('extWorkspaceHandle.removed')
        .listen((event) {
      final workspaceId = (event.data?['workspaceId'] as num?)?.toInt() ?? 0;
      _workspaces.remove(workspaceId);
      _workspaceRemovedController.add(workspaceId);
      _workspacesChangedController.add(workspaces);
    }));
  }

  ExtWorkspace _applyWorkspaceField(
    ExtWorkspace workspace,
    String name,
    Map<String, dynamic> data,
  ) {
    switch (name) {
      case 'id':
        return ExtWorkspace(
          workspaceId: workspace.workspaceId,
          id: data['id'] as String?,
          name: workspace.name,
          coordinates: workspace.coordinates,
          state: workspace.state,
          capabilities: workspace.capabilities,
        );
      case 'name':
        return ExtWorkspace(
          workspaceId: workspace.workspaceId,
          id: workspace.id,
          name: data['name'] as String?,
          coordinates: workspace.coordinates,
          state: workspace.state,
          capabilities: workspace.capabilities,
        );
      case 'coordinates':
        final raw = data['coordinates'] as List? ?? const [];
        return ExtWorkspace(
          workspaceId: workspace.workspaceId,
          id: workspace.id,
          name: workspace.name,
          coordinates:
              raw.whereType<num>().map((value) => value.toInt()).toList(),
          state: workspace.state,
          capabilities: workspace.capabilities,
        );
      case 'state':
        return ExtWorkspace(
          workspaceId: workspace.workspaceId,
          id: workspace.id,
          name: workspace.name,
          coordinates: workspace.coordinates,
          state: (data['state'] as num?)?.toInt() ?? 0,
          capabilities: workspace.capabilities,
        );
      case 'capabilities':
        return ExtWorkspace(
          workspaceId: workspace.workspaceId,
          id: workspace.id,
          name: workspace.name,
          coordinates: workspace.coordinates,
          state: workspace.state,
          capabilities: (data['capabilities'] as num?)?.toInt() ?? 0,
        );
      default:
        return workspace;
    }
  }

  void _emitGroupEvent(String name, Map<String, dynamic> data) {
    final event = ExtWorkspaceGroupEvent(
      groupId: (data['groupId'] as num?)?.toInt() ?? 0,
      outputId: (data['outputId'] as num?)?.toInt(),
      workspaceId: (data['workspaceId'] as num?)?.toInt(),
      capabilities: (data['capabilities'] as num?)?.toInt(),
    );
    switch (name) {
      case 'capabilities':
        _groupCapabilitiesController.add(event);
        break;
      case 'outputEnter':
        _groupOutputEnterController.add(event);
        break;
      case 'outputLeave':
        _groupOutputLeaveController.add(event);
        break;
      case 'workspaceEnter':
        _groupWorkspaceEnterController.add(event);
        break;
      case 'workspaceLeave':
        _groupWorkspaceLeaveController.add(event);
        break;
    }
  }

  void _emitWorkspaceEvent(String name, Map<String, dynamic> data) {
    final rawCoordinates = data['coordinates'] as List?;
    final event = ExtWorkspaceEvent(
      workspaceId: (data['workspaceId'] as num?)?.toInt() ?? 0,
      id: data['id'] as String?,
      name: data['name'] as String?,
      coordinates: rawCoordinates
          ?.whereType<num>()
          .map((value) => value.toInt())
          .toList(growable: false),
      state: (data['state'] as num?)?.toInt(),
      capabilities: (data['capabilities'] as num?)?.toInt(),
    );
    switch (name) {
      case 'id':
        _workspaceIdController.add(event);
        break;
      case 'name':
        _workspaceNameController.add(event);
        break;
      case 'coordinates':
        _workspaceCoordinatesController.add(event);
        break;
      case 'state':
        _workspaceStateController.add(event);
        break;
      case 'capabilities':
        _workspaceCapabilitiesController.add(event);
        break;
    }
  }

  bool get supported => _supported;
  int get version => _version;
  bool get finished => _finished;
  bool get isInitialized => _initialized;
  List<ExtWorkspaceGroup> get groups => List.unmodifiable(_groups.values);
  List<ExtWorkspace> get workspaces => List.unmodifiable(_workspaces.values);

  Stream<int> get onGroupAdded => _groupAddedController.stream;
  Stream<int> get onWorkspaceAdded => _workspaceAddedController.stream;
  Stream<int> get onGroupRemoved => _groupRemovedController.stream;
  Stream<int> get onWorkspaceRemoved => _workspaceRemovedController.stream;
  Stream<ExtWorkspaceDone> get onDone => _doneController.stream;
  Stream<void> get onFinished => _finishedController.stream;
  Stream<List<ExtWorkspaceGroup>> get onGroupsChanged =>
      _groupsChangedController.stream;
  Stream<List<ExtWorkspace>> get onWorkspacesChanged =>
      _workspacesChangedController.stream;
  Stream<ExtWorkspaceGroupEvent> get onGroupCapabilities =>
      _groupCapabilitiesController.stream;
  Stream<ExtWorkspaceGroupEvent> get onGroupOutputEnter =>
      _groupOutputEnterController.stream;
  Stream<ExtWorkspaceGroupEvent> get onGroupOutputLeave =>
      _groupOutputLeaveController.stream;
  Stream<ExtWorkspaceGroupEvent> get onGroupWorkspaceEnter =>
      _groupWorkspaceEnterController.stream;
  Stream<ExtWorkspaceGroupEvent> get onGroupWorkspaceLeave =>
      _groupWorkspaceLeaveController.stream;
  Stream<ExtWorkspaceEvent> get onWorkspaceId => _workspaceIdController.stream;
  Stream<ExtWorkspaceEvent> get onWorkspaceName =>
      _workspaceNameController.stream;
  Stream<ExtWorkspaceEvent> get onWorkspaceCoordinates =>
      _workspaceCoordinatesController.stream;
  Stream<ExtWorkspaceEvent> get onWorkspaceState =>
      _workspaceStateController.stream;
  Stream<ExtWorkspaceEvent> get onWorkspaceCapabilities =>
      _workspaceCapabilitiesController.stream;

  Future<void> refresh() async {
    final info = await ShellBridge.instance.extWorkspaceGetInfo();
    _supported = info['supported'] as bool? ?? false;
    _version = (info['version'] as num?)?.toInt() ?? 0;
    _finished = info['finished'] as bool? ?? false;
    final rawGroups = info['groups'] as List? ?? const [];
    final rawWorkspaces = info['workspaces'] as List? ?? const [];
    _groups
      ..clear()
      ..addEntries(rawGroups
          .whereType<Map>()
          .map(ExtWorkspaceGroup.fromMap)
          .map((group) => MapEntry(group.groupId, group)));
    _workspaces
      ..clear()
      ..addEntries(rawWorkspaces
          .whereType<Map>()
          .map(ExtWorkspace.fromMap)
          .map((workspace) => MapEntry(workspace.workspaceId, workspace)));
    _initialized = true;
    _groupsChangedController.add(groups);
    _workspacesChangedController.add(workspaces);
  }

  Future<void> commit() => ShellBridge.instance.extWorkspaceCommit();

  Future<void> stop() async {
    await ShellBridge.instance.extWorkspaceStop();
  }

  Future<void> dispose() async {
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    await _groupAddedController.close();
    await _workspaceAddedController.close();
    await _groupRemovedController.close();
    await _workspaceRemovedController.close();
    await _doneController.close();
    await _finishedController.close();
    await _groupsChangedController.close();
    await _workspacesChangedController.close();
    await _groupCapabilitiesController.close();
    await _groupOutputEnterController.close();
    await _groupOutputLeaveController.close();
    await _groupWorkspaceEnterController.close();
    await _groupWorkspaceLeaveController.close();
    await _workspaceIdController.close();
    await _workspaceNameController.close();
    await _workspaceCoordinatesController.close();
    await _workspaceStateController.close();
    await _workspaceCapabilitiesController.close();
  }
}
