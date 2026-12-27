import 'dart:async';

import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_ui_auth.dart';
import 'package:authpass/cloud_storage/oauth_redirect.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _FakeRedirect extends Fake implements OAuthRedirect {
  final code = Completer<OAuthAnswer?>();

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
