import 'dart:async';

import 'package:dbus/dbus.dart';

import '../core/arcane_bus.dart';
import '../core/arcane_exceptions.dart';
import 'tray_models.dart';

const _watcherName = 'org.kde.StatusNotifierWatcher';
const _watcherInterface = 'org.kde.StatusNotifierWatcher';
const _watcherPath = DBusObjectPath.unchecked('/StatusNotifierWatcher');

class _TrayWatcherObject extends DBusObject {
  _TrayWatcherObject(this._watcher) : super(_watcherPath);

  final TrayWatcher _watcher;

  @override
  List<DBusIntrospectInterface> introspect() {
    return [
      DBusIntrospectInterface(
        _watcherInterface,
        methods: [
          DBusIntrospectMethod(
            'RegisterStatusNotifierItem',
            args: [
              DBusIntrospectArgument(
                DBusSignature('s'),
                DBusArgumentDirection.in_,
                name: 'service',
              ),
            ],
          ),
          DBusIntrospectMethod(
            'RegisterStatusNotifierHost',
            args: [
              DBusIntrospectArgument(
                DBusSignature('s'),
                DBusArgumentDirection.in_,
                name: 'service',
              ),
            ],
          ),
        ],
        signals: [
          DBusIntrospectSignal(
            'StatusNotifierItemRegistered',
            args: [
              DBusIntrospectArgument(
                DBusSignature('s'),
                DBusArgumentDirection.out,
                name: 'service',
              ),
            ],
          ),
          DBusIntrospectSignal(
            'StatusNotifierItemUnregistered',
            args: [
              DBusIntrospectArgument(
                DBusSignature('s'),
                DBusArgumentDirection.out,
                name: 'service',
              ),
            ],
          ),
          DBusIntrospectSignal('StatusNotifierHostRegistered'),
          DBusIntrospectSignal('StatusNotifierHostUnregistered'),
        ],
        properties: [
          DBusIntrospectProperty(
            'RegisteredStatusNotifierItems',
            DBusSignature('as'),
            access: DBusPropertyAccess.read,
          ),
          DBusIntrospectProperty(
            'IsStatusNotifierHostRegistered',
            DBusSignature('b'),
            access: DBusPropertyAccess.read,
          ),
          DBusIntrospectProperty(
            'ProtocolVersion',
            DBusSignature('i'),
            access: DBusPropertyAccess.read,
          ),
        ],
      ),
    ];
  }

  @override
  Future<DBusMethodResponse> handleMethodCall(DBusMethodCall call) async {
    if (call.interface != _watcherInterface) {
      return DBusMethodErrorResponse.unknownInterface();
    }
    switch (call.name) {
      case 'RegisterStatusNotifierItem':
        final service = call.values[0].asString();
        final registration = _watcher._addRegistration(
          service,
          call.sender ?? '',
        );
        if (registration != null) {
          await emitSignal(
            _watcherInterface,
            'StatusNotifierItemRegistered',
            [DBusString(registration.registration)],
          );
        }
        return DBusMethodSuccessResponse();
      case 'RegisterStatusNotifierHost':
        _watcher._setHostRegistered(true);
        await emitSignal(
          _watcherInterface,
          'StatusNotifierHostRegistered',
        );
        return DBusMethodSuccessResponse();
      default:
        return DBusMethodErrorResponse.unknownMethod();
    }
  }

  @override
  Future<DBusMethodResponse> getProperty(
    String interface,
    String name,
  ) async {
    if (interface != _watcherInterface) {
      return DBusMethodErrorResponse.unknownInterface();
    }
    switch (name) {
      case 'RegisteredStatusNotifierItems':
        return DBusGetPropertyResponse(
          DBusArray.string(
            _watcher.registrations.map((item) => item.registration),
          ),
        );
      case 'IsStatusNotifierHostRegistered':
        return DBusGetPropertyResponse(
          DBusBoolean(_watcher.hostRegistered),
        );
      case 'ProtocolVersion':
        return DBusGetPropertyResponse(DBusInt32(0));
      default:
        return DBusMethodErrorResponse.unknownProperty();
    }
  }

  @override
  Future<DBusMethodResponse> getAllProperties(String interface) async {
    if (interface != _watcherInterface) {
      return DBusMethodErrorResponse.unknownInterface();
    }
    return DBusGetAllPropertiesResponse({
      'RegisteredStatusNotifierItems': DBusArray.string(
        _watcher.registrations.map((item) => item.registration),
      ),
      'IsStatusNotifierHostRegistered': DBusBoolean(_watcher.hostRegistered),
      'ProtocolVersion': DBusInt32(0),
    });
  }
}

class TrayWatcher {
  TrayWatcher({ArcaneBus? bus}) : _bus = bus ?? ArcaneBus();

  static const busName = _watcherName;
  static const interfaceName = _watcherInterface;
  static const objectPath = '/StatusNotifierWatcher';

