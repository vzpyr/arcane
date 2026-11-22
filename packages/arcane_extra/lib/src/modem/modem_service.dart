import 'dart:async';

import 'package:dbus/dbus.dart';

import '../core/arcane_bus.dart';
import '../core/dbus_values.dart';

enum ModemState {
  failed,
  initializing,
  locked,
  disabled,
  disabling,
  enabling,
  enabled,
  searching,
  registered,
  disconnecting,
  connecting,
  connected,
  unknown,
}

ModemState modemStateFromValue(int? value) {
  return switch (value) {
    0 => ModemState.failed,
    1 => ModemState.initializing,
    2 => ModemState.locked,
    3 => ModemState.disabled,
    4 => ModemState.disabling,
    5 => ModemState.enabling,
    6 => ModemState.enabled,
    7 => ModemState.searching,
    8 => ModemState.registered,
    9 => ModemState.disconnecting,
    10 => ModemState.connecting,
    11 => ModemState.connected,
    _ => ModemState.unknown,
  };
}

enum SmsState { stored, receiving, received, sending, sent, storing, unknown }

SmsState smsStateFromValue(int? value) {
  return switch (value) {
    0 => SmsState.stored,
    1 => SmsState.receiving,
    2 => SmsState.received,
    3 => SmsState.sending,
    4 => SmsState.sent,
    5 => SmsState.storing,
    _ => SmsState.unknown,
  };
}

enum SmsDeliveryState { unknown, pending, complete, failed }

SmsDeliveryState smsDeliveryStateFromValue(int? value) {
  return switch (value) {
    1 => SmsDeliveryState.pending,
    2 => SmsDeliveryState.complete,
    3 => SmsDeliveryState.failed,
    _ => SmsDeliveryState.unknown,
  };
}

const _accessTechnologyNames = <int, String>{
  1: 'pstn',
  2: 'gsm',
  4: 'gsm-compact',
  8: 'gprs',
  16: 'edge',
  32: 'umts',
  64: 'hsdpa',
  128: 'hsupa',
  256: 'hspa',
  512: 'hspa-plus',
  1024: 'lte',
  2048: 'lte-ca',
  4096: '5gnr',
};

List<String> accessTechnologyNames(int? value) {
  if (value == null || value == 0) return const [];
  final names = <String>[];
  for (final entry in _accessTechnologyNames.entries) {
    if (value & entry.key != 0) names.add(entry.value);
  }
  return names;
}

const _unlockNames = <int, String>{
  1: 'sim-pin',
  2: 'sim-pin2',
  4: 'sim-puk',
  8: 'sim-puk2',
  16: 'ph-net-pin',
  32: 'ph-net-puk',
  64: 'ph-sim-pin',
  128: 'ph-sim-puk',
  256: 'ph-fsim-pin',
  512: 'ph-fsim-puk',
  1024: 'ph-net-sub-pin',
  2048: 'ph-net-sub-puk',
  4096: 'ph-corp-pin',
  8192: 'ph-corp-puk',
  16384: 'ph-corp-sub-pin',
  32768: 'ph-corp-sub-puk',
};

List<String> unlockRequirementNames(int? value) {
  if (value == null || value == 0) return const [];
  final names = <String>[];
  for (final entry in _unlockNames.entries) {
    if (value & entry.key != 0) names.add(entry.value);
  }
  return names;
}

class ModemSim {
  final String path;
  final bool active;
  final String simIdentifier;
  final String imsi;
  final String operatorIdentifier;
  final String operatorName;
  final List<String> emergencyNumbers;
  final String eid;
  final int simType;

  const ModemSim({
    required this.path,
    required this.active,
    required this.simIdentifier,
    required this.imsi,
    required this.operatorIdentifier,
    required this.operatorName,
    required this.emergencyNumbers,
    required this.eid,
    required this.simType,
  });

  String get objectPath => path;

  bool get isPresent => simIdentifier.isNotEmpty || imsi.isNotEmpty;

  factory ModemSim._fromProperties(String path, Map<String, DBusValue> value) {
    final values = nativeMap(value);
    return ModemSim(
      path: path,
      active: nativeBool(values['Active']) ?? false,
      simIdentifier: nativeString(values['SimIdentifier']) ?? '',
      imsi: nativeString(values['Imsi']) ?? '',
      operatorIdentifier: nativeString(values['OperatorIdentifier']) ?? '',
      operatorName: nativeString(values['OperatorName']) ?? '',
      emergencyNumbers: nativeStringList(values['EmergencyNumbers']),
      eid: nativeString(values['Eid']) ?? '',
      simType: nativeInt(values['SimType']) ?? 0,
    );
  }
}

