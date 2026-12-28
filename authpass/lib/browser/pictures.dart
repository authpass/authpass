import 'package:authpass/ui/app_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

// Drawn rather than captured, so they stay sharp and readable at this size.
// The labels are the English texts that macOS and the extension really show.

/// The macOS folder window with the button to click.
class FolderPicture extends StatelessWidget {
  const FolderPicture({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return _Window(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(AppIcons.folder, size: 18, color: colors.outline),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                nonNls('NativeMessagingHosts'),
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        for (final width in const [0.7, 0.5]) ...[
          FractionallySizedBox(
            alignment: Alignment.centerLeft,
            widthFactor: width,
            child: const _Line(),
          ),
          const SizedBox(height: 8),
        ],
        Align(
          alignment: Alignment.centerRight,
          child: _Target(nonNls('Register helper')),
        ),
      ],
    );
  }
}

/// The AuthPass page in Chrome with the button to click.
class ComparePicture extends StatelessWidget {
  const ComparePicture({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return _Window(
      children: [
        Row(
          children: [
            const Expanded(child: _Line()),
            const SizedBox(width: 10),
            Icon(AppIcons.extension, size: 18, color: colors.outline),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                border: Border.all(color: colors.primary, width: 2),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Image.asset(
                'assets/images/logo_icon.png', // NON-NLS
                width: 18,
                height: 18,
              ),
            ),
          ],
        ),
        const Divider(height: 20),
        Text(
          nonNls('Connect to AuthPass'),
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: _Target(nonNls('Compare codes')),
        ),
      ],
    );
  }
}

class _Window extends StatelessWidget {
  const _Window({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    // The text next to it says the same. Don't offer fake buttons.
    return ExcludeSemantics(
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: colors.surface,
          border: Border.all(color: colors.outlineVariant),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line();

  @override
  Widget build(BuildContext context) => Container(
    height: 12,
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(6),
    ),
  );
}

class _Target extends StatelessWidget {
  const _Target(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: colors.primary,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            label,
            style: Theme.of(
              context,
            ).textTheme.labelLarge?.copyWith(color: colors.onPrimary),
          ),
        ),
        const SizedBox(width: 4),
        Icon(AppIcons.tap, size: 22, color: colors.primary),
      ],
    );
  }
}
