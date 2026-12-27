import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/screens/mail/copy_button.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:authpass/utils/mail_content.dart';
import 'package:authpass/utils/secret_clipboard.dart';
import 'package:material_ui/material_ui.dart';

/// The code or the link of a mail, like the code of an entry in the key.
class FoundBand extends StatelessWidget {
  const FoundBand.code(String this.code, {super.key})
    : link = null,
      onlyHost = false;

  const FoundBand.link(Uri this.link, {super.key, this.onlyHost = false})
    : code = null;

  final String? code;
  final Uri? link;

  /// Whether this shows only where [link] leads to.
  final bool onlyHost;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final style = FilledButton.styleFrom(
      backgroundColor: colors.onKeyBottom,
      foregroundColor: colors.keyBottom,
    );
    final link = this.link;
    return Container(
      width: double.infinity,
      padding: const EdgeInsetsDirectional.fromSTEB(16, 10, 12, 10),
      decoration: BoxDecoration(
        color: colors.keyBottom,
        borderRadius: BorderRadius.circular(12),
      ),
      // The buttons go below what doesn't fit beside them.
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 8,
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                link == null ? loc.mailCode : loc.mailLink,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colors.onKeyBottom,
                ),
              ),
              const SizedBox(height: 2),
              if (code case final code?) ...[
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    MailContent.groupCode(code),
                    style: theme.textTheme.headlineSmall
                        ?.merge(AuthPassTheme.monoStyle)
                        .copyWith(
                          color: colors.onKeyBottom,
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                ),
              ],
              if (link != null) ...[
                Text(
                  onlyHost ? link.host : link.toString(),
                  maxLines: onlyHost ? 1 : 4,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onKeyBottom,
                    fontFeatures: AuthPassTheme.exactCharacters,
                  ),
                ),
              ],
            ],
          ),
          if (code case final code?) ...[
            CopyButton(text: code, isSecret: true, style: style),
          ],
          if (link != null) ...[
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 4,
              children: [
                if (!onlyHost) ...[
                  IconButton(
                    icon: Icon(AppIcons.copy, color: colors.onKeyBottom),
                    tooltip: loc.mailCopyLink,
                    onPressed: () async {
                      // Often signs in whoever has it, like a code.
                      await copySecret(link.toString());
                      if (context.mounted) {
                        context.showSnackBar(loc.copiedToClipboard);
                      }
                    },
                  ),
                ],
                Tooltip(
                  message: link.toString(),
                  child: FilledButton.icon(
                    style: style,
                    icon: const Icon(AppIcons.open, size: 20),
                    label: Text(loc.mailOpenLink),
                    onPressed: () => DialogUtils.openUri(link),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
