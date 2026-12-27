import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:JWHelper/shared/theme/image_palette_extractor.dart';

class WallpaperProvider with ChangeNotifier {
  static const String defaultThemeKey = 'classic_light';
  static const String _wallpaperFileNameKey = 'wallpaperFileName';
  static const String _topLuminanceKey = 'wallpaperTopLuminance';
  static const String _bodyLuminanceKey = 'wallpaperBodyLuminance';
  static const String _bottomLuminanceKey = 'wallpaperBottomLuminance';
  static const double defaultScheduleFabSize = 48.0;
  static const double minScheduleFabSize = 36.0;
  static const double maxScheduleFabSize = 64.0;
  static const double defaultScheduleFabOpacity = 0.72;
  static const double minScheduleFabOpacity = 0.15;
  static const double maxScheduleFabOpacity = 1.0;

  String? _wallpaperPath;
  String? _savedWallpaperFileName;
  final String? appSupportDirPath;
  bool _needsWallpaperPathPersist = false;
  double _opacity = 0.3;
  double _listCardOpacity = 1.0;
  double _gridCardOpacity = 1.0;
  double _panX = 0.0; // -1.0 ~ 1.0, left/right
  double _panY = 0.0; // -1.0 ~ 1.0, up/down
  double _appBarOpacity = 0.9;
  double _navBarOpacity = 0.9;
  double _scheduleFabSize = defaultScheduleFabSize;
  double _scheduleFabOpacity = defaultScheduleFabOpacity;
  String? _activeDefaultThemeKey = defaultThemeKey;
  Color _primaryColor = const Color(0xFF409EFF);
  Color _secondaryColor = const Color(0xFF67C23A);
  Color _accentColor = const Color(0xFFE6A23C);
  double? _topLuminance;
  double? _bodyLuminance;
  double? _bottomLuminance;
  bool _isLoaded = false;

  late Color _lightPrimary;
  late Color _lightSurface;
  late Color _darkPrimary;
  late Color _darkSurface;
  late Color _darkCard;
  late Color _darkAppBar;

  String? get wallpaperPath => _wallpaperPath;
  double get opacity => _opacity;
  double get listCardOpacity => _listCardOpacity;
  double get gridCardOpacity => _gridCardOpacity;
  double get panX => _panX;
  double get panY => _panY;
  double get appBarOpacity => _appBarOpacity;
  double get navBarOpacity => _navBarOpacity;
  double get scheduleFabSize => _scheduleFabSize;
  double get scheduleFabOpacity => _scheduleFabOpacity;
  String? get activeDefaultThemeKey => _activeDefaultThemeKey;
  Color get primaryColor => _primaryColor;
  Color get secondaryColor => _secondaryColor;
  Color get accentColor => _accentColor;
  double get topLuminance => _topLuminance ?? _primaryColor.computeLuminance();
  double get bodyLuminance => _bodyLuminance ?? _primaryColor.computeLuminance();
  double get bottomLuminance =>
      _bottomLuminance ?? _primaryColor.computeLuminance();
  bool get hasRegionalLuminance =>
      _topLuminance != null && _bodyLuminance != null && _bottomLuminance != null;
  bool get isLoaded => _isLoaded;

  WallpaperProvider({
    SharedPreferences? initialPrefs,
    this.appSupportDirPath,
  }) {
    _rebuildDerivedPalette();
    if (initialPrefs != null) {
      final needsPersist = _applyFromPrefs(initialPrefs);
      if (needsPersist) {
        _persistThemeColors(defaultThemeKey);
      }
      _resolveAndHealWallpaperPath();
    } else {
      _loadSettings();
    }
  }

  /// 从任意平台路径中提取壁纸文件名（兼容 `/` 与 `\`）。
  @visibleForTesting
  static String? extractWallpaperFileName(String? path) {
    if (path == null) return null;
    final normalized = path.replaceAll('\\', '/').trim();
    if (normalized.isEmpty) return null;
    final idx = normalized.lastIndexOf('/');
    final name = idx >= 0 ? normalized.substring(idx + 1) : normalized;
    return name.isEmpty ? null : name;
  }

