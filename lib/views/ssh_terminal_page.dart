import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/icons/icons.dart' as ui;
import 'package:prism_ui/prism_ui.dart' as ui;
import 'package:xterm/core.dart';

import '../data/demo_router_backend.dart';
import '../data/router_store.dart';
import '../data/ssh_service.dart';
import '../data/app_logger.dart';
import '../ui/app_icons.dart';
import '../ui/dashboard_chrome.dart';

import 'package:maofan_router/ui/language.dart';

/// Pure Prism-UI interactive SSH terminal powered by `dartssh2` + `xterm/core`
/// (zero Material 3 dependency, full ANSI 16/256/RGB colors & IME keyboard support).
class SshTerminalPage extends StatefulWidget {
  const SshTerminalPage({super.key, required this.store});

  final RouterStore store;

  @override
  State<SshTerminalPage> createState() => _SshTerminalPageState();
}

enum _SshConnState { connecting, connected, disconnected }

class _SshTerminalPageState extends State<SshTerminalPage>
    implements TextInputClient {
  late final Terminal _terminal;
  final FocusNode _focusNode = FocusNode();
  final ScrollController _scrollCtrl = ScrollController();

  SSHClient? _sshClient;
  SSHSession? _session;
  StreamSubscription<Uint8List>? _stdoutSub;
  StreamSubscription<Uint8List>? _stderrSub;
  TextInputConnection? _textConn;

  _SshConnState _connState = _SshConnState.connecting;
  String? _errorMsg;
  bool _demoMode = false;
  final StringBuffer _demoInputBuf = StringBuffer();
  bool _ctrlLatched = false;
  bool _altLatched = false;
  double _fontSize = 13.0;
  int get _cols => _terminal.viewWidth;
  int get _rows => _terminal.viewHeight;
  bool _connecting = false;
  late final int _boundSession;
  late final String _boundEndpoint;
  bool _connectionInvalid = false;
  String _endpoint() {
    final p = widget.store.terminalProfile;
    return '${p.id}|${p.sshHost}|${p.sshPort}|${p.username}|${p.sshAuthMode}';
  }
  bool get _bindingCurrent => !_connectionInvalid &&
      !widget.store.isDisposed && widget.store.sessionGen == _boundSession &&
      _endpoint() == _boundEndpoint;
  void _validateBinding() {
    if (!mounted || _bindingCurrent || _connectionInvalid) return;
    _connectionInvalid = true;
    _connectGen++;
    _demoMode = false;
    _connecting = false;
    _session?.close();
    _sshClient?.close();
    unawaited(_disconnect(silent: true));
    setState(() {
      _connState = _SshConnState.disconnected;
      _errorMsg = tr("路由器连接已切换，请重新打开终端");
    });
  }
  int _connectGen = 0;
  bool _autoFollow = true;
  final _bufferRevision = ValueNotifier(0);
  final _glyphs = _TerminalGlyphs();
  bool _followScheduled = false;
  TextEditingValue _lastEditingValue = const TextEditingValue(
    text: _sentinel,
    selection: TextSelection.collapsed(offset: _sentinel.length),
  );

  static const _ansi16 = <Color>[
    Color(0xFF1E222A),
    Color(0xFFE06C75),
    Color(0xFF98C379),
    Color(0xFFE5C07B),
    Color(0xFF61AFEF),
    Color(0xFFC678DD),
    Color(0xFF56B6C2),
    Color(0xFFABB2BF),
    Color(0xFF5C6370),
    Color(0xFFF08088),
    Color(0xFFB5E08F),
    Color(0xFFF3D48B),
    Color(0xFF7EC8FF),
    Color(0xFFDB96F0),
    Color(0xFF7AD6E1),
    Color(0xFFFFFFFF),
  ];

  @override
  void initState() {
    super.initState();
    _boundSession = widget.store.sessionGen;
    _boundEndpoint = _endpoint();
    widget.store.sessionRevision.addListener(_validateBinding);
    widget.store.profilesRevision.addListener(_validateBinding);
    _terminal = Terminal(maxLines: 3000);
    _terminal.onOutput = _handleTerminalOutput;
    _terminal.onResize = _handleTerminalResize;
    _terminal.addListener(_onTerminalBufferChanged);
    _scrollCtrl.addListener(_onScrollChanged);
    unawaited(_connect());
  }

  @override
  void dispose() {
    widget.store.sessionRevision.removeListener(_validateBinding);
    widget.store.profilesRevision.removeListener(_validateBinding);
    _connectGen++;
    _terminal.removeListener(_onTerminalBufferChanged);
    _scrollCtrl.removeListener(_onScrollChanged);
    _closeTextInput();
    unawaited(_disconnect(silent: true));
    _focusNode.dispose();
    _scrollCtrl.dispose();
    _bufferRevision.dispose();
    _glyphs.dispose();
    super.dispose();
  }

  void _onScrollChanged() {
    if (!mounted || !_scrollCtrl.hasClients) return;
    final pos = _scrollCtrl.position;
    final distFromBottom = pos.maxScrollExtent - pos.pixels;
    _autoFollow = distFromBottom <= 48.0;
  }

  void _onTerminalBufferChanged() {
    if (!mounted) return;
    _bufferRevision.value++;
    _followAfterLayout();
  }

  void _followAfterLayout() {
    if (!_autoFollow || _followScheduled) return;
    _followScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _followScheduled = false;
      if (!mounted || !_autoFollow || !_scrollCtrl.hasClients) return;
      final pos = _scrollCtrl.position;
      if (pos.pixels != pos.maxScrollExtent && !pos.isScrollingNotifier.value) {
        _scrollCtrl.jumpTo(pos.maxScrollExtent);
      }
    });
  }

  Future<void> _disconnect({bool silent = false}) async {
    await _stdoutSub?.cancel();
    await _stderrSub?.cancel();
    _stdoutSub = null;
    _stderrSub = null;
    _session?.close();
    _session = null;
    _sshClient?.close();
    _sshClient = null;
    if (!silent && mounted) {
      setState(() => _connState = _SshConnState.disconnected);
    }
  }

  Future<void> _connect() async {
    if (_connecting || !_bindingCurrent) return;
    _connecting = true;
    final gen = ++_connectGen;
    if (mounted) {
      setState(() {
        _connState = _SshConnState.connecting;
        _errorMsg = null;
      });
    }
    try {
      await _disconnect(silent: true);
      if (!mounted || gen != _connectGen) return;
      final profile = widget.store.terminalProfile;
      final demo = widget.store.activeDemoBackend;
      if (demo != null) {
        _demoMode = true;
        _demoInputBuf.clear();
        _terminal.write(
          tr(
            "\r\n\u001b[36m已进入测试路由器模拟 SSH 终端 ({0}@{1})\u001b[0m\r\n\u001b[32mBusyBox v1.36.1 (ImmortalWrt 24.10.2 Demo · MaoFan)\u001b[0m\r\n输入 \u001b[33mhelp\u001b[0m 查看支持的模拟命令（如 uname -a, uptime, ip a, uci show, ps, logread）。\r\n\r\n",
            [profile.username, demo.hostname],
          ),
        );
        _writeDemoPrompt(demo);
        setState(() => _connState = _SshConnState.connected);
        return;
      }
      _demoMode = false;
      _terminal.write(
        tr("\r\n\u001b[36m正在连接 {0}@{1}:{2}...\u001b[0m\r\n", [
          profile.username,
          profile.sshHost,
          profile.sshPort,
        ]),
      );
      final requestedCols = _cols;
      final requestedRows = _rows;
      final res = await widget.store.sshService.openShell(
        profile,
        width: requestedCols,
        height: requestedRows,
      );
      if (!mounted || gen != _connectGen) {
        res.session.close();
        res.client.close();
        return;
      }
      _sshClient = res.client;
      _session = res.session;
      // The keyboard or orientation may have changed during connection.
      if (_cols != requestedCols || _rows != requestedRows || _rows < 8) {
        res.session.resizeTerminal(_cols, _rows);
      }

      final stdoutDecoder = const Utf8Decoder(allowMalformed: true)
          .startChunkedConversion(
            StringConversionSink.fromStringSink(_TerminalWriteSink(_terminal)),
          );
      final stderrDecoder = const Utf8Decoder(allowMalformed: true)
          .startChunkedConversion(
            StringConversionSink.fromStringSink(_TerminalWriteSink(_terminal)),
          );

      _stdoutSub = res.session.stdout.listen(
        (bytes) {
          AppLogger.instance.event('terminal.stdout', {'bytes': bytes.length});
          stdoutDecoder.add(bytes);
        },
        onDone: () {
          AppLogger.instance.event('terminal.closed');
          stdoutDecoder.close();
          if (mounted && gen == _connectGen) {
            setState(() => _connState = _SshConnState.disconnected);
            _terminal.write(tr("\r\n\u001b[33m[SSH 会话已关闭]\u001b[0m\r\n"));
          }
        },
      );
      _stderrSub = res.session.stderr.listen(
        (bytes) {
          AppLogger.instance.event('terminal.stderr', {'bytes': bytes.length});
          stderrDecoder.add(bytes);
        },
        onDone: stderrDecoder.close,
      );

      setState(() => _connState = _SshConnState.connected);
    } on SshServiceException catch (e) {
      if (!mounted || gen != _connectGen) return;
      setState(() {
        _connState = _SshConnState.disconnected;
        _errorMsg = e.message;
      });
      _terminal.write(tr("\r\n\u001b[31m连接失败：{0}\u001b[0m\r\n", [e.message]));
    } catch (e) {
      if (!mounted || gen != _connectGen) return;
      setState(() {
        _connState = _SshConnState.disconnected;
        _errorMsg = e.toString();
      });
      _terminal.write(tr("\r\n\u001b[31m连接异常：{0}\u001b[0m\r\n", [e]));
    } finally {
      if (gen == _connectGen) {
        _connecting = false;
      }
    }
  }

  void _writeDemoPrompt(DemoRouterBackend demo) {
    _terminal.write('\x1b[32mroot@${demo.hostname}\x1b[0m:\x1b[34m~\x1b[0m# ');
  }

  void _handleDemoTerminalOutput(String data) {
    final demo = widget.store.activeDemoBackend;
    if (demo == null) return;
    for (final rune in data.runes) {
      if (rune == 3) {
        // Ctrl+C
        _demoInputBuf.clear();
        _terminal.write('^C\r\n');
        _writeDemoPrompt(demo);
        continue;
      }
      if (rune == 12) {
        // Ctrl+L
        _terminal.write('\x1b[2J\x1b[H');
        _writeDemoPrompt(demo);
        _terminal.write(_demoInputBuf.toString());
        continue;
      }
      if (rune == 13 || rune == 10) {
        final cmd = _demoInputBuf.toString().trim();
        _demoInputBuf.clear();
        _terminal.write('\r\n');
        if (cmd == 'clear') {
          _terminal.write('\x1b[2J\x1b[H');
          _writeDemoPrompt(demo);
          continue;
        }
        if (cmd == 'exit') {
          _terminal.write(tr("\u001b[33m[模拟 SSH 会话已关闭]\u001b[0m\r\n"));
          _demoMode = false;
          if (mounted) {
            setState(() => _connState = _SshConnState.disconnected);
          }
          return;
        }
        if (cmd.isNotEmpty) {
          final out = demo.runShellCommand(cmd);
          if (out.isNotEmpty) {
            _terminal.write('$out\r\n');
          }
        }
        _writeDemoPrompt(demo);
        continue;
      }
      if (rune == 127 || rune == 8) {
        final cur = _demoInputBuf.toString();
        if (cur.isNotEmpty) {
          final chars = cur.runes.toList();
          chars.removeLast();
          _demoInputBuf
            ..clear()
            ..write(String.fromCharCodes(chars));
          _terminal.write('\b \b');
        }
        continue;
      }
      if (rune >= 32) {
        final ch = String.fromCharCode(rune);
        _demoInputBuf.write(ch);
        _terminal.write(ch);
      }
    }
  }

  void _handleTerminalOutput(String data) {
    if (!_bindingCurrent) { _validateBinding(); return; }
    if (data.contains('\r') || data.contains('\n')) {
      AppLogger.instance.event('terminal.submit', {'demo': _demoMode});
    }
    if (_demoMode) {
      _handleDemoTerminalOutput(data);
      return;
    }
    final s = _session;
    if (s == null) return;
    s.write(Uint8List.fromList(utf8.encode(data)));
  }

  void _handleTerminalResize(int w, int h, int pw, int ph) {
    _session?.resizeTerminal(w, h, pw, ph);
  }

  // ---- Soft Keyboard TextInputClient ----

  static const _sentinel = '     ';

  void _openTextInput() {
    _focusNode.requestFocus();
    if (_textConn != null && _textConn!.attached) {
      _textConn!.show();
      return;
    }
    _textConn = TextInput.attach(
      this,
      const TextInputConfiguration(
        inputType: TextInputType.text,
        autocorrect: false,
        enableSuggestions: false,
        inputAction: TextInputAction.newline,
        keyboardAppearance: Brightness.dark,
      ),
    );
    _resetEditingState();
    _textConn!.show();
  }

  void _resetEditingState() {
    _lastEditingValue = const TextEditingValue(
      text: _sentinel,
      selection: TextSelection.collapsed(offset: _sentinel.length),
    );
    _textConn?.setEditingState(_lastEditingValue);
  }

  void _closeTextInput() {
    _textConn?.close();
    _textConn = null;
  }

  @override
  TextEditingValue? get currentTextEditingValue => _lastEditingValue;

  @override
  AutofillScope? get currentAutofillScope => null;

  @override
  void updateEditingValue(TextEditingValue value) {
    _lastEditingValue = value;
    // Allow Android/CJK IME pre-edit composition (e.g. Pinyin candidates) to
    // finish without dispatching partial syllables or resetting composing state.
    if (value.composing.isValid && !value.composing.isCollapsed) {
      return;
    }
    final text = value.text;
    if (text.length < _sentinel.length) {
      final deletes = _sentinel.length - text.length;
      for (var i = 0; i < deletes; i++) {
        _terminal.keyInput(TerminalKey.backspace);
      }
      _autoFollow = true;
      _resetEditingState();
      return;
    }
    if (text.length > _sentinel.length) {
      final added = text.startsWith(_sentinel)
          ? text.substring(_sentinel.length)
          : text;
      _autoFollow = true;
      _sendTypedText(added);
      _resetEditingState();
    }
  }

  void _sendTypedText(String text) {
    if (text.isEmpty) return;
    if ((_ctrlLatched || _altLatched) && text.length == 1) {
      final code = text.toLowerCase().codeUnitAt(0);
      _terminal.charInput(code, ctrl: _ctrlLatched, alt: _altLatched);
      setState(() {
        _ctrlLatched = false;
        _altLatched = false;
      });
      return;
    }
    _terminal.textInput(text);
  }

  @override
  void performAction(TextInputAction action) {
    _terminal.keyInput(TerminalKey.enter);
    _resetEditingState();
  }

  @override
  void updateFloatingCursor(RawFloatingCursorPoint point) {}

  @override
  void showAutocorrectionPromptRect(int start, int end) {}

  @override
  void connectionClosed() {
    _textConn = null;
  }

  @override
  void insertTextPlaceholder(Size size) {}

  @override
  void removeTextPlaceholder() {}

  @override
  void performPrivateCommand(String action, Map<String, dynamic> data) {}

  @override
  void showToolbar() {}

  @override
  void didChangeInputControl(
    TextInputControl? oldControl,
    TextInputControl? newControl,
  ) {}

  @override
  void insertContent(KeyboardInsertedContent content) {}

  @override
  void performSelector(String selectorName) {}

  @override
  bool onFocusReceived() {
    return false;
  }

  Future<void> _pasteClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text != null && text.isNotEmpty) {
      _terminal.paste(text);
    }
  }

  void _sendQuickCommand(String cmd) {
    if (_connState != _SshConnState.connected) {
      showToast(context, tr("请先建立 SSH 连接"), level: ui.BannerLevel.warning);
      return;
    }
    _terminal.textInput('$cmd\r');
  }

  @override
  Widget build(BuildContext context) {
    if (ui.Theme.brightnessOf(context) == Brightness.dark) {
      return _buildTerminal(context);
    }
    return ui.Theme(
      data: ui.ThemeData(brightness: Brightness.dark),
      child: Builder(builder: _buildTerminal),
    );
  }

  Widget _buildTerminal(BuildContext context) {
    final cs = context.colorScheme;
    final profile = widget.store.terminalProfile;

    final statusColor = switch (_connState) {
      _SshConnState.connecting => cs.warning,
      _SshConnState.connected => cs.success,
      _SshConnState.disconnected => cs.destructive,
    };
    final statusText = switch (_connState) {
      _SshConnState.connecting => tr("连接中"),
      _SshConnState.connected => tr("已连接"),
      _SshConnState.disconnected => tr("已断开"),
    };

    return ui.PrismScaffold(
      backgroundColor: const Color(0xFF0E1015),
      bar: RouterScaffoldBar(
        showBack: true,
        backgroundColor: const Color(0xFF0E1015),
        title: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            Flexible(
              child: Text(
                '${profile.username}@${profile.sshHost}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            StatusPill(
              label: statusText,
              color: statusColor,
              compact: true,
              showDot: true,
            ),
          ],
        ),
        pillActions: [
          ui.IconButton(
            tooltip: tr("重连 SSH"),
            onPressed: (_connecting || _connState == _SshConnState.connecting)
                ? null
                : _connect,
            icon: const ui.GlyphIcon(AppIcons.refresh, size: 19),
          ),
          ui.IconButton(
            tooltip: tr("粘贴"),
            onPressed: _pasteClipboard,
            icon: const ui.GlyphIcon(ui.Glyphs.copy, size: 18),
          ),
        ],
        menuItemsBuilder: () => [
          ui.PopupMenuItem(
            label: tr("弹出键盘"),
            glyph: AppIcons.ssh,
            onPressed: _openTextInput,
          ),
          ui.PopupMenuItem(
            label: tr("查看系统内核 (uname -a)"),
            glyph: AppIcons.cpu,
            section: const ui.PopupMenuSection(),
            onPressed: () => _sendQuickCommand('uname -a'),
          ),
          ui.PopupMenuItem(
            label: tr("内存占用 (free -m)"),
            glyph: AppIcons.realtimeChart,
            onPressed: () => _sendQuickCommand('free -m'),
          ),
          ui.PopupMenuItem(
            label: tr("网络接口 (ip a)"),
            glyph: AppIcons.ethernet,
            onPressed: () => _sendQuickCommand('ip a'),
          ),
          ui.PopupMenuItem(
            label: tr("进程快照 (top -b -n 1)"),
            glyph: AppIcons.connections,
            onPressed: () => _sendQuickCommand('top -b -n 1 | head -n 25'),
          ),
          ui.PopupMenuItem(
            label: tr("系统日志 (logread -l 30)"),
            glyph: AppIcons.system,
            onPressed: () => _sendQuickCommand('logread -l 30'),
          ),
          ui.PopupMenuItem(
            label: tr("清屏 (clear)"),
            glyph: AppIcons.reset,
            section: const ui.PopupMenuSection(),
            onPressed: () => _sendQuickCommand('clear'),
          ),
        ],
      ),
      body: Builder(
        builder: (bodyCtx) {
          final topClear =
              ui.FloatingBarScope.of(bodyCtx) ??
              MediaQuery.paddingOf(bodyCtx).top;
          final bottomSafe = MediaQuery.paddingOf(bodyCtx).bottom;
          return Column(
            children: [
              SizedBox(height: topClear),
              if (_errorMsg != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
                  child: Row(
                    spacing: 8,
                    children: [
                      Expanded(
                        child: Text(
                          _errorMsg!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: cs.destructive, fontSize: 12),
                        ),
                      ),
                      ui.TonalChip(
                        label: tr("重连"),
                        color: cs.primaryContainer,
                        foregroundColor: cs.onPrimaryContainer,
                        onPressed: _connect,
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: Focus(
                  focusNode: _focusNode,
                  onKeyEvent: (_, event) {
                    if (event is KeyDownEvent || event is KeyRepeatEvent) {
                      final key = event.logicalKey;
                      if (key == LogicalKeyboardKey.enter) {
                        _terminal.keyInput(TerminalKey.enter);
                        return KeyEventResult.handled;
                      }
                      if (key == LogicalKeyboardKey.backspace) {
                        _terminal.keyInput(TerminalKey.backspace);
                        return KeyEventResult.handled;
                      }
                      if (key == LogicalKeyboardKey.tab) {
                        _terminal.keyInput(TerminalKey.tab);
                        return KeyEventResult.handled;
                      }
                      if (key == LogicalKeyboardKey.escape) {
                        _terminal.keyInput(TerminalKey.escape);
                        return KeyEventResult.handled;
                      }
                      if (key == LogicalKeyboardKey.arrowUp) {
                        _terminal.keyInput(TerminalKey.arrowUp);
                        return KeyEventResult.handled;
                      }
                      if (key == LogicalKeyboardKey.arrowDown) {
                        _terminal.keyInput(TerminalKey.arrowDown);
                        return KeyEventResult.handled;
                      }
                      if (key == LogicalKeyboardKey.arrowLeft) {
                        _terminal.keyInput(TerminalKey.arrowLeft);
                        return KeyEventResult.handled;
                      }
                      if (key == LogicalKeyboardKey.arrowRight) {
                        _terminal.keyInput(TerminalKey.arrowRight);
                        return KeyEventResult.handled;
                      }
                      final ch = event.character;
                      if (ch != null && ch.isNotEmpty) {
                        _sendTypedText(ch);
                        return KeyEventResult.handled;
                      }
                    }
                    return KeyEventResult.ignored;
                  },
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _openTextInput,
                    child: LayoutBuilder(builder: _buildViewport),
                  ),
                ),
              ),

              // Shortcut Keybar pinned cleanly above IME keyboard (PrismScaffold
              // already shifts body up by viewInsets.bottom, so only safe-area pad).
              Container(
                color: const Color(0xFF171A22),
                padding: EdgeInsets.fromLTRB(8, 6, 8, bottomSafe + 6),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    spacing: 6,
                    children: [
                      _TermKeyChip(
                        label: 'ESC',
                        onTap: () => _terminal.keyInput(TerminalKey.escape),
                      ),
                      _TermKeyChip(
                        label: 'TAB',
                        onTap: () => _terminal.keyInput(TerminalKey.tab),
                      ),
                      _TermKeyChip(
                        label: 'CTRL',
                        active: _ctrlLatched,
                        onTap: () =>
                            setState(() => _ctrlLatched = !_ctrlLatched),
                      ),
                      _TermKeyChip(
                        label: 'ALT',
                        active: _altLatched,
                        onTap: () => setState(() => _altLatched = !_altLatched),
                      ),
                      _TermKeyChip(
                        label: 'Ctrl+C',
                        onTap: () => _terminal.charInput(0x63, ctrl: true),
                      ),
                      _TermKeyChip(
                        label: '↑',
                        onTap: () => _terminal.keyInput(TerminalKey.arrowUp),
                      ),
                      _TermKeyChip(
                        label: '↓',
                        onTap: () => _terminal.keyInput(TerminalKey.arrowDown),
                      ),
                      _TermKeyChip(
                        label: '←',
                        onTap: () => _terminal.keyInput(TerminalKey.arrowLeft),
                      ),
                      _TermKeyChip(
                        label: '→',
                        onTap: () => _terminal.keyInput(TerminalKey.arrowRight),
                      ),
                      _TermKeyChip(label: tr("键盘"), onTap: _openTextInput),
                      _TermKeyChip(
                        label: 'A-',
                        onTap: () => setState(
                          () => _fontSize = (_fontSize - 1).clamp(9.0, 20.0),
                        ),
                      ),
                      _TermKeyChip(
                        label: 'A+',
                        onTap: () => setState(
                          () => _fontSize = (_fontSize + 1).clamp(9.0, 20.0),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildViewport(BuildContext context, BoxConstraints constraints) {
    const padding = EdgeInsets.symmetric(horizontal: 8, vertical: 6);
    final cellW = _glyphs
        .layout(0x4D, _fontSize, const Color(0xFFFFFFFF), 0)
        .width;
    final cellH = _fontSize * 1.32;
    final width = constraints.maxWidth - padding.horizontal;
    final height = constraints.maxHeight - padding.vertical;
    if (width < cellW || height < cellH) return const SizedBox.shrink();
    final cols = (width / cellW).floor();
    final rows = (height / cellH).floor();
    if (cols != _cols || rows != _rows) {
      // xterm.resize mutates the buffer without notifying its listeners.
      // Resize before reading the line count and cursor for this frame.
      _terminal.resize(cols, rows, width.round(), height.round());
      _followAfterLayout();
    }
    return ValueListenableBuilder(
      valueListenable: _bufferRevision,
      builder: (context, revision, _) => ListView.builder(
        controller: _scrollCtrl,
        padding: padding,
        itemExtent: cellH,
        itemCount: _terminal.buffer.height,
        itemBuilder: (_, row) => CustomPaint(
          painter: _PrismTerminalPainter(
            terminal: _terminal,
            glyphs: _glyphs,
            fontSize: _fontSize,
            cellWidth: cellW,
            cellHeight: cellH,
            palette: _ansi16,
            revision: revision,
            row: row,
            gridSize: (cols, rows),
            cursorX: _terminal.buffer.cursorX,
            cursorY: _terminal.buffer.absoluteCursorY,
          ),
        ),
      ),
    );
  }
}

class _TermKeyChip extends StatelessWidget {
  const _TermKeyChip({
    required this.label,
    required this.onTap,
    this.active = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: active ? cs.primary : const Color(0xFF252A36),
          borderRadius: BorderRadius.circular(9),
        ),
        child: Text(
          label,
          style: const TextStyle(
            color: Color(0xFFE6EDF3),
            fontSize: 12,
            fontWeight: FontWeight.w600,
            fontFamily: 'monospace',
          ),
        ),
      ),
    );
  }
}

class _TerminalWriteSink implements StringSink {
  _TerminalWriteSink(this.terminal);
  final Terminal terminal;

  @override
  void write(Object? obj) {
    if (obj != null) terminal.write(obj.toString());
  }

  @override
  void writeAll(Iterable<dynamic> objects, [String separator = '']) {
    terminal.write(objects.join(separator));
  }

  @override
  void writeCharCode(int charCode) {
    terminal.write(String.fromCharCode(charCode));
  }

  @override
  void writeln([Object? obj = '']) {
    terminal.write('${obj ?? ''}\n');
  }
}

class _TerminalGlyphs {
  final _cache = <(int, double, Color, int), TextPainter>{};

  TextPainter layout(int code, double size, Color fg, int flags) {
    final key = (code, size, fg, flags);
    final cached = _cache[key];
    if (cached != null) return cached;
    if (_cache.length >= 512) _cache.remove(_cache.keys.first)?.dispose();
    return _cache[key] = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(code),
        style: TextStyle(
          color: fg,
          fontSize: size,
          height: 1,
          fontFamily: defaultTargetPlatform == TargetPlatform.iOS
              ? 'Menlo'
              : 'monospace',
          fontWeight: (flags & CellAttr.bold) != 0
              ? FontWeight.w700
              : FontWeight.w400,
          fontStyle: (flags & CellAttr.italic) != 0
              ? FontStyle.italic
              : FontStyle.normal,
          decoration: (flags & CellAttr.underline) != 0
              ? TextDecoration.underline
              : null,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
  }

  void dispose() {
    for (final glyph in _cache.values) {
      glyph.dispose();
    }
    _cache.clear();
  }
}

class _PrismTerminalPainter extends CustomPainter {
  _PrismTerminalPainter({
    required this.terminal,
    required this.glyphs,
    required this.fontSize,
    required this.cellWidth,
    required this.cellHeight,
    required this.palette,
    required this.revision,
    required this.row,
    required this.gridSize,
    required this.cursorX,
    required this.cursorY,
  });

  final Terminal terminal;
  final _TerminalGlyphs glyphs;
  final double fontSize;
  final double cellWidth;
  final double cellHeight;
  final List<Color> palette;
  final int revision;
  final int row;
  final (int, int) gridSize;
  final int cursorX;
  final int cursorY;

  static const _defaultFg = Color(0xFFE6EDF3);
  static const _defaultBg = Color(0xFF0E1015);

  Color _decodeColor(int raw, Color fallback) {
    final type = raw & CellColor.typeMask;
    final val = raw & CellColor.valueMask;
    switch (type) {
      case CellColor.named:
        return palette[val % palette.length];
      case CellColor.palette:
        if (val < 16) return palette[val];
        if (val < 232) {
          final idx = val - 16;
          final r = (idx ~/ 36) * 40 + (idx ~/ 36 > 0 ? 55 : 0);
          final g = ((idx % 36) ~/ 6) * 40 + (((idx % 36) ~/ 6) > 0 ? 55 : 0);
          final b = (idx % 6) * 40 + ((idx % 6) > 0 ? 55 : 0);
          return Color.fromARGB(255, r, g, b);
        }
        final gray = 8 + (val - 232) * 10;
        return Color.fromARGB(255, gray, gray, gray);
      case CellColor.rgb:
        return Color(0xFF000000 | val);
      default:
        return fallback;
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final buf = terminal.buffer;
    if (row >= buf.height) return;
    final cols = terminal.viewWidth;
    final cell = CellData.empty();
    final bgPaint = Paint();
    final cursorPaint = Paint()..color = const Color(0xCC61AFEF);
    final line = buf.lines[row];
    const y = 0.0;
    final limit = math.min(cols, line.length);

    for (var col = 0; col < limit; col++) {
      line.getCellData(col, cell);
      final width = cell.content >> CellContent.widthShift;
      // Cleared cells also have width zero. Only skip CJK continuations.
      if (width == 0 && col > 0 && line.getWidth(col - 1) == 2) continue;

      final flags = cell.flags;
      final inverse = (flags & CellAttr.inverse) != 0;
      var fg = _decodeColor(cell.foreground, _defaultFg);
      var bg = _decodeColor(cell.background, _defaultBg);
      if (inverse) {
        final tmp = fg;
        fg = bg;
        bg = tmp;
      }
      if ((flags & CellAttr.faint) != 0) {
        fg = fg.withValues(alpha: 0.55);
      }

      final cellSpan = math.max(1, width);
      final x = col * cellWidth;
      final isCursor =
          terminal.cursorVisibleMode &&
          row == cursorY &&
          cursorX >= col &&
          cursorX < col + cellSpan;

      if (bg != _defaultBg && !isCursor) {
        bgPaint.color = bg;
        canvas.drawRect(
          Rect.fromLTWH(x, y, cellWidth * cellSpan, cellHeight),
          bgPaint,
        );
      }

      if (isCursor) {
        canvas.drawRect(
          Rect.fromLTWH(x, y, cellWidth * cellSpan, cellHeight),
          cursorPaint,
        );
        fg = const Color(0xFF0E1015);
      }

      final codePoint = cell.content & CellContent.codepointMask;
      if (codePoint <= 0 ||
          codePoint == 32 ||
          (flags & CellAttr.invisible) != 0) {
        continue;
      }

      final tp = glyphs.layout(codePoint, fontSize, fg, flags);
      final dx = (cellWidth * cellSpan - tp.width) * 0.5;
      tp.paint(canvas, Offset(x + dx, (cellHeight - tp.height) * 0.5));
    }
  }

  @override
  bool shouldRepaint(covariant _PrismTerminalPainter old) =>
      revision != old.revision ||
      row != old.row ||
      gridSize != old.gridSize ||
      fontSize != old.fontSize ||
      cellWidth != old.cellWidth ||
      cellHeight != old.cellHeight ||
      cursorX != old.cursorX ||
      cursorY != old.cursorY ||
      !identical(terminal, old.terminal);
}
