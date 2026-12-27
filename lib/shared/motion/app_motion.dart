import 'package:flutter/material.dart';

/// 应用统一动效规范与轻量 GPU 合成动效组件库（零第三方依赖）。
///
/// 全部过渡均基于 `FadeTransition` / `SlideTransition` / `ScaleTransition` 等
/// Compositor 层动画，避免 `Opacity` 触发离屏 `saveLayer` 与每帧 Widget 重建；
/// 延时通过 `Interval` 驱动，不创建 `Timer`，既省内存也能被 `TickerMode` 自动暂停。
class AppMotion {
  const AppMotion._();

  static const Duration fast = Duration(milliseconds: 180);
  static const Duration standard = Duration(milliseconds: 260);
  static const Duration emphasized = Duration(milliseconds: 360);
  static const Curve easeOut = Curves.easeOutCubic;
  static const Curve springOut = Curves.easeOutBack;
}

/// GPU 合成入场动效：支持渐显、位移、缩放与交错延时。
class AppEntrance extends StatefulWidget {
  const AppEntrance({
    super.key,
    required this.child,
    this.duration = AppMotion.standard,
    this.delay = Duration.zero,
    this.curve = AppMotion.easeOut,
    this.slideOffset = Offset.zero,
    this.beginScale = 1.0,
    this.fade = true,
  });

  /// 为列表前 [maxAnimatedIndex] 项施加轻盈的交错入场，超出的项直接原样返回。
  static Widget staggered({
    Key? key,
    required int index,
    required Widget child,
    int maxAnimatedIndex = 8,
    Duration step = const Duration(milliseconds: 28),
    Duration duration = const Duration(milliseconds: 240),
    Offset slideOffset = const Offset(0, 0.05),
    double beginScale = 1.0,
    Curve curve = AppMotion.easeOut,
  }) {
    if (index >= maxAnimatedIndex) return child;
    return AppEntrance(
      key: key,
      delay: step * index,
      duration: duration,
      slideOffset: slideOffset,
      beginScale: beginScale,
      curve: curve,
      child: child,
    );
  }

  final Widget child;
  final Duration duration;
  final Duration delay;
  final Curve curve;
  final Offset slideOffset;
  final double beginScale;
  final bool fade;

  @override
  State<AppEntrance> createState() => _AppEntranceState();
}

class _AppEntranceState extends State<AppEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late Animation<double> _curved;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    final totalMs =
        widget.delay.inMilliseconds + widget.duration.inMilliseconds;
    _controller = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: totalMs > 0 ? totalMs : 1),
    );
    _rebuildCurve();
  }

  void _rebuildCurve() {
    final totalMs =
        widget.delay.inMilliseconds + widget.duration.inMilliseconds;
    final begin =
        totalMs > 0 ? (widget.delay.inMilliseconds / totalMs).clamp(0.0, 0.99) : 0.0;
    _curved = CurvedAnimation(
      parent: _controller,
      curve: Interval(begin, 1.0, curve: widget.curve),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1.0;
    } else {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget current = widget.child;

    if (widget.beginScale != 1.0) {
      current = ScaleTransition(
        scale: Tween<double>(begin: widget.beginScale, end: 1.0).animate(_curved),
        child: current,
      );
    }

    if (widget.slideOffset != Offset.zero) {
      current = SlideTransition(
        position: Tween<Offset>(
          begin: widget.slideOffset,
          end: Offset.zero,
        ).animate(_curved),
        child: current,
      );
    }

    if (widget.fade) {
      current = FadeTransition(
        opacity: _curved,
        child: current,
      );
    }

    return current;
  }
}

/// 呼吸脉冲动效（骨架屏与加载占位专用，带 `RepaintBoundary` 隔离重绘）。
class AppPulse extends StatefulWidget {
  const AppPulse({
    super.key,
    required this.child,
    this.minOpacity = 0.35,
    this.maxOpacity = 1.0,
    this.duration = const Duration(milliseconds: 700),
  });

