import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:arcane/arcane.dart';

enum ShellPopupType {
  none,
  quickSettings,
  calendar,
  media,
}

class MediaTrack {
  final String title;
  final String artist;
  final String album;
  final Duration duration;
  final Color accentColor;

  const MediaTrack({
    required this.title,
    required this.artist,
    required this.album,
    required this.duration,
    required this.accentColor,
  });
}

class ThemePreset {
  final String id;
  final String name;
  final String description;
  final Color bgDark;
  final Color bgSurface;
  final Color bgCard;
  final Color bgCardHover;
  final Color bgElevated;
  final Color border;
  final Color borderLight;
  final Color defaultAccent;
  final Color defaultSecondary;

  const ThemePreset({
    required this.id,
    required this.name,
    required this.description,
    required this.bgDark,
    required this.bgSurface,
    required this.bgCard,
    required this.bgCardHover,
    required this.bgElevated,
    required this.border,
    required this.borderLight,
    required this.defaultAccent,
    required this.defaultSecondary,
  });
}

class ShellNotification {
  final String id;
  final String title;
  final String message;
  final String appName;
  final IconData icon;
  final Color iconColor;
  final DateTime timestamp;

  ShellNotification({
    required this.id,
    required this.title,
    required this.message,
    required this.appName,
    required this.icon,
    required this.iconColor,
    DateTime? timestamp,
  }) : timestamp = timestamp ?? DateTime.now();

  String get timeAgo {
    final diff = DateTime.now().difference(timestamp);
    if (diff.inSeconds < 60) return '${diff.inSeconds}s ago';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    return '${diff.inHours}h ago';
  }
}

class ShellState extends ChangeNotifier {
  static final ShellState instance = ShellState._();

  ShellState._() {
    _initMetrics();
    _initIpcMessages();
    ShellBridge.instance.onOutputsChanged.listen((_) {
      if (isNightLightEnabled) {
        _syncNightLight();
      }
    });
  }

  void _initIpcMessages() {
    ShellBridge.instance.onMessage.listen((msg) {
      switch (msg.name) {
        case 'toggle-launcher':
        case 'launcher':
          toggleLauncher();
          break;
        case 'toggle-settings':
        case 'settings':
          toggleSettings();
          break;
        case 'toggle-monitor':
        case 'monitor':
          toggleMonitor();
          break;
        case 'toggle-side-panel':
        case 'side-panel':
          toggleSidePanel();
          break;
        default:
          break;
      }
    });
  }

  int activeWorkspace = 1;
  String focusedApp = 'Terminal';
  final List<String> workspaceNames = [
    '1: dev',
    '2: web',
    '3: chat',
    '4: media',
    '5: sys'
  ];

  void setWorkspace(int index) {
    if (activeWorkspace != index) {
      activeWorkspace = index;
      notifyListeners();
    }
  }

  bool showSettings = true;
  bool showMonitor = false;
  bool showLauncher = false;
  bool showSidePanel = false;
  ShellPopupType activePopup = ShellPopupType.none;

  void toggleSettings() {
    showSettings = !showSettings;
    notifyListeners();
  }

  void toggleMonitor() {
    showMonitor = !showMonitor;
    notifyListeners();
  }

  void toggleLauncher() {
    showLauncher = !showLauncher;
    notifyListeners();
  }

  void toggleSidePanel() {
    showSidePanel = !showSidePanel;
    notifyListeners();
  }

  void togglePopup(ShellPopupType popup) {
    if (activePopup == popup) {
      activePopup = ShellPopupType.none;
    } else {
      activePopup = popup;
    }
    notifyListeners();
  }

  void closePopup() {
    if (activePopup != ShellPopupType.none) {
      activePopup = ShellPopupType.none;
      notifyListeners();
    }
  }

  double cpuUsage = 28.0;
  final List<double> cpuHistory = List.filled(24, 25.0, growable: true);
  double memoryUsedGb = 7.4;
  double memoryTotalGb = 16.0;
  double gpuUsage = 34.0;
  double gpuTempC = 52.0;
  double netRxKbps = 1420.0;
  double netTxKbps = 380.0;
  int batteryLevel = 88;
  bool isBatteryCharging = true;

