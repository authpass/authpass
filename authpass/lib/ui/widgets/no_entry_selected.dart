import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass/ui/widgets/setup_card.dart';
import 'package:authpass/ui/widgets/setup_progress.dart';
import 'package:authpass/ui/widgets/shortcut/authpass_intents.dart';
import 'package:authpass/ui/widgets/shortcut/shortcuts.dart';
import 'package:authpass/utils/constants.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:rxdart/rxdart.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// Fills the place of the entry beside the list while none is selected.
class NoEntrySelected extends StatelessWidget {
  const NoEntrySelected({
    super.key,
    this.isWeb = kIsWeb,
    this.hasSetup = true,
  });

  /// Whether to suggest what to do with a new vault. The AutoFill selector must
  /// not, as that writes.
  final bool hasSetup;

  final bool isWeb;

  @override
  Widget build(BuildContext context) {
    final files = context.watch<KdbxBloc>().openedFilesKdbx;
    // Tells when files are opened or closed.
    context.watch<OpenedKdbxFiles>();
    return Scaffold(
      body: StreamBuilder<void>(
        stream: Rx.merge(files.map((file) => file.dirtyObjectsChanged)),
        builder: (context, _) => _build(
          context,
          hasEntries: const AllEntries().entries(files).isNotEmpty,
        ),
      ),
    );
  }

  Widget _build(BuildContext context, {required bool hasEntries}) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final quiet = Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          children: [
            Image.asset(
              AssetConstants.logoKey,
              width: 104,
              opacity: const AlwaysStoppedAnimation(0.35),
              excludeFromSemantics: true,
            ),
            // Without entries the list says so, and has the button to add one.
            if (hasEntries) ...[
              const SizedBox(height: 24),
              Text(
                loc.selectEntryPlaceholder,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              if (hasKeyboard(theme.platform)) ...[
                const SizedBox(height: 24),
                _ShortcutHints(isWeb: isWeb),
              ],
            ],
          ],
        ),
      ),
    );
    if (!hasSetup) {
      return quiet;
    }
    return SetupProgressBuilder(
      builder: (context, vaults) {
        final card = SetupCard.next(vaults);
        return card == null
            ? quiet
            : Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 460),
                    child: card,
                  ),
                ),
              );
      },
    );
  }

  /// Whether people have a keyboard at hand here, so that shortcuts help.
  static bool hasKeyboard(TargetPlatform platform) => switch (platform) {
    TargetPlatform.macOS ||
    TargetPlatform.windows ||
    TargetPlatform.linux => true,
    TargetPlatform.android ||
    TargetPlatform.iOS ||
    TargetPlatform.fuchsia => false,
  };
}

/// The few shortcuts which help to get to an entry and to copy from it.
class _ShortcutHints extends StatelessWidget {
  const _ShortcutHints({required this.isWeb});

  final bool isWeb;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final hints = [
      ?_hint<SearchIntent>(context),
      (nonNls('↑ ↓'), loc.shortcutMoveUpDown),
      ?_hint<CopyPasswordIntent>(context),
      // Browsers open a new tab instead.
      if (!isWeb) ...[
        ?_hint<CopyTotpIntent>(context),
      ],
      ?_hint<NewEntryIntent>(context),
    ];
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Table(
      defaultColumnWidth: const IntrinsicColumnWidth(),
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        for (final (keys, label) in hints) ...[
          TableRow(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border.all(color: colors.outlineVariant),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      child: Text(
                        keys,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: colors.onSurface,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 16),
                child: Text(
                  label,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  /// The keys and the name of a shortcut, if this platform has it.
  (String, String)? _hint<T extends Intent>(BuildContext context) {
    final platform = Theme.of(context).platform;
    for (final shortcut in shortcutsFor(platform, isWeb: isWeb)) {
      if (shortcut.intent is T) {
        return (
          shortcut.keysLabel(context),
          shortcut.label(AppLocalizations.of(context)),
        );
      }
    }
    return null;
  }
}
