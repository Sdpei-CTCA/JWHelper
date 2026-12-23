import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:JWHelper/features/attendance/data/rsa_pkcs1_encrypter.dart';

/// 构造最小 DER 工具，用已知素数对生成真实可解密验证的 RSA 密钥对。
List<int> _derLen(int len) {
  if (len < 0x80) return [len];
  final bytes = <int>[];
  var v = len;
  while (v > 0) {
    bytes.insert(0, v & 0xff);
    v >>= 8;
  }
  return [0x80 | bytes.length, ...bytes];
}

List<int> _derTag(int tag, List<int> content) =>
    [tag, ..._derLen(content.length), ...content];

List<int> _derInt(BigInt value) {
  final bytes = <int>[];
  var v = value;
  if (v == BigInt.zero) {
    bytes.add(0);
  } else {
    while (v > BigInt.zero) {
      bytes.insert(0, (v & BigInt.from(0xff)).toInt());
      v >>= 8;
    }
    if ((bytes.first & 0x80) != 0) {
      bytes.insert(0, 0);
    }
  }
  return _derTag(0x02, bytes);
}

Uint8List _buildPkcs1Der(BigInt n, BigInt e) {
  return Uint8List.fromList(_derTag(0x30, [..._derInt(n), ..._derInt(e)]));
}

Uint8List _buildSpkiDer(BigInt n, BigInt e) {
  // OID 1.2.840.113549.1.1.1 (rsaEncryption) + NULL
  const algId = [
    0x30, 0x0d, 0x06, 0x09, 0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01,
    0x01, 0x05, 0x00,
  ];
  final pkcs1 = _buildPkcs1Der(n, e);
  final bitString = _derTag(0x03, [0x00, ...pkcs1]);
  return Uint8List.fromList(_derTag(0x30, [...algId, ...bitString]));
}

String _toPem(String label, Uint8List der) {
  final b64 = base64Encode(der);
  return '-----BEGIN $label-----\n$b64\n-----END $label-----';
}

BigInt _bytesToBigInt(Uint8List bytes) {
  var result = BigInt.zero;
  for (final b in bytes) {
    result = (result << 8) | BigInt.from(b);
  }
  return result;
}

Uint8List _bigIntToFixedBytes(BigInt value, int len) {
  final out = Uint8List(len);
  var v = value;
  for (var i = len - 1; i >= 0 && v > BigInt.zero; i--) {
    out[i] = (v & BigInt.from(0xff)).toInt();
    v >>= 8;
  }
  return out;
}

void main() {
  // 256-bit RSA keypair (p, q are 128-bit primes) for deterministic round-trip math verification.
  final p = BigInt.parse('340282366920938463463374607431768211297');
  final q = BigInt.parse('340282366920938463463374607431768211283');
  final n = p * q;
  final phi = (p - BigInt.one) * (q - BigInt.one);
  final e = BigInt.from(65537);
  final d = e.modInverse(phi);

  test('parses SPKI and PKCS#1 PEM formats identically', () {
    final spkiPem = _toPem('PUBLIC KEY', _buildSpkiDer(n, e));
    final pkcs1Pem = _toPem('RSA Public Key', _buildPkcs1Der(n, e));

    final k1 = RsaPkcs1Encrypter.parsePublicKeyFromPem(spkiPem);
    final k2 = RsaPkcs1Encrypter.parsePublicKeyFromPem(pkcs1Pem);

    expect(k1.modulus, equals(n));
    expect(k1.exponent, equals(e));
    expect(k2.modulus, equals(n));
    expect(k2.exponent, equals(e));
  });

  test('RSAES-PKCS1-v1_5 encrypts and decrypts back to exact UTF-8 plaintext', () {
    final spkiPem = _toPem('PUBLIC KEY', _buildSpkiDer(n, e));
    final key = RsaPkcs1Encrypter.parsePublicKeyFromPem(spkiPem);
    final encrypter = RsaPkcs1Encrypter(key, random: Random(42));

    const plain = '20230001#山体';
    final cipherB64 = encrypter.encryptToBase64(plain);
    final cipherBytes = base64Decode(cipherB64);

    expect(cipherBytes.length, equals(key.keySizeBytes));

    // Decrypt using private exponent d: m = c^d mod n
    final c = _bytesToBigInt(cipherBytes);
    final m = c.modPow(d, n);
    final em = _bigIntToFixedBytes(m, key.keySizeBytes);

    // Verify RFC 8017 PKCS#1 v1.5 structure: 0x00 || 0x02 || PS(>=8 non-zero) || 0x00 || M
    expect(em[0], equals(0x00));
    expect(em[1], equals(0x02));
    final sepIndex = em.indexOf(0x00, 2);
    expect(sepIndex, greaterThanOrEqualTo(10));
    for (var i = 2; i < sepIndex; i++) {
      expect(em[i], isNonZero);
    }

    final recovered = utf8.decode(em.sublist(sepIndex + 1));
    expect(recovered, equals(plain));
  });

  test('produces randomized ciphertexts for identical plaintext', () {
    final key = RsaPublicKeyData(modulus: n, exponent: e);
    final encrypter = RsaPkcs1Encrypter(key, random: Random(7));
    final c1 = encrypter.encryptToBase64('secret');
    final c2 = encrypter.encryptToBase64('secret');
    expect(c1, isNot(equals(c2)));
  });

  test('rejects messages exceeding k - 11 bytes', () {
    final key = RsaPublicKeyData(modulus: n, exponent: e);
    final encrypter = RsaPkcs1Encrypter(key);
    final tooLong = 'a' * (key.keySizeBytes - 10);
    expect(() => encrypter.encryptToBase64(tooLong), throwsArgumentError);
  });
}
