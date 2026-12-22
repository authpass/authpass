import 'dart:async';

import 'package:authpass/autofill/android_popup.dart';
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
  int? _token;

  Future<void> lock(int token) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final bloc = context.read<KdbxBloc>();
    if (_token != null || bloc.preserveOnLock) {
      bloc.cancelPendingUnlocks();
      // A save may finish during authentication. Keep the existing editor
      // and reset any partial authentication on a second screen lock.
      setState(() => _token = token);
    } else {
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
          child: Offstage(offstage: token != null, child: widget.child),
        ),
        if (token != null) ...[
          // A sibling navigator must not take the app's HeroController.
          // Disposing it on resume would break the next dialog or route.
          HeroControllerScope.none(
            child: Navigator(
              key: ValueKey(token),
              onGenerateRoute: (_) => MaterialPageRoute<void>(
                builder: (_) => _ResumeDrafts(
                  token: token,
                  resume: () {
                    if (mounted && _token == token) {
                      setState(() => _token = null);
                    }
                  },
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
