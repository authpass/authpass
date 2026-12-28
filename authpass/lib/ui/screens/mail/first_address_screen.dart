import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/widgets/setup_scaffold.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

final _logger = Logger('first_address_screen');

/// What to know before the first address: mail is not encrypted like a vault,
/// and an address ends with the account.
///
/// Closes with true if somebody wants one.
class FirstAddressScreen extends StatelessWidget {
  const FirstAddressScreen({super.key});

  static Route<bool> route() => MaterialPageRoute<bool>(
    settings: const RouteSettings(name: '/mail/firstAddress'),
    builder: (context) => const FirstAddressScreen(),
  );

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return SetupScaffold(
      title: loc.firstAddressTitle,
      lead: loc.firstAddressLead,
      children: [
        SetupHint(
          icon: AppIcons.security,
          title: loc.firstAddressVaultTitle,
          text: loc.firstAddressVault,
        ),
        const SizedBox(height: 16),
        SetupHint(
          icon: AppIcons.email,
          title: loc.firstAddressMailTitle,
          text: loc.firstAddressMail,
        ),
        const SizedBox(height: 16),
        SetupHint(
          icon: AppIcons.cloud,
          title: loc.firstAddressAccountTitle,
          text: loc.firstAddressAccount,
        ),
        const SizedBox(height: 28),
        SetupButton(
          label: loc.firstAddressCreate,
          onPressed: () => Navigator.of(context).pop(true),
        ),
      ],
    );
  }
}

/// Shows [FirstAddressScreen] if the account has no address yet. Returns
/// whether to make one.
Future<bool> mayCreateAddress(BuildContext context) async {
  final addresses = context.read<AuthPassCloudBloc>().mailboxList;
  try {
    // A list which didn't load before would only repeat its error.
    final list = addresses.hasError
        ? await addresses.reload()
        : await addresses.load();
    if (list?.mailboxes?.isNotEmpty ?? false) {
      return true;
    }
  } catch (error) {
    // Making one says what is wrong.
    _logger.info('Unable to look for addresses. ${error.runtimeType}');
    return true;
  }
  // Somebody can tap twice, or leave, while the list loads.
  if (!context.mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) {
    return false;
  }
  return await Navigator.of(
        context,
        rootNavigator: true,
      ).push(FirstAddressScreen.route()) ??
      false;
}
