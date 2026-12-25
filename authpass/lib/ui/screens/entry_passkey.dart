import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:authpass_passkey/kdbx_passkey.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';

/// What the entry details show of a passkey. Never holds its key or ids.
class EntryPasskey {
  const EntryPasskey({required String this.site, required this.username});

  const EntryPasskey._unreadable()
    : site = null,
      username = CharConstants.empty;

  /// Returns null if [entry] has no passkey fields.
  static EntryPasskey? of(KdbxEntry entry) {
    try {
      final passkey = KdbxPasskey.read(entry);
      if (passkey == null) {
        // Another app can remove the shared fields and leave the origin. It is
        // hidden from the field list, so only this row can remove it.
        return entry.getString(KdbxPasskey.origin) == null
            ? null
            : const EntryPasskey._unreadable();
      }
      return EntryPasskey(
        site: passkey.relyingParty,
        username: passkey.username,
      );
    } on FormatException {
      return const EntryPasskey._unreadable();
    }
  }

  /// Null if the passkey is incomplete, damaged or not supported.
  final String? site;

  /// Empty if the site gave no account name.
  final String username;
}

/// Explains what [passkey] is and what it is for.
Future<void> showPasskeyInfo(
  BuildContext context,
  EntryPasskey passkey,
) => showDialog<void>(
  context: context,
  routeSettings: const RouteSettings(name: '/dialog/passkeyInfo'),
  builder: (context) {
    final loc = AppLocalizations.of(context);
    final site = passkey.site;
    return AlertDialog(
      scrollable: true,
      title: Text(loc.entryPasskeyInfoTitle),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 16,
        children: [
          Text(loc.entryPasskeyInfoBody),
          Text(
            site == null
                ? loc.entryPasskeyUnreadable
                : loc.entryPasskeyInfoSite(site),
          ),
          Text(loc.entryPasskeyInfoAccounts),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(MaterialLocalizations.of(context).okButtonLabel),
        ),
      ],
    );
  },
);

/// Read-only row for the passkey of an entry.
class EntryPasskeyRow extends StatelessWidget {
  const EntryPasskeyRow({
    super.key,
    required this.passkey,
    required this.onRemove,
  });

  final EntryPasskey passkey;

  /// Called after the user confirmed.
  final VoidCallback onRemove;

  Future<void> _confirmRemove(BuildContext context) async {
    final loc = AppLocalizations.of(context);
    final confirmed = await DialogUtils.showConfirmDialog(
      context: context,
      params: ConfirmDialogParams(
        title: loc.entryPasskeyRemoveTitle,
        content: loc.entryPasskeyRemoveBody,
        positiveButtonText: loc.entryPasskeyRemoveConfirm,
      ),
    );
    if (confirmed && context.mounted) {
      onRemove();
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final site = passkey.site;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          Expanded(
            child: MergeSemantics(
              child: Stack(
                children: [
                  InputDecorator(
                    decoration: InputDecoration(
                      filled: true,
                      prefixIcon: const Icon(AppIcons.passkey),
                      suffixIcon: const Icon(AppIcons.info),
                      labelText: loc.entryPasskeyLabel,
                    ),
                    child: DefaultTextStyle.merge(
                      // The text size of the other fields.
                      style: Theme.of(context).textTheme.bodyLarge,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(site ?? loc.entryPasskeyUnreadable),
                          if (passkey.username.isNotEmpty) ...[
                            Text(passkey.username),
                          ],
                        ],
                      ),
                    ),
                  ),
                  // On top, because the fill would cover the tap highlight.
                  Positioned.fill(
                    child: Material(
                      type: MaterialType.transparency,
                      child: InkWell(
                        onTap: () => showPasskeyInfo(context, passkey),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          // As wide as the menu of the other fields.
          SizedBox.square(
            dimension: 48,
            child: IconButton(
              icon: const Icon(AppIcons.delete),
              tooltip: loc.entryPasskeyRemoveAction,
              onPressed: () => _confirmRemove(context),
            ),
          ),
        ],
      ),
    );
  }
}
