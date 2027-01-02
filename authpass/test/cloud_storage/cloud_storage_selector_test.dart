import 'dart:async';

import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/bloc/kdbx/storage_exception.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_ui.dart';
import 'package:authpass/cloud_storage/webdav/webdav_provider.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:flutter_async_utils/flutter_async_utils.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../util/no_accounts_util.dart';
import '../util/test_util.dart';

class _FakeProvider extends Fake implements CloudStorageProvider {
  @override
  Object? get signInMarker => null;

  @override
  bool isAuthenticated = true;

  int signIns = 0;
  Completer<bool> signIn = Completer();

  @override
  String get id => 'test';

  @override
  String get displayName => 'Test Drive';

  @override
  bool get supportSearch => true;

  @override
  bool get supportsEnteringCode => false;

  @override
  Future<bool> loadSavedAuth() async => isAuthenticated;

  @override
  Future<SearchResponse> search({String name = ''}) async {
    isAuthenticated = false;
    throw StorageSignInRequiredException('test');
  }

  @override
  Future<bool> startAuth<
    RESULT extends UserAuthenticationPromptResult,
    DATA extends UserAuthenticationPromptData<RESULT>
  >(PromptUserForCode<RESULT, DATA> prompt) {
    signIns++;
    return signIn.future;
  }
}

class _FakeWebDav extends _FakeProvider implements WebDavProvider {
  @override
  String? accountName;
}

class _OfflineProvider extends _FakeProvider {
  @override
  bool get supportSearch => false;

  @override
  Future<SearchResponse> list({CloudStorageEntity? parent}) async =>
      throw http.ClientException('Failed host lookup');
}

/// Deletes the sign-in only when [works], like a store which can be locked.
class _SignedInProvider extends _FakeProvider {
  bool works = false;
  bool stored = true;

  @override
  Future<SearchResponse> search({String name = ''}) async => SearchResponse(
    (b) => b
      ..results.clear()
      ..hasMore = false,
  );

  @override
  Future<bool> loadSavedAuth() async => isAuthenticated = stored;

  @override
  Future<void> logout() async {
    isAuthenticated = false;
    await Future<void>.delayed(const Duration(milliseconds: 10));
    if (!works) {
      throw StateError('secret');
    }
    stored = false;
  }
}

