import 'dart:async';

import 'package:flutter/material.dart';
import 'package:JWHelper/core/security/smart_sdpei_biometric_guard.dart';

/// 全局应用入口指纹/人脸锁遮罩（挂载在 `MaterialApp.builder`）。
///
/// - 开关关闭时直接返回 [child]，零额外节点与性能开销；
/// - 开启且未解锁时使用不透明页面完整遮蔽底层内容并拦截返回手势；
/// - 仅在 `paused`/`hidden` 时重新锁定（不响应 `inactive`，避免生物识别弹窗触发死循环）；
/// - 每次锁定周期仅自动调起一次系统验证，用户取消后可点击按钮重试。
class AppBiometricLockGate extends StatefulWidget {
  const AppBiometricLockGate({super.key, required this.child});

  final Widget child;

  @override
  State<AppBiometricLockGate> createState() => _AppBiometricLockGateState();
}

class _AppBiometricLockGateState extends State<AppBiometricLockGate>
    with WidgetsBindingObserver {
  bool _verifying = false;
  bool _autoPromptedForCurrentLock = false;
  bool _wasLocked = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final guard = SmartSdpeiBiometricGuard.maybeOf(context);
    if (guard == null) return;

    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      guard.lockAllOnBackground();
    } else if (state == AppLifecycleState.resumed) {
      if (guard.appLaunchEnabled && !guard.isAppUnlocked) {
        if (!_autoPromptedForCurrentLock) {
          _autoPromptedForCurrentLock = true;
          unawaited(_triggerVerify(guard));
        }
      }
    }
  }

  Future<void> _triggerVerify(SmartSdpeiBiometricGuard guard) async {
    if (_verifying) return;
    setState(() => _verifying = true);
    try {
      await guard.verifyAppLaunch();
    } finally {
      if (mounted) {
        setState(() => _verifying = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final guard = SmartSdpeiBiometricGuard.maybeOf(context, listen: true);
    if (guard == null || !guard.appLaunchEnabled) {
      _wasLocked = false;
      _autoPromptedForCurrentLock = false;
      return widget.child;
    }

    final isLocked = !guard.isAppUnlocked;
    if (isLocked && !_wasLocked) {
      _autoPromptedForCurrentLock = false;
    }
    _wasLocked = isLocked;

    if (isLocked && !_autoPromptedForCurrentLock) {
      _autoPromptedForCurrentLock = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && guard.appLaunchEnabled && !guard.isAppUnlocked) {
          unawaited(_triggerVerify(guard));
        }
      });
    }

    if (!isLocked) {
      return widget.child;
    }

    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;

    return PopScope(
      canPop: false,
      child: Stack(
        children: [
          ExcludeSemantics(
            excluding: true,
            child: AbsorbPointer(child: widget.child),
          ),
          Positioned.fill(
            child: Material(
              color: theme.scaffoldBackgroundColor,
              child: SafeArea(
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 72,
                          height: 72,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(18),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.12),
                                blurRadius: 14,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(18),
                            child: Image.asset(
                              'assets/images/logo.png',
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) => Container(
                                color: primary,
                                child: const Icon(
                                  Icons.school,
                                  size: 40,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 22),
                        Text(
                          '教务小助手已锁定',
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '请使用指纹 / 人脸验证后进入应用',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 28),
                        FilledButton.icon(
                          onPressed:
                              _verifying ? null : () => _triggerVerify(guard),
                          icon: _verifying
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.fingerprint, size: 20),
                          label: Text(_verifying ? '验证中...' : '点击验证'),
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 24,
                              vertical: 12,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
