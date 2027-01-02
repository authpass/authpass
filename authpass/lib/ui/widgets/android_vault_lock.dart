import 'dart:async';

import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/ui/widgets/vault_lock_cover.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// Covers the entire navigator, including pending dialogs and deep links.
class AndroidVaultLock extends StatefulWidget {
  const AndroidVaultLock({
    super.key,
    required this.navigatorKey,
    required this.child,
  });

  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;

  @override
  State<AndroidVaultLock> createState() => AndroidVaultLockState();
}

class AndroidVaultLockState extends State<AndroidVaultLock> {
  final _credentials = AndroidCredentialLock();
  int? _token;

  /// The vaults can stay open behind the lock.
  late final VoidCallback _releaseChanges;

  @override
  void initState() {
    super.initState();
    _releaseChanges = context.read<KdbxBloc>().holdChangesWhile(
      () => _token != null,
    );
  }

  @override
  void dispose() {
    _releaseChanges();
    _credentials.dispose();
    super.dispose();
  }

  Future<void> lock(int token, {bool forFilePicker = false}) async {
    final bloc = context.read<KdbxBloc>();
    final hasVault = bloc.openedFilesKdbx.isNotEmpty;
    _credentials.reset(forFilePicker: forFilePicker, hasVault: hasVault);
    if (!hasVault) {
      // Keep the first prompt, but discard input and in-flight reads.
      bloc.cancelPendingUnlocks();
      await WidgetsBinding.instance.endOfFrame;
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    if (_token != null || bloc.preserveOnLock || forFilePicker) {
      bloc.cancelPendingUnlocks();
      // Preserve the editor or suspended picker behind reauthentication
      // for every open vault, even when all of them are clean.
      setState(() => _token = token);
    } else {
      await closeAndShowLocked(context, widget.navigatorKey);
      if (!mounted) {
        return;
      }
    }
    await WidgetsBinding.instance.endOfFrame;
  }

  @override
  Widget build(BuildContext context) => VaultLockCover(
    token: _token,
    confirm: AndroidPopupSession.resumeDrafts,
    onResume: (token) {
      if (mounted && _token == token) {
        setState(() => _token = null);
        _credentials.resume();
      }
    },
    child: ListenableProvider.value(value: _credentials, child: widget.child),
  );
}
