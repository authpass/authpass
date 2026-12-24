import 'package:authpass/autofill/autofill_identities.dart';
import 'package:authpass/autofill/autofill_mirror.dart';
import 'package:authpass/autofill/mac_autofill.dart';
import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/l10n-generated/app_localizations_en.dart';
import 'package:authpass/ui/widgets/mac_autofill_settings.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

final loc = AppLocalizationsEn();

void main() {
  Future<_FakeBloc> show(WidgetTester tester, {required bool supported}) async {
    final bloc = _FakeBloc(supported: supported);
    await tester.pumpWidget(
      Provider<KdbxBloc>.value(
        value: bloc,
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: [Locale('en')],
          home: Scaffold(body: MacAutofillSettings()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return bloc;
  }

  testWidgets('shows nothing without an extension', (tester) async {
    await show(tester, supported: false);
    expect(find.byType(ListTile), findsNothing);
  });

  testWidgets('turns on, explains Safari and stores the time', (tester) async {
    final bloc = await show(tester, supported: true);
    expect(find.text(loc.macAutofillOff), findsOneWidget);
    expect(find.text(loc.macAutofillReuseTitle), findsNothing);

    await tester.tap(find.text(loc.macAutofillTitle));
    await tester.pumpAndSettle();
    expect(find.text(loc.macAutofillOn), findsOneWidget);
    expect(find.text(loc.timeoutMinutes(1)), findsOneWidget);

    await tester.tap(find.text(loc.macAutofillReuseTitle));
    await tester.pumpAndSettle();
    expect(find.text(loc.macAutofillSafariHelp), findsOneWidget);
    await tester.tap(find.text(loc.reuseDisabled));
    await tester.pumpAndSettle();
    expect(bloc.autofillMirror.seconds, 0);
    expect(find.text(loc.reuseDisabled), findsOneWidget);
  });
}

class _FakeBloc extends Fake implements KdbxBloc {
  _FakeBloc({required bool supported})
    : macAutofill = supported
          ? const MacAutofill(appGroup: 'group.test', container: '')
          : null;

  @override
  final MacAutofill? macAutofill;

  @override
  final _FakeMirror autofillMirror = _FakeMirror();

  @override
  final AutofillIdentities autofillIdentities = _FakeIdentities();

  @override
  Future<void> refreshAutofill() async {}
}

class _FakeMirror extends Fake implements AutofillMirror {
  int seconds = MacAutofill.defaultReuseSeconds;

  @override
  Future<int> reuseSeconds() async => seconds;

  @override
  Future<void> setReuseSeconds(int seconds) async {
    this.seconds = seconds;
  }
}

class _FakeIdentities extends Fake implements AutofillIdentities {
  bool _on = false;

  @override
  Future<bool?> isEnabled() async => _on;

  @override
  Future<bool> requestEnable() async => _on = true;
}
