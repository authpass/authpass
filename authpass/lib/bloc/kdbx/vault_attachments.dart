import 'dart:convert';

import 'package:authpass/bloc/kdbx/kdbx_comparison.dart';
import 'package:authpass/cloud_storage/authpasscloud/authpass_cloud_provider.dart';
import 'package:authpass/utils/constants.dart';
import 'package:kdbx/kdbx.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

/// An attachment in AuthPass Cloud, as a vault knows it. The server knows none
/// of this, except for the names of older ones.
class VaultAttachment {
  VaultAttachment({
    required this.name,
    required this.entryName,
    this.reference,
    this.entry,
  });

  final String name;

  /// The entry has it, or had it before somebody removed it. Empty if nobody
  /// knows any more.
  final String entryName;

  /// What it takes to open it. Vaults saved by older versions of AuthPass only
  /// have it as long as an entry has the attachment.
  final AuthPassExternalAttachment? reference;

  /// Null if the vault only remembers the attachment.
  final KdbxEntry? entry;

  /// For the custom data of the vault, see [cloudAttachmentKeyPrefix].
  String toCustomData() => json.encode(
    nonNls({
      'name': name,
      'entry': entryName,
      'file': reference,
    }),
  );
}

/// The attachments in AuthPass Cloud which a vault has, by their id.
class VaultAttachments {
  VaultAttachments._(this.inUse, this.earlier, this.remembered);

  factory VaultAttachments.of(KdbxFile file) {
    final inUse = <String, VaultAttachment>{};
    final earlier = <String, VaultAttachment>{};
    void add(
      Map<String, VaultAttachment> attachments,
      KdbxEntry entry,
      KdbxEntry version,
    ) {
      for (final MapEntry(key: name, value: binary) in version.binaryEntries) {
        final reference = AuthPassExternalAttachment.of(binary);
        if (reference == null) {
          continue;
        }
        attachments.putIfAbsent(
          reference.attachmentId,
          () => VaultAttachment(
            name: name.key,
            entryName: version.label ?? CharConstants.empty,
            reference: reference,
            entry: entry,
          ),
        );
      }
    }

    for (final entry in file.body.rootGroup.getAllEntries()) {
      add(inUse, entry, entry);
      // The newest first, so that its names win.
      for (final version in entry.history.reversed) {
        add(earlier, entry, version);
      }
    }
    earlier.removeWhere((id, _) => inUse.containsKey(id));
    return VaultAttachments._(
      inUse,
      earlier,
      {
        for (final MapEntry(:key, :value)
            in file.body.meta.customData.entries) ...{
          if (key.startsWith(cloudAttachmentKeyPrefix)) ...{
            if (_remembered(value) case final attachment?) ...{
              key.substring(cloudAttachmentKeyPrefix.length): attachment,
            },
          },
        },
      }..removeWhere(
        (id, _) => inUse.containsKey(id) || earlier.containsKey(id),
      ),
    );
  }

  /// In the current version of an entry.
  final Map<String, VaultAttachment> inUse;

  /// Only in the history of entries.
  final Map<String, VaultAttachment> earlier;

  /// No longer in the vault, which still knows what they were.
  final Map<String, VaultAttachment> remembered;

  VaultAttachment? operator [](String id) =>
      inUse[id] ?? earlier[id] ?? remembered[id];

  /// Replaces the name and key of an attachment which no longer exists. Custom
  /// data can't be deleted, because merging would bring it back.
  @NonNls
  static const forgotten = '{}';

  static VaultAttachment? _remembered(String customData) {
    try {
      final data = json.decode(customData) as Map<String, dynamic>;
      final name = data[nonNls('name')] as String?;
      if (name == null) {
        return null;
      }
      final file = data[nonNls('file')] as Map<String, dynamic>?;
      return VaultAttachment(
        name: name,
        entryName: data[nonNls('entry')] as String? ?? CharConstants.empty,
        reference: file == null
            ? null
            : AuthPassExternalAttachment.fromJson(file),
      );
    } catch (_) {
      // Another program can have written anything. No log, as the message can
      // quote it.
      return null;
    }
  }
}
