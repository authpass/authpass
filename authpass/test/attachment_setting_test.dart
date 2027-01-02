import 'dart:convert';
import 'dart:typed_data';

import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/authpasscloud/authpass_cloud_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/env/_base.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kdbx/kdbx.dart';
import 'package:simple_json_persistence/simple_json_persistence.dart';

import 'util/no_accounts_util.dart';
import 'util/test_util.dart';

class _Store extends Fake implements SimpleJsonPersistenceWithDefault<AppData> {
  _Store(this.data);
  final AppData data;
  @override
  Future<AppData> load() async => data;
}

class _AppData extends Fake implements AppDataBloc {
  _AppData(bool? enabled)
    : store = _Store(AppData((b) => b..authPassCloudAttachments = enabled));
  @override
  final _Store store;
}

class _Clouds extends Fake with NoStorageAccounts implements CloudStorageBloc {
  @override
  final Set<CloudStorageProvider> availableCloudStorage = {_Cloud()};
}

class _Analytics extends Fake implements Analytics {}

class _Helper extends Fake implements CloudStorageHelperBase {}

class _Cloud extends AuthPassCloudProvider {
  _Cloud() : super(helper: _Helper());

  @override
  Object? get signInMarker => null;

  @override
  Future<Uint8List> loadAttachment(AuthPassExternalAttachment info) async =>
      utf8.encode('content');
}

class _Local extends Fake implements FileSource {}

class _Opened extends Fake implements KdbxOpenedFile {
  _Opened(this.fileSource);
  @override
  final FileSource fileSource;
}

class _Bloc extends KdbxBloc {
  _Bloc(this.source, bool? enabled)
    : super(
        env: TestEnv(EnvSecrets.nullSecrets),
        appDataBloc: _AppData(enabled),
        analytics: _Analytics(),
        cloudStorageBloc: _Clouds(),
      );
  final FileSource source;
  @override
  KdbxOpenedFile fileForKdbxFile(KdbxFile file) => _Opened(source);
}

void main() {
  KdbxEntry createEntry() {
    final file = KdbxFormat().create(
      Credentials(ProtectedValue.fromString('synthetic')),
      'Synthetic',
    );
    final entry = KdbxEntry.create(file, file.body.rootGroup);
    file.body.rootGroup.addEntry(entry);
    return entry;
  }

  final cloud = FileSourceCloudStorage(
    provider: _Cloud(),
    fileInfo: const {'id': 'file', 'name': 'vault.kdbx'},
    uuid: 'uuid',
  );
  for (final (name, source, enabled) in [
    ('in AuthPass Cloud, turned on', cloud, true),
    ('in AuthPass Cloud, turned off', cloud, false),
    ('in AuthPass Cloud, never touched', cloud, null),
    ('elsewhere, turned on', _Local(), true),
  ]) {
    test('opens an attachment of a vault $name', () async {
      final bloc = _Bloc(source, enabled);
      final entry = createEntry();
      final info = AuthPassExternalAttachment(
        attachmentId: 'id',
        secret: 'KEY',
        format: AttachmentFormat.gzipChaCha7539,
        size: 7,
      );
      final binary = entry.createBinary(
        isProtected: false,
        name: 'a.txt',
        bytes: utf8.encode('${info.identifier}${json.encode(info.toJson())}'),
      );
      expect(utf8.decode(await bloc.readAttachment(binary)), 'content');
    });
  }

  for (final (name, source, enabled, inCloud) in [
    ('in AuthPass Cloud, turned on', cloud, true, true),
    ('in AuthPass Cloud, turned off', cloud, false, false),
    ('elsewhere, turned on', _Local(), true, false),
  ]) {
    test('where a new attachment goes for a vault $name', () async {
      final provider = await _Bloc(
        source,
        enabled,
      ).attachmentProviderForFileSource(createEntry().file);
      expect(provider is AttachmentProviderAuthPassCloud, inCloud);
    });
  }

  test('a file which only starts like a cloud attachment stays a file', () {
    final bytes = utf8.encode(
      '${AuthPassExternalAttachment.prefixIdentifier}no JSON',
    );
    final binary = createEntry().createBinary(
      isProtected: false,
      name: 'a.txt',
      bytes: bytes,
    );
    final bloc = _Bloc(cloud, true);
    expect(bloc.attachmentInfo(binary), isNull);
    expect(bloc.readAttachment(binary), completion(bytes));
  });
}
