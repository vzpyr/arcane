import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dbus/dbus.dart';

import '../core/arcane_bus.dart';
import '../core/arcane_exceptions.dart';
import '../core/dbus_values.dart';

enum AccountsUserType { standard, administrator, unknown }

AccountsUserType accountsUserTypeFromValue(int? value) {
  return switch (value) {
    0 => AccountsUserType.standard,
    1 => AccountsUserType.administrator,
    _ => AccountsUserType.unknown,
  };
}

class AccountsLoginHistoryEntry {
  final DateTime? loginTime;
  final DateTime? logoutTime;
  final Map<String, Object?> details;

  const AccountsLoginHistoryEntry({
    required this.loginTime,
    required this.logoutTime,
    this.details = const {},
  });
}

class AccountsUser {
  AccountsUser._({
    required ArcaneBus bus,
    required this.path,
    required this.userName,
    required this.uid,
    required this.realName,
    required this.email,
    required this.iconFile,
    required this.homeDirectory,
    required this.shell,
    required this.language,
    required this.languages,
    required this.location,
    required this.xSession,
    required this.session,
    required this.sessionType,
    required this.accountType,
    required this.passwordMode,
    required this.passwordHint,
    required this.locked,
    required this.automaticLogin,
    required this.systemAccount,
    required this.localAccount,
    required this.saved,
    required this.usesHomed,
    required this.loginFrequency,
    required this.loginTime,
    required this.loginHistory,
  }) : _bus = bus;

  static const interfaceName = 'org.freedesktop.Accounts.User';

  final ArcaneBus _bus;
  final String path;
  final String userName;
  final int uid;
  final String realName;
  final String email;
  final String iconFile;
  final String homeDirectory;
  final String shell;
  final String language;
  final List<String> languages;
  final String location;
  final String xSession;
  final String session;
  final String sessionType;
  final AccountsUserType accountType;
  final int passwordMode;
  final String passwordHint;
  final bool locked;
  final bool automaticLogin;
  final bool systemAccount;
  final bool localAccount;
  final bool saved;
  final bool usesHomed;
  final int loginFrequency;
  final DateTime? loginTime;
  final List<AccountsLoginHistoryEntry> loginHistory;

  late final DBusRemoteObject _object = DBusRemoteObject(
    _bus.system,
    name: AccountsService.busName,
    path: DBusObjectPath(path),
  );

  String get objectPath => path;

  DBusRemoteObject get rawObject => _object;

  bool get isAdministrator => accountType == AccountsUserType.administrator;

  bool get hasIcon => iconFile.isNotEmpty;

  Stream<void> get onChanged => DBusSignalStream(
        _bus.system,
        sender: AccountsService.busName,
        path: DBusObjectPath(path),
        interface: interfaceName,
        name: 'Changed',
      );

  factory AccountsUser._fromProperties(
    ArcaneBus bus,
    String path,
    Map<String, DBusValue> properties,
  ) {
    final values = nativeMap(properties);
    return AccountsUser._(
      bus: bus,
      path: path,
      userName: nativeString(values['UserName']) ?? '',
      uid: nativeInt(values['Uid']) ?? 0,
      realName: nativeString(values['RealName']) ?? '',
      email: nativeString(values['Email']) ?? '',
      iconFile: nativeString(values['IconFile']) ?? '',
      homeDirectory: nativeString(values['HomeDirectory']) ?? '',
      shell: nativeString(values['Shell']) ?? '',
      language: nativeString(values['Language']) ?? '',
      languages: nativeStringList(values['Languages']),
      location: nativeString(values['Location']) ?? '',
      xSession: nativeString(values['XSession']) ?? '',
      session: nativeString(values['Session']) ?? '',
      sessionType: nativeString(values['SessionType']) ?? '',
      accountType: accountsUserTypeFromValue(nativeInt(values['AccountType'])),
      passwordMode: nativeInt(values['PasswordMode']) ?? 0,
      passwordHint: nativeString(values['PasswordHint']) ?? '',
      locked: nativeBool(values['Locked']) ?? false,
      automaticLogin: nativeBool(values['AutomaticLogin']) ?? false,
      systemAccount: nativeBool(values['SystemAccount']) ?? false,
      localAccount: nativeBool(values['LocalAccount']) ?? false,
      saved: nativeBool(values['Saved']) ?? false,
      usesHomed: nativeBool(values['UsesHomed']) ?? false,
      loginFrequency: nativeInt(values['LoginFrequency']) ?? 0,
      loginTime: _dateFromSeconds(nativeInt(values['LoginTime'])),
      loginHistory: _parseLoginHistory(properties['LoginHistory']),
    );
  }

