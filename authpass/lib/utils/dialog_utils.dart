import 'dart:async';

import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx/not_enough_memory_exception.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/cloud_storage/cloud_storage_ui_auth.dart';
import 'package:authpass/cloud_storage/storage_account.dart';
import 'package:authpass/env/_base.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/screens/cloud/cloud_auth.dart';
import 'package:authpass/ui/screens/cloud/cloud_other_account.dart';
import 'package:authpass/ui/widgets/authpass_scrollbar.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/extension_methods.dart';
import 'package:authpass/utils/logging_utils.dart';
import 'package:authpass/utils/platform.dart';
import 'package:authpass/utils/public_error.dart';
import 'package:authpass/utils/secret_clipboard.dart';
import 'package:file_picker_writable/file_picker_writable.dart';
import 'package:flutter/services.dart';
import 'package:flutter_email_sender/flutter_email_sender.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:url_launcher/url_launcher_string.dart';

final _logger = Logger('authpass.dialog_utils');

/// What happens to a change which could not be saved.
enum UnsavedChange {
  /// It is still in the open vault, which can be saved again.
  kept,

  /// The open vault is like before.
  undone,

  /// Like [undone], but the stored vault may only open with the new one.
  masterPassword,
}

class DialogUtils {
  static bool _errorDialogShown = false;

  static Future<dynamic> showSimpleAlertDialog(
    BuildContext context,
    String? title,
    String? content, {
    List<Widget>? moreActions,
    bool barrierDismissible = true,
    @NonNls String routeName = '/dialog/alert/',
    @NonNls required String routeAppend,
  }) {
    final materialLoc = MaterialLocalizations.of(context);
    return showDialog<dynamic>(
      context: context,
      barrierDismissible: barrierDismissible,
      routeSettings: RouteSettings(name: routeName + routeAppend),
      builder: (context) {
        return AlertDialog(
          title: title == null ? null : Text(title),
          content: Text(content!),
          actions: <Widget>[
            ...?moreActions,
            TextButton(
              onPressed: () {
                Navigator.of(context).pop();
              },
              child: Text(materialLoc.okButtonLabel),
            ),
          ],
        );
      },
    );
  }

