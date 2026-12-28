import 'dart:async';

import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/cloud_account_code.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/widgets/setup_scaffold.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

final _logger = Logger('cloud_deleted_account');

enum _State {
  asking,

  /// Nothing is left of the account.
  erased,

  /// Somebody decided elsewhere meanwhile.
  gone,
}

/// Asks what to do with a deleted account after somebody signed in to it. Or
/// else signing in would silently bring everything back. Fills the whole page.
class CloudDeletedAccount extends StatefulWidget {
  const CloudDeletedAccount({
    super.key,
    required this.account,
    this.onTakenBack,
    required this.onStartAgain,
    required this.onClose,
  });

  final DeletedCloudAccount account;

  /// Somebody is signed in to it now.
  final VoidCallback? onTakenBack;

  /// Leads to signing in from the beginning.
  final VoidCallback onStartAgain;
  final VoidCallback onClose;

  @override
  State<CloudDeletedAccount> createState() => _CloudDeletedAccountState();
}

class _CloudDeletedAccountState extends State<CloudDeletedAccount> {
  static const _timeout = Duration(seconds: 30);

  var _state = _State.asking;
  bool _isBusy = false;
  bool _hasFailed = false;

  Future<void> _run(Future<void> Function(AuthPassCloudBloc bloc) task) async {
    if (_isBusy) {
      return;
    }
    setState(() {
      _isBusy = true;
      _hasFailed = false;
    });
    try {
      await task(context.read<AuthPassCloudBloc>()).timeout(_timeout);
    } on CloudAccountGoneException {
      _state = _State.gone;
    } catch (error) {
      // Without details, which can have the answer of the server.
      _logger.warning('Unable to decide. ${error.runtimeType}');
      _hasFailed = true;
    }
    if (mounted) {
      setState(() => _isBusy = false);
    }
  }

  Future<void> _takeBack() => _run((bloc) async {
    await bloc.takeBack(widget.account);
    if (mounted) {
      widget.onTakenBack?.call();
    }
  });

  Future<void> _erase() async {
    final loc = AppLocalizations.of(context);
    final isSure = await DialogUtils.showConfirmDialog(
      context: context,
      params: ConfirmDialogParams(
        title: loc.cloudBackEraseTitle,
        content: loc.cloudBackEraseText,
        positiveButtonText: loc.cloudBackErase,
        isDestructive: true,
      ),
    );
    if (isSure && mounted) {
      await _run((bloc) async {
        await bloc.eraseDeleted(widget.account);
        _state = _State.erased;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final account = widget.account;
    return switch (_state) {
      _State.asking => SetupScaffold(
        title: loc.cloudBackTitle,
        lead: loc.cloudBackText(
          MaterialLocalizations.of(
            context,
          ).formatMediumDate(account.erasedAt.toLocal()),
        ),
        children: [
          if (account.vaults > 0) ...[
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(AppIcons.file),
              title: Text(loc.cloudBackVaults(account.vaults)),
            ),
          ],
          if (account.mailAddresses > 0) ...[
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(AppIcons.email),
              title: Text(loc.cloudAccountAddresses(account.mailAddresses)),
            ),
          ],
          const SizedBox(height: 16),
          if (_hasFailed) ...[
            Semantics(
              liveRegion: true,
              child: Text(
                loc.cloudAddressFailed,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
            const SizedBox(height: 12),
          ],
          SetupButton(
            label: loc.cloudBackTake,
            busy: _isBusy,
            onPressed: _takeBack,
          ),
          const SizedBox(height: 8),
          SetupTextButton(
            label: loc.cloudBackLeave,
            onPressed: _isBusy ? null : widget.onClose,
          ),
          SetupTextButton(
            label: loc.cloudBackErase,
            onPressed: _isBusy ? null : _erase,
          ),
        ],
      ),
      _State.erased => _ended(
        loc,
        loc.cloudBackErased,
        loc.cloudBackErasedText,
      ),
      _State.gone => _ended(loc, loc.cloudBackGoneTitle, loc.cloudBackGone),
    };
  }

  Widget _ended(AppLocalizations loc, String title, String lead) =>
      SetupScaffold(
        key: ValueKey(_state),
        title: title,
        lead: lead,
        children: [
          const SizedBox(height: 8),
          SetupButton(
            label: loc.cloudBackStart,
            onPressed: widget.onStartAgain,
          ),
          const SizedBox(height: 8),
          SetupTextButton(label: loc.close, onPressed: widget.onClose),
        ],
      );
}
