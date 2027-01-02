import 'dart:async';

import 'package:authpass/autofill/android_popup.dart';
import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:authpass/bloc/kdbx/file_source_ui.dart';
import 'package:authpass/bloc/kdbx/master_password_rating.dart';
import 'package:authpass/bloc/kdbx/setup_progress.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/bloc/onboarding_progress.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/storage_account.dart';
import 'package:authpass/import/import_into_vault.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/screens/import_passwords_screen.dart';
import 'package:authpass/ui/screens/main_app_scaffold.dart';
import 'package:authpass/ui/screens/new_vault_place_screen.dart';
import 'package:authpass/ui/screens/quick_unlock_offer.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:authpass/ui/screens/vault/vault_summary.dart';
import 'package:authpass/ui/widgets/passphrase_card.dart';
import 'package:authpass/ui/widgets/password_input_field.dart';
import 'package:authpass/ui/widgets/setup_scaffold.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:authpass/utils/passphrase.dart';
import 'package:authpass/utils/password_strength.dart';
import 'package:authpass/utils/platform.dart';
import 'package:authpass/utils/secret_clipboard.dart';
import 'package:flutter_async_utils/flutter_async_utils.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as path;
import 'package:provider/provider.dart';
import 'package:recase/recase.dart';

final _logger = Logger('create_file');

/// Suggests words as the master password of a new vault, and has them typed
/// once. Somebody can also choose an own password.
class CreateFile extends StatefulWidget {
  const CreateFile({super.key, this.target, this.import});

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
  State<CreateFile> createState() => _CreateFileState();
}

enum _Page {
  words(OnboardingStep.words),
  typeWords(OnboardingStep.typeWords),
  own(OnboardingStep.ownPassword);

  const _Page(this.step);

  final OnboardingStep step;
}

