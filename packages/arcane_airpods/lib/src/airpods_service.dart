import 'dart:async';
import 'dart:typed_data';

import 'package:arcane_services/arcane_services.dart';

import 'airpods_crypto.dart';
import 'airpods_models.dart';
import 'airpods_protocol.dart';
import 'l2cap_worker.dart';

class AirpodsService {
  AirpodsService({
    BluetoothService? bluetoothService,
    this.bleStaleTimeout = const Duration(seconds: 20),
    this.l2capConnectRetryDelay = const Duration(milliseconds: 1200),
    this.maxL2capRetryDelay = const Duration(seconds: 15),
    this.errorReportAttempts = 3,
  })  : _bluetooth = bluetoothService ?? BluetoothService(),
        _ownsBluetooth = bluetoothService == null;

  final BluetoothService _bluetooth;
  final bool _ownsBluetooth;
  final Duration bleStaleTimeout;
  final Duration l2capConnectRetryDelay;
  final Duration maxL2capRetryDelay;
  final int errorReportAttempts;

  final StreamController<AirpodsSnapshot> _stateController =
      StreamController<AirpodsSnapshot>.broadcast();
  final StreamController<AirpodsStemPressEvent> _stemController =
      StreamController<AirpodsStemPressEvent>.broadcast();
  final StreamController<AirpodsHeadTrackingSample> _headTrackingController =
      StreamController<AirpodsHeadTrackingSample>.broadcast();
  final StreamController<int> _conversationAwarenessController =
      StreamController<int>.broadcast();
  final StreamController<String> _errorController =
      StreamController<String>.broadcast();

  final Map<String, AirpodsProximityKeys> _knownKeysByMac = {};
  final Map<String, AirpodsModelDescriptor> _knownModelsByMac = {};
  final Map<String, String> _rpaToMac = {};
  final Set<String> _rejectedRpas = {};

  StreamSubscription<List<BluetoothDevice>>? _devicesSub;
  StreamSubscription<BluetoothDevice>? _deviceAddedSub;
  StreamSubscription<BluetoothDevice>? _deviceRemovedSub;
  final Map<String, StreamSubscription<BluetoothDeviceInfo>> _deviceInfoSubs =
      {};

  L2capClient? _l2capClient;
  Future<void>? _closeFuture;
  StreamSubscription<Uint8List>? _l2capPacketSub;
  StreamSubscription<String>? _l2capErrorSub;
  StreamSubscription<void>? _l2capClosedSub;
  Timer? _retryTimer;
  Timer? _bleExpiryTimer;
  Timer? _featureFallbackTimer;

  String? _activeDevicePath;
  String? _activeMac;
  String? _connectingMac;
  int _connectGeneration = 0;
  int _connectAttempt = 0;
  bool _started = false;
  bool _disposed = false;
  bool _handshakeAcked = false;
  bool _featuresAcked = false;
  AirpodsSnapshot _state = const AirpodsSnapshot();

  BluetoothService get bluetoothService => _bluetooth;
  bool get isAvailable => _bluetooth.isAvailable;
  AirpodsSnapshot get state => _state;
  Stream<AirpodsSnapshot> get onChanged => _stateController.stream;
  Stream<AirpodsStemPressEvent> get onStemPress => _stemController.stream;
  Stream<AirpodsHeadTrackingSample> get onHeadTracking =>
      _headTrackingController.stream;
  Stream<int> get onConversationAwarenessLevel =>
      _conversationAwarenessController.stream;
  Stream<String> get onError => _errorController.stream;

  void seedKnownKeys(String macAddress, AirpodsProximityKeys keys) {
    final normalized = macAddress.toUpperCase();
    _knownKeysByMac[normalized] = keys;
    _rejectedRpas.clear();
  }

  Future<void> start() async {
    if (_started || _disposed) return;
    _started = true;
    _devicesSub = _bluetooth.onDevicesChanged.listen(_onDevicesChanged);
    _deviceAddedSub = _bluetooth.onDeviceAdded.listen((_) {
      _onDevicesChanged(_bluetooth.devices);
    });
    _deviceRemovedSub = _bluetooth.onDeviceRemoved.listen((device) {
      unawaited(_deviceInfoSubs.remove(device.path)?.cancel());
      if (device.path == _activeDevicePath) {
        unawaited(_disconnectAap());
      }
      _onDevicesChanged(_bluetooth.devices);
    });
    if (_ownsBluetooth) {
      await _bluetooth.start();
    }
    if (_disposed) return;
    _onDevicesChanged(_bluetooth.devices);
  }

  Future<void> connect() async {
    final targetPath = _state.devicePath ?? _findPairedAirpodsDevice()?.path;
    if (targetPath == null) return;
    for (final device in _bluetooth.devices) {
      if (device.path == targetPath) {
        await device.connect();
        return;
      }
    }
  }

  Future<void> disconnect() async {
    final targetPath = _state.devicePath;
    if (targetPath == null) return;
    for (final device in _bluetooth.devices) {
      if (device.path == targetPath) {
        await device.disconnect();
        return;
      }
    }
  }

  Future<bool> rename(String newName) async {
    final trimmed = newName.trim();
    if (trimmed.isEmpty || trimmed.length > 32) return false;
    final sent = _sendAap(AirpodsProtocol.renamePacket(trimmed));
    final path = _activeDevicePath;
    if (path != null) {
      for (final device in _bluetooth.devices) {
        if (device.path == path) {
          try {
            await device.setAlias(trimmed);
          } catch (_) {}
          break;
        }
      }
    }
    if (sent) {
      _updateState(_state.copyWith(displayName: trimmed));
    }
    return sent;
  }

