import 'package:authpass/bloc/kdbx/entry_versions.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/common_fields.dart';
import 'package:authpass/ui/day_and_time.dart';
import 'package:authpass/ui/screens/entry_passkey.dart';
import 'package:authpass/ui/screens/groups/group_actions.dart';
import 'package:authpass/ui/widgets/entry_values.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/secret_clipboard.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// Leads to what a part of an entry was before. Is empty if it was always the
/// same.
class EarlierValues extends StatefulWidget {
  const EarlierValues({
    super.key,
    required this.entry,
    required this.part,
    required this.canChange,
    this.showsRecent = false,
  });

  final KdbxEntry entry;
  final EntryPart part;

  /// Whether an earlier value can replace the current one.
  final bool canChange;

  /// Whether the last value is visible right away for a few days. A website
  /// may not have taken the new password.
  final bool showsRecent;

  /// How many days [showsRecent] lasts.
  static const recentDays = 7;

  @override
  State<EarlierValues> createState() => _EarlierValuesState();
}

class _EarlierValuesState extends State<EarlierValues> {
  bool _isOpen = false;

  String _title(AppLocalizations loc, int count) => switch (widget.part) {
    CodePart() => loc.earlierCode(count),
    PasskeyPart() => loc.earlierPasskey(count),
    FieldPart(key: KdbxKeyCommon.PASSWORD) => loc.earlierPassword(count),
    FieldPart(key: KdbxKeyCommon.USER_NAME) => loc.earlierUserName(count),
    final part when part.isIn(widget.entry) => loc.earlierValue(count),
    FieldPart(:final key) => loc.earlierRemoved(
      context.read<CommonFields>()[key]?.displayName ?? key.key,
    ),
    AttachmentPart(:final name) => loc.earlierRemoved(name.key),
  };

  void _toggle() => setState(() => _isOpen = !_isOpen);

  @override
  Widget build(BuildContext context) {
    final values = widget.entry.earlierValues(widget.part);
    if (values.isEmpty) {
      return const SizedBox.shrink();
    }
    final loc = AppLocalizations.of(context);
    final isRecent =
        widget.showsRecent &&
        daysAgo(values.first.until) < EarlierValues.recentDays;
    final shown = _isOpen
        ? values
        : isRecent
        ? values.take(1)
        : const <EarlierValue>[];
    final more = values.length - 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!isRecent) ...[
          _MoreButton(
            title: _title(loc, values.length),
            isOpen: _isOpen,
            onTap: _toggle,
          ),
        ],
        if (shown.isNotEmpty) ...[
          _Box(
            children: [
              for (final value in shown) ...[
                _EarlierValueRow(
                  key: ObjectKey(value.version),
                  entry: widget.entry,
                  part: widget.part,
                  value: value,
                  // Beside the current password, a wrong tap would replace it.
                  canChange: widget.canChange && (_isOpen || !isRecent),
                  isRecent: isRecent && !_isOpen,
                ),
              ],
            ],
          ),
        ],
        if (isRecent && (more > 0 || widget.canChange)) ...[
          _MoreButton(
            title: _isOpen
                ? loc.earlierLess
                : more > 0
                ? loc.earlierMore(more)
                : loc.earlierUseAgain,
            isOpen: _isOpen,
            onTap: _toggle,
          ),
        ],
      ],
    );
  }
}

class _Box extends StatelessWidget {
  const _Box({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Material(
      color: Theme.of(context).colorScheme.surfaceContainer,
      borderRadius: BorderRadius.circular(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, child) in children.indexed) ...[
            if (i > 0) ...[
              const Divider(height: 1, indent: 20, endIndent: 12),
            ],
            child,
          ],
        ],
      ),
    ),
  );
}

class _MoreButton extends StatelessWidget {
  const _MoreButton({
    required this.title,
    required this.isOpen,
    required this.onTap,
  });

  final String title;
  final bool isOpen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: Semantics(
      expanded: isOpen,
      child: TextButton.icon(
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          minimumSize: const Size(48, 48),
        ),
        icon: Icon(
          isOpen ? AppIcons.expandLess : AppIcons.expandMore,
          size: 20,
        ),
        label: Text(title),
        onPressed: onTap,
      ),
    ),
  );
}

