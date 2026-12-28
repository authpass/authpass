import 'dart:async';

import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/cloud_account_code.dart';
import 'package:authpass/bloc/cloud_code.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/authpasscloud/authpass_cloud_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/screens/cloud/cloud_auth.dart';
import 'package:authpass/ui/screens/cloud/cloud_deleted_account.dart';
import 'package:authpass/ui/screens/cloud/cloud_devices_question.dart';
import 'package:authpass/ui/screens/cloud/cloud_vaults_screen.dart';
import 'package:authpass/ui/screens/settings/cloud_devices_settings.dart';
import 'package:authpass/ui/widgets/setup_scaffold.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/platform.dart';
import 'package:collection/collection.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

final _logger = Logger('cloud_link_screen');

enum _Page {
  working,
  signedIn,

  /// The account was deleted.
  deleted,

  /// Somebody is signed in, and other devices are, too.
  devices,
  used,
  older,

  /// Shows the code, for another device.
  unknown,

  /// The code doesn't count any more.
  ended,

  /// It can work the next time.
  failed,
}

/// What the link in an email for signing in leads to, if no page waits for it.
/// The system can close AuthPass while somebody reads their email, so it can
/// still sign in.
class CloudLinkScreen extends StatefulWidget {
  const CloudLinkScreen({super.key, required this.link});

  final CloudSignInLink link;

  static Route<void> route(CloudSignInLink link) =>
      last = MaterialPageRoute<void>(
        settings: const RouteSettings(name: '/cloudLink'),
        builder: (context) => CloudLinkScreen(link: link),
      );

  /// If the link started AuthPass, Quick Unlock can open a vault while this
  /// is on top.
  static Route<void>? last;

  @override
  State<CloudLinkScreen> createState() => _CloudLinkScreenState();
}

class _CloudLinkScreenState extends State<CloudLinkScreen> {
  static const _timeout = Duration(seconds: 30);

  late final _bloc = context.read<AuthPassCloudBloc>();
  var _page = _Page.working;
  String? _email;
  DeletedCloudAccount? _deleted;
  CloudDevices? _devices;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  Future<void> _open() async {
    final page = await _use();
    if (mounted) {
      setState(() => _page = page);
    }
  }

  Future<_Page> _use() async {
    try {
      switch (await _bloc.stateOfLink(widget.link)) {
        case CloudSignInLinkState.waiting:
          _email = _bloc.pendingEmail;
          _deleted = await _bloc
              .signInWithCode(widget.link.code)
              .timeout(_timeout);
          if (_deleted != null) {
            return _Page.deleted;
          }
          _countSignIn();
          if (mounted) {
            _devices = await CloudDevicesQuestion.load(context);
          }
          return _devices == null ? _Page.signedIn : _Page.devices;
        case CloudSignInLinkState.used:
          _email = await _bloc.loadLastEmail();
          return _Page.used;
        case CloudSignInLinkState.older:
          return _Page.older;
        case CloudSignInLinkState.unknown:
          return _Page.unknown;
      }
    } on CloudCodeRefusedException catch (error) {
      _logger.info('The link was refused. ${error.reason.name}');
      // Somebody can tap it twice.
      final state = await _bloc.stateOfLink(widget.link);
      return state == CloudSignInLinkState.used ? _Page.used : _Page.ended;
    } catch (error) {
      // Only the type, as the message can have the address.
      _logger.warning('Unable to use the link. ${error.runtimeType}');
      return _Page.failed;
    }
  }

  void _countSignIn() {
    if (mounted) {
      context.read<Analytics>().events.trackCloudAuth(
        CloudAuthAction.authSuccess,
      );
    }
  }

  void _takenBack() {
    _countSignIn();
    setState(() => _page = _Page.signedIn);
  }

  void _close() => Navigator.of(context).pop();

  void _tryAgain() {
    setState(() => _page = _Page.working);
    unawaited(_open());
  }

  /// Also for whoever is signed in already, and wanted another account.
  void _askAgain() => Navigator.of(
    context,
  ).pushReplacement(AuthPassCloudAuthScreen.route(replaces: true));

