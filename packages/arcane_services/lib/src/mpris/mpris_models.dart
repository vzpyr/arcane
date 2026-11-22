import '../core/dbus_values.dart';

enum MprisPlaybackStatus { playing, paused, stopped, unknown }

enum MprisLoopStatus { none, track, playlist, unknown }

MprisPlaybackStatus mprisPlaybackStatusFromString(String? value) {
  return switch (value) {
    'Playing' => MprisPlaybackStatus.playing,
    'Paused' => MprisPlaybackStatus.paused,
    'Stopped' => MprisPlaybackStatus.stopped,
    _ => MprisPlaybackStatus.unknown,
  };
}

MprisLoopStatus mprisLoopStatusFromString(String? value) {
  return switch (value) {
    'None' => MprisLoopStatus.none,
    'Track' => MprisLoopStatus.track,
    'Playlist' => MprisLoopStatus.playlist,
    _ => MprisLoopStatus.unknown,
  };
}

String mprisPlaybackStatusToString(MprisPlaybackStatus status) {
  return switch (status) {
    MprisPlaybackStatus.playing => 'Playing',
    MprisPlaybackStatus.paused => 'Paused',
    MprisPlaybackStatus.stopped => 'Stopped',
    MprisPlaybackStatus.unknown => 'Stopped',
  };
}

String mprisLoopStatusToString(MprisLoopStatus status) {
  return switch (status) {
    MprisLoopStatus.none => 'None',
    MprisLoopStatus.track => 'Track',
    MprisLoopStatus.playlist => 'Playlist',
    MprisLoopStatus.unknown => 'None',
  };
}

class MprisMetadata {
  final String? trackId;
  final Duration? length;
  final String? artUrl;
  final String? title;
  final List<String> artists;
  final String? album;
  final List<String> albumArtists;
  final List<String> genres;
  final int? trackNumber;
  final int? discNumber;
  final int? useCount;
  final double? autoRating;
  final String? url;
  final String? comment;
  final String? contentCreated;
  final String? firstUsed;
  final String? lastUsed;
  final List<String> lyricists;
  final List<String> composers;
  final Map<String, Object?> raw;

  const MprisMetadata({
    this.trackId,
    this.length,
    this.artUrl,
    this.title,
    this.artists = const [],
    this.album,
    this.albumArtists = const [],
    this.genres = const [],
    this.trackNumber,
    this.discNumber,
    this.useCount,
    this.autoRating,
    this.url,
    this.comment,
    this.contentCreated,
    this.firstUsed,
    this.lastUsed,
    this.lyricists = const [],
    this.composers = const [],
    this.raw = const {},
  });

  const MprisMetadata.empty() : this();

  factory MprisMetadata.fromNative(Map<String, Object?> values) {
    String? text(String key) => nativeString(values[key]);
    List<String> texts(String key) => nativeStringList(values[key]);
    final length = nativeInt(values['mpris:length']);
    return MprisMetadata(
      trackId: text('mpris:trackid'),
      length: length == null ? null : Duration(microseconds: length),
      artUrl: text('mpris:artUrl'),
      title: text('xesam:title'),
      artists: texts('xesam:artist'),
      album: text('xesam:album'),
      albumArtists: texts('xesam:albumArtist'),
      genres: texts('xesam:genre'),
      trackNumber: nativeInt(values['xesam:trackNumber']),
      discNumber: nativeInt(values['xesam:discNumber']),
      useCount: nativeInt(values['xesam:useCount']),
      autoRating: nativeDouble(values['xesam:autoRating']),
      url: text('xesam:url'),
      comment: text('xesam:comment'),
      contentCreated: text('xesam:contentCreated'),
      firstUsed: text('xesam:firstUsed'),
      lastUsed: text('xesam:lastUsed'),
      lyricists: texts('xesam:lyricist'),
      composers: texts('xesam:composer'),
      raw: values,
    );
  }

  String get displayTitle => title ?? url ?? trackId ?? '';

  String get displayArtist => artists.isEmpty ? '' : artists.join(', ');
}

