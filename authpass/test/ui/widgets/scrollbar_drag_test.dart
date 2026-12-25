import 'package:authpass/ui/widgets/authpass_scrollbar.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Widget _app({
  required Widget child,
  TargetPlatform platform = TargetPlatform.windows,
}) {
  return MaterialApp(
    theme: ThemeData(platform: platform),
    home: Scaffold(body: child),
  );
}

/// Reveals the thumb by hovering it (as a mouse user would), then drags
/// it down. The drag uses a mouse pointer (the interaction reported in
/// #553); the iOS primary-controller test passes
/// [PointerDeviceKind.touch], since that platform's scrollbar is
/// touch-driven.
Future<void> _dragThumb(
  WidgetTester tester, {
  PointerDeviceKind dragKind = PointerDeviceKind.mouse,
}) async {
  final scrollbar = find.byType(Scrollbar);
  expect(scrollbar, findsOneWidget);
  final rect = tester.getRect(scrollbar);
  final thumb = Offset(rect.right - 3, rect.top + 45);

  final hover = await tester.createGesture(kind: PointerDeviceKind.mouse);
  await hover.addPointer(location: thumb);
  await hover.moveTo(thumb);
  await tester.pumpAndSettle();

  final gesture = await tester.startGesture(thumb, kind: dragKind);
  await tester.pumpAndSettle();
  await gesture.moveBy(const Offset(0, 50));
  await tester.pumpAndSettle();
  await gesture.moveBy(const Offset(0, 100));
  await tester.pumpAndSettle();
  await gesture.up();
  await tester.pumpAndSettle();
  await hover.removePointer(location: thumb);
}

void main() {
  testWidgets('AuthPassScrollbar thumb drag scrolls the list', (tester) async {
    ScrollController? controller;
    await tester.pumpWidget(
      _app(
        child: AuthPassScrollbar(
          builder: (context, scrollController) {
            controller = scrollController;
            return ListView.builder(
              controller: scrollController,
              itemCount: 100,
              itemBuilder: (context, index) =>
                  SizedBox(height: 50, child: Text('item $index')),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(controller!.offset, 0);

    await _dragThumb(tester);

    expect(controller!.offset, greaterThan(50));
  });

  testWidgets('AuthPassScrollbar thumb drag scrolls a single-child view', (
    tester,
  ) async {
    ScrollController? controller;
    await tester.pumpWidget(
      _app(
        child: AuthPassScrollbar(
          builder: (context, scrollController) {
            controller = scrollController;
            return SingleChildScrollView(
              controller: scrollController,
              child: Column(
                children: [
                  for (var i = 0; i < 100; i++)
                    SizedBox(height: 50, child: Text('item $i')),
                ],
              ),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(controller!.offset, 0);

    await _dragThumb(tester);

    expect(controller!.offset, greaterThan(50));
  });

  testWidgets('maybePrimary uses the route primary controller on iOS', (
    tester,
  ) async {
    final primary = ScrollController();
    addTearDown(primary.dispose);
    ScrollController? used;
    await tester.pumpWidget(
      _app(
        platform: TargetPlatform.iOS,
        child: PrimaryScrollController(
          controller: primary,
          child: AuthPassScrollbar(
            maybePrimary: true,
            builder: (context, scrollController) {
              used = scrollController;
              return ListView.builder(
                controller: scrollController,
                itemCount: 100,
                itemBuilder: (context, index) =>
                    SizedBox(height: 50, child: Text('item $index')),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(used, same(primary));
    await _dragThumb(tester, dragKind: PointerDeviceKind.touch);
    expect(primary.offset, greaterThan(50));
  });

  testWidgets('maybePrimary falls back to its own controller on Windows', (
    tester,
  ) async {
    final primary = ScrollController();
    addTearDown(primary.dispose);
    ScrollController? used;
    await tester.pumpWidget(
      _app(
        child: PrimaryScrollController(
          controller: primary,
          child: AuthPassScrollbar(
            maybePrimary: true,
            builder: (context, scrollController) {
              used = scrollController;
              return ListView.builder(
                controller: scrollController,
                itemCount: 100,
                itemBuilder: (context, index) =>
                    SizedBox(height: 50, child: Text('item $index')),
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(used, isNot(same(primary)));
    await _dragThumb(tester);
    expect(used!.offset, greaterThan(50));
    expect(primary.hasClients, isFalse);
  });
}
