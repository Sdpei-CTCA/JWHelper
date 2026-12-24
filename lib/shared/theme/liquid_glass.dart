import 'dart:io' show Platform;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// iOS 原生液态玻璃 PlatformView 通道标识（与 `ios/Runner/AppDelegate.swift` 一致）。
const String kNativeLiquidGlassViewType =
    'edu.sdpei.JWSystem/native_liquid_glass';

/// 判断当前是否处于支持液态玻璃（Liquid Glass）视觉风格的 Apple 平台。
///
/// 通过 `Theme.of(context).platform` 判断而非直接读 `Platform.isIOS`，
/// 既保证 Android 端保持零额外模糊开销的原生 Material 3 体验，也方便在 Widget 测试中验证。
bool isAppleLiquidGlass(BuildContext context) {
  final platform = Theme.of(context).platform;
  return platform == TargetPlatform.iOS || platform == TargetPlatform.macOS;
}

/// 仅在真实 iOS 运行时启用 `UiKitView`（桥接原生 iOS 26 `UIGlassEffect` / UIKit 材质）；
/// macOS 与桌面单元测试环境自动回退到 Flutter 渲染路径。
bool get _useNativeIosGlass => !kIsWeb && Platform.isIOS;

/// 原生 iOS `UIVisualEffectView(effect: UIGlassEffect)` 封装，支持实时动态更新透明度与样式。
class _NativeLiquidGlassSurface extends StatefulWidget {
  const _NativeLiquidGlassSurface({
    required this.opacity,
    required this.isDark,
    this.borderRadius = BorderRadius.zero,
    this.tintColor,
    this.capsule = false,
    this.interactive = false,
    this.style = 'regular',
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
          // 视图创建期间若属性已更新，立即同步最新状态。
          _syncToNative();
        },
      ),
    );
  }
}

/// iOS 26 液态玻璃（Liquid Glass）通用折射容器。
///
/// - 在真机 iOS 上使用原生 `UIVisualEffectView(effect: UIGlassEffect)` + `UICornerConfiguration`
///   （iOS 26+ 为真正系统级液态玻璃折射与高光，iOS 15–18 自动回退系统原生 `UIBlurEffect`）；
/// - 避免对 `UiKitView` 施加外部 Flutter `ClipRRect`/`Opacity` 裁切，由原生视图直接管理圆角与透明度；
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

    if (_useNativeIosGlass) {
      // 按不透明度在 .clear（低不透明度高通透）与 .regular（中高不透明度）间平滑过渡，
      // 同时通过 tintColor 浓度体现细粒度调节，不触碰 UIVisualEffectView.alpha。
      final tintBase =
          tintColor ?? (isDark ? const Color(0xFF161A22) : Colors.white);
      final mappedTintAlpha = tintColor != null
          ? ((tintAlpha ?? 0.35) * clampedOpacity).clamp(0.0, 0.92)
          : (clampedOpacity < 0.25
              ? 0.0
              : ((clampedOpacity - 0.25) / 0.75 * (isDark ? 0.62 : 0.68))
                  .clamp(0.0, 0.85));
      final nativeTint =
          mappedTintAlpha > 0.01 ? tintBase.withValues(alpha: mappedTintAlpha) : null;
      return Container(
        margin: margin,
        decoration: showShadow
            ? BoxDecoration(
                borderRadius: borderRadius,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(
                      alpha: (isDark ? 0.26 : 0.08) * clampedOpacity,
                    ),
                    blurRadius: 20,
                    spreadRadius: -4,
                    offset: const Offset(0, 8),
                  ),
                ],
              )
            : null,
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
/// - `0%` 时完全透明，不渲染任何玻璃层与底边框，课表壁纸清晰透出；
/// - `1%–100%` 线性平滑过渡原生液态玻璃不透明度与着色浓度。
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

    if (_useNativeIosGlass) {
      // 0% 已提前返回 SizedBox.shrink()；
      // 1%–49% 采用高通透 UIGlassEffect(.clear)，50%–100% 采用 UIGlassEffect(.regular)，
      // 并随滑块线性增强 tintColor 浓度（0.0 → 0.86），让设置中的透明度调节清晰可见。
      final tintAlpha = clamped < 0.20
          ? 0.0
          : (((clamped - 0.20) / 0.80) * (isDark ? 0.84 : 0.88)).clamp(0.0, 0.92);
      return Stack(
        fit: StackFit.expand,
        children: [
          _NativeLiquidGlassSurface(
            opacity: clamped,
            isDark: isDark,
            style: 'auto',
            tintColor: tintAlpha > 0.01
                ? baseColor.withValues(alpha: tintAlpha)
                : null,
          ),
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: (isDark ? Colors.white : Colors.black)
                        .withValues(alpha: (isDark ? 0.14 : 0.08) * clamped),
                    width: 0.5,
                  ),
                ),
              ),
            ),
          ),
        ],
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
  });

  final IconData icon;
  final IconData selectedIcon;
  final String label;
}

/// iOS 26 悬浮液态玻璃底部导航胶囊栏：
///
/// 悬浮于页面内容之上（搭配 `Scaffold(extendBody: true)`），选中态带有一枚平滑滑动的
/// 液态玻璃折射透镜胶囊（`AnimatedAlign`）与轻触觉反馈，并支持 0%–100% 透明度调节。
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
                    // 滑动液态玻璃透镜选中胶囊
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
