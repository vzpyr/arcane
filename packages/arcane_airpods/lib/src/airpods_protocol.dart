import 'dart:convert';
import 'dart:typed_data';

import 'airpods_crypto.dart';
import 'airpods_models.dart';

class AapOpcodes {
  AapOpcodes._();

  static const int batteryInfo = 0x04;
  static const int earDetection = 0x06;
  static const int controlCommand = 0x09;
  static const int tipi3 = 0x0C;
  static const int audioSourceReq = 0x0D;
  static const int audioSource = 0x0E;
  static const int requestNotifications = 0x0F;
  static const int smartRouting = 0x10;
  static const int smartRoutingResp = 0x11;
  static const int sendConnectedMac = 0x14;
  static const int headTracking = 0x17;
  static const int stemPress = 0x19;
  static const int rename = 0x1A;
  static const int timestamp = 0x1B;
  static const int deviceInfo = 0x1D;
  static const int renameLegacy = 0x1E;
  static const int sslUnlock = 0x29;
  static const int featuresAck = 0x2B;
  static const int connectedDevicesReq = 0x2D;
  static const int connectedDevices = 0x2E;
  static const int proximityKeysReq = 0x30;
  static const int proximityKeysRsp = 0x31;
  static const int conversationAwareness = 0x4B;
  static const int setFeatureFlags = 0x4D;
  static const int headphoneAccommodation = 0x53;
  static const int customEq = 0x63;
}

class AapControlId {
  AapControlId._();

  static const int micMode = 0x01;
  static const int buttonSendMode = 0x05;
  static const int ownsConnection = 0x06;
  static const int earDetectionConfig = 0x0A;
  static const int listeningMode = 0x0D;
  static const int voiceTrigger = 0x12;
  static const int singleClickMode = 0x14;
  static const int doubleClickMode = 0x15;
  static const int clickHoldMode = 0x16;
  static const int doubleClickInterval = 0x17;
  static const int clickHoldInterval = 0x18;
  static const int listeningModeConfigs = 0x1A;
  static const int oneBudAncMode = 0x1B;
  static const int crownRotationDirection = 0x1C;
  static const int autoAnswerMode = 0x1E;
  static const int chimeVolume = 0x1F;
  static const int automaticConnectionConfig = 0x20;
  static const int volumeSwipeInterval = 0x23;
  static const int callManagementConfig = 0x24;
  static const int volumeSwipeMode = 0x25;
  static const int adaptiveVolumeConfig = 0x26;
  static const int softwareMuteConfig = 0x27;
  static const int conversationDetectConfig = 0x28;
  static const int ssl = 0x29;
  static const int hearingAid = 0x2C;
  static const int autoAncStrength = 0x2E;
  static const int hpsGainSwipe = 0x2F;
  static const int hrmState = 0x30;
  static const int inCaseToneConfig = 0x31;
  static const int siriMultitoneConfig = 0x32;
  static const int hearingAssistConfig = 0x33;
  static const int allowOffOption = 0x34;
  static const int sleepDetectionConfig = 0x35;
  static const int allowAutoConnect = 0x36;
  static const int ppeToggleConfig = 0x37;
  static const int ppeCapLevelConfig = 0x38;
  static const int stemConfig = 0x39;
  static const int temporaryPairingConfig = 0x3A;
  static const int dynamicEndOfCharge = 0x3B;
}

sealed class AapIncomingPacket {
  const AapIncomingPacket(this.raw);

  final Uint8List raw;
}

class AapHandshakeAckPacket extends AapIncomingPacket {
  const AapHandshakeAckPacket(super.raw);
}

class AapFeaturesAckPacket extends AapIncomingPacket {
  const AapFeaturesAckPacket(super.raw, this.payload);

  final Uint8List payload;
}

class AapBatteryPacket extends AapIncomingPacket {
  const AapBatteryPacket(super.raw, this.entries, this.podOrder);

  final List<AirpodsBatteryEntry> entries;
  final List<AirpodsBatteryComponent> podOrder;
}

