import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:JWHelper/app/update/update_service.dart';
import 'package:JWHelper/core/security/sha256_digest.dart';

/// 按请求 URL 分发的假传输层，用于验证 GitHub 直连与 gh-proxy 加速兜底。
class _UrlAdapter implements HttpClientAdapter {
  _UrlAdapter(this.handler);

  final ResponseBody Function(Uri uri) handler;
  final List<String> requestedUris = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requestedUris.add(options.uri.toString());
    return handler(options.uri);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonOk(String body) => ResponseBody.fromString(
      body,
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const goodGithub =
      '{"tag_name":"v1.6.0","name":"1.6.0","body":"github notes",'
      '"assets":[{"name":"app-arm64-v8a-release.apk",'
      '"browser_download_url":"https://github.com/Sdpei-CTCA/JWHelper/releases/download/v1.6.0/app-arm64-v8a-release.apk"}]}';

  test('accelerateGithubUrl 自动拼接最新 gh-proxy 前缀且不重复拼接', () {
    const raw =
        'https://github.com/Sdpei-CTCA/JWHelper/releases/download/v1.6.0/app.apk';
    final accelerated = UpdateService.accelerateGithubUrl(raw);
    expect(accelerated, '${UpdateService.ghProxyPrefix}$raw');
    expect(UpdateService.accelerateGithubUrl(accelerated), accelerated);

    const nonGithub = 'https://example.com/file.apk';
    expect(UpdateService.accelerateGithubUrl(nonGithub), nonGithub);
  });

  test('仅请求 GitHub（无 Gitee）并用 gh-proxy 加速下载链接', () async {
    final adapter = _UrlAdapter((_) => _jsonOk(goodGithub));
    final dio = Dio(BaseOptions(validateStatus: (s) => s != null && s < 500))
      ..httpClientAdapter = adapter;
    final service = UpdateService(dio: dio);

    final result = await service.checkUpdate();

    expect(result.latestVersion, '1.6.0');
    expect(result.releaseNotes, 'github notes');
    expect(
      result.downloadUrl,
      'https://gh-proxy.org/https://github.com/Sdpei-CTCA/JWHelper/releases/download/v1.6.0/app-arm64-v8a-release.apk',
    );
    expect(
      adapter.requestedUris.any((u) => u.contains('gitee')),
      isFalse,
      reason: '已彻底去除 Gitee 更新请求',
    );
  });

  test('GitHub 直连失败时自动回退至 gh-proxy 加速接口', () async {
    final adapter = _UrlAdapter((uri) {
      if (uri.host == 'api.github.com') {
        return _jsonOk('{"tag_name":"v9.9.9","assets":"boom"}');
      }
      if (uri.host == 'gh-proxy.org') {
        return _jsonOk(goodGithub);
      }
      throw DioException(requestOptions: RequestOptions(path: uri.toString()));
    });
    final dio = Dio(BaseOptions(validateStatus: (s) => s != null && s < 500))
      ..httpClientAdapter = adapter;
    final service = UpdateService(dio: dio);

    final result = await service.checkUpdate();

    expect(result.latestVersion, '1.6.0');
    expect(adapter.requestedUris.length, 2);
    expect(adapter.requestedUris[0], startsWith('https://api.github.com/'));
    expect(
      adapter.requestedUris[1],
      startsWith('https://gh-proxy.org/https://api.github.com/'),
    );
  });

  test('所有 GitHub 线路均不可用时抛出异常', () async {
    final adapter = _UrlAdapter((_) => _jsonOk('{"assets":"boom"}'));
    final dio = Dio(BaseOptions(validateStatus: (s) => s != null && s < 500))
      ..httpClientAdapter = adapter;
    final service = UpdateService(dio: dio);

    expect(service.checkUpdate(), throwsA(isA<Exception>()));
  });

  group('Sha256Digest & APK integrity verification', () {
    test('Sha256Digest 符合 NIST 标准向量（空串、abc、多块消息）', () {
      expect(
        Sha256Digest.hashBytes(utf8.encode('')),
        'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
      );
      expect(
        Sha256Digest.hashBytes(utf8.encode('abc')),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
      expect(
        Sha256Digest.hashBytes(
          utf8.encode(
            'abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq',
          ),
        ),
        '248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1',
      );
    });

    test('checkUpdate 自动关联同架构 APK 的 .sha256 资产链接', () async {
      const releaseWithSha =
          '{"tag_name":"v1.6.1","name":"1.6.1","body":"notes",'
          '"assets":['
          '{"name":"app-arm64-v8a-release.apk","browser_download_url":"https://github.com/Sdpei-CTCA/JWHelper/releases/download/v1.6.1/app-arm64-v8a-release.apk"},'
          '{"name":"app-arm64-v8a-release.apk.sha256","browser_download_url":"https://github.com/Sdpei-CTCA/JWHelper/releases/download/v1.6.1/app-arm64-v8a-release.apk.sha256"}'
          ']}';
      final adapter = _UrlAdapter((_) => _jsonOk(releaseWithSha));
      final dio = Dio(BaseOptions(validateStatus: (s) => s != null && s < 500))
        ..httpClientAdapter = adapter;
      final service = UpdateService(dio: dio);

      final result = await service.checkUpdate();
      expect(
        result.sha256Url,
        'https://github.com/Sdpei-CTCA/JWHelper/releases/download/v1.6.1/app-arm64-v8a-release.apk.sha256',
      );
    });

    test('downloadAndInstallApk 校验 SHA-256 通过后放行安装，不匹配时删文件并报错', () async {
      final tmpDir = await Directory.systemTemp.createTemp('apk_sha_test_');
      addTearDown(() async {
        if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
      });

      final apkPayload = Uint8List.fromList(utf8.encode('fake-apk-binary-data'));
      final validHash = Sha256Digest.hashBytes(apkPayload);
      var currentRemoteHash = '$validHash  app-arm64-v8a-release.apk\n';

      final adapter = _UrlAdapter((uri) {
        if (uri.path.endsWith('.sha256')) {
          return ResponseBody.fromString(currentRemoteHash, 200);
        }
        return ResponseBody.fromBytes(apkPayload, 200);
      });
      final dio = Dio(BaseOptions(validateStatus: (s) => s != null && s < 500))
        ..httpClientAdapter = adapter;
      final service = UpdateService(dio: dio);

      String? installedPath;
      await service.downloadAndInstallApk(
        url: 'https://gh-proxy.org/https://github.com/Sdpei-CTCA/JWHelper/releases/download/v1.6.1/app.apk',
        version: '1.6.1',
        sha256Url: 'https://github.com/Sdpei-CTCA/JWHelper/releases/download/v1.6.1/app.apk.sha256',
        overrideSaveDir: tmpDir,
        onProgress: (_) {},
        onSaved: (_) {},
        openInstaller: (path) async {
          installedPath = path;
          return true;
        },
      );
      expect(installedPath, isNotNull);
      expect(await File(installedPath!).exists(), isTrue);

      // 模拟被篡改的远程哈希：应拦截并删除临时文件
      currentRemoteHash = '0' * 64;
      String? blockedPath;
      await expectLater(
        service.downloadAndInstallApk(
          url: 'https://gh-proxy.org/https://github.com/Sdpei-CTCA/JWHelper/releases/download/v1.6.2/app.apk',
          version: '1.6.2',
          sha256Url: 'https://github.com/Sdpei-CTCA/JWHelper/releases/download/v1.6.2/app.apk.sha256',
          overrideSaveDir: tmpDir,
          onProgress: (_) {},
          onSaved: (_) {},
          openInstaller: (path) async {
            blockedPath = path;
            return true;
          },
        ),
        throwsA(isA<Exception>()),
      );
      expect(blockedPath, isNull);
      expect(
        await File('${tmpDir.path}${Platform.pathSeparator}JWHelper-1.6.2.apk').exists(),
        isFalse,
      );
    });
  });
}
