import 'dart:async';

import 'package:authpass/cloud_storage/authpasscloud/authpass_cloud_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_ui_adapt.dart';
import 'package:authpass/cloud_storage/cloud_storage_ui_authpass_cloud.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/screens/cloud/cloud_auth.dart';
import 'package:authpass/ui/widgets/link_button.dart';
import 'package:authpass/ui/widgets/primary_button.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:flutter/services.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:simple_form_field_validator/simple_form_field_validator.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

final _logger = Logger('cloud_storage_ui_auth');

class CloudStorageAuthentication extends StatefulWidget {
  const CloudStorageAuthentication({
    super.key,
    required this.provider,
    required this.onSuccess,
  });

  final CloudStorageProvider provider;
  final void Function() onSuccess;

  @override
  State<CloudStorageAuthentication> createState() =>
      _CloudStorageAuthenticationState();

  /// Returns whether the user is signed in now. Shows errors itself.
  static Future<bool> signIn(
    BuildContext context,
    CloudStorageProvider provider, {
    bool forceNoOpenUrl = false,
  }) async {
    final loc = AppLocalizations.of(context);
    try {
      final auth = await provider.startAuth((final prompt) async {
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
            title: loc.cloudStorageAuthCodeDialogTitle(provider.displayName),
            labelText: loc.cloudStorageAuthCodeLabel,
          ).show(context);
          prompt.result(OAuthTokenResult(code));
        } else if (prompt
            is UserAuthenticationPrompt<
              OAuthTokenResult,
              OAuthBrowserPromptData
            >) {
          final code = await OAuthBrowserDialog.signIn(
            context,
            providerName: provider.displayName,
            data: prompt.data,
          );
          prompt.result(OAuthTokenResult(code));
        } else if (prompt
            is UserAuthenticationPrompt<
              UrlUsernamePasswordResult,
              UrlUsernamePasswordPromptData
            >) {
          final result = await UrlUsernamePasswordDialog().show(context);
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
        } else {
          throw StateError('Unsupported prompt: $prompt');
        }
      });
      _logger.fine('finished launching. $auth');
      return auth;
    } catch (e, stackTrace) {
      _logger.severe('Error while authenticating.', e, stackTrace);
      if (!context.mounted) {
        return false;
      }
      await DialogUtils.showErrorDialog(
        context,
        loc.cloudStorageAuthErrorTitle,
        loc.cloudStorageAuthErrorMessage(provider.displayName, e),
      );
      return false;
    }
  }
}

class _CloudStorageAuthenticationState
    extends State<CloudStorageAuthentication> {
  /// Only one sign-in at a time.
  bool _busy = false;

  Future<void> _logIn({bool forceNoOpenUrl = false}) async {
    setState(() => _busy = true);
    var signedIn = false;
    try {
      signedIn = await CloudStorageAuthentication.signIn(
        context,
        widget.provider,
        forceNoOpenUrl: forceNoOpenUrl,
      );
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
    if (signedIn) {
      widget.onSuccess();
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final provider = widget.provider;
    final defaultLoginWidget = PrimaryButton(
      icon: const Icon(AppIcons.signIn),
      onPressed: _busy ? null : _logIn,
      child: Text(loc.cloudStorageLogInActionLabel(provider.displayName)),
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
  });

  final String providerName;
  final String openUri;

  /// Whether the login page could be opened.
  final Future<bool> opened;
  final Future<void> done;

  /// Opens the browser. Returns null if the user cancelled, here or there.
  static Future<String?> signIn(
    BuildContext context, {
    required String providerName,
    required OAuthBrowserPromptData data,
  }) async {
    final loc = AppLocalizations.of(context);
    final code = data.redirect.waitForCode(
      doneMessage: loc.cloudStorageBrowserLogInDone,
      failedMessage: loc.cloudStorageBrowserLogInFailed,
    );
    final opened = _openBrowser(data.openUri);
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      routeSettings: const RouteSettings(name: '/dialog/oauthBrowser'),
      builder: (_) => OAuthBrowserDialog(
        providerName: providerName,
        openUri: data.openUri,
        opened: opened,
        done: code.then((_) {}, onError: (_) {}),
      ),
    );
    // Without effect if there already is a code.
    await data.redirect.close();
    return await code;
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
  @override
  void initState() {
    super.initState();
    widget.done.then((_) => _close());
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
  Future<UrlUsernamePasswordResult?> show(BuildContext context) =>
      showDialog<UrlUsernamePasswordResult>(
        context: context,
        builder: (_) => this,
      );

  @override
  _UrlUsernamePasswordDialogState createState() =>
      _UrlUsernamePasswordDialogState();
}

final _urlRegex = RegExp(r'^https?://');

class _UrlUsernamePasswordDialogState extends State<UrlUsernamePasswordDialog> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _url = TextEditingController();
  final TextEditingController _username = TextEditingController();
  final TextEditingController _password = TextEditingController();

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final matLoc = MaterialLocalizations.of(context);
    return AlertDialog(
      title: Text(loc.webDavSettings),
      scrollable: true,
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            TextFormField(
              controller: _url,
              keyboardType: TextInputType.url,
              decoration: InputDecoration(
                labelText: loc.webDavUrlLabel,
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
            ),
            TextFormField(
              controller: _username,
              keyboardType: TextInputType.emailAddress,
              decoration: InputDecoration(
                labelText: loc.webDavAuthUser,
              ),
            ),
            TextFormField(
              controller: _password,
              obscureText: true,
              decoration: InputDecoration(
                labelText: loc.webDavAuthPassword,
              ),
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
          onPressed: () {
            if (_formKey.currentState!.validate()) {
              Navigator.of(context).pop(
                UrlUsernamePasswordResult(
                  _url.text,
                  _username.text,
                  _password.text,
                ),
              );
            }
          },
          child: Text(matLoc.okButtonLabel),
        ),
      ],
    );
  }
}
