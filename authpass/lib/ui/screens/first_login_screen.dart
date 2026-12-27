import 'dart:async';

import 'package:authpass/autofill/autofill_switch.dart';
import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/kdbx/setup_progress.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass/ui/screens/autofill_setup_screen.dart';
import 'package:authpass/ui/widgets/password_input_field.dart';
import 'package:authpass/ui/widgets/setup_progress.dart';
import 'package:authpass/ui/widgets/setup_scaffold.dart';
import 'package:authpass/ui/widgets/shortcut/authpass_intents.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/login_site.dart';
import 'package:collection/collection.dart';
import 'package:flutter_async_utils/flutter_async_utils.dart';
import 'package:kdbx/kdbx.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

final _logger = Logger('first_login_screen');

/// A short form for the first login of a vault, which then leads to AutoFill.
///
/// Pops with true if somebody wants the form with all fields instead.
class FirstLoginScreen extends StatefulWidget {
  const FirstLoginScreen({super.key, required this.progress});

  /// Closes with an intent if somebody wants the usual form instead.
  static Route<NewEntryIntent> route(SetupProgress progress) =>
      MaterialPageRoute<NewEntryIntent>(
        settings: const RouteSettings(name: '/firstLogin'),
        builder: (_) => FirstLoginScreen(progress: progress),
      );

  final SetupProgress progress;

  @override
  State<FirstLoginScreen> createState() => _FirstLoginScreenState();
}

