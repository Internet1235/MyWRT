import 'package:flutter/widgets.dart';

/// Dock taps fade through the background so distant tabs are never visited.
/// Horizontal drags still use PageView's native gesture and snapping physics.
class ScaleFadePageController extends PageController {
  ScaleFadePageController({required TickerProvider vsync})
    : _visibility = AnimationController(
        vsync: vsync,
        value: 1,
        reverseDuration: const Duration(milliseconds: 90),
        duration: const Duration(milliseconds: 180),
      );

  final AnimationController _visibility;

  /// A later tap supersedes both the pending jump and its completion callback.
  Future<bool> switchTo(int index) async {
    if (!hasClients) return false;
    try {
      if (page != index) {
        await _visibility.reverse().orCancel;
        if (!hasClients) return false;
        jumpToPage(index);
      }
      await _visibility.forward().orCancel;
      return true;
    } on TickerCanceled {
      return false;
    }
  }

  @override
  void dispose() {
    _visibility.dispose();
    super.dispose();
  }
}

class ScaleFadePageView extends StatelessWidget {
  const ScaleFadePageView({
    super.key,
    required this.controller,
    required this.onPageChanged,
    required this.children,
  });

  final ScaleFadePageController controller;
  final ValueChanged<int> onPageChanged;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final visibility = controller._visibility;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return AnimatedBuilder(
      animation: visibility,
      builder: (_, child) =>
          IgnorePointer(ignoring: visibility.isAnimating, child: child),
      child: PageView(
        controller: controller,
        physics: const PageScrollPhysics(parent: ClampingScrollPhysics()),
        onPageChanged: (index) {
          if (visibility.isCompleted) onPageChanged(index);
        },
        children: [
          for (var i = 0; i < children.length; i++)
            AnimatedBuilder(
              animation: Listenable.merge([controller, visibility]),
              child: children[i],
              builder: (_, child) {
                final delta = (controller.page ?? i.toDouble()) - i;
                final distance = delta.abs().clamp(0.0, 1.0);
                final progress = reduceMotion
                    ? (distance < 0.5 ? 1.0 : 0.0)
                    : Curves.easeOut.transform(visibility.value) *
                          (1 - Curves.easeInOut.transform(distance));
                // Cancel PageView's horizontal offset, including in RTL.
                return FractionalTranslation(
                  translation: Offset(rtl ? -delta : delta, 0),
                  child: Opacity(
                    opacity: progress,
                    child: Transform.scale(
                      scale: reduceMotion ? 1 : 0.95 + 0.05 * progress,
                      child: child,
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}
