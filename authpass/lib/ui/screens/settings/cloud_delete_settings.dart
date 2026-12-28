import 'dart:async';

import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/cloud_account_code.dart';
import 'package:authpass/bloc/cloud_vault_accounts.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/authpasscloud/authpass_cloud_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass/ui/navigation/vault_actions.dart';
import 'package:authpass/ui/screens/cloud/account_code_part.dart';
import 'package:authpass/ui/screens/cloud/cloud_vault.dart';
import 'package:authpass/ui/screens/mail/mail_overview.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:authpass/ui/screens/settings/cloud_address_settings.dart';
import 'package:authpass/ui/widgets/savefile/save_file_diag_button.dart';
import 'package:authpass/ui/widgets/setup_scaffold.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:authpass/utils/platform.dart';
import 'package:authpass_cloud_shared/authpass_cloud_shared.dart';
import 'package:collection/collection.dart';
import 'package:kdbx/kdbx.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

final _logger = Logger('cloud_delete_settings');

/// Deletes the account at AuthPass Cloud, with a code from its address. Without
/// one it happens after some days, and can be stopped until then. Says first
/// what goes away, and leads to saving a vault which is nowhere else.
class CloudDeleteSettings extends StatefulWidget {
  const CloudDeleteSettings({super.key, required this.onDone});

  /// Leads back to the account.
  final VoidCallback onDone;

  @override
  State<CloudDeleteSettings> createState() => _CloudDeleteSettingsState();
}

