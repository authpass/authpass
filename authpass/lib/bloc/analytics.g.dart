// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'analytics.dart';

// **************************************************************************
// AnalyticsEventGenerator
// **************************************************************************

// ignore_for_file: unnecessary_statements

// useNullSafetySyntax: true
class _$AnalyticsEvents extends AnalyticsEvents with AnalyticsEventStubsImpl {
  _$AnalyticsEvents([TrackAnalytics? tracker]) {
    tracker != null ? registerTracker(tracker) : null;
  }

  @override
  void trackOnboardingNew({
    String category = 'onboarding',
    String action = 'click',
    String label = 'onboardingNewbie',
  }) => trackEvent('onboardingNew', <String, Object?>{
    'category': category,
    'action': action,
    'label': label,
  });

  @override
  void trackOnboardingExisting({
    String category = 'onboarding',
    String action = 'click',
    String label = 'onboardingExisting',
  }) => trackEvent('onboardingExisting', <String, Object?>{
    'category': category,
    'action': action,
    'label': label,
  });

  @override
  void trackActionPressed({required String action}) =>
      trackEvent('actionPressed', <String, Object?>{'action': action});

  @override
  void trackCreateFileAt({
    required String cloudStorageId,
    required String category,
  }) => trackEvent('createFileAt', <String, Object?>{
    'cloudStorageId': cloudStorageId,
    'category': category,
  });

  @override
  void trackCreateFile() => trackEvent('createFile', <String, Object?>{});

  @override
  void trackOpenFile() => trackEvent('openFile', <String, Object?>{});

  @override
  void trackSelectEntry({EntrySelectionType? type}) =>
      trackEvent('selectEntry', <String, Object?>{'type': type.toString()});

  @override
  void trackCloseAllFiles({required int count}) =>
      trackEvent('closeAllFiles', <String, Object?>{'count': count});

  @override
  void trackLockAllFiles({required int count}) =>
      trackEvent('lockAllFiles', <String, Object?>{'count': count});

  @override
  void trackUserType({String? userType}) =>
      trackEvent('userType', <String, Object?>{'userType': userType});

  @override
  void trackCloseFile() => trackEvent('closeFile', <String, Object?>{});

  @override
  void trackPasswordListEmpty() =>
      trackEvent('passwordListEmpty', <String, Object?>{});

  @override
  void trackQuickUnlock(QuickUnlockResult result) =>
      trackEvent('quickUnlock', <String, Object?>{'result': result.toString()});

  @override
  void trackSave() => trackEvent('save', <String, Object?>{});

  @override
  void trackSaveConflict({required bool success}) =>
      trackEvent('saveConflict', <String, Object?>{'success': success});

  @override
  void trackAutofillMirror({required bool success}) =>
      trackEvent('autofillMirror', <String, Object?>{'success': success});

  @override
  void trackDrawerOpen() => trackEvent('drawerOpen', <String, Object?>{});

  @override
  void trackAttachmentAction(String action, {String category = 'attachment'}) =>
      trackEvent('attachmentAction', <String, Object?>{
        'action': action,
        'category': category,
      });

  @override
  void trackAttachmentAdd(
    AttachmentAddType action,
    String ext,
    int value, {
    String category = 'attachmentAdd',
  }) => trackEvent('attachmentAdd', <String, Object?>{
    'action': action.toString(),
    'ext': ext,
    'value': value,
    'category': category,
  });

  @override
  void trackCloudAuth(
    CloudAuthAction action, {
    String label = 'auth',
    String category = 'cloud',
  }) => trackEvent('cloudAuth', <String, Object?>{
    'action': action.toString(),
    'label': label,
    'category': category,
  });

  @override
  void trackGroupDelete(
    GroupDeleteResult result, {
    String category = 'group',
  }) => trackEvent('groupDelete', <String, Object?>{
    'result': result.toString(),
    'category': category,
  });

  @override
  void trackGroupCreate({String category = 'group'}) =>
      trackEvent('groupCreate', <String, Object?>{'category': category});

  @override
  void trackPermanentlyDeleteEntry({
    String category = 'entry',
    String action = 'perm-delete',
    String label = 'confirm',
  }) => trackEvent('permanentlyDeleteEntry', <String, Object?>{
    'category': category,
    'action': action,
    'label': label,
  });

  @override
  void trackPermanentlyDeleteEntryCancel({
    String category = 'entry',
    String action = 'perm-delete',
    String label = 'cancel',
  }) => trackEvent('permanentlyDeleteEntryCancel', <String, Object?>{
    'category': category,
    'action': action,
    'label': label,
  });

  @override
  void trackPermanentlyDeleteGroup({
    String category = 'group',
    String action = 'perm-delete',
    String label = 'confirm',
  }) => trackEvent('permanentlyDeleteGroup', <String, Object?>{
    'category': category,
    'action': action,
    'label': label,
  });

  @override
  void trackPermanentlyDeleteGroupCancel({
    String category = 'group',
    String action = 'perm-delete',
    String label = 'cancel',
  }) => trackEvent('permanentlyDeleteGroupCancel', <String, Object?>{
    'category': category,
    'action': action,
    'label': label,
  });

  @override
  void _trackPreferences({
    required String action,
    required String to,
    String? category,
  }) => trackEvent('preferences', <String, Object?>{
    'action': action,
    'to': to,
    'category': category,
  });

  @override
  void trackAutofillFilter({required bool matched}) =>
      trackEvent('autofillFilter', <String, Object?>{'matched': matched});

  @override
  void trackAutofillSave({required bool success}) =>
      trackEvent('autofillSave', <String, Object?>{'success': success});

  @override
  void trackAutofillSelect() =>
      trackEvent('autofillSelect', <String, Object?>{});

  @override
  void trackTryUnlock({required TryUnlockResult action}) =>
      trackEvent('tryUnlock', <String, Object?>{'action': action.toString()});

  @override
  void trackCopyPassword({
    String category = 'copyClipboard',
    String action = 'swipe',
    String label = 'password',
  }) => trackEvent('copyPassword', <String, Object?>{
    'category': category,
    'action': action,
    'label': label,
  });

  @override
  void trackCopyUsername({
    String category = 'copyClipboard',
    String action = 'swipe',
    String label = 'username',
  }) => trackEvent('copyUsername', <String, Object?>{
    'category': category,
    'action': action,
    'label': label,
  });

  @override
  void trackEntryAction(EntryActionType label, {String action = 'entry'}) =>
      trackEvent('entryAction', <String, Object?>{
        'label': label.toString(),
        'action': action,
      });

  @override
  void trackBackupBanner(BannerAction action) => trackEvent(
    'backupBanner',
    <String, Object?>{'action': action.toString()},
  );

  @override
  void trackAutofillBanner(BannerAction action) => trackEvent(
    'autofillBanner',
    <String, Object?>{'action': action.toString()},
  );
}
