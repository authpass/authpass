import 'dart:async';

import 'package:authpass/autofill/login_writer.dart';
import 'package:authpass/autofill/open_passkeys.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/screens/password_list.dart';
import 'package:authpass/ui/widgets/keyboard_handler.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/extension_methods.dart';
import 'package:authpass/utils/password_generator.dart';
import 'package:authpass/utils/secret_clipboard.dart';
import 'package:autofill_shared/credential_matcher.dart';
import 'package:autofill_shared/human_autofill_matcher.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'look.dart';
import 'new_login.dart';
import 'pairing.dart';
import 'sample_files.dart';
import 'smoke.dart';
import 'typed_login.dart';

/// Lets a person pick the login for one request from Chrome, in the same list
/// they use in AuthPass.
///
/// A sign-up page can supply the username and password length limit.
/// It can never select an existing login or confirm a save.
class Chooser extends StatefulWidget {
  Chooser(this.demo, this.request) : super(key: ObjectKey(request));

  final Demo demo;
  final Request request;

  @override
  State<Chooser> createState() => _ChooserState();
}

class _ChooserState extends State<Chooser> {
  late final _picker = EntryPicker(_request.entries, matches: _matches());
  // The list starts over when it gets another one.
  late final _files = widget.demo.databases.values.toList(growable: false);

  /// Whether the form for a new login is open. It is the only page if the
  /// website asks for a new password, where no saved one belongs.
  late bool _creating = _form != null;
  KdbxEntry? _confirming;

  /// Reached with the arrow keys or by searching. None at first, so that a
  /// stray Return fills nothing.
  KdbxEntry? _highlighted;

  /// The second half of a double-click in Chrome can land on the first login.
  bool _settled = false;
  late final Timer _settling;
  bool _remember = false;
  WebsiteLink? _review;
  bool _saving = false;
  late bool _offer = _request.typed != null;
  late final _writer = widget.demo.writerFor(_request);
  late LoginAnswer _answer = _writer.check(_request.typed!.login);
  bool _undoFailed = false;
  bool _undone = false;
  bool _changed = false;
  bool _showTypedPassword = false;

  /// The system didn't confirm who is there, so nothing was saved.
  bool _refused = false;
  // Showing that a save failed moves the form down the list. Without a key it
  // would start over there and lose what was typed or generated.
  final _newLogin = GlobalKey();

  Request get _request => widget.request;
  NewLoginForm? get _form => _request.form;
  late final _matcher = HumanAutofillMatcher(frameOrigin: _request.origin);

  /// The page in Chrome's address bar, if the form comes from another address.
  String? get _embeddedIn =>
      _request.top == _request.origin ? null : _request.top;

  @override
  void initState() {
    super.initState();
    KeyboardHandler.searchInstead = _focusSearch;
    _focusSearch();
    _settling = Timer(
      const Duration(milliseconds: 500),
      () => _settled = true,
    );
  }

