import 'dart:async';

import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/bloc/auto_lock.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/ui/screens/locked_screen.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
// Match the Material library used by AuthPassApp and its navigator.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:kdbx/kdbx.dart';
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
  final _session = VaultLockSession<KdbxFile>();

  @override
  void dispose() {
    _credentials.dispose();
    super.dispose();
  }

  Future<void> lock(int token, {bool forFilePicker = false}) async {
    final bloc = context.read<KdbxBloc>();
    final hasVault = bloc.openedFilesKdbx.isNotEmpty;
    _credentials.reset(forFilePicker: forFilePicker, hasVault: hasVault);
    if (hasVault) {
      FocusManager.instance.primaryFocus?.unfocus();
    }
    final action = _session.lock(
      token,
      hasVault: hasVault,
      preserve: hasVault && bloc.preserveOnLock,
      forFilePicker: forFilePicker,
    );
    if (action == VaultLockAction.resetPrompt) {
      // Keep the first prompt, but discard input and in-flight reads.
      bloc.cancelPendingUnlocks();
      await WidgetsBinding.instance.endOfFrame;
      return;
    }
    if (action == VaultLockAction.reauthenticate) {
      bloc.cancelPendingUnlocks();
      setState(() {});
    } else {
      // The chooser shares the original navigator. Discard its private
      // messages and actions without waiting for an exit animation.
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..removeCurrentSnackBar()
        ..clearMaterialBanners()
        ..removeCurrentMaterialBanner();
      await bloc.closeAllFiles(clearQuickUnlock: false);
      if (!mounted) {
        return;
      }
      unawaited(
        widget.navigatorKey.currentState!.pushAndRemoveUntil<void>(
          PageRouteBuilder<void>(
            settings: const RouteSettings(name: '/lock'), // NON-NLS
            transitionDuration: Duration.zero,
            pageBuilder: (context, animation, secondaryAnimation) =>
                LockedScreen(),
          ),
          (_) => false,
        ),
      );
    }
    await WidgetsBinding.instance.endOfFrame;
  }

  @override
  Widget build(BuildContext context) {
    final token = _session.token;
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeFocus(
          excluding: token != null,
          child: Offstage(
            offstage: token != null,
            child: ListenableProvider.value(
              value: _credentials,
              child: widget.child,
            ),
          ),
        ),
        if (token != null) ...[
          // A sibling navigator must not take the app's HeroController.
          // Disposing it on resume would break the next dialog or route.
          // Keep the editor's messages (including late save results and
          // Undo actions) on its own offstage scaffolds.
          ScaffoldMessenger(
            child: HeroControllerScope.none(
              child: Navigator(
                key: ValueKey(token),
                onGenerateRoute: (_) => MaterialPageRoute<void>(
                  builder: (_) => _ResumeDrafts(
                    token: token,
                    session: _session,
                    resume: () {
                      if (mounted) {
                        setState(() {});
                        _credentials.resume();
                      }
                    },
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _ResumeDrafts extends StatefulWidget {
  const _ResumeDrafts({
    required this.token,
    required this.session,
    required this.resume,
  });

  final int token;
  final VaultLockSession<KdbxFile> session;
  final VoidCallback resume;

  @override
  State<_ResumeDrafts> createState() => _ResumeDraftsState();
}

class _ResumeDraftsState extends State<_ResumeDrafts> {
  bool _busy = false;

  Future<void> _resume(KdbxBloc bloc) async {
    if (_busy) {
      return;
    }
    _busy = true;
    final ok = await AndroidPopupSession.resumeDrafts(widget.token);
    if (!mounted) {
      return;
    }
    _busy = false;
    if (ok && widget.session.resume(widget.token, bloc.openedFilesKdbx)) {
      widget.resume();
    } else {
      setState(() => widget.session.restart(widget.token));
    }
  }

  @override
  Widget build(BuildContext context) {
    final bloc = context.watch<KdbxBloc>();
    final next = bloc.openedFiles.values
        .where((entry) => !widget.session.isVerified(entry.kdbxFile))
        .firstOrNull;
    if (next == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final file = next.kdbxFile;
    return CredentialsScreen(
      key: ObjectKey(file),
      kdbxFilePath: next.fileSource,
      verifyDraft: (password, keyFile) {
        if (!bloc.verifyForResume(file, password, keyFile)) {
          return false;
        }
        setState(() => widget.session.verify(widget.token, file));
        if (bloc.openedFilesKdbx.every(widget.session.isVerified)) {
          unawaited(_resume(bloc));
        }
        return true;
      },
    );
  }
}
