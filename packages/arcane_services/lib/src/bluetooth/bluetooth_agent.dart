import 'package:dbus/dbus.dart';

import '../core/arcane_bus.dart';
import '../core/arcane_exceptions.dart';
import 'bluetooth_models.dart';

typedef BluetoothPinCodeRequest = Future<String?> Function(String devicePath);
typedef BluetoothPasskeyRequest = Future<int?> Function(String devicePath);
typedef BluetoothConfirmationRequest = Future<bool> Function(
  String devicePath,
  int passkey,
);
typedef BluetoothAuthorizationRequest = Future<bool> Function(
  String devicePath,
);
typedef BluetoothServiceAuthorizationRequest = Future<bool> Function(
  String devicePath,
  String uuid,
);
typedef BluetoothPinCodeDisplay = void Function(
  String devicePath,
  String pinCode,
);
typedef BluetoothPasskeyDisplay = void Function(
  String devicePath,
  int passkey,
  int entered,
);

class BluetoothAgent {
  BluetoothAgent({
    ArcaneBus? bus,
    this.capability = BluetoothAgentCapability.keyboardDisplay,
    this.requestPinCode,
    this.requestPasskey,
    this.requestConfirmation,
    this.requestAuthorization,
    this.authorizeService,
    this.displayPinCode,
    this.displayPasskey,
    this.onCancel,
    this.onRelease,
  })  : _bus = bus ?? ArcaneBus(),
        _object = _BluetoothAgentObject();

  static const agentPath = '/org/arcane/BluetoothAgent';
  static const _agentObjectPath =
      DBusObjectPath.unchecked('/org/arcane/BluetoothAgent');
  static const _agentManagerPath = DBusObjectPath.unchecked('/org/bluez');
  static const agentManagerInterface = 'org.bluez.AgentManager1';
  static const busName = 'org.bluez';

  final ArcaneBus _bus;
  final BluetoothAgentCapability capability;
  final BluetoothPinCodeRequest? requestPinCode;
  final BluetoothPasskeyRequest? requestPasskey;
  final BluetoothConfirmationRequest? requestConfirmation;
  final BluetoothAuthorizationRequest? requestAuthorization;
  final BluetoothServiceAuthorizationRequest? authorizeService;
  final BluetoothPinCodeDisplay? displayPinCode;
  final BluetoothPasskeyDisplay? displayPasskey;
  final void Function()? onCancel;
  final void Function()? onRelease;
  final _BluetoothAgentObject _object;

  late final DBusRemoteObject _manager = DBusRemoteObject(
    _bus.system,
    name: busName,
    path: _agentManagerPath,
  );

  bool _registered = false;

  bool get isRegistered => _registered;

  Future<void> start({bool requestDefault = true}) async {
    if (_registered) return;
    await _bus.requireSystemName(busName);
    _object.agent = this;
    await _bus.system.registerObject(_object);
    try {
      await _manager.callMethod(
        agentManagerInterface,
        'RegisterAgent',
        [
          _agentObjectPath,
          DBusString(bluetoothAgentCapabilityToString(capability)),
        ],
      );
      if (requestDefault) {
        await _manager.callMethod(
          agentManagerInterface,
          'RequestDefaultAgent',
          [_agentObjectPath],
        );
      }
    } on DBusServiceUnknownException catch (error) {
      await _bus.system.unregisterObject(_object);
      throw ArcaneServiceUnavailableException(
        busName,
        interfaceName: agentManagerInterface,
        cause: error,
      );
    } on DBusMethodResponseException catch (error) {
      await _bus.system.unregisterObject(_object);
      throw ArcaneServiceConflictException(
        busName,
        interfaceName: agentManagerInterface,
        message:
            'Bluetooth agent registration was rejected: ${error.errorName}',
        cause: error,
      );
    }
    _registered = true;
  }

  Future<void> stop() async {
    if (!_registered) return;
    _registered = false;
    try {
      await _manager.callMethod(
        agentManagerInterface,
        'UnregisterAgent',
        [_agentObjectPath],
      );
    } on DBusMethodResponseException {
      _registered = false;
    }
    await _bus.system.unregisterObject(_object);
  }

  Future<void> dispose() => stop();
}

class _BluetoothAgentObject extends DBusObject {
  _BluetoothAgentObject() : super(BluetoothAgent._agentObjectPath);

  BluetoothAgent? agent;

