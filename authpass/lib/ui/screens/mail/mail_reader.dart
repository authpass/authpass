import 'dart:async';

import 'package:authpass/bloc/authpass_cloud_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/theme.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/navigation/app_navigation.dart';
import 'package:authpass/ui/screens/mail/address_card.dart';
import 'package:authpass/ui/screens/mail/found_band.dart';
import 'package:authpass/ui/screens/mail/mail_actions.dart';
import 'package:authpass/ui/screens/mail/mail_overview.dart';
import 'package:authpass/ui/screens/mail/mail_time.dart';
import 'package:authpass/ui/widgets/authpass_scrollbar.dart';
import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:authpass/utils/extension_methods.dart';
import 'package:authpass/utils/mail_content.dart';
import 'package:authpass/utils/path_utils.dart';
import 'package:authpass_cloud_shared/authpass_cloud_shared.dart';
import 'package:enough_mail/enough_mail.dart' hide MailAddress;
import 'package:flutter_linkify/flutter_linkify.dart';
import 'package:flutter_widget_from_html/flutter_widget_from_html.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_file/open_file.dart';
import 'package:path/path.dart' as path;
import 'package:provider/provider.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

final _logger = Logger('mail_reader');

/// One mail. It counts as read as soon as its text is there.
class MailReader extends StatefulWidget {
  MailReader({
    required this.message,
    required this.overview,
    this.onBack,
  }) : super(key: ValueKey(message.id));

  final EmailMessage message;
  final MailOverview overview;

  /// Leads back to the list, if that is not beside this.
  final VoidCallback? onBack;

  @override
  State<MailReader> createState() => _MailReaderState();
}

class _MailReaderState extends State<MailReader> {
  late Future<LoadedMail> _loading;
  bool _designed = false;
  bool _forwarding = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _loading = _read()..ignore();
  }

  Future<LoadedMail> _read() async {
    final bloc = context.read<AuthPassCloudBloc>();
    final message = widget.message;
    final mail = await bloc.loadMail(message);
    if (!message.isRead) {
      unawaited(_markRead(bloc, message));
    }
    return mail;
  }

  static Future<void> _markRead(
    AuthPassCloudBloc bloc,
    EmailMessage message,
  ) async {
    try {
      await bloc.markMail(message, isRead: true);
    } catch (error, stackTrace) {
      // It stays new, which is no reason to bother anybody.
      _logger.warning('Unable to mark as read.', error, stackTrace);
    }
  }

  Future<void> _forward() async {
    setState(() => _forwarding = true);
    await forwardMail(context, widget.message);
    if (mounted) {
      setState(() => _forwarding = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final message = widget.message;
    final address = widget.overview.addressOf(message);
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: widget.onBack == null
            ? null
            : BackButton(onPressed: widget.onBack),
        titleSpacing: 0,
        title: Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            Flexible(
              child: TextButton.icon(
                icon: const Icon(AppIcons.forward, size: 20),
                label: Text(loc.mailForward, overflow: TextOverflow.ellipsis),
                onPressed: _forwarding ? null : _forward,
              ),
            ),
            Flexible(
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: theme.colorScheme.error,
                ),
                icon: const Icon(AppIcons.delete, size: 20),
                label: Text(loc.deleteAction, overflow: TextOverflow.ellipsis),
                onPressed: () => deleteMail(context, message),
              ),
            ),
            const SizedBox(width: 8),
          ],
        ),
      ),
      body: AuthPassScrollbar(
        builder: (context, scrollController) => SingleChildScrollView(
          controller: scrollController,
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          child: Align(
            alignment: AlignmentDirectional.topStart,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: Breakpoints.maxTextWidth,
              ),
              child: FutureBuilder(
                future: _loading,
                builder: (context, snapshot) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Semantics(
                      header: true,
                      child: SelectableText(
                        withoutDirections(
                              message.subject,
                            ).trim().nullIfBlank() ??
                            loc.mailNoSubject,
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    _From(
                      message: message,
                      address: address,
                      content: snapshot.data?.content,
                    ),
                    const SizedBox(height: 16),
                    if (snapshot.data case final mail?) ...[
                      ..._content(context, mail, address),
                    ] else if (snapshot.error is UnreadableMail) ...[
                      Text(loc.mailUnreadable),
                    ] else if (snapshot.hasError) ...[
                      LoadingFailed(
                        error: snapshot.error!,
                        onRetry: () => setState(_load),
                      ),
                    ] else ...[
                      const Padding(
                        padding: EdgeInsets.all(32),
                        child: Center(child: CircularProgressIndicator()),
                      ),
                    ],
                    if (address != null) ...[
                      _Heading(loc.mailSentTo),
                      AddressCard(
                        address: address,
                        overview: widget.overview,
                        showName: true,
                      ),
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: TextButton(
                          style: TextButton.styleFrom(
                            padding: EdgeInsets.zero,
                          ),
                          onPressed: () => context
                              .read<AppNavigation>()
                              .showMail(address.address),
                          child: Text(loc.mailAllToAddress),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Iterable<Widget> _content(
    BuildContext context,
    LoadedMail mail,
    OwnAddress? address,
  ) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final content = mail.content;
    final html = content.html;
    final from = content.from?.email;
    final websites = address?.websites ?? const <String>[];
    final isStranger =
        address?.entry != null &&
        from != null &&
        senderBelongsToWebsites(from, websites) == false;
    // The band looks like advice to open it.
    final link = switch (content.link) {
      final link?
          when !isStranger && belongsToWebsites(link.host, websites) != false =>
        link,
      _ => null,
    };
    return [
      if (isStranger) ...[
        _Stranger(
          domain: withoutDirections(domainOf(from)),
          address: address!,
        ),
        const SizedBox(height: 16),
      ],
      if (content.code case final code?) ...[
        FoundBand.code(code),
        const SizedBox(height: 16),
      ] else if (link != null) ...[
        FoundBand.link(link),
        const SizedBox(height: 16),
      ],
      if (html != null) ...[
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              _designed ? loc.mailDesigned : loc.mailPlainText,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            TextButton(
              onPressed: () => setState(() => _designed = !_designed),
              child: Text(
                _designed ? loc.mailShowPlainText : loc.mailShowDesigned,
              ),
            ),
          ],
        ),
      ],
      if (html != null && _designed) ...[
        // Its colors expect a white page.
        Theme(
          data: authPassLightTheme,
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: colors.outlineVariant),
            ),
            child: HtmlWidget(
              html,
              textStyle: authPassLightTheme.textTheme.bodyMedium,
              onTapUrl: DialogUtils.openUrl,
            ),
          ),
        ),
      ] else ...[
        SelectableLinkify(
          text: content.text.isEmpty ? loc.mailNoText : content.text,
          options: const LinkifyOptions(humanize: false),
          onOpen: (link) => DialogUtils.openUrl(link.url),
          style: theme.textTheme.bodyLarge?.copyWith(
            fontFeatures: AuthPassTheme.exactCharacters,
          ),
        ),
        if (content.isCut) ...[
          const SizedBox(height: 12),
          Text(loc.mailTextCut, style: theme.textTheme.labelLarge),
        ],
      ],
      if (content.attachments.isNotEmpty) ...[
        _Heading(loc.mailAttachments),
        for (final attachment in content.attachments) ...[
          _Attachment(mail: mail.mime, info: attachment),
        ],
      ],
    ];
  }
}

