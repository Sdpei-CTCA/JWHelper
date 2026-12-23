import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:JWHelper/app/update/update_service.dart';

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
}
