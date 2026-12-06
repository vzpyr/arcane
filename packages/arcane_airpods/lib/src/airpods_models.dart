import 'dart:typed_data';

enum AirpodsFormFactor {
  unknown,
  budsStem,
  budsInEar,
  headset,
}

enum AirpodsModelKind {
  unknown,
  airpods1,
  airpods2,
  airpods3,
  airpods4,
  airpods4Anc,
  airpods5,
  airpods5Wireless,
  airpodsPro1,
  airpodsPro2Lightning,
  airpodsPro2Usbc,
  airpodsPro3,
  airpodsMaxLightning,
  airpodsMaxUsbc,
}

enum AirpodsListeningMode {
  off(1),
  noiseCancellation(2),
  transparency(3),
  adaptive(4);

  const AirpodsListeningMode(this.wireValue);

  final int wireValue;

  static AirpodsListeningMode? fromWire(int value) {
    for (final mode in values) {
      if (mode.wireValue == value) return mode;
    }
    return null;
  }
}

enum AirpodsBatteryComponent {
  headset(0x01),
  right(0x02),
  left(0x04),
  caseUnit(0x08);

  const AirpodsBatteryComponent(this.wireValue);

  final int wireValue;

  static AirpodsBatteryComponent? fromWire(int value) {
    for (final component in values) {
      if (component.wireValue == value) return component;
    }
    return null;
  }
}

enum AirpodsBatteryStatus {
  unknown(0x00),
  charging(0x01),
  discharging(0x02),
  disconnected(0x04);

  const AirpodsBatteryStatus(this.wireValue);

  final int wireValue;

  static AirpodsBatteryStatus fromWire(int value) {
    for (final status in values) {
      if (status.wireValue == value) return status;
    }
    return AirpodsBatteryStatus.unknown;
  }
}

enum AirpodsEarStatus {
  inEar(0x00),
  outOfEar(0x01),
  inCase(0x02),
  disconnected(0x03);

  const AirpodsEarStatus(this.wireValue);

  final int wireValue;

  static AirpodsEarStatus fromWire(int value) {
    for (final status in values) {
      if (status.wireValue == value) return status;
    }
    return AirpodsEarStatus.disconnected;
  }
}

enum AirpodsMicMode {
  automatic(0x00),
  right(0x01),
  left(0x02);

  const AirpodsMicMode(this.wireValue);

  final int wireValue;

  static AirpodsMicMode? fromWire(int value) {
    for (final mode in values) {
      if (mode.wireValue == value) return mode;
    }
    return null;
  }
}

enum AirpodsClickHoldAction {
  noiseControl(0x01),
  digitalAssistant(0x05);

  const AirpodsClickHoldAction(this.wireValue);

  final int wireValue;

  static AirpodsClickHoldAction? fromWire(int value) {
    for (final action in values) {
      if (action.wireValue == value) return action;
    }
    return null;
  }
}

enum AirpodsIntervalSetting {
  defaultSpeed(0x00),
  slower(0x01),
  slowest(0x02);

  const AirpodsIntervalSetting(this.wireValue);

  final int wireValue;

  static AirpodsIntervalSetting? fromWire(int value) {
    for (final setting in values) {
      if (setting.wireValue == value) return setting;
    }
    return null;
  }
}

enum AirpodsVolumeSwipeInterval {
  defaultSpeed(0x01),
  longer(0x02),
  longest(0x03);

  const AirpodsVolumeSwipeInterval(this.wireValue);

  final int wireValue;

  static AirpodsVolumeSwipeInterval? fromWire(int value) {
    for (final setting in values) {
      if (setting.wireValue == value) return setting;
    }
    return null;
  }
}

class AirpodsCustomEq {
  const AirpodsCustomEq({
    required this.enabled,
    required this.low,
    required this.mid,
    required this.high,
  });

  final bool enabled;
  final int low;
  final int mid;
  final int high;

  AirpodsCustomEq copyWith({
    bool? enabled,
    int? low,
    int? mid,
    int? high,
  }) {
    return AirpodsCustomEq(
      enabled: enabled ?? this.enabled,
      low: low ?? this.low,
      mid: mid ?? this.mid,
      high: high ?? this.high,
    );
  }
}

enum AirpodsCrownDirection {
  reversed(0x01),
  standard(0x02);

  const AirpodsCrownDirection(this.wireValue);

  final int wireValue;

  static AirpodsCrownDirection? fromWire(int value) {
    for (final direction in values) {
      if (direction.wireValue == value) return direction;
    }
    return null;
  }
}

enum AirpodsStemPressKind {
  singlePress(0x05),
  doublePress(0x06),
  triplePress(0x07),
  longPress(0x08);

  const AirpodsStemPressKind(this.wireValue);

  final int wireValue;

  static AirpodsStemPressKind? fromWire(int value) {
    for (final kind in values) {
      if (kind.wireValue == value) return kind;
    }
    return null;
  }
}

