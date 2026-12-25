// Match the Material library used by AuthPassApp and its navigator.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// Goes around the nested navigators of a page, so that a Back swipe on Android
/// does not reach their pages while something covers all of them.
///
/// Android's predictive back goes to every page which is on top of its own
/// navigator. Without this, a swipe on a dialog of the root navigator would
/// close the nested page behind it.
class NestedPageTransitions extends StatelessWidget {
  const NestedPageTransitions({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final covered = ModalRoute.isCurrentOf(context) == false;
    return Theme(
      data: !covered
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