  bool setListeningMode(AirpodsListeningMode mode) {
    final sent = _sendAap(AirpodsProtocol.setListeningModePacket(mode));
    if (sent) {
      _applyControlCommand(
        AapControlId.listeningMode,
        Uint8List.fromList([mode.wireValue]),
      );
    }
    return sent;
  }

  bool setListeningModeConfigMask(int mask) {
    final sent = _sendControl(AapControlId.listeningModeConfigs, [mask & 0x0F]);
    if (sent) {
      _applyControlCommand(
        AapControlId.listeningModeConfigs,
        Uint8List.fromList([mask & 0x0F]),
      );
    }
    return sent;
  }

  bool setAllowOffOption(bool enabled) =>
      _sendBoolControl(AapControlId.allowOffOption, enabled);

  bool setConversationAwareness(bool enabled) =>
      _sendBoolControl(AapControlId.conversationDetectConfig, enabled);

  bool setAdaptiveVolume(bool enabled) =>
      _sendBoolControl(AapControlId.adaptiveVolumeConfig, enabled);

  bool setAutoAncStrength(int level) {
    final clamped = level.clamp(0, 100);
    final sent = _sendControl(AapControlId.autoAncStrength, [clamped]);
    if (sent) {
      _applyControlCommand(
        AapControlId.autoAncStrength,
        Uint8List.fromList([clamped]),
      );
    }
    return sent;
  }

  bool setOneBudAnc(bool enabled) =>
      _sendBoolControl(AapControlId.oneBudAncMode, enabled);

  bool setEarDetection(bool enabled) =>
      _sendBoolControl(AapControlId.earDetectionConfig, enabled);

  bool setMicMode(AirpodsMicMode mode) {
    final sent = _sendControl(AapControlId.micMode, [mode.wireValue]);
    if (sent) {
      _applyControlCommand(
        AapControlId.micMode,
        Uint8List.fromList([mode.wireValue]),
      );
    }
    return sent;
  }

  bool setVolumeSwipe(bool enabled) =>
      _sendBoolControl(AapControlId.volumeSwipeMode, enabled);

  bool setVolumeSwipeInterval(AirpodsVolumeSwipeInterval interval) {
    final sent =
        _sendControl(AapControlId.volumeSwipeInterval, [interval.wireValue]);
    if (sent) {
      _applyControlCommand(
        AapControlId.volumeSwipeInterval,
        Uint8List.fromList([interval.wireValue]),
      );
    }
    return sent;
  }

  bool setClickHoldAction(
    AirpodsBudSide side,
    AirpodsClickHoldAction action,
  ) {
    final currentRight =
        _state.clickHoldRight ?? AirpodsClickHoldAction.noiseControl;
    final currentLeft =
        _state.clickHoldLeft ?? AirpodsClickHoldAction.noiseControl;
    final nextRight = side == AirpodsBudSide.right ? action : currentRight;
    final nextLeft = side == AirpodsBudSide.left ? action : currentLeft;
    final bytes = [nextRight.wireValue, nextLeft.wireValue];
    final sent = _sendControl(AapControlId.clickHoldMode, bytes);
    if (sent) {
      _applyControlCommand(
        AapControlId.clickHoldMode,
        Uint8List.fromList(bytes),
      );
    }
    return sent;
  }

  bool setClickHoldInterval(AirpodsIntervalSetting interval) {
    final sent =
        _sendControl(AapControlId.clickHoldInterval, [interval.wireValue]);
    if (sent) {
      _applyControlCommand(
        AapControlId.clickHoldInterval,
        Uint8List.fromList([interval.wireValue]),
      );
    }
    return sent;
  }

  bool setDoubleClickInterval(AirpodsIntervalSetting interval) {
    final sent =
        _sendControl(AapControlId.doubleClickInterval, [interval.wireValue]);
    if (sent) {
      _applyControlCommand(
        AapControlId.doubleClickInterval,
        Uint8List.fromList([interval.wireValue]),
      );
    }
    return sent;
  }

  bool setInCaseTone(bool enabled) =>
      _sendBoolControl(AapControlId.inCaseToneConfig, enabled);

  bool setChimeVolume(int volume) {
    final clamped = volume.clamp(0, 100);
    final sent = _sendControl(AapControlId.chimeVolume, [clamped]);
    if (sent) {
      _applyControlCommand(
        AapControlId.chimeVolume,
        Uint8List.fromList([clamped]),
      );
    }
    return sent;
  }

  bool setSleepDetection(bool enabled) =>
      _sendBoolControl(AapControlId.sleepDetectionConfig, enabled);

  bool setAutomaticConnection(bool enabled) =>
      _sendBoolControl(AapControlId.automaticConnectionConfig, enabled);

  bool setCrownDirection(AirpodsCrownDirection direction) {
    final sent = _sendControl(
        AapControlId.crownRotationDirection, [direction.wireValue]);
    if (sent) {
      _applyControlCommand(
        AapControlId.crownRotationDirection,
        Uint8List.fromList([direction.wireValue]),
      );
    }
    return sent;
  }

  bool setDynamicEndOfCharge(bool enabled) =>
      _sendBoolControl(AapControlId.dynamicEndOfCharge, enabled);

