import 'dart:async';

import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/cloud_attachments.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/authpasscloud/authpass_cloud_provider.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/app_icons.dart';
import 'package:authpass/ui/navigation/vault_actions.dart';
import 'package:authpass/ui/screens/entry_details.dart';
import 'package:authpass/utils/connection_error.dart';
import 'package:authpass/utils/dialog_utils.dart';
import 'package:authpass/utils/format_utils.dart';
import 'package:authpass_cloud_shared/authpass_cloud_shared.dart';
import 'package:clock/clock.dart';
import 'package:collection/collection.dart';
import 'package:kdbx/kdbx.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

final _logger = Logger('cloud_attachments_settings');

enum _Status { loading, loaded, offline, signedOut, failed }

/// The attachments somebody has in AuthPass Cloud, to delete those which are no
/// longer needed.
class CloudAttachmentsSettings extends StatefulWidget {
  const CloudAttachmentsSettings({super.key, this.onEntrySelected});

  /// Leads to an entry. Null if there is no way from here.
  final ValueChanged<KdbxEntry>? onEntrySelected;

  @override
  State<CloudAttachmentsSettings> createState() =>
      _CloudAttachmentsSettingsState();
}

class _CloudAttachmentsSettingsState extends State<CloudAttachmentsSettings> {
  _Status _status = _Status.loading;
  List<AttachmentInfo>? _infos;

  AuthPassCloudProvider get _cloud => context.read<KdbxBloc>().authPassCloud!;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  /// Runs a [request] and says why it isn't possible right now.
  Future<bool> _run(
    Future<void> Function(AuthPassCloudProvider cloud) request,
  ) async {
    final cloud = _cloud;
    _Status status;
    try {
      await cloud.reach(() => request(cloud));
      return true;
    } on StorageUnreachableException {
      status = _Status.offline;
    } on CloudSignInRequiredException {
      status = _Status.signedOut;
    } catch (e) {
      // Only the type, as the message can contain the response.
      _logger.warning('Attachments not available. (${e.runtimeType})');
      status = _Status.failed;
    }
    if (mounted) {
      setState(() {
        _status = status;
        _infos = null;
      });
    }
    return false;
  }

  Future<void> _load() async {
    final id = _cloud.id;
    final tokens = context
        .read<AppData>()
        .previousFiles
        .map((file) => file.cloudFileId(id))
        .nonNulls
        .toList();
    await _run((cloud) async {
      final infos = await cloud.listAttachments(tokens);
      if (mounted) {
        setState(() {
          _status = _Status.loaded;
          _infos = infos;
        });
      }
    });
  }

  Future<void> _signIn() async {
    final loc = AppLocalizations.of(context);
    if (await DialogUtils.signInToCloud(
          context,
          title: loc.attachmentSignInTitle,
          content: loc.cloudAttachmentsSignedOut,
        ) &&
        mounted) {
      await _load();
    }
  }