  final Widget child;
  final double minOpacity;
  final double maxOpacity;
  final Duration duration;

  @override
  State<AppPulse> createState() => _AppPulseState();
}

class _AppPulseState extends State<AppPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration);
    _opacity = Tween<double>(
      begin: widget.minOpacity,
      end: widget.maxOpacity,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1.0;
    } else {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: FadeTransition(
        opacity: _opacity,
        child: widget.child,
      ),
    );
  }
}

/// 触控按压微缩反馈：监听原始指针事件，不与 `InkWell`、长按或滚动手势竞争。
class AppPressable extends StatefulWidget {
  const AppPressable({
    super.key,
    required this.child,
    this.pressedScale = 0.972,
    this.enabled = true,
  });

  final Widget child;
  final double pressedScale;
  final bool enabled;

  @override
  State<AppPressable> createState() => _AppPressableState();
}

class _AppPressableState extends State<AppPressable>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 90),
      reverseDuration: const Duration(milliseconds: 180),
    );
    _scale = Tween<double>(begin: 1.0, end: widget.pressedScale).animate(
      CurvedAnimation(
        parent: _controller,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeOutBack,
      ),
    );
  }

  @override
  void didUpdateWidget(covariant AppPressable oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pressedScale != widget.pressedScale) {
      _scale = Tween<double>(begin: 1.0, end: widget.pressedScale).animate(
        CurvedAnimation(
          parent: _controller,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeOutBack,
        ),
      );
    }
    if (!widget.enabled && _controller.value > 0) {
      _controller.reverse();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDown(PointerDownEvent _) {
    if (!widget.enabled || MediaQuery.disableAnimationsOf(context)) return;
    _controller.forward();
  }

  void _onUpOrCancel([PointerEvent? _]) {
    if (_controller.value > 0 || _controller.status == AnimationStatus.forward) {
      _controller.reverse();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onDown,
      onPointerUp: _onUpOrCancel,
      onPointerCancel: _onUpOrCancel,
      child: ScaleTransition(
        scale: _scale,
        child: widget.child,
      ),
    );
  }
}

/// 底部 Tab 懒保活平滑切入动效：搭配 `Offstage + TickerMode` 保留页面状态，
/// 每次切入当前 Tab 时播放一次轻盈的渐显上浮过渡；
/// 可选开启 [beginScale]、[animateOnMount] 与 [animateOut]，实现双向交叉缩放过渡。
/// 将 [animate] 设为 `false` 时仅保留 `Offstage + TickerMode` 保活，切换时无重入动画。
class AppTabPresence extends StatefulWidget {
  const AppTabPresence({
    super.key,
    required this.active,
    required this.child,
    this.duration = const Duration(milliseconds: 210),
    this.slideOffset = const Offset(0, 0.016),
    this.beginScale = 1.0,
    this.animateOnMount = false,
    this.animateOut = false,
    this.animate = true,
  });

  final bool active;
  final Widget child;
  final Duration duration;
  final Offset slideOffset;
  final double beginScale;
  final bool animateOnMount;
  final bool animateOut;
  final bool animate;

  @override
  State<AppTabPresence> createState() => _AppTabPresenceState();
}

