import 'dart:convert';
import 'dart:typed_data';

import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/cloud_attachments.dart';
import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx/kdbx_comparison.dart';
import 'package:authpass/bloc/kdbx/vault_attachments.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass_cloud_shared/authpass_cloud_shared.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';

import 'util/attachment_cloud_util.dart';

void main() {
  final passport = KdbxKey('Passport.pdf');

  group('a vault in AuthPass Cloud', () {
    test('tells with each save which attachments it needs', () async {
      final harness = await AttachmentHarness.open();
      attachFromCloud(harness.entry, 'one', 'Passport.pdf');
      await harness.save();
      var usage = harness.server.usages.last;
      expect(usage.file.fileToken, 'token');
      expect(usage.versionToken, '2');
      expect(usage.inUse, ['one']);
      expect(usage.earlierVersions, isEmpty);
      expect(usage.remembered, isEmpty);

      harness.entry.removeBinary(passport);
      await harness.save();
      usage = harness.server.usages.last;
      expect(usage.versionToken, '3');
      expect(usage.inUse, isEmpty);
      expect(usage.earlierVersions, ['one']);

      harness.file.body.meta.historyMaxItems.set(0);
      harness.entry.setString(KdbxKeyCommon.URL, PlainValue('synthetic'));
      await harness.save();
      usage = harness.server.usages.last;
      expect(usage.inUse, isEmpty);
      expect(usage.earlierVersions, isEmpty);
      expect(usage.remembered, ['one']);
      expect(harness.server.usages, hasLength(3));
      expect(harness.server.restored, isEmpty);
    });

    test('forgets the name and key of what is gone', () async {
      final harness = await AttachmentHarness.open();
      attachFromCloud(harness.entry, 'one', 'Passport.pdf');
      await harness.save();
      harness.file.body.meta.historyMaxItems.set(0);
      harness.entry.removeBinary(passport);
      await harness.save();
      String? remembered() =>
          harness.file.body.meta.customData['${cloudAttachmentKeyPrefix}one'];
      final attachments = VaultAttachments.of(harness.file).remembered;
      expect(attachments['one']!.name, 'Passport.pdf');
      expect(attachments['one']!.entryName, 'Passport');
      expect(attachments['one']!.entry, isNull);
      expect(attachments['one']!.reference!.secret, 'synthetic-secret');

      harness.server.gone.add('one');
      await harness.save();
      expect(remembered(), contains('Passport.pdf'));
      await harness.save();
      expect(remembered(), VaultAttachments.forgotten);
      expect(VaultAttachments.of(harness.file)['one'], isNull);
      await harness.save();
      expect(harness.server.usages.last.remembered, isEmpty);
    });

    test('gets the names of older attachments', () async {
      final harness = await AttachmentHarness.open();
      harness.server.names['old'] = 'Old.pdf';
      attachFromCloud(harness.entry, 'one', 'Passport.pdf');
      harness.server.names['one'] = 'Old name.pdf';
      await harness.save();
      expect(harness.server.names, {'old': 'Old.pdf'});
      // They wait for the next save.
      expect(harness.file.hasChangesToSave, isFalse);
      expect(VaultAttachments.of(harness.file)['old'], isNull);

      await harness.save();
      final old = VaultAttachments.of(harness.file).remembered['old']!;
      expect(old.name, 'Old.pdf');
      expect(old.entryName, isEmpty);
      expect(old.reference, isNull);
      expect(harness.server.usages.last.remembered, ['old']);
      expect(harness.server.names, isEmpty);
      expect(
        VaultAttachments.of(harness.file).inUse['one']!.name,
        'Passport.pdf',
      );
    });

    test('tells it after opening, too', () async {
      final harness = await AttachmentHarness.open(
        change: (entry) => attachFromCloud(entry, 'one', 'Passport.pdf'),
      );
      expect(harness.server.usages, isEmpty);
      // What changes until then isn't in the version which was opened.
      harness.entry.removeBinary(passport);
      await Future<void>.delayed(const Duration(milliseconds: 2100));
      expect(harness.server.usages.single.versionToken, '1');
      expect(harness.server.usages.single.inUse, ['one']);
    });

    test('is saved even if it can not tell', () async {
      final harness = await AttachmentHarness.open();
      harness.cloud.signedIn = false;
      attachFromCloud(harness.entry, 'one', 'Passport.pdf');
      await harness.save();
      expect(harness.server.version, 2);
      expect(harness.server.usages, isEmpty);
    });

    test('an upload is marked until it is saved', () async {
      final harness = await AttachmentHarness.open();
      await AttachmentProviderAuthPassCloud(
        provider: harness.bloc.authPassCloud!,
        fs: harness.source as FileSourceCloudStorage,
      ).attachFile(
        entry: harness.entry,
        fileName: 'Passport.pdf',
        bytes: Uint8List(1),
      );
      expect(harness.server.unsaved, {'upload0'});
      await harness.save();
      expect(harness.server.usages.single.inUse, ['upload0']);
    });
  });

  test('a vault elsewhere asks once to keep its attachments', () async {
    final harness = await AttachmentHarness.open(elsewhere: true);
    await harness.save();
    expect(harness.server.restored, isEmpty);
    attachFromCloud(harness.entry, 'one', 'Passport.pdf');
    await harness.save();
    await harness.save();
    expect(harness.server.restored, ['one']);
    expect(harness.server.usages, isEmpty);
  });

  test('strange custom data is no attachment', () async {
    final harness = await AttachmentHarness.open();
    for (final (index, value) in [
      'no JSON',
      '[]',
      '{}',
      '{"name": 1}',
      '{"name": "a", "file": {}}',
    ].indexed) {
      harness.file.body.meta.customData['$cloudAttachmentKeyPrefix$index'] =
          value;
    }
    expect(VaultAttachments.of(harness.file).remembered, isEmpty);
    // From before AuthPass kept the key.
    harness.file.body.meta.customData['${cloudAttachmentKeyPrefix}old'] = json
        .encode({'name': 'a.txt', 'entry': 'Entry'});
    final old = VaultAttachments.of(harness.file).remembered['old']!;
    expect(old.name, 'a.txt');
    expect(old.reference, isNull);
  });

  group('the list', () {
    const inOther = AttachmentFile(
      usage: AttachmentFileUsage.inUse,
      fileToken: 'other',
      name: 'Family.kdbx',
    );

    Future<(AttachmentHarness, CloudAttachment Function(String id))> show({
      bool elsewhere = false,
    }) async {
      final harness = await AttachmentHarness.open(elsewhere: elsewhere);
      attachFromCloud(harness.entry, 'used', 'Used.pdf', size: 9);
      attachFromCloud(harness.entry, 'earlier', 'Earlier.pdf', size: 5);
      await harness.save();
      harness.entry.removeBinary(KdbxKey('Earlier.pdf'));
      harness.file.body.meta.customData['${cloudAttachmentKeyPrefix}unused'] =
          json.encode({'name': 'Unused.pdf', 'entry': 'Old'});
      return (
        harness,
        (String id) => CloudAttachment.combine(
          harness.server.attachments.values.toList(),
          harness.bloc.openedFiles.values,
        ).singleWhere((attachment) => attachment.id == id),
      );
    }

    test('says what each attachment is for', () async {
      final (harness, find) = await show();
      final server = harness.server
        ..add('used', deletable: true)
        ..add('earlier', deletable: true)
        ..add('unused', deletable: true)
        ..add('unknown', deletable: true)
        ..add('closed', files: [inOther]);
      expect(find('used').use, CloudAttachmentUse.inUse);
      expect(find('used').deletable, isFalse);
      expect(find('used').known!.entry, harness.entry);
      expect(find('earlier').use, CloudAttachmentUse.earlierVersion);
      expect(find('earlier').deletable, isTrue);
      expect(find('unused').use, CloudAttachmentUse.unused);
      expect(find('unused').known!.name, 'Unused.pdf');
      expect(find('unknown').use, CloudAttachmentUse.unknown);
      expect(find('unknown').deletable, isTrue);
      expect(find('closed').use, CloudAttachmentUse.closedVault);
      expect(find('closed').closedVault!.name, 'Family.kdbx');

      server
        ..add('unused', files: [inOther], deletable: false)
        ..add('used', deletedUntil: DateTime.utc(2027));
      expect(find('unused').use, CloudAttachmentUse.closedVault);
      expect(find('used').use, CloudAttachmentUse.inUse);
      server.add('unused', deletedUntil: DateTime.utc(2027));
      expect(find('unused').use, CloudAttachmentUse.deleted);
      expect(find('unused').known!.name, 'Unused.pdf');
    });

    test('knows the open vault by its token', () async {
      final (harness, find) = await show();
      harness.server.add(
        'unused',
        files: const [
          AttachmentFile(
            usage: AttachmentFileUsage.unknown,
            fileToken: 'token',
            name: 'Personal.kdbx',
          ),
        ],
      );
      expect(find('unused').use, CloudAttachmentUse.unused);
      expect(find('unused').deletable, isFalse);
    });

    test('keeps what a saved vault elsewhere still uses', () async {
      final (harness, find) = await show(elsewhere: true);
      harness.server.add('earlier', deletable: true);
      expect(harness.file.hasChangesToSave, isTrue);
      expect(find('earlier').use, CloudAttachmentUse.inUse);
      expect(find('earlier').isRemovedUnsaved, isTrue);
      await harness.save();
      expect(find('earlier').use, CloudAttachmentUse.earlierVersion);
    });

    test('has what the vaults know without a connection', () async {
      final (harness, _) = await show();
      final list = CloudAttachment.combine(
        null,
        harness.bloc.openedFiles.values,
      );
      expect(list.map((item) => (item.id, item.use, item.size)), [
        ('used', CloudAttachmentUse.inUse, 9),
        ('earlier', CloudAttachmentUse.earlierVersion, 5),
      ]);
      expect(list.any((item) => item.deletable), isFalse);
    });
  });

  test('the token of a vault in the list of recent files', () {
    OpenedFile file(OpenedFilesSourceType type, String path) => OpenedFile(
      (b) => b
        ..uuid = 'uuid'
        ..sourceType = type
        ..sourcePath = path
        ..name = 'Synthetic',
    );
    final path = json.encode({
      'storageId': 'cloud',
      'data': {'id': 'token', 'name': 'Personal.kdbx', 'path': null},
    });
    final vault = file(OpenedFilesSourceType.CloudStorage, path);
    expect(vault.cloudFileId('cloud'), 'token');
    expect(vault.cloudFileId('other'), isNull);
    expect(
      file(OpenedFilesSourceType.Local, '/a.kdbx').cloudFileId('cloud'),
      isNull,
    );
  });
}