  void _say(String message, {VoidCallback? undo}) {
    final loc = AppLocalizations.of(context);
    final stays = undo != null && MediaQuery.accessibleNavigationOf(context);
    ScaffoldMessenger.of(context)
      ..removeCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          persist: stays,
          showCloseIcon: stays,
          duration: Duration(seconds: undo == null ? 4 : 8),
          action: undo == null
              ? null
              : SnackBarAction(
                  label: loc.undoButtonLabel,
                  onPressed: () => scheduleMicrotask(undo),
                ),
        ),
      );
  }

  Future<void> _delete(Set<String> ids) async {
    if (ids.isEmpty) {
      return;
    }
    context.read<Analytics>().events.trackAttachmentAction('cloudDelete');
    var deleted = <String>{};
    if (!await _run(
      (cloud) async => deleted = await cloud.deleteAttachments(ids),
    )) {
      return;
    }
    if (!mounted) {
      return;
    }
    final loc = AppLocalizations.of(context);
    _say(
      deleted.length < ids.length
          ? loc.cloudAttachmentsStillNeeded(ids.length - deleted.length)
          : loc.cloudAttachmentsDeleted(deleted.length),
      undo: deleted.isEmpty ? null : () => _restore(deleted),
    );
    await _load();
  }

  Future<void> _restore(Set<String> ids) async {
    if (!mounted) {
      return;
    }
    context.read<Analytics>().events.trackAttachmentAction('cloudRestore');
    if (await _run((cloud) => cloud.restoreAttachments(ids)) && mounted) {
      _say(AppLocalizations.of(context).cloudAttachmentsRestored(ids.length));
      await _load();
    }
  }

  Future<void> _choose(
    List<CloudAttachment> attachments, {
    required bool all,
  }) async {
    final chosen = await showDialog<Set<String>>(
      context: context,
      routeSettings: const RouteSettings(
        name: '/dialog/cloudAttachments/delete', // NON-NLS
      ),
      builder: (_) => _ChooseDialog(attachments: attachments, all: all),
    );
    if (chosen != null && mounted) {
      await _delete(chosen);
    }
  }

  Future<void> _show(CloudAttachment attachment) async {
    final action = await showDialog<_FileAction>(
      context: context,
      routeSettings: const RouteSettings(
        name: '/dialog/cloudAttachments/file', // NON-NLS
      ),
      builder: (_) => _FileDialog(
        attachment: attachment,
        leadsToEntry: widget.onEntrySelected != null,
      ),
    );
    if (!mounted) {
      return;
    }
    switch (action) {
      case null:
        break;
      case _FileAction.open:
        context.read<Analytics>().events.trackAttachmentAction('cloudOpen');
        final bloc = context.read<KdbxBloc>();
        final known = attachment.known!;
        await openAttachment(
          Navigator.of(context),
          known.name,
          () => bloc.readCloudAttachment(known.reference!),
        );
      case _FileAction.showEntry:
        widget.onEntrySelected?.call(attachment.known!.entry!);
      case _FileAction.delete:
        final loc = AppLocalizations.of(context);
        final confirmed = await DialogUtils.showConfirmDialog(
          context: context,
          params: ConfirmDialogParams(
            title: loc.cloudAttachmentsDeleteTitle(1),
            content: [
              switch (attachment.use) {
                CloudAttachmentUse.earlierVersion =>
                  loc.cloudAttachmentsDeleteEarlier(
                    attachment.known!.entryName,
                  ),
                CloudAttachmentUse.unused => loc.cloudAttachmentsDeleteUnused,
                _ => loc.cloudAttachmentsDeleteUnknown,
              },
              _untilText(context),
            ].join('\n\n'), // NON-NLS
            positiveButtonText: loc.deleteAction,
          ),
        );
        if (confirmed && mounted) {
          await _delete({attachment.id});
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    if (_status == _Status.loading) {
      return const Padding(
        padding: EdgeInsets.all(48),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_status == _Status.signedOut || _status == _Status.failed) {
      final signedOut = _status == _Status.signedOut;
      return _Message(
        text: signedOut
            ? loc.cloudAttachmentsSignedOut
            : loc.cloudAttachmentsFailed,
        button: signedOut ? loc.saveSignInButton : loc.cloudAttachmentsRetry,
        onPressed: signedOut ? _signIn : _load,
      );
    }
    final attachments = CloudAttachment.combine(
      _infos,
      context.watch<OpenedKdbxFiles>().values,
    );
    final byUse = attachments.groupListsBy((attachment) => attachment.use);
    List<CloudAttachment> withUse(CloudAttachmentUse use) =>
        byUse[use] ?? const [];
    final kept = attachments
        .where((attachment) => attachment.use != CloudAttachmentUse.deleted)
        .toList();
    final deleted = withUse(CloudAttachmentUse.deleted);
    final oldNames = attachments
        .where((attachment) => attachment.info?.name != null)
        .length;
    final severalVaults =
        kept.map((attachment) => attachment.vault).nonNulls.toSet().length > 1;

    List<Widget> section(
      CloudAttachmentUse use, {
      required String title,
      String? text,
      Widget? action,
    }) => [
      if (withUse(use) case final items when items.isNotEmpty) ...[
        _Heading(title: title, text: text, action: action),
        for (final item in items) ...[
          _AttachmentTile(
            attachment: item,
            showVault: severalVaults,
            onTap: () => _show(item),
          ),
        ],
      ],
    ];

    /// Leads to [_choose] if anything can be deleted.
    Widget? deleteButton(CloudAttachmentUse use, {required bool all}) {
      final items = withUse(use).where((item) => item.deletable).toList();
      return items.isEmpty
          ? null
          : TextButton(
              onPressed: () => _choose(items, all: all),
              child: Text(
                all
                    ? loc.cloudAttachmentsDeleteAll(items.length)
                    : loc.cloudAttachmentsChoose,
              ),
            );
    }

    final closed = withUse(CloudAttachmentUse.closedVault).groupListsBy(
      (attachment) => (
        attachment.closedVault!.fileToken,
        attachment.closedVault!.name,
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_status == _Status.offline) ...[
          _Message(
            text: loc.cloudAttachmentsOffline,
            button: loc.cloudAttachmentsRetry,
            onPressed: _load,
          ),
        ] else if (kept.isEmpty) ...[
          _Message(text: loc.cloudAttachmentsEmpty),
        ] else ...[
          _Heading(
            title: _sumText(loc, kept),
            text: oldNames == 0
                ? loc.cloudAttachmentsEncrypted
                : loc.cloudAttachmentsOldNames(oldNames),
          ),
        ],
        ...section(
          CloudAttachmentUse.unused,
          title: loc.cloudAttachmentsUnused,
          text: loc.cloudAttachmentsUnusedText,
          action: deleteButton(CloudAttachmentUse.unused, all: true),
        ),
        ...section(
          CloudAttachmentUse.earlierVersion,
          title: loc.cloudAttachmentsEarlier,
          text: loc.cloudAttachmentsEarlierText,
          action: deleteButton(CloudAttachmentUse.earlierVersion, all: false),
        ),
        ...section(CloudAttachmentUse.inUse, title: loc.cloudAttachmentsInUse),
        if (closed.isNotEmpty) ...[
          _Heading(
            title: loc.cloudAttachmentsClosed,
            text: loc.cloudAttachmentsClosedText,
          ),
          for (final MapEntry(key: (token, name), value: items)
              in closed.entries) ...[
            ListTile(
              leading: const Icon(AppIcons.file),
              title: Text(name ?? loc.cloudAttachmentsOtherVault),
              subtitle: Text(_sumText(loc, items)),
              trailing: token == null
                  ? null
                  : TextButton(
                      onPressed: () => openAnotherVault(context),
                      child: Text(loc.cloudAttachmentsOpenVault),
                    ),
            ),
          ],
        ],
        ...section(
          CloudAttachmentUse.unknown,
          title: loc.cloudAttachmentsUnknown,
          text: loc.cloudAttachmentsUnknownText,
        ),
        if (deleted.isNotEmpty) ...[
          const SizedBox(height: 16),
          ExpansionTile(
            leading: const Icon(AppIcons.delete),
            title: Text(loc.cloudAttachmentsDeletedTitle),
            subtitle: Text(loc.cloudAttachmentsDeletedText(deleted.length)),
            shape: const Border(),
            children: [
              for (final item in deleted) ...[
                ListTile(
                  title: Text(_nameOf(loc, item)),
                  subtitle: Text(
                    loc.cloudAttachmentsGoneOn(
                      context.read<FormatUtils>().formatDay(
                        item.info!.deletedUntil!,
                      ),
                    ),
                  ),
                  trailing: TextButton(
                    onPressed: () => _restore({item.id}),
                    child: Text(loc.cloudAttachmentsRestore),
                  ),
                ),
              ],
            ],
          ),
        ],
      ],
    );
  }
}

String _nameOf(AppLocalizations loc, CloudAttachment attachment) =>
    attachment.known?.name ??
    attachment.info?.name ??
    loc.cloudAttachmentsUnknownFile;

String _sizeText(AppLocalizations loc, int bytes) => bytes < 1000 * 1000
    ? loc.sizeKilobytes((bytes / 1000).ceil())
    : loc.sizeMegabytes(bytes / (1000 * 1000));

/// How many there are and how large they are together.
String _sumText(AppLocalizations loc, List<CloudAttachment> attachments) =>
    loc.cloudAttachmentsSum(
      attachments.length,
      _sizeText(loc, attachments.map((attachment) => attachment.size).sum),
    );

/// Until when something deleted now can be brought back.
String _untilText(BuildContext context) =>
    AppLocalizations.of(context).cloudAttachmentsDeleteUntil(
      context.read<FormatUtils>().formatDay(
        clock.now().add(const Duration(days: 30)),
      ),
    );

/// Where [attachment] is or was, for those which a vault knows.
String? _placeOf(AppLocalizations loc, CloudAttachment attachment) {
  final entryName = attachment.known?.entryName;
  if (entryName == null || entryName.isEmpty) {
    return null;
  }
  return switch (attachment.use) {
    CloudAttachmentUse.inUse => entryName,
    CloudAttachmentUse.earlierVersion => loc.cloudAttachmentsEarlierOf(
      entryName,
    ),
    _ => loc.cloudAttachmentsWasIn(entryName),
  };
}

class _Heading extends StatelessWidget {
  const _Heading({required this.title, this.text, this.action});

  final String title;
  final String? text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 8, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(title, style: theme.textTheme.titleMedium),
                ),
              ),
              ?action,
            ],
          ),
          if (text case final text?) ...[
            Padding(
              padding: const EdgeInsetsDirectional.only(top: 4, end: 8),
              child: Text(
                text,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.text, this.button, this.onPressed});

  final String text;
  final String? button;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(text),
        if (button case final button?) ...[
          const SizedBox(height: 12),
          FilledButton.tonal(onPressed: onPressed, child: Text(button)),
        ],
      ],
    ),
  );
}

