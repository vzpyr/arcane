# arcane_mango

Pure-Dart MangoWM IPC client for Arcane shell applications.

`arcane_mango` talks directly to MangoWM over its Unix domain socket. It never launches `mmsg`, never spawns a process, and never polls with a periodic timer. Queries and persistent streams are driven entirely by the compositor's newline-delimited JSON IPC.

## Features

- Direct request/response IPC over the socket in `$MANGO_INSTANCE_SIGNATURE`
- Persistent streaming for any `watch` command
- Typed keyboard layout route via `getKeyboardLayout()` and `watchKeyboardLayout()`
- Generic `request()`, `requestJson()`, `watch()`, and `dispatch()` escape hatch
- Graceful unavailability when MangoWM is not running or the environment is incomplete

## Usage

```dart
import 'package:arcane_mango/arcane_mango.dart';

final mango = MangoIpc();

await mango.start();
if (!mango.isAvailable) {
  print(mango.unavailableReason);
  return;
}

final layout = await mango.getKeyboardLayout();
print(layout);

final layoutSubscription = mango.watchKeyboardLayout().listen((layout) {
  print(layout);
});

final version = await mango.requestJson('get version');
print(version);
await mango.dispatch('movewin', arguments: ['10', '100']);

await layoutSubscription.cancel();
await mango.dispose();
```

## Protocol

MangoWM exposes one Unix domain socket whose path is published in `MANGO_INSTANCE_SIGNATURE`. A client sends a single newline-terminated command and reads newline-delimited JSON responses.

- `get <query>` returns one JSON object and closes the connection.
- `watch <stream>` sends the current state immediately, then keeps the connection open and pushes updates.
- `dispatch <function>[,args...] [client,<id>]` invokes a compositor function.

`request()` and `requestJson()` handle one-shot queries. `watch()` keeps a connection open for the lifetime of the stream subscription and closes it when the subscription is cancelled.

## Resilience

If `MANGO_INSTANCE_SIGNATURE` is missing or the socket does not exist, `start()` completes without throwing and sets `isAvailable` to `false`. Request and watch methods then throw `MangoUnavailableException`. Socket failures while connected throw `MangoIpcException`.

`stop()` resets availability. `dispose()` prevents further use.

## Verification

```bash
dart format --output=none --set-exit-if-changed packages/
flutter analyze packages/arcane_mango
```
