import 'dart:convert';

import 'package:authpass/bloc/app_data.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('the message outlives the screen which closed the file', (
    tester,
  ) async {
    final navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: const Scaffold(body: Text('files')),
      ),
    );
    navigatorKey.currentState!.push(
      MaterialPageRoute<void>(
        builder: (context) => const Scaffold(body: Text('manage file')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('manage file'), findsOneWidget);

    KdbxBlocDelegateHandler(navigatorKey).autofillCopyNotRemoved();
    navigatorKey.currentState!.pop();
    await tester.pumpAndSettle();

    expect(find.text('manage file'), findsNothing);
    expect(find.text('files'), findsOneWidget);
    expect(find.textContaining('could not be removed'), findsOneWidget);
  });

  test('pending removals survive a restart', () {
    AppData restart(AppData data) => serializers.deserializeWith(
      AppData.serializer,
      json.decode(json.encode(data.toJson())),
    )!;

    // What every installation has stored so far.
    final before = AppData();
    expect(before.toJson(), isNot(contains('autofillCopiesToRemove')));
    expect(restart(before).autofillCopiesToRemove, isNull);

    final pending = before.rebuild((b) => b.autofillCopiesToRemove.add('uuid'));
    expect(restart(pending).autofillCopiesToRemove, {'uuid'});
  });
}