class _AttachmentTile extends StatelessWidget {
  const _AttachmentTile({
    required this.attachment,
    required this.showVault,
    required this.onTap,
  });

  final CloudAttachment attachment;
  final bool showVault;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final format = context.watch<FormatUtils>();
    return ListTile(
      leading: const Icon(AppIcons.attachment),
      title: Text(_nameOf(loc, attachment)),
      subtitle: Text(
        [
          ?_placeOf(loc, attachment),
          if (showVault) ...[?attachment.vault?.fileSource.displayName],
          if (attachment.info case final info?) ...[
            format.formatDay(info.createdAt),
          ],
        ].join(nonNls(' · ')),
      ),
      trailing: Text(_sizeText(loc, attachment.size)),
      onTap: onTap,
    );
  }
}

enum _FileAction { open, showEntry, delete }

class _FileDialog extends StatelessWidget {
  const _FileDialog({required this.attachment, required this.leadsToEntry});

  final CloudAttachment attachment;
  final bool leadsToEntry;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final format = context.watch<FormatUtils>();
    final known = attachment.known;
    final info = attachment.info;
    final offline = info == null;
    final isInUse = attachment.use == CloudAttachmentUse.inUse;

    TextButton action(_FileAction action, String label) => TextButton(
      onPressed: () => Navigator.of(context).pop(action),
      child: Text(label),
    );

