import 'dart:convert';

import 'package:authpass/import/csv_table.dart';
import 'package:authpass_totp/otpauth.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// Where an exported file is from, as far as its column names tell.
enum ExportSource {
  bitwarden('Bitwarden'),
  lastPass('LastPass'),
  onePassword('1Password'),
  chrome('Chrome'),
  firefox('Firefox'),
  applePasswords('Apple Passwords'),
  protonPass('Proton Pass'),
  keePassXc('KeePassXC'),

  /// Written by hand or by any other app.
  other(null);

  const ExportSource(@NonNls this.displayName);

  final String? displayName;
}

/// None of the columns is known to have the passwords.
class UnknownColumnsException implements Exception {
  const UnknownColumnsException();
}

/// Has passwords, so neither this nor any of the values must be logged.
class ExportedEntry {
  const ExportedEntry({
    required this.title,
    this.username = '', // NON-NLS
    this.password = '', // NON-NLS
    this.addresses = const [],
    this.notes = '', // NON-NLS
    this.areNotesSecret = false,
    this.oneTimeCode,
    this.folder = const [],
    this.tags = const [],
    this.fields = const [],
  });

  final String title;
  final String username;
  final String password;

  /// Websites, and `androidapp://` links.
  final List<String> addresses;
  final String notes;

  /// Whether [notes] are the data of a card, for example.
  final bool areNotesSecret;

  /// An otpauth URI.
  final String? oneTimeCode;

  /// The names from the outermost folder to the innermost.
  final List<String> folder;
  final List<String> tags;

  /// Anything which has no place of its own. They are treated as secret,
  /// because nobody knows what they are.
  final List<({String name, String value})> fields;
}

/// What can be imported from a file which was exported by another app.
class PasswordExport {
  const PasswordExport({
    required this.source,
    required this.entries,
    required this.unreadableCodes,
  });

  /// Throws an [UnknownColumnsException] if there is no column for passwords.
  factory PasswordExport.of(CsvTable table) => _Reader(table).read();

  /// Takes apart what Bitwarden joins with commas.
  static List<String> splitAddresses(String text) =>
      _Reader._splitAddresses(text);

  final ExportSource source;
  final List<ExportedEntry> entries;

  /// How many one-time codes are only kept as a field, because AuthPass cannot
  /// use them.
  final int unreadableCodes;
}

/// The names of columns are always in English, and in lower case here.
class _Reader {
  _Reader(this.table)
    : columns = [
        for (final column in table.columns) ...[
          column.trim().toLowerCase(),
        ],
      ];

  final CsvTable table;
  final List<String> columns;
  int unreadableCodes = 0;

  PasswordExport read() {
    final password = _find(_passwords);
    if (password == null) {
      throw const UnknownColumnsException();
    }
    table.requireColumn(password);
    final source = _sourceOf(columns.toSet());
    final read = switch (source) {
      ExportSource.bitwarden => _bitwarden,
      ExportSource.lastPass => _lastPass,
      ExportSource.onePassword => _onePassword,
      ExportSource.chrome => _chrome,
      ExportSource.firefox => _firefox,
      ExportSource.applePasswords => _applePasswords,
      ExportSource.protonPass => _protonPass,
      ExportSource.keePassXc => _keePassXc(),
      ExportSource.other => _other(),
    };
    final entries = [
      for (final row in table.rows) ...[
        if (!CsvTable.isBlank(row)) ...[
          ?read(_Row(table.columns, columns, row)),
        ],
      ],
    ];
    if (entries.isEmpty) {
      throw const CsvException(CsvProblem.empty);
    }
    return PasswordExport(
      source: source,
      entries: entries,
      unreadableCodes: unreadableCodes,
    );
  }

