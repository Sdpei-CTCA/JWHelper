import 'package:flutter_test/flutter_test.dart';
import 'package:JWHelper/app/update/update_release_merger.dart';

void main() {
  const github15 = ParsedRelease(
    version: '1.5.0',
    releaseNotes: 'github newer',
    downloadUrl: 'https://github.com/Sdpei-CTCA/JWHelper/releases/download/v1.5.0/app.apk',
  );

  test('resolveRelease returns github info', () {
    final resolved = resolveRelease(github15);
    expect(resolved.latestVersion, '1.5.0');
    expect(resolved.downloadPlatform, ReleasePlatform.github);
    expect(resolved.downloadUrl, github15.downloadUrl);
    expect(resolved.releaseNotes, 'github newer');
  });

  test('resolveRelease throws when github is unavailable', () {
    expect(() => resolveRelease(null), throwsException);
  });

  test('isNewerVersion compares semver triples', () {
    expect(isNewerVersion('1.4.1', '1.4.0'), isTrue);
    expect(isNewerVersion('1.4.0', '1.4.0'), isFalse);
    expect(isNewerVersion('1.3.9', '1.4.0'), isFalse);
  });
}
