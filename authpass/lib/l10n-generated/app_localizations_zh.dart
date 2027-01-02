// ignore_for_file: omit_local_variable_types,unused_local_variable

// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Chinese (`zh`).
class AppLocalizationsZh extends AppLocalizations {
  AppLocalizationsZh([String locale = 'zh']) : super(locale);

  @override
  String get chromeRegister => 'Register helper';

  @override
  String get chromeRemove => 'Remove registration';

  @override
  String get chromeInstalled =>
      'Helper registered. You can use AuthPass in your browser again.';

  @override
  String get chromeRemoved => 'Helper registration removed.';

  @override
  String get chromeAskLinux =>
      'Ask for your password before filling in your browser';

  @override
  String get chromeResetLinux =>
      'Check that your keyring is unlocked. Reset the pairing to connect again.';

  @override
  String get chromePolkitUnavailable =>
      'AuthPass can’t ask for your password here. Install the polkit rule that comes with AuthPass, make sure that it asks for a password every time, and restart AuthPass to pair.';

  @override
  String get chromeNotFoundLinux =>
      'Install the stable browser from its publisher’s Linux package. Snap and Flatpak aren’t supported.';

  @override
  String get chromeRepairDetailsLinux =>
      'The registered helper is missing. Use this copy of AuthPass for all your profiles in this browser?';

  @override
  String get chromeAskWindows =>
      'Ask for Windows Hello before filling in your browser';

  @override
  String get chromeAskMac =>
      'Ask for Touch ID, Apple Watch or your Mac password before filling in your browser';

  @override
  String get chromeBetweenChecks =>
      'Between checks, another program controlling this profile could request a fill.';

  @override
  String get chromeFailed => 'Authentication failed or was cancelled.';

  @override
  String get chromeReopen =>
      'Reopen and save your paired vaults in AuthPass before unlocking browser access.';

  @override
  String get chromePairingUnavailable => 'Pairing unavailable';

  @override
  String get chromeResetWindows =>
      'Check Windows Hello and your saved pairing. Reset the pairing to connect again.';

  @override
  String get chromeResetMac =>
      'Check Keychain access and Touch ID, Apple Watch or your Mac password. Reset the pairing to connect again.';

  @override
  String get chromeReset => 'Reset pairing';

  @override
  String get chromeDisconnecting => 'Disconnecting browser…';

  @override
  String get chromeConnect => 'Connect a browser profile';

  @override
  String get chromeConnectInfo => 'You can pair one profile at a time.';

  @override
  String get chromeAddExtension => 'Add the AuthPass extension';

  @override
  String get firefoxInstall =>
      'Use the signed AuthPass add-on from Firefox Add-ons. Pin it to the toolbar before pairing.';

  @override
  String get firefoxFolderDetails =>
      'Select ~/Library/Application Support/Mozilla/NativeMessagingHosts on your Mac. Create the Mozilla and NativeMessagingHosts folders if needed, then click Register helper.';

  @override
  String get firefoxRepairDetails =>
      'Replace the existing registration and use this copy of AuthPass for all your Firefox profiles?';

  @override
  String get firefoxStoreRegistrationBlocked =>
      'AuthPass can’t verify the Firefox registration. If another copy manages it, remove the registration there first. If you reinstalled AuthPass, try pairing again after the next Microsoft Store update or contact support.';

  @override
  String get firefoxPreviewInstall =>
      'In a test profile, open about:debugging, choose This Firefox and load the AuthPass preview manifest as a temporary add-on. Use only test vaults.';

  @override
  String get firefoxFill =>
      'Click AuthPass in the Firefox toolbar or in a login field on a site you’ve enabled.';

  @override
  String get firefoxCompare =>
      'Click AuthPass in the Firefox toolbar to open the pairing page.';

  @override
  String get chromeAddExtensionInfo =>
      'Use the Chrome Web Store for Chrome, Microsoft Edge or Brave.';

  @override
  String get chromePairStep => 'Pair the browser with AuthPass';

  @override
  String get chromePairStepInfo =>
      'Compare the codes in AuthPass and the selected browser. Then choose which vaults to share.';

  @override
  String get chromeFollowsLock =>
      'Opening a vault in AuthPass also unlocks it for your browser. Locking AuthPass locks both.';

  @override
  String get chromeNeverMac =>
      'While a vault is open, another program on this Mac could ask AuthPass for its passwords. Choose a check if you run programs which you don’t fully trust.';

  @override
  String get chromeAfterStart =>
      'Click AuthPass in the browser to start the app. Open a vault and unlock browser access after each start.';

  @override
  String get chromeGetExtension => 'Get the extension';

  @override
  String get chromeHelloUnavailable =>
      'Windows Hello is unavailable. Set it up and restart AuthPass to pair.';

  @override
  String get chromeTouchUnavailable =>
      'Set up Touch ID, Apple Watch or a Mac login password and restart AuthPass to pair.';

  @override
  String get chromeOpenFirst => 'Open a vault in AuthPass first.';

  @override
  String get chromeTurnOnFirst =>
      'Turn AutoFill on for a vault in the list first.';

  @override
  String get chromePair => 'Pair browser';

  @override
  String get chromePairingExpired =>
      'Pairing took too long. Choose Pair browser to try again.';

  @override
  String browserPaired(String browser) {
    return '$browser paired';
  }

  @override
  String get chromeField =>
      'Click AuthPass in the browser toolbar or in a login field on a site you’ve enabled.';

  @override
  String get chromeDisconnectInfo =>
      'After disconnecting, your browser can’t use any vault until you pair it again.';

  @override
  String get autofillPageTitle => 'AutoFill';

  @override
  String get autofillPageMac => 'Fill logins in Safari and other apps.';

  @override
  String get autofillPageMacBrowsers =>
      'Fill logins in Safari, Chrome, Edge, Brave, Firefox and other apps.';

  @override
  String get autofillPageBrowsers =>
      'Fill logins in Chrome, Edge, Brave or Firefox.';

  @override
  String get autofillPageMacChrome =>
      'Fill logins in Safari, other apps, Chrome, Edge and Brave.';

  @override
  String get autofillPageChrome => 'Fill logins in Chrome, Edge or Brave.';

  @override
  String get autofillDatabases => 'Vaults';

  @override
  String get autofillDatabasesInfo =>
      'When you turn a vault off here, AutoFill doesn’t offer its entries anywhere.';

  @override
  String autofillPlaceStatus(String place, String status) {
    return '$place · $status';
  }

  @override
  String get autofillPlaceSafari => 'Safari and other apps';

  @override
  String get autofillSystemOff => 'Turned off, see below';

  @override
  String get autofillNeedsKdbx4 =>
      'Needs KDBX 4. Upgrade it in the settings of the vault.';

  @override
  String get autofillReady => 'Ready';

  @override
  String get autofillClosed => 'Not open in AuthPass';

  @override
  String get autofillDatabaseOff => 'AutoFill is turned off for this vault';

  @override
  String get chromeDatabaseNameless =>
      'Not open in AuthPass. You’ll see its name once it’s open.';

  @override
  String get chromeDatabaseUnsaved => 'Save your changes in AuthPass first';

  @override
  String get chromeDatabaseUnlocated =>
      'Sign in to its cloud storage in AuthPass first';

  @override
  String get chromeDatabaseNotAllowed => 'Not allowed';

  @override
  String get chromeRemoveDatabase => 'Remove';

  @override
  String chromeRemoveDatabaseNamed(String name) {
    return 'Remove $name';
  }

  @override
  String get chromeAddDatabase => 'Add…';

  @override
  String chromeAddDatabaseNamed(String name) {
    return 'Add $name';
  }

  @override
  String get chromeRemoveLastTitle => 'Disconnect the browser?';

  @override
  String chromeRemoveLastDetails(String name) {
    return 'Your browser may use only “$name”. If you remove it, AuthPass disconnects your browser. To use your browser again, you have to pair it again.';
  }

  @override
  String get chromeWaitingForStorage =>
      'Waiting for your browser to save the pairing';

  @override
  String get chromeStorageHint =>
      'If your browser cannot save, cancel and try again.';

  @override
  String get chromeConfirmPairing => 'Confirm pairing in AuthPass';

  @override
  String get chromeCompare => 'Do the codes match?';

  @override
  String get chromeSelectDatabases => 'Choose the vaults this profile may use.';

  @override
  String get chromeSelectOne => 'Choose at least one vault.';

  @override
  String get chromeCodesMatch => 'Codes match · Pair';

  @override
  String get chromeWaiting => 'Waiting for the browser';

  @override
  String get chromeCompareHint =>
      'Click Compare codes in your browser within 90 seconds.';

  @override
  String get chromeCompareFind =>
      'Can’t find it? Right-click the AuthPass icon in your browser’s toolbar and choose Options.';

  @override
  String get chromeNotFoundWindows =>
      'AuthPass couldn’t open this browser. Install its stable version for all Windows users.';

  @override
  String get browserNotFoundMac =>
      'AuthPass couldn’t open this browser. Check that the stable version is installed on your Mac.';

  @override
  String get chromeFolderTitle => 'One click in the next window';

  @override
  String get chromeFolderDetails =>
      'Your Mac will show your browser’s NativeMessagingHosts folder. Don’t change anything, just click Register helper. You only do this once.';

  @override
  String get chromeOtherCopy =>
      'Your browser is set up for another copy of AuthPass. To use this one, choose Register helper.';

  @override
  String get chromeOtherCopyBlocked =>
      'Another copy of AuthPass manages this browser. In that copy, disconnect the browser and choose Remove registration first.';

  @override
  String get chromeHelperMissing =>
      'Your browser can’t reach AuthPass any more. Choose Register helper to fix this.';

  @override
  String get chromeExtensionOutdated =>
      'Your AuthPass extension in your browser is out of date. Your browser doesn’t update it, because it was installed by hand.';

  @override
  String get chromeExtensionTooOld =>
      'This version of the AuthPass extension can’t pair with AuthPass any more. Update it in your browser, then start pairing again.';

  @override
  String get chromeUpdateExtension => 'Update the extension';

  @override
  String get chromeLocked => 'Browser access locked';

  @override
  String get chromeOpening => 'Opening vaults…';

  @override
  String get chromeUnlock => 'Unlock';

  @override
  String get chromeLock => 'Lock browser access';

  @override
  String get chromeDisconnect => 'Disconnect browser';

  @override
  String get chromeFinishing => 'Waiting for AuthPass to finish…';

  @override
  String get chromeNextCode =>
      'This code is about to expire. AuthPass fills in the next one in a few seconds.';

  @override
  String get chromeNoLogins =>
      'No login is saved for this website. You can still choose another one.';

  @override
  String get chromeNoCodeHere =>
      'No one-time code is saved for this website. You can still choose another one.';

  @override
  String get chromeNoCodes =>
      'None of the logins you share with your browser has a one-time code that AuthPass can fill in.';

  @override
  String get chromeSearch => 'Search all logins';

  @override
  String get chromeNewLogin => 'New login';

  @override
  String get chromeNewLoginDetails =>
      'AuthPass saves this login for the website, then fills it in your browser.';

  @override
  String get chromeSaveFill => 'Save and fill';

  @override
  String get chromeSaveTo => 'Save to';

  @override
  String get chromeSaveFailed =>
      'AuthPass couldn’t save the last change. Check the vault for sync problems or unsaved edits.';

  @override
  String get chromeSavedOnly =>
      'The new login is saved, but not filled in, because browser access was locked meanwhile. Click AuthPass in your browser again to fill it in.';

  @override
  String get chromeSavedNotFilled =>
      'The new login is saved, but the website didn’t get it. You can find it in AuthPass and copy its password.';

  @override
  String get chromeNewLoginFor => 'Save a new login';

  @override
  String get chromeNewLoginFromPage => 'Taken from the page';

