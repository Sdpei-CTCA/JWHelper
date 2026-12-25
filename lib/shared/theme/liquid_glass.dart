import 'dart:io' show Platform;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// iOS 原生液态玻璃 PlatformView 通道标识（与 `ios/Runner/AppDelegate.swift` 一致）。
const String kNativeLiquidGlassViewType =
    'edu.sdpei.JWSystem/native_liquid_glass';
const String kNativeLiquidTabBarViewType =
    'edu.sdpei.JWSystem/native_liquid_tab_bar';
const String kNativeLiquidButtonViewType =
    'edu.sdpei.JWSystem/native_liquid_button';

/// 判断当前是否处于支持液态玻璃（Liquid Glass）视觉风格的 Apple 平台。
///
/// 通过 `Theme.of(context).platform` 判断而非直接读 `Platform.isIOS`，
/// 既保证 Android 端保持零额外开销的原生 Material 3 体验，也方便在 Widget 测试中验证。
bool isAppleLiquidGlass(BuildContext context) {
  final platform = Theme.of(context).platform;
  return platform == TargetPlatform.iOS || platform == TargetPlatform.macOS;
}

/// 仅在真实 iOS 运行时启用 `UiKitView`（桥接原生 iOS 26 `UITabBar` / `UIButton.Configuration.glass()` / `UIGlassEffect`）；
/// macOS 与桌面单元测试环境自动回退到 Flutter 渲染路径。
bool get isNativeIosLiquidGlassRuntime => !kIsWeb && Platform.isIOS;

/// 原生 iOS `UIVisualEffectView(effect: UIGlassEffect)` 封装，支持实时动态更新透明度与样式。
class _NativeLiquidGlassSurface extends StatefulWidget {
  const _NativeLiquidGlassSurface({
    required this.opacity,
    required this.isDark,
    this.borderRadius = BorderRadius.zero,
    this.tintColor,
    this.capsule = false,
    this.interactive = false,
    this.style = 'auto',
  });

  final double opacity;
  final bool isDark;
  final BorderRadius borderRadius;
  final Color? tintColor;
  final bool capsule;
  final bool interactive;
  final String style;

  @override
  State<_NativeLiquidGlassSurface> createState() =>
      _NativeLiquidGlassSurfaceState();
}

class _NativeLiquidGlassSurfaceState extends State<_NativeLiquidGlassSurface> {
  MethodChannel? _channel;
  Map<String, dynamic>? _lastSentParams;

  Map<String, dynamic> _buildParams() {
    return <String, dynamic>{
      'opacity': widget.opacity.clamp(0.0, 1.0),
      'isDark': widget.isDark,
      'style': widget.style,
      'interactive': widget.interactive,
      'capsule': widget.capsule,
      'topLeft': widget.borderRadius.topLeft.x,
      'topRight': widget.borderRadius.topRight.x,
      'bottomLeft': widget.borderRadius.bottomLeft.x,
      'bottomRight': widget.borderRadius.bottomRight.x,
      if (widget.tintColor != null) 'tintArgb': widget.tintColor!.toARGB32(),
    };
  }

  void _syncToNative() {
    final channel = _channel;
    if (channel == null) return;
    final params = _buildParams();
    if (mapEquals(params, _lastSentParams)) return;
    _lastSentParams = params;
    channel.invokeMethod<void>('update', params).catchError((_) {});
  }

  @override
  void didUpdateWidget(covariant _NativeLiquidGlassSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncToNative();
  }

  @override
  Widget build(BuildContext context) {
    final creationParams = _buildParams();
    return IgnorePointer(
      child: UiKitView(
        viewType: kNativeLiquidGlassViewType,
        layoutDirection: TextDirection.ltr,
        creationParams: creationParams,
        creationParamsCodec: const StandardMessageCodec(),
        onPlatformViewCreated: (int viewId) {
          _channel = MethodChannel('${kNativeLiquidGlassViewType}_$viewId');
          _lastSentParams = creationParams;
          _syncToNative();
        },
      ),
    );
  }
}

