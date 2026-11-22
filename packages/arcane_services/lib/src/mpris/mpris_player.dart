import 'dart:async';

import 'package:dbus/dbus.dart';

import '../core/dbus_values.dart';
import 'mpris_models.dart';
import 'mpris_service.dart';

class MprisPlayer {
  MprisPlayer.internal(MprisService service, this.busName)
      : _root = DBusRemoteObject(
          service.client,
          name: busName,
          path: const DBusObjectPath.unchecked('/org/mpris/MediaPlayer2'),
        ),
        _player = DBusRemoteObject(
          service.client,
          name: busName,
          path: const DBusObjectPath.unchecked('/org/mpris/MediaPlayer2'),
        ),
        _trackList = DBusRemoteObject(
          service.client,
          name: busName,
          path: const DBusObjectPath.unchecked('/org/mpris/MediaPlayer2'),
        );

  static const rootInterface = 'org.mpris.MediaPlayer2';
  static const playerInterface = 'org.mpris.MediaPlayer2.Player';
  static const trackListInterface = 'org.mpris.MediaPlayer2.TrackList';
  static const playlistsInterface = 'org.mpris.MediaPlayer2.Playlists';

  final String busName;
  static const objectPath = '/org/mpris/MediaPlayer2';
  final DBusRemoteObject _root;
  final DBusRemoteObject _player;
  final DBusRemoteObject _trackList;
  final StreamController<MprisPlayerState> _stateController =
      StreamController<MprisPlayerState>.broadcast();
  final StreamController<MprisSeeked> _seekedController =
      StreamController<MprisSeeked>.broadcast();

  StreamSubscription<DBusPropertiesChangedSignal>? _rootSubscription;
  StreamSubscription<DBusPropertiesChangedSignal>? _playerSubscription;
  StreamSubscription<DBusPropertiesChangedSignal>? _trackListSubscription;
  StreamSubscription<DBusSignal>? _seekedSubscription;
  final List<StreamSubscription<DBusSignal>> _trackListSignalSubscriptions = [];

  MprisPlayerState _state = const MprisPlayerState(busName: '');
  bool _refreshing = false;
  bool _pendingRefresh = false;
  bool _disposed = false;

  MprisPlayerState get state => _state;

  DBusRemoteObject get rawObject => _player;

  Stream<MprisPlayerState> get onChanged => _stateController.stream;

  Stream<MprisSeeked> get onSeeked => _seekedController.stream;

  Future<void> start() async {
    _state = MprisPlayerState.initial(busName);
    _rootSubscription =
        _root.propertiesChanged.listen((signal) => _scheduleRefresh());
    _playerSubscription =
        _player.propertiesChanged.listen((signal) => _scheduleRefresh());
    _trackListSubscription =
        _trackList.propertiesChanged.listen((signal) => _scheduleRefresh());
    _seekedSubscription = DBusRemoteObjectSignalStream(
      object: _player,
      interface: playerInterface,
      name: 'Seeked',
    ).listen((signal) {
      final position =
          signal.values.isEmpty ? 0 : intValue(signal.values.first) ?? 0;
      if (!_seekedController.isClosed) {
        _seekedController.add(
          MprisSeeked(
            busName: busName,
            position: Duration(microseconds: position),
          ),
        );
      }
    });
    for (final name in const [
      'TrackListReplaced',
      'TrackAdded',
      'TrackRemoved',
      'TrackMetadataChanged',
    ]) {
      _trackListSignalSubscriptions.add(
        DBusRemoteObjectSignalStream(
          object: _trackList,
          interface: trackListInterface,
          name: name,
        ).listen((signal) => _scheduleRefresh()),
      );
    }
    await refresh();
  }

  Future<void> refresh() async {
    if (_disposed) return;
    final root = nativeMap(await _root.getAllProperties(rootInterface));
    final player = nativeMap(await _player.getAllProperties(playerInterface));
    var trackList = <String, Object?>{};
    if (nativeBool(root['HasTrackList']) ?? false) {
      try {
        trackList = nativeMap(
          await _trackList.getAllProperties(trackListInterface),
        );
      } on DBusMethodResponseException {
        trackList = const {};
      }
    }
    _state = MprisPlayerState.fromNative(
      busName,
      root,
      player,
      trackList,
    );
    if (!_stateController.isClosed) {
      _stateController.add(_state);
    }
  }

  void _scheduleRefresh() {
    if (_disposed) return;
    _pendingRefresh = true;
    if (_refreshing) return;
    _runScheduledRefresh();
  }

  Future<void> _runScheduledRefresh() async {
    _refreshing = true;
    while (_pendingRefresh && !_disposed) {
      _pendingRefresh = false;
      try {
        await refresh();
      } on DBusMethodResponseException {
        _pendingRefresh = false;
      }
    }
    _refreshing = false;
  }

  Future<void> _callPlayer(
    String method, [
    Iterable<DBusValue> values = const [],
  ]) async {
    await _player.callMethod(playerInterface, method, values);
    _scheduleRefresh();
  }

  Future<void> _callRoot(
    String method, [
    Iterable<DBusValue> values = const [],
  ]) async {
    await _root.callMethod(rootInterface, method, values);
    _scheduleRefresh();
  }

  Future<void> _callTrackList(
    String method, [
    Iterable<DBusValue> values = const [],
  ]) async {
    await _trackList.callMethod(trackListInterface, method, values);
    _scheduleRefresh();
  }

  Future<void> _setPlayerProperty(String name, DBusValue value) async {
    await _player.setProperty(playerInterface, name, value);
    _scheduleRefresh();
  }

  Future<void> play() => _callPlayer('Play');

  Future<void> pause() => _callPlayer('Pause');

