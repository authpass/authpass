import 'package:flutter/widgets.dart';
import 'package:kdbx/kdbx.dart';

class SearchIntent extends Intent {
  const SearchIntent();
}

class NewEntryIntent extends Intent {
  const NewEntryIntent({this.fillIn});

  /// Adds what somebody typed already, before the form opens.
  final void Function(KdbxEntry entry)? fillIn;
}

class EditEntryIntent extends Intent {}

class CopyPasswordIntent extends Intent {}

class CopyUsernameIntent extends Intent {}

class CopyTotpIntent extends Intent {}

class MoveUpIntent extends Intent {}

class MoveDownIntent extends Intent {}

class GeneratePasswordIntent extends Intent {}

class CopyUrlIntent extends Intent {}

class OpenUrlIntent extends Intent {}

class CancelSearchFilterIntent extends Intent {}

class KeyboardShortcutHelpIntent extends Intent {}
