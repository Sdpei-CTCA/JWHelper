import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:JWHelper/shared/theme/liquid_glass.dart';
import 'package:JWHelper/shared/theme/wallpaper_provider.dart';

class ScheduleMoreAction {
  const ScheduleMoreAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.accentColor,
    this.sfSymbol = 'sparkles',
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? accentColor;
  final String sfSymbol;
}

/// 课表右下角半透明「更多功能」悬浮按钮。
///
/// 点击后以按钮自身为圆心，朝**左上方**扇形弹出功能菜单，支持在外观自定义中调节大小与不透明度。
class ScheduleMoreFab extends StatefulWidget {
  const ScheduleMoreFab({
    super.key,
    required this.actions,
    this.visible = true,
  });

  final List<ScheduleMoreAction> actions;
  final bool visible;

  /// 计算第 [index] 项（共 [count] 项）向左上方扇形展开时的极角（弧度）。
  ///
  /// 约定 `0` 指向正左、`π/2` 指向正上，因此 `dx = -r * cos(θ)`、`dy = -r * sin(θ)`
  /// 均严格落在左上方象限内。
  static double radialAngle(int index, int count) {
    if (count <= 1) return math.pi / 4; // 45° 正左上
    if (count == 2) {
      return index == 0 ? (24 * math.pi / 180) : (66 * math.pi / 180);
    }
    const startDeg = 12.0;
    const endDeg = 78.0;
    final deg = startDeg + (endDeg - startDeg) * (index / (count - 1));
    return deg * math.pi / 180;
  }

  @override
  State<ScheduleMoreFab> createState() => _ScheduleMoreFabState();
}