  bool setCallMuteOnSinglePress(bool muteOnSinglePress) {
    final values = [0x00, muteOnSinglePress ? 0x02 : 0x01];
    final sent = _sendControl(AapControlId.callManagementConfig, values);
    if (sent) {
      _applyControlCommand(
        AapControlId.callManagementConfig,
        Uint8List.fromList(values),
      );
    }
    return sent;
  }

  bool setAutoAnswer(bool enabled) =>
      _sendBoolControl(AapControlId.autoAnswerMode, enabled);

  bool setSoftwareMute(bool enabled) =>
      _sendBoolControl(AapControlId.softwareMuteConfig, enabled);

  bool setHearingAidEnabled(bool enabled) {
    final values = [0x01, enabled ? 0x01 : 0x02];
    final aidSent = _sendControl(AapControlId.hearingAid, values);
    final assistSent =
        _sendBoolControl(AapControlId.hearingAssistConfig, enabled);
    if (aidSent) {
      _applyControlCommand(AapControlId.hearingAid, Uint8List.fromList(values));
    }
    return aidSent && assistSent;
  }

  bool setPpeEnabled(bool enabled) =>
      _sendBoolControl(AapControlId.ppeToggleConfig, enabled);

  bool setHrmEnabled(bool enabled) =>
      _sendBoolControl(AapControlId.hrmState, enabled);

  bool setCustomEq(AirpodsCustomEq eq) {
    final normalized = AirpodsCustomEq(
      enabled: eq.enabled,
      low: eq.low.clamp(0, 100),
      mid: eq.mid.clamp(0, 100),
      high: eq.high.clamp(0, 100),
    );
    final sent = _sendAap(AirpodsProtocol.customEqPacket(normalized));
    if (sent) {
      _updateState(_state.copyWith(customEq: normalized));
    }
    return sent;
  }

  bool setHeadTrackingEnabled(bool enabled) {
    final packet = enabled
        ? AirpodsProtocol.startHeadTrackingPacket()
        : AirpodsProtocol.stopHeadTrackingPacket();
    final sent = _sendAap(packet);
    if (sent) {
      _updateState(
        _state.copyWith(
          headTrackingActive: enabled,
          clearHeadTrackingSample: !enabled,
        ),
      );
    }
    return sent;
  }

  bool setRawControlCommand(int identifier, List<int> values) {
    final sent = _sendControl(identifier, values);
    if (sent) {
      _applyControlCommand(
        identifier,
        Uint8List.fromList(values.isEmpty ? [0] : values),
      );
    }
    return sent;
  }

  bool _sendBoolControl(int identifier, bool enabled) {
    final sent = _sendAap(
      AirpodsProtocol.setBoolControlPacket(identifier, enabled),
    );
    if (sent) {
      _applyControlCommand(
        identifier,
        Uint8List.fromList([enabled ? 0x01 : 0x02]),
      );
    }
    return sent;
  }

  bool _sendControl(int identifier, List<int> values) =>
      _sendAap(AirpodsProtocol.controlCommandPacket(identifier, values));

  bool _sendAap(Uint8List packet) {
    final client = _l2capClient;
    if (client == null || !client.isConnected) return false;
    return client.sendPacket(packet);
  }

  bool _isAirpodsBluezDevice(BluetoothDeviceInfo? info) {
    if (info == null || info.blocked) return false;
    if (info.uuids.any(
      (u) => u.toLowerCase() == AirpodsProtocol.aapServiceUuid,
    )) {
      return true;
    }
    final pid = AirpodsModels.parseAppleProductId(info.modalias);
    if (pid != null && AirpodsModels.byProductId(pid) != null) {
      return true;
    }
    return false;
  }

  BluetoothDevice? _findPairedAirpodsDevice({bool connectedOnly = false}) {
    for (final device in _bluetooth.devices) {
      final info = device.info;
      if (!_isAirpodsBluezDevice(info)) continue;
      if (connectedOnly && !(info?.connected ?? false)) continue;
      return device;
    }
    return null;
  }

  void _onDevicesChanged(List<BluetoothDevice> devices) {
    if (_disposed) return;
    final activePaths = {for (final d in devices) d.path};
    for (final path in _deviceInfoSubs.keys.toList()) {
      if (!activePaths.contains(path)) {
        unawaited(_deviceInfoSubs.remove(path)?.cancel());
      }
    }
    for (final device in devices) {
      _deviceInfoSubs.putIfAbsent(
        device.path,
        () => device.onChanged.listen((_) => _evaluateDevices()),
      );
    }
    _evaluateDevices();
  }