  bool isWifiEnabled = true;
  String wifiSsid = 'Hyperion-5G';
  bool isBluetoothEnabled = true;
  String bluetoothDevice = 'Sony WH-1000XM5';
  bool isDndEnabled = false;
  bool isNightLightEnabled = false;
  double nightLightWarmth = 45.0;
  double volume = 72.0;
  double brightness = 80.0;
  String powerProfile = 'Balanced';

  static const Map<String, ThemePreset> presets = {
    'obsidian': ThemePreset(
      id: 'obsidian',
      name: 'Dark Obsidian',
      description: 'Volcanic dark canvas with sapphire accents',
      bgDark: Color(0xFF11111B),
      bgSurface: Color(0xFF181825),
      bgCard: Color(0xFF1E1E2E),
      bgCardHover: Color(0xFF252538),
      bgElevated: Color(0xFF2A2B3D),
      border: Color(0xFF313244),
      borderLight: Color(0xFF45475A),
      defaultAccent: Color(0xFF89B4FA),
      defaultSecondary: Color(0xFFCBA6F7),
    ),
    'tokyo': ThemePreset(
      id: 'tokyo',
      name: 'Tokyo Night',
      description: 'Iconic deep indigo terminal aesthetic',
      bgDark: Color(0xFF16161E),
      bgSurface: Color(0xFF1A1B26),
      bgCard: Color(0xFF24283B),
      bgCardHover: Color(0xFF2F354D),
      bgElevated: Color(0xFF3B4261),
      border: Color(0xFF414868),
      borderLight: Color(0xFF565F89),
      defaultAccent: Color(0xFF7AA2F7),
      defaultSecondary: Color(0xFFBB9AF7),
    ),
    'neon': ThemePreset(
      id: 'neon',
      name: 'Cyber Neon',
      description: 'High-contrast futuristic synthwave glow',
      bgDark: Color(0xFF090D16),
      bgSurface: Color(0xFF0F1422),
      bgCard: Color(0xFF151C30),
      bgCardHover: Color(0xFF1C2540),
      bgElevated: Color(0xFF243054),
      border: Color(0xFF1E3A5F),
      borderLight: Color(0xFF295285),
      defaultAccent: Color(0xFF00FFC2),
      defaultSecondary: Color(0xFFFF007F),
    ),
    'catppuccin': ThemePreset(
      id: 'catppuccin',
      name: 'Catppuccin Mocha',
      description: 'Soothing warm pastel tones on rich dark crust',
      bgDark: Color(0xFF181825),
      bgSurface: Color(0xFF1E1E2E),
      bgCard: Color(0xFF313244),
      bgCardHover: Color(0xFF3B3E5B),
      bgElevated: Color(0xFF45475A),
      border: Color(0xFF585B70),
      borderLight: Color(0xFF6C7086),
      defaultAccent: Color(0xFFF5C2E7),
      defaultSecondary: Color(0xFFF9E2AF),
    ),
    'oled': ThemePreset(
      id: 'oled',
      name: 'OLED Pure Dark',
      description: 'Pure #000000 black optimization for OLED displays',
      bgDark: Color(0xFF000000),
      bgSurface: Color(0xFF09090B),
      bgCard: Color(0xFF121215),
      bgCardHover: Color(0xFF1C1C22),
      bgElevated: Color(0xFF272730),
      border: Color(0xFF27272A),
      borderLight: Color(0xFF3F3F46),
      defaultAccent: Color(0xFF89B4FA),
      defaultSecondary: Color(0xFFA6E3A1),
    ),
  };

  static const List<Color> accentSwatches = [
    Color(0xFF89B4FA),
    Color(0xFFCBA6F7),
    Color(0xFFF5C2E7),
    Color(0xFFA6E3A1),
    Color(0xFFFAB387),
    Color(0xFFF9E2AF),
    Color(0xFF00FFC2),
    Color(0xFFF38BA8),
  ];

