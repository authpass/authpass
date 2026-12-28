import 'dart:async';

import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/cloud_account_code.dart';
import 'package:authpass/bloc/cloud_vault_accounts.dart';
import 'package:authpass/cloud_storage/authpasscloud/authpass_cloud_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/screens/cloud/account_code_part.dart';
import 'package:authpass/ui/widgets/setup_scaffold.dart';
import 'package:authpass_cloud_shared/authpass_cloud_shared.dart';
import 'package:collection/collection.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:simple_form_field_validator/simple_form_field_validator.dart';

final _logger = Logger('cloud_address_settings');

/// The day on which something happens to the account.
String accountDay(BuildContext context, DateTime date) =>
    MaterialLocalizations.of(context).formatMediumDate(date.toLocal());

/// Whether this device signed in with a code. Null if that isn't known.
Future<bool?> deviceSignedInWithCode(CloudStorageBloc storages) async {
  final cloud = storages.availableCloudStorage
      .whereType<AuthPassCloudProvider>()
      .firstOrNull;
  try {
    final devices = await cloud?.listDevices();
    return devices?.firstWhereOrNull((device) => device.isCurrent)?.withCode;
  } catch (error) {
    // Then the server says it in the end.
    _logger.info('Unable to load this device. ${error.runtimeType}');
    return null;
  }
}

/// What to say after somebody stopped the change of the address, with the
/// account from [before] that. Null if nobody is signed in any more.
String? addressKeptText(
  AppLocalizations loc,
  CloudAccount? before,
  CloudAccount? after,
) => after == null
    ? null
    : before != null && before.email != after.email
    ? loc.cloudAddressTooLate(after.email)
    : loc.cloudAddressKept(after.email);

/// Gives the account at AuthPass Cloud another email address. Both addresses
/// confirm it with a code. Without the one from the current address, it happens
/// after some days, and can be stopped until then.
class CloudAddressSettings extends StatefulWidget {
  const CloudAddressSettings({super.key, required this.onDone});

  /// Leads back to the account.
  final VoidCallback onDone;

  @override
  State<CloudAddressSettings> createState() => _CloudAddressSettingsState();
}

class _CloudAddressSettingsState extends State<CloudAddressSettings> {
  static const _timeout = Duration(seconds: 30);

  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _emailFocus = FocusNode();
  final _newCode = AccountCodeInput();
  final _currentCode = AccountCodeInput();

  late AuthPassCloudBloc _bloc;

  /// Where the code for the new address went. Null until then.
  String? _newAddress;

  /// Whether somebody can't open the mailbox of the current address.
  bool _isWithoutCurrent = false;

  /// Whether this device signed in with a code, or else it needs both codes.
  /// Null if that isn't known.
  bool? _signedInWithCode;

