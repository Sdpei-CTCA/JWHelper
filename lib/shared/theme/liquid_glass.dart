import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 判断当前是否处于支持液态玻璃（Liquid Glass）视觉风格的 Apple 平台。
///
/// 通过 `Theme.of(context).platform` 判断而非直接读 `Platform.isIOS`，
/// 既保证 Android 端保持零额外模糊开销的原生 Material 3 体验，也方便在 Widget 测试中验证。
bool isAppleLiquidGlass(BuildContext context) {
  final platform = Theme.of(context).platform;
  return platform == TargetPlatform.iOS || platform == TargetPlatform.macOS;
}

/// iOS 26 液态玻璃（Liquid Glass）通用折射容器。
///
/// 组合真实背景高斯模糊（`BackdropFilter`）、高光折射顶面渐变、0.8px 镜面高光描边
/// 与轻盈环境阴影，在 iOS Metal/Impeller 引擎下可流畅维持 120Hz 渲染，且零第三方依赖。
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
    this.showShadow = true,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final double blurSigma;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final Color? tintColor;
  final double? tintAlpha;
  final bool showShadow;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final baseTint = tintColor ?? (isDark ? const Color(0xFF1B202A) : Colors.white);
    final resolvedAlpha = tintAlpha ?? (isDark ? 0.56 : 0.62);

    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.22)
        : Colors.white.withValues(alpha: 0.78);

    final sheenTop = isDark
        ? Colors.white.withValues(alpha: 0.14)
        : Colors.white.withValues(alpha: 0.55);
    final sheenMid = isDark
        ? Colors.white.withValues(alpha: 0.02)
        : Colors.white.withValues(alpha: 0.08);
    final sheenBottom = isDark
        ? Colors.black.withValues(alpha: 0.12)
        : theme.colorScheme.primary.withValues(alpha: 0.05);

    return Container(
      margin: margin,
      decoration: showShadow
          ? BoxDecoration(
              borderRadius: borderRadius,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.34 : 0.10),
                  blurRadius: 24,
                  spreadRadius: -4,
                  offset: const Offset(0, 10),
                ),
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.16 : 0.04),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            )
          : null,
      child: ClipRRect(
        borderRadius: borderRadius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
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

/// iOS 26 液态玻璃顶栏磨砂背景（用于 `AppBar.flexibleSpace`）。
class LiquidGlassAppBarBackground extends StatelessWidget {
  const LiquidGlassAppBarBackground({
    super.key,
    this.opacity = 1.0,
  });

  final double opacity;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final clamped = opacity.clamp(0.0, 1.0);
    final sigma = 22.0 * (0.35 + 0.65 * clamped);
    final baseColor = isDark ? const Color(0xFF161A22) : Colors.white;
    final alpha = (isDark ? 0.52 : 0.66) * clamped;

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
                Colors.white.withValues(alpha: (isDark ? 0.09 : 0.38) * clamped),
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
/// 液态玻璃折射透镜胶囊（`AnimatedAlign`）与轻触觉反馈。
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
    final clampedOpacity = opacity.clamp(0.25, 1.0);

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
          tintAlpha: (isDark ? 0.54 : 0.64) * clampedOpacity,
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
                              Colors.white.withValues(alpha: isDark ? 0.18 : 0.55),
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
                                .withValues(alpha: isDark ? 0.72 : 0.62);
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
