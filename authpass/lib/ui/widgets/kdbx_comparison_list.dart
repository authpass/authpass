import 'dart:convert';

import 'package:authpass/bloc/kdbx/kdbx_comparison.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/common_fields.dart';
import 'package:authpass/ui/screens/password_list.dart';
import 'package:authpass/utils/extension_methods.dart';
import 'package:authpass/utils/format_utils.dart';
import 'package:authpass_passkey/kdbx_passkey.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// Puts a [KdbxComparison] into words.
extension KdbxComparisonText on AppLocalizations {
  String comparisonTitle(ObjectDifference difference) =>
      difference.label?.takeUnlessBlank() ?? noTitle;

  /// What happened to an entry or group, for example "Changed: Password".
  String comparisonSummary(
    ObjectDifference difference,
    CommonFields commonFields,
  ) => switch (difference.kind) {
    DifferenceKind.added =>
      difference.isGroup ? comparisonAddedGroup : comparisonAddedEntry,
    DifferenceKind.deleted =>
      difference.isGroup ? comparisonDeletedGroup : comparisonDeletedEntry,
    DifferenceKind.changed || DifferenceKind.moved => [
      if (difference.values.isNotEmpty) ...[
        comparisonChanged(
          comparisonValueNames(difference.values, commonFields),
        ),
      ],
      if (difference.movedTo case final group?) ...[
        comparisonMovedTo(group),
      ],
    ].join(Nls.COMMA_SPACE),
  };

  /// Without duplicates. A passkey, for example, consists of several fields.
  String comparisonValueNames(
    List<ValueDifference> values,
    CommonFields commonFields,
  ) => {
    for (final value in values) ...{
      comparisonValueName(value, commonFields),
    },
  }.join(Nls.COMMA_SPACE);

  String comparisonValueName(
    ValueDifference difference,
    CommonFields commonFields,
  ) => switch (difference.value) {
    ComparedValue.field => _fieldName(difference.name!, commonFields),
    ComparedValue.attachment => comparisonAttachment,
    ComparedValue.name => comparisonName,
    ComparedValue.notes => comparisonNotes,
    ComparedValue.tags => comparisonTags,
    ComparedValue.icon => comparisonIcon,
    ComparedValue.expiry => comparisonExpiry,
    ComparedValue.defaultUserName => comparisonDefaultUserName,
    ComparedValue.history => comparisonHistory,
    ComparedValue.other => comparisonOther,
  };

  String _fieldName(String name, CommonFields commonFields) {
    final key = KdbxKey(name);
    return KdbxPasskey.isField(key)
        ? entryPasskeyLabel
        : commonFields[key]?.displayName ?? name;
  }
}

/// Lets the user choose some of the differences in a [SliverKdbxComparison].
class ComparisonSelection {
  const ComparisonSelection({
    required this.selected,
    required this.onChanged,
    this.remark,
  });

  final Set<ObjectDifference> selected;

  /// Shown below the title, if there is one.
  final String? Function(ObjectDifference difference)? remark;

  /// Null while nothing can be changed.
  final void Function(Iterable<ObjectDifference> differences, bool isSelected)?
  onChanged;
}

enum _Section { added, changed, deleted, moved, other }

/// Lists everything which is different in two databases. For use in a
/// [CustomScrollView].
class SliverKdbxComparison extends StatefulWidget {
  const SliverKdbxComparison({
    super.key,
    required this.comparison,
    this.selection,
  });

  final KdbxComparison comparison;

  /// Shows a checkbox for each entry and section, if there is one.
  final ComparisonSelection? selection;

  /// With more differences than this, the sections are closed at first.
  @visibleForTesting
  static const maxOpen = 10;

  @override
  State<SliverKdbxComparison> createState() => _SliverKdbxComparisonState();
}

class _SliverKdbxComparisonState extends State<SliverKdbxComparison> {
  /// What was changed needs a closer look before it is chosen.
  late final _opened = {
    if (widget.selection != null) ...{
      _Section.changed,
    },
  };