  @override
  String chromeNewLoginTooShort(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'This website needs at least $count characters.',
      one: 'This website needs at least 1 character.',
    );
    return '$_temp0';
  }

  @override
  String chromeNewLoginTooLong(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'This website takes at most $count characters.',
      one: 'This website takes only 1 character.',
    );
    return '$_temp0';
  }

  @override
  String get chromeNewLoginExists =>
      'AuthPass already has a login with this username for this website, so it doesn’t save another one. You can find it in AuthPass, to copy or change its password.';

  @override
  String get chromeNewLoginNoVault =>
      'AuthPass can’t save a login in any vault that your browser can use. A vault may have unsaved changes or be read-only.';

  @override
  String chromeElsewhere(String username) {
    return '$username isn’t saved for this website. Compare the addresses and only continue if you trust this one.';
  }

  @override
  String get chromeSavedFor => 'Saved for';

  @override
  String get chromeThisWebsite => 'This website';

  @override
  String get chromeNoWebsite => 'No website';

  @override
  String get chromeRememberSite => 'Remember this website for this login';

  @override
  String get browserLinkWebsite => 'Link this website…';

  @override
  String browserLinkReview(String login) {
    return 'Link this website to $login?';
  }

  @override
  String get browserLinkKeep => 'Keep original website';

  @override
  String get browserLinkAdd => 'Add for this login';

  @override
  String get browserLinkWarning =>
      'Only link if you know both websites use the same account. A fake sign-in page can steal your password.';

  @override
  String get browserLinkEffect =>
      'Both sites will share one saved password, including future changes. AuthPass can offer the password and sign-in codes here without this warning. Other apps and devices using this vault may also suggest them on related sites or other ports.';

  @override
  String get browserLinkVerify =>
      'Your device will ask you to verify again before filling and saving the link.';

  @override
  String get browserLinkFill => 'Link and fill';

  @override
  String get browserLinkEmbedded =>
      'The embedded sign-in form receives your login. To link this website, open the sign-in page directly.';

  @override
  String get browserLinkUnavailable =>
      'You can fill once. To link this website, the vault must be writable and have no unsaved changes.';

  @override
  String browserLinked(String website, String savedWebsite) {
    return 'Added $website to the login for $savedWebsite. Undo removes the link for future visits. It can’t take back a login you already filled.';
  }

  @override
  String get browserUndoLink => 'Undo link';

  @override
  String browserUndoLinkReason(String website) {
    return 'remove $website from this login';
  }

  @override
  String get chromeFillRemember => 'Fill and remember';

  @override
  String get chromeBackToLogins => 'Back';

  @override
  String get chromeOnce => 'Fill once';

  @override
  String get chromeEvery => 'Before every fill';

  @override
  String get chromeRecent => 'Every 15 minutes';

  @override
  String get chromeNever => 'Never';

  @override
  String get chromeNeverWarning =>
      'Any program running as you could then read passwords from the vaults this browser may fill from.';

  @override
  String get chromeUnlockReason =>
      'unlock access to the paired vaults for your browser';

  @override
  String chromeUnlockForReason(String origin) {
    return 'unlock the paired vaults for $origin';
  }

  @override
  String get chromeDatabase => 'Vault';

  @override
  String chromeUsing(int ready, int total) {
    String _temp0 = intl.Intl.pluralLogic(
      total,
      locale: localeName,
      other: 'Your browser can use $ready of $total vaults.',
      one: 'Your browser can use its vault.',
    );
    return '$_temp0';
  }

  @override
  String chromeUnlockSome(int ready, int total) {
    return '$ready of $total vaults can be unlocked.';
  }

  @override
  String chromeUnlockFor(String origin) {
    return 'Unlock to choose a login for $origin';
  }

  @override
  String chromeOpenPaired(int total) {
    String _temp0 = intl.Intl.pluralLogic(
      total,
      locale: localeName,
      other:
          'Your browser can’t use any of its vaults right now. The list of vaults shows why.',
      one:
          'Your browser can’t use its vault right now. The list of vaults shows why.',
    );
    return '$_temp0';
  }

  @override
  String chromeOpenPairedFor(String origin) {
    return 'Your browser is waiting for a login for $origin. You’ll continue here afterwards.';
  }

  @override
  String get chromeOpenDatabase => 'Open vault';

  @override
  String get chromeFillBoth => 'Fill a login in your browser';

  @override
  String get chromeFillUser => 'Fill a username in your browser';

  @override
  String get chromeContinueLogin => 'Continue with the same login';

  @override
  String get chromeFillPassword => 'Fill a password in your browser';

  @override
  String get chromeFillCode => 'Fill a one-time code in your browser';

  @override
  String chromeFillEmbedded(String page) {
    return 'Embedded in $page';
  }

  @override
  String chromeConfirmRelated(String username, String site) {
    return 'Use $username saved for $site here?';
  }

  @override
  String chromeConfirmEmbedded(String username, String site, String host) {
    return '$username is saved for $site, but $host will get it. Only continue if you trust $host.';
  }

  @override
  String chromePairReason(String names, String frequency) {
    return 'pair your browser with $names. Ask before filling: $frequency.';
  }

  @override
  String chromeTurnOffReason(String warning) {
    return 'turn off authentication for browser fills. $warning';
  }

  @override
  String chromeReduceReason(String frequency) {
    return 'reduce authentication for your browser to “$frequency”';
  }

  @override
  String chromeFillReason(String origin) {
    return 'fill a login on $origin';
  }

  @override
  String chromeRememberReason(String origin) {
    return 'fill in and remember $origin';
  }

  @override
  String browserWriteReason(String origin) {
    return 'change saved logins for $origin';
  }

  @override
  String get browserChooseInstead => 'Fill a saved login instead';

  @override
  String get browserCheckUpdate =>
      'Replace the password with the one from this page? You can undo this here if the website rejects it.';

  @override
  String get browserChangeMissing =>
      'No matching login to update for this exact website. Check the account and open the correct vault.';

  @override
  String chromeSaveReason(String origin) {
    return 'save a new login for $origin';
  }

  @override
  String chromeFillCodeReason(String origin) {
    return 'fill a one-time code on $origin';
  }

  @override
  String chromePasskeyReason(String site) {
    return 'sign in to $site with a passkey';
  }

  @override
  String get chromePasskeyAsks => 'Sign in with a passkey';

  @override
  String chromePasskeyFor(String domain) {
    return 'Asks for a passkey of $domain';
  }

  @override
  String get chromePasskeyOffer =>
      'Do you want to use a passkey from AuthPass? Another one can be in your browser, on your phone or on a security key.';

  @override
  String get chromePasskeyUse => 'Use AuthPass';

  @override
  String get chromePasskeyOther => 'Use another passkey';

  @override
  String get chromePasskeyAlways => 'Always use the browser on this website';

  @override
  String get chromePasskeyChoose => 'Which passkey do you want to use?';

  @override
  String get chromePasskeyNone =>
      'AuthPass has no passkey for this website in the vaults that your browser can use.';

  @override
  String chromePasskeyCreatedOn(String site) {
    return 'Created on $site';
  }

  @override
  String chromePasskeyLook(String username) {
    return 'The passkey of $username wasn’t created on this website. Compare the addresses and only continue if you trust this one.';
  }

  @override
  String get chromePasskeyBelongsTo => 'Passkey of';

  @override
  String get chromePasskeySignIn => 'Sign in';

  @override
  String chromePasskeyCreateReason(String site) {
    return 'create a passkey for $site';
  }

  @override
  String get chromePasskeyCreate => 'Create a passkey';

  @override
  String chromePasskeyCreateOffer(String username) {
    return 'Do you want to save a passkey for $username in AuthPass? You can also save it in your browser, on your phone or on a security key.';
  }

  @override
  String get chromePasskeyCreateOther => 'Save it somewhere else';

  @override
  String chromePasskeyCreateLook(String domain) {
    return 'This passkey will work on every website of $domain, not only on this one. Compare the addresses and only continue if you trust this website.';
  }

  @override
  String get chromePasskeyCreateVault =>
      'Which vault do you want to save the passkey in?';

  @override
  String get chromePasskeyCreateNoVault =>
      'AuthPass can’t save a passkey in any vault that your browser can use. A vault may have unsaved changes or be read-only.';

  @override
  String get chromePasskeyCreateSaving =>
      'Saving the passkey. Stay on the website until this is done.';

  @override
  String get chromePasskeyCreateHide => 'Keep using AuthPass';

  @override
  String get chromePasskeyCreateExists =>
      'AuthPass already has a passkey for this account. Use it to sign in, or remove it from its entry before you create a new one.';

  @override
  String get chromePasskeyCreateFailed =>
      'AuthPass couldn’t save the passkey. Check your connection and that the vault has no unsaved changes.';

  @override
  String get chromePasskeySavedOnly =>
      'The new passkey is saved, but the website didn’t get it. Create it on the website again within ten minutes, and AuthPass uses the same one.';

  @override
  String chromeAddReason(String name) {
    return 'let your browser also use $name';
  }

  @override
  String chromeClosed(String id) {
    return 'Closed vault · $id';
  }

  @override
  String get chromeOtherSites => 'Fill logins on websites';

  @override
  String get chromeOtherSitesInfo =>
      'On by default. You check the website and choose each login in AuthPass. While this is off, your browser can’t fill logins on websites. Disconnecting your browser restores the default.';

  @override
  String get chromeRegistrationFailed =>
      'Could not register the helper. Check the installation and remove any previous registration from its original app.';

  @override
  String get chromeRepair => 'Repair registration';

  @override
  String get chromeRepairDetails =>
      'The registered helper is missing. Use this copy of AuthPass for Chrome, Edge and Brave for this Windows user?';

  @override
  String get chromeRepairDetailsMac =>
      'Another copy of AuthPass is registered. Use this copy for all profiles of this browser on this Mac?';

  @override
  String get chromeUnavailable =>
      'Browser autofill requires Windows x64 or an Apple Silicon Mac with macOS 15 or later. If your device is supported, restart AuthPass and try again.';

  @override
  String get chromeUnavailableLinux =>
      'Browser autofill couldn’t start. If AuthPass is already open in another window, use that one. Browser autofill also needs a desktop that tells AuthPass when the screen is locked, such as GNOME, KDE Plasma, Cinnamon, MATE or Xfce. If you use one of them, restart AuthPass and try again.';

  @override
  String get chromeBack => 'Back to AuthPass';

  @override
  String get shareUsageStatistics => 'Share usage statistics';

  @override
  String get shareUsageStatisticsDetails =>
      'Matomo counts installations, setup steps, storage choices, AutoFill settings, browser pairing, fills, saves, passkey use and errors. Browser requests include the extension version when known. Reports include a random ID saved here, app version and build, distribution, release track, OS version, processor architecture, device type, manufacturer and model family when known. On Linux they include the distribution and desktop. Vault contents, file names, sites, account details and error messages stay private. Turning this off stops reports and deletes the local ID.';

  @override
  String get usagePreferenceSaveFailed =>
      'Could not save your choice. Statistics are off for this session. Please try again.';

  @override
  String get fieldUserName => '用户';

  @override
  String get fieldPassword => '密码';

  @override
  String get fieldWebsite => '目标网站';

  @override
  String get fieldTitle => '标题';

  @override
  String get fieldNotes => 'Notes';

  @override
  String get fieldTotp => '基于时间的身份验证 (TOTP)';

  @override
  String get english => 'English';

  @override
  String get german => '德语';

  @override
  String get russian => '俄语';

  @override
  String get ukrainian => '乌克兰语';

  @override
  String get lithuanian => '立陶宛语';

  @override
  String get french => '法语';

  @override
  String get spanish => '西班牙语';

  @override
  String get indonesian => '印度尼西亚语';

  @override
  String get turkish => '土耳其语';

  @override
  String get hebrew => '希伯来语';

  @override
  String get italian => '意大利语';

  @override
  String get chineseSimplified => '简体中文';

  @override
  String get chineseTraditional => '繁体中文';

  @override
  String get portugueseBrazilian => '葡萄牙语（巴西）';

  @override
  String get slovak => '斯洛伐克语';

  @override
  String get dutch => '荷兰语';

  @override
  String get createNewFile => '新建一个';

  @override
  String get openFile => '打开文件';

  @override
  String get quickUnlockingFiles => '正在解锁文件…';

  @override
  String get quickUnlockSetupCanceled => 'Quick Unlock setup was cancelled.';

  @override
  String get quickUnlockSetupFailed =>
      'Could not save your password for Quick Unlock. You will need to enter it next time.';

  @override
  String openFileProgress(Object fileName, Object current, Object totalCount) {
    return '正在准备 $fileName …\n已完成($current / $totalCount)';
  }

  @override
  String get createNewKeepass => '首次使用？\n创建新的密码库';

  @override
  String get noFilesHaveBeenOpenYet => '尚未打开任何文件';

  @override
  String get preferenceLanguage => '界面语言';

  @override
  String get preferenceTextScaleFactor => '字体大小';

  @override
  String get preferenceVisualDensity => '图标密度';

  @override
  String get preferenceRowsCompact => 'Compact';

  @override
  String get preferenceRowsNormal => 'Normal';

  @override
  String get preferenceRowsSpacious => 'Spacious';

  @override
  String get preferenceTheme => '应用程序主题';

  @override
  String get preferenceThemeLight => '明亮模式';

  @override
  String get preferenceThemeDark => '深色模式';

  @override
  String get preferenceSystemDefault => '跟随系统';

  @override
  String get preferenceDefault => '默认';

  @override
  String get lockAllFiles => '锁定所有数据库';

  @override
  String get idleLockTitle => 'Lock AuthPass after inactivity';

  @override
  String get macIdleLockHelp =>
      'The time starts when nobody uses the keyboard or mouse, in any app. AuthPass also locks when your Mac goes to sleep or locks its screen. Your browser can only use vaults while they are open.';

  @override
  String autoLockedIdle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Nobody used this Mac for $count minutes.',
      one: 'Nobody used this Mac for 1 minute.',
    );
    return '$_temp0 You can change this time in the settings under “Security and privacy”.';
  }

  @override
  String get idleLockHelp =>
      'Time away from AuthPass counts. Turning off the screen always locks your vaults.';

  @override
  String get reuseTitle => 'Reuse unlocked vaults for autofill';

  @override
  String get reuseHelp =>
      'The time starts when you leave AuthPass or fill after unlocking. Locking ends reuse. Immediate locking always asks for an unlock.';

  @override
  String get lockImmediately => 'Immediately on leaving AuthPass';

  @override
  String get lockNever => 'Never';

  @override
  String get reuseDisabled => 'Ask every time';

  @override
  String get reuseUntilLock => 'Until AuthPass locks';

  @override
  String get timeoutHalfMinute => '30 seconds';

  @override
  String timeoutMinutes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count minutes',
      one: '1 minute',
    );
    return '$_temp0';
  }

  @override
  String get macAutofillOff =>
      'Off. Needs Touch ID, and vaults in the format KDBX 4.';

  @override
  String get macAutofillOn =>
      'On, even after you quit AuthPass. For that, AuthPass keeps an encrypted copy of each open vault until you close the vault. Needs KDBX 4.';

  @override
  String get macAutofillTurnOn => 'Turn on';

  @override
  String get macAutofillSystemSettings => 'System Settings';

  @override
  String get macAutofillReuseTitle => 'Ask for Touch ID again after';

  @override
  String get macAutofillReuseHelp =>
      'The time starts when you use Touch ID to fill a password. It ends early if you lock AuthPass, close a vault or lock your Mac.';

  @override
  String get macAutofillSafariHelp =>
      'Safari may still ask for Touch ID itself. To change that, open System Settings › Touch ID & Password and look for “Use Touch ID for autofilling passwords”.';

  @override
  String macAutofillWindowPasswordsFor(String site) {
    return 'Passwords for $site';
  }

  @override
  String get macAutofillWindowPasswords => 'Passwords';

  @override
  String macAutofillWindowCodesFor(String site) {
    return 'One-time codes for $site';
  }

  @override
  String get macAutofillWindowCodes => 'One-time codes (TOTP)';

  @override
  String macAutofillWindowSignInTo(String site) {
    return 'Sign in to $site';
  }

  @override
  String get macAutofillWindowSearch => 'Search all entries';

  @override
  String get macAutofillWindowNoMatch =>
      'No matching entries. You can search for another one.';

  @override
  String get macAutofillWindowNothingFound => 'Nothing found.';

  @override
  String macAutofillWindowUnavailable(String databases) {
    return 'Open in AuthPass to use again: $databases';
  }

  @override
  String get macAutofillWindowOtherSiteTitle => 'Fill somewhere else?';

  @override
  String macAutofillWindowOtherSite(String entry, String site) {
    return '“$entry” is not saved for $site. Only continue if you trust it with this password.';
  }

  @override
  String macAutofillWindowOtherSiteCode(String entry, String site) {
    return '“$entry” is not saved for $site. Only continue if you trust it with this one-time code (TOTP).';
  }

  @override
  String get macAutofillWindowFillAnyway => 'Fill Anyway';

  @override
  String get macAutofillWindowCancel => 'Cancel';

  @override
  String get macAutofillWindowFill => 'Fill';

  @override
  String get macAutofillWindowSignIn => 'Sign In';

  @override
  String get macAutofillWindowUnlock => 'Unlock';

  @override
  String get macAutofillWindowShowEntries => 'Show Entries';

  @override
  String get macAutofillWindowOpenAuthPass => 'Open AuthPass';

  @override
  String get macAutofillWindowUntitled => 'Untitled';

  @override
  String get macAutofillWindowNoUserName => 'No user name';

  @override
  String get macAutofillWindowPasskey => 'Passkey';

  @override
  String get macAutofillWindowTouchIdReason => 'fill a password';

  @override
  String get macAutofillWindowTouchIdCodeReason =>
      'fill a one-time code (TOTP)';

  @override
  String get macAutofillWindowTouchIdSignInReason => 'sign in with a passkey';

  @override
  String get macAutofillWindowLockedTitle => 'AuthPass is locked';

  @override
  String get macAutofillWindowLocked =>
      'Use Touch ID to fill from your vaults.';

  @override
  String get macAutofillWindowNotPreparedTitle => 'Almost ready';

  @override
  String get macAutofillWindowNotPrepared =>
      'You turned on AutoFill, but AuthPass has not prepared your vaults for it yet. Open AuthPass, unlock your vault if it is locked, then try again here.';

  @override
  String get macAutofillWindowNoDatabasesTitle =>
      'Open AuthPass to use AutoFill';

  @override
  String get macAutofillWindowNoDatabases =>
      'Unlock your vault in AuthPass once, then try again here.\n\nIf that does not help, open the settings of the vault in AuthPass. AutoFill has to be on, and a vault older than KDBX 4 has to be upgraded.';

  @override
  String get macAutofillWindowOutdatedKeysTitle =>
      'Open your vault in AuthPass';

  @override
  String get macAutofillWindowOutdatedKeys =>
      'It has to be opened there once before AutoFill can use it again.';

  @override
  String get macAutofillWindowChangedTitle => 'Your vaults have changed';

  @override
  String get macAutofillWindowChanged =>
      'AuthPass was locked, or a vault was saved or closed. Unlock to continue.';

  @override
  String get macAutofillWindowTouchIdMissingTitle => 'AutoFill needs Touch ID';

  @override
  String get macAutofillWindowTouchIdMissing =>
      'This Mac has no Touch ID, or it cannot be used right now. You can copy the password from AuthPass.';

  @override
  String get macAutofillWindowTouchIdNotSetUpTitle => 'Touch ID is not set up';

  @override
  String get macAutofillWindowTouchIdNotSetUp =>
      'Add a fingerprint in System Settings › Touch ID & Password, then open your vault in AuthPass again.';

  @override
  String get macAutofillWindowTouchIdLockedTitle => 'Touch ID is locked';

  @override
  String get macAutofillWindowTouchIdLocked =>
      'Lock your Mac and unlock it with your password. Then try again.';

  @override
  String get macAutofillWindowTouchIdDisconnectedTitle =>
      'Touch ID is not connected';

  @override
  String get macAutofillWindowTouchIdDisconnected =>
      'Connect your keyboard with Touch ID, or open your Mac, and try again.';

  @override
  String get macAutofillWindowTouchIdNotRecognizedTitle =>
      'Touch ID did not recognize you';

  @override
  String get macAutofillWindowTouchIdNotRecognized => 'Try again.';

  @override
  String get macAutofillWindowEntryNotForSiteTitle =>
      'This entry does not match';

  @override
  String get macAutofillWindowEntryNotForSite =>
      'It was removed, or its website changed. Choose another entry from the list.';

  @override
  String get macAutofillWindowEntryWithoutPasswordTitle =>
      'This entry has no password';

  @override
  String get macAutofillWindowEntryWithoutPassword =>
      'Add one in AuthPass, or choose another entry.';

  @override
  String get macAutofillWindowPasskeyNotFoundTitle =>
      'This passkey is not available';

  @override
  String get macAutofillWindowPasskeyNotFound =>
      'It was removed or changed in AuthPass. Cancel, and sign in another way.';

  @override
  String get macAutofillWindowCannotCreatePasskeysTitle =>
      'Creating passkeys needs macOS 15';

  @override
  String get macAutofillWindowCannotCreatePasskeys =>
      'Update macOS, or cancel and save this passkey somewhere else. Signing in with passkeys from AuthPass works on this Mac.';

  @override
  String get macAutofillWindowCannotCreateWithoutTouchId =>
      'This Mac has no Touch ID, or it cannot be used right now. Cancel, and save this passkey somewhere else.';

  @override
  String macAutofillWindowNewPasskeyFor(String site) {
    return 'Create a passkey for $site';
  }

  @override
  String get macAutofillWindowNewPasskey => 'Create a passkey';

  @override
  String get macAutofillWindowSite => 'Website or app';

  @override
  String get macAutofillWindowAccount => 'Account';

  @override
  String get macAutofillWindowSavePasskeyIn => 'Save in';

  @override
  String get macAutofillWindowCreatePasskey => 'Create';

  @override
  String get macAutofillWindowTryAgain => 'Try Again';

  @override
  String get macAutofillWindowSavingPasskey => 'Saving the passkey…';

  @override
  String get macAutofillWindowTouchIdCreateReason => 'create a passkey';

  @override
  String get macAutofillWindowUnlockForPasskeyTitle =>
      'Unlock your vault in AuthPass';

  @override
  String get macAutofillWindowUnlockForPasskey =>
      'AuthPass saves the new passkey there. This window continues by itself.';

  @override
  String get macAutofillWindowCannotStorePasskeyTitle =>
      'No open vault can store the passkey';

  @override
  String get macAutofillWindowCannotStorePasskey =>
      'A vault can’t if it is read-only, has unsaved changes, is older than KDBX 4 or has AutoFill turned off. Change that or open another one in AuthPass. This window continues by itself.';

  @override
  String get macAutofillWindowPasskeyNotAcceptedTitle =>
      'This website needs another kind of passkey';

  @override
  String get macAutofillWindowPasskeyNotAccepted =>
      'AuthPass cannot create it. Cancel, and save this passkey somewhere else.';

  @override
  String get macAutofillWindowPasskeyExistsTitle =>
      'You already have this passkey';

  @override
  String get macAutofillWindowPasskeyExists =>
      'Your vault has a passkey for this account. To replace it, delete the old one in AuthPass first, then try again.';

  @override
  String get macAutofillWindowPasskeyNotSavedTitle =>
      'The passkey was not saved';

  @override
  String get macAutofillWindowPasskeyNotSaved =>
      'AuthPass could not save your vault. Check there that it is open and can be saved, then try again.';

  @override
  String get macAutofillWindowPasskeyFailedTitle =>
      'Something went wrong with the passkey';

  @override
  String get macAutofillWindowPasskeyFailed =>
      'Try again. If it happens again, quit AuthPass and open it once more.';

  @override
  String get macAutofillWindowFailedTitle => 'AuthPass could not fill';

  @override
  String get macAutofillWindowFailed =>
      'Something went wrong. Try again, or copy the password from AuthPass.';

  @override
  String get iosAutofillWindowNewPasskeyFor => 'New passkey for';

  @override
  String get iosAutofillWindowAccount => 'Account';

  @override
  String get iosAutofillWindowWhichVault => 'Which vault should it go into?';

  @override
  String get iosAutofillWindowVaultHint => 'Creates the passkey in this vault';

  @override
  String iosAutofillWindowCreateInVault(String vault) {
    return 'Create in $vault';
  }

  @override
  String get iosAutofillWindowOpenAfterwards =>
      'Open AuthPass afterwards to add it to your vault. Until then it only works on this device.';

  @override
  String iosAutofillWindowFaceIdCreateReason(String site) {
    return 'Create a passkey for $site';
  }

  @override
  String get iosAutofillWindowPasskeyNotAccepted =>
      'This website or app doesn’t accept the kind of passkey AuthPass creates.';

  @override
  String get iosAutofillWindowNoVaultsForPasskey =>
      'Open AuthPass and turn on AutoFill for a vault. Then try again.';

  @override
  String get iosAutofillWindowCannotStorePasskey =>
      'AuthPass can’t save a passkey in your vaults right now. Open your vault in AuthPass once, then try again.';

  @override
  String get iosAutofillWindowVaultNotOpened =>
      'AuthPass could not open this vault. Open it in AuthPass once, then try again.';

  @override
  String get iosAutofillWindowPasskeyExists =>
      'Your vault has a passkey for this account. To replace it, delete the old one in AuthPass first, then try again.';

  @override
  String get iosAutofillWindowPasskeyFailed =>
      'AuthPass could not create the passkey. Nothing was saved.';

  @override
  String get iosAutofillWindowClose => 'Close';

  @override
  String get iosAutofillWindowSignInTo => 'Sign in to';

  @override
  String get iosAutofillWindowAutoFill => 'AuthPass AutoFill';

  @override
  String get iosAutofillWindowChooseLogin => 'Choose a login';

  @override
  String get iosAutofillWindowChooseEntry => 'Choose an entry';

  @override
  String get iosAutofillWindowSearch => 'Search';

  @override
  String get iosAutofillWindowNothingFound => 'Nothing found.';

  @override
  String get iosAutofillWindowNothingToInsert =>
      'Your vaults have nothing to fill yet.';

  @override
  String get iosAutofillWindowInsertFrom => 'Fill from';

  @override
  String get iosAutofillWindowUserName => 'User name';

  @override
  String get iosAutofillWindowPassword => 'Password';

  @override
  String get iosAutofillWindowCode => 'One-time code (TOTP)';

  @override
  String get iosAutofillWindowInsertHint =>
      'iOS doesn’t tell AuthPass which website or app this is for. Check that it’s the right one.';

  @override
  String get iosAutofillWindowPasskeys => 'Passkeys';

  @override
  String get iosAutofillWindowPasswords => 'Passwords';

  @override
  String get iosAutofillWindowCodes => 'One-time codes (TOTP)';

  @override
  String get iosAutofillWindowUntitled => 'Untitled';

  @override
  String get iosAutofillWindowOneWaiting =>
      'A new passkey is not in your vault yet. Open AuthPass to add it.';

  @override
  String iosAutofillWindowSeveralWaiting(String count) {
    return 'New passkeys which are not in your vaults yet: $count. Open AuthPass to add them.';
  }

  @override
  String get iosAutofillWindowNoMatch =>
      'You have no login for this website or app.';

  @override
  String get iosAutofillWindowNoCodeMatch =>
      'You have no one-time code (TOTP) for this website or app.';

  @override
  String iosAutofillWindowFaceIdSignInReason(String site) {
    return 'Sign in to $site';
  }

  @override
  String get iosAutofillWindowFaceIdFillReason =>
      'Unlock AuthPass to fill a password';

  @override
  String get iosAutofillWindowFaceIdCodeReason =>
      'Unlock AuthPass to fill a one-time code (TOTP)';

  @override
  String get iosAutofillWindowFaceIdInsertReason =>
      'Unlock AuthPass to choose what to fill';

  @override
  String get iosAutofillWindowNoVaults =>
      'Open AuthPass and turn on AutoFill for a vault.';

  @override
  String get iosAutofillWindowLockedEntries =>
      'Unlock AuthPass to see your logins.';

  @override
  String get iosAutofillWindowLockedPasskey =>
      'Unlock AuthPass to use your passkey.';

  @override
  String get iosAutofillWindowUnlock => 'Unlock';

  @override
  String get iosAutofillWindowTryAgain => 'Try again';

  @override
  String iosAutofillWindowNotRecognized(String biometry) {
    return '$biometry did not recognize you. Try again.';
  }

  @override
  String iosAutofillWindowBiometryLocked(String biometry) {
    return '$biometry is locked. Lock your device, unlock it with your passcode, then try again.';
  }

  @override
  String get iosAutofillWindowBiometryNotSetUp =>
      'AutoFill needs Face ID or Touch ID, which is not set up on this device.';

  @override
  String get iosAutofillWindowVaultsChanging =>
      'AuthPass is updating your vaults. Try again.';

  @override
  String get iosAutofillWindowVaultsNotRead =>
      'AuthPass could not read your vaults.';

  @override
  String get iosAutofillWindowEntryNotRead =>
      'AuthPass could not read that entry.';

  @override
  String get iosAutofillWindowPasskeyNotFound =>
      'This passkey is not in your vaults any more. Open AuthPass to update the suggestions.';

  @override
  String get iosAutofillWindowCodeNotFound =>
      'This one-time code (TOTP) is not in your vaults any more. Open AuthPass to update the suggestions.';

  @override
  String get iosAutofillWindowSetupReadyTitle => 'Your vaults are ready';

  @override
  String get iosAutofillWindowSetupReady =>
      'AuthPass offers the logins of these vaults when an app or website asks.';

  @override
  String get iosAutofillWindowSetupChange =>
      'You can change this for each vault in AuthPass.';

  @override
  String get iosAutofillWindowSetupEmptyTitle => 'No vaults yet';

  @override
  String get iosAutofillWindowSetupEmpty =>
      'Open AuthPass, choose a vault, and turn on AutoFill for it.\n\nEach vault is turned on separately, because AuthPass keeps a copy of it for AutoFill until you turn it off again.';

  @override
  String get iosAutofillWindowSetupNoKeyTitle => 'Open AuthPass to finish';

  @override
  String get iosAutofillWindowSetupNoKey =>
      'AutoFill is turned on, but it can’t open your vault yet, or the vault was changed on another device. Open AuthPass and unlock it once.';

  @override
  String get iosAutofillWindowSetupBrokenTitle => 'AutoFill is not ready';

  @override
  String get iosAutofillWindowSetupNoContainer =>
      'AutoFill can’t reach the files of AuthPass. Installing AuthPass again may help.';

  @override
  String get iosAutofillWindowSetupUnreadable =>
      'The list of vaults could not be read.';

  @override
  String get iosAutofillWindowDone => 'Done';

  @override
  String get timeoutUpdateFailed => 'Couldn’t change the lock settings.';

  @override
  String get unlockDrafts =>
      'Your changes are still open. Unlock each vault to continue.';

  @override
  String get preferenceAllowScreenshots => '允许对本应用截屏';

  @override
  String get androidAutofillTitle => 'Use AuthPass for Android autofill';

  @override
  String get androidAutofillOff =>
      'Choose AuthPass in Android settings. Chrome also needs its own setting.';

  @override
  String get androidAutofillOn =>
      'Android is using AuthPass. Tap a login field to get started.';

  @override
  String get androidAutofillUnsupported => 'AutoFill needs Android 8 or later.';

  @override
  String get androidAutofillUnknown =>
      'Couldn’t check Android autofill. Tap to try again.';

  @override
  String get androidAutofillBrowserOn =>
      'Set to use Android’s autofill service';

  @override
  String get androidAutofillBrowserUnknown =>
      'Chrome hasn’t reported its setting. If you use Chrome, select “Autofill using another service” in Chrome settings and restart Chrome. Tap to check again.';

  @override
  String get androidAutofillSettingsFailed =>
      'Couldn’t open settings. Open them manually to change autofill.';

  @override
  String get androidAutofillPreviews => 'Show matching accounts';

  @override
  String get androidAutofillPreviewsFailed =>
      'Couldn’t change account previews.';

  @override
  String get androidAutofillPreviewsHelp =>
      'Show up to two entry titles and masked usernames in Android’s dropdown. Leave off to search privately in AuthPass.';

  @override
  String get androidAutofillInline => 'Suggestions in the keyboard';

  @override
  String get androidAutofillInlineHelp =>
      'Show AuthPass above the keys instead of in Android’s dropdown. If nothing appears there, your keyboard may not support it. Turn this off again.';

  @override
  String get androidAutofillInlineFailed =>
      'Couldn’t change suggestions in the keyboard.';

  @override
  String get androidOfferSave => 'Offer to save logins';

  @override
  String get androidOfferSaveHelp =>
      'After you sign in to an app or website, Android asks whether AuthPass should save the login or your new password.';

  @override
  String get androidOfferSaveFailed =>
      'Couldn’t change whether AuthPass offers to save logins.';

  @override
  String get androidOfferSaveNotice =>
      'AuthPass can save the logins you type into apps and websites.';

  @override
  String get androidOfferSaveTurnOn => 'Turn on';

  @override
  String get androidAutofillVault =>
      'Include this vault in Android autofill suggestions and Search AuthPass.';

  @override
  String get autofillExcludedVault =>
      'Autofill is off for this vault. Open it in AuthPass to change that setting.';

  @override
  String get androidAutofillSetup => 'Set up autofill';

  @override
  String get enableAutofillSuggestionBanner => '需要开启密码自动填充功能吗？';

  @override
  String get dismissAutofillSuggestionBannerButton => '不需要';

  @override
  String get enableAutofillSuggestionBannerButton => '启用！';

  @override
  String get preferenceTitle => '设置';

  @override
  String get settingsSecurity => 'Security and privacy';

  @override
  String get settingsSecuritySummary => 'Locking, website icons and statistics';

  @override
  String get settingsAutofillSummary => 'Fill logins in apps and websites';

  @override
  String get settingsAppearance => 'Appearance';

  @override
  String get settingsAppearanceSummary => 'Theme, text size and language';

  @override
  String get settingsSearch => 'Search';

  @override
  String get settingsSearchSummary => 'Where the search looks';

  @override
  String get settingsVaultsNoneOpen => 'No vault is open';

  @override
  String get settingsHelp => 'Help and about';

  @override
  String appVersion(String version) {
    return 'Version $version';
  }

  @override
  String get preferenceEnableSystemWideShortcuts => '启用全局快捷键';

  @override
  String get preferenceEnableSystemWideShortcutsHelp =>
      '将 Ctrl+Alt+F 注册为打开搜索的全局快捷键';

  @override
  String get preferencesSearchFields => '自定义搜索范围';

  @override
  String get preferencesSearchFieldsDefault =>
      'Everything except passwords and other hidden fields';

  @override
  String get preferencesSearchFieldPromptTitle => '搜索范围';

  @override
  String get preferencesSearchFieldPromptLabel => '允许搜索的字段列表，用半角逗号分隔';

  @override
  String preferencesSearchFieldPromptHelp(
    Object wildCardCharacter,
    Object defaultSearchFields,
  ) {
    return '使用 $wildCardCharacter 代表所有字段，留空则使用默认字段 ($defaultSearchFields)';
  }

  @override
  String get aboutAppName => 'Authpass';

  @override
  String get aboutLinkFeedback => '欢迎反馈意见！';

  @override
  String get aboutLinkVisitWebsite => '别忘了参观一下我们的网站';

  @override
  String get aboutLinkGitHub => '本项目是自由开源软件！';

  @override
  String aboutLogFile(String logFilePath) {
    return '日志文件: $logFilePath';
  }

  @override
  String get aboutLinkContributors => '显示贡献者';

  @override
  String get unableToLaunchUrlTitle => '无法打开链接';

  @override
  String unableToLaunchUrlDescription(Object url, Object openError) {
    return '打开链接 $url 失败: $openError';
  }

  @override
  String get unableToLaunchUrlNoHandler => '找不到可以打开此链接的应用程序';

  @override
  String launchedUrl(Object url) {
    return '您打开的链接是: $url';
  }

  @override
  String get menuItemGeneratePassword => '生成安全密码';

  @override
  String get menuItemPreferences => '偏好设置';

  @override
  String get menuItemOpenAnotherFile => '打开另一个数据库';

  @override
  String get menuItemCheckForUpdates => '检查更新';

  @override
  String get menuItemSupport => '发送日志';

  @override
  String get menuItemSupportSubtitle => '通过电子邮件发送日志';

  @override
  String get menuItemForum => '帮助论坛';

  @override
  String get menuItemForumSubtitle => '报告问题并获得帮助';

  @override
  String get menuItemHelp => '寻求帮助';

  @override
  String get menuItemHelpSubtitle => '在浏览器查阅用户文档';

  @override
  String get menuItemAbout => '关于本应用';

  @override
  String get actionOpenUrl => '打开链接';

  @override
  String get passwordPlainText => '显示密码';

  @override
  String get generatorPassword => '生成的密码';

  @override
  String get generatePassword => '生成随机密码';

  @override
  String get doneButtonLabel => '完成';

  @override
  String get characterSetLowerCase => '小写字母 (a-z)';

  @override
  String get characterSetUpperCase => '大写字母 (A-Z)';

  @override
  String get characterSetNumeric => '数字 (0-9)';

  @override
  String get characterSetUmlauts => 'ASCII扩展字符 (ä)';

  @override
  String get characterSetSpecial => '特殊字符 (@%+)';

  @override
  String get length => '长度';

  @override
  String get customLength => '自定义密码长度';

  @override
  String savedFiles(int numFiles, Object files) {
    final intl.NumberFormat numFilesNumberFormat =
        intl.NumberFormat.compactLong(
          locale: localeName,
        );
    final String numFilesString = numFilesNumberFormat.format(numFiles);

    String _temp0 = intl.Intl.pluralLogic(
      numFiles,
      locale: localeName,
      other: '$numFilesString 个已保存的文件: $files',
      one: '一个文件已保存: $files',
    );
    return '$_temp0';
  }

  @override
  String get lockFiles => '锁定文件';

  @override
  String get searchHint => '吾将上下而求索…';

  @override
  String get searchButtonLabel => '吾将上下而求索…';

  @override
  String get clear => '清空';

  @override
  String get autofillFilterPrefix => '筛选：';

  @override
  String get autofillMatchPrefix => 'Matching entries for:';

  @override
  String get autofillPrompt => '选择用于自动填充的密码条目。';

  @override
  String get autofillUnlock => 'Unlock AuthPass';

  @override
  String get autofillSearch => 'Search AuthPass';

  @override
  String get autofillSearchHint => 'Title, username or website';

  @override
  String get autofillSearchEmpty => 'No matching logins';

  @override
  String get autofillSearchRefine =>
      'Refine your search to narrow the results.';

  @override
  String get autofillContinueLogin => 'Continue with the same login';

  @override
  String get autofillConfirmTitle => 'Share this login?';

  @override
  String get autofillWarning =>
      'AuthPass can’t verify this match. Only share your username and password if you trust this app.';

  @override
  String get autofillPasswordOnlyWarning =>
      'AuthPass can’t verify this match. Only share your password if you trust this app.';

  @override
  String get autofillConfirmCodeTitle => 'Share this one-time code (TOTP)?';

  @override
  String get autofillCodeWarning =>
      'AuthPass can’t verify this match. Only share your one-time code (TOTP) if you trust this app.';

  @override
  String get autofillOldWarning =>
      'This suggestion isn’t new. Only share this login if you still want to sign in here.';

  @override
  String get autofillRequester => 'Requesting app';

  @override
  String get autofillClaim => 'Website reported by the app';

  @override
  String autofillEmbedded(String page) {
    return 'Embedded in $page';
  }

  @override
  String get autofillEmbeddedRefused =>
      'This form is embedded in a page of another website. AuthPass doesn’t fill it.';

  @override
  String get autofillDestination => 'Saved for';

  @override
  String get autofillUnknown => 'Unknown or unavailable';

  @override
  String get autofillConfirmOnce => 'Share once';

  @override
  String get autofillChangedWarning =>
      'This app is signed differently than when you always allowed it. It may be a fake. Only share this login if you trust it.';

  @override
  String autofillAlwaysApp(String app) {
    return 'Always allow in $app';
  }

  @override
  String get autofillAlwaysAppHint =>
      'AuthPass then fills this login there without asking, on this device only. You can undo it in Settings, AutoFill. The app may also be added to the login in your vault.';

  @override
  String autofillAlwaysWebsite(String website) {
    return 'Always allow on $website';
  }

  @override
  String get autofillAlwaysWebsiteHint =>
      'This adds the website to the login. AuthPass then fills it there without asking, on all your devices.';

  @override
  String get autofillShareAlways => 'Share and always allow';

  @override
  String get autofillLinkFailed =>
      'AuthPass couldn’t confirm that the app or website was added to the login. Check your vault.';

  @override
  String get saveLoginTitle => 'Save login';

  @override
  String get saveLoginSaving => 'Saving…';

  @override
  String saveLoginSaved(String vault) {
    return 'Saved to $vault';
  }

  @override
  String get saveLoginSame => 'This login is already saved.';

  @override
  String get saveLoginKnown =>
      'This account is already saved with another password.';

  @override
  String get saveLoginKnownSeveral =>
      'This account is saved more than once, with other passwords. Which one do you want to update?';

  @override
  String get saveLoginChanged =>
      'AuthPass hasn’t replaced the password yet, because something has changed in the meantime, for example on another device.';

  @override
  String get saveLoginUpdate => 'Update password';

  @override
  String get saveLoginUndone => 'Undone';

  @override
  String get saveLoginUndoFailed =>
      'AuthPass couldn’t undo this. Check this login in your vault.';

  @override
  String get saveLoginUndoChanged =>
      'This login was changed meanwhile, so AuthPass left it as it is.';

  @override
  String get saveLoginNoUsername =>
      'AuthPass found no username. Without one, it can’t suggest this login in forms that ask for one.';

  @override
  String get saveLoginUsername => 'Username';

  @override
  String get saveLoginStore => 'Save';

  @override
  String get saveLoginWithout => 'Save without username';

  @override
  String get saveLoginVault => 'Save to';

  @override
  String get saveLoginFailed => 'Login not saved';

  @override
  String get saveLoginRetry => 'Try again';

  @override
  String get saveLoginOtherVault => 'Another vault';

  @override
  String get saveLoginCopy => 'Copy password';

  @override
  String get saveLoginCopyUnavailable =>
      'Keep this window open. Unlock your vault in AuthPass or set up a screen lock, then try again.';

  @override
  String get saveLoginConfirmDiscard =>
      'Discard this login? You may lose the only copy of the password.';

  @override
  String get saveLoginDiscard => 'Discard';

  @override
  String get saveLoginUnreadable =>
      'AuthPass couldn’t read the password in this form.';

  @override
  String get saveLoginDifferent =>
      'The two passwords in this form aren’t the same.';

  @override
  String get saveLoginRefused =>
      'AuthPass can’t tell which app or website this login is for.';

  @override
  String get saveLoginClosed =>
      'Open AuthPass and unlock your vault. This window then comes back.';

  @override
  String get saveLoginLocked => 'Unlock your vault to save this login.';

  @override
  String get saveLoginUnlock => 'Unlock';

  @override
  String get saveLoginNoVault =>
      'Open the vault in which you want to save this login.';

  @override
  String get saveLoginExcluded => 'This vault is excluded from AutoFill.';

  @override
  String get saveLoginReadOnly => 'This vault can’t be changed.';

  @override
  String get saveLoginUnsavedEdits =>
      'The vault has changes that aren’t saved yet. Save them in AuthPass, then try again.';

  @override
  String get saveLoginUnreachable =>
      'AuthPass couldn’t load the current version of this vault. Check your connection, then try again.';

  @override
  String get saveLoginBusy =>
      'AuthPass is still saving something else. Try again in a moment.';

  @override
  String get saveLoginError =>
      'Something went wrong while saving. Trying again is safe, AuthPass looks for the login first.';

  @override
  String saveLoginLost(String time) {
    return 'An earlier login from $time wasn’t saved.';
  }

  @override
  String saveLoginLate(String time) {
    return 'An earlier login from $time was saved.';
  }

  @override
  String get autofillAllowedApps => 'Always allowed apps';

  @override
  String get autofillAllowedAppsHelp =>
      'AuthPass fills the logins you chose for these apps without asking.';

  @override
  String autofillAllowedAppRemove(String app) {
    return 'Ask again in $app';
  }

  @override
  String get autofillAllowedAppFailed => 'Couldn’t remove the app.';

  @override
  String get passkeys => 'Passkeys';

  @override
  String passkeyNotFound(String site) {
    return 'No passkey for $site in the open vaults.';
  }

  @override
  String get passkeyRefused =>
      'AuthPass couldn’t verify that this app may use passkeys for this site.';

  @override
  String get passkeyFailed =>
      'AuthPass couldn’t sign in with this passkey. Try again.';

  @override
  String get passkeyScreenLock =>
      'Set a screen lock on this device to use passkeys.';

  @override
  String get passkeyNewFor => 'New passkey for';

  @override
  String get passkeyAccount => 'Account';

  @override
  String get passkeyChooseDatabase => 'Which vault should it go into?';

  @override
  String get passkeyNoDatabase =>
      'None of the open vaults can store a new passkey. A vault can’t if it is read-only, is excluded from autofill or has unsaved changes.';

  @override
  String get passkeyExists =>
      'Your vault already has a passkey for this account.';

  @override
  String get passkeyNotSaved =>
      'AuthPass couldn’t save the passkey. Try again.';

  @override
  String get passkeySlow => 'AuthPass is still saving a passkey. Please wait.';

  @override
  String get passkeyBusy =>
      'Open AuthPass and unlock your vault there, then try again.';

  @override
  String get androidPasskeysOn =>
      'Android can sign in with passkeys from your vaults and save new ones.';

  @override
  String get androidPasskeysOff =>
      'Turn this on to sign in with passkeys from your vaults.';

  @override
  String get androidPasskeysChooseTitle => 'Choose AuthPass once more';

  @override
  String get androidPasskeysChooseBody =>
      'Android uses AuthPass for passwords, but not for passkeys yet. Choose AuthPass again in the list that opens now, and it is on for both. If you go back without choosing it, AutoFill stays off.';

  @override
  String get androidPasskeysChooseContinue => 'Continue';

  @override
  String get androidPasskeysNotChosen =>
      'AuthPass wasn’t chosen, so Android doesn’t use it for AutoFill now. You can turn it on again in the AutoFill settings.';

  @override
  String get androidPasskeysStillOff =>
      'Android uses AuthPass for passwords, but still not for passkeys. Look for AuthPass in Android’s settings for passwords and passkeys.';

  @override
  String get passkeySuggestion =>
      'Your vault has passkeys, but Android doesn’t ask AuthPass for them yet.';

  @override
  String get passkeySuggestionAction => 'Turn on passkeys';

  @override
  String get passkeySuggestionDismiss => 'Don’t show this again';

  @override
  String get copiedToClipboard => '成功复制到剪贴板';

  @override
  String get noTitle => '(无标题)';

  @override
  String get noUsername => '(空空如也)';

  @override
  String get entriesWithoutTitle => 'Without a title';

  @override
  String get swipeCopyPassword => '复制密码';

  @override
  String get swipeCopyUsername => '复制登录帐号';

  @override
  String get copyMenuSwipeLeft => 'Swipe left';

  @override
  String get copyMenuSwipeRight => 'Swipe right';

  @override
  String get copyUsernameNotExists => '此条目缺少用户名';

  @override
  String get copyPasswordNotExists => '此条目缺少密码';

  @override
  String get doneCopiedPassword => '密码已复制到剪贴板。';

  @override
  String get doneCopiedUsername => '帐号已复制到剪贴板。';

  @override
  String get doneCopiedCode => 'Copied code to clipboard.';

  @override
  String get doneCopiedField => '复制成功！';

  @override
  String copiedFieldToClipboard(Object fieldName) {
    return '$fieldName 已在剪贴板待命。';
  }

  @override
  String copiedFieldEmpty(Object fieldName) {
    return '$fieldName 是空的。';
  }

  @override
  String get emptyPasswordVaultPlaceholder => '这里还没有密码呢';

  @override
  String get emptyPasswordVaultButtonLabel => '创建第一个密码';

  @override
  String get loading => '正在通过网络加载文件';

  @override
  String get loadingFile => '正在解锁文件';

  @override
  String get internalFile => '内部文件';

  @override
  String get internalFileSubtitle => '过去使用本应用创建的密码库';

  @override
  String get filePicker => '文件选择器';

  @override
  String get filePickerSubtitle => '从设备存储打开文件。';

  @override
  String get masterPasswordInputLabel => '用主密码保护您的密码库';

  @override
  String get masterPasswordEmptyValidator => '欢迎回来！请在这里输入主密码';

  @override
  String get masterPasswordIncorrectValidator => '该密码无效';

  @override
  String get useKeyFile => '使用密钥文件';

  @override
  String get close => '关闭';

  @override
  String get addNewPassword => '添加新密码';

  @override
  String get errorOpenFileInvalidFileStructureTitle => '打开失败，检查一下文件？';

  @override
  String errorOpenFileInvalidFileStructureBody(Object fileName) {
    return '无法打开 ($fileName)。请选择一个有效的KDBX文件，或创建一个新的。';
  }

  @override
  String get errorOpenFileAlreadyOpenTitle => '文件已被打开';

  @override
  String errorOpenFileAlreadyOpenBody(
    Object databaseName,
    Object openFileSource,
    Object newFileSource,
  ) {
    return '所选数据库 $databaseName 已经从 $openFileSource 打开(试图从 $newFileSource 打开)';
  }

  @override
  String get loadFromUrl => '从链接下载';

  @override
  String get loadFromUrlEnterUrl => '输入网址';

  @override
  String get loadFromUrlErrorEnterFullUrl => '请输入以 http:// 或 https:// 开头的完整链接';

  @override
  String get loadFromUrlErrorInvalidUrl => '请输入一个有效的链接。';

  @override
  String get linuxAppArmorWarning =>
      'AuthPass 需要访问 Secret Service 的权限才能保存云端验证信息\n请在终端运行以下命令：';

  @override
  String get cancel => '取消';

  @override
  String get errorLoadFileFromSourceTitle => '打开文件时出错。';

  @override
  String errorLoadFileFromSourceBody(Object source, Object error) {
    return '无法打开 $source \n$error';
  }

  @override
  String get errorUnlockFileTitle => '无法打开文件';

  @override
  String errorUnlockFileMemory(String protection) {
    return 'This device does not have enough free memory to open this vault. Close other apps and try again.\n\nIf that does not help, open the vault on a device with more memory. There, the page about the vault has \"$protection\", with settings which need less.';
  }

  @override
  String errorUnlockFileBody(Object error) {
    return '尝试打开文件时发生未知错误。 $error';
  }

  @override
  String get interruptedSaveTitle => 'Restore the last save?';

  @override
  String interruptedSaveBody(String fileName, String date) {
    return '$fileName is damaged, probably because saving it was interrupted. AuthPass kept the version it was saving on $date, and your password opens it.\n\nRestoring replaces the damaged file.';
  }

  @override
  String get interruptedSaveRestore => 'Restore';

  @override
  String unfinishedSaveBody(String fileName, String date) {
    return 'AuthPass was interrupted while it was saving $fileName on $date. Your last changes are not in the file, but AuthPass kept them.\n\nIf you do not restore them now, they are lost the next time you save.';
  }

  @override
  String interruptedSaveOpenApp(String fileName) {
    return '$fileName is damaged, probably because saving it was interrupted. AuthPass kept a version which can be restored. Open the AuthPass app to do that.';
  }

  @override
  String get unfinishedSaveDiscard => 'Don\'t restore';

  @override
  String unfinishedSaveChangesBody(String fileName, String date, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'your last $count changes are',
      one: 'your last change is',
    );
    return 'AuthPass was interrupted while it was saving $fileName on $date. The file is fine, but $_temp0 not in it:';
  }

  @override
  String unfinishedSaveMore(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'and $count more',
    );
    return '$_temp0';
  }

  @override
  String unfinishedSaveWarning(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'If you do not restore them now, they are lost the next time you save.',
      one: 'If you do not restore it now, it is lost the next time you save.',
    );
    return '$_temp0';
  }

  @override
  String get unfinishedSaveMoreInfo => 'More info';

  @override
  String unfinishedSaveSummary(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'The file is fine. Only your last $count changes are not in it.',
      one: 'The file is fine. Only your last change is not in it.',
      zero: 'The file is fine. Only your last changes are not in it.',
    );
    return '$_temp0';
  }

  @override
  String get unfinishedSaveFileDate => 'File saved';

  @override
  String get unfinishedSaveLastChange => 'Last change in the file';

  @override
  String get unfinishedSaveKeptDate => 'Kept by AuthPass';

  @override
  String get unfinishedSavePasswordHint =>
      'If you already changed a password on the website, you need the new one.';

  @override
  String get unfinishedSaveRest => 'Everything else in the file stays.';

  @override
  String get unfinishedSaveHistory =>
      'The old values stay in the history of the entries.';

  @override
  String get compareDatabasesAction => 'Compare with another vault';

  @override
  String get compareDatabasesActionSubtitle =>
      'See what is different. Neither vault is changed.';

  @override
  String compareDatabasesChoose(String name) {
    return 'Compare “$name” with';
  }

  @override
  String get compareDatabasesOpenFiles => 'Open in AuthPass';

  @override
  String get compareDatabasesChooseFile => 'Choose a file…';

  @override
  String get compareDatabasesChooseFileSubtitle =>
      'Opened only for this comparison';

  @override
  String get compareDatabasesOpening => 'Opening the vault…';

  @override
  String compareDatabasesPasswordTitle(String name) {
    return 'Password for $name';
  }

  @override
  String compareDatabasesPasswordBody(String name) {
    return 'The master password of “$name” does not open this file. AuthPass uses what you enter only for this comparison and does not save it.';
  }

  @override
  String get compareDatabasesCompare => 'Compare';

  @override
  String get compareDatabasesTitle => 'Compare vaults';

  @override
  String get compareDatabasesOlder => 'Older';

  @override
  String get compareDatabasesNewer => 'Newer';

  @override
  String get compareDatabasesSwap => 'Swap older and newer';

  @override
  String compareDatabasesLastChange(String date) {
    return 'Last change $date';
  }

  @override
  String compareDatabasesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count differences',
      one: '1 difference',
    );
    return '$_temp0';
  }

  @override
  String get compareDatabasesNothingInCommonTitle =>
      'These vaults have nothing in common';

  @override
  String get compareDatabasesNothingInCommonBody =>
      'They were probably created separately. AuthPass recognizes an entry by its internal ID, so it does not match entries which were typed in or imported twice.';

  @override
  String compareDatabasesEntries(String name) {
    return 'Entries in $name';
  }

  @override
  String get compareDatabasesNoDifferencesTitle => 'No differences';

  @override
  String get compareDatabasesNoDifferencesBody =>
      'Both vaults have the same content.';

  @override
  String get compareDatabasesErrorTitle => 'Unable to compare the vaults';

  @override
  String get compareDatabasesErrorBody =>
      'The chosen file may be damaged, or it may not be a KDBX file. No vault was changed.';

  @override
  String get compareDatabasesNotCompared =>
      'The recycle bin and a few rarely used settings are not compared.';

  @override
  String compareDatabasesDuplicates(String name) {
    return 'Some entries in $name have the same internal ID. Only the first of them is compared.';
  }

  @override
  String comparisonAddedEntries(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count new entries',
      one: '1 new entry',
    );
    return '$_temp0';
  }

  @override
  String comparisonChangedEntries(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count changed entries',
      one: '1 changed entry',
    );
    return '$_temp0';
  }

  @override
  String comparisonDeletedEntries(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count deleted entries',
      one: '1 deleted entry',
    );
    return '$_temp0';
  }

  @override
  String comparisonMovedEntries(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count moved entries',
      one: '1 moved entry',
    );
    return '$_temp0';
  }

  @override
  String comparisonOtherChanges(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count other changes',
      one: '1 other change',
    );
    return '$_temp0';
  }

  @override
  String get comparisonAddedEntry => 'New entry';

  @override
  String get comparisonDeletedEntry => 'Deleted entry';

  @override
  String get comparisonAddedGroup => 'New group';

  @override
  String get comparisonDeletedGroup => 'Deleted group';

  @override
  String comparisonChanged(String fields) {
    return 'Changed: $fields';
  }

  @override
  String comparisonMovedTo(String group) {
    return 'Moved to $group';
  }

  @override
  String get comparisonDatabase => 'Vault settings';

  @override
  String get comparisonNew => 'New';

  @override
  String get comparisonOld => 'Old';

  @override
  String get comparisonAttachment => 'Attachment';

  @override
  String get comparisonName => 'Name';

  @override
  String get comparisonNotes => 'Notes';

  @override
  String get comparisonTags => 'Tags';

  @override
  String get comparisonIcon => 'Icon';

  @override
  String get comparisonExpiry => 'Expiry date';

  @override
  String get comparisonDefaultUserName => 'Default user name';

  @override
  String get comparisonHistory => 'Older versions';

  @override
  String get comparisonOther => 'Other details';

  @override
  String get comparisonHideValue => 'Hide protected field';

  @override
  String get dialogContinue => '下一步';

  @override
  String get dialogSendErrorReport => '发送错误报告';

  @override
  String get dialogReportErrorForum => '在论坛中报告错误';

  @override
  String get forumReportQuestion => 'What were you doing when this happened?';

  @override
  String get editAction => '编辑';

  @override
  String get masterPasswordDescription => '主密码用于加密您的密码数据库。请务必记住它，因为此密码无法恢复。';

  @override
  String get unsavedChangesWarningTitle => '稍等！';

  @override
  String get unsavedChangesWarningBody => '存在未保存的修改，要取消修改吗？';

  @override
  String get unsavedChangesDiscardActionLabel => '放弃修改';

  @override
  String get entryFieldConflict =>
      'A field you edited changed elsewhere. Nothing was saved. Copy any edits you want to keep, then discard your changes and reopen the entry.';

  @override
  String get entryDeletedElsewhere =>
      'This entry was deleted elsewhere. Your edits can’t be saved here. Copy anything you want to keep before closing.';

  @override
  String get restoreFromRecycleBinAction => '恢复';

  @override
  String get deleteAction => '删除';

  @override
  String get undoButtonLabel => '撤消';

  @override
  String get saveButtonLabel => '保存';

  @override
  String get webDavSettings => '配置WebDAV';

  @override
  String get webDavUrlLabel => '链接地址';

  @override
  String get webDavUrlHelperText => 'WebDAV服务的Url';

  @override
  String get webDavUrlValidatorError => '请输入网址';

  @override
  String get webDavUrlValidatorInvalidUrlError =>
      '请输入以 http:// 或 https:// 开头的完整链接';

  @override
  String get webDavAuthUser => '用户名';

  @override
  String get webDavAuthPassword => '密码';

  @override
  String get storageAddWebDav => 'Add WebDAV or Nextcloud';

  @override
  String storageAddAnother(String storage) {
    return 'Add another $storage account';
  }

  @override
  String get storageOtherAccountTitle => 'This is another account';

  @override
  String storageOtherAccount(String account, String expected) {
    return 'You signed in as $account, but AuthPass asked for $expected. Nothing changed for the vaults there.';
  }

  @override
  String storageOtherAccountVaults(String account, String vaults) {
    return 'You signed in as $account. AuthPass didn’t find $vaults there, so nothing changed.';
  }

  @override
  String storageOtherAccountAdd(String account) {
    return 'You can also add $account, and use both.';
  }

  @override
  String storageOtherAccountThere(String account) {
    return 'You have already added $account. Open its vaults from there.';
  }

  @override
  String get storageOtherAccountAddButton => 'Add account';

  @override
  String get storageUnsureAccountTitle => 'Is this the right account?';

  @override
  String storageUnsureAccount(String account, String vaults, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'them',
      one: 'it',
    );
    return 'You signed in as $account. AuthPass didn’t find $vaults there. It may only need your permission again, or you used another account for $_temp0.';
  }

  @override
  String get storageUnsureAccountUse => 'It’s the right one';

  @override
  String storageOtherAccountAdded(String account) {
    return '$account is added. You find it wherever you choose a storage.';
  }

  @override
  String get storageNotAddedTitle => 'Not added';

  @override
  String get storageNotAddedText =>
      'AuthPass couldn’t save the new account on this device. Your other accounts are unchanged.';

  @override
  String get storageTooManyAccounts =>
      'AuthPass can’t keep any more accounts on this device. Sign out of one which you no longer need, and remove its vaults from the list.';

  @override
  String get storageChangeAddress => 'Change address';

  @override
  String get storageChangeAddressText =>
      'For a server which has moved. Your vaults stay in the list, and AuthPass looks for each of them in the same folder at the new address.';

  @override
  String storageAddressTaken(String server) {
    return 'You have already added $server. Open your vaults from there.';
  }

  @override
  String storageMovedNoCopy(String server, String name) {
    return 'AuthPass only knows where “$name” was at an earlier address of $server. To keep using it, open it from the list of files there.';
  }

  @override
  String storageMovedNotSaved(String server, String saveAs) {
    return 'AuthPass didn’t find this vault at the current address of $server. Nothing was overwritten. To keep your changes, save them to another file with “$saveAs”.';
  }

  @override
  String get storageAccountsTitle => 'Storage accounts';

  @override
  String storageAccountsNeedSignIn(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count need a sign-in',
      one: '1 needs a sign-in',
    );
    return '$_temp0';
  }

  @override
  String storageAccountsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count accounts',
      one: '1 account',
      zero: 'No accounts yet',
    );
    return '$_temp0';
  }

  @override
  String get storageAccountsToSignIn => 'Sign in to save changes';

  @override
  String get storageAccountsSignedIn => 'Signed in';

  @override
  String storageAccountFor(String vaults) {
    return 'For $vaults';
  }

  @override
  String storageAccountOfFor(String account, String vaults) {
    return '$account, for $vaults';
  }

  @override
  String get storageAccountNoVaults => 'No vaults from here';

  @override
  String storageVaultsTwo(String first, String second) {
    return '$first and $second';
  }

  @override
  String storageVaultsMore(String first, String second, int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$first, $second and $count more',
      one: '$first, $second and 1 more',
    );
    return '$_temp0';
  }

  @override
  String get storageSignInRefused => 'Sign-in was refused';

  @override
  String get storageSignedOut => 'Signed out';

  @override
  String get storageSignInUnreadable => 'Sign-in can’t be read on this device';

  @override
  String get storageAddAccount => 'Add an account';

  @override
  String get storageAddAccountHint => 'Your own server, Google Drive and more';

  @override
  String get storageAccountsNone =>
      'You can keep a vault on your own server, or in a storage such as Google Drive, OneDrive or Dropbox. Then you can open it on your other devices, too.';

  @override
  String get storageAccountsNoneServer =>
      'You can keep a vault on your own server, with WebDAV or Nextcloud. Then you can open it on your other devices, too.';

  @override
  String get storageAccountsCloud =>
      'Your AuthPass Cloud account has its own page';

  @override
  String get storageVaultsHere => 'Vaults from here';

  @override
  String get storageVaultOpen => 'Open now';

  @override
  String storageVaultLastOpened(String time) {
    return 'Last opened $time';
  }

  @override
  String storageVaultCopy(String time) {
    return 'Saved on this device, $time';
  }

  @override
  String get storageAccountHeading => 'Account';

  @override
  String get storageAddress => 'Address';

  @override
  String get storageAddressChange => 'Change';

  @override
  String storageRefusedTitle(String storage) {
    return '$storage refused the sign-in';
  }

  @override
  String storageSignedOutTitle(String storage) {
    return 'You are signed out of $storage';
  }

  @override
  String get storageUnreadableTitle =>
      'AuthPass can’t read your sign-in on this device';

  @override
  String storageSignInToSave(int count, String vaults) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$vaults still open with the copies saved on this device. To save changes, sign in again.',
      one:
          '$vaults still opens with the copy saved on this device. To save changes, sign in again.',
    );
    return '$_temp0';
  }

  @override
  String get storageSignInToOpen =>
      'To open your vaults from here and to save changes, sign in again.';

  @override
  String get storageSignInToUse => 'To open a vault from here, sign in again.';

  @override
  String get storageSignInAgain => 'Sign in again';

  @override
  String storageSignOutKeeps(int count, String vault) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Your vaults can stay in your list',
      one: '$vault can stay in your list',
    );
    return '$_temp0';
  }

  @override
  String storageSignOutTitle(String storage) {
    return 'Sign out of $storage?';
  }

  @override
  String get storageSignOutNoVaults =>
      'None of the vaults on this device are stored there.';

  @override
  String storageSignOutVaults(String vaults) {
    return 'What should happen to $vaults?';
  }

  @override
  String storageSignOutKeep(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Keep them in the list',
      one: 'Keep it in the list',
    );
    return '$_temp0';
  }

  @override
  String storageSignOutKeepText(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'They open with the copies saved on this device. To save changes, sign in again.',
      one:
          'It opens with the copy saved on this device. To save changes, sign in again.',
    );
    return '$_temp0';
  }

  @override
  String storageSignOutKeepNoCopy(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'To open all of them later, sign in again.',
      one: 'To open it later, sign in again.',
    );
    return '$_temp0';
  }

  @override
  String storageOnlyHereTitle(int count, String vaults) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$vaults may only be up to date here',
      one: '$vaults may only be up to date here',
    );
    return '$_temp0';
  }

  @override
  String storageOnlyHereText(int count, String vaults, String storage) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'AuthPass doesn’t know whether $storage has the current versions of $vaults. If you remove them, the copies on this device are deleted.',
      one:
          'AuthPass doesn’t know whether $storage has the current version of $vaults. If you remove it, the copy on this device is deleted.',
    );
    return '$_temp0';
  }

  @override
  String storageOnlyHereKeep(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Keep them and sign out',
      one: 'Keep it and sign out',
    );
    return '$_temp0';
  }

  @override
  String get storageOnlyHereRemove => 'Remove anyway';

  @override
  String get storageNotRemovedTitle => 'Not everything was removed';

  @override
  String storageNotRemovedText(int count, String vaults) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'You are signed out, but AuthPass couldn’t remove $vaults from this device.',
      one:
          'You are signed out, but AuthPass couldn’t remove $vaults from this device.',
    );
    return '$_temp0';
  }

  @override
  String storageSignOutRemove(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Remove them from the list',
      one: 'Remove it from the list',
    );
    return '$_temp0';
  }

  @override
  String storageSignOutCloses(int count, String vaults) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$vaults are closed.',
      one: '$vaults is closed.',
    );
    return '$_temp0';
  }

  @override
  String storageSignOutRemoveText(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'The copies on this device are deleted. Nothing is deleted where the vaults are stored.',
      one:
          'The copy on this device is deleted. Nothing is deleted where the vault is stored.',
    );
    return '$_temp0';
  }

  @override
  String storageSignOutRemoveButton(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Sign out and remove vaults',
      one: 'Sign out and remove vault',
    );
    return '$_temp0';
  }

  @override
  String storageSaveFirstTitle(String vaults) {
    return 'Save $vaults first?';
  }

  @override
  String storageSaveFirstText(int count, String vaults, String storage) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$vaults have changes that aren’t saved yet. After signing out, they can’t be saved to $storage.',
      one:
          '$vaults has changes that aren’t saved yet. After signing out, they can’t be saved to $storage.',
    );
    return '$_temp0';
  }

  @override
  String get storageSaveAndSignOut => 'Save and sign out';

  @override
  String storageNotSavedTitle(int count, String vaults) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$vaults weren’t saved',
      one: '$vaults wasn’t saved',
    );
    return '$_temp0';
  }

  @override
  String storageNotSavedOffline(String storage) {
    return 'AuthPass can’t reach $storage right now. You are still signed in.';
  }

  @override
  String storageNotSavedSignIn(String storage) {
    return '$storage needs you to sign in again before something can be saved.';
  }

  @override
  String storageNotSavedOther(String storage) {
    return 'Saving to $storage didn’t work. You are still signed in.';
  }

  @override
  String storageChangesLostClosed(String vaults) {
    return 'If you sign out without saving, your last changes in $vaults are lost.';
  }

  @override
  String storageChangesLostLater(int count, String vaults) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'If you sign out without saving, your last changes in $vaults are lost once they are closed, unless you sign in again and save before.',
      one:
          'If you sign out without saving, your last changes in $vaults are lost once it is closed, unless you sign in again and save before.',
    );
    return '$_temp0';
  }

  @override
  String get storageSignOutWithoutSaving => 'Sign out without saving';

  @override
  String get storageAddressNow => 'Current address';

  @override
  String get storageAddressNew => 'New address';

  @override
  String get storageAddressCheckedNow => 'Checked now, as it is open';

  @override
  String get storageAddressCheckedLater => 'Checked the next time you open it';

  @override
  String get storageAddressSafe =>
      'AuthPass only uses the new address for a vault after finding the same vault there.';

  @override
  String get storageAddressCheck => 'Check and change';

  @override
  String get mergeSuccessDialogTitle => '合并密码数据库成功';

  @override
  String mergeSuccessDialogMessage(Object fileName, Object mergeSummary) {
    return '保存 $fileName 时检测到冲突, 它已成功与远程文件合并: \n\n$mergeSummary';
  }

  @override
  String get authPassCloudAuthEmailInvalid => '请输入有效的电子邮件地址。';

  @override
  String get groupListAppBarTitle => '分组';

  @override
  String get clearQuickUnlock => '清除生物识别记录（如指纹）';

  @override
  String get clearQuickUnlockSubtitle => '删除已保存的主密码';

  @override
  String get unlock => '解锁';

  @override
  String get closePasswordFiles => '关闭密码文件';

  @override
  String get clearQuickUnlockConfirm =>
      'All vaults close. After that, you need the master password to open them again.';

  @override
  String get clearQuickUnlockAction => 'Remove';

  @override
  String get clearQuickUnlockSuccess => '已取消生物识别解锁';

  @override
  String get diacOptIn => '应用内消息';

  @override
  String get diacOptInSubtitle => '会偶尔连接网络获取新闻和问卷并在应用内显示';

  @override
  String browserAutofillThirdPartyModeTitle(String browserName) {
    return 'Enable AutoFill in $browserName';
  }

  @override
  String browserAutofillThirdPartyModeSubtitle(String browserName) {
    return '$browserName currently uses its own password manager. Tap to open its settings and select “Autofill using another service”, then restart $browserName.';
  }

  @override
  String get nameNewPasswordDatabase => '为您的新密码库命名';

  @override
  String get validatorNameMissing => '请为您的新密码库起一个名字！';

  @override
  String get masterPasswordHelpText => '设置一个安全的主密码，请务必牢记！';

  @override
  String get inputMasterPasswordText => '主密码';

  @override
  String get masterPasswordMissingCreate => '请输入一个您能记住的足够安全的密码';

  @override
  String get databaseExistsError => '已有同名文件存在';

  @override
  String databaseExistsErrorDescription(Object filePath) {
    return '创建数据库失败，已有同名文件，请尝试换一个名字。\n出错位置: $filePath';
  }

  @override
  String get databaseCreateDefaultName => '我的密码';

  @override
  String get preferenceDynamicLoadIcons => '联网加载图标';

  @override
  String preferenceDynamicLoadIconsSubtitle(Object urlFieldName) {
    return '将会向$urlFieldName发送未加密的http请求来获取网页图标';
  }

  @override
  String get entryEditTitle => 'Edit entry';

  @override
  String get entryNewTitle => 'New entry';

  @override
  String get entryCopied => 'Copied';

  @override
  String entryCopyValue(String fieldName) {
    return 'Copy $fieldName';
  }

  @override
  String get entryCopyAction => 'Copy';

  @override
  String entryShowValue(String fieldName) {
    return 'Show $fieldName';
  }

  @override
  String entryHideValue(String fieldName) {
    return 'Hide $fieldName';
  }

  @override
  String get entryValueHidden => 'hidden';

  @override
  String get entryValueNone => 'None';

  @override
  String get entryValueUnreadable =>
      'This value is damaged and can’t be shown.';

  @override
  String get entryCode => 'Code';

  @override
  String entryCodeSeconds(int seconds) {
    return 'Code, $seconds s';
  }

  @override
  String get entryOpenWebsite => 'Open website';

  @override
  String get entryAddWebsite => 'Add';

  @override
  String get entryAttachments => 'Attachments';

  @override
  String get entryVault => 'Vault';

  @override
  String earlierPassword(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count earlier passwords',
      one: 'Earlier password',
    );
    return '$_temp0';
  }

  @override
  String earlierUserName(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count earlier user names',
      one: 'Earlier user name',
    );
    return '$_temp0';
  }

  @override
  String earlierCode(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count earlier one-time codes (TOTP)',
      one: 'Earlier one-time code (TOTP)',
    );
    return '$_temp0';
  }

  @override
  String earlierPasskey(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count earlier passkeys',
      one: 'Earlier passkey',
    );
    return '$_temp0';
  }

  @override
  String earlierValue(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count earlier values',
      one: 'Earlier value',
    );
    return '$_temp0';
  }

  @override
  String earlierRemoved(String field) {
    return '$field, removed';
  }

  @override
  String earlierMore(int count) {
    return '$count more';
  }

  @override
  String get earlierLess => 'Show less';

  @override
  String earlierUntil(String time) {
    return 'Until $time';
  }

  @override
  String earlierPasswordUntil(String time) {
    return 'Password until $time';
  }

  @override
  String get entryCodeTotp => 'One-time code (TOTP)';

  @override
  String get entryPartNone => 'None';

  @override
  String entryVersions(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count earlier versions',
      one: '1 earlier version',
    );
    return '$_temp0';
  }

  @override
  String entryChangedAt(String time) {
    return 'Changed $time';
  }

  @override
  String get historyTitle => 'History';

  @override
  String get historyHint => 'See what changed, and use old passwords again';

  @override
  String get historySearch => 'Find in the history';

  @override
  String get historyEmpty => 'What you change from now on shows up here.';

  @override
  String get historyNothingFound => 'Nothing in the history fits your search.';

  @override
  String get historyChoose => 'Choose a change';

  @override
  String historyEndVersions(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count versions',
      one: 'version',
    );
    return 'Each entry keeps its last $_temp0. Older changes and some moves are missing here.';
  }

  @override
  String get historyEnd => 'Some earlier moves are missing here.';

  @override
  String historyPartsChanged(String names) {
    return '$names changed';
  }

  @override
  String historyPartsAdded(String names) {
    return '$names added';
  }

  @override
  String historyPartsRemoved(String names) {
    return '$names removed';
  }

  @override
  String historyPartsMore(String names, int count) {
    return '$names and $count more';
  }

  @override
  String get historyNewEntry => 'New entry';

  @override
  String get historyAdded => 'Added';

  @override
  String get historyTrashed => 'Put in the trash';

  @override
  String get historyRestored => 'Taken out of the trash';

  @override
  String historyMoved(String from, String to) {
    return 'Moved from $from to $to';
  }

  @override
  String historyMovedTo(String to) {
    return 'Moved to $to';
  }

  @override
  String historyDeletedCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count entries or groups',
      one: '1 entry or group',
    );
    return '$_temp0';
  }

  @override
  String get historyDeleted => 'Deleted for good';

  @override
  String get historyDeletedHint =>
      'Nothing is left of them in this vault. It only says when it happened.';

  @override
  String get historyMasterPassword => 'Master password';

  @override
  String get historyMasterPasswordChanged => 'Changed';

  @override
  String get historyMasterPasswordHint =>
      'Older copies of this vault still open only with the master password from before.';

  @override
  String get historyBefore => 'Before';

  @override
  String get historyAfter => 'After';

  @override
  String get historyAfterCurrent => 'After, still in use';

  @override
  String get historyUseOldPassword => 'Use the old password again';

  @override
  String get historyUseOldCode => 'Use the old setup again';

  @override
  String get historyUseOldPasskey => 'Bring the passkey back';

  @override
  String get historyUseOldValue => 'Use the old value again';

  @override
  String get historyOldKeyHint =>
      'Works as long as the website still knows it.';

  @override
  String get rollbackAction => 'Take the whole vault back to before this';

  @override
  String get rollbackActionHint => 'You see first what that changes.';

  @override
  String rollbackTitle(String time) {
    return 'Go back to before $time?';
  }

  @override
  String get rollbackConfirm => 'Go back';

  @override
  String rollbackDone(String time) {
    return 'The vault went back to before $time';
  }

  @override
  String rollbackDonePartly(String time) {
    return 'The vault went back to before $time, but some things stay as they are now';
  }

  @override
  String rollbackUnplaced(String what) {
    return 'The vault doesn’t know in which group this was, so it stays where it is: $what';
  }

  @override
  String rollbackKept(String what) {
    return 'This was added later, but stays because something older is in it: $what';
  }

  @override
  String rollbackOutside(String what) {
    return 'This may have been in the trash then, but stays where it is: $what';
  }

  @override
  String get rollbackChanged =>
      'The vault has changed in the meantime. This is what goes back now.';

  @override
  String rollbackRestored(String what) {
    return 'Out of the trash: $what';
  }

  @override
  String rollbackValues(String what) {
    return 'Older values: $what';
  }

  @override
  String rollbackMoved(String what) {
    return 'Move back: $what';
  }

  @override
  String rollbackTrashed(String what) {
    return 'Into the trash: $what';
  }

  @override
  String rollbackLosesPasskey(String name) {
    return '$name loses its passkey. The history keeps it.';
  }

  @override
  String rollbackOlderPasskey(String name) {
    return '$name gets an older passkey. It may not work any more.';
  }

  @override
  String rollbackLosesCode(String name) {
    return '$name loses its one-time code (TOTP). The history keeps it.';
  }

  @override
  String rollbackOlderCode(String name) {
    return '$name gets an older one-time code (TOTP). It may not work any more.';
  }

  @override
  String rollbackUnknown(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count entries stay as they are, because their versions from then are gone.',
      one: '1 entry stays as it is, because its version from then is gone.',
    );
    return '$_temp0';
  }

  @override
  String rollbackDeletedForGood(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count entries or groups which were deleted for good since then stay deleted.',
      one:
          '1 entry or group which was deleted for good since then stays deleted.',
    );
    return '$_temp0';
  }

  @override
  String get rollbackMasterPassword =>
      'The master password stays the current one.';

  @override
  String rollbackLosesPasskeyForGood(String name) {
    return '$name loses its passkey for good.';
  }

  @override
  String rollbackLosesCodeForGood(String name) {
    return '$name loses its one-time code (TOTP) for good.';
  }

  @override
  String get rollbackNoVersions =>
      'This vault keeps no older versions. You can undo this only until you lock it.';

  @override
  String get rollbackNothingLost =>
      'What you have today stays in the history or in the trash, and you can undo this.';

  @override
  String historyMoveBack(String group) {
    return 'Move back to $group';
  }

  @override
  String timeToday(String time) {
    return 'today, $time';
  }

  @override
  String timeYesterday(String time) {
    return 'yesterday, $time';
  }

  @override
  String earlierCodeSince(String time) {
    return 'Set up $time';
  }

  @override
  String get earlierCodeSetup => 'An earlier setup';

  @override
  String get earlierUseAgain => 'Use again';

  @override
  String get earlierPasswordBack => 'The old password is back';

  @override
  String get earlierCodeBack => 'The old one-time code (TOTP) is back';

  @override
  String get earlierPasskeyBack => 'The passkey is back';

  @override
  String earlierValueBack(String field) {
    return '“$field” has its old value again';
  }

  @override
  String earlierAttachmentBack(String name) {
    return '“$name” is attached again';
  }

  @override
  String get entryChanged => 'Changed';

  @override
  String get entryInfoFile => '文件：';

  @override
  String get entryInfoLastModified => '最后修改时间：';

  @override
  String sizeBytesStoredAuthPassCloud(Object count) {
    return '$count 字节，已保存到AuthPass Cloud';
  }

  @override
  String sizeBytes(Object count) {
    return '$count 字节';
  }

  @override
  String get entryAddAttachment => '添加附件';

  @override
  String get entryAttachmentSizeWarning =>
      '附件可以是任何文件，它将与密码文件结合，这会大大增加打开/保存密码所需的时间。';

  @override
  String get iconPngSizeWarning => '自定义图标将合并入密码数据库。这会增加打开/保存密码所需的时间。';

  @override
  String get notPngError => '只支持PNG格式';

  @override
  String get entryFormGroup => 'Group';

  @override
  String get entryFormMoreFields => 'More fields';

  @override
  String get entryFormGenerate => 'Generate';

  @override
  String get entryFormScanCode => 'Scan a QR code or type a key';

  @override
  String get entryFormTypeCode => 'Paste or type a key';

  @override
  String get entryFormTitleHint => 'For example the website name';

  @override
  String get entryFormHideValue => 'Hide value';

  @override
  String get entryFormRemoveField => 'Remove';

  @override
  String get generatorUse => 'Use password';

  @override
  String get generatorAnother => 'Another';

  @override
  String get generatorCharacters => 'Characters';

  @override
  String get generatorWords => 'Words';

  @override
  String get generatorWordsHint =>
      'Five random words. Easier to type on another device.';

  @override
  String get generatorLetters => 'Letters';

  @override
  String generatorLengthRange(int min, int max) {
    final intl.NumberFormat minNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String minString = minNumberFormat.format(min);
    final intl.NumberFormat maxNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String maxString = maxNumberFormat.format(max);

    return 'From $minString to $maxString';
  }

  @override
  String get entryFormReplaceCode => 'Set up a new code';

  @override
  String get entryFormDelete => 'Delete entry';

  @override
  String get entryAddField => '添加项目';

  @override
  String get entryCustomField => '自定义字段';

  @override
  String get entryCustomFieldTitle => '添加新自定义字段';

  @override
  String get entryCustomFieldInputLabel => '输入字段名称';

  @override
  String get swipeCopyField => '复制项目';

  @override
  String get fieldRename => '重命名';

  @override
  String get fieldMoveUp => 'Move Up';

  @override
  String get fieldMoveDown => 'Move Down';

  @override
  String get fieldGeneratePassword => '生成随机密码…';

  @override
  String get fieldProtect => '锁定';

  @override
  String get fieldUnprotect => '取消锁定';

  @override
  String get fieldPresent => '显示二维码';

  @override
  String get fieldGenerateEmail => '生成电子邮箱地址';

  @override
  String get onboardingBackToOnboarding => '时间回溯';

  @override
  String get onboardingBackToOnboardingSubtitle => '回到初始引导界面';

  @override
  String get backupButton => '保存到云端';

  @override
  String get dismissBackupButton => '不需要';

  @override
  String backupWarningMessage(Object databasename) {
    return '$databasename 密码库中的密码没有上传到云端！';
  }

  @override
  String get saveAs => '保存到…';

  @override
  String get saving => '正在保存…';

  @override
  String cloudStorageAppBarTitle(Object cloudStorageName) {
    return '云存储 - $cloudStorageName';
  }

  @override
  String get cloudStorageLogInCaption => '即将为您打开AuthPass验证界面，验证后即可获取您的数据';

  @override
  String get cloudStorageLogInCode => '输入验证码';

  @override
  String get cloudStorageBrowserLogInMessage =>
      'Sign in with your browser. This window closes when you’re done.';

  @override
  String get cloudStorageBrowserLogInCopyLink => 'Copy link';

  @override
  String get cloudStorageBrowserLogInNoBrowser =>
      'AuthPass can’t open your browser. Copy the link and open it there. This window closes when you’re done.';

  @override
  String cloudStorageLogInAgain(Object cloudStorageName) {
    return 'To open this vault, sign in to $cloudStorageName.';
  }

  @override
  String get cloudStorageChooseVault => 'Choose a vault';

  @override
  String cloudStorageChooseVaultCaption(Object cloudStorageName) {
    return 'The page of $cloudStorageName opens. AuthPass only gets access to the vaults you choose there.';
  }

  @override
  String get cloudStorageLogInWithoutChoosing =>
      'Sign in without choosing a vault';

  @override
  String cloudStorageChosenVaults(Object cloudStorageName) {
    return 'Your vaults in $cloudStorageName';
  }

  @override
  String cloudStorageNoChosenVaults(Object cloudStorageName) {
    return 'AuthPass doesn’t have access to a vault in $cloudStorageName yet. Choose one, or create a new one.';
  }

  @override
  String get cloudStorageChooseAnotherVault => 'Choose another vault';

  @override
  String cloudStorageChooseVaultAgain(
    Object vaultName,
    Object cloudStorageName,
  ) {
    return 'AuthPass needs your permission to open “$vaultName”. Choose it in $cloudStorageName to allow that.';
  }

  @override
  String cloudStorageChooseVaultToSave(
    Object vaultName,
    Object cloudStorageName,
    Object saveAs,
  ) {
    return 'AuthPass needs your permission to save “$vaultName”. Choose it in $cloudStorageName to allow that.\n\nIf it isn’t there anymore, keep your changes with “$saveAs”.';
  }

  @override
  String cloudStorageLogInToSave(Object cloudStorageName) {
    return 'To save this vault, sign in to $cloudStorageName.';
  }

  @override
  String cloudStorageChosenFileNotAVault(Object fileName) {
    return '“$fileName” isn’t a vault. Choose another file. The names of vaults usually end in .kdbx.';
  }

  @override
  String cloudStorageChoseOtherVault(Object vaultName) {
    return 'You chose a different vault. AuthPass still needs your permission for “$vaultName”.';
  }

  @override
  String get cloudStorageBrowserLogInDone =>
      'Done. You can close this page and go back to AuthPass.';

  @override
  String get cloudStorageBrowserLogInFailed =>
      'You’re not signed in. Go back to AuthPass to try again.';

  @override
  String launchUrlError(Object url) {
    return '无法访问链接: $url';
  }

  @override
  String cloudStorageLogInActionLabel(Object cloudStorageName) {
    return '登录 $cloudStorageName 账号';
  }

  @override
  String cloudStorageAuthCodeDialogTitle(Object cloudStorageName) {
    return '$cloudStorageName - 身份验证';
  }

  @override
  String get cloudStorageAuthCodeLabel => '身份验证码';

  @override
  String get cloudStorageSignInNotStoredTitle => 'Sign-in not saved';

  @override
  String cloudStorageSignInNotStoredBody(Object cloudStorageName) {
    return 'You’re signed in to $cloudStorageName, but AuthPass couldn’t save that on this device. After you close AuthPass, you’ll have to sign in again.';
  }

  @override
  String get cloudStorageAuthErrorTitle => '抱歉，验证出错了，再试一次？';

  @override
  String cloudStorageAuthErrorMessage(
    Object cloudStorageName,
    Object errorMessage,
  ) {
    return '尝试认证到 $cloudStorageName 时出错： \n$errorMessage';
  }

  @override
  String get cloudStorageSearchBoxLabel => '路漫漫其修远兮…';

  @override
  String cloudStorageItemsInFolder(Object itemCount) {
    return '共有 $itemCount 个条目。';
  }

  @override
  String get mailInbox => 'Inbox';

  @override
  String get mailShowPlaces => 'Choose which mail to show';

  @override
  String mailNew(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count new',
    );
    return '$_temp0';
  }

  @override
  String get mailUnread => 'New';

  @override
  String get mailAddresses => 'Addresses';

  @override
  String get mailNewAddress => 'New address';

  @override
  String get mailAddressOff => 'Off';

  @override
  String get mailToday => 'Today';

  @override
  String get mailYesterday => 'Yesterday';

  @override
  String get mailJustArrived => 'Just arrived';

  @override
  String get mailCode => 'Code in this mail';

  @override
  String get mailLink => 'Link in this mail';

  @override
  String get mailOpenLink => 'Open';

  @override
  String get mailCopyLink => 'Copy link';

  @override
  String get mailReceives => 'Receives mail';

  @override
  String get mailReceivesOn => 'On';

  @override
  String get mailReceivesOff => 'Off. Whoever writes to it gets an error.';

  @override
  String mailAddressCreated(String date) {
    return 'Created $date';
  }

  @override
  String get mailOpenEntry => 'Open entry';

  @override
  String get mailDeleteAddress => 'Delete address';

  @override
  String mailDeleteAddressTitle(String name) {
    return 'Delete the address of $name?';
  }

  @override
  String mailDeleteAddressMail(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Its $count messages are deleted, too.',
      one: 'Its mail is deleted, too.',
      zero: 'No mail has come to it.',
    );
    return '$_temp0';
  }

  @override
  String get mailDeleteAddressAllMail => 'All mail to it is deleted, too.';

  @override
  String get mailDeleteAddressFinal =>
      'This can’t be undone. If you only want no more mail, turn the address off.';

  @override
  String get mailDeleteAddressFinalOff => 'This can’t be undone.';

  @override
  String get mailTurnOffInstead => 'Turn off instead';

  @override
  String mailAddressTurnedOff(String name) {
    return '$name: address turned off';
  }

  @override
  String mailAddressTurnedOn(String name) {
    return '$name: receives mail again';
  }

  @override
  String get mailAddressDeleted => 'Address deleted';

  @override
  String get mailEmptyTitle => 'No mail yet';

  @override
  String get mailEmptyBody =>
      'Give a website one of your addresses. What it sends arrives here, and your own address stays private.';

  @override
  String get mailAddressEmptyTitle => 'Nothing here yet';

  @override
  String get mailAddressEmptyBody => 'No mail has come to this address.';

  @override
  String get mailOlder => 'Look for older mail';

  @override
  String mailUnreadCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count new messages',
      one: '1 new message',
      zero: 'No new mail',
    );
    return '$_temp0';
  }

  @override
  String get mailChoose => 'Choose a mail from the list to read it.';

  @override
  String get mailForward => 'Forward to me';

  @override
  String get mailForwarded => 'Forwarded to your own address';

  @override
  String get mailMarkUnread => 'Mark as unread';

  @override
  String get mailSwipeHint => 'Or swipe the mail to the side';

  @override
  String get mailMenu => 'Actions for this mail';

  @override
  String get mailAccountMenu => 'Addresses and account';

  @override
  String get mailDeleted => 'Mail deleted';

  @override
  String get mailNoSubject => 'No subject';

  @override
  String get mailNoText => 'This mail has no text.';

  @override
  String get vaultProtectedTitle => 'Your master password protects this vault';

  @override
  String get vaultProtectedBody =>
      'It matters more than anything else here. Type it once to see how good it is.';

  @override
  String get vaultCheckPassword => 'Check your master password';

  @override
  String get vaultPasswordLowTitle => 'Your master password could be stronger';

  @override
  String get vaultPasswordLowBody =>
      'A few more words help more than anything else here.';

  @override
  String get vaultChecking => 'Checking the passwords…';

  @override
  String get vaultCheckedHere =>
      'Checked on this device. Nothing is sent anywhere.';

  @override
  String get vaultFineTitle => 'Your passwords look good';

  @override
  String get vaultFineBody =>
      'None is used more than once or easy to guess. Short PINs don’t count.';

  @override
  String get vaultSectionFile => 'If somebody gets the file';

  @override
  String get vaultMasterPassword => 'Master password';

  @override
  String get vaultMasterPasswordHint =>
      'Rated the next time you type it, or check it now';

  @override
  String get vaultMasterPasswordNone => 'Only a key file opens this vault';

  @override
  String get vaultStatusUnknown => 'Not checked';

  @override
  String get vaultStatusNone => 'None';

  @override
  String get vaultSectionPasswords => 'The passwords inside';

  @override
  String get vaultShared => 'Used more than once';

  @override
  String get vaultSharedNone => 'Every entry has its own password';

  @override
  String get vaultSharedShow => 'See shared passwords';

  @override
  String get vaultSharedWhy =>
      'If one website loses its passwords, somebody can try yours on the others.';

  @override
  String get vaultEasy => 'Easy to guess';

  @override
  String get vaultEasyNone => 'No password is easy to guess';

  @override
  String get vaultEasyShow => 'See weak passwords';

  @override
  String get vaultEasyWhy =>
      'Somebody who guesses tries passwords like these first. The generator makes better ones.';

  @override
  String get vaultSectionLoss => 'If you lose something';

  @override
  String get vaultCopy => 'Save a second copy';

  @override
  String get vaultCopyHint =>
      'For example on a USB stick, if you lose access to this one';

  @override
  String get vaultCopyNote =>
      'Nobody can reset your master password. Write it down and keep it somewhere safe.';

  @override
  String get vaultCopySaved =>
      'Copy saved. It opens the same way as this vault.';

  @override
  String get vaultCopyFailed => 'The copy could not be saved.';

  @override
  String get vaultCopySame =>
      'This is the vault itself. Choose another name or place for the copy.';

  @override
  String get vaultSectionContents => 'In this vault';

  @override
  String get vaultCountCodes => 'with a code';

  @override
  String get vaultCountDeleted => 'in the recycle bin';

  @override
  String get vaultSectionManage => 'Manage';

  @override
  String get vaultLocation => 'Where it is';

  @override
  String get vaultNameAndColor => 'Name and color';

  @override
  String get vaultNameLabel => 'Name';

  @override
  String get vaultUpgradeHint =>
      'The newer format protects better against guessing';

  @override
  String get vaultStatusBetter => 'Can be better';

  @override
  String get vaultStatusGood => 'Good';

  @override
  String get vaultProtection => 'Protection against guessing';

  @override
  String get vaultProtectionGood => 'Every guess takes a lot of work';

  @override
  String get vaultProtectionLow => 'This vault uses an old, light setting';

  @override
  String get vaultProtectionOld => 'This vault uses an older method';

  @override
  String get vaultProtectionAction => 'Make guessing slower';

  @override
  String get vaultProtectionWhy =>
      'Whoever gets the file can only try to guess the master password. One change makes every guess much more work.';

  @override
  String get vaultProtectionIntro =>
      'Whoever gets the file has to guess the master password. AuthPass makes every guess slow. Your devices do the same work each time you unlock or save.';

  @override
  String get vaultProtectionNow => 'Now';

  @override
  String vaultProtectionValues(String memory, int rounds) {
    String _temp0 = intl.Intl.pluralLogic(
      rounds,
      locale: localeName,
      other: '$rounds rounds',
      one: '1 round',
    );
    return '$memory, $_temp0';
  }

  @override
  String get vaultProtectionLight => 'Light';

  @override
  String get vaultProtectionLightHint => 'For very old or slow devices.';

  @override
  String get vaultProtectionStandard => 'Standard';

  @override
  String get vaultProtectionStandardHint => 'Right for almost everybody.';

  @override
  String get vaultProtectionRecommended => 'Recommended';

  @override
  String get vaultProtectionInUse => 'In use';

  @override
  String vaultProtectionWork(String times) {
    return 'Every guess takes about $times times as much work as now.';
  }

  @override
  String get vaultProtectionLess => 'Every guess takes less work than now.';

  @override
  String get vaultProtectionMoreMemory =>
      'Needs more memory than now, which stops graphics cards from guessing quickly.';

  @override
  String vaultProtectionTime(String seconds) {
    return 'About $seconds s for each unlock and save on this device';
  }

  @override
  String vaultProtectionFast(String seconds) {
    return 'Less than $seconds s for each unlock and save on this device';
  }

  @override
  String get vaultProtectionMeasuring =>
      'Measuring how long this device needs …';

  @override
  String get vaultProtectionOwn => 'Own values';

  @override
  String get vaultProtectionMemoryHelp =>
      'More memory makes graphics cards less useful for guessing.';

  @override
  String get vaultProtectionRoundsHelp =>
      'More rounds take longer, but need no more memory.';

  @override
  String get vaultProtectionThreadsHelp =>
      'More threads are faster on most computers, but hardly on phones.';

  @override
  String get vaultProtectionMemoryWarning =>
      'More than 64 MiB can be too much for old phones, and for AutoFill of some other apps on an iPhone. They could not open the vault.';

  @override
  String vaultProtectionUse(String name) {
    return 'Use $name';
  }

  @override
  String get vaultProtectionUseValues => 'Use these values';

  @override
  String get vaultProtectionBack => 'Change back';

  @override
  String get vaultProtectionSaved => 'The new setting is saved';

  @override
  String get vaultProtectionNote =>
      'You do this once for all your devices. Slower ones take longer. Copies of the file from before keep the old setting. A longer master password helps even more.';

  @override
  String get vaultProtectionUpgrade =>
      'This vault uses an older version of its format. Upgrade it first, then you can change the setting.';

  @override
  String get vaultFormat => 'Exact values';

  @override
  String get vaultFormatVersion => 'Format';

  @override
  String get vaultFormatCipher => 'Encryption';

  @override
  String get vaultFormatInner => 'Encryption of single passwords';

  @override
  String get vaultFormatKdf => 'Key derivation';

  @override
  String get vaultFormatMemory => 'Memory';

  @override
  String get vaultFormatRounds => 'Rounds';

  @override
  String get vaultFormatThreads => 'Threads';

  @override
  String get vaultCheckPrivate =>
      'It stays on this device, and nothing about it is saved. The result is shown until you lock the vault.';

  @override
  String get vaultCheckAction => 'Check';

  @override
  String get vaultCheckWrong => 'This isn’t the master password of this vault.';

  @override
  String get vaultCheckWrongOrKeyFile =>
      'This isn’t the master password of this vault. If the vault also needs a key file, lock it and open it with both. That rates the password, too.';

  @override
  String get vaultExport => 'Export as a CSV file';

  @override
  String get vaultExportHint =>
      'Not encrypted. For moving to another password manager.';

  @override
  String get vaultExportIntro =>
      'Other password managers and browsers can import this file, and so can AuthPass.';

  @override
  String get vaultExportUnencrypted =>
      'The file is not encrypted. Anyone who gets it can read every password in this vault.';

  @override
  String get vaultExportNotInFile =>
      'A CSV file can’t hold everything. Attachments, passkeys, icons, dates and earlier versions of your entries are left out, and so is the recycle bin. Keep this vault until you have checked what is missing.';

  @override
  String get vaultExportSpreadsheet =>
      'Don’t open the file in a spreadsheet. That can change passwords which look like a number or a formula.';

  @override
  String get vaultExportConfirm =>
      'Type your master password again to export all entries.';

  @override
  String get vaultExportWrong =>
      'This isn’t the master password of this vault. If the vault also needs a key file, add it, too.';

  @override
  String get vaultExportWrongKeyFile =>
      'This isn’t the key file of this vault.';

  @override
  String get vaultExportAction => 'Export';

  @override
  String get vaultExportEmpty => 'There are no entries to export.';

  @override
  String get vaultExportFailed =>
      'The file could not be saved. If there is an incomplete one, delete it.';

  @override
  String vaultExportLeftOutTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count entries can’t be exported',
      one: '1 entry can’t be exported',
    );
    return '$_temp0';
  }

  @override
  String vaultExportLeftOutBody(String names) {
    return 'They have something which is damaged or which a CSV file can’t hold: $names';
  }

  @override
  String get vaultExportLeftOutAction => 'Export the others';

  @override
  String get vaultExportDoneTitle => 'Don’t forget to delete the CSV file';

  @override
  String vaultExportDoneBody(int count, String file) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count entries',
      one: '1 entry',
    );
    return '“$file” has $_temp0, and anyone can read the passwords there. Delete the file and empty the trash as soon as you don’t need it anymore.';
  }

  @override
  String get vaultPasswordWords => 'common words or names';

  @override
  String get vaultPasswordRepeats => 'repetitions';

  @override
  String get vaultPasswordRows => 'simple rows';

  @override
  String get vaultPasswordDates => 'years or dates';

  @override
  String vaultBetterTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count things can be better',
      one: '1 thing can be better',
    );
    return '$_temp0';
  }

  @override
  String vaultSharedGroup(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'These $count have the same password',
      one: '1 entry has this password',
    );
    return '$_temp0';
  }

  @override
  String vaultCountEntries(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'entries',
      one: 'entry',
    );
    return '$_temp0';
  }

  @override
  String vaultCountGroups(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'groups',
      one: 'group',
    );
    return '$_temp0';
  }

  @override
  String vaultCountPasskeys(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'passkeys',
      one: 'passkey',
    );
    return '$_temp0';
  }

  @override
  String vaultCountAttachments(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'attachments',
      one: 'attachment',
    );
    return '$_temp0';
  }

  @override
  String vaultPasswordLength(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count characters',
      one: '1 character',
    );
    return '$_temp0';
  }

  @override
  String vaultSharedCount(int passwords, int entries) {
    String _temp0 = intl.Intl.pluralLogic(
      passwords,
      locale: localeName,
      other: '$entries entries share $passwords passwords',
      one: '$entries entries share a password',
    );
    return '$_temp0';
  }

  @override
  String vaultEasyExample(int count, String example) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count entries, for example $example',
      one: '$example',
    );
    return '$_temp0';
  }

  @override
  String get mailUnreadable =>
      'This mail can’t be shown. You can forward it, and read it in another app.';

  @override
  String get mailTextCut =>
      'This mail is too long to show all of it. Forward it to read the rest.';

  @override
  String mailWarningTitle(String name) {
    return 'Not from the website of $name';
  }

  @override
  String mailWarningBody(String domain, String name) {
    return '$domain wrote to the address you use for $name. If you don’t know them, the address was probably passed on.';
  }

  @override
  String get mailTurnOff => 'Turn address off';

  @override
  String get mailIsOff => 'This address is turned off.';

  @override
  String get mailPlainText =>
      'The designed version can load pictures from the sender, who then knows that you opened it.';

  @override
  String get mailDesigned => 'Designed version';

  @override
  String get mailShowPlainText => 'Show plain text';

  @override
  String get mailShowDesigned => 'Show designed version';

  @override
  String get mailAttachments => 'Attachments';

  @override
  String get mailSentTo => 'Sent to';

  @override
  String get mailAllToAddress => 'All mail to this address';

  @override
  String get firstAddressTitle => 'A mail address from AuthPass';

  @override
  String get firstAddressLead =>
      'Give each website its own address. Its mail arrives here.';

  @override
  String get firstAddressVaultTitle => 'Your vault is encrypted.';

  @override
  String get firstAddressVault => 'Only you can read it.';

  @override
  String get firstAddressMailTitle => 'Mail is different.';

  @override
  String get firstAddressMail =>
      'It arrives readable, and AuthPass Cloud keeps it for you like any mail service.';

  @override
  String get firstAddressAccountTitle => 'It belongs to your account.';

  @override
  String get firstAddressAccount =>
      'Without the account, websites can’t reach you there.';

  @override
  String get firstAddressCreate => 'Create an address';

  @override
  String get mailNewAddressBody =>
      'You get a random address. Mail to it arrives here.';

  @override
  String get mailNewAddressLabel => 'What is it for?';

  @override
  String get mailNewAddressExample => 'For example: Holiday rental';

  @override
  String get mailNewAddressMissing => 'Give it a name, so you know it later.';

  @override
  String get mailNewAddressTip =>
      'For a login, make the address in the entry instead, in the menu of the username field. Then its mail shows the entry.';

  @override
  String get mailCreateAddress => 'Create address';

  @override
  String mailAddressFor(String name) {
    return 'Address for $name';
  }

  @override
  String get mailSignOut => 'Sign out';

  @override
  String get mailSignOutTitle => 'Sign out of AuthPass Cloud?';

  @override
  String get cloudSignOutVaults =>
      'Vaults you opened on this device still open. Changes can’t be saved until you sign in again.';

  @override
  String cloudSignOutMail(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Mail to your $count AuthPass addresses keeps arriving.',
      one: 'Mail to your AuthPass address keeps arriving.',
    );
    return '$_temp0 You see it when you are signed in.';
  }

  @override
  String get cloudSignOutMailUnknown =>
      'Mail to your AuthPass addresses keeps arriving, if you have any. You see it when you are signed in.';

  @override
  String get errorWhileSavingTitle => '保存时出错！';

  @override
  String get noConnectionTitle => 'No connection';

  @override
  String noConnectionChangesKept(String storage) {
    return 'AuthPass can’t reach $storage, so your changes are not saved yet. Save again when you are online.\n\nUntil then, don’t lock or close AuthPass, or the changes are lost.';
  }

  @override
  String noConnectionNotSaved(String storage) {
    return 'AuthPass can’t reach $storage, so it doesn’t know whether this was saved. Check it when you are online.';
  }

  @override
  String noConnectionPassword(String storage) {
    return 'AuthPass can’t reach $storage. Your vault probably still has the old master password, but keep the new one too until you could change it.';
  }

  @override
  String noConnectionNoCopy(String storage, String name) {
    return 'AuthPass can’t reach $storage, and there is no copy of “$name” on this device. Try again when you are online.';
  }

  @override
  String noConnectionText(String storage) {
    return 'AuthPass can’t reach $storage. Try again when you are online.';
  }

  @override
  String get noConnectionAddress =>
      'AuthPass can’t reach the server. Check its address and your connection.';

  @override
  String get offlineNotLoaded => 'AuthPass couldn’t load the current version.';

  @override
  String offlineCopyToday(String name, String time) {
    return 'This is the copy of “$name” from today, $time.';
  }

  @override
  String offlineCopyYesterday(String name, String time) {
    return 'This is the copy of “$name” from yesterday, $time.';
  }

  @override
  String offlineCopyOn(String name, String date, String time) {
    return 'This is the copy of “$name” from $date, $time.';
  }

  @override
  String offlineCopyUndated(String name) {
    return 'This is the copy of “$name” on this device.';
  }

  @override
  String offlineCopies(String names) {
    return 'These vaults are copies on this device: $names.';
  }

  @override
  String get offlineCopyHint => 'You can use the logins as usual.';

  @override
  String get offlineCopySaving => 'Changes can only be saved online.';

  @override
  String get offlineRetry => 'Try again';

  @override
  String get offlineEditing => 'Save or discard what you are editing first.';

  @override
  String vaultChangedElsewhere(String name) {
    return '“$name” was changed elsewhere and is up to date now.';
  }

  @override
  String vaultChangedElsewhereUnsaved(String name) {
    return '“$name” was changed elsewhere and is up to date now. Your own changes are still there, but not saved yet.';
  }

  @override
  String get offlineStill => 'Still no connection.';

  @override
  String offlineServerTrouble(String storage) {
    return '$storage has a problem right now.';
  }

  @override
  String get offlineTriesAgain => 'AuthPass tries again by itself.';

  @override
  String serverTroubleNoCopy(String name) {
    return 'There is no copy of “$name” on this device. Try again later.';
  }

  @override
  String get unknownStorageTitle => 'This version can’t open the vault';

  @override
  String unknownStorageText(String name) {
    return '“$name” was probably added with a newer version of AuthPass, which supports more storages. Update AuthPass and try again. Nothing happened to the vault itself.';
  }

  @override
  String get offlineServerStill => 'The problem is still there.';

  @override
  String get cloudOtherAccountTitle => 'This vault is in another account';

  @override
  String cloudOtherAccountOwner(String owner) {
    return 'It belongs to the account last known as $owner.';
  }

  @override
  String get cloudOtherAccountUnknownTitle =>
      'This vault is not in your account';

  @override
  String get cloudOtherAccountUnknown =>
      'Another account can have it, or somebody deleted it.';

  @override
  String cloudOtherAccountGoneTitle(String storage) {
    return 'This vault is no longer in $storage';
  }

  @override
  String get cloudOtherAccountGone =>
      'It was in your account, so somebody probably deleted it there.';

  @override
  String cloudOtherAccountSignedInAs(String account) {
    return 'You are signed in as $account.';
  }

  @override
  String get cloudOtherAccountNotSaved => 'Your change was not saved.';

  @override
  String get cloudOtherAccountSignIn => 'Sign in to another account';

  @override
  String cloudOtherAccountSignInAs(String owner) {
    return 'Sign in as $owner';
  }

  @override
  String get cloudOtherAccountOpenCopy => 'Open the copy on this device';

  @override
  String get cloudOtherAccountKeepCopy => 'Keep using the copy';

  @override
  String offlineOtherAccount(String storage) {
    return 'Your account at $storage doesn’t have this vault.';
  }

  @override
  String get offlineOtherAccountSaving => 'Changes can’t be saved there now.';

  @override
  String get offlineOtherAccountButton => 'What to do';

  @override
  String offlineMoved(String storage) {
    return 'AuthPass didn’t find this vault at the current address of $storage, at least not with the same master password.';
  }

  @override
  String get offlineMovedSaving =>
      'To save changes, open the vault from the list of files there.';

  @override
  String offlineSignedOut(String storage) {
    return 'You are not signed in to $storage.';
  }

  @override
  String get offlineSignInToSave => 'To save changes, sign in.';

  @override
  String offlineSignInAs(String account) {
    return 'To save changes, sign in as $account.';
  }

  @override
  String offlineChooseToSave(String storage) {
    return 'To save changes, choose the vault in $storage again.';
  }

  @override
  String errorWhileSavingBody(Object errorMessage) {
    return '无法保存文件: $errorMessage';
  }

  @override
  String get saveSignInTitle => 'Sign in to save';

  @override
  String get saveSignInBody =>
      'Your changes are not saved yet, because you are not signed in to AuthPass Cloud. Keep the vault open until they are saved, or they are lost.';

  @override
  String get saveSignInButton => 'Sign in';

  @override
  String get errorWhileSavingMemory =>
      'This device does not have enough free memory to save the vault. Nothing was saved, and nothing is lost while the vault stays open. Close other apps and try again.';

  @override
  String errorWhileSavingUnreadable(String fileName, String saveAs) {
    return '$fileName was changed elsewhere, and AuthPass could not open the new version. Its master password may have been changed.\n\nNothing was overwritten. To keep your changes, save them to another file with \"$saveAs\".';
  }

  @override
  String get databaseDoesNotSupportSaving =>
      '抱歉，无法保存到此数据库。请打开本地数据库文件，或者选择“另存为”。';

  @override
  String get otpInvalidKeyTitle => '无效密钥！';

  @override
  String get otpInvalidKeyBody => '此代码无效，请检查您的输入';

  @override
  String get otpUnsupportedTokenTitle => 'Token not supported';

  @override
  String get otpUnsupportedTokenBody =>
      'AuthPass can\'t create codes for this token. It supports time-based codes with SHA1, SHA256 or SHA512, but not counter-based (HOTP) or Steam codes.';

  @override
  String get otpUnsupportedMigrationTitle => 'Unsupported OTP Migration';

  @override
  String otpUnsupportedMigrationBody(Object uriCount) {
    return 'We currently only support single item migrations. Got $uriCount';
  }

  @override
  String get otpPromptTitle => '基于时间的身份认证';

  @override
  String get otpPromptHelperText => '请输入TOTP密钥';

  @override
  String otpErrorMessageGeneration(Object errorMessage) {
    return '生成邀请码时出错: $errorMessage';
  }

  @override
  String get otpCopySecretActionLabel => '复制此密钥';

  @override
  String get otpEntryLabel => '一次性口令（TOTP）';

  @override
  String get entryFieldProtected => '受保护区域。点击以显示。';

  @override
  String get entryFieldActionRevealField => '展开受保护区域';

  @override
  String get attachmentSignInTitle => 'Sign in to AuthPass Cloud';

  @override
  String get attachmentSignInBody =>
      'AuthPass Cloud stores this attachment, so you have to sign in.';

  @override
  String get attachmentUnavailableTitle => 'Can’t open the attachment';

  @override
  String get attachmentMissing =>
      'This attachment is no longer in AuthPass Cloud.';

  @override
  String get attachmentChanged =>
      'This attachment was changed or damaged in AuthPass Cloud, so AuthPass doesn’t open it.';

  @override
  String get attachmentUnknownFormat =>
      'This attachment was added with a newer version of AuthPass. Update AuthPass to open it.';

  @override
  String get entryAttachmentOpenActionLabel => '打开';

  @override
  String get entryAttachmentShareActionLabel => '分享';

  @override
  String get entryAttachmentShareSubject => '附件';

  @override
  String get entryAttachmentSaveActionLabel => '保存到设备';

  @override
  String get entryAttachmentRemoveActionLabel => '移除';

  @override
  String entryAttachmentRemoveConfirm(Object attachmentLabel) {
    return '确定要删除 $attachmentLabel 吗？';
  }

  @override
  String get entryRenameFieldPromptTitle => '重命名字段';

  @override
  String get removerecentfile => '移除';

  @override
  String get entryRenameFieldPromptLabel => '输入新字段名称';

  @override
  String get entryFieldNameInUse =>
      'That field name is already in use. Choose another name.';

  @override
  String get entryFieldNameReserved =>
      'That name is reserved for one-time passwords. Choose another name.';

  @override
  String get entryFieldNameReservedPasskey =>
      'That name is reserved for passkeys. Choose another name.';

  @override
  String get entryPasskeyLabel => 'Passkey';

  @override
  String get entryPasskeyInfoTitle => 'About this passkey';

  @override
  String get entryPasskeyInfoBody =>
      'A passkey lets you sign in without a password. Your vault keeps its private key. The website only has the matching public key, which nobody can use to sign in.';

  @override
  String entryPasskeyInfoSite(String site) {
    return 'This passkey only works for $site. The website set that when the passkey was created. Changing this entry’s website or user name doesn’t affect it.';
  }

  @override
  String get entryPasskeyInfoAccounts =>
      'Each entry holds one passkey. If you have several accounts on a website, each account’s passkey has its own entry.';

  @override
  String get entryPasskeyRemoveAction => 'Remove passkey';

  @override
  String get entryPasskeyRemoveTitle => 'Remove this passkey?';

  @override
  String get entryPasskeyRemoveBody =>
      'You won’t be able to sign in with it any more. Make sure you have another way to sign in. The passkey is removed when you save the entry.';

  @override
  String get entryPasskeyRemoveConfirm => 'Remove';

  @override
  String get entryPasskeyUnreadable =>
      'This passkey is incomplete, damaged or not supported.';

  @override
  String get promptDialogPasteActionTooltip => '从剪贴板中粘贴';

  @override
  String get promptDialogPasteHint => '小贴士：您可以使用左侧按钮进行粘贴';

  @override
  String get genericErrorDialogTitle => '处理操作时出错';

  @override
  String genericErrorDialogBody(Object errorMessage) {
    return '发生意外错误。 $errorMessage';
  }

  @override
  String get saveAsEntryLocalFile => '本地文件';

  @override
  String get fileTypePngs => '图像(png)';

  @override
  String get selectIconDialogAction => '选择图标';

  @override
  String get retryDialogActionLabel => '重试';

  @override
  String errorDuringNetworkCall(Object errorMessage) {
    return '调用api时出错。 $errorMessage';
  }

  @override
  String get menuItemAuthPassCloudAuthenticate => '使用 AuthPass Cloud 验证';

  @override
  String changesWithoutSaving(Object fileName) {
    return '您对 \"$fileName\"进行了修改，但其不支持写入更改。';
  }

  @override
  String get changesSaveLocally => '保存到本地';

  @override
  String get clearColor => '清除颜色';

  @override
  String get databaseStorageDevice => 'This device';

  @override
  String get fileSavedInBrowserOnly =>
      'AuthPass saves changes in this browser only, not in a file on your device.';

  @override
  String get databaseStorageUrl => 'Web address';

  @override
  String databaseStorageAccount(String account) {
    return 'Signed in as $account';
  }

  @override
  String get databaseAutofill => 'AutoFill';

  @override
  String get databaseAutofillSubtitle =>
      'Offer this vault\'s entries when apps and websites ask for a password.';

  @override
  String get databaseAutofillCopyWarning =>
      'An encrypted copy of this vault is kept for AutoFill until you switch it off, or close the vault.';

  @override
  String get databaseAutofillCopyNotRemoved =>
      'The encrypted copy kept for AutoFill could not be removed. AuthPass will try again later.';

  @override
  String newPasskeyNotSaved(String vaultName) {
    return 'A new passkey could not be saved in “$vaultName” yet. Until then it only works on this device. AuthPass tries again when you return to the app.';
  }

  @override
  String newPasskeyNotAllowed(String vaultName) {
    return 'A new passkey can\'t be saved in “$vaultName”. Turn on AutoFill for this vault, and check that AuthPass can change the vault.';
  }

  @override
  String get newPasskeyVaultTitle => 'Add passkey to this vault?';

  @override
  String newPasskeyVaultBody(String website, String vaultName) {
    return 'You created a passkey for $website in a vault that isn\'t open. “$vaultName” seems to be the same vault or a copy of it. Add the passkey there? Everyone who can open “$vaultName” can then use it.';
  }

  @override
  String get newPasskeyVaultAdd => 'Add passkey';

  @override
  String get newPasskeyVaultNotNow => 'Not now';

  @override
  String get newPasskeyUnreadable =>
      'AuthPass can\'t read a new passkey that wasn\'t in your vault yet. If you can\'t sign in to a website any more, create a new passkey there.';

  @override
  String get databaseAutofillNeedsKdbx4 =>
      'AutoFill needs KDBX 4. Upgrade this vault below to use it.';

  @override
  String get databaseAutofillChrome =>
      'Fill this vault’s entries in your browser, if you allow it under Settings › AutoFill.';

  @override
  String get databaseAutofillAlsoChrome =>
      'This switch also applies to the browser extension.';

  @override
  String get databaseAutofillOnlyChrome =>
      'Applies only to the browser extension. Safari and other apps need KDBX 4. Upgrade this vault below to use it there, too.';

  @override
  String get databaseAutofillSystemHint =>
      'Also turn AuthPass on in Settings › General › AutoFill & Passwords.';

  @override
  String databaseKdbxUpgradeVersion(Object versionName) {
    return '升级到 $versionName';
  }

  @override
  String get kdbx4UpgradeDialogTitle => 'Upgrade to KDBX 4?';

  @override
  String get kdbx4UpgradeDialogMessage =>
      'AutoFill needs this newer file format. Your master password stays the same.\n\nAuthPass cannot convert the file back. Other apps which open this vault must support KDBX 4.';

  @override
  String get kdbx4UpgradeCopyAction => 'Save a copy first';

  @override
  String get kdbx4UpgradeWithoutCopyAction => 'Upgrade without a copy';

  @override
  String get kdbx4UpgradeLoading => 'Loading the current file';

  @override
  String get kdbx4UpgradeRunning => 'Upgrading and checking';

  @override
  String kdbx4UpgradeSuccessful(int numEntries) {
    String _temp0 = intl.Intl.pluralLogic(
      numEntries,
      locale: localeName,
      other:
          'Upgraded to KDBX 4 and saved. AuthPass compared the new file with the old one, all $numEntries entries are unchanged.',
      one:
          'Upgraded to KDBX 4 and saved. AuthPass compared the new file with the old one, your entry is unchanged.',
      zero:
          'Upgraded to KDBX 4 and saved. AuthPass compared the new file with the old one, nothing was lost.',
    );
    return '$_temp0';
  }

  @override
  String get kdbx4UpgradeFailedTitle => 'Vault not upgraded';

  @override
  String get kdbx4UpgradeReadOnly =>
      'AuthPass cannot save to this file. Save the vault in another place first, then upgrade it there.';

  @override
  String get kdbx4UpgradeUnsavedChanges =>
      'This vault has unsaved changes. Save them first, then upgrade.';

  @override
  String get kdbx4UpgradeDuplicateEntries =>
      'This vault contains duplicate entries. Close it, open it again and repair it first, then upgrade.';

  @override
  String get kdbx4UpgradeUnavailable =>
      'AuthPass could not load the current version of this vault. Check your connection and try again.';

  @override
  String get kdbx4UpgradeAlreadyUpgraded =>
      'This vault already uses KDBX 4. AuthPass has opened the current version.';

  @override
  String get kdbx4UpgradeChanged =>
      'The vault was changed or saved in the meantime. Nothing was upgraded. Please try again.';

  @override
  String get kdbx4UpgradeCheckFailed =>
      'AuthPass checked the upgraded file, but it was not the same as the original. It was not saved. Your vault is unchanged and you can keep using it.';

  @override
  String get kdbx4UpgradeNotSaved =>
      'The upgraded file could not be saved. AuthPass keeps using the old version. Check your connection and try again.';

  @override
  String get kdbx4UpgradeCopyFailed =>
      'The copy could not be saved, so the vault was not upgraded.';

  @override
  String get kdbx4UpgradeCopySameFile =>
      'This is the vault itself. Choose another name or folder for the copy.';

  @override
  String get databasePath => '路径';

  @override
  String get databaseReload => '重新载入并合并';

  @override
  String progressStatus(Object statusProgress) {
    return '状态: $statusProgress';
  }

  @override
  String finishedMerge(Object status) {
    return '已完成合并 $status';
  }

  @override
  String get closeAndLockFile => '关闭/锁定';

  @override
  String get unnamedEntryPlaceholder => '(未命名)';

  @override
  String get unnamedGroupPlaceholder => '(未命名)';

  @override
  String get unnamedFilePlaceholder => '(未命名)';

  @override
  String get files => '文件';

  @override
  String get logoutTooltip => '登出';

  @override
  String get signOutFailedTitle => 'You are not signed out';

  @override
  String signOutFailedBody(String storage) {
    return 'AuthPass could not delete your sign-in to $storage from this device. Please try again.';
  }

  @override
  String get successfullyDeletedFileCloudStorage => '删除文件成功';

  @override
  String shareDialogTitle(Object fileName) {
    return '发送 $fileName';
  }

  @override
  String get shareFileActionLabel => '分享';

  @override
  String get shareTokenListEmptyScreenPlaceholder => '文件尚未共享。';

  @override
  String get shareTokenNoLabel => '无 标签/说明';

  @override
  String get shareTokenReadWrite => '读/写';

  @override
  String get shareTokenReadOnly => '只读';

  @override
  String get shareCreateTokenDialogTitle => '共享文件';

  @override
  String get shareCreateTokenReadOnly => '只读';

  @override
  String get shareCreateTokenReadOnlyHelpText => '不允许保存更改';

  @override
  String get shareCreateTokenLabelText => '说明';

  @override
  String get shareCreateTokenLabelHint => '分享给我的朋友';

  @override
  String get shareCreateTokenLabelHelp => '可选标签用以区分共享口令';

  @override
  String get shareCreateTokenSuccess => '成功创建私密共享口令';

  @override
  String get sharePresentDialogTitle => '通过私密分享共令分享文件';

  @override
  String get sharePresentDialogHelp =>
      '使用以下共享口令用户可以访问数据库文件。他们需要密码 和/或 密钥文件来打开它。';

  @override
  String get sharePresentToken => '共享口令';

  @override
  String get sharePresentCopied => '共享口令已复制到剪贴板';

  @override
  String get authPassCloudOpenWithShareCodeTooltip => '使用私密共享口令打开';

  @override
  String get authPassCloudShareFileActionLabel => '分享';

  @override
  String get preferenceAuthPassCloudAttachmentTitle => '使用AuthPass Cloud附件';

  @override
  String get preferenceAuthPassCloudAttachmentSubtitle =>
      '将附件加密保存到AuthPass Cloud。';

  @override
  String get cloudAttachmentsTitle => 'Attachments in AuthPass Cloud';

  @override
  String get cloudAttachmentsPageTitle => 'Cloud attachments';

  @override
  String get cloudAttachmentsSubtitle =>
      'See what is there, and delete what you no longer need';

  @override
  String cloudAttachmentsSum(int count, String size) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files',
      one: '1 file',
    );
    return '$_temp0, $size';
  }

  @override
  String get cloudAttachmentsEncrypted =>
      'Encrypted: AuthPass Cloud knows neither their names nor what is in them.';

  @override
  String cloudAttachmentsOldNames(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'the names of $count older files',
      one: 'the name of 1 older file',
    );
    return 'Encrypted: AuthPass Cloud can’t see what is in them. It still has $_temp0, and forgets each one once it is saved in its vault.';
  }

  @override
  String get cloudAttachmentsEmpty =>
      'There are no attachments in AuthPass Cloud. When you add one to an entry, it shows up here.';

  @override
  String get cloudAttachmentsOffline =>
      'There is no connection to AuthPass Cloud. These are the attachments your open vaults know. You can delete files once you are connected again.';

  @override
  String get cloudAttachmentsSignedOut =>
      'Sign in to AuthPass Cloud to see your attachments there.';

  @override
  String get cloudAttachmentsFailed => 'The list couldn’t be loaded.';

  @override
  String get cloudAttachmentsRetry => 'Try again';

  @override
  String get cloudAttachmentsUnused => 'Not used any more';

  @override
  String get cloudAttachmentsUnusedText =>
      'No open vault has them any more, and AuthPass Cloud knows no other vault which does.';

  @override
  String cloudAttachmentsDeleteAll(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Delete all $count',
      two: 'Delete both',
      one: 'Delete it',
    );
    return '$_temp0';
  }

  @override
  String get cloudAttachmentsEarlier => 'Only in earlier versions';

  @override
  String get cloudAttachmentsEarlierText =>
      'They were removed from the entry, but its history can still bring them back.';

  @override
  String get cloudAttachmentsChoose => 'Choose';

  @override
  String get cloudAttachmentsInUse => 'In use';

  @override
  String get cloudAttachmentsClosed => 'From vaults which are not open';

  @override
  String get cloudAttachmentsClosedText =>
      'Open the vault to see their names, and which of them it still uses.';

  @override
  String get cloudAttachmentsOtherVault =>
      'A vault which this device doesn’t know';

  @override
  String get cloudAttachmentsOpenVault => 'Open vault';

  @override
  String get cloudAttachmentsUnknown => 'Not in your open vaults';

  @override
  String get cloudAttachmentsUnknownText =>
      'Maybe a vault outside of AuthPass Cloud still uses them, for example one on a computer.';

  @override
  String get cloudAttachmentsUnknownFile => 'Unknown file';

  @override
  String get cloudAttachmentsDeletedTitle => 'Deleted';

  @override
  String cloudAttachmentsDeletedText(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files',
      one: '1 file',
    );
    return '$_temp0, kept for 30 days';
  }

  @override
  String cloudAttachmentsGoneOn(String date) {
    return 'Gone on $date';
  }

  @override
  String get cloudAttachmentsRestore => 'Bring back';

  @override
  String cloudAttachmentsRestored(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files are back',
      one: 'The file is back',
    );
    return '$_temp0';
  }

  @override
  String cloudAttachmentsDeleted(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files deleted',
      one: '1 file deleted',
    );
    return '$_temp0';
  }

  @override
  String cloudAttachmentsStillNeeded(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files weren’t deleted',
      one: '1 file wasn’t deleted',
    );
    return '$_temp0, because a vault might still need it';
  }

  @override
  String cloudAttachmentsEarlierOf(String entry) {
    return 'Earlier version of $entry';
  }

  @override
  String cloudAttachmentsWasIn(String entry) {
    return 'Was in $entry';
  }

  @override
  String cloudAttachmentsInfoInUse(String entry) {
    return 'The entry “$entry” has this file. To delete it, remove it from the entry first.';
  }

  @override
  String cloudAttachmentsInfoNotSaved(String entry) {
    return 'It was removed from the entry “$entry”, but the vault isn’t saved yet.';
  }

  @override
  String cloudAttachmentsInfoEarlier(String entry) {
    return 'It was removed from the entry “$entry”. An earlier version of the entry still has it.';
  }

  @override
  String cloudAttachmentsInfoUnused(String entry) {
    return 'It was in the entry “$entry”. No open vault has it any more.';
  }

  @override
  String get cloudAttachmentsInfoNoEntry =>
      'No open vault has it any more. Nothing tells in which entry it was.';

  @override
  String get cloudAttachmentsInfoUnknown =>
      'None of your open vaults knows this file. Maybe a vault outside of AuthPass Cloud still uses it, for example one on a computer.';

  @override
  String get cloudAttachmentsInfoSavedState =>
      'AuthPass Cloud keeps an earlier state of the vault which still has this file.';

  @override
  String get cloudAttachmentsInfoNotYet =>
      'It can’t be deleted yet. Either it was added less than a day ago, or AuthPass Cloud doesn’t know yet whether a vault still needs it. It knows once you have saved your vaults with the current version of AuthPass.';

  @override
  String get cloudAttachmentsSize => 'Size';

  @override
  String get cloudAttachmentsAdded => 'Added';

  @override
  String get cloudAttachmentsSeen => 'Last seen in a vault';

  @override
  String get cloudAttachmentsShowEntry => 'Show entry';

  @override
  String cloudAttachmentsDeleteTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Delete attachments?',
      one: 'Delete the attachment?',
    );
    return '$_temp0';
  }

  @override
  String cloudAttachmentsDeleteEarlier(String entry) {
    return 'Earlier versions of “$entry” still show its name, but can no longer open it.';
  }

  @override
  String get cloudAttachmentsDeleteUnused =>
      'If another vault or an older copy of yours still has it, it can no longer open the file.';

  @override
  String get cloudAttachmentsDeleteUnknown =>
      'If a vault somewhere else still has it, that vault can no longer open the file.';

  @override
  String cloudAttachmentsDeleteUntil(String date) {
    return 'You can bring back what you delete until $date. If another vault still uses a file, open that vault before then, and AuthPass brings the file back.';
  }

  @override
  String sizeKilobytes(int size) {
    final intl.NumberFormat sizeNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String sizeString = sizeNumberFormat.format(size);

    return '$sizeString KB';
  }

  @override
  String sizeMegabytes(double size) {
    final intl.NumberFormat sizeNumberFormat =
        intl.NumberFormat.decimalPatternDigits(
          locale: localeName,
          decimalDigits: 1,
        );
    final String sizeString = sizeNumberFormat.format(size);

    return '$sizeString MB';
  }

  @override
  String get shareCodeInputDialogTitle => '输入私密共享口令';

  @override
  String get shareCodeInputDialogScan => '扫描二维码';

  @override
  String get shareCodeInputLabel => '私密共享口令';

  @override
  String get shareCodeInputHelperText => '如果您收到了一个共享口令，请将其粘贴在上面。';

  @override
  String get shareCodeOpen => '收到了AuthPass Cloud的共享口令？';

  @override
  String get shareCodeOpenScreenTitle => '通过共享口令加载文件';

  @override
  String get shareCodeLoadingProgress => '正在加载文件…';

  @override
  String get shareCodeOpenFileButtonLabel => '打开';

  @override
  String get shareCodeOpenInstallAppCaption => '想用我们的本地应用程序打开此文件吗？';

  @override
  String get shareCodeOpenAnotherAppCaption => '想在其他设备上打开此文件吗？';

  @override
  String get shareCodeOpenInstallAppButtonLabel => '安装应用';

  @override
  String get shareCodeOpenShowCodeButtonLabel => '显示共享口令';

  @override
  String get changeMasterPasswordActionLabel => '更改主密码';

  @override
  String get changeMasterPasswordFormSubmit => '使用新密码保存';

  @override
  String get changeMasterPasswordSuccess => '成功保存主密码。';

  @override
  String changeMasterPasswordSuccessKeyFile(String fileName) {
    return 'Successfully saved master password. The vault now opens with it and the key file $fileName.';
  }

  @override
  String get changeMasterPasswordKeyFileTitle =>
      'Does this vault use a key file?';

  @override
  String get changeMasterPasswordKeyFileBody =>
      'The vault was opened with Quick Unlock, so AuthPass cannot tell. If it uses a key file, choose that file again. Without it, the vault will open with the new password alone.';

  @override
  String get changeMasterPasswordNoKeyFile => 'No Key File';

  @override
  String get changeMasterPasswordChooseKeyFile => 'Choose Key File';

  @override
  String changeMasterPasswordConfirmed(String fileName) {
    return 'The earlier change of the master password for $fileName was saved after all. Use the new password from now on.';
  }

  @override
  String get changeMasterPasswordScreenTitle => '更改主密码';

  @override
  String get shortcutCopyUsername => '复制登录帐号';

  @override
  String get shortcutCopyPassword => '复制密码';

  @override
  String get shortcutCopyTotp => '复制TOTP码';

  @override
  String get shortcutMoveUpDown => 'Move through the list';

  @override
  String get selectEntryPlaceholder => 'Select an entry to see it here.';

  @override
  String get shortcutMoveUp => '选择上一个密码';

  @override
  String get shortcutMoveDown => '选择下一个密码';

  @override
  String get shortcutGeneratePassword => '生成随机密码';

  @override
  String get shortcutCopyUrl => '复制链接';

  @override
  String get shortcutOpenUrl => '打开链接';

  @override
  String get shortcutCancelSearch => '取消搜索';

  @override
  String get shortcutShortcutHelp => '键盘快捷键帮助';

  @override
  String get shortcutHelpTitle => '快捷键';

  @override
  String unexpectedError(String error) {
    return '意外错误: $error';
  }

  @override
  String get googleDriveMorePermissionsRequired =>
      'Additional permissions needed to access Google Drive.';

  @override
  String get googleDriveRequestPermissionButtonLabel => 'Request Permissions';

  @override
  String get scanQrCodeTitle => 'Scan QR Code.';

  @override
  String get duplicateEntriesDialogTitle => 'Duplicate entries found';

  @override
  String duplicateEntriesDialogMessage(String fileName, int numEntries) {
    String _temp0 = intl.Intl.pluralLogic(
      numEntries,
      locale: localeName,
      other:
          '$numEntries entries which exist more than once: several copies share the same internal id',
      one:
          'an entry which exists more than once: two or more copies of it share the same internal id',
    );
    return '$fileName contains $_temp0.\n\nYour passwords are all there, but synchronising this vault will not work correctly until it is repaired. Repairing keeps the most recently changed copy of each entry and moves the others into its history.';
  }

  @override
  String get duplicateEntriesRepairAction => 'Repair now';

  @override
  String get duplicateEntriesRepairLaterAction => 'Not now';

  @override
  String duplicateEntriesRepairedMessage(int numEntries) {
    String _temp0 = intl.Intl.pluralLogic(
      numEntries,
      locale: localeName,
      other: '$numEntries entries were repaired',
      one: 'One entry was repaired',
    );
    return '$_temp0 and the vault was saved.';
  }

  @override
  String get duplicateEntriesRepairFailedMessage =>
      'The duplicate entries could not be repaired, and the vault was not saved.';

  @override
  String get duplicateEntriesRepairNotSavedMessage =>
      'The duplicate entries were merged, but the vault could not be saved. The repair is still there and will be included the next time the vault is saved.';

  @override
  String get importPasswordsAction => 'Import passwords from another app';

  @override
  String get importPasswordsTitle => 'Import passwords';

  @override
  String get importPasswordsIntro =>
      'Export your passwords from your old password manager or browser as a CSV file. Then choose that file here.';

  @override
  String importPasswordsSources(String names) {
    return 'AuthPass knows the files of $names. Any other CSV file works too, if its first line names the columns in English, for example title, username, password, url and notes.';
  }

  @override
  String get importPasswordsUnencrypted =>
      'The CSV file is not encrypted. Anyone who gets it can read your passwords, so delete it right after the import.';

  @override
  String get importPasswordsChoose => 'Choose CSV file…';

  @override
  String get importPasswordsChooseOther => 'Choose another file…';

  @override
  String get importPasswordsContinue => 'Continue';

  @override
  String importPasswordsFound(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count entries found',
      one: '1 entry found',
    );
    return '$_temp0';
  }

  @override
  String importPasswordsCodes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count with one-time codes',
      one: '1 with a one-time code',
    );
    return '$_temp0';
  }

  @override
  String importPasswordsUnreadableCodes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'AuthPass can’t use $count of the one-time codes. They are kept as protected fields of their entries.',
      one:
          'AuthPass can’t use 1 of the one-time codes. It is kept as a protected field of its entry.',
    );
    return '$_temp0';
  }

  @override
  String get importPasswordsNotInFile =>
      'A CSV file never has everything. For example, passkeys and attachments are missing. Check what is missing before you delete anything in your old app.';

  @override
  String get importPasswordsErrorNotText =>
      'This is not a CSV file AuthPass can read. If you saved it again in a spreadsheet, choose CSV with UTF-8 there.';

  @override
  String get importPasswordsErrorEmpty =>
      'There are no passwords in this file.';

  @override
  String importPasswordsErrorLine(int line) {
    return 'AuthPass can’t read the row which starts in line $line. A quotation mark or separator there is wrong, so passwords could be cut off. Correct the row or export the file again.';
  }

  @override
  String get importPasswordsErrorColumns =>
      'AuthPass doesn’t know the columns of this file. Its first line has to name them in English, and one of them has to be “password”.';

  @override
  String get importPasswordsErrorRead => 'The file could not be read.';

  @override
  String importPasswordsPending(int count, String file) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count entries',
      one: '1 entry',
    );
    return '$_temp0 from “$file” will be in the new vault.';
  }

  @override
  String get importPasswordsRemove => 'Don’t import';

  @override
  String get importPasswordsDropped =>
      'AuthPass was locked and dropped the passwords to import. Choose the file again.';

  @override
  String get importPasswordsDoneTitle => 'Now delete the CSV file';

  @override
  String importPasswordsDoneBody(int count, String file) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count entries are',
      one: '1 entry is',
    );
    return '$_temp0 in your new vault. “$file” still has your passwords, and anyone can read them there. Delete the file and empty the trash.';
  }

  @override
  String get importPasswordsCompareHint =>
      'See what is new before anything is changed.';

  @override
  String get importPasswordsUnsavedEdit =>
      'Save or discard the entry you are editing first.';

  @override
  String importPasswordsUnchanged(int count, String file, String vault) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count entries from “$file” are already in “$vault”.',
      one: '1 entry from “$file” is already in “$vault”.',
    );
    return '$_temp0';
  }

  @override
  String get importPasswordsMatching =>
      'An entry with the same website and username is changed instead of added twice.';

  @override
  String get importPasswordsHistory =>
      'Its previous version stays in its history.';

  @override
  String get importPasswordsNoHistory =>
      'This vault keeps no previous versions, so whatever is replaced is gone.';

  @override
  String importPasswordsInFile(String name) {
    return 'In the file: $name';
  }

  @override
  String get importPasswordsNotImported =>
      'The vault could not be saved, so nothing was imported yet.';

  @override
  String importPasswordsReplaces(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count changes would replace something, for example a password. Select them only if the file has the newer ones.',
      one:
          '1 change would replace something, for example a password. Select it only if the file has the newer one.',
    );
    return '$_temp0';
  }

  @override
  String get importPasswordsNothingNewTitle => 'Nothing new';

  @override
  String importPasswordsDelete(String file) {
    return '“$file” still has your passwords, and anyone can read them there. Delete the file and empty the trash.';
  }

  @override
  String importPasswordsImport(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Import $count',
      zero: 'Import',
    );
    return '$_temp0';
  }

  @override
  String get importPasswordsVaultChanged =>
      'The vault was changed in the meantime. Nothing was imported yet. Check the list again.';

  @override
  String get importPasswordsNotSaved =>
      'The entries are in the open vault, but it could not be saved yet. Keep the CSV file until it is saved.';

  @override
  String importPasswordsDoneOpenBody(int count, String vault, String file) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count entries were',
      one: '1 entry was',
    );
    return '$_temp0 imported into “$vault”. “$file” still has your passwords, and anyone can read them there. Delete the file and empty the trash.';
  }

  @override
  String get importPasswordsLeftOutTitle => 'Before you delete the CSV file';

  @override
  String importPasswordsLeftOut(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count entries were not selected. Their passwords or other details may be only in the file.',
      one:
          '1 entry was not selected. Its password or other details may be only in the file.',
    );
    return '$_temp0';
  }

  @override
  String get placeAllEntries => 'All entries';

  @override
  String get placeFavorites => 'Favorites';

  @override
  String get placeFavoritesEmpty =>
      'Mark an entry with the star to find it here.';

  @override
  String get favoriteAdd => 'Add to favorites';

  @override
  String get favoriteRemove => 'Remove from favorites';

  @override
  String get navEntries => 'Entries';

  @override
  String get navMail => 'Mail';

  @override
  String get navGenerator => 'Generator';

  @override
  String get navSettings => 'Settings';

  @override
  String get navNew => 'New';

  @override
  String get newEntryAction => 'New entry';

  @override
  String get newEntryWhere => 'Where should the new entry go?';

  @override
  String get placesShow => 'Show vaults and groups';

  @override
  String get placesVaults => 'Vaults';

  @override
  String placesVaultDetails(String vaultName) {
    return 'Details of $vaultName';
  }

  @override
  String placesShowSubgroups(String groupName) {
    return 'Show groups in $groupName';
  }

  @override
  String placesHideSubgroups(String groupName) {
    return 'Hide groups in $groupName';
  }

  @override
  String placeEntryCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count entries',
      one: 'One entry',
      zero: 'No entries',
    );
    return '$_temp0';
  }

  @override
  String get placeGroupEmpty => 'Nothing in this group yet.';

  @override
  String searchInPlace(String placeName) {
    return 'Search in $placeName';
  }

  @override
  String get searchEverywhere => 'Search all entries';

  @override
  String get searchNoResults => 'Nothing found.';

  @override
  String get searchNotHidden =>
      'Passwords and other hidden fields are not searched.';

  @override
  String searchFoundIn(String fieldName) {
    return 'Found in $fieldName';
  }

  @override
  String get searchClear => 'End search';

  @override
  String get lockAction => 'Lock';

  @override
  String get placesNewGroup => 'New group';

  @override
  String get placesVaultsAndGroups => 'Vaults and groups';

  @override
  String get groupsHint =>
      'Groups keep entries together, for example everything for work.';

  @override
  String groupMenu(String groupName) {
    return 'More for $groupName';
  }

  @override
  String groupGoTo(String groupName) {
    return 'Go to $groupName';
  }

  @override
  String get groupNameAndIcon => 'Name and icon';

  @override
  String get groupRename => 'Rename';

  @override
  String get groupChangeIcon => 'Change the icon';

  @override
  String get groupNewInside => 'New group inside';

  @override
  String get moveToAction => 'Move to';

  @override
  String get groupAddEntries => 'Add entries';

  @override
  String get selectAction => 'Select';

  @override
  String get selectEntriesAction => 'Select entries';

  @override
  String get trashAction => 'Put in the trash';

  @override
  String trashWith(String contents) {
    return 'with $contents';
  }

  @override
  String get groupRemoveOnly => 'Remove only the group';

  @override
  String groupRemoveOnlyWhere(String groupName) {
    return 'What is in it goes to $groupName';
  }

  @override
  String get vaultAbout => 'About this vault';

  @override
  String get trashEmptyAction => 'Empty the trash';

  @override
  String restoreTo(String groupName) {
    return 'to $groupName';
  }

  @override
  String get deleteForGood => 'Delete for good';

  @override
  String contentsEntries(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count entries',
      one: '1 entry',
    );
    return '$_temp0';
  }

  @override
  String contentsGroups(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count groups',
      one: '1 group',
    );
    return '$_temp0';
  }

  @override
  String contentsBoth(String entries, String groups) {
    return '$entries and $groups';
  }

  @override
  String get contentsNone => 'Empty';

  @override
  String quotedTitle(String title) {
    return '“$title”';
  }

  @override
  String quotedWith(String title, String contents) {
    return '“$title” with $contents';
  }

  @override
  String changeMoved(String what, String groupName) {
    return 'Moved $what to $groupName';
  }

  @override
  String changeMovedToNew(String what, String groupName) {
    return 'Moved $what to the new group $groupName';
  }

  @override
  String changeTrashed(int count, String what) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$what are in the trash',
      one: '$what is in the trash',
    );
    return '$_temp0';
  }

  @override
  String changeRestored(String what, String groupName) {
    return '$what is back in $groupName';
  }

  @override
  String changeRestoredSeveral(String what) {
    return 'Restored $what';
  }

  @override
  String changeDissolved(String groupName, String parentName) {
    return 'Removed the group “$groupName”. What was in it is in $parentName.';
  }

  @override
  String changeCreated(String groupName) {
    return 'Created “$groupName”';
  }

  @override
  String changeSaved(String groupName) {
    return 'Saved “$groupName”';
  }

  @override
  String changeRenamed(String groupName) {
    return 'Renamed to “$groupName”';
  }

  @override
  String get changeUndone => 'Undone';

  @override
  String changeUndoneWhat(String change) {
    return 'Undone: $change';
  }

  @override
  String get changeContainsTrash =>
      'A group with the trash in it can’t be deleted.';

  @override
  String get changeUndoneIncomplete =>
      'Something was changed again meanwhile. That stays as it is.';

  @override
  String get changeImpossible =>
      'This isn’t possible any more, because another device changed the vault.';

  @override
  String deleteForGoodTitle(String title) {
    return 'Delete “$title” for good?';
  }

  @override
  String get deleteForGoodTitleSeveral => 'Delete these for good?';

  @override
  String get deleteForGoodBody => 'This can’t be undone.';

  @override
  String deleteForGoodBodyWith(String contents) {
    return '$contents will be gone. This can’t be undone.';
  }

  @override
  String get trashEmptyTitle => 'Empty the trash?';

  @override
  String get trashIsEmpty => 'The trash is empty.';

  @override
  String get deletedForGood => 'Deleted for good';

  @override
  String get groupChooseEntries => 'Choose entries';

  @override
  String get groupEditTitle => 'Edit group';

  @override
  String get groupNameLabel => 'Name';

  @override
  String get groupIconLabel => 'Choose an icon';

  @override
  String get groupParentLabel => 'In';

  @override
  String groupParentTop(String vaultName) {
    return '$vaultName (top)';
  }

  @override
  String get groupNext => 'Next';

  @override
  String get groupCreate => 'Create';

  @override
  String get groupCreateAndMove => 'Create and move';

  @override
  String pickTitle(String what) {
    return 'Move $what';
  }

  @override
  String get pickParentTitle => 'Where does it go?';

  @override
  String get pickSearch => 'Find a group';

  @override
  String pickNewNamed(String groupName) {
    return 'New group “$groupName”';
  }

  @override
  String get pickRecent => 'Used last';

  @override
  String get pickAll => 'All groups';

  @override
  String get pickHere => 'Here now';

  @override
  String pickOneVault(String vaultName) {
    return 'Only groups in $vaultName. Entries can’t be moved to another vault yet.';
  }

  @override
  String fillTitle(String groupName) {
    return 'What belongs in $groupName?';
  }

  @override
  String get fillSearch => 'Find entries';

  @override
  String get fillUngrouped => 'Not in a group';

  @override
  String get fillOther => 'In other groups';

  @override
  String get fillLeaveEmpty => 'Leave it empty';

  @override
  String fillMove(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Move $count entries here',
      one: 'Move 1 entry here',
      zero: 'Move here',
    );
    return '$_temp0';
  }

  @override
  String selectionCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count selected',
    );
    return '$_temp0';
  }

  @override
  String selectionElsewhere(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count of them not shown here',
    );
    return '$_temp0';
  }

  @override
  String get selectionStop => 'Stop selecting';

  @override
  String get selectionAll => 'All';

  @override
  String get selectionMove => 'Move';

  @override
  String get selectionSeveralVaults =>
      'These are from different vaults. Only entries of the same vault can be moved together.';

  @override
  String get entryPutInGroup => 'Put in a group';

  @override
  String get entryInTrash => 'In the trash';

  @override
  String get shortcutRenameGroup => 'Rename the group';

  @override
  String get shortcutTrash => 'Put the selection in the trash';

  @override
  String get shortcutUndo => 'Undo the last change to groups';

  @override
  String get setupHeadline =>
      'Remember one password. AuthPass remembers the rest.';

  @override
  String get setupLead =>
      'Your logins are in an encrypted vault that belongs to you. No account needed.';

  @override
  String get setupCreate => 'Create a vault';

  @override
  String get setupNew => 'I’m new to this';

  @override
  String get setupNewHint => 'Start with one login. It takes two minutes.';

  @override
  String get setupOpen => 'Open an existing vault';

  @override
  String get setupOpenHint =>
      'It is on this device or in the cloud. KeePass files (.kdbx) work too.';

  @override
  String get recentVaultsTitle => 'Your vaults';

  @override
  String recentVaultDetails(String name) {
    return 'About $name';
  }

  @override
  String deleteStoredVaultTitle(String name) {
    return 'Delete $name?';
  }

  @override
  String get deleteStoredVaultBody =>
      'This deletes the vault from this browser. If you have no other copy, everything in it is lost. You can download it first.';

  @override
  String get deleteStoredVaultDownload => 'Download';

  @override
  String get openVaultTitle => 'Where is your vault?';

  @override
  String get openVaultDeviceHint => 'Pick a .kdbx file';

  @override
  String get openVaultWebDav => 'WebDAV or Nextcloud';

  @override
  String get openVaultWebDavHint => 'Your own server';

  @override
  String get openVaultCloudHint => 'Hosted by the AuthPass project';

  @override
  String get openVaultUrlHint =>
      'Opens a vault from a link. Changes cannot be saved there.';

  @override
  String vaultLocationFolder(String storage, String folder) {
    return '$storage, $folder folder';
  }

  @override
  String get vaultLocationDownloads => 'This device, Downloads folder';

  @override
  String get vaultLocationApp => 'This device, in AuthPass';

  @override
  String get vaultLocationFilesApp => 'In the Files app';

  @override
  String get vaultLocationBrowser => 'This browser';

  @override
  String get vaultLocationOther => 'From another app';

  @override
  String vaultLocationUrl(String host) {
    return 'Web address, $host';
  }

  @override
  String vaultOpenedToday(String location) {
    return '$location, last opened today';
  }

  @override
  String vaultOpenedYesterday(String location) {
    return '$location, last opened yesterday';
  }

  @override
  String vaultOpenedOn(String location, String date) {
    return '$location, last opened $date';
  }

  @override
  String get passphraseTitle => 'These five words open your vault';

  @override
  String get passphraseLead =>
      'They are the only password you have to remember. AuthPass drew them at random, so nobody can guess them.';

  @override
  String get passphraseOther => 'Other words';

  @override
  String get passphrasePaper => 'Write them on paper and keep it at home.';

  @override
  String get passphrasePaperDetails =>
      'Not in a photo, a note on the phone or an email. You can change them later. But if you forget them, nobody can reset them, not even us.';

  @override
  String get passphraseWritten => 'I wrote them down';

  @override
  String get passphraseOwn => 'I’d rather use my own';

  @override
  String get passphraseTypeTitle => 'Type them once';

  @override
  String get passphraseTypeLead =>
      'From memory, or from your paper. Each word shows up here when it is right.';

  @override
  String get passphraseField => 'Your five words';

  @override
  String get passphraseFieldHint =>
      'In small letters, with a space between the words.';

  @override
  String get passphraseShow => 'Show the words';

  @override
  String get passphraseHide => 'Hide the words';

  @override
  String passphraseWrong(int position) {
    return 'Word $position is different.';
  }

  @override
  String get passphraseInexact =>
      'Only small letters, one space between the words, and none at the end. AuthPass needs it exactly like that to open the vault.';

  @override
  String get passphraseTooMany => 'These are more than five words.';

  @override
  String get passphraseRight => 'All five words are right.';

  @override
  String passphraseWord(int position, String word) {
    return 'Word $position: $word';
  }

  @override
  String passphraseWordRight(int position, String word) {
    return 'Word $position: $word, right';
  }

  @override
  String passphraseWordHidden(int position) {
    return 'Word $position, hidden';
  }

  @override
  String get ownPasswordTitle => 'Your own master password';

  @override
  String get ownPasswordLead =>
      'Long is better than complicated. Not one you use anywhere else.';

  @override
  String get ownPasswordPaper => 'Write it on paper and keep it at home.';

  @override
  String get ownPasswordPaperDetails =>
      'Not in a photo, a note on the phone or an email. You can change it later. But if you forget it, nobody can reset it, not even us.';

  @override
  String get ownPasswordSuggest => 'Suggest words instead';

  @override
  String get ownPasswordQuickUnlockHint =>
      'You still need the master password now and then.';

  @override
  String createVaultNamedDevice(String name) {
    return 'Named $name, saved on this device.';
  }

  @override
  String createVaultNamedBrowser(String name) {
    return 'Named $name, saved in this browser.';
  }

  @override
  String createVaultNamed(String name) {
    return 'Named $name.';
  }

  @override
  String get createVaultChangeName => 'Change';

  @override
  String get createVaultChangeNameSemantics => 'Change the name of the vault';

  @override
  String get setupStatistics =>
      'AuthPass shares setup steps, storage choices, feature use, device details and a random ID saved here with Matomo. Vault contents and sites stay private.';

  @override
  String get setupStatisticsOff => 'Turn off';

  @override
  String get setupStatisticsIsOff => 'Turned off. Nothing is counted.';

  @override
  String get setupStatisticsUndo => 'Undo';

  @override
  String get setupPageTitle => 'Getting set up';

  @override
  String get setupPageLead => 'What you put off is waiting here.';

  @override
  String setupPageSummary(int left) {
    String _temp0 = intl.Intl.pluralLogic(
      left,
      locale: localeName,
      other: '$left things left',
      one: '1 thing left',
      zero: 'All done',
    );
    return '$_temp0';
  }

  @override
  String get setupDone => 'Done';

  @override
  String get setupNotNow => 'Not now';

  @override
  String get setupPutOff =>
      'It is waiting in the settings, under “Getting set up”.';

  @override
  String get firstLoginTitle => 'Your first login';

  @override
  String get firstLoginLead =>
      'Use the password you have today. You can change it later.';

  @override
  String get firstLoginSite => 'Website or app';

  @override
  String get firstLoginSiteHelp =>
      'For example library.org. AuthPass needs the address to fill in the login there.';

  @override
  String get firstLoginSiteMissing => 'Please enter where this login is for.';

  @override
  String get firstLoginUser => 'Username or email';

  @override
  String get firstLoginPassword => 'Password there';

  @override
  String get firstLoginPasswordMissing =>
      'Please enter the password you use there.';

  @override
  String get firstLoginSave => 'Save';

  @override
  String get firstLoginAllFields => 'Show all fields';

  @override
  String get firstLoginFailed =>
      'The vault couldn’t be saved, so the login is only here for now. Please try again.';

  @override
  String get firstLoginSaved => 'Your first login is saved.';

  @override
  String get autofillSetupTitle => 'Let AuthPass type it for you';

  @override
  String autofillSetupLead(String place) {
    String _temp0 = intl.Intl.selectLogic(
      place,
      {
        'phone': 'Your phone asks once which app may fill in passwords.',
        'both': 'Your Mac and your browser each ask once.',
        'mac': 'Your Mac asks once which app may fill in passwords.',
        'other': 'Your browser needs the AuthPass extension.',
      },
    );
    return '$_temp0';
  }

  @override
  String autofillSetupOpen(String place) {
    String _temp0 = intl.Intl.selectLogic(
      place,
      {
        'phone': 'Tap the button below',
        'other': 'Open the AutoFill page',
      },
    );
    return '$_temp0';
  }

  @override
  String autofillSetupChoose(String place) {
    String _temp0 = intl.Intl.selectLogic(
      place,
      {
        'phone': 'Choose AuthPass',
        'both': 'Turn it on for Safari, or connect a browser',
        'mac': 'Turn it on for Safari and other apps',
        'other': 'Connect a browser',
      },
    );
    return '$_temp0';
  }

  @override
  String get autofillSetupReturn => 'Come back, we’ll try it right away';

  @override
  String autofillSetupAction(String place) {
    String _temp0 = intl.Intl.selectLogic(
      place,
      {
        'phone': 'Turn it on',
        'other': 'Open the AutoFill page',
      },
    );
    return '$_temp0';
  }

  @override
  String get autofillTryTitle => 'Now try it';

  @override
  String autofillTrySite(String device, String name) {
    String _temp0 = intl.Intl.selectLogic(
      device,
      {
        'phone':
            'Open $name and tap the username field. AuthPass offers your login there.',
        'other':
            'Open $name and click the username field. AuthPass offers your login there.',
      },
    );
    return '$_temp0';
  }

  @override
  String autofillTryAnywhere(String device) {
    String _temp0 = intl.Intl.selectLogic(
      device,
      {
        'phone':
            'Sign in to an app or website you use, and tap the username field. AuthPass offers your logins there.',
        'other':
            'Sign in to a website you use, and click the username field. AuthPass offers your logins there.',
      },
    );
    return '$_temp0';
  }

  @override
  String autofillTryOpen(String name) {
    return 'Open $name';
  }

  @override
  String autofillTryAgain(String name) {
    return 'Open $name again';
  }

  @override
  String get setupPartPassword => 'Master password';

  @override
  String get setupPartLogin => 'First login';

  @override
  String get setupPartPlace => 'Second place';

  @override
  String get setupPartAutofill => 'Fills in for you';

  @override
  String get setupLoginTitle => 'Let AuthPass sign you in once';

  @override
  String get setupLoginText =>
      'Pick a login you need often. After that you’ll never type it again.';

  @override
  String get setupLoginAction => 'Add my first login';

  @override
  String get setupAutofillTitle => 'Let AuthPass fill in for you';

  @override
  String setupAutofillText(String device) {
    String _temp0 = intl.Intl.selectLogic(
      device,
      {
        'phone': 'Turn it on once in the settings of your phone.',
        'other': 'Turn it on once. Then you don’t have to copy passwords.',
      },
    );
    return '$_temp0';
  }

  @override
  String get setupAutofillAction => 'Turn it on';

  @override
  String get setupPlacePhone => 'This vault is only on this phone';

  @override
  String get setupPlaceComputer => 'This vault is only on this computer';

  @override
  String get setupPlaceBrowser => 'This vault is only in this browser';

  @override
  String get setupPlaceText =>
      'If you lose it, the passwords are gone. Keep the vault in a second place, too.';

  @override
  String setupPlaceCopy(String date) {
    return 'There is a copy from $date. Later changes are not in it.';
  }

  @override
  String get setupPartPaper => 'On paper, at home';

  @override
  String get setupPaperHint => 'Write it down with a pen';

  @override
  String get setupPaperTitle => 'Is your master password on paper?';

  @override
  String get setupPaperText =>
      'A note in a drawer at home helps if you ever forget it.';

  @override
  String get setupPaperAction => 'Write it down';

  @override
  String get newVaultPlaceTitle => 'Where do you want to keep your vault?';

  @override
  String get newVaultPlaceLead =>
      'It is encrypted, so only you can open it, wherever it is.';

  @override
  String newVaultPlaceCloud(String device) {
    String _temp0 = intl.Intl.selectLogic(
      device,
      {
        'phone': 'This phone and AuthPass Cloud',
        'browser': 'AuthPass Cloud',
        'other': 'This computer and AuthPass Cloud',
      },
    );
    return '$_temp0';
  }

  @override
  String newVaultPlaceCloudHint(String device) {
    String _temp0 = intl.Intl.selectLogic(
      device,
      {
        'phone':
            'Best for most people. If you lose the phone, sign in on a new one and your logins are there.',
        'browser':
            'Best for most people. Sign in on any device and your logins are there.',
        'other':
            'Best for most people. If the computer breaks, sign in on a new one and your logins are there.',
      },
    );
    return '$_temp0';
  }

  @override
  String newVaultPlaceHere(String device) {
    String _temp0 = intl.Intl.selectLogic(
      device,
      {
        'phone': 'Only this phone',
        'browser': 'Only this browser',
        'other': 'Only this computer',
      },
    );
    return '$_temp0';
  }

  @override
  String newVaultPlaceHereHint(String device) {
    String _temp0 = intl.Intl.selectLogic(
      device,
      {
        'phone':
            'No email address needed. If you lose the phone, your logins are gone.',
        'browser':
            'No email address needed. If the data of the browser is deleted, your logins are gone.',
        'other':
            'No email address needed. If the computer breaks, your logins are gone.',
      },
    );
    return '$_temp0';
  }

  @override
  String newVaultPlaceOther(String device) {
    String _temp0 = intl.Intl.selectLogic(
      device,
      {
        'phone': 'This phone and another cloud',
        'browser': 'Another cloud',
        'other': 'This computer and another cloud',
      },
    );
    return '$_temp0';
  }

  @override
  String placeTitle(String device) {
    String _temp0 = intl.Intl.selectLogic(
      device,
      {
        'phone': 'If you lose this phone',
        'other': 'If you lose this computer',
      },
    );
    return '$_temp0';
  }

  @override
  String get placeLead =>
      'AuthPass Cloud keeps your vault, too. Sign in on a new device, and your logins are there.';

  @override
  String get placePrivateTitle => 'We can’t read it.';

  @override
  String placePrivateText(String device) {
    String _temp0 = intl.Intl.selectLogic(
      device,
      {
        'phone': 'It is encrypted before it leaves this phone.',
        'other': 'It is encrypted before it leaves this computer.',
      },
    );
    return '$_temp0';
  }

  @override
  String get placeSignInTitle => 'No new password.';

  @override
  String get placeSignInText => 'Your email address is enough.';

  @override
  String get placeOfflineTitle => 'Works offline.';

  @override
  String placeOfflineText(String device) {
    String _temp0 = intl.Intl.selectLogic(
      device,
      {
        'phone': 'This phone keeps a copy.',
        'other': 'This computer keeps a copy.',
      },
    );
    return '$_temp0';
  }

  @override
  String get placeUseCloud => 'Use AuthPass Cloud';

  @override
  String get placeOther => 'Somewhere else';

  @override
  String get placeLater => 'Later';

  @override
  String placeOtherLead(String device) {
    String _temp0 = intl.Intl.selectLogic(
      device,
      {
        'phone': 'AuthPass encrypts the vault before it leaves this phone.',
        'other': 'AuthPass encrypts the vault before it leaves this computer.',
      },
    );
    return '$_temp0';
  }

  @override
  String get placeOtherSignIn => 'You sign in there once';

  @override
  String get placeOtherWebDav => 'For example Nextcloud';

  @override
  String get placeCopy => 'Only save a copy';

  @override
  String get placeCopyHint =>
      'For example on a USB stick. Later changes are not in it.';

  @override
  String get cloudEmailTitle => 'Your email address';

  @override
  String get cloudEmailLead =>
      'AuthPass sends you a link and a code. There is no new password to remember.';

  @override
  String get cloudEmailLabel => 'Email address';

  @override
  String get cloudEmailSend => 'Send the email';

  @override
  String get cloudEmailFailed =>
      'The email wasn’t sent. Check your connection and try again.';

  @override
  String get cloudLinkTitle => 'Open the link in the email';

  @override
  String cloudLinkLead(String email) {
    return 'We sent it to $email. You can leave AuthPass for that. It carries on by itself.';
  }

  @override
  String get cloudLinkLeadAgain =>
      'You can leave AuthPass for that. It carries on by itself.';

  @override
  String get cloudLinkWaiting => 'Waiting for you to open it';

  @override
  String get cloudLinkSpam =>
      'Nothing there? Have a look into the spam folder, too.';

  @override
  String get cloudLinkAgain => 'Send it again';

  @override
  String get cloudLinkSentAgain =>
      'Sent again. It can take a few minutes to arrive.';

  @override
  String get cloudLinkRanOut =>
      'The link worked for one hour. Get a new one to carry on.';

  @override
  String get cloudLinkOther => 'Another address';

  @override
  String get cloudCodeTitle => 'Look into your email';

  @override
  String cloudCodeLead(String email) {
    return 'We wrote to $email.';
  }

  @override
  String get cloudCodeLeadUnknown => 'We sent you an email.';

  @override
  String cloudCodeHow(String device) {
    String _temp0 = intl.Intl.selectLogic(
      device,
      {
        'phone': 'Open the link on this phone, or type the code here:',
        'mac': 'Open the link on this Mac, or type the code here:',
        'other': 'Type the code from there here:',
      },
    );
    return '$_temp0';
  }

  @override
  String get cloudCodeLabel => 'Code from the email';

  @override
  String cloudCodeWrong(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'You can try $count more times.',
      one: 'You can try once more.',
    );
    return 'That is not the code. $_temp0';
  }

  @override
  String get cloudCodeRanOut =>
      'The code has run out. Get a new one to carry on.';

  @override
  String get cloudCodeEnded =>
      'This code doesn’t count any more. Get a new one to carry on.';

  @override
  String get cloudCodeFailed =>
      'AuthPass couldn’t check the code. Check your connection and try again.';

  @override
  String get cloudCodeNothing =>
      'Nothing there? Have a look into the spam folder, too. And is the address right, letter by letter?';

  @override
  String get cloudCodeSentAgain =>
      'Sent again, with the same code. It can take a few minutes to arrive.';

  @override
  String get cloudCodeSentNew =>
      'Sent, with a new code. The one before doesn’t count any more.';

  @override
  String get cloudCodeNoEmail => 'I can’t open my email';

  @override
  String get cloudNoEmailTitle => 'You can’t open your email?';

  @override
  String get cloudNoEmailLead =>
      'AuthPass has no other way to tell that it is you. But maybe one of these helps:';

  @override
  String get cloudNoEmailPaperTitle => 'Did you write something down?';

  @override
  String get cloudNoEmailPaper =>
      'Maybe the way into your email is on paper at home.';

  @override
  String get cloudNoEmailDeviceTitle => 'Is AuthPass still on another device?';

  @override
  String get cloudNoEmailDevice =>
      'Your vault still opens there. Save it somewhere else. Maybe you can also change the address of your account there, in the settings.';

  @override
  String get cloudNoEmailProviderTitle => 'Can you get your email back?';

  @override
  String get cloudNoEmailProvider =>
      'Ask whoever runs it. Then come back here.';

  @override
  String get cloudLinkWorking => 'Signing in…';

  @override
  String get cloudLinkSignedIn => 'You are signed in';

  @override
  String cloudLinkSignedInAs(String email) {
    return 'To AuthPass Cloud as $email.';
  }

  @override
  String get cloudLinkOpenVault => 'Open your vault';

  @override
  String get cloudLinkUsed => 'You are signed in already';

  @override
  String get cloudLinkOlderTitle => 'This is an older email';

  @override
  String get cloudLinkOlder => 'Use the newest one.';

  @override
  String get cloudLinkEndedTitle => 'This link doesn’t count any more';

  @override
  String get cloudLinkEnded =>
      'Links and codes work once, and only for 10 minutes.';

  @override
  String get cloudLinkNewEmail => 'Get a new email';

  @override
  String get cloudLinkFailedTitle => 'That didn’t work';

  @override
  String get cloudLinkFailed => 'Check your connection and try again.';

  @override
  String cloudLinkUnknownTitle(String device) {
    String _temp0 = intl.Intl.selectLogic(
      device,
      {
        'phone': 'Nobody asked to sign in on this phone',
        'other': 'Nobody asked to sign in on this computer',
      },
    );
    return '$_temp0';
  }

  @override
  String get cloudLinkUnknown =>
      'If you asked on another device, type this code there:';

  @override
  String get cloudLinkUnknownWarning =>
      'You didn’t ask at all? Then close this. Never pass the code on, also not to somebody who says they are from AuthPass.';

  @override
  String cloudEmailSuggest(String email) {
    return 'Did you mean $email?';
  }

  @override
  String get cloudEmailSuggestYes => 'Yes, use that';

  @override
  String get cloudEmailSuggestNo => 'No, mine is right';

  @override
  String get cloudEmailNotWanted =>
      'Somebody asked AuthPass Cloud not to write to this address. The link in the email where they did that takes it back.';

  @override
  String get cloudEmailPrivacy => 'How AuthPass Cloud handles your data';

  @override
  String get cloudEmailAbout => 'What is AuthPass Cloud?';

  @override
  String get cloudTooManyTitle => 'No email can go out right now';

  @override
  String get cloudTooManyLead => 'There were too many today.';

  @override
  String cloudTooManyAgain(String day, String time) {
    String _temp0 = intl.Intl.selectLogic(
      day,
      {
        'today': 'Try again at $time.',
        'tomorrow': 'Try again tomorrow at $time.',
        'other': 'Try again tomorrow.',
      },
    );
    return '$_temp0';
  }

  @override
  String cloudTooManyLogins(String device) {
    String _temp0 = intl.Intl.selectLogic(
      device,
      {
        'phone': 'Your logins on this phone still open.',
        'other': 'Your logins on this computer still open.',
      },
    );
    return '$_temp0';
  }

  @override
  String get cloudVaultsLoading => 'Looking for your vaults';

  @override
  String cloudVaultsTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Which vault?',
      one: 'Your vault',
    );
    return '$_temp0';
  }

  @override
  String cloudVaultChangedToday(String time) {
    return 'Changed today, $time';
  }

  @override
  String get cloudVaultChangedYesterday => 'Changed yesterday';

  @override
  String cloudVaultChangedOn(String date) {
    return 'Changed on $date';
  }

  @override
  String get cloudVaultsNoneTitle => 'There is no vault here';

  @override
  String cloudVaultsNone(String email) {
    return 'AuthPass Cloud has nothing for $email. Is the address right?';
  }

  @override
  String get cloudVaultsNoneUnknown =>
      'AuthPass Cloud has nothing for your email address. Is it the right one?';

  @override
  String get cloudVaultsOtherAddress => 'Use another address';

  @override
  String get cloudVaultsCreate => 'Create a vault here';

  @override
  String get cloudVaultsShared => 'Open a shared vault';

  @override
  String get cloudVaultsManage => 'Share or delete vaults';

  @override
  String get cloudVaultsFailed =>
      'AuthPass Cloud doesn’t answer the way it should. Try again in a few minutes.';

  @override
  String get cloudAccountSignIn => 'Sign in';

  @override
  String get cloudAccountSignedIn => 'Signed in';

  @override
  String get cloudAccountAbout =>
      'Keep your vault in AuthPass Cloud and open it on all your devices. You also get mail addresses for websites.';

  @override
  String get cloudAccountEnded =>
      'You are not signed in any more. Sign in again to see your account.';

  @override
  String get cloudAccountNoVault => 'No vault in AuthPass Cloud';

  @override
  String get cloudAccountVaultsFailed => 'Your vaults didn’t load';

  @override
  String get cloudAccountAttachments => 'Attachments';

  @override
  String cloudAccountAddresses(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count mail addresses',
      one: '1 mail address',
      zero: 'No mail address yet',
    );
    return '$_temp0';
  }

  @override
  String cloudAccountNewMail(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count new mails',
      one: '1 new mail',
    );
    return '$_temp0';
  }

  @override
  String get cloudDevicesTitle => 'Devices';

  @override
  String get cloudDevicesOnlyThis => 'Only this one';

  @override
  String cloudDevicesOthers(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'This one and $count others',
      one: 'This one and 1 other',
    );
    return '$_temp0';
  }

  @override
  String get cloudDevicesThisAndOlder => 'This one and older sign-ins';

  @override
  String cloudDevicesOthersAndOlder(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'This one, $count others and older sign-ins',
      one: 'This one, 1 other and older sign-ins',
    );
    return '$_temp0';
  }

  @override
  String get cloudDevicesAbout =>
      'They are signed in to your account. Choose one to sign it out.';

  @override
  String cloudDeviceName(String system) {
    String _temp0 = intl.Intl.selectLogic(
      system,
      {
        'android': 'Android device',
        'ios': 'iPhone or iPad',
        'macos': 'Mac',
        'windows': 'Windows computer',
        'linux': 'Linux computer',
        'web': 'Web browser',
        'other': 'Unknown device',
      },
    );
    return '$_temp0';
  }

  @override
  String cloudDeviceThis(String device) {
    return '$device, this one';
  }

  @override
  String cloudDeviceSince(String date) {
    return 'Signed in on $date';
  }

  @override
  String get cloudDeviceUsedToday => 'Used today';

  @override
  String get cloudDeviceUsedYesterday => 'Used yesterday';

  @override
  String cloudDeviceUsedOn(String date) {
    return 'Last used on $date';
  }

  @override
  String get cloudDeviceSignOutTitle => 'Sign out this device?';

  @override
  String get cloudDeviceLost =>
      'It was lost or stolen. Make it ask for the master password.';

  @override
  String get cloudDeviceLostText =>
      'This works as soon as it is online, with AuthPass 2.0 or later.';

  @override
  String get cloudDeviceLostDone =>
      'Signed out. Once it is online, it asks for the master password.';

  @override
  String get cloudLostTitle => 'This device was reported as lost';

  @override
  String get cloudLostText =>
      'Somebody who is signed in to your AuthPass Cloud account did that on another device. This one is signed out now. Your vaults are still here. Open them with the master password.';

  @override
  String get cloudDeviceSignOutText =>
      'The vaults and the mail in AuthPass Cloud can’t be reached from there any more. A copy of a vault can stay there, encrypted.';

  @override
  String get cloudDevicesUnused =>
      'A device you don’t use for 180 days is signed out by itself. A copy of a vault can stay there, encrypted.';

  @override
  String cloudDevicesSignedOut(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count signed out',
      one: 'Signed out',
    );
    return '$_temp0';
  }

  @override
  String get cloudDevicesSignOutFailed =>
      'Signing out didn’t work. Please try again.';

  @override
  String get cloudDevicesFailed => 'Your devices could not be loaded';

  @override
  String cloudDevicesOlder(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count older sign-ins',
      one: '1 older sign-in',
    );
    return '$_temp0';
  }

  @override
  String get cloudDevicesOlderText =>
      'Not used since AuthPass Cloud lists devices';

  @override
  String get cloudDevicesOlderSignOutTitle => 'Sign out older sign-ins?';

  @override
  String get cloudDevicesOlderSignOutText =>
      'They are from before AuthPass Cloud listed devices. If you still have a device you haven’t used lately, it can be one of them. Then sign in there again.';

  @override
  String get cloudDevicesSignOutOthers => 'Sign out all others';

  @override
  String get cloudDevicesSignOutOthersTitle => 'Sign out all others?';

  @override
  String get cloudDevicesSignOutOthersText =>
      'Only this device stays signed in. On the others, you sign in again with an email.';

  @override
  String get cloudAddressTitle => 'Change the address';

  @override
  String cloudAddressNow(String address) {
    return 'Now it is $address. Your vaults and mail addresses stay.';
  }

  @override
  String get cloudAddressNew => 'New address';

  @override
  String get cloudAddressSendText => 'Both addresses get an email with a code.';

  @override
  String get cloudAddressSend => 'Send the codes';

  @override
  String get cloudAddressCodesSent =>
      'Look into both mailboxes, and type the codes here.';

  @override
  String cloudAccountCodeFrom(String address) {
    return 'Code from $address';
  }

  @override
  String get cloudAccountCodeSentAgain =>
      'Sent. It can take a few minutes to arrive.';

  @override
  String get cloudAddressLost => 'I can’t open the old one';

  @override
  String get cloudAddressCanOpen => 'I can open the old one';

  @override
  String cloudAddressWithout(String address) {
    return 'Then AuthPass waits for 3 days. We write to $address, and until then it can be stopped from there and from each of your devices.';
  }

  @override
  String get cloudAddressWithoutCode =>
      'This device can’t do that, as it signed in with an old link. Save the vault somewhere else and start a new account.';

  @override
  String get cloudAddressChangeLater => 'Change it in 3 days';

  @override
  String cloudAddressInUse(String address) {
    return '$address has an account of its own already. Take another address.';
  }

  @override
  String get cloudAddressFailed =>
      'That didn’t work. Check your connection and try again.';

  @override
  String get cloudAddressOwn =>
      'This address is from AuthPass Cloud itself. To read its mail you would have to be signed in already. Take another one.';

  @override
  String get cloudAddressSame => 'This is the address you have now.';

  @override
  String get cloudAddressOwnNow =>
      'The address of your account is from AuthPass Cloud itself. To read the code for signing in, you would have to be signed in already. Take another address, before you lose this device.';

  @override
  String cloudAddressChanged(String address) {
    return 'Your address is now $address. If you wrote down the old one, change it there, too.';
  }

  @override
  String cloudAddressWaits(String date) {
    return 'The address changes on $date';
  }

  @override
  String cloudAddressWaitsWhy(String address) {
    return 'You couldn’t open the old one, so AuthPass waits for 3 days. We wrote to $address.';
  }

  @override
  String get cloudAccountWaitsStop =>
      'Until then it can be stopped from there, and from each of your devices.';

  @override
  String cloudAddressNewIs(String address) {
    return 'New address: $address';
  }

  @override
  String get cloudAddressKeep => 'Don’t change it';

  @override
  String cloudAddressKept(String address) {
    return 'The address stays $address.';
  }

  @override
  String cloudAddressTooLate(String address) {
    return 'It was too late. The address of your account is $address now.';
  }

  @override
  String get cloudAddressKeepFailed =>
      'That didn’t work, so the address still changes. Check your connection and try again.';

  @override
  String cloudAddressNotice(String date, String address) {
    return 'The address of your AuthPass Cloud account changes on $date, to $address.';
  }

  @override
  String get cloudAccountAskedHere => 'Asked for on this device.';

  @override
  String cloudAccountAskedOn(String system) {
    String _temp0 = intl.Intl.selectLogic(
      system,
      {
        'android': 'Asked for on an Android device.',
        'ios': 'Asked for on an iPhone or iPad.',
        'macos': 'Asked for on a Mac.',
        'windows': 'Asked for on a Windows computer.',
        'linux': 'Asked for on a Linux computer.',
        'web': 'Asked for in a web browser.',
        'other': 'Asked for on another device.',
      },
    );
    return '$_temp0';
  }

  @override
  String get cloudAccountWasIt => 'Wasn’t that you?';

  @override
  String get cloudAccountStop => 'Stop it';

  @override
  String get cloudAccountWasMe => 'That was me';

  @override
  String get cloudAccountLookAtDevices =>
      'Look at your devices, too, and sign out any you don’t know.';

  @override
  String get cloudAccountFailed => 'Your account could not be loaded';

  @override
  String get cloudAccountDelete => 'Delete the account';

  @override
  String get cloudAccountDeleteHow => 'On a page in your browser';

  @override
  String get cloudDeleteGoes => 'This goes away';

  @override
  String get cloudDeleteStays => 'This stays';

  @override
  String get cloudDeleteAccount => 'Your account at AuthPass Cloud';

  @override
  String cloudDeleteVaults(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count vaults in AuthPass Cloud, also for the people you share them with',
      one: '1 vault in AuthPass Cloud, also for the people you share it with',
    );
    return '$_temp0';
  }

  @override
  String cloudDeleteAttachments(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count attachments in AuthPass Cloud. Save those you need somewhere else.',
      one:
          '1 attachment in AuthPass Cloud. Save it somewhere else if you need it.',
    );
    return '$_temp0';
  }

  @override
  String cloudDeleteMail(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count mail addresses and their mail',
      one: '1 mail address and its mail',
    );
    return '$_temp0';
  }

  @override
  String cloudDeleteLogins(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count of your logins use a mail address which goes away. Change those first.',
      one:
          '1 of your logins uses a mail address which goes away. Change it first.',
    );
    return '$_temp0';
  }

  @override
  String cloudDeleteCopy(String name, String device) {
    String _temp0 = intl.Intl.selectLogic(
      device,
      {
        'phone': 'phone',
        'other': 'computer',
      },
    );
    return 'The copy of “$name” on this $_temp0. It still opens.';
  }

  @override
  String cloudDeleteOnlyThere(String device, String name) {
    String _temp0 = intl.Intl.selectLogic(
      device,
      {
        'phone': 'phone',
        'other': 'computer',
      },
    );
    return '“$name” isn’t on this $_temp0';
  }

  @override
  String cloudDeleteOlder(String name, String device) {
    String _temp0 = intl.Intl.selectLogic(
      device,
      {
        'phone': 'phone',
        'other': 'computer',
      },
    );
    return 'The copy of “$name” on this $_temp0 is older';
  }

  @override
  String get cloudDeleteOlderWhy =>
      'The vault was changed since. To keep the changes, open it first.';

  @override
  String get cloudDeleteOpenIt => 'To keep it, open it first.';

  @override
  String cloudDeleteSave(String name) {
    return 'Save “$name” somewhere else';
  }

  @override
  String get cloudDeleteSaveWhy =>
      'Otherwise you can’t save changes to it any more.';

  @override
  String cloudDeleteSendText(String address) {
    return 'AuthPass sends a code to $address, to be sure that it is you.';
  }

  @override
  String get cloudDeleteSend => 'Send the code';

  @override
  String get cloudDeleteAgain =>
      'For 7 days after that you can sign in and take the account back. All your devices are signed out.';

  @override
  String get cloudDeleteCanOpen => 'I can open my email';

  @override
  String cloudDeleteWithout(String address) {
    return 'Then AuthPass waits for 3 days, and writes to $address. Until then it can be stopped from that email and from each of your devices. After that you can’t take it back without that email.';
  }

  @override
  String get cloudDeleteWithoutCode =>
      'This device can’t do that without the code from the email, as it signed in with an old link.';

  @override
  String get cloudDeleteLater => 'Delete it in 3 days';

  @override
  String get cloudDeletedTitle => 'Your account is deleted';

  @override
  String cloudDeletedText(String date) {
    return 'On $date it is erased. Before that day you can sign in and take it back.';
  }

  @override
  String cloudDeleteWaits(String date) {
    return 'The account closes on $date';
  }

  @override
  String cloudDeleteWaitsWhy(String address) {
    return 'You couldn’t open your email, so AuthPass waits for 3 days. We wrote to $address.';
  }

  @override
  String get cloudDeleteWaitsStop =>
      'Until then it can be stopped from your email, and from each of your devices.';

  @override
  String get cloudDeleteWaitsAfter =>
      'After that you can’t take it back without that email.';

  @override
  String get cloudDeleteKeep => 'Keep the account';

  @override
  String get cloudDeleteKept => 'Your account stays.';

  @override
  String get cloudDeleteKeepFailed =>
      'That didn’t work, so the account still closes. Check your connection and try again.';

  @override
  String get cloudDeleteKeepLate =>
      'It was probably too late. Sign in again to take the account back.';

  @override
  String cloudDeleteNotice(String date) {
    return 'Your AuthPass Cloud account closes on $date, with its vaults and mail addresses.';
  }

  @override
  String get cloudBackTitle => 'This account is deleted';

  @override
  String get cloudBackGoneTitle => 'Something changed meanwhile';

  @override
  String cloudBackText(String date) {
    return 'On $date it is erased. Before that day you can have it back.';
  }

  @override
  String cloudBackVaults(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count vaults',
      one: '1 vault',
    );
    return '$_temp0';
  }

  @override
  String get cloudBackTake => 'Take it back';

  @override
  String get cloudBackLeave => 'Leave it deleted';

  @override
  String get cloudBackErase => 'Erase it now';

  @override
  String get cloudBackEraseTitle => 'Erase the account for good?';

  @override
  String get cloudBackEraseText =>
      'Nobody can bring back its vaults and mail addresses then.';

  @override
  String get cloudBackErased => 'The account is erased';

  @override
  String get cloudBackErasedText =>
      'You can start again with the same address.';

  @override
  String get cloudBackStart => 'Start again';

  @override
  String get cloudBackGone =>
      'This account isn’t deleted any more, or it was erased already. Sign in again to see which.';

  @override
  String get placeSaving => 'Your vault is on its way';

  @override
  String get placeSavingLead => 'You can leave this page. Saving goes on.';

  @override
  String placeExistsTitle(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'There are already vaults here',
      one: 'There is already a vault here',
    );
    return '$_temp0';
  }

  @override
  String placeExistsLead(int count, String email) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$email has these vaults in AuthPass Cloud.',
      one: '$email has a vault in AuthPass Cloud.',
    );
    return '$_temp0';
  }

  @override
  String placeExistsLeadUnknown(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Your account has these vaults in AuthPass Cloud.',
      one: 'Your account has a vault in AuthPass Cloud.',
    );
    return '$_temp0';
  }

  @override
  String get placeExistsOpen => 'Open that vault';

  @override
  String placeExistsKeep(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Save the new one, too',
      one: 'Keep both',
    );
    return '$_temp0';
  }

  @override
  String placeExistsStays(String device) {
    String _temp0 = intl.Intl.selectLogic(
      device,
      {
        'phone':
            'If you open a vault from there, the new one stays only on this phone.',
        'other':
            'If you open a vault from there, the new one stays only on this computer.',
      },
    );
    return '$_temp0';
  }

  @override
  String placeExistsNewName(int count, String name) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'If you save the new one, too, it is called “$name”.',
      one: 'If you keep both, the new one is called “$name”.',
    );
    return '$_temp0';
  }

  @override
  String get placeExistsMessage =>
      'There is already a vault in AuthPass Cloud. Your new one isn’t saved there yet.';

  @override
  String get placeFailedMessage =>
      'Your vault couldn’t be saved in a second place. It is still here, and nothing is lost.';

  @override
  String get placeShow => 'Show';

  @override
  String get placeFailedTitle => 'That didn’t work';

  @override
  String get placeFailedText =>
      'Your vault is still here, and nothing is lost. Check your connection and try again.';

  @override
  String get placeTryAgain => 'Try again';

  @override
  String placeSavedTitle(String place) {
    return 'Your vault is in $place, too';
  }

  @override
  String placeSavedCloud(String open) {
    return 'On a new device, install AuthPass, choose “$open” and sign in with your email address. After that you need your master password.';
  }

  @override
  String placeSavedOther(String open) {
    return 'On a new device, install AuthPass, choose “$open” and sign in there. After that you need your master password.';
  }

  @override
  String get placeCompleteTitle => 'Your key is complete';

  @override
  String placeCompleteLead(String place) {
    return 'You know your master password, your first login is saved, and the vault is in $place, too.';
  }

  @override
  String placeOldTitle(String device) {
    String _temp0 = intl.Intl.selectLogic(
      device,
      {
        'phone': 'There is an old copy on this phone.',
        'other': 'There is an old copy on this computer.',
      },
    );
    return '$_temp0';
  }

  @override
  String get placeOldText =>
      'AuthPass doesn’t use it any more, so later changes are not in it.';

  @override
  String get placeOldRemove => 'Delete the old copy';

  @override
  String get placeOldRemoved => 'The old copy is deleted.';

  @override
  String placeOldFailed(String place) {
    return 'AuthPass couldn’t check that the vault in $place is complete, so the old copy is still there.';
  }

  @override
  String get placeDone => 'Done';

  @override
  String get paperTitle => 'For your drawer at home';

  @override
  String get paperLead =>
      'Write this on any piece of paper, with your master password. It is your way back if you ever forget the password.';

  @override
  String get paperPrintedLead =>
      'Now write your master password on the sheet with a pen. AuthPass doesn’t print it.';

  @override
  String get paperHeading => 'My AuthPass vault';

  @override
  String get paperVault => 'Vault';

  @override
  String get paperWhere => 'Where it is';

  @override
  String get paperAccount => 'Account, and how to get into it';

  @override
  String get paperPassword => 'Master password';

  @override
  String get practiseTitle => 'Do you still know your master password?';

  @override
  String get practiseLead =>
      'Typing it now and then is how it sticks. Your vault is open already, so nothing can go wrong.';

  @override
  String get practiseCheck => 'Check it';

  @override
  String get practiseLater => 'Not today';

  @override
  String get practiseForgot => 'I don’t know it any more';

  @override
  String get practiseStop => 'Don’t ask again';

  @override
  String get practiseWrong =>
      'That isn’t it. Try again, or choose a new one below while your vault is open.';

  @override
  String get practiseWrongPaper => 'That isn’t it. You also have it on paper.';

  @override
  String practiseRight(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: 'Right. AuthPass asks again in $days days.',
      one: 'Right. AuthPass asks again tomorrow.',
    );
    return '$_temp0';
  }

  @override
  String get practiseRightWeek => 'Right. AuthPass asks again in a week.';

  @override
  String get practiseRightMonth => 'Right. AuthPass asks again in a month.';

  @override
  String get practiseStopped =>
      'You can turn this on again in the settings, under “Getting set up”.';

  @override
  String get practisePart => 'In your head';

  @override
  String get practiseNever => 'AuthPass doesn’t ask for your master password.';

  @override
  String get practiseSoon =>
      'AuthPass asks for your master password the next time you open the vault.';

  @override
  String practiseNext(String date) {
    return 'AuthPass asks for your master password again after $date.';
  }

  @override
  String paperHowTo(String open) {
    return 'How to open it: install AuthPass and choose “$open”.';
  }

  @override
  String get paperPrint => 'Print it instead';

  @override
  String get paperPrintHint =>
      'To print, choose “Print” in the list which opens, or send the sheet to a computer.';

  @override
  String get paperByHand => 'I wrote it down';

  @override
  String get paperFilledIn => 'The password is on it';

  @override
  String get paperPrintAgain => 'Print again';

  @override
  String get paperFailed =>
      'The sheet couldn’t be printed. You can copy it by hand.';

  @override
  String get oldPasswordTitle => 'The old password still exists';

  @override
  String get oldPasswordPaper =>
      'It is still on paper at home. Replace it with the new one.';

  @override
  String get oldPasswordCopies =>
      'Copies of the vault from before still open with the old password.';

  @override
  String get setupPlaceAction => 'Choose a place';

  @override
  String get emptyVaultLogins => 'Your logins will be here.';

  @override
  String get createVaultName => 'Name';

  @override
  String get createVaultRepeat => 'Repeat it';

  @override
  String get createVaultRepeatSemantics => 'Repeat the master password';

  @override
  String get createVaultMismatch => 'The two passwords are not the same.';

  @override
  String get createVaultAction => 'Create vault';

  @override
  String get masterPasswordLabel => 'Master password';

  @override
  String get passwordStrengthHint => 'At least 12 characters';

  @override
  String get passwordStrengthWeak => 'Weak';

  @override
  String get passwordStrengthFair => 'Fair';

  @override
  String get passwordStrengthGood => 'Good';

  @override
  String get passwordStrengthStrong => 'Strong';

  @override
  String get weakPasswordTitle => 'Use a weak password?';

  @override
  String get weakPasswordBody =>
      'Somebody who gets hold of your vault could guess it. Several random words are stronger, and easy to remember.';

  @override
  String get weakPasswordChange => 'Choose another';

  @override
  String get weakPasswordUse => 'Use it anyway';

  @override
  String get unlockVaultAction => 'Unlock';

  @override
  String get unlockWrongPassword =>
      'That is not the right password. Nothing was cleared, check it and try again.';

  @override
  String get unlockWrongPasswordOrKeyFile =>
      'The password or the key file is not right. Nothing was cleared, check both and try again.';

  @override
  String get unlockCopyPassword =>
      'This is the copy on this device. If you changed the master password somewhere else, the copy still has the old one.';

  @override
  String unlockCopySignIn(String storage) {
    return 'Sign in to $storage';
  }

  @override
  String get unlockOtherVault => 'Choose another vault';

  @override
  String get keyFileLabel => 'Key file';

  @override
  String get keyFileNone => 'None, tap to add';

  @override
  String get keyFileRemove => 'Remove the key file';

  @override
  String get quickUnlockTitle => 'Type it less often';

  @override
  String get quickUnlockBiometric => 'Unlock with fingerprint or face';

  @override
  String get quickUnlockTouchId => 'Unlock with Touch ID';

  @override
  String get quickUnlockComputer => 'Unlock without the master password';

  @override
  String get quickUnlockHint => 'Your master password still works.';

  @override
  String get quickUnlockComputerHint =>
      'This computer keeps it safe. Your master password still works.';

  @override
  String get quickUnlockNotNow => 'Not now';

  @override
  String get lockedTitle => 'AuthPass is locked';

  @override
  String windowsPasskeySignIn(String site) {
    return 'Sign in to $site';
  }

  @override
  String windowsPasskeyCreate(String site) {
    return 'Create a passkey for $site';
  }

  @override
  String windowsPasskeyOpen(String site) {
    return '$site asks for a passkey. Open your vault to continue.';
  }

  @override
  String get windowsPasskeyWait => 'Waiting for Windows Hello …';

  @override
  String get windowsPasskeyCheckFailed =>
      'Windows Hello couldn’t check who you are. Try again.';

  @override
  String get windowsPasskeysAbout =>
      'Use the passkeys from your vaults in browsers and apps, and save new ones in AuthPass.';

  @override
  String get windowsPasskeysOff =>
      'Windows doesn’t use passkeys from AuthPass.';

  @override
  String get windowsPasskeysWaiting =>
      'One step is left: turn on AuthPass in the settings of Windows.';

  @override
  String get windowsPasskeysOn =>
      'Windows can sign in with passkeys from your vaults and save new ones.';

  @override
  String get windowsPasskeysUnknown =>
      'Windows doesn’t say whether it uses passkeys from AuthPass.';

  @override
  String get windowsPasskeysList =>
      'Windows keeps a list of the websites and account names of your passkeys, so it can offer them while your vaults are locked. Other programs on this computer can read it. It never contains the passkeys themselves. You can leave out a vault on its page.';

  @override
  String get windowsPasskeysRefused =>
      'Windows didn’t accept AuthPass for passkeys. Install the latest updates of Windows and try again.';

  @override
  String get windowsPasskeysSettings => 'Open Windows settings';

  @override
  String get windowsPasskeysVault =>
      'Windows can offer the passkeys of this vault and save new ones in it.';
}

