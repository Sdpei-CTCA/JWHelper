import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 首次启动非官方身份声明、隐私与数据流向告知弹窗，以及「关于」页常驻查看入口。
class PrivacyDisclaimerDialog extends StatelessWidget {
  const PrivacyDisclaimerDialog({
    super.key,
    this.readOnly = false,
  });

  static const String acceptedPrefKey = 'privacy_disclaimer_accepted_version';
  static const int currentPolicyVersion = 1;

  final bool readOnly;

  /// 检查当前版本说明是否已确认。
  static bool isAccepted(SharedPreferences prefs) {
    return (prefs.getInt(acceptedPrefKey) ?? 0) >= currentPolicyVersion;
  }

  /// 记录用户已阅读并同意当前版本声明。
  static Future<void> markAccepted([SharedPreferences? prefs]) async {
    final sp = prefs ?? await SharedPreferences.getInstance();
    await sp.setInt(acceptedPrefKey, currentPolicyVersion);
  }

  /// 首次启动时若尚未确认过当前版本声明，则弹出告知框。
  static Future<void> showIfNeeded(
    BuildContext context, {
    SharedPreferences? prefs,
  }) async {
    try {
      final sp = prefs ?? await SharedPreferences.getInstance();
      if (isAccepted(sp) || !context.mounted) return;
      final agreed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => const PrivacyDisclaimerDialog(readOnly: false),
      );
      if (agreed == true) {
        await markAccepted(sp);
      }
    } catch (_) {
      // 避免测试环境或异常存储状态阻塞主界面。
    }
  }

  /// 在「设置与关于」页面随时打开查看声明内容。
  static Future<void> show(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (_) => const PrivacyDisclaimerDialog(readOnly: true),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return AlertDialog(
      icon: Icon(Icons.verified_user_outlined, color: cs.primary),
      title: const Text('使用说明与隐私声明'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              _section(
                theme,
                '1. 非官方开源工具声明',
                '「教务小助手」为第三方开源校园辅助工具（GPL-3.0），非学校官方出品，与校方及教务/智慧校园厂商无隶属关系。',
              ),
              const SizedBox(height: 10),
              _section(
                theme,
                '2. 账号与本地数据安全',
                '您的学号、密码、登录票据与课表/成绩/借阅数据仅保存在本机（凭据经系统 Keystore / Keychain 加密），且仅直接与您配置的校园官方 HTTPS 接口通信，本项目不设任何后端中转服务器，不会收集或上传您的个人凭据。',
              ),
              const SizedBox(height: 10),
              _section(
                theme,
                '3. 权限与第三方服务流向',
                '• 定位与相机权限仅在考勤网页端签到/人脸活体校验时按需授权，不会在后台采集；\n'
                    '• 图书馆自动封面功能仅向封面元数据接口（dataesb / OpenLibrary 等）发送图书 ISBN，不含个人信息；\n'
                    '• 检查更新通过 GitHub Releases（及可选 gh-proxy 加速）获取版本信息，应用内安装 APK 前会校验官方 SHA-256 摘要。',
              ),
              const SizedBox(height: 10),
              _section(
                theme,
                '4. 合理使用边界',
                '本软件仅限个人便捷查询与正常校园事务使用。离线数字学生证快照仅供无网应急参考，请遵守校方现场核验规定；严禁将本软件或衍生修改版用于代签、虚拟定位、批量爬取或破坏校园系统正常运行。',
              ),
            ],
          ),
        ),
      ),
      actions: [
        if (readOnly)
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('我知道了'),
          )
        else
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('我已了解并继续'),
          ),
      ],
    );
  }

  Widget _section(ThemeData theme, String heading, String body) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          heading,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          body,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            height: 1.45,
          ),
        ),
      ],
    );
  }
}
