import 'package:flutter/widgets.dart';

/// Main-window commands and credential resets. Never sends input contents.
class LockActivity extends ChangeNotifier {
  LockActivity({
    required this.lock,
    required this.userEdit,
    required this.allowCommand,
  });

  final VoidCallback lock;
  final VoidCallback userEdit;
  final bool Function() allowCommand;

  void resetCredentials() => notifyListeners();
}
