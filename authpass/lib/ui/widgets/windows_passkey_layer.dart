import 'dart:async';

import 'package:authpass/autofill/open_passkeys.dart';
import 'package:authpass/autofill/windows_passkeys.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:flutter/services.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// Shows what a website or app asks for through Windows.
///
/// It is above the navigator, because opening a vault replaces the pages there
/// while the request goes on.
class WindowsPasskeyLayer extends StatelessWidget {
  const WindowsPasskeyLayer({
    super.key,
    required this.passkeys,
    required this.child,
  });

  final WindowsPasskeys passkeys;
  final Widget child;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: passkeys,
    builder: (context, _) {
      final request = passkeys.request;
      final opening = request?.stage == WindowsPasskeyStage.open;
      final covered = request != null && !opening;
      return Stack(
        fit: StackFit.expand,
        children: [
          Column(
            children: [
              if (request != null && opening) ...[
                _OpenVault(passkeys, request),
              ],
              Expanded(
                key: const ValueKey('app'),
                // The request answers to the keyboard while it is there.
                child: ExcludeFocus(
                  excluding: covered,
                  child: ExcludeSemantics(excluding: covered, child: child),
                ),
              ),
            ],
          ),
          if (covered) ...[
            _Question(
              passkeys,
              request,
              key: ValueKey((request, request.step)),
            ),
          ],
        ],
      );
    },
  );
}

/// Above the page which opens the vaults.
class _OpenVault extends StatelessWidget {
  const _OpenVault(this.passkeys, this.request);

  final WindowsPasskeys passkeys;
  final WindowsPasskeyRequest request;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Material(
      color: AuthPassTheme.brandColor,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 8, 8),
        child: Row(
          children: [
            const Icon(AppIcons.passkey, color: Colors.white),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                loc.windowsPasskeyOpen(request.site),
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: Colors.white),
              ),
            ),
            TextButton(
              style: TextButton.styleFrom(foregroundColor: Colors.white),
              onPressed: passkeys.cancel,
              child: Text(loc.cancel),
            ),
          ],
        ),
      ),
    );
  }
}

class _Question extends StatefulWidget {
  const _Question(this.passkeys, this.request, {super.key});

  final WindowsPasskeys passkeys;
  final WindowsPasskeyRequest request;

  @override
  State<_Question> createState() => _QuestionState();
}

class _QuestionState extends State<_Question> {
  WindowsPasskeyRequest get _request => widget.request;

  /// This appears without a warning, so a click meant for something else must
  /// not answer.
  bool _settled = false;
  late final Timer _settling;

  @override
  void initState() {
    super.initState();
    _settling = Timer(
      const Duration(milliseconds: 500),
      () => setState(() => _settled = true),
    );
  }

  @override
  void dispose() {
    _settling.cancel();
    super.dispose();
  }

  static final _text = authPassDarkTheme.textTheme.bodyMedium!.copyWith(
    color: Colors.white,
  );

