import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass/ui/navigation/places_list.dart';
import 'package:authpass/ui/screens/mail/mail_overview.dart';
import 'package:authpass/ui/screens/mail/new_address_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// Shows whose mail to look at, where that is not always visible.
Future<void> showMailPlaces(BuildContext context) {
  final navigation = context.read<AppNavigation>();
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    routeSettings: const RouteSettings(name: '/mail/places'),
    builder: (sheetContext) => ChangeNotifierProvider.value(
      value: navigation,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.8,
        ),
        child: MailPlacesList(
          onLeave: () => Navigator.of(sheetContext).pop(),
        ),
      ),
    ),
  );
}

/// The inbox and all addresses.
class MailPlacesList extends StatelessWidget {
  const MailPlacesList({super.key, this.onLeave});

  /// Closes the sheet which this is in. Without one there is a button for a new
  /// address above this already.
  final VoidCallback? onLeave;

  @override
  Widget build(BuildContext context) {
    final navigation = context.watch<AppNavigation>();
    final loc = AppLocalizations.of(context);
    final onLeave = this.onLeave;

    void show([String? address]) {
      onLeave?.call();
      navigation.showMail(address);
    }

    return MailBuilder(
      builder: (context, overview) {
        final addresses = overview.addresses ?? const [];
        return ListView(
          shrinkWrap: onLeave != null,
          primary: false,
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
          children: [
            PlaceTile(
              icon: const Icon(AppIcons.mailbox),
              name: loc.mailInbox,
              selected: navigation.mailAddress == null,
              onTap: show,
              trailing: _New(count: overview.mail.unread),
            ),
            if (addresses.isNotEmpty) ...[
              PlacesHeading(title: loc.mailAddresses),
            ],
            for (final address in addresses) ...[
              PlaceTile(
                key: ValueKey(address.address),
                icon: OwnAddressAvatar(
                  address: address,
                  size: 24,
                  isSelected: navigation.mailAddress == address.address,
                ),
                name: address.name,
                selected: navigation.mailAddress == address.address,
                onTap: () => show(address.address),
                trailing: address.isOff
                    ? const _Off()
                    : _New(count: overview.unreadOf(address)),
              ),
            ],
            if (onLeave != null) ...[
              const Divider(height: 24),
              PlaceTile(
                icon: const Icon(AppIcons.add),
                name: loc.mailNewAddress,
                onTap: () {
                  final app = Navigator.of(context, rootNavigator: true);
                  onLeave();
                  showNewAddress(app.context);
                },
              ),
            ],
          ],
        );
      },
    );
  }
}

class _New extends StatelessWidget {
  const _New({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return count == 0
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(
              AppLocalizations.of(context).mailNew(count),
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          );
  }
}

class _Off extends StatelessWidget {
  const _Off();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        AppLocalizations.of(context).mailAddressOff,
        style: theme.textTheme.labelMedium?.copyWith(
          color: colors.onSurfaceVariant,
        ),
      ),
    );
  }
}
