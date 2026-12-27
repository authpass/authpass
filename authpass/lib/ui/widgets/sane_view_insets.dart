import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Hides negative keyboard heights from the app.
///
/// On iOS, Flutter can report a height of minus several thousand for one frame
/// while the keyboard disappears, if the previous frames were slow. Dialogs
/// jump away or fail an assertion then.
///
/// Can be removed once https://github.com/flutter/flutter/issues/193343 is
/// fixed in the version we use.
class SaneViewInsets extends StatelessWidget {
  const SaneViewInsets({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final data = MediaQuery.of(context);
    final insets = data.viewInsets;
    return MediaQuery(
      data: insets.isNonNegative
          ? data
          : data.copyWith(
              viewInsets: _combine(insets, EdgeInsets.zero, math.max),
              // Flutter subtracts the insets from it, so it is far too large.
              padding: _combine(data.padding, data.viewPadding, math.min),
            ),
      child: child,
    );
  }

  static EdgeInsets _combine(
    EdgeInsets a,
    EdgeInsets b,
    double Function(double, double) choose,
  ) => EdgeInsets.fromLTRB(
    choose(a.left, b.left),
    choose(a.top, b.top),
    choose(a.right, b.right),
    choose(a.bottom, b.bottom),
  );
}
