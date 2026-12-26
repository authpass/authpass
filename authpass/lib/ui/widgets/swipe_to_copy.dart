import 'dart:async';

import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Plays the swipe in [direction], without copying anything.
typedef ShowSwipe = void Function(DismissDirection direction);

/// Copies the password or the username of a row by swiping it to the side.
///
/// It can also play that swipe by itself, to show those who copied another way
/// what they could have done.
class SwipeToCopy extends StatefulWidget {
  const SwipeToCopy({
    required ValueKey<Object> super.key,
    required this.onCopy,
    required this.builder,
  });

  /// Swiping towards the end of the line copies the password.
  static const password = DismissDirection.startToEnd;

  /// Swiping towards the start of the line copies the username.
  static const username = DismissDirection.endToStart;

  /// Called with [password] or [username] after the user swiped.
  final Future<void> Function(DismissDirection direction) onCopy;

  /// Builds the row, which can play its own swipe.
  final Widget Function(BuildContext context, ShowSwipe showSwipe) builder;

  /// Whether people swipe here. On a computer, a mouse gets buttons instead.
  static bool isUsual(BuildContext context) =>
      switch (Theme.of(context).platform) {
        TargetPlatform.android ||
        TargetPlatform.iOS ||
        TargetPlatform.fuchsia => true,
        TargetPlatform.linux ||
        TargetPlatform.macOS ||
        TargetPlatform.windows => false,
      };

  @override
  State<SwipeToCopy> createState() => _SwipeToCopyState();
}

class _SwipeToCopyState extends State<SwipeToCopy>
    with SingleTickerProviderStateMixin {
  /// The part of its width by which the row moves, enough for the label.
  static const _distance = 0.4;

  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1250),
  );

  /// How far the row is on its way: 0 is in its place, 1 is moved to the side.
  late final _moved = TweenSequence<double>([
    // The menu, which is over the row, needs a moment to close.
    TweenSequenceItem(tween: ConstantTween(0), weight: 200),
    TweenSequenceItem(
      tween: Tween<double>(
        begin: 0,
        end: 1,
      ).chain(CurveTween(curve: Curves.easeOut)),
      weight: 300,
    ),
    // Enough time to read the label.
    TweenSequenceItem(tween: ConstantTween(1), weight: 500),
    TweenSequenceItem(
      tween: Tween<double>(
        begin: 1,
        end: 0,
      ).chain(CurveTween(curve: Curves.easeInOut)),
      weight: 250,
    ),
  ]).animate(_controller);

  DismissDirection _direction = SwipeToCopy.password;

  void _showSwipe(DismissDirection direction) {
    if (!mounted ||
        !SwipeToCopy.isUsual(context) ||
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.reduceMotionOf(context)) {
      return;
    }
    setState(() => _direction = direction);
    unawaited(_controller.forward(from: 0));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ltr = Directionality.of(context) == TextDirection.ltr;
    final toRight = (_direction == SwipeToCopy.password) == ltr;
    return Dismissible(
      key: widget.key!,
      resizeDuration: null,
      background: const _SwipeBackground(direction: SwipeToCopy.password),
      secondaryBackground: const _SwipeBackground(
        direction: SwipeToCopy.username,
      ),
      onUpdate: (_) {
        // The user swipes, and needs no example any more.
        if (_controller.isAnimating) {
          _controller.reset();
        }
      },
      confirmDismiss: (direction) async {
        await widget.onCopy(direction);
        return false;
      },
      child: ClipRect(
        child: AnimatedBuilder(
          animation: _moved,
          builder: (context, row) {
            final moved = (toRight ? 1 : -1) * _distance * _moved.value;
            return Stack(
              fit: StackFit.passthrough,
              children: [
                Positioned.fill(
                  child: moved == 0
                      ? const SizedBox.shrink()
                      // The row is transparent, so the label may only be
                      // visible where the row is not.
                      : ClipRect(
                          clipper: _FreePart(moved),
                          child: ExcludeSemantics(
                            // As wide as the row leaves free, so large text
                            // shrinks to fit there.
                            child: FractionallySizedBox(
                              alignment: toRight
                                  ? Alignment.centerLeft
                                  : Alignment.centerRight,
                              widthFactor: _distance,
                              heightFactor: 1,
                              child: _SwipeBackground(direction: _direction),
                            ),
                          ),
                        ),
                ),
                FractionalTranslation(
                  translation: Offset(moved, 0),
                  child: row,
                ),
              ],
            );
          },
          child: widget.builder(context, _showSwipe),
        ),
      ),
    );
  }
}

/// What a row which is moved by a part of its width leaves free.
class _FreePart extends CustomClipper<Rect> {
  const _FreePart(this.moved);

  /// Negative to the left.
  final double moved;

  @override
  Rect getClip(Size size) => moved > 0
      ? Rect.fromLTRB(0, 0, moved * size.width, size.height)
      : Rect.fromLTRB(
          (1 + moved) * size.width,
          0,
          size.width,
          size.height,
        );

  @override
  bool shouldReclip(_FreePart oldClipper) => moved != oldClipper.moved;
}

/// Says behind the row what the swipe copies.
class _SwipeBackground extends StatelessWidget {
  const _SwipeBackground({required this.direction});

  final DismissDirection direction;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final isPassword = direction == SwipeToCopy.password;
    return Container(
      alignment: isPassword
          ? AlignmentDirectional.centerStart
          : AlignmentDirectional.centerEnd,
      color: isPassword ? colors.primaryContainer : colors.secondaryContainer,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      // Large text can be higher than the row.
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(AppIcons.copy),
            const SizedBox(height: 4),
            Text(isPassword ? loc.fieldPassword : loc.fieldUserName),
          ],
        ),
      ),
    );
  }
}
