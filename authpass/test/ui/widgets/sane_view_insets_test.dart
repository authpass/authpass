import 'package:authpass/ui/widgets/sane_view_insets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  /// What a dialog and the page around it get for a [keyboard] height.
  Future<MediaQueryData> show(WidgetTester tester, double keyboard) async {
    late MediaQueryData data;
    tester.view.devicePixelRatio = 1;
    tester.view.viewPadding = const FakeViewPadding(top: 60, bottom: 34);
    tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
    // As Flutter does it, which makes it huge for a negative height.
    tester.view.padding = FakeViewPadding(
      top: 60,
      bottom: keyboard > 34 ? 0 : 34 - keyboard,
    );
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      SaneViewInsets(
        child: MaterialApp(
          home: Builder(
            builder: (context) {
              data = MediaQuery.of(context);
              return const AlertDialog(title: Text('Example'));
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return data;
  }

  testWidgets('a negative keyboard height counts as none', (tester) async {
    await show(tester, 0);
    final center = tester.getCenter(find.text('Example'));

    final data = await show(tester, -23154.6);

    expect(tester.takeException(), isNull);
    expect(data.viewInsets, EdgeInsets.zero);
    expect(data.padding, const EdgeInsets.only(top: 60, bottom: 34));
    expect(tester.getCenter(find.text('Example')), center);
  });

  testWidgets('a visible keyboard keeps its height', (tester) async {
    final data = await show(tester, 300);
    expect(data.viewInsets, const EdgeInsets.only(bottom: 300));
    expect(data.padding, const EdgeInsets.only(top: 60));
  });
}