class AapEarDetectionPacket extends AapIncomingPacket {
  const AapEarDetectionPacket(
    super.raw,
    this.primaryStatus,
    this.secondaryStatus,
  );

  final AirpodsEarStatus primaryStatus;
  final AirpodsEarStatus secondaryStatus;
}

class AapControlCommandPacket extends AapIncomingPacket {
  const AapControlCommandPacket(super.raw, this.identifier, this.value);

  final int identifier;
  final Uint8List value;
}

class AapDeviceInfoPacket extends AapIncomingPacket {
  const AapDeviceInfoPacket(super.raw, this.info);

  final AirpodsDeviceInfo info;
}

class AapConversationAwarenessPacket extends AapIncomingPacket {
  const AapConversationAwarenessPacket(super.raw, this.level);

  final int level;
}

class AapStemPressPacket extends AapIncomingPacket {
  const AapStemPressPacket(super.raw, this.event);

  final AirpodsStemPressEvent event;
}

class AapProximityKeysPacket extends AapIncomingPacket {
  const AapProximityKeysPacket(super.raw, this.keys);

  final AirpodsProximityKeys keys;
}

class AapConnectedDevicesPacket extends AapIncomingPacket {
  const AapConnectedDevicesPacket(super.raw, this.peers);

  final List<AirpodsConnectedPeer> peers;
}

class AapAudioSourcePacket extends AapIncomingPacket {
  const AapAudioSourcePacket(super.raw, this.source);

  final AirpodsAudioSource source;
}

class AapHeadTrackingPacket extends AapIncomingPacket {
  const AapHeadTrackingPacket(super.raw, this.sample);

  final AirpodsHeadTrackingSample sample;
}

class AapCustomEqPacket extends AapIncomingPacket {
  const AapCustomEqPacket(super.raw, this.eq);

  final AirpodsCustomEq eq;
}

class AapUnknownPacket extends AapIncomingPacket {
  const AapUnknownPacket(super.raw, this.opcode);

  final int opcode;
}

class AirpodsProtocol {
  AirpodsProtocol._();

  static const int l2capPsm = 0x1001;
  static const int appleVendorId = 0x004C;
  static const String aapServiceUuid = '74ec2172-0bad-4d01-8f77-997b2be0722a';

  static final Uint8List headerBytes = Uint8List.fromList([
    0x04,
    0x00,
    0x04,
    0x00,
  ]);

  static final Uint8List handshakeAckPrefix = Uint8List.fromList([
    0x01,
    0x00,
    0x04,
    0x00,
  ]);

  static Uint8List handshakePacket() => Uint8List.fromList([
        0x00,
        0x00,
        0x04,
        0x00,
        0x01,
        0x00,
        0x02,
        0x00,
        0x00,
        0x00,
        0x00,
        0x00,
        0x00,
        0x00,
        0x00,
        0x00,
      ]);

  static Uint8List _wrapData(List<int> body) =>
      Uint8List.fromList([...headerBytes, ...body]);

  static Uint8List setFeatureFlagsPacket({int flags = 0xFF}) => _wrapData([
        AapOpcodes.setFeatureFlags,
        0x00,
        flags & 0xFF,
        0x00,
        0x00,
        0x00,
        0x00,
        0x00,
        0x00,
        0x00,
      ]);

  static Uint8List requestNotificationsPacket() => _wrapData([
        AapOpcodes.requestNotifications,
        0x00,
        0xFF,
        0xFF,
        0xFF,
        0xFF,
      ]);

  static Uint8List unlockEqPacket() => _wrapData([
        AapOpcodes.sslUnlock,
        0x00,
        0xFF,
        0xFF,
        0xFF,
        0xFF,
        0xFF,
        0xFF,
        0xFF,
        0xFF,
      ]);

  static Uint8List requestProximityKeysPacket({
    bool irk = true,
    bool encKey = true,
  }) {
    var mask = 0;
    if (irk) mask |= 0x01;
    if (encKey) mask |= 0x04;
    return _wrapData([AapOpcodes.proximityKeysReq, 0x00, mask, 0x00]);
  }

