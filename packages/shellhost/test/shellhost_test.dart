import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shellhost/shellhost.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('WlEdges', () {
    test('default and named constructors', () {
      const edges = WlEdges(top: true, bottom: false, left: true);
      expect(edges.top, isTrue);
      expect(edges.bottom, isFalse);
      expect(edges.left, isTrue);
      expect(edges.right, isFalse);

      const all = WlEdges.all();
      expect(all.top, isTrue);
      expect(all.bottom, isTrue);
      expect(all.left, isTrue);
      expect(all.right, isTrue);
    });

    test('serialization roundtrip', () {
      const edges = WlEdges(top: true, right: true);
      final map = edges.toMap();
      final fromMap = WlEdges.fromMap(map);
      expect(fromMap, equals(edges));
      expect(fromMap.hashCode, equals(edges.hashCode));
    });
  });

  group('WlOutput', () {
    test('serialization roundtrip and equality', () {
      const output = WlOutput(
        id: 42,
        name: 'DP-1',
        logicalSize: Size(1920, 1080),
        scale: 1.5,
      );
      final map = output.toMap();
      final fromMap = WlOutput.fromMap(map);
      expect(fromMap, equals(output));
      expect(fromMap.id, 42);
      expect(fromMap.name, 'DP-1');
      expect(fromMap.logicalSize, const Size(1920, 1080));
      expect(fromMap.scale, 1.5);
    });
  });

  group('ShellBridge', () {
    final channel = const MethodChannel('shellhost', StandardMethodCodec());
    final List<MethodCall> calls = [];

    setUp(() {
      calls.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall methodCall) async {
        calls.add(methodCall);
        switch (methodCall.method) {
          case 'createLayerSurface':
            return 101;
          case 'createWindow':
            return 102;
          case 'createPopup':
            return 103;
          case 'createLockSurface':
            return 104;
          case 'captureOutput':
            return {
              'width': 2,
              'height': 2,
              'pixels': Uint8List.fromList([
                255, 0, 0, 255,
                0, 255, 0, 255,
                0, 0, 255, 255,
                255, 255, 255, 255,
              ]),
            };
          case 'requestActivationToken':
            return 'mock-token-xyz';
          case 'updateLayerSurface':
          case 'updateWindow':
          case 'updatePopup':
          case 'destroySurface':
          case 'setInputRegions':
          case 'startWindowDrag':
          case 'setCursorShape':
          case 'activateSurface':
          case 'acquireSessionLock':
          case 'unlockSession':
            return null;
          default:
            return null;
        }
      });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('invokes bridge methods with correct payloads', () async {
      final layerId = await ShellBridge.instance.createLayerSurface({'namespace': 'bar'});
      expect(layerId, 101);
      expect(calls.last.method, 'createLayerSurface');
      expect(calls.last.arguments, {'namespace': 'bar'});

      await ShellBridge.instance.updateLayerSurface(101, {'margin': 10});
      expect(calls.last.method, 'updateLayerSurface');
      expect(calls.last.arguments, {'viewId': 101, 'config': {'margin': 10}});

      final windowId = await ShellBridge.instance.createWindow({'title': 'Test'});
      expect(windowId, 102);
      expect(calls.last.method, 'createWindow');

      await ShellBridge.instance.updateWindow(102, {'title': 'Updated'});
      expect(calls.last.method, 'updateWindow');

      final popupId = await ShellBridge.instance.createPopup({'parentViewId': 101});
      expect(popupId, 103);
      expect(calls.last.method, 'createPopup');

      await ShellBridge.instance.updatePopup(103, {'width': 250});
      expect(calls.last.method, 'updatePopup');

      await ShellBridge.instance.setInputRegions(101, [const Rect.fromLTWH(0, 0, 100, 50)]);
      expect(calls.last.method, 'setInputRegions');
      expect(calls.last.arguments, {
        'viewId': 101,
        'regions': [
          {'x': 0.0, 'y': 0.0, 'width': 100.0, 'height': 50.0}
        ],
      });

      await ShellBridge.instance.setInputRegions(101, null);
      expect(calls.last.arguments, {
        'viewId': 101,
        'regions': null,
      });

      await ShellBridge.instance.setBlurRegions(101, [
        const Rect.fromLTWH(10, 10, 200, 100),
      ]);
      expect(calls.last.method, 'setBlurRegions');
      expect(calls.last.arguments, {
        'viewId': 101,
        'regions': [
          {'x': 10.0, 'y': 10.0, 'width': 200.0, 'height': 100.0}
        ],
      });

      await ShellBridge.instance.setBlurRegions(101, null);
      expect(calls.last.method, 'setBlurRegions');
      expect(calls.last.arguments, {
        'viewId': 101,
        'regions': null,
      });

      await ShellBridge.instance.startWindowDrag(102);
      expect(calls.last.method, 'startWindowDrag');
      expect(calls.last.arguments, 102);

      await ShellBridge.instance.destroySurface(101);
      expect(calls.last.method, 'destroySurface');
      expect(calls.last.arguments, 101);

      await ShellBridge.instance.setCursorShape(CursorShape.pointer);
      expect(calls.last.method, 'setCursorShape');
      expect(calls.last.arguments, {'shape': 'pointer'});

      final token = await ShellBridge.instance.requestActivationToken(viewId: 101, appId: 'org.example.app');
      expect(token, 'mock-token-xyz');
      expect(calls.last.method, 'requestActivationToken');
      expect(calls.last.arguments, {'viewId': 101, 'appId': 'org.example.app'});

      await ShellBridge.instance.activateSurface(101, 'mock-token-xyz');
      expect(calls.last.method, 'activateSurface');
      expect(calls.last.arguments, {'viewId': 101, 'token': 'mock-token-xyz'});

      await ShellBridge.instance.acquireSessionLock();
      expect(calls.last.method, 'acquireSessionLock');

      final lockId = await ShellBridge.instance.createLockSurface(1);
      expect(lockId, 104);
      expect(calls.last.method, 'createLockSurface');
      expect(calls.last.arguments, {'output': 1});

      await ShellBridge.instance.unlockSession();
      expect(calls.last.method, 'unlockSession');

      final snapshot = await ShellBridge.instance.captureOutput(
        1,
        overlayCursor: true,
        region: const Rect.fromLTWH(0, 0, 100, 100),
      );
      expect(calls.last.method, 'captureOutput');
      expect(calls.last.arguments['output'], 1);
      expect(calls.last.arguments['overlayCursor'], true);
      expect(calls.last.arguments['region'], {
        'x': 0.0,
        'y': 0.0,
        'width': 100.0,
        'height': 100.0,
      });
      expect(snapshot.width, 2);
      expect(snapshot.height, 2);
      expect(snapshot.pixels.length, 16);
      final image = await snapshot.toImage();
      expect(image.width, 2);
      expect(image.height, 2);

      await GlobalClipboard.instance.writeText('hello world');
      expect(calls.last.method, 'setGlobalClipboardText');
      expect(calls.last.arguments, {'text': 'hello world'});

      final clipText = await GlobalClipboard.instance.readText();
      expect(calls.last.method, 'getGlobalClipboardText');
      expect(clipText, isNull);
    });

    test('receives host events', () async {
      final outputsFuture = ShellBridge.instance.onOutputsChanged.first;
      final closeFuture = ShellBridge.instance.onWindowCloseRequested.first;
      final errorFuture = ShellBridge.instance.onSurfaceError.first;
      final lockedFuture = ShellBridge.instance.onSessionLocked.first;
      final lockFinishedFuture = ShellBridge.instance.onSessionLockFinished.first;
      final clipboardFuture = GlobalClipboard.instance.onClipboardChanged.first;

      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final codec = const StandardMethodCodec();

      // outputsChanged
      await messenger.handlePlatformMessage(
        'shellhost',
        codec.encodeMethodCall(
          MethodCall('outputsChanged', [
            {'id': 1, 'name': 'HDMI-A-1', 'width': 1920, 'height': 1080, 'scale': 1.0}
          ]),
        ),
        (_) {},
      );

      final outputs = await outputsFuture;
      expect(outputs.length, 1);
      expect(outputs.first.name, 'HDMI-A-1');
      expect(ShellBridge.instance.outputs.length, 1);

      // windowCloseRequested
      await messenger.handlePlatformMessage(
        'shellhost',
        codec.encodeMethodCall(const MethodCall('windowCloseRequested', 42)),
        (_) {},
      );
      final closedViewId = await closeFuture;
      expect(closedViewId, 42);

      // surfaceError
      await messenger.handlePlatformMessage(
        'shellhost',
        codec.encodeMethodCall(
          MethodCall('surfaceError', {'viewId': 42, 'error': 'Layer shell failed'}),
        ),
        (_) {},
      );
      final errorMap = await errorFuture;
      expect(errorMap['viewId'], 42);
      expect(errorMap['error'], 'Layer shell failed');

      // sessionLocked
      await messenger.handlePlatformMessage(
        'shellhost',
        codec.encodeMethodCall(const MethodCall('sessionLocked')),
        (_) {},
      );
      await expectLater(lockedFuture, completes);

      // sessionLockFinished
      await messenger.handlePlatformMessage(
        'shellhost',
        codec.encodeMethodCall(const MethodCall('sessionLockFinished')),
        (_) {},
      );
      await expectLater(lockFinishedFuture, completes);

      // clipboardChanged
      await messenger.handlePlatformMessage(
        'shellhost',
        codec.encodeMethodCall(const MethodCall('clipboardChanged', ['text/plain', 'image/png'])),
        (_) {},
      );
      final mimes = await clipboardFuture;
      expect(mimes, ['text/plain', 'image/png']);
    });
  });

  group('InputRegionRegistry', () {
    test('dirty flagging and captureAllInput flush', () {
      final registry = InputRegionRegistry(99);
      expect(registry.captureAllInput, isTrue);

      registry.captureAllInput = false;
      expect(registry.captureAllInput, isFalse);
    });
  });

  group('BlurRegionRegistry', () {
    test('dirty flagging and backgroundBlur toggle', () {
      final registry = BlurRegionRegistry(99);
      expect(registry.backgroundBlur, isFalse);

      registry.backgroundBlur = true;
      expect(registry.backgroundBlur, isTrue);
    });
  });

  group('GammaController & ColorTemperature', () {
    test('ColorTemperature.fromKelvin clamps and calculates RGB multipliers', () {
      final neutral = ColorTemperature.fromKelvin(6500);
      expect(neutral.r, closeTo(1.0, 0.05));
      expect(neutral.g, closeTo(1.0, 0.05));
      expect(neutral.b, closeTo(1.0, 0.05));

      final warm = ColorTemperature.fromKelvin(3000);
      expect(warm.r, equals(1.0));
      expect(warm.b, lessThan(warm.r));
    });

    test('GammaController methods invoke bridge with expected payloads', () async {
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('shellhost'), (call) async {
        calls.add(call);
        if (call.method == 'gammaGetSize') {
          return 256;
        }
        return null;
      });

      final size = await GammaController.instance.getGammaSize(1);
      expect(size, 256);
      expect(calls.last.method, 'gammaGetSize');
      expect(calls.last.arguments, {'outputId': 1});

      await GammaController.instance.setTemperature(outputId: 1, kelvin: 4500);
      expect(calls.last.method, 'gammaSetRamps');
      final rampsArgs = calls.last.arguments as Map;
      expect(rampsArgs['outputId'], 1);
      final rampsBytes = rampsArgs['ramps'] as Uint8List;
      expect(rampsBytes.length, 256 * 2 * 3);

      await GammaController.instance.reset(1);
      expect(calls.last.method, 'gammaReset');
      expect(calls.last.arguments, {'outputId': 1});
    });
  });

  group('ForeignToplevel & ForeignToplevelManager', () {
    test('ForeignToplevel.fromMap deserialization and equality', () {
      final toplevel = ForeignToplevel.fromMap({
        'handleId': 42,
        'title': 'Terminal',
        'appId': 'foot',
        'outputIds': [1, 2],
        'maximized': false,
        'minimized': false,
        'activated': true,
        'fullscreen': false,
        'parentHandleId': null,
      });

      expect(toplevel.handleId, 42);
      expect(toplevel.title, 'Terminal');
      expect(toplevel.appId, 'foot');
      expect(toplevel.outputIds, [1, 2]);
      expect(toplevel.activated, isTrue);
      expect(toplevel.maximized, isFalse);
    });

    test('ForeignToplevel action methods invoke bridge with expected arguments', () async {
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('shellhost'), (call) async {
        calls.add(call);
        return null;
      });

      const toplevel = ForeignToplevel(
        handleId: 10,
        title: 'Editor',
        appId: 'zed',
        outputIds: [1],
        maximized: false,
        minimized: false,
        activated: false,
        fullscreen: false,
      );

      await toplevel.activate();
      expect(calls.last.method, 'foreignToplevelActivate');
      expect(calls.last.arguments, {'handleId': 10});

      await toplevel.setMaximized(true);
      expect(calls.last.method, 'foreignToplevelSetMaximized');
      expect(calls.last.arguments, {'handleId': 10, 'maximized': true});

      await toplevel.setMinimized(true);
      expect(calls.last.method, 'foreignToplevelSetMinimized');
      expect(calls.last.arguments, {'handleId': 10, 'minimized': true});

      await toplevel.setFullscreen(true, outputId: 2);
      expect(calls.last.method, 'foreignToplevelSetFullscreen');
      expect(calls.last.arguments, {'handleId': 10, 'fullscreen': true, 'outputId': 2});

      await toplevel.setRectangle(viewId: 5, rect: const Rect.fromLTWH(10, 20, 100, 50));
      expect(calls.last.method, 'foreignToplevelSetRectangle');
      expect(calls.last.arguments, {
        'handleId': 10,
        'viewId': 5,
        'x': 10.0,
        'y': 20.0,
        'width': 100.0,
        'height': 50.0,
      });

      await toplevel.close();
      expect(calls.last.method, 'foreignToplevelClose');
      expect(calls.last.arguments, {'handleId': 10});
    });

    test('ForeignToplevelManager updates cache and emits stream events', () async {
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const codec = StandardMethodCodec();

      final updatedFuture = ForeignToplevelManager.instance.onToplevelUpdated.first;
      final changedFuture = ForeignToplevelManager.instance.onToplevelsChanged.first;

      await messenger.handlePlatformMessage(
        'shellhost',
        codec.encodeMethodCall(const MethodCall('foreignToplevelUpdated', {
          'handleId': 7,
          'title': 'Browser',
          'appId': 'firefox',
          'outputIds': [1],
          'maximized': true,
          'minimized': false,
          'activated': true,
          'fullscreen': false,
          'parentHandleId': null,
        })),
        (_) {},
      );

      final updated = await updatedFuture;
      expect(updated.handleId, 7);
      expect(updated.title, 'Browser');
      expect(updated.appId, 'firefox');
      expect(updated.maximized, isTrue);

      final list = await changedFuture;
      expect(list.any((t) => t.handleId == 7), isTrue);

      final closedFuture = ForeignToplevelManager.instance.onToplevelClosed.first;
      await messenger.handlePlatformMessage(
        'shellhost',
        codec.encodeMethodCall(const MethodCall('foreignToplevelClosed', {
          'handleId': 7,
        })),
        (_) {},
      );

      final closedId = await closedFuture;
      expect(closedId, 7);
      expect(ForeignToplevelManager.instance.toplevels.any((t) => t.handleId == 7), isFalse);
    });
  });
}
