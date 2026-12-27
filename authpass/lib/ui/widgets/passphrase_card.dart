import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/utils/passphrase.dart';
import 'package:material_ui/material_ui.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// The words of a [Passphrase], each on a card of its own.
class PassphraseCard extends StatelessWidget {
  const PassphraseCard({
    super.key,
    required this.passphrase,
    this.hidden = false,
    this.right = const {},
    required this.actionIcon,
    required this.actionLabel,
    required this.onAction,
  });

  final Passphrase passphrase;

  /// Whether to show only the words which are [right].
  final bool hidden;

  /// The positions of the words which get a tick.
  final Set<int> right;

  final IconData actionIcon;
  final String actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.primaryContainer,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // The words are typed from left to right in every language.
            Directionality(
              textDirection: TextDirection.ltr,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (index, word) in passphrase.words.indexed) ...[
                    _Word(
                      position: index + 1,
                      word: hidden && !right.contains(index) ? null : word,
                      isRight: right.contains(index),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 4),
            TextButton.icon(
              style: TextButton.styleFrom(
                foregroundColor: colors.onPrimaryContainer,
                minimumSize: const Size(48, 48),
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              icon: Icon(actionIcon, size: 20),
              label: Text(actionLabel),
              onPressed: onAction,
            ),
          ],
        ),
      ),
    );
  }
}

class _Word extends StatelessWidget {
  const _Word({
    required this.position,
    required this.word,
    required this.isRight,
  });

  final int position;

  /// Null while it is hidden.
  final String? word;
  final bool isRight;

  /// Always as many, because the length would help to guess the word.
  @NonNls
  static const _dots = '•••••';

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final word = this.word;
    return Semantics(
      label: word == null
          ? loc.passphraseWordHidden(position)
          : isRight
          ? loc.passphraseWordRight(position, word)
          : loc.passphraseWord(position, word),
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: word == null
              ? colors.surface.withValues(alpha: 0.5)
              : colors.surface,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                word ?? _dots,
                style: AuthPassTheme.monoStyle.merge(
                  theme.textTheme.titleMedium?.copyWith(
                    fontFamily: AuthPassTheme.monoFontFamily,
                    color: word == null
                        ? colors.onSurfaceVariant
                        : colors.onSurface,
                  ),
                ),
              ),
            ),
            if (isRight) ...[
              const SizedBox(width: 6),
              Icon(AppIcons.check, size: 18, color: colors.success),
            ],
          ],
        ),
      ),
    );
  }
}
