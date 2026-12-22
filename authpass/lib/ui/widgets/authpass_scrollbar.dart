import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';

/// A [Scrollbar] connected to the scroll view built by [builder].
///
/// A `Scrollbar` without a controller can paint a thumb from scroll
/// notifications, but it cannot drag it: dragging needs the
/// [ScrollController] of the scroll view it wraps, and without one it
/// falls back to a `PrimaryScrollController` that is usually absent.
/// The disconnected thumb then also covers the working scrollbar that
/// the scroll view builds itself on desktop platforms, so the thumb
/// looks alive (it follows the mouse wheel) but dragging it does
/// nothing (#553).
///
/// This widget creates one controller with [useScrollController] (which
/// disposes it), hands it to [builder] for the scroll view, connects
/// the [Scrollbar] to it, and disables the scroll view's own automatic
/// scrollbar so there is exactly one.
class AuthPassScrollbar extends HookWidget {
  const AuthPassScrollbar({
    super.key,
    required this.builder,
    this.thumbVisibility,
    this.trackVisibility,
  });

  /// Builds the scrollable widget, which must use the given controller.
  final Widget Function(BuildContext context, ScrollController controller)
  builder;

  final bool? thumbVisibility;
  final bool? trackVisibility;

  @override
  Widget build(BuildContext context) {
    final controller = useScrollController();
    return Scrollbar(
      controller: controller,
      thumbVisibility: thumbVisibility,
      trackVisibility: trackVisibility,
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: builder(context, controller),
      ),
    );
  }
}