/// The translations for Chinese, as used in Taiwan (`zh_TW`).
class AppLocalizationsZhTw extends AppLocalizationsZh {
  AppLocalizationsZhTw() : super('zh_TW');

  @override
  String get fieldUserName => '帳號名稱';

  @override
  String get fieldPassword => '密碼';

  @override
  String get fieldWebsite => '網站';

  @override
  String get fieldTitle => '顯示標題';

  @override
  String get fieldTotp => '單次密碼（OTP，依時間變化）';

  @override
  String get english => '英文';

  @override
  String get german => '德文';

  @override
  String get russian => '俄文';

  @override
  String get ukrainian => '烏克蘭文';

  @override
  String get lithuanian => '立陶宛文';

  @override
  String get french => '法文';

  @override
  String get spanish => '西班牙文';

  @override
  String get indonesian => '印尼文';

  @override
  String get turkish => '土耳其文';

  @override
  String get hebrew => '希伯來文';

  @override
  String get italian => '義大利文';

  @override
  String get chineseSimplified => '簡體中文';

  @override
  String get chineseTraditional => '正體中文';

  @override
  String get portugueseBrazilian => '葡萄牙文（巴西）';

  @override
  String get slovak => '斯洛伐克語';

  @override
  String get dutch => '荷蘭語';

