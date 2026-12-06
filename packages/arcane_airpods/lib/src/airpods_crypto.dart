import 'dart:typed_data';

class AirpodsCrypto {
  AirpodsCrypto._();

  static final Uint8List _sbox = _buildSbox();
  static final Uint8List _invSbox = _buildInvSbox(_sbox);
  static const List<int> _rcon = [
    0x01,
    0x02,
    0x04,
    0x08,
    0x10,
    0x20,
    0x40,
    0x80,
    0x1B,
    0x36,
  ];

  static int _xtime(int a) => ((a << 1) ^ ((a & 0x80) != 0 ? 0x1B : 0)) & 0xFF;

  static int _gfMul(int a, int b) {
    var x = a & 0xFF;
    var y = b & 0xFF;
    var acc = 0;
    for (var i = 0; i < 8; i++) {
      if ((y & 1) != 0) acc ^= x;
      x = _xtime(x);
      y >>= 1;
    }
    return acc & 0xFF;
  }

  static int _gfInv(int a) {
    if (a == 0) return 0;
    var result = 1;
    var base = a & 0xFF;
    var exp = 254;
    while (exp > 0) {
      if ((exp & 1) != 0) result = _gfMul(result, base);
      base = _gfMul(base, base);
      exp >>= 1;
    }
    return result;
  }

  static int _rotl8(int v, int shift) =>
      ((v << shift) | (v >> (8 - shift))) & 0xFF;

  static Uint8List _buildSbox() {
    final table = Uint8List(256);
    for (var i = 0; i < 256; i++) {
      final inv = _gfInv(i);
      table[i] = inv ^
          _rotl8(inv, 1) ^
          _rotl8(inv, 2) ^
          _rotl8(inv, 3) ^
          _rotl8(inv, 4) ^
          0x63;
    }
    return table;
  }

  static Uint8List _buildInvSbox(Uint8List sbox) {
    final table = Uint8List(256);
    for (var i = 0; i < 256; i++) {
      table[sbox[i]] = i;
    }
    return table;
  }

  static Uint8List _expandKey(Uint8List key) {
    final w = Uint8List(176);
    w.setRange(0, 16, key);
    for (var i = 4; i < 44; i++) {
      final prev = (i - 1) * 4;
      var t0 = w[prev];
      var t1 = w[prev + 1];
      var t2 = w[prev + 2];
      var t3 = w[prev + 3];
      if (i % 4 == 0) {
        final tmp = t0;
        t0 = _sbox[t1] ^ _rcon[(i ~/ 4) - 1];
        t1 = _sbox[t2];
        t2 = _sbox[t3];
        t3 = _sbox[tmp];
      }
      final base = i * 4;
      final back = (i - 4) * 4;
      w[base] = w[back] ^ t0;
      w[base + 1] = w[back + 1] ^ t1;
      w[base + 2] = w[back + 2] ^ t2;
      w[base + 3] = w[back + 3] ^ t3;
    }
    return w;
  }

  static void _addRoundKey(Uint8List state, Uint8List roundKeys, int round) {
    final offset = round * 16;
    for (var i = 0; i < 16; i++) {
      state[i] ^= roundKeys[offset + i];
    }
  }

  static void _subBytes(Uint8List state) {
    for (var i = 0; i < 16; i++) {
      state[i] = _sbox[state[i]];
    }
  }

  static void _invSubBytes(Uint8List state) {
    for (var i = 0; i < 16; i++) {
      state[i] = _invSbox[state[i]];
    }
  }

  static void _shiftRows(Uint8List s) {
    var t = s[1];
    s[1] = s[5];
    s[5] = s[9];
    s[9] = s[13];
    s[13] = t;

    t = s[2];
    s[2] = s[10];
    s[10] = t;
    t = s[6];
    s[6] = s[14];
    s[14] = t;

    t = s[15];
    s[15] = s[11];
    s[11] = s[7];
    s[7] = s[3];
    s[3] = t;
  }

  static void _invShiftRows(Uint8List s) {
    var t = s[13];
    s[13] = s[9];
    s[9] = s[5];
    s[5] = s[1];
    s[1] = t;

    t = s[2];
    s[2] = s[10];
    s[10] = t;
    t = s[6];
    s[6] = s[14];
    s[14] = t;

    t = s[3];
    s[3] = s[7];
    s[7] = s[11];
    s[11] = s[15];
    s[15] = t;
  }

