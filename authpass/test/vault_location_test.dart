import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx/file_source_local.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:file/local.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;

class _Cloud extends Fake implements CloudStorageProvider {
  @override
  String get displayName => 'Dropbox';

  @override
  String displayPath(Map<String, String?> fileInfo) => fileInfo['path']!;
}

void main() {
  final loc = AppLocalizationsEn();

  group('on a computer', () {
    for (final (file, context, expected) in [
      (
        '/home/jane/Downloads/vault.kdbx',
        path.posix,
        'This device, Downloads folder',
      ),
      (
        r'C:\Users\Jane\Documents\vault.kdbx',
        path.windows,
        'This device, Documents folder',
      ),
      ('/vault.kdbx', path.posix, 'This device'),
      // The name of the user.
      ('/home/jane/vault.kdbx', path.posix, 'This device'),
      ('/Users/jane/vault.kdbx', path.posix, 'This device'),
      (r'C:\Users\Jane\vault.kdbx', path.windows, 'This device'),
      ('/run/media/jane/STICK/a.kdbx', path.posix, 'This device, STICK folder'),
      // The portal of Flatpak.
      ('/run/user/1000/doc/3fa9/vault.kdbx', path.posix, 'This device'),
      (
        '/Users/jane/Library/Containers/app/Data/Documents/vault.kdbx',
        path.posix,
        'This device, in AuthPass',
      ),
      (
        '/Users/jane/Library/Mobile Documents/com~apple~CloudDocs/Work/a.kdbx',
        path.posix,
        'iCloud Drive, Work folder',
      ),
      (
        '/Users/jane/Library/Mobile Documents/com~apple~CloudDocs/a.kdbx',
        path.posix,
        'iCloud Drive',
      ),
    ]) {
      test(file, () {
        expect(
          FileSourceLocal.folderLocation(loc, file, context: context),
          expected,
        );
      });
    }
  });

  test('opened in the Finder of a Mac', () {
    final source = FileSourceLocal(
      const LocalFileSystem().file('/tmp/copy.kdbx'),
      uuid: AppDataBloc.createUuid(),
      filePickerIdentifier: 'file:///Users/jane/My%20Files/vault.kdbx',
    );
    expect(source.location(loc), 'This device, My Files folder');
  }, testOn: 'posix');

  test('an address which is no path', () {
    final source = FileSourceLocal(
      const LocalFileSystem().file('/tmp/copy.kdbx'),
      uuid: AppDataBloc.createUuid(),
      filePickerIdentifier: 'file:///Users/jane/vault.kdbx#x',
    );
    expect(source.location(loc), loc.vaultLocationFilesApp);
  });

  group('chosen on a phone', () {
    for (final (uri, expected) in [
      (
        'content://com.android.externalstorage.documents/document/'
            'primary%3ADocuments%2FPrivate%2Fvault.kdbx',
        'This device, Private folder',
      ),
      (
        'content://com.android.externalstorage.documents/document/'
            'primary%3Avault.kdbx',
        'This device',
      ),
      (
        'content://com.android.providers.downloads.documents/document/12',
        'This device, Downloads folder',
      ),
      (
        'content://com.google.android.apps.docs.storage/document/acc%3D1',
        'Google Drive',
      ),
      ('content://org.example.files/42', 'From another app'),
      ('file:///private/var/mobile/a/vault.kdbx', 'In the Files app'),
      (
        'file:///private/var/mobile/Library/Mobile%20Documents/'
            'com~apple~CloudDocs/Private/vault.kdbx',
        'iCloud Drive, Private folder',
      ),
    ]) {
      test(uri, () {
        expect(FileSourceLocal.pickedLocation(loc, Uri.parse(uri)), expected);
      });
    }
  });

  group('in a cloud', () {
    for (final (file, expected) in [
      ('/Private/vault.kdbx', 'Dropbox, Private folder'),
      ('/vault.kdbx', 'Dropbox'),
      (r'/Files\Private\vault.kdbx', 'Dropbox, Private folder'),
      ('/drive/root:/My%20Files/vault.kdbx', 'Dropbox, My Files folder'),
      ('/drive/root:/vault.kdbx', 'Dropbox'),
      // Not the encoding of any text.
      ('/drive/root:/100%FF/vault.kdbx', 'Dropbox, 100%FF folder'),
      ('/drive/root:/100%/vault.kdbx', 'Dropbox, 100% folder'),
    ]) {
      test(file, () {
        final source = FileSourceCloudStorage(
          provider: _Cloud(),
          fileInfo: {'path': file},
          uuid: AppDataBloc.createUuid(),
        );
        expect(source.location(loc), expected);
      });
    }
  });

  test('of a web address leaves out the path and the login', () {
    final source = FileSourceUrl(
      Uri.parse('https://jane:synthetic@example.com/private/vault.kdbx'),
      uuid: AppDataBloc.createUuid(),
    );
    expect(source.location(loc), 'Web address, example.com');
  });
}
