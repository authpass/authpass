import 'dart:async';
import 'dart:typed_data';

import 'package:authpass/cloud_storage/authpasscloud/authpass_cloud_provider.dart';
import 'package:authpass/cloud_storage/cloud_storage_ui_authpass_cloud.dart';
import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/ui/screens/barcodescan_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_zxing/scanner.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:zx_camera/testing.dart';
import 'package:zx_camera/zx_camera.dart';

const _uri =
    'otpauth://totp/Example:alice@example.com'
    '?secret=JBSWY3DPEHPK3PXP&issuer=Example';

const _width = 1280;
const _height = 720;

class _Cloud extends Fake implements AuthPassCloudProvider {}

/// What the camera sees with a code in its middle.
Future<ZxFrame> _frame(String text) async {
  final png = await const BarcodeStyle().encodePng(
    text,
    writer: const BarcodeWriter(BarcodeFormat.qrCode),
  );
  final code = img.copyResize(img.decodePng(png)!, width: 360, height: 360);
  final picture = img.Image(width: _width, height: _height, numChannels: 3)
    ..clear(img.ColorRgb8(255, 255, 255));
  img.compositeImage(
    picture,
    code,
    dstX: (_width - 360) ~/ 2,
    dstY: (_height - 360) ~/ 2,
  );
  final gray = Uint8List(_width * _height);
  for (final pixel in picture) {
    gray[pixel.y * _width + pixel.x] = pixel.r.toInt();
  }
  return ZxFrame(
    format: ZxPixelFormat.gray,
    geometry: const ZxFrameGeometry(
      width: _width,
      height: _height,
      rotation: 90,
    ),
    planes: [
      ZxPlane(bytes: gray, width: _width, height: _height, bytesPerRow: _width),
    ],
  );
}

Widget _app(Widget Function(BuildContext context) build) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(body: Builder(builder: build)),
);

void main() {
  late ZxFakeCameras cameras;
  setUp(() => cameras = ZxFakeCameras()..install());
  tearDown(() => cameras.uninstall());

  /// Lets the camera and the reader work, which don't wait for the test clock.
  Future<void> until(WidgetTester tester, bool Function() isDone) async {
    for (var i = 0; i < 200 && !isDone(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(isDone(), isTrue);
  }

  testWidgets('returns the text of the code and turns the camera off', (
    tester,
  ) async {
    String? scanned;
    var hasReturned = false;
    await tester.pumpWidget(
      _app(
        (context) => TextButton(
          onPressed: () async {
            scanned = await BarcodeScanHelper.scanQrCode(context);
            hasReturned = true;
          },
          child: const Text('scan'),
        ),
      ),
    );
    await tester.tap(find.text('scan'));
    await until(tester, () => cameras.makesFrames);

    final frame = (await tester.runAsync(() => _frame(_uri)))!;
    cameras
      ..submit(frame)
      ..submit(frame);
    await until(tester, () => hasReturned);
    expect(scanned, _uri);

    await until(tester, () => cameras.running == null);
    expect(find.byType(BarcodeScanScreen), findsNothing);
    // Only the page of the camera has closed.
    expect(find.text('scan'), findsOneWidget);
  });

  testWidgets('closes below a dialog, which stays', (tester) async {
    String? scanned;
    late BuildContext page;
    await tester.pumpWidget(
      _app((context) {
        page = context;
        return const Text('page');
      }),
    );
    unawaited(
      BarcodeScanHelper.scanQrCode(page).then((value) => scanned = value),
    );
    await until(tester, () => cameras.makesFrames);
    unawaited(
      showDialog<void>(
        context: page,
        builder: (context) => const AlertDialog(content: Text('dialog')),
      ),
    );
    await tester.pump();

    cameras.submit((await tester.runAsync(() => _frame(_uri)))!);
    await until(tester, () => scanned != null);
    expect(scanned, _uri);
    await until(tester, () => cameras.running == null);
    expect(find.text('dialog'), findsOneWidget);
    expect(find.byType(BarcodeScanScreen, skipOffstage: false), findsNothing);
  });

  testWidgets('leads to the settings if the camera is not allowed', (
    tester,
  ) async {
    cameras
      ..permission = ZxCameraPermission.denied
      ..answer = ZxCameraPermission.blocked;
    await tester.pumpWidget(
      _app(
        (context) => TextButton(
          onPressed: () => BarcodeScanHelper.scanQrCode(context),
          child: const Text('scan'),
        ),
      ),
    );
    await tester.tap(find.text('scan'));
    final button = find.text('Open Settings');
    await until(tester, () => button.evaluate().isNotEmpty);
    await tester.tap(button);
    expect(cameras.openedSettings, 1);
    await tester.pumpWidget(const SizedBox());
  });

  // Tests run on the desktop, where the app may not use a camera.
  testWidgets('a share code is only typed where there is no scanner', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app((context) => ShareCodeInputDialog(provider: _Cloud())),
    );
    expect(BarcodeScanHelper.isAvailable, isFalse);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('Scan QR Code'), findsNothing);
  });
}