  static Uint8List requestConnectedDevicesPacket() =>
      _wrapData([AapOpcodes.connectedDevicesReq, 0x00]);

  static Uint8List controlCommandPacket(
    int identifier,
    List<int> values,
  ) {
    final payload = Uint8List(7);
    payload[0] = AapOpcodes.controlCommand;
    payload[1] = 0x00;
    payload[2] = identifier & 0xFF;
    final count = values.length > 4 ? 4 : values.length;
    for (var i = 0; i < count; i++) {
      payload[3 + i] = values[i] & 0xFF;
    }
    return _wrapData(payload);
  }

  static Uint8List setBoolControlPacket(int identifier, bool enabled) =>
      controlCommandPacket(identifier, [enabled ? 0x01 : 0x02]);

  static Uint8List setListeningModePacket(AirpodsListeningMode mode) =>
      controlCommandPacket(AapControlId.listeningMode, [mode.wireValue]);

  static Uint8List renamePacket(String newName) {
    final encoded = utf8.encode(newName.trim());
    final truncated = encoded.length > 32 ? encoded.sublist(0, 32) : encoded;
    return _wrapData([
      AapOpcodes.rename,
      0x00,
      0x01,
      truncated.length & 0xFF,
      0x00,
      ...truncated,
    ]);
  }

  static Uint8List customEqPacket(AirpodsCustomEq eq) => _wrapData([
        AapOpcodes.customEq,
        0x00,
        0x05,
        0x00,
        0x01,
        eq.enabled ? 0x02 : 0x01,
        eq.low.clamp(0, 100),
        eq.mid.clamp(0, 100),
        eq.high.clamp(0, 100),
      ]);

  static Uint8List startHeadTrackingPacket() => _wrapData([
        AapOpcodes.headTracking,
        0x00,
        0x00,
        0x00,
        0x10,
        0x00,
        0x10,
        0x00,
        0x08,
        0xA1,
        0x02,
        0x42,
        0x0B,
        0x08,
        0x0E,
        0x10,
        0x02,
        0x1A,
        0x05,
        0x01,
        0x40,
        0x9C,
        0x00,
        0x00,
      ]);

  static Uint8List stopHeadTrackingPacket() => _wrapData([
        AapOpcodes.headTracking,
        0x00,
        0x00,
        0x00,
        0x10,
        0x00,
        0x11,
        0x00,
        0x08,
        0x7E,
        0x10,
        0x02,
        0x42,
        0x0B,
        0x08,
        0x4E,
        0x10,
        0x02,
        0x1A,
        0x05,
        0x01,
        0x00,
        0x00,
        0x00,
        0x00,
      ]);

  static bool _startsWith(Uint8List data, List<int> prefix) {
    if (data.length < prefix.length) return false;
    for (var i = 0; i < prefix.length; i++) {
      if (data[i] != prefix[i]) return false;
    }
    return true;
  }

  static AapIncomingPacket? parsePacket(Uint8List raw) {
    if (raw.length < 4) return null;
    if (_startsWith(raw, handshakeAckPrefix)) {
      return AapHandshakeAckPacket(raw);
    }
    if (!_startsWith(raw, headerBytes) || raw.length < 6) {
      return null;
    }
    final opcode = raw[4];
    switch (opcode) {
      case AapOpcodes.featuresAck:
        return AapFeaturesAckPacket(raw, Uint8List.sublistView(raw, 6));
      case AapOpcodes.batteryInfo:
        return _parseBattery(raw);
      case AapOpcodes.earDetection:
        return _parseEarDetection(raw);
      case AapOpcodes.controlCommand:
        return _parseControlCommand(raw);
      case AapOpcodes.deviceInfo:
        return _parseDeviceInfo(raw);
      case AapOpcodes.conversationAwareness:
        if (raw.length >= 10 && raw[6] == 0x02 && raw[8] == 0x01) {
          return AapConversationAwarenessPacket(raw, raw[9]);
        }
        return AapUnknownPacket(raw, opcode);
      case AapOpcodes.stemPress:
        return _parseStemPress(raw);
      case AapOpcodes.proximityKeysRsp:
        return _parseProximityKeys(raw);
      case AapOpcodes.connectedDevices:
        return _parseConnectedDevices(raw);
      case AapOpcodes.audioSource:
        return _parseAudioSource(raw);
      case AapOpcodes.headTracking:
        return _parseHeadTracking(raw);
      case AapOpcodes.customEq:
        return _parseCustomEq(raw);
      default:
        return AapUnknownPacket(raw, opcode);
    }
  }

