import 'dart:async';

import 'package:authpass/l10n-generated/app_localizations.dart';
import 'package:authpass/utils/platform.dart';
import 'package:flutter_zxing/scanner.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:zx_camera/zx_camera.dart' show ZxCamera, ZxCameraException;

final _logger = Logger('barcodescan_screen');

class BarcodeScanHelper {
  /// Whether this app may ask for a camera here. On the desktop it says
  /// nowhere why it wants one, and macOS ends an app which asks anyway.
  static bool get isAvailable =>
      AuthPassPlatform.isAndroid ||
      AuthPassPlatform.isIOS ||
      AuthPassPlatform.isWeb;

  /// The text of the QR code, or null if the user went back without one.
  static Future<String?> scanQrCode(BuildContext context) =>
      Navigator.of(context).push(BarcodeScanScreen.route());
}

/// Shows the camera, and closes with the text of the first QR code it sees.
class BarcodeScanScreen extends StatefulWidget {
  const BarcodeScanScreen({super.key});

  static Route<String> route() => MaterialPageRoute(
    settings: const RouteSettings(name: '/scanQrCode'),
    builder: (context) => const BarcodeScanScreen(),
  );

  @override
  State<BarcodeScanScreen> createState() => _BarcodeScanScreenState();
}

class _BarcodeScanScreenState extends State<BarcodeScanScreen> {
  final _controller = ScannerController(
    formats: {BarcodeFormat.qrCode, BarcodeFormat.microQrCode},
    detection: DetectionMode.once,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    // Going back takes a moment, in which the camera may still find a code.
    // Closing twice would close the page below.
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) {
      return;
    }
    _logger.fine('Found a code.');
    final navigator = Navigator.of(context);
    if (route.isCurrent) {
      navigator.pop(capture.barcode.text);
    } else {
      // Something is on top, for example a dialog about a sync conflict.
      navigator.removeRoute(route, capture.barcode.text);
    }
  }

  Future<void> _openSettings() async {
    try {
      await ZxCamera.openSettings();
    } on ZxCameraException catch (e, stackTrace) {
      _logger.warning('Unable to open the settings.', e, stackTrace);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(loc.scanQrCodeTitle)),
      body: BarcodeScanner(
        controller: _controller,
        template: const ScannerTemplate.minimal(
          closeButton: false,
          photoButton: false,
          showResult: false,
        ),
        onDetect: _onDetect,
        // A page in the browser can't open its settings.
        onOpenSettings: AuthPassPlatform.isWeb
            ? null
            : () => unawaited(_openSettings()),
      ),
    );
  }
}