  String selectedPresetId = 'obsidian';
  Color activeAccent = const Color(0xFF89B4FA);
  Color activeSecondary = const Color(0xFFCBA6F7);

  ThemePreset get currentPreset =>
      presets[selectedPresetId] ?? presets['obsidian']!;

  void setPreset(String id) {
    if (presets.containsKey(id) && selectedPresetId != id) {
      selectedPresetId = id;
      activeAccent = currentPreset.defaultAccent;
      activeSecondary = currentPreset.defaultSecondary;
      notifyListeners();
    }
  }

  void setAccent(Color accent, [Color? secondary]) {
    activeAccent = accent;
    if (secondary != null) {
      activeSecondary = secondary;
    }
    notifyListeners();
  }

  void setVolume(double val) {
    volume = val.clamp(0.0, 100.0);
    notifyListeners();
  }

  void setBrightness(double val) {
    brightness = val.clamp(0.0, 100.0);
    notifyListeners();
  }

  double scrollMultiplier = 2.5;

  void setScrollMultiplier(double val) {
    scrollMultiplier = val.clamp(0.5, 10.0);
    ShellBridge.instance.setScrollSpeedMultiplier(scrollMultiplier);
    notifyListeners();
  }

  void toggleWifi() {
    isWifiEnabled = !isWifiEnabled;
    notifyListeners();
  }

  void toggleBluetooth() {
    isBluetoothEnabled = !isBluetoothEnabled;
    notifyListeners();
  }

  void toggleDnd() {
    isDndEnabled = !isDndEnabled;
    notifyListeners();
  }

  Timer? _nightLightDebounce;

  void toggleNightLight() {
    isNightLightEnabled = !isNightLightEnabled;
    _syncNightLight();
    notifyListeners();
  }

  void setNightLightWarmth(double val) {
    nightLightWarmth = val;
    if (isNightLightEnabled) {
      _nightLightDebounce?.cancel();
      _nightLightDebounce =
          Timer(const Duration(milliseconds: 60), _syncNightLight);
    }
    notifyListeners();
  }

  void _syncNightLight() {
    unawaited(_applyNightLight());
  }

  Future<void> _applyNightLight() async {
    var outputs = ShellBridge.instance.outputs;
    if (outputs.isEmpty) {
      outputs = await ShellBridge.instance.getOutputs();
    }

    final kelvin = 6500.0 - (nightLightWarmth / 100.0 * 3500.0);
    for (final output in outputs) {
      try {
        if (isNightLightEnabled) {
          await GammaController.instance.setTemperature(
            outputId: output.id,
            kelvin: kelvin,
          );
        } else {
          await GammaController.instance.reset(output.id);
        }
      } catch (e) {
        debugPrint('Night light update failed: $e');
      }
    }
  }

  void setPowerProfile(String profile) {
    powerProfile = profile;
    notifyListeners();
  }

  final List<MediaTrack> playlist = const [
    MediaTrack(
      title: 'Midnight City',
      artist: 'M83',
      album: "Hurry Up, We're Dreaming",
      duration: Duration(minutes: 4, seconds: 4),
      accentColor: Color(0xFF89B4FA),
    ),
    MediaTrack(
      title: 'Resonance',
      artist: 'HOME',
      album: 'Odyssey',
      duration: Duration(minutes: 3, seconds: 32),
      accentColor: Color(0xFFCBA6F7),
    ),
    MediaTrack(
      title: 'Voyager',
      artist: 'Daft Punk',
      album: 'Discovery',
      duration: Duration(minutes: 3, seconds: 47),
      accentColor: Color(0xFFFAB387),
    ),
    MediaTrack(
      title: 'Nightcall',
      artist: 'Kavinsky',
      album: 'OutRun',
      duration: Duration(minutes: 4, seconds: 19),
      accentColor: Color(0xFFF38BA8),
    ),
  ];

  int currentTrackIndex = 0;
  bool isPlaying = true;
  Duration currentTrackPosition = const Duration(minutes: 1, seconds: 42);
  bool isShuffle = false;
  bool isRepeat = false;