class _CreateFileState extends State<CreateFile> with FutureTaskStateMixin {
  static const _decoration = InputDecoration(
    border: OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(10)),
    ),
  );
  static const _gap = SizedBox(height: 16);

  final GlobalKey<FormState> _formKey = GlobalKey();
  final TextEditingController _databaseName = TextEditingController();
  final TextEditingController _typed = TextEditingController();
  final TextEditingController _password = TextEditingController();
  final TextEditingController _repeat = TextEditingController();
  final FocusNode _nameFocus = FocusNode();
  final FocusNode _passwordFocus = FocusNode();
  final FocusNode _repeatFocus = FocusNode();

  late final OnboardingProgress _progress;
  _Page _page = _Page.words;

  /// Stays the same when Android locks the app. It protects nothing yet, and
  /// the screen can turn off while somebody writes it down. Afterwards, other
  /// words than those on the paper would be on the screen.
  Passphrase _passphrase = Passphrase.draw();
  bool _showWords = false;
  bool _lookedAgain = false;

  /// Whether the name was suggested already. Afterwards it can be empty.
  bool _isNamed = false;
  bool _changesName = false;
  bool _canQuickUnlock = false;
  bool _wantsQuickUnlock = true;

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
    _progress = OnboardingProgress.of(context)..seen(_page.step);
    unawaited(_checkQuickUnlock());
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

  Future<void> _checkQuickUnlock() async {
    final supported = await _supportsQuickUnlock(context.read<KdbxBloc>());
    if (mounted && supported) {
      setState(() => _canQuickUnlock = true);
    }
  }

  @override
  void dispose() {
    _lock?.removeListener(_resetPassword);
    _databaseName.dispose();
    _typed.dispose();
    _password.dispose();
    _repeat.dispose();
    _nameFocus.dispose();
    _passwordFocus.dispose();
    _repeatFocus.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final loc = AppLocalizations.of(context);
    if (!_isNamed) {
      _isNamed = true;
      _databaseName.text = loc.databaseCreateDefaultName;
    }
  }

  void _show(_Page page) {
    setState(() {
      _page = page;
      _showWords = false;
      _lookedAgain = false;
      _typed.clear();
    });
    _progress.seen(page.step);
  }

  void _back() {
    _progress.outcome(_page.step, OnboardingOutcome.back);
    _show(_Page.words);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _page == _Page.words,
    onPopInvokedWithResult: (didPop, _) {
      if (didPop) {
        // Leaving for the new vault removes this page without asking here.
        _progress
          ..outcome(_page.step, OnboardingOutcome.back)
          ..finished();
      } else if (task == null) {
        _back();
      }
    },
    child: Form(
      key: _formKey,
      child: switch (_page) {
        _Page.words => _wordsPage(context),
        _Page.typeWords => _typeWordsPage(context),
        _Page.own => _ownPage(context),
      },
    ),
  );

  Widget _wordsPage(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return SetupScaffold(
      key: ValueKey(_page),
      title: loc.passphraseTitle,
      keyParts: const {},
      lead: loc.passphraseLead,
      children: [
        ..._targetLine(),
        ..._importLine(),
        PassphraseCard(
          passphrase: _passphrase,
          actionIcon: AppIcons.generate,
          actionLabel: loc.passphraseOther,
          onAction: () {
            _progress.outcome(_page.step, OnboardingOutcome.changed);
            setState(() {
              _passphrase = Passphrase.draw();
            });
          },
        ),
        _gap,
        SetupHint(
          icon: AppIcons.edit,
          title: loc.passphrasePaper,
          text: loc.passphrasePaperDetails,
        ),
        const SizedBox(height: 24),
        SetupButton(
          key: const ValueKey('wordsWritten'),
          label: loc.passphraseWritten,
          onPressed: () {
            _progress.outcome(_page.step, OnboardingOutcome.done);
            _show(_Page.typeWords);
          },
        ),
        const SizedBox(height: 8),
        SetupTextButton(
          label: loc.passphraseOwn,
          onPressed: () {
            _progress.outcome(_page.step, OnboardingOutcome.own);
            _show(_Page.own);
          },
        ),
        if (_import == null && !_wasImportDropped) ...[
          SetupTextButton(
            label: loc.importPasswordsAction,
            onPressed: _chooseImport,
          ),
        ],
      ],
    );
  }

  Widget _typeWordsPage(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final check = _passphrase.check(_typed.text);
    final wrong = check.wrong;
    return SetupScaffold(
      key: ValueKey(_page),
      title: loc.passphraseTypeTitle,
      keyParts: const {},
      lead: loc.passphraseTypeLead,
      children: [
        ..._targetLine(),
        ..._importLine(),
        PassphraseCard(
          passphrase: _passphrase,
          hidden: !_showWords,
          right: check.right,
          actionIcon: _showWords ? AppIcons.hidden : AppIcons.visible,
          actionLabel: _showWords ? loc.passphraseHide : loc.passphraseShow,
          onAction: () => setState(() {
            _showWords = !_showWords;
            _lookedAgain = true;
          }),
        ),
        _gap,
        SecretTextField(
          child: TextField(
            key: const ValueKey('typeWords'),
            controller: _typed,
            autofocus: true,
            enabled: task == null,
            // No keyboard may learn the words, correct or capitalize them.
            autocorrect: false,
            enableSuggestions: false,
            enableIMEPersonalizedLearning: false,
            keyboardType: TextInputType.visiblePassword,
            textInputAction: TextInputAction.done,
            textDirection: TextDirection.ltr,
            style: AuthPassTheme.monoStyle,
            // Leaves room for the button below.
            scrollPadding: const EdgeInsets.fromLTRB(20, 20, 20, 150),
            decoration: _decoration.copyWith(
              labelText: loc.passphraseField,
              helperText: check.isComplete
                  ? loc.passphraseRight
                  : loc.passphraseFieldHint,
              helperMaxLines: 5,
              errorText: switch (wrong) {
                null => check.isInexact ? loc.passphraseInexact : null,
                Passphrase.length => loc.passphraseTooMany,
                _ => loc.passphraseWrong(wrong + 1),
              },
              errorMaxLines: 5,
            ),
            onChanged: (_) {
              AndroidPopupSession.userEdit();
              setState(() {});
            },
            onSubmitted: (_) => _submitWords(),
            contextMenuBuilder: SecretTextField.contextMenu,
          ),
        ),
        ..._nameLine(),
        _gap,
        SetupButton(
          key: const ValueKey('createVault'),
          label: loc.createVaultAction,
          busy: task != null,
          onPressed: check.isComplete ? _submitWords : null,
        ),
      ],
    );
  }

  Widget _ownPage(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return SetupScaffold(
      key: ValueKey(_page),
      title: loc.ownPasswordTitle,
      keyParts: const {},
      lead: loc.ownPasswordLead,
      children: [
        ..._targetLine(),
        ..._importLine(),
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
        PasswordStrengthDisplay(strength: _strength, reasons: true),
        _gap,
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
          validator: (val) => (val ?? CharConstants.empty) == _password.text
              ? null
              : loc.createVaultMismatch,
        ),
        _gap,
        SetupHint(
          icon: AppIcons.edit,
          title: loc.ownPasswordPaper,
          text: loc.ownPasswordPaperDetails,
        ),
        if (_canQuickUnlock) ...[
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(quickUnlockTexts(loc).title),
            subtitle: Text(loc.ownPasswordQuickUnlockHint),
            value: _wantsQuickUnlock,
            onChanged: task != null
                ? null
                : (value) => setState(() => _wantsQuickUnlock = value),
          ),
        ],
        ..._nameLine(),
        _gap,
        SetupButton(
          key: const ValueKey('createVault'),
          label: loc.createVaultAction,
          busy: task != null,
          onPressed: _submit,
        ),
        const SizedBox(height: 8),
        SetupTextButton(
          label: loc.ownPasswordSuggest,
          onPressed: task != null ? null : _back,
        ),
      ],
    );
  }

  /// The name is rarely worth a question. It can be changed later, too.
  List<Widget> _nameLine() {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final name = _databaseName.text;
    return [
      const SizedBox(height: 8),
      if (_changesName) ...[
        const SizedBox(height: 8),
        TextFormField(
          controller: _databaseName,
          focusNode: _nameFocus,
          enabled: task == null,
          decoration: _decoration.copyWith(
            labelText: loc.createVaultName,
          ),
          textInputAction: TextInputAction.done,
          validator: (val) {
            if (val == null || val.isEmpty) {
              return loc.validatorNameMissing;
            }
            return null;
          },
        ),
      ] else ...[
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              widget.target != null
                  ? loc.createVaultNamed(name)
                  : AuthPassPlatform.isWeb
                  ? loc.createVaultNamedBrowser(name)
                  : loc.createVaultNamedDevice(name),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            TextButton(
              onPressed: task == null ? _changeName : null,
              child: Text(
                loc.createVaultChangeName,
                semanticsLabel: loc.createVaultChangeNameSemantics,
              ),
            ),
          ],
        ),
      ],
    ];
  }

  void _changeName() {
    setState(() => _changesName = true);
    // The field can't have the focus while the vault is being created.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _nameFocus.requestFocus();
      }
    });
    _databaseName.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _databaseName.text.length,
    );
  }

  void _updateStrength(String value) {
    final userInput = _databaseName.text.pathCase.split(CharConstants.slash);
    setState(() {
      _strength = PasswordRating.of(value, known: userInput);
    });
  }

  List<Widget> _targetLine() {
    final target = widget.target;
    if (target == null) {
      return const [];
    }
    final parent = target.parent;
    return [
      Row(
        children: [
          target.provider.displayIcon.iconData.widget(),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              [
                target.provider.nameOnScreen,
                if (parent != null) ...[
                  parent.pathOrBaseName,
                ],
              ].join(' ${CharConstants.chevronRight} '), // NON-NLS
            ),
          ),
        ],
      ),
      _gap,
    ];
  }

  /// On every page, because the file can be chosen before the vault, and a lock
  /// can drop it on any of them.
  List<Widget> _importLine() {
    // The vault which is being created still gets the passwords.
    final wasDropped = _wasImportDropped && task == null;
    if (_import == null && !wasDropped) {
      return const [];
    }
    return [
      _ImportChoice(
        import: _import,
        onChoose: _chooseImport,
        onRemove: task == null ? () => setState(() => _import = null) : null,
      ),
      _gap,
    ];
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

  /// A broken key store must not get in the way of the vault.
  Future<bool> _supportsQuickUnlock(KdbxBloc kdbxBloc) async {
    if (AndroidPopupSession.isAutofill) {
      return false;
    }
    try {
      return await kdbxBloc.quickUnlockStorage.supportsBiometricKeyStore();
    } on Exception catch (e, stackTrace) {
      _logger.warning('Unable to check for quick unlock.', e, stackTrace);
      return false;
    }
  }

  void _submitWords() {
    // Enter also works while the vault is being created.
    if (task != null || !_passphrase.check(_typed.text).isComplete) {
      return;
    }
    _createCallback(_passphrase.password)?.call();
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
    _createCallback(_password.text)?.call();
  }

  VoidCallback? _createCallback(String password) => asyncTaskCallback((
    progress,
  ) async {
    if (_formKey.currentState!.validate()) {
      final kdbxBloc = Provider.of<KdbxBloc>(context, listen: false);
      final import = _import;
      final loc = AppLocalizations.of(context);
      // A lock can remove this page while the vault is being created.
      final rootNavigator = Navigator.of(context, rootNavigator: true);
      try {
        final created = await kdbxBloc.createFile(
          password: password,
          databaseName: _databaseName.text,
          openAfterCreate: true,
          target: widget.target,
          fill: import == null
              ? null
              : (file) => importIntoVault(import.export, file),
        );
        _logger.finest('Created file $created');
        await kdbxBloc.appDataBloc.startSetup(
          created.uuid,
          isFirst: _progress.isFirst,
          fileName: created is FileSourceLocal
              ? path.basename(created.file.path)
              : null,
        );
        final isOwn = _page == _Page.own;
        _progress.outcome(
          _page.step,
          !isOwn && _lookedAgain
              ? OnboardingOutcome.doneWithHelp
              : OnboardingOutcome.done,
        );
        // On the page for an own password, the switch asked already.
        final offerQuickUnlock = !isOwn && await _supportsQuickUnlock(kdbxBloc);
        var typesPassword = !offerQuickUnlock;
        if (isOwn && _canQuickUnlock) {
          final enabled =
              _wantsQuickUnlock && await kdbxBloc.enableQuickUnlock(created);
          typesPassword = !enabled;
          _progress.outcome(
            OnboardingStep.quickUnlock,
            enabled ? OnboardingOutcome.done : OnboardingOutcome.later,
          );
        }
        if (typesPassword) {
          await kdbxBloc.appDataBloc.updateSetup(
            created.uuid,
            (b) => b.paperFirst = true,
          );
        }
        // The offer is a step of its own.
        _progress.finished();
        if (import != null) {
          await DialogUtils.showUntilClosed(
            rootNavigator,
            title: loc.importPasswordsDoneTitle,
            text: loc.importPasswordsDoneBody(
              import.export.entries.length,
              import.fileName,
            ),
            routeAppend: 'importPasswordsDone',
          );
        }
        if (!mounted) {
          return;
        }
        final vault = kdbxBloc.fileForFileSource(created);
        if (vault == null) {
          _typed.clear();
          _password.clear();
          _repeat.clear();
          if (ModalRoute.isCurrentOf(context) == true) {
            await Navigator.of(
              context,
            ).pushReplacement(CredentialsScreen.route(created));
          }
          return;
        }
        unawaited(MasterPasswordRating.rate(vault.kdbxFile, password));
        final navigator = Navigator.of(context);
        final asksForPlace =
            !AndroidPopupSession.isAutofill &&
            SetupProgress.isOnlyHere(created) &&
            context.read<CloudStorageBloc>().availableCloudStorage.isNotEmpty;
        final app = MainAppScaffold.route();
        final opened = navigator.pushAndRemoveUntil(app, (route) => false);
        // The app takes the focus when it appears. The offers have to come
        // after that, or else the keyboard would act on what they cover.
        WidgetsBinding.instance.addPostFrameCallback((_) async {
          if (offerQuickUnlock && navigator.mounted) {
            await navigator.push(QuickUnlockOffer.route(created, _progress));
          }
          if (asksForPlace) {
            await _askForPlace(kdbxBloc, created, app);
          }
        });
        await opened;
      } on FileExistsException catch (e, stackTrace) {
        _logger.warning('Showing file exists error dialog.', e, stackTrace);
        if (!mounted) {
          _logger.severe('context no longer mounted. not showing dialog.');
          return;
        }
        await DialogUtils.showSimpleAlertDialog(
          context,
          loc.databaseExistsError,
          loc.databaseExistsErrorDescription(e.path),
          routeAppend: 'createFileExists',
        );
        if (mounted) {
          _changeName();
        }
      } catch (e, stackTrace) {
        _logger.severe('Error while creating file.', e, stackTrace);
        rethrow;
      }
    }
  });
}