  static AapIncomingPacket _parseBattery(Uint8List raw) {
    if (raw.length < 7) return AapUnknownPacket(raw, AapOpcodes.batteryInfo);
    final count = raw[6];
    if (count == 0 || count > 4 || raw.length < 7 + count * 5) {
      return AapUnknownPacket(raw, AapOpcodes.batteryInfo);
    }
    final entries = <AirpodsBatteryEntry>[];
    final podOrder = <AirpodsBatteryComponent>[];
    for (var i = 0; i < count; i++) {
      final base = 7 + i * 5;
      if (raw[base + 1] != 0x01 || raw[base + 4] != 0x01) {
        continue;
      }
      final component = AirpodsBatteryComponent.fromWire(raw[base]);
      if (component == null) continue;
      final level = raw[base + 2].clamp(0, 100);
      final status = AirpodsBatteryStatus.fromWire(raw[base + 3]);
      entries.add(
        AirpodsBatteryEntry(
          component: component,
          level: level,
          status: status,
        ),
      );
      if (component == AirpodsBatteryComponent.left ||
          component == AirpodsBatteryComponent.right ||
          component == AirpodsBatteryComponent.headset) {
        podOrder.add(component);
      }
    }
    return AapBatteryPacket(raw, entries, podOrder);
  }

  static AapIncomingPacket _parseEarDetection(Uint8List raw) {
    if (raw.length < 8) return AapUnknownPacket(raw, AapOpcodes.earDetection);
    return AapEarDetectionPacket(
      raw,
      AirpodsEarStatus.fromWire(raw[6]),
      AirpodsEarStatus.fromWire(raw[7]),
    );
  }

  static AapIncomingPacket _parseControlCommand(Uint8List raw) {
    var offset = 4;
    if (raw.length - offset < 7) {
      return AapUnknownPacket(raw, AapOpcodes.controlCommand);
    }
    final identifier = raw[offset + 2];
    final rawValue = raw.sublist(offset + 3, offset + 7);
    var end = rawValue.length;
    while (end > 1 && rawValue[end - 1] == 0x00) {
      end--;
    }
    return AapControlCommandPacket(
      raw,
      identifier,
      Uint8List.fromList(rawValue.sublist(0, end)),
    );
  }

  static AapIncomingPacket _parseDeviceInfo(Uint8List raw) {
    if (raw.length < 8) return AapUnknownPacket(raw, AapOpcodes.deviceInfo);
    final data = Uint8List.sublistView(raw, 6);
    var index = 0;
    while (index < data.length && data[index] != 0x00) {
      index++;
    }
    final strings = <String>[];
    while (index < data.length) {
      while (index < data.length && data[index] == 0x00) {
        index++;
      }
      if (index >= data.length) break;
      final start = index;
      while (index < data.length && data[index] != 0x00) {
        index++;
      }
      strings
          .add(utf8.decode(data.sublist(start, index), allowMalformed: true));
    }
    if (strings.isNotEmpty) {
      strings.removeAt(0);
    }
    String at(int i) => i < strings.length ? strings[i] : '';
    return AapDeviceInfoPacket(
      raw,
      AirpodsDeviceInfo(
        name: at(0),
        modelNumber: at(1),
        manufacturer: at(2),
        serialNumber: at(3),
        version1: at(4),
        version2: at(5),
        hardwareRevision: at(6),
        updaterIdentifier: at(7),
        leftSerialNumber: at(8),
        rightSerialNumber: at(9),
        version3: at(10),
      ),
    );
  }