/// 真正的原生 iOS 26 `UIButton.Configuration.glass()` / `.prominentGlass()` / `.clearGlass()` 按钮。
class NativeLiquidGlassButton extends StatefulWidget {
  const NativeLiquidGlassButton({
    super.key,
    required this.symbol,
    required this.onTap,
    this.title = '',
    this.iconSize = 18.0,
    this.prominent = false,
    this.clearStyle = false,
    this.tintColor,
    this.foregroundColor,
  });

  final String symbol;
  final VoidCallback onTap;
  final String title;
  final double iconSize;
  final bool prominent;
  final bool clearStyle;
  final Color? tintColor;
  final Color? foregroundColor;

  @override
  State<NativeLiquidGlassButton> createState() =>
      _NativeLiquidGlassButtonState();
}

class _NativeLiquidGlassButtonState extends State<NativeLiquidGlassButton> {
  MethodChannel? _channel;
  Map<String, dynamic>? _lastSentParams;

  Map<String, dynamic> _buildParams(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return <String, dynamic>{
      'isDark': isDark,
      'title': widget.title,
      'symbol': widget.symbol,
      'iconSize': widget.iconSize,
      'prominent': widget.prominent,
      'clearStyle': widget.clearStyle,
      if (widget.tintColor != null) 'tintArgb': widget.tintColor!.toARGB32(),
      if (widget.foregroundColor != null)
        'foregroundArgb': widget.foregroundColor!.toARGB32(),
    };
  }

  void _syncToNative() {
    final channel = _channel;
    if (channel == null || !mounted) return;
    final params = _buildParams(context);
    if (mapEquals(params, _lastSentParams)) return;
    _lastSentParams = params;
    channel.invokeMethod<void>('update', params).catchError((_) {});
  }

  @override
  void didUpdateWidget(covariant NativeLiquidGlassButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncToNative();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncToNative();
  }

  @override
  void dispose() {
    _channel?.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final creationParams = _buildParams(context);
    return UiKitView(
      viewType: kNativeLiquidButtonViewType,
      layoutDirection: TextDirection.ltr,
      creationParams: creationParams,
      creationParamsCodec: const StandardMessageCodec(),
      onPlatformViewCreated: (int viewId) {
        final ch = MethodChannel('${kNativeLiquidButtonViewType}_$viewId');
        ch.setMethodCallHandler((call) async {
          if (call.method == 'onTap' && mounted) {
            widget.onTap();
          }
        });
        _channel = ch;
        _lastSentParams = creationParams;
        _syncToNative();
      },
    );
  }
}

