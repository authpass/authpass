import 'dart:async';

import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/authpasscloud/authpass_cloud_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_ui_account.dart';
import 'package:authpass/cloud_storage/cloud_storage_ui_adapt.dart';
import 'package:authpass/cloud_storage/cloud_storage_ui_authpass_cloud.dart';
import 'package:authpass/cloud_storage/oauth_redirect.dart';
import 'package:authpass/cloud_storage/storage_account.dart';
import 'package:authpass/cloud_storage/webdav/webdav_provider.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/screens/cloud/cloud_auth.dart';
import 'package:authpass/ui/screens/storage_address_screen.dart';
import 'package:authpass/ui/widgets/link_button.dart';
import 'package:authpass/ui/widgets/primary_button.dart';
import 'package:authpass/utils/connection_error.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:file_picker_writable/file_picker_writable.dart';
import 'package:flutter/services.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:simple_form_field_validator/simple_form_field_validator.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

final _logger = Logger('cloud_storage_ui_auth');

/// Knows how to ask for everything a [CloudStorageProvider] can need.
typedef _PromptUser =
    PromptUserForCode<
      UserAuthenticationPromptResult,
      UserAuthenticationPromptData<UserAuthenticationPromptResult>
    >;

class CloudStorageAuthentication extends StatefulWidget {
  const CloudStorageAuthentication({
    super.key,
    required this.provider,
    required this.onSuccess,
    this.onFileChosen,
  });

  final CloudStorageProvider provider;
  final void Function() onSuccess;

  /// If set, and the provider is a [CloudStorageFileChooser], the user can
  /// choose a file and sign in at the same time.
  final ValueChanged<CloudStorageEntity>? onFileChosen;

  @override
  State<CloudStorageAuthentication> createState() =>
      _CloudStorageAuthenticationState();

  /// Returns whether the user is signed in now. Shows errors itself.
  static Future<bool> signIn(
    BuildContext context,
    CloudStorageProvider provider, {
    bool forceNoOpenUrl = false,
  }) async {
    var stored = true;
    final signedIn = await _run(
      context,
      provider,
      (prompt) async {
        try {
          return await provider.startAuth(prompt);
        } on SignInNotStoredException {
          stored = false;
          return true;
        }
      },
      forceNoOpenUrl: forceNoOpenUrl,
    );
    if (signedIn == true && context.mounted) {
      _onSignedIn(context, provider);
    }
    if (!stored && context.mounted) {
      await showNotStored(context, provider);
    }
    return signedIn ?? false;
  }

  static void _onSignedIn(BuildContext context, CloudStorageProvider provider) {
    final storages = context.read<CloudStorageBloc?>();
    if (provider is CloudStorageWithAccounts) {
      // AuthPass may not have known before whose account it is.
      unawaited(storages?.loadAccounts());
    }
    storages?.signInChanged();
  }

  /// Lets somebody enter another address for the server of [provider], and its
  /// vaults follow. Returns whether the address changed.
  static Future<bool> changeAddress(
    BuildContext context,
    CloudStorageProvider provider,
  ) async =>
      await Navigator.of(
        context,
        rootNavigator: true,
      ).push(StorageAddressScreen.route(provider)) ??
      false;

  /// Takes the address and password which somebody [entered] for the server of
  /// [provider]. Shows errors itself. Returns whether the address changed.
  static Future<bool> useAddress(
    BuildContext context,
    CloudStorageProvider provider,
    UrlUsernamePasswordResult entered,
  ) async {
    final storages = context.read<CloudStorageBloc>();
    final vaults = context.read<KdbxBloc>();
    AccountAlreadyThereException? taken;
    final isChanged = await _run(
      context,
      provider,
      (_) async {
        try {
          return await storages.changeAddress(
            provider as CloudStorageOnServer,
            (prompt) async => prompt.result(entered),
          );
        } on AccountAlreadyThereException catch (e) {
          taken = e;
          return false;
        }
      },
    );
    if (isChanged == true) {
      // Downloads each vault which is open, and never throws.
      unawaited(vaults.followMovedVaults(provider));
      return true;
    }
    if (taken case final taken? when context.mounted) {
      final loc = AppLocalizations.of(context);
      await DialogUtils.showSimpleAlertDialog(
        context,
        loc.storageChangeAddress,
        loc.storageAddressTaken(taken.provider.nameOnScreen),
        routeAppend: 'storageAddressTaken',
      );
    }
    return false;
  }

