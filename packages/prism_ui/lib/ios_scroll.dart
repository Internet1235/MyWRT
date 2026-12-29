import 'package:flutter/widgets.dart';

import 'ios_control.dart';

class PageListController extends ScrollController {
  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) {
    if (!IOSControl.enabled ||
        axisDirectionToAxis(context.axisDirection) != Axis.vertical) {
      return super.createScrollPosition(physics, context, oldPosition);
    }
    return _PagePosition(
      physics: physics,
      context: context,
      oldPosition: oldPosition,
    );
  }
}

class _PagePosition extends ScrollPositionWithSingleContext {
  _PagePosition({
    required super.physics,
    required super.context,
    super.oldPosition,
  });

  // Flutter samples iOS bounce and deceleration on the rendering vsync.
  // Keep taps enabled as the drag hands off to the ballistic activity.
  @override
  bool get shouldIgnorePointer =>
      activity is DragScrollActivity ? false : super.shouldIgnorePointer;
}