  final ArcaneBus _bus;
  late final _TrayWatcherObject _object = _TrayWatcherObject(this);
  final Map<String, TrayRegistration> _registrations = {};
  final StreamController<List<TrayRegistration>> _registrationsController =
      StreamController<List<TrayRegistration>>.broadcast();
  final StreamController<TrayRegistration> _itemRegisteredController =
      StreamController<TrayRegistration>.broadcast();
  final StreamController<TrayRegistration> _itemUnregisteredController =
      StreamController<TrayRegistration>.broadcast();
  final StreamController<void> _hostRegisteredController =
      StreamController<void>.broadcast();
  final StreamController<void> _hostUnregisteredController =
      StreamController<void>.broadcast();

  StreamSubscription<DBusNameOwnerChangedEvent>? _nameSubscription;
  bool _started = false;
  bool _hostRegistered = false;

  bool get isStarted => _started;

  bool get hostRegistered => _hostRegistered;

  List<TrayRegistration> get registrations {
    final result = _registrations.values.toList();
    result.sort((a, b) => a.registration.compareTo(b.registration));
    return List.unmodifiable(result);
  }

  Stream<List<TrayRegistration>> get onRegistrationsChanged =>
      _registrationsController.stream;

  Stream<TrayRegistration> get onItemRegistered =>
      _itemRegisteredController.stream;

  Stream<TrayRegistration> get onItemUnregistered =>
      _itemUnregisteredController.stream;

  Stream<void> get onHostRegistered => _hostRegisteredController.stream;

  Stream<void> get onHostUnregistered => _hostUnregisteredController.stream;

  Future<void> start({
    bool replaceExisting = false,
    bool becomeHost = true,
  }) async {
    if (_started) return;
    DBusRequestNameReply reply;
    try {
      reply = await _bus.session.requestName(
        busName,
        flags: {
          DBusRequestNameFlag.doNotQueue,
          if (replaceExisting) DBusRequestNameFlag.replaceExisting,
        },
      );
    } on DBusClosedException catch (error) {
      throw ArcaneServiceUnavailableException(busName, cause: error);
    } on DBusMethodResponseException catch (error) {
      throw ArcaneServiceConflictException(
        busName,
        interfaceName: interfaceName,
        message: 'Could not acquire the StatusNotifierWatcher name '
            '(${error.errorName})',
        cause: error,
      );
    }
    if (reply == DBusRequestNameReply.exists ||
        reply == DBusRequestNameReply.inQueue) {
      throw const ArcaneServiceConflictException(
        busName,
        interfaceName: interfaceName,
        message: 'Another StatusNotifierWatcher is already running on the '
            'session bus',
      );
    }
    try {
      await _bus.session.registerObject(_object);
    } catch (error) {
      await _bus.session.releaseName(busName);
      throw ArcaneServiceConflictException(
        busName,
        interfaceName: interfaceName,
        message: 'Could not register the StatusNotifierWatcher object',
        cause: error,
      );
    }
    _started = true;
    _nameSubscription = _bus.session.nameOwnerChanged.listen((event) {
      if (event.newOwner == null) {
        _removeByBusName(event.name);
      }
    });
    if (becomeHost) {
      _setHostRegistered(true);
      await _object.emitSignal(
        interfaceName,
        'StatusNotifierHostRegistered',
      );
    }
  }

  TrayRegistration? _addRegistration(String service, String sender) {
    final isPath = service.startsWith('/');
    final busName = isPath ? sender : service;
    final path = isPath ? service : '/StatusNotifierItem';
    if (busName.isEmpty) return null;
    final key = '$busName|$path';
    if (_registrations.containsKey(key)) return null;
    final registration = TrayRegistration(
      registration: service,
      busName: busName,
      path: path,
    );
    _registrations[key] = registration;
    _itemRegisteredController.add(registration);
    _emitRegistrations();
    return registration;
  }

  Future<void> _removeRegistration(TrayRegistration registration) async {
    final removed = _registrations.remove(registration.key);
    if (removed == null) return;
    _itemUnregisteredController.add(removed);
    _emitRegistrations();
    if (_started) {
      await _object.emitSignal(
        interfaceName,
        'StatusNotifierItemUnregistered',
        [DBusString(removed.registration)],
      );
    }
  }

  void _removeByBusName(String busName) {
    for (final registration in _registrations.values.toList()) {
      if (registration.busName == busName) {
        unawaited(_removeRegistration(registration));
      }
    }
  }

  void _setHostRegistered(bool registered) {
    if (_hostRegistered == registered) return;
    _hostRegistered = registered;
    if (registered) {
      _hostRegisteredController.add(null);
    } else {
      _hostUnregisteredController.add(null);
    }
  }

  void _emitRegistrations() {
    if (!_registrationsController.isClosed) {
      _registrationsController.add(registrations);
    }
  }

  Future<void> stop() async {
    if (!_started) return;
    _started = false;
    await _nameSubscription?.cancel();
    _nameSubscription = null;
    _registrations.clear();
    _emitRegistrations();
    await _bus.session.unregisterObject(_object);
    await _bus.session.releaseName(busName);
    _setHostRegistered(false);
  }

  Future<void> dispose() => stop();
}
