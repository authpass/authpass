import 'dart:async';

import 'package:authpass/autofill/open_passkeys.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:material_ui/material_ui.dart';

import 'chooser.dart';
import 'pairing.dart';
import 'passkeys.dart';
import 'smoke.dart';

/// Asks which passkey a website in Chrome gets.
///
/// Says nothing about the vaults until the person chose AuthPass, and nothing
/// on the page can press a button here.
class PasskeyScreen extends StatefulWidget {
  PasskeyScreen(this.demo, this.prompt) : super(key: ObjectKey(prompt));

  final Demo demo;
  final PasskeyPrompt prompt;

  @override
  State<PasskeyScreen> createState() => _PasskeyScreenState();
}

class _PasskeyScreenState extends State<PasskeyScreen> {
  PasskeyPrompt get _prompt => widget.prompt;
  PasskeyMatch? _looking;

  /// A click meant for the page, or for what was here before, must not answer.
  bool _settled = false;
  Timer? _settling;

  @override
  void initState() {
    super.initState();
    _prompt.stage.addListener(_restart);
    _settle();
  }

  void _restart() {
    // The matches are new ones after a failed check.
    _looking = null;
    _settle();
  }

  void _settle() {
    _settling?.cancel();
    _settled = false;
    _settling = Timer(
      const Duration(milliseconds: 500),
      () => setState(() => _settled = true),
    );
  }

  @override
  void dispose() {
    _settling?.cancel();
    _prompt.stage.removeListener(_restart);
    // Something else in AuthPass can close this screen. Nobody can answer any
    // more then. Listeners must not run now.
    final demo = widget.demo;
    final prompt = _prompt;
    if (prompt is NewPasskeyPrompt &&
        prompt.stage.value == PasskeyStage.saving) {
      prompt.leave();
    } else if (!demo.requestedUnlock) {
      // Otherwise it comes back once the vaults are unlocked.
      scheduleMicrotask(() => demo.cancel(prompt));
    }
    super.dispose();
  }

  /// Null while it is too early to press a button.
  VoidCallback? _when(VoidCallback action) => _settled ? action : null;