  @override
  String get createNewFile => '建立新密碼檔';

  @override
  String get openFile => '開啟檔案';

  @override
  String get quickUnlockingFiles => '快速解鎖…';

  @override
  String openFileProgress(Object fileName, Object current, Object totalCount) {
    return '$fileName';
  }

  @override
  String get createNewKeepass => 'KeePass 新手嗎？\n建立新的檔案資料庫';

  @override
  String get noFilesHaveBeenOpenYet => '尚未開啟任何檔案。';

  @override
  String get preferenceLanguage => '語言設定';

  @override
  String get preferenceTextScaleFactor => '文字尺寸';

  @override
  String get preferenceVisualDensity => '行距';

  @override
  String get preferenceTheme => '佈景主題';

  @override
  String get preferenceThemeLight => '淺色';

  @override
  String get preferenceThemeDark => '深色';

  @override
  String get preferenceSystemDefault => '系統預設';

  @override
  String get preferenceDefault => '預設值';

  @override
  String get lockAllFiles => '鎖定所有開啟中的檔案';

  @override
  String get preferenceAllowScreenshots => '允許在 App 畫面截圖';

  @override
  String get enableAutofillSuggestionBanner => '您可以啟用自動填充來填寫其他應用程序中的字段！';

  @override
  String get dismissAutofillSuggestionBannerButton => '關閉';