  @override
  List<DBusIntrospectInterface> introspect() {
    return [
      DBusIntrospectInterface(
        'org.bluez.Agent1',
        methods: [
          _method('Release'),
          _method(
            'RequestPinCode',
            inArgs: [DBusSignature('o')],
            outArgs: [DBusSignature('s')],
          ),
          _method(
            'DisplayPinCode',
            inArgs: [DBusSignature('o'), DBusSignature('s')],
          ),
          _method(
            'RequestPasskey',
            inArgs: [DBusSignature('o')],
            outArgs: [DBusSignature('u')],
          ),
          _method(
            'DisplayPasskey',
            inArgs: [
              DBusSignature('o'),
              DBusSignature('u'),
              DBusSignature('q'),
            ],
          ),
          _method(
            'RequestConfirmation',
            inArgs: [DBusSignature('o'), DBusSignature('u')],
          ),
          _method(
            'RequestAuthorization',
            inArgs: [DBusSignature('o')],
          ),
          _method(
            'AuthorizeService',
            inArgs: [DBusSignature('o'), DBusSignature('s')],
          ),
          _method('Cancel'),
        ],
      ),
    ];
  }

  DBusIntrospectMethod _method(
    String name, {
    List<DBusSignature> inArgs = const [],
    List<DBusSignature> outArgs = const [],
  }) {
    return DBusIntrospectMethod(
      name,
      args: [
        ...inArgs.map(
          (signature) => DBusIntrospectArgument(
            signature,
            DBusArgumentDirection.in_,
          ),
        ),
        ...outArgs.map(
          (signature) => DBusIntrospectArgument(
            signature,
            DBusArgumentDirection.out,
          ),
        ),
      ],
    );
  }

  @override
  Future<DBusMethodResponse> handleMethodCall(DBusMethodCall call) async {
    if (call.interface != 'org.bluez.Agent1') {
      return DBusMethodErrorResponse.unknownInterface();
    }
    final agent = this.agent;
    if (agent == null) {
      return DBusMethodErrorResponse.failed('Agent is not registered');
    }
    switch (call.name) {
      case 'Release':
        agent.onRelease?.call();
        return DBusMethodSuccessResponse();
      case 'RequestPinCode':
        final callback = agent.requestPinCode;
        if (callback == null) {
          return DBusMethodErrorResponse.notSupported();
        }
        final pinCode = await callback(call.values[0].asObjectPath().value);
        if (pinCode == null) {
          return DBusMethodErrorResponse.failed('No PIN code provided');
        }
        return DBusMethodSuccessResponse([DBusString(pinCode)]);
      case 'DisplayPinCode':
        agent.displayPinCode?.call(
          call.values[0].asObjectPath().value,
          call.values[1].asString(),
        );
        return DBusMethodSuccessResponse();
      case 'RequestPasskey':
        final callback = agent.requestPasskey;
        if (callback == null) {
          return DBusMethodErrorResponse.notSupported();
        }
        final passkey = await callback(call.values[0].asObjectPath().value);
        if (passkey == null) {
          return DBusMethodErrorResponse.failed('No passkey provided');
        }
        return DBusMethodSuccessResponse([DBusUint32(passkey)]);
      case 'DisplayPasskey':
        agent.displayPasskey?.call(
          call.values[0].asObjectPath().value,
          call.values[1].asUint32(),
          call.values[2].asUint16(),
        );
        return DBusMethodSuccessResponse();
      case 'RequestConfirmation':
        final callback = agent.requestConfirmation;
        if (callback == null) {
          return DBusMethodErrorResponse.notSupported();
        }
        final accepted = await callback(
          call.values[0].asObjectPath().value,
          call.values[1].asUint32(),
        );
        return accepted
            ? DBusMethodSuccessResponse()
            : DBusMethodErrorResponse.failed('Confirmation rejected');
      case 'RequestAuthorization':
        final callback = agent.requestAuthorization;
        if (callback == null) {
          return DBusMethodErrorResponse.notSupported();
        }
        final accepted = await callback(call.values[0].asObjectPath().value);
        return accepted
            ? DBusMethodSuccessResponse()
            : DBusMethodErrorResponse.failed('Authorization rejected');
      case 'AuthorizeService':
        final callback = agent.authorizeService;
        if (callback == null) {
          return DBusMethodErrorResponse.notSupported();
        }
        final accepted = await callback(
          call.values[0].asObjectPath().value,
          call.values[1].asString(),
        );
        return accepted
            ? DBusMethodSuccessResponse()
            : DBusMethodErrorResponse.failed('Service authorization rejected');
      case 'Cancel':
        agent.onCancel?.call();
        return DBusMethodSuccessResponse();
      default:
        return DBusMethodErrorResponse.unknownMethod();
    }
  }

  @override
  Future<DBusMethodResponse> getAllProperties(String interface) async {
    if (interface != 'org.bluez.Agent1') {
      return DBusMethodErrorResponse.unknownInterface();
    }
    return DBusGetAllPropertiesResponse({});
  }
}
