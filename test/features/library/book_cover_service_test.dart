import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:JWHelper/features/library/data/book_cover_service.dart';

Uint8List _fakeJpegBytes([int length = 1024]) {
  final bytes = Uint8List(length);
  bytes[0] = 0xFF;
  bytes[1] = 0xD8;
  bytes[2] = 0xFF;
  bytes[3] = 0xE0;
  return bytes;
}

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);

  final ResponseBody Function(RequestOptions options) handler;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return handler(options);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('BookCoverService helpers', () {
    test('normalizeIsbn strips hyphens/spaces and validates length', () {
      expect(BookCoverService.normalizeIsbn('978-7-5624-6835-6'), '9787562468356');
      expect(BookCoverService.normalizeIsbn('7-301-05649-x'), '730105649X');
      expect(BookCoverService.normalizeIsbn('12345'), '');
    });

    test('parseDataesbCoverUrl unwraps JSONP, enforces https, and rejects placeholders', () {
      const jsonp =
          '({"result":[{"isbn":"9787562468356","coverlink":"https://image-2.openbookscan.com.cn:1235/bookcover/20121206/3002123.jpg","status":0}]})';
      expect(
        BookCoverService.parseDataesbCoverUrl(jsonp, '9787562468356'),
        'https://image-2.openbookscan.com.cn:1235/bookcover/20121206/3002123.jpg',
      );

      // 拒绝非受信任主机的明文 http，但自动升级受信任的 openbookscan/dataesb 链接为 https
      const httpOnly =
          '({"result":[{"isbn":"9787562468356","coverlink":"http://example.com/a.jpg"}]})';
      expect(
        BookCoverService.parseDataesbCoverUrl(httpOnly, '9787562468356'),
        isNull,
      );
      const trustedHttp =
          '({"result":[{"isbn":"9787562468356","coverlink":"http://image-2.openbookscan.com.cn:1235/bookcover/a.jpg"}]})';
      expect(
        BookCoverService.parseDataesbCoverUrl(trustedHttp, '9787562468356'),
        'https://image-2.openbookscan.com.cn:1235/bookcover/a.jpg',
      );

      // 拒绝默认占位图
      const placeholder =
          '({"result":[{"isbn":"9787562468356","coverlink":"https://example.com/default_cover.jpg"}]})';
      expect(
        BookCoverService.parseDataesbCoverUrl(placeholder, '9787562468356'),
        isNull,
      );
    });

    test('isValidImageBytes checks magic headers and minimum size', () {
      expect(BookCoverService.isValidImageBytes(_fakeJpegBytes(900)), isTrue);
      expect(BookCoverService.isValidImageBytes(_fakeJpegBytes(200)), isFalse);
      final png = Uint8List(900)
        ..setRange(0, 8, const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
      expect(BookCoverService.isValidImageBytes(png), isTrue);
    });
  });

  group('BookCoverService multi-source fetch & idle cleanup', () {
    test('falls back to secondary HTTPS source and caches on disk', () async {
      final tmpDir = await Directory.systemTemp.createTemp('cover_test_');
      addTearDown(() async {
        if (await tmpDir.exists()) {
          await tmpDir.delete(recursive: true);
        }
      });

      var requestCount = 0;
      final fakeBytes = _fakeJpegBytes(1200);
      final dio = Dio();
      dio.httpClientAdapter = _FakeAdapter((options) {
        requestCount++;
        final url = options.uri.toString();
        if (url.contains('book-resource.dataesb.com')) {
          return ResponseBody.fromString('({"result":[]})', 200);
        }
        if (url.contains('www.bookcovers.cn')) {
          return ResponseBody.fromBytes(fakeBytes, 200);
        }
        return ResponseBody.fromString('not found', 404);
      });

      final service = BookCoverService(
        dio: dio,
        overrideCacheRootDir: tmpDir,
        dataesbGlc: 'TEST_GLC',
        bookcoversClient: 'test_client',
      );
      final first = await service.fetchCoverByIsbn('978-7-5624-6835-6');
      expect(first, equals(fakeBytes));
      expect(requestCount, 2);

      // 内存命中不再请求
      final second = await service.fetchCoverByIsbn('978-7-5624-6835-6');
      expect(second, equals(fakeBytes));
      expect(requestCount, 2);

      // 新实例清空内存后应命中磁盘缓存
      final secondService = BookCoverService(
        dio: dio,
        overrideCacheRootDir: tmpDir,
        dataesbGlc: 'TEST_GLC',
        bookcoversClient: 'test_client',
      );
      final fromDisk = await secondService.fetchCoverByIsbn('9787562468356');
      expect(fromDisk, equals(fakeBytes));
      expect(requestCount, 2);
    });

    test('skips bookcovers.cn and dataesb when identifiers are not configured', () async {
      final tmpDir = await Directory.systemTemp.createTemp('cover_skip_test_');
      addTearDown(() async {
        if (await tmpDir.exists()) {
          await tmpDir.delete(recursive: true);
        }
      });

      final visitedUrls = <String>[];
      final fakeBytes = _fakeJpegBytes(1200);
      final dio = Dio();
      dio.httpClientAdapter = _FakeAdapter((options) {
        visitedUrls.add(options.uri.toString());
        if (options.uri.host == 'covers.openlibrary.org') {
          return ResponseBody.fromBytes(fakeBytes, 200);
        }
        return ResponseBody.fromString('not found', 404);
      });

      final service = BookCoverService(
        dio: dio,
        overrideCacheRootDir: tmpDir,
        dataesbGlc: '',
        bookcoversClient: '',
      );
      final bytes = await service.fetchCoverByIsbn('978-7-5624-6835-6');
      expect(bytes, equals(fakeBytes));
      expect(visitedUrls.length, 1);
      expect(visitedUrls.single, contains('covers.openlibrary.org'));
    });

    test('pruneCoversIfInactive removes cached covers after idle threshold', () async {
      final tmpDir = await Directory.systemTemp.createTemp('cover_prune_');
      addTearDown(() async {
        if (await tmpDir.exists()) {
          await tmpDir.delete(recursive: true);
        }
      });

      final coverDir = Directory(
        '${tmpDir.path}${Platform.pathSeparator}${BookCoverService.coverDirName}',
      );
      await coverDir.create(recursive: true);
      final file = File('${coverDir.path}${Platform.pathSeparator}9787562468356.img');
      await file.writeAsBytes(_fakeJpegBytes(1024));

      final now = DateTime(2026, 12, 26, 12, 0);
      await BookCoverService.markLibraryUsed(
        now: now.subtract(const Duration(days: 3)),
      );
      final freedTooEarly = await BookCoverService.pruneCoversIfInactive(
        now: now,
        overrideRootDir: tmpDir,
      );
      expect(freedTooEarly, 0);
      expect(await file.exists(), isTrue);

      await BookCoverService.markLibraryUsed(
        now: now.subtract(const Duration(days: 8)),
      );
      final freed = await BookCoverService.pruneCoversIfInactive(
        now: now,
        overrideRootDir: tmpDir,
      );
      expect(freed, 1024);
      expect(await file.exists(), isFalse);
    });

    test('respects enabled=false and skips network requests', () async {
      var called = false;
      final dio = Dio()
        ..httpClientAdapter = _FakeAdapter((_) {
          called = true;
          return ResponseBody.fromString('', 404);
        });
      final service = BookCoverService(dio: dio);
      final result = await service.fetchCoverByIsbn(
        '9787562468356',
        enabled: false,
      );
      expect(result, isNull);
      expect(called, isFalse);
    });

    test('parseDataesbCoverUrls extracts batch HTTPS mappings cleanly', () {
      const batch =
          '({"result":['
          '{"isbn":"9787562468356","coverlink":"https://img.example.com/a.jpg"},'
          '{"isbn":"9787313184993","coverlink":"http://insecure.example.com/b.jpg"},'
          '{"isbn":"9787508647357","coverlink":"https://img.example.com/c.jpg"}'
          ']})';
      final urls = BookCoverService.parseDataesbCoverUrls(batch);
      expect(urls.length, 2);
      expect(urls['9787562468356'], 'https://img.example.com/a.jpg');
      expect(urls['9787508647357'], 'https://img.example.com/c.jpg');
    });

    test('prefetchMetadataForIsbns batches metadata lookup and avoids duplicate dataesb calls', () async {
      final tmpDir = await Directory.systemTemp.createTemp('cover_batch_');
      addTearDown(() async {
        if (await tmpDir.exists()) {
          await tmpDir.delete(recursive: true);
        }
      });

      var metaCalls = 0;
      var imageCalls = 0;
      final fakeBytes = _fakeJpegBytes(1100);
      final dio = Dio()
        ..httpClientAdapter = _FakeAdapter((options) {
          final url = options.uri.toString();
          if (url.contains('book-resource.dataesb.com')) {
            metaCalls++;
            return ResponseBody.fromString(
              '({"result":[{"isbn":"9787562468356","coverlink":"https://img.example.com/1.jpg"}]})',
              200,
            );
          }
          imageCalls++;
          return ResponseBody.fromBytes(fakeBytes, 200);
        });

      final service = BookCoverService(
        dio: dio,
        overrideCacheRootDir: tmpDir,
        dataesbGlc: 'TEST_GLC',
      );
      await service.prefetchMetadataForIsbns(
        const ['978-7-5624-6835-6', '978-7-5086-4735-7'],
      );
      expect(metaCalls, 1);

      final cover1 = await service.fetchCoverByIsbn('9787562468356');
      expect(cover1, equals(fakeBytes));
      // 命中批量预查结果，不再二次请求 dataesb
      expect(metaCalls, 1);
      expect(imageCalls, 1);

      // 批量结果里未返回的 ISBN 直接跳过 dataesb 进入备选源
      final cover2 = await service.fetchCoverByIsbn('9787508647357');
      expect(cover2, equals(fakeBytes));
      expect(metaCalls, 1);
    });

    test('enforceDiskLimit evicts oldest cover files when exceeding caps', () async {
      final tmpDir = await Directory.systemTemp.createTemp('cover_limit_');
      addTearDown(() async {
        if (await tmpDir.exists()) {
          await tmpDir.delete(recursive: true);
        }
      });

      final coverDir = Directory(
        '${tmpDir.path}${Platform.pathSeparator}${BookCoverService.coverDirName}',
      );
      await coverDir.create(recursive: true);

      final oldFile = File('${coverDir.path}${Platform.pathSeparator}1111111111.img');
      final newFile = File('${coverDir.path}${Platform.pathSeparator}2222222222.img');
      await oldFile.writeAsBytes(_fakeJpegBytes(1000));
      await oldFile.setLastModified(DateTime(2026, 12, 1));
      await newFile.writeAsBytes(_fakeJpegBytes(1000));
      await newFile.setLastModified(DateTime(2026, 12, 20));

      final freed = await BookCoverService.enforceDiskLimit(
        maxFiles: 1,
        maxBytes: 10000,
        overrideRootDir: tmpDir,
      );
      expect(freed, 1000);
      expect(await oldFile.exists(), isFalse);
      expect(await newFile.exists(), isTrue);
    });

    test('trimMemory supports soft and aggressive modes', () async {
      final tmpDir = await Directory.systemTemp.createTemp('cover_trim_');
      addTearDown(() async {
        if (await tmpDir.exists()) {
          await tmpDir.delete(recursive: true);
        }
      });
      final service = BookCoverService(overrideCacheRootDir: tmpDir);
      // 调用不抛异常即可
      service.trimMemory(aggressive: false);
      service.trimMemory(aggressive: true);
    });

    test('prioritizes OPAC local bscover when bookrecno has a valid image', () async {
      final tmpDir = await Directory.systemTemp.createTemp('cover_bscover_');
      addTearDown(() async {
        if (await tmpDir.exists()) {
          await tmpDir.delete(recursive: true);
        }
      });

      final opacBytes = _fakeJpegBytes(1400);
      var hitBscover = false;
      var hitDataesb = false;
      final dio = Dio()
        ..httpClientAdapter = _FakeAdapter((options) {
          final url = options.uri.toString();
          if (url.contains('/opac/bscover/184270')) {
            hitBscover = true;
            return ResponseBody.fromBytes(opacBytes, 200);
          }
          if (url.contains('book-resource.dataesb.com')) {
            hitDataesb = true;
          }
          return ResponseBody.fromString('', 404);
        });

      final service = BookCoverService(
        dio: dio,
        overrideCacheRootDir: tmpDir,
        dataesbGlc: 'TEST_GLC',
      );
      final bytes = await service.fetchCoverByIsbn('', bookrecno: '184270');
      expect(bytes, equals(opacBytes));
      expect(hitBscover, isTrue);
      expect(hitDataesb, isFalse);
    });
  });
}
