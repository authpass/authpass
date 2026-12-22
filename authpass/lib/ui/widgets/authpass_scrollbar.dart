import 'package:flutter/material.dart';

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
/// This widget owns one controller, hands it to [builder] for the
/// scroll view, connects the [Scrollbar] to it, and disables the
/// scroll view's own automatic scrollbar so there is exactly one.
class AuthPassScrollbar extends StatefulWidget {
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
  State<AuthPassScrollbar> createState() => _AuthPassScrollbarState();
}

class _AuthPassScrollbarState extends State<AuthPassScrollbar> {
  late final ScrollController _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scrollbar(
      controller: _controller,
      thumbVisibility: widget.thumbVisibility,
      trackVisibility: widget.trackVisibility,
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: widget.builder(context, _controller),
      ),
    );
  }
}
