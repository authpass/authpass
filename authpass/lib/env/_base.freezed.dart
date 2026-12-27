// GENERATED CODE - DO NOT MODIFY BY HAND
// coverage:ignore-file
// ignore_for_file: type=lint, type=warning, deprecated_member_use, deprecated_member_use_from_same_package
// ignore_for_file: unused_element, deprecated_member_use, deprecated_member_use_from_same_package, use_function_type_syntax_for_parameters, unnecessary_const, avoid_init_to_null, invalid_override_different_default_values_named, prefer_expression_function_bodies, annotate_overrides, invalid_annotation_target, unnecessary_question_mark

part of '_base.dart';

// **************************************************************************
// FreezedGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format off
T _$identity<T>(T value) => value;
/// @nodoc
mixin _$EnvSecrets {

 String? get analyticsAmplitudeApiKey; String? get analyticsGoogleAnalyticsId; ({String siteId, String url,})? get analyticsMatomo; String? Function()? get googleClientId; String? get googleClientSecret; String? get dropboxKey; String? get dropboxSecret; String? get microsoftClientId; String? get microsoftClientSecret;/// An OAuth client of the type "Desktop app", for Windows, Linux and macOS.
/// Without it, AuthPass doesn't offer Google Drive on Windows and Linux.
 String? get googleDesktopClientId; String? get googleDesktopClientSecret;/// An OAuth client of the type "Web application" for Android and iOS, which
/// redirects to [Env.oauthRedirectUri].
 String? get googleMobileClientId; String? get googleMobileClientSecret;
/// Create a copy of EnvSecrets
/// with the given fields replaced by the non-null parameter values.
@JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
$EnvSecretsCopyWith<EnvSecrets> get copyWith => _$EnvSecretsCopyWithImpl<EnvSecrets>(this as EnvSecrets, _$identity);



@override
bool operator ==(Object other) {
  final _this = this as EnvSecrets;
  return identical(this, other) || (other.runtimeType == runtimeType&&other is EnvSecrets&&(identical(other.analyticsAmplitudeApiKey, _this.analyticsAmplitudeApiKey) || other.analyticsAmplitudeApiKey == _this.analyticsAmplitudeApiKey)&&(identical(other.analyticsGoogleAnalyticsId, _this.analyticsGoogleAnalyticsId) || other.analyticsGoogleAnalyticsId == _this.analyticsGoogleAnalyticsId)&&(identical(other.analyticsMatomo, _this.analyticsMatomo) || other.analyticsMatomo == _this.analyticsMatomo)&&(identical(other.googleClientId, _this.googleClientId) || other.googleClientId == _this.googleClientId)&&(identical(other.googleClientSecret, _this.googleClientSecret) || other.googleClientSecret == _this.googleClientSecret)&&(identical(other.dropboxKey, _this.dropboxKey) || other.dropboxKey == _this.dropboxKey)&&(identical(other.dropboxSecret, _this.dropboxSecret) || other.dropboxSecret == _this.dropboxSecret)&&(identical(other.microsoftClientId, _this.microsoftClientId) || other.microsoftClientId == _this.microsoftClientId)&&(identical(other.microsoftClientSecret, _this.microsoftClientSecret) || other.microsoftClientSecret == _this.microsoftClientSecret)&&(identical(other.googleDesktopClientId, _this.googleDesktopClientId) || other.googleDesktopClientId == _this.googleDesktopClientId)&&(identical(other.googleDesktopClientSecret, _this.googleDesktopClientSecret) || other.googleDesktopClientSecret == _this.googleDesktopClientSecret)&&(identical(other.googleMobileClientId, _this.googleMobileClientId) || other.googleMobileClientId == _this.googleMobileClientId)&&(identical(other.googleMobileClientSecret, _this.googleMobileClientSecret) || other.googleMobileClientSecret == _this.googleMobileClientSecret));
}


@override
int get hashCode {
  final _this = this as EnvSecrets;
  return Object.hash(runtimeType,_this.analyticsAmplitudeApiKey,_this.analyticsGoogleAnalyticsId,_this.analyticsMatomo,_this.googleClientId,_this.googleClientSecret,_this.dropboxKey,_this.dropboxSecret,_this.microsoftClientId,_this.microsoftClientSecret,_this.googleDesktopClientId,_this.googleDesktopClientSecret,_this.googleMobileClientId,_this.googleMobileClientSecret);
}

@override
String toString() {
  final _this = this as EnvSecrets;
  return 'EnvSecrets(analyticsAmplitudeApiKey: ${_this.analyticsAmplitudeApiKey}, analyticsGoogleAnalyticsId: ${_this.analyticsGoogleAnalyticsId}, analyticsMatomo: ${_this.analyticsMatomo}, googleClientId: ${_this.googleClientId}, googleClientSecret: ${_this.googleClientSecret}, dropboxKey: ${_this.dropboxKey}, dropboxSecret: ${_this.dropboxSecret}, microsoftClientId: ${_this.microsoftClientId}, microsoftClientSecret: ${_this.microsoftClientSecret}, googleDesktopClientId: ${_this.googleDesktopClientId}, googleDesktopClientSecret: ${_this.googleDesktopClientSecret}, googleMobileClientId: ${_this.googleMobileClientId}, googleMobileClientSecret: ${_this.googleMobileClientSecret})';
}


}