    return AlertDialog(
      title: Text(_nameOf(loc, attachment)),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          spacing: 12,
          children: [
            Text(
              switch (attachment.use) {
                CloudAttachmentUse.inUse when attachment.isRemovedUnsaved =>
                  loc.cloudAttachmentsInfoNotSaved(known!.entryName),
                CloudAttachmentUse.inUse => loc.cloudAttachmentsInfoInUse(
                  known!.entryName,
                ),
                CloudAttachmentUse.earlierVersion =>
                  loc.cloudAttachmentsInfoEarlier(known!.entryName),
                CloudAttachmentUse.unused when known!.entryName.isEmpty =>
                  loc.cloudAttachmentsInfoNoEntry,
                CloudAttachmentUse.unused => loc.cloudAttachmentsInfoUnused(
                  known!.entryName,
                ),
                _ => loc.cloudAttachmentsInfoUnknown,
              },
            ),
            if (!isInUse && attachment.isInSavedState) ...[
              Text(loc.cloudAttachmentsInfoSavedState),
            ],
            if (!isInUse && !offline && !attachment.deletable) ...[
              Text(loc.cloudAttachmentsInfoNotYet),
            ],
            for (final (label, value) in [
              (loc.cloudAttachmentsSize, _sizeText(loc, attachment.size)),
              if (info != null) ...[
                (loc.cloudAttachmentsAdded, format.formatDay(info.createdAt)),
              ],
              if (attachment.vault case final vault?) ...[
                (loc.entryVault, vault.fileSource.displayName),
              ] else if (info?.seenAt case final seenAt?) ...[
                (loc.cloudAttachmentsSeen, format.formatDay(seenAt)),
              ],
            ]) ...[
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  Text(value),
                ],
              ),
            ],
          ],
        ),
      ),
      actions: [
        if (attachment.deletable) ...[
          action(_FileAction.delete, loc.deleteAction),
        ],
        if (known?.entry != null && leadsToEntry) ...[
          action(_FileAction.showEntry, loc.cloudAttachmentsShowEntry),
        ],
        if (known?.reference != null && !offline) ...[
          action(_FileAction.open, loc.entryAttachmentOpenActionLabel),
        ],
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(MaterialLocalizations.of(context).closeButtonLabel),
        ),
      ],
    );
  }
}

/// Shows what will be deleted, and lets somebody keep some of it. Returns the
/// ids of what to delete.
class _ChooseDialog extends StatefulWidget {
  const _ChooseDialog({required this.attachments, required this.all});

  final List<CloudAttachment> attachments;

  /// Whether to start with all of them.
  final bool all;

  @override
  State<_ChooseDialog> createState() => _ChooseDialogState();
}

class _ChooseDialogState extends State<_ChooseDialog> {
  late final Set<String> _chosen = {
    if (widget.all) ...widget.attachments.map((attachment) => attachment.id),
  };

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(loc.cloudAttachmentsDeleteTitle(widget.attachments.length)),
      contentPadding: const EdgeInsets.symmetric(vertical: 16),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Column(
            children: [
              for (final attachment in widget.attachments) ...[
                CheckboxListTile(
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(_nameOf(loc, attachment)),
                  subtitle: Text(
                    [
                      ?_placeOf(loc, attachment),
                      _sizeText(loc, attachment.size),
                    ].join(nonNls(' · ')),
                  ),
                  value: _chosen.contains(attachment.id),
                  onChanged: (value) => setState(() {
                    if (value ?? false) {
                      _chosen.add(attachment.id);
                    } else {
                      _chosen.remove(attachment.id);
                    }
                  }),
                ),
              ],
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
                child: Text(_untilText(context)),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
        ),
        TextButton(
          onPressed: _chosen.isEmpty
              ? null
              : () => Navigator.of(context).pop(_chosen),
          child: Text(loc.deleteAction),
        ),
      ],
    );
  }
}
