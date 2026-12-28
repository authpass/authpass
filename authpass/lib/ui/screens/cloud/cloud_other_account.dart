import 'dart:async';

import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/screens/cloud/cloud_auth.dart';
import 'package:authpass/ui/widgets/setup_scaffold.dart';
import 'package:authpass/utils/constants.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

final _logger = Logger('cloud_other_account');

/// What somebody chose on the [CloudOtherAccountScreen].
enum OtherAccountChoice {
  /// They are signed in to another account now, which can have the vault.
  signedIn,

  /// The copy on this device is enough.
  copy,
}

/// Says that the account at AuthPass Cloud doesn't have a vault, whose it is as
/// far as AuthPass knows, and leads to signing in there.
class CloudOtherAccountScreen extends StatefulWidget {
  const CloudOtherAccountScreen({
    super.key,
    required this.source,
    required this.hasCopy,
    this.isOpen = false,
    this.isSaving = false,
  });

  final FileSourceCloudStorage source;

  /// Whether there is a copy on this device.
  final bool hasCopy;

  /// Whether the copy is open already.
  final bool isOpen;

  /// Whether somebody just tried to save.
  final bool isSaving;

  /// Returns null if somebody goes back.
  static Route<OtherAccountChoice> route(
    FileSourceCloudStorage source, {
    required bool hasCopy,
  }) => _route(CloudOtherAccountScreen(source: source, hasCopy: hasCopy));

  /// For a vault which is open. Returns whether it makes sense to try again.
  static Future<bool> signIn(
    BuildContext context,
    FileSourceCloudStorage source, {
    bool isSaving = false,
  }) async =>
      await Navigator.of(context, rootNavigator: true).push(
        _route(
          CloudOtherAccountScreen(
            source: source,
            hasCopy: true,
            isOpen: true,
            isSaving: isSaving,
          ),
        ),
      ) ==
      OtherAccountChoice.signedIn;

  static Route<OtherAccountChoice> _route(CloudOtherAccountScreen screen) =>
      MaterialPageRoute<OtherAccountChoice>(
        settings: const RouteSettings(name: '/cloudOtherAccount'),
        builder: (context) => screen,
      );

  @override
  State<CloudOtherAccountScreen> createState() =>
      _CloudOtherAccountScreenState();
}

class _CloudOtherAccountScreenState extends State<CloudOtherAccountScreen> {
  FileAccount? _account;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    var account = const FileAccount();
    try {
      final source = widget.source;
      account = await source.provider.loadFileAccount(source.fileInfo);
    } catch (error) {
      // The page also works without.
      _logger.warning('Unable to load the account. ${error.runtimeType}');
    }
    if (mounted) {
      setState(() => _account = account);
    }
  }

  void _close(OtherAccountChoice choice) => Navigator.of(context).pop(choice);

  Future<void> _signIn(String? owner) async {
    final isSignedIn = await Navigator.of(
      context,
    ).push(AuthPassCloudAuthScreen.route(replaces: true, email: owner));
    if (mounted && (isSignedIn ?? false)) {
      _close(OtherAccountChoice.signedIn);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final account = _account;
    if (account == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    final FileAccount(:owner, :current, :isGone) = account;
    final storage = widget.source.provider.displayName;
    final copyLabel = widget.isOpen
        ? loc.cloudOtherAccountKeepCopy
        : loc.cloudOtherAccountOpenCopy;
    void useCopy() => _close(OtherAccountChoice.copy);
    final (title, lead) = switch (owner) {
      _ when isGone => (
        loc.cloudOtherAccountGoneTitle(storage),
        loc.cloudOtherAccountGone,
      ),
      final owner? => (
        loc.cloudOtherAccountTitle,
        loc.cloudOtherAccountOwner(owner),
      ),
      null => (
        loc.cloudOtherAccountUnknownTitle,
        loc.cloudOtherAccountUnknown,
      ),
    };
    return SetupScaffold(
      title: title,
      lead: [
        lead,
        if (current != null) ...[loc.cloudOtherAccountSignedInAs(current)],
        if (widget.isSaving) ...[loc.cloudOtherAccountNotSaved],
      ].join(CharConstants.space),
      children: [
        const SizedBox(height: 8),
        if (!isGone) ...[
          SetupButton(
            label: owner == null
                ? loc.cloudOtherAccountSignIn
                : loc.cloudOtherAccountSignInAs(owner),
            onPressed: () => _signIn(owner),
          ),
          if (widget.hasCopy) ...[
            const SizedBox(height: 8),
            SetupTextButton(label: copyLabel, onPressed: useCopy),
          ],
        ] else if (widget.hasCopy) ...[
          // The only way to go on.
          SetupButton(label: copyLabel, onPressed: useCopy),
        ],
      ],
    );
  }
}