  static _Section _sectionOf(ObjectDifference difference) => difference.isGroup
      ? _Section.other
      : switch (difference.kind) {
          DifferenceKind.added => _Section.added,
          DifferenceKind.changed => _Section.changed,
          DifferenceKind.deleted => _Section.deleted,
          DifferenceKind.moved => _Section.moved,
        };

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final comparison = widget.comparison;
    final canClose = comparison.length > SliverKdbxComparison.maxOpen;
    final rows = <Widget Function()>[];
    for (final section in _Section.values) {
      final objects = [
        for (final difference in comparison.objects) ...[
          if (_sectionOf(difference) == section) ...[
            difference,
          ],
        ],
      ];
      final settings = section == _Section.other
          ? comparison.settings
          : const <ValueDifference>[];
      final count = objects.length + settings.length;
      if (count == 0) {
        continue;
      }
      final isOpen = !canClose || _opened.contains(section);
      rows.add(
        () => _SectionHeader(
          section: section,
          count: count,
          objects: objects,
          selection: widget.selection,
          names: [
            for (final difference in objects.take(3)) ...[
              loc.comparisonTitle(difference),
            ],
            if (settings.isNotEmpty) ...[
              loc.comparisonDatabase,
            ],
          ].join(Nls.COMMA_SPACE),
          isOpen: isOpen,
          onPressed: canClose
              ? () => setState(() {
                  if (!_opened.remove(section)) {
                    _opened.add(section);
                  }
                })
              : null,
        ),
      );
      if (!isOpen) {
        continue;
      }
      for (final difference in objects) {
        rows.add(
          () => _DifferenceTile(
            key: PageStorageKey(difference.object.uuid.uuid),
            difference: difference,
            selection: widget.selection,
            initiallyOpen: comparison.length == 1,
          ),
        );
      }
      if (settings.isNotEmpty) {
        rows.add(
          () => _SettingsTile(
            settings: settings,
            initiallyOpen: comparison.objects.isEmpty,
          ),
        );
      }
    }
    return SliverList.builder(
      itemCount: rows.length,
      itemBuilder: (context, index) => rows[index](),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.section,
    required this.count,
    required this.objects,
    required this.selection,
    required this.names,
    required this.isOpen,
    required this.onPressed,
  });

  final _Section section;
  final int count;
  final List<ObjectDifference> objects;
  final ComparisonSelection? selection;

  /// Some of what is in there, shown while it is closed.
  final String names;
  final bool isOpen;

  /// Null if it cannot be closed.
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final title = switch (section) {
      _Section.added => loc.comparisonAddedEntries(count),
      _Section.changed => loc.comparisonChangedEntries(count),
      _Section.deleted => loc.comparisonDeletedEntries(count),
      _Section.moved => loc.comparisonMovedEntries(count),
      _Section.other => loc.comparisonOtherChanges(count),
    };
    final selectAll = [
      MaterialLocalizations.of(context).selectAllButtonLabel,
      title,
    ].join(Nls.COMMA_SPACE);
    if (onPressed == null) {
      return _Selectable(
        differences: objects,
        selection: selection,
        label: selectAll,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Semantics(
            header: true,
            child: Text(
              title,
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
          ),
        ),
      );
    }
    final tile = ListTile(
      leading: Icon(switch (section) {
        _Section.added => AppIcons.add,
        _Section.changed => AppIcons.edit,
        _Section.deleted => AppIcons.delete,
        _Section.moved => AppIcons.folder,
        _Section.other => AppIcons.settings,
      }),
      title: Text(title),
      subtitle: isOpen
          ? null
          : Text(names, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: Icon(isOpen ? AppIcons.expandLess : AppIcons.expandMore),
      onTap: onPressed,
    );
    return _Selectable(
      differences: objects,
      selection: selection,
      label: selectAll,
      child: tile,
    );
  }
}

