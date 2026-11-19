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
    });

    test('receives host events', () async {
      final outputsFuture = ShellBridge.instance.onOutputsChanged.first;
      final closeFuture = ShellBridge.instance.onWindowCloseRequested.first;
      final errorFuture = ShellBridge.instance.onSurfaceError.first;
      final lockedFuture = ShellBridge.instance.onSessionLocked.first;
      final lockFinishedFuture = ShellBridge.instance.onSessionLockFinished.first;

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
}
