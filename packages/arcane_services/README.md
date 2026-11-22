# arcane_services

Typed, high-level Dart services for Arcane shells.

This package is pure Dart. It does not add a single line to the Rust host, so the zero-monolith rule stays intact: the host still knows nothing about MPRIS, BlueZ, NetworkManager, notifications, trays, or system services. Shells depend on `arcane` for Wayland surfaces and on `arcane_services` for desktop services.

The package ships only the services a standard desktop shell needs: bar, tray, notifications, quick settings, OSD, lock screen, power menu, and auth prompt. Every module is a client, an agent, or a shell-owned provider. There is no aggregate class: construct each service yourself and start only what you use.

The public API is intentionally typed and small. Raw D-Bus values, object paths, and signal plumbing stay inside this package. If a shell needs a protocol edge case that is not exposed yet, it can still use `package:dbus` directly alongside this package.

## Add it

```yaml
dependencies:
  arcane:
    path: ../arcane/packages/arcane
  arcane_services:
    path: ../arcane/packages/arcane_services
```

## Quick start

```dart
import 'package:arcane_services/arcane_services.dart';

final mpris = MprisService();
final upower = UPowerService();
final audio = PipewireService();

await mpris.start();
await upower.start();
await audio.start();

final player = mpris.players.isEmpty ? null : mpris.players.first;
if (player != null) {
  print(player.state.metadata.displayTitle);
  await player.playPause();
}

print(upower.battery?.info.percentage);

for (final sink in audio.sinks) {
  print('${sink.label}: ${sink.volume}');
}
```

Every service is independent. Nothing starts on import and no service starts another.

## Services

### MPRIS

```dart
final mpris = MprisService();
await mpris.start();

mpris.onPlayersChanged.listen((players) {
  for (final player in players) {
    print('${player.state.identity}: ${player.state.metadata.displayTitle}');
  }
});

final player = mpris.players.first;
await player.play();
await player.setVolume(0.4);
await player.seek(const Duration(seconds: 10));
```

Covers player identity, playback state, metadata, loop/shuffle/rate, volume, position, seeked events, track lists, and all player methods including `OpenUri`, `Raise`, and `Quit`.

### Bluetooth

```dart
final bluetooth = BluetoothService();
await bluetooth.start();

final adapter = bluetooth.adapter;
await adapter?.setPowered(true);
await adapter?.startDiscovery();

bluetooth.onDevicesChanged.listen((devices) {
  for (final device in devices) {
    print('${device.info?.displayName} ${device.info?.connected}');
  }
});

await bluetooth.devices.first.pair();
```

Covers adapters, devices, discovery filters, connect/disconnect, pair/cancel pairing, profiles, trusted/blocked/alias/wake state, RSSI, and BlueZ battery percentage. `BluetoothPairingAgent` exposes the pairing callbacks for PIN, passkey, confirmation, authorization, and service authorization.

### Notifications

`NotificationServer` implements `org.freedesktop.Notifications` so the shell can draw notifications itself.

```dart
final server = NotificationServer();
await server.start();

server.onNotification.listen((notification) {
  print('${notification.appName}: ${notification.summary}');
});

server.onActionInvoked.listen((event) {
  print('${event.id} -> ${event.actionKey}');
});

await server.invokeAction(notification.id, 'default');
await server.close(notification.id);
```

Supports actions, urgency, categories, desktop entries, resident/transient hints, image data, image paths, sounds, sender PID, replacement IDs, expiry timers, and the `NotificationClosed`, `ActionInvoked`, and `ActivationToken` signals. `NotificationClient` sends notifications to whichever server is running.

### System tray

`SystemTrayService` owns `org.kde.StatusNotifierWatcher`, tracks StatusNotifierItems, reads their icons and tooltips, and loads `com.canonical.dbusmenu` menus.

```dart
final tray = SystemTrayService();
await tray.start();

tray.onItemAdded.listen((item) async {
  print('${item.info?.title} ${item.info?.iconName}');
  await item.activate();
  await item.menu?.click(1);
});

tray.onItemsChanged.listen((items) {
  print('${items.length} tray items');
});
```

Covers item properties, icon pixmaps, overlay/attention icons, tooltips, activation, secondary activation, context menus, scroll, XDG activation tokens, DBusMenu layouts, property updates, activation requests, and grouped menu events.

### Network

```dart
final network = NetworkService();
await network.start();

print(network.info?.state);
print(network.info?.connectivity);

await network.setWirelessEnabled(true);
await network.scanWifi();

final wifi = network.wifiDevice;
final ap = wifi?.accessPoints.first;
if (ap != null) {
  await ap.connect(password: 'secret');
}

network.onConnectionsChanged.listen((connections) {
  print(connections.where((c) => c.isActive).map((c) => c.id));
});
```