enum AirpodsBudSide {
  left(0x01),
  right(0x02);

  const AirpodsBudSide(this.wireValue);

  final int wireValue;

  static AirpodsBudSide? fromWire(int value) {
    for (final side in values) {
      if (side.wireValue == value) return side;
    }
    return null;
  }
}

enum AirpodsAudioSourceType {
  none(0x00),
  call(0x01),
  media(0x02);

  const AirpodsAudioSourceType(this.wireValue);

  final int wireValue;

  static AirpodsAudioSourceType fromWire(int value) {
    for (final type in values) {
      if (type.wireValue == value) return type;
    }
    return AirpodsAudioSourceType.none;
  }
}

enum AirpodsBleConnectionState {
  disconnected(0x00),
  idle(0x01),
  music(0x02),
  call(0x03),
  ringing(0x04),
  hangingUp(0x05),
  unknown(0xFF);

  const AirpodsBleConnectionState(this.wireValue);

  final int wireValue;

  static AirpodsBleConnectionState fromWire(int value) {
    for (final state in values) {
      if (state.wireValue == value) return state;
    }
    return AirpodsBleConnectionState.unknown;
  }
}

enum AirpodsColorKind {
  white(0x00, 'White'),
  black(0x01, 'Black'),
  red(0x02, 'Red'),
  blue(0x03, 'Blue'),
  pink(0x04, 'Pink'),
  gray(0x05, 'Gray'),
  silver(0x06, 'Silver'),
  gold(0x07, 'Gold'),
  roseGold(0x08, 'Rose gold'),
  spaceGray(0x09, 'Space gray'),
  darkBlue(0x0A, 'Dark blue'),
  lightBlue(0x0B, 'Light blue'),
  yellow(0x0C, 'Yellow'),
  unknown(0xFF, 'Unknown');

  const AirpodsColorKind(this.wireValue, this.label);

  final int wireValue;
  final String label;

  static AirpodsColorKind fromWire(int value) {
    for (final color in values) {
      if (color.wireValue == value) return color;
    }
    return AirpodsColorKind.unknown;
  }
}

enum AirpodsCapability {
  listeningMode,
  adaptiveAudio,
  adaptiveVolume,
  conversationAwareness,
  stemConfig,
  oneBudAnc,
  volumeSwipe,
  chimeVolume,
  inCaseTone,
  earDetection,
  micMode,
  sleepDetection,
  headTracking,
  crownRotation,
  hearingAssist,
  hearingAid,
  ppe,
  hrm,
  dynamicEndOfCharge,
  allowOffOption,
  automaticConnection,
  customEq,
  callManagement,
  autoAnswer,
  softwareMute,
}

class AirpodsModelDescriptor {
  const AirpodsModelDescriptor({
    required this.kind,
    required this.label,
    required this.formFactor,
    this.modelNumbers = const [],
    this.productIds = const [],
    this.bleModelIds = const [],
    this.capabilities = const {},
  });

  final AirpodsModelKind kind;
  final String label;
  final AirpodsFormFactor formFactor;
  final List<String> modelNumbers;
  final List<int> productIds;
  final List<int> bleModelIds;
  final Set<AirpodsCapability> capabilities;
}

class AirpodsModels {
  AirpodsModels._();

