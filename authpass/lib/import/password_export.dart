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
    final source = _sourceOf(columns.toSet());
    final read = switch (source) {
      ExportSource.bitwarden => _bitwarden,
      ExportSource.lastPass => _lastPass,
      ExportSource.onePassword => _onePassword,
      ExportSource.chrome => _chrome,
      ExportSource.firefox => _firefox,
      ExportSource.applePasswords => _applePasswords,
      ExportSource.protonPass => _protonPass,
      ExportSource.keePassXc => _keePassXc,
      ExportSource.other => _other(),
    };
    final entries = [
      for (final row in table.rows) ...[
        // Nothing but separators.
        if (row.any((value) => value.isNotEmpty)) ...[
          ?read(_Row(columns, row)),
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
  ExportedEntry _bitwarden(_Row row) => _entry(
    row,
    title: row['name'],
    username: row['login_username'],
    password: row['login_password'],
    addresses: _splitAddresses(row['login_uri']),
    notes: row['notes'],
    code: (name: 'login_totp', value: row['login_totp']),
    // An organization has collections instead of folders. An entry can be in
    // several of them.
    folder: [
      if (row['archiveddate'].isNotEmpty) ...[
        _archive,
      ],
      ..._path(
        row['folder'].isNotEmpty
            ? row['folder']
            : row['collections'].split(',').first,
        '/',
      ),
    ],
    tags: [
      if (row['favorite'] == '1') ...[
        _favorite,
      ],
      ...row['collections'].split(',').skip(1),
    ],
    fields: _bitwardenFields(row['fields']),
  );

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
        if (!isNote) ...[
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
    );
  }

  @NonNls
  static List<String>? _protonAddresses(String json) {
    try {
      return switch (jsonDecode(json)) {
        final List<Object?> values when values.isNotEmpty => [
          for (final value in values) ...[
            if (value case {'url': final String url}) ...[
              url,
            ],
          ],
        ],
        _ => null,
      };
    } on FormatException {
      return null;
    }
  }

  @NonNls
  ExportedEntry _keePassXc(_Row row) => _entry(
    row,
    title: row['title'],
    username: row['username'],
    password: row['password'],
    addresses: [row['url']],
    notes: row['notes'],
    code: (name: 'TOTP', value: row['totp']),
    // The first is the root group, which is the vault itself.
    folder: _path(row['group'], '/').skip(1).toList(),
  );

  @NonNls
  static const _titles = ['title', 'name', 'account', 'site'];
  @NonNls
  static const _usernames = [
    'username',
    'user name',
    'login_username',
    'user',
    'login',
    'login name',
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
    'address',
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
    'one-time code',
    'one-time password',
  ];
  @NonNls
  static const _folders = ['folder', 'group', 'category'];

  /// The first column with one of these names is used. All others are kept as
  /// fields, so nothing of the file is lost.
  @NonNls
  ExportedEntry Function(_Row) _other() {
    int? find(List<String> names) {
      for (final name in names) {
        final index = columns.indexOf(name);
        if (index >= 0) {
          return index;
        }
      }
      return null;
    }

    final title = find(_titles);
    final username = find(_usernames);
    final password = find(_passwords);
    final address = find(_addresses);
    final notes = find(_notes);
    final code = find(_codes);
    final folder = find(_folders);
    if (password == null) {
      throw const UnknownColumnsException();
    }
    final used = {title, username, password, address, notes, code, folder};
    return (row) {
      String value(int? index) => index == null ? '' : row.values[index];

      return _entry(
        row,
        title: value(title),
        username: value(username),
        password: value(password),
        addresses: _splitAddresses(value(address)),
        notes: value(notes),
        code: (
          name: code == null ? '' : table.columns[code],
          value: value(code),
        ),
        folder: _path(value(folder), '/'),
        fields: [
          for (final (index, column) in table.columns.indexed) ...[
            if (!used.contains(index)) ...[
              (name: column, value: value(index)),
            ],
          ],
        ],
      );
    };
  }

  /// KeePassXC and others use this tag for it.
  @NonNls
  static const _favorite = 'Favorite';
  @NonNls
  static const _archive = 'Archive';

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
        for (final field in fields) ...[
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
      final uri = Uri.tryParse(text);
      if (uri != null && uri.hasScheme) {
        // Neither counters nor the codes of Steam work like the others.
        if (uri.scheme != 'otpauth' || uri.host != 'totp') {
          return null;
        }
        OtpAuth.parse(text);
        return text;
      }
      final secret = OtpAuth.fromInput(text).secret;
      return OtpAuth(secret: secret, label: label).toUri().toString();
    } on FormatException {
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

class _Row {
  const _Row(this._columns, this.values);

  final List<String> _columns;
  final List<String> values;

  /// Empty if there is no such column.
  @NonNls
  String operator [](String column) {
    final index = _columns.indexOf(column);
    return index < 0 ? '' : values[index];
  }
}
