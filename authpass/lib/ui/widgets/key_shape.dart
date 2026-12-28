import 'package:authpass/theme.dart';
import 'package:material_ui/material_ui.dart';

/// The bands of the key in the logo, from top to bottom.
enum KeyBandPosition { top, middle, bottom }

/// Three [KeyBand]s which together look like the key of the logo.
///
/// With large text or in little space they are a plain block instead, because
/// the shape would take the room which the text needs.
class KeyShape extends StatelessWidget {
  const KeyShape({
    super.key,
    required this.top,
    required this.middle,
    this.bottom,
  });

  final KeyBand top;
  final KeyBand middle;

  /// Without it, this part of the key is lower and empty.
  final KeyBand? bottom;

  /// The width of the key around [context].
  static double widthOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_KeyStyle>()?.width ??
      double.infinity;

  static const _teeth = Size(35, 36);
  static const _minWidth = 300.0;
  static const _maxTextScale = 1.5;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final textScale = MediaQuery.textScalerOf(context).scale(16) / 16;
      final plain =
          textScale > _maxTextScale || constraints.maxWidth < _minWidth;
      final bottom = this.bottom;
      final bands = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          top,
          middle,
          if (plain) ...[
            ?bottom,
          ] else ...[
            Stack(
              children: [
                PositionedDirectional(
                  top: 0,
                  end: 8,
                  child: CustomPaint(
                    size: _teeth,
                    painter: _TeethPainter(
                      color: Theme.of(context).colorScheme.keyBottom,
                      textDirection: Directionality.of(context),
                    ),
                  ),
                ),
                // Not the other way round, because it sets the size.
                bottom ??
                    DecoratedBox(
                      decoration: ShapeDecoration(
                        color: Theme.of(context).colorScheme.keyBottom,
                        shape: const KeyBandBorder(
                          position: KeyBandPosition.bottom,
                        ),
                      ),
                      child: SizedBox(
                        height: _teeth.height + 8,
                        width: double.infinity,
                      ),
                    ),
              ],
            ),
          ],
        ],
      );
      return _KeyStyle(
        plain: plain,
        width: constraints.maxWidth,
        child: plain
            ? ClipRRect(borderRadius: BorderRadius.circular(12), child: bands)
            : bands,
      );
    },
  );
}

class _KeyStyle extends InheritedWidget {
  const _KeyStyle({
    required this.plain,
    required this.width,
    required super.child,
  });

  final bool plain;
  final double width;

  static bool isPlain(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_KeyStyle>()?.plain ?? true;

  @override
  bool updateShouldNotify(_KeyStyle oldWidget) =>
      plain != oldWidget.plain || width != oldWidget.width;
}

/// One band of a [KeyShape], which does something when it is tapped.
class KeyBand extends StatefulWidget {
  const KeyBand({
    super.key,
    required this.position,
    required this.child,
    this.trailing = const [],
    this.onTap,
    this.onMenu,
    this.tooltip,
  });

  final KeyBandPosition position;
  final Widget child;
  final List<Widget> trailing;
  final VoidCallback? onTap;

  /// Called with the place of a right click or a long press.
  final ValueChanged<Offset>? onMenu;
  final String? tooltip;

  @override
  State<KeyBand> createState() => _KeyBandState();
}

class _KeyBandState extends State<KeyBand> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final position = widget.position;
    final colors = Theme.of(context).colorScheme;
    final (color, onColor) = switch (position) {
      KeyBandPosition.top => (colors.keyTop, colors.onKeyTop),
      KeyBandPosition.middle => (colors.keyMiddle, colors.onKeyMiddle),
      KeyBandPosition.bottom => (colors.keyBottom, colors.onKeyBottom),
    };
    final plain = _KeyStyle.isPlain(context);
    final isMiddle = position == KeyBandPosition.middle;
    final shape = KeyBandBorder(
      position: position,
      plain: plain,
      side: _focused ? BorderSide(color: onColor, width: 3) : BorderSide.none,
    );
    Widget band = Semantics(
      container: true,
      button: widget.onTap != null,
      onTapHint: widget.tooltip,
      child: InkWell(
        customBorder: shape,
        hoverColor: onColor.withValues(alpha: 0.08),
        highlightColor: onColor.withValues(alpha: 0.08),
        splashColor: onColor.withValues(alpha: 0.12),
        focusColor: Colors.transparent,
        onFocusChange: (focused) => setState(() => _focused = focused),
        onTap: widget.onTap,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: isMiddle ? 74 : 66),
          child: Padding(
            padding: EdgeInsetsDirectional.only(
              start: 20,
              // The slanted end of the bow.
              end: plain || isMiddle ? 8 : KeyBandBorder._slant,
              top: 8,
              bottom: 8,
            ),
            child: Row(
              children: [
                Expanded(child: widget.child),
                ...widget.trailing,
              ],
            ),
          ),
        ),
      ),
    );
    if (widget.onMenu case final onMenu?) {
      band = GestureDetector(
        excludeFromSemantics: true,
        onSecondaryTapUp: (details) => onMenu(details.globalPosition),
        onLongPressStart: (details) => onMenu(details.globalPosition),
        child: band,
      );
    }
    if (widget.tooltip case final tooltip?) {
      band = Tooltip(
        message: tooltip,
        // A long press opens the menu.
        triggerMode: TooltipTriggerMode.manual,
        waitDuration: const Duration(milliseconds: 500),
        excludeFromSemantics: true,
        child: band,
      );
    }
    return Material(
      color: color,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: IconTheme.merge(
        data: IconThemeData(color: onColor),
        child: IconButtonTheme(
          data: IconButtonThemeData(
            style: IconButton.styleFrom(foregroundColor: onColor),
          ),
          child: DefaultTextStyle.merge(
            style: TextStyle(color: onColor),
            child: band,
          ),
        ),
      ),
    );
  }
}