  /// Tells that somebody is only signed in until AuthPass is closed.
  static Future<void> showNotStored(
    BuildContext context,
    CloudStorageProvider provider,
  ) {
    final loc = AppLocalizations.of(context);
    return DialogUtils.showSimpleAlertDialog(
      context,
      loc.cloudStorageSignInNotStoredTitle,
      loc.cloudStorageSignInNotStoredBody(provider.nameOnScreen),
      routeAppend: 'cloudStorageSignInNotStored',
    );
  }

  /// Lets the user choose a file on a page of the storage, see
  /// [CloudStorageFileChooser.chooseFile]. Returns null if there is none. Shows
  /// errors itself.
  static Future<CloudStorageEntity?> chooseFile(
    BuildContext context,
    CloudStorageProvider provider, {
    CloudStorageEntity? again,
  }) async {
    final before = provider.signInMarker;
    final file = await _run<CloudStorageEntity?>(
      context,
      provider,
      (prompt) => (provider as CloudStorageFileChooser).chooseFile(
        prompt,
        again: again,
      ),
    );
    // Also if somebody signed in without choosing a vault.
    if (!identical(provider.signInMarker, before) && context.mounted) {
      _onSignedIn(context, provider);
    }
    return file;
  }

  /// Like [regainAccess], for a vault which is already open, so that another
  /// one is no replacement. Returns whether it makes sense to try again.
  static Future<bool> regainAccessTo(
    BuildContext context,
    FileSourceCloudStorage source, {
    bool saving = false,
  }) async {
    final loc = AppLocalizations.of(context);
    final accessible = await regainAccess(context, source, saving: saving);
    if (accessible != null &&
        !identical(accessible, source) &&
        context.mounted) {
      await DialogUtils.showSimpleAlertDialog(
        context,
        null,
        loc.cloudStorageChoseOtherVault(source.displayPath),
        routeAppend: 'cloudStorageOtherVault',
      );
    }
    return identical(accessible, source);
  }

  /// Asks for what is missing to access [source], for example a new sign-in.
  /// Returns null if the user doesn't want to.
  ///
  /// The user can choose another vault instead, which is returned then.
  ///
  /// With [saving], also says what to do if the vault is gone. The storage
  /// doesn't tell that from missing access.
  static Future<FileSourceCloudStorage?> regainAccess(
    BuildContext context,
    FileSourceCloudStorage source, {
    bool saving = false,
  }) async {
    final loc = AppLocalizations.of(context);
    final provider = source.provider;
    final chooses = provider is CloudStorageFileChooser;
    final confirmed = await DialogUtils.showConfirmDialog(
      context: context,
      params: ConfirmDialogParams(
        content: switch ((chooses, saving)) {
          (true, true) => loc.cloudStorageChooseVaultToSave(
            source.displayPath,
            provider.nameOnScreen,
            loc.saveAs,
          ),
          (true, false) => loc.cloudStorageChooseVaultAgain(
            source.displayPath,
            provider.nameOnScreen,
          ),
          (false, true) => loc.cloudStorageLogInToSave(provider.nameOnScreen),
          (false, false) => loc.cloudStorageLogInAgain(provider.nameOnScreen),
        },
        positiveButtonText: chooses
            ? loc.cloudStorageChooseVault
            : loc.cloudStorageLogInActionLabel(provider.nameOnScreen),
      ),
    );
    if (!confirmed || !context.mounted) {
      return null;
    }
    if (!chooses) {
      return await signIn(context, provider) ? source : null;
    }
    final file = CloudStorageEntity.fromSimpleFileInfo(source.fileInfo);
    final wasSignedIn = provider.isAuthenticated;
    final chosen = await chooseFile(context, provider, again: file);
    if (chosen == null) {
      // The sign-in alone can be all that was missing.
      return !wasSignedIn && provider.isAuthenticated ? source : null;
    }
    if (chosen.id == file.id) {
      return source;
    }
    return FileSourceCloudStorage(
      provider: provider,
      fileInfo: chosen.toSimpleFileInfo(),
      uuid: AppDataBloc.createUuid(),
    );
  }

