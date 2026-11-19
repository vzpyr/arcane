import 'package:flutter/material.dart';
import '../state/shell_state.dart';
import '../theme/shell_theme.dart';
import '../widgets/animated_meters.dart';

class MediaPopup extends StatelessWidget {
  final VoidCallback onClose;

  const MediaPopup({super.key, required this.onClose});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ShellState.instance,
      builder: (context, _) {
        final state = ShellState.instance;
        final track = state.currentTrack;

        final posSec = state.currentTrackPosition.inSeconds;
        final durSec = track.duration.inSeconds;
        final progress = (posSec / durSec).clamp(0.0, 1.0);

        return Material(
          type: MaterialType.transparency,
          child: Container(
            width: 320,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: ShellTheme.bgDark.withValues(alpha: 0.95),
              borderRadius: ShellTheme.radiusLg,
              border: Border.all(color: ShellTheme.borderLight, width: 1.2),
              boxShadow: const [
                BoxShadow(
                  color: Color(0xAA000000),
                  blurRadius: 24,
                  offset: Offset(0, 8),
                ),
                BoxShadow(
                  color: Color(0x2289B4FA),
                  blurRadius: 16,
                  offset: Offset(0, 0),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.music_note, size: 16, color: ShellTheme.accent),
                    const SizedBox(width: 8),
                    const Text(
                      'Media Player',
                      style: TextStyle(
                        color: ShellTheme.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      icon: const Icon(Icons.close, size: 16),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                      color: ShellTheme.textMuted,
                      onPressed: onClose,
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Container(
                      width: 72,
                      height: 72,
                      decoration: BoxDecoration(
                        borderRadius: ShellTheme.radiusMd,
                        gradient: LinearGradient(
                          colors: [track.accentColor, ShellTheme.bgCard],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: track.accentColor.withValues(alpha: 0.4),
                            blurRadius: 14,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: Center(
                        child: Icon(
                          Icons.album,
                          size: 38,
                          color: Colors.white.withValues(alpha: 0.8),
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            track.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: ShellTheme.textPrimary,
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            track.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: ShellTheme.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            track.album,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: ShellTheme.textMuted,
                              fontSize: 10,
                            ),
                          ),
                          const SizedBox(height: 6),
                          AudioVisualizer(
                            isPlaying: state.isPlaying,
                            color: track.accentColor,
                            barCount: 5,
                            height: 12,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                SliderTheme(
                  data: SliderThemeData(
                    trackHeight: 4,
                    activeTrackColor: track.accentColor,
                    inactiveTrackColor: ShellTheme.bgSurface,
                    thumbColor: track.accentColor,
                    overlayColor: track.accentColor.withValues(alpha: 0.2),
                    thumbShape:
                        const RoundSliderThumbShape(enabledThumbRadius: 6),
                    trackShape: const RoundedRectSliderTrackShape(),
                  ),
                  child: Slider(
                    value: progress,
                    onChanged: (val) {
                      final newSec = (val * durSec).round();
                      state.seekTo(Duration(seconds: newSec));
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        _formatDuration(state.currentTrackPosition),
                        style: const TextStyle(
                            color: ShellTheme.textMuted, fontSize: 10),
                      ),
                      Text(
                        _formatDuration(track.duration),
                        style: const TextStyle(
                            color: ShellTheme.textMuted, fontSize: 10),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    IconButton(
                      icon: Icon(
                        Icons.shuffle,
                        size: 16,
                        color: state.isShuffle
                            ? track.accentColor
                            : ShellTheme.textMuted,
                      ),
                      onPressed: state.toggleShuffle,
                    ),
                    IconButton(
                      icon: const Icon(Icons.skip_previous,
                          size: 22, color: ShellTheme.textPrimary),
                      onPressed: state.previousTrack,
                    ),
                    GestureDetector(
                      onTap: state.togglePlayPause,
                      child: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: track.accentColor,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: track.accentColor.withValues(alpha: 0.4),
                              blurRadius: 10,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: Center(
                          child: Icon(
                            state.isPlaying ? Icons.pause : Icons.play_arrow,
                            size: 24,
                            color: ShellTheme.bgDark,
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.skip_next,
                          size: 22, color: ShellTheme.textPrimary),
                      onPressed: state.nextTrack,
                    ),
                    IconButton(
                      icon: Icon(
                        Icons.repeat,
                        size: 16,
                        color: state.isRepeat
                            ? track.accentColor
                            : ShellTheme.textMuted,
                      ),
                      onPressed: state.toggleRepeat,
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  String _formatDuration(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }
}
