import 'dart:async';
import 'dart:convert';

import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_ui.dart';
import 'package:authpass/cloud_storage/webdav/webdav_models.dart';
import 'package:authpass/cloud_storage/webdav/webdav_provider.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/widgets/link_button.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../util/memory_cloud_helper.dart';
import '../util/no_accounts_util.dart';

/// An answer of WebDAV with the [folders] and [files] in [parent].
http.Response _listing(
  String parent, {
  List<String> folders = const [],
  List<String> files = const [],
}) => http.Response(
  '<d:multistatus xmlns:d="DAV:">'
  '${[
    for (final href in [
      parent,
      for (final folder in folders) ...['$parent$folder/'],
    ]) ...['<d:response><d:href>$href</d:href><d:resourcetype><d:collection/></d:resourcetype></d:response>'],
    for (final file in files) ...['<d:response><d:href>$parent$file</d:href><d:resourcetype/></d:response>'],
  ].join()}'
  '</d:multistatus>',
  207,
);

final _refused = http.Response(
  '',
  401,
  headers: {'www-authenticate': 'Basic realm="synthetic"'},
);

/// The list of files with the real provider for WebDAV and a made-up server.
void main() {
  final loc = AppLocalizationsEn();
  final login = find.text(loc.cloudStorageLogInActionLabel('WebDAV'));
  late MemoryCloudHelper helper;
  late FutureOr<http.Response> Function(http.Request request) answer;
  Object? result;

  setUp(() {
    result = null;
    helper = MemoryCloudHelper()
      ..credentials = json.encode(
        UserNamePasswordCredentials(
          baseUrl: 'https://webdav.example/dav/',
          username: 'alex',
          password: 'old',
        ).toJson(),
      );
  });

  /// Runs [body] with the page open. Returns the errors nobody caught, which
  /// the app shows in a dialog.
  Future<List<Object>> withPage(
    WidgetTester tester,
    CloudStorageSelectorConfig config,
    Future<void> Function() body,
  ) async {
    final errors = <Object>[];
    (Object, StackTrace)? failure;
    await runZonedGuarded(
      () => http.runWithClient(() async {
        await tester.pumpWidget(
          MultiProvider(
            providers: storageSelectorProviders(),
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              home: Builder(
                builder: (context) => TextButton(
                  onPressed: () async =>
                      result = await Navigator.of(context).push<Object>(
                        MaterialPageRoute(
                          builder: (_) => CloudStorageSelector(
                            provider: WebDavProvider(helper: helper),
                            browserConfig: config,
                          ),
                        ),
                      ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        try {
          await body();
        } catch (error, stackTrace) {
          // The zone would keep it, and the test would never end.
          failure = (error, stackTrace);
        }
      }, () => MockClient((request) async => answer(request))),
      (error, _) => errors.add(error),
    );
    if (failure case (final error, final stackTrace)?) {
      Error.throwWithStackTrace(error, stackTrace);
    }
    return errors;
  }

  testWidgets('saves into the folder which the list shows', (tester) async {
    var works = false;
    answer = (request) => switch (request.url.path) {
      '/dav/' => _listing('/dav/', folders: ['Child'], files: ['root.kdbx']),
      _ when works => _listing('/dav/Child/', files: ['child.kdbx']),
      _ => http.Response('', 403),
    };
    final save = find.widgetWithText(LinkButton, loc.saveButtonLabel);
    final errors = await withPage(
      tester,
      CloudStorageBrowserConfig(defaultFileName: 'new.kdbx'),
      () async {
        // Once in the list, and not yet in the path above it.
        expect(find.text('Child'), findsOneWidget);
        await tester.tap(find.text('Child'));
        await tester.pumpAndSettle();
        expect(find.text('root.kdbx'), findsOneWidget);
        expect(find.text('Child'), findsOneWidget);
        await tester.tap(save);
        await tester.pumpAndSettle();
        expect((result as CloudStorageSelectorSaveResult?)?.parent, isNull);
        expect(result, isNotNull);

        works = true;
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Child'));
        await tester.pumpAndSettle();
        expect(find.text('child.kdbx'), findsOneWidget);
        expect(find.text('Child'), findsOneWidget);
        await tester.tap(save);
        await tester.pumpAndSettle();
      },
    );
    expect((result as CloudStorageSelectorSaveResult).parent?.id, '/dav/Child');
    expect(errors, isNotEmpty);
    expect(errors, everyElement(isA<StorageException>()));
  });

  testWidgets('going back to a folder can fail as well', (tester) async {
    var works = true;
    answer = (request) => !works
        ? http.Response('', 403)
        : request.url.path == '/dav/'
        ? _listing('/dav/', folders: ['Child'])
        : _listing('/dav/Child/', files: ['child.kdbx']);
    final errors = await withPage(
      tester,
      CloudStorageBrowserConfig(defaultFileName: 'new.kdbx'),
      () async {
        await tester.tap(find.text('Child'));
        await tester.pumpAndSettle();
        works = false;
        await tester.tap(find.text('/'));
        await tester.pumpAndSettle();
        expect(find.text('child.kdbx'), findsOneWidget);
        expect(find.text('Child'), findsOneWidget);
        await tester.tap(find.text(loc.saveButtonLabel));
        await tester.pumpAndSettle();
      },
    );
    expect((result as CloudStorageSelectorSaveResult).parent?.id, '/dav/Child');
    expect(errors, isNotEmpty);
    expect(errors, everyElement(isA<StorageException>()));
  });

  testWidgets('nothing can be saved while a folder loads', (tester) async {
    final child = Completer<http.Response>();
    final requests = <String>[];
    answer = (request) {
      requests.add(request.url.path);
      return request.url.path == '/dav/'
          ? _listing('/dav/', folders: ['Child'])
          : child.future;
    };
    final errors = await withPage(
      tester,
      CloudStorageBrowserConfig(defaultFileName: 'new.kdbx'),
      () async {
        await tester.tap(find.text('Child'));
        await tester.pump();
        await tester.pump();
        await tester.tap(find.text(loc.saveButtonLabel));
        await tester.tap(find.text('/'));
        await tester.pump(const Duration(seconds: 1));
        expect(find.byType(CloudStorageBrowser), findsOneWidget);
        expect(result, isNull);

        child.complete(_listing('/dav/Child/'));
        await tester.pumpAndSettle();
        expect(requests, ['/dav/', '/dav/Child/']);
        await tester.tap(find.text(loc.saveButtonLabel));
        await tester.pumpAndSettle();
      },
    );
    expect((result as CloudStorageSelectorSaveResult).parent?.id, '/dav/Child');
    expect(errors, isEmpty);
  });

  testWidgets('a refused sign-in of WebDAV asks for a new one', (tester) async {
    final before = helper.credentials;
    final password = base64.encode(utf8.encode('alex:new'));
    answer = (request) => request.headers['authorization'] == 'Basic $password'
        ? _listing('/dav/', files: ['family.kdbx'])
        : _refused;
    final errors = await withPage(tester, CloudStorageOpenConfig(), () async {
      expect(login, findsOneWidget);
      expect(find.byTooltip(loc.createNewFile), findsNothing);

      // Cancelling keeps the earlier sign-in, and it can be tried again.
      await tester.tap(login);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(login, findsOneWidget);
      expect(helper.credentials, before);

      await tester.tap(login);
      await tester.pumpAndSettle();
      // It is clear which account the vaults need, so nobody can change it.
      expect(find.text('https://webdav.example/dav/'), findsOneWidget);
      expect(find.text('alex'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField), 'new');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(login, findsNothing);
      expect(find.text('family.kdbx'), findsOneWidget);
      expect(helper.credentials, isNot(before));
    });
    expect(errors, isEmpty);
  });
}
