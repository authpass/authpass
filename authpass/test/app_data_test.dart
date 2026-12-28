import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:flutter_test/flutter_test.dart';

OpenedFile _openedFile([void Function(OpenedFileBuilder b)? updates]) =>
    OpenedFile(
      (b) => b
        ..uuid = 'uuid'
        ..sourceType = OpenedFilesSourceType.Local
        ..sourcePath = '/tmp/test.kdbx'
        ..name = 'test'
        ..update(updates ?? (_) {}),
    );

void main() {
  group('autofill opt out', () {
    test('Android document identity survives another picker cache path', () {
      final excluded = _openedFile(
        (b) => b
          ..filePickerIdentifier = 'content://fixture/document/1'
          ..autofillEnabled = false,
      );
      final selected = _openedFile(
        (b) => b
          ..uuid = 'new'
          ..sourcePath = '/cache/another'
          ..filePickerIdentifier =
              '{"identifier":"content://fixture/document/1"}',
      );
      expect(selected.isSameFileAs(excluded), isTrue);
      final data = AppData((b) => b.previousFiles.add(excluded));
      final previous = data.recentAndroidDocument(
        selected.filePickerIdentifier!,
      );
      expect(previous?.uuid, excluded.uuid);
      expect(previous?.autofillEnabledOrDefault, isFalse);
      expect(
        data.recentAndroidDocument('{"uri":"content://fixture/document/1"}'),
        same(excluded),
      );
      expect(data.recentAndroidDocument('{"bad-data"'), isNull);
      final unrelated = excluded.rebuild(
        (b) => b.filePickerIdentifier = 'content://fixture/document/2',
      );
      expect(unrelated.isSameFileAs(excluded), isFalse);
      expect(
        data.recentAndroidDocument(unrelated.filePickerIdentifier!),
        isNull,
      );
    });

    test('iOS makes another temporary copy of the same file', () {
      OpenedFile chosen(String path, String uri) => _openedFile(
        (b) => b
          ..uuid = path
          ..sourcePath = path
          ..filePickerIdentifier = '{"identifier":"$path","uri":"$uri"}',
      );
      final first = chosen('/tmp/a', 'file:///private/var/vault.kdbx');
      final again = chosen('/tmp/b', 'file:///private/var/vault.kdbx');
      final other = chosen('/tmp/a', 'file:///private/var/other.kdbx');
      expect(first.isSameFileAs(again), isTrue);
      expect(first.isSameFileAs(other), isFalse);
      // Only Android gives a file which is open the same uuid again.
      final data = AppData((b) => b.previousFiles.add(first));
      expect(data.recentAndroidDocument(again.filePickerIdentifier!), isNull);
    });

    test('finds the record of the same file', () {
      FileSourceUrl source(String url, String uuid) =>
          FileSourceUrl(Uri.parse(url), uuid: uuid);
      const url = 'https://example.com/a.kdbx';
      final known = OpenedFile.fromFileSource(source(url, 'known'), 'A');
      final data = AppData((b) => b.previousFiles.add(known));
      expect(data.recentFileLike(source(url, 'new')), same(known));
      expect(
        data.recentFileLike(source('https://example.com/b.kdbx', 'new')),
        isNull,
      );
    });

    test('a database nobody chose for is offered', () {
      expect(_openedFile().autofillEnabledOrDefault, isTrue);
    });

    test('switching it off is remembered', () {
      final file = _openedFile((b) => b..autofillEnabled = false);
      expect(file.autofillEnabledOrDefault, isFalse);
    });

    // The default flipped from off to on. Anyone who had already switched it
    // off stored `false` and has to keep it: only "never chose" may become on,
    // or the change would silently re-enable autofill for the people who
    // deliberately said no.
    test('surviving a round trip, so the default cannot undo the choice', () {
      final stored = serializers.serialize(
        _openedFile((b) => b..autofillEnabled = false),
      );
      final restored = serializers.deserialize(stored)! as OpenedFile;
      expect(restored.autofillEnabledOrDefault, isFalse);
    });

    test('an explicit yes round trips too', () {
      final stored = serializers.serialize(
        _openedFile((b) => b..autofillEnabled = true),
      );
      final restored = serializers.deserialize(stored)! as OpenedFile;
      expect(restored.autofillEnabledOrDefault, isTrue);
    });
  });
}