  Future<AccountsUser> refresh() async {
    final properties = await _object.getAllProperties(interfaceName);
    return AccountsUser._fromProperties(_bus, path, properties);
  }

  Future<Uint8List?> readIcon() async {
    if (iconFile.isEmpty) return null;
    try {
      final file = File(iconFile);
      if (!await file.exists()) return null;
      return await file.readAsBytes();
    } on FileSystemException {
      return null;
    }
  }

  Future<void> setIconFile(String path) =>
      _set('SetIconFile', [DBusString(path)]);

  Future<void> setRealName(String value) =>
      _set('SetRealName', [DBusString(value)]);

  Future<void> setEmail(String value) => _set('SetEmail', [DBusString(value)]);

  Future<void> setLanguage(String value) =>
      _set('SetLanguage', [DBusString(value)]);

  Future<void> setLanguages(List<String> values) =>
      _set('SetLanguages', [DBusArray.string(values)]);

  Future<void> setLocation(String value) =>
      _set('SetLocation', [DBusString(value)]);

  Future<void> setShell(String value) => _set('SetShell', [DBusString(value)]);

  Future<void> setHomeDirectory(String value) =>
      _set('SetHomeDirectory', [DBusString(value)]);

  Future<void> setXSession(String value) =>
      _set('SetXSession', [DBusString(value)]);

  Future<void> setSession(String value) =>
      _set('SetSession', [DBusString(value)]);

  Future<void> setSessionType(String value) =>
      _set('SetSessionType', [DBusString(value)]);

  Future<void> setUserName(String value) =>
      _set('SetUserName', [DBusString(value)]);

  Future<void> setPasswordHint(String value) =>
      _set('SetPasswordHint', [DBusString(value)]);

  Future<void> setLocked(bool value) => _set('SetLocked', [DBusBoolean(value)]);

  Future<void> setAutomaticLogin(bool value) =>
      _set('SetAutomaticLogin', [DBusBoolean(value)]);

  Future<void> setAccountType(AccountsUserType value) {
    final raw = switch (value) {
      AccountsUserType.standard => 0,
      AccountsUserType.administrator => 1,
      AccountsUserType.unknown => -1,
    };
    if (raw < 0) {
      throw ArgumentError.value(value, 'value', 'Unknown account type');
    }
    return _set('SetAccountType', [DBusInt32(raw)]);
  }

  Future<void> setPassword(String password, String hint) =>
      _set('SetPassword', [DBusString(password), DBusString(hint)]);

  Future<void> setPasswordMode(int mode) =>
      _set('SetPasswordMode', [DBusInt32(mode)]);

  Future<void> setPasswordExpirationPolicy({
    required int lastChange,
    required int minDays,
    required int maxDays,
    required int warnDays,
    required int inactiveDays,
    required int expireDays,
  }) {
    return _set('SetPasswordExpirationPolicy', [
      DBusInt64(lastChange),
      DBusInt64(minDays),
      DBusInt64(maxDays),
      DBusInt64(warnDays),
      DBusInt64(inactiveDays),
      DBusInt64(expireDays),
    ]);
  }

  Future<void> setUserExpirationPolicy(int days) =>
      _set('SetUserExpirationPolicy', [DBusInt64(days)]);

  Future<void> _set(String method, List<DBusValue> values) async {
    await _bus.requireSystemName(AccountsService.busName);
    await _object.callMethod(interfaceName, method, values);
  }
}

class AccountsService {
  AccountsService({ArcaneBus? bus}) : _bus = bus ?? ArcaneBus();

  static const busName = 'org.freedesktop.Accounts';
  static const interfaceName = 'org.freedesktop.Accounts';
  static const userInterfaceName = AccountsUser.interfaceName;
  static const _objectPath =
      DBusObjectPath.unchecked('/org/freedesktop/Accounts');