  static const List<AirpodsModelDescriptor> all = [
    AirpodsModelDescriptor(
      kind: AirpodsModelKind.airpods1,
      label: 'AirPods (1st gen)',
      formFactor: AirpodsFormFactor.budsStem,
      modelNumbers: ['A1523', 'A1722'],
      productIds: [0x2002],
      bleModelIds: [0x0220],
      capabilities: {
        AirpodsCapability.earDetection,
        AirpodsCapability.micMode,
      },
    ),
    AirpodsModelDescriptor(
      kind: AirpodsModelKind.airpods2,
      label: 'AirPods (2nd gen)',
      formFactor: AirpodsFormFactor.budsStem,
      modelNumbers: ['A2032', 'A2031'],
      productIds: [0x200F],
      bleModelIds: [0x0F20],
      capabilities: {
        AirpodsCapability.earDetection,
        AirpodsCapability.micMode,
      },
    ),
    AirpodsModelDescriptor(
      kind: AirpodsModelKind.airpods3,
      label: 'AirPods (3rd gen)',
      formFactor: AirpodsFormFactor.budsStem,
      modelNumbers: ['A2565', 'A2564'],
      productIds: [0x2013],
      bleModelIds: [0x1320],
      capabilities: {
        AirpodsCapability.earDetection,
        AirpodsCapability.micMode,
        AirpodsCapability.headTracking,
      },
    ),
    AirpodsModelDescriptor(
      kind: AirpodsModelKind.airpods4,
      label: 'AirPods 4',
      formFactor: AirpodsFormFactor.budsStem,
      modelNumbers: ['A3053', 'A3050', 'A3054'],
      productIds: [0x2019],
      bleModelIds: [0x1920],
      capabilities: {
        AirpodsCapability.earDetection,
        AirpodsCapability.micMode,
        AirpodsCapability.headTracking,
        AirpodsCapability.sleepDetection,
        AirpodsCapability.adaptiveVolume,
      },
    ),
    AirpodsModelDescriptor(
      kind: AirpodsModelKind.airpods4Anc,
      label: 'AirPods 4 (ANC)',
      formFactor: AirpodsFormFactor.budsStem,
      modelNumbers: ['A3056', 'A3055', 'A3057'],
      productIds: [0x201B],
      bleModelIds: [0x1B20],
      capabilities: {
        AirpodsCapability.listeningMode,
        AirpodsCapability.adaptiveAudio,
        AirpodsCapability.adaptiveVolume,
        AirpodsCapability.conversationAwareness,
        AirpodsCapability.stemConfig,
        AirpodsCapability.oneBudAnc,
        AirpodsCapability.earDetection,
        AirpodsCapability.micMode,
        AirpodsCapability.headTracking,
        AirpodsCapability.sleepDetection,
        AirpodsCapability.allowOffOption,
        AirpodsCapability.inCaseTone,
        AirpodsCapability.chimeVolume,
      },
    ),
    AirpodsModelDescriptor(
      kind: AirpodsModelKind.airpods5,
      label: 'AirPods 5',
      formFactor: AirpodsFormFactor.budsStem,
      modelNumbers: ['A3531', 'A3532', 'A3533'],
      capabilities: {
        AirpodsCapability.listeningMode,
        AirpodsCapability.adaptiveAudio,
        AirpodsCapability.adaptiveVolume,
        AirpodsCapability.conversationAwareness,
        AirpodsCapability.stemConfig,
        AirpodsCapability.oneBudAnc,
        AirpodsCapability.earDetection,
        AirpodsCapability.micMode,
        AirpodsCapability.headTracking,
        AirpodsCapability.sleepDetection,
        AirpodsCapability.allowOffOption,
      },
    ),
    AirpodsModelDescriptor(
      kind: AirpodsModelKind.airpods5Wireless,
      label: 'AirPods 5 (Wireless)',
      formFactor: AirpodsFormFactor.budsStem,
      modelNumbers: ['A3439', 'A3440', 'A3441'],
      capabilities: {
        AirpodsCapability.listeningMode,
        AirpodsCapability.adaptiveAudio,
        AirpodsCapability.adaptiveVolume,
        AirpodsCapability.conversationAwareness,
        AirpodsCapability.stemConfig,
        AirpodsCapability.oneBudAnc,
        AirpodsCapability.volumeSwipe,
        AirpodsCapability.earDetection,
        AirpodsCapability.micMode,
        AirpodsCapability.headTracking,
        AirpodsCapability.sleepDetection,
        AirpodsCapability.allowOffOption,
      },
    ),
    AirpodsModelDescriptor(
      kind: AirpodsModelKind.airpodsPro1,
      label: 'AirPods Pro',
      formFactor: AirpodsFormFactor.budsInEar,
      modelNumbers: ['A2084', 'A2083'],
      productIds: [0x200E],
      bleModelIds: [0x0E20],
      capabilities: {
        AirpodsCapability.listeningMode,
        AirpodsCapability.stemConfig,
        AirpodsCapability.oneBudAnc,
        AirpodsCapability.earDetection,
        AirpodsCapability.micMode,
        AirpodsCapability.headTracking,
        AirpodsCapability.allowOffOption,
      },
    ),
    AirpodsModelDescriptor(
      kind: AirpodsModelKind.airpodsPro2Lightning,
      label: 'AirPods Pro 2',
      formFactor: AirpodsFormFactor.budsInEar,
      modelNumbers: ['A2931', 'A2699', 'A2698'],
      productIds: [0x2014],
      bleModelIds: [0x1420],
      capabilities: {
        AirpodsCapability.listeningMode,
        AirpodsCapability.adaptiveAudio,
        AirpodsCapability.adaptiveVolume,
        AirpodsCapability.conversationAwareness,
        AirpodsCapability.stemConfig,
        AirpodsCapability.oneBudAnc,
        AirpodsCapability.volumeSwipe,
        AirpodsCapability.chimeVolume,
        AirpodsCapability.inCaseTone,
        AirpodsCapability.earDetection,
        AirpodsCapability.micMode,
        AirpodsCapability.sleepDetection,
        AirpodsCapability.headTracking,
        AirpodsCapability.hearingAssist,
        AirpodsCapability.hearingAid,
        AirpodsCapability.allowOffOption,
      },
    ),
    AirpodsModelDescriptor(
      kind: AirpodsModelKind.airpodsPro2Usbc,
      label: 'AirPods Pro 2 (USB-C)',
      formFactor: AirpodsFormFactor.budsInEar,
      modelNumbers: ['A3047', 'A3048', 'A3049'],
      productIds: [0x2024],
      bleModelIds: [0x2420],
      capabilities: {
        AirpodsCapability.listeningMode,
        AirpodsCapability.adaptiveAudio,
        AirpodsCapability.adaptiveVolume,
        AirpodsCapability.conversationAwareness,
        AirpodsCapability.stemConfig,
        AirpodsCapability.oneBudAnc,
        AirpodsCapability.volumeSwipe,
        AirpodsCapability.chimeVolume,
        AirpodsCapability.inCaseTone,
        AirpodsCapability.earDetection,
        AirpodsCapability.micMode,
        AirpodsCapability.sleepDetection,
        AirpodsCapability.headTracking,
        AirpodsCapability.hearingAssist,
        AirpodsCapability.hearingAid,
        AirpodsCapability.allowOffOption,
      },
    ),
    AirpodsModelDescriptor(
      kind: AirpodsModelKind.airpodsPro3,
      label: 'AirPods Pro 3',
      formFactor: AirpodsFormFactor.budsInEar,
      modelNumbers: ['A3063', 'A3064', 'A3065'],
      capabilities: {
        AirpodsCapability.listeningMode,
        AirpodsCapability.adaptiveAudio,
        AirpodsCapability.adaptiveVolume,
        AirpodsCapability.conversationAwareness,
        AirpodsCapability.stemConfig,
        AirpodsCapability.oneBudAnc,
        AirpodsCapability.volumeSwipe,
        AirpodsCapability.chimeVolume,
        AirpodsCapability.inCaseTone,
        AirpodsCapability.earDetection,
        AirpodsCapability.micMode,
        AirpodsCapability.sleepDetection,
        AirpodsCapability.headTracking,
        AirpodsCapability.hearingAssist,
        AirpodsCapability.hearingAid,
        AirpodsCapability.ppe,
        AirpodsCapability.hrm,
        AirpodsCapability.allowOffOption,
      },
    ),
    AirpodsModelDescriptor(
      kind: AirpodsModelKind.airpodsMaxLightning,
      label: 'AirPods Max',
      formFactor: AirpodsFormFactor.headset,
      modelNumbers: ['A2096'],
      productIds: [0x200A],
      bleModelIds: [0x0A20],
      capabilities: {
        AirpodsCapability.listeningMode,
        AirpodsCapability.earDetection,
        AirpodsCapability.headTracking,
        AirpodsCapability.crownRotation,
        AirpodsCapability.allowOffOption,
      },
    ),
    AirpodsModelDescriptor(
      kind: AirpodsModelKind.airpodsMaxUsbc,
      label: 'AirPods Max (USB-C)',
      formFactor: AirpodsFormFactor.headset,
      modelNumbers: ['A3184'],
      productIds: [0x201F],
      bleModelIds: [0x1F20],
      capabilities: {
        AirpodsCapability.listeningMode,
        AirpodsCapability.earDetection,
        AirpodsCapability.headTracking,
        AirpodsCapability.crownRotation,
        AirpodsCapability.allowOffOption,
      },
    ),
  ];