  /// Shows whatever [start] needs from the user. Returns null after an error.
  static Future<T?> _run<T>(
    BuildContext context,
    CloudStorageProvider provider,
    Future<T> Function(_PromptUser prompt) start, {
    bool forceNoOpenUrl = false,
  }) async {
    final loc = AppLocalizations.of(context);
    try {
      final result = await start((final prompt) async {
        if (prompt
            is UserAuthenticationPrompt<
              OAuthTokenResult,
              OAuthTokenFlowPromptData
            >) {
          final promptData = prompt.data;
          final uri = promptData.openUri;
          _logger.fine('Launching authentication url');

          if (!forceNoOpenUrl) {
            if (!await DialogUtils.openUrl(uri)) {
              if (!context.mounted) {
                _logger.severe('Widget no longer mounted, not showing dialog.');
                return;
              }
              await DialogUtils.showSimpleAlertDialog(
                context,
                null,
                loc.launchUrlError(uri),
                routeAppend: 'cloudStorageAuthError',
              );
              prompt.result(null);
              return;
            }
          }
          if (!context.mounted) {
            return;
          }
          final code = await SimpleAuthCodePromptDialog(
            title: loc.cloudStorageAuthCodeDialogTitle(provider.nameOnScreen),
            labelText: loc.cloudStorageAuthCodeLabel,
          ).show(context);
          prompt.result(OAuthTokenResult(code));
        } else if (prompt
            is UserAuthenticationPrompt<
              OAuthBrowserResult,
              OAuthBrowserPromptData
            >) {
          final answer = await OAuthBrowserDialog.signIn(
            context,
            providerName: provider.nameOnScreen,
            data: prompt.data,
          );
          prompt.result(OAuthBrowserResult(answer));
        } else if (prompt
            is UserAuthenticationPrompt<
              UrlUsernamePasswordResult,
              UrlUsernamePasswordPromptData
            >) {
          final result = await UrlUsernamePasswordDialog(
            account: prompt.data.account,
          ).show(context);
          prompt.result(result);
        } else if (prompt
            is UserAuthenticationPrompt<
              DummyUserAuthenticationPromptResult,
              AuthPassCloudAuthPromptData
            >) {
          final result = await Navigator.of(
            context,
            rootNavigator: true,
          ).push(AuthPassCloudAuthScreen.route());
          prompt.result(DummyUserAuthenticationPromptResult(result ?? false));
        } else if (prompt
            is UserAuthenticationPrompt<
              AccountPromptResult,
              AccountPromptData
            >) {
          prompt.result(
            AccountPromptResult(
              isSame: await isSameAccount(context, provider, prompt.data),
            ),
          );
        } else {
          throw StateError('Unsupported prompt: $prompt');
        }
      });
      _logger.fine('finished launching.');
      return result;
    } on ChosenFileNotAVaultException catch (e) {
      _logger.fine('The chosen file is not a vault.');
      if (context.mounted) {
        await DialogUtils.showSimpleAlertDialog(
          context,
          loc.errorOpenFileInvalidFileStructureTitle,
          loc.cloudStorageChosenFileNotAVault(e.fileName),
          routeAppend: 'cloudStorageNotAVault',
        );
      }
      return null;
    } catch (e, stackTrace) {
      _logger.severe('Error while authenticating.', e, stackTrace);
      if (!context.mounted) {
        return null;
      }
      if (isConnectionError(e)) {
        await DialogUtils.showNoConnection(
          context,
          provider is WebDavProvider
              ? loc.noConnectionAddress
              : loc.noConnectionText(provider.nameOnScreen),
        );
        return null;
      }
      await DialogUtils.showErrorDialog(
        context,
        loc.cloudStorageAuthErrorTitle,
        loc.cloudStorageAuthErrorMessage(provider.nameOnScreen, e),
        error: e,
      );
      return null;
    }
  }
}

