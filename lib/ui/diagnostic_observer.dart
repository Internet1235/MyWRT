import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as ui;

import '../data/app_logger.dart';

class DiagnosticObserver extends NavigatorObserver {
  @override
  void didChangeTop(Route<dynamic> topRoute, Route<dynamic>? previousTopRoute) {
    final log = AppLogger.instance;
    if (!log.active) return;
    log.event('ui.navigation', {
      'from': previousTopRoute?.runtimeType.toString(),
      'to': topRoute.runtimeType.toString(),
      'first': topRoute.isFirst,
      'dialog': topRoute is PopupRoute,
    });
    if (topRoute is! ModalRoute) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!log.active || !topRoute.isCurrent) return;
      final context = topRoute.subtreeContext;
      if (context != null && context.mounted) {
        final types = <String>[];
        void visit(Element child) {
          if (types.length >= 12) return;
          types.add(child.widget.runtimeType.toString());
          child.visitChildElements(visit);
        }

        context.visitChildElements(visit);
        log.event('ui.screen', {'widgets': types});
      }
    });
  }
}

/// Observe gestures without competing in the gesture arena or storing
/// coordinates, editable text, semantics labels or clipboard contents.
class DiagnosticInteractions extends StatefulWidget {
  const DiagnosticInteractions({super.key, required this.child});
  final Widget child;

  @override
  State<DiagnosticInteractions> createState() => _DiagnosticInteractionsState();
}

class _DiagnosticInteractionsState extends State<DiagnosticInteractions> {
  final _pointers = <int, PointerDownEvent>{};
  final _log = AppLogger.instance;

  @override
  void initState() {
    super.initState();
    _log.state.addListener(_pointers.clear);
  }

  @override
  void dispose() {
    _log.state.removeListener(_pointers.clear);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ui.PressNotification>(
      onNotification: (press) {
        if (_log.active && press.source.mounted) {
          final controls = <String>[];
          press.source.visitAncestorElements((element) {
            final widget = element.widget;
            if (widget is StatelessWidget || widget is StatefulWidget) {
              controls.add(widget.runtimeType.toString());
            }
            return controls.length < 8;
          });
          _log.event('ui.activate', {
            'controls': controls,
            'native': ?press.control,
            'action': ?press.action,
          });
        }
        return false;
      },
      child: NotificationListener<ScrollEndNotification>(
        onNotification: (scroll) {
          if (_log.active) {
            _log.event('ui.scrollEnd', {
              'axis': scroll.metrics.axis.name,
              'offset': scroll.metrics.pixels.round(),
              'depth': scroll.depth,
            });
          }
          return false;
        },
        child: Listener(
          onPointerDown: (event) {
            if (_log.active) _pointers[event.pointer] = event;
          },
          onPointerCancel: (event) => _pointers.remove(event.pointer),
          onPointerUp: (event) {
            final down = _pointers.remove(event.pointer);
            if (!_log.active || down == null) return;
            final duration = event.timeStamp - down.timeStamp;
            _log.event('ui.pointer', {
              'kind': event.kind.name,
              'durationMs': duration.inMilliseconds,
              'distance': (event.position - down.position).distance.round(),
            });
          },
          child: widget.child,
        ),
      ),
    );
  }
}
