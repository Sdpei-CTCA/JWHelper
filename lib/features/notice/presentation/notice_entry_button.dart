import 'package:flutter/material.dart';
import 'package:JWHelper/features/notice/presentation/notice_entry_style.dart';
import 'package:JWHelper/shared/motion/app_motion.dart';
import 'package:JWHelper/shared/theme/liquid_glass.dart';

/// 首页标题栏的通知入口。
///
/// 两种形态：只有铃铛，或「铃铛 + 公告」的胶囊。抽成独立组件是为了让
/// 「课表外观自定义」里能直接复用同一个控件做预览，避免两处样式走偏。
class NoticeEntryButton extends StatelessWidget {
  const NoticeEntryButton({
    super.key,
    required this.unread,
    required this.mode,
    required this.fill,
    required this.onTap,
    this.compact = false,
  });

  final int unread;
  final NoticeEntryMode mode;
  final NoticeEntryFill fill;
  final VoidCallback? onTap;

  /// 预览用的小号尺寸。
  final bool compact;

  String get _tooltip => unread > 0 ? '通知公告（$unread 条未读）' : '通知公告';

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final solid = mode == NoticeEntryMode.capsule && fill == NoticeEntryFill.solid;

    Widget bell({required Color color, required double size}) {
      return Badge(
        isLabelVisible: unread > 0,
        backgroundColor: solid ? Colors.white : null,
        textColor: solid ? scheme.primary : null,
        label: AnimatedSwitcher(
          duration: AppMotion.fast,
          transitionBuilder: (child, anim) => ScaleTransition(
            scale: anim,
            child: FadeTransition(opacity: anim, child: child),
          ),
          child: Text(
            unread > 99 ? '99+' : '$unread',
            key: ValueKey<int>(unread),
          ),
        ),
        child: Icon(Icons.notifications_none, size: size, color: color),
      );
    }

    void handleTap() {
      Tooltip.dismissAllToolTips();
      onTap?.call();
    }

    if (mode == NoticeEntryMode.icon) {
      return IconButton(
        tooltip: _tooltip,
        onPressed: onTap == null ? null : handleTap,
        icon: bell(color: scheme.primary, size: compact ? 20 : 24),
      );
    }

    final foreground = solid ? scheme.onPrimary : scheme.primary;

    final capsuleContent = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        bell(color: foreground, size: compact ? 15 : 17),
        SizedBox(width: compact ? 4 : 5),
        Text(
          '公告',
          style: TextStyle(
            fontSize: compact ? 11 : 12,
            fontWeight: FontWeight.w600,
            color: foreground,
            height: 1.1,
          ),
        ),
      ],
    );

    final capsulePadding = compact
        ? const EdgeInsets.fromLTRB(7, 3, 8, 3)
        : const EdgeInsets.fromLTRB(9, 5, 11, 5);

    final useGlass = isAppleLiquidGlass(context) && !solid;

    return AppPressable(
      pressedScale: 0.94,
      enabled: onTap != null,
      child: Tooltip(
        message: _tooltip,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: onTap == null ? null : handleTap,
            child: useGlass
                ? LiquidGlassContainer(
                    borderRadius: BorderRadius.circular(999),
                    blurSigma: 18,
                    tintColor: scheme.primary,
                    tintAlpha: 0.16,
                    showShadow: false,
                    padding: capsulePadding,
                    child: capsuleContent,
                  )
                : AnimatedContainer(
                    duration: AppMotion.fast,
                    curve: AppMotion.easeOut,
                    padding: capsulePadding,
                    decoration: BoxDecoration(
                      color: solid
                          ? scheme.primary
                          : scheme.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color:
                            scheme.primary.withValues(alpha: solid ? 0 : 0.28),
                      ),
                    ),
                    child: capsuleContent,
                  ),
          ),
        ),
      ),
    );
  }
}