class _ScheduleMoreFabState extends State<ScheduleMoreFab>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _expandAnim;
  late final Animation<double> _fadeAnim;
  bool _isOpen = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
      reverseDuration: const Duration(milliseconds: 190),
    );
    _expandAnim = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutBack,
      reverseCurve: Curves.easeInCubic,
    );
    _fadeAnim = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOut,
      reverseCurve: Curves.easeIn,
    );
  }

  @override
  void didUpdateWidget(covariant ScheduleMoreFab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.visible && _isOpen) {
      _close();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _toggle() {
    if (_isOpen) {
      _close();
    } else {
      HapticFeedback.selectionClick();
      setState(() => _isOpen = true);
      _controller.forward();
    }
  }

  void _close() {
    if (!_isOpen) return;
    setState(() => _isOpen = false);
    _controller.reverse();
  }

  void _handleActionTap(ScheduleMoreAction action) {
    HapticFeedback.lightImpact();
    _close();
    action.onTap();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.visible || widget.actions.isEmpty) {
      return const SizedBox.shrink();
    }

    final fabStyle = context
        .select<WallpaperProvider, ({double size, double opacity})>((w) => (
              size: w.scheduleFabSize,
              opacity: w.scheduleFabOpacity,
            ));

    final theme = Theme.of(context);
    final isGlass = isAppleLiquidGlass(context);
    final isDark = theme.brightness == Brightness.dark;
    final bottomPadding = MediaQuery.paddingOf(context).bottom;
    const rightMargin = 16.0;
    final bottomMargin = bottomPadding + 16.0;
    final fabSize = fabStyle.size;
    final radius = (fabSize * 0.5) + 74.0;

    return Positioned.fill(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final isExpandedOrAnimating = _controller.value > 0.001;
          final effectiveMainOpacity = _isOpen
              ? 1.0
              : fabStyle.opacity +
                  (1.0 - fabStyle.opacity) * _fadeAnim.value;

          return Stack(
            clipBehavior: Clip.none,
            children: [
              // 展开时的透明点击遮罩，点击空白处收起
              if (isExpandedOrAnimating)
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _close,
                    child: ColoredBox(
                      color: Colors.black
                          .withValues(alpha: 0.14 * _fadeAnim.value),
                    ),
                  ),
                ),

              // 朝左上方扇形弹出的功能项（以主按钮中心为圆心）
              if (isExpandedOrAnimating)
                for (var i = 0; i < widget.actions.length; i++)
                  _buildRadialItem(
                    context: context,
                    action: widget.actions[i],
                    index: i,
                    total: widget.actions.length,
                    fabSize: fabSize,
                    rightMargin: rightMargin,
                    bottomMargin: bottomMargin,
                    radius: radius,
                    isGlass: isGlass,
                    isDark: isDark,
                  ),

              // 右下角主悬浮按钮（iOS 原生液态玻璃直接传 opacity，避免外层 Flutter Opacity 破坏折射）
              Positioned(
                right: rightMargin,
                bottom: bottomMargin,
                child: isGlass
                    ? _buildMainButton(
                        context: context,
                        size: fabSize,
                        isGlass: true,
                        isDark: isDark,
                        opacity: effectiveMainOpacity.clamp(0.15, 1.0),
                      )
                    : Opacity(
                        opacity: effectiveMainOpacity.clamp(0.15, 1.0),
                        child: _buildMainButton(
                          context: context,
                          size: fabSize,
                          isGlass: false,
                          isDark: isDark,
                          opacity: 1.0,
                        ),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildRadialItem({
    required BuildContext context,
    required ScheduleMoreAction action,
    required int index,
    required int total,
    required double fabSize,
    required double rightMargin,
    required double bottomMargin,
    required double radius,
    required bool isGlass,
    required bool isDark,
  }) {
    final theme = Theme.of(context);
    final angle = ScheduleMoreFab.radialAngle(index, total);
    final t = _expandAnim.value;
    final fade = _fadeAnim.value.clamp(0.0, 1.0);
    final scale = (0.55 + 0.45 * t).clamp(0.0, 1.15);

    // 以主按钮圆心为基准，向左上方（dx < 0, dy < 0）展开
    final centerFromRight = rightMargin + fabSize / 2;
    final centerFromBottom = bottomMargin + fabSize / 2;
    final distance = radius * t;
    final itemCenterFromRight = centerFromRight + distance * math.cos(angle);
    final itemCenterFromBottom = centerFromBottom + distance * math.sin(angle);

    const pillHeight = 42.0;
    final accent = action.accentColor ?? theme.colorScheme.primary;

    final pillContent = Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 12, 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: isDark ? 0.28 : 0.14),
              shape: BoxShape.circle,
            ),
            child: Icon(action.icon, size: 17, color: accent),
          ),
          const SizedBox(width: 8),
          Text(
            action.label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: theme.colorScheme.onSurface,
            ),
          ),
        ],
      ),
    );

    final Widget pill;
    if (isGlass && isNativeIosLiquidGlassRuntime) {
      // 真机 iOS 26 直接使用原生 UIButton.Configuration.glass() 胶囊按钮
      pill = SizedBox(
        height: 44,
        width: (action.label.length * 14.5 + 62).clamp(112.0, 220.0),
        child: NativeLiquidGlassButton(
          symbol: action.sfSymbol,
          title: action.label,
          iconSize: 16,
          foregroundColor: accent,
          onTap: () => _handleActionTap(action),
        ),
      );
    } else if (isGlass) {
      pill = LiquidGlassContainer(
        borderRadius: BorderRadius.circular(22),
        blurSigma: 20,
        capsule: true,
        interactive: true,
        tintAlpha: isDark ? 0.72 : 0.84,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(22),
            onTap: () => _handleActionTap(action),
            child: pillContent,
          ),
        ),
      );
    } else {
      pill = Material(
        color: theme.colorScheme.surface.withValues(alpha: isDark ? 0.94 : 0.96),
        elevation: 4,
        shadowColor: Colors.black.withValues(alpha: 0.18),
        shape: StadiumBorder(
          side: BorderSide(
            color: accent.withValues(alpha: 0.22),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _handleActionTap(action),
          child: pillContent,
        ),
      );
    }

    return Positioned(
      // 让图标端对齐圆弧位置，文字自然位于图标左侧/内部且绝不超出右边界
      right: (itemCenterFromRight - 22).clamp(12.0, double.infinity),
      bottom: itemCenterFromBottom - pillHeight / 2,
      child: Opacity(
        opacity: fade,
        child: Transform.scale(
          scale: scale,
          alignment: Alignment.bottomRight,
          child: pill,
        ),
      ),
    );
  }

  Widget _buildMainButton({
    required BuildContext context,
    required double size,
    required bool isGlass,
    required bool isDark,
    required double opacity,
  }) {
    final theme = Theme.of(context);
    final iconSize = (size * 0.44).clamp(16.0, 28.0);
    final iconColor = _isOpen
        ? theme.colorScheme.onPrimary
        : theme.colorScheme.onPrimaryContainer;

    final iconWidget = AnimatedSwitcher(
      duration: const Duration(milliseconds: 200),
      transitionBuilder: (child, anim) => RotationTransition(
        turns: Tween<double>(begin: 0.75, end: 1.0).animate(anim),
        child: FadeTransition(opacity: anim, child: child),
      ),
      child: Icon(
        _isOpen ? Icons.close_rounded : Icons.apps_rounded,
        key: ValueKey<bool>(_isOpen),
        size: iconSize,
        color: iconColor,
      ),
    );

    if (isGlass && isNativeIosLiquidGlassRuntime) {
      // 真机 iOS 26 直接使用原生 UIButton.Configuration.glass() / .clearGlass() / .prominentGlass()
      return Semantics(
        button: true,
        label: _isOpen ? '收起更多功能' : '展开更多功能',
        child: SizedBox(
          width: size,
          height: size,
          child: NativeLiquidGlassButton(
            symbol: _isOpen ? 'xmark' : 'square.grid.2x2.fill',
            iconSize: iconSize,
            prominent: _isOpen,
            clearStyle: !_isOpen && opacity < 0.55,
            tintColor: _isOpen ? theme.colorScheme.primary : null,
            foregroundColor: _isOpen
                ? theme.colorScheme.onPrimary
                : theme.colorScheme.primary,
            onTap: _toggle,
          ),
        ),
      );
    }

    if (isGlass) {
      return Semantics(
        button: true,
        label: _isOpen ? '收起更多功能' : '展开更多功能',
        child: LiquidGlassContainer(
          borderRadius: BorderRadius.circular(size / 2),
          blurSigma: 20,
          opacity: opacity,
          capsule: true,
          interactive: true,
          tintColor: _isOpen ? theme.colorScheme.primary : null,
          tintAlpha: _isOpen ? 0.85 : (isDark ? 0.55 : 0.65),
          child: SizedBox(
            width: size,
            height: size,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: _toggle,
                child: Center(child: iconWidget),
              ),
            ),
          ),
        ),
      );
    }

    return Semantics(
      button: true,
      label: _isOpen ? '收起更多功能' : '展开更多功能',
      child: Material(
        color: _isOpen
            ? theme.colorScheme.primary
            : theme.colorScheme.primaryContainer,
        elevation: _isOpen ? 6 : 3,
        shadowColor: Colors.black.withValues(alpha: 0.22),
        shape: CircleBorder(
          side: BorderSide(
            color: theme.colorScheme.primary.withValues(alpha: 0.25),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _toggle,
          child: SizedBox(
            width: size,
            height: size,
            child: Center(child: iconWidget),
          ),
        ),
      ),
    );
  }
}