  @NonNls
  static ExportSource _sourceOf(Set<String> columns) {
    bool has(Set<String> names) => columns.containsAll(names);

    if (has({'login_uri', 'login_username', 'login_password'})) {
      return ExportSource.bitwarden;
    }
    if (has({'url', 'username', 'password', 'extra', 'name', 'grouping'})) {
      return ExportSource.lastPass;
    }
    if (has({'type', 'name', 'url', 'password', 'note', 'createtime'})) {
      return ExportSource.protonPass;
    }
    if (has({'url', 'username', 'password', 'httprealm', 'guid'})) {
      return ExportSource.firefox;
    }
    if (has({'group', 'title', 'username', 'password', 'url', 'notes'})) {
      return ExportSource.keePassXc;
    }
    if (has({'title', 'url', 'username', 'password', 'archived', 'tags'})) {
      return ExportSource.onePassword;
    }
    if (_isExactly(columns, {
      'title',
      'url',
      'username',
      'password',
      'notes',
      'otpauth',
    })) {
      return ExportSource.applePasswords;
    }
    if (_isExactly(columns, {'name', 'url', 'username', 'password', 'note'}) ||
        _isExactly(columns, {'name', 'url', 'username', 'password'})) {
      return ExportSource.chrome;
    }
    return ExportSource.other;
  }

  static bool _isExactly(Set<String> columns, Set<String> names) =>
      columns.length == names.length && columns.containsAll(names);

  @NonNls
  ExportedEntry _bitwarden(_Row row) {
    // An organization has collections instead of folders. An entry can be in
    // several of them.
    final folder = row['folder'];
    final collections = row['collections'].split(',');
    return _entry(
      row,
      title: row['name'],
      username: row['login_username'],
      password: row['login_password'],
      addresses: _splitAddresses(row['login_uri']),
      notes: row['notes'],
      code: (name: 'login_totp', value: row['login_totp']),
      folder: [
        if (row['archiveddate'].isNotEmpty) ...[
          _archive,
        ],
        ..._path(folder.isEmpty ? collections.first : folder, '/'),
      ],
      tags: [
        if (row['favorite'] == '1') ...[
          _favorite,
        ],
        ...collections.skip(folder.isEmpty ? 1 : 0),
      ],
      fields: _bitwardenFields(row['fields']),
      ignored: const {'type', 'reprompt'},
    );
  }

  /// One `name: value` per line, but a value can have several lines.
  @NonNls
  static List<({String name, String value})> _bitwardenFields(String text) {
    final fields = <({String name, String value})>[];
    for (final line in const LineSplitter().convert(text)) {
      final colon = line.indexOf(': ');
      if (colon >= 0) {
        fields.add((
          name: line.substring(0, colon),
          value: line.substring(colon + 2),
        ));
      } else if (fields.isEmpty) {
        fields.add((name: '', value: line));
      } else {
        final last = fields.removeLast();
        fields.add((name: last.name, value: '${last.value}\n$line'));
      }
    }
    return fields;
  }

