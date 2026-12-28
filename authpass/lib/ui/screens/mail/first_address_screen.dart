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

/// Longer than that, nobody should wait to be asked.
const _loadTimeout = Duration(seconds: 5);

bool _isAsking = false;

/// Shows [FirstAddressScreen] if the account has no address yet. Returns
/// whether to make one.
///
/// Whoever taps again while this waits for the list doesn't get a second one.
Future<bool> mayCreateAddress(BuildContext context) async {
  if (_isAsking) {
    return false;
  }
  // What was tapped can be gone by then, for example in a wider window.
  final navigator = Navigator.of(context, rootNavigator: true);
  final bloc = context.read<AuthPassCloudBloc>();
  _isAsking = true;
  try {
    if (await _hasAddress(bloc)) {
      return true;
    }
    return navigator.mounted &&
        (await navigator.push(FirstAddressScreen.route()) ?? false);
  } finally {
    _isAsking = false;
  }
}

/// Also true if nobody knows. Making an address then says what is wrong.
Future<bool> _hasAddress(AuthPassCloudBloc bloc) async {
  final addresses = bloc.mailboxList;
  try {
    // A list which never loaded would only repeat its error.
    final list =
        await (addresses.hasValue ? addresses.load() : addresses.reload())
            .timeout(_loadTimeout);
    return list?.mailboxes?.isNotEmpty ?? false;
  } catch (error) {
    _logger.info('Unable to look for addresses. ${error.runtimeType}');
    return true;
  }
}