  @override
  String get enableAutofillSuggestionBannerButton => '啟用！';

  @override
  String get preferenceTitle => '偏好設定';

  @override
  String get preferencesSearchFields => '自定義搜索字段';

  @override
  String get preferencesSearchFieldPromptTitle => '搜索字段';

  @override
  String get aboutAppName => 'AuthPass';

  @override
  String get aboutLinkFeedback => '歡迎指教！';

  @override
  String get aboutLinkVisitWebsite => '記得上我們的網站';

  @override
  String get aboutLinkGitHub => '還有開源專案';

  @override
  String aboutLogFile(String logFilePath) {
    return '記錄檔： $logFilePath';
  }

  @override
  String get aboutLinkContributors => '顯示貢獻者';

  @override
  String get unableToLaunchUrlTitle => '無法開啟 URL';

  @override
  String unableToLaunchUrlDescription(Object url, Object openError) {
    return '無法開啟 $url： $openError';
  }

  @override
  String get unableToLaunchUrlNoHandler => '沒有適合開啟該 URL 的軟體';

  @override
  String launchedUrl(Object url) {
    return '開啟的 URL：$url';
  }

  @override
  String get menuItemGeneratePassword => '產生密碼';

  @override
  String get menuItemPreferences => '偏好設定';

  @override
  String get menuItemOpenAnotherFile => '開啟其他檔案';

