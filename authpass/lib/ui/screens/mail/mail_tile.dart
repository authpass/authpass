import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/screens/mail/found_band.dart';
import 'package:authpass/ui/screens/mail/mail_actions.dart';
import 'package:authpass/ui/screens/mail/mail_overview.dart';
import 'package:authpass/ui/screens/mail/mail_time.dart';
import 'package:authpass/ui/widgets/swipe_to_copy.dart';
import 'package:authpass/utils/extension_methods.dart';
import 'package:authpass/utils/mail_content.dart';
import 'package:authpass_cloud_shared/authpass_cloud_shared.dart';
import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// A row of the list of mail.
class MailTile extends StatelessWidget {
  const MailTile({
    required ValueKey<Object> super.key,
    required this.message,
    required this.address,
    required this.isSelected,
    required this.inAddress,
    required this.content,
    required this.onTap,
  });

  final EmailMessage message;

  /// Null until the addresses are loaded.
  final OwnAddress? address;
  final bool isSelected;

  /// Whether the list has only mail to [address], so that this doesn't have to
  /// say it.
  final bool inAddress;

  /// Set for new mail with a code or a link, which this then shows.
  final MailContent? content;
  final VoidCallback onTap;

  List<_MailAction> _actions(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return [
      _MailAction(
        icon: AppIcons.forward,
        label: loc.mailForward,
        run: () => forwardMail(context, message),
      ),
      if (message.isRead) ...[
        _MailAction(
          icon: AppIcons.emailUnread,
          label: loc.mailMarkUnread,
          run: () => markMailUnread(context, message),
        ),
      ],
      _MailAction(
        icon: AppIcons.delete,
        label: loc.deleteAction,
        hint: SwipeToCopy.isUsual(context) ? loc.mailSwipeHint : null,
        run: () => deleteMail(context, message),
      ),
    ];
  }

  Future<void> _showMenu(BuildContext context, Offset position) async {
    final overlay =
        Navigator.of(context).overlay!.context.findRenderObject()! as RenderBox;
    final action = await showMenu<_MailAction>(
      context: context,
      position: RelativeRect.fromRect(
        overlay.globalToLocal(position) & Size.zero,
        Offset.zero & overlay.size,
      ),
      items: [
        for (final action in _actions(context)) ...[
          action.menuItem(),
        ],
      ],
    );
    if (context.mounted) {
      action?.run();
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final color = isSelected ? colors.onPrimaryContainer : null;
    final secondary = color ?? colors.onSurfaceVariant;
    final swipes = SwipeToCopy.isUsual(context);
    const shape = BorderRadius.all(Radius.circular(12));
    final isNew = !message.isRead;
    final subject =
        withoutDirections(message.subject).trim().nullIfBlank() ??
        loc.mailNoSubject;
    final content = this.content;

    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Expanded(
              child: Text(
                inAddress ? subject : address?.name ?? nonNls('…'),
                maxLines: inAddress ? 2 : 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: isNew ? FontWeight.w700 : FontWeight.w500,
                  color: color,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              mailShortTime(
                context,
                message.createdAt,
                belowDay: !inAddress,
              ),
              style: theme.textTheme.bodySmall?.copyWith(color: secondary),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          // Not reliable, but it is only shown here to tell them apart.
          inAddress ? withoutDirections(message.sender) : subject,
          maxLines: inAddress ? 1 : 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: isNew && !inAddress ? color : secondary,
            fontWeight: isNew && !inAddress ? FontWeight.w600 : null,
          ),
        ),
      ],
    );

    final row = InkWell(
      onTap: onTap,
      borderRadius: shape,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: swipes ? 68 : 60),
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(4, 10, swipes ? 12 : 0, 10),
          child: Row(
            children: [
              SizedBox(
                width: 16,
                child: isNew
                    ? Center(
                        child: Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: colors.primary,
                            shape: BoxShape.circle,
                          ),
                        ),
                      )
                    : null,
              ),
              if (!inAddress) ...[
                OwnAddressAvatar(address: address, isSelected: isSelected),
                const SizedBox(width: 14),
              ],
              Expanded(child: text),
              // Fingers swipe, or press longer.
              if (!swipes) ...[
                PopupMenuButton<_MailAction>(
                  icon: Icon(AppIcons.more, color: secondary),
                  tooltip: loc.mailMenu,
                  onSelected: (action) => action.run(),
                  itemBuilder: (_) => [
                    for (final action in _actions(context)) ...[
                      action.menuItem(),
                    ],
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );

    final tile = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Semantics(
        container: true,
        selected: isSelected,
        // Before everything else in the row.
        label: isNew ? loc.mailUnread : null,
        customSemanticsActions: {
          for (final action in _actions(context)) ...{
            CustomSemanticsAction(label: action.label): action.run,
          },
        },
        child: GestureDetector(
          excludeFromSemantics: true,
          onSecondaryTapUp: (details) =>
              _showMenu(context, details.globalPosition),
          onLongPressStart: (details) =>
              _showMenu(context, details.globalPosition),
          child: Material(
            color: isSelected ? colors.primaryContainer : Colors.transparent,
            borderRadius: shape,
            child: content == null
                ? row
                : Column(
                    children: [
                      row,
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                        child: content.code != null
                            ? FoundBand.code(content.code!)
                            : FoundBand.link(content.link!, onlyHost: true),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
    if (!swipes) {
      return tile;
    }
    return Dismissible(
      key: ValueKey((key! as ValueKey<Object>).value),
      direction: DismissDirection.endToStart,
      resizeDuration: null,
      background: ColoredBox(
        color: colors.errorContainer,
        child: Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(AppIcons.delete, color: colors.onErrorContainer),
                const SizedBox(height: 4),
                Text(
                  loc.deleteAction,
                  style: TextStyle(color: colors.onErrorContainer),
                ),
              ],
            ),
          ),
        ),
      ),
      onDismissed: (_) => deleteMail(context, message),
      child: tile,
    );
  }
}

class _MailAction {
  const _MailAction({
    required this.icon,
    required this.label,
    this.hint,
    required this.run,
  });

  final IconData icon;
  final String label;

  /// Teaches a faster way.
  final String? hint;
  final VoidCallback run;

  PopupMenuItem<_MailAction> menuItem() => PopupMenuItem(
    value: this,
    child: ListTile(
      leading: Icon(icon),
      title: Text(label),
      subtitle: hint == null ? null : Text(hint!),
    ),
  );
}