class ModemSms {
  final String path;
  final String number;
  final String text;
  final SmsState state;
  final SmsDeliveryState deliveryState;
  final DateTime? timestamp;
  final String storage;

  const ModemSms({
    required this.path,
    required this.number,
    required this.text,
    required this.state,
    required this.deliveryState,
    required this.timestamp,
    required this.storage,
  });

  String get objectPath => path;

  bool get isIncoming =>
      state == SmsState.received || state == SmsState.receiving;

  bool get isOutgoing => state == SmsState.sent || state == SmsState.sending;

  factory ModemSms._fromProperties(String path, Map<String, DBusValue> value) {
    final values = nativeMap(value);
    return ModemSms(
      path: path,
      number: nativeString(values['Number']) ?? '',
      text: nativeString(values['Text']) ?? '',
      state: smsStateFromValue(nativeInt(values['State'])),
      deliveryState: smsDeliveryStateFromValue(
        nativeInt(values['DeliveryState']),
      ),
      timestamp: _dateFromString(nativeString(values['Timestamp'])),
      storage: nativeString(values['Storage']) ?? '',
    );
  }
}

class Modem {
  Modem._({
    required ArcaneBus bus,
    required this.path,
    required this.state,
    required this.stateFailedReason,
    required this.manufacturer,
    required this.model,
    required this.revision,
    required this.deviceIdentifier,
    required this.equipmentIdentifier,
    required this.drivers,
    required this.plugin,
    required this.primaryPort,
    required this.signalQuality,
    required this.signalRecent,
    required this.accessTechnologies,
    required this.unlockRequired,
    required this.unlockRetryCount,
    required this.ownNumbers,
    required this.powerState,
    required this.sim,
    required this.sms,
  }) : _bus = bus;

  static const interfaceName = 'org.freedesktop.ModemManager1.Modem';
  static const messagingInterface =
      'org.freedesktop.ModemManager1.Modem.Messaging';
  static const gppInterface = 'org.freedesktop.ModemManager1.Modem.Modem3gpp';
  static const simpleInterface = 'org.freedesktop.ModemManager1.Modem.Simple';

  final ArcaneBus _bus;
  final String path;
  final ModemState state;
  final int stateFailedReason;
  final String manufacturer;
  final String model;
  final String revision;
  final String deviceIdentifier;
  final String equipmentIdentifier;
  final List<String> drivers;
  final String plugin;
  final String primaryPort;
  final int signalQuality;
  final bool signalRecent;
  final List<String> accessTechnologies;
  final int unlockRequired;
  final int unlockRetryCount;
  final List<String> ownNumbers;
  final int powerState;
  final ModemSim? sim;
  final List<ModemSms> sms;

  late final DBusRemoteObject _object = DBusRemoteObject(
    _bus.system,
    name: ModemManagerService.busName,
    path: DBusObjectPath(path),
  );

  String get objectPath => path;

  DBusRemoteObject get rawObject => _object;

  String get displayName {
    if (manufacturer.isNotEmpty && model.isNotEmpty) {
      return '$manufacturer $model';
    }
    if (model.isNotEmpty) return model;
    return equipmentIdentifier;
  }

  bool get isConnected => state == ModemState.connected;

  bool get isRegistered => state == ModemState.registered || isConnected;

  bool get isLocked => state == ModemState.locked || unlockRequired != 0;

  bool get hasSim => sim?.isPresent ?? false;

  String get operatorName => sim?.operatorName ?? '';

  List<ModemSms> get inbox => sms.where((item) => item.isIncoming).toList();

  Future<void> enable(bool enabled) => _object.callMethod(
        interfaceName,
        'Enable',
        [DBusBoolean(enabled)],
      );

  Future<void> reset() => _object.callMethod(interfaceName, 'Reset', const []);

  Future<void> setPowerState(int powerState) => _object.callMethod(
        interfaceName,
        'SetPowerState',
        [DBusUint32(powerState)],
      );

  Future<void> registerOperator(String operatorId) => _object.callMethod(
        gppInterface,
        'Register',
        [DBusString(operatorId)],
      );