  final ArcaneBus _bus;
  final StreamController<List<AccountsUser>> _usersController =
      StreamController<List<AccountsUser>>.broadcast();
  final StreamController<AccountsUser> _userAddedController =
      StreamController<AccountsUser>.broadcast();
  final StreamController<AccountsUser> _userRemovedController =
      StreamController<AccountsUser>.broadcast();

  late final DBusRemoteObject _manager = DBusRemoteObject(
    _bus.system,
    name: busName,
    path: _objectPath,
  );

  StreamSubscription<DBusSignal>? _subscription;
  StreamSubscription<DBusSignal>? _changedSubscription;
  StreamSubscription<bool>? _nameSubscription;
  List<AccountsUser> _users = const [];
  bool _started = false;
  bool _available = false;

  List<AccountsUser> get users => _users;

  Stream<List<AccountsUser>> get onChanged => _usersController.stream;

  Stream<AccountsUser> get onUserAdded => _userAddedController.stream;

  Stream<AccountsUser> get onUserRemoved => _userRemovedController.stream;

  bool get isAvailable => _available;

  Future<void> start() async {
    if (_started) return;
    _started = true;
    _available = await _bus.hasSystemName(busName);
    _nameSubscription = _bus.watchSystemName(busName, (present) {
      _available = present;
      if (present) {
        unawaited(refresh());
      } else {
        _users = const [];
        if (!_usersController.isClosed) _usersController.add(_users);
      }
    });
    _subscription = DBusSignalStream(
      _bus.system,
      sender: busName,
      path: _objectPath,
      interface: interfaceName,
    ).listen(_handleManagerSignal, onError: (Object error) {});
    _changedSubscription = DBusSignalStream(
      _bus.system,
      sender: busName,
      pathNamespace: _objectPath,
      interface: userInterfaceName,
      name: 'Changed',
    ).listen(_handleUserChanged, onError: (Object error) {});
    if (_available) await refresh();
  }

  Future<void> refresh() async {
    List<AccountsUser> users;
    try {
      users = await listCachedUsers();
    } on DBusMethodResponseException {
      users = const [];
    }
    _users = List.unmodifiable(users);
    if (!_usersController.isClosed) _usersController.add(_users);
  }

  Future<List<AccountsUser>> listCachedUsers() async {
    final reply = await _manager.callMethod(
      interfaceName,
      'ListCachedUsers',
      const [],
      replySignature: DBusSignature('ao'),
    );
    final value = reply.returnValues.isEmpty ? null : reply.returnValues.first;
    if (value is! DBusArray) return const [];
    final users = <AccountsUser>[];
    for (final path in value.mapObjectPath()) {
      final user = await _loadUser(path.value);
      if (user != null) users.add(user);
    }
    return users;
  }

  Future<AccountsUser?> findUserByName(String name) =>
      _find('FindUserByName', [DBusString(name)]);

  Future<AccountsUser?> findUserById(int uid) =>
      _find('FindUserById', [DBusInt64(uid)]);

  Future<AccountsUser?> _find(String method, List<DBusValue> values) async {
    try {
      final reply = await _manager.callMethod(
        interfaceName,
        method,
        values,
        replySignature: DBusSignature('o'),
      );
      final path = objectPathValue(
        reply.returnValues.isEmpty ? null : reply.returnValues.first,
      );
      if (path == null) return null;
      return await _loadUser(path);
    } on DBusMethodResponseException {
      return null;
    }
  }

  Future<String> cacheUser(String name) async {
    ensureServiceAvailable(_available, busName);
    final reply = await _manager.callMethod(
      interfaceName,
      'CacheUser',
      [DBusString(name)],
      replySignature: DBusSignature('o'),
    );
    return objectPathValue(
          reply.returnValues.isEmpty ? null : reply.returnValues.first,
        ) ??
        '';
  }

  Future<void> uncacheUser(String name) async {
    ensureServiceAvailable(_available, busName);
    await _manager.callMethod(
      interfaceName,
      'UncacheUser',
      [DBusString(name)],
    );
  }

  Future<List<String>> getUsersLanguages() async {
    final reply = await _manager.callMethod(
      interfaceName,
      'GetUsersLanguages',
      const [],
      replySignature: DBusSignature('as'),
    );
    return stringListValue(
      reply.returnValues.isEmpty ? null : reply.returnValues.first,
    );
  }