/// iOS 26 液态玻璃（Liquid Glass）通用折射容器。
///
/// - 在真机 iOS 上使用纯净原生 `UIVisualEffectView(effect: UIGlassEffect)` + `UICornerConfiguration`
///   （默认 `tintColor = nil`，彻底保留系统原生液态玻璃光学折射与高光，绝不覆盖厚重乳白/灰雾）；
/// - 避免对 `UiKitView` 施加外部 Flutter `ClipRRect`/`Opacity` 裁切；
/// - 在 macOS 与测试环境下使用 Flutter `BackdropFilter` 轻量回退。
class LiquidGlassContainer extends StatelessWidget {
  const LiquidGlassContainer({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(24)),
    this.blurSigma = 24,
    this.padding,
    this.margin,
    this.tintColor,
    this.tintAlpha,
    this.opacity = 1.0,
    this.showShadow = true,
    this.capsule = false,
    this.interactive = false,
    this.glassStyle = 'auto',
  });

  final Widget child;
  final BorderRadius borderRadius;
  final double blurSigma;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final Color? tintColor;
  final double? tintAlpha;
  final double opacity;
  final bool showShadow;
  final bool capsule;
  final bool interactive;
  final String glassStyle;

  @override
  Widget build(BuildContext context) {
    final clampedOpacity = opacity.clamp(0.0, 1.0);
    if (clampedOpacity <= 0.005) {
      return Container(
        margin: margin,
        padding: padding,
        child: child,
      );
    }

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    if (isNativeIosLiquidGlassRuntime) {
      // 遵循 Apple iOS 26 液态玻璃规范：默认不加不透明底色，仅在明确传入彩色 tint 时轻度着染。
      final Color? nativeTint = tintColor?.withValues(
        alpha: ((tintAlpha ?? 0.22) * clampedOpacity).clamp(0.0, 0.45),
      );
      return Container(
        margin: margin,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: _NativeLiquidGlassSurface(
                opacity: clampedOpacity,
                isDark: isDark,
                borderRadius: borderRadius,
                tintColor: nativeTint,
                capsule: capsule,
                interactive: interactive,
                style: glassStyle,
              ),
            ),
            Padding(
              padding: padding ?? EdgeInsets.zero,
              child: child,
            ),
          ],
        ),
      );
    }

    final baseTint =
        tintColor ?? (isDark ? const Color(0xFF1B202A) : Colors.white);
    final resolvedAlpha =
        ((tintAlpha ?? (isDark ? 0.56 : 0.62)) * clampedOpacity)
            .clamp(0.0, 1.0);
    final effectiveBlur = blurSigma * clampedOpacity;

    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.22 * clampedOpacity)
        : Colors.white.withValues(alpha: 0.78 * clampedOpacity);

    final sheenTop = isDark
        ? Colors.white.withValues(alpha: 0.14 * clampedOpacity)
        : Colors.white.withValues(alpha: 0.55 * clampedOpacity);
    final sheenMid = isDark
        ? Colors.white.withValues(alpha: 0.02 * clampedOpacity)
        : Colors.white.withValues(alpha: 0.08 * clampedOpacity);
    final sheenBottom = isDark
        ? Colors.black.withValues(alpha: 0.12 * clampedOpacity)
        : theme.colorScheme.primary.withValues(alpha: 0.05 * clampedOpacity);

    return Container(
      margin: margin,
      decoration: showShadow
          ? BoxDecoration(
              borderRadius: borderRadius,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(
                    alpha: (isDark ? 0.34 : 0.10) * clampedOpacity,
                  ),
                  blurRadius: 24,
                  spreadRadius: -4,
                  offset: const Offset(0, 10),
                ),
                BoxShadow(
                  color: Colors.black.withValues(
                    alpha: (isDark ? 0.16 : 0.04) * clampedOpacity,
                  ),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            )
          : null,
      child: ClipRRect(
        borderRadius: borderRadius,
        child: BackdropFilter(
          filter: ImageFilter.blur(
            sigmaX: effectiveBlur,
            sigmaY: effectiveBlur,
          ),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              borderRadius: borderRadius,
              color: baseTint.withValues(alpha: resolvedAlpha),
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [sheenTop, sheenMid, sheenBottom],
                stops: const [0.0, 0.45, 1.0],
              ),
              border: Border.all(color: borderColor, width: 0.85),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// iOS 26 液态玻璃顶栏背景（用于 `AppBar.flexibleSpace`）。
///
/// 完整响应外观设置中的「标题栏不透明度」（0%–100%）：
/// - `0%`：完全透明，不渲染任何玻璃层与底边框，课表壁纸 100% 清晰透出；
/// - `1%–49%`：纯净 `UIGlassEffect(style: .clear)` 高通透液态玻璃（无厚重底色）；
/// - `50%–89%`：纯净 `UIGlassEffect(style: .regular)` 标准液态玻璃；
/// - `90%–100%`：标准液态玻璃叠加轻柔着染，兼顾清晰度与层次感。
class LiquidGlassAppBarBackground extends StatelessWidget {
  const LiquidGlassAppBarBackground({
    super.key,
    this.opacity = 1.0,
  });

  final double opacity;

  @override
  Widget build(BuildContext context) {
    final clamped = opacity.clamp(0.0, 1.0);
    if (clamped <= 0.005) {
      return const SizedBox.shrink();
    }

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final baseColor = theme.appBarTheme.backgroundColor ??
        (isDark ? const Color(0xFF161A22) : Colors.white);

    if (isNativeIosLiquidGlassRuntime) {
      // 保留纯净原生液态玻璃质感：85% 以下不叠加遮挡性底色，仅在高不透明度时温和增加底色权重
      final Color? tint = clamped < 0.85
          ? null
          : baseColor.withValues(
              alpha: ((clamped - 0.85) / 0.15 * (isDark ? 0.36 : 0.42))
                  .clamp(0.0, 0.45),
            );
      return _NativeLiquidGlassSurface(
        opacity: clamped,
        isDark: isDark,
        style: 'auto',
        tintColor: tint,
      );
    }

    final sigma = 22.0 * clamped;
    final alpha = (isDark ? 0.72 : 0.82) * clamped;

    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        child: Container(
          decoration: BoxDecoration(
            color: baseColor.withValues(alpha: alpha),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.white
                    .withValues(alpha: (isDark ? 0.09 : 0.34) * clamped),
                Colors.transparent,
              ],
            ),
            border: Border(
              bottom: BorderSide(
                color: (isDark ? Colors.white : Colors.black)
                    .withValues(alpha: (isDark ? 0.14 : 0.08) * clamped),
                width: 0.6,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class LiquidGlassNavItem {
  const LiquidGlassNavItem({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    this.sfSymbol = 'circle',
    this.selectedSfSymbol,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final String sfSymbol;
  final String? selectedSfSymbol;
}

/// 真正的原生 iOS 26 `UITabBar` 平台视图封装（带双向同步与原生 SF Symbols）。
class _NativeLiquidTabBar extends StatefulWidget {
  const _NativeLiquidTabBar({
    required this.selectedIndex,
    required this.items,
    required this.onDestinationSelected,
    required this.opacity,
  });

  final int selectedIndex;
  final List<LiquidGlassNavItem> items;
  final ValueChanged<int> onDestinationSelected;
  final double opacity;

  @override
  State<_NativeLiquidTabBar> createState() => _NativeLiquidTabBarState();
}

class _NativeLiquidTabBarState extends State<_NativeLiquidTabBar> {
  MethodChannel? _channel;
  Map<String, dynamic>? _lastSentParams;

  Map<String, dynamic> _buildParams(BuildContext context) {
    final theme = Theme.of(context);
    return <String, dynamic>{
      'selectedIndex': widget.selectedIndex,
      'isDark': theme.brightness == Brightness.dark,
      'tintArgb': theme.colorScheme.primary.toARGB32(),
      'opacity': widget.opacity.clamp(0.0, 1.0),
      'items': widget.items
          .map(
            (e) => <String, dynamic>{
              'label': e.label,
              'symbol': e.sfSymbol,
              'selectedSymbol': e.selectedSfSymbol ?? e.sfSymbol,
            },
          )
          .toList(growable: false),
    };
  }

  void _syncToNative() {
    final channel = _channel;
    if (channel == null || !mounted) return;
    final params = _buildParams(context);
    if (_sameParams(params, _lastSentParams)) return;
    _lastSentParams = params;
    channel.invokeMethod<void>('update', params).catchError((_) {});
  }

  bool _sameParams(Map<String, dynamic> a, Map<String, dynamic>? b) {
    if (b == null) return false;
    return a['selectedIndex'] == b['selectedIndex'] &&
        a['isDark'] == b['isDark'] &&
        a['tintArgb'] == b['tintArgb'] &&
        a['opacity'] == b['opacity'] &&
        (a['items'] as List).length == (b['items'] as List).length;
  }

  @override
  void didUpdateWidget(covariant _NativeLiquidTabBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncToNative();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncToNative();
  }

  @override
  void dispose() {
    _channel?.setMethodCallHandler(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final creationParams = _buildParams(context);
    // 为原生 iOS 26 悬浮液态玻璃 UITabBar 预留标准高度与底部安全区
    final totalHeight = 64.0 + (bottomInset > 0 ? bottomInset : 12.0);

    return SizedBox(
      height: totalHeight,
      width: double.infinity,
      child: UiKitView(
        viewType: kNativeLiquidTabBarViewType,
        layoutDirection: TextDirection.ltr,
        creationParams: creationParams,
        creationParamsCodec: const StandardMessageCodec(),
        onPlatformViewCreated: (int viewId) {
          final ch = MethodChannel('${kNativeLiquidTabBarViewType}_$viewId');
          ch.setMethodCallHandler((call) async {
            if (call.method == 'onTabSelected' && mounted) {
              final args = call.arguments;
              final index = args is Map ? (args['index'] as int?) : null;
              if (index != null &&
                  index >= 0 &&
                  index < widget.items.length &&
                  index != widget.selectedIndex) {
                widget.onDestinationSelected(index);
              }
            }
          });
          _channel = ch;
          _lastSentParams = creationParams;
          _syncToNative();
        },
      ),
    );
  }
}

/// iOS 26 悬浮液态玻璃底部导航栏：
///
/// - 在真机 iOS 上直接挂载真正的原生 UIKit `UITabBar`（iOS 26 原生悬浮液态玻璃胶囊、
///   原生 SF Symbols 与跟手液态折射放大透镜）；
/// - 在 macOS 与单元测试环境下平滑回退至 Flutter 渲染路径。
class LiquidGlassFloatingNavBar extends StatelessWidget {
  const LiquidGlassFloatingNavBar({
    super.key,
    required this.selectedIndex,
    required this.items,
    required this.onDestinationSelected,
    this.opacity = 1.0,
  });

  final int selectedIndex;
  final List<LiquidGlassNavItem> items;
  final ValueChanged<int> onDestinationSelected;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    if (isNativeIosLiquidGlassRuntime) {
      return _NativeLiquidTabBar(
        selectedIndex: selectedIndex,
        items: items,
        onDestinationSelected: onDestinationSelected,
        opacity: opacity,
      );
    }

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final primary = theme.colorScheme.primary;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final count = items.length;
    final alignX = count <= 1 ? 0.0 : -1.0 + (2.0 * selectedIndex / (count - 1));
    final clampedOpacity = opacity.clamp(0.0, 1.0);

    return SafeArea(
      top: false,
      bottom: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          0,
          16,
          bottomInset > 0 ? bottomInset + 4 : 12,
        ),
        child: LiquidGlassContainer(
          borderRadius: BorderRadius.circular(32),
          blurSigma: 26,
          opacity: clampedOpacity,
          capsule: true,
          interactive: true,
          tintAlpha: isDark ? 0.54 : 0.64,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          child: SizedBox(
            height: 54,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final itemWidth = constraints.maxWidth / count;
                return Stack(
                  children: [
                    AnimatedAlign(
                      duration: const Duration(milliseconds: 280),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment(alignX, 0),
                      child: Container(
                        width: itemWidth,
                        height: 50,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(26),
                          color: primary.withValues(alpha: isDark ? 0.24 : 0.14),
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.white
                                  .withValues(alpha: isDark ? 0.18 : 0.55),
                              primary.withValues(alpha: isDark ? 0.22 : 0.12),
                            ],
                          ),
                          border: Border.all(
                            color: Colors.white
                                .withValues(alpha: isDark ? 0.20 : 0.72),
                            width: 0.75,
                          ),
                        ),
                      ),
                    ),
                    Row(
                      children: List.generate(count, (index) {
                        final item = items[index];
                        final selected = index == selectedIndex;
                        final fgColor = selected
                            ? primary
                            : theme.colorScheme.onSurface
                                .withValues(alpha: isDark ? 0.78 : 0.68);
                        return Expanded(
                          child: Semantics(
                            selected: selected,
                            button: true,
                            label: item.label,
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () {
                                if (index != selectedIndex) {
                                  HapticFeedback.selectionClick();
                                }
                                onDestinationSelected(index);
                              },
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  AnimatedScale(
                                    scale: selected ? 1.1 : 1.0,
                                    duration: const Duration(milliseconds: 200),
                                    curve: Curves.easeOutBack,
                                    child: Icon(
                                      selected ? item.selectedIcon : item.icon,
                                      size: 22,
                                      color: fgColor,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    item.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: selected
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: fgColor,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