/// The outline of one band. The top and the bottom one mirror each other and
/// form the bow of the key, the one in between is its blade.
class KeyBandBorder extends ShapeBorder {
  const KeyBandBorder({
    required this.position,
    this.plain = false,
    this.side = BorderSide.none,
  });

  final KeyBandPosition position;

  /// Whether the band is a rectangle.
  final bool plain;

  final BorderSide side;

  /// How far the bow stays away from the end of the blade.
  static const _slant = 94.0;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      getOuterPath(rect, textDirection: textDirection);

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
    if (plain) {
      return Path()..addRect(rect);
    }
    final isRtl = textDirection == TextDirection.rtl;
    if (position == KeyBandPosition.middle) {
      const radius = Radius.circular(8);
      return Path()..addRRect(
        RRect.fromRectAndCorners(
          rect,
          topLeft: isRtl ? radius : Radius.zero,
          bottomLeft: isRtl ? radius : Radius.zero,
          topRight: isRtl ? Radius.zero : radius,
          bottomRight: isRtl ? Radius.zero : radius,
        ),
      );
    }
    final width = rect.width;
    final height = rect.height;
    final bow = Path()
      ..moveTo(20, 0)
      ..lineTo(width - _slant, 0)
      ..lineTo(width - 74, height * 0.66)
      ..cubicTo(
        width - 68,
        height * 0.88,
        width - 58,
        height,
        width - 40,
        height,
      )
      ..lineTo(0, height)
      ..lineTo(9, 9)
      ..quadraticBezierTo(11, 0, 20, 0)
      ..close();
    final flipX = isRtl;
    final flipY = position == KeyBandPosition.bottom;
    return bow.transform(
      (Matrix4.identity()
            ..translateByDouble(
              flipX ? rect.right : rect.left,
              flipY ? rect.bottom : rect.top,
              0,
              1,
            )
            ..scaleByDouble(flipX ? -1 : 1, flipY ? -1 : 1, 1, 1))
          .storage,
    );
  }

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (side.style == BorderStyle.none) {
      return;
    }
    final path = getOuterPath(rect, textDirection: textDirection);
    canvas
      ..save()
      ..clipPath(path)
      // The outer half of the line is cut off.
      ..drawPath(path, side.toPaint()..strokeWidth = side.width * 2)
      ..restore();
  }

  @override
  ShapeBorder scale(double t) =>
      KeyBandBorder(position: position, plain: plain, side: side.scale(t));

  @override
  bool operator ==(Object other) =>
      other is KeyBandBorder &&
      other.position == position &&
      other.plain == plain &&
      other.side == side;

  @override
  int get hashCode => Object.hash(position, plain, side);
}

class _TeethPainter extends CustomPainter {
  const _TeethPainter({required this.color, required this.textDirection});

  final Color color;
  final TextDirection textDirection;

  @override
  void paint(Canvas canvas, Size size) {
    if (textDirection == TextDirection.rtl) {
      canvas
        ..translate(size.width, 0)
        ..scale(-1, 1);
    }
    final width = size.width / 3;
    final height = size.height / 3;
    canvas.drawPath(
      Path()
        ..lineTo(width * 3, 0)
        ..lineTo(width * 3, height * 2)
        ..lineTo(width * 2, height * 2)
        ..lineTo(width * 2, height)
        ..lineTo(width, height)
        ..lineTo(width, height * 3)
        ..lineTo(0, height * 3)
        ..close(),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_TeethPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.textDirection != textDirection;
}