  String _wallpaperDirPathFor(String supportDirPath) =>
      '$supportDirPath${Platform.pathSeparator}wallpaper';

  /// 同步从当前应用 Support/wallpaper 目录恢复壁纸路径（修复 iOS 更新后沙盒容器 UUID 变化）。
  String? _resolveInSupportDirSync(
    String supportDirPath,
    String? savedPath,
    String? savedFileName,
  ) {
    final wallpaperDir = Directory(_wallpaperDirPathFor(supportDirPath));
    if (!wallpaperDir.existsSync()) return null;

    final candidates = <String>[
      if (savedFileName != null && savedFileName.trim().isNotEmpty)
        savedFileName.trim(),
      if (extractWallpaperFileName(savedPath) != null)
        extractWallpaperFileName(savedPath)!,
    ];

    for (final name in candidates) {
      final candidate = File('${wallpaperDir.path}${Platform.pathSeparator}$name');
      if (candidate.existsSync()) {
        return candidate.path;
      }
    }

    // 若文件名也未命中但用户确实配置过壁纸，回退到持久化壁纸目录中最新的文件。
    try {
      File? newest;
      DateTime? newestModified;
      for (final entity in wallpaperDir.listSync(followLinks: false)) {
        if (entity is File) {
          final modified = entity.statSync().modified;
          if (newestModified == null || modified.isAfter(newestModified)) {
            newest = entity;
            newestModified = modified;
          }
        }
      }
      return newest?.path;
    } catch (_) {
      return null;
    }
  }

  void _rebuildDerivedPalette() {
    final hsl = HSLColor.fromColor(_primaryColor);
    _lightPrimary = hsl
        .withLightness(0.45)
        .withSaturation((hsl.saturation * 1.1).clamp(0.0, 1.0))
        .toColor();
    _lightSurface = hsl.withLightness(0.97).withSaturation(0.15).toColor();
    _darkPrimary = hsl
        .withLightness(0.55)
        .withSaturation((hsl.saturation * 0.8).clamp(0.0, 1.0))
        .toColor();
    _darkSurface = hsl.withLightness(0.10).withSaturation(0.15).toColor();
    _darkCard = hsl.withLightness(0.14).withSaturation(0.12).toColor();
    _darkAppBar = hsl.withLightness(0.12).withSaturation(0.12).toColor();
  }

  // Saved extracted colors from wallpaper (preserved across theme changes)
  Color? _extractedPrimary;
  Color? _extractedSecondary;
  Color? _extractedAccent;