  @override
  String get menuItemCheckForUpdates => '檢查更新';

  @override
  String get menuItemSupport => '發送日誌';

  @override
  String get menuItemSupportSubtitle => '通過電子郵件發送日誌';

  @override
  String get menuItemForum => '支援論壇';

  @override
  String get menuItemForumSubtitle => '報告問題並獲得幫助';

  @override
  String get menuItemHelp => '說明';

  @override
  String get menuItemHelpSubtitle => '開啟說明文件';

  @override
  String get menuItemAbout => '關於';

  @override
  String get actionOpenUrl => '開啟 URL';

  @override
  String get passwordPlainText => '顯示密碼';

  @override
  String get generatorPassword => '密碼';

  @override
  String get generatePassword => '產生密碼';

  @override
  String get doneButtonLabel => '完成';

  @override
  String get characterSetLowerCase => '小寫英文（a-z）';

  @override
  String get characterSetUpperCase => '大寫英文（A-Z）';

  @override
  String get characterSetNumeric => '數字（0-9）';

  @override
  String get characterSetUmlauts => '變音字母（ä）';

  @override
  String get characterSetSpecial => '特殊字元（@%+）';

  @override
  String get length => '字數';

  @override
  String get customLength => '自訂字數';

  @override
  String savedFiles(int numFiles, Object files) {
    final intl.NumberFormat numFilesNumberFormat =
        intl.NumberFormat.compactLong(
          locale: localeName,
        );
    final String numFilesString = numFilesNumberFormat.format(numFiles);

    String _temp0 = intl.Intl.pluralLogic(
      numFiles,
      locale: localeName,
      other: '已儲存 $numFilesString 個檔案： $files',
    );
    return '$_temp0';
  }

