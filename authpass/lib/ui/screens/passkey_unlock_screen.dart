import 'dart:async';

import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

/// Follows unlocking a vault for an Android passkey request. Normally Android
/// closes it at once. It stays only if the vault has no matching passkey, or
/// cannot take a new one.
class PasskeyUnlockScreen extends StatefulWidget {
  const PasskeyUnlockScreen({super.key});

  static MaterialPageRoute<void> route() => MaterialPageRoute(
    settings: const RouteSettings(name: '/passkeyUnlock'),
    builder: (context) => const PasskeyUnlockScreen(),
  );

  @override
  State<PasskeyUnlockScreen> createState() => _PasskeyUnlockScreenState();
}

class _PasskeyUnlockScreenState extends State<PasskeyUnlockScreen> {
  String? _missing;
  bool _asking = false;
  bool _changed = false;
  late final StreamSubscription<OpenedKdbxFiles> _files;

  @override
  void initState() {
    super.initState();
    // A cloud vault opens from the cache first. The download can add passkeys.
    _files = context.read<KdbxBloc>().openedFilesChanged.skip(1).listen((_) {
      _answer();
    });
    _answer();
  }

  @override
  void dispose() {
    _files.cancel();
    super.dispose();
  }

  Future<void> _answer() async {
    _changed = true;
    if (_asking) {
      return;
    }
    _asking = true;
    while (_changed && mounted) {
      _changed = false;
      final missing = await AndroidPopupSession.passkeyUnlocked();
      if (mounted) {
        setState(() {
          _missing = missing;
        });
      }
    }
    _asking = false;
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final missing = _missing;
    return Scaffold(
      appBar: AppBar(title: Text(loc.passkeys)),
      body: Center(
        child: missing == null
            ? const CircularProgressIndicator()
            : Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      missing.isEmpty
                          ? loc.passkeyNoDatabase
                          : loc.passkeyNotFound(missing),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: () {
                        Navigator.of(context).push(SelectFileScreen.route());
                      },
                      child: Text(loc.openFile),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}