  static AirpodsModelDescriptor? byModelNumber(String? modelNumber) {
    if (modelNumber == null || modelNumber.isEmpty) return null;
    for (final descriptor in all) {
      if (descriptor.modelNumbers.contains(modelNumber)) return descriptor;
    }
    return null;
  }

  static AirpodsModelDescriptor? byProductId(int? productId) {
    if (productId == null) return null;
    for (final descriptor in all) {
      if (descriptor.productIds.contains(productId)) return descriptor;
    }
    return null;
  }

  static AirpodsModelDescriptor? byBleModelId(int? modelId) {
    if (modelId == null) return null;
    for (final descriptor in all) {
      if (descriptor.bleModelIds.contains(modelId)) return descriptor;
    }
    return null;
  }

  static int? parseAppleProductId(String? modalias) {
    if (modalias == null || modalias.isEmpty) return null;
    final match = RegExp(
      r'^bluetooth:v004Cp([0-9A-Fa-f]{4})',
    ).firstMatch(modalias);
    if (match == null) return null;
    return int.tryParse(match.group(1)!, radix: 16);
  }
}

class AirpodsBatteryEntry {
  const AirpodsBatteryEntry({
    required this.component,
    required this.level,
    required this.status,
  });

  final AirpodsBatteryComponent component;
  final int level;
  final AirpodsBatteryStatus status;

  bool get isAvailable => status != AirpodsBatteryStatus.disconnected;
  bool get isCharging => status == AirpodsBatteryStatus.charging;
}

class AirpodsDeviceInfo {
  const AirpodsDeviceInfo({
    this.name = '',
    this.modelNumber = '',
    this.manufacturer = '',
    this.serialNumber = '',
    this.version1 = '',
    this.version2 = '',
    this.hardwareRevision = '',
    this.updaterIdentifier = '',
    this.leftSerialNumber = '',
    this.rightSerialNumber = '',
    this.version3 = '',
  });