  void _evaluateDevices() {
    if (_disposed) return;
    final connected = _findPairedAirpodsDevice(connectedOnly: true);
    if (connected != null && connected.info != null) {
      final info = connected.info!;
      final mac = info.address.toUpperCase();
      final pid = AirpodsModels.parseAppleProductId(info.modalias);
      final descriptor = _state.modelDescriptor ??
          _knownModelsByMac[mac] ??
          AirpodsModels.byProductId(pid);
      if (descriptor != null) {
        _knownModelsByMac[mac] = descriptor;
      }
      _bleExpiryTimer?.cancel();
      _bleExpiryTimer = null;

      final deviceChanged = _activeMac != mac || _activeDevicePath != info.path;
      _activeDevicePath = info.path;
      _activeMac = mac;

      final fallbackBattery = info.batteryPercentage;
      final nextLeft = _state.leftBattery;
      final nextRight = _state.rightBattery;
      final nextHeadset = _state.headsetBattery ??
          ((descriptor?.formFactor == AirpodsFormFactor.headset &&
                  fallbackBattery != null)
              ? AirpodsBatteryEntry(
                  component: AirpodsBatteryComponent.headset,
                  level: fallbackBattery,
                  status: AirpodsBatteryStatus.discharging,
                )
              : null);

      _updateState(
        _state.copyWith(
          devicePath: info.path,
          address: mac,
          displayName: info.displayName,
          isPaired: info.paired || info.bonded,
          isBluetoothConnected: true,
          modelDescriptor: descriptor,
          productId: pid,
          leftBattery: nextLeft,
          rightBattery: nextRight,
          headsetBattery: nextHeadset,
          proximityKeys: _knownKeysByMac[mac] ?? _state.proximityKeys,
        ),
      );

      if (deviceChanged ||
          (_l2capClient == null &&
              _connectingMac != mac &&
              _retryTimer == null &&
              !_state.isAapConnected)) {
        _retryTimer?.cancel();
        _retryTimer = null;
        _connectAttempt = 0;
        unawaited(_connectAap(mac));
      }
      return;
    }

    if (_activeMac != null ||
        _state.isBluetoothConnected ||
        _state.isAapConnected) {
      _retryTimer?.cancel();
      _retryTimer = null;
      unawaited(_disconnectAap());
    }

    _evaluateBleAdvertisements();
  }

  void _evaluateBleAdvertisements() {
    AirpodsBleAdvertisement? matchedAd;
    BluetoothDeviceInfo? matchedPairedDevice;

    for (final device in _bluetooth.devices) {
      final info = device.info;
      if (info == null) continue;
      final appleData = info.manufacturerData[AirpodsProtocol.appleVendorId];
      if (appleData == null || appleData.length < 11 || appleData[0] != 0x07) {
        continue;
      }
      final rpa = info.address.toUpperCase();
      String? pairedMac = _rpaToMac[rpa];
      if (pairedMac == null && !_rejectedRpas.contains(rpa)) {
        for (final entry in _knownKeysByMac.entries) {
          final irk = entry.value.irk;
          if (irk != null && AirpodsCrypto.verifyRpa(rpa, irk)) {
            pairedMac = entry.key;
            _rpaToMac[rpa] = pairedMac;
            break;
          }
        }
        if (pairedMac == null) {
          _rejectedRpas.add(rpa);
        }
      }

      if (pairedMac == null && _knownKeysByMac.isNotEmpty) {
        continue;
      }

      final keys = pairedMac != null ? _knownKeysByMac[pairedMac] : null;
      final parsed = AirpodsProtocol.parseBleContinuity(
        address: pairedMac ?? rpa,
        data: appleData,
        rssi: info.rssi,
        encKey: keys?.encKey,
      );
      if (parsed == null) continue;
      if (parsed.isPairingMode && _knownKeysByMac.isNotEmpty) {
        continue;
      }
      if (pairedMac != null) {
        for (final candidate in _bluetooth.devices) {
          if (candidate.info?.address.toUpperCase() == pairedMac) {
            matchedPairedDevice = candidate.info;
            break;
          }
        }
      } else {
        matchedPairedDevice = _findPairedAirpodsDevice()?.info;
        if (matchedPairedDevice == null) {
          continue;
        }
      }
      matchedAd = parsed;
      break;
    }

    if (matchedAd == null) {
      if (_state.isBluetoothConnected || _state.isAapConnected) return;
      if (_state.isBleVisible && _bleExpiryTimer == null) {
        _scheduleBleExpiry();
      }
      return;
    }

    _scheduleBleExpiry();

    final descriptor = _knownModelsByMac[matchedAd.address] ??
        AirpodsModels.byBleModelId(matchedAd.modelId) ??
        AirpodsModels.byProductId(
          AirpodsModels.parseAppleProductId(matchedPairedDevice?.modalias),
        );

    final isHeadset = descriptor?.formFactor == AirpodsFormFactor.headset;
    AirpodsBatteryEntry? entryFor(
        int? level, bool charging, AirpodsBatteryComponent c) {
      if (level == null) return null;
      return AirpodsBatteryEntry(
        component: c,
        level: level,
        status: charging
            ? AirpodsBatteryStatus.charging
            : AirpodsBatteryStatus.discharging,
      );
    }

    final headsetLevel = matchedAd.leftBattery ??
        matchedAd.rightBattery ??
        matchedAd.caseBattery;
    final headsetCharging = matchedAd.leftCharging ||
        matchedAd.rightCharging ||
        matchedAd.caseCharging;

    _updateState(
      _state.copyWith(
        devicePath: matchedPairedDevice?.path ?? _state.devicePath,
        address: matchedAd.address,
        displayName:
            matchedPairedDevice?.displayName ?? descriptor?.label ?? 'AirPods',
        isPaired: matchedPairedDevice?.paired ?? _state.isPaired,
        isBluetoothConnected: false,
        isAapConnected: false,
        isBleVisible: true,
        modelDescriptor: descriptor,
        bleAdvertisement: matchedAd,
        leftBattery: isHeadset
            ? null
            : entryFor(
                matchedAd.leftBattery,
                matchedAd.leftCharging,
                AirpodsBatteryComponent.left,
              ),
        clearLeftBattery: isHeadset || matchedAd.leftBattery == null,
        rightBattery: isHeadset
            ? null
            : entryFor(
                matchedAd.rightBattery,
                matchedAd.rightCharging,
                AirpodsBatteryComponent.right,
              ),
        clearRightBattery: isHeadset || matchedAd.rightBattery == null,
        caseBattery: isHeadset
            ? null
            : entryFor(
                matchedAd.caseBattery,
                matchedAd.caseCharging,
                AirpodsBatteryComponent.caseUnit,
              ),
        clearCaseBattery: isHeadset || matchedAd.caseBattery == null,
        headsetBattery: isHeadset
            ? entryFor(
                headsetLevel,
                headsetCharging,
                AirpodsBatteryComponent.headset,
              )
            : null,
        clearHeadsetBattery: !isHeadset || headsetLevel == null,
        leftEarStatus: matchedAd.leftInEar
            ? AirpodsEarStatus.inEar
            : (matchedAd.bothPodsInCase
                ? AirpodsEarStatus.inCase
                : AirpodsEarStatus.outOfEar),
        rightEarStatus: matchedAd.rightInEar
            ? AirpodsEarStatus.inEar
            : (matchedAd.bothPodsInCase
                ? AirpodsEarStatus.inCase
                : AirpodsEarStatus.outOfEar),
      ),
    );
  }