  @override
  String get lockFiles => '鎖住檔案';

  @override
  String get searchHint => '搜尋';

  @override
  String get searchButtonLabel => '搜尋';

  @override
  String get clear => '清除篩選條件';

  @override
  String get autofillFilterPrefix => '篩選：';

  @override
  String get autofillPrompt => '選擇密碼以填入';

  @override
  String get copiedToClipboard => '複製到剪貼簿。';

  @override
  String get noTitle => '（無顯示標題）';

  @override
  String get noUsername => '（無帳號名稱）';

  @override
  String get swipeCopyPassword => '複製密碼';

  @override
  String get swipeCopyUsername => '複製帳號';

  @override
  String get copyUsernameNotExists => '此條目沒有定義用戶名。';

  @override
  String get copyPasswordNotExists => '此條目沒有定義密碼。';

  @override
  String get doneCopiedPassword => '已將密碼複製到剪貼簿。';

  @override
  String get doneCopiedUsername => '已將帳號複製到剪貼簿。';

  @override
  String get doneCopiedField => '已複製。';

  @override
  String copiedFieldToClipboard(Object fieldName) {
    return '$fieldName 已被複製';
  }

  @override
  String copiedFieldEmpty(Object fieldName) {
    return '$fieldName 為空。';
  }

  @override
  String get emptyPasswordVaultPlaceholder => '目前資料庫中沒有任何密碼。';