Covers NetworkManager state, connectivity, metered state, devices, wired/wireless/VPN connections, access points, SSID/security/strength, IP configuration, scanning, adding and activating Wi-Fi connections, activating saved connections, disconnecting, forgetting, and autoconnect.

### UPower

```dart
final upower = UPowerService();
await upower.start();

print(upower.onBattery);
print(upower.battery?.info.percentage);
print(upower.battery?.info.timeToEmptyDuration);

upower.onDevicesChanged.listen((devices) {
  for (final device in devices) {
    print('${device.info.model}: ${device.info.percentage}%');
  }
});
```

Covers batteries, line power, UPSes, peripherals, display device, keyboard backlights, charge state, capacity, energy, voltage, temperature, warning level, history, statistics, and charge thresholds.

### Power profiles

```dart
final profiles = PowerProfilesService();
await profiles.start();

print(profiles.activeProfile);
await profiles.setActiveProfile('power-saver');

final hold = await profiles.holdProfile(
  profile: 'performance',
  reason: 'Render',
  applicationId: 'org.example.Shell',
);
await profiles.releaseProfile(hold);
```

### Audio

Audio reads PipeWire directly through `pw-dump` and writes through `wpctl`. This is the single audio module: it covers sinks, sources, per-application playback and recording streams, and microphone/camera/screen capture indicators.

```dart
final audio = PipewireService();
await audio.start();

final sink = audio.defaultSink;
print(sink?.label);
print(sink?.volume);

await audio.setVolume(sink!, 0.5);
await audio.toggleMute(sink);
await audio.setDefaultSink(sink);

audio.onChanged.listen((state) {
  print(state.defaultSink?.name);
});

print('microphone in use: ${audio.isMicrophoneInUse}');
print('camera in use: ${audio.isCameraInUse}');
print('screen capture: ${audio.isScreenCaptureInUse}');
```

Covers sinks, sources, playback streams, recording streams, video capture streams, default sink/source, per-node volume and mute, default switching, and microphone/camera/screen capture indicators.

This is a CLI-backed layer, not a native binding. It parses `pw-dump` JSON and issues `wpctl` commands. A native `libpipewire` binding is still a separate piece of work.

### Brightness

```dart
final brightness = BrightnessService();
await brightness.start();

print(brightness.primary?.percent);
await brightness.setPrimaryPercent(0.7);
```

Reads `/sys/class/backlight` and `/sys/class/leds` keyboard backlights. Writing requires the same permissions as any other brightness tool.

### Appearance

```dart
final appearance = AppearanceService();
await appearance.start();

print(appearance.colorScheme);
print(appearance.isDark);
```

Reads `org.freedesktop.appearance` from the XDG desktop portal: color scheme, accent color, and contrast.

### Accounts

```dart
final accounts = AccountsService();
await accounts.start();

for (final user in accounts.users) {
  print('${user.userName} ${user.realName} admin=${user.isAdministrator}');
  final avatar = await user.readIcon();
}

final me = await accounts.findUserByName('user');
print(me?.homeDirectory);
```

Covers cached user enumeration, lookup by name or uid, account type, real name, email, avatar/icon file, home directory, shell, language, session fields, lock and automatic-login state, password hint and mode, login frequency/history, and the manager `UserAdded`/`UserDeleted` signals plus per-user `Changed`.

`readIcon()` returns the avatar bytes. AccountsService stores avatars as files, so this package does not decode images.

### Polkit

The authority client is always safe to use. The authentication agent is opt-in and only responds when you provide a handler. By default it registers for the current session (`XDG_SESSION_ID`), falling back to the current process, so it can receive authentication challenges such as those from `pkexec`.

```dart
final polkit = PolkitService();
await polkit.start();

final result = await polkit.checkAuthorization(
  subject: await PolkitSubject.current(),
  actionId: 'org.freedesktop.login1.suspend',
);

print('${result.authorized} ${result.challenge}');

final actions = await polkit.enumerateActions();
```

```dart
final agent = PolkitAgent(
  handler: (request) async {
    return request.identities.isEmpty ? null : request.identities.first;
  },
);

await agent.start();

agent.onRequest.listen((request) async {
  await agent.respond(request, chosenIdentity);
});
```

The handler is where you prompt the user and validate the chosen identity. A typical implementation uses `PamService` from `arcane_pam` to authenticate the password, then returns the matching `PolkitIdentity`:

