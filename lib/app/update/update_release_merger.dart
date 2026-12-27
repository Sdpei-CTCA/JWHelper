enum ReleasePlatform { github }

class ParsedRelease {
  final ReleasePlatform platform;
  final String version;
  final String releaseNotes;
  final String? downloadUrl;
  final String? sha256Url;

  const ParsedRelease({
    this.platform = ReleasePlatform.github,
    required this.version,
    required this.releaseNotes,
    this.downloadUrl,
    this.sha256Url,
  });
}

class MergedUpdateInfo {
  final String latestVersion;
  final String releaseNotes;
  final String? downloadUrl;
  final String? sha256Url;
  final ReleasePlatform downloadPlatform;

  const MergedUpdateInfo({
    required this.latestVersion,
    required this.releaseNotes,
    required this.downloadUrl,
    this.sha256Url,
    this.downloadPlatform = ReleasePlatform.github,
  });
}

int compareVersions(String a, String b) {
  if (a.isEmpty && b.isEmpty) return 0;
  if (a.isEmpty) return -1;
  if (b.isEmpty) return 1;

  final aParts = a.split('.').map(int.parse).toList();
  final bParts = b.split('.').map(int.parse).toList();
  for (int i = 0; i < 3; i++) {
    if (aParts[i] > bParts[i]) return 1;
    if (aParts[i] < bParts[i]) return -1;
  }
  return 0;
}

bool isNewerVersion(String latest, String current) {
  return compareVersions(latest, current) > 0;
}

MergedUpdateInfo resolveRelease(ParsedRelease? github) {
  if (github == null) {
    throw Exception('无法获取 GitHub 发布信息');
  }

  return MergedUpdateInfo(
    latestVersion: github.version,
    releaseNotes: github.releaseNotes,
    downloadUrl: github.downloadUrl,
    sha256Url: github.sha256Url,
    downloadPlatform: ReleasePlatform.github,
  );
}
