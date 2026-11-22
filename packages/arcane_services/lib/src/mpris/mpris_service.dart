import 'dart:async';

import 'package:dbus/dbus.dart';

import '../core/arcane_bus.dart';
import 'mpris_player.dart';

class MprisService {
  MprisService({ArcaneBus? bus}) : _bus = bus ?? ArcaneBus();

  static const namePrefix = 'org.mpris.MediaPlayer2.';

  final ArcaneBus _bus;
  final Map<String, MprisPlayer> _players = {};
  final StreamController<List<MprisPlayer>> _playersController =
      StreamController<List<MprisPlayer>>.broadcast();
  final StreamController<MprisPlayer> _playerAddedController =
      StreamController<MprisPlayer>.broadcast();
  final StreamController<MprisPlayer> _playerRemovedController =
      StreamController<MprisPlayer>.broadcast();

  StreamSubscription<DBusNameOwnerChangedEvent>? _nameSubscription;
  bool _started = false;
  bool _available = false;

  DBusClient get client => _bus.session;

  List<MprisPlayer> get players {
    final result = _players.values.toList();
    result.sort((a, b) => a.busName.compareTo(b.busName));
    return List.unmodifiable(result);
  }

  Stream<List<MprisPlayer>> get onPlayersChanged => _playersController.stream;

  Stream<MprisPlayer> get onPlayerAdded => _playerAddedController.stream;

  Stream<MprisPlayer> get onPlayerRemoved => _playerRemovedController.stream;

  bool get isAvailable => _available;

  Future<void> start() async {
    if (_started) return;
    _started = true;
    _nameSubscription = client.nameOwnerChanged.listen((event) {
      if (!event.name.startsWith(namePrefix)) return;
      if (event.newOwner == null) {
        unawaited(_removePlayer(event.name));
      } else {
        unawaited(_addPlayer(event.name));
      }
    });
    await refresh();
  }

  Future<void> refresh() async {
    List<String> names;
    try {
      names = await client.listNames();
      _available = true;
    } catch (_) {
      _available = false;
      return;
    }
    final mprisNames =
        names.where((name) => name.startsWith(namePrefix)).toSet();
    for (final name in mprisNames) {
      if (!_players.containsKey(name)) {
        await _addPlayer(name);
      }
    }
    for (final name in _players.keys.toList()) {
      if (!mprisNames.contains(name)) {
        await _removePlayer(name);
      }
    }
  }

  Future<MprisPlayer?> _addPlayer(String busName) async {
    final existing = _players[busName];
    if (existing != null) return existing;
    final player = MprisPlayer.internal(this, busName);
    try {
      await player.start();
    } on DBusMethodResponseException {
      await player.dispose();
      return null;
    }
    if (_players.containsKey(busName)) {
      await player.dispose();
      return _players[busName];
    }
    _players[busName] = player;
    _playerAddedController.add(player);
    _emitPlayers();
    return player;
  }

  Future<void> _removePlayer(String busName) async {
    final player = _players.remove(busName);
    if (player == null) return;
    await player.dispose();
    _playerRemovedController.add(player);
    _emitPlayers();
  }

  void _emitPlayers() {
    if (!_playersController.isClosed) {
      _playersController.add(players);
    }
  }

  Future<void> stop() async {
    if (!_started) return;
    _started = false;
    await _nameSubscription?.cancel();
    _nameSubscription = null;
    for (final player in _players.values.toList()) {
      await player.dispose();
    }
    _players.clear();
    _emitPlayers();
  }

  Future<void> dispose() async {
    await stop();
    await _playersController.close();
    await _playerAddedController.close();
    await _playerRemovedController.close();
  }
}
