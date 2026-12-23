import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

/// 轻量纯 Dart RSAES-PKCS1-v1_5 公钥加密器。
///
/// 仅用于智慧山体统一认证（SSO）登录时加密账号密码，替代体积庞大的
/// `encrypt` + `pointycastle` 依赖。支持 X.509 SubjectPublicKeyInfo
/// (`BEGIN PUBLIC KEY`) 与 PKCS#1 (`BEGIN RSA PUBLIC KEY`) 两种 PEM 格式。
class RsaPublicKeyData {
  final BigInt modulus;
  final BigInt exponent;

  const RsaPublicKeyData({
    required this.modulus,
    required this.exponent,
  });

  /// 模数字节长度 k。
  int get keySizeBytes => (modulus.bitLength + 7) >> 3;
}

class RsaPkcs1Encrypter {
  RsaPkcs1Encrypter(this.publicKey, {Random? random})
      : _random = random ?? Random.secure();

  final RsaPublicKeyData publicKey;
  final Random _random;

  /// 解析 PEM 格式的 RSA 公钥（自动兼容 SPKI 与 PKCS#1）。
  static RsaPublicKeyData parsePublicKeyFromPem(String pem) {
    final cleaned = pem
        .replaceAll(RegExp(r'-----BEGIN [^-]+-----'), '')
        .replaceAll(RegExp(r'-----END [^-]+-----'), '')
        .replaceAll(RegExp(r'\s+'), '');
    if (cleaned.isEmpty) {
      throw const FormatException('Empty RSA public key PEM');
    }
    return parsePublicKeyFromDer(base64Decode(cleaned));
  }

  /// 解析 DER 编码的 RSA 公钥。
  static RsaPublicKeyData parsePublicKeyFromDer(Uint8List der) {
    final outer = _DerReader(der).readSequence();
    final firstTag = outer.peekTag();

    if (firstTag == 0x30) {
      // X.509 SubjectPublicKeyInfo: SEQUENCE { AlgorithmIdentifier, BIT STRING }
      outer.skipElement(); // AlgorithmIdentifier SEQUENCE
      final bitString = outer.readBitString();
      final pkcs1 = _DerReader(bitString).readSequence();
      return _readModulusAndExponent(pkcs1);
    }

    if (firstTag == 0x02) {
      // PKCS#1 RSAPublicKey: SEQUENCE { INTEGER modulus, INTEGER exponent }
      return _readModulusAndExponent(outer);
    }

    throw FormatException('Unsupported RSA public key DER tag: 0x${firstTag.toRadixString(16)}');
  }

  static RsaPublicKeyData _readModulusAndExponent(_DerReader reader) {
    final modulus = reader.readPositiveInteger();
    final exponent = reader.readPositiveInteger();
    if (modulus <= BigInt.zero || exponent <= BigInt.zero) {
      throw const FormatException('Invalid RSA key parameters');
    }
    return RsaPublicKeyData(modulus: modulus, exponent: exponent);
  }

  /// 对 UTF-8 文本执行 RSAES-PKCS1-v1_5 加密并返回 Base64 密文。
  String encryptToBase64(String plainText) {
    final plainBytes = Uint8List.fromList(utf8.encode(plainText));
    return base64Encode(encryptBytes(plainBytes));
  }

  /// 对字节数组执行 RSAES-PKCS1-v1_5 加密（RFC 8017 §7.2.1）。
  Uint8List encryptBytes(Uint8List message) {
    final k = publicKey.keySizeBytes;
    if (k < 12) {
      throw ArgumentError('RSA modulus too small: $k bytes');
    }
    if (message.length > k - 11) {
      throw ArgumentError(
        'Message too long for RSA PKCS#1 v1.5 (${message.length} > ${k - 11})',
      );
    }

    // EM = 0x00 || 0x02 || PS (non-zero random bytes, len >= 8) || 0x00 || M
    final em = Uint8List(k);
    em[0] = 0x00;
    em[1] = 0x02;
    final psLength = k - message.length - 3;
    for (var i = 0; i < psLength; i++) {
      em[2 + i] = 1 + _random.nextInt(255);
    }
    em[2 + psLength] = 0x00;
    em.setRange(3 + psLength, k, message);

    final m = _bytesToBigInt(em);
    final c = m.modPow(publicKey.exponent, publicKey.modulus);
    return _bigIntToFixedBytes(c, k);
  }

  static BigInt _bytesToBigInt(Uint8List bytes) {
    var result = BigInt.zero;
    for (final b in bytes) {
      result = (result << 8) | BigInt.from(b);
    }
    return result;
  }

  static Uint8List _bigIntToFixedBytes(BigInt value, int length) {
    final out = Uint8List(length);
    var v = value;
    for (var i = length - 1; i >= 0 && v > BigInt.zero; i--) {
      out[i] = (v & BigInt.from(0xff)).toInt();
      v >>= 8;
    }
    return out;
  }
}

class _DerReader {
  _DerReader(this._bytes, [this._offset = 0, int? end])
      : _end = end ?? _bytes.length;

  final Uint8List _bytes;
  int _offset;
  final int _end;

  int peekTag() {
    if (_offset >= _end) {
      throw const FormatException('Unexpected end of DER data');
    }
    return _bytes[_offset];
  }

  _DerReader readSequence() {
    final (start, end) = _readTagAndSlice(0x30);
    return _DerReader(_bytes, start, end);
  }

  Uint8List readBitString() {
    final (start, end) = _readTagAndSlice(0x03);
    if (start >= end) {
      throw const FormatException('Empty DER BIT STRING');
    }
    final unusedBits = _bytes[start];
    if (unusedBits != 0) {
      throw FormatException('Unexpected unused bits in BIT STRING: $unusedBits');
    }
    return Uint8List.sublistView(_bytes, start + 1, end);
  }

  BigInt readPositiveInteger() {
    final (start, end) = _readTagAndSlice(0x02);
    if (start >= end) {
      throw const FormatException('Empty DER INTEGER');
    }
    var result = BigInt.zero;
    for (var i = start; i < end; i++) {
      result = (result << 8) | BigInt.from(_bytes[i]);
    }
    return result;
  }

  void skipElement() {
    if (_offset >= _end) {
      throw const FormatException('Unexpected end of DER data');
    }
    _offset++; // tag
    final len = _readLength();
    if (_offset + len > _end) {
      throw const FormatException('DER element exceeds bounds');
    }
    _offset += len;
  }

  (int, int) _readTagAndSlice(int expectedTag) {
    if (_offset >= _end) {
      throw const FormatException('Unexpected end of DER data');
    }
    final tag = _bytes[_offset++];
    if (tag != expectedTag) {
      throw FormatException(
        'Expected DER tag 0x${expectedTag.toRadixString(16)}, '
        'got 0x${tag.toRadixString(16)}',
      );
    }
    final len = _readLength();
    final start = _offset;
    final end = start + len;
    if (end > _end) {
      throw const FormatException('DER length exceeds bounds');
    }
    _offset = end;
    return (start, end);
  }

  int _readLength() {
    if (_offset >= _end) {
      throw const FormatException('Unexpected end of DER length');
    }
    final first = _bytes[_offset++];
    if ((first & 0x80) == 0) {
      return first;
    }
    final count = first & 0x7f;
    if (count == 0 || count > 4 || _offset + count > _end) {
      throw const FormatException('Invalid DER long-form length');
    }
    var len = 0;
    for (var i = 0; i < count; i++) {
      len = (len << 8) | _bytes[_offset++];
    }
    return len;
  }
}
