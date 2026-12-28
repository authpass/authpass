import 'dart:math' as math;

import 'package:authpass/theme.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/utils/constants.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// The frame of the screens around a vault which is not open yet: a page with
/// the logo next to it, or above it on a phone.
class SetupScaffold extends StatelessWidget {
  const SetupScaffold({
    super.key,
    required this.title,
    this.lead,
    this.actions,
    this.wrapBody,
    this.keyParts = KeyLogo.allParts,
    required this.children,
  });

  final String title;

  /// How much of the key is there already.
  final Set<KeyPart> keyParts;

  /// Explains the [title].
  final String? lead;

  final List<Widget>? actions;

  /// Can put something over all of the page below the bar.
  final Widget Function(Widget body)? wrapBody;
  final List<Widget> children;

  Widget _body(Widget body) =>
      wrapBody?.call(SizedBox.expand(child: body)) ?? body;

  static const _minWidthForSide = 600.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final size = MediaQuery.sizeOf(context);
    final wide = size.width >= _minWidthForSide;
    final lead = this.lead;
    final content = SafeArea(
      top: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480 + 2 * 24),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 40),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    title,
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                if (lead != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    lead,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                ...children,
              ],
            ),
          ),
        ),
      ),
    );
    if (!wide) {
      return Scaffold(
        appBar: AppBar(
          backgroundColor: AuthPassTheme.brandColor,
          foregroundColor: Colors.white,
          iconTheme: const IconThemeData(color: Colors.white),
          actionsIconTheme: const IconThemeData(color: Colors.white),
          scrolledUnderElevation: 0,
          actions: actions,
        ),
        body: _body(
          SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ColoredBox(
                  color: AuthPassTheme.brandColor,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 4, bottom: 36),
                    child: Center(
                      child: KeyLogo(height: 84, parts: keyParts),
                    ),
                  ),
                ),
                content,
              ],
            ),
          ),
        ),
      );
    }
    final large = size.width >= 1000;
    return Material(
      color: colors.surface,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            flex: large ? 44 : 38,
            child: ColoredBox(
              color: AuthPassTheme.brandColor,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: KeyLogo(height: large ? 220 : 150, parts: keyParts),
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            flex: large ? 56 : 62,
            child: Scaffold(
              appBar: AppBar(scrolledUnderElevation: 0, actions: actions),
              body: _body(
                LayoutBuilder(
                  builder: (context, constraints) => SingleChildScrollView(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        // The bar above would push it below the middle.
                        minHeight: math.max(
                          0,
                          constraints.maxHeight - kToolbarHeight,
                        ),
                      ),
                      child: content,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Leaves the page of [context], and then says [message] on the one below.
///
/// A message appears on all pages at once, so one shown before that would move
/// along with this page.
Future<void> closeWithMessage(BuildContext context, String message) async {
  final messenger = ScaffoldMessenger.of(context);
  final route = ModalRoute.of(context);
  Navigator.of(context).pop();
  await route?.completed;
  if (messenger.mounted) {
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }
}

/// One of the things to choose from on a page.
class SetupChoice extends StatelessWidget {
  const SetupChoice({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    required this.onTap,
  });

  final Widget icon;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return SetupTile(
      leading: IconTheme.merge(
        data: IconThemeData(color: colors.primary),
        child: icon,
      ),
      title: Text(title),
      subtitle: subtitle,
      trailing: Icon(
        AppIcons.chevronRight,
        size: 20,
        color: colors.onSurfaceVariant,
      ),
      onTap: onTap,
    );
  }
}

/// A row which starts and ends where the text around it does.
class SetupTile extends StatelessWidget {
  const SetupTile({
    super.key,
    required this.leading,
    required this.title,
    this.subtitle,
    required this.trailing,
    required this.onTap,
    this.onLongPress,
  });

  final Widget leading;
  final Widget title;
  final String? subtitle;
  final Widget trailing;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final subtitle = this.subtitle;
    return Material(
      type: MaterialType.transparency,
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        minTileHeight: 64,
        horizontalTitleGap: 18,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        leading: SizedBox(width: 28, child: Center(child: leading)),
        title: title,
        titleTextStyle: theme.textTheme.titleMedium,
        subtitle: subtitle == null ? null : Text(subtitle),
        subtitleTextStyle: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
        trailing: trailing,
        onTap: onTap,
        onLongPress: onLongPress,
      ),
    );
  }
}

/// The main button of a page, as wide as its content.
class SetupButton extends StatelessWidget {
  const SetupButton({
    super.key,
    required this.label,
    this.icon,
    this.busy = false,
    this.isDestructive = false,
    required this.onPressed,
  });

  final String label;
  final IconData? icon;

  /// Whether it deletes something.
  final bool isDestructive;

  /// Shows progress and ignores taps.
  final bool busy;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final icon = this.icon;
    final colors = Theme.of(context).colorScheme;
    return FilledButton(
      style: FilledButton.styleFrom(
        backgroundColor: isDestructive ? colors.error : null,
        foregroundColor: isDestructive ? colors.onError : null,
        minimumSize: const Size.fromHeight(52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: Theme.of(
          context,
        ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
      ),
      onPressed: busy ? null : onPressed,
      child: busy
          ? SizedBox.square(
              dimension: 22,
              child: CircularProgressIndicator(
                strokeWidth: 3,
                semanticsLabel: label,
              ),
            )
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 20),
                  const SizedBox(width: 10),
                ],
                Flexible(child: Text(label, textAlign: TextAlign.center)),
              ],
            ),
    );
  }
}

