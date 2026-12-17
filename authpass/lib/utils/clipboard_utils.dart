import 'package:authpass/utils/platform.dart';
import 'package:flutter/services.dart';
import 'package:logging/logging.dart';
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

final _logger = Logger('clipboard_utils');

/// Puts text on the system clipboard.
///
/// Anything secret, such as a password, a one time code or a protected field,
/// is copied with `sensitive` set. On Android 13 and later that tells the
/// system not to show a preview of the copied text and not to keep it in the
/// clipboard history of a keyboard, which Flutter's [Clipboard] has no way to
/// do. Everywhere else, and when the native call fails, it is a plain
/// [Clipboard.setData], so a copy never fails because of the flag.
class ClipboardWriter {
  ClipboardWriter({MethodChannel? channel, bool Function()? isAndroid})
    : _channel = channel ?? const MethodChannel(_channelName),
      _isAndroid = isAndroid ?? (() => AuthPassPlatform.isAndroid);

  @NonNls
  static const _channelName = 'app.authpass/misc';

  final MethodChannel _channel;
  final bool Function() _isAndroid;

  /// [sensitive] is required, so that every copy decides whether what it
  /// copies is a secret.
  Future<void> copy(String text, {required bool sensitive}) async {
    if (sensitive && _isAndroid()) {
      try {
        await _channel.invokeMethod<void>(nonNls('copySensitiveText'), {
          nonNls('text'): text,
        });
        return;
      } on PlatformException catch (e, stackTrace) {
        _logger.warning('Unable to copy as sensitive text.', e, stackTrace);
      } on MissingPluginException catch (e, stackTrace) {
        _logger.warning('Misc channel is not registered.', e, stackTrace);
      }
    }
    await Clipboard.setData(ClipboardData(text: text));
  }
}

final _clipboardWriter = ClipboardWriter();

/// Copies [text] to the system clipboard, see [ClipboardWriter]. Every copy
/// in the app goes through here, not through [Clipboard.setData].
Future<void> copyToClipboard(String text, {required bool sensitive}) =>
    _clipboardWriter.copy(text, sensitive: sensitive);
