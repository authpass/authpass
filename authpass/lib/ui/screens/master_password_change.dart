import 'dart:async';

import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/master_password_rating.dart';
import 'package:authpass/bloc/kdbx/practise.dart';
import 'package:authpass/bloc/kdbx/setup_progress.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/screens/create_file.dart';
import 'package:authpass/ui/widgets/password_input_field.dart';
import 'package:authpass/ui/widgets/pick_file.dart';
import 'package:authpass/ui/widgets/primary_button.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:authpass/utils/password_strength.dart';
import 'package:clock/clock.dart';
import 'package:flutter_async_utils/flutter_async_utils.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:recase/recase.dart';

class MasterPasswordChangeScreen extends StatelessWidget {
  const MasterPasswordChangeScreen({
    super.key,
    required this.fileSource,
  });

  static Route<void> route({
    required FileSource fileSource,
  }) => MaterialPageRoute(
    builder: (context) => MasterPasswordChangeScreen(fileSource: fileSource),
    settings: const RouteSettings(name: 'masterPasswordChange'),
  );

  final FileSource fileSource;

  @override
  Widget build(BuildContext context) {
    final kdbxBloc = Provider.of<KdbxBloc>(context);
    final loc = AppLocalizations.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(loc.changeMasterPasswordScreenTitle),
      ),
      body: MasterPasswordChangeForm(
        fileSource: fileSource,
        file: kdbxBloc.fileForFileSource(fileSource)!.kdbxFile,
      ),
    );
  }
}

class MasterPasswordChangeForm extends StatefulWidget {
  const MasterPasswordChangeForm({
    super.key,
    required this.fileSource,
    required this.file,
    this.pickFile = pickFileOnce,
  });

  final FileSource fileSource;
  final KdbxFile file;

  /// Asks for the key file, if the open [file] cannot tell which one it has.
  final PickFile pickFile;

  @override
  _MasterPasswordChangeFormState createState() =>
      _MasterPasswordChangeFormState();
}