/// The choice below the main button of a page.
class SetupTextButton extends StatelessWidget {
  const SetupTextButton({
    super.key,
    required this.label,
    required this.onPressed,
  });

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => TextButton(
    style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48)),
    onPressed: onPressed,
    child: Text(label, textAlign: TextAlign.center),
  );
}

/// Something to know before going on, with its first sentence in bold.
class SetupHint extends StatelessWidget {
  const SetupHint({
    super.key,
    required this.icon,
    required this.title,
    required this.text,
  });

  final IconData icon;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 22, color: theme.colorScheme.primary),
        const SizedBox(width: 12),
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: title,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                const TextSpan(text: CharConstants.space),
                TextSpan(text: text),
              ],
            ),
            style: theme.textTheme.bodyMedium,
          ),
        ),
      ],
    );
  }
}

/// The bands of the key, which stand for the master password, the first login
/// and the second place of a vault.
enum KeyPart { top, middle, bottom }

/// The key of the logo in its colors for [AuthPassTheme.brandColor].
///
/// It is a picture and not a direction, so it looks the same from right to
/// left.
class KeyLogo extends StatelessWidget {
  const KeyLogo({
    super.key,
    required this.height,
    this.colors = AuthPassTheme.keyOnBrand,
    this.parts = allParts,
  });

  static const allParts = {KeyPart.top, KeyPart.middle, KeyPart.bottom};

  final double height;

  /// Of the three bands, from top to bottom.
  final List<Color> colors;

  /// Of the others there is only an outline.
  final Set<KeyPart> parts;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size(
      height * _KeyLogoPainter.size.aspectRatio,
      height,
    ),
    painter: _KeyLogoPainter(colors, parts),
  );
}

class _KeyLogoPainter extends CustomPainter {
  const _KeyLogoPainter(this.colors, this.parts);

  final List<Color> colors;
  final Set<KeyPart> parts;

  /// The size of the drawing in `docs/ux-audit/brand`.
  static const size = Size(896, 640);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.height / _KeyLogoPainter.size.height);
    final [topColor, middleColor, bottomColor] = colors;
    final top = Path()
      ..moveTo(116.5, 0)
      ..lineTo(320, 0)
      ..lineTo(430.3, 220.6)
      ..cubicTo(441, 242, 463, 256, 487.5, 256)
      ..lineTo(12.8, 256)
      ..lineTo(53.7, 51.4)
      ..cubicTo(59.7, 21.5, 86, 0, 116.5, 0)
      ..close();
    final middle = Path()
      ..addRRect(
        RRect.fromLTRBAndCorners(
          12.8,
          256,
          896,
          384,
          topRight: const Radius.circular(32),
          bottomRight: const Radius.circular(32),
        ),
      )
      // The bow comes to a point.
      ..moveTo(12.8, 256)
      ..lineTo(0, 320)
      ..lineTo(12.8, 384)
      ..close();
    final teeth = Path()
      ..moveTo(640, 384)
      ..lineTo(832, 384)
      ..lineTo(832, 512)
      ..lineTo(768, 512)
      ..lineTo(768, 448)
      ..lineTo(704, 448)
      ..lineTo(704, 576)
      ..lineTo(640, 576)
      ..close();
    // The lower half of the bow mirrors the upper one.
    final bottom = top.transform(
      (Matrix4.translationValues(
        0,
        _KeyLogoPainter.size.height,
        0,
      )..scaleByDouble(1, -1, 1, 1)).storage,
    );
    for (final (part, path, color) in [
      (KeyPart.top, top, topColor),
      (KeyPart.bottom, teeth, bottomColor),
      (KeyPart.bottom, bottom, bottomColor),
      (KeyPart.middle, middle, middleColor),
    ]) {
      if (parts.contains(part)) {
        canvas.drawPath(path, Paint()..color = color);
      } else {
        _drawOutline(canvas, path, scale: size.height);
      }
    }
  }

  /// About one logical pixel wide, however large the key is.
  void _drawOutline(Canvas canvas, Path path, {required double scale}) {
    final pixel = _KeyLogoPainter.size.height / scale;
    final paint = Paint()
      ..color = colors.first.withValues(alpha: 0.8)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2 * pixel;
    final dash = 4 * pixel;
    for (final line in path.computeMetrics()) {
      for (var at = 0.0; at < line.length; at += 2 * dash) {
        canvas.drawPath(line.extractPath(at, at + dash), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_KeyLogoPainter oldDelegate) =>
      !listEquals(oldDelegate.colors, colors) ||
      !setEquals(oldDelegate.parts, parts);
}
