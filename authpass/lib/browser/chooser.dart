import 'dart:async';

import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/screens/password_list.dart';
import 'package:authpass/ui/widgets/keyboard_handler.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/extension_methods.dart';
import 'package:authpass/utils/password_generator.dart';
import 'package:autofill_shared/credential_matcher.dart';
import 'package:autofill_shared/human_autofill_matcher.dart';
// Match the Material and theme of the app this opens in.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:kdbx/kdbx.dart';
import 'package:provider/provider.dart';

import 'pairing.dart';
import 'sample_files.dart';
import 'smoke.dart';

/// The colors of the Chrome settings, for what isn't part of the usual list.
ThemeData _chromeTheme(ThemeData theme) => theme.copyWith(
  colorScheme: ColorScheme.fromSeed(
    seedColor: AuthPassTheme.primaryColor,
    brightness: theme.brightness,
  ),
  // The dark theme sets a color that is made for its own check mark.
  checkboxTheme: const CheckboxThemeData(),
);

/// Lets a person pick the login for one request from Chrome, in the same list
/// they use in AuthPass.
///
/// The page only supplies the origin. Queries and labels never leave this
/// window, and nothing on the page can preselect or confirm a login.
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
  bool _creating = false;
  KdbxEntry? _confirming;

  /// Reached with the arrow keys or by searching. None at first, so that a
  /// stray Return fills nothing.
  KdbxEntry? _highlighted;

  /// The second half of a double-click in Chrome can land on the first login.
  bool _settled = false;
  late final Timer _settling;
  bool _remember = false;
  bool _saving = false;
  // Showing that a save failed moves the form down the list. Without a key it
  // would start over there and lose what was typed or generated.
  final _form = GlobalKey();

  Request get _request => widget.request;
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
      _creating = false;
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
    final sites = savedSites(entry).take(3).join('\n');
    return [
      if (related && _embeddedIn != null) ...[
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
        _Addresses({
          loc.chromeSavedFor: sites.isEmpty ? loc.chromeNoWebsite : sites,
          loc.chromeThisWebsite: siteLabel(_request.origin) ?? _request.origin,
        }),
        if (widget.demo.canSave(entry.file)) ...[
          const SizedBox(height: 8),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(loc.chromeRememberSite),
            value: _remember,
            onChanged: (value) => setState(() => _remember = value!),
          ),
        ],
      ],
      const SizedBox(height: 16),
      _Buttons(
        onBack: _back,
        main: FilledButton(
          key: smokeKey('once'), // NON-NLS
          onPressed: () => setState(
            () => related
                ? _request.choose(entry)
                : _request.chooseElsewhere(entry, remember: _remember),
          ),
          child: Text(_remember ? loc.chromeFillRemember : loc.chromeOnce),
        ),
      ),
    ];
  }

  Future<void> _create(Database db, String username, String password) async {
    setState(() => _saving = true);
    final entry = await widget.demo.createLogin(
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
      if (entry != null) {
        _request.choose(entry);
      }
    });
  }

  /// What to show instead of the list, if anything.
  List<Widget>? _page(AppLocalizations loc) {
    if (_request.choice.isCompleted) {
      return [
        Text(_request.waiting ? loc.chromeNextCode : loc.chromeFinishing),
      ];
    }
    if (_confirming case final entry?) {
      return _confirm(loc, entry);
    }
    if (_creating) {
      return [
        NewLogin(
          widget.demo.writable,
          key: _form,
          label: widget.demo.label,
          onSave: _saving ? null : _create,
          onBack: _saving ? null : _back,
        ),
      ];
    }
    return null;
  }

  /// Which website asks. Stays above the list, whatever is on it.
  Widget _bar(AppLocalizations loc, {required bool listing}) {
    final theme = _chromeTheme(Theme.of(context));
    final colors = theme.colorScheme;
    final question = switch (_request.step) {
      'both' => loc.chromeFillBoth, // NON-NLS
      'username' => loc.chromeFillUser, // NON-NLS
      'password' => loc.chromeFillPassword, // NON-NLS
      'code' => loc.chromeFillCode, // NON-NLS
      _ => throw StateError(_request.step),
    };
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
        if (widget.demo.saveFailed) ...[
          const SizedBox(height: 4),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.error_outline, size: 20, color: colors.error),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  loc.chromeSaveFailed,
                  style: TextStyle(color: colors.error),
                ),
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
          child: const Icon(Icons.language),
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
        // A new login would have no code to fill.
        if (listing && !_request.code && widget.demo.writable.isNotEmpty) ...[
          OutlinedButton.icon(
            onPressed: () => setState(() => _creating = true),
            icon: const Icon(Icons.add),
            label: Text(loc.chromeNewLogin),
          ),
        ],
        TextButton(
          key: smokeKey('cancel'), // NON-NLS
          // Cancelling could no longer stop the login from being saved.
          onPressed: _saving ? null : () => widget.demo.cancel(_request),
          child: Text(loc.cancel),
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
            builder: (_, constraints) => constraints.maxWidth < 560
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
                  if (page != null) ...[
                    Theme(
                      data: _chromeTheme(Theme.of(context)),
                      child: Align(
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
class _Addresses extends StatelessWidget {
  const _Addresses(this.sites);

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

/// Ends a page: back to the logins, or on with [main].
class _Buttons extends StatelessWidget {
  const _Buttons({required this.onBack, required this.main});

  final VoidCallback? onBack;
  final Widget main;

  @override
  Widget build(BuildContext context) => OverflowBar(
    alignment: MainAxisAlignment.end,
    overflowAlignment: OverflowBarAlignment.end,
    spacing: 8,
    overflowSpacing: 8,
    children: [
      TextButton(
        onPressed: onBack,
        child: Text(AppLocalizations.of(context).chromeBackToLogins),
      ),
      main,
    ],
  );
}

/// Asks for a login to save for the requesting site. [onSave] is null while
/// a save is running.
class NewLogin extends StatefulWidget {
  const NewLogin(
    this.databases, {
    required this.label,
    required this.onSave,
    required this.onBack,
    super.key,
  });

  final List<Database> databases;
  final String Function(Database) label;
  final void Function(Database db, String username, String password)? onSave;
  final VoidCallback? onBack;

  @override
  State<NewLogin> createState() => _NewLoginState();
}

class _NewLoginState extends State<NewLogin> {
  // None can be written while a save runs. Keep offering the last ones.
  late List<Database> _databases = widget.databases;
  late Database _database = _databases.first;
  final _username = TextEditingController();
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

  void _generate() {
    _password.text = PasswordGenerator.singleton().generatePassword(
      CharacterSet.alphaNumeric,
      20,
    );
    setState(() => _revealed = true);
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final save = widget.onSave;
    final ready =
        save != null &&
        isFillable(_username.text.trim()) &&
        isFillable(_password.text);
    void submit() =>
        save?.call(_database, _username.text.trim(), _password.text);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(loc.chromeNewLoginDetails),
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey('new-username'),
          controller: _username,
          autofocus: true,
          autocorrect: false,
          enableSuggestions: false,
          textInputAction: TextInputAction.next,
          decoration: InputDecoration(
            labelText: loc.fieldUserName,
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey('new-password'),
          controller: _password,
          obscureText: !_revealed,
          autocorrect: false,
          enableSuggestions: false,
          onSubmitted: ready ? (_) => submit() : null,
          decoration: InputDecoration(
            labelText: loc.fieldPassword,
            border: const OutlineInputBorder(),
            suffixIcon: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: loc.passwordPlainText,
                  isSelected: _revealed,
                  icon: const Icon(Icons.visibility_outlined),
                  selectedIcon: const Icon(Icons.visibility_off_outlined),
                  onPressed: () => setState(() => _revealed = !_revealed),
                ),
                IconButton(
                  tooltip: loc.generatePassword,
                  icon: const Icon(Icons.casino_outlined),
                  onPressed: _generate,
                ),
              ],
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
            onChanged: (value) => setState(() => _database = value!),
          ),
          const SizedBox(height: 12),
        ],
        const SizedBox(height: 4),
        _Buttons(
          onBack: widget.onBack,
          main: FilledButton(
            onPressed: ready ? submit : null,
            child: Text(loc.chromeSaveFill),
          ),
        ),
      ],
    );
  }
}