  /// Shows something which nobody may miss, also if the app is locked
  /// meanwhile. So [title] and [text] must be fit for the lock screen.
  ///
  /// Locking removes everything from the [navigator], and the lock screen can
  /// do that once more when it opens the list of vaults. Nobody has to have
  /// seen the dialog by then, so it comes back until somebody closes it.
  static Future<void> showUntilClosed(
    NavigatorState navigator, {
    required String title,
    required String text,
    @NonNls required String routeAppend,
  }) async {
    var isClosed = false;
    while (!isClosed && navigator.mounted) {
      await showDialog<void>(
        context: navigator.context,
        barrierDismissible: false,
        routeSettings: RouteSettings(
          name: nonNls('/dialog/alert/$routeAppend'),
        ),
        builder: (context) => PopScope<void>(
          // Not called if the dialog is only removed.
          onPopInvokedWithResult: (didPop, _) => isClosed = didPop,
          child: AlertDialog(
            title: Text(title),
            content: Text(text),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(MaterialLocalizations.of(context).okButtonLabel),
              ),
            ],
          ),
        ),
      );
    }
  }

  static Future<void> showAutofillRevocationError(
    BuildContext context,
    Object error,
  ) async {
    final loc = AppLocalizations.of(context);
    await showErrorDialog(
      context,
      loc.genericErrorDialogTitle,
      loc.genericErrorDialogBody(loc.databaseAutofill),
      error: error,
    );
  }

  /// Tells why a database could not be saved. Returns whether the user solved
  /// it, so that it makes sense to save again.
  ///
  /// [change] is what happens to whatever could not be saved.
  static Future<bool> showSaveError(
    BuildContext context,
    Object error, {
    UnsavedChange change = UnsavedChange.undone,
  }) async {
    if (error is StorageUnreachableException) {
      final loc = AppLocalizations.of(context);
      await showNoConnection(
        context,
        switch (change) {
          UnsavedChange.kept => loc.noConnectionChangesKept(error.nameOnScreen),
          UnsavedChange.undone => loc.noConnectionNotSaved(error.nameOnScreen),
          UnsavedChange.masterPassword => loc.noConnectionPassword(
            error.nameOnScreen,
          ),
        },
      );
      return false;
    }
    if (error is CloudSignInRequiredException) {
      return await _signInToSave(context);
    }
    if (error is StorageOtherAccountException) {
      return await CloudOtherAccountScreen.signIn(
        context,
        error.source,
        isSaving: true,
      );
    }
    if (error is StorageMovedException) {
      final loc = AppLocalizations.of(context);
      await showSimpleAlertDialog(
        context,
        loc.errorWhileSavingTitle,
        loc.storageMovedNotSaved(
          error.source.provider.nameOnScreen,
          loc.saveAs,
        ),
        routeAppend: 'storageMoved',
      );
      return false;
    }
    if (error is StorageAccessRequiredException) {
      return await CloudStorageAuthentication.regainAccessTo(
        context,
        error.source,
        saving: true,
      );
    }
    final loc = AppLocalizations.of(context);
    await showErrorDialog(
      context,
      loc.errorWhileSavingTitle,
      switch (error) {
        StoredFileUnreadableException(:final fileName) =>
          loc.errorWhileSavingUnreadable(fileName, loc.saveAs),
        NotEnoughMemoryException() => loc.errorWhileSavingMemory,
        _ => loc.errorWhileSavingBody(error),
      },
      error: error,
    );
    return false;
  }

  /// Tells that a storage can't be reached. Nothing is wrong with AuthPass, so
  /// there is no error to report.
  ///
  /// An error nobody caught can come here more than once, so this is only shown
  /// if there is no such message yet.
  static Future<void> showNoConnection(
    BuildContext context,
    String text,
  ) async {
    if (_noConnectionShown) {
      return;
    }
    _noConnectionShown = true;
    try {
      await showSimpleAlertDialog(
        context,
        AppLocalizations.of(context).noConnectionTitle,
        text,
        routeAppend: 'noConnection',
      );
    } finally {
      _noConnectionShown = false;
    }
  }

  static bool _noConnectionShown = false;

  /// Returns whether the user is signed in to AuthPass Cloud afterwards.
  static Future<bool> _signInToSave(BuildContext context) async {
    final loc = AppLocalizations.of(context);
    return await signInToCloud(
      context,
      title: loc.saveSignInTitle,
      content: loc.saveSignInBody,
    );
  }

  /// Asks to sign in to AuthPass Cloud after it has refused a request. Returns
  /// whether it makes sense to try again.
  static Future<bool> signInToCloud(
    BuildContext context, {
    required String title,
    required String content,
  }) async {
    final cloud = context.read<AuthPassCloudBloc>();
    final confirmed = await showConfirmDialog(
      context: context,
      params: ConfirmDialogParams(
        title: title,
        content: content,
        positiveButtonText: AppLocalizations.of(context).saveSignInButton,
      ),
    );
    if (!confirmed) {
      return false;
    }
    if (cloud.tokenStatus == TokenStatus.confirmed) {
      // The server no longer accepts it. The sign in screen would only close.
      await cloud.clearToken();
    }
    if (!context.mounted) {
      return false;
    }
    await Navigator.of(
      context,
      rootNavigator: true,
    ).push(AuthPassCloudAuthScreen.route());
    return cloud.tokenStatus == TokenStatus.confirmed;
  }

  /// Shows an error, and offers to report it. [title] and [content] can name a
  /// vault or a server. The report for the forum has neither of them, but the
  /// [reportTitle] and what [describeForEverybody] says about the [error].
  /// Without a [reportTitle], [title] has to be a fixed text.
  static Future<dynamic> showErrorDialog(
    BuildContext context,
    String? title,
    String? content, {
    required Object? error,
    String? reportTitle,
    @NonNls String? routeAppend,
  }) async {
    if (_errorDialogShown) {
      _logger.warning(
        'We already show an error dialog. do NOT show another one right away. '
        '($routeAppend)',
      );
      return;
    }
    final loc = AppLocalizations.of(context);
    try {
      _errorDialogShown = true;
      return await showSimpleAlertDialog(
        context,
        title,
        content,
        routeAppend: 'error${routeAppend?.prepend('/') ?? ''}',
        moreActions: [
          if (sendLogsSupported()) ...[
            TextButton(
              onPressed: () {
                sendLogs(
                  context,
                  errorDescription: 'title: $title\ncontent: $content',
                );
              },
              child: Text(loc.dialogSendErrorReport),
            ),
          ],
          TextButton(
            onPressed: () async {
              context.read<Analytics>().events.trackActionPressed(
                action: 'reportToForum',
              );
              final env = context.read<Env>();
              final forumUrl = errorReportUrl(
                env,
                loc,
                title: reportTitle ?? title,
                error: error,
                system: nonNls(
                  'OS: ${AuthPassPlatform.operatingSystem} '
                  '${AuthPassPlatform.operatingSystemVersion}\n'
                  'App Info: ${(await env.getAppInfo()).longString}\n'
                  'Device: ${await LoggingUtils.getDebugDeviceInfo()}',
                ),
              );
              _logger.finer('Opening the forum (${forumUrl.length}).');
              await DialogUtils.openUrl(forumUrl);
            },
            child: Text(loc.dialogReportErrorForum),
          ),
        ],
      );
    } finally {
      _errorDialogShown = false;
    }
  }

  /// Starts a post in the forum about an [error]. Everybody can read it, and
  /// the browser gets it even if nobody sends it in the end.
  @visibleForTesting
  static String errorReportUrl(
    Env env,
    AppLocalizations loc, {
    required String? title,
    required Object? error,
    required String system,
  }) {
    final description = nonNls(
      error == null ? 'none' : describeForEverybody(error),
    );
    return env.forumUrlNewTopic(
      title: nonNls('Error Dialog: ${title ?? error?.runtimeType}'),
      // The forum holds back the first post of somebody who typed nothing, so
      // ask for an answer.
      body: nonNls(
        '${loc.forumReportQuestion}\n\n\n\n'
        'title: $title\n'
        'error: $description\n'
        '$system',
      ),
      category: 11,
      tags: [nonNls('fromapp')],
    );
  }

  static Future<bool> openUrl(@NonNls String url) async {
    return await launchUrlString(url, mode: LaunchMode.externalApplication);
  }

  static Future<bool> openUri(@NonNls Uri uri) async {
    return await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  static Future<bool> showConfirmDialog({
    required BuildContext context,
    required ConfirmDialogParams params,
  }) async =>
      (await showConfirmDialogOrNull(context: context, params: params)) == true;

  /// [showConfirmDialog], except that a dialog which was never answered is
  /// `null` rather than `false`.
  ///
  /// A dialog whose route is removed - by navigation which replaces the stack
  /// it was pushed onto, say - completes without a result, which is not the
  /// user declining. Callers which have to tell those apart, because silence
  /// means "ask again" rather than "no", use this.
  static Future<bool?> showConfirmDialogOrNull({
    required BuildContext context,
    required ConfirmDialogParams params,
  }) => showDialog<bool>(
    context: context,
    routeSettings: const RouteSettings(name: '/dialog/confirm'),
    builder: (context) => ConfirmDialog(params: params),
  );

  static bool sendLogsSupported() =>
      AuthPassPlatform.isIOS || AuthPassPlatform.isAndroid;

  @NonNls
  static Future<void> sendLogs(
    BuildContext context, {
    @NonNls String errorDescription = '',
  }) async {
    final env = Provider.of<Env>(context, listen: false);
    final loggingUtil = LoggingUtils();
    final logFiles = loggingUtil.rotatingFileLoggerFiles;
    final logFileDebug = logFiles
        .map((file) => '${file.absolute.path}: ${file.statSync()}')
        .join('\n\n');
    final details = errorDescription.isEmpty
        ? ''
        : '===================\n$errorDescription';
    final email = Email(
      subject:
          'Log file for '
          '${await env.getAppInfo()} (${AuthPassPlatform.operatingSystem})',
      body:
          '\n\n\n\n$details\n'
          '====================Available Log Files:\n$logFileDebug',
      recipients: ['support@authpass.app'],
      // for now just take the current one.
      attachmentPaths: [logFiles.first.absolute.path],
    );
    await FlutterEmailSender.send(email);
  }
}

