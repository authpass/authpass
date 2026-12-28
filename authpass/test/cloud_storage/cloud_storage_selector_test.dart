import 'dart:async';

import 'package:authpass/bloc/analytics.dart';
import 'package:authpass/cloud_storage/cloud_storage_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_ui.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../util/test_util.dart';

class _FakeProvider extends Fake implements CloudStorageProvider {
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
