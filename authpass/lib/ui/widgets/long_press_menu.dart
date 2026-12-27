import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

/// Opens a menu where somebody presses [child] for longer, or clicks it with
/// the other button of the mouse.
class LongPressMenu extends StatelessWidget {
  const LongPressMenu({
    super.key,
    required this.onMenu,
    this.onLongPress,
    required this.child,
  });

  final ValueChanged<Offset>? onMenu;

  /// Takes the place of the menu for a finger.
  final VoidCallback? onLongPress;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final onMenu = this.onMenu;
    if (onMenu == null) {
      return child;
    }
    return GestureDetector(
      // Whoever holds a mouse button wants to drag.
      supportedDevices: const {
        PointerDeviceKind.touch,
        PointerDeviceKind.stylus,
        PointerDeviceKind.invertedStylus,
        PointerDeviceKind.unknown,
      },
      onLongPressStart: (details) {
        Feedback.forLongPress(context);
        if (onLongPress case final onLongPress?) {
          onLongPress();
        } else {
          final position = details.globalPosition;
          onMenu(
            // A screen reader has no position.
            position == Offset.zero ? _centerOf(context) : position,
          );
        }
      },
      child: GestureDetector(
        excludeFromSemantics: true,
        onSecondaryTapUp: (details) => onMenu(details.globalPosition),
        child: child,
      ),
    );
  }

  static Offset _centerOf(BuildContext context) {
    final box = context.findRenderObject()! as RenderBox;
    return box.localToGlobal(box.size.center(Offset.zero));
  }
}