  void _scheduleBleExpiry() {
    _bleExpiryTimer?.cancel();
    _bleExpiryTimer = Timer(bleStaleTimeout, () {
      _bleExpiryTimer = null;
      if (_disposed || _state.isBluetoothConnected || _state.isAapConnected) {
        return;
      }
      _updateState(const AirpodsSnapshot());
    });
  }

  Future<void> _connectAap(String mac) async {
    if (_disposed) return;
    final generation = ++_connectGeneration;
    _connectingMac = mac;
    _retryTimer?.cancel();
    _retryTimer = null;
    await _closeL2capClient();
    if (_disposed || _activeMac != mac || generation != _connectGeneration) {
      if (_connectingMac == mac && generation == _connectGeneration) {
        _connectingMac = null;
      }
      return;
    }

    _handshakeAcked = false;
    _featuresAcked = false;
    final client = L2capClient(
      address: mac,
      psm: AirpodsProtocol.l2capPsm,
    );
    _l2capClient = client;
    var connected = false;
    String? pendingConnectError;
    _l2capPacketSub = client.onPacket.listen(_onAapPacket);
    _l2capErrorSub = client.onError.listen((err) {
      if (!connected) {
        pendingConnectError = err;
        return;
      }
      if (!_errorController.isClosed) _errorController.add(err);
    });
    _l2capClosedSub = client.onClosed.listen((_) {
      if (_disposed) return;
      _featureFallbackTimer?.cancel();
      _featureFallbackTimer = null;
      if (!connected) return;
      if (_l2capClient == client) {
        _l2capClient = null;
        if (_state.isAapConnected) {
          _updateState(_state.copyWith(isAapConnected: false));
        }
        if (_activeMac == mac && _state.isBluetoothConnected) {
          _scheduleRetry(mac);
        }
      }
    });

    final ok = await client.connect();
    if (!ok ||
        _disposed ||
        _activeMac != mac ||
        generation != _connectGeneration ||
        _l2capClient != client) {
      if (_l2capClient == client) {
        await _closeL2capClient();
      } else {
        await client.dispose();
      }
      if (_connectingMac == mac && generation == _connectGeneration) {
        _connectingMac = null;
      }
      if (!_disposed &&
          _activeMac == mac &&
          generation == _connectGeneration &&
          _state.isBluetoothConnected) {
        if (_connectAttempt + 1 >= errorReportAttempts &&
            pendingConnectError != null &&
            !_errorController.isClosed) {
          _errorController.add(pendingConnectError!);
        }
        _scheduleRetry(mac);
      }
      return;
    }

    connected = true;
    _connectingMac = null;
    _connectAttempt = 0;
    _updateState(_state.copyWith(isAapConnected: true));
    client.sendPacket(AirpodsProtocol.handshakePacket());
  }

  Duration _retryDelayForAttempt(int attempt) {
    final shift = (attempt - 1).clamp(0, 6);
    final scaledMs = l2capConnectRetryDelay.inMilliseconds * (1 << shift);
    final cappedMs = scaledMs > maxL2capRetryDelay.inMilliseconds
        ? maxL2capRetryDelay.inMilliseconds
        : scaledMs;
    return Duration(milliseconds: cappedMs);
  }

  void _scheduleRetry(String mac) {
    if (_disposed || _activeMac != mac || !_state.isBluetoothConnected) return;
    _connectAttempt++;
    _retryTimer?.cancel();
    _retryTimer = Timer(_retryDelayForAttempt(_connectAttempt), () {
      _retryTimer = null;
      if (_disposed ||
          _activeMac != mac ||
          !_state.isBluetoothConnected ||
          _connectingMac == mac ||
          _l2capClient != null) {
        return;
      }
      unawaited(_connectAap(mac));
    });
  }

  Future<void> _closeL2capClient() async {
    final pendingClose = _closeFuture;
    if (pendingClose != null) {
      await pendingClose;
    }
    final client = _l2capClient;
    if (client == null &&
        _l2capPacketSub == null &&
        _l2capErrorSub == null &&
        _l2capClosedSub == null &&
        _featureFallbackTimer == null) {
      return;
    }
    Future<void> runClose() async {
      _featureFallbackTimer?.cancel();
      _featureFallbackTimer = null;
      await _l2capPacketSub?.cancel();
      _l2capPacketSub = null;
      await _l2capErrorSub?.cancel();
      _l2capErrorSub = null;
      await _l2capClosedSub?.cancel();
      _l2capClosedSub = null;
      _l2capClient = null;
      if (client != null) {
        await client.dispose();
      }
    }

    final closeFuture = runClose();
    _closeFuture = closeFuture;
    try {
      await closeFuture;
    } finally {
      if (_closeFuture == closeFuture) {
        _closeFuture = null;
      }
    }
  }