/// One earlier value, with what can be done with it.
class _EarlierValueRow extends StatefulWidget {
  const _EarlierValueRow({
    super.key,
    required this.entry,
    required this.part,
    required this.value,
    required this.canChange,
    required this.isRecent,
  });

  final KdbxEntry entry;
  final EntryPart part;
  final EarlierValue value;
  final bool canChange;
  final bool isRecent;

  @override
  State<_EarlierValueRow> createState() => _EarlierValueRowState();
}

class _EarlierValueRowState extends State<_EarlierValueRow> {
  bool _isRevealed = false;

  KdbxEntry get _version => widget.value.version;

  String _nameOf(CommonFields fields) => switch (widget.part) {
    FieldPart(:final key) => fields[key]?.displayName ?? key.key,
    AttachmentPart(:final name) => name.key,
    CodePart() || PasskeyPart() => CharConstants.empty,
  };

  Widget _text(String text) => Text(
    text,
    textDirection: valueDirection(text),
    textAlign: valueAlign(context),
  );

  Widget _passkey(AppLocalizations loc) {
    final passkey = EntryPasskey.of(_version);
    final username = passkey?.username ?? CharConstants.empty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(passkey?.site ?? loc.entryPasskeyUnreadable),
        if (username.isNotEmpty) ...[_text(username)],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final fields = context.watch<CommonFields>();
    final name = _nameOf(fields);
    final until = momentInSentence(context, widget.value.until);

    String? text;
    var isSecret = false;
    final Widget content;
    switch (widget.part) {
      case FieldPart(:final key):
        final stored = _version.getString(key);
        isSecret = fields.isSecret(key, stored);
        try {
          text = stored?.getText() ?? CharConstants.empty;
        } on FormatException {
          // It can still be used again.
        }
        content = text == null
            ? Text(loc.entryValueUnreadable)
            : !isSecret
            ? _text(text)
            : _isRevealed
            ? SecretText(text)
            : const HiddenValue();
      case CodePart():
        final since = widget.value.since;
        content = Text(
          since == null
              ? loc.earlierCodeSetup
              : loc.earlierCodeSince(momentInSentence(context, since)),
        );
      case PasskeyPart():
        content = _passkey(loc);
      case AttachmentPart(:final name):
        content = _text(name.key);
    }
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(20, 8, 4, 8),
      // The buttons move below the value if there is no room beside it.
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 2,
              children: [
                Text(
                  widget.isRecent
                      ? loc.earlierPasswordUntil(until)
                      : loc.earlierUntil(until),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                DefaultTextStyle.merge(
                  style: theme.textTheme.bodyLarge!.copyWith(
                    fontFeatures: AuthPassTheme.exactCharacters,
                  ),
                  child: content,
                ),
              ],
            ),
          ),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (isSecret && text != null) ...[
                IconButton(
                  icon: Icon(
                    _isRevealed ? AppIcons.hidden : AppIcons.visible,
                  ),
                  tooltip: _isRevealed
                      ? loc.entryHideValue(name)
                      : loc.entryShowValue(name),
                  onPressed: () => setState(() => _isRevealed = !_isRevealed),
                ),
              ],
              if (text case final text?) ...[
                _CopyButton(text: text, name: name, isSecret: isSecret),
              ],
              if (widget.canChange) ...[
                TextButton(
                  onPressed: () => GroupActions.of(context).useAgain(
                    widget.entry,
                    _version,
                    widget.part,
                    name: name,
                  ),
                  child: Text(loc.earlierUseAgain),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _CopyButton extends StatelessWidget {
  const _CopyButton({
    required this.text,
    required this.name,
    required this.isSecret,
  });

  final String text;
  final String name;
  final bool isSecret;

  @override
  Widget build(BuildContext context) => IconButton(
    icon: const Icon(AppIcons.copy),
    tooltip: AppLocalizations.of(context).entryCopyValue(name),
    onPressed: () async {
      final messenger = ScaffoldMessenger.of(context);
      final message = AppLocalizations.of(
        context,
      ).copiedFieldToClipboard(name);
      await copyText(text, isSecret: isSecret);
      messenger
        ..removeCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    },
  );
}