  bool _isBusy = false;
  bool _hasFailed = false;
  bool _isInUse = false;
  bool _loadFailed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    unawaited(_loadDevice());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _bloc = context.watch<AuthPassCloudBloc>();
    if (_bloc.tokenStatus != TokenStatus.confirmed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          widget.onDone();
        }
      });
    }
  }

  @override
  void dispose() {
    _email.dispose();
    _emailFocus.dispose();
    _newCode.dispose();
    _currentCode.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final bloc = context.read<AuthPassCloudBloc>();
      if (await bloc.reloadAccount().timeout(_timeout) != null) {
        return;
      }
    } catch (error) {
      // Without details, which can have the answer of the server.
      _logger.info('Unable to load the account. ${error.runtimeType}');
    }
    if (mounted) {
      setState(() => _loadFailed = true);
    }
  }

  Future<void> _loadDevice() async {
    final withCode = await deviceSignedInWithCode(
      context.read<CloudStorageBloc>(),
    );
    if (mounted && withCode != null) {
      setState(() => _signedInWithCode = withCode);
    }
  }

  /// One at a time.
  Future<void> _run(Future<void> Function() task) async {
    if (_isBusy) {
      return;
    }
    setState(() {
      _isBusy = true;
      _hasFailed = false;
      _isInUse = false;
    });
    try {
      await task();
    } finally {
      if (mounted) {
        setState(() => _isBusy = false);
      }
    }
  }

  void _say(String message) => ScaffoldMessenger.of(context)
    ..removeCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  Future<void> _sendNew(String address) =>
      _newCode.run((sent) => _bloc.sendNewAddressCode(address, before: sent));

  Future<void> _sendCurrent() => _currentCode.run(
    (sent) => _bloc.sendAccountCode(
      AccountCodeRequestPurpose.changeEmail,
      before: sent,
    ),
  );

  void _start() {
    if (_isBusy || !_formKey.currentState!.validate()) {
      return;
    }
    final address = _email.text.trim();
    unawaited(
      _run(() async {
        await _sendNew(address);
        // Nothing for the current address if the new one is no use.
        if (_newCode.sendError != null || !mounted) {
          return;
        }
        await _sendCurrent();
        if (!mounted) {
          return;
        }
        _newAddress = address;
        _newCode
          ..wasSentAgain = false
          ..focus.requestFocus();
        _currentCode.wasSentAgain = false;
      }),
    );
  }

  void _useOtherAddress() {
    setState(() {
      _newAddress = null;
      _isInUse = false;
      _hasFailed = false;
      _newCode.sendError = null;
    });
    _emailFocus.requestFocus();
  }

  Future<void> _change() => _run(() async {
    final newAddress = _newCode.typed;
    final current = _isWithoutCurrent ? null : _currentCode.typed;
    if (newAddress == null || current == null && !_isWithoutCurrent) {
      return;
    }
    final loc = AppLocalizations.of(context);
    try {
      final account = await _bloc
          .changeAddress(newAddress: newAddress, current: current)
          .timeout(_timeout);
      if (!mounted) {
        return;
      }
      // Asking for another one starts from the beginning.
      _newAddress = null;
      _isWithoutCurrent = false;
      _email.clear();
      for (final input in [_newCode, _currentCode]) {
        input.text.clear();
        input.sent = null;
      }
      if (account != null && account.addressChange == null) {
        _say(loc.cloudAddressChanged(account.email));
        widget.onDone();
      }
    } on CloudAccountRefusedException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() => _refused(error));
    } catch (error) {
      _logger.warning('Unable to change the address. ${error.runtimeType}');
      if (mounted) {
        setState(() => _hasFailed = true);
      }
    }
  });

  void _refused(CloudAccountRefusedException error) {
    switch (error.reason) {
      case CloudAccountRefusal.wrongCode:
      case CloudAccountRefusal.expired:
      case CloudAccountRefusal.ended:
        (error.isCurrentAddress ? _currentCode : _newCode).refuse(error);
      case CloudAccountRefusal.deviceWithoutCode:
        _signedInWithCode = false;
      case CloudAccountRefusal.addressInUse:
        _isInUse = true;
    }
  }

  Future<void> _keep() => _run(() async {
    final loc = AppLocalizations.of(context);
    final before = _bloc.account;
    try {
      final after = await _bloc.keepAddress().timeout(_timeout);
      if (addressKeptText(loc, before, after) case final text? when mounted) {
        _say(text);
      }
    } catch (error) {
      _logger.warning('Unable to keep the address. ${error.runtimeType}');
      if (mounted) {
        _say(loc.cloudAddressKeepFailed);
      }
    }
  });

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final account = _bloc.account;
    if (account == null) {
      return AccountLoading(
        onTryAgain: _loadFailed
            ? () {
                setState(() => _loadFailed = false);
                unawaited(_load());
              }
            : null,
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: switch ((account.addressChange, _newAddress)) {
          (final change?, _) => _waiting(loc, account, change),
          (null, null) => _addressPage(loc, account),
          (null, final address?) => _codesPage(loc, account, address),
        },
      ),
    );
  }

  List<Widget> _waiting(
    AppLocalizations loc,
    CloudAccount account,
    EmailChange change,
  ) => [
    AccountWaitCard(
      title: loc.cloudAddressWaits(accountDay(context, change.changesAt)),
      texts: [
        change.isCurrentDevice
            ? loc.cloudAddressWaitsWhy(account.email)
            : loc.cloudAccountAskedOn(change.system.name),
        loc.cloudAccountWaitsStop,
      ],
    ),
    const SizedBox(height: 16),
    Text(loc.cloudAddressNewIs(change.address)),
    const SizedBox(height: 16),
    SetupButton(label: loc.cloudAddressKeep, busy: _isBusy, onPressed: _keep),
  ];

  List<Widget> _addressPage(AppLocalizations loc, CloudAccount account) => [
    Text(loc.cloudAddressNow(account.email)),
    if (_bloc.hasOwnMailAddress) ...[
      const SizedBox(height: 12),
      Text(loc.cloudAddressOwnNow),
    ],
    const SizedBox(height: 20),
    Form(
      key: _formKey,
      child: TextFormField(
        controller: _email,
        focusNode: _emailFocus,
        decoration: InputDecoration(
          labelText: loc.cloudAddressNew,
          errorText: switch (_newCode.sendError) {
            final error? => emailProblem(context, error),
            null => null,
          },
          errorMaxLines: 5,
        ),
        readOnly: _isBusy,
        keyboardType: TextInputType.emailAddress,
        textInputAction: TextInputAction.send,
        autocorrect: false,
        enableSuggestions: false,
        onChanged: (_) {
          if (_newCode.sendError != null) {
            setState(() => _newCode.sendError = null);
          }
        },
        onFieldSubmitted: (_) => _start(),
        validator: (value) =>
            (SValidator.notEmpty(msg: loc.authPassCloudAuthEmailInvalid) +
                    SValidator.email(msg: loc.authPassCloudAuthEmailInvalid))
                .call(value?.trim()),
      ),
    ),
    const SizedBox(height: 12),
    Text(loc.cloudAddressSendText),
    const SizedBox(height: 20),
    SetupButton(
      label: loc.cloudAddressSend,
      busy: _isBusy,
      onPressed: _start,
    ),
  ];

  List<Widget> _codesPage(
    AppLocalizations loc,
    CloudAccount account,
    String address,
  ) {
    final canWait = _signedInWithCode != false;
    final isReady =
        _newCode.typed != null &&
        (_isWithoutCurrent ? canWait : _currentCode.typed != null);
    final error = TextStyle(color: Theme.of(context).colorScheme.error);
    return [
      if (!_isWithoutCurrent) ...[
        Text(loc.cloudAddressCodesSent),
        const SizedBox(height: 20),
      ],
      AccountCodePart(
        input: _newCode,
        address: address,
        isBusy: _isBusy,
        onChanged: () => setState(() {}),
        onSendAgain: () => _run(() => _sendNew(address)),
        onSubmitted: _change,
      ),
      const SizedBox(height: 12),
      if (!_isWithoutCurrent) ...[
        AccountCodePart(
          input: _currentCode,
          address: account.email,
          isBusy: _isBusy,
          onChanged: () => setState(() {}),
          onSendAgain: () => _run(_sendCurrent),
          onSubmitted: _change,
        ),
      ] else ...[
        Text(
          canWait
              ? loc.cloudAddressWithout(account.email)
              : loc.cloudAddressWithoutCode,
        ),
      ],
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton(
          onPressed: _isBusy
              ? null
              : () => setState(() => _isWithoutCurrent = !_isWithoutCurrent),
          child: Text(
            _isWithoutCurrent ? loc.cloudAddressCanOpen : loc.cloudAddressLost,
          ),
        ),
      ),
      const SizedBox(height: 12),
      if (_isInUse || _hasFailed) ...[
        Semantics(
          liveRegion: true,
          child: Text(
            _isInUse ? loc.cloudAddressInUse(address) : loc.cloudAddressFailed,
            style: error,
          ),
        ),
        const SizedBox(height: 12),
      ],
      SetupButton(
        label: _isWithoutCurrent
            ? loc.cloudAddressChangeLater
            : loc.cloudAddressTitle,
        busy: _isBusy,
        onPressed: isReady ? _change : null,
      ),
      const SizedBox(height: 8),
      SetupTextButton(
        label: loc.cloudLinkOther,
        onPressed: _isBusy ? null : _useOtherAddress,
      ),
    ];
  }
}

/// In place of a page about the account which isn't known yet.
class AccountLoading extends StatelessWidget {
  const AccountLoading({super.key, required this.onTryAgain});

  /// Null while it is loading.
  final VoidCallback? onTryAgain;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return onTryAgain == null
        ? const Padding(
            padding: EdgeInsets.all(48),
            child: Center(child: CircularProgressIndicator()),
          )
        : ListTile(
            leading: const Icon(AppIcons.refresh),
            title: Text(loc.cloudAccountFailed),
            subtitle: Text(loc.placeTryAgain),
            onTap: onTryAgain,
          );
  }
}

/// Says what is going to happen to the account.
class AccountWaitCard extends StatelessWidget {
  const AccountWaitCard({super.key, required this.title, required this.texts});

  final String title;
  final List<String> texts;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onPrimaryContainer;
    return Material(
      color: theme.colorScheme.primaryContainer,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Text(
              title,
              style: theme.textTheme.titleMedium?.copyWith(color: color),
            ),
            for (final text in texts) ...[
              Text(
                text,
                style: theme.textTheme.bodyMedium?.copyWith(color: color),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
