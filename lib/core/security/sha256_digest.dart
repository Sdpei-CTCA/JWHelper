import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

/// 零依赖流式 SHA-256（FIPS 180-4）摘要计算器，用于校验下载的 APK 完整性。
class Sha256Digest {
  Sha256Digest() : _state = Uint32List.fromList(_initialHash);

  static final Uint32List _initialHash = _deriveInitialHash();
  static final Uint32List _roundConstants = _deriveRoundConstants();

  static List<int> _firstPrimes(int count) {
    final primes = <int>[];
    var candidate = 2;
    while (primes.length < count) {
      var isPrime = true;
      for (var d = 2; d * d <= candidate; d++) {
        if (candidate % d == 0) {
          isPrime = false;
          break;
        }
      }
      if (isPrime) primes.add(candidate);
      candidate++;
    }
    return primes;
  }

  static Uint32List _deriveInitialHash() {
    final primes = _firstPrimes(8);
    final result = Uint32List(8);
    for (var i = 0; i < 8; i++) {
      final frac = math.sqrt(primes[i]) % 1.0;
      result[i] = (frac * 4294967296.0).floor() & 0xFFFFFFFF;
    }
    return result;
  }

  static Uint32List _deriveRoundConstants() {
    final primes = _firstPrimes(64);
    final result = Uint32List(64);
    for (var i = 0; i < 64; i++) {
      final frac = math.pow(primes[i], 1.0 / 3.0).toDouble() % 1.0;
      result[i] = (frac * 4294967296.0).floor() & 0xFFFFFFFF;
    }
    return result;
  }

  final Uint32List _state;
  final Uint8List _buffer = Uint8List(64);
  final Uint32List _w = Uint32List(64);
  int _bufferLen = 0;
  int _totalBytes = 0;
  bool _finalized = false;

  /// 增量喂入一段字节数据。
  void add(List<int> data) {
    if (_finalized) {
      throw StateError('Sha256Digest already finalized');
    }
    var offset = 0;
    final length = data.length;
    _totalBytes += length;

    while (offset < length) {
      final space = 64 - _bufferLen;
      final toCopy = (length - offset) < space ? (length - offset) : space;
      for (var i = 0; i < toCopy; i++) {
        _buffer[_bufferLen + i] = data[offset + i] & 0xFF;
      }
      _bufferLen += toCopy;
      offset += toCopy;

      if (_bufferLen == 64) {
        _compressBlock(_buffer);
        _bufferLen = 0;
      }
    }
  }

  /// 完成填充并输出 64 位小写十六进制 SHA-256 摘要。
  String finishHex() {
    if (_finalized) {
      throw StateError('Sha256Digest already finalized');
    }
    _finalized = true;

    final bitLength = _totalBytes * 8;
    _buffer[_bufferLen++] = 0x80;
    if (_bufferLen > 56) {
      for (var i = _bufferLen; i < 64; i++) {
        _buffer[i] = 0;
      }
      _compressBlock(_buffer);
      _bufferLen = 0;
    }
    for (var i = _bufferLen; i < 56; i++) {
      _buffer[i] = 0;
    }

    final hi = (bitLength ~/ 4294967296) & 0xFFFFFFFF;
    final lo = bitLength & 0xFFFFFFFF;
    _buffer[56] = (hi >> 24) & 0xFF;
    _buffer[57] = (hi >> 16) & 0xFF;
    _buffer[58] = (hi >> 8) & 0xFF;
    _buffer[59] = hi & 0xFF;
    _buffer[60] = (lo >> 24) & 0xFF;
    _buffer[61] = (lo >> 16) & 0xFF;
    _buffer[62] = (lo >> 8) & 0xFF;
    _buffer[63] = lo & 0xFF;
    _compressBlock(_buffer);

    final sb = StringBuffer();
    for (var i = 0; i < 8; i++) {
      sb.write(_state[i].toRadixString(16).padLeft(8, '0'));
    }
    return sb.toString();
  }

  void _compressBlock(Uint8List block) {
    final w = _w;
    for (var i = 0; i < 16; i++) {
      final j = i * 4;
      w[i] = ((block[j] << 24) |
              (block[j + 1] << 16) |
              (block[j + 2] << 8) |
              block[j + 3]) &
          0xFFFFFFFF;
    }
    for (var i = 16; i < 64; i++) {
      final w15 = w[i - 15];
      final w2 = w[i - 2];
      final s0 = _rotr(w15, 7) ^ _rotr(w15, 18) ^ (w15 >>> 3);
      final s1 = _rotr(w2, 17) ^ _rotr(w2, 19) ^ (w2 >>> 10);
      w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xFFFFFFFF;
    }

    var a = _state[0];
    var b = _state[1];
    var c = _state[2];
    var d = _state[3];
    var e = _state[4];
    var f = _state[5];
    var g = _state[6];
    var h = _state[7];

    for (var i = 0; i < 64; i++) {
      final s1 = _rotr(e, 6) ^ _rotr(e, 11) ^ _rotr(e, 25);
      final ch = (e & f) ^ ((~e & 0xFFFFFFFF) & g);
      final temp1 = (h + s1 + ch + _roundConstants[i] + w[i]) & 0xFFFFFFFF;
      final s0 = _rotr(a, 2) ^ _rotr(a, 13) ^ _rotr(a, 22);
      final maj = (a & b) ^ (a & c) ^ (b & c);
      final temp2 = (s0 + maj) & 0xFFFFFFFF;

      h = g;
      g = f;
      f = e;
      e = (d + temp1) & 0xFFFFFFFF;
      d = c;
      c = b;
      b = a;
      a = (temp1 + temp2) & 0xFFFFFFFF;
    }

    _state[0] = (_state[0] + a) & 0xFFFFFFFF;
    _state[1] = (_state[1] + b) & 0xFFFFFFFF;
    _state[2] = (_state[2] + c) & 0xFFFFFFFF;
    _state[3] = (_state[3] + d) & 0xFFFFFFFF;
    _state[4] = (_state[4] + e) & 0xFFFFFFFF;
    _state[5] = (_state[5] + f) & 0xFFFFFFFF;
    _state[6] = (_state[6] + g) & 0xFFFFFFFF;
    _state[7] = (_state[7] + h) & 0xFFFFFFFF;
  }

  static int _rotr(int x, int n) => ((x >>> n) | (x << (32 - n))) & 0xFFFFFFFF;

  /// 计算内存字节的 SHA-256 十六进制字符串。
  static String hashBytes(List<int> bytes) {
    final digest = Sha256Digest()..add(bytes);
    return digest.finishHex();
  }

  /// 流式计算文件的 SHA-256 十六进制字符串（低内存占用）。
  static Future<String> hashFile(File file) async {
    final digest = Sha256Digest();
    await for (final chunk in file.openRead()) {
      digest.add(chunk);
    }
    return digest.finishHex();
  }
}