class _MasterPasswordChangeFormState extends State<MasterPasswordChangeForm>
    with FutureTaskStateMixin {
  final _databaseName = TextEditingController();
  final TextEditingController _password = TextEditingController();

  final FocusNode _passwordFocus = FocusNode();

  final GlobalKey<FormState> _formKey = GlobalKey();
  PasswordRating? _strength;

  @override
  void initState() {
    super.initState();
    _databaseName.text = widget.file.body.rootGroup.name.get()!;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final loc = AppLocalizations.of(context);
    return Form(
      key: _formKey,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 4),
        child: Theme(
          data: theme.copyWith(
            inputDecorationTheme: theme.inputDecorationTheme.copyWith(
              filled: true,
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              TextFormField(
                controller: _databaseName,
                decoration: InputDecoration(
                  labelText: loc.nameNewPasswordDatabase,
                  suffixText: '.kdbx', // NON-NLS
                  filled: true,
                ),
                readOnly: true,
                textInputAction: TextInputAction.next,
                onFieldSubmitted: (val) => _passwordFocus.requestFocus(),
                validator: (val) {
                  if (val!.isEmpty) {
                    return loc.validatorNameMissing;
                  }
                  return null;
                },
              ),
              const SizedBox(height: 16),
              PasswordInputField(
                labelText: loc.inputMasterPasswordText,
                controller: _password,
                focusNode: _passwordFocus,
                autofocus: true,
                onFieldSubmitted: (val) => _submitCallback()!(),
                autovalidateMode: AutovalidateMode.onUserInteraction,
                onChanged: (value) {
                  final userInput = _databaseName.text.pathCase.split(
                    CharConstants.slash,
                  );
                  setState(() {
                    _strength = PasswordRating.of(value, known: userInput);
                  });
                },
                validator: (val) {
                  if (val == null || val.isEmpty) {
                    return loc.masterPasswordMissingCreate;
                  }
                  return null;
                },
              ),
              const SizedBox(height: 8),
              PasswordStrengthDisplay(strength: _strength, reasons: true),
              const SizedBox(height: 8),
              Text(
                loc.masterPasswordDescription,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              Container(
                padding: const EdgeInsets.only(top: 8),
                alignment: Alignment.centerRight,
                child: task != null
                    ? const CircularProgressIndicator()
                    : PrimaryButton(
                        large: false,
                        onPressed: _submitCallback(),
                        child: Text(loc.changeMasterPasswordFormSubmit),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  VoidCallback? _submitCallback() => asyncTaskCallback((progress) async {
    if (_formKey.currentState!.validate()) {
      final loc = AppLocalizations.of(context);
      final kdbxBloc = Provider.of<KdbxBloc>(context, listen: false);
      final password = PasswordCredentials(
        ProtectedValue.fromString(_password.text),
      );
      final keyFile = await _currentKeyFile();
      if (keyFile == null || !mounted) {
        return;
      }
      var saved = false;
      while (!saved) {
        try {
          await kdbxBloc.saveFile(
            widget.file,
            updateCredentials: KeyFileComposite(
              password: password,
              keyFile: keyFile.credentials,
            ),
          );
          saved = true;
        } on StorageException catch (e) {
          if (!mounted ||
              (e is! AuthenticationException &&
                  e is! StorageUnreachableException)) {
            rethrow;
          }
          if (!await DialogUtils.showSaveError(
            context,
            e,
            change: UnsavedChange.masterPassword,
          )) {
            return;
          }
        }
      }
      unawaited(MasterPasswordRating.rate(widget.file, _password.text));
      final chosen = keyFile.chosenName;
      // ignore: use_build_context_synchronously
      context.showSnackBar(
        chosen == null
            ? loc.changeMasterPasswordSuccess
            : loc.changeMasterPasswordSuccessKeyFile(chosen),
      );
      await _tellAboutOldPassword(
        kdbxBloc,
        hasKeyFile: keyFile.credentials != null,
      );
      if (!mounted) {
        return;
      }
      Navigator.of(context).pop();
    }
  });

  /// The new password has to be learned, and the old one goes on existing
  /// outside of the vault.
  Future<void> _tellAboutOldPassword(
    KdbxBloc kdbxBloc, {
    required bool hasKeyFile,
  }) async {
    final uuid = kdbxBloc.fileForKdbxFile(widget.file).fileSource.uuid;
    final setup = (await kdbxBloc.appDataBloc.load())
        .recentFileByUuid(uuid)
        ?.setup;
    if (setup != null) {
      await kdbxBloc.appDataBloc.updateSetup(
        uuid,
        (b) {
          Practise.startAgain(b, clock.now());
          if (hasKeyFile) {
            // After Quick Unlock, nobody can tell whether the password alone is
            // right.
            b.practiseOff = true;
          }
        },
      );
    }
    final hasPaper = setup?.paperAt != null;
    if (!hasPaper && setup?.copySavedAt == null) {
      return;
    }
    if (hasPaper) {
      await kdbxBloc.appDataBloc.updateSetup(uuid, (b) {
        b
          ..paperAt = null
          ..putOff.remove(SetupTask.paper.name);
      });
    }
    if (!mounted) {
      return;
    }
    final loc = AppLocalizations.of(context);
    await DialogUtils.showSimpleAlertDialog(
      context,
      loc.oldPasswordTitle,
      [
        if (hasPaper) ...[
          loc.oldPasswordPaper,
        ],
        loc.oldPasswordCopies,
      ].join(CharConstants.newLine * 2),
      routeAppend: 'oldPassword',
    );
  }

  /// The key file which has to stay necessary to open the database. Null if the
  /// user canceled.
  Future<_KeyFile?> _currentKeyFile() async {
    if (widget.file.credentials case KeyFileComposite(:final keyFile)) {
      return (credentials: keyFile, chosenName: null);
    }
    // Quick unlock only stores one hash of the password and the key file.
    // Nobody can tell from it whether there was a key file.
    final choose = await showDialog<bool>(
      context: context,
      routeSettings: const RouteSettings(
        name: '/dialog/masterPasswordChange/keyFile',
      ),
      builder: (context) => const _KeyFileDialog(),
    );
    if (choose == null || !mounted) {
      return null;
    }
    if (!choose) {
      return (credentials: null, chosenName: null);
    }
    final picked = await widget.pickFile(context);
    return picked == null
        ? null
        : (
            credentials: KeyFileCredentials(picked.bytes),
            chosenName: picked.name,
          );
  }
}

/// No [credentials] if the database has no key file. The [chosenName] is only
/// there if the user had to choose the file again.
typedef _KeyFile = ({KeyFileCredentials? credentials, String? chosenName});

/// Closes with whether to choose a key file, or null if the user canceled.
class _KeyFileDialog extends StatelessWidget {
  const _KeyFileDialog();

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return AlertDialog(
      scrollable: true,
      title: Text(loc.changeMasterPasswordKeyFileTitle),
      content: Text(loc.changeMasterPasswordKeyFileBody),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(loc.changeMasterPasswordNoKeyFile),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(loc.changeMasterPasswordChooseKeyFile),
        ),
      ],
    );
  }
}