/// Puts a checkbox for the [differences] in front of the [child], if there is a
/// [selection].
class _Selectable extends StatelessWidget {
  const _Selectable({
    required this.differences,
    required this.selection,
    required this.label,
    required this.child,
  });

  final List<ObjectDifference> differences;
  final ComparisonSelection? selection;

  /// For screen readers.
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final selection = this.selection;
    if (selection == null) {
      return child;
    }
    final count = differences.where(selection.selected.contains).length;
    final all = count == differences.length;
    final onChanged = selection.onChanged;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 8, top: 4),
          child: Checkbox(
            tristate: true,
            value: all
                ? true
                : count == 0
                ? false
                : null,
            semanticLabel: label,
            onChanged: onChanged == null
                ? null
                : (_) => onChanged(differences, !all),
          ),
        ),
        Expanded(child: child),
      ],
    );
  }
}

class _DifferenceTile extends StatelessWidget {
  const _DifferenceTile({
    super.key,
    required this.difference,
    required this.selection,
    required this.initiallyOpen,
  });

  final ObjectDifference difference;
  final ComparisonSelection? selection;
  final bool initiallyOpen;

  static const _iconSize = 32.0;

  /// The section already says that an entry is new or was deleted. Then this
  /// is the user name.
  String? _description(BuildContext context) {
    final commonFields = context.watch<CommonFields>();
    if (difference.isGroup ||
        difference.kind == DifferenceKind.changed ||
        difference.kind == DifferenceKind.moved) {
      return AppLocalizations.of(
        context,
      ).comparisonSummary(difference, commonFields);
    }
    for (final ValueDifference(:value, :name, :before, :after)
        in difference.values) {
      if (value == ComparedValue.field &&
          KdbxKey(name!) == commonFields.userName.key) {
        final userName = after ?? before;
        return userName is PlainValue ? userName.getText() : null;
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final time = difference.time;
    final tile = _ValuesTile(
      leading: SizedBox(
        width: _iconSize,
        child: Center(
          child: switch (difference.object) {
            // Without the icon of the website, which would have to be loaded.
            final KdbxEntry entry => EntryIcon.defaultIconForEntry(
              entry,
              null,
              Theme.of(context),
              _iconSize,
            ),
            _ => const Icon(AppIcons.folder, size: _iconSize),
          },
        ),
      ),
      title: loc.comparisonTitle(difference),
      subtitle: [
        // To know which account of a website is meant.
        if (selection != null && difference.kind == DifferenceKind.changed) ...[
          ?_userName(difference.object),
        ],
        ?_description(context),
        ?selection?.remark?.call(difference),
        if (time != null) ...[
          context.watch<FormatUtils>().formatDateFull(time),
        ],
      ].join(Nls.NL),
      values: difference.values,
      showBoth: difference.kind == DifferenceKind.changed,
      initiallyOpen: initiallyOpen,
    );
    return _Selectable(
      differences: [difference],
      selection: selection,
      // One website can have several accounts.
      label: [
        loc.comparisonTitle(difference),
        ?_userName(difference.object),
      ].join(Nls.COMMA_SPACE),
      child: tile,
    );
  }

  static String? _userName(KdbxObject object) {
    final value = object is KdbxEntry
        ? object.getString(KdbxKeyCommon.USER_NAME)
        : null;
    return value is PlainValue ? value.getText()?.nullIfBlank() : null;
  }
}

class _SettingsTile extends StatelessWidget {
  const _SettingsTile({required this.settings, required this.initiallyOpen});

  final List<ValueDifference> settings;
  final bool initiallyOpen;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return _ValuesTile(
      leading: const Icon(AppIcons.settings, size: _DifferenceTile._iconSize),
      title: loc.comparisonDatabase,
      subtitle: loc.comparisonChanged(
        loc.comparisonValueNames(settings, context.watch<CommonFields>()),
      ),
      values: settings,
      showBoth: true,
      initiallyOpen: initiallyOpen,
    );
  }
}

/// Can be opened if there are values to show.
class _ValuesTile extends StatelessWidget {
  const _ValuesTile({
    required this.leading,
    required this.title,
    required this.subtitle,
    required this.values,
    required this.showBoth,
    required this.initiallyOpen,
  });

