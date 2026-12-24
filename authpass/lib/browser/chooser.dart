import 'dart:async';

import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/utils/password_generator.dart';
import 'package:autofill_shared/credential_matcher.dart';
import 'package:autofill_shared/human_autofill_matcher.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';

import 'pairing.dart';
import 'sample_files.dart';
import 'smoke.dart';

enum _Page { matches, search, create }

/// Lets a person pick the login for one request from Chrome.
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
  static const _maxResults = 20;

  late final _matched = _request.entries.any((e) => _quality(e) != null);
  late final _home = _matched ? _Page.matches : _Page.search;
  late _Page _page = _home;
  KdbxEntry? _confirming;
  bool _remember = false;
  bool _saving = false;
  // Showing that a save failed moves the form down the list. Without a key it
  // would start over there and lose what was typed or generated.
  final _form = GlobalKey();
  final _query = TextEditingController();

  Request get _request => widget.request;
  late final _matcher = HumanAutofillMatcher(frameOrigin: _request.origin);

  @override
  void initState() {
    super.initState();
    _query.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  CredentialMatchQuality? _quality(KdbxEntry entry) {
    final url = matchingUrl(_matcher, entry);
    return url == null ? null : _matcher.matchUrl(url);
  }

  void _select(KdbxEntry entry) => setState(() {
    if (_quality(entry) == CredentialMatchQuality.host) {
      _request.choose(entry);
    } else {
      _remember = false;
      _confirming = entry;
    }
  });

  void _show(_Page page) => setState(() {
    _confirming = null;
    _page = page;
  });

  String _site(KdbxEntry entry) {
    final url = matchingUrl(_matcher, entry);
    // Never fall back to the saved text. Its query can hold a secret.
    return (url == null ? savedSites(entry).firstOrNull : siteLabel(url)) ??
        AppLocalizations.of(context).chromeNoWebsite;
  }

  Widget _row(KdbxEntry entry, {bool titled = false}) {
    final name = entry.getString(KdbxKeyCommon.USER_NAME)!.getText()!;
    final title = titled ? plainTitle(entry) : null;
    return ListTile(
      key: smokeKey(name),
      leading: const Icon(Icons.person_outline),
      title: Text(title ?? name),
      subtitle: Text(
        [
          if (title != null) ...[name],
          _site(entry),
          ?_request.labels[entry.file],
        ].join(' · '), // NON-NLS
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => _select(entry),
    );
  }

  List<Widget> _matches(AppLocalizations loc) {
    final exact = <KdbxEntry>[];
    final other = <KdbxEntry>[];
    for (final entry in _request.entries) {
      switch (_quality(entry)) {
        case CredentialMatchQuality.host:
          exact.add(entry);
        case null:
          break;
        default:
          other.add(entry);
      }
    }
    return [
      for (final entry in exact) ...[
        _row(entry),
      ],
      if (other.isNotEmpty) ...[
        const Divider(),
        Text(loc.chromeOtherLogins(_matcher.registrableDomain!)),
        for (final entry in other) ...[
          _row(entry),
        ],
      ],
      const Divider(),
      TextButton.icon(
        key: smokeKey('search'), // NON-NLS
        onPressed: () => _show(_Page.search),
        icon: const Icon(Icons.search),
        label: Text(loc.chromeSearch),
      ),
      ..._newLogin(loc),
    ];
  }

  List<Widget> _newLogin(AppLocalizations loc) => [
    if (widget.demo.writable.isNotEmpty) ...[
      TextButton.icon(
        key: smokeKey('create'), // NON-NLS
        onPressed: () => _show(_Page.create),
        icon: const Icon(Icons.add),
        label: Text(loc.chromeNewLogin),
      ),
    ],
  ];

  List<Widget> _search(AppLocalizations loc) {
    final terms = _query.text.toLowerCase().split(RegExp(r'\s+'))
      ..removeWhere((term) => term.isEmpty);
    final found = [
      if (terms.isNotEmpty) ...[
        for (final entry in _request.entries) ...[
          if (matchesSearch(entry, terms)) ...[
            entry,
          ],
        ],
      ],
    ];
    return [
      if (!_matched) ...[
        Text(loc.chromeNoLogins),
        const SizedBox(height: 12),
      ],
      TextField(
        key: smokeKey('query'), // NON-NLS
        controller: _query,
        autofocus: true,
        autocorrect: false,
        enableSuggestions: false,
        decoration: InputDecoration(
          prefixIcon: const Icon(Icons.search),
          labelText: loc.chromeSearch,
          helperText: loc.chromeSearchHint,
          border: const OutlineInputBorder(),
        ),
      ),
      const SizedBox(height: 8),
      for (final entry in found.take(_maxResults)) ...[
        _row(entry, titled: true),
      ],
      if (terms.isNotEmpty && found.isEmpty) ...[
        Text(loc.autofillSearchEmpty),
      ],
      if (found.length > _maxResults) ...[
        Text(loc.autofillSearchRefine),
      ],
      ..._newLogin(loc),
      if (_matched) ...[
        _back(loc),
      ],
    ];
  }

  Widget _back(AppLocalizations loc) => TextButton(
    onPressed: () => _show(_confirming == null ? _home : _page),
    child: Text(loc.chromeBackToLogins),
  );

  // Another host on the same domain needs a second look. Any other site
  // could be an imitation, so put both addresses next to each other.
  List<Widget> _confirm(AppLocalizations loc, KdbxEntry entry) {
    final name = entry.getString(KdbxKeyCommon.USER_NAME)!.getText()!;
    final related = _quality(entry) != null;
    final sites = savedSites(entry).take(3).join('\n');
    return [
      if (related) ...[
        Text(loc.chromeConfirmRelated(name, _site(entry))),
      ] else ...[
        Text(loc.chromeElsewhere(name)),
        const SizedBox(height: 12),
        Text(
          loc.chromeSavedFor,
          style: Theme.of(context).textTheme.labelMedium,
        ),
        Text(sites.isEmpty ? loc.chromeNoWebsite : sites),
        const SizedBox(height: 8),
        Text(
          loc.chromeThisWebsite,
          style: Theme.of(context).textTheme.labelMedium,
        ),
        Text(_request.origin),
        if (widget.demo.canSave(entry.file)) ...[
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(loc.chromeRememberSite),
            value: _remember,
            onChanged: (value) => setState(() => _remember = value!),
          ),
        ],
      ],
      const SizedBox(height: 12),
      FilledButton(
        key: smokeKey('once'), // NON-NLS
        onPressed: () => setState(
          () => related
              ? _request.choose(entry)
              : _request.chooseElsewhere(entry, remember: _remember),
        ),
        child: Text(_remember ? loc.chromeFillRemember : loc.chromeOnce),
      ),
      _back(loc),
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

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final question = switch (_request.step) {
      'both' => loc.chromeFillBoth, // NON-NLS
      'username' => loc.chromeFillUser, // NON-NLS
      'password' => loc.chromeFillPassword, // NON-NLS
      _ => throw StateError(_request.step),
    };
    final confirming = _confirming;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              question,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            SelectableText(_request.origin),
            const SizedBox(height: 16),
            if (widget.demo.saveFailed) ...[
              Text(
                loc.chromeSaveFailed,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
              const SizedBox(height: 12),
            ],
            if (_request.choice.isCompleted) ...[
              Text(loc.chromeFinishing),
            ] else if (confirming != null) ...[
              ..._confirm(loc, confirming),
            ] else if (_page == _Page.create) ...[
              NewLogin(
                widget.demo.writable,
                key: _form,
                label: widget.demo.label,
                onSave: _saving ? null : _create,
              ),
              if (!_saving) ...[
                _back(loc),
              ],
            ] else if (_page == _Page.search) ...[
              ..._search(loc),
            ] else ...[
              ..._matches(loc),
            ],
            TextButton(
              key: smokeKey('cancel'), // NON-NLS
              // Cancelling could no longer stop the login from being saved.
              onPressed: _saving ? null : () => widget.demo.cancel(_request),
              child: Text(loc.cancel),
            ),
          ],
        ),
      ),
    );
  }
}

/// Asks for a login to save for the requesting site. [onSave] is null while
/// a save is running.
class NewLogin extends StatefulWidget {
  const NewLogin(
    this.databases, {
    required this.label,
    required this.onSave,
    super.key,
  });

  final List<Database> databases;
  final String Function(Database) label;
  final void Function(Database db, String username, String password)? onSave;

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
        FilledButton(
          onPressed: ready ? submit : null,
          child: Text(loc.chromeSaveFill),
        ),
      ],
    );
  }
}