/// @nodoc
abstract mixin class $EnvSecretsCopyWith<$Res>  {
  factory $EnvSecretsCopyWith(EnvSecrets value, $Res Function(EnvSecrets) _then) = _$EnvSecretsCopyWithImpl;
@useResult
$Res call({
 String? analyticsAmplitudeApiKey, String? analyticsGoogleAnalyticsId, ({String siteId, String url,})? analyticsMatomo, String? Function()? googleClientId, String? googleClientSecret, String? dropboxKey, String? dropboxSecret, String? microsoftClientId, String? microsoftClientSecret, String? googleDesktopClientId, String? googleDesktopClientSecret, String? googleMobileClientId, String? googleMobileClientSecret
});




}
/// @nodoc
class _$EnvSecretsCopyWithImpl<$Res>
    implements $EnvSecretsCopyWith<$Res> {
  _$EnvSecretsCopyWithImpl(this._self, this._then);

  final EnvSecrets _self;
  final $Res Function(EnvSecrets) _then;

/// Create a copy of EnvSecrets
/// with the given fields replaced by the non-null parameter values.
@pragma('vm:prefer-inline') @override $Res call({Object? analyticsAmplitudeApiKey = freezed,Object? analyticsGoogleAnalyticsId = freezed,Object? analyticsMatomo = freezed,Object? googleClientId = freezed,Object? googleClientSecret = freezed,Object? dropboxKey = freezed,Object? dropboxSecret = freezed,Object? microsoftClientId = freezed,Object? microsoftClientSecret = freezed,Object? googleDesktopClientId = freezed,Object? googleDesktopClientSecret = freezed,Object? googleMobileClientId = freezed,Object? googleMobileClientSecret = freezed,}) {
  return _then(EnvSecrets(
analyticsAmplitudeApiKey: freezed == analyticsAmplitudeApiKey ? _self.analyticsAmplitudeApiKey : analyticsAmplitudeApiKey // ignore: cast_nullable_to_non_nullable
as String?,analyticsGoogleAnalyticsId: freezed == analyticsGoogleAnalyticsId ? _self.analyticsGoogleAnalyticsId : analyticsGoogleAnalyticsId // ignore: cast_nullable_to_non_nullable
as String?,analyticsMatomo: freezed == analyticsMatomo ? _self.analyticsMatomo : analyticsMatomo // ignore: cast_nullable_to_non_nullable
as ({String siteId, String url,})?,googleClientId: freezed == googleClientId ? _self.googleClientId : googleClientId // ignore: cast_nullable_to_non_nullable
as String? Function()?,googleClientSecret: freezed == googleClientSecret ? _self.googleClientSecret : googleClientSecret // ignore: cast_nullable_to_non_nullable
as String?,dropboxKey: freezed == dropboxKey ? _self.dropboxKey : dropboxKey // ignore: cast_nullable_to_non_nullable
as String?,dropboxSecret: freezed == dropboxSecret ? _self.dropboxSecret : dropboxSecret // ignore: cast_nullable_to_non_nullable
as String?,microsoftClientId: freezed == microsoftClientId ? _self.microsoftClientId : microsoftClientId // ignore: cast_nullable_to_non_nullable
as String?,microsoftClientSecret: freezed == microsoftClientSecret ? _self.microsoftClientSecret : microsoftClientSecret // ignore: cast_nullable_to_non_nullable
as String?,googleDesktopClientId: freezed == googleDesktopClientId ? _self.googleDesktopClientId : googleDesktopClientId // ignore: cast_nullable_to_non_nullable
as String?,googleDesktopClientSecret: freezed == googleDesktopClientSecret ? _self.googleDesktopClientSecret : googleDesktopClientSecret // ignore: cast_nullable_to_non_nullable
as String?,googleMobileClientId: freezed == googleMobileClientId ? _self.googleMobileClientId : googleMobileClientId // ignore: cast_nullable_to_non_nullable
as String?,googleMobileClientSecret: freezed == googleMobileClientSecret ? _self.googleMobileClientSecret : googleMobileClientSecret // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}

}


/// Adds pattern-matching-related methods to [EnvSecrets].
extension EnvSecretsPatterns on EnvSecrets {
/// A variant of `map` that fallback to returning `orElse`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeMap<TResult extends Object?>(TResult Function( _EnvSecrets value)?  $default,{required TResult orElse(),}){
final _that = this;
switch (_that) {
case _EnvSecrets() when $default != null:
return $default(_that);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// Callbacks receives the raw object, upcasted.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case final Subclass2 value:
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult map<TResult extends Object?>(TResult Function( _EnvSecrets value)  $default,){
final _that = this;
switch (_that) {
case _EnvSecrets():
return $default(_that);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `map` that fallback to returning `null`.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case final Subclass value:
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? mapOrNull<TResult extends Object?>(TResult? Function( _EnvSecrets value)?  $default,){
final _that = this;
switch (_that) {
case _EnvSecrets() when $default != null:
return $default(_that);case _:
  return null;

}
}
/// A variant of `when` that fallback to an `orElse` callback.
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return orElse();
/// }
/// ```

@optionalTypeArgs TResult maybeWhen<TResult extends Object?>(TResult Function( String? analyticsAmplitudeApiKey,  String? analyticsGoogleAnalyticsId,  ({String siteId, String url,})? analyticsMatomo,  String? Function()? googleClientId,  String? googleClientSecret,  String? dropboxKey,  String? dropboxSecret,  String? microsoftClientId,  String? microsoftClientSecret,  String? googleDesktopClientId,  String? googleDesktopClientSecret,  String? googleMobileClientId,  String? googleMobileClientSecret)?  $default,{required TResult orElse(),}) {final _that = this;
switch (_that) {
case _EnvSecrets() when $default != null:
return $default(_that.analyticsAmplitudeApiKey,_that.analyticsGoogleAnalyticsId,_that.analyticsMatomo,_that.googleClientId,_that.googleClientSecret,_that.dropboxKey,_that.dropboxSecret,_that.microsoftClientId,_that.microsoftClientSecret,_that.googleDesktopClientId,_that.googleDesktopClientSecret,_that.googleMobileClientId,_that.googleMobileClientSecret);case _:
  return orElse();

}
}
/// A `switch`-like method, using callbacks.
///
/// As opposed to `map`, this offers destructuring.
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case Subclass2(:final field2):
///     return ...;
/// }
/// ```

@optionalTypeArgs TResult when<TResult extends Object?>(TResult Function( String? analyticsAmplitudeApiKey,  String? analyticsGoogleAnalyticsId,  ({String siteId, String url,})? analyticsMatomo,  String? Function()? googleClientId,  String? googleClientSecret,  String? dropboxKey,  String? dropboxSecret,  String? microsoftClientId,  String? microsoftClientSecret,  String? googleDesktopClientId,  String? googleDesktopClientSecret,  String? googleMobileClientId,  String? googleMobileClientSecret)  $default,) {final _that = this;
switch (_that) {
case _EnvSecrets():
return $default(_that.analyticsAmplitudeApiKey,_that.analyticsGoogleAnalyticsId,_that.analyticsMatomo,_that.googleClientId,_that.googleClientSecret,_that.dropboxKey,_that.dropboxSecret,_that.microsoftClientId,_that.microsoftClientSecret,_that.googleDesktopClientId,_that.googleDesktopClientSecret,_that.googleMobileClientId,_that.googleMobileClientSecret);case _:
  throw StateError('Unexpected subclass');

}
}
/// A variant of `when` that fallback to returning `null`
///
/// It is equivalent to doing:
/// ```dart
/// switch (sealedClass) {
///   case Subclass(:final field):
///     return ...;
///   case _:
///     return null;
/// }
/// ```

@optionalTypeArgs TResult? whenOrNull<TResult extends Object?>(TResult? Function( String? analyticsAmplitudeApiKey,  String? analyticsGoogleAnalyticsId,  ({String siteId, String url,})? analyticsMatomo,  String? Function()? googleClientId,  String? googleClientSecret,  String? dropboxKey,  String? dropboxSecret,  String? microsoftClientId,  String? microsoftClientSecret,  String? googleDesktopClientId,  String? googleDesktopClientSecret,  String? googleMobileClientId,  String? googleMobileClientSecret)?  $default,) {final _that = this;
switch (_that) {
case _EnvSecrets() when $default != null:
return $default(_that.analyticsAmplitudeApiKey,_that.analyticsGoogleAnalyticsId,_that.analyticsMatomo,_that.googleClientId,_that.googleClientSecret,_that.dropboxKey,_that.dropboxSecret,_that.microsoftClientId,_that.microsoftClientSecret,_that.googleDesktopClientId,_that.googleDesktopClientSecret,_that.googleMobileClientId,_that.googleMobileClientSecret);case _:
  return null;

}
}

}

/// @nodoc


class _EnvSecrets implements EnvSecrets {
  const _EnvSecrets({required this.analyticsAmplitudeApiKey, required this.analyticsGoogleAnalyticsId, required this.analyticsMatomo, required this.googleClientId, required this.googleClientSecret, required this.dropboxKey, required this.dropboxSecret, required this.microsoftClientId, required this.microsoftClientSecret, this.googleDesktopClientId, this.googleDesktopClientSecret, this.googleMobileClientId, this.googleMobileClientSecret});
  

@override final  String? analyticsAmplitudeApiKey;
@override final  String? analyticsGoogleAnalyticsId;
@override final  ({String siteId, String url,})? analyticsMatomo;
@override final  String? Function()? googleClientId;
@override final  String? googleClientSecret;
@override final  String? dropboxKey;
@override final  String? dropboxSecret;
@override final  String? microsoftClientId;
@override final  String? microsoftClientSecret;
/// An OAuth client of the type "Desktop app", for Windows, Linux and macOS.
/// Without it, AuthPass doesn't offer Google Drive on Windows and Linux.
@override final  String? googleDesktopClientId;
@override final  String? googleDesktopClientSecret;
/// An OAuth client of the type "Web application" for Android and iOS, which
/// redirects to [Env.oauthRedirectUri].
@override final  String? googleMobileClientId;
@override final  String? googleMobileClientSecret;

/// Create a copy of EnvSecrets
/// with the given fields replaced by the non-null parameter values.
@override @JsonKey(includeFromJson: false, includeToJson: false)
@pragma('vm:prefer-inline')
_$EnvSecretsCopyWith<_EnvSecrets> get copyWith => __$EnvSecretsCopyWithImpl<_EnvSecrets>(this, _$identity);



@override
bool operator ==(Object other) {
    return identical(this, other) || (other.runtimeType == runtimeType&&other is _EnvSecrets&&(identical(other.analyticsAmplitudeApiKey, analyticsAmplitudeApiKey) || other.analyticsAmplitudeApiKey == analyticsAmplitudeApiKey)&&(identical(other.analyticsGoogleAnalyticsId, analyticsGoogleAnalyticsId) || other.analyticsGoogleAnalyticsId == analyticsGoogleAnalyticsId)&&(identical(other.analyticsMatomo, analyticsMatomo) || other.analyticsMatomo == analyticsMatomo)&&(identical(other.googleClientId, googleClientId) || other.googleClientId == googleClientId)&&(identical(other.googleClientSecret, googleClientSecret) || other.googleClientSecret == googleClientSecret)&&(identical(other.dropboxKey, dropboxKey) || other.dropboxKey == dropboxKey)&&(identical(other.dropboxSecret, dropboxSecret) || other.dropboxSecret == dropboxSecret)&&(identical(other.microsoftClientId, microsoftClientId) || other.microsoftClientId == microsoftClientId)&&(identical(other.microsoftClientSecret, microsoftClientSecret) || other.microsoftClientSecret == microsoftClientSecret)&&(identical(other.googleDesktopClientId, googleDesktopClientId) || other.googleDesktopClientId == googleDesktopClientId)&&(identical(other.googleDesktopClientSecret, googleDesktopClientSecret) || other.googleDesktopClientSecret == googleDesktopClientSecret)&&(identical(other.googleMobileClientId, googleMobileClientId) || other.googleMobileClientId == googleMobileClientId)&&(identical(other.googleMobileClientSecret, googleMobileClientSecret) || other.googleMobileClientSecret == googleMobileClientSecret));
}


@override
int get hashCode {
    return Object.hash(runtimeType,analyticsAmplitudeApiKey,analyticsGoogleAnalyticsId,analyticsMatomo,googleClientId,googleClientSecret,dropboxKey,dropboxSecret,microsoftClientId,microsoftClientSecret,googleDesktopClientId,googleDesktopClientSecret,googleMobileClientId,googleMobileClientSecret);
}

@override
String toString() {
    return 'EnvSecrets(analyticsAmplitudeApiKey: $analyticsAmplitudeApiKey, analyticsGoogleAnalyticsId: $analyticsGoogleAnalyticsId, analyticsMatomo: $analyticsMatomo, googleClientId: $googleClientId, googleClientSecret: $googleClientSecret, dropboxKey: $dropboxKey, dropboxSecret: $dropboxSecret, microsoftClientId: $microsoftClientId, microsoftClientSecret: $microsoftClientSecret, googleDesktopClientId: $googleDesktopClientId, googleDesktopClientSecret: $googleDesktopClientSecret, googleMobileClientId: $googleMobileClientId, googleMobileClientSecret: $googleMobileClientSecret)';
}


}

/// @nodoc
abstract mixin class _$EnvSecretsCopyWith<$Res> implements $EnvSecretsCopyWith<$Res> {
  factory _$EnvSecretsCopyWith(_EnvSecrets value, $Res Function(_EnvSecrets) _then) = __$EnvSecretsCopyWithImpl;
@override @useResult
$Res call({
 String? analyticsAmplitudeApiKey, String? analyticsGoogleAnalyticsId, ({String siteId, String url,})? analyticsMatomo, String? Function()? googleClientId, String? googleClientSecret, String? dropboxKey, String? dropboxSecret, String? microsoftClientId, String? microsoftClientSecret, String? googleDesktopClientId, String? googleDesktopClientSecret, String? googleMobileClientId, String? googleMobileClientSecret
});




}
/// @nodoc
class __$EnvSecretsCopyWithImpl<$Res>
    implements _$EnvSecretsCopyWith<$Res> {
  __$EnvSecretsCopyWithImpl(this._self, this._then);

  final _EnvSecrets _self;
  final $Res Function(_EnvSecrets) _then;

/// Create a copy of EnvSecrets
/// with the given fields replaced by the non-null parameter values.
@override @pragma('vm:prefer-inline') $Res call({Object? analyticsAmplitudeApiKey = freezed,Object? analyticsGoogleAnalyticsId = freezed,Object? analyticsMatomo = freezed,Object? googleClientId = freezed,Object? googleClientSecret = freezed,Object? dropboxKey = freezed,Object? dropboxSecret = freezed,Object? microsoftClientId = freezed,Object? microsoftClientSecret = freezed,Object? googleDesktopClientId = freezed,Object? googleDesktopClientSecret = freezed,Object? googleMobileClientId = freezed,Object? googleMobileClientSecret = freezed,}) {
  return _then(_EnvSecrets(
analyticsAmplitudeApiKey: freezed == analyticsAmplitudeApiKey ? _self.analyticsAmplitudeApiKey : analyticsAmplitudeApiKey // ignore: cast_nullable_to_non_nullable
as String?,analyticsGoogleAnalyticsId: freezed == analyticsGoogleAnalyticsId ? _self.analyticsGoogleAnalyticsId : analyticsGoogleAnalyticsId // ignore: cast_nullable_to_non_nullable
as String?,analyticsMatomo: freezed == analyticsMatomo ? _self.analyticsMatomo : analyticsMatomo // ignore: cast_nullable_to_non_nullable
as ({String siteId, String url,})?,googleClientId: freezed == googleClientId ? _self.googleClientId : googleClientId // ignore: cast_nullable_to_non_nullable
as String? Function()?,googleClientSecret: freezed == googleClientSecret ? _self.googleClientSecret : googleClientSecret // ignore: cast_nullable_to_non_nullable
as String?,dropboxKey: freezed == dropboxKey ? _self.dropboxKey : dropboxKey // ignore: cast_nullable_to_non_nullable
as String?,dropboxSecret: freezed == dropboxSecret ? _self.dropboxSecret : dropboxSecret // ignore: cast_nullable_to_non_nullable
as String?,microsoftClientId: freezed == microsoftClientId ? _self.microsoftClientId : microsoftClientId // ignore: cast_nullable_to_non_nullable
as String?,microsoftClientSecret: freezed == microsoftClientSecret ? _self.microsoftClientSecret : microsoftClientSecret // ignore: cast_nullable_to_non_nullable
as String?,googleDesktopClientId: freezed == googleDesktopClientId ? _self.googleDesktopClientId : googleDesktopClientId // ignore: cast_nullable_to_non_nullable
as String?,googleDesktopClientSecret: freezed == googleDesktopClientSecret ? _self.googleDesktopClientSecret : googleDesktopClientSecret // ignore: cast_nullable_to_non_nullable
as String?,googleMobileClientId: freezed == googleMobileClientId ? _self.googleMobileClientId : googleMobileClientId // ignore: cast_nullable_to_non_nullable
as String?,googleMobileClientSecret: freezed == googleMobileClientSecret ? _self.googleMobileClientSecret : googleMobileClientSecret // ignore: cast_nullable_to_non_nullable
as String?,
  ));
}


}

// dart format on