  @override
  String get emptyPasswordVaultButtonLabel => '記下第一組密碼';

  @override
  String get loading => '正在加載';

  @override
  String get loadingFile => '檔案讀取中 …';

  @override
  String get internalFile => '內部檔案';

  @override
  String get internalFileSubtitle => '先前以 AuthPass 建立的資料庫';

  @override
  String get filePicker => '選擇檔案';

  @override
  String get filePickerSubtitle => '自本機開啟檔案。';

  @override
  String get masterPasswordInputLabel => '密碼';

  @override
  String get masterPasswordEmptyValidator => '請輸入密碼。';

  @override
  String get masterPasswordIncorrectValidator => '密碼錯誤';

  @override
  String get useKeyFile => '使用金鑰檔';

  @override
  String get close => '關閉';

  @override
  String get addNewPassword => '新增密碼';

  @override
  String get errorOpenFileAlreadyOpenTitle => '這個檔案早已開啟了';

  @override
  String errorOpenFileAlreadyOpenBody(
    Object databaseName,
    Object openFileSource,
    Object newFileSource,
  ) {
    return '您選的資料庫 $databaseName 早已自$openFileSource 開啟（您正試圖從$newFileSource 再度開啟）';
  }

  @override
  String get loadFromUrl => '從網址下載';

  @override
  String get loadFromUrlEnterUrl => '輸入網址';

  @override
  String get loadFromUrlErrorEnterFullUrl => '請輸入以 http:// 或 https:// 開頭的完整網址';

  @override
  String get loadFromUrlErrorInvalidUrl => '請輸入有效網址。';

  @override
  String get linuxAppArmorWarning =>
      'AuthPass 需要與 Secret Service 通信以存儲雲存儲憑據的權限。\n請運行以下命令：';

  @override
  String get cancel => '取消';

  @override
  String get errorLoadFileFromSourceTitle => '打開文件時出錯。';

  @override
  String errorLoadFileFromSourceBody(Object source, Object error) {
    return '無法打開 $source\n$error';
  }

  @override
  String get errorUnlockFileTitle => '無法開啟檔案';

  @override
  String errorUnlockFileBody(Object error) {
    return '開啟檔案時發生不明錯誤：$error';
  }

  @override
  String get dialogContinue => '繼續';

  @override
  String get dialogSendErrorReport => '發送錯誤報告';

  @override
  String get dialogReportErrorForum => '在論壇/幫助中報告錯誤';

  @override
  String get editAction => '編輯';

  @override
  String get masterPasswordDescription => '主密碼用於安全地加密您的密碼數據庫。 請務必記住它，它無法被恢復。';

  @override
  String get unsavedChangesWarningTitle => '未保存的更改';

  @override
  String get unsavedChangesWarningBody => '仍有未保存的更改。 是否要放棄更改？';

  @override
  String get unsavedChangesDiscardActionLabel => '放棄更改';

  @override
  String get restoreFromRecycleBinAction => '恢復';

  @override
  String get deleteAction => '刪除';

  @override
  String get undoButtonLabel => '復原';

  @override
  String get saveButtonLabel => '儲存';

  @override
  String get webDavSettings => 'WebDAV設定';

  @override
  String get webDavUrlLabel => '網址';

  @override
  String get webDavUrlHelperText => 'WebDAV 服務的基礎 URL。';

  @override
  String get webDavUrlValidatorError => '請輸入網址';

  @override
  String get webDavUrlValidatorInvalidUrlError =>
      '請輸入以 http:// 或 https:// 開頭的有效網址';

  @override
  String get webDavAuthUser => '用戶名';

  @override
  String get webDavAuthPassword => '密碼';

  @override
  String get mergeSuccessDialogTitle => '成功合併密碼數據庫';

  @override
  String mergeSuccessDialogMessage(Object fileName, Object mergeSummary) {
    return '保存 $fileName 時檢測到衝突，它與遠程文件成功合併：\n\n$mergeSummary';
  }

  @override
  String get authPassCloudAuthEmailInvalid => '請輸入有效的電子郵件地址。';

  @override
  String get groupListAppBarTitle => '群組清單';

  @override
  String get clearQuickUnlock => '清除生物辨識資訊';

  @override
  String get clearQuickUnlockSubtitle => '不再記憶主密碼';

  @override
  String get unlock => '檔案解鎖';

  @override
  String get closePasswordFiles => '關閉密碼檔';

  @override
  String get clearQuickUnlockSuccess => '自生物驗證資料裡刪除存下的主密碼。';

  @override
  String get diacOptIn => '顯示本軟體的新知及問卷調查';

  @override
  String get diacOptInSubtitle => '啟用後，軟體偶爾會連線擷取最新消息資料';

  @override
  String get nameNewPasswordDatabase => '新資料庫名稱';

  @override
  String get validatorNameMissing => '請輸入新資料庫的名稱。';

  @override
  String get masterPasswordHelpText => '選擇安全的資料庫主密碼，並且確實記牢。';

  @override
  String get inputMasterPasswordText => '主密碼';

  @override
  String get masterPasswordMissingCreate => '請輸入安全、記得著的密碼。';

  @override
  String get databaseExistsError => '已有同名檔案';

  @override
  String databaseExistsErrorDescription(Object filePath) {
    return '建立資料庫 $filePath 時發生錯誤：已有同名檔案存在，請換個名字。';
  }

  @override
  String get databaseCreateDefaultName => 'PersonalPasswords';

  @override
  String get preferenceDynamicLoadIcons => '載入網站圖示';

  @override
  String preferenceDynamicLoadIconsSubtitle(Object urlFieldName) {
    return '將產生 HTTP 連線到 $urlFieldName 欄位指定的網站，以讀取網站圖示。';
  }

  @override
  String get entryInfoFile => '檔案：';

  @override
  String get entryInfoLastModified => '修改時間：';

  @override
  String sizeBytes(Object count) {
    return '$count 位元組';
  }

  @override
  String get entryAddAttachment => '新增附件';

  @override
  String get entryAttachmentSizeWarning => '附件會存入密碼資料庫檔案中，也可能大幅拉長存取密碼所需的時間。';

  @override
  String get iconPngSizeWarning => '自訂圖示會存入密碼資料庫檔案中，也可能大幅拉長存取密碼所需的時間。';

  @override
  String get notPngError => '您選擇的檔案並非 PNG 格式';

  @override
  String get entryAddField => '新增欄位';

  @override
  String get entryCustomField => '自訂欄位';

  @override
  String get entryCustomFieldTitle => '新增自訂的欄位';

  @override
  String get entryCustomFieldInputLabel => '輸入欄位名稱';

  @override
  String get swipeCopyField => '複製內容';

  @override
  String get fieldRename => '重新命名';

  @override
  String get fieldGeneratePassword => '產生密碼…';

  @override
  String get fieldProtect => '隱藏內容';

  @override
  String get fieldUnprotect => '不必隱藏內容';

  @override
  String get fieldPresent => '展示 QRCode';

  @override
  String get fieldGenerateEmail => '產生 Email';

  @override
  String get onboardingBackToOnboarding => '概覽';

  @override
  String get onboardingBackToOnboardingSubtitle => '重現新手引領畫面 😅️';

  @override
  String get backupButton => '存到雲端';

  @override
  String get dismissBackupButton => '關閉';

  @override
  String backupWarningMessage(Object databasename) {
    return '$databasename 中的密碼僅僅存在本機中！';
  }

  @override
  String get saveAs => '儲存到...';

  @override
  String get saving => '儲存中';

  @override
  String get cloudStorageLogInCaption => '您將被重定向到驗證 AuthPass 以訪問您的數據。';

  @override
  String get cloudStorageLogInCode => '輸入代碼';

  @override
  String launchUrlError(Object url) {
    return '無法啟動網址。請訪問$url';
  }

  @override
  String cloudStorageLogInActionLabel(Object cloudStorageName) {
    return '登錄到 $cloudStorageName';
  }

  @override
  String get cloudStorageAuthCodeLabel => '驗證碼';

  @override
  String get cloudStorageAuthErrorTitle => '驗證時出錯';

  @override
  String get cloudStorageSearchBoxLabel => '搜索查詢';

  @override
  String get errorWhileSavingTitle => '保存時出錯';

  @override
  String errorWhileSavingBody(Object errorMessage) {
    return '無法保存文件： $errorMessage';
  }

  @override
  String get databaseDoesNotSupportSaving =>
      '抱歉，此數據庫不支持保存。請打開一個本地數據庫文件。或使用“另存為”。';

  @override
  String get otpInvalidKeyTitle => '無效密鑰';

  @override
  String get otpInvalidKeyBody => '給定的輸入不是有效的 base32 TOTP 代碼。請驗證您的輸入。';

  @override
  String get otpPromptTitle => '基於時間的身份驗證';

  @override
  String get otpPromptHelperText => '請輸入基於時間的密鑰。';

  @override
  String get entryFieldProtected => '受保護的領域。點擊揭示。';

  @override
  String get entryFieldActionRevealField => '顯示受保護的字段';

  @override
  String get entryAttachmentOpenActionLabel => '打開';

  @override
  String get entryAttachmentShareActionLabel => '分享';

  @override
  String get entryAttachmentShareSubject => '附件';

  @override
  String get entryAttachmentSaveActionLabel => '保存到設備';

  @override
  String get entryAttachmentRemoveActionLabel => '移除';

  @override
  String entryAttachmentRemoveConfirm(Object attachmentLabel) {
    return '確定要刪除 $attachmentLabel 嗎？';
  }

  @override
  String get entryRenameFieldPromptTitle => '重命名字段';

  @override
  String get removerecentfile => '隱藏';

  @override
  String get entryRenameFieldPromptLabel => '輸入字段的新名稱';

  @override
  String get promptDialogPasteActionTooltip => '從剪貼板粘貼';

  @override
  String get promptDialogPasteHint => '提示：如果您需要粘貼，不妨嘗試左邊的按鈕 ;-)';

  @override
  String get genericErrorDialogTitle => '處理動作時出錯';

  @override
  String genericErrorDialogBody(Object errorMessage) {
    return '發生意外錯誤：$errorMessage';
  }

  @override
  String get saveAsEntryLocalFile => '本機檔案';

  @override
  String get shareCodeLoadingProgress => '檔案讀取中 …';

  @override
  String get shortcutCopyUsername => '複製帳號';

  @override
  String get shortcutCopyPassword => '複製密碼';

  @override
  String get shortcutGeneratePassword => '產生密碼';

  @override
  String get shortcutOpenUrl => '開啟 URL';

  @override
  String unexpectedError(String error) {
    return '不明錯誤：$error';
  }
}