  Future<void> connect({Map<String, Object?> properties = const {}}) {
    return _object.callMethod(
      simpleInterface,
      'Connect',
      [_variantDict(properties)],
    );
  }

  Future<void> disconnect() async {
    final reply = await _object.callMethod(
      simpleInterface,
      'ListBearers',
      const [],
      replySignature: DBusSignature('ao'),
    );
    final value = reply.returnValues.isEmpty ? null : reply.returnValues.first;
    if (value is! DBusArray) return;
    for (final bearer in value.mapObjectPath()) {
      await _object.callMethod(
        simpleInterface,
        'Disconnect',
        [DBusObjectPath(bearer.value)],
      );
    }
  }

  Future<String?> sendSms(String number, String text) async {
    final reply = await _object.callMethod(
      messagingInterface,
      'Create',
      [
        _variantDict({'number': number, 'text': text}),
      ],
      replySignature: DBusSignature('o'),
    );
    final path = objectPathValue(
      reply.returnValues.isEmpty ? null : reply.returnValues.first,
    );
    if (path == null) return null;
    final smsObject = DBusRemoteObject(
      _bus.system,
      name: ModemManagerService.busName,
      path: DBusObjectPath(path),
    );
    await smsObject.callMethod(
      ModemManagerService.smsInterface,
      'Send',
      const [],
    );
    return path;
  }

  Future<void> deleteSms(String smsPath) => _object.callMethod(
        messagingInterface,
        'Delete',
        [DBusObjectPath(smsPath)],
      );

  Future<void> sendPin(String pin) => _object.callMethod(
        interfaceName,
        'SendPin',
        [DBusString(pin)],
      );

  Future<void> sendPuk(String puk, String pin) => _object.callMethod(
        interfaceName,
        'SendPuk',
        [DBusString(puk), DBusString(pin)],
      );

  factory Modem._fromInterfaces(
    ArcaneBus bus,
    String path,
    Map<String, Map<String, DBusValue>> interfaces,
    Map<String, ModemSim> sims,
    Map<String, ModemSms> messages,
  ) {
    final values = nativeMap(interfaces[interfaceName] ?? const {});
    final signal = interfaces[interfaceName]?['SignalQuality'];
    var quality = 0;
    var recent = false;
    final unwrappedSignal = unwrapVariant(signal);
    if (unwrappedSignal is DBusStruct && unwrappedSignal.children.length >= 2) {
      quality = intValue(unwrappedSignal.children[0]) ?? 0;
      recent = boolValue(unwrappedSignal.children[1]) ?? false;
    }
    final simPath = nativeString(values['Sim']) ?? '';
    final messagePaths = <String>{
      ...nativeStringList(values['Messages']),
      if (interfaces[messagingInterface]?['Messages']
          case final DBusArray value)
        ...value.mapObjectPath().map((path) => path.value),
    };
    final retries = nativeStringMap(values['UnlockRetries']);
    return Modem._(
      bus: bus,
      path: path,
      state: modemStateFromValue(nativeInt(values['State'])),
      stateFailedReason: nativeInt(values['StateFailedReason']) ?? 0,
      manufacturer: nativeString(values['Manufacturer']) ?? '',
      model: nativeString(values['Model']) ?? '',
      revision: nativeString(values['Revision']) ?? '',
      deviceIdentifier: nativeString(values['DeviceIdentifier']) ?? '',
      equipmentIdentifier: nativeString(values['EquipmentIdentifier']) ?? '',
      drivers: nativeStringList(values['Drivers']),
      plugin: nativeString(values['Plugin']) ?? '',
      primaryPort: nativeString(values['PrimaryPort']) ?? '',
      signalQuality: quality,
      signalRecent: recent,
      accessTechnologies: accessTechnologyNames(
        nativeInt(values['AccessTechnologies']),
      ),
      unlockRequired: nativeInt(values['UnlockRequired']) ?? 0,
      unlockRetryCount: retries.values
          .map(nativeInt)
          .whereType<int>()
          .fold<int>(0, (total, value) => total + value),
      ownNumbers: nativeStringList(values['OwnNumbers']),
      powerState: nativeInt(values['PowerState']) ?? 0,
      sim: sims[simPath],
      sms: [
        for (final messagePath in messagePaths)
          if (messages[messagePath] case final message?) message,
      ],
    );
  }
}

class ModemManagerService {
  ModemManagerService({ArcaneBus? bus}) : _bus = bus ?? ArcaneBus();

