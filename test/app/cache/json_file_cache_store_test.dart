import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:JWHelper/app/cache/json_file_cache_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('writes to isolated JSON file and removes legacy SharedPreferences key',
      () async {
    final tmpDir = await Directory.systemTemp.createTemp('json_cache_test_');
    addTearDown(() async {
      if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
    });

    SharedPreferences.setMockInitialValues({'grades_2025001': '["old"]'});
    final prefs = await SharedPreferences.getInstance();
    final store = JsonFileCacheStore(overrideRootDir: tmpDir);

    await store.writeString('grades_2025001', '["new"]', prefs: prefs);

    expect(prefs.containsKey('grades_2025001'), isFalse);
    expect(await store.readString('grades_2025001', prefs: prefs), '["new"]');
    expect(
      await JsonFileCacheStore.estimateCacheBytes(overrideRootDir: tmpDir),
      greaterThan(0),
    );
  });

  test('migrates legacy SharedPreferences value transparently on first read',
      () async {
    final tmpDir = await Directory.systemTemp.createTemp('json_migrate_test_');
    addTearDown(() async {
      if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
    });

    SharedPreferences.setMockInitialValues({'notice_list_v1_u1': '[{"id":"1"}]'});
    final prefs = await SharedPreferences.getInstance();
    final store = JsonFileCacheStore(overrideRootDir: tmpDir);

    final firstRead =
        await store.readString('notice_list_v1_u1', prefs: prefs);
    expect(firstRead, '[{"id":"1"}]');
    expect(prefs.containsKey('notice_list_v1_u1'), isFalse);

    final secondRead =
        await store.readString('notice_list_v1_u1', prefs: prefs);
    expect(secondRead, '[{"id":"1"}]');
  });

  test('clearCacheFiles preserves persistent user data while clearing cache',
      () async {
    final tmpDir = await Directory.systemTemp.createTemp('json_clear_test_');
    addTearDown(() async {
      if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
    });

    final prefs = await SharedPreferences.getInstance();
    final store = JsonFileCacheStore(overrideRootDir: tmpDir);

    await store.writeString('library_loan_rank_v1', '[1,2,3]', prefs: prefs);
    await store.writeString(
      'library_favorites_v1_u1',
      '[{"id":"fav1"}]',
      persistent: true,
      prefs: prefs,
    );

    final freed =
        await JsonFileCacheStore.clearCacheFiles(overrideRootDir: tmpDir);
    expect(freed, greaterThan(0));
    expect(
      await store.readString('library_loan_rank_v1', prefs: prefs),
      isNull,
    );
    expect(
      await store.readString(
        'library_favorites_v1_u1',
        persistent: true,
        prefs: prefs,
      ),
      '[{"id":"fav1"}]',
    );
  });
}
