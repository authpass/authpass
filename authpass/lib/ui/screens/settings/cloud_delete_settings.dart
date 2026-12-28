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
import 'package:openapi_base/openapi_base.dart';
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

  /// Whether the copy on this device has all changes, by the id of the source.
  /// Only for those with a copy.
  Map<String, bool> _copies = const {};

  /// Count up, so that only the last answer counts.
  int _loads = 0;
  int _searches = 0;
  OpenedKdbxFiles? _opened;

  /// Those which were saved somewhere else on this page.
  final _saved = <String>{};
  int _attachments = 0;

  /// Whether somebody can't open the mailbox of the account.
  bool _isWithoutEmail = false;

  /// See [deviceSignedInWithCode].
  bool? _signedInWithCode;

  bool _isBusy = false;

  /// Also while nobody waits for the answer any more, see [_timeout].
  bool _isDeleting = false;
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
    final opened = context.watch<OpenedKdbxFiles>();
    if (_vaults != null && opened != _opened) {
      // Opening a vault makes a copy, and it can have been changed.
      unawaited(_load());
    }
    _opened = opened;
    _leaveIfSignedOut();
  }

  void _leaveIfSignedOut() {
    if (_bloc.tokenStatus != TokenStatus.confirmed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        // Deleting it here also signs out, a moment before it is done.
        if (mounted && !_isBusy && !_isDeleting && _erasedAt == null) {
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
    final load = ++_loads;
    final cloud = _provider(context);
    final appData = context.read<AppData>();
    final bloc = context.read<AuthPassCloudBloc>();
    try {
      if (cloud == null) {
        throw StateError('AuthPass Cloud is not available'); // NON-NLS
      }
      // All of them, or else something which goes away would be missing.
      final loaded = await Future.wait<Object?>([
        bloc.reloadAccount(),
        bloc.mailboxList.reload(),
        cloud.listVaults(),
        cloud.listAttachments(const []),
      ]).timeout(_timeout);
      final [account, mailboxes, files as List, attachments as List] = loaded;
      if (!mounted || load != _loads) {
        return;
      }
      if (account != null && mailboxes != null) {
        final vaults = [
          for (final file in files.cast<FileInfo>()) ...[
            CloudVault(cloud, file, appData),
          ],
        ];
        await _findCopies(vaults);
        if (mounted && load == _loads) {
          setState(() {
            _loadFailed = false;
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
      if (mounted &&
          load == _loads &&
          !_isDeleting &&
          _erasedAt == null &&
          _isRefused(error)) {
        // The page there finds out as well, and says so.
        widget.onDone();
        return;
      }
    }
    if (mounted && load == _loads) {
      setState(() => _loadFailed = true);
    }
  }

  /// Whether nobody is signed in any more, as far as the server knows.
  static bool _isRefused(Object error) => switch (error) {
    CloudSignInRequiredException() => true,
    UnexpectedResponseException(:final status) =>
      status == OpenApiHttpStatus.unauthorized,
    _ => false,
  };

  static AuthPassCloudProvider? _provider(BuildContext context) => context
      .read<CloudStorageBloc>()
      .availableCloudStorage
      .whereType<AuthPassCloudProvider>()
      .firstOrNull;

  Future<void> _findCopies(List<CloudVault> vaults) async {
    final search = ++_searches;
    final copies = <String, bool>{};
    if (!AuthPassPlatform.isWeb) {
      for (final vault in vaults) {
        if (await vault.isCopyCurrent() case final isCurrent?) {
          copies[vault.source.uuid] = isCurrent;
        }
      }
    }
    if (mounted && search == _searches) {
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
    if (_isBusy || !mounted) {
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
    final request = _bloc.deleteAccount(code: code);
    _isDeleting = true;
    unawaited(_finish(request));
    try {
      if (await request.timeout(_timeout) == null) {
        _isWithoutEmail = false;
      }
    } on CloudAccountRefusedException catch (error) {
      if (mounted) {
        setState(() {
          if (error.reason == CloudAccountRefusal.deviceWithoutCode) {
            _signedInWithCode = false;
          } else if (_isWithoutEmail) {
            _hasFailed = true;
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

  /// The answer also counts if it comes late.
  Future<void> _finish(Future<DateTime?> request) async {
    DateTime? erasedAt;
    try {
      erasedAt = await request;
    } catch (_) {
      // Whoever still waits for it says so.
    }
    if (mounted) {
      setState(() {
        _isDeleting = false;
        // Another try can have been faster.
        _erasedAt ??= erasedAt;
      });
      _leaveIfSignedOut();
    }
  }

  Future<void> _keep() => _run(() async {
    final loc = AppLocalizations.of(context);
    try {
      final account = await _bloc.keepAccount().timeout(_timeout);
      if (mounted && account != null) {
        _say(loc.cloudDeleteKept);
      }
    } on CloudAccountGoneException {
      if (mounted) {
        _say(loc.cloudDeleteKeepLate);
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
      if (!mounted || (_copies[vault.source.uuid] ?? false)) {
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
      builder: (context, overview) => switch (overview.addresses) {
        final addresses? => _frame([
          ..._what(loc, vaults, addresses),
          const SizedBox(height: 20),
          ..._how(loc, account),
        ]),
        // Never leaves them out. [_load] waits for them, too.
        null => const AccountLoading(onTryAgain: null),
      },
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
    Semantics(
      // In place of the button for it.
      liveRegion: true,
      child: AccountWaitCard(
        title: loc.cloudDeleteWaits(accountDay(context, deletion.closesAt)),
        texts: [
          deletion.isCurrentDevice
              ? loc.cloudDeleteWaitsWhy(account.email)
              : loc.cloudAccountAskedOn(deletion.system.name),
          loc.cloudDeleteWaitsStop,
          loc.cloudDeleteWaitsAfter,
        ],
      ),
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
        if (_copies[vault.source.uuid] ?? false) ...[vault],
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
    final isCopyCurrent = _copies[vault.source.uuid];
    if (file == null && (isCopyCurrent ?? false)) {
      return null;
    }
    final (title, text) = file != null
        ? (loc.cloudDeleteSave(name), loc.cloudDeleteSaveWhy)
        : isCopyCurrent == null
        ? (loc.cloudDeleteOnlyThere(thisDevice, name), loc.cloudDeleteOpenIt)
        : (loc.cloudDeleteOlder(name, thisDevice), loc.cloudDeleteOlderWhy);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(AppIcons.save),
      title: Text(title),
      subtitle: Text(text),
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
