import 'package:authpass/utils/constants.dart';
import 'package:flutter/widgets.dart';
import 'package:kdbx/kdbx.dart';

extension StringExt on String? {
  String? takeUnlessBlank() => nullIfBlank();
  String? nullIfBlank() {
    final t = this;
    if (t == null || t.isEmpty) {
      return null;
    }
    return this;
  }

  bool isNullOrEmpty() => this?.isEmpty ?? true;

  String prepend(String prefix) => prefix + (this ?? CharConstants.empty);
}

extension StringValueExt on StringValue? {
  /// Does not decode a protected value, which fails for a damaged one.
  bool isNullOrEmpty() => switch (this) {
    final ProtectedValue value => value.valueLength == 0,
    final value => value?.getText().isNullOrEmpty() ?? true,
  };
}

extension IterableNotEmpty<T> on Iterable<T> {
  Iterable<T>? takeIfNotEmpty() => isEmpty ? null : this;
}

extension IterableNotNull<T> on Iterable<T?> {
  Iterable<T> whereNotNull() => where((element) => element != null).cast();
}

extension EdgeInsetsExt on EdgeInsets {
  EdgeInsets get onlyTop => EdgeInsets.only(top: top);
}

extension ObjectExt<T> on T {
  T? takeIf(bool Function(T that) predicate) => predicate(this) ? this : null;
  R let<R>(R Function(T that) op) => op(this);
  U? takeAs<U>() => this is U ? this as U : null;
}
