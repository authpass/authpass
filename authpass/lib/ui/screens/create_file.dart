import 'dart:async';

import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/bloc/kdbx/file_source_ui.dart';
import 'package:authpass/bloc/kdbx/master_password_rating.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/import/import_into_vault.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/screens/import_passwords_screen.dart';
import 'package:authpass/ui/screens/main_app_scaffold.dart';
import 'package:authpass/ui/screens/quick_unlock_offer.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:authpass/ui/widgets/password_input_field.dart';
import 'package:authpass/ui/widgets/setup_scaffold.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:authpass/utils/password_strength.dart';
import 'package:flutter_async_utils/flutter_async_utils.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:recase/recase.dart';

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
  static const _decoration = InputDecoration(
    border: OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(10)),
    ),
  );

  final GlobalKey<FormState> _formKey = GlobalKey();
  final TextEditingController _databaseName = TextEditingController();
  final TextEditingController _password = TextEditingController();
  final TextEditingController _repeat = TextEditingController();
  final FocusNode _passwordFocus = FocusNode();
  final FocusNode _repeatFocus = FocusNode();

  PasswordRating? _strength;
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
      _repeat.clear();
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
    _repeat.dispose();
    _passwordFocus.dispose();
    _repeatFocus.dispose();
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
    final target = widget.target;
    const gap = SizedBox(height: 16);
    return SetupScaffold(
      title: loc.setupCreate,
      children: [
        Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (target != null) ...[
                _targetLine(target),
                gap,
              ],
              TextFormField(
                controller: _databaseName,
                decoration: _decoration.copyWith(
                  labelText: loc.createVaultName,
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
              gap,
              _ImportChoice(
                import: _import,
                // The vault which is being created still gets them.
                wasDropped: _wasImportDropped && task == null,
                onChoose: task == null ? _chooseImport : null,
                onRemove: task == null
                    ? () => setState(() => _import = null)
                    : null,
              ),
              gap,
              PasswordInputField(
                key: ValueKey(_passwordGeneration),
                labelText: loc.masterPasswordLabel,
                decoration: _decoration,
                controller: _password,
                focusNode: _passwordFocus,
                textInputAction: TextInputAction.next,
                onFieldSubmitted: (val) => _repeatFocus.requestFocus(),
                autovalidateMode: AutovalidateMode.onUserInteraction,
                onChanged: _updateStrength,
                validator: (val) {
                  if (val == null || val.isEmpty) {
                    return loc.masterPasswordMissingCreate;
                  }
                  return null;
                },
              ),
              const SizedBox(height: 10),
              PasswordStrengthDisplay(strength: _strength),
              gap,
              PasswordInputField(
                key: ValueKey((#repeat, _passwordGeneration)),
                labelText: loc.createVaultRepeat,
                semanticsLabel: loc.createVaultRepeatSemantics,
                decoration: _decoration,
                controller: _repeat,
                focusNode: _repeatFocus,
                autofocus: false,
                canReveal: false,
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (val) => _submit(),
                autovalidateMode: AutovalidateMode.onUserInteractionIfError,
                validator: (val) =>
                    (val ?? CharConstants.empty) == _password.text
                    ? null
                    : loc.createVaultMismatch,
              ),
              gap,
              _WarningBox(text: loc.createVaultWarning),
              const SizedBox(height: 20),
              SetupButton(
                key: const ValueKey('createVault'),
                label: loc.createVaultAction,
                busy: task != null,
                onPressed: _submit,
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _updateStrength(String value) {
    final userInput = _databaseName.text.pathCase.split(CharConstants.slash);
    setState(() {
      _strength = PasswordRating.of(value, known: userInput);
    });
  }

  Widget _targetLine(CloudStorageSaveTarget target) {
    final parent = target.parent;
    return Row(
      children: [
        target.provider.displayIcon.iconData.widget(),
        const SizedBox(width: 16),
        Expanded(
          child: Text(
            [
              target.provider.displayName,
              if (parent != null) ...[
                parent.pathOrBaseName,
              ],
            ].join(' ${CharConstants.chevronRight} '), // NON-NLS
          ),
        ),
      ],
    );
  }

  /// Returns whether to use a password which is easy to guess.
  Future<bool> _confirmWeakPassword() {
    final loc = AppLocalizations.of(context);
    return DialogUtils.showConfirmDialog(
      context: context,
      params: ConfirmDialogParams(
        title: loc.weakPasswordTitle,
        content: loc.weakPasswordBody,
        positiveButtonText: loc.weakPasswordUse,
        negativeButtonText: loc.weakPasswordChange,
      ),
    );
  }

  /// The vault exists by now, so a broken key store must not get in the way.
  Future<bool> _supportsQuickUnlock(KdbxBloc kdbxBloc) async {
    try {
      return await kdbxBloc.quickUnlockStorage.supportsBiometricKeyStore();
    } on Exception catch (e, stackTrace) {
      _logger.warning('Unable to check for quick unlock.', e, stackTrace);
      return false;
    }
  }

  Future<void> _submit() async {
    // Enter also works while the vault is being created.
    if (task != null || !_formKey.currentState!.validate()) {
      return;
    }
    if (_strength?.strength == PasswordStrength.weak) {
      final generation = _passwordGeneration;
      final useIt = await _confirmWeakPassword();
      // Locking clears the password.
      if (!mounted || generation != _passwordGeneration) {
        return;
      }
      if (!useIt) {
        _passwordFocus.requestFocus();
        return;
      }
    }
    _createCallback()?.call();
  }

  VoidCallback? _createCallback() => asyncTaskCallback((progress) async {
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
        final offerQuickUnlock =
            !AndroidPopupSession.isAutofill &&
            await _supportsQuickUnlock(kdbxBloc);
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
        final vault = kdbxBloc.fileForFileSource(created);
        if (vault == null) {
          _password.clear();
          _repeat.clear();
          if (ModalRoute.isCurrentOf(context) == true) {
            await Navigator.of(
              context,
            ).pushReplacement(CredentialsScreen.route(created));
          }
          return;
        }
        unawaited(MasterPasswordRating.rate(vault.kdbxFile, _password.text));
        final navigator = Navigator.of(context);
        final opened = navigator.pushAndRemoveUntil(
          MainAppScaffold.route(),
          (route) => false,
        );
        if (offerQuickUnlock) {
          // The app takes the focus when it appears. The offer has to come
          // after that, or else the keyboard would act on what it covers.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (navigator.mounted) {
              unawaited(navigator.push(QuickUnlockOffer.route(created)));
            }
          });
        }
        await opened;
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

/// Four bars and a word for the strength of a password.
class PasswordStrengthDisplay extends StatelessWidget {
  const PasswordStrengthDisplay({super.key, this.strength});

  final PasswordRating? strength;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final strength = this.strength?.strength;
    final (text, color) = switch (strength) {
      null => (loc.passwordStrengthHint, colors.onSurfaceVariant),
      PasswordStrength.weak => (loc.passwordStrengthWeak, colors.error),
      PasswordStrength.fair => (loc.passwordStrengthFair, colors.warning),
      PasswordStrength.good => (loc.passwordStrengthGood, colors.success),
      PasswordStrength.strong => (loc.passwordStrengthStrong, colors.success),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            for (final step in PasswordStrength.values) ...[
              if (step != PasswordStrength.values.first) ...[
                const SizedBox(width: 6),
              ],
              Expanded(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 300),
                  height: 6,
                  decoration: BoxDecoration(
                    color: strength != null && step.index <= strength.index
                        ? color
                        : colors.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 6),
        Semantics(
          liveRegion: strength != null,
          child: Text(
            text,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: color,
              fontWeight: strength == null ? null : FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

class _WarningBox extends StatelessWidget {
  const _WarningBox({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.warningContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(AppIcons.warning, color: colors.warning, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.warning,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