  final Widget leading;
  final String title;
  final String subtitle;
  final List<ValueDifference> values;
  final bool showBoth;
  final bool initiallyOpen;

  /// The fields of a passkey mean nothing to a person.
  static bool _isShown(ValueDifference value) =>
      (value.before != null || value.after != null) &&
      !(value.value == ComparedValue.field &&
          KdbxPasskey.isField(KdbxKey(value.name!)));

  @override
  Widget build(BuildContext context) {
    final shown = values.where(_isShown).toList();
    final colors = Theme.of(context).colorScheme;
    final description = subtitle.isEmpty
        ? null
        : Text(subtitle, style: TextStyle(color: colors.onSurfaceVariant));
    if (shown.isEmpty) {
      return ListTile(
        leading: leading,
        title: Text(title),
        subtitle: description,
      );
    }
    final line = BorderSide(color: colors.onSurface.withValues(alpha: 0.2));
    return ExpansionTile(
      leading: leading,
      title: Text(title),
      subtitle: description,
      shape: Border(top: line, bottom: line),
      initiallyExpanded: initiallyOpen,
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      childrenPadding: const EdgeInsets.fromLTRB(64, 0, 4, 12),
      children: [
        for (final value in shown) ...[
          _ValueView(value: value, showBoth: showBoth),
        ],
      ],
    );
  }
}

class _ValueView extends StatefulWidget {
  const _ValueView({required this.value, required this.showBoth});

  final ValueDifference value;

  /// Whether to tell the old from the new value.
  final bool showBoth;

  @override
  State<_ValueView> createState() => _ValueViewState();
}

class _ValueViewState extends State<_ValueView> {
  bool _revealed = false;

  bool _isSecret(CommonFields commonFields) {
    final value = widget.value;
    if (value.before is ProtectedValue || value.after is ProtectedValue) {
      return true;
    }
    if (value.value != ComparedValue.field) {
      return false;
    }
    final key = KdbxKey(value.name!);
    return commonFields.isTotp(key) || commonFields[key]?.protect == true;
  }

  static String _textOf(StringValue value) => value is ProtectedValue
      ? utf8.decode(value.binaryValue, allowMalformed: true)
      : value.getText() ?? Nls.BLANK;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final commonFields = context.watch<CommonFields>();
    final secret = _isSecret(commonFields);
    final labelStyle = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final lines = [
      if (widget.value.after case final after?) ...[
        (loc.comparisonNew, after),
      ],
      if (widget.value.before case final before?) ...[
        (loc.comparisonOld, before),
      ],
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                loc.comparisonValueName(widget.value, commonFields),
                style: theme.textTheme.bodySmall,
              ),
            ),
            if (secret) ...[
              IconButton(
                icon: Icon(
                  _revealed ? AppIcons.hidden : AppIcons.visible,
                  size: 20,
                ),
                tooltip: _revealed
                    ? loc.comparisonHideValue
                    : loc.entryFieldActionRevealField,
                onPressed: () => setState(() => _revealed = !_revealed),
              ),
            ] else ...[
              const SizedBox(height: 32),
            ],
          ],
        ),
        for (final (label, value) in lines) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 4, right: 12),
            child: Text.rich(
              TextSpan(
                children: [
                  if (widget.showBoth) ...[
                    TextSpan(
                      text: [label, nonNls(':  ')].join(),
                      style: labelStyle,
                    ),
                  ],
                  if (secret && !_revealed) ...[
                    TextSpan(text: nonNls('*') * 10),
                  ] else ...[
                    TextSpan(
                      text: _textOf(value),
                      style: secret
                          ? AuthPassTheme.monoStyle
                          : const TextStyle(
                              fontFeatures: AuthPassTheme.exactCharacters,
                            ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}
