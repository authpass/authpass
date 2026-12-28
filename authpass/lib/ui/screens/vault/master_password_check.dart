import 'dart:async';

import 'package:authpass/bloc/kdbx/master_password_rating.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/screens/create_file.dart';
import 'package:authpass/ui/screens/vault/vault_summary.dart';
import 'package:authpass/ui/widgets/password_input_field.dart';
import 'package:authpass/utils/password_strength.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// Lets somebody type the master password of [file] to see how good it is.
Future<void> checkMasterPassword(BuildContext context, KdbxFile file) =>
    showDialog<void>(
      context: context,
      routeSettings: const RouteSettings(name: '/dialog/checkMasterPassword'),
      builder: (_) => _MasterPasswordCheck(file: file),
    );

class _MasterPasswordCheck extends StatefulWidget {
  const _MasterPasswordCheck({required this.file});

  final KdbxFile file;

  @override
  State<_MasterPasswordCheck> createState() => _MasterPasswordCheckState();
}

class _MasterPasswordCheckState extends State<_MasterPasswordCheck> {
  final _password = TextEditingController();
  final _focusNode = FocusNode();
  bool _isWrong = false;
  bool _isRunning = false;

  /// Once somebody typed the right password.
  PasswordRating? _rating;

  @override
  void dispose() {
    _password.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _check() async {
    if (_isRunning || _password.text.isEmpty) {
      return;
    }
    final matches = MasterPasswordRating.matches(widget.file, _password.text);
    setState(() {
      _isWrong = !matches;
      _isRunning = matches;
    });
    if (!matches) {
      _focusNode.requestFocus();
      return;
    }
    final kdbxBloc = context.read<KdbxBloc>();
    // Syncing can have replaced the file since. That must not end the check.
    if (kdbxBloc.fileSourceForKdbxFile(widget.file) case final source?) {
      unawaited(kdbxBloc.masterPasswordTyped(source));
    }
    await MasterPasswordRating.rate(widget.file, _password.text);
    if (!mounted) {
      return;
    }
    _password.clear();
    setState(() {
      _isRunning = false;
      _rating = MasterPasswordRating.of(widget.file);
    });
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final matLoc = MaterialLocalizations.of(context);
    final rating = _rating;
    final navigator = Navigator.of(context);
    return AlertDialog(
      scrollable: true,
      title: Text(loc.vaultCheckPassword),
      content: SizedBox(
        width: 400,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (rating == null) ...[
              Text(loc.vaultCheckPrivate),
              const SizedBox(height: 16),
              PasswordInputField(
                labelText: loc.inputMasterPasswordText,
                controller: _password,
                focusNode: _focusNode,
                onChanged: (_) {
                  if (_isWrong) {
                    setState(() => _isWrong = false);
                  }
                },
                onFieldSubmitted: (_) => _check(),
              ),
              if (_isWrong) ...[
                const SizedBox(height: 8),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    widget.file.credentials is KeyFileComposite
                        ? loc.vaultCheckWrong
                        : loc.vaultCheckWrongOrKeyFile,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              ],
            ] else ...[
              PasswordStrengthDisplay(strength: rating),
              const SizedBox(height: 4),
              Text(passwordReasons(loc, rating)),
            ],
          ],
        ),
      ),
      actions: [
        if (rating == null) ...[
          TextButton(
            onPressed: navigator.pop,
            child: Text(matLoc.cancelButtonLabel),
          ),
          TextButton(
            onPressed: _isRunning ? null : _check,
            child: Text(loc.vaultCheckAction),
          ),
        ] else ...[
          TextButton(
            onPressed: navigator.pop,
            child: Text(matLoc.closeButtonLabel),
          ),
        ],
      ],
    );
  }
}
