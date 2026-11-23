# arcane_pipewire

Direct Dart FFI bindings to `libpipewire-0.3` for the Arcane shell. The package runs a persistent PipeWire client in a dedicated isolate and never shells out to `pw-dump`, `wpctl`, or other CLI tools.

## Requirements

- Linux
- PipeWire 0.3 or newer (`libpipewire-0.3.so.0`)

## The five-object graph

`PipewireState` exposes the five core PipeWire graph objects:

- nodes via `sinks`, `sources`, `playbackStreams`, `recordingStreams`, and `videoStreams`
- `devices`
- `ports`
- `links`
- metadata through `PipewireService.setMetadataProperty`

`PipewireNode`, `PipewireDevice`, `PipewirePort`, and `PipewireLink` all expose `Map<String, String> properties` with the raw PipeWire properties, including media metadata such as `media.name`, `media.title`, `media.artist`, and `application.name`.

## Service

```dart
final pipewire = PipewireService();
await pipewire.start();
```

`start()` connects and completes after the initial core sync. `dispose()` stops the worker isolate and frees all proxies, listeners, and native allocations.

```dart
await pipewire.dispose();
```

## Nodes and audio

```dart
for (final stream in pipewire.playbackStreams) {
  print('${stream.appName}: ${stream.volume} muted=${stream.mute}');
  print(stream.properties['media.title']);
}

await pipewire.setVolume(stream, 0.4);
await pipewire.setMute(stream, false);
await pipewire.setDefault(sink);
```

`PipewireNode` exposes `id`, `name`, `description`, `mediaClass`, `state`, `volume`, `mute`, `channelVolumes`, `channelMap`, `appName`, `appIcon`, `processId`, `isDefault`, `mediaRole`, `capturesSink`, and `properties`.

## Devices, profiles, and routes

`PipewireDevice` exposes `profiles`, `activeProfile`, `routes`, and `activeRoutes`.

```dart
for (final device in pipewire.devices) {
  print('${device.label}: ${device.activeProfile?.label}');
  for (final profile in device.profiles) {
    print('  profile ${profile.index}: ${profile.label}');
  }
  for (final route in device.routes) {
    print('  route ${route.index}: ${route.label} ${route.direction.name}');
  }
}

await pipewire.setDeviceProfile(device.id, profileIndex);
await pipewire.setDeviceRoute(device.id, routeIndex, deviceRouteId);
```

`PipewireProfile` exposes `index`, `name`, `description`, `priority`, `available`, and `info`.

`PipewireRoute` exposes `index`, `direction`, `device`, `name`, `description`, `priority`, `available`, `profiles`, `devices`, `profile`, `info`, `volume`, `mute`, `channelVolumes`, and `channelMap`.

## Ports and links

```dart
for (final port in pipewire.ports) {
  print('${port.id} node=${port.nodeId} ${port.direction.name} ${port.name}');
}

for (final link in pipewire.links) {
  print('${link.id}: ${link.outputPortId} -> ${link.inputPortId}');
}

await pipewire.createLink(outputPortId, inputPortId);
await pipewire.destroyLink(linkId);
```

`PipewirePort` exposes `id`, `nodeId`, `direction`, `name`, `alias`, `channel`, and `properties`.

`PipewireLink` exposes `id`, `outputNodeId`, `outputPortId`, `inputNodeId`, `inputPortId`, `state`, and `properties`.

## Metadata escape hatch

```dart
await pipewire.setMetadataProperty(
  subjectId,
  'target.object',
  'Spa:String:JSON',
  '{"name":"alsa_output.pci-0000_00_1f.3.analog-stereo"}',
);

await pipewire.setMetadataProperty(subjectId, 'target.object', null, null);
```

Passing a `null` value clears the property. This is the escape hatch for moving streams with `target.object` or `target.node`.

## State stream

```dart
pipewire.onChanged.listen((state) {
  print('${state.devices.length} devices, ${state.ports.length} ports');
});
```

`PipewireState` exposes `sinks`, `sources`, `playbackStreams`, `recordingStreams`, `videoStreams`, `defaultSink`, `defaultSource`, `coreVersion`, `hostName`, `devices`, `ports`, and `links`.
