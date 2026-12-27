import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Stands in for the real lock screen.
class LockScreen extends StatelessWidget {
  const LockScreen({super.key});

  @override
  Widget build(BuildContext context) => const Scaffold();
}

/// Replaces everything with the [LockScreen], like `AndroidVaultLock`.
void showLockScreen(WidgetTester tester) => unawaited(
  tester
      .state<NavigatorState>(find.byType(Navigator).first)
      .pushAndRemoveUntil<void>(
        PageRouteBuilder<void>(
          settings: const RouteSettings(name: '/lock'),
          pageBuilder: (_, _, _) => const LockScreen(),
        ),
        (_) => false,
      ),
);