void main() {
  testWidgets('says so if signing out did not work', (tester) async {
    final loc = AppLocalizationsEn();
    final provider = _SignedInProvider();
    await tester.pumpWidget(
      Provider<Analytics>.value(
        value: MockAnalytics() as Analytics,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: CloudStorageSelector(
            provider: provider,
            browserConfig: CloudStorageOpenConfig(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final signOut = find.byTooltip(loc.logoutTooltip);
    final login = find.text('Login to Test Drive');

    await tester.tap(signOut);
    await tester.pumpAndSettle();
    expect(find.text(loc.signOutFailedTitle), findsOneWidget);
    expect(find.text(loc.signOutFailedBody('Test Drive')), findsOneWidget);
    expect(find.textContaining('secret'), findsNothing);
    expect(login, findsNothing);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    // The button is still there to try again.
    provider.works = true;
    await tester.tap(signOut);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(login, findsOneWidget);
    expect(signOut, findsNothing);
  });

  group('if signing in fails', () {
    final loc = AppLocalizationsEn();
    final address = Uri.parse('https://cloud.example/dav/');

    Future<void> failWith(
      WidgetTester tester,
      Object error, {
      required String text,
      required bool canReport,
      _FakeProvider? provider,
    }) async {
      final failing = (provider ?? _FakeProvider())..isAuthenticated = false;
      await tester.pumpWidget(
        MultiProvider(
          providers: storageSelectorProviders(),
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: CloudStorageSelector(
              provider: failing,
              browserConfig: CloudStorageOpenConfig(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Login to ${failing.displayName}'));
      await tester.pump();
      failing.signIn.completeError(error);
      await tester.pumpAndSettle();
      expect(find.textContaining(text), findsOneWidget);
      expect(
        find.text(loc.dialogReportErrorForum),
        canReport ? findsOneWidget : findsNothing,
      );
      // AuthPass only shows one at a time.
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
    }

    testWidgets('a missing connection is nothing to report', (tester) async {
      await failWith(
        tester,
        http.ClientException("Failed host lookup: 'cloud.example'", address),
        text: loc.noConnectionText('Test Drive'),
        canReport: false,
      );
    });

    testWidgets('the address of an own server can be wrong', (tester) async {
      await failWith(
        tester,
        http.ClientException("Failed host lookup: 'cloud.example'", address),
        text: loc.noConnectionAddress,
        canReport: false,
        provider: _FakeWebDav(),
      );
    });

    testWidgets('any other error can be reported', (tester) async {
      await failWith(
        tester,
        http.ClientException('Redirect loop detected', address),
        text: 'Redirect loop detected',
        canReport: true,
      );
    });
  });

  testWidgets('the list of files says that there is no connection', (
    tester,
  ) async {
    final shown = <Object?>[];
    final before = FutureTaskStateMixin.defaultShowErrorDialog;
    FutureTaskStateMixin.defaultShowErrorDialog = (error) =>
        shown.add(error.error);
    addTearDown(() => FutureTaskStateMixin.defaultShowErrorDialog = before);
    // Nobody catches the error of a task, so the app gets it a second time. It
    // shows the same message for both, but only once.
    await runZonedGuarded(() async {
      await tester.pumpWidget(
        Provider<Analytics>.value(
          value: MockAnalytics() as Analytics,
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: CloudStorageSelector(
              provider: _OfflineProvider(),
              browserConfig: CloudStorageOpenConfig(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }, (error, _) => shown.add(error));
    expect(shown, isNotEmpty);
    expect(
      shown,
      everyElement(
        isA<StorageUnreachableException>().having(
          (e) => e.storageName,
          'storageName',
          'Test Drive',
        ),
      ),
    );
  });

  testWidgets('says so if the new sign-in could not be stored', (tester) async {
    final loc = AppLocalizationsEn();
    final provider = _SignedInProvider()
      ..isAuthenticated = false
      ..stored = false;
    await tester.pumpWidget(
      Provider<Analytics>.value(
        value: MockAnalytics() as Analytics,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: CloudStorageSelector(
            provider: provider,
            browserConfig: CloudStorageOpenConfig(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Login to Test Drive'));
    await tester.pump();
    provider
      ..isAuthenticated = true
      ..signIn.completeError(SignInNotStoredException());
    await tester.pumpAndSettle();
    expect(find.text(loc.cloudStorageSignInNotStoredTitle), findsOneWidget);
    expect(
      find.text(loc.cloudStorageSignInNotStoredBody('Test Drive')),
      findsOneWidget,
    );

    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    // The list of files, as the sign-in works for now.
    expect(find.byTooltip(loc.logoutTooltip), findsOneWidget);
    expect(find.text('Login to Test Drive'), findsNothing);
  });

  testWidgets('offers one new sign-in when the old one is not accepted', (
    tester,
  ) async {
    final provider = _FakeProvider();
    await tester.pumpWidget(
      Provider<Analytics>.value(
        value: MockAnalytics() as Analytics,
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: CloudStorageSelector(
            provider: provider,
            browserConfig: CloudStorageOpenConfig(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final login = find.text('Login to Test Drive');
    expect(login, findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);

    await tester.tap(login);
    await tester.pump();
    await tester.tap(login);
    await tester.pump();
    expect(provider.signIns, 1);

    // Can be tried again after cancelling.
    provider.signIn.complete(false);
    await tester.pumpAndSettle();
    provider.signIn = Completer();
    await tester.tap(login);
    await tester.pump();
    expect(provider.signIns, 2);
    provider.signIn.complete(false);
    await tester.pumpAndSettle();
  });
}
