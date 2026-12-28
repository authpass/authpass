import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx/vault_attachments.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/authpasscloud/authpass_cloud_provider.dart';
import 'package:authpass_cloud_shared/authpass_cloud_shared.dart';
import 'package:collection/collection.dart';

/// What is known about the use of an attachment in AuthPass Cloud.
enum CloudAttachmentUse {
  /// An open vault remembers it, but nothing has it any more.
  unused,

  /// Only the history of an entry has it.
  earlierVersion,
  inUse,

  /// A vault which is not open has it, or might have it.
  closedVault,

  /// No open vault knows it, and AuthPass Cloud knows no vault either.
  unknown,
  deleted,
}

/// An attachment in AuthPass Cloud, with what the server and the open vaults
/// say about it.
class CloudAttachment {
  CloudAttachment({
    required this.id,
    required this.size,
    required this.use,
    this.info,
    this.known,
    this.vault,
    this.closedVault,
  });

  final String id;
  final int size;
  final CloudAttachmentUse use;

  /// Null without a connection.
  final AttachmentInfo? info;

  /// The name and entry, which only the vault knows.
  final VaultAttachment? known;

  /// The open vault of [known].
  final KdbxOpenedFile? vault;

  /// Only for [CloudAttachmentUse.closedVault].
  final AttachmentFile? closedVault;

  /// Whether only the stored vault still uses it, as this isn't saved yet.
  bool get isRemovedUnsaved =>
      use == CloudAttachmentUse.inUse &&
      !VaultAttachments.of(vault!.kdbxFile).inUse.containsKey(id);

  bool get deletable =>
      (info?.deletable ?? false) && use != CloudAttachmentUse.inUse;

  /// Whether AuthPass Cloud keeps an earlier state of a vault which has it.
  bool get isInSavedState =>
      info?.files.any(
        (file) => file.usage == AttachmentFileUsage.savedState,
      ) ??
      false;

  /// Combines what the server has with what the open [vaults] know, the largest
  /// first. Without a connection, [infos] is null.
  static List<CloudAttachment> combine(
    List<AttachmentInfo>? infos,
    Iterable<KdbxOpenedFile> vaults,
  ) {
    final known = [
      for (final vault in vaults) ...[
        (vault: vault, attachments: VaultAttachments.of(vault.kdbxFile)),
      ],
    ];
    if (infos == null) {
      return [
        for (final (:vault, :attachments) in known) ...[
          for (final (use, all) in [
            (CloudAttachmentUse.inUse, attachments.inUse),
            (CloudAttachmentUse.earlierVersion, attachments.earlier),
          ]) ...[
            for (final MapEntry(key: id, :value) in all.entries) ...[
              CloudAttachment(
                id: id,
                size: value.reference?.size ?? 0,
                use: use,
                known: value,
                vault: vault,
              ),
            ],
          ],
        ],
      ]..sort((a, b) => b.size.compareTo(a.size));
    }
    final openTokens = {
      for (final vault in vaults) ...[
        if (_cloudToken(vault) case final token?) ...[token],
      ],
    };

    CloudAttachment combined(AttachmentInfo info) {
      final id = info.attachmentToken;
      CloudAttachment? inVault(
        CloudAttachmentUse use,
        VaultAttachment? Function(
          VaultAttachments attachments,
          KdbxOpenedFile vault,
        )
        find,
      ) {
        for (final (:vault, :attachments) in known) {
          if (find(attachments, vault) case final found?) {
            return CloudAttachment(
              id: id,
              size: info.size,
              use: use,
              info: info,
              known: found,
              vault: vault,
            );
          }
        }
        return null;
      }

      CloudAttachment? inClosedVault(Set<AttachmentFileUsage> usages) {
        final file = info.files.firstWhereOrNull(
          (file) =>
              usages.contains(file.usage) &&
              !openTokens.contains(file.fileToken),
        );
        return file == null
            ? null
            : CloudAttachment(
                id: id,
                size: info.size,
                use: CloudAttachmentUse.closedVault,
                info: info,
                closedVault: file,
              );
      }

      return inVault(
            CloudAttachmentUse.inUse,
            (attachments, vault) =>
                attachments.inUse[id] ??
                // AuthPass Cloud doesn't know that the saved vault, which is
                // elsewhere, still uses it.
                (vault.kdbxFile.hasChangesToSave && _cloudToken(vault) == null
                    ? attachments.earlier[id]
                    : null),
          ) ??
          (info.deletedUntil != null
              ? inVault(
                      CloudAttachmentUse.deleted,
                      (attachments, _) => attachments[id],
                    ) ??
                    CloudAttachment(
                      id: id,
                      size: info.size,
                      use: CloudAttachmentUse.deleted,
                      info: info,
                    )
              : null) ??
          inClosedVault({
            AttachmentFileUsage.inUse,
            AttachmentFileUsage.unknown,
          }) ??
          inVault(
            CloudAttachmentUse.earlierVersion,
            (attachments, _) => attachments.earlier[id],
          ) ??
          inClosedVault({AttachmentFileUsage.earlierVersion}) ??
          inVault(
            CloudAttachmentUse.unused,
            (attachments, _) => attachments.remembered[id],
          ) ??
          CloudAttachment(
            id: id,
            size: info.size,
            use: CloudAttachmentUse.unknown,
            info: info,
          );
    }

    return infos.map(combined).sortedBy<num>((item) => -item.size);
  }

  static String? _cloudToken(KdbxOpenedFile vault) {
    final source = vault.fileSource;
    return source is FileSourceCloudStorage &&
            source.provider is AuthPassCloudProvider
        ? AuthPassCloudProvider.fileTokenOf(source)
        : null;
  }
}
