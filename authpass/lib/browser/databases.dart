import 'dart:async';

import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';

import 'look.dart';
import 'open_files.dart';
import 'pairing.dart';
import 'sample_files.dart';

/// Every open database and every one paired with Chrome. Shows where AutoFill
/// offers its logins, and what is missing where it doesn't.
class DatabaseList extends StatefulWidget {
  const DatabaseList(
    this.files, {
    required this.demo,
    required this.safari,
    super.key,
  });

  final OpenFiles files;

  /// Null where Chrome can't be connected.
  final Demo? demo;

  /// Whether macOS offers logins from AuthPass. Null where it can't.
  final bool? safari;

  @override
  State<DatabaseList> createState() => _DatabaseListState();
}

class _DatabaseListState extends State<DatabaseList> {
  /// Files whose switch is still being applied.
  final _switching = <String>{};

  /// The next row moves up to the button that removed one. The second half of
  /// a double-click must not remove that as well.
  Timer? _settling;

  @override
  void dispose() {
    _settling?.cancel();
    super.dispose();
  }

  /// The databases Chrome may use. None while the pairing is broken, which
  /// only a reset can change.
  Set<Database> get _scope => switch (widget.demo) {
    Demo(storageError: false, profile: final profile?) => profile.scope,
    _ => const {},
  };

  /// Whether AutoFill could offer [file] anywhere. Safari and other apps need
  /// KDBX 4. The settings of the database use the same rule.
  bool _usable(KdbxOpenedFile file) =>
      widget.demo != null || file.kdbxFile.header.version >= KdbxVersion.V4;

