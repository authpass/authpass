import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass/ui/screens/mail/copy_button.dart';
import 'package:authpass/ui/screens/mail/mail_actions.dart';
import 'package:authpass/ui/screens/mail/mail_overview.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// One address, with everything which can be done with it.
class AddressCard extends StatefulWidget {
  const AddressCard({
    super.key,
    required this.address,
    required this.overview,
    this.showName = false,
  });

  final OwnAddress address;
  final MailOverview overview;

  /// Whether nothing around this says whose address it is.
  final bool showName;

  @override
  State<AddressCard> createState() => _AddressCardState();
}

class _AddressCardState extends State<AddressCard> {
  /// Where the switch goes while the server is told.
  bool? _receives;

  Future<void> _setReceives(bool receives) async {
    setState(() => _receives = receives);
    await setReceivesMail(context, widget.address, receives: receives);
    if (mounted) {
      setState(() => _receives = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final address = widget.address;
    final receives = _receives ?? !address.isOff;
    final created = MaterialLocalizations.of(
      context,
    ).formatShortDate(address.mailbox.createdAt.toLocal());
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        border: Border.all(color: colors.outlineVariant),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.showName) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: Row(
                  children: [
                    OwnAddressAvatar(address: address, size: 32),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        address.name,
                        style: theme.textTheme.titleSmall,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
              child: Row(
                children: [
                  Expanded(
                    child: SelectableText(
                      address.address,
                      style: theme.textTheme.bodyMedium?.merge(
                        AuthPassTheme.monoStyle,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  CopyButton(text: address.address),
                ],
              ),
            ),
            SwitchListTile(
              title: Text(loc.mailReceives),
              subtitle: Text(
                receives ? loc.mailReceivesOn : loc.mailReceivesOff,
              ),
              value: receives,
              onChanged: _receives == null ? _setReceives : null,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Text(
                loc.mailAddressCreated(created),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
            Padding(
              // The buttons have a margin of their own.
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
              child: Wrap(
                children: [
                  if (address.entry case final entry?) ...[
                    TextButton.icon(
                      icon: const Icon(AppIcons.key, size: 20),
                      label: Text(loc.mailOpenEntry),
                      onPressed: () =>
                          context.read<AppNavigation>().showEntry(entry),
                    ),
                  ],
                  TextButton.icon(
                    style: TextButton.styleFrom(foregroundColor: colors.error),
                    icon: const Icon(AppIcons.delete, size: 20),
                    label: Text(loc.mailDeleteAddress),
                    onPressed: () =>
                        deleteAddress(context, address, widget.overview),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
