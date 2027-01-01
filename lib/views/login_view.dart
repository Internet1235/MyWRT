import 'dart:io';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as ui;

import 'diagnostic_capture.dart';
import '../data/models.dart';
import '../data/router_store.dart';
import '../data/ssh_service.dart';
import '../ui/app_icons.dart';
import '../ui/dashboard_chrome.dart';
import 'package:maofan_router/ui/language.dart';

class LoginView extends StatefulWidget {
  const LoginView({super.key, required this.store});

  final RouterStore store;

  @override
  State<LoginView> createState() => _LoginViewState();
}

class _LoginViewState extends State<LoginView> {
  late final TextEditingController _hostCtrl;
  late final TextEditingController _portCtrl;
  late final TextEditingController _sshPortCtrl;
  late final TextEditingController _userCtrl;
  late final TextEditingController _passCtrl;
  late final TextEditingController _keyCtrl;
  late final TextEditingController _passphraseCtrl;

  bool _useHttps = false;
  SshAuthMode _sshAuthMode = SshAuthMode.password;
  bool _remember = true;

  @override
  void initState() {
    super.initState();
    final active = widget.store.activeProfile;
    final parsed = RouterProfile.parseAddressUrl(widget.store.host);
    _useHttps = active?.useHttps ?? parsed.useHttps;
    final initialHost = (active?.cleanHost.isNotEmpty == true)
        ? active!.cleanHost
        : (parsed.host.isNotEmpty ? parsed.host : '10.0.0.1');
    final initialPort = active?.effectivePort ?? parsed.port;
    _sshAuthMode = active?.sshAuthMode ?? SshAuthMode.password;
    _hostCtrl = TextEditingController(text: initialHost);
    _portCtrl = TextEditingController(text: '$initialPort');
    _sshPortCtrl = TextEditingController(text: '${active?.sshPort ?? 22}');
    _userCtrl = TextEditingController(
      text: (active?.username.isNotEmpty == true)
          ? active!.username
          : widget.store.username,
    );
    _passCtrl = TextEditingController(
      text: widget.store.savedPassword.isNotEmpty
          ? widget.store.savedPassword
          : (active?.password ?? ''),
    );
    _keyCtrl = TextEditingController(text: active?.sshPrivateKey ?? '');
    _passphraseCtrl = TextEditingController(text: active?.sshPassphrase ?? '');
    _remember = widget.store.rememberPassword;
  }

  @override
  void dispose() {
    _hostCtrl.dispose();
    _portCtrl.dispose();
    _sshPortCtrl.dispose();
    _userCtrl.dispose();
    _passCtrl.dispose();
    _keyCtrl.dispose();
    _passphraseCtrl.dispose();
    super.dispose();
  }

  String _assembleBaseUrl() {
    final raw = _hostCtrl.text.trim();
    if (raw.isEmpty) return '';
    final parsed = RouterProfile.parseAddressUrl(raw);
    final hasExplicitScheme =
        raw.startsWith('http://') || raw.startsWith('https://');
    final useHttps = hasExplicitScheme ? parsed.useHttps : _useHttps;
    final cleanHost = parsed.host.isNotEmpty ? parsed.host : raw;
    final defaultPort = useHttps ? 443 : 80;
    final typedPort = int.tryParse(_portCtrl.text.trim());
    final effectivePort =
        (hasExplicitScheme && raw.contains(':${parsed.port}'))
        ? parsed.port
        : (typedPort ?? defaultPort).clamp(1, 65535);
    final scheme = useHttps ? 'https' : 'http';
    final isDefault =
        (useHttps && effectivePort == 443) ||
        (!useHttps && effectivePort == 80);
    return isDefault
        ? '$scheme://$cleanHost'
        : '$scheme://$cleanHost:$effectivePort';
  }