  void _focusSearch() {
    if (_form != null || _offer || _confirming != null) {
      // There is no list. The shortcut must not reach the one behind this.
      return;
    }
    // Wait for the list to be there, or to come back.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _picker.searchFocus.requestFocus();
      }
    });
    // Nothing else may need a new frame when the shortcut is pressed.
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void dispose() {
    // The next request can already be open.
    if (KeyboardHandler.searchInstead == _focusSearch) {
      KeyboardHandler.searchInstead = null;
    }
    _settling.cancel();
    _picker.dispose();
    // Something else in AuthPass can close this screen, such as locking all
    // files. Nobody can answer any more then. Listeners must not run now.
    final demo = widget.demo;
    final request = _request;
    scheduleMicrotask(() => demo.cancel(request));
    super.dispose();
  }

  CredentialMatchQuality? _quality(KdbxEntry entry) {
    final url = matchingUrl(_matcher, entry);
    return url == null ? null : _matcher.matchUrl(url);
  }

  /// This exact website first, then others of the same domain.
  List<KdbxEntry> _matches() {
    final exact = <KdbxEntry>[];
    final related = <KdbxEntry>[];
    for (final entry in _request.entries) {
      switch (_quality(entry)) {
        case CredentialMatchQuality.host:
          exact.add(entry);
        case null:
          break;
        default:
          related.add(entry);
      }
    }
    return [...exact, ...related];
  }

  void _select(KdbxEntry entry, EntrySelectionType type) {
    // Searching and the arrow keys only highlight.
    if (type != EntrySelectionType.activeOpen) {
      setState(() => _highlighted = entry);
      return;
    }
    if (!_settled) {
      return;
    }
    setState(() {
      if (_quality(entry) == CredentialMatchQuality.host) {
        _request.choose(entry);
      } else {
        _remember = false;
        _confirming = entry;
      }
    });
  }

  String _site(KdbxEntry entry) {
    final url = matchingUrl(_matcher, entry);
    // Never fall back to the saved text. Its query can hold a secret.
    return (url == null ? savedSites(entry).firstOrNull : siteLabel(url)) ??
        AppLocalizations.of(context).chromeNoWebsite;
  }

  void _back() {
    setState(() {
      _confirming = null;
      _creating = _refused = false;
    });
    _focusSearch();
  }

  // Another host on the same domain needs a second look. Any other site
  // could be an imitation, so put both addresses next to each other.
  List<Widget> _confirm(AppLocalizations loc, KdbxEntry entry) {
    // An entry that only holds a code can be without a user name.
    final username = entry.getString(KdbxKeyCommon.USER_NAME)?.getText();
    final name =
        (username.isNullOrEmpty() ? entry.label : username) ??
        CharConstants.empty;
    final related = _quality(entry) != null;
    final sites = savedSites(entry).take(3).join('\n'); // NON-NLS
    final embedded = related && _embeddedIn != null;
    final writable = widget.demo.canSave(entry.file);
    final canRemember = !embedded && _matcher.canRemember(entry) && writable;
    final remember = canRemember && _remember;
    final link = related || _request.code
        ? null
        : WebsiteLink.review(entry, _request.origin);
    if (_review case final review?) {
      return _reviewLink(loc, review, name, writable && review.current);
    }
    return [
      if (embedded) ...[
        // Somebody else can run the host of an embedded page, such as a help
        // desk. Say who gets the login, because Chrome shows another address.
        Text(
          loc.chromeConfirmEmbedded(
            name,
            _site(entry),
            siteLabel(_request.origin) ?? _request.origin,
          ),
        ),
      ] else if (related) ...[
        Text(loc.chromeConfirmRelated(name, _site(entry))),
      ] else ...[
        Text(loc.chromeElsewhere(name)),
        const SizedBox(height: 16),
        CompareAddresses({
          loc.chromeSavedFor: sites.isEmpty ? loc.chromeNoWebsite : sites,
          loc.chromeThisWebsite: siteLabel(_request.origin) ?? _request.origin,
        }),
        if (link != null && _request.top != null) ...[
          const SizedBox(height: 12),
          Hint(loc.browserLinkEmbedded),
        ] else if (link != null && _request.canLink && !writable) ...[
          const SizedBox(height: 12),
          Hint(loc.browserLinkUnavailable),
        ],
      ],
      if (canRemember) ...[
        const SizedBox(height: 8),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: Text(loc.chromeRememberSite),
          value: _remember,
          onChanged: (value) => setState(() => _remember = value!),
        ),
      ],
      const SizedBox(height: 16),
      _Buttons(
        onBack: _back,
        secondary: link != null && _request.canLink && writable
            ? OutlinedButton.icon(
                onPressed: () => setState(() => _review = link),
                icon: const Icon(AppIcons.link),
                label: Text(loc.browserLinkWebsite),
              )
            : null,
        main: FilledButton(
          key: smokeKey('once'), // NON-NLS
          onPressed: () => setState(
            () => related
                ? _request.choose(entry, remember: remember)
                : _request.chooseElsewhere(entry, remember: remember),
          ),
          child: Text(remember ? loc.chromeFillRemember : loc.chromeOnce),
        ),
      ),
    ];
  }

  List<Widget> _reviewLink(
    AppLocalizations loc,
    WebsiteLink link,
    String name,
    bool ready,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final demo = widget.demo;
    final db = demo.databases.entries.firstWhere(
      (db) => identical(db.value, link.entry.file),
    );
    final title = OpenPasskeys.clean(link.entry.shownTitle);
    return [
      Text(
        loc.browserLinkReview(title.isEmpty ? name : title),
        style: theme.textTheme.titleLarge,
      ),
      const SizedBox(height: 4),
      Hint(
        [
          if (title.isNotEmpty) ...[name],
          demo.label(db.key),
        ].join(' · '), // NON-NLS
      ),
      const SizedBox(height: 16),
      CompareAddresses({
        loc.browserLinkKeep: link.saved,
        loc.browserLinkAdd: link.origin,
      }),
      const SizedBox(height: 16),
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: colors.warningContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(AppIcons.warning, size: 20, color: colors.warning),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                loc.browserLinkWarning,
                style: TextStyle(color: colors.warning),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      Text(loc.browserLinkEffect),
      const SizedBox(height: 16),
      Hint(ready ? loc.browserLinkVerify : loc.browserLinkUnavailable),
      const SizedBox(height: 16),
      _Buttons(
        onBack: () => setState(() => _review = null),
        main: FilledButton.icon(
          onPressed: ready
              ? () => setState(() => _request.chooseAndLink(link))
              : null,
          icon: const Icon(AppIcons.link),
          label: Text(loc.browserLinkFill),
        ),
      ),
    ];
  }

  Future<void> _create(Database db, String username, String password) async {
    if (!_settled || _saving) {
      return;
    }
    setState(() {
      _saving = true;
      _refused = false;
    });
    final demo = widget.demo;
    final entry = await demo.createLogin(
      _request,
      db,
      username: username,
      password: password,
    );
    if (!mounted) {
      return;
    }
    setState(() {
      _saving = false;
      _refused =
          entry == null &&
          !demo.saveFailed &&
          (demo.profile?.presence.failed ?? false);
      if (entry != null) {
        _request.choose(entry);
      }
    });
  }

  Future<void> _write(
    KdbxFile file, {
    KnownLogin? update,
    bool undo = false,
  }) async {
    if (!_settled || _saving || !_offer || _request.cancelled) {
      return;
    }
    setState(() {
      _saving = true;
      _changed = _refused = _undoFailed = false;
      _showTypedPassword = false;
    });
    final login = _request.typed!.login;
    final result = await widget.demo.writeLogin<LoginAnswer>(
      _request,
      file,
      () async {
        if (undo) {
          return await _writer.undo() == null ? const LoginIsNew() : null;
        }
        if (update != null) {
          return _writer.update(login, handle: update.handle);
        }
        return _writer.save(login, vault: _writer.id(file));
      },
    );
    if (!mounted) {
      return;
    }
    setState(() {
      _saving = false;
      if (undo) {
        _undoFailed = result == null;
        _undone = !_undoFailed;
        _request.saved = !_undone;
      } else if (result == null) {
        _refused = !widget.demo.saveFailed;
      } else {
        _request.saved = result is LoginIsSaved;
        _changed = !_request.saved && result is! LoginFailed;
        _answer = result is LoginFailed || result is LoginIsRefused
            ? _writer.check(login)
            : result;
        if (result is LoginFailed || result is LoginIsRefused) {
          widget.demo.saveFailed = true;
        }
      }
    });
  }

  List<Widget> _savePage(AppLocalizations loc, BrowserLogin typed) {
    if (_saving) {
      return [Text(loc.saveLoginSaving)];
    }
    if (_undone) {
      return [Text(loc.saveLoginUndone)];
    }
    if (_answer case LoginIsSaved(:final entry)) {
      return [
        Text(loc.saveLoginSaved(entry.vault)),
        if (_undoFailed) ...[Text(loc.saveLoginUndoFailed)],
        if (_writer.savedEntry case final saved?) ...[
          TextButton(
            onPressed: () => _write(saved.file, undo: true),
            child: Text(loc.undoButtonLabel),
          ),
        ],
      ];
    }
    final login = typed.login;
    final demo = widget.demo;
    final writable = demo.writable;
    return [
      if (_changed) ...[Text(loc.saveLoginChanged)],
      if (_answer is LoginIsKnown ||
          _answer is LoginIsNew && !login.change) ...[
        // Only the proposed value from the page. Never reveal a vault
        // password or the current password of a change form here.
        SecretTextField(
          child: TextFormField(
            initialValue: login.password,
            readOnly: true,
            obscureText: !_showTypedPassword,
            contextMenuBuilder: SecretTextField.contextMenu,
            enableSuggestions: false,
            autocorrect: false,
            style: AuthPassTheme.monoStyle,
            decoration: InputDecoration(
              border: const OutlineInputBorder(),
              labelText: loc.fieldPassword,
              helperText: loc.chromeNewLoginFromPage,
              suffixIcon: IconButton(
                tooltip: loc.passwordPlainText,
                isSelected: _showTypedPassword,
                icon: const Icon(AppIcons.visible),
                selectedIcon: const Icon(AppIcons.hidden),
                onPressed: () =>
                    setState(() => _showTypedPassword = !_showTypedPassword),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
      ],
      if (_answer is LoginIsSame) ...[
        Text(loc.saveLoginSame),
      ] else if (_answer case LoginIsKnown(:final entries)) ...[
        Text(loc.browserCheckUpdate),
        for (final account in entries) ...[
          Card.outlined(
            child: ListTile(
              title: Text(
                [
                  account.title,
                  account.username,
                ].where((s) => s.isNotEmpty).join(' · '), // NON-NLS
              ),
              subtitle: Text(account.vault),
              trailing: TextButton(
                onPressed: account.problem != null
                    ? null
                    : () {
                        final file = demo.databases.values
                            .where((f) => _writer.id(f) == account.vaultId)
                            .singleOrNull;
                        if (file != null) {
                          unawaited(_write(file, update: account));
                        }
                      },
                child: Text(loc.saveLoginUpdate),
              ),
            ),
          ),
        ],
        if (entries.every((e) => e.problem != null)) ...[
          Text(loc.chromeNewLoginNoVault),
        ],
      ] else if (login.change) ...[
        Text(loc.browserChangeMissing),
      ] else if (_answer is LoginIsNew && writable.isNotEmpty) ...[
        ListTile(
          title: Text(login.username),
          subtitle: Text(loc.chromeNewLoginFromPage),
        ),
        Text(loc.saveLoginVault),
        for (final db in writable) ...[
          ListTile(
            title: Text(demo.label(db)),
            trailing: FilledButton(
              onPressed: () => _write(demo.databases[db]!),
              child: Text(loc.saveLoginStore),
            ),
          ),
        ],
      ] else ...[
        Text(loc.chromeNewLoginNoVault),
      ],
      if (demo.saveFailed) ...[
        TextButton(
          onPressed: () => copySecret(login.password),
          child: Text(loc.saveLoginCopy),
        ),
      ],
      if (typed.replace) ...[
        TextButton(
          onPressed: () {
            setState(() => _offer = false);
            _focusSearch();
          },
          child: Text(loc.browserChooseInstead),
        ),
      ],
    ];
  }

  /// What to show instead of the list, if anything.
  List<Widget>? _page(AppLocalizations loc) {
    if (_request.choice.isCompleted) {
      return [
        Text(_request.waiting ? loc.chromeNextCode : loc.chromeFinishing),
      ];
    }
    if (_offer) {
      return _savePage(loc, _request.typed!);
    }
    if (_confirming case final entry?) {
      return _confirm(loc, entry);
    }
    if (_creating) {
      final databases = widget.demo.writable;
      // None can be written during a save. The form is open by then.
      if (databases.isEmpty && _newLogin.currentState == null) {
        return [Text(loc.chromeNewLoginNoVault)];
      }
      return [
        NewLogin(
          databases,
          key: _newLogin,
          form: _form,
          recipe: context.watch<AppData>().passwordRecipe,
          label: widget.demo.label,
          saved: _savedLogin,
          onSave: _saving ? null : _create,
          onBack: _saving ? null : _back,
        ),
      ];
    }
    return null;
  }

  /// The login that is saved already for this [username], if any.
  SavedLogin? _savedLogin(String username) {
    final entry = widget.demo.savedLogin(_request, username);
    if (entry == null) {
      return null;
    }
    // Whoever protected a title doesn't want to see it everywhere.
    final title = entry.getString(KdbxKeyCommon.TITLE) is ProtectedValue
        ? CharConstants.empty
        : OpenPasskeys.clean(OpenPasskeys.plain(entry, KdbxKeyCommon.TITLE));
    return (
      title: title.isEmpty ? _site(entry) : title,
      vault: widget.demo.label(
        widget.demo.databases.entries
            .firstWhere((db) => identical(db.value, entry.file))
            .key,
      ),
    );
  }

  /// Which website asks. Stays above the list, whatever is on it.
  Widget _bar(AppLocalizations loc, {required bool listing}) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final question = switch (_request.step) {
      'both' => loc.chromeFillBoth, // NON-NLS
      'username' => loc.chromeFillUser, // NON-NLS
      'password' => loc.chromeFillPassword, // NON-NLS
      'code' => loc.chromeFillCode, // NON-NLS
      NewLoginForm.step => loc.chromeNewLoginFor,
      SaveChannel.step => _offer ? loc.saveLoginTitle : loc.chromeFillBoth,
      _ => throw StateError(_request.step),
    };
    final problem = widget.demo.saveFailed
        ? loc.chromeSaveFailed
        : _refused
        ? loc.chromeFailed
        : null;
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          question,
          style: theme.textTheme.labelLarge?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        SelectableText(
          _request.origin,
          style: theme.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        if (_embeddedIn case final top?) ...[
          Text(loc.chromeFillEmbedded(top)),
        ],
        if (listing && _picker.matches.isEmpty) ...[
          const SizedBox(height: 4),
          Text(switch (_request) {
            Request(code: false) => loc.chromeNoLogins,
            Request(entries: []) => loc.chromeNoCodes,
            _ => loc.chromeNoCodeHere,
          }),
        ],
        if (problem != null) ...[
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(AppIcons.error, size: 20, color: colors.error),
              const SizedBox(width: 8),
              Expanded(
                child: Text(problem, style: TextStyle(color: colors.error)),
              ),
            ],
          ),
        ],
      ],
    );
    final site = Row(
      children: [
        CircleAvatar(
          radius: 20,
          backgroundColor: colors.primaryContainer,
          foregroundColor: colors.onPrimaryContainer,
          // Not a padlock, which would promise that the website is safe.
          child: const Icon(AppIcons.website),
        ),
        // In line with the search field and the logins below.
        const SizedBox(width: 16),
        Expanded(child: details),
      ],
    );
    final buttons = Wrap(
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      children: [
        if (listing && _request.continuation != null) ...[
          FilledButton(
            onPressed: () {
              if (_request.continuation case final entry?) {
                _select(entry, EntrySelectionType.activeOpen);
              } else {
                setState(() {});
              }
            },
            child: Text(loc.chromeContinueLogin),
          ),
        ],
        // A new login would have no code to fill.
        if (listing &&
            !_request.code &&
            _request.typed == null &&
            widget.demo.writable.isNotEmpty) ...[
          OutlinedButton.icon(
            onPressed: () => setState(() => _creating = true),
            icon: const Icon(AppIcons.add),
            label: Text(loc.chromeNewLogin),
          ),
        ],
        TextButton(
          key: smokeKey('cancel'), // NON-NLS
          // Cancelling could no longer stop the login from being saved. It still
          // can while the system asks who is there.
          onPressed: _saving && widget.demo.writing
              ? null
              : () {
                  if (_request.saved && !_request.choice.isCompleted) {
                    _request.choice.complete(null);
                  } else {
                    widget.demo.cancel(_request);
                  }
                },
          child: Text(_request.saved || _undone ? loc.close : loc.cancel),
        ),
      ],
    );
    return Theme(
      data: theme,
      child: Material(
        color: colors.surfaceContainer,
        shape: Border(bottom: BorderSide(color: colors.outlineVariant)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: LayoutBuilder(
            builder: (_, constraints) =>
                constraints.maxWidth < 560 ||
                    (listing && _request.continuation != null)
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [site, const SizedBox(height: 8), buttons],
                  )
                : Row(
                    children: [
                      Expanded(child: site),
                      const SizedBox(width: 16),
                      buttons,
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.demo,
    builder: (context, _) {
      // Closing a file ends the request. Never build its logins again.
      if (widget.demo.locked || widget.demo.pending != _request) {
        return const Scaffold();
      }
      final loc = AppLocalizations.of(context);
      final page = _page(loc);
      return Scaffold(
        body: Column(
          children: [
            SafeArea(bottom: false, child: _bar(loc, listing: page == null)),
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // Going back returns to the same search.
                  if (_form == null && !_offer) ...[
                    Offstage(
                      offstage: page != null,
                      child: ExcludeFocus(
                        excluding: page != null,
                        child: MediaQuery.removePadding(
                          context: context,
                          removeTop: true,
                          child: KeyboardHandler(
                            systemWideShortcuts: false,
                            child: PasswordListContent(
                              appData: context.watch<AppData>(),
                              kdbxBloc: context.watch<KdbxBloc>(),
                              openedKdbxFiles: _files,
                              isAutofillSelector: false,
                              picker: _picker,
                              selectedEntry: _highlighted,
                              onEntrySelected: _select,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                  if (page != null) ...[
                    Align(
                      alignment: Alignment.topCenter,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 560),
                        child: ListView(
                          shrinkWrap: true,
                          padding: const EdgeInsets.all(24),
                          children: page,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// Addresses to compare, in the same style and on the same edge.
class CompareAddresses extends StatelessWidget {
  const CompareAddresses(this.sites);

  final Map<String, String> sites;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card.outlined(
      margin: EdgeInsets.zero,
      color: theme.colorScheme.surfaceContainerLow,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, MapEntry(:key, :value))
              in sites.entries.indexed) ...[
            if (index > 0) ...[
              const Divider(height: 1),
            ],
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    key,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  Text(
                    value,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Ends a page: back to the logins if there are any, or on with [main].
class _Buttons extends StatelessWidget {
  const _Buttons({
    required this.onBack,
    required this.main,
    this.secondary,
    this.canGoBack = true,
  });

  final VoidCallback? onBack;
  final Widget main;
  final Widget? secondary;
  final bool canGoBack;

  @override
  Widget build(BuildContext context) {
    final actions = OverflowBar(
      alignment: MainAxisAlignment.end,
      overflowAlignment: OverflowBarAlignment.end,
      spacing: 8,
      overflowSpacing: 8,
      children: [
        if (canGoBack) ...[
          TextButton(
            onPressed: onBack,
            child: Text(AppLocalizations.of(context).chromeBackToLogins),
          ),
        ],
        main,
      ],
    );
    if (secondary case final button?) {
      return Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: 8,
        runSpacing: 8,
        children: [
          button,
          IntrinsicWidth(child: actions),
        ],
      );
    }
    return actions;
  }
}

/// What to show about a login that is saved already.
typedef SavedLogin = ({String title, String vault});

/// Asks for a login to save for the requesting site. [onSave] is null while
/// a save is running.
class NewLogin extends StatefulWidget {
  const NewLogin(
    this.databases, {
    required this.form,
    required this.recipe,
    required this.label,
    required this.saved,
    required this.onSave,
    required this.onBack,
    super.key,
  });

  final List<Database> databases;

  /// Set if the website asks for a new password. There is no list to go back
  /// to then.
  final NewLoginForm? form;
  final PasswordRecipe recipe;
  final String Function(Database) label;

  /// The login that is saved already for a username, which can't be saved a
  /// second time.
  final SavedLogin? Function(String username) saved;
  final void Function(Database db, String username, String password)? onSave;
  final VoidCallback? onBack;

  @override
  State<NewLogin> createState() => _NewLoginState();
}

class _NewLoginState extends State<NewLogin> {
  // None can be written while a save runs. Keep offering the last ones.
  late List<Database> _databases = widget.databases;
  late Database _database = _databases.first;
  late final _username = TextEditingController(text: widget.form?.username);
  final _password = TextEditingController();
  bool _revealed = false;

  @override
  void didUpdateWidget(NewLogin oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.databases.isNotEmpty) {
      _databases = widget.databases;
      if (!_databases.contains(_database)) {
        _database = _databases.first;
      }
    }
  }

  @override
  void initState() {
    super.initState();
    if (widget.form != null) {
      _generate(reveal: false);
    }
    for (final field in [_username, _password]) {
      field.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  void _generate({bool reveal = true}) {
    _revealed = reveal;
    // This also rebuilds.
    _password.text = widget.recipe.generateForWebsite(
      minLength: widget.form?.minLength,
      maxLength: widget.form?.maxLength,
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final save = widget.onSave;
    final form = widget.form;
    final username = form?.username ?? _username.text.trim();
    final fromPage = form?.username != null;
    final saved = username.isEmpty || save == null
        ? null
        : widget.saved(username);
    final wrongLength = form == null
        ? null
        : form.isTooLong(_password.text)
        ? loc.chromeNewLoginTooLong(form.maxLength!)
        : form.isTooShort(_password.text)
        ? loc.chromeNewLoginTooShort(form.minLength!)
        : null;
    final ready =
        save != null &&
        saved == null &&
        wrongLength == null &&
        isFillable(username) &&
        isFillable(_password.text);
    void submit() => save?.call(_database, username, _password.text);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(loc.chromeNewLoginDetails),
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey('new-username'),
          controller: _username,
          // The website keeps the name that it has.
          readOnly: fromPage || save == null,
          autofocus: !fromPage,
          autocorrect: false,
          enableSuggestions: false,
          textInputAction: TextInputAction.next,
          decoration: InputDecoration(
            labelText: loc.fieldUserName,
            helperText: fromPage ? loc.chromeNewLoginFromPage : null,
            border: const OutlineInputBorder(),
          ),
        ),
        if (saved != null) ...[
          const SizedBox(height: 12),
          Text(loc.chromeNewLoginExists),
          const SizedBox(height: 8),
          Card.outlined(
            margin: EdgeInsets.zero,
            child: ListTile(
              leading: const Icon(AppIcons.autofill),
              title: Text(saved.title),
              subtitle: Text(saved.vault),
            ),
          ),
        ],
        const SizedBox(height: 12),
        SecretTextField(
          child: TextField(
            key: const ValueKey('new-password'),
            controller: _password,
            contextMenuBuilder: SecretTextField.contextMenu,
            readOnly: save == null,
            autofocus: fromPage,
            obscureText: !_revealed,
            style: AuthPassTheme.monoStyle,
            autocorrect: false,
            enableSuggestions: false,
            onSubmitted: ready ? (_) => submit() : null,
            decoration: InputDecoration(
              labelText: loc.fieldPassword,
              errorText: wrongLength,
              border: const OutlineInputBorder(),
              suffixIcon: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: loc.passwordPlainText,
                    isSelected: _revealed,
                    icon: const Icon(AppIcons.visible),
                    selectedIcon: const Icon(AppIcons.hidden),
                    onPressed: () => setState(() => _revealed = !_revealed),
                  ),
                  IconButton(
                    tooltip: loc.generatePassword,
                    icon: const Icon(AppIcons.generate),
                    onPressed: save == null ? null : _generate,
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (_databases.length > 1) ...[
          DropdownButtonFormField<Database>(
            // The field keeps its own value, so start over with the list.
            key: ValueKey(_databases.map((db) => db.name).join()),
            initialValue: _database,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: loc.chromeSaveTo,
              border: const OutlineInputBorder(),
            ),
            items: [
              for (final db in _databases) ...[
                DropdownMenuItem(value: db, child: Text(widget.label(db))),
              ],
            ],
            onChanged: save == null
                ? null
                : (value) => setState(() => _database = value!),
          ),
          const SizedBox(height: 12),
        ],
        const SizedBox(height: 4),
        _Buttons(
          onBack: widget.onBack,
          canGoBack: form == null,
          main: FilledButton(
            key: smokeKey('save-login'), // NON-NLS
            onPressed: ready ? submit : null,
            child: Text(loc.chromeSaveFill),
          ),
        ),
      ],
    );
  }
}
