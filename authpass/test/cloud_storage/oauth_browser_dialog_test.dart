import 'dart:async';

import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_ui_auth.dart';
import 'package:authpass/cloud_storage/oauth_redirect.dart';
import 'package:authpass/cloud_storage/oauth_sign_in_window.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:file_picker_writable/file_picker_writable.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class _FakeRedirect extends Fake implements OAuthRedirect {
  final code = Completer<OAuthAnswer?>();

  @override
  Future<bool>? openPage(String page) => null;

  @override
  Future<OAuthAnswer?> waitForAnswer({
    required String doneMessage,
    required String failedMessage,
  }) => code.future;

  @override
  Future<void> close() async {
    if (!code.isCompleted) {
      code.complete(null);
    }
  }
}

class _FakeLinks extends Fake implements FilePickerState {
  final handlers = <UriHandler>[];

  @override
  void registerUriHandler(UriHandler uriHandler) => handlers.add(uriHandler);

  @override
  void removeUriHandler(UriHandler uriHandler) => handlers.remove(uriHandler);
}

void main() {
  late _FakeRedirect redirect;
  late Future<OAuthAnswer?> result;

  Future<void> start(WidgetTester tester) async {
    redirect = _FakeRedirect();
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () {
              result = OAuthBrowserDialog.signIn(
                context,
                providerName: 'Test Drive',
                data: OAuthBrowserPromptData(
                  'https://example.com/login',
                  redirect,
                ),
              );
            },
            child: const Text('start'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('start'));
    // Not pumpAndSettle, because the progress never does.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Test Drive Authentication'), findsOneWidget);
  }

  testWidgets('closes when the browser is done', (tester) async {
    await start(tester);
    redirect.code.complete(const OAuthAnswer('test-code'));
    await tester.pumpAndSettle();
    expect(find.byType(OAuthBrowserDialog), findsNothing);
    expect((await result)!.code, 'test-code');
  });

  testWidgets('closes and reports an error', (tester) async {
    await start(tester);
    final failure = expectLater(result, throwsA(isA<StateError>()));
    redirect.code.completeError(StateError('test'));
    await tester.pumpAndSettle();
    expect(find.byType(OAuthBrowserDialog), findsNothing);
    await failure;
  });

  testWidgets('cancel ends the sign-in', (tester) async {
    await start(tester);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(OAuthBrowserDialog), findsNothing);
    expect(await result, isNull);
  });

  testWidgets('offers the link for another browser', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    await start(tester);
    await tester.tap(find.text('Copy link'));
    await tester.pump();
    expect(copied, 'https://example.com/login');
    expect(find.byType(OAuthBrowserDialog), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await result;
  });

  group('with the window of iOS', () {
    const channel = MethodChannel('design.codeux.authpass/sign_in_window');
    late Completer<String?> window;
    late Future<OAuthAnswer?> result;

    Future<void> start(WidgetTester tester) async {
      window = Completer();
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        (call) async => call.method == 'open' ? await window.future : null,
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        ),
      );
      await tester.pumpWidget(
        Provider<FilePickerState>.value(
          value: _FakeLinks(),
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Builder(
              builder: (context) => TextButton(
                onPressed: () {
                  result = OAuthBrowserDialog.signIn(
                    context,
                    providerName: 'Test Drive',
                    data: OAuthBrowserPromptData(
                      'https://example.com/login',
                      OAuthSignInWindow(Uri.parse('com.example.test:/code')),
                    ),
                  );
                },
                child: const Text('start'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('start'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(OAuthBrowserDialog), findsOneWidget);
    }

    testWidgets('closes together with it', (tester) async {
      await start(tester);
      window.complete(null);
      await tester.pumpAndSettle();
      expect(find.byType(OAuthBrowserDialog), findsNothing);
      expect(await result, isNull);
    });

    testWidgets('offers the link if it does not open', (tester) async {
      await start(tester);
      window.completeError(PlatformException(code: 'failed'));
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('Copy the link'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(await result, isNull);
    });
  });

  testWidgets('waits for the link which opens AuthPass', (tester) async {
    final links = _FakeLinks();
    final redirect = OAuthLinkRedirect(Uri.parse('https://example.com/code'));
    late Future<OAuthAnswer?> result;
    await tester.pumpWidget(
      Provider<FilePickerState>.value(
        value: links,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () {
                result = OAuthBrowserDialog.signIn(
                  context,
                  providerName: 'Test Drive',
                  data: OAuthBrowserPromptData(
                    'https://example.com/login',
                    redirect,
                  ),
                );
              },
              child: const Text('start'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('start'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final handler = links.handlers.single;
    expect(handler(Uri.parse('authpass://links/code?code=x')), isFalse);
    expect(find.byType(OAuthBrowserDialog), findsOneWidget);
    expect(
      handler(
        Uri.parse('authpass://links/code?code=test&state=${redirect.state}'),
      ),
      isTrue,
    );
    await tester.pumpAndSettle();
    expect(find.byType(OAuthBrowserDialog), findsNothing);
    expect((await result)!.code, 'test');
    expect(links.handlers, isEmpty);
  });

  testWidgets('says when there is no browser', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: OAuthBrowserDialog(
          providerName: 'Test Drive',
          openUri: 'https://example.com/login',
          opened: Future.value(false),
          done: Completer<void>().future,
        ),
      ),
    );
    await tester.pump();
    expect(find.textContaining('can’t open your browser'), findsOneWidget);
  });
}
