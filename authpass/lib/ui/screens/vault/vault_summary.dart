import 'package:authpass/bloc/kdbx/master_password_rating.dart';
import 'package:authpass/bloc/kdbx/vault_protection.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass/ui/screens/vault/vault_passwords.dart';
import 'package:authpass/ui/widgets/primary_button.dart';
import 'package:authpass/utils/password_strength.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// What to say about something which keeps the vault safe.
enum VaultStatus {
  good,
  better,

  /// AuthPass can't know it yet.
  unknown,
}

/// The word and the reasons for a master password, for example "Good" and
/// "14 characters · Common words or names".
String passwordStrengthName(AppLocalizations loc, PasswordStrength strength) =>
    switch (strength) {
      PasswordStrength.weak => loc.passwordStrengthWeak,
      PasswordStrength.fair => loc.passwordStrengthFair,
      PasswordStrength.good => loc.passwordStrengthGood,
      PasswordStrength.strong => loc.passwordStrengthStrong,
    };

String passwordReasons(AppLocalizations loc, PasswordRating rating) => [
  loc.vaultPasswordLength(rating.length),
  // A long password is strong although it has words.
  if (rating.strength != PasswordStrength.strong) ...[
    for (final weakness in rating.weaknesses) ...[
      switch (weakness) {
        PasswordWeakness.commonWords => loc.vaultPasswordWords,
        PasswordWeakness.repeats => loc.vaultPasswordRepeats,
        PasswordWeakness.rows => loc.vaultPasswordRows,
        PasswordWeakness.dates => loc.vaultPasswordDates,
      },
    ],
  ],
].join(nonNls(' · '));

/// Says whether the vault is safe, what to do next, and why.
class VaultSummary extends StatelessWidget {
  const VaultSummary({
    super.key,
    required this.file,
    required this.passwords,
    this.canProtect = true,
    required this.onCheckPassword,
    required this.onChangePassword,
    required this.onShow,
  });

  final KdbxFile file;

  /// Null while AuthPass is still looking at them.
  final VaultPasswords? passwords;

  /// Whether the vault can be saved with another [VaultProtection].
  final bool canProtect;
  final VoidCallback onCheckPassword;
  final VoidCallback onChangePassword;
  final ValueChanged<VaultPage> onShow;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final rating = MasterPasswordRating.of(file);
    final withoutPassword = MasterPasswordRating.isWithoutPassword(file);
    final isLow =
        rating != null && rating.strength.index < PasswordStrength.good.index;
    final light = canProtect && !(VaultProtection.of(file)?.isEnough ?? false);
    final shared = passwords?.shared.isNotEmpty ?? false;
    final easy = passwords?.easy.isNotEmpty ?? false;
    final things = [
      isLow,
      light,
      shared,
      easy,
    ].where((thing) => thing).length;

    final (title, body) = switch (passwords) {
      _ when rating == null && !withoutPassword => (
        loc.vaultProtectedTitle,
        loc.vaultProtectedBody,
      ),
      _ when isLow => (
        loc.vaultPasswordLowTitle,
        loc.vaultPasswordLowBody,
      ),
      null => (loc.vaultChecking, loc.vaultCheckedHere),
      _ when things > 0 => (
        loc.vaultBetterTitle(things),
        light
            ? loc.vaultProtectionWhy
            : shared
            ? loc.vaultSharedWhy
            : loc.vaultEasyWhy,
      ),
      _ => (loc.vaultFineTitle, loc.vaultFineBody),
    };
    final next = [
      if (rating == null && !withoutPassword) ...[
        (loc.vaultCheckPassword, onCheckPassword),
      ],
      if (isLow) ...[
        (loc.changeMasterPasswordActionLabel, onChangePassword),
      ],
      if (light) ...[
        (loc.vaultProtectionAction, () => onShow(VaultPage.protection)),
      ],
      if (shared) ...[
        (loc.vaultSharedShow, () => onShow(VaultPage.shared)),
      ],
      if (easy) ...[
        (loc.vaultEasyShow, () => onShow(VaultPage.easy)),
      ],
    ].take(2);

    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Card(
      elevation: 0,
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      color: colors.primaryContainer,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  next.isEmpty && passwords != null
                      ? AppIcons.checkCircle
                      : AppIcons.security,
                  color: colors.onPrimaryContainer,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.titleLarge?.copyWith(
                          color: colors.onPrimaryContainer,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        body,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onPrimaryContainer,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (next.isNotEmpty) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (index, (label, onPressed)) in next.indexed) ...[
                    if (index == 0) ...[
                      PrimaryButton(
                        large: false,
                        onPressed: onPressed,
                        child: Text(label),
                      ),
                    ] else ...[
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: colors.onPrimaryContainer,
                          side: BorderSide(color: colors.onPrimaryContainer),
                        ),
                        onPressed: onPressed,
                        child: Text(label),
                      ),
                    ],
                  ],
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Something about the vault, and how good it is in a word.
class VaultStatusTile extends StatelessWidget {
  const VaultStatusTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.status,
    required this.word,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VaultStatus status;
  final String word;
  final VoidCallback? onTap;

  /// From here the word needs a line of its own.
  static const _largeText = 1.4;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final (statusIcon, color) = switch (status) {
      VaultStatus.good => (AppIcons.checkCircle, colors.success),
      VaultStatus.better => (AppIcons.warning, colors.warning),
      VaultStatus.unknown => (AppIcons.help, colors.onSurfaceVariant),
    };
    final below = MediaQuery.textScalerOf(context).scale(1) > _largeText;
    final result = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(statusIcon, size: 20, color: color),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            word,
            style: theme.textTheme.labelLarge?.copyWith(color: color),
          ),
        ),
      ],
    );
    return ListTile(
      leading: Icon(icon),
      title: Text(title),
      subtitle: below
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [Text(subtitle), result],
            )
          : Text(subtitle),
      trailing: below ? null : result,
      onTap: onTap,
    );
  }
}

/// A heading above a few rows.
class VaultSection extends StatelessWidget {
  const VaultSection({
    super.key,
    required this.title,
    this.note,
    required this.children,
  });

  final String title;

  /// Below the rows.
  final String? note;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
          child: Semantics(
            header: true,
            child: Text(
              title,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
        ...children,
        if (note case final note?) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Text(
              note,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// How many entries and other things there are.
class VaultStatistics extends StatelessWidget {
  const VaultStatistics({super.key, required this.contents});

  final VaultContents contents;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          for (final (count, name) in [
            (contents.entries, loc.vaultCountEntries(contents.entries)),
            (contents.groups, loc.vaultCountGroups(contents.groups)),
            (contents.codes, loc.vaultCountCodes),
            (contents.passkeys, loc.vaultCountPasskeys(contents.passkeys)),
            (
              contents.attachments,
              loc.vaultCountAttachments(contents.attachments),
            ),
            (contents.deleted, loc.vaultCountDeleted),
          ]) ...[
            MergeSemantics(
              child: SizedBox(
                width: 104 * scale.clamp(1, 2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$count', // NON-NLS
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      name,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