class _FirstLoginScreenState extends State<FirstLoginScreen>
    with FutureTaskStateMixin {
  final _formKey = GlobalKey<FormState>();
  final _site = TextEditingController();
  final _user = TextEditingController();
  final _password = TextEditingController();
  final _userFocus = FocusNode();

  /// Kept if saving fails, so that trying again doesn't add another one.
  KdbxEntry? _entry;

  /// What the field had for an [_entry] from before.
  String? _siteBefore;
  bool _savingFailed = false;

  @override
  void initState() {
    super.initState();
    _count(OnboardingOutcome.seen);
    if (!widget.progress.done.contains(SetupTask.login)) {
      _continueUnsaved();
    }
  }

  /// Somebody can leave after saving failed, and come back.
  void _continueUnsaved() {
    final entry = _entry = const AllEntries()
        .entries([widget.progress.vault.kdbxFile])
        .firstWhereOrNull((entry) => entry.isDirty);
    if (entry == null) {
      return;
    }
    String text(KdbxKey key) =>
        entry.getString(key)?.getText() ?? CharConstants.empty;
    final title = text(KdbxKeyCommon.TITLE);
    final url = text(KdbxKeyCommon.URL);
    _siteBefore = _site.text = url.isEmpty || LoginSite.parse(title).url == url
        ? title
        : url;
    _user.text = text(KdbxKeyCommon.USER_NAME);
    _password.text = text(KdbxKeyCommon.PASSWORD);
  }

  @override
  void dispose() {
    _site.dispose();
    _user.dispose();
    _password.dispose();
    _userFocus.dispose();
    super.dispose();
  }

  void _count(OnboardingOutcome outcome) => context
      .read<Analytics>()
      .countOnboarding(widget.progress, OnboardingStep.loginForm, outcome);

  void _choose(LoginSite site) {
    setState(() => _site.text = site.name);
    _userFocus.requestFocus();
  }

  void _showAllFields() {
    _count(OnboardingOutcome.other);
    final isEmpty = [_site, _user, _password].every(
      (field) => field.text.isEmpty,
    );
    Navigator.of(
      context,
    ).pop(NewEntryIntent(fillIn: isEmpty ? null : _typed()));
  }

  /// Puts what was typed so far into an entry.
  void Function(KdbxEntry entry) _typed() {
    final site = _site.text == _siteBefore ? null : LoginSite.parse(_site.text);
    final user = _user.text.trim();
    final password = _password.text;
    return (entry) {
      if (site != null) {
        entry
          ..setString(KdbxKeyCommon.TITLE, PlainValue(site.name))
          ..setString(
            KdbxKeyCommon.URL,
            site.url == null ? null : PlainValue(site.url),
          );
      }
      entry
        ..setString(KdbxKeyCommon.USER_NAME, PlainValue(user))
        ..setString(
          KdbxKeyCommon.PASSWORD,
          ProtectedValue.fromString(password),
        );
    };
  }

  Future<void> _save() async {
    // Enter also works while it is being saved.
    if (task != null || !_formKey.currentState!.validate()) {
      return;
    }
    await asyncRunTask((_) async {
      final kdbxBloc = context.read<KdbxBloc>();
      final file = widget.progress.vault.kdbxFile;
      var wasSaved = false;
      try {
        final entry = _entry ??= kdbxBloc.createEntry(file: file);
        _typed()(entry);
        kdbxBloc.forgetNewEntry(entry);
        await kdbxBloc.saveFile(file);
        wasSaved = true;
      } catch (error, stackTrace) {
        // Without details, which can have the place of the vault.
        _logger.warning(
          'Unable to save the first login. ${error.runtimeType}',
          null,
          stackTrace,
        );
      }
      if (!mounted) {
        return;
      }
      _count(wasSaved ? OnboardingOutcome.done : OnboardingOutcome.failed);
      setState(() => _savingFailed = !wasSaved);
      if (wasSaved) {
        await _goOn();
      }
    });
  }

  Future<void> _goOn() async {
    final isOn = await AutofillSwitch.isOnHere(context);
    if (!mounted) {
      return;
    }
    if (isOn == null) {
      // Nothing here can fill it in.
      unawaited(
        closeWithMessage(context, AppLocalizations.of(context).firstLoginSaved),
      );
    } else {
      unawaited(
        Navigator.of(context).pushReplacement(
          AutofillSetupScreen.route(widget.progress, entry: _entry, isOn: isOn),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final isFree = task == null;
    const decoration = InputDecoration(border: OutlineInputBorder());
    return SetupScaffold(
      keyParts: widget.progress.keyParts,
      title: loc.firstLoginTitle,
      lead: loc.firstLoginLead,
      children: [
        Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ListenableBuilder(
                listenable: _site,
                builder: (context, _) => Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final site in LoginSite.known) ...[
                      ChoiceChip(
                        label: Text(site.name),
                        showCheckmark: false,
                        selected: _site.text == site.name,
                        onSelected: isFree ? (_) => _choose(site) : null,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _site,
                enabled: isFree,
                // The one for addresses has no space for a name.
                keyboardType: TextInputType.text,
                autocorrect: false,
                textInputAction: TextInputAction.next,
                decoration: decoration.copyWith(
                  labelText: loc.firstLoginSite,
                  helperText: loc.firstLoginSiteHelp,
                  helperMaxLines: 5,
                ),
                validator: (value) => value == null || value.trim().isEmpty
                    ? loc.firstLoginSiteMissing
                    : null,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _user,
                focusNode: _userFocus,
                enabled: isFree,
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                textInputAction: TextInputAction.next,
                decoration: decoration.copyWith(labelText: loc.firstLoginUser),
              ),
              const SizedBox(height: 16),
              PasswordInputField(
                labelText: loc.firstLoginPassword,
                autofocus: false,
                controller: _password,
                decoration: decoration,
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => _save(),
                validator: (value) => value == null || value.isEmpty
                    ? loc.firstLoginPasswordMissing
                    : null,
              ),
            ],
          ),
        ),
        if (_savingFailed) ...[
          const SizedBox(height: 16),
          Semantics(
            liveRegion: true,
            child: Text(
              loc.firstLoginFailed,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
        ],
        const SizedBox(height: 24),
        SetupButton(
          label: loc.firstLoginSave,
          busy: !isFree,
          onPressed: _save,
        ),
        if (_entry == null) ...[
          const SizedBox(height: 8),
          SetupTextButton(
            label: loc.firstLoginAllFields,
            onPressed: isFree ? _showAllFields : null,
          ),
        ],
      ],
    );
  }
}