class _AppTabPresenceState extends State<AppTabPresence>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fade;
  late Animation<Offset> _slide;
  late Animation<double> _scale;
  bool _hasMounted = false;

  @override
  void initState() {
    super.initState();
    final initialValue = (!widget.animate || !widget.animateOnMount)
        ? (widget.active ? 1.0 : 0.0)
        : 0.0;
    _controller = AnimationController(
      vsync: this,
      duration: widget.duration,
      value: initialValue,
    );
    _controller.addStatusListener(_handleStatusChanged);
    final curved = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    _fade = curved;
    _slide = Tween<Offset>(
      begin: widget.slideOffset,
      end: Offset.zero,
    ).animate(curved);
    _scale = Tween<double>(
      begin: widget.beginScale,
      end: 1.0,
    ).animate(curved);
  }

  void _handleStatusChanged(AnimationStatus status) {
    if (!widget.animateOut || !mounted) return;
    if (status == AnimationStatus.dismissed ||
        status == AnimationStatus.reverse ||
        status == AnimationStatus.forward) {
      setState(() {});
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_hasMounted) return;
    _hasMounted = true;
    if (widget.animate && widget.active && widget.animateOnMount) {
      if (MediaQuery.disableAnimationsOf(context)) {
        _controller.value = 1.0;
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && widget.active && widget.animate) {
            _controller.forward(from: 0.0);
          }
        });
      }
    }
  }

  @override
  void didUpdateWidget(covariant AppTabPresence oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.duration != widget.duration) {
      _controller.duration = widget.duration;
    }
    if (oldWidget.slideOffset != widget.slideOffset) {
      _slide = Tween<Offset>(
        begin: widget.slideOffset,
        end: Offset.zero,
      ).animate(
        CurvedAnimation(
          parent: _controller,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        ),
      );
    }
    if (oldWidget.beginScale != widget.beginScale) {
      _scale = Tween<double>(
        begin: widget.beginScale,
        end: 1.0,
      ).animate(
        CurvedAnimation(
          parent: _controller,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        ),
      );
    }
    if (!widget.animate) {
      _controller.value = widget.active ? 1.0 : 0.0;
      return;
    }
    if (widget.animate && !oldWidget.animate) {
      _controller.value = widget.active ? 1.0 : 0.0;
    }
    if (widget.active && !oldWidget.active) {
      if (MediaQuery.disableAnimationsOf(context)) {
        _controller.value = 1.0;
      } else {
        _controller.forward(from: 0.0);
      }
    } else if (!widget.active && oldWidget.active) {
      if (widget.animateOut && !MediaQuery.disableAnimationsOf(context)) {
        _controller.reverse();
      } else {
        _controller.value = 0.0;
      }
    }
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_handleStatusChanged);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.animate) {
      return TickerMode(
        enabled: widget.active,
        child: Offstage(
          offstage: !widget.active,
          child: widget.child,
        ),
      );
    }

    final shouldOffstage = widget.animateOut
        ? (!widget.active && _controller.isDismissed)
        : !widget.active;

    Widget content = widget.child;
    if (widget.beginScale != 1.0) {
      content = ScaleTransition(scale: _scale, child: content);
    }
    if (widget.slideOffset != Offset.zero) {
      content = SlideTransition(position: _slide, child: content);
    }
    content = FadeTransition(opacity: _fade, child: content);

    if (widget.animateOut) {
      content = IgnorePointer(ignoring: !widget.active, child: content);
    }

    return TickerMode(
      enabled: !shouldOffstage,
      child: Offstage(
        offstage: shouldOffstage,
        child: content,
      ),
    );
  }
}

/// 数值/周次纵向滚动翻牌切换动效。
class AppRollingSwitch extends StatelessWidget {
  const AppRollingSwitch({
    super.key,
    required this.valueKey,
    required this.child,
    this.forward = true,
    this.duration = AppMotion.fast,
  });

  final Key valueKey;
  final Widget child;
  final bool forward;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: AnimatedSwitcher(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : duration,
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, animation) {
          final isIncoming = child.key == valueKey;
          final beginDy = isIncoming
              ? (forward ? 0.45 : -0.45)
              : (forward ? -0.45 : 0.45);
          return FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: Offset(0, beginDy),
                end: Offset.zero,
              ).animate(animation),
              child: child,
            ),
          );
        },
        child: KeyedSubtree(key: valueKey, child: child),
      ),
    );
  }
}

/// 平滑过渡进度条（用于学业进度等可视化指标）。
class AppAnimatedProgressBar extends StatelessWidget {
  const AppAnimatedProgressBar({
    super.key,
    required this.value,
    required this.backgroundColor,
    required this.color,
    this.minHeight = 8,
    this.borderRadius = 4,
    this.duration = const Duration(milliseconds: 520),
    this.animate = true,
  });