  /// Null if a vault is open already, or if the start page has some. The account
  /// can still be empty then.
  VoidCallback? get _openVault {
    final cloud = context
        .read<CloudStorageBloc>()
        .availableCloudStorage
        .whereType<AuthPassCloudProvider>()
        .firstOrNull;
    final hasVault =
        context.read<KdbxBloc>().openedFilesKdbx.isNotEmpty ||
        context.read<AppData>().previousFiles.isNotEmpty;
    return cloud == null || hasVault
        ? null
        : () => Navigator.of(
            context,
          ).pushReplacement(CloudVaultsScreen.route(cloud));
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final ok = MaterialLocalizations.of(context).okButtonLabel;
    final email = _email;
    final signedInAs = email == null ? null : loc.cloudLinkSignedInAs(email);
    switch (_page) {
      case _Page.working:
        return SetupScaffold(
          title: loc.cloudLinkWorking,
          children: const [
            SizedBox(height: 24),
            Center(child: CircularProgressIndicator()),
          ],
        );
      case _Page.signedIn:
        final openVault = _openVault;
        return SetupScaffold(
          title: loc.cloudLinkSignedIn,
          lead: signedInAs,
          children: [
            const SizedBox(height: 8),
            if (openVault != null) ...[
              SetupButton(label: loc.cloudLinkOpenVault, onPressed: openVault),
              const SizedBox(height: 8),
              SetupTextButton(label: loc.close, onPressed: _close),
            ] else ...[
              SetupButton(label: ok, onPressed: _close),
            ],
          ],
        );
      case _Page.deleted:
        return CloudDeletedAccount(
          account: _deleted!,
          onTakenBack: _takenBack,
          onStartAgain: _askAgain,
          onClose: _close,
        );
      case _Page.devices:
        return CloudDevicesQuestion(
          devices: _devices!,
          onDone: () => setState(() => _page = _Page.signedIn),
        );
      case _Page.used:
        return SetupScaffold(
          title: loc.cloudLinkUsed,
          lead: signedInAs,
          children: [
            const SizedBox(height: 8),
            SetupButton(label: ok, onPressed: _close),
          ],
        );
      case _Page.older:
        return SetupScaffold(
          title: loc.cloudLinkOlderTitle,
          lead: loc.cloudLinkOlder,
          children: [
            const SizedBox(height: 8),
            SetupButton(label: ok, onPressed: _close),
          ],
        );
      case _Page.ended:
        return SetupScaffold(
          title: loc.cloudLinkEndedTitle,
          lead: loc.cloudLinkEnded,
          children: [
            const SizedBox(height: 8),
            SetupButton(label: loc.cloudLinkNewEmail, onPressed: _askAgain),
            const SizedBox(height: 8),
            SetupTextButton(label: loc.close, onPressed: _close),
          ],
        );
      case _Page.failed:
        return SetupScaffold(
          title: loc.cloudLinkFailedTitle,
          lead: loc.cloudLinkFailed,
          children: [
            const SizedBox(height: 8),
            SetupButton(label: loc.placeTryAgain, onPressed: _tryAgain),
            const SizedBox(height: 8),
            SetupTextButton(label: loc.close, onPressed: _close),
          ],
        );
      case _Page.unknown:
        return _codePage(loc);
    }
  }

  Widget _codePage(AppLocalizations loc) {
    final theme = Theme.of(context);
    return SetupScaffold(
      title: loc.cloudLinkUnknownTitle(thisDevice),
      lead: loc.cloudLinkUnknown,
      children: [
        const SizedBox(height: 8),
        Text(
          _inGroups(widget.link.code),
          textAlign: TextAlign.center,
          textDirection: TextDirection.ltr,
          style: theme.textTheme.displaySmall?.copyWith(
            fontFamily: AuthPassTheme.monoFontFamily,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 24),
        Text(loc.cloudLinkUnknownWarning, style: theme.textTheme.bodyLarge),
        const SizedBox(height: 24),
        SetupButton(label: loc.close, onPressed: _close),
      ],
    );
  }

  /// As in the email: six digits, or ten.
  static String _inGroups(String code) => [
    code.substring(0, 3),
    code.substring(3, 6),
    if (code.length > 6) ...[code.substring(6)],
  ].join(CharConstants.space);
}