  Future<void> _disconnectAap() async {
    _connectGeneration++;
    _connectingMac = null;
    _retryTimer?.cancel();
    _retryTimer = null;
    _activeDevicePath = null;
    _activeMac = null;
    _handshakeAcked = false;
    _featuresAcked = false;
    await _closeL2capClient();
    _updateState(const AirpodsSnapshot());
  }

  void _onAapPacket(Uint8List raw) {
    if (_disposed) return;
    final packet = AirpodsProtocol.parsePacket(raw);
    if (packet == null) return;

    switch (packet) {
      case AapHandshakeAckPacket():
        if (!_handshakeAcked) {
          _handshakeAcked = true;
          _sendAap(AirpodsProtocol.setFeatureFlagsPacket());
          _featureFallbackTimer?.cancel();
          _featureFallbackTimer = Timer(const Duration(milliseconds: 500), () {
            if (!_disposed && !_featuresAcked) {
              _requestInitialData();
            }
          });
        }
      case AapFeaturesAckPacket(:final payload):
        _updateState(_state.copyWith(rawFeaturesAck: payload));
        if (!_featuresAcked) {
          _featuresAcked = true;
          _featureFallbackTimer?.cancel();
          _featureFallbackTimer = null;
          _requestInitialData();
        }
      case AapBatteryPacket(:final entries, :final podOrder):
        _applyBatteryPacket(entries, podOrder);
      case AapEarDetectionPacket(:final primaryStatus, :final secondaryStatus):
        _applyEarDetection(primaryStatus, secondaryStatus);
      case AapControlCommandPacket(:final identifier, :final value):
        _applyControlCommand(identifier, value);
      case AapDeviceInfoPacket(:final info):
        final descriptor = AirpodsModels.byModelNumber(info.modelNumber) ??
            _state.modelDescriptor;
        final mac = _activeMac;
        if (mac != null && descriptor != null) {
          _knownModelsByMac[mac] = descriptor;
        }
        _updateState(
          _state.copyWith(
            deviceInfo: info,
            displayName: info.name.isNotEmpty ? info.name : _state.displayName,
            modelDescriptor: descriptor,
          ),
        );
      case AapConversationAwarenessPacket(:final level):
        _updateState(_state.copyWith(conversationAwarenessLevel: level));
        if (!_conversationAwarenessController.isClosed) {
          _conversationAwarenessController.add(level);
        }
      case AapStemPressPacket(:final event):
        if (!_stemController.isClosed) {
          _stemController.add(event);
        }
      case AapProximityKeysPacket(:final keys):
        final mac = _activeMac;
        final merged = AirpodsProximityKeys(
          irk: keys.irk ?? _state.proximityKeys?.irk,
          encKey: keys.encKey ?? _state.proximityKeys?.encKey,
        );
        if (mac != null) {
          _knownKeysByMac[mac] = merged;
          _rejectedRpas.clear();
        }
        _updateState(_state.copyWith(proximityKeys: merged));
      case AapConnectedDevicesPacket(:final peers):
        _updateState(_state.copyWith(connectedPeers: peers));
      case AapAudioSourcePacket(:final source):
        _updateState(_state.copyWith(audioSource: source));
      case AapHeadTrackingPacket(:final sample):
        _updateState(_state.copyWith(headTrackingSample: sample));
        if (!_headTrackingController.isClosed) {
          _headTrackingController.add(sample);
        }
      case AapCustomEqPacket(:final eq):
        _updateState(_state.copyWith(customEq: eq));
      case AapUnknownPacket():
        break;
    }
  }

  void _requestInitialData() {
    _sendAap(AirpodsProtocol.requestNotificationsPacket());
    _sendAap(AirpodsProtocol.unlockEqPacket());
    _sendAap(AirpodsProtocol.requestProximityKeysPacket());
    _sendAap(AirpodsProtocol.requestConnectedDevicesPacket());
  }

  void _applyBatteryPacket(
    List<AirpodsBatteryEntry> entries,
    List<AirpodsBatteryComponent> podOrder,
  ) {
    var left = _state.leftBattery;
    var right = _state.rightBattery;
    var caseUnit = _state.caseBattery;
    var headset = _state.headsetBattery;

    for (final entry in entries) {
      switch (entry.component) {
        case AirpodsBatteryComponent.left:
          if (entry.isAvailable) left = entry;
        case AirpodsBatteryComponent.right:
          if (entry.isAvailable) right = entry;
        case AirpodsBatteryComponent.caseUnit:
          if (entry.isAvailable) caseUnit = entry;
        case AirpodsBatteryComponent.headset:
          if (entry.isAvailable) headset = entry;
      }
    }

    AirpodsBudSide? primarySide = _state.primarySide;
    if (podOrder.isNotEmpty) {
      if (podOrder.first == AirpodsBatteryComponent.left) {
        primarySide = AirpodsBudSide.left;
      } else if (podOrder.first == AirpodsBatteryComponent.right) {
        primarySide = AirpodsBudSide.right;
      }
    }

    _updateState(
      _state.copyWith(
        leftBattery: left,
        rightBattery: right,
        caseBattery: caseUnit,
        headsetBattery: headset,
        primarySide: primarySide,
      ),
    );
  }

