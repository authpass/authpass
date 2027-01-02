import 'dart:async';

import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/ui/screens/locked_screen.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// Hides [child] behind the master passwords of all open vaults as long as
/// there is a [token]. An edit which isn't saved yet stays as it is.
///
/// Each lock needs a new [token], so that nothing typed before counts.
class VaultLockCover extends StatelessWidget {
  const VaultLockCover({
    super.key,
    required this.token,
    required this.onResume,
    this.confirm,
    required this.child,
  });

  final int? token;

  /// Called with the [token] once every vault was unlocked.
  final ValueChanged<int> onResume;

  /// Has the last word before [onResume]. If it returns false, all vaults have
  /// to be unlocked again.
  final Future<bool> Function(int token)? confirm;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final token = this.token;
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeFocus(
          excluding: token != null,
          child: Offstage(offstage: token != null, child: child),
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
                      confirm: () async => await confirm?.call(token) ?? true,
                      resume: () => onResume(token),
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

/// Closes all vaults, which can be opened again with Quick Unlock, and shows
/// that they are locked instead of everything else.
Future<void> closeAndShowLocked(
  BuildContext context,
  GlobalKey<NavigatorState> navigatorKey, {
  int? idleMinutes,
}) async {
  // The chooser shares the original navigator. Discard its private
  // messages and actions without waiting for an exit animation.
  ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..removeCurrentSnackBar()
    ..clearMaterialBanners()
    ..removeCurrentMaterialBanner();
  await context.read<KdbxBloc>().closeAllFiles(clearQuickUnlock: false);
  if (!context.mounted) {
    return;
  }
  unawaited(
    navigatorKey.currentState!.pushAndRemoveUntil<void>(
      PageRouteBuilder<void>(
        settings: const RouteSettings(name: '/lock'), // NON-NLS
        transitionDuration: Duration.zero,
        pageBuilder: (context, animation, secondaryAnimation) =>
            LockedScreen(idleMinutes: idleMinutes),
      ),
      (_) => false,
    ),
  );
}

class _ResumeDrafts extends StatefulWidget {
  const _ResumeDrafts({required this.confirm, required this.resume});

  final Future<bool> Function() confirm;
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
    final ok = await widget.confirm();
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
