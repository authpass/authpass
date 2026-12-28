import 'dart:async';

import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// Follows unlocking a vault for a request by Android. Normally Android closes
/// it at once. It stays only if the open vaults cannot answer the request, for
/// example without a matching passkey.
class RequestUnlockScreen extends StatefulWidget {
  const RequestUnlockScreen({super.key, required this.request});

  static MaterialPageRoute<void> route(UnlockRequest request) =>
      MaterialPageRoute(
        settings: const RouteSettings(name: '/requestUnlock'),
        builder: (context) => RequestUnlockScreen(request: request),
      );

  final UnlockRequest request;

  @override
  State<RequestUnlockScreen> createState() => _RequestUnlockScreenState();
}

class _RequestUnlockScreenState extends State<RequestUnlockScreen> {
  String? _missing;
  bool _asking = false;
  bool _changed = false;
  StreamSubscription<OpenedKdbxFiles>? _files;

  @override
  void initState() {
    super.initState();
    switch (widget.request) {
      case UnlockRequest.passkey:
        // A cloud vault opens from the cache first. The download can add
        // passkeys.
        _files = context.read<KdbxBloc>().openedFilesChanged.skip(1).listen((
          _,
        ) {
          _answer();
        });
      case UnlockRequest.login:
        // Saving a login loads the current version itself. Another vault comes
        // with a new screen.
        break;
    }
    _answer();
  }

  @override
  void dispose() {
    _files?.cancel();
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
      final missing = await AndroidPopupSession.unlocked();
      if (mounted) {
        setState(() {
          _missing = missing;
        });
      }
    }
    _asking = false;
  }

  String _title(AppLocalizations loc) => switch (widget.request) {
    UnlockRequest.passkey => loc.passkeys,
    UnlockRequest.login => loc.saveLoginTitle,
  };

  String _explain(AppLocalizations loc, String missing) =>
      switch (widget.request) {
        UnlockRequest.passkey when missing.isEmpty => loc.passkeyNoDatabase,
        UnlockRequest.passkey => loc.passkeyNotFound(missing),
        UnlockRequest.login => loc.saveLoginNoVault,
      };

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final missing = _missing;
    return Scaffold(
      appBar: AppBar(title: Text(_title(loc))),
      body: Center(
        child: missing == null
            ? const CircularProgressIndicator()
            : Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _explain(loc, missing),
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
