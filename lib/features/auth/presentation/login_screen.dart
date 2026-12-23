import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:provider/provider.dart';
import 'package:JWHelper/shared/motion/app_motion.dart';
import 'package:JWHelper/features/auth/presentation/auth_provider.dart';
import 'package:JWHelper/app/state/data_provider.dart';
import 'package:JWHelper/app/presentation/home_screen.dart';

class LoginScreen extends StatefulWidget {
  final String? sessionExpiredMessage;

  const LoginScreen({super.key, this.sessionExpiredMessage});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _captchaController = TextEditingController();
  bool _autoLoginChecking = true;
  bool _isLoggingIn = false;
  int _loginAttempt = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.sessionExpiredMessage != null) {
        _showSessionExpiredLogin();
        return;
      }
      final auth = Provider.of<AuthProvider>(context, listen: false);
      auth.init().then((error) async {
        if (mounted) {
          if (auth.isLoggedIn) {
            // Navigate directly without showing login form
            Navigator.of(context).pushReplacement(
              MaterialPageRoute(builder: (_) => const HomeScreen()),
            );
          } else {
            // Auto-login failed, show login form
            setState(() => _autoLoginChecking = false);
            if (error != null) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                    content: Text("自动登录失败: $error"),
                    backgroundColor: Theme.of(context).colorScheme.tertiary),
              );
            }
            if (auth.rememberPassword) {
              _usernameController.text = auth.savedUsername;
              final prefillPassword = await auth.getSavedPasswordForPrefill();
              if (mounted) {
                _passwordController.text = prefillPassword;
              }
            }
          }
        }
      });
    });
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    _captchaController.dispose();
    super.dispose();
  }

  Future<void> _showSessionExpiredLogin() async {
    final auth = Provider.of<AuthProvider>(context, listen: false);
    await auth.loadSavedPreferences();
    if (!mounted) return;

    setState(() => _autoLoginChecking = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(widget.sessionExpiredMessage!),
        backgroundColor: Theme.of(context).colorScheme.tertiary,
      ),
    );

    if (auth.rememberPassword) {
      _usernameController.text = auth.savedUsername;
      final prefillPassword = await auth.getSavedPasswordForPrefill();
      if (mounted) {
        _passwordController.text = prefillPassword;
      }
    }
  }

  Future<void> _handleLogin() async {
    final auth = Provider.of<AuthProvider>(context, listen: false);
    if (auth.isLoading || _isLoggingIn) return;

    final username = _usernameController.text.trim();
    final password = _passwordController.text.trim();

    if (username.isEmpty || password.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text("请输入学号和密码"),
          backgroundColor: Theme.of(context).colorScheme.tertiary,
        ),
      );
      return;
    }

    final attempt = ++_loginAttempt;
    _isLoggingIn = true;
    setState(() {});
    try {
      final error = await auth.login(
        username,
        password,
        verifyCode: _captchaController.text,
      );

      if (!mounted || attempt != _loginAttempt) return;

      if (auth.isLoggedIn) {
        ScaffoldMessenger.of(context).clearSnackBars();
        final dataProvider = Provider.of<DataProvider>(context, listen: false);

        if (!auth.isOfflineMode) {
          await dataProvider.prepareOnlineLoginData();

          if (!mounted || attempt != _loginAttempt) return;
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: const Text("网络连接失败，已进入离线模式"),
              backgroundColor: Theme.of(context).colorScheme.tertiary,
              duration: const Duration(seconds: 3),
            ),
          );
          dataProvider.prepareOfflineLoginData();
        }

        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const HomeScreen()),
        );
        return;
      }

      if (error != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error), backgroundColor: Colors.red),
        );
        if (auth.needCaptcha) {
          _captchaController.clear();
        }
      }
    } catch (e) {
      debugPrint("Login error: $e");
      if (!mounted || attempt != _loginAttempt) return;
      if (auth.isLoggedIn) return;

      String errorMsg = "发生未知错误: $e";
      if (kIsWeb && e.toString().contains("XMLHttpRequest")) {
        errorMsg = "Web端存在跨域限制，无法直接访问教务系统。\n请使用 Windows 或 Android 客户端运行。";
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(errorMsg),
          backgroundColor: Colors.red,
          duration: const Duration(seconds: 5),
        ),
      );
    } finally {
      if (mounted && attempt == _loginAttempt) {
        setState(() => _isLoggingIn = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = Provider.of<AuthProvider>(context);
    final theme = Theme.of(context);
    final isLoginBusy = auth.isLoading || _isLoggingIn;

    if (_autoLoginChecking) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.school_rounded, size: 80, color: theme.colorScheme.primary),
              const SizedBox(height: 24),
              SizedBox(
                width: 24, height: 24,
                child: CircularProgressIndicator(strokeWidth: 2.5, color: theme.colorScheme.primary),
              ),
              const SizedBox(height: 16),
              Text("正在自动登录...", style: TextStyle(color: theme.colorScheme.onSurface.withValues(alpha: 0.6))),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // Logo
              const AppEntrance(
                duration: Duration(milliseconds: 520),
                beginScale: 0.72,
                curve: Curves.easeOutBack,
                child: Icon(Icons.school_rounded,
                    size: 80, color: Color(0xFF409EFF)),
              ),
              const SizedBox(height: 16),
              AppEntrance(
                delay: const Duration(milliseconds: 140),
                slideOffset: const Offset(0, 0.25),
                child: Text(
                  "教务小助手",
                  style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                      color: theme.colorScheme.onSurface),
                ),
              ),
              const SizedBox(height: 8),
              AppEntrance(
                delay: const Duration(milliseconds: 220),
                child: Text(
                  "请使用学号和密码登录",
                  style: TextStyle(
                      fontSize: 14,
                      color: theme.colorScheme.onSurface.withValues(alpha: 0.6)),
                ),
              ),
              const SizedBox(height: 40),

              // Card
              AppEntrance(
                delay: const Duration(milliseconds: 280),
                duration: const Duration(milliseconds: 340),
                slideOffset: const Offset(0, 0.06),
                child: Container(
                constraints: const BoxConstraints(maxWidth: 400),
                padding: const EdgeInsets.all(32),
                decoration: BoxDecoration(
                  color: theme.cardTheme.color,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.05),
                      blurRadius: 20,
                      offset: const Offset(0, 10),
                    )
                  ],
                ),
                child: Column(
                  children: [
                    TextField(
                      controller: _usernameController,
                      decoration: InputDecoration(
                        labelText: "学号",
                        prefixIcon: const Icon(Icons.person_outline),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8)),
                        filled: true,
                        fillColor: theme.colorScheme.surfaceContainerHighest
                            .withValues(alpha: 0.3),
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _passwordController,
                      obscureText: true,
                      decoration: InputDecoration(
                        labelText: "密码",
                        prefixIcon: const Icon(Icons.lock_outline),
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8)),
                        filled: true,
                        fillColor: theme.colorScheme.surfaceContainerHighest
                            .withValues(alpha: 0.3),
                      ),
                    ),
                    if (auth.needCaptcha) ...[
                      const SizedBox(height: 16),
                      AppEntrance(
                        duration: const Duration(milliseconds: 220),
                        slideOffset: const Offset(0, 0.08),
                        child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _captchaController,
                              decoration: InputDecoration(
                                labelText: "验证码",
                                prefixIcon: const Icon(Icons.security),
                                border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(8)),
                                filled: true,
                                fillColor: theme
                                    .colorScheme.surfaceContainerHighest
                                    .withValues(alpha: 0.3),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          GestureDetector(
                            onTap: auth.loadCaptcha,
                            child: auth.captchaImage != null
                                ? Image.memory(auth.captchaImage!,
                                    height: 50, fit: BoxFit.cover)
                                : Container(
                                    height: 50,
                                    width: 100,
                                    color: Colors.grey[200],
                                    child: const Icon(Icons.refresh),
                                  ),
                          ),
                        ],
                      ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        SizedBox(
                          height: 24,
                          width: 24,
                          child: Checkbox(
                            value: auth.rememberPassword,
                            onChanged: (v) =>
                                auth.setRememberPassword(v ?? false),
                            activeColor: const Color(0xFF409EFF),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(4)),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text("记住密码",
                            style: TextStyle(
                                fontSize: 14,
                                color: theme.colorScheme.onSurface
                                    .withValues(alpha: 0.7))),
                        const Spacer(),
                        SizedBox(
                          height: 24,
                          width: 24,
                          child: Checkbox(
                            value: auth.autoLogin,
                            onChanged: (v) => auth.setAutoLogin(v ?? false),
                            activeColor: const Color(0xFF409EFF),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(4)),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text("自动登录",
                            style: TextStyle(
                                fontSize: 14,
                                color: theme.colorScheme.onSurface
                                    .withValues(alpha: 0.7))),
                      ],
                    ),
                    const SizedBox(height: 24),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: ElevatedButton(
                        onPressed: isLoginBusy ? null : _handleLogin,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: isLoginBusy
                              ? theme.colorScheme.onSurface
                                  .withValues(alpha: 0.12)
                              : theme.colorScheme.primary,
                          foregroundColor: isLoginBusy
                              ? theme.colorScheme.onSurface
                                  .withValues(alpha: 0.38)
                              : Colors.white,
                          disabledBackgroundColor: theme.colorScheme.onSurface
                              .withValues(alpha: 0.12),
                          disabledForegroundColor: theme.colorScheme.onSurface
                              .withValues(alpha: 0.38),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8)),
                          elevation: 0,
                        ),
                        child: isLoginBusy
                            ? SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  color: theme.colorScheme.onSurface
                                      .withValues(alpha: 0.38),
                                  strokeWidth: 2,
                                ),
                              )
                            : const Text("登 录", style: TextStyle(fontSize: 16)),
                      ),
                    ),
                  ],
                ),
              ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