  final String name;
  final String modelNumber;
  final String manufacturer;
  final String serialNumber;
  final String version1;
  final String version2;
  final String hardwareRevision;
  final String updaterIdentifier;
  final String leftSerialNumber;
  final String rightSerialNumber;
  final String version3;
}

class AirpodsConnectedPeer {
  const AirpodsConnectedPeer({
    required this.macAddress,
    required this.info1,
    required this.info2,
  });

  final String macAddress;
  final int info1;
  final int info2;
}

class AirpodsAudioSource {
  const AirpodsAudioSource({
    required this.macAddress,
    required this.type,
  });

  final String macAddress;
  final AirpodsAudioSourceType type;
}

class AirpodsProximityKeys {
  const AirpodsProximityKeys({
    this.irk,
    this.encKey,
  });

  final Uint8List? irk;
  final Uint8List? encKey;

  bool get isComplete =>
      irk != null &&
      irk!.length == 16 &&
      encKey != null &&
      encKey!.length == 16;
}

class AirpodsHeadTrackingSample {
  const AirpodsHeadTrackingSample({
    required this.orientation1,
    required this.orientation2,
    required this.orientation3,
    required this.horizontalAcceleration,
    required this.verticalAcceleration,
  });

  final int orientation1;
  final int orientation2;
  final int orientation3;
  final int horizontalAcceleration;
  final int verticalAcceleration;
}

class AirpodsStemPressEvent {
  const AirpodsStemPressEvent({
    required this.kind,
    required this.bud,
  });

  final AirpodsStemPressKind kind;
  final AirpodsBudSide bud;
}

class AirpodsBleAdvertisement {
  const AirpodsBleAdvertisement({
    required this.address,
    required this.modelId,
    required this.isPairingMode,
    required this.primaryLeft,
    required this.leftBattery,
    required this.rightBattery,
    required this.caseBattery,
    required this.leftCharging,
    required this.rightCharging,
    required this.caseCharging,
    required this.leftInEar,
    required this.rightInEar,
    required this.thisPodInCase,
    required this.onePodInCase,
    required this.bothPodsInCase,
    required this.lidCounter,
    required this.color,
    required this.connectionState,
    required this.decryptedBatteryUsed,
    required this.seenAt,
    this.rssi,
  });

  final String address;
  final int modelId;
  final bool isPairingMode;
  final bool primaryLeft;
  final int? leftBattery;
  final int? rightBattery;
  final int? caseBattery;
  final bool leftCharging;
  final bool rightCharging;
  final bool caseCharging;
  final bool leftInEar;
  final bool rightInEar;
  final bool thisPodInCase;
  final bool onePodInCase;
  final bool bothPodsInCase;
  final int lidCounter;
  final AirpodsColorKind color;
  final AirpodsBleConnectionState connectionState;
  final bool decryptedBatteryUsed;
  final DateTime seenAt;
  final int? rssi;
}

class AirpodsSnapshot {
  const AirpodsSnapshot({
    this.devicePath,
    this.address = '',
    this.displayName = '',
    this.isPaired = false,
    this.isBluetoothConnected = false,
    this.isAapConnected = false,
    this.isBleVisible = false,
    this.modelDescriptor,
    this.productId,
    this.deviceInfo,
    this.leftBattery,
    this.rightBattery,
    this.caseBattery,
    this.headsetBattery,
    this.primarySide,
    this.leftEarStatus = AirpodsEarStatus.disconnected,
    this.rightEarStatus = AirpodsEarStatus.disconnected,
    this.listeningMode,
    this.listeningModeConfigMask,
    this.allowOffOption,
    this.conversationAwarenessEnabled,
    this.conversationAwarenessLevel,
    this.adaptiveVolumeEnabled,
    this.autoAncStrength,
    this.oneBudAncEnabled,
    this.earDetectionEnabled,
    this.micMode,
    this.volumeSwipeEnabled,
    this.volumeSwipeInterval,
    this.clickHoldLeft,
    this.clickHoldRight,
    this.clickHoldInterval,
    this.doubleClickInterval,
    this.inCaseToneEnabled,
    this.chimeVolume,
    this.sleepDetectionEnabled,
    this.automaticConnectionEnabled,
    this.ownsConnection,
    this.crownDirection,
    this.dynamicEndOfChargeEnabled,
    this.hrmEnabled,
    this.hearingAssistEnabled,
    this.hearingAidEnrolled,
    this.hearingAidEnabled,
    this.ppeEnabled,
    this.customEq,
    this.callMuteOnSinglePress,
    this.autoAnswerEnabled,
    this.softwareMuteEnabled,
    this.headTrackingActive = false,
    this.headTrackingSample,
    this.connectedPeers = const [],
    this.audioSource,
    this.proximityKeys,
    this.bleAdvertisement,
    this.reportedControlIdentifiers = const {},
    this.rawControlValues = const {},
    this.rawFeaturesAck,
    this.capabilities = const {},
    this.availableListeningModes = const [],
  });

