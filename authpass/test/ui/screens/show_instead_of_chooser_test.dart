import 'package:authpass/ui/screens/preferences.dart';
import 'package:authpass/ui/screens/select_file_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  tearDown(() => PreferencesScreen.fromSystem = null);

  Route<void> page(String text) =>
      MaterialPageRoute(builder: (context) => Text(text));

  testWidgets('the list opens below the page Android asked for', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: Text('chooser')));
    final chooser = tester.element(find.text('chooser'));
    final navigator = Navigator.of(chooser);

    final settings = PreferencesScreen.fromSystem = page('settings');
    navigator.push(settings);
    await tester.pumpAndSettle();
    showInsteadOfChooser(chooser, page('list'));
    await tester.pumpAndSettle();
    expect(find.text('settings'), findsOneWidget);

    navigator.pop();
    await tester.pumpAndSettle();
    expect(find.text('list'), findsOneWidget);
    expect(navigator.canPop(), isFalse);

    // The page was closed, so the next list opens as usual.
    showInsteadOfChooser(tester.element(find.text('list')), page('next'));
    await tester.pumpAndSettle();
    expect(find.text('next'), findsOneWidget);
    expect(navigator.canPop(), isFalse);
  });
}
