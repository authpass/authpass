import 'dart:typed_data';

import 'package:authpass/bloc/kdbx_bloc.dart';
import 'package:authpass/ui/widgets/mobile_file_picker.dart';
import 'package:authpass/utils/platform.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as path;
import 'package:provider/provider.dart';

typedef PickedFile = ({String name, Uint8List bytes});

/// Asks the user for a file. Null if that was canceled.
typedef PickFile = Future<PickedFile?> Function(BuildContext context);

/// Reads the file right away, so neither a bookmark nor a permission has to be
/// kept for it.
Future<PickedFile?> pickFileOnce(BuildContext context) async {
  if (AuthPassPlatform.isIOS || AuthPassPlatform.isAndroid) {
    final kdbxBloc = context.read<KdbxBloc>();
    final picked = await MobileFilePicker(context).pick(
      context,
      onDone: (info) async {
        if (AuthPassPlatform.isAndroid && info.persistable) {
          await kdbxBloc.forgetAndroidDocument(info.identifier);
        }
      },
    );
    return picked == null
        ? null
        : (
            name: picked.info.fileName ?? path.basename(picked.path),
            bytes: picked.bytes,
          );
  }
  final file = await openFile();
  return file == null
      ? null
      : (name: file.name, bytes: await file.readAsBytes());
}