  final String? devicePath;
  final String address;
  final String displayName;
  final bool isPaired;
  final bool isBluetoothConnected;
  final bool isAapConnected;
  final bool isBleVisible;
  final AirpodsModelDescriptor? modelDescriptor;
  final int? productId;
  final AirpodsDeviceInfo? deviceInfo;
  final AirpodsBatteryEntry? leftBattery;
  final AirpodsBatteryEntry? rightBattery;
  final AirpodsBatteryEntry? caseBattery;
  final AirpodsBatteryEntry? headsetBattery;
  final AirpodsBudSide? primarySide;
  final AirpodsEarStatus leftEarStatus;
  final AirpodsEarStatus rightEarStatus;
  final AirpodsListeningMode? listeningMode;
  final int? listeningModeConfigMask;
  final bool? allowOffOption;
  final bool? conversationAwarenessEnabled;
  final int? conversationAwarenessLevel;
  final bool? adaptiveVolumeEnabled;
  final int? autoAncStrength;
  final bool? oneBudAncEnabled;
  final bool? earDetectionEnabled;
  final AirpodsMicMode? micMode;
  final bool? volumeSwipeEnabled;
  final AirpodsVolumeSwipeInterval? volumeSwipeInterval;
  final AirpodsClickHoldAction? clickHoldLeft;
  final AirpodsClickHoldAction? clickHoldRight;
  final AirpodsIntervalSetting? clickHoldInterval;
  final AirpodsIntervalSetting? doubleClickInterval;
  final bool? inCaseToneEnabled;
  final int? chimeVolume;
  final bool? sleepDetectionEnabled;
  final bool? automaticConnectionEnabled;
  final bool? ownsConnection;
  final AirpodsCrownDirection? crownDirection;
  final bool? dynamicEndOfChargeEnabled;
  final bool? hrmEnabled;
  final bool? hearingAssistEnabled;
  final bool? hearingAidEnrolled;
  final bool? hearingAidEnabled;
  final bool? ppeEnabled;
  final AirpodsCustomEq? customEq;
  final bool? callMuteOnSinglePress;
  final bool? autoAnswerEnabled;
  final bool? softwareMuteEnabled;
  final bool headTrackingActive;
  final AirpodsHeadTrackingSample? headTrackingSample;
  final List<AirpodsConnectedPeer> connectedPeers;
  final AirpodsAudioSource? audioSource;
  final AirpodsProximityKeys? proximityKeys;
  final AirpodsBleAdvertisement? bleAdvertisement;
  final Set<int> reportedControlIdentifiers;
  final Map<int, Uint8List> rawControlValues;
  final Uint8List? rawFeaturesAck;
  final Set<AirpodsCapability> capabilities;
  final List<AirpodsListeningMode> availableListeningModes;

  bool get isVisible => isAapConnected || isBluetoothConnected || isBleVisible;
  bool get isHeadset =>
      headsetBattery != null ||
      modelDescriptor?.formFactor == AirpodsFormFactor.headset;

  bool supports(AirpodsCapability capability) =>
      capabilities.contains(capability);

  bool hasControl(int identifier) =>
      reportedControlIdentifiers.contains(identifier);