  bool _applyFromPrefs(SharedPreferences prefs) {
    var shouldPersistDefault = false;
    final rawPath = prefs.getString('wallpaperPath');
    _savedWallpaperFileName = prefs.getString(_wallpaperFileNameKey);
    _needsWallpaperPathPersist = false;

    String? resolvedPath = rawPath;
    if (!kIsWeb &&
        appSupportDirPath != null &&
        ((rawPath != null && rawPath.isNotEmpty) ||
            (_savedWallpaperFileName != null &&
                _savedWallpaperFileName!.isNotEmpty))) {
      final rawExists = rawPath != null &&
          rawPath.isNotEmpty &&
          File(rawPath).existsSync();
      if (!rawExists) {
        final healed = _resolveInSupportDirSync(
          appSupportDirPath!,
          rawPath,
          _savedWallpaperFileName,
        );
        if (healed != null) {
          resolvedPath = healed;
          _savedWallpaperFileName = extractWallpaperFileName(healed);
          _needsWallpaperPathPersist = true;
        }
      } else if (_savedWallpaperFileName == null ||
          _savedWallpaperFileName!.isEmpty) {
        _savedWallpaperFileName = extractWallpaperFileName(rawPath);
        _needsWallpaperPathPersist = true;
      }
    }

    _wallpaperPath = resolvedPath;
    _opacity = prefs.getDouble('wallpaperOpacity') ?? 0.3;
    _listCardOpacity = prefs.getDouble('listCardOpacity') ?? 1.0;
    _gridCardOpacity = prefs.getDouble('gridCardOpacity') ?? 1.0;
    _panX = prefs.getDouble('wallpaperPanX') ?? 0.0;
    _panY = prefs.getDouble('wallpaperPanY') ?? 0.0;
    _appBarOpacity =
        (prefs.getDouble('scheduleAppBarOpacity') ?? 0.9).clamp(0.0, 1.0);
    _navBarOpacity =
        (prefs.getDouble('scheduleNavBarOpacity') ?? 0.9).clamp(0.0, 1.0);
    _scheduleFabSize =
        (prefs.getDouble('scheduleFabSize') ?? defaultScheduleFabSize)
            .clamp(minScheduleFabSize, maxScheduleFabSize);
    _scheduleFabOpacity =
        (prefs.getDouble('scheduleFabOpacity') ?? defaultScheduleFabOpacity)
            .clamp(minScheduleFabOpacity, maxScheduleFabOpacity);

    // Load saved extracted wallpaper colors & regional luminances
    final extPrimary = prefs.getInt('wallpaperExtractedPrimary');
    final extSecondary = prefs.getInt('wallpaperExtractedSecondary');
    final extAccent = prefs.getInt('wallpaperExtractedAccent');
    if (extPrimary != null) _extractedPrimary = Color(extPrimary);
    if (extSecondary != null) _extractedSecondary = Color(extSecondary);
    if (extAccent != null) _extractedAccent = Color(extAccent);
    _topLuminance = prefs.getDouble(_topLuminanceKey);
    _bodyLuminance = prefs.getDouble(_bodyLuminanceKey);
    _bottomLuminance = prefs.getDouble(_bottomLuminanceKey);

    // Check if a default theme was applied
    final themeKey = prefs.getString('defaultThemeKey');
    if (_wallpaperPath == null) {
      if (themeKey != null) {
        _applyThemeColors(themeKey);
        _activeDefaultThemeKey = themeKey;
      } else {
        final primaryValue = prefs.getInt('wallpaperPrimaryColor');
        if (primaryValue != null) {
          final secondaryValue = prefs.getInt('wallpaperSecondaryColor');
          final accentValue = prefs.getInt('wallpaperAccentColor');
          _primaryColor = Color(primaryValue);
          if (secondaryValue != null) {
            _secondaryColor = Color(secondaryValue);
          }
          if (accentValue != null) _accentColor = Color(accentValue);
          _activeDefaultThemeKey = null;
        } else {
          _applyThemeColors(defaultThemeKey);
          _activeDefaultThemeKey = defaultThemeKey;
          shouldPersistDefault = true;
        }
      }
    } else {
      final primaryValue = prefs.getInt('wallpaperPrimaryColor');
      final secondaryValue = prefs.getInt('wallpaperSecondaryColor');
      final accentValue = prefs.getInt('wallpaperAccentColor');

      if (primaryValue != null) _primaryColor = Color(primaryValue);
      if (secondaryValue != null) _secondaryColor = Color(secondaryValue);
      if (accentValue != null) _accentColor = Color(accentValue);
      _activeDefaultThemeKey = themeKey;
    }

    _rebuildDerivedPalette();
    _isLoaded = true;
    return shouldPersistDefault;
  }

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final shouldPersistDefault = _applyFromPrefs(prefs);
    if (shouldPersistDefault) {
      await _persistThemeColors(defaultThemeKey);
    }
    notifyListeners();
    await _resolveAndHealWallpaperPath();
  }

  Future<String?> _getSupportDirPath() async {
    if (appSupportDirPath != null && appSupportDirPath!.isNotEmpty) {
      return appSupportDirPath;
    }
    try {
      return (await getApplicationSupportDirectory()).path;
    } catch (_) {
      return null;
    }
  }

  /// 将相册选择的临时壁纸复制到持久化应用目录，避免被系统清理或一键清缓存误删。
  Future<String> _persistWallpaperFile(String sourcePath) async {
    if (kIsWeb) return sourcePath;
    try {
      final src = File(sourcePath);
      if (!await src.exists()) return sourcePath;

      final supportDirPath = await _getSupportDirPath();
      if (supportDirPath == null) return sourcePath;
      final wallpaperDir = Directory(_wallpaperDirPathFor(supportDirPath));
      if (!await wallpaperDir.exists()) {
        await wallpaperDir.create(recursive: true);
      }

      // 已在持久化壁纸目录中则无需重复拷贝
      final normalizedSrc = src.absolute.path.replaceAll('\\', '/');
      final normalizedDir = wallpaperDir.absolute.path.replaceAll('\\', '/');
      if (normalizedSrc.startsWith('$normalizedDir/')) {
        return sourcePath;
      }

      final dotIndex = sourcePath.lastIndexOf('.');
      final rawExt = dotIndex != -1 ? sourcePath.substring(dotIndex) : '.jpg';
      final ext = RegExp(r'^\.[a-zA-Z0-9]{1,6}$').hasMatch(rawExt)
          ? rawExt
          : '.jpg';
      final destPath =
          '${wallpaperDir.path}${Platform.pathSeparator}current_${DateTime.now().millisecondsSinceEpoch}$ext';

      await src.copy(destPath);

      // 清理旧的持久化壁纸文件，避免堆积占用存储
      await for (final entity in wallpaperDir.list(followLinks: false)) {
        if (entity is File && entity.path != destPath) {
          try {
            await entity.delete();
          } catch (_) {}
        }
      }
      return destPath;
    } catch (e) {
      debugPrint('Persist wallpaper file failed, keeping original path: $e');
      return sourcePath;
    }
  }

  /// 修复跨版本更新后的壁纸路径（含 iOS 容器 UUID 轮换与旧版临时/外部目录壁纸迁移）。
  Future<void> _resolveAndHealWallpaperPath() async {
    if (kIsWeb) return;
    final currentPath = _wallpaperPath;
    final savedFileName = _savedWallpaperFileName;
    if ((currentPath == null || currentPath.isEmpty) &&
        (savedFileName == null || savedFileName.isEmpty)) {
      return;
    }

    try {
      final supportDirPath = await _getSupportDirPath();
      if (supportDirPath == null) return;
      final wallpaperDirPath = _wallpaperDirPathFor(supportDirPath);
      final normalizedWallpaperDir = wallpaperDirPath.replaceAll('\\', '/');

      final currentExists = currentPath != null &&
          currentPath.isNotEmpty &&
          await File(currentPath).exists();

      if (currentExists) {
        final normalizedCurrent =
            File(currentPath).absolute.path.replaceAll('\\', '/');
        final inManagedDir =
            normalizedCurrent.startsWith('$normalizedWallpaperDir/');
        if (!inManagedDir) {
          final persisted = await _persistWallpaperFile(currentPath);
          if (persisted != currentPath) {
            final newName = extractWallpaperFileName(persisted);
            _wallpaperPath = persisted;
            _savedWallpaperFileName = newName;
            _needsWallpaperPathPersist = false;
            final prefs = await SharedPreferences.getInstance();
            await prefs.setString('wallpaperPath', persisted);
            if (newName != null) {
              await prefs.setString(_wallpaperFileNameKey, newName);
            }
            notifyListeners();
          }
          return;
        }

        final actualName = extractWallpaperFileName(currentPath);
        if (_needsWallpaperPathPersist ||
            (actualName != null && actualName != _savedWallpaperFileName)) {
          _savedWallpaperFileName = actualName;
          _needsWallpaperPathPersist = false;
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString('wallpaperPath', currentPath);
          if (actualName != null) {
            await prefs.setString(_wallpaperFileNameKey, actualName);
          }
        }
        if (!hasRegionalLuminance) {
          await _backfillRegionalLuminances(currentPath);
        }
        return;
      }

      // 旧路径已失效（如 iOS 更新后容器 UUID 变化）：按相对文件名在持久化目录恢复。
      final healed = _resolveInSupportDirSync(
        supportDirPath,
        currentPath,
        savedFileName,
      );
      if (healed != null && healed != currentPath) {
        final newName = extractWallpaperFileName(healed);
        _wallpaperPath = healed;
        _savedWallpaperFileName = newName;
        _needsWallpaperPathPersist = false;
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('wallpaperPath', healed);
        if (newName != null) {
          await prefs.setString(_wallpaperFileNameKey, newName);
        }
        notifyListeners();
        if (!hasRegionalLuminance) {
          await _backfillRegionalLuminances(healed);
        }
      }
    } catch (_) {}
  }

  /// 为旧版本已保存但尚未记录分区亮度的壁纸静默补算一次亮度（不改变用户当前主题色）。
  Future<void> _backfillRegionalLuminances(String imagePath) async {
    try {
      final palette = await ImagePaletteExtractor.extractFromFile(imagePath);
      if (palette.topLuminance == null ||
          palette.bodyLuminance == null ||
          palette.bottomLuminance == null) {
        return;
      }
      if (_wallpaperPath != imagePath) return;
      _topLuminance = palette.topLuminance;
      _bodyLuminance = palette.bodyLuminance;
      _bottomLuminance = palette.bottomLuminance;
      final prefs = await SharedPreferences.getInstance();
      await Future.wait([
        prefs.setDouble(_topLuminanceKey, _topLuminance!),
        prefs.setDouble(_bodyLuminanceKey, _bodyLuminance!),
        prefs.setDouble(_bottomLuminanceKey, _bottomLuminance!),
      ]);
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _deleteManagedWallpapers() async {
    if (kIsWeb) return;
    try {
      final supportDirPath = await _getSupportDirPath();
      if (supportDirPath == null) return;
      final wallpaperDir = Directory(_wallpaperDirPathFor(supportDirPath));
      if (await wallpaperDir.exists()) {
        await wallpaperDir.delete(recursive: true);
      }
    } catch (_) {}
  }

  Future<void> setWallpaper(String? path) async {
    final resolvedPath =
        path != null ? await _persistWallpaperFile(path) : null;
    final fileName = extractWallpaperFileName(resolvedPath);
    _wallpaperPath = resolvedPath;
    _savedWallpaperFileName = fileName;
    _needsWallpaperPathPersist = false;
    notifyListeners();

    final prefs = await SharedPreferences.getInstance();
    if (resolvedPath != null) {
      await prefs.setString('wallpaperPath', resolvedPath);
      if (fileName != null) {
        await prefs.setString(_wallpaperFileNameKey, fileName);
      }
      await _extractColors(resolvedPath);
    } else {
      await prefs.remove('wallpaperPath');
      await prefs.remove(_wallpaperFileNameKey);
      await _deleteManagedWallpapers();
    }
  }

  Future<void> setOpacity(double value, {bool persist = true}) async {
    final next = value.clamp(0.0, 1.0);
    if (next != _opacity) {
      _opacity = next;
      notifyListeners();
    }
    if (!persist) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('wallpaperOpacity', _opacity);
  }

  Future<void> setListCardOpacity(double value, {bool persist = true}) async {
    final next = value.clamp(0.0, 1.0);
    if (next != _listCardOpacity) {
      _listCardOpacity = next;
      notifyListeners();
    }
    if (!persist) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('listCardOpacity', _listCardOpacity);
  }

  Future<void> setGridCardOpacity(double value, {bool persist = true}) async {
    final next = value.clamp(0.0, 1.0);
    if (next != _gridCardOpacity) {
      _gridCardOpacity = next;
      notifyListeners();
    }
    if (!persist) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('gridCardOpacity', _gridCardOpacity);
  }

  Future<void> setPanX(double value, {bool persist = true}) async {
    final next = value.clamp(-1.0, 1.0);
    if (next != _panX) {
      _panX = next;
      notifyListeners();
    }
    if (!persist) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('wallpaperPanX', _panX);
  }

  Future<void> setPanY(double value, {bool persist = true}) async {
    final next = value.clamp(-1.0, 1.0);
    if (next != _panY) {
      _panY = next;
      notifyListeners();
    }
    if (!persist) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('wallpaperPanY', _panY);
  }

  Future<void> resetPan() async {
    if (_panX == 0.0 && _panY == 0.0) return;
    _panX = 0.0;
    _panY = 0.0;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await Future.wait([
      prefs.setDouble('wallpaperPanX', 0.0),
      prefs.setDouble('wallpaperPanY', 0.0),
    ]);
  }

  Alignment get wallpaperAlignment => Alignment(
    _panX.clamp(-1.0, 1.0),
    _panY.clamp(-1.0, 1.0),
  );

  Future<void> setAppBarOpacity(double value, {bool persist = true}) async {
    final next = value.clamp(0.0, 1.0);
    if (next != _appBarOpacity) {
      _appBarOpacity = next;
      notifyListeners();
    }
    if (!persist) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('scheduleAppBarOpacity', _appBarOpacity);
  }

  Future<void> setNavBarOpacity(double value, {bool persist = true}) async {
    final next = value.clamp(0.0, 1.0);
    if (next != _navBarOpacity) {
      _navBarOpacity = next;
      notifyListeners();
    }
    if (!persist) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('scheduleNavBarOpacity', _navBarOpacity);
  }

  Future<void> setScheduleFabSize(double value, {bool persist = true}) async {
    final next = value.clamp(minScheduleFabSize, maxScheduleFabSize);
    if (next != _scheduleFabSize) {
      _scheduleFabSize = next;
      notifyListeners();
    }
    if (!persist) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('scheduleFabSize', _scheduleFabSize);
  }

  Future<void> setScheduleFabOpacity(double value, {bool persist = true}) async {
    final next = value.clamp(minScheduleFabOpacity, maxScheduleFabOpacity);
    if (next != _scheduleFabOpacity) {
      _scheduleFabOpacity = next;
      notifyListeners();
    }
    if (!persist) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('scheduleFabOpacity', _scheduleFabOpacity);
  }

  // ── Default themes ─────────────────────────────────────────

  static const Map<String, Map<String, dynamic>> defaultThemes = {
    'spring': {
      'name': '春 · 新绿',
      'icon': Icons.local_florist,
      'color': Color(0xFF4CAF50),
      'primary': Color(0xFF4CAF50),
      'secondary': Color(0xFF81C784),
      'accent': Color(0xFFFFB74D),
    },
    'summer': {
      'name': '夏 · 盛夏',
      'icon': Icons.wb_sunny,
      'color': Color(0xFFFF7043),
      'primary': Color(0xFFFF7043),
      'secondary': Color(0xFFFFB74D),
      'accent': Color(0xFF4FC3F7),
    },
    'autumn': {
      'name': '秋 · 金秋',
      'icon': Icons.park,
      'color': Color(0xFFFF8F00),
      'primary': Color(0xFFE65100),
      'secondary': Color(0xFFFF8F00),
      'accent': Color(0xFF8D6E63),
    },
    'winter': {
      'name': '冬 · 雪境',
      'icon': Icons.ac_unit,
      'color': Color(0xFF5C6BC0),
      'primary': Color(0xFF5C6BC0),
      'secondary': Color(0xFF90CAF9),
      'accent': Color(0xFFB0BEC5),
    },
    'classic_light': {
      'name': '经典白',
      'icon': Icons.light_mode,
      'color': Color(0xFF409EFF),
      'primary': Color(0xFF409EFF),
      'secondary': Color(0xFF67C23A),
      'accent': Color(0xFFE6A23C),
    },
    'classic_dark': {
      'name': '经典黑',
      'icon': Icons.dark_mode,
      'color': Color(0xFF90A4AE),
      'primary': Color(0xFF90A4AE),
      'secondary': Color(0xFF78909C),
      'accent': Color(0xFFB0BEC5),
    },
  };

  Future<void> applyDefaultTheme(String themeKey) async {
    final theme = defaultThemes[themeKey];
    if (theme == null) return;

    _applyThemeColors(themeKey);
    _activeDefaultThemeKey = themeKey;
    await _persistThemeColors(themeKey);
    notifyListeners();
  }

  void _applyThemeColors(String themeKey) {
    final theme = defaultThemes[themeKey];
    if (theme == null) return;
    _primaryColor = theme['primary'] as Color;
    _secondaryColor = theme['secondary'] as Color;
    _accentColor = theme['accent'] as Color;
    _rebuildDerivedPalette();
  }

  Future<void> _persistThemeColors(String themeKey) async {
    final prefs = await SharedPreferences.getInstance();
    await Future.wait([
      prefs.setInt('wallpaperPrimaryColor', _primaryColor.toARGB32()),
      prefs.setInt('wallpaperSecondaryColor', _secondaryColor.toARGB32()),
      prefs.setInt('wallpaperAccentColor', _accentColor.toARGB32()),
      prefs.setString('defaultThemeKey', themeKey),
    ]);
  }

  bool get hasExtractedColors =>
      _extractedPrimary != null && _wallpaperPath != null;

  bool get isUsingDefaultTheme {
    // We're using default theme if no wallpaper is set
    return _wallpaperPath == null;
  }

  Future<void> restoreWallpaperColors() async {
    if (_extractedPrimary == null || _wallpaperPath == null) return;

    _primaryColor = _extractedPrimary!;
    _secondaryColor = _extractedSecondary ?? _secondaryColor;
    _accentColor = _extractedAccent ?? _accentColor;
    _activeDefaultThemeKey = null;
    _rebuildDerivedPalette();

    notifyListeners();

    final prefs = await SharedPreferences.getInstance();
    await Future.wait([
      prefs.setInt('wallpaperPrimaryColor', _primaryColor.toARGB32()),
      prefs.setInt('wallpaperSecondaryColor', _secondaryColor.toARGB32()),
      prefs.setInt('wallpaperAccentColor', _accentColor.toARGB32()),
      prefs.remove('defaultThemeKey'),
    ]);
  }

  Future<void> _extractColors(String imagePath) async {
    try {
      final palette = await ImagePaletteExtractor.extractFromFile(imagePath);

      // Extract dominant colors - swap primary/secondary for better UI fit
      if (palette.vibrant != null) {
        _primaryColor = palette.vibrant!;
      } else if (palette.lightVibrant != null) {
        _primaryColor = palette.lightVibrant!;
      } else if (palette.dominant != null) {
        _primaryColor = palette.dominant!;
      }
      if (palette.dominant != null) {
        _secondaryColor = palette.dominant!;
      }
      if (palette.darkVibrant != null) {
        _accentColor = palette.darkVibrant!;
      } else if (palette.muted != null) {
        _accentColor = palette.muted!;
      }

      // Ensure colors have enough contrast
      _primaryColor = _adjustColorForContrast(_primaryColor);
      _secondaryColor = _adjustColorForContrast(_secondaryColor);
      _accentColor = _adjustColorForContrast(_accentColor);
      _rebuildDerivedPalette();

      // Save extracted originals (for restore-from-theme later) & regional luminances
      _extractedPrimary = _primaryColor;
      _extractedSecondary = _secondaryColor;
      _extractedAccent = _accentColor;
      _topLuminance = palette.topLuminance;
      _bodyLuminance = palette.bodyLuminance;
      _bottomLuminance = palette.bottomLuminance;
      _activeDefaultThemeKey = null;

      // Save colors
      final prefs = await SharedPreferences.getInstance();
      await Future.wait([
        prefs.setInt('wallpaperPrimaryColor', _primaryColor.toARGB32()),
        prefs.setInt('wallpaperSecondaryColor', _secondaryColor.toARGB32()),
        prefs.setInt('wallpaperAccentColor', _accentColor.toARGB32()),
        prefs.setInt('wallpaperExtractedPrimary', _primaryColor.toARGB32()),
        prefs.setInt('wallpaperExtractedSecondary', _secondaryColor.toARGB32()),
        prefs.setInt('wallpaperExtractedAccent', _accentColor.toARGB32()),
        if (_topLuminance != null)
          prefs.setDouble(_topLuminanceKey, _topLuminance!),
        if (_bodyLuminance != null)
          prefs.setDouble(_bodyLuminanceKey, _bodyLuminance!),
        if (_bottomLuminance != null)
          prefs.setDouble(_bottomLuminanceKey, _bottomLuminance!),
        prefs.remove('defaultThemeKey'),
      ]);

      notifyListeners();
    } catch (e) {
      debugPrint('Error extracting colors: $e');
    }
  }

  Color _adjustColorForContrast(Color color) {
    final luminance = color.computeLuminance();
    if (luminance < 0.2) {
      return HSLColor.fromColor(color).withLightness(0.4).toColor();
    } else if (luminance > 0.8) {
      return HSLColor.fromColor(color).withLightness(0.6).toColor();
    }
    return color;
  }

  // ── Light-mode palette ──────────────────────────────────────

  /// Bright, saturated primary for light mode (L ≈ 0.45)
  Color get lightPrimary => _lightPrimary;

  /// Slightly tinted white surface  (L ≈ 0.97)
  Color get lightSurface => _lightSurface;

  /// White card with very subtle tint
  Color get lightCard => Colors.white;

  /// White app bar
  Color get lightAppBar => Colors.white;

  // ── Dark-mode palette ───────────────────────────────────────

  /// Softer, desaturated primary for dark mode (L ≈ 0.55)
  Color get darkPrimary => _darkPrimary;

  /// Dark surface with subtle primary tint  (L ≈ 0.10)
  Color get darkSurface => _darkSurface;

  /// Slightly lighter card for dark mode (L ≈ 0.14)
  Color get darkCard => _darkCard;

  /// AppBar for dark mode (L ≈ 0.12)
  Color get darkAppBar => _darkAppBar;

  // ── Shared helpers ──────────────────────────────────────────

  Color getAdaptiveColor(BuildContext context, {bool isPrimary = true}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (isPrimary) return isDark ? darkPrimary : lightPrimary;
    return isDark ? _secondaryColor.withValues(alpha: 0.8) : _secondaryColor;
  }

  ColorScheme getColorScheme(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return ColorScheme.fromSeed(
      seedColor: isDark ? darkPrimary : lightPrimary,
      brightness: isDark ? Brightness.dark : Brightness.light,
      primary: isDark ? darkPrimary : lightPrimary,
      secondary: _secondaryColor,
      tertiary: _accentColor,
    );
  }

  Future<void> clearWallpaper() async {
    _wallpaperPath = null;
    _savedWallpaperFileName = null;
    _needsWallpaperPathPersist = false;
    _opacity = 0.3;
    _listCardOpacity = 1.0;
    _gridCardOpacity = 1.0;
    _panX = 0.0;
    _panY = 0.0;
    _applyThemeColors(defaultThemeKey);
    _activeDefaultThemeKey = defaultThemeKey;
    _extractedPrimary = null;
    _extractedSecondary = null;
    _extractedAccent = null;
    _topLuminance = null;
    _bodyLuminance = null;
    _bottomLuminance = null;

    notifyListeners();

    final prefs = await SharedPreferences.getInstance();
    await _deleteManagedWallpapers();
    await Future.wait([
      prefs.remove('wallpaperPath'),
      prefs.remove(_wallpaperFileNameKey),
      prefs.remove(_topLuminanceKey),
      prefs.remove(_bodyLuminanceKey),
      prefs.remove(_bottomLuminanceKey),
      prefs.remove('wallpaperOpacity'),
      prefs.remove('listCardOpacity'),
      prefs.remove('gridCardOpacity'),
      prefs.remove('wallpaperPanX'),
      prefs.remove('wallpaperPanY'),
      prefs.remove('wallpaperExtractedPrimary'),
      prefs.remove('wallpaperExtractedSecondary'),
      prefs.remove('wallpaperExtractedAccent'),
      prefs.setString('defaultThemeKey', defaultThemeKey),
      prefs.setInt('wallpaperPrimaryColor', _primaryColor.toARGB32()),
      prefs.setInt('wallpaperSecondaryColor', _secondaryColor.toARGB32()),
      prefs.setInt('wallpaperAccentColor', _accentColor.toARGB32()),
    ]);
  }
}
