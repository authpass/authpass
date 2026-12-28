import 'package:authpass/bloc/kdbx/entry_versions.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/common_fields.dart';
import 'package:authpass/ui/day_and_time.dart';
import 'package:authpass/ui/screens/groups/group_actions.dart';
import 'package:authpass/ui/widgets/entry_part_value.dart';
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

  String get _name => entryPartName(
    AppLocalizations.of(context),
    context.watch<CommonFields>(),
    widget.part,
  );

  String _title(AppLocalizations loc, int count) => switch (widget.part) {
    CodePart() => loc.earlierCode(count),
    PasskeyPart() => loc.earlierPasskey(count),
    FieldPart(key: KdbxKeyCommon.PASSWORD) => loc.earlierPassword(count),
    FieldPart(key: KdbxKeyCommon.USER_NAME) => loc.earlierUserName(count),
    final part when part.isIn(widget.entry) => loc.earlierValue(count),
    _ => loc.earlierRemoved(_name),
  };

  void _toggle() => setState(() => _isOpen = !_isOpen);

  void _useAgain(EarlierValue value, String name) => GroupActions.of(
    context,
  ).useAgain(widget.entry, value.version, widget.part, name: name);

  @override
  Widget build(BuildContext context) {
    final values = widget.entry.earlierValues(widget.part);
    if (values.isEmpty) {
      return const SizedBox.shrink();
    }
    final loc = AppLocalizations.of(context);
    final name = _name;
    final isRecent =
        widget.showsRecent &&
        daysAgo(values.first.until) < EarlierValues.recentDays;
    final shown = _isOpen
        ? values
        : isRecent
        ? values.take(1)
        : const <EarlierValue>[];
    final more = values.length - 1;

    Widget row(EarlierValue value) {
      final until = momentInSentence(context, value.until);
      return EntryPartValue(
        key: ObjectKey(value.version),
        label: isRecent && !_isOpen
            ? loc.earlierPasswordUntil(until)
            : loc.earlierUntil(until),
        entry: widget.entry,
        version: value.version,
        part: widget.part,
        codeSince: value.since,
        // Beside the current password, a wrong tap would replace it.
        action: widget.canChange && _isOpen
            ? TextButton(
                onPressed: () => _useAgain(value, name),
                child: Text(loc.earlierUseAgain),
              )
            : null,
      );
    }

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
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: EntryPartBox(
              children: [
                for (final value in shown) ...[row(value)],
              ],
            ),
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