class _CloudDeleteSettingsState extends State<CloudDeleteSettings>
    with WidgetsBindingObserver {
  static const _timeout = Duration(seconds: 30);

  final _code = AccountCodeInput();

  late AuthPassCloudBloc _bloc;

  /// Null until they are loaded.
  List<CloudVault>? _vaults;

  /// Those with a copy on this device, by the id of their source.
  Set<String> _copies = const {};

  /// Those which were saved somewhere else on this page.
  final _saved = <String>{};
  int _attachments = 0;

  /// Whether somebody can't open the mailbox of the account.
  bool _isWithoutEmail = false;

  /// See [deviceSignedInWithCode].
  bool? _signedInWithCode;

  bool _isBusy = false;
  bool _hasFailed = false;
  bool _loadFailed = false;

  /// Why it can't wait, as nobody would hear about it.
  Object? _waitError;
  bool _wasInBrowser = false;

  /// The account is closed, and gone after that.
  DateTime? _erasedAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load());
    unawaited(_loadDevice());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _bloc = context.watch<AuthPassCloudBloc>();
    // Tells when a vault was opened, which makes a copy.
    context.watch<OpenedKdbxFiles>();
    if (_vaults case final vaults?) {
      unawaited(_findCopies(vaults));
    }
    if (_bloc.tokenStatus != TokenStatus.confirmed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        // Deleting it here also signs out, a moment before it is done.
        if (mounted && !_isBusy && _erasedAt == null) {
          widget.onDone();
        }
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _wasInBrowser && !_isBusy) {
      unawaited(_checkBrowser());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _code.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final cloud = _provider(context);
    final appData = context.read<AppData>();
    try {
      final loaded = await Future.wait<Object?>([
        context.read<AuthPassCloudBloc>().reloadAccount(),
        cloud?.listVaults() ?? Future.value(const <FileInfo>[]),
        cloud?.listAttachments(const []) ??
            Future.value(const <AttachmentInfo>[]),
      ]).timeout(_timeout);
      final [account, files as List, attachments as List] = loaded;
      if (account != null && mounted) {
        final vaults = [
          for (final file in files.cast<FileInfo>()) ...[
            CloudVault(cloud!, file, appData),
          ],
        ];
        await _findCopies(vaults);
        if (mounted) {
          setState(() {
            _vaults = vaults;
            _attachments = attachments
                .cast<AttachmentInfo>()
                // The others were removed already.
                .where((attachment) => attachment.deletedUntil == null)
                .length;
          });
        }
        return;
      }
    } catch (error) {
      // Without details, which can have the answer of the server.
      _logger.info('Unable to load what goes away. ${error.runtimeType}');
    }
    if (mounted) {
      setState(() => _loadFailed = true);
    }
  }

  static AuthPassCloudProvider? _provider(BuildContext context) => context
      .read<CloudStorageBloc>()
      .availableCloudStorage
      .whereType<AuthPassCloudProvider>()
      .firstOrNull;

  Future<void> _findCopies(List<CloudVault> vaults) async {
    final copies = {
      if (!AuthPassPlatform.isWeb) ...{
        for (final vault in vaults) ...{
          if (await vault.source.copySavedAt() != null) ...{vault.source.uuid},
        },
      },
    };
    if (mounted && !const SetEquality<String>().equals(copies, _copies)) {
      setState(() => _copies = copies);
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
      _waitError = null;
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

  Future<void> _send() => _run(() async {
    final isFirst = _code.sent == null;
    await _code.run(
      (sent) => _bloc.sendAccountCode(
        AccountCodeRequestPurpose.deleteAccount,
        before: sent,
      ),
    );
    if (mounted && isFirst && _code.sent != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _code.focus.requestFocus();
        }
      });
    }
  });

  Future<void> _delete() => _run(() async {
    final code = _isWithoutEmail ? null : _code.typed;
    if (code == null && !_isWithoutEmail) {
      return;
    }
    try {
      final erasedAt = await _bloc.deleteAccount(code: code).timeout(_timeout);
      if (mounted) {
        _isWithoutEmail = false;
        _erasedAt = erasedAt;
      }
    } on CloudAccountRefusedException catch (error) {
      if (mounted) {
        setState(() {
          if (error.reason == CloudAccountRefusal.deviceWithoutCode) {
            _signedInWithCode = false;
          } else {
            _code.refuse(error);
          }
        });
      }
    } on EmailRefusedException catch (error) {
      _waitError = error;
    } catch (error) {
      _logger.warning('Unable to delete the account. ${error.runtimeType}');
      _hasFailed = true;
    }
  });

  Future<void> _keep() => _run(() async {
    final loc = AppLocalizations.of(context);
    try {
      final account = await _bloc.keepAccount().timeout(_timeout);
      if (mounted && account != null) {
        _say(loc.cloudDeleteKept);
      }
    } catch (error) {
      _logger.warning('Unable to keep the account. ${error.runtimeType}');
      if (mounted) {
        _say(loc.cloudDeleteKeepFailed);
      }
    }
  });

  Future<void> _openBrowser() async {
    _wasInBrowser = true;
    await DialogUtils.openUri(
      Uri.parse(
        _bloc.featureFlags.authpassCloudUri!,
      ).resolve('user/delete'), // NON-NLS
    );
  }

  /// Perhaps it was deleted there.
  Future<void> _checkBrowser() async {
    try {
      await _provider(context)?.listVaults();
    } on CloudSignInRequiredException {
      await _bloc.forgetLastEmail();
      await _bloc.clearToken();
    } catch (error) {
      _logger.info('Unable to ask for the account. ${error.runtimeType}');
    }
  }

  Future<void> _open(CloudVault vault) async {
    if (!await confirmLeavingEdit(context) || !mounted) {
      return;
    }
    await Navigator.of(
      context,
      rootNavigator: true,
    ).push(CredentialsScreen.route(vault.source));
    // The copy is only written once the vault is open, which nothing tells.
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(const Duration(seconds: 1));
      if (!mounted || _copies.contains(vault.source.uuid)) {
        return;
      }
      await _findCopies([...?_vaults]);
    }
  }

  void _saveElsewhere(KdbxOpenedFile file) {
    final id = file.fileSource.uuid;
    SaveFileAsDialogButton.show(
      context,
      file: file,
      includeLocal: true,
      without: _provider(context),
      onSave: (saving) => unawaited(
        _run(() async {
          try {
            await saving;
            _saved.add(id);
          } catch (error) {
            _logger.warning('Unable to save the vault. ${error.runtimeType}');
            if (mounted) {
              await DialogUtils.showSaveError(
                context,
                error,
                change: UnsavedChange.kept,
              );
            }
          }
        }),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final account = _bloc.account;
    final vaults = _vaults;
    if (_erasedAt case final erasedAt?) {
      return _frame(_done(loc, erasedAt));
    }
    if (account?.deletion case final deletion? when account != null) {
      return _frame(_waiting(loc, account, deletion));
    }
    if (account == null || vaults == null) {
      return AccountLoading(
        onTryAgain: _loadFailed
            ? () {
                setState(() => _loadFailed = false);
                unawaited(_load());
              }
            : null,
      );
    }
    return MailBuilder(
      builder: (context, overview) => _frame([
        ..._what(loc, vaults, overview.addresses ?? const []),
        const SizedBox(height: 20),
        ..._how(loc, account),
      ]),
    );
  }

  Widget _frame(List<Widget> children) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );

  List<Widget> _done(AppLocalizations loc, DateTime erasedAt) => [
    Semantics(
      liveRegion: true,
      child: AccountWaitCard(
        title: loc.cloudDeletedTitle,
        texts: [loc.cloudDeletedText(accountDay(context, erasedAt))],
      ),
    ),
    const SizedBox(height: 16),
    SetupButton(
      label: MaterialLocalizations.of(context).okButtonLabel,
      onPressed: widget.onDone,
    ),
  ];

  List<Widget> _waiting(
    AppLocalizations loc,
    CloudAccount account,
    AccountDeletion deletion,
  ) => [
    AccountWaitCard(
      title: loc.cloudDeleteWaits(accountDay(context, deletion.closesAt)),
      texts: [
        deletion.isCurrentDevice
            ? loc.cloudDeleteWaitsWhy(account.email)
            : loc.cloudAccountAskedOn(deletion.system.name),
        loc.cloudAccountWaitsStop,
        loc.cloudDeleteWaitsAfter,
      ],
    ),
    const SizedBox(height: 16),
    SetupButton(label: loc.cloudDeleteKeep, busy: _isBusy, onPressed: _keep),
  ];

  /// How many logins would have an address which doesn't work any more. Only
  /// those in open vaults are known.
  int _loginsWith(List<OwnAddress> addresses) {
    if (addresses.isEmpty) {
      return 0;
    }
    final names = {
      for (final address in addresses) ...{address.address.toLowerCase()},
    };
    bool usesOne(KdbxEntry entry) => entry.stringEntries.any(
      (field) => switch (field.value) {
        final PlainValue value => names.contains(
          value.getText()?.trim().toLowerCase(),
        ),
        _ => false,
      },
    );
    return const AllEntries()
        .entries(context.read<KdbxBloc>().openedFilesKdbx)
        .where(usesOne)
        .length;
  }

  List<Widget> _what(
    AppLocalizations loc,
    List<CloudVault> vaults,
    List<OwnAddress> addresses,
  ) {
    final open = context.watch<OpenedKdbxFiles>().values;
    final copies = [
      for (final vault in vaults) ...[
        if (_copies.contains(vault.source.uuid)) ...[vault],
      ],
    ];
    final logins = _loginsWith(addresses);
    return [
      _Part(
        title: loc.cloudDeleteGoes,
        lines: [
          if (vaults.isNotEmpty) ...[loc.cloudDeleteVaults(vaults.length)],
          if (_attachments > 0) ...[loc.cloudDeleteAttachments(_attachments)],
          if (addresses.isNotEmpty) ...[
            loc.cloudDeleteMail(addresses.length),
          ],
          if (logins > 0) ...[loc.cloudDeleteLogins(logins)],
          if (vaults.isEmpty && _attachments == 0 && addresses.isEmpty) ...[
            loc.cloudDeleteAccount,
          ],
        ],
      ),
      if (copies.isNotEmpty) ...[
        const SizedBox(height: 16),
        _Part(
          title: loc.cloudDeleteStays,
          lines: [
            for (final vault in copies) ...[
              loc.cloudDeleteCopy(vault.source.displayName, thisDevice),
            ],
          ],
        ),
      ],
      for (final vault in vaults) ...[
        if (!_saved.contains(vault.source.uuid)) ...[
          ?_saveTile(loc, vault, open),
        ],
      ],
    ];
  }

  /// Null if there is nothing to do for [vault].
  Widget? _saveTile(
    AppLocalizations loc,
    CloudVault vault,
    Iterable<KdbxOpenedFile> open,
  ) {
    final name = vault.source.displayName;
    final file = open.firstWhereOrNull(
      (file) => file.fileSource == vault.source,
    );
    if (file == null && _copies.contains(vault.source.uuid)) {
      return null;
    }
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(AppIcons.save),
      title: Text(
        file == null
            ? loc.cloudDeleteOnlyThere(name)
            : loc.cloudDeleteSave(name),
      ),
      subtitle: Text(
        file == null ? loc.cloudDeleteOpenIt : loc.cloudDeleteSaveWhy,
      ),
      enabled: !_isBusy,
      onTap: () => file == null ? _open(vault) : _saveElsewhere(file),
    );
  }

  List<Widget> _how(AppLocalizations loc, CloudAccount account) {
    final wasSent = _code.sent != null;
    final canWait = _signedInWithCode != false;
    final again = Text(
      loc.cloudDeleteAgain,
      style: Theme.of(context).textTheme.bodySmall,
    );
    final lost = TextButton(
      onPressed: _isBusy
          ? null
          : () => setState(() {
              _isWithoutEmail = !_isWithoutEmail;
              _hasFailed = false;
              _waitError = null;
            }),
      child: Text(
        _isWithoutEmail ? loc.cloudDeleteCanOpen : loc.cloudCodeNoEmail,
      ),
    );
    final problem = switch (_waitError) {
      final error? => emailProblem(context, error),
      null when _hasFailed => loc.cloudAddressFailed,
      null => null,
    };
    if (!_isWithoutEmail && !wasSent) {
      final sendError = _code.sendError;
      return [
        Text(loc.cloudDeleteSendText(account.email)),
        const SizedBox(height: 16),
        if (sendError != null) ...[
          _Problem(emailProblem(context, sendError)),
        ],
        SetupButton(
          label: loc.cloudDeleteSend,
          busy: _isBusy,
          onPressed: _send,
        ),
        const SizedBox(height: 8),
        Center(child: lost),
        const SizedBox(height: 8),
        again,
      ];
    }
    return [
      if (!_isWithoutEmail) ...[
        AccountCodePart(
          input: _code,
          address: account.email,
          isBusy: _isBusy,
          onChanged: () => setState(() {}),
          onSendAgain: _send,
        ),
      ] else ...[
        Text(
          canWait
              ? loc.cloudDeleteWithout(account.email)
              : loc.cloudDeleteWithoutCode,
        ),
        if (!canWait) ...[
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: _openBrowser,
              child: Text(loc.cloudAccountDeleteHow),
            ),
          ),
        ],
      ],
      Align(alignment: AlignmentDirectional.centerStart, child: lost),
      const SizedBox(height: 12),
      if (problem != null) ...[_Problem(problem)],
      SetupButton(
        label: _isWithoutEmail ? loc.cloudDeleteLater : loc.cloudAccountDelete,
        isDestructive: true,
        busy: _isBusy,
        onPressed: (_isWithoutEmail ? canWait : _code.typed != null)
            ? _delete
            : null,
      ),
      const SizedBox(height: 12),
      if (!_isWithoutEmail) ...[again],
    ];
  }
}

/// A list with a title.
class _Part extends StatelessWidget {
  const _Part({required this.title, required this.lines});

  final String title;
  final List<String> lines;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 6,
    children: [
      Text(title, style: Theme.of(context).textTheme.titleMedium),
      for (final line in lines) ...[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            const ExcludeSemantics(child: Text('•')), // NON-NLS
            Expanded(child: Text(line)),
          ],
        ),
      ],
    ],
  );
}

class _Problem extends StatelessWidget {
  const _Problem(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Semantics(
      liveRegion: true,
      child: Text(
        text,
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      ),
    ),
  );
}
