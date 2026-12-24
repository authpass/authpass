import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass_passkey/kdbx_passkey.dart';
import 'package:flutter/material.dart';
import 'package:kdbx/kdbx.dart';

/// What the entry details show of a passkey. Never holds its key or ids.
class EntryPasskey {
  const EntryPasskey({required String this.site, required this.username});

  const EntryPasskey._unreadable()
    : site = null,
      username = CharConstants.empty;

  /// Returns null if [entry] has no passkey.
  static EntryPasskey? of(KdbxEntry entry) {
    try {
      final passkey = KdbxPasskey.read(entry);
      if (passkey == null) {
        return null;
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

/// Read-only row for the passkey of an entry.
class EntryPasskeyRow extends StatelessWidget {
  const EntryPasskeyRow({super.key, required this.passkey});

  final EntryPasskey passkey;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final site = passkey.site;
    return Padding(
      // Leaves the space the other fields use for their menu.
      padding: const EdgeInsets.only(left: 16, right: 64),
      child: MergeSemantics(
        child: InputDecorator(
          decoration: InputDecoration(
            filled: true,
            prefixIcon: const Icon(Icons.key),
            labelText: loc.entryPasskeyLabel,
          ),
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
    );
  }
}