/// Asks where to keep the vault at [source], unless [app] was locked or left
/// in the meantime.
Future<void> _askForPlace(
  KdbxBloc kdbxBloc,
  FileSource source,
  Route<void> app,
) async {
  final data = await kdbxBloc.appDataBloc.load();
  final vault = kdbxBloc.fileForFileSource(source);
  final progress = vault == null
      ? null
      : SetupProgress.of(vault, data, autofillOn: null);
  if (progress != null && app.isCurrent) {
    await app.navigator?.push(NewVaultPlaceScreen.route(progress));
  }
}

/// Tells which passwords will be imported, or that they have to be chosen again.
class _ImportChoice extends StatelessWidget {
  const _ImportChoice({
    required this.import,
    required this.onChoose,
    required this.onRemove,
  });

  final PasswordImport? import;
  final VoidCallback onChoose;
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
        Semantics(
          liveRegion: true,
          child: Text(loc.importPasswordsDropped),
        ),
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
  const PasswordStrengthDisplay({
    super.key,
    this.strength,
    this.reasons = false,
    this.compact = false,
  });

  final PasswordRating? strength;

  /// Whether the word is next to the bars, for a password among other fields.
  final bool compact;

  /// Whether to say why it isn't strong.
  final bool reasons;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final rating = this.strength;
    final strength = rating?.strength;
    final (text, color) = switch (strength) {
      null => (loc.passwordStrengthHint, colors.onSurfaceVariant),
      PasswordStrength.weak => (loc.passwordStrengthWeak, colors.error),
      PasswordStrength.fair => (loc.passwordStrengthFair, colors.warning),
      PasswordStrength.good => (loc.passwordStrengthGood, colors.success),
      PasswordStrength.strong => (loc.passwordStrengthStrong, colors.success),
    };
    final bars = Row(
      children: [
        for (final step in PasswordStrength.values) ...[
          if (step != PasswordStrength.values.first) ...[
            SizedBox(width: compact ? 4 : 6),
          ],
          Expanded(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              height: compact ? 5 : 6,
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
    );
    final word = Semantics(
      liveRegion: strength != null,
      child: Text(
        text,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: color,
          fontWeight: strength == null ? null : FontWeight.w600,
        ),
      ),
    );
    if (compact) {
      return Row(
        children: [
          SizedBox(width: 140, child: bars),
          const SizedBox(width: 12),
          Expanded(child: word),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        bars,
        const SizedBox(height: 6),
        word,
        if (reasons &&
            rating != null &&
            strength != PasswordStrength.strong) ...[
          Text(
            passwordReasons(loc, rating),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }
}
