import 'package:authpass/bloc/kdbx/entry_favorite.dart';
import 'package:authpass/bloc/kdbx/entry_versions.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/common_fields.dart';
import 'package:authpass/ui/day_and_time.dart';
import 'package:authpass/ui/screens/entry_passkey.dart';
import 'package:authpass/ui/widgets/entry_values.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/format_utils.dart';
import 'package:authpass/utils/predefined_icons.dart';
import 'package:authpass/utils/secret_clipboard.dart';
import 'package:kdbx/kdbx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// What the app calls [part].
String entryPartName(
  AppLocalizations loc,
  CommonFields fields,
  EntryPart part,
) => switch (part) {
  FieldPart(:final key) => fields[key]?.displayName ?? key.key,
  CodePart() => loc.entryCodeTotp,
  PasskeyPart() => loc.entryPasskeyLabel,
  AttachmentPart(:final name) => name.key,
  TagsPart() => loc.comparisonTags,
  IconPart() => loc.comparisonIcon,
  ExpiryPart() => loc.comparisonExpiry,
};

/// Values which belong together, on a background of their own.
class EntryPartBox extends StatelessWidget {
  const EntryPartBox({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Material(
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
  );
}

/// What a part of an entry is in one version, with buttons to show and to copy
/// it. Never has the key of a passkey or of a one-time code.
class EntryPartValue extends StatefulWidget {
  const EntryPartValue({
    super.key,
    required this.label,
    required this.entry,
    required this.version,
    required this.part,
    this.codeSince,
    this.action,
  });

  final String label;
  final KdbxEntry entry;

  /// The [entry] itself or an older version of it.
  final KdbxEntry version;
  final EntryPart part;

  /// When the one-time code was set up, if somebody knows.
  final DateTime? codeSince;

  /// Beside the other buttons.
  final Widget? action;

  @override
  State<EntryPartValue> createState() => _EntryPartValueState();
}

class _EntryPartValueState extends State<EntryPartValue> {
  bool _isRevealed = false;

  Widget _text(String text) => Text(
    text,
    textDirection: valueDirection(text),
    textAlign: valueAlign(context),
  );

  Widget _passkey(AppLocalizations loc) {
    final passkey = EntryPasskey.of(widget.version);
    final username = passkey?.username ?? CharConstants.empty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(passkey?.site ?? loc.entryPasskeyUnreadable),
        if (username.isNotEmpty) ...[_text(username)],
      ],
    );
  }

  Widget _icon() {
    final custom = widget.version.customIcon;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: custom != null
          ? Image.memory(custom.data, width: 24, height: 24)
          : PredefinedIcons.iconFor(
              widget.version.icon.get() ?? KdbxIcon.Key,
            ).widget(color: IconTheme.of(context).color, size: 24),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final EntryPartValue(:version, :part, :action) = widget;
    final fields = context.watch<CommonFields>();
    final name = entryPartName(loc, fields, part);

    String? text;
    var isSecret = false;
    final Widget content;
    if (!part.isIn(version)) {
      content = Text(
        loc.entryPartNone,
        style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
      );
    } else {
      switch (part) {
        case FieldPart(:final key):
          final stored = version.getString(key);
          // Somebody may have protected it later.
          isSecret = widget.entry.versions.any(
            (version) => fields.isSecret(key, version.getString(key)),
          );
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
          final since = widget.codeSince;
          content = Text(
            since == null
                ? loc.earlierCodeSetup
                : loc.earlierCodeSince(momentInSentence(context, since)),
          );
        case PasskeyPart():
          content = _passkey(loc);
        case AttachmentPart(:final name):
          content = _text(name.key);
        case TagsPart():
          content = _text(version.otherTags.join(Nls.COMMA_SPACE));
        case IconPart():
          content = _icon();
        case ExpiryPart():
          content = Text(
            MaterialLocalizations.of(
              context,
            ).formatShortDate(ExpiryPart.of(version)!.toLocal()),
          );
      }
    }
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(20, 8, 4, 8),
      child: SizedBox(
        width: double.infinity,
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
                    widget.label,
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
                ?action,
              ],
            ),
          ],
        ),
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
