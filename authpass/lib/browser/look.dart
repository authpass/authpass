import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:material_ui/material_ui.dart';

/// The generated delegates only serve the Material library of the app. The one
/// used here has its own, and can't build an app bar without them.
const chromeLocalizations = <LocalizationsDelegate<dynamic>>[
  AppLocalizations.delegate,
  ...GlobalMaterialLocalizations.delegates,
];

/// The colors of the logo and of the AuthPass pages in Chrome.
ThemeData chromeTheme(Brightness brightness, {VisualDensity? density}) {
  final colors = ColorScheme.fromSeed(
    seedColor: AuthPassTheme.primaryColor,
    brightness: brightness,
  );
  // Flutter only tints a focused button, which is hard to see. Draw a ring
  // around it, with a gap.
  final ring = BorderSide(color: colors.onSurface, width: 2, strokeAlign: 3);
  final focused = ButtonStyle(
    side: WidgetStateProperty.resolveWith(
      (states) => states.contains(WidgetState.focused) ? ring : null,
    ),
  );
  return ThemeData(
    colorScheme: colors,
    useMaterial3: true,
    // Desktop defaults make every control flat and small.
    visualDensity: density ?? VisualDensity.standard,
    filledButtonTheme: FilledButtonThemeData(style: focused),
    textButtonTheme: TextButtonThemeData(style: focused),
    iconButtonTheme: IconButtonThemeData(style: focused),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: ButtonStyle(
        side: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.focused)) {
            return ring;
          }
          return BorderSide(
            color: states.contains(WidgetState.disabled)
                ? colors.onSurface.withValues(alpha: 0.12)
                : colors.outline,
          );
        }),
      ),
    ),
  );
}

TextStyle? _quiet(BuildContext context) {
  final theme = Theme.of(context);
  return theme.textTheme.bodyMedium?.copyWith(
    color: theme.colorScheme.onSurfaceVariant,
  );
}

/// An explanation below what it explains.
class Hint extends StatelessWidget {
  const Hint(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Text(text, style: _quiet(context));
}

/// Puts [action] at the end of the row, or below when there is no room.
class Beside extends StatelessWidget {
  const Beside({required this.child, required this.action, super.key});

  final Widget child;
  final Widget action;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      if (constraints.maxWidth < MediaQuery.textScalerOf(context).scale(400)) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            child,
            const SizedBox(height: 12),
            Align(alignment: AlignmentDirectional.centerEnd, child: action),
          ],
        );
      }
      return Row(
        children: [
          Expanded(child: child),
          const SizedBox(width: 16),
          action,
        ],
      );
    },
  );
}

/// What is going on, on top of every state.
class StateHeader extends StatelessWidget {
  const StateHeader(
    this.icon,
    this.title, {
    this.details,
    this.action,
    super.key,
  });

  final IconData icon;
  final String title;
  final String? details;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = Row(
      children: [
        CircleAvatar(
          radius: 24,
          backgroundColor: theme.colorScheme.primaryContainer,
          foregroundColor: theme.colorScheme.onPrimaryContainer,
          child: Icon(icon),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: theme.textTheme.headlineSmall),
              if (details case final details?) ...[
                Hint(details),
              ],
            ],
          ),
        ),
      ],
    );
    return switch (action) {
      null => text,
      final action => Beside(action: action, child: text),
    };
  }
}

/// Settings that belong together, one per row.
class SettingsCard extends StatelessWidget {
  const SettingsCard({required this.children, super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card.outlined(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      color: colors.surfaceContainerLow,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, child) in children.indexed) ...[
            if (index > 0) ...[
              const Divider(height: 1),
            ],
            child,
          ],
        ],
      ),
    );
  }
}

/// The padding of a row in a [SettingsCard].
const cardPadding = EdgeInsets.symmetric(horizontal: 20, vertical: 14);

/// Something that happened or that needs attention.
class Notice extends StatelessWidget {
  const Notice(
    this.text, {
    this.error = false,
    this.icon,
    this.strong,
    super.key,
  });

  final String text;
  final bool error;
  final IconData? icon;

  /// A part of [text] to stand out, such as the website.
  final String? strong;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final foreground = error
        ? colors.onErrorContainer
        : colors.onSecondaryContainer;
    final at = strong == null ? -1 : text.indexOf(strong!);
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: error ? colors.errorContainer : colors.secondaryContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              icon ?? (error ? Icons.error_outline : Icons.info_outline),
              size: 20,
              color: foreground,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    if (at < 0) ...[
                      TextSpan(text: text),
                    ] else ...[
                      TextSpan(text: text.substring(0, at)),
                      TextSpan(
                        text: strong,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      TextSpan(text: text.substring(at + strong!.length)),
                    ],
                  ],
                ),
                style: theme.textTheme.bodyMedium?.copyWith(color: foreground),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The buttons that end a page. The main one comes last.
class PageActions extends StatelessWidget {
  const PageActions({required this.children, super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => OverflowBar(
    alignment: MainAxisAlignment.end,
    overflowAlignment: OverflowBarAlignment.end,
    spacing: 8,
    overflowSpacing: 8,
    children: children,
  );
}