```dart
final pam = PamService(serviceName: 'login');

final agent = PolkitAgent(
  handler: (request) async {
    final identity = request.identities.firstWhere(
      (item) => item.kind == 'unix-user',
    );
    final result = await pam.authenticate(
      username: usernameForUid(identity.details['uid'] as int),
      password: password,
    );
    return result.isSuccess ? identity : null;
  },
);
```

Covers authorization checks, cancellation, action enumeration, agent registration, `BeginAuthentication`, `AuthenticationAgentResponse`/`Response2`/`Response3`, and identity/subject construction for `unix-process`, `unix-session`, and `system-bus-name`.

### Logind

```dart
final logind = LogindService();
await logind.start();

print(await logind.canSuspend());
await logind.suspend();
await logind.lockSessions();

logind.onPrepareForSleep.listen((sleeping) {
  print(sleeping ? 'going to sleep' : 'woke up');
});
```

Covers capability checks, power-off/reboot/suspend/hibernate/hybrid sleep/suspend-then-hibernate, session lock/unlock/activate/terminate, wall messages, session listing, sleep/shutdown preparation signals, and block/delay inhibitors.

Inhibitors hold a file descriptor for their lifetime:

```dart
final inhibitor = await logind.inhibit(
  what: {LogindInhibitWhat.sleep, LogindInhibitWhat.idle},
  who: 'arcane-shell',
  why: 'playing video',
);

logind.onPrepareForSleep.listen((sleeping) async {
  if (sleeping) {
    await inhibitor.release();
  }
});
```

`LogindInhibitMode.delay` inhibitors also expose `waitForDelayLock()` to acknowledge a pending delay lock. `listInhibitors()`, `blockInhibited()`, `delayInhibited()`, and `nCurrentInhibitors()` expose the current inhibitor state.

### System info

```dart
final info = await SystemInfoService().read();
print('${info.osPrettyName} ${info.kernelVersion}');
print('${info.vendor} ${info.model}');
print('${info.cpuModel} ${info.cpuCores} cores');
```

Covers os-release, kernel, hostname, chassis type, DMI vendor/model/serial, CPU model and core count, memory, and uptime.

### GPU

```dart
final gpus = await GpuMonitor().read();
for (final gpu in gpus) {
  print('${gpu.name} ${gpu.busyPercent}% ${gpu.temperatureCelsius}C');
}
```

Covers DRM card enumeration, driver, PCI slot, busy percentage, temperature, and VRAM where the driver exposes it.

### System stats

```dart
final monitor = SystemMonitor();

final snapshot = await monitor.snapshot();
print(snapshot.cpu.usagePercent);
print(snapshot.memory.usedPercent);
print(snapshot.load.one);
print(snapshot.temperatures);
print(snapshot.network.rxBytesPerSecond);

monitor.watch().listen((snapshot) {
  print('${snapshot.cpu.usagePercent.toStringAsFixed(1)}%');
});

final processes = await monitor.processes(limit: 10);
final filesystems = await monitor.fileSystems();
```

Covers CPU totals and per-core usage, memory and swap, load average, uptime, thermal zones, hwmon temperatures, network interface counters and rates, process memory/CPU time, and filesystem usage.

## Out of scope

Modules that are not needed by a standard shell live in `arcane_services_extra`: Avahi, Bolt, Colord, Flatpak, fprint, fwupd, GameMode, gpsd, hostname, locale, GeoClue2, ModemManager, PackageKit, resolve1, rfkill, Secret Service, systemd units, timedate1, and UDisks2. That package is optional, experimental, and community-maintained.

If you need a daemon that neither package covers, use `ArcaneBus` and `package:dbus` directly.

## Design notes

- Services never require changes to the Rust host.
- Public APIs do not expose `DBusValue`, object paths, or raw signal payloads.
- Missing services return empty state or throw a normal D-Bus exception.
- `NotificationServer` and `SystemTrayService` own well-known bus names. If another notification daemon or tray watcher is already running, use `replaceExisting: true` deliberately or use the individual lower-level clients.
- Pass your own `ArcaneBus` if you already have one; services never share state implicitly.
- PAM is a separate optional package (`arcane_pam`) because it is a native FFI dependency and a security-sensitive authentication flow.
- Wallpaper lives in `arcane_wallpaper` because it is Flutter shell state plus a background layer surface.
- Weather lives in `arcane_weather` because it is a provider-agnostic HTTP service, not a desktop system service.
- `arcane_apps` is a library for `.desktop` entries, icon lookup, and launching, not a D-Bus service.
- Compositor-specific IPC and compositor-specific wallpaper tools remain outside this package.
- The Polkit authentication agent is included, but it only responds when you provide a handler; it never auto-authorizes.