class MprisPlayerState {
  final String busName;
  final String? identity;
  final String? desktopEntry;
  final List<String> supportedUriSchemes;
  final List<String> supportedMimeTypes;
  final bool canQuit;
  final bool canRaise;
  final bool canSetFullscreen;
  final bool fullscreen;
  final bool hasTrackList;
  final MprisPlaybackStatus playbackStatus;
  final MprisLoopStatus loopStatus;
  final double rate;
  final double minimumRate;
  final double maximumRate;
  final double volume;
  final bool shuffle;
  final MprisMetadata metadata;
  final bool canGoNext;
  final bool canGoPrevious;
  final bool canPlay;
  final bool canPause;
  final bool canSeek;
  final bool canControl;
  final List<String> trackIds;
  final String? currentTrackId;
  final bool canEditTracks;

  const MprisPlayerState({
    required this.busName,
    this.identity,
    this.desktopEntry,
    this.supportedUriSchemes = const [],
    this.supportedMimeTypes = const [],
    this.canQuit = false,
    this.canRaise = false,
    this.canSetFullscreen = false,
    this.fullscreen = false,
    this.hasTrackList = false,
    this.playbackStatus = MprisPlaybackStatus.unknown,
    this.loopStatus = MprisLoopStatus.unknown,
    this.rate = 1,
    this.minimumRate = 1,
    this.maximumRate = 1,
    this.volume = 1,
    this.shuffle = false,
    this.metadata = const MprisMetadata.empty(),
    this.canGoNext = false,
    this.canGoPrevious = false,
    this.canPlay = false,
    this.canPause = false,
    this.canSeek = false,
    this.canControl = false,
    this.trackIds = const [],
    this.currentTrackId,
    this.canEditTracks = false,
  });

  factory MprisPlayerState.initial(String busName) =>
      MprisPlayerState(busName: busName);

  factory MprisPlayerState.fromNative(
    String busName,
    Map<String, Object?> root,
    Map<String, Object?> player,
    Map<String, Object?> trackList,
  ) {
    return MprisPlayerState(
      busName: busName,
      identity: nativeString(root['Identity']),
      desktopEntry: nativeString(root['DesktopEntry']),
      supportedUriSchemes: nativeStringList(root['SupportedUriSchemes']),
      supportedMimeTypes: nativeStringList(root['SupportedMimeTypes']),
      canQuit: nativeBool(root['CanQuit']) ?? false,
      canRaise: nativeBool(root['CanRaise']) ?? false,
      canSetFullscreen: nativeBool(root['CanSetFullscreen']) ?? false,
      fullscreen: nativeBool(root['Fullscreen']) ?? false,
      hasTrackList: nativeBool(root['HasTrackList']) ?? false,
      playbackStatus: mprisPlaybackStatusFromString(
        nativeString(player['PlaybackStatus']),
      ),
      loopStatus: mprisLoopStatusFromString(
        nativeString(player['LoopStatus']),
      ),
      rate: nativeDouble(player['Rate']) ?? 1,
      minimumRate: nativeDouble(player['MinimumRate']) ?? 1,
      maximumRate: nativeDouble(player['MaximumRate']) ?? 1,
      volume: nativeDouble(player['Volume']) ?? 1,
      shuffle: nativeBool(player['Shuffle']) ?? false,
      metadata: MprisMetadata.fromNative(
        nativeStringMap(player['Metadata']),
      ),
      canGoNext: nativeBool(player['CanGoNext']) ?? false,
      canGoPrevious: nativeBool(player['CanGoPrevious']) ?? false,
      canPlay: nativeBool(player['CanPlay']) ?? false,
      canPause: nativeBool(player['CanPause']) ?? false,
      canSeek: nativeBool(player['CanSeek']) ?? false,
      canControl: nativeBool(player['CanControl']) ?? false,
      trackIds: nativeStringList(trackList['Tracks']),
      currentTrackId: nativeString(trackList['CurrentTrack']),
      canEditTracks: nativeBool(trackList['CanEditTracks']) ?? false,
    );
  }

  bool get isPlaying => playbackStatus == MprisPlaybackStatus.playing;

  bool get isPaused => playbackStatus == MprisPlaybackStatus.paused;

  bool get isStopped => playbackStatus == MprisPlaybackStatus.stopped;
}

class MprisSeeked {
  final String busName;
  final Duration position;

  const MprisSeeked({required this.busName, required this.position});
}

class MprisPlaylist {
  final String id;
  final String name;
  final String icon;

  const MprisPlaylist({
    required this.id,
    required this.name,
    required this.icon,
  });
}