class LogViewerDialog extends StatelessWidget {
  const LogViewerDialog({super.key, this.title, this.log});

  final String? title;
  final StringBufferWrapper? log;

  @override
  Widget build(BuildContext context) {
    final matLoc = MaterialLocalizations.of(context);
    return AlertDialog(
      title: title == null ? null : Text(title!),
      insetPadding: const EdgeInsets.all(4),
      contentPadding: const EdgeInsets.all(4),
      content: AuthPassScrollbar(
        maybePrimary: true,
        builder: (context, scrollController) => SingleChildScrollView(
          controller: scrollController,
          child: AnimatedBuilder(
            animation: log!,
            builder: (context, snapshot) {
              return Text(
                log.toString(),
                textScaler: const TextScaler.linear(0.5),
              );
            },
          ),
        ),
      ),
      actions: <Widget>[
        // ...?moreActions,
        TextButton(
          onPressed: () {
            Navigator.of(context).pop();
          },
          child: Text(matLoc.okButtonLabel),
        ),
      ],
    );
  }

  Future<void> open(BuildContext context) => showDialog<void>(
    context: context,
    builder: (context) => this,
    routeSettings: const RouteSettings(name: '/dialog/log'),
  );
}

extension BuildContextError on BuildContext {
  Future<T> handleErrors<T>(String message, Future<T> Function() cb) async {
    try {
      return await cb();
    } catch (error, stackTrace) {
      _logger.severe('Error during action', error, stackTrace);
      final loc = AppLocalizations.of(this);
      await DialogUtils.showErrorDialog(
        this,
        loc.genericErrorDialogTitle,
        loc.genericErrorDialogBody(error),
        error: error,
      );
      rethrow;
    }
  }
}

