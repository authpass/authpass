import 'dart:async';

import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'look.dart';
import 'open_files.dart';
import 'pairing.dart';

/// Every open database and every one paired with Chrome. Shows where AutoFill
/// offers its logins, and what is missing where it doesn't.
class DatabaseList extends StatefulWidget {
  const DatabaseList(this.files, {required this.demo, super.key});

  final OpenFiles files;
  final Demo demo;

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

  Future<void> _remove(Database db) async {
    if (_settling?.isActive ?? false) {
      return;
    }
    final demo = widget.demo;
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
    listenable: Listenable.merge([widget.demo.profile?.presence]),
    builder: (context, _) => _list(context),
  );

  Widget _list(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final demo = widget.demo;
    final scope = demo.profile?.scope ?? const <Database>{};
    final opened = widget.files.opened(scope);
    final rows = [
      for (final MapEntry(key: db, value: state) in demo.states.entries) ...[
        _row(db, state, opened[db], paired: true),
      ],
      for (final MapEntry(key: db, value: state) in demo.others.entries) ...[
        _row(db, state, widget.files.opened({db})[db], paired: false),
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
              if (demo.profile?.presence case final presence?
                  when presence.failed && presence.adding) ...[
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
    final name = demo.label(db);
    final remove = TextButton(
      onPressed: demo.saving ? null : () => unawaited(_remove(db)),
      child: Text(
        loc.chromeRemoveDatabase,
        semanticsLabel: loc.chromeRemoveDatabaseNamed(name),
      ),
    );
    final add = OutlinedButton(
      onPressed:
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
        if (file == null) ...[
          Padding(padding: cardPadding.copyWith(bottom: 4), child: title),
        ] else ...[
          SwitchListTile(
            contentPadding: padding,
            title: title,
            value: state != DatabaseState.disabled,
            onChanged: (enabled) => unawaited(_switch(file, enabled)),
          ),
        ],
        for (final line in [
          if (state == DatabaseState.disabled) ...[
            _Line(
              Icons.block,
              loc.autofillDatabaseOff,
              action: paired ? remove : null,
            ),
          ] else if (paired) ...[
            switch (state) {
              DatabaseState.ready => _Line(
                Icons.check_circle_outline,
                _chrome(loc.autofillReady),
                good: true,
                action: remove,
              ),
              DatabaseState.unsaved => _Line(
                Icons.edit_outlined,
                _chrome(loc.chromeDatabaseUnsaved),
                action: remove,
              ),
              _ => _Line(
                Icons.lock_outline,
                _chrome(
                  db.named ? loc.autofillClosed : loc.chromeDatabaseNameless,
                ),
                action: remove,
              ),
            },
          ] else if (demo.profile?.scope.isNotEmpty ?? false) ...[
            _Line(
              state == DatabaseState.unsaved
                  ? Icons.edit_outlined
                  : Icons.remove_circle_outline,
              _chrome(
                state == DatabaseState.unsaved
                    ? loc.chromeDatabaseUnsaved
                    : loc.chromeDatabaseNotAllowed,
              ),
              action: add,
            ),
          ],
        ]) ...[
          Padding(padding: padding.copyWith(bottom: 12), child: line),
        ],
      ],
    );
  }

  String _chrome(String status) => AppLocalizations.of(
    context,
  ).autofillPlaceStatus('Chrome', status); // NON-NLS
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
