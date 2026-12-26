import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass/ui/screens/password_list.dart';
import 'package:authpass/ui/widgets/entry_avatar.dart';
import 'package:authpass/utils/extension_methods.dart';
import 'package:authpass/utils/password_strength.dart';
import 'package:authpass/utils/text_sort.dart';
import 'package:authpass_passkey/kdbx_passkey.dart';
import 'package:authpass_totp/kdbx_totp.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// Which passwords in a vault should be changed.
class VaultPasswords {
  const VaultPasswords._({required this.shared, required this.easy});

  /// Looks at everything in [file] which was not deleted. The first time,
  /// this only is fast after [prepare].
  factory VaultPasswords.of(KdbxFile file) {
    final byPassword = <String, List<KdbxEntry>>{};
    final easy = <KdbxEntry>[];
    for (final (entry, value) in _passwords(file)) {
      byPassword.putIfAbsent(value.getText()!, () => []).add(entry);
      if (_isEasy(value)) {
        easy.add(entry);
      }
    }
    return VaultPasswords._(
      shared: [
        for (final entries in byPassword.values) ...[
          if (entries.length > 1) ...[
            _sorted(entries),
          ],
        ],
      ]..sort((a, b) => b.length.compareTo(a.length)),
      easy: _sorted(easy),
    );
  }

  /// The entries for every password which more than one has.
  final List<List<KdbxEntry>> shared;

  /// The entries whose password somebody would try early.
  final List<KdbxEntry> easy;

  int get sharedCount =>
      shared.fold(0, (count, entries) => count + entries.length);

  /// Rating a password takes about a millisecond. So this lets the user
  /// interface do something else in between, until [isCanceled].
  static Future<void> prepare(
    KdbxFile file, {
    required bool Function() isCanceled,
  }) async {
    final watch = Stopwatch()..start();
    for (final (_, value) in _passwords(file).toList()) {
      if (watch.elapsedMilliseconds > 8) {
        await Future<void>.delayed(Duration.zero);
        watch.reset();
      }
      if (isCanceled()) {
        return;
      }
      _isEasy(value);
    }
  }

  static Iterable<(KdbxEntry, StringValue)> _passwords(KdbxFile file) sync* {
    for (final entry in const AllEntries().entries([file])) {
      final value = entry.getString(KdbxKeyCommon.PASSWORD);
      final String? text;
      try {
        text = value?.getText();
      } on FormatException {
        // A damaged value can't be compared.
        continue;
      }
      if (value != null &&
          text != null &&
          text.trim().isNotEmpty &&
          !_elsewhere.hasMatch(text) &&
          !_pin.hasMatch(text)) {
        yield (entry, value);
      }
    }
  }

  /// KeePass can refer to the password of another entry.
  static final _elsewhere = RegExp(r'^\{REF:', caseSensitive: false); // NON-NLS

  /// Nobody can choose a better one for a bank card.
  static final _pin = RegExp(r'^\d{1,5}$'); // NON-NLS

  /// As long as the password stays the same.
  static final _known = Expando<bool>();

  static bool _isEasy(StringValue value) =>
      _known[value] ??= isEasyToGuess(value.getText()!);

  static List<KdbxEntry> _sorted(List<KdbxEntry> entries) =>
      entries.toList()..sort((a, b) => _key(a).compareTo(_key(b)));

  static String _key(KdbxEntry entry) =>
      foldForSorting(entry.label ?? nonNls(''));
}

/// How much of what a vault has.
class VaultContents {
  const VaultContents._({
    required this.entries,
    required this.groups,
    required this.codes,
    required this.passkeys,
    required this.attachments,
    required this.deleted,
  });

  factory VaultContents.of(KdbxFile file) {
    final entries = const AllEntries().entries([file]).toList();
    final bin = file.recycleBin;
    final deletedGroups = bin?.getAllGroups().length ?? 0;
    return VaultContents._(
      entries: entries.length,
      // Without the vault itself.
      groups: file.body.rootGroup.getAllGroups().length - 1 - deletedGroups,
      codes: entries
          .where((entry) => KdbxTotp.preferredField(entry.getString) != null)
          .length,
      passkeys: entries.where(KdbxPasskey.isPresent).length,
      attachments: entries.fold(
        0,
        (count, entry) => count + entry.binaryEntries.length,
      ),
      deleted: bin?.getAllEntries().length ?? 0,
    );
  }

  final int entries;
  final int groups;
  final int codes;
  final int passkeys;
  final int attachments;
  final int deleted;
}

/// The entries with the passwords which should be changed.
class VaultPasswordList extends StatelessWidget {
  const VaultPasswordList({
    super.key,
    required this.file,
    required this.shared,
  });

  final KdbxFile file;

  /// Whether this is about the same password in several entries, and not about
  /// those which are easy to guess.
  final bool shared;

  @override
  Widget build(BuildContext context) => StreamBuilder<void>(
    stream: file.dirtyObjectsChanged,
    builder: (context, _) {
      final loc = AppLocalizations.of(context);
      final theme = Theme.of(context);
      final passwords = VaultPasswords.of(file);
      final groups = shared
          ? passwords.shared
          : [
              if (passwords.easy.isNotEmpty) ...[
                passwords.easy,
              ],
            ];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              groups.isEmpty
                  ? (shared ? loc.vaultSharedNone : loc.vaultEasyNone)
                  : (shared ? loc.vaultSharedWhy : loc.vaultEasyWhy),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          for (final entries in groups) ...[
            if (shared) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                child: Semantics(
                  header: true,
                  child: Text(
                    loc.vaultSharedGroup(entries.length),
                    style: theme.textTheme.titleSmall,
                  ),
                ),
              ),
            ],
            for (final entry in entries) ...[
              _EntryTile(entry: entry),
            ],
          ],
        ],
      );
    },
  );
}

class _EntryTile extends StatelessWidget {
  const _EntryTile({required this.entry});

  final KdbxEntry entry;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final vm = EntryViewModel(entry, context.read<KdbxBloc>());
    final username = entry
        .getString(KdbxKeyCommon.USER_NAME)
        ?.getText()
        ?.nullIfBlank();
    final navigation = AppNavigation.current;
    return ListTile(
      leading: EntryAvatar(vm: vm),
      title: Text(vm.label?.nullIfBlank() ?? loc.noTitle),
      subtitle: username == null ? null : Text(username),
      trailing: navigation == null ? null : const Icon(AppIcons.chevronRight),
      onTap: navigation == null
          ? null
          : () {
              // The settings can be above the main screen.
              Navigator.of(
                context,
                rootNavigator: true,
              ).popUntil((route) => route.isFirst);
              navigation.showEntry(entry);
            },
    );
  }
}
