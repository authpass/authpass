// Match the Material library used by AuthPassApp and its navigator.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// Goes around the nested navigators of a page, so that a Back swipe on Android
/// does not reach their pages when something else has to be closed first.
///
/// Android's predictive back goes to every page which is on top of its own
/// navigator. Without this, a swipe on a dialog of the root navigator would
/// close the nested page behind it.
class NestedPageTransitions extends StatelessWidget {
  const NestedPageTransitions({
    super.key,
    this.sideBySide = false,
    required this.child,
  });

  /// Whether [child] has several navigators, whose pages do not know what is
  /// open in the others. Every swipe then goes to the surrounding page.
  final bool sideBySide;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (theme.platform != TargetPlatform.android) {
      return child;
    }
    final covered = ModalRoute.isCurrentOf(context) == false;
    return Theme(
      data: !sideBySide && !covered
          ? theme
          : theme.copyWith(
              pageTransitionsTheme: PageTransitionsTheme(
                builders: {
                  ...theme.pageTransitionsTheme.builders,
                  // Looks the same, but does not listen to swipes.
                  TargetPlatform.android:
                      const FadeForwardsPageTransitionsBuilder(),
                },
              ),
            ),
      child: child,
    );
  }
}