  static AapIncomingPacket _parseStemPress(Uint8List raw) {
    if (raw.length < 8) return AapUnknownPacket(raw, AapOpcodes.stemPress);
    final kind = AirpodsStemPressKind.fromWire(raw[6]);
    final bud = AirpodsBudSide.fromWire(raw[7]);
    if (kind == null || bud == null) {
      return AapUnknownPacket(raw, AapOpcodes.stemPress);
    }
    return AapStemPressPacket(
      raw,
      AirpodsStemPressEvent(kind: kind, bud: bud),
    );
  }

  static AapIncomingPacket _parseProximityKeys(Uint8List raw) {
    if (raw.length < 11) {
      return AapUnknownPacket(raw, AapOpcodes.proximityKeysRsp);
    }
    final count = raw[6];
    var offset = 7;
    Uint8List? irk;
    Uint8List? encKey;
    for (var i = 0; i < count; i++) {
      if (offset + 4 > raw.length) break;
      final keyType = raw[offset];
      final length = raw[offset + 2];
      offset += 4;
      if (offset + length > raw.length) break;
      final value = Uint8List.fromList(raw.sublist(offset, offset + length));
      if (keyType == 0x01) {
        irk = value;
      } else if (keyType == 0x04) {
        encKey = value;
      }
      offset += length;
    }
    return AapProximityKeysPacket(
      raw,
      AirpodsProximityKeys(irk: irk, encKey: encKey),
    );
  }

