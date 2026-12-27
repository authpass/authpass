import 'dart:async';

import 'package:authpass/bloc/kdbx/file_source.dart';
import 'package:authpass/bloc/kdbx/file_source_cloud_storage.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/widgets/storage_access.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

/// A storage with a plain sign-in, like Dropbox.
class _Provider extends Fake implements CloudStorageProvider {
  int signIns = 0;
  bool accepts = true;

  @override
  String get displayName => 'Test Drive';

  @override
  Future<bool> startAuth<
    RESULT extends UserAuthenticationPromptResult,
    DATA extends UserAuthenticationPromptData<RESULT>
  >(PromptUserForCode<RESULT, DATA> prompt) async {
    signIns++;
    return accepts;
  }
}

class _Opened extends Fake implements KdbxOpenedFile {}

class _Bloc extends Fake implements KdbxBloc {
  final changed = StreamController<void>.broadcast();
  final pending = <FileSourceCloudStorage>[];
  final opened = _Opened();
  int reloads = 0;

  @override
  Stream<void> get accessRequiredChanged => changed.stream;

  @override
  FileSourceCloudStorage? takeAccessRequired() =>
      pending.isEmpty ? null : pending.removeAt(0);

  @override
  KdbxOpenedFile? fileForFileSource(FileSource fileSource) => opened;

  @override
  Stream<ReloadStatus> reload(KdbxOpenedFile file) {
    expect(file, same(opened));
    reloads++;
    return Stream.value(ReloadStatus.merged);
  }
}

void main() {
  late _Bloc bloc;
  late _Provider provider;
  final navigator = GlobalKey<NavigatorState>();
  final question = find.text('To open this vault, sign in to Test Drive.');

  setUp(() {
    bloc = _Bloc();
    provider = _Provider();
  });
  tearDown(() => bloc.changed.close());

  FileSourceCloudStorage source(String uuid) => FileSourceCloudStorage(
    provider: provider,
    fileInfo: const {'id': '1', 'name': 'a.kdbx'},
    uuid: uuid,
  );

  /// Opens the way unlocking does, which replaces the screen with the main one.
  Future<void> pumpMain(WidgetTester tester) async {
    await tester.pumpWidget(
      Provider<KdbxBloc>.value(
        value: bloc,
        child: MaterialApp(
          navigatorKey: navigator,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const Text('select file'),
        ),
      ),
    );
    unawaited(
      navigator.currentState!.pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => const StorageAccessWatcher(
            child: Scaffold(body: Text('main')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('asks about a vault opened before, and loads it again', (
    tester,
  ) async {
    bloc.pending.add(source('1'));
    await pumpMain(tester);
    expect(question, findsOneWidget);
    await tester.tap(find.text('Login to Test Drive'));
    await tester.pumpAndSettle();
    expect(provider.signIns, 1);
    expect(bloc.reloads, 1);
    expect(question, findsNothing);
  });

  testWidgets('asks about one vault after the other', (tester) async {
    await pumpMain(tester);
    expect(question, findsNothing);
    bloc.pending.addAll([source('1'), source('2')]);
    bloc.changed
      ..add(null)
      ..add(null);
    await tester.pumpAndSettle();
    expect(question, findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(question, findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(question, findsNothing);
    expect(provider.signIns, 0);
    expect(bloc.reloads, 0);
  });

  testWidgets('keeps the copy if the sign-in is cancelled', (tester) async {
    provider.accepts = false;
    bloc.pending.add(source('1'));
    await pumpMain(tester);
    await tester.tap(find.text('Login to Test Drive'));
    await tester.pumpAndSettle();
    expect(provider.signIns, 1);
    expect(bloc.reloads, 0);
  });
}
