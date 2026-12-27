import 'dart:async';

import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// Says which logins from other apps were lost before AuthPass could save them.
/// The website may have accepted a password that is stored nowhere else.
///
/// Android drops messages of an app in the background, so a loss counts as
/// reported only after a window has shown it.
class LostLoginsWatcher extends StatefulWidget {
  const LostLoginsWatcher({super.key, required this.child});

  final Widget child;

  @override
  State<LostLoginsWatcher> createState() => _LostLoginsWatcherState();
}

class _LostLoginsWatcherState extends State<LostLoginsWatcher> {
  late final AppLifecycleListener _lifecycle;
  bool _asking = false;

  bool get _canShow => mounted && (ModalRoute.of(context)?.isCurrent ?? true);

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _schedule);
  }

  /// Also called once nothing covers this route anymore.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    ModalRoute.of(context);
    _schedule();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _schedule() {
    WidgetsBinding.instance
      ..addPostFrameCallback((_) => unawaited(_show()))
      ..scheduleFrame();
  }

  Future<void> _show() async {
    if (_asking || !AndroidPopupSession.isLauncher) {
      return;
    }
    _asking = true;
    try {
      final logins = await AndroidPopupSession.lostLogins();
      if (logins.isEmpty || !mounted || !_canShow) {
        return;
      }
      final loc = AppLocalizations.of(context);
      final format = MaterialLocalizations.of(context);
      String time(DateTime value) => [
        format.formatShortDate(value),
        format.formatTimeOfDay(TimeOfDay.fromDateTime(value)),
      ].join(nonNls(', '));
      final closed = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        routeSettings: const RouteSettings(name: '/lostLogins'), // NON-NLS
        builder: (context) => AlertDialog(
          title: Text(
            logins.any((login) => !login.saved)
                ? loc.saveLoginFailed
                : loc.saveLoginTitle,
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final login in logins) ...[
                  Text(
                    login.saved
                        ? loc.saveLoginLate(time(login.time))
                        : loc.saveLoginLost(time(login.time)),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(loc.close),
            ),
          ],
        ),
      );
      // Locking the app also closes the dialog. Show it again then.
      if (closed == true) {
        await AndroidPopupSession.forgetLostLogins([
          for (final login in logins) ...[login.id],
        ]);
      }
    } finally {
      _asking = false;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