  VoidCallback? _when(VoidCallback action) => _settled ? action : null;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final passkeys = widget.passkeys;
    // White on the brand color, whatever the theme is.
    return Theme(
      data: authPassDarkTheme,
      child: CallbackShortcuts(
        bindings: {
          if (_request.stage == WindowsPasskeyStage.choose ||
              _request.stage == WindowsPasskeyStage.busy) ...{
            const SingleActivator(LogicalKeyboardKey.escape): passkeys.cancel,
          },
        },
        child: FocusScope(
          autofocus: true,
          child: Material(
            color: AuthPassTheme.brandColor,
            textStyle: _text,
            child: SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 440),
                    child: Focus(
                      autofocus: true,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ..._site(loc),
                          const SizedBox(height: 24),
                          ..._content(loc),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _site(AppLocalizations loc) => [
    const Icon(AppIcons.passkey, size: 40, color: Colors.white),
    const SizedBox(height: 12),
    Text(
      _request.isNew ? loc.passkeyNewFor : loc.chromePasskeyAsks,
      textAlign: TextAlign.center,
      style: _text.copyWith(color: Colors.white70),
    ),
    Text(
      _request.site,
      textAlign: TextAlign.center,
      style: authPassDarkTheme.textTheme.headlineSmall!.copyWith(
        color: Colors.white,
      ),
    ),
    if (_request.isNew && _request.username.isNotEmpty) ...[
      const SizedBox(height: 8),
      Text(
        _request.username,
        semanticsLabel:
            '${loc.passkeyAccount}: ${_request.username}', // NON-NLS
        textAlign: TextAlign.center,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
    ],
  ];

  List<Widget> _content(AppLocalizations loc) => switch (_request.stage) {
    WindowsPasskeyStage.open => const [],
    WindowsPasskeyStage.choose => [
      if (_request.failed) ...[
        _message(loc.windowsPasskeyCheckFailed),
        const SizedBox(height: 16),
      ],
      ...(_request.isNew ? _vaults(loc) : _passkeys(loc)),
      const SizedBox(height: 16),
      TextButton(
        onPressed: _when(widget.passkeys.openAnotherVault),
        child: Text(loc.menuItemOpenAnotherFile),
      ),
      TextButton(
        onPressed: _when(widget.passkeys.cancel),
        child: Text(loc.cancel),
      ),
    ],
    WindowsPasskeyStage.busy => [
      _progress(loc.windowsPasskeyWait),
      const SizedBox(height: 16),
      // The question of Windows Hello can hide or get lost.
      TextButton(
        onPressed: _when(widget.passkeys.cancel),
        child: Text(loc.cancel),
      ),
    ],
    WindowsPasskeyStage.saving => [_progress(loc.chromePasskeyCreateSaving)],
    WindowsPasskeyStage.problem => _problem(loc),
    WindowsPasskeyStage.savedOnly => [
      _message(loc.chromePasskeySavedOnly),
      const SizedBox(height: 16),
      _goOn(loc.close),
    ],
  };

  List<Widget> _passkeys(AppLocalizations loc) => [
    if (_request.matches.isEmpty) ...[
      _message(loc.passkeyNotFound(_request.site)),
    ] else ...[
      _message(loc.chromePasskeyChoose),
      const SizedBox(height: 8),
      for (final match in _request.matches) ...[
        _choice(
          AppIcons.user,
          title: _username(match.$2.username, match.$1, loc),
          subtitle: context
              .read<KdbxBloc>()
              .fileForKdbxFile(match.$1.file)
              .openedFile
              .name,
          answer: match,
        ),
      ],
    ],
  ];

  String _username(String username, KdbxEntry entry, AppLocalizations loc) =>
      [
            username,
            OpenPasskeys.plain(entry, KdbxKeyCommon.USER_NAME),
            OpenPasskeys.plain(entry, KdbxKeyCommon.TITLE),
          ]
          .map(OpenPasskeys.clean)
          .firstWhere(
            (text) => text.isNotEmpty,
            orElse: () => _request.site,
          );

  List<Widget> _vaults(AppLocalizations loc) => [
    if (_request.vaults.isEmpty) ...[
      _message(loc.passkeyNoDatabase),
    ] else ...[
      _message(loc.passkeyChooseDatabase),
      const SizedBox(height: 8),
      for (final vault in _request.vaults) ...[
        _choice(
          AppIcons.lock,
          title: context
              .read<KdbxBloc>()
              .fileForKdbxFile(vault)
              .openedFile
              .name,
          answer: vault,
        ),
      ],
    ],
  ];

  List<Widget> _problem(AppLocalizations loc) {
    final failed = _request.problem == NewPasskeyProblem.failed;
    return [
      _message(failed ? loc.passkeyNotSaved : loc.passkeyExists),
      const SizedBox(height: 16),
      _goOn(failed ? loc.placeTryAgain : loc.close),
      if (failed) ...[
        TextButton(
          onPressed: _when(widget.passkeys.cancel),
          child: Text(loc.cancel),
        ),
      ],
    ];
  }

  Widget _message(String text) => Text(text, textAlign: TextAlign.center);

  Widget _goOn(String text) => FilledButton(
    onPressed: _when(() => widget.passkeys.choose(true)),
    child: Text(text),
  );

  Widget _choice(
    IconData icon, {
    required String title,
    String? subtitle,
    required Object answer,
  }) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Material(
      color: Colors.white12,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        iconColor: Colors.white,
        textColor: Colors.white,
        leading: Icon(icon),
        title: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: subtitle == null ? null : Text(subtitle),
        onTap: _when(() => widget.passkeys.choose(answer)),
      ),
    ),
  );

  Widget _progress(String text) => Column(
    children: [
      const CircularProgressIndicator(color: Colors.white),
      const SizedBox(height: 16),
      _message(text),
    ],
  );
}