/// Says what did not load, and tries again.
class LoadingFailed extends StatelessWidget {
  const LoadingFailed({super.key, required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            loc.errorDuringNetworkCall(error.toString()),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          FilledButton.tonal(
            onPressed: onRetry,
            child: Text(loc.retryDialogActionLabel),
          ),
        ],
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 28, bottom: 8),
      child: Semantics(
        header: true,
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

/// To which entry somebody wrote, who, and when.
class _From extends StatelessWidget {
  const _From({
    required this.message,
    required this.address,
    required this.content,
  });

  final EmailMessage message;
  final OwnAddress? address;
  final MailContent? content;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final from = content?.from;
    final secondary = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final email = withoutDirections(from?.email ?? CharConstants.empty);
    final name = withoutDirections(
      from?.personalName ?? CharConstants.empty,
    ).trim().nullIfBlank();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        OwnAddressAvatar(address: address),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 2,
            children: [
              if (address case final address?) ...[
                Text(
                  address.name,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              if (from != null) ...[
                // The address is always there, because the name can be anything.
                // Its letters must not change the order of the address.
                SelectableText(
                  name == null ? email : nonNls('\u2068$name\u2069 <$email>'),
                  style: secondary,
                ),
              ],
              Text(
                mailDateAndTime(context, message.createdAt),
                style: secondary,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Somebody else got to know the address of an entry.
class _Stranger extends StatelessWidget {
  const _Stranger({required this.domain, required this.address});

  final String domain;
  final OwnAddress address;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      decoration: BoxDecoration(
        color: colors.warningContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(AppIcons.warning, color: colors.warning),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  loc.mailWarningTitle(address.name),
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: 4),
                Text(loc.mailWarningBody(domain, address.name)),
                if (address.isOff) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      loc.mailIsOff,
                      style: theme.textTheme.labelLarge,
                    ),
                  ),
                ] else ...[
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: colors.warning,
                      padding: EdgeInsets.zero,
                    ),
                    onPressed: () =>
                        setReceivesMail(context, address, receives: false),
                    child: Text(loc.mailTurnOff),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Attachment extends StatelessWidget {
  const _Attachment({required this.mail, required this.info});

  final MimeMessage mail;
  final ContentInfo info;

  /// Without a folder, which the sender could have put there.
  String get _name {
    final name = path.windows.basename(
      path.posix.basename(
        withoutDirections(info.fileName ?? CharConstants.empty),
      ),
    );
    return _noName.hasMatch(name) ? nonNls('attachment') : name;
  }

  static final _noName = RegExp(r'^[.\s]*$'); // NON-NLS

  Future<void> _open() async {
    final file = await PathUtils().saveToTempDirectory(
      mail.getPart(info.fetchId)!.decodeContentBinary()!,
      dirPrefix: nonNls('openbinary'),
      fileName: _name,
    );
    final result = await OpenFile.open(file.path);
    _logger.fine('Opened an attachment: ${result.type}');
  }

  @override
  Widget build(BuildContext context) {
    final isPdf =
        info.contentType?.mediaType.sub == MediaSubtype.applicationPdf;
    return Card.outlined(
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        leading: Icon(isPdf ? AppIcons.filePdf : AppIcons.attachment),
        title: Text(_name),
        trailing: const Icon(AppIcons.open, size: 20),
        onTap: () => tryMailAction(context, _open),
      ),
    );
  }
}