class ConfirmDialogParams {
  ConfirmDialogParams({
    this.title,
    required this.content,
    this.positiveButtonText,
    this.negativeButtonText,
    this.isDestructive = false,
  });

  final String? title;
  final String content;
  final String? positiveButtonText;
  final String? negativeButtonText;

  /// Whether agreeing deletes something which can't be brought back.
  final bool isDestructive;
}

class ConfirmDialog extends StatelessWidget {
  const ConfirmDialog({super.key, required this.params});
  final ConfirmDialogParams params;

  @override
  Widget build(BuildContext context) {
    final matLoc = MaterialLocalizations.of(context);
    return AlertDialog(
      title: params.title?.let((it) => Text(it)),
      content: Text(params.content),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(params.negativeButtonText ?? matLoc.cancelButtonLabel),
        ),
        TextButton(
          style: params.isDestructive
              ? TextButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.error,
                )
              : null,
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(params.positiveButtonText ?? matLoc.okButtonLabel),
        ),
      ],
    );
  }
}

mixin DialogMixin<T> on Widget {
  String get name;

  Future<T?> show(BuildContext context) => showDialog<T>(
    context: context,
    routeSettings: RouteSettings(name: name),
    builder: (context) => this,
  );
}

class SimpleAuthCodePromptDialog extends StatefulWidget
    with DialogMixin<String> {
  const SimpleAuthCodePromptDialog({
    super.key,
    this.title,
    this.labelText,
    this.helperText,
    this.initialValue = CharConstants.empty,
  });

  final String? title;
  final String? labelText;
  final String? helperText;
  final String initialValue;

  @override
  _SimpleAuthCodePromptDialogState createState() =>
      _SimpleAuthCodePromptDialogState();

  @NonNls
  @override
  String get name => '/dialog/authCode';
}