  @NonNls
  ExportedEntry _lastPass(_Row row) {
    // Marks a secure note.
    final isNote = row['url'] == 'http://sn';
    return _entry(
      row,
      title: row['name'],
      username: row['username'],
      password: row['password'],
      addresses: [
        // A login without an address has only the scheme.
        if (!isNote && row['url'] != 'http://') ...[
          row['url'],
        ],
      ],
      notes: row['extra'],
      // Cards and bank accounts are notes with a list of values.
      areNotesSecret: isNote && row['extra'].startsWith('NoteType:'),
      code: (name: 'totp', value: row['totp']),
      folder: _path(row['grouping'], r'\'),
      tags: [
        if (row['fav'] == '1') ...[
          _favorite,
        ],
      ],
    );
  }

  @NonNls
  ExportedEntry _onePassword(_Row row) => _entry(
    row,
    title: row['title'],
    username: row['username'],
    password: row['password'],
    addresses: [row['url']],
    notes: row['notes'],
    code: (name: 'OTPAuth', value: row['otpauth']),
    folder: [
      if (_isTrue(row['archived'])) ...[
        _archive,
      ],
    ],
    tags: [
      if (_isTrue(row['favorite'])) ...[
        _favorite,
      ],
      ...row['tags'].split(RegExp('[;,]')),
    ],
  );

  @NonNls
  static bool _isTrue(String value) =>
      value == '1' || value.toLowerCase() == 'true';

  @NonNls
  ExportedEntry _chrome(_Row row) => _entry(
    row,
    title: row['name'],
    username: row['username'],
    password: row['password'],
    addresses: [row['url']],
    notes: row['note'],
  );

  @NonNls
  ExportedEntry? _firefox(_Row row) {
    if (row['url'] == 'chrome://FirefoxAccounts') {
      // The keys of the Firefox account itself. This is no login.
      return null;
    }
    return _entry(
      row,
      username: row['username'],
      password: row['password'],
      addresses: [row['url']],
      ignored: const {
        'formactionorigin',
        'guid',
        'timecreated',
        'timelastused',
        'timepasswordchanged',
      },
    );
  }

  @NonNls
  ExportedEntry _applePasswords(_Row row) => _entry(
    row,
    title: row['title'],
    username: row['username'],
    password: row['password'],
    addresses: [row['url']],
    notes: row['notes'],
    code: (name: 'OTPAuth', value: row['otpauth']),
  );

  @NonNls
  ExportedEntry _protonPass(_Row row) {
    final username = row['username'];
    final email = row['email'];
    return _entry(
      row,
      title: row['name'],
      username: username.isEmpty ? email : username,
      password: row['password'],
      addresses: [
        // Has all of them, but older exports don't have it.
        ..._protonAddresses(row['autofillurls']) ?? _splitAddresses(row['url']),
      ],
      notes: row['note'],
      areNotesSecret: !const {'login', 'note', 'alias'}.contains(row['type']),
      code: (name: 'totp', value: row['totp']),
      folder: [row['vault']],
      fields: [
        if (username.isNotEmpty && email != username) ...[
          (name: 'Email', value: email),
        ],
      ],
      ignored: const {'type', 'url', 'createtime', 'modifytime'},
    );
  }

  /// Null unless every address in [json] can be read.
  @NonNls
  static List<String>? _protonAddresses(String json) {
    try {
      if (jsonDecode(json) case final List<Object?> values
          when values.isNotEmpty) {
        final addresses = [
          for (final value in values) ...[
            if (value case {'url': final String url}) ...[
              url,
            ],
          ],
        ];
        return addresses.length == values.length ? addresses : null;
      }
      return null;
    } on FormatException {
      return null;
    }
  }

  @NonNls
  ExportedEntry Function(_Row) _keePassXc() {
    // The first is the root group, which is the vault itself. Another app
    // with the same columns may have no root group.
    final group = columns.indexOf('group');
    final paths = [
      for (final row in table.rows) ...[
        _path(row[group], '/'),
      ],
    ];
    final hasRoot =
        {
              for (final path in paths) ...{
                path.firstOrNull,
              },
            }.length ==
            1 &&
        (columns.contains('last modified') ||
            paths.any((path) => path.length > 1));
    return (row) => _entry(
      row,
      title: row['title'],
      username: row['username'],
      password: row['password'],
      addresses: [row['url']],
      notes: row['notes'],
      code: (name: 'TOTP', value: row['totp']),
      folder: _path(row['group'], '/').skip(hasRoot ? 1 : 0).toList(),
      ignored: const {'icon', 'last modified', 'created'},
    );
  }

  @NonNls
  static const _titles = [
    'title',
    'name',
    'account',
    'site',
    'label',
    'nickname',
    'entry name',
    'display_name',
  ];
  @NonNls
  static const _usernames = [
    'username',
    'user name',
    'login_username',
    'user',
    'login',
    'login name',
    'user id',
    'email',
    'e-mail',
  ];
  @NonNls
  static const _passwords = ['password', 'login_password', 'pass'];
  @NonNls
  static const _addresses = [
    'url',
    'uri',
    'login_uri',
    'website',
    'web site',
    'site url',
    'login_urls',
    'hostname',
    'domain',
    'link',
  ];
  @NonNls
  static const _notes = ['notes', 'note', 'comments', 'comment', 'extra'];
  @NonNls
  static const _codes = [
    'otpauth',
    'totp',
    'otp',
    'login_totp',
    'otpurl',
    'otpsecret',
    'twofasecret',
    'one-time code',
    'one-time password',
  ];
  @NonNls
  static const _folders = ['folder', 'group', 'category'];

  /// The first column with one of the [names], in their order.
  int? _find(List<String> names) {
    for (final name in names) {
      final index = columns.indexOf(name);
      if (index >= 0) {
        return index;
      }
    }
    return null;
  }

  /// Finds the columns by the names which many apps use.
  @NonNls
  ExportedEntry? Function(_Row) _other() {
    final title = _find(_titles);
    final username = _find(_usernames);
    final password = _find(_passwords);
    final address = _find(_addresses);
    final notes = _find(_notes);
    final code = _find(_codes);
    final folder = _find(_folders);
    final groups = _buttercupGroups();
    return (row) {
      final type = row.peek('type');
      if ((type == 'folder' || row.peek('!type') == 'group') &&
          row.at(password).isEmpty) {
        // NordPass and Buttercup have a row for each folder.
        return null;
      }
      final group = groups[row.peek('!group_id')];
      return _entry(
        row,
        title: row.at(title),
        username: row.at(username),
        password: row.at(password),
        addresses: _splitAddresses(row.at(address)),
        notes: row.at(notes),
        code: (
          name: code == null ? '' : table.columns[code],
          value: row.at(code),
        ),
        folder: group ?? _path(row.at(folder), '/'),
        ignored: {
          '!type',
          if (group != null) ...{
            '!group_id',
            'id',
          },
          // NordPass has it for every login.
          if (type == 'password') ...{
            'type',
          },
        },
      );
    };
  }

  /// The path of each folder by its id. Only the rows of the folders have their
  /// names, and the id of the folder around them.
  @NonNls
  Map<String, List<String>> _buttercupGroups() {
    final groups = {
      for (final values in table.rows) ...{
        if (_Row(table.columns, columns, values) case final row
            when row['!type'] == 'group') ...{
          row['!group_id']: (
            name: row['!group_name'],
            parent: row['!group_parent'],
          ),
        },
      },
    };

    List<String> pathOf(String id) {
      final path = <String>[];
      // A damaged file could have a folder inside of itself.
      final seen = <String>{};
      var next = id;
      while (seen.add(next)) {
        final group = groups[next];
        if (group == null) {
          break;
        }
        path.insert(0, group.name);
        next = group.parent;
      }
      return path;
    }

    return {
      for (final id in groups.keys) ...{
        id: pathOf(id),
      },
    };
  }

  /// In bytes. Real ones have at least 10, and anything shorter is more likely
  /// a word such as `none`, which can be read as a secret, too.
  static const _minSecretLength = 10;

  /// KeePassXC and others use this tag for it.
  @NonNls
  static const _favorite = 'Favorite';
  @NonNls
  static const _archive = 'Archive';

  /// Everything in the [row] which nobody has read is kept as a field, unless
  /// it is in one of the [ignored] columns.
  @NonNls
  ExportedEntry _entry(
    _Row row, {
    String title = '',
    required String username,
    required String password,
    required List<String> addresses,
    String notes = '',
    bool areNotesSecret = false,
    ({String name, String value}) code = (name: '', value: ''),
    List<String> folder = const [],
    List<String> tags = const [],
    List<({String name, String value})> fields = const [],
    Set<String> ignored = const {},
  }) {
    final links = {
      for (final address in addresses) ...{
        if (address.trim().isNotEmpty) ...{
          _androidLink(address.trim()),
        },
      },
    }.toList();
    final name = title.trim().isEmpty
        ? _titleFrom(links, username)
        : title.trim();
    final oneTimeCode = _oneTimeCode(code.value, label: name);
    final isUnreadable = oneTimeCode == null && code.value.trim().isNotEmpty;
    if (isUnreadable) {
      unreadableCodes++;
    }
    return ExportedEntry(
      title: name,
      username: username,
      password: password,
      addresses: links,
      notes: notes,
      areNotesSecret: areNotesSecret,
      oneTimeCode: oneTimeCode,
      folder: _names(folder),
      tags: _names(tags),
      fields: [
        for (final field in [...fields, ...row.unread(ignored)]) ...[
          if (field.value.isNotEmpty) ...[
            field,
          ],
        ],
        if (isUnreadable) ...[
          code,
        ],
      ],
    );
  }

  static List<String> _names(List<String> names) => [
    for (final name in names) ...[
      if (name.trim().isNotEmpty) ...[
        name.trim(),
      ],
    ],
  ];

  static List<String> _path(String text, String separator) =>
      _names(text.split(separator));

  @NonNls
  static String _titleFrom(List<String> addresses, String username) {
    final address = addresses.firstOrNull;
    if (address == null) {
      return username.trim();
    }
    final host = Uri.tryParse(address)?.host ?? '';
    return host.isEmpty ? address : host;
  }

  /// Null if there is none, or AuthPass cannot use it. The [label] is only for
  /// a bare secret, which has none.
  @NonNls
  static String? _oneTimeCode(String value, {required String label}) {
    final text = value.trim();
    if (text.isEmpty) {
      return null;
    }
    try {
      final secret = OtpAuth.fromInput(text).secret;
      if (text.startsWith('otpauth:')) {
        return text;
      }
      return secret.length < _minSecretLength
          ? null
          : OtpAuth(secret: secret, label: label).toUri().toString();
    } on FormatException {
      // Also for counters and the codes of Steam, which work differently.
      return null;
    }
  }

  /// Chrome has `android://<signature>@<package>/` for an app.
  @NonNls
  static String _androidLink(String address) {
    final package = RegExp(
      r'^android://(?:[^/@]*@)?([A-Za-z0-9_.]+)/?$',
    ).firstMatch(address)?[1];
    return package == null ? address : 'androidapp://$package';
  }

  @NonNls
  static final _startsWithScheme = RegExp(r'^\s*[A-Za-z][A-Za-z0-9+.-]*://');
  @NonNls
  static final _isHost = RegExp(
    r'^\s*(?:[A-Za-z][A-Za-z0-9+.-]*://)?[^\s/?#,]+$',
  );

  /// Bitwarden joins them with commas, but an address can have a comma, too.
  @NonNls
  static List<String> _splitAddresses(String text) {
    final addresses = <String>[];
    for (final part in text.split(',')) {
      if (addresses.isEmpty ||
          _startsWithScheme.hasMatch(part) ||
          _isHost.hasMatch(addresses.last) && _isHost.hasMatch(part)) {
        addresses.add(part);
      } else {
        addresses.last = '${addresses.last},$part';
      }
    }
    return addresses;
  }
}

/// Remembers what was read, so that nothing else gets lost.
class _Row {
  _Row(this._originalColumns, this._columns, this._values);

  /// As they are in the file.
  final List<String> _originalColumns;
  final List<String> _columns;
  final List<String> _values;
  final _read = <int>{};

  /// Empty if there is no such column.
  @NonNls
  String operator [](String column) {
    final index = _columns.indexOf(column);
    return at(index < 0 ? null : index);
  }

  /// Like `[]`, but the value still counts as unread.
  @NonNls
  String peek(String column) {
    final index = _columns.indexOf(column);
    return index < 0 ? '' : _values[index];
  }

  @NonNls
  String at(int? index) {
    if (index == null) {
      return '';
    }
    _read.add(index);
    return _values[index];
  }

  List<({String name, String value})> unread(Set<String> ignored) => [
    for (final (index, value) in _values.indexed) ...[
      if (!_read.contains(index) && !ignored.contains(_columns[index])) ...[
        (name: _originalColumns[index], value: value),
      ],
    ],
  ];
}
