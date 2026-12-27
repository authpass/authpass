import 'dart:async';
import 'dart:typed_data';
import 'dart:ui';

import 'package:authpass/utils/constants.dart';
import 'package:authpass/utils/path_utils.dart';
import 'package:authpass/utils/platform.dart';
import 'package:file_selector/file_selector.dart';
import 'package:open_file/open_file.dart';
import 'package:share_plus/share_plus.dart'
    show ShareParams, SharePlus, ShareResultStatus;
import 'package:string_literal_finder_annotations/string_literal_finder_annotations.dart';

@NonNls
const _fileName = 'AuthPass.pdf';
@NonNls
const _mimeType = 'application/pdf';

/// Hands [pdf] to something which can print it: the share sheet of a phone,
/// where printing is one of the choices, or the program for PDFs of a
/// computer. [button] is where the sheet of an iPad starts. Returns false if
/// somebody closed the choices.
Future<bool> printSheet(Uint8List pdf, Rect? button) async {
  if (AuthPassPlatform.isWeb) {
    await XFile.fromData(
      pdf,
      name: _fileName,
      mimeType: _mimeType,
    ).saveTo(CharConstants.empty);
    return true;
  }
  final file = await PathUtils().saveToTempDirectory(
    pdf,
    dirPrefix: 'sheet', // NON-NLS
    fileName: _fileName,
  );
  if (AuthPassPlatform.isAndroid || AuthPassPlatform.isIOS) {
    final result = await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: _mimeType)],
        sharePositionOrigin: button,
      ),
    );
    return result.status != ShareResultStatus.dismissed;
  }
  final result = await OpenFile.open(file.path);
  if (result.type != ResultType.done) {
    throw StateError('Unable to open the sheet: ${result.type}'); // NON-NLS
  }
  return true;
}