  static AapIncomingPacket _parseConnectedDevices(Uint8List raw) {
    if (raw.length < 9) {
      return AapUnknownPacket(raw, AapOpcodes.connectedDevices);
    }
    final count = raw[8];
    var offset = 9;
    final peers = <AirpodsConnectedPeer>[];
    for (var i = 0; i < count; i++) {
      if (offset + 8 > raw.length) break;
      final mac = raw
          .sublist(offset, offset + 6)
          .map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase())
          .join(':');
      peers.add(
        AirpodsConnectedPeer(
          macAddress: mac,
          info1: raw[offset + 6],
          info2: raw[offset + 7],
        ),
      );
      offset += 8;
    }
    return AapConnectedDevicesPacket(raw, peers);
  }

  static AapIncomingPacket _parseAudioSource(Uint8List raw) {
    if (raw.length < 13) return AapUnknownPacket(raw, AapOpcodes.audioSource);
    final mac = raw
        .sublist(6, 12)
        .reversed
        .map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase())
        .join(':');
    return AapAudioSourcePacket(
      raw,
      AirpodsAudioSource(
        macAddress: mac,
        type: AirpodsAudioSourceType.fromWire(raw[12]),
      ),
    );
  }

  static AapIncomingPacket _parseHeadTracking(Uint8List raw) {
    if (raw.length < 55) {
      return AapUnknownPacket(raw, AapOpcodes.headTracking);
    }
    final data = ByteData.sublistView(raw);
    return AapHeadTrackingPacket(
      raw,
      AirpodsHeadTrackingSample(
        orientation1: data.getInt16(43, Endian.little),
        orientation2: data.getInt16(45, Endian.little),
        orientation3: data.getInt16(47, Endian.little),
        horizontalAcceleration: data.getInt16(51, Endian.little),
        verticalAcceleration: data.getInt16(53, Endian.little),
      ),
    );
  }

  static AapIncomingPacket _parseCustomEq(Uint8List raw) {
    if (raw.length < 13) {
      return AapUnknownPacket(raw, AapOpcodes.customEq);
    }
    return AapCustomEqPacket(
      raw,
      AirpodsCustomEq(
        enabled: raw[9] == 0x02,
        low: raw[10].clamp(0, 100),
        mid: raw[11].clamp(0, 100),
        high: raw[12].clamp(0, 100),
      ),
    );
  }

  static AirpodsBleAdvertisement? parseBleContinuity({
    required String address,
    required Uint8List data,
    int? rssi,
    Uint8List? encKey,
    DateTime? seenAt,
  }) {
    if (data.length < 11 || data[0] != 0x07) return null;
    final isPairingMode = data[2] == 0x00;
    final modelId = (data[3] << 8) | data[4];
    final status = data[5];
    final podsBatteryByte = data[6];
    final flagsAndCase = data[7];
    final lidCounter = data[8];
    final color = AirpodsColorKind.fromWire(data[9]);
    final connectionState = AirpodsBleConnectionState.fromWire(data[10]);

    final primaryLeft = (status & 0x20) != 0;
    final flipped = !primaryLeft;
    final thisPodInCase = (status & 0x40) != 0;
    final onePodInCase = (status & 0x10) != 0;
    final bothPodsInCase = (status & 0x04) != 0;
    final xorFactor = primaryLeft ^ thisPodInCase;
    final leftInEar = xorFactor ? (status & 0x02) != 0 : (status & 0x08) != 0;
    final rightInEar = xorFactor ? (status & 0x08) != 0 : (status & 0x02) != 0;

    final flags = (flagsAndCase >> 4) & 0x0F;
    var leftCharging = flipped ? (flags & 0x02) != 0 : (flags & 0x01) != 0;
    var rightCharging = flipped ? (flags & 0x01) != 0 : (flags & 0x02) != 0;
    var caseCharging = (flags & 0x04) != 0;

    int? decodeNibble(int n) => n == 0x0F ? null : (n.clamp(0, 10) * 10);

    var leftBattery = decodeNibble(
      flipped ? ((podsBatteryByte >> 4) & 0x0F) : (podsBatteryByte & 0x0F),
    );
    var rightBattery = decodeNibble(
      flipped ? (podsBatteryByte & 0x0F) : ((podsBatteryByte >> 4) & 0x0F),
    );
    var caseBattery = decodeNibble(flagsAndCase & 0x0F);

    var decryptedUsed = false;
    if (!isPairingMode &&
        encKey != null &&
        encKey.length == 16 &&
        data.length >= 27) {
      final tail = Uint8List.sublistView(data, data.length - 16);
      final decrypted = AirpodsCrypto.aes128DecryptBlock(encKey, tail);
      final leftRaw = decrypted[flipped ? 2 : 1];
      final rightRaw = decrypted[flipped ? 1 : 2];
      final caseRaw = decrypted[3];
      if (leftRaw != 0xFF) {
        leftBattery = (leftRaw & 0x7F).clamp(0, 100);
        leftCharging = (leftRaw & 0x80) != 0;
      } else {
        leftBattery = null;
        leftCharging = false;
      }
      if (rightRaw != 0xFF) {
        rightBattery = (rightRaw & 0x7F).clamp(0, 100);
        rightCharging = (rightRaw & 0x80) != 0;
      } else {
        rightBattery = null;
        rightCharging = false;
      }
      if (caseRaw != 0xFF) {
        caseBattery = (caseRaw & 0x7F).clamp(0, 100);
        caseCharging = (caseRaw & 0x80) != 0;
      } else {
        caseBattery = null;
        caseCharging = false;
      }
      decryptedUsed = true;
    }

    return AirpodsBleAdvertisement(
      address: address,
      modelId: modelId,
      isPairingMode: isPairingMode,
      primaryLeft: primaryLeft,
      leftBattery: leftBattery,
      rightBattery: rightBattery,
      caseBattery: caseBattery,
      leftCharging: leftCharging,
      rightCharging: rightCharging,
      caseCharging: caseCharging,
      leftInEar: leftInEar,
      rightInEar: rightInEar,
      thisPodInCase: thisPodInCase,
      onePodInCase: onePodInCase,
      bothPodsInCase: bothPodsInCase,
      lidCounter: lidCounter,
      color: color,
      connectionState: connectionState,
      decryptedBatteryUsed: decryptedUsed,
      seenAt: seenAt ?? DateTime.now(),
      rssi: rssi,
    );
  }
}