class _SimpleAuthCodePromptDialogState
    extends State<SimpleAuthCodePromptDialog> {
  FilePickerState? _fps;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_fps == null) {
      _fps = Provider.of<FilePickerState>(context);
      _fps?.registerUriHandler(_handleUri);
      if (_fps == null) {
        _logger.warning(
          'No url handler declared. User will have to manually enter code.',
        );
      }
    }
  }

  bool _handleUri(Uri uri) {
    if (uri.queryParameters.containsKey(nonNls('state'))) {
      // Belongs to an [OAuthLinkRedirect]. The sign-ins here don't have it.
      return false;
    }
    _logger.fine('Handling the uri of a sign-in.');
    final code = uri.queryParameters[nonNls('code')];
    if (code != null && code.isNotEmpty) {
      Navigator.of(context).pop(code);
    }
    return true;
  }

  @override
  void dispose() {
    super.dispose();
    _fps?.removeUriHandler(_handleUri);
  }

  @override
  Widget build(BuildContext context) {
    return SimplePromptDialog(
      title: widget.title,
      labelText: widget.labelText,
      helperText: widget.helperText,
      initialValue: widget.initialValue,
    );
  }
}

class SimplePromptDialog extends StatefulWidget with DialogMixin<String> {
  const SimplePromptDialog({
    super.key,
    this.title,
    this.labelText,
    this.initialValue = CharConstants.empty,
    this.helperText,
    this.isSecret = false,
  });
  final String? title;
  final String? labelText;
  final String? helperText;
  final String initialValue;

  /// Whether what is typed must not show up in a preview after copying it.
  final bool isSecret;

  @Deprecated('Use [dialog.show] instead.')
  static Future<String?> showPrompt(
    BuildContext context,
    SimplePromptDialog dialog,
  ) => dialog.show(context);

  @override
  _SimplePromptDialogState createState() => _SimplePromptDialogState();

  @NonNls
  @override
  String get name => '/dialog/prompt/simple';
}

class _SimplePromptDialogState extends State<SimplePromptDialog>
    with WidgetsBindingObserver {
  TextEditingController? _controller;
  AppLifecycleState? _previousState;
  String? _previousClipboard;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialValue);
    WidgetsBinding.instance.addObserver(this);
    _readClipboard();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _readClipboard({bool setIfChanged = false}) async {
    final text = await getClipboardText();
    if (setIfChanged && text != _previousClipboard && text != null) {
      _controller!.text = text;
      _controller!.selection = TextSelection(
        baseOffset: 0,
        extentOffset: text.length,
      );
    }
    _previousClipboard = text;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    _logger.fine('lifecycle state changed to $state (was: $_previousState)');
    if (state == AppLifecycleState.resumed) {
      _readClipboard(setIfChanged: true);
    }
    _previousState = state;
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final matLoc = MaterialLocalizations.of(context);
    return AlertDialog(
      title: widget.title == null ? null : Text(widget.title!),
      content: Container(
        constraints: const BoxConstraints(minWidth: 400.0),
        child: Row(
          children: <Widget>[
            IconButton(
              tooltip: loc.promptDialogPasteActionTooltip,
              icon: const Icon(AppIcons.paste),
              onPressed: () async {
                _controller!.text =
                    await getClipboardText() ?? CharConstants.empty;
              },
            ),
            Expanded(
              child: SecretTextField(
                isSecret: widget.isSecret,
                child: TextField(
                  controller: _controller,
                  decoration: InputDecoration(
                    labelText: widget.labelText,
                    helperText: widget.helperText ?? loc.promptDialogPasteHint,
                    helperMaxLines: 2,
                  ),
                  autofocus: true,
                  onEditingComplete: () {
                    Navigator.of(context).pop(_controller!.text);
                  },
                  contextMenuBuilder: SecretTextField.contextMenu,
                ),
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
            Navigator.of(context).pop(_controller!.text);
          },
          child: Text(matLoc.okButtonLabel),
        ),
      ],
    );
  }
}

Future<String?> getClipboardText() async {
  return (await Clipboard.getData(AppConstants.contentTypeTextPlain))?.text;
}

extension BuildContextSnackBar on BuildContext {
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason> showSnackBar(
    String message,
  ) {
    ScaffoldMessenger.of(this).removeCurrentSnackBar();
    return ScaffoldMessenger.of(
      this,
    ).showSnackBar(SnackBar(content: Text(message)));
  }
}
