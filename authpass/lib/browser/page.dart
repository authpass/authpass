import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import 'databases.dart';
import 'open_files.dart';
import 'pairing.dart';
import 'setup.dart';

/// Everything about AutoFill: the databases first, then each place that fills.
class AutofillPage extends StatelessWidget {
  const AutofillPage(
    this.files, {
    required this.demo,
    required this.openDatabase,
    this.visible,
    super.key,
  });

  final OpenFiles files;
  final Demo demo;

  /// Leads to the databases in AuthPass.
  final VoidCallback openDatabase;

  /// Whether this page is on screen. It stays built while hidden.
  final ValueListenable<bool>? visible;

  /// Whether Chrome waits for an answer, or something went wrong there.
  bool get _chromeFirst =>
      demo.requestedUnlock ||
      demo.storageError ||
      demo.saveFailed ||
      demo.savedOnly ||
      demo.expired;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: demo,
    builder: (context, _) {
      final chrome = Setup(demo, openDatabase: openDatabase, visible: visible);
      // Comparing the codes needs all the attention.
      final pairing = demo.profile?.scope.isEmpty ?? false;
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 592),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 24,
              children: [
                if (_chromeFirst) ...[
                  chrome,
                ],
                if (!pairing) ...[
                  DatabaseList(
                    files,
                    demo: demo,
                    key: const ValueKey('databases'), // NON-NLS
                  ),
                ],
                if (!_chromeFirst) ...[
                  chrome,
                ],
              ],
            ),
          ),
        ),
      );
    },
  );
}