  Future<List<AccountsUser>> automaticLoginUsers() async {
    final properties = await _manager.getAllProperties(interfaceName);
    final users = <AccountsUser>[];
    for (final path in objectPathListValue(properties['AutomaticLoginUsers'])) {
      final user = await _loadUser(path.value);
      if (user != null) users.add(user);
    }
    return List.unmodifiable(users);
  }

  Future<bool> hasMultipleUsers() => _boolProperty('HasMultipleUsers');

  Future<bool> hasNoUsers() => _boolProperty('HasNoUsers');

  Future<String?> daemonVersion() async {
    final properties = await _manager.getAllProperties(interfaceName);
    return stringValue(properties['DaemonVersion']);
  }

  Future<bool> _boolProperty(String name) async {
    final properties = await _manager.getAllProperties(interfaceName);
    return boolValue(properties[name]) ?? false;
  }

  Future<AccountsUser?> _loadUser(String path) async {
    try {
      final object = DBusRemoteObject(
        _bus.system,
        name: busName,
        path: DBusObjectPath(path),
      );
      final properties = await object.getAllProperties(userInterfaceName);
      return AccountsUser._fromProperties(_bus, path, properties);
    } on DBusMethodResponseException {
      return null;
    }
  }

  Future<void> _handleManagerSignal(DBusSignal signal) async {
    if (signal.name == 'UserAdded') {
      final path = objectPathValue(
        signal.values.isEmpty ? null : signal.values.first,
      );
      if (path == null) return;
      final user = await _loadUser(path);
      if (user == null) return;
      _users = List.unmodifiable([..._users, user]);
      if (!_userAddedController.isClosed) _userAddedController.add(user);
      if (!_usersController.isClosed) _usersController.add(_users);
    } else if (signal.name == 'UserDeleted') {
      final path = objectPathValue(
        signal.values.isEmpty ? null : signal.values.first,
      );
      if (path == null) return;
      final removed = _users.where((user) => user.path == path).toList();
      _users = List.unmodifiable(
        _users.where((user) => user.path != path),
      );
      for (final user in removed) {
        if (!_userRemovedController.isClosed) _userRemovedController.add(user);
      }
      if (!_usersController.isClosed) _usersController.add(_users);
    }
  }

  Future<void> _handleUserChanged(DBusSignal signal) async {
    final user = await _loadUser(signal.path.value);
    if (user == null) return;
    final updated = <AccountsUser>[];
    var found = false;
    for (final existing in _users) {
      if (existing.path == user.path) {
        updated.add(user);
        found = true;
      } else {
        updated.add(existing);
      }
    }
    if (!found) return;
    _users = List.unmodifiable(updated);
    if (!_usersController.isClosed) _usersController.add(_users);
  }

  Future<void> stop() async {
    if (!_started) return;
    _started = false;
    await _nameSubscription?.cancel();
    _nameSubscription = null;
    await _subscription?.cancel();
    _subscription = null;
    await _changedSubscription?.cancel();
    _changedSubscription = null;
  }

  Future<void> dispose() async {
    await stop();
    await _usersController.close();
    await _userAddedController.close();
    await _userRemovedController.close();
  }
}

DateTime? _dateFromSeconds(int? seconds) {
  if (seconds == null || seconds <= 0) return null;
  return DateTime.fromMillisecondsSinceEpoch(seconds * 1000);
}

List<AccountsLoginHistoryEntry> _parseLoginHistory(DBusValue? value) {
  final unwrapped = unwrapVariant(value);
  if (unwrapped is! DBusArray) return const [];
  final entries = <AccountsLoginHistoryEntry>[];
  for (final entry in unwrapped.children.whereType<DBusStruct>()) {
    final children = entry.children;
    entries.add(
      AccountsLoginHistoryEntry(
        loginTime: _dateFromSeconds(
          children.isNotEmpty ? intValue(children[0]) : null,
        ),
        logoutTime: _dateFromSeconds(
          children.length > 1 ? intValue(children[1]) : null,
        ),
        details: children.length > 2
            ? nativeMap(variantDictValue(children[2]))
            : const {},
      ),
    );
  }
  return List.unmodifiable(entries);
}
