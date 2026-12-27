import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:JWHelper/core/security/smart_sdpei_biometric_guard.dart';
import 'package:JWHelper/features/attendance/presentation/attendance_account_form.dart';
import 'package:JWHelper/features/attendance/presentation/attendance_provider.dart';
import 'package:JWHelper/features/attendance/presentation/campus_webview_screen.dart';

/// 智慧考勤（底部导航「考勤」tab 主体）。
///
/// 主体是考勤网页版；首次使用（或清除账号后）先展示智慧山体账号绑定引导，
/// 保存并校验通过后直接进入网页版。
class AttendanceScreen extends StatelessWidget {
  const AttendanceScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final gate = context.select<AttendanceProvider, ({bool isLoaded, bool isConfigured})>(
      (p) => (isLoaded: p.isLoaded, isConfigured: p.isConfigured),
    );

    // 本地凭据还没读完时不能判断「未配置」，否则冷启动会先闪出绑定表单。
    if (!gate.isLoaded) {
      return const Center(child: CircularProgressIndicator());
    }

    if (!gate.isConfigured) {
      return const _AttendanceAccountSetupView();
    }

    final guard = SmartSdpeiBiometricGuard.maybeOf(context, listen: true);
    if (guard != null && guard.enabled && !guard.isUnlocked) {
      return _BiometricAttendanceGate(guard: guard);
    }

    return const CampusWebViewScreen();
  }
}

class _BiometricAttendanceGate extends StatefulWidget {
  const _BiometricAttendanceGate({required this.guard});

  final SmartSdpeiBiometricGuard guard;

  @override
  State<_BiometricAttendanceGate> createState() =>
      _BiometricAttendanceGateState();
}

class _BiometricAttendanceGateState extends State<_BiometricAttendanceGate> {
  bool _verifying = false;
  bool _autoPrompted = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_autoPrompted) {
        _autoPrompted = true;
        _verify();
      }
    });
  }

  Future<void> _verify() async {
    if (_verifying) return;
    setState(() => _verifying = true);
    try {
      await widget.guard.verifyAccess(resourceName: '智慧考勤');
    } finally {
      if (mounted) {
        setState(() => _verifying = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(
              color: theme.colorScheme.primary.withValues(alpha: 0.25),
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 30),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer
                        .withValues(alpha: 0.65),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.fingerprint,
                    size: 36,
                    color: theme.colorScheme.primary,
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  '智慧考勤已开启身份保护',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                Text(
                  '验证指纹 / 人脸后继续访问考勤页面',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 13,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: _verifying ? null : _verify,
                  icon: _verifying
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.verified_user_outlined, size: 18),
                  label: Text(_verifying ? '验证中...' : '立即验证'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 首次使用（或清除账号后）的引导视图。
class _AttendanceAccountSetupView extends StatelessWidget {
  const _AttendanceAccountSetupView();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final savedUsername = context.select<AttendanceProvider, String>(
      (p) => p.savedUsername,
    );

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(
              color: theme.colorScheme.primary.withValues(alpha: 0.35),
            ),
          ),
          color: theme.colorScheme.primaryContainer.withValues(alpha: 0.35),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.how_to_reg, color: theme.colorScheme.primary),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        '首次使用请配置智慧考勤账号',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                const Text(
                  '考勤签到需要「智慧山体」学号与密码。保存后会立即校验，'
                  '通过后即可直接进入考勤页面。账号可随时在'
                  '「设置 → 智慧考勤账号」中修改。',
                  style: TextStyle(height: 1.5),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: theme.dividerColor),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: AttendanceAccountForm(
              initialUsername: savedUsername,
            ),
          ),
        ),
      ],
    );
  }
}
