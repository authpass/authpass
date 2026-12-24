import 'dart:typed_data';

import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/main.dart';
// Match the Material library used by AuthPassApp.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../util/kdbx4_upgrade_util.dart';

void main() {
  testWidgets('the message about the new password has to be closed', (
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
    KdbxBlocDelegateHandler(
      navigatorKey,
    ).passwordChangeConfirmed(UpgradeFileSource(Uint8List(0)));
    await tester.pumpAndSettle();
    final message = find.textContaining('Synthetic was saved after all');
    expect(message, findsOneWidget);

    await tester.pump(const Duration(minutes: 1));
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(message, findsOneWidget);

    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(message, findsNothing);
    expect(find.text('files'), findsOneWidget);
  });
}
