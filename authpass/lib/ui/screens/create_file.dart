import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/bloc/kdbx/file_source_ui.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/import/import_into_vault.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/screens/import_passwords_screen.dart';
import 'package:authpass/ui/screens/main_app_scaffold.dart';
import 'package:authpass/ui/screens/onboarding/onboarding.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:authpass/ui/widgets/password_input_field.dart';
import 'package:authpass/ui/widgets/primary_button.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:authpass/utils/extension_methods.dart';
import 'package:flutter_async_utils/flutter_async_utils.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:recase/recase.dart';
// ignore: implementation_imports
import 'package:zxcvbn/zxcvbn.dart';

final _logger = Logger('create_file');

class CreateFile extends StatefulWidget {
  const CreateFile({this.target, this.import});
  static PageRoute<void> route({
    CloudStorageSaveTarget? target,
    PasswordImport? import,
  }) => MaterialPageRoute(
    settings: const RouteSettings(
      name: '/createFile',
    ),
    builder: (context) => CreateFile(
      target: target,
      import: import,
    ),
  );

  final CloudStorageSaveTarget? target;

  /// What the new file will have in it. The user can still change that.
  final PasswordImport? import;

  @override
  _CreateFileState createState() => _CreateFileState();
}

class _CreateFileState extends State<CreateFile> with FutureTaskStateMixin {
  static final _zxcvbn = Zxcvbn();

  final GlobalKey<FormState> _formKey = GlobalKey();
  final TextEditingController _databaseName = TextEditingController();
  final TextEditingController _password = TextEditingController();
  final FocusNode _passwordFocus = FocusNode();

  Result? _strength;
  AndroidCredentialLock? _lock;
  int _passwordGeneration = 0;
  late PasswordImport? _import = widget.import;

  /// Whether the app was locked while there was an [_import].
  bool _wasImportDropped = false;

  /// Only opening the file picker does not change it.
  int? _pickerEpoch;

  @override
  void initState() {
    super.initState();
    _lock = context.read<AndroidCredentialLock?>();
    _lock?.addListener(_resetPassword);
    _pickerEpoch = _lock?.pickerEpoch;
  }

  void _resetPassword() {
    setState(() {
      _password.clear();
      _strength = null;
      _passwordGeneration++;
      if (_pickerEpoch != _lock?.pickerEpoch) {
        _pickerEpoch = _lock?.pickerEpoch;
        if (_import != null) {
          _import = null;
          _wasImportDropped = true;
        }
      }
    });
  }

  Future<void> _chooseImport() async {
    final import = await Navigator.of(
      context,
    ).push(ImportPasswordsScreen.route());
    if (import != null && mounted) {
      setState(() {
        _import = import;
        _wasImportDropped = false;
      });
    }
  }

