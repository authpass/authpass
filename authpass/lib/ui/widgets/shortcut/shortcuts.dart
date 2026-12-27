import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/widgets/shortcut/authpass_intents.dart';
import 'package:authpass/utils/constants.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

typedef LabelProvider = String Function(AppLocalizations loc);

/// The shortcuts which work on [platform].
Iterable<AuthPassShortcut> shortcutsFor(
  TargetPlatform platform, {
  bool isWeb = kIsWeb,
}) => defaultAuthPassShortcuts.where(
  (shortcut) => shortcut.isAvailable(platform, isWeb: isWeb),
);

final defaultAuthPassShortcuts = [
  AuthPassShortcut.def(
    key: LogicalKeyboardKey.keyF,
    intent: const SearchIntent(),
    label: (loc) => loc.searchButtonLabel,
  ),
  AuthPassShortcut(
    mac: const SingleActivator(
      LogicalKeyboardKey.keyN,
      meta: true,
      includeRepeats: false,
    ),
    linux: _newEntryWithControl,
    windows: _newEntryWithControl,
    intent: const NewEntryIntent(),
    label: (loc) => loc.addNewPassword,
    // Browsers open a new window instead.
    isAvailable: (_, {required isWeb}) => !isWeb,
  ),
  AuthPassShortcut.def(
    key: LogicalKeyboardKey.keyE,
    intent: EditEntryIntent(),
    label: (loc) => loc.entryEditTitle,
    includeRepeats: false,
  ),
  AuthPassShortcut.def(
    key: LogicalKeyboardKey.keyB,
    intent: CopyUsernameIntent(),
    label: (loc) => loc.shortcutCopyUsername,
  ),
  AuthPassShortcut.def(
    key: LogicalKeyboardKey.keyC,
    intent: CopyPasswordIntent(),
    label: (loc) => loc.shortcutCopyPassword,
  ),
  AuthPassShortcut.def(
    key: LogicalKeyboardKey.keyT,
    intent: CopyTotpIntent(),
    label: (loc) => loc.shortcutCopyTotp,
  ),
  AuthPassShortcut.all(
    key: const SingleActivator(LogicalKeyboardKey.arrowUp),
    intent: MoveUpIntent(),
    label: (loc) => loc.shortcutMoveUp,
  ),
  AuthPassShortcut.all(
    key: const SingleActivator(LogicalKeyboardKey.keyP, control: true),
    intent: MoveUpIntent(),
    label: (loc) => loc.shortcutMoveUp,
    isAvailable: _movesWithControl,
  ),
  AuthPassShortcut.all(
    key: const SingleActivator(LogicalKeyboardKey.arrowDown),
    intent: MoveDownIntent(),
    label: (loc) => loc.shortcutMoveDown,
  ),
  AuthPassShortcut.all(
    key: const SingleActivator(LogicalKeyboardKey.keyN, control: true),
    intent: MoveDownIntent(),
    label: (loc) => loc.shortcutMoveDown,
    isAvailable: _movesWithControl,
  ),
  AuthPassShortcut.def(
    key: LogicalKeyboardKey.keyG,
    intent: GeneratePasswordIntent(),
    label: (loc) => loc.shortcutGeneratePassword,
    // Holding the keys would fill the field and then open the generator.
    includeRepeats: false,
  ),
  AuthPassShortcut.def(
    key: LogicalKeyboardKey.keyU,
    intent: CopyUrlIntent(),
    label: (loc) => loc.shortcutCopyUrl,
  ),
  AuthPassShortcut.def(
    key: LogicalKeyboardKey.keyO,
    intent: OpenUrlIntent(),
    label: (loc) => loc.shortcutOpenUrl,
  ),
  AuthPassShortcut.all(
    key: const SingleActivator(LogicalKeyboardKey.f2, includeRepeats: false),
    intent: const RenameGroupIntent(),
    label: (loc) => loc.shortcutRenameGroup,
  ),
  AuthPassShortcut(
    // As in the Finder.
    mac: const SingleActivator(
      LogicalKeyboardKey.backspace,
      meta: true,
      includeRepeats: false,
    ),
    linux: _delete,
    windows: _delete,
    intent: const TrashIntent(),
    label: (loc) => loc.shortcutTrash,
  ),
  AuthPassShortcut.def(
    key: LogicalKeyboardKey.keyZ,
    intent: const UndoChangeIntent(),
    label: (loc) => loc.shortcutUndo,
    includeRepeats: false,
  ),
  AuthPassShortcut.all(
    key: const SingleActivator(LogicalKeyboardKey.escape),
    intent: CancelSearchFilterIntent(),
    label: (loc) => loc.shortcutCancelSearch,
  ),
  AuthPassShortcut.all(
    key: const CharacterActivator(CharConstants.questionMark),
    intent: KeyboardShortcutHelpIntent(),
    label: (loc) => loc.shortcutShortcutHelp,
  ),
];

