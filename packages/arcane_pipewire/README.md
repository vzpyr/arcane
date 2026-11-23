# arcane_pipewire

Direct Dart FFI bindings to `libpipewire-0.3` for the Arcane shell. The package runs a persistent PipeWire client in a dedicated isolate and never shells out to `pw-dump`, `wpctl`, or other CLI tools.

## Requirements

- Linux
- PipeWire 0.3 or newer (`libpipewire-0.3.so.0`)

## The six primitives

`arcane_pipewire` exposes six primitives: `Node`, `Device`, `Port`, `Link`, `Metadata`, and read-only `CaptureStream`.

`PipewireState` exposes the five graph objects:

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

## Audio capture

`PipewireCaptureStream` is a read-only `pw_stream` bound in the worker isolate. It connects with `PW_DIRECTION_INPUT` and requests `SPA_AUDIO_FORMAT_F32` at the configured `sampleRate` and `channels`.

```dart
final capture = pipewire.createCaptureStream(
  targetNodeId: sink.id,
  sinkMonitor: true,
  sampleRate: 48000,
  channels: 2,
);

capture.frames.listen((frame) {
  print('${frame.samples.length} samples peak=${frame.peak}');
});

capture.onStateChanged.listen((state) {
  print('capture state: $state');
  if (state == 'streaming') print('capture node: ${capture.nodeId}');
});

await capture.start();
```

Both streams are broadcast. Attach listeners before `start()` so the first frames and state changes are not missed.

`PipewireAudioFrame` exposes `samples` as a raw interleaved `Float32List` PCM chunk and `peak` as the maximum absolute sample in that chunk. No FFT, smoothing, or other DSP is performed by the package.

Use `targetNodeId: null` to capture the default source. Set `sinkMonitor: true` with a sink `targetNodeId` to capture that sink's monitor.

`stop()` destroys the native stream but keeps the object reusable. `close()` and `dispose()` also close the frame and state streams.

## State stream

```dart
pipewire.onChanged.listen((state) {
  print('${state.devices.length} devices, ${state.ports.length} ports');
});
```

`PipewireState` exposes `sinks`, `sources`, `playbackStreams`, `recordingStreams`, `videoStreams`, `defaultSink`, `defaultSource`, `coreVersion`, `hostName`, `devices`, `ports`, and `links`.