  @override
  void dispose() {
    _lock?.removeListener(_resetPassword);
    _databaseName.dispose();
    _password.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final loc = AppLocalizations.of(context);
    if (_databaseName.text.isEmpty) {
      _databaseName.text = loc.databaseCreateDefaultName;
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final target = widget.target;
    return Scaffold(
      appBar: AppBar(
        title: Text(loc.createPasswordDatabase),
      ),
      body: Form(
        key: _formKey,
        child: ExpandToFitScreen(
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
                  if (target != null) ...[
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        target.provider.displayIcon.iconData.widget(),
                        const SizedBox(width: 16),
                        Text(target.provider.displayName),
                        ...?target.parent?.let(
                          (it) => [
                            const Text(CharConstants.chevronRight),
                            Text(it.pathOrBaseName),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                  ],
                  TextFormField(
                    controller: _databaseName,
                    decoration: InputDecoration(
                      labelText: loc.nameNewPasswordDatabase,
                      suffixText: '.kdbx', // NON-NLS
                      filled: true,
                    ),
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
                  _ImportChoice(
                    import: _import,
                    // The vault which is being created still gets them.
                    wasDropped: _wasImportDropped && task == null,
                    onChoose: task == null ? _chooseImport : null,
                    onRemove: task == null
                        ? () => setState(() => _import = null)
                        : null,
                  ),
                  const SizedBox(height: 16),
                  PasswordInputField(
                    key: ValueKey(_passwordGeneration),
                    labelText: loc.inputMasterPasswordText,
                    controller: _password,
                    focusNode: _passwordFocus,
                    autofocus: true,
                    onFieldSubmitted: (val) => _submitCallback()?.call(),
                    autovalidateMode: AutovalidateMode.onUserInteraction,
                    onChanged: (value) {
                      final userInput = _databaseName.text.pathCase.split(
                        CharConstants.slash,
                      );
                      setState(() {
                        if (value.isEmpty) {
                          _strength = null;
                        } else {
                          _strength = _zxcvbn.evaluate(
                            value,
                            userInputs: userInput,
                          );
                        }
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
                  PasswordStrengthDisplay(strength: _strength),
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
                            child: Text(loc.createDatabaseAction),
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  VoidCallback? _submitCallback() => asyncTaskCallback((progress) async {
    if (_formKey.currentState!.validate()) {
      final kdbxBloc = Provider.of<KdbxBloc>(context, listen: false);
      final import = _import;
      try {
        final created = await kdbxBloc.createFile(
          password: _password.text,
          databaseName: _databaseName.text,
          openAfterCreate: true,
          target: widget.target,
          fill: import == null
              ? null
              : (file) => importIntoVault(import.export, file),
        );
        _logger.finest('Created file $created');
        if (!mounted) {
          return;
        }
        if (import != null) {
          final loc = AppLocalizations.of(context);
          await DialogUtils.showSimpleAlertDialog(
            context,
            loc.importPasswordsDoneTitle,
            loc.importPasswordsDoneBody(
              import.export.entries.length,
              import.fileName,
            ),
            routeAppend: 'importPasswordsDone',
            barrierDismissible: false,
          );
          if (!mounted) {
            return;
          }
        }
        if (kdbxBloc.fileForFileSource(created) == null) {
          _password.clear();
          if (ModalRoute.isCurrentOf(context) == true) {
            await Navigator.of(
              context,
            ).pushReplacement(CredentialsScreen.route(created));
          }
          return;
        }
        await Navigator.of(
          context,
        ).pushAndRemoveUntil(MainAppScaffold.route(), (route) => false);
      } on FileExistsException catch (e, stackTrace) {
        _logger.warning('Showing file exists error dialog.', e, stackTrace);
        if (!mounted) {
          _logger.severe('context no longer mounted. not showing dialog.');
          return;
        }
        final loc = AppLocalizations.of(context);
        await DialogUtils.showSimpleAlertDialog(
          context,
          loc.databaseExistsError,
          loc.databaseExistsErrorDescription(e.path),
          routeAppend: 'createFileExists',
        );
      } catch (e, stackTrace) {
        _logger.severe('Error while creating file.', e, stackTrace);
        rethrow;
      }
    }
  });
}

/// Offers to import passwords, or tells which ones will be imported.
class _ImportChoice extends StatelessWidget {
  const _ImportChoice({
    required this.import,
    required this.wasDropped,
    required this.onChoose,
    required this.onRemove,
  });

  final PasswordImport? import;
  final bool wasDropped;
  final VoidCallback? onChoose;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    if (import case final import?) {
      return Row(
        spacing: 8,
        children: [
          const Icon(AppIcons.import),
          Expanded(
            child: Text(
              loc.importPasswordsPending(
                import.export.entries.length,
                import.fileName,
              ),
            ),
          ),
          IconButton(
            onPressed: onRemove,
            tooltip: loc.importPasswordsRemove,
            icon: const Icon(AppIcons.close),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (wasDropped) ...[
          Text(loc.importPasswordsDropped),
        ],
        TextButton.icon(
          onPressed: onChoose,
          icon: const Icon(AppIcons.import),
          label: Text(loc.importPasswordsAction),
        ),
      ],
    );
  }
}

class PasswordStrengthDisplay extends ImplicitlyAnimatedWidget {
  const PasswordStrengthDisplay({super.key, this.strength})
    : super(duration: const Duration(milliseconds: 500));

  final Result? strength;

  @override
  _PasswordStrengthDisplayState createState() =>
      _PasswordStrengthDisplayState();
}

class _PasswordStrengthDisplayState
    extends AnimatedWidgetBaseState<PasswordStrengthDisplay> {
  Tween<double?>? _scoreTween;

  @override
  void forEachTween(visitor) {
    _scoreTween =
        visitor(
              _scoreTween,
              widget.strength?.score?.let((val) => val + 1) ?? 0.0,
              (dynamic value) => Tween<double>(begin: value as double?),
            )
            as Tween<double?>?;
  }

  /// The color for [bars], the length of the bar from 0 to 5.
  static Color _color(ColorScheme colors, double bars) {
    final steps = [
      colors.error,
      colors.error,
      colors.warning,
      colors.success,
      colors.success,
    ];
    final step = (bars - 1).clamp(0.0, 4.0);
    return Color.lerp(steps[step.floor()], steps[step.ceil()], step % 1)!;
  }

  @override
  Widget build(BuildContext context) {
    final strength = widget.strength;
    // final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final bars = _scoreTween!.evaluate(animation)!;
    final feedback =
        strength?.feedback.warning.takeUnlessBlank() ??
        // _strength?.feedback?.suggestions?.firstOrNull ??
        ''; // NON-NLS

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (strength != null) ...[
          LinearProgressIndicator(
            value: bars / 5,
            color: _color(theme.colorScheme, bars),
            backgroundColor: theme.colorScheme.surfaceContainerHighest,
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisSize: MainAxisSize.max,
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              // Expanded(
              //   child: Text(
              //     loc.passwordScore(_strength.score.toInt()),
              //     style: theme.textTheme.caption,
              //     overflow: TextOverflow.ellipsis,
              //     maxLines: 1,
              //   ),
              // ),
              Text(
                feedback,
                textAlign: TextAlign.right,
                overflow: TextOverflow.ellipsis,
                maxLines: 1,
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ] else ...[
          LinearProgressIndicator(
            value: bars / 5,
            color: _color(theme.colorScheme, bars),
            backgroundColor: theme.colorScheme.surfaceContainerHighest,
          ),
          const SizedBox(height: 4),
          const Text(' '), // NON-NLS
        ],
      ],
    );
  }
}