  void _pick(PasskeySignIn prompt, PasskeyMatch match) {
    if (match.needsLook) {
      setState(() => _looking = match);
      _settle();
    } else {
      prompt.pick(match);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.demo, _prompt.stage]),
    builder: (context, _) {
      if (widget.demo.pending != _prompt) {
        return const Scaffold();
      }
      final loc = AppLocalizations.of(context);
      final stage = _prompt.stage.value;
      return Scaffold(
        body: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.all(24),
                children: [
                  _site(loc),
                  const SizedBox(height: 24),
                  if (_prompt.failed && stage != PasskeyStage.busy) ...[
                    _failure(loc),
                    const SizedBox(height: 16),
                  ],
                  ...switch (stage) {
                    PasskeyStage.offer => _offer(loc),
                    PasskeyStage.busy => [
                      Text(loc.chromeFinishing),
                      const SizedBox(height: 16),
                      _buttons([_cancel(loc)]),
                    ],
                    _ => switch (_prompt) {
                      final PasskeySignIn prompt when _looking != null => _look(
                        loc,
                        prompt,
                        _looking!,
                      ),
                      final PasskeySignIn prompt => _choose(loc, prompt),
                      final NewPasskeyPrompt prompt => _new(loc, prompt, stage),
                    },
                  },
                ],
              ),
            ),
          ),
        ),
      );
    },
  );

  Widget _site(AppLocalizations loc) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Row(
      children: [
        CircleAvatar(
          radius: 20,
          backgroundColor: colors.primaryContainer,
          foregroundColor: colors.onPrimaryContainer,
          child: const Icon(AppIcons.passkey),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                switch (_prompt) {
                  PasskeySignIn() => loc.chromePasskeyAsks,
                  NewPasskeyPrompt() => loc.chromePasskeyCreate,
                },
                style: theme.textTheme.labelLarge?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              SelectableText(
                _prompt.site.origin,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (_prompt.site.rpId != _prompt.site.host) ...[
                Text(loc.chromePasskeyFor(_prompt.site.rpId)),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _failure(AppLocalizations loc) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      children: [
        Icon(AppIcons.error, size: 20, color: colors.error),
        const SizedBox(width: 8),
        Expanded(
          child: Text(loc.chromeFailed, style: TextStyle(color: colors.error)),
        ),
      ],
    );
  }

  Widget _buttons(List<Widget> children) => OverflowBar(
    alignment: MainAxisAlignment.end,
    overflowAlignment: OverflowBarAlignment.end,
    spacing: 8,
    overflowSpacing: 8,
    children: children,
  );

  Widget _cancel(AppLocalizations loc) => TextButton(
    key: smokeKey('cancel'), // NON-NLS
    onPressed: () => widget.demo.cancel(_prompt),
    child: Text(loc.cancel),
  );

  Widget _other(AppLocalizations loc) => OutlinedButton(
    key: smokeKey('passkey-other'), // NON-NLS
    onPressed: _when(() => _prompt.useOwner(PasskeyOwner.chrome)),
    child: Text(
      switch (_prompt) {
        PasskeySignIn() => loc.chromePasskeyOther,
        NewPasskeyPrompt() => loc.chromePasskeyCreateOther,
      },
    ),
  );

  List<Widget> _offer(AppLocalizations loc) => [
    Text(
      switch (_prompt) {
        PasskeySignIn() => loc.chromePasskeyOffer,
        NewPasskeyPrompt(:final username) when username.isNotEmpty =>
          loc.chromePasskeyCreateOffer(username),
        NewPasskeyPrompt() => loc.chromePasskeyCreateOffer(_prompt.site.rpId),
      },
    ),
    const SizedBox(height: 24),
    _buttons([
      _cancel(loc),
      _other(loc),
      FilledButton(
        key: smokeKey('passkey-use'), // NON-NLS
        onPressed: _when(() => _prompt.useOwner(PasskeyOwner.authPass)),
        child: Text(loc.chromePasskeyUse),
      ),
    ]),
    const SizedBox(height: 8),
    Align(
      alignment: AlignmentDirectional.centerEnd,
      child: TextButton(
        key: smokeKey('passkey-always'), // NON-NLS
        onPressed: _when(() => _prompt.useOwner(PasskeyOwner.alwaysChrome)),
        child: Text(loc.chromePasskeyAlways),
      ),
    ),
  ];

  List<Widget> _choose(AppLocalizations loc, PasskeySignIn prompt) => [
    if (prompt.matches.isEmpty) ...[
      Text(loc.chromePasskeyNone),
    ] else ...[
      Text(loc.chromePasskeyChoose),
      const SizedBox(height: 8),
      for (final (index, match) in prompt.matches.indexed) ...[
        ListTile(
          key: smokeKey('passkey-$index'), // NON-NLS
          contentPadding: EdgeInsets.zero,
          leading: const Icon(AppIcons.user),
          title: Text(match.label),
          subtitle: switch ([
            if (match.title != match.label) ...[match.title],
            if (match.createdOn case final host?) ...[
              loc.chromePasskeyCreatedOn(host),
            ],
          ].where((line) => line.isNotEmpty)) {
            Iterable(isEmpty: true) => null,
            final lines => Text(lines.join('\n')), // NON-NLS
          },
          onTap: _when(() => _pick(prompt, match)),
        ),
      ],
    ],
    const SizedBox(height: 24),
    _buttons([_cancel(loc), _other(loc)]),
  ];

  /// A passkey of the whole domain, which one of its hosts asks for. Somebody
  /// else can run that host, so put both addresses next to each other.
  List<Widget> _look(
    AppLocalizations loc,
    PasskeySignIn prompt,
    PasskeyMatch match,
  ) => [
    Text(loc.chromePasskeyLook(match.label)),
    const SizedBox(height: 16),
    CompareAddresses({
      loc.chromePasskeyBelongsTo: match.createdOn ?? match.passkey.relyingParty,
      loc.chromeThisWebsite: _prompt.site.host,
    }),
    const SizedBox(height: 24),
    _buttons([
      TextButton(
        onPressed: () => setState(() => _looking = null),
        child: Text(loc.chromeBackToLogins),
      ),
      FilledButton(
        key: smokeKey('passkey-look'), // NON-NLS
        onPressed: _when(() => prompt.pick(match, seen: true)),
        child: Text(loc.chromePasskeySignIn),
      ),
    ]),
  ];

  /// The rest of the way to a new passkey.
  List<Widget> _new(
    AppLocalizations loc,
    NewPasskeyPrompt prompt,
    PasskeyStage stage,
  ) => switch (stage) {
    PasskeyStage.look => [
      Text(loc.chromePasskeyCreateLook(prompt.site.rpId)),
      const SizedBox(height: 16),
      CompareAddresses({
        loc.chromePasskeyBelongsTo: prompt.site.rpId,
        loc.chromeThisWebsite: prompt.site.host,
      }),
      const SizedBox(height: 24),
      _buttons([
        _cancel(loc),
        _other(loc),
        FilledButton(
          key: smokeKey('passkey-look'), // NON-NLS
          onPressed: _when(prompt.confirm),
          child: Text(loc.chromePasskeyCreate),
        ),
      ]),
    ],
    PasskeyStage.saving => [
      Row(
        children: [
          const SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 16),
          Expanded(child: Text(loc.chromePasskeyCreateSaving)),
        ],
      ),
      const SizedBox(height: 16),
      _buttons([
        // Saving goes on, and the website still gets its answer.
        TextButton(
          onPressed: _when(() => Navigator.of(context).pop()),
          child: Text(loc.chromePasskeyCreateHide),
        ),
      ]),
    ],
    PasskeyStage.problem => [
      Text(
        prompt.problem == NewPasskeyProblem.failed
            ? loc.chromePasskeyCreateFailed
            : loc.chromePasskeyCreateExists,
      ),
      const SizedBox(height: 24),
      _buttons([
        if (prompt.problem == NewPasskeyProblem.failed) ...[
          _cancel(loc),
          _other(loc),
          FilledButton(
            key: smokeKey('passkey-problem'), // NON-NLS
            onPressed: _when(prompt.confirm),
            child: Text(loc.placeTryAgain),
          ),
        ] else ...[
          _other(loc),
          FilledButton(
            key: smokeKey('passkey-problem'), // NON-NLS
            onPressed: _when(prompt.confirm),
            child: Text(loc.close),
          ),
        ],
      ]),
    ],
    _ => [
      if (prompt.vaults.isEmpty) ...[
        Text(loc.chromePasskeyCreateNoVault),
      ] else ...[
        Text(loc.chromePasskeyCreateVault),
        const SizedBox(height: 8),
        for (final (index, vault) in prompt.vaults.indexed) ...[
          ListTile(
            key: smokeKey('passkey-$index'), // NON-NLS
            contentPadding: EdgeInsets.zero,
            leading: const Icon(AppIcons.lock),
            title: Text(widget.demo.label(vault)),
            onTap: _when(() => prompt.save(vault)),
          ),
        ],
      ],
      const SizedBox(height: 24),
      _buttons([_cancel(loc), _other(loc)]),
    ],
  };
}