  void _applyEarDetection(
    AirpodsEarStatus primaryStatus,
    AirpodsEarStatus secondaryStatus,
  ) {
    final primaryLeft = _state.primarySide != AirpodsBudSide.right;
    _updateState(
      _state.copyWith(
        leftEarStatus: primaryLeft ? primaryStatus : secondaryStatus,
        rightEarStatus: primaryLeft ? secondaryStatus : primaryStatus,
      ),
    );
  }

  void _applyControlCommand(int identifier, Uint8List value) {
    final reported = {..._state.reportedControlIdentifiers, identifier};
    final rawMap = {..._state.rawControlValues, identifier: value};
    final first = value.isNotEmpty ? value[0] : 0;
    bool? boolVal() => value.isEmpty
        ? null
        : (first == 0x01 ? true : (first == 0x02 ? false : null));

    var next = _state.copyWith(
      reportedControlIdentifiers: reported,
      rawControlValues: rawMap,
    );

    switch (identifier) {
      case AapControlId.listeningMode:
        next = next.copyWith(
          listeningMode: AirpodsListeningMode.fromWire(first),
        );
      case AapControlId.listeningModeConfigs:
        next = next.copyWith(listeningModeConfigMask: first & 0x0F);
      case AapControlId.allowOffOption:
        next = next.copyWith(allowOffOption: boolVal());
      case AapControlId.conversationDetectConfig:
        next = next.copyWith(conversationAwarenessEnabled: boolVal());
      case AapControlId.adaptiveVolumeConfig:
        next = next.copyWith(adaptiveVolumeEnabled: boolVal());
      case AapControlId.autoAncStrength:
        next = next.copyWith(autoAncStrength: first.clamp(0, 100));
      case AapControlId.oneBudAncMode:
        next = next.copyWith(oneBudAncEnabled: boolVal());
      case AapControlId.earDetectionConfig:
        next = next.copyWith(earDetectionEnabled: boolVal());
      case AapControlId.micMode:
        next = next.copyWith(micMode: AirpodsMicMode.fromWire(first));
      case AapControlId.volumeSwipeMode:
        next = next.copyWith(volumeSwipeEnabled: boolVal());
      case AapControlId.volumeSwipeInterval:
        next = next.copyWith(
          volumeSwipeInterval: AirpodsVolumeSwipeInterval.fromWire(first),
        );
      case AapControlId.clickHoldMode:
        final rightAction = AirpodsClickHoldAction.fromWire(first);
        final leftAction = value.length > 1
            ? AirpodsClickHoldAction.fromWire(value[1])
            : rightAction;
        next = next.copyWith(
          clickHoldRight: rightAction,
          clickHoldLeft: leftAction,
        );
      case AapControlId.clickHoldInterval:
        next = next.copyWith(
          clickHoldInterval: AirpodsIntervalSetting.fromWire(first),
        );
      case AapControlId.doubleClickInterval:
        next = next.copyWith(
          doubleClickInterval: AirpodsIntervalSetting.fromWire(first),
        );
      case AapControlId.inCaseToneConfig:
        next = next.copyWith(inCaseToneEnabled: boolVal());
      case AapControlId.chimeVolume:
        next = next.copyWith(chimeVolume: first.clamp(0, 100));
      case AapControlId.sleepDetectionConfig:
        next = next.copyWith(sleepDetectionEnabled: boolVal());
      case AapControlId.automaticConnectionConfig:
        next = next.copyWith(automaticConnectionEnabled: boolVal());
      case AapControlId.ownsConnection:
        next = next.copyWith(ownsConnection: first != 0);
      case AapControlId.crownRotationDirection:
        next = next.copyWith(
          crownDirection: AirpodsCrownDirection.fromWire(first),
        );
      case AapControlId.dynamicEndOfCharge:
        next = next.copyWith(dynamicEndOfChargeEnabled: boolVal());
      case AapControlId.hrmState:
        next = next.copyWith(hrmEnabled: boolVal());
      case AapControlId.hearingAssistConfig:
        next = next.copyWith(hearingAssistEnabled: boolVal());
      case AapControlId.hearingAid:
        final enrolled = value.isNotEmpty && value[0] == 0x01;
        final active = value.length >= 2 ? value[1] == 0x01 : boolVal();
        next = next.copyWith(
          hearingAidEnrolled: enrolled,
          hearingAidEnabled: active,
        );
      case AapControlId.ppeToggleConfig:
        next = next.copyWith(ppeEnabled: boolVal());
      case AapControlId.callManagementConfig:
        if (value.length >= 2) {
          next = next.copyWith(callMuteOnSinglePress: value[1] == 0x02);
        }
      case AapControlId.autoAnswerMode:
        next = next.copyWith(autoAnswerEnabled: boolVal());
      case AapControlId.softwareMuteConfig:
        next = next.copyWith(softwareMuteEnabled: boolVal());
    }

    _updateState(next);
  }

  void _updateState(AirpodsSnapshot candidate) {
    final capabilities = _resolveCapabilities(candidate);
    final modes = _resolveListeningModes(candidate, capabilities);
    final next = candidate.copyWith(
      capabilities: Set.unmodifiable(capabilities),
      availableListeningModes: List.unmodifiable(modes),
    );
    _state = next;
    if (!_stateController.isClosed) {
      _stateController.add(next);
    }
  }

