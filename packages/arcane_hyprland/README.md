# arcane_hyprland

Pure-Dart Hyprland IPC client for Arcane shell applications.

`arcane_hyprland` talks directly to Hyprland over its Unix domain sockets. It never launches `hyprctl`, never spawns a process, and never polls with a periodic timer. Reactive state is driven entirely by the `.socket2.sock` event stream.

## Features

- Direct request/response IPC over `$XDG_RUNTIME_DIR/hypr/$HYPRLAND_INSTANCE_SIGNATURE/.socket.sock`
- Persistent event streaming over `.socket2.sock`
- Typed models for monitors, workspaces, clients, layers, devices, binds, version, and submaps
- Typed event classes for standard Hyprland events, including `workspacev2`, `focusedmonv2`, `movewindowv2`, and other modern variants
- Live `HyprlandState` snapshots with broadcast `onChanged`, `onEvent`, and `onRawEvent` streams
- Complete escape hatch for raw commands, JSON queries, dispatchers, keywords, and batches
- Unknown and future events are preserved on `onRawEvent`
- Graceful unavailability when Hyprland is not running or the environment is incomplete

## Usage

```dart
import 'package:arcane_hyprland/arcane_hyprland.dart';

final hyprland = HyprlandIpc();

await hyprland.start();
if (!hyprland.isAvailable) {
  print(hyprland.unavailableReason);
  return;
}

final monitors = await hyprland.getMonitors();
final workspaces = await hyprland.getWorkspaces();
final clients = await hyprland.getClients();
final activeWindow = await hyprland.getActiveWindow();

final stateSubscription = hyprland.onChanged.listen((state) {
  print('${state.activeWorkspace?.name} ${state.activeWindow?.title}');
});

final eventSubscription = hyprland.onEvent.listen((event) {
  if (event is HyprlandWorkspaceV2Event) {
    print('workspace ${event.id} ${event.name}');
  }
});

final rawSubscription = hyprland.onRawEvent.listen((event) {
  print('${event.name}>>${event.data}');
});

await hyprland.dispatch('workspace', '2');
await hyprland.keyword('general:border_size', '2');
await hyprland.batch([
  'dispatch workspace 1',
  'dispatch exec kitty',
]);

await eventSubscription.cancel();
await rawSubscription.cancel();
await stateSubscription.cancel();
await hyprland.dispose();
```

## State

`HyprlandIpc.state` is a `HyprlandState` snapshot containing the current monitors, workspaces, active workspace, clients, active window, layers, devices, binds, version, submap, focused monitor, and active special workspace. The snapshot is updated from `.socket2.sock` events and emits on `onChanged` whenever state is refreshed or changed by an event.

## Escape hatch

Every command supported by Hyprland IPC remains available:

```dart
final version = await hyprland.request('j/version');
final json = await hyprland.requestJson('monitors');
final output = await hyprland.dispatch('exec', 'kitty');
final keyword = await hyprland.keyword('decoration:rounding', '8');
final batch = await hyprland.batch(['dispatch workspace 1', 'dispatch workspace 2']);
```

`onRawEvent` delivers every newline-delimited event as a `HyprlandRawEvent` with `name` and `data`, including events this package does not yet know about.

## Resilience

If `HYPRLAND_INSTANCE_SIGNATURE` or `XDG_RUNTIME_DIR` is missing, or the Hyprland sockets do not exist, `start()` completes without throwing and sets `isAvailable` to `false`. Action methods then throw `HyprlandUnavailableException`. Socket failures while connected throw `HyprlandIpcException`.

`stop()` closes the event socket and cancels its subscription. `dispose()` also closes all broadcast stream controllers and prevents further use.

## Verification

```bash
dart format --output=none --set-exit-if-changed packages/
flutter analyze packages/arcane_hyprland
```
