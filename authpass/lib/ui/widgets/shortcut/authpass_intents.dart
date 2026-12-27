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

class RenameGroupIntent extends Intent {
  const RenameGroupIntent();
}

/// Deletes what is selected, so that it can be restored.
class TrashIntent extends Intent {
  const TrashIntent();
}

/// Undoes the last change to groups, or to where something is.
class UndoChangeIntent extends Intent {
  const UndoChangeIntent();
}

/// For keys which a text field needs itself while it has the focus.
class OutsideTextFieldAction<T extends Intent> extends CallbackAction<T> {
  OutsideTextFieldAction({required this.isPossible, required super.onInvoke});

  final bool Function() isPossible;

  @override
  bool isEnabled(T intent) {
    final focused = FocusManager.instance.primaryFocus?.context;
    return focused?.widget is! EditableText &&
        focused?.findAncestorWidgetOfExactType<EditableText>() == null &&
        isPossible();
  }
}

class KeyboardShortcutHelpIntent extends Intent {}