  static void _mixColumns(Uint8List s) {
    for (var c = 0; c < 4; c++) {
      final i = c * 4;
      final a0 = s[i];
      final a1 = s[i + 1];
      final a2 = s[i + 2];
      final a3 = s[i + 3];
      s[i] = _gfMul(a0, 2) ^ _gfMul(a1, 3) ^ a2 ^ a3;
      s[i + 1] = a0 ^ _gfMul(a1, 2) ^ _gfMul(a2, 3) ^ a3;
      s[i + 2] = a0 ^ a1 ^ _gfMul(a2, 2) ^ _gfMul(a3, 3);
      s[i + 3] = _gfMul(a0, 3) ^ a1 ^ a2 ^ _gfMul(a3, 2);
    }
  }

  static void _invMixColumns(Uint8List s) {
    for (var c = 0; c < 4; c++) {
      final i = c * 4;
      final a0 = s[i];
      final a1 = s[i + 1];
      final a2 = s[i + 2];
      final a3 = s[i + 3];
      s[i] = _gfMul(a0, 14) ^ _gfMul(a1, 11) ^ _gfMul(a2, 13) ^ _gfMul(a3, 9);
      s[i + 1] =
          _gfMul(a0, 9) ^ _gfMul(a1, 14) ^ _gfMul(a2, 11) ^ _gfMul(a3, 13);
      s[i + 2] =
          _gfMul(a0, 13) ^ _gfMul(a1, 9) ^ _gfMul(a2, 14) ^ _gfMul(a3, 11);
      s[i + 3] =
          _gfMul(a0, 11) ^ _gfMul(a1, 13) ^ _gfMul(a2, 9) ^ _gfMul(a3, 14);
    }
  }

  static Uint8List aes128EncryptBlock(Uint8List key, Uint8List block) {
    if (key.length != 16 || block.length != 16) {
      throw ArgumentError('AES-128 requires 16-byte key and 16-byte block');
    }
    final roundKeys = _expandKey(key);
    final state = Uint8List.fromList(block);
    _addRoundKey(state, roundKeys, 0);
    for (var round = 1; round < 10; round++) {
      _subBytes(state);
      _shiftRows(state);
      _mixColumns(state);
      _addRoundKey(state, roundKeys, round);
    }
    _subBytes(state);
    _shiftRows(state);
    _addRoundKey(state, roundKeys, 10);
    return state;
  }

  static Uint8List aes128DecryptBlock(Uint8List key, Uint8List block) {
    if (key.length != 16 || block.length != 16) {
      throw ArgumentError('AES-128 requires 16-byte key and 16-byte block');
    }
    final roundKeys = _expandKey(key);
    final state = Uint8List.fromList(block);
    _addRoundKey(state, roundKeys, 10);
    for (var round = 9; round >= 1; round--) {
      _invShiftRows(state);
      _invSubBytes(state);
      _addRoundKey(state, roundKeys, round);
      _invMixColumns(state);
    }
    _invShiftRows(state);
    _invSubBytes(state);
    _addRoundKey(state, roundKeys, 0);
    return state;
  }

  static Uint8List _btE(Uint8List key, Uint8List data) {
    final swappedKey = Uint8List(16);
    final swappedData = Uint8List(16);
    for (var i = 0; i < 16; i++) {
      swappedKey[i] = key[15 - i];
      swappedData[i] = data[15 - i];
    }
    final encrypted = aes128EncryptBlock(swappedKey, swappedData);
    final out = Uint8List(16);
    for (var i = 0; i < 16; i++) {
      out[i] = encrypted[15 - i];
    }
    return out;
  }

  static Uint8List ah(Uint8List irk, Uint8List prand) {
    if (irk.length != 16 || prand.length != 3) {
      throw ArgumentError('ah requires 16-byte IRK and 3-byte prand');
    }
    final padded = Uint8List(16);
    padded[0] = prand[0];
    padded[1] = prand[1];
    padded[2] = prand[2];
    final encrypted = _btE(irk, padded);
    return Uint8List.sublistView(encrypted, 0, 3);
  }

  static bool verifyRpa(String address, Uint8List irk) {
    if (irk.length != 16) return false;
    final parts = address.split(':');
    if (parts.length != 6) return false;
    final rpa = Uint8List(6);
    for (var i = 0; i < 6; i++) {
      final parsed = int.tryParse(parts[5 - i], radix: 16);
      if (parsed == null) return false;
      rpa[i] = parsed;
    }
    if ((rpa[5] & 0xC0) != 0x40) return false;
    final prand = Uint8List.sublistView(rpa, 3, 6);
    final hash = ah(irk, prand);
    return hash[0] == rpa[0] && hash[1] == rpa[1] && hash[2] == rpa[2];
  }
}