  Future<void> _importPrivateKeyFile() async {
    dismissKeyboardFocus();
    final picked = await widget.store.prefs.pickFile();
    if (picked == null) return;
    final copy = File(picked.path);
    try {
      if (!mounted) return;
      final text = await copy.readAsString();
      if (!mounted) return;
      _keyCtrl.text = text.trim();
      setState(() {});
      showToast(
        context,
        tr("已导入私钥文件 {0}", [picked.name]),
        level: ui.BannerLevel.success,
      );
    } catch (e) {
      if (mounted) {
        showToast(context, tr("读取私钥文件失败：{0}", [e]), level: ui.BannerLevel.error);
      }
    } finally {
      try {
        await copy.delete();
      } on FileSystemException {
        // The OS may already have removed the temporary import.
      }
    }
  }

  Future<void> _submit() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final baseUrl = _assembleBaseUrl();
    if (baseUrl.isEmpty) {
      showToast(context, tr("请输入路由器 IP 或域名"), level: ui.BannerLevel.error);
      return;
    }
    if (_sshAuthMode == SshAuthMode.privateKey) {
      final keyErr = SshService.validatePrivateKey(
        _keyCtrl.text.trim(),
        _passphraseCtrl.text,
      );
      if (keyErr != null) {
        showToast(context, keyErr, level: ui.BannerLevel.error);
        return;
      }
    }
    final parsedSshPort =
        (int.tryParse(_sshPortCtrl.text.trim()) ?? 22).clamp(1, 65535);
    final res = await widget.store.login(
      baseUrl: baseUrl,
      user: _userCtrl.text,
      password: _passCtrl.text,
      remember: _remember,
      sshPort: parsedSshPort,
      sshAuthMode: _sshAuthMode,
      sshPrivateKey: _keyCtrl.text.trim(),
      sshPassphrase: _passphraseCtrl.text,
    );
    if (mounted && !res.ok) {
      showToast(context, res.message, level: ui.BannerLevel.error);
    }
  }

  Future<void> _enterDemo() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final res = await widget.store.enterDemoMode();
    if (mounted) {
      showActionToast(context, res);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final dark = cs.brightness == Brightness.dark;
    final store = widget.store;
    final isIOS = defaultTargetPlatform == TargetPlatform.iOS;
    final title = Text(
      'MyWRT',
      textAlign: TextAlign.center,
      style: ui.AppTextStyle.title1.of(context, emphasized: true),
    );
    final demoButton = ui.TonalButton(
      label: isIOS ? tr("测试模式") : tr("体验测试模式（模拟路由器）"),
      glyph: AppIcons.flask,
      onPressed: store.loggingIn ? null : _enterDemo,
    );
    final overlayStyle = SystemUiOverlayStyle(
      statusBarColor: const Color(0x00000000),
      statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
      statusBarBrightness: dark ? Brightness.dark : Brightness.light,
      systemStatusBarContrastEnforced: false,
      systemNavigationBarColor: const Color(0x00000000),
      systemNavigationBarContrastEnforced: false,
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyle,
      child: ui.Surface(
        color: ui.SurfaceLevel.page.colorOf(cs),
        child: ThemeGradientBackground(
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: isIOS ? 14 : 24,
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (isIOS)
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 12,
                          runSpacing: 12,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              spacing: 12,
                              children: [
                                const MyWrtBrandIcon(size: 52, radius: 15),
                                Flexible(child: title),
                              ],
                            ),
                            demoButton,
                          ],
                        )
                      else ...[
                        const Center(
                          child: MyWrtBrandIcon(size: 76, radius: 22),
                        ),
                        const SizedBox(height: 14),
                        title,
                      ],
                      const SizedBox(height: 20),
                      DashboardCard(
                        padding: const EdgeInsets.all(20),
                        child: ui.FilledInputTheme(
                          borderRadius: ui.AppRadius.all(16),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 13,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            spacing: 14,
                            children: [
                              _FieldGroup(
                                label: tr("连接协议"),
                                child: ui.SegmentedControl<bool>(
                                  value: _useHttps,
                                  segments: const [
                                    (false, 'HTTP'),
                                    (true, 'HTTPS'),
                                  ],
                                  onChanged: (v) {
                                    setState(() {
                                      _useHttps = v;
                                      final curPort = _portCtrl.text.trim();
                                      if (v && curPort == '80') {
                                        _portCtrl.text = '443';
                                      }
                                      if (!v && curPort == '443') {
                                        _portCtrl.text = '80';
                                      }
                                    });
                                  },
                                ),
                              ),
                              Row(
                                spacing: 10,
                                children: [
                                  Expanded(
                                    flex: 2,
                                    child: _FieldGroup(
                                      label: tr("IP / 域名"),
                                      child: ui.TextField(
                                        controller: _hostCtrl,
                                        keyboardType: TextInputType.url,
                                        textInputAction: TextInputAction.next,
                                        decoration: const ui.InputDecoration(
                                          hintText: '10.0.0.1',
                                        ),
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    child: _FieldGroup(
                                      label: tr("Web 端口"),
                                      child: ui.TextField(
                                        controller: _portCtrl,
                                        keyboardType: TextInputType.number,
                                        textInputAction: TextInputAction.next,
                                        decoration: ui.InputDecoration(
                                          hintText: _useHttps ? '443' : '80',
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              Row(
                                spacing: 10,
                                children: [
                                  Expanded(
                                    flex: 2,
                                    child: _FieldGroup(
                                      label: tr("账号"),
                                      child: ui.TextField(
                                        controller: _userCtrl,
                                        textInputAction: TextInputAction.next,
                                        decoration: const ui.InputDecoration(
                                          hintText: 'root',
                                        ),
                                      ),
                                    ),
                                  ),
                                  Expanded(
                                    child: _FieldGroup(
                                      label: tr("SSH 端口"),
                                      child: ui.TextField(
                                        controller: _sshPortCtrl,
                                        keyboardType: TextInputType.number,
                                        textInputAction: TextInputAction.next,
                                        decoration: const ui.InputDecoration(
                                          hintText: '22',
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              _FieldGroup(
                                label: tr("路由器管理密码（uBus / SSH）"),
                                child: ui.SecretTextFormField(
                                  controller: _passCtrl,
                                  textInputAction:
                                      _sshAuthMode == SshAuthMode.privateKey
                                      ? TextInputAction.next
                                      : TextInputAction.done,
                                  onFieldSubmitted:
                                      _sshAuthMode == SshAuthMode.privateKey
                                      ? null
                                      : (_) => _submit(),
                                  decoration: ui.InputDecoration(
                                    hintText: tr("输入管理员密码"),
                                  ),
                                ),
                              ),
                              _FieldGroup(
                                label: tr("SSH 登录方式"),
                                child: ui.SegmentedControl<SshAuthMode>(
                                  value: _sshAuthMode,
                                  segments: [
                                    (SshAuthMode.password, tr("密码登录")),
                                    (SshAuthMode.privateKey, tr("私钥登录")),
                                  ],
                                  onChanged: (m) =>
                                      setState(() => _sshAuthMode = m),
                                ),
                              ),
                              if (_sshAuthMode == SshAuthMode.privateKey) ...[
                                Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  spacing: 6,
                                  children: [
                                    Row(
                                      spacing: 8,
                                      children: [
                                        Expanded(
                                          child: Padding(
                                            padding: const EdgeInsets.only(
                                              left: 4,
                                            ),
                                            child: Text(
                                              tr("SSH 私钥内容 (OpenSSH / PEM)"),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: ui.AppTextStyle.footnote
                                                  .of(context, emphasized: true)
                                                  .copyWith(
                                                    color: cs.onSurfaceVariant,
                                                  ),
                                            ),
                                          ),
                                        ),
                                        ui.TonalChip(
                                          label: tr("从文件导入"),
                                          color: cs.primaryContainer,
                                          foregroundColor:
                                              cs.onPrimaryContainer,
                                          onPressed: _importPrivateKeyFile,
                                        ),
                                      ],
                                    ),
                                    ui.TextField(
                                      controller: _keyCtrl,
                                      decoration: const ui.InputDecoration(
                                        hintText:
                                            '-----BEGIN OPENSSH PRIVATE KEY-----',
                                      ),
                                      minLines: 3,
                                      maxLines: 5,
                                    ),
                                  ],
                                ),
                                _FieldGroup(
                                  label: tr("私钥口令 Passphrase（无加密可留空）"),
                                  child: ui.SecretTextFormField(
                                    controller: _passphraseCtrl,
                                    textInputAction: TextInputAction.done,
                                    onFieldSubmitted: (_) => _submit(),
                                    decoration: ui.InputDecoration(
                                      hintText: tr("可选密钥解密口令"),
                                    ),
                                  ),
                                ),
                              ],
                              DashboardBlock(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 10,
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        tr("记住密码并自动登录"),
                                        style: ui.AppTextStyle.subheadline.of(
                                          context,
                                          emphasized: true,
                                        ),
                                      ),
                                    ),
                                    ui.Switch(
                                      value: _remember,
                                      onChanged: (v) =>
                                          setState(() => _remember = v),
                                    ),
                                  ],
                                ),
                              ),
                              if (store.loginError != null &&
                                  store.loginError!.isNotEmpty)
                                Builder(
                                  builder: (context) {
                                    final errText = store.loginError!;
                                    final hasHint =
                                        ErrorCodeHint.resolve(errText) != null;
                                    return DashboardBlock(
                                      fill: cs.errorContainer,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 10,
                                      ),
                                      onPressed: hasHint
                                          ? () => showErrorCodeDialog(
                                              context,
                                              message: errText,
                                            )
                                          : null,
                                      child: Row(
                                        spacing: 10,
                                        children: [
                                          Expanded(
                                            child: Text(
                                              errText,
                                              style: ui.AppTextStyle.footnote
                                                  .of(context)
                                                  .copyWith(
                                                    color: cs.onErrorContainer,
                                                  ),
                                            ),
                                          ),
                                          if (hasHint)
                                            StatusPill(
                                              label: tr("排查提示"),
                                              tone: StatusTone.error,
                                              compact: true,
                                              onPressed: () =>
                                                  showErrorCodeDialog(
                                                    context,
                                                    message: errText,
                                                  ),
                                            ),
                                        ],
                                      ),
                                    );
                                  },
                                ),
                              SizedBox(
                                height: 48,
                                child: ui.FilledButton(
                                  onPressed: store.loggingIn ? null : _submit,
                                  child: store.loggingIn
                                      ? Row(
                                          mainAxisSize: MainAxisSize.min,
                                          spacing: 10,
                                          children: [
                                            ui.ActivityIndicator(size: 18),
                                            Text(tr("连接中…")),
                                          ],
                                        )
                                      : Text(tr("连接")),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final preset in const [
                            '10.0.0.1',
                            '192.168.1.1',
                          ])
                            ui.Chip(
                              label: preset,
                              selected: _hostCtrl.text.trim() == preset,
                              onPressed: () {
                                setState(() => _hostCtrl.text = preset);
                              },
                            ),
                        ],
                      ),
                      if (!isIOS) ...[
                        const SizedBox(height: 16),
                        Center(child: demoButton),
                      ],
                      Center(child: LoginDiagnosticButton(store: widget.store)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FieldGroup extends StatelessWidget {
  const _FieldGroup({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 6,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4),
          child: Text(
            label,
            style: ui.AppTextStyle.footnote
                .of(context, emphasized: true)
                .copyWith(color: cs.onSurfaceVariant),
          ),
        ),
        child,
      ],
    );
  }
}