  AirpodsSnapshot copyWith({
    String? devicePath,
    String? address,
    String? displayName,
    bool? isPaired,
    bool? isBluetoothConnected,
    bool? isAapConnected,
    bool? isBleVisible,
    AirpodsModelDescriptor? modelDescriptor,
    bool clearModelDescriptor = false,
    int? productId,
    bool clearProductId = false,
    AirpodsDeviceInfo? deviceInfo,
    bool clearDeviceInfo = false,
    AirpodsBatteryEntry? leftBattery,
    bool clearLeftBattery = false,
    AirpodsBatteryEntry? rightBattery,
    bool clearRightBattery = false,
    AirpodsBatteryEntry? caseBattery,
    bool clearCaseBattery = false,
    AirpodsBatteryEntry? headsetBattery,
    bool clearHeadsetBattery = false,
    AirpodsBudSide? primarySide,
    bool clearPrimarySide = false,
    AirpodsEarStatus? leftEarStatus,
    AirpodsEarStatus? rightEarStatus,
    AirpodsListeningMode? listeningMode,
    bool clearListeningMode = false,
    int? listeningModeConfigMask,
    bool clearListeningModeConfigMask = false,
    bool? allowOffOption,
    bool clearAllowOffOption = false,
    bool? conversationAwarenessEnabled,
    bool clearConversationAwarenessEnabled = false,
    int? conversationAwarenessLevel,
    bool clearConversationAwarenessLevel = false,
    bool? adaptiveVolumeEnabled,
    bool clearAdaptiveVolumeEnabled = false,
    int? autoAncStrength,
    bool clearAutoAncStrength = false,
    bool? oneBudAncEnabled,
    bool clearOneBudAncEnabled = false,
    bool? earDetectionEnabled,
    bool clearEarDetectionEnabled = false,
    AirpodsMicMode? micMode,
    bool clearMicMode = false,
    bool? volumeSwipeEnabled,
    bool clearVolumeSwipeEnabled = false,
    AirpodsVolumeSwipeInterval? volumeSwipeInterval,
    bool clearVolumeSwipeInterval = false,
    AirpodsClickHoldAction? clickHoldLeft,
    bool clearClickHoldLeft = false,
    AirpodsClickHoldAction? clickHoldRight,
    bool clearClickHoldRight = false,
    AirpodsIntervalSetting? clickHoldInterval,
    bool clearClickHoldInterval = false,
    AirpodsIntervalSetting? doubleClickInterval,
    bool clearDoubleClickInterval = false,
    bool? inCaseToneEnabled,
    bool clearInCaseToneEnabled = false,
    int? chimeVolume,
    bool clearChimeVolume = false,
    bool? sleepDetectionEnabled,
    bool clearSleepDetectionEnabled = false,
    bool? automaticConnectionEnabled,
    bool clearAutomaticConnectionEnabled = false,
    bool? ownsConnection,
    bool clearOwnsConnection = false,
    AirpodsCrownDirection? crownDirection,
    bool clearCrownDirection = false,
    bool? dynamicEndOfChargeEnabled,
    bool clearDynamicEndOfChargeEnabled = false,
    bool? hrmEnabled,
    bool clearHrmEnabled = false,
    bool? hearingAssistEnabled,
    bool clearHearingAssistEnabled = false,
    bool? hearingAidEnrolled,
    bool clearHearingAidEnrolled = false,
    bool? hearingAidEnabled,
    bool clearHearingAidEnabled = false,
    bool? ppeEnabled,
    bool clearPpeEnabled = false,
    AirpodsCustomEq? customEq,
    bool clearCustomEq = false,
    bool? callMuteOnSinglePress,
    bool clearCallMuteOnSinglePress = false,
    bool? autoAnswerEnabled,
    bool clearAutoAnswerEnabled = false,
    bool? softwareMuteEnabled,
    bool clearSoftwareMuteEnabled = false,
    bool? headTrackingActive,
    AirpodsHeadTrackingSample? headTrackingSample,
    bool clearHeadTrackingSample = false,
    List<AirpodsConnectedPeer>? connectedPeers,
    AirpodsAudioSource? audioSource,
    bool clearAudioSource = false,
    AirpodsProximityKeys? proximityKeys,
    bool clearProximityKeys = false,
    AirpodsBleAdvertisement? bleAdvertisement,
    bool clearBleAdvertisement = false,
    Set<int>? reportedControlIdentifiers,
    Map<int, Uint8List>? rawControlValues,
    Uint8List? rawFeaturesAck,
    bool clearRawFeaturesAck = false,
    Set<AirpodsCapability>? capabilities,
    List<AirpodsListeningMode>? availableListeningModes,
  }) {
    return AirpodsSnapshot(
      devicePath: devicePath ?? this.devicePath,
      address: address ?? this.address,
      displayName: displayName ?? this.displayName,
      isPaired: isPaired ?? this.isPaired,
      isBluetoothConnected: isBluetoothConnected ?? this.isBluetoothConnected,
      isAapConnected: isAapConnected ?? this.isAapConnected,
      isBleVisible: isBleVisible ?? this.isBleVisible,
      modelDescriptor: clearModelDescriptor
          ? null
          : (modelDescriptor ?? this.modelDescriptor),
      productId: clearProductId ? null : (productId ?? this.productId),
      deviceInfo: clearDeviceInfo ? null : (deviceInfo ?? this.deviceInfo),
      leftBattery: clearLeftBattery ? null : (leftBattery ?? this.leftBattery),
      rightBattery:
          clearRightBattery ? null : (rightBattery ?? this.rightBattery),
      caseBattery: clearCaseBattery ? null : (caseBattery ?? this.caseBattery),
      headsetBattery:
          clearHeadsetBattery ? null : (headsetBattery ?? this.headsetBattery),
      primarySide: clearPrimarySide ? null : (primarySide ?? this.primarySide),
      leftEarStatus: leftEarStatus ?? this.leftEarStatus,
      rightEarStatus: rightEarStatus ?? this.rightEarStatus,
      listeningMode:
          clearListeningMode ? null : (listeningMode ?? this.listeningMode),
      listeningModeConfigMask: clearListeningModeConfigMask
          ? null
          : (listeningModeConfigMask ?? this.listeningModeConfigMask),
      allowOffOption:
          clearAllowOffOption ? null : (allowOffOption ?? this.allowOffOption),
      conversationAwarenessEnabled: clearConversationAwarenessEnabled
          ? null
          : (conversationAwarenessEnabled ?? this.conversationAwarenessEnabled),
      conversationAwarenessLevel: clearConversationAwarenessLevel
          ? null
          : (conversationAwarenessLevel ?? this.conversationAwarenessLevel),
      adaptiveVolumeEnabled: clearAdaptiveVolumeEnabled
          ? null
          : (adaptiveVolumeEnabled ?? this.adaptiveVolumeEnabled),
      autoAncStrength: clearAutoAncStrength
          ? null
          : (autoAncStrength ?? this.autoAncStrength),
      oneBudAncEnabled: clearOneBudAncEnabled
          ? null
          : (oneBudAncEnabled ?? this.oneBudAncEnabled),
      earDetectionEnabled: clearEarDetectionEnabled
          ? null
          : (earDetectionEnabled ?? this.earDetectionEnabled),
      micMode: clearMicMode ? null : (micMode ?? this.micMode),
      volumeSwipeEnabled: clearVolumeSwipeEnabled
          ? null
          : (volumeSwipeEnabled ?? this.volumeSwipeEnabled),
      volumeSwipeInterval: clearVolumeSwipeInterval
          ? null
          : (volumeSwipeInterval ?? this.volumeSwipeInterval),
      clickHoldLeft:
          clearClickHoldLeft ? null : (clickHoldLeft ?? this.clickHoldLeft),
      clickHoldRight:
          clearClickHoldRight ? null : (clickHoldRight ?? this.clickHoldRight),
      clickHoldInterval: clearClickHoldInterval
          ? null
          : (clickHoldInterval ?? this.clickHoldInterval),
      doubleClickInterval: clearDoubleClickInterval
          ? null
          : (doubleClickInterval ?? this.doubleClickInterval),
      inCaseToneEnabled: clearInCaseToneEnabled
          ? null
          : (inCaseToneEnabled ?? this.inCaseToneEnabled),
      chimeVolume: clearChimeVolume ? null : (chimeVolume ?? this.chimeVolume),
      sleepDetectionEnabled: clearSleepDetectionEnabled
          ? null
          : (sleepDetectionEnabled ?? this.sleepDetectionEnabled),
      automaticConnectionEnabled: clearAutomaticConnectionEnabled
          ? null
          : (automaticConnectionEnabled ?? this.automaticConnectionEnabled),
      ownsConnection:
          clearOwnsConnection ? null : (ownsConnection ?? this.ownsConnection),
      crownDirection:
          clearCrownDirection ? null : (crownDirection ?? this.crownDirection),
      dynamicEndOfChargeEnabled: clearDynamicEndOfChargeEnabled
          ? null
          : (dynamicEndOfChargeEnabled ?? this.dynamicEndOfChargeEnabled),
      hrmEnabled: clearHrmEnabled ? null : (hrmEnabled ?? this.hrmEnabled),
      hearingAssistEnabled: clearHearingAssistEnabled
          ? null
          : (hearingAssistEnabled ?? this.hearingAssistEnabled),
      hearingAidEnrolled: clearHearingAidEnrolled
          ? null
          : (hearingAidEnrolled ?? this.hearingAidEnrolled),
      hearingAidEnabled: clearHearingAidEnabled
          ? null
          : (hearingAidEnabled ?? this.hearingAidEnabled),
      ppeEnabled: clearPpeEnabled ? null : (ppeEnabled ?? this.ppeEnabled),
      customEq: clearCustomEq ? null : (customEq ?? this.customEq),
      callMuteOnSinglePress: clearCallMuteOnSinglePress
          ? null
          : (callMuteOnSinglePress ?? this.callMuteOnSinglePress),
      autoAnswerEnabled: clearAutoAnswerEnabled
          ? null
          : (autoAnswerEnabled ?? this.autoAnswerEnabled),
      softwareMuteEnabled: clearSoftwareMuteEnabled
          ? null
          : (softwareMuteEnabled ?? this.softwareMuteEnabled),
      headTrackingActive: headTrackingActive ?? this.headTrackingActive,
      headTrackingSample: clearHeadTrackingSample
          ? null
          : (headTrackingSample ?? this.headTrackingSample),
      connectedPeers: connectedPeers ?? this.connectedPeers,
      audioSource: clearAudioSource ? null : (audioSource ?? this.audioSource),
      proximityKeys:
          clearProximityKeys ? null : (proximityKeys ?? this.proximityKeys),
      bleAdvertisement: clearBleAdvertisement
          ? null
          : (bleAdvertisement ?? this.bleAdvertisement),
      reportedControlIdentifiers:
          reportedControlIdentifiers ?? this.reportedControlIdentifiers,
      rawControlValues: rawControlValues ?? this.rawControlValues,
      rawFeaturesAck:
          clearRawFeaturesAck ? null : (rawFeaturesAck ?? this.rawFeaturesAck),
      capabilities: capabilities ?? this.capabilities,
      availableListeningModes:
          availableListeningModes ?? this.availableListeningModes,
    );
  }
}