class _CloudStorageAuthenticationState
    extends State<CloudStorageAuthentication> {
  /// Only one sign-in at a time.
  bool _busy = false;

  Future<T> _whileBusy<T>(Future<T> Function() run) async {
    setState(() => _busy = true);
    try {
      return await run();
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _logIn({bool forceNoOpenUrl = false}) async {
    final signedIn = await _whileBusy(
      () => CloudStorageAuthentication.signIn(
        context,
        widget.provider,
        forceNoOpenUrl: forceNoOpenUrl,
      ),
    );
    // Somebody can have closed the page meanwhile.
    if (signedIn && mounted) {
      widget.onSuccess();
    }
  }

  Future<void> _chooseFile() async {
    final file = await _whileBusy(
      () => CloudStorageAuthentication.chooseFile(context, widget.provider),
    );
    if (!mounted) {
      return;
    }
    if (file != null) {
      widget.onFileChosen!(file);
    } else if (widget.provider.isAuthenticated) {
      widget.onSuccess();
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final provider = widget.provider;
    if (provider is CloudStorageFileChooser && widget.onFileChosen != null) {
      return Padding(
        padding: const EdgeInsets.all(32.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            PrimaryButton(
              icon: const Icon(AppIcons.openFile),
              onPressed: _busy ? null : _chooseFile,
              child: Text(loc.cloudStorageChooseVault),
            ),
            const SizedBox(height: 16),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Text(
                loc.cloudStorageChooseVaultCaption(provider.nameOnScreen),
                style: theme.textTheme.bodySmall,
                textAlign: TextAlign.center,
              ),
            ),
            const SizedBox(height: 16),
            LinkButton(
              onPressed: _busy ? null : _logIn,
              child: Text(loc.cloudStorageLogInWithoutChoosing),
            ),
          ],
        ),
      );
    }
    final defaultLoginWidget = PrimaryButton(
      icon: const Icon(AppIcons.signIn),
      onPressed: _busy ? null : _logIn,
      child: Text(loc.cloudStorageLogInActionLabel(provider.nameOnScreen)),
    );
    final loginWidget = provider is CloudStorageCustomLoginButtonAdapter
        ? provider.getCustomLoginWidget(
            onSuccess: widget.onSuccess,
            defaultWidget: defaultLoginWidget,
          )
        : defaultLoginWidget;
    return Padding(
      padding: const EdgeInsets.all(32.0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          loginWidget,
          const SizedBox(height: 16),
          Text(
            loc.cloudStorageLogInCaption,
            style: theme.textTheme.bodySmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          if (provider is AuthPassCloudProvider) ...[
            const SizedBox(height: 16),
            Text(
              loc.shareCodeOpen,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            TextButton.icon(
              onPressed: () {
                ShareCodeInputDialog.show(
                  context,
                  provider: provider,
                );
              },
              icon: const Icon(AppIcons.qrCodeScan),
              label: Text(loc.authPassCloudOpenWithShareCodeTooltip),
            ),
          ] else if (provider.supportsEnteringCode) ...[
            LinkButton(
              onPressed: _busy ? null : () => _logIn(forceNoOpenUrl: true),
              child: Text(
                loc.cloudStorageLogInCode,
                textScaler: const TextScaler.linear(0.75),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Waits for a sign-in in the browser, and closes itself when that is done.
class OAuthBrowserDialog extends StatefulWidget {
  const OAuthBrowserDialog({
    super.key,
    required this.providerName,
    required this.openUri,
    required this.opened,
    required this.done,
    this.onLink,
  });

  final String providerName;
  final String openUri;

  /// Whether the login page could be opened.
  final Future<bool> opened;
  final Future<void> done;

  /// Gets the links which open AuthPass, see [OAuthLinkRedirect.handleLink].
  final bool Function(Uri link)? onLink;

  /// Opens the browser. Returns null if the user cancelled, here or there.
  static Future<OAuthAnswer?> signIn(
    BuildContext context, {
    required String providerName,
    required OAuthBrowserPromptData data,
  }) async {
    final loc = AppLocalizations.of(context);
    final redirect = data.redirect;
    final answer = redirect.waitForAnswer(
      doneMessage: loc.cloudStorageBrowserLogInDone,
      failedMessage: loc.cloudStorageBrowserLogInFailed,
    );
    final opened =
        redirect.openPage(data.openUri) ?? _openBrowser(data.openUri);
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      routeSettings: const RouteSettings(name: '/dialog/oauthBrowser'),
      builder: (_) => OAuthBrowserDialog(
        providerName: providerName,
        openUri: data.openUri,
        opened: opened,
        done: answer.then((_) {}, onError: (_) {}),
        onLink: redirect is OAuthLinkRedirect ? redirect.handleLink : null,
      ),
    );
    // Without effect if there already is an answer.
    await redirect.close();
    return await answer;
  }

  /// The dialog also offers the link, so a failure is not the end.
  static Future<bool> _openBrowser(String uri) async {
    try {
      if (await DialogUtils.openUrl(uri)) {
        return true;
      }
      _logger.warning('Unable to open the login page in a browser.');
    } on Exception catch (e) {
      // Without the message, which can contain the address.
      _logger.warning('Unable to open the login page (${e.runtimeType}).');
    }
    return false;
  }

  @override
  State<OAuthBrowserDialog> createState() => _OAuthBrowserDialogState();
}

class _OAuthBrowserDialogState extends State<OAuthBrowserDialog> {
  FilePickerState? _links;

  @override
  void initState() {
    super.initState();
    widget.done.then((_) => _close());
    if (widget.onLink case final onLink?) {
      _links = context.read<FilePickerState>()..registerUriHandler(onLink);
    }
  }

  @override
  void dispose() {
    if (widget.onLink case final onLink?) {
      _links?.removeUriHandler(onLink);
    }
    super.dispose();
  }

  void _close() {
    if (!mounted) {
      return;
    }
    final route = ModalRoute.of(context);
    if (route != null && route.isActive) {
      Navigator.of(context).removeRoute(route);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final matLoc = MaterialLocalizations.of(context);
    return AlertDialog(
      title: Text(loc.cloudStorageAuthCodeDialogTitle(widget.providerName)),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FutureBuilder<bool>(
            future: widget.opened,
            builder: (_, opened) => Text(
              opened.data == false
                  ? loc.cloudStorageBrowserLogInNoBrowser
                  : loc.cloudStorageBrowserLogInMessage,
            ),
          ),
          const SizedBox(height: 24),
          const LinearProgressIndicator(),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: widget.openUri));
          },
          child: Text(loc.cloudStorageBrowserLogInCopyLink),
        ),
        TextButton(
          onPressed: _close,
          child: Text(matLoc.cancelButtonLabel),
        ),
      ],
    );
  }
}

class UrlUsernamePasswordDialog extends StatefulWidget {
  const UrlUsernamePasswordDialog({super.key, this.account});

  /// See [UrlUsernamePasswordPromptData.account].
  final StorageAccount? account;

  Future<UrlUsernamePasswordResult?> show(BuildContext context) =>
      showDialog<UrlUsernamePasswordResult>(
        context: context,
        builder: (_) => this,
      );

  @override
  _UrlUsernamePasswordDialogState createState() =>
      _UrlUsernamePasswordDialogState();
}

/// Where somebody enters the address of a server.
class WebDavAddressField extends StatelessWidget {
  const WebDavAddressField({
    super.key,
    required this.controller,
    required this.label,
    this.enabled = true,
  });

  final TextEditingController controller;
  final String label;
  final bool enabled;

  static final _urlRegex = RegExp(r'^https?://');

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return TextFormField(
      controller: controller,
      enabled: enabled,
      keyboardType: TextInputType.url,
      decoration: InputDecoration(
        labelText: label,
        helperText: loc.webDavUrlHelperText,
        hintText: nonNls('https://my.nextcloud.com/webdav'),
      ),
      autocorrect: false,
      validator:
          (SValidator.notEmpty(msg: loc.webDavUrlValidatorError) +
                  SValidator.isTrue(
                    (str) => _urlRegex.hasMatch(str!),
                    loc.webDavUrlValidatorInvalidUrlError,
                  ))
              .call,
    );
  }
}

class _UrlUsernamePasswordDialogState extends State<UrlUsernamePasswordDialog> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late final TextEditingController _url = TextEditingController(
    text: widget.account?.address,
  );
  late final TextEditingController _username = TextEditingController(
    text: widget.account?.user,
  );
  final TextEditingController _password = TextEditingController();

  void _submit() {
    if (_formKey.currentState!.validate()) {
      Navigator.of(context).pop(
        UrlUsernamePasswordResult(
          _url.text,
          _username.text,
          _password.text,
        ),
      );
    }
  }

  /// Whoever signs in again sees where, and can't change it: the vaults of this
  /// account must not lead to another one.
  List<Widget> _accountLines(AppLocalizations loc, StorageAccount account) {
    final theme = Theme.of(context);
    return [
      for (final (label, value) in [
        (loc.webDavUrlLabel, account.address),
        (loc.webDavAuthUser, account.user),
      ]) ...[
        if (value != null && value.isNotEmpty) ...[
          Text(label, style: theme.textTheme.labelMedium),
          Text(value),
          const SizedBox(height: 12),
        ],
      ],
    ];
  }

  List<Widget> _accountFields(AppLocalizations loc) => [
    WebDavAddressField(controller: _url, label: loc.webDavUrlLabel),
    TextFormField(
      controller: _username,
      keyboardType: TextInputType.emailAddress,
      decoration: InputDecoration(
        labelText: loc.webDavAuthUser,
      ),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final matLoc = MaterialLocalizations.of(context);
    final account = widget.account;
    return AlertDialog(
      title: Text(
        account == null
            ? loc.webDavSettings
            : loc.cloudStorageLogInActionLabel(account.name),
      ),
      scrollable: true,
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            if (account == null) ...[
              ..._accountFields(loc),
            ] else ...[
              ..._accountLines(loc, account),
            ],
            TextFormField(
              controller: _password,
              obscureText: true,
              autofocus: account != null,
              decoration: InputDecoration(
                labelText: loc.webDavAuthPassword,
              ),
              onFieldSubmitted: account == null ? null : (_) => _submit(),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () {
            Navigator.of(context).pop();
          },
          child: Text(matLoc.cancelButtonLabel),
        ),
        TextButton(
          onPressed: _submit,
          child: Text(matLoc.okButtonLabel),
        ),
      ],
    );
  }
}