  Set<AirpodsCapability> _resolveCapabilities(AirpodsSnapshot snapshot) {
    final caps = <AirpodsCapability>{};
    final model = snapshot.modelDescriptor;
    if (model != null) {
      caps.addAll(model.capabilities);
    }
    final reported = snapshot.reportedControlIdentifiers;
    if (reported.contains(AapControlId.listeningMode) ||
        reported.contains(AapControlId.listeningModeConfigs)) {
      caps.add(AirpodsCapability.listeningMode);
    }
    if (reported.contains(AapControlId.allowOffOption)) {
      caps.add(AirpodsCapability.allowOffOption);
    }
    if (reported.contains(AapControlId.conversationDetectConfig)) {
      caps.add(AirpodsCapability.conversationAwareness);
    }
    if (reported.contains(AapControlId.adaptiveVolumeConfig)) {
      caps.add(AirpodsCapability.adaptiveVolume);
    }
    if (reported.contains(AapControlId.autoAncStrength)) {
      caps.add(AirpodsCapability.adaptiveAudio);
    }
    if (reported.contains(AapControlId.oneBudAncMode)) {
      caps.add(AirpodsCapability.oneBudAnc);
    }
    if (reported.contains(AapControlId.earDetectionConfig)) {
      caps.add(AirpodsCapability.earDetection);
    }
    if (reported.contains(AapControlId.micMode)) {
      caps.add(AirpodsCapability.micMode);
    }
    if (reported.contains(AapControlId.volumeSwipeMode) ||
        reported.contains(AapControlId.volumeSwipeInterval)) {
      caps.add(AirpodsCapability.volumeSwipe);
    }
    if (reported.contains(AapControlId.clickHoldMode) ||
        reported.contains(AapControlId.clickHoldInterval) ||
        reported.contains(AapControlId.stemConfig)) {
      caps.add(AirpodsCapability.stemConfig);
    }
    if (reported.contains(AapControlId.chimeVolume)) {
      caps.add(AirpodsCapability.chimeVolume);
    }
    if (reported.contains(AapControlId.inCaseToneConfig)) {
      caps.add(AirpodsCapability.inCaseTone);
    }
    if (reported.contains(AapControlId.sleepDetectionConfig)) {
      caps.add(AirpodsCapability.sleepDetection);
    }
    if (reported.contains(AapControlId.crownRotationDirection)) {
      caps.add(AirpodsCapability.crownRotation);
    }
    if (reported.contains(AapControlId.dynamicEndOfCharge)) {
      caps.add(AirpodsCapability.dynamicEndOfCharge);
    }
    if (reported.contains(AapControlId.hrmState)) {
      caps.add(AirpodsCapability.hrm);
    }
    if (reported.contains(AapControlId.hearingAssistConfig)) {
      caps.add(AirpodsCapability.hearingAssist);
    }
    if (reported.contains(AapControlId.hearingAid)) {
      caps.add(AirpodsCapability.hearingAid);
    }
    if (reported.contains(AapControlId.ppeToggleConfig) ||
        reported.contains(AapControlId.ppeCapLevelConfig)) {
      caps.add(AirpodsCapability.ppe);
    }
    if (reported.contains(AapControlId.automaticConnectionConfig)) {
      caps.add(AirpodsCapability.automaticConnection);
    }
    if (reported.contains(AapControlId.callManagementConfig)) {
      caps.add(AirpodsCapability.callManagement);
    }
    if (reported.contains(AapControlId.autoAnswerMode)) {
      caps.add(AirpodsCapability.autoAnswer);
    }
    if (reported.contains(AapControlId.softwareMuteConfig)) {
      caps.add(AirpodsCapability.softwareMute);
    }
    if (snapshot.customEq != null) {
      caps.add(AirpodsCapability.customEq);
    }
    return caps;
  }

  List<AirpodsListeningMode> _resolveListeningModes(
    AirpodsSnapshot snapshot,
    Set<AirpodsCapability> capabilities,
  ) {
    if (!capabilities.contains(AirpodsCapability.listeningMode)) {
      return const [];
    }
    final mask = snapshot.listeningModeConfigMask;
    final allowOff = snapshot.allowOffOption ??
        (mask != null ? (mask & 0x01) != 0 : true) ||
            snapshot.listeningMode == AirpodsListeningMode.off;
    final supportsAdaptive =
        capabilities.contains(AirpodsCapability.adaptiveAudio) ||
            capabilities.contains(AirpodsCapability.adaptiveVolume) ||
            snapshot.listeningMode == AirpodsListeningMode.adaptive ||
            ((mask ?? 0) & 0x08) != 0;

    return [
      if (allowOff) AirpodsListeningMode.off,
      AirpodsListeningMode.transparency,
      if (supportsAdaptive) AirpodsListeningMode.adaptive,
      AirpodsListeningMode.noiseCancellation,
    ];
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _connectGeneration++;
    _connectingMac = null;
    _retryTimer?.cancel();
    _retryTimer = null;
    _bleExpiryTimer?.cancel();
    _bleExpiryTimer = null;
    _featureFallbackTimer?.cancel();
    _featureFallbackTimer = null;
    await _devicesSub?.cancel();
    _devicesSub = null;
    await _deviceAddedSub?.cancel();
    _deviceAddedSub = null;
    await _deviceRemovedSub?.cancel();
    _deviceRemovedSub = null;
    for (final sub in _deviceInfoSubs.values) {
      await sub.cancel();
    }
    _deviceInfoSubs.clear();
    await _closeL2capClient();
    if (_ownsBluetooth) {
      await _bluetooth.dispose();
    }
    await _stateController.close();
    await _stemController.close();
    await _headTrackingController.close();
    await _conversationAwarenessController.close();
    await _errorController.close();
  }
}
