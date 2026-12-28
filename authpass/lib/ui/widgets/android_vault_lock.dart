import 'dart:async';

import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/ui/screens/locked_screen.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:kdbx/kdbx.dart';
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
    final token = _token;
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
              // MainActivity blocks Back on this screen. Android must not hear
              // that there is nothing to pop here, because it would still
              // believe that after resuming, and close the app on Back.
              child: NotificationListener<NavigationNotification>(
                onNotification: (_) => true,
                child: Navigator(
                  key: ValueKey(token),
                  onGenerateRoute: (_) => MaterialPageRoute<void>(
                    builder: (_) => _ResumeDrafts(
                      token: token,
                      resume: () {
                        if (mounted && _token == token) {
                          setState(() => _token = null);
                          _credentials.resume();
                        }
                      },
                    ),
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
  const _ResumeDrafts({required this.token, required this.resume});

  final int token;
  final VoidCallback resume;

  @override
  State<_ResumeDrafts> createState() => _ResumeDraftsState();
}

class _ResumeDraftsState extends State<_ResumeDrafts> {
  final _verified = Set<KdbxFile>.identity();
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
    if (ok && bloc.openedFilesKdbx.every(_verified.contains)) {
      widget.resume();
    } else {
      setState(_verified.clear);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bloc = context.watch<KdbxBloc>();
    final next = bloc.openedFiles.values
        .where((entry) => !_verified.contains(entry.kdbxFile))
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
        setState(() => _verified.add(file));
        if (bloc.openedFilesKdbx.every(_verified.contains)) {
          unawaited(_resume(bloc));
        }
        return true;
      },
    );
  }
}
