import 'dart:math' as math;

import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// Shows something about groups above the app: from below on a phone, and as a
/// dialog where there is more room.
Future<T?> showGroupSheet<T>(
  BuildContext context, {
  @NonNls required String routeName,
  bool isTall = false,
  required WidgetBuilder builder,
}) {
  final settings = RouteSettings(name: routeName);
  if (MainLayout.of(context) != MainLayout.phone) {
    return showDialog<T>(
      context: context,
      routeSettings: settings,
      builder: (context) => Dialog(
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minWidth: 480,
            maxWidth: 480,
            minHeight: isTall
                ? math.min(640, MediaQuery.sizeOf(context).height)
                : 0,
            maxHeight: 640,
          ),
          child: builder(context),
        ),
      ),
    );
  }
  return showModalBottomSheet<T>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    clipBehavior: Clip.antiAlias,
    routeSettings: settings,
    builder: (context) {
      final keyboard = MediaQuery.viewInsetsOf(context).bottom;
      final height = MediaQuery.sizeOf(context).height;
      return Padding(
        padding: EdgeInsets.only(bottom: keyboard),
        child: SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: isTall ? math.max(0, height * 0.85 - keyboard) : 0,
              maxHeight: height * 0.85,
            ),
            child: builder(context),
          ),
        ),
      );
    },
  );
}

class GroupSheetTitle extends StatelessWidget {
  const GroupSheetTitle(this.title, {super.key, this.maxLines = 2});

  final String title;

  /// Null if all of the [title] matters. A name can be too long for that.
  final int? maxLines;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.fromSTEB(24, 16, 12, 8),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              title,
              maxLines: maxLines,
              overflow: maxLines == null ? null : TextOverflow.ellipsis,
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
        ),
        IconButton(
          icon: const Icon(AppIcons.close),
          tooltip: AppLocalizations.of(context).close,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    ),
  );
}

/// The buttons below everything else.
class GroupSheetActions extends StatelessWidget {
  const GroupSheetActions({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
    child: OverflowBar(
      alignment: MainAxisAlignment.end,
      overflowAlignment: OverflowBarAlignment.end,
      spacing: 8,
      overflowSpacing: 8,
      children: children,
    ),
  );
}

/// Finds something in the list below it.
class GroupSheetSearch extends StatelessWidget {
  const GroupSheetSearch({
    super.key,
    required this.controller,
    required this.hint,
    this.autofocus = false,
    required this.onChanged,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String hint;
  final bool autofocus;
  final ValueChanged<String> onChanged;
  final VoidCallback? onSubmitted;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
    child: TextField(
      controller: controller,
      autofocus: autofocus,
      textInputAction: TextInputAction.search,
      onChanged: onChanged,
      onSubmitted: (_) => onSubmitted?.call(),
      decoration: InputDecoration(
        filled: true,
        hintText: hint,
        contentPadding: const EdgeInsets.symmetric(vertical: 12),
        prefixIcon: const Icon(AppIcons.search),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
      ),
    ),
  );
}

class GroupSheetHeading extends StatelessWidget {
  const GroupSheetHeading(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Semantics(
        header: true,
        container: true,
        child: Text(
          text,
          style: theme.textTheme.labelLarge?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

/// Something which a menu offers.
class MenuAction {
  const MenuAction({
    required this.icon,
    required this.title,
    this.detail,
    this.keys,
    this.isDestructive = false,
    this.startsSection = false,
    required this.onSelected,
  });

  final IconData icon;
  final String title;
  final String? detail;

  /// The shortcut which does the same, if there is one.
  final String? keys;
  final bool isDestructive;

  /// Whether a line separates this from what is above it.
  final bool startsSection;
  final VoidCallback onSelected;
}

/// Offers [actions] at [position], or from below on a phone, where a menu says
/// with its [title] what it is about.
Future<void> showActionMenu(
  BuildContext context, {
  required String title,
  required List<MenuAction> actions,
  required Offset position,
}) async {
  const routeName = '/menu/group'; // NON-NLS
  final MenuAction? action;
  if (MainLayout.of(context) == MainLayout.phone) {
    action = await showModalBottomSheet<MenuAction>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      routeSettings: const RouteSettings(name: routeName),
      builder: (context) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            GroupSheetTitle(title),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.only(bottom: 8),
                children: [
                  for (final action in actions) ...[
                    if (action.startsSection) ...[
                      const Divider(height: 16, indent: 20, endIndent: 20),
                    ],
                    _MenuRow(
                      action: action,
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      onTap: () => Navigator.of(context).pop(action),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  } else {
    final overlay =
        Navigator.of(
              context,
              rootNavigator: true,
            ).overlay!.context.findRenderObject()!
            as RenderBox;
    action = await showMenu<MenuAction>(
      context: context,
      useRootNavigator: true,
      routeSettings: const RouteSettings(name: routeName),
      constraints: const BoxConstraints(minWidth: 240, maxWidth: 340),
      position: RelativeRect.fromRect(
        overlay.globalToLocal(position) & Size.zero,
        Offset.zero & overlay.size,
      ),
      items: [
        for (final action in actions) ...[
          if (action.startsSection) ...[const PopupMenuDivider()],
          PopupMenuItem(
            value: action,
            padding: EdgeInsets.zero,
            child: _MenuRow(
              action: action,
              padding: const EdgeInsets.symmetric(horizontal: 16),
            ),
          ),
        ],
      ],
    );
  }
  action?.onSelected();
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({required this.action, required this.padding, this.onTap});

  final MenuAction action;
  final EdgeInsets padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final color = action.isDestructive ? colors.error : null;
    final detail = action.detail;
    final keys = action.keys;
    return ListTile(
      contentPadding: padding,
      horizontalTitleGap: 14,
      leading: Icon(action.icon),
      iconColor: color ?? colors.onSurface,
      textColor: color,
      title: Text(action.title),
      subtitle: detail == null
          ? null
          : Text(detail, style: TextStyle(color: colors.onSurfaceVariant)),
      trailing: keys == null
          ? null
          : ExcludeSemantics(
              child: Text(
                keys,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
      onTap: onTap,
    );
  }
}