  MediaTrack get currentTrack => playlist[currentTrackIndex];

  void togglePlayPause() {
    isPlaying = !isPlaying;
    notifyListeners();
  }

  void nextTrack() {
    currentTrackIndex = (currentTrackIndex + 1) % playlist.length;
    currentTrackPosition = Duration.zero;
    notifyListeners();
  }

  void previousTrack() {
    if (currentTrackPosition.inSeconds > 3) {
      currentTrackPosition = Duration.zero;
    } else {
      currentTrackIndex =
          (currentTrackIndex - 1 + playlist.length) % playlist.length;
      currentTrackPosition = Duration.zero;
    }
    notifyListeners();
  }

  void seekTo(Duration position) {
    currentTrackPosition = position;
    notifyListeners();
  }

  void toggleShuffle() {
    isShuffle = !isShuffle;
    notifyListeners();
  }

  void toggleRepeat() {
    isRepeat = !isRepeat;
    notifyListeners();
  }

  final List<ShellNotification> notifications = [
    ShellNotification(
      id: '1',
      title: 'Flutter Engine Ready',
      message: 'Single VM multi-view embedder running with 0 warnings.',
      appName: 'Arcane',
      icon: Icons.rocket_launch,
      iconColor: const Color(0xFF89B4FA),
    ),
    ShellNotification(
      id: '2',
      title: 'Sarah Jenkins',
      message:
          'Hey, the new Wayland layer-shell protocol bindings look incredible!',
      appName: 'Slack',
      icon: Icons.chat_bubble_outline,
      iconColor: const Color(0xFFA6E3A1),
    ),
    ShellNotification(
      id: '3',
      title: 'Pull Request Merged',
      message: 'PR #128 "Fractional Scale v1 & Viewporter" landed on main.',
      appName: 'GitHub',
      icon: Icons.merge,
      iconColor: const Color(0xFFCBA6F7),
    ),
    ShellNotification(
      id: '4',
      title: 'System Update',
      message: 'Linux 6.11-generic kernel ready for installation.',
      appName: 'Software',
      icon: Icons.system_update_alt,
      iconColor: const Color(0xFFFAB387),
    ),
  ];

  void dismissNotification(String id) {
    notifications.removeWhere((n) => n.id == id);
    notifyListeners();
  }

  void clearAllNotifications() {
    notifications.clear();
    notifyListeners();
  }

  Timer? _ticker;
  final Random _random = Random();
  double _time = 0.0;

  void _initMetrics() {
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      try {
        _time += 0.2;

        final cpuBase = 25.0 +
            15.0 * sin(_time * 0.4) +
            (_random.nextDouble() * 12.0 - 6.0);
        cpuUsage = cpuBase.clamp(8.0, 95.0);
        if (cpuHistory.isNotEmpty) {
          cpuHistory.removeAt(0);
        }
        cpuHistory.add(cpuUsage);

        memoryUsedGb = (7.2 + 0.6 * sin(_time * 0.1)).clamp(5.0, 14.0);

        gpuUsage = (30.0 + 18.0 * cos(_time * 0.3)).clamp(10.0, 90.0);
        gpuTempC = (50.0 + (gpuUsage * 0.2)).clamp(40.0, 78.0);

        netRxKbps =
            (1200.0 + 900.0 * sin(_time * 0.5) + _random.nextDouble() * 400.0)
                .clamp(100.0, 9500.0);
        netTxKbps =
            (300.0 + 200.0 * cos(_time * 0.3) + _random.nextDouble() * 100.0)
                .clamp(40.0, 3200.0);

        if (isPlaying) {
          final newSec = currentTrackPosition.inSeconds + 1;
          if (newSec >= currentTrack.duration.inSeconds) {
            nextTrack();
          } else {
            currentTrackPosition = Duration(seconds: newSec);
          }
        }

        notifyListeners();
      } catch (e, st) {
        debugPrint('Error updating metrics: $e\n$st');
      }
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _nightLightDebounce?.cancel();
    super.dispose();
  }
}