  Future<void> playPause() => _callPlayer('PlayPause');

  Future<void> stop() => _callPlayer('Stop');

  Future<void> next() => _callPlayer('Next');

  Future<void> previous() => _callPlayer('Previous');

  Future<void> seek(Duration offset) =>
      _callPlayer('Seek', [DBusInt64(offset.inMicroseconds)]);

  Future<void> setPosition(Duration position) {
    final trackId = _state.metadata.trackId;
    if (trackId == null || !trackId.startsWith('/')) {
      throw StateError('The current track does not expose an object path');
    }
    return _callPlayer('SetPosition', [
      DBusObjectPath(trackId),
      DBusInt64(position.inMicroseconds),
    ]);
  }

  Future<Duration> getPosition() async {
    final value = await _player.getProperty(playerInterface, 'Position');
    return Duration(microseconds: intValue(value) ?? 0);
  }

  Future<void> openUri(String uri) => _callPlayer('OpenUri', [DBusString(uri)]);

  Future<void> setVolume(double volume) =>
      _setPlayerProperty('Volume', DBusDouble(volume.clamp(0, 1)));

  Future<void> setLoopStatus(MprisLoopStatus status) => _setPlayerProperty(
        'LoopStatus',
        DBusString(mprisLoopStatusToString(status)),
      );

  Future<void> setShuffle(bool shuffle) =>
      _setPlayerProperty('Shuffle', DBusBoolean(shuffle));

  Future<void> setRate(double rate) =>
      _setPlayerProperty('Rate', DBusDouble(rate));

  Future<void> setFullscreen(bool fullscreen) async {
    await _root.setProperty(
      rootInterface,
      'Fullscreen',
      DBusBoolean(fullscreen),
    );
    _scheduleRefresh();
  }

  Future<void> raise() => _callRoot('Raise');

  Future<void> quit() => _callRoot('Quit');

  Future<List<MprisMetadata>> getTracksMetadata(List<String> trackIds) async {
    final result = await _trackList.callMethod(
      trackListInterface,
      'GetTracksMetadata',
      [
        DBusArray.objectPath(
          trackIds.map((id) => DBusObjectPath(id)),
        ),
      ],
      replySignature: DBusSignature('aa{sv}'),
    );
    final values =
        result.returnValues.isEmpty ? null : result.returnValues.first;
    if (values is! DBusArray) return const [];
    return values.children
        .whereType<DBusDict>()
        .map((dict) =>
            MprisMetadata.fromNative(nativeMap(dict.mapStringVariant())))
        .toList();
  }

  Future<void> addTrack({
    required String uri,
    String? afterTrackId,
    bool setAsCurrent = false,
  }) {
    return _callTrackList('AddTrack', [
      DBusString(uri),
      afterTrackId == null
          ? const DBusObjectPath.unchecked(
              '/org/mpris/MediaPlayer2/TrackList/NoTrack')
          : DBusObjectPath(afterTrackId),
      DBusBoolean(setAsCurrent),
    ]);
  }

  Future<void> removeTrack(String trackId) =>
      _callTrackList('RemoveTrack', [DBusObjectPath(trackId)]);

  Future<void> goTo(String trackId) =>
      _callTrackList('GoTo', [DBusObjectPath(trackId)]);

  Future<int> get playlistCount async {
    final value = await _root.getProperty(
      playlistsInterface,
      'PlaylistCount',
    );
    return intValue(value) ?? 0;
  }

  Future<List<String>> get playlistOrderings async {
    final value = await _root.getProperty(
      playlistsInterface,
      'Orderings',
    );
    return stringListValue(value);
  }

  Future<List<MprisPlaylist>> getPlaylists({
    int start = 0,
    int count = 100,
    String order = 'Alphabetical',
    bool reverse = false,
  }) async {
    final result = await _root.callMethod(
      playlistsInterface,
      'GetPlaylists',
      [
        DBusUint32(start),
        DBusUint32(count),
        DBusString(order),
        DBusBoolean(reverse),
      ],
      replySignature: DBusSignature('a(oss)'),
    );
    final values =
        result.returnValues.isEmpty ? null : result.returnValues.first;
    if (values is! DBusArray) return const [];
    return values.children.whereType<DBusStruct>().map((entry) {
      final children = entry.children;
      return MprisPlaylist(
        id: children.isNotEmpty ? objectPathValue(children[0]) ?? '' : '',
        name: children.length > 1 ? stringValue(children[1]) ?? '' : '',
        icon: children.length > 2 ? stringValue(children[2]) ?? '' : '',
      );
    }).toList();
  }

  Future<void> activatePlaylist(String id) async {
    await _root.callMethod(
      playlistsInterface,
      'ActivatePlaylist',
      [DBusObjectPath(id)],
    );
    _scheduleRefresh();
  }

  Stream<MprisPlaylist> get onPlaylistChanged => DBusRemoteObjectSignalStream(
        object: _root,
        interface: playlistsInterface,
        name: 'PlaylistChanged',
      ).map((signal) {
        final value = signal.values.isEmpty ? null : signal.values.first;
        if (value is DBusStruct && value.children.length >= 3) {
          return MprisPlaylist(
            id: objectPathValue(value.children[0]) ?? '',
            name: stringValue(value.children[1]) ?? '',
            icon: stringValue(value.children[2]) ?? '',
          );
        }
        return const MprisPlaylist(id: '', name: '', icon: '');
      });

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _rootSubscription?.cancel();
    await _playerSubscription?.cancel();
    await _trackListSubscription?.cancel();
    await _seekedSubscription?.cancel();
    for (final subscription in _trackListSignalSubscriptions) {
      await subscription.cancel();
    }
    await _stateController.close();
    await _seekedController.close();
  }
}
