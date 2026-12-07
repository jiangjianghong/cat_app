import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/colors.dart';
import '../../core/widgets/paw_toast.dart';
import '../../data/cloud/account_avatars.dart';
import '../../data/cloud/cloud_error_mapper.dart';
import '../../data/cloud/cloud_gateway.dart';
import '../../data/cloud/cloud_providers.dart';
import '../../data/cloud/sync_engine.dart';

enum _AuthMode { login, register, resetPassword }

class AuthPage extends ConsumerStatefulWidget {
  const AuthPage({this.initialRegister = false, super.key});

  final bool initialRegister;

  @override
  ConsumerState<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends ConsumerState<AuthPage> {
  late _AuthMode _mode = widget.initialRegister
      ? _AuthMode.register
      : _AuthMode.login;

  final TextEditingController _identifierController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _usernameController = TextEditingController();
  final TextEditingController _displayNameController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _confirmPasswordController =
      TextEditingController();
  final TextEditingController _otpController = TextEditingController();

  String _selectedAvatarKey = accountAvatarPresets.first.key;
  bool _obscurePassword = true;
  bool _busy = false;
  String? _error;
  String? _info;

  /// 找回密码步骤：0 输入邮箱发码 -> 1 填 6 位验证码 -> 2 设置新密码
  int _resetStep = 0;

  @override
  void dispose() {
    _identifierController.dispose();
    _emailController.dispose();
    _usernameController.dispose();
    _displayNameController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    _otpController.dispose();
    super.dispose();
  }

  void _switchMode(_AuthMode next) {
    if (_busy) return;
    setState(() {
      _mode = next;
      _error = null;
      _info = null;
      _resetStep = 0;
    });
  }

  Future<void> _handlePostAuthSuccess() async {
    final SyncEngine sync = ref.read(syncEngineProvider);
    final int localCats = await sync.countLocalUnboundCats();
    if (!mounted) return;

    if (localCats > 0) {
      final bool? merge = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (BuildContext dialogContext) => AlertDialog(
          title: const Text('发现本机猫咪数据'),
          content: Text(
            '检测到本机已有 $localCats 只尚未同步的猫咪。\n\n'
            '选择「合并上传」会将本机猫咪归属到当前账号并与云端合并；'
            '选择「仅用云端」会清空本机缓存并拉取云端数据（如需保留本机副本，建议先在设置页导出 JSON 备份）。',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('仅用云端（清空本机）'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('合并上传到账号'),
            ),
          ],
        ),
      );
      if (merge == false) {
        await sync.clearLocalDataAndPullCloud();
      } else {
        await sync.adoptLocalCatsForCurrentUser();
      }
    } else {
      sync.setAwaitingMergeDecision(false);
      await sync.syncNow();
    }

    if (!mounted) return;
    showPawToast(context, '已登录并开启实时云同步');
    if (context.canPop()) {
      context.pop(true);
    } else {
      context.go('/');
    }
  }

  Future<void> _submitLogin() async {
    final String identifier = _identifierController.text.trim();
    final String password = _passwordController.text;
    if (identifier.isEmpty || password.isEmpty) {
      setState(() => _error = '请输入邮箱或用户名以及密码');
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });

    final SyncEngine sync = ref.read(syncEngineProvider);
    sync.setAwaitingMergeDecision(true);
    try {
      await ref
          .read(cloudGatewayProvider)
          .signInWithIdentifier(identifier: identifier, password: password);
      await _handlePostAuthSuccess();
    } catch (error) {
      sync.setAwaitingMergeDecision(false);
      if (mounted) {
        setState(() => _error = mapCloudErrorMessage(error));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submitRegister() async {
    final String email = _emailController.text.trim();
    final String username = _usernameController.text.trim();
    final String displayName = _displayNameController.text.trim().isEmpty
        ? username
        : _displayNameController.text.trim();
    final String password = _passwordController.text;
    final String confirm = _confirmPasswordController.text;

    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      setState(() => _error = '请输入有效的邮箱地址');
      return;
    }
    if (!RegExp(r'^[A-Za-z0-9_]{3,24}$').hasMatch(username)) {
      setState(() => _error = '用户名需为 3–24 位字母、数字或下划线');
      return;
    }
    if (displayName.length > 32) {
      setState(() => _error = '昵称不能超过 32 个字符');
      return;
    }
    if (password.length < 6) {
      setState(() => _error = '密码至少需要 6 位');
      return;
    }
    if (password != confirm) {
      setState(() => _error = '两次输入的密码不一致');
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });

    final SyncEngine sync = ref.read(syncEngineProvider);
    sync.setAwaitingMergeDecision(true);
    try {
      await ref
          .read(cloudGatewayProvider)
          .signUp(
            email: email,
            username: username,
            password: password,
            displayName: displayName,
            avatarKey: _selectedAvatarKey,
          );
      await _handlePostAuthSuccess();
    } catch (error) {
      sync.setAwaitingMergeDecision(false);
      if (mounted) {
        setState(() => _error = mapCloudErrorMessage(error));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sendResetOtp() async {
    final String email = _emailController.text.trim();
    if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      setState(() => _error = '请输入注册时使用的有效邮箱');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    try {
      await ref.read(cloudGatewayProvider).sendPasswordResetOtp(email);
      if (mounted) {
        setState(() {
          _resetStep = 1;
          _info = '验证码已发送至 $email，请查收邮件后输入 6 位验证码。';
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() => _error = mapCloudErrorMessage(error));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verifyResetOtp() async {
    final String email = _emailController.text.trim();
    final String token = _otpController.text.trim();
    if (token.length < 6) {
      setState(() => _error = '请输入邮件收到的 6 位验证码');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    final SyncEngine sync = ref.read(syncEngineProvider);
    sync.setAwaitingMergeDecision(true);
    try {
      await ref
          .read(cloudGatewayProvider)
          .verifyPasswordResetOtp(email: email, token: token);
      if (mounted) {
        setState(() {
          _resetStep = 2;
          _passwordController.clear();
          _confirmPasswordController.clear();
          _info = '验证成功，请设置新的登录密码。';
        });
      }
    } catch (error) {
      sync.setAwaitingMergeDecision(false);
      if (mounted) {
        setState(() => _error = mapCloudErrorMessage(error));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _completePasswordReset() async {
    final String password = _passwordController.text;
    final String confirm = _confirmPasswordController.text;
    if (password.length < 6) {
      setState(() => _error = '新密码至少需要 6 位');
      return;
    }
    if (password != confirm) {
      setState(() => _error = '两次输入的密码不一致');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    try {
      await ref.read(cloudGatewayProvider).updatePassword(password);
      await _handlePostAuthSuccess();
    } catch (error) {
      if (mounted) {
        setState(() => _error = mapCloudErrorMessage(error));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final CreamPalette palette = CreamPalette.of(Theme.of(context).brightness);
    final CloudGateway gateway = ref.watch(cloudGatewayProvider);
    final String title = switch (_mode) {
      _AuthMode.login => '登录账号',
      _AuthMode.register => '注册账号',
      _AuthMode.resetPassword => '邮箱验证码找回密码',
    };

    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(
          title: Text(title),
          leading: IconButton(
            tooltip: '返回',
            onPressed: _busy
                ? null
                : () {
                    if (_mode == _AuthMode.resetPassword) {
                      _switchMode(_AuthMode.login);
                    } else if (context.canPop()) {
                      context.pop();
                    } else {
                      context.go('/');
                    }
                  },
            icon: const Icon(Icons.arrow_back),
          ),
        ),
        body: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    if (!gateway.isAvailable)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: Material(
                          color: Theme.of(
                            context,
                          ).colorScheme.errorContainer.withValues(alpha: 0.45),
                          borderRadius: BorderRadius.circular(18),
                          child: const Padding(
                            padding: EdgeInsets.all(14),
                            child: Text('云服务尚未初始化，请检查网络连接后重启应用。'),
                          ),
                        ),
                      ),
                    if (_mode != _AuthMode.resetPassword) ...<Widget>[
                      SegmentedButton<_AuthMode>(
                        key: const ValueKey<String>('auth-mode-switch'),
                        segments: const <ButtonSegment<_AuthMode>>[
                          ButtonSegment<_AuthMode>(
                            value: _AuthMode.login,
                            label: Text('登录'),
                            icon: Icon(Icons.login_rounded),
                          ),
                          ButtonSegment<_AuthMode>(
                            value: _AuthMode.register,
                            label: Text('注册'),
                            icon: Icon(Icons.person_add_outlined),
                          ),
                        ],
                        selected: <_AuthMode>{_mode},
                        onSelectionChanged: (Set<_AuthMode> selection) {
                          if (selection.isNotEmpty) {
                            _switchMode(selection.first);
                          }
                        },
                      ),
                      const SizedBox(height: 20),
                    ],
                    Material(
                      color: palette.surface,
                      borderRadius: BorderRadius.circular(24),
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: switch (_mode) {
                          _AuthMode.login => _buildLoginForm(context, palette),
                          _AuthMode.register => _buildRegisterForm(
                            context,
                            palette,
                          ),
                          _AuthMode.resetPassword => _buildResetForm(
                            context,
                            palette,
                          ),
                        },
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      '未登录也可继续离线记录本地数据；登录后自动同步猫咪资料、记录与提醒规则。照片与首页磁贴布局保留在各自本机。',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: palette.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLoginForm(BuildContext context, CreamPalette palette) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        TextField(
          key: const ValueKey<String>('auth-login-identifier'),
          controller: _identifierController,
          enabled: !_busy,
          textInputAction: TextInputAction.next,
          decoration: const InputDecoration(
            labelText: '邮箱或用户名',
            hintText: '输入注册邮箱或用户名',
            prefixIcon: Icon(Icons.person_outline),
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 14),
        TextField(
          key: const ValueKey<String>('auth-login-password'),
          controller: _passwordController,
          enabled: !_busy,
          obscureText: _obscurePassword,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _busy ? null : _submitLogin(),
          decoration: InputDecoration(
            labelText: '密码',
            prefixIcon: const Icon(Icons.lock_outline),
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(
              tooltip: _obscurePassword ? '显示密码' : '隐藏密码',
              onPressed: () =>
                  setState(() => _obscurePassword = !_obscurePassword),
              icon: Icon(
                _obscurePassword
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
              ),
            ),
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            key: const ValueKey<String>('auth-forgot-password'),
            onPressed: _busy
                ? null
                : () => _switchMode(_AuthMode.resetPassword),
            child: const Text('忘记密码？邮箱验证码找回'),
          ),
        ),
        ..._buildFeedback(context),
        const SizedBox(height: 12),
        FilledButton(
          key: const ValueKey<String>('auth-login-submit'),
          onPressed: _busy ? null : _submitLogin,
          child: _busy
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('登录并同步'),
        ),
      ],
    );
  }

  Widget _buildRegisterForm(BuildContext context, CreamPalette palette) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          '选择头像',
          style: Theme.of(context).textTheme.labelLarge,
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: <Widget>[
            for (final AccountAvatarPreset preset in accountAvatarPresets)
              InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: _busy
                    ? null
                    : () => setState(() => _selectedAvatarKey = preset.key),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: _selectedAvatarKey == preset.key
                          ? Theme.of(context).colorScheme.primary
                          : Colors.transparent,
                      width: 2.2,
                    ),
                  ),
                  child: Tooltip(
                    message: preset.label,
                    child: AccountAvatarBadge(
                      avatarKey: preset.key,
                      size: 38,
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),
        TextField(
          key: const ValueKey<String>('auth-register-email'),
          controller: _emailController,
          enabled: !_busy,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
          decoration: const InputDecoration(
            labelText: '邮箱 *',
            hintText: '用于登录与找回密码',
            prefixIcon: Icon(Icons.mail_outline),
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 14),
        TextField(
          key: const ValueKey<String>('auth-register-username'),
          controller: _usernameController,
          enabled: !_busy,
          textInputAction: TextInputAction.next,
          decoration: const InputDecoration(
            labelText: '用户名 *',
            hintText: '3–24 位字母、数字或下划线，可用于登录与被邀请',
            prefixIcon: Icon(Icons.alternate_email),
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 14),
        TextField(
          key: const ValueKey<String>('auth-register-display-name'),
          controller: _displayNameController,
          enabled: !_busy,
          textInputAction: TextInputAction.next,
          decoration: const InputDecoration(
            labelText: '昵称（选填）',
            hintText: '共同管理时展示给家人的称呼，留空默认同用户名',
            prefixIcon: Icon(Icons.badge_outlined),
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 14),
        TextField(
          key: const ValueKey<String>('auth-register-password'),
          controller: _passwordController,
          enabled: !_busy,
          obscureText: _obscurePassword,
          textInputAction: TextInputAction.next,
          decoration: InputDecoration(
            labelText: '密码 *',
            hintText: '至少 6 位',
            prefixIcon: const Icon(Icons.lock_outline),
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(
              tooltip: _obscurePassword ? '显示密码' : '隐藏密码',
              onPressed: () =>
                  setState(() => _obscurePassword = !_obscurePassword),
              icon: Icon(
                _obscurePassword
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        TextField(
          key: const ValueKey<String>('auth-register-confirm'),
          controller: _confirmPasswordController,
          enabled: !_busy,
          obscureText: _obscurePassword,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _busy ? null : _submitRegister(),
          decoration: const InputDecoration(
            labelText: '确认密码 *',
            prefixIcon: Icon(Icons.lock_reset_outlined),
            border: OutlineInputBorder(),
          ),
        ),
        ..._buildFeedback(context),
        const SizedBox(height: 16),
        FilledButton(
          key: const ValueKey<String>('auth-register-submit'),
          onPressed: _busy ? null : _submitRegister,
          child: _busy
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('创建账号并开启云同步'),
        ),
      ],
    );
  }

  Widget _buildResetForm(BuildContext context, CreamPalette palette) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          switch (_resetStep) {
            0 => '第 1 步：输入注册邮箱获取 6 位验证码',
            1 => '第 2 步：输入邮件收到的 6 位验证码',
            _ => '第 3 步：设置新密码',
          },
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 12),
        if (_resetStep == 0) ...<Widget>[
          TextField(
            key: const ValueKey<String>('auth-reset-email'),
            controller: _emailController,
            enabled: !_busy,
            keyboardType: TextInputType.emailAddress,
            decoration: const InputDecoration(
              labelText: '注册邮箱',
              prefixIcon: Icon(Icons.mail_outline),
              border: OutlineInputBorder(),
            ),
          ),
          ..._buildFeedback(context),
          const SizedBox(height: 16),
          FilledButton(
            key: const ValueKey<String>('auth-reset-send'),
            onPressed: _busy ? null : _sendResetOtp,
            child: _busy
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('发送验证码'),
          ),
        ] else if (_resetStep == 1) ...<Widget>[
          TextField(
            key: const ValueKey<String>('auth-reset-otp'),
            controller: _otpController,
            enabled: !_busy,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: '6 位邮箱验证码',
              prefixIcon: Icon(Icons.pin_outlined),
              border: OutlineInputBorder(),
            ),
          ),
          ..._buildFeedback(context),
          const SizedBox(height: 16),
          FilledButton(
            key: const ValueKey<String>('auth-reset-verify'),
            onPressed: _busy ? null : _verifyResetOtp,
            child: _busy
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('验证验证码'),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: _busy ? null : _sendResetOtp,
            child: const Text('重新发送验证码'),
          ),
        ] else ...<Widget>[
          TextField(
            key: const ValueKey<String>('auth-reset-new-password'),
            controller: _passwordController,
            enabled: !_busy,
            obscureText: _obscurePassword,
            decoration: const InputDecoration(
              labelText: '新密码（至少 6 位）',
              prefixIcon: Icon(Icons.lock_outline),
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey<String>('auth-reset-confirm-password'),
            controller: _confirmPasswordController,
            enabled: !_busy,
            obscureText: _obscurePassword,
            decoration: const InputDecoration(
              labelText: '确认新密码',
              prefixIcon: Icon(Icons.lock_reset_outlined),
              border: OutlineInputBorder(),
            ),
          ),
          ..._buildFeedback(context),
          const SizedBox(height: 16),
          FilledButton(
            key: const ValueKey<String>('auth-reset-complete'),
            onPressed: _busy ? null : _completePasswordReset,
            child: _busy
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('保存新密码并登录'),
          ),
        ],
        const SizedBox(height: 8),
        TextButton(
          onPressed: _busy ? null : () => _switchMode(_AuthMode.login),
          child: const Text('返回密码登录'),
        ),
      ],
    );
  }

  List<Widget> _buildFeedback(BuildContext context) {
    return <Widget>[
      if (_info != null) ...<Widget>[
        const SizedBox(height: 12),
        Text(
          _info!,
          style: TextStyle(color: Theme.of(context).colorScheme.primary),
        ),
      ],
      if (_error != null) ...<Widget>[
        const SizedBox(height: 12),
        Semantics(
          liveRegion: true,
          child: Text(
            _error!,
            key: const ValueKey<String>('auth-error-message'),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      ],
    ];
  }
}