const _delete = SingleActivator(
  LogicalKeyboardKey.delete,
  includeRepeats: false,
);

const _newEntryWithControl = SingleActivator(
  LogicalKeyboardKey.keyN,
  control: true,
  includeRepeats: false,
);

/// Where Ctrl+N is not the shortcut for a new entry.
bool _movesWithControl(TargetPlatform platform, {required bool isWeb}) =>
    isWeb || platform == TargetPlatform.macOS || platform == TargetPlatform.iOS;

bool _isAlwaysAvailable(TargetPlatform platform, {required bool isWeb}) => true;

class AuthPassShortcut {
  const AuthPassShortcut({
    required this.mac,
    required this.linux,
    required this.windows,
    required this.intent,
    required this.label,
    this.isAvailable = _isAlwaysAvailable,
  });
  AuthPassShortcut.def({
    required LogicalKeyboardKey key,
    required Intent intent,
    required LabelProvider label,
    bool includeRepeats = true,
  }) : this(
         mac: SingleActivator(key, meta: true, includeRepeats: includeRepeats),
         linux: SingleActivator(
           key,
           control: true,
           includeRepeats: includeRepeats,
         ),
         windows: SingleActivator(
           key,
           control: true,
           includeRepeats: includeRepeats,
         ),
         intent: intent,
         label: label,
       );
  AuthPassShortcut.all({
    required ShortcutActivator key,
    required Intent intent,
    required LabelProvider label,
    bool Function(TargetPlatform platform, {required bool isWeb}) isAvailable =
        _isAlwaysAvailable,
  }) : this(
         mac: key,
         linux: key,
         windows: key,
         intent: intent,
         label: label,
         isAvailable: isAvailable,
       );

  final ShortcutActivator mac;
  final ShortcutActivator linux;
  final ShortcutActivator windows;
  final Intent intent;
  final LabelProvider label;
  final bool Function(TargetPlatform platform, {required bool isWeb})
  isAvailable;

  /// The keys for an intent, or null where people have no keyboard.
  static String? keysFor<T extends Intent>(BuildContext context) {
    final platform = Theme.of(context).platform;
    return switch (platform) {
      TargetPlatform.android ||
      TargetPlatform.iOS ||
      TargetPlatform.fuchsia => null,
      _ => shortcutsFor(
        platform,
      ).where((it) => it.intent is T).firstOrNull?.keysLabel(context),
    };
  }

  /// The [label] with the keys for an intent.
  static String tooltip<T extends Intent>(BuildContext context, String label) {
    final keys = keysFor<T>(context);
    return keys == null ? label : nonNls('$label ($keys)');
  }

  /// The keys as people know them, like ⌘F or Ctrl+F.
  ///
  /// [ShortcutActivator.debugDescribeKeys] is empty in a release.
  String keysLabel(BuildContext context) {
    final platform = Theme.of(context).platform;
    final trigger = triggerForPlatform(platform);
    if (trigger is CharacterActivator) {
      return trigger.character;
    }
    if (trigger is! SingleActivator) {
      return trigger.debugDescribeKeys();
    }
    final key = trigger.trigger == LogicalKeyboardKey.backspace
        ? nonNls('⌫')
        : trigger.trigger.keyLabel;
    if (trigger.meta) {
      return nonNls('⌘$key');
    }
    if (trigger.control) {
      final isApple =
          platform == TargetPlatform.macOS || platform == TargetPlatform.iOS;
      return isApple
          ? nonNls('⌃$key')
          : nonNls(
              '${MaterialLocalizations.of(context).keyboardKeyControl}+$key',
            );
    }
    return key;
  }

  ShortcutActivator triggerForPlatform(TargetPlatform platform) {
    switch (platform) {
      case TargetPlatform.android:
      case TargetPlatform.fuchsia:
      case TargetPlatform.linux:
        return linux;
      case TargetPlatform.iOS:
        return mac;
      case TargetPlatform.macOS:
        return mac;
      case TargetPlatform.windows:
        return windows;
    }
  }
}