  static const busName = 'org.freedesktop.ModemManager1';
  static const smsInterface = 'org.freedesktop.ModemManager1.Sms';
  static const simInterface = 'org.freedesktop.ModemManager1.Sim';
  static const _objectPath =
      DBusObjectPath.unchecked('/org/freedesktop/ModemManager1');

  final ArcaneBus _bus;
  final StreamController<List<Modem>> _modemsController =
      StreamController<List<Modem>>.broadcast();
  final StreamController<Modem> _modemAddedController =
      StreamController<Modem>.broadcast();
  final StreamController<Modem> _modemRemovedController =
      StreamController<Modem>.broadcast();

  late final DBusRemoteObjectManager _objects = DBusRemoteObjectManager(
    _bus.system,
    name: busName,
    path: _objectPath,
  );

  String get objectPath => _objectPath.value;

  DBusRemoteObject get rawObject => _objects;

  StreamSubscription<DBusSignal>? _subscription;
  Timer? _refreshTimer;
  List<Modem> _modems = const [];
  bool _started = false;

  List<Modem> get modems => _modems;

  Stream<List<Modem>> get onChanged => _modemsController.stream;

  Stream<Modem> get onModemAdded => _modemAddedController.stream;

  Stream<Modem> get onModemRemoved => _modemRemovedController.stream;

  Future<bool> get isAvailable => _bus.hasSystemName(busName);

  Future<void> start() async {
    if (_started) return;
    _started = true;
    _subscription = _objects.signals.listen(
      (signal) {
        if (signal is DBusObjectManagerInterfacesAddedSignal ||
            signal is DBusObjectManagerInterfacesRemovedSignal ||
            signal is DBusPropertiesChangedSignal ||
            signal.name == 'Added' ||
            signal.name == 'Deleted') {
          _scheduleRefresh();
        }
      },
      onError: (Object error) {},
    );
    await refresh();
  }

  Future<void> refresh() async {
    try {
      final objects = await _objects.getManagedObjects();
      final sims = <String, ModemSim>{};
      final messages = <String, ModemSms>{};
      for (final entry in objects.entries) {
        final path = entry.key.value;
        final sim = entry.value[simInterface];
        if (sim != null) {
          sims[path] = ModemSim._fromProperties(path, sim);
        }
        final sms = entry.value[smsInterface];
        if (sms != null) {
          messages[path] = ModemSms._fromProperties(path, sms);
        }
      }
      final modems = <Modem>[];
      for (final entry in objects.entries) {
        final path = entry.key.value;
        final interfaces = entry.value;
        if (!interfaces.containsKey(Modem.interfaceName)) continue;
        modems.add(
          Modem._fromInterfaces(_bus, path, interfaces, sims, messages),
        );
      }
      modems.sort((a, b) => a.path.compareTo(b.path));
      final previous = _modems;
      _modems = List.unmodifiable(modems);
      if (!_modemsController.isClosed) _modemsController.add(_modems);
      for (final modem in modems) {
        if (!previous.any((item) => item.path == modem.path)) {
          if (!_modemAddedController.isClosed) _modemAddedController.add(modem);
        }
      }
      for (final modem in previous) {
        if (!modems.any((item) => item.path == modem.path)) {
          if (!_modemRemovedController.isClosed) {
            _modemRemovedController.add(modem);
          }
        }
      }
    } on DBusMethodResponseException {
      _modems = const [];
      if (!_modemsController.isClosed) _modemsController.add(_modems);
    }
  }

  void _scheduleRefresh() {
    if (!_started) return;
    if (_refreshTimer?.isActive ?? false) return;
    _refreshTimer = Timer(const Duration(milliseconds: 200), () {
      _refreshTimer = null;
      unawaited(refresh());
    });
  }

  Future<void> stop() async {
    if (!_started) return;
    _started = false;
    _refreshTimer?.cancel();
    _refreshTimer = null;
    await _subscription?.cancel();
    _subscription = null;
  }

  Future<void> dispose() => stop();
}

DBusDict _variantDict(Map<String, Object?> values) {
  return DBusDict.stringVariant(
    values.map(
      (key, value) => MapEntry(
        key,
        value is DBusValue
            ? value
            : value is int
                ? DBusInt32(value)
                : DBusString('$value'),
      ),
    ),
  );
}

DateTime? _dateFromString(String? value) {
  if (value == null || value.isEmpty) return null;
  return DateTime.tryParse(value);
}
