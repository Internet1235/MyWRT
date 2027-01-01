import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as ui;

import '../data/app_logger.dart';
import '../data/router_store.dart';
import '../ui/app_icons.dart';
import '../ui/dashboard_chrome.dart';
import '../ui/language.dart';

class DiagnosticCapture extends StatefulWidget {
  const DiagnosticCapture({super.key, required this.store});

  final RouterStore store;

  @override
  State<DiagnosticCapture> createState() => _DiagnosticCaptureState();
}

class _DiagnosticCaptureState extends State<DiagnosticCapture> {
  final log = AppLogger.instance;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    log.state.addListener(_syncTimer);
    _syncTimer();
  }

  void _syncTimer() {
    _timer?.cancel();
    if (log.active) {
      _timer = Timer.periodic(
        const Duration(seconds: 1),
        (_) => setState(() {}),
      );
    }
  }

  @override
  void dispose() {
    log.state.removeListener(_syncTimer);
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _toggle() async {
    final store = widget.store;
    if (log.active) {
      store.logDiagnosticState('final');
      await log.stop(store.prefs.saveDiagnostic);
    } else if (log.state.value == CaptureState.retry) {
      await log.retry(store.prefs.saveDiagnostic);
    } else {
      await log.start(store.appVersionLabel);
      if (log.active) store.logDiagnosticState('initial');
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: log.state,
      builder: (context, state, _) {
        final busy =
            state == CaptureState.starting || state == CaptureState.saving;
        final label = switch (state) {
          CaptureState.recording => tr('结束采集并保存'),
          CaptureState.retry => tr('重新保存'),
          CaptureState.saving => tr('正在保存日志…'),
          CaptureState.starting => tr('正在准备采集…'),
          _ => tr('开始采集'),
        };
        return DashboardCard(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 10,
            children: [
              CardSectionTitle(
                glyph: AppIcons.logs,
                title: tr('诊断日志'),
                subtitle: log.active
                    ? tr('正在采集 · {0} 秒 · {1} 条', [
                        log.elapsed.inSeconds,
                        log.count,
                      ])
                    : null,
              ),
              Text(
                switch (state) {
                  CaptureState.retry => tr('保存失败，请检查存储空间和权限后重试。'),
                  CaptureState.failed => tr('无法写入日志，请检查存储空间后重新采集。'),
                  _ when log.savedPath != null => tr('已保存到 {0}', [
                    log.savedPath!,
                  ]),
                  _ =>
                    Platform.isIOS
                        ? tr('记录操作和同步过程，结束后自动保存到“文件”中的 MyWRT/Downloads。')
                        : tr('记录操作和同步过程，结束后自动保存到下载文件夹。'),
                },
                style: ui.AppTextStyle.footnote
                    .of(context)
                    .copyWith(
                      color:
                          state == CaptureState.retry ||
                              state == CaptureState.failed
                          ? context.colorScheme.destructive
                          : context.colorScheme.onSurfaceVariant,
                    ),
              ),
              ui.FilledButton(
                onPressed: busy ? null : _toggle,
                child: Text(label),
              ),
            ],
          ),
        );
      },
    );
  }
}

class LoginDiagnosticButton extends StatelessWidget {
  const LoginDiagnosticButton({super.key, required this.store});
  final RouterStore store;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: AppLogger.instance.state,
      builder: (context, state, _) => ui.TextButton(
        onPressed: () => ui.showSheet<void>(
          context: context,
          builder: (_) => SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: DiagnosticCapture(store: store),
            ),
          ),
        ),
        child: Text(tr(state == CaptureState.recording ? '正在采集日志' : '诊断日志')),
      ),
    );
  }
}
