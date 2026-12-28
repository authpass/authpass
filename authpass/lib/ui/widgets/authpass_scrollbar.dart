import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:material_ui/material_ui.dart';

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
///
/// With [maybePrimary] the route's primary controller is used instead
/// where a scroll view would have inherited it automatically (mobile
/// platforms), which keeps iOS status-bar scroll-to-top working for
/// that view. At most one scroll view per route may opt in: the
/// primary controller can only carry one scroll position, so a second
/// opted-in view in the same route (a drawer, say) would fight over
/// it. The opted-in subtree is wrapped in [PrimaryScrollController.none]
/// so nested scroll views cannot inherit the same controller either.
class AuthPassScrollbar extends HookWidget {
  const AuthPassScrollbar({
    super.key,
    required this.builder,
    this.thumbVisibility,
    this.trackVisibility,
    this.maybePrimary = false,
  });

  /// Builds the scrollable widget, which must use the given controller.
  final Widget Function(BuildContext context, ScrollController controller)
  builder;

  final bool? thumbVisibility;
  final bool? trackVisibility;

  /// Use the route's primary scroll controller where one would have
  /// been inherited automatically. Off by default; opt in only for a
  /// route's main scroll view (see the class doc).
  final bool maybePrimary;

  @override
  Widget build(BuildContext context) {
    final owned = useScrollController();
    final primary =
        maybePrimary &&
            PrimaryScrollController.shouldInherit(context, Axis.vertical)
        ? PrimaryScrollController.maybeOf(context)
        : null;
    final controller = primary ?? owned;
    Widget child = ScrollConfiguration(
      behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
      child: builder(context, controller),
    );
    if (primary != null) {
      child = PrimaryScrollController.none(child: child);
    }
    return Scrollbar(
      controller: controller,
      thumbVisibility: thumbVisibility,
      trackVisibility: trackVisibility,
      child: child,
    );
  }
}