  final double value;
  final Color backgroundColor;
  final Color color;
  final double minHeight;
  final double borderRadius;
  final Duration duration;
  final bool animate;

  @override
  Widget build(BuildContext context) {
    final target = value.clamp(0.0, 1.0);
    if (!animate || MediaQuery.disableAnimationsOf(context)) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: LinearProgressIndicator(
          value: target,
          backgroundColor: backgroundColor,
          valueColor: AlwaysStoppedAnimation<Color>(color),
          minHeight: minHeight,
        ),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0.0, end: target),
        duration: duration,
        curve: Curves.easeOutCubic,
        builder: (context, animatedValue, _) => LinearProgressIndicator(
          value: animatedValue,
          backgroundColor: backgroundColor,
          valueColor: AlwaysStoppedAnimation<Color>(color),
          minHeight: minHeight,
        ),
      ),
    );
  }
}

/// 数值平滑滚动计数动画：自动识别小数精度，非数字文案（如 `--`）原样显示。
class AppAnimatedNumber extends StatelessWidget {
  const AppAnimatedNumber({
    super.key,
    required this.rawText,
    required this.style,
    this.duration = const Duration(milliseconds: 560),
    this.animate = true,
  });

  final String rawText;
  final TextStyle style;
  final Duration duration;
  final bool animate;

  @override
  Widget build(BuildContext context) {
    final trimmed = rawText.trim();
    final target = double.tryParse(trimmed);
    if (!animate ||
        target == null ||
        MediaQuery.disableAnimationsOf(context)) {
      return Text(rawText, style: style);
    }

    final dotIndex = trimmed.indexOf('.');
    final decimals = dotIndex == -1 ? 0 : (trimmed.length - dotIndex - 1);

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.0, end: target),
      duration: duration,
      curve: Curves.easeOutCubic,
      builder: (context, value, _) {
        final formatted = decimals > 0
            ? value.toStringAsFixed(decimals)
            : value.round().toString();
        return Text(formatted, style: style);
      },
    );
  }
}

/// 图标形态旋转缩放切换（用于列表/网格视图切换等按钮）。
class AppIconMorph extends StatelessWidget {
  const AppIconMorph({
    super.key,
    required this.iconKey,
    required this.child,
    this.duration = const Duration(milliseconds: 220),
  });

  final Key iconKey;
  final Widget child;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration:
          MediaQuery.disableAnimationsOf(context) ? Duration.zero : duration,
      switchInCurve: Curves.easeOutBack,
      switchOutCurve: Curves.easeIn,
      transitionBuilder: (child, animation) => RotationTransition(
        turns: Tween<double>(begin: 0.88, end: 1.0).animate(animation),
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.72, end: 1.0).animate(animation),
          child: FadeTransition(opacity: animation, child: child),
        ),
      ),
      child: KeyedSubtree(key: iconKey, child: child),
    );
  }
}

/// 轻量级斜向流光骨架屏（纯 ShaderMask + 单控制器 + RepaintBoundary，零依赖）。
class AppShimmer extends StatefulWidget {
  const AppShimmer({
    super.key,
    required this.child,
    this.duration = const Duration(milliseconds: 1250),
  });

  final Widget child;
  final Duration duration;

  @override
  State<AppShimmer> createState() => _AppShimmerState();
}

class _AppShimmerState extends State<AppShimmer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 0.5;
    } else {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return widget.child;
    }
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _controller,
        child: widget.child,
        builder: (context, child) {
          final slide = _controller.value * 2.4 - 0.7;
          return ShaderMask(
            blendMode: BlendMode.srcATop,
            shaderCallback: (bounds) => LinearGradient(
              begin: Alignment(-1.0 + slide, -0.2),
              end: Alignment(0.2 + slide, 0.2),
              colors: const [
                Color(0x00FFFFFF),
                Color(0x55FFFFFF),
                Color(0x00FFFFFF),
              ],
              stops: const [0.1, 0.5, 0.9],
            ).createShader(bounds),
            child: child,
          );
        },
      ),
    );
  }
}
