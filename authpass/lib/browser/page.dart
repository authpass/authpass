import 'dart:async';

import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import 'databases.dart';
import 'look.dart';
import 'mac.dart';
import 'open_files.dart';
import 'pairing.dart';
import 'settings.dart';
import 'setup.dart';

/// Everything about AutoFill: the databases first, then each place that fills.
/// Safari and Chrome only share the list. Neither gives the other any access.
class AutofillPage extends StatefulWidget {
  const AutofillPage(
    this.files, {
    required this.demo,
    required this.visible,
    required this.openDatabase,
    this.chromeFailed = false,
    this.locksByItself = false,
    super.key,
  });

  final OpenFiles files;

  /// Null where Chrome can't be connected.
  final Demo? demo;

  /// Whether this build could connect Chrome, but it didn't work here.
  final bool chromeFailed;

  /// Whether AuthPass locks after some time without input, where it can.
  final bool locksByItself;

  /// Leads to the databases in AuthPass.
  final VoidCallback openDatabase;

  /// Whether this page is on screen. It stays built while hidden.
  final ValueListenable<bool> visible;

  @override
  State<AutofillPage> createState() => _AutofillPageState();
}

class _AutofillPageState extends State<AutofillPage> {
  late final _mac = MacAutofillStatus(widget.files.bloc);
  late final AppLifecycleListener _lifecycle;
  final _scroll = ScrollController();

  /// What was on top of the page the last time.
  ({bool requested, bool chrome, bool pairing}) _top = (
    requested: false,
    chrome: false,
    pairing: false,
  );

  @override
  void initState() {
    super.initState();
    // System Settings is another app.
    _lifecycle = AppLifecycleListener(onResume: _refresh);
    widget.visible.addListener(_refresh);
    _refresh();
  }

  @override
  void dispose() {
    widget.visible.removeListener(_refresh);
    _lifecycle.dispose();
    _scroll.dispose();
    _mac.dispose();
    super.dispose();
  }

  void _refresh() {
    if (widget.visible.value) {
      unawaited(_mac.refresh());
      widget.files.locate();
    } else {
      widget.demo?.pairingPageClosed();
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<void>(
    stream: widget.files.bloc.openedFilesChanged,
    builder: (context, _) => ListenableBuilder(
      listenable: Listenable.merge([widget.demo, _mac]),
      builder: (context, _) => _page(context),
    ),
  );

  Widget _page(BuildContext context) {
    final demo = widget.demo;
    final chrome = [
      if (demo != null) ...[
        Setup(
          demo,
          openDatabase: widget.openDatabase,
          visible: widget.visible,
          locksByItself: widget.locksByItself,
        ),
      ],
    ];
    // Chrome waits for an answer, something went wrong there, or somebody came
    // from there to pair it.
    final chromeFirst =
        demo != null &&
        (demo.requestedUnlock ||
            demo.pairingAsked ||
            demo.storageError ||
            demo.saveFailed ||
            demo.linked != null ||
            demo.savedOnly ||
            demo.savedForForm ||
            demo.passkeyNotice != null ||
            demo.expired);
    // Comparing the codes needs all the attention.
    final pairing = demo?.profile?.scope.isEmpty ?? false;
    final before = _top;
    _top = (
      requested: demo?.requestedUnlock ?? false,
      chrome: chromeFirst,
      pairing: pairing,
    );
    if (_top.requested && !before.requested ||
        chromeFirst && !before.chrome ||
        pairing && !before.pairing) {
      // The page stays built, and may still be where somebody left it.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          _scroll.jumpTo(0);
        }
      });
    }
    return SingleChildScrollView(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 592),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 32,
            children: [
              if (chromeFirst) ...chrome,
              if (!pairing) ...[
                DatabaseList(
                  widget.files,
                  demo: demo,
                  safari: _mac.enabled,
                  key: const ValueKey('databases'), // NON-NLS
                ),
                if (_mac.enabled != null) ...[
                  MacSettings(_mac, key: const ValueKey('mac')), // NON-NLS
                ],
              ],
              if (!chromeFirst) ...chrome,
              if (widget.chromeFailed) ...[
                Notice(chromeUnavailable(AppLocalizations.of(context))),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