  Future<void> _switch(KdbxOpenedFile file, bool enabled) async {
    final uuid = file.openedFile.uuid;
    // A disabled switch would lose the keyboard focus.
    if (!_switching.add(uuid)) {
      return;
    }
    try {
      await widget.files.bloc.updateOpenedFile(
        file,
        (b) => b.autofillEnabled = enabled,
      );
    } on AutofillRevocationException {
      if (mounted) {
        final loc = AppLocalizations.of(context);
        unawaited(
          showDialog<void>(
            context: context,
            builder: (context) => AlertDialog(
              scrollable: true,
              title: Text(loc.genericErrorDialogTitle),
              content: Text(loc.genericErrorDialogBody(loc.databaseAutofill)),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(MaterialLocalizations.of(context).okButtonLabel),
                ),
              ],
            ),
          ),
        );
      }
    } finally {
      _switching.remove(uuid);
    }
  }

  Future<void> _remove(Demo demo, Database db) async {
    if (_settling?.isActive ?? false) {
      return;
    }
    final profile = demo.profile;
    if (profile?.scope.length == 1) {
      final loc = AppLocalizations.of(context);
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: Text(loc.chromeRemoveLastTitle),
          content: Text(loc.chromeRemoveLastDetails(demo.label(db))),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(loc.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(loc.chromeDisconnect),
            ),
          ],
        ),
      );
      if (confirmed != true || demo.profile != profile) {
        return;
      }
    }
    _settling = Timer(const Duration(milliseconds: 500), () {});
    await demo.remove(db);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    // Nothing can be added while an approval is open.
    listenable: Listenable.merge([widget.demo?.profile?.presence]),
    builder: (context, _) => _list(context),
  );

  Widget _list(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final files = widget.files;
    final presence = widget.demo?.profile?.presence;
    final opened = files.opened(_scope);
    final rows = [
      for (final MapEntry(key: db, value: found)
          in files.find(_scope).entries) ...[
        _row(db, found.state, opened[db], paired: true),
      ],
      for (final MapEntry(key: db, value: state)
          in files.others(_scope).entries) ...[
        _row(db, state, files.opened({db})[db], paired: false),
      ],
    ];
    if (rows.isEmpty) {
      return const SizedBox.shrink();
    }
    return SettingsCard(
      children: [
        Padding(
          padding: cardPadding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text(
                  loc.autofillDatabases,
                  style: theme.textTheme.titleMedium,
                ),
              ),
              Hint(loc.autofillDatabasesInfo),
              if (presence != null && presence.failed && presence.adding) ...[
                const SizedBox(height: 12),
                Notice(loc.chromeFailed, error: true),
              ],
            ],
          ),
        ),
        ...rows,
      ],
    );
  }

  Widget _row(
    Database db,
    DatabaseState state,
    KdbxOpenedFile? file, {
    required bool paired,
  }) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final demo = widget.demo;
    final name = widget.files.label(db, _scope);
    final remove = TextButton(
      onPressed: demo == null || demo.saving
          ? null
          : () => unawaited(_remove(demo, db)),
      child: Text(
        loc.chromeRemoveDatabase,
        semanticsLabel: loc.chromeRemoveDatabaseNamed(name),
      ),
    );
    final add = OutlinedButton(
      onPressed:
          demo != null &&
              state == DatabaseState.ready &&
              demo.configured &&
              demo.canChangeDatabases
          ? () => unawaited(demo.add(db))
          : null,
      child: Text(
        loc.chromeAddDatabase,
        semanticsLabel: loc.chromeAddDatabaseNamed(name),
      ),
    );
    final title = Text(name, style: theme.textTheme.bodyLarge);
    final padding = cardPadding.copyWith(top: 0, bottom: 0);
    return Column(
      key: ValueKey((paired, db)),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (file == null || !_usable(file)) ...[
          Padding(padding: cardPadding.copyWith(bottom: 4), child: title),
        ] else ...[
          SwitchListTile(
            contentPadding: padding,
            title: title,
            value: state != DatabaseState.disabled,
            onChanged: (enabled) => unawaited(_switch(file, enabled)),
          ),
        ],
        for (final line in _lines(
          db,
          state,
          file,
          remove: paired ? remove : null,
          add: add,
        )) ...[
          Padding(padding: padding.copyWith(bottom: 12), child: line),
        ],
      ],
    );
  }

  /// One line for each place that fills. [remove] is null if Chrome may not
  /// use [db].
  List<Widget> _lines(
    Database db,
    DatabaseState state,
    KdbxOpenedFile? file, {
    required Widget? remove,
    required Widget add,
  }) {
    final loc = AppLocalizations.of(context);
    if (file != null && !_usable(file)) {
      return [_Line(AppIcons.upgrade, _safari(loc.autofillNeedsKdbx4))];
    }
    if (state == DatabaseState.disabled) {
      return [
        _Line(AppIcons.autofillOff, loc.autofillDatabaseOff, action: remove),
      ];
    }
    final safari = widget.safari;
    return [
      if (safari != null) ...[
        if (!safari) ...[
          _Line(AppIcons.autofillOff, _safari(loc.autofillSystemOff)),
        ] else if (file == null) ...[
          // Say nothing. Safari can still fill from the encrypted copy after
          // AuthPass was locked or restarted, but not after the database was
          // closed. The pairing doesn't tell which copy belongs to it.
        ] else if (file.kdbxFile.header.version < KdbxVersion.V4) ...[
          _Line(AppIcons.upgrade, _safari(loc.autofillNeedsKdbx4)),
        ] else ...[
          _Line(
            AppIcons.checkCircle,
            _safari(loc.autofillReady),
            good: true,
          ),
        ],
      ],
      if (remove != null) ...[
        switch (state) {
          DatabaseState.ready => _Line(
            AppIcons.checkCircle,
            _chrome(loc.autofillReady),
            good: true,
            action: remove,
          ),
          DatabaseState.unsaved => _Line(
            AppIcons.edit,
            _chrome(loc.chromeDatabaseUnsaved),
            action: remove,
          ),
          DatabaseState.unlocated => _Line(
            AppIcons.cloudOff,
            _chrome(loc.chromeDatabaseUnlocated),
            action: remove,
          ),
          _ => _Line(
            AppIcons.lock,
            _chrome(
              db.named ? loc.autofillClosed : loc.chromeDatabaseNameless,
            ),
            action: remove,
          ),
        },
      ] else if (_scope.isNotEmpty) ...[
        switch (state) {
          DatabaseState.unsaved => _Line(
            AppIcons.edit,
            _chrome(loc.chromeDatabaseUnsaved),
            action: add,
          ),
          DatabaseState.unlocated => _Line(
            AppIcons.cloudOff,
            _chrome(loc.chromeDatabaseUnlocated),
            action: add,
          ),
          _ => _Line(
            AppIcons.remove,
            _chrome(loc.chromeDatabaseNotAllowed),
            action: add,
          ),
        },
      ],
    ];
  }

  String _safari(String status) {
    final loc = AppLocalizations.of(context);
    return loc.autofillPlaceStatus(loc.autofillPlaceSafari, status);
  }

  String _chrome(String status) => AppLocalizations.of(
    context,
  ).autofillPlaceStatus(widget.demo!.browser.label, status);
}

/// Where AutoFill offers a database, or why it doesn't.
class _Line extends StatelessWidget {
  const _Line(this.icon, this.text, {this.good = false, this.action});

  final IconData icon;
  final String text;
  final bool good;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final line = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        Icon(
          icon,
          size: 20,
          applyTextScaling: true,
          color: good ? colors.primary : colors.onSurfaceVariant,
        ),
        Expanded(child: Hint(text)),
      ],
    );
    return switch (action) {
      null => line,
      final action => Beside(action: action, child: line),
    };
  }
}
