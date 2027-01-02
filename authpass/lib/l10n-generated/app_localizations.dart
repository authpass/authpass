// ignore_for_file: omit_local_variable_types,unused_local_variable
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show GlobalMaterialLocalizations;
import 'package:intl/intl.dart' as intl;

import 'app_localizations_ar.dart';
import 'app_localizations_de.dart';
import 'app_localizations_en.dart';
import 'app_localizations_es.dart';
import 'app_localizations_et.dart';
import 'app_localizations_fi.dart';
import 'app_localizations_fr.dart';
import 'app_localizations_he.dart';
import 'app_localizations_id.dart';
import 'app_localizations_it.dart';
import 'app_localizations_lt.dart';
import 'app_localizations_nl.dart';
import 'app_localizations_pa.dart';
import 'app_localizations_pl.dart';
import 'app_localizations_pt.dart';
import 'app_localizations_ru.dart';
import 'app_localizations_si.dart';
import 'app_localizations_sk.dart';
import 'app_localizations_tr.dart';
import 'app_localizations_uk.dart';
import 'app_localizations_zh.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n-generated/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegates.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        ...GlobalMaterialLocalizations.delegates,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('ar'),
    Locale('de'),
    Locale('es'),
    Locale('et'),
    Locale('fi'),
    Locale('fr'),
    Locale('he'),
    Locale('id'),
    Locale('it'),
    Locale('lt'),
    Locale('nl'),
    Locale('pa'),
    Locale('pl'),
    Locale('pt'),
    Locale('pt', 'BR'),
    Locale('ru'),
    Locale('si'),
    Locale('sk'),
    Locale('tr'),
    Locale('uk'),
    Locale('zh'),
    Locale('zh', 'TW'),
  ];

  /// Chrome autofill setup in AuthPass preferences for register
  ///
  /// In en, this message translates to:
  /// **'Register helper'**
  String get chromeRegister;

  /// Chrome autofill setup in AuthPass preferences for remove
  ///
  /// In en, this message translates to:
  /// **'Remove registration'**
  String get chromeRemove;

  /// Shown after repairing the connection of an already paired Chrome
  ///
  /// In en, this message translates to:
  /// **'Helper registered. You can use AuthPass in your browser again.'**
  String get chromeInstalled;

  /// Chrome autofill setup in AuthPass preferences for removed
  ///
  /// In en, this message translates to:
  /// **'Helper registration removed.'**
  String get chromeRemoved;

  /// Like chromeAskWindows, on Linux. The password is the one of the user account on the computer.
  ///
  /// In en, this message translates to:
  /// **'Ask for your password before filling in your browser'**
  String get chromeAskLinux;

  /// Like chromeResetWindows, on Linux. The keyring is where the desktop keeps passwords, for example GNOME Keyring or KWallet.
  ///
  /// In en, this message translates to:
  /// **'Check that your keyring is unlocked. Reset the pairing to connect again.'**
  String get chromeResetLinux;

  /// Like chromeHelloUnavailable, on Linux. Polkit is the name of the program which asks for the password.
  ///
  /// In en, this message translates to:
  /// **'AuthPass can’t ask for your password here. Install the polkit rule that comes with AuthPass, make sure that it asks for a password every time, and restart AuthPass to pair.'**
  String get chromePolkitUnavailable;

  /// Like chromeNotFoundWindows, on Linux. Snap and Flatpak are package formats.
  ///
  /// In en, this message translates to:
  /// **'Install the stable browser from its publisher’s Linux package. Snap and Flatpak aren’t supported.'**
  String get chromeNotFoundLinux;

  /// Like chromeRepairDetails, on Linux.
  ///
  /// In en, this message translates to:
  /// **'The registered helper is missing. Use this copy of AuthPass for all your profiles in this browser?'**
  String get chromeRepairDetailsLinux;

  /// Chrome autofill setup in AuthPass preferences for ask windows
  ///
  /// In en, this message translates to:
  /// **'Ask for Windows Hello before filling in your browser'**
  String get chromeAskWindows;

  /// Chrome autofill setup in AuthPass preferences for ask mac. The password is used only on a Mac with neither Touch ID nor a paired Watch.
  ///
  /// In en, this message translates to:
  /// **'Ask for Touch ID, Apple Watch or your Mac password before filling in your browser'**
  String get chromeAskMac;

  /// Chrome autofill setup in AuthPass preferences for between checks
  ///
  /// In en, this message translates to:
  /// **'Between checks, another program controlling this profile could request a fill.'**
  String get chromeBetweenChecks;

  /// Chrome autofill setup in AuthPass preferences for failed
  ///
  /// In en, this message translates to:
  /// **'Authentication failed or was cancelled.'**
  String get chromeFailed;

  /// Chrome autofill setup in AuthPass preferences for reopen
  ///
  /// In en, this message translates to:
  /// **'Reopen and save your paired vaults in AuthPass before unlocking browser access.'**
  String get chromeReopen;

  /// Chrome autofill setup in AuthPass preferences for pairing unavailable
  ///
  /// In en, this message translates to:
  /// **'Pairing unavailable'**
  String get chromePairingUnavailable;

  /// Chrome autofill setup in AuthPass preferences for reset windows
  ///
  /// In en, this message translates to:
  /// **'Check Windows Hello and your saved pairing. Reset the pairing to connect again.'**
  String get chromeResetWindows;

  /// Chrome autofill setup in AuthPass preferences for reset mac
  ///
  /// In en, this message translates to:
  /// **'Check Keychain access and Touch ID, Apple Watch or your Mac password. Reset the pairing to connect again.'**
  String get chromeResetMac;

  /// Chrome autofill setup in AuthPass preferences for reset
  ///
  /// In en, this message translates to:
  /// **'Reset pairing'**
  String get chromeReset;

  /// Chrome autofill setup in AuthPass preferences for disconnecting
  ///
  /// In en, this message translates to:
  /// **'Disconnecting browser…'**
  String get chromeDisconnecting;

  /// Chrome autofill setup in AuthPass preferences for connect
  ///
  /// In en, this message translates to:
  /// **'Connect a browser profile'**
  String get chromeConnect;

  /// Below the browser selector in the AutoFill settings. Only one browser profile can be paired at once.
  ///
  /// In en, this message translates to:
  /// **'You can pair one profile at a time.'**
  String get chromeConnectInfo;

  /// Title of the first of two steps to connect Chrome. Next to it is the button “Get the extension”
  ///
  /// In en, this message translates to:
  /// **'Add the AuthPass extension'**
  String get chromeAddExtension;

  /// First step in Settings for desktop builds with the Firefox helper. Firefox Add-ons is Mozilla’s official catalog.
  ///
  /// In en, this message translates to:
  /// **'Use the signed AuthPass add-on from Firefox Add-ons. Pin it to the toolbar before pairing.'**
  String get firefoxInstall;

  /// First Firefox registration on macOS. Keep the folder path and the Register helper button label in English.
  ///
  /// In en, this message translates to:
  /// **'Select ~/Library/Application Support/Mozilla/NativeMessagingHosts on your Mac. Create the Mozilla and NativeMessagingHosts folders if needed, then click Register helper.'**
  String get firefoxFolderDetails;

  /// Confirm replacing a stale Firefox native messaging registration without changing other browsers.
  ///
  /// In en, this message translates to:
  /// **'Replace the existing registration and use this copy of AuthPass for all your Firefox profiles?'**
  String get firefoxRepairDetails;

  /// Windows Store registration failure. Reinstalling the same version can leave an unverifiable Firefox registration.
  ///
  /// In en, this message translates to:
  /// **'AuthPass can’t verify the Firefox registration. If another copy manages it, remove the registration there first. If you reinstalled AuthPass, try pairing again after the next Microsoft Store update or contact support.'**
  String get firefoxStoreRegistrationBlocked;

  /// First step in the desktop preview. This Firefox is a section of Firefox’s debugging page.
  ///
  /// In en, this message translates to:
  /// **'In a test profile, open about:debugging, choose This Firefox and load the AuthPass preview manifest as a temporary add-on. Use only test vaults.'**
  String get firefoxPreviewInstall;

  /// How to fill after pairing Firefox. The field button needs optional site access.
  ///
  /// In en, this message translates to:
  /// **'Click AuthPass in the Firefox toolbar or in a login field on a site you’ve enabled.'**
  String get firefoxFill;

  /// Where to find Compare codes when waiting for a Firefox pairing.
  ///
  /// In en, this message translates to:
  /// **'Click AuthPass in the Firefox toolbar to open the pairing page.'**
  String get firefoxCompare;

  /// Explains the first step to connect Chrome, “Add the AuthPass extension to Chrome”
  ///
  /// In en, this message translates to:
  /// **'Use the Chrome Web Store for Chrome, Microsoft Edge or Brave.'**
  String get chromeAddExtensionInfo;

  /// Title of the second of two steps to connect Chrome. Next to it is the button “Pair Chrome”
  ///
  /// In en, this message translates to:
  /// **'Pair the browser with AuthPass'**
  String get chromePairStep;

  /// Explains the second step to connect Chrome, “Pair Chrome with AuthPass”. Both means Chrome and AuthPass
  ///
  /// In en, this message translates to:
  /// **'Compare the codes in AuthPass and the selected browser. Then choose which vaults to share.'**
  String get chromePairStepInfo;

  /// Note in the browser part of the AutoFill page on a Mac. There is no separate lock for the browser
  ///
  /// In en, this message translates to:
  /// **'Opening a vault in AuthPass also unlocks it for your browser. Locking AuthPass locks both.'**
  String get chromeFollowsLock;

  /// Below chromeAskMac on a Mac if “Never” is selected, which is what new pairings start with
  ///
  /// In en, this message translates to:
  /// **'While a vault is open, another program on this Mac could ask AuthPass for its passwords. Choose a check if you run programs which you don’t fully trust.'**
  String get chromeNeverMac;

  /// Note in the Chrome part of the AutoFill page. “Its button” is the one of AuthPass, in a login field or in Chrome’s toolbar. “After each start” means of AuthPass
  ///
  /// In en, this message translates to:
  /// **'Click AuthPass in the browser to start the app. Open a vault and unlock browser access after each start.'**
  String get chromeAfterStart;

  /// Link that opens the setup page for the AuthPass extension in Chrome
  ///
  /// In en, this message translates to:
  /// **'Get the extension'**
  String get chromeGetExtension;

  /// Chrome autofill setup in AuthPass preferences for hello unavailable
  ///
  /// In en, this message translates to:
  /// **'Windows Hello is unavailable. Set it up and restart AuthPass to pair.'**
  String get chromeHelloUnavailable;

  /// Chrome autofill setup in AuthPass preferences for touch unavailable
  ///
  /// In en, this message translates to:
  /// **'Set up Touch ID, Apple Watch or a Mac login password and restart AuthPass to pair.'**
  String get chromeTouchUnavailable;

  /// Chrome autofill setup in AuthPass preferences for open first
  ///
  /// In en, this message translates to:
  /// **'Open a vault in AuthPass first.'**
  String get chromeOpenFirst;

  /// Shown instead of chromeOpenFirst if databases are open, but AutoFill is turned off for all of them. The list is on the same page
  ///
  /// In en, this message translates to:
  /// **'Turn AutoFill on for a vault in the list first.'**
  String get chromeTurnOnFirst;

  /// Chrome autofill setup in AuthPass preferences for pair
  ///
  /// In en, this message translates to:
  /// **'Pair browser'**
  String get chromePair;

  /// Shown after nobody finished pairing Chrome within the time limit
  ///
  /// In en, this message translates to:
  /// **'Pairing took too long. Choose Pair browser to try again.'**
  String get chromePairingExpired;

  /// Title showing the browser selected for the paired profile.
  ///
  /// In en, this message translates to:
  /// **'{browser} paired'**
  String browserPaired(String browser);

  /// Chrome autofill setup in AuthPass preferences for field
  ///
  /// In en, this message translates to:
  /// **'Click AuthPass in the browser toolbar or in a login field on a site you’ve enabled.'**
  String get chromeField;

  /// Next to the button “Disconnect Chrome”
  ///
  /// In en, this message translates to:
  /// **'After disconnecting, your browser can’t use any vault until you pair it again.'**
  String get chromeDisconnectInfo;

  /// Desktop preference, and the title of the page it opens. The page is about filling in Chrome, and on a Mac also in Safari and other apps
  ///
  /// In en, this message translates to:
  /// **'AutoFill'**
  String get autofillPageTitle;

  /// Explanation under the preference “AutoFill” on a Mac that can’t connect Chrome
  ///
  /// In en, this message translates to:
  /// **'Fill logins in Safari and other apps.'**
  String get autofillPageMac;

  /// AutoFill settings subtitle on a Mac with both system AutoFill and Firefox support.
  ///
  /// In en, this message translates to:
  /// **'Fill logins in Safari, Chrome, Edge, Brave, Firefox and other apps.'**
  String get autofillPageMacBrowsers;

  /// AutoFill settings subtitle on desktops with Firefox support and no system AutoFill.
  ///
  /// In en, this message translates to:
  /// **'Fill logins in Chrome, Edge, Brave or Firefox.'**
  String get autofillPageBrowsers;

  /// Explanation under the preference “AutoFill” on a Mac
  ///
  /// In en, this message translates to:
  /// **'Fill logins in Safari, other apps, Chrome, Edge and Brave.'**
  String get autofillPageMacChrome;

  /// Explanation under the preference “AutoFill” on Windows
  ///
  /// In en, this message translates to:
  /// **'Fill logins in Chrome, Edge or Brave.'**
  String get autofillPageChrome;

  /// Title of a list on the AutoFill page. Each open database has a switch that turns AutoFill on or off for it, and below its name the places where it is used
  ///
  /// In en, this message translates to:
  /// **'Vaults'**
  String get autofillDatabases;

  /// Below the title “Databases” on the AutoFill page. Explains the switch next to each database
  ///
  /// In en, this message translates to:
  /// **'When you turn a vault off here, AutoFill doesn’t offer its entries anywhere.'**
  String get autofillDatabasesInfo;

  /// Below the name of a database on the AutoFill page, for example “Chrome · Not open in AuthPass” or “Safari and other apps · Ready”
  ///
  /// In en, this message translates to:
  /// **'{place} · {status}'**
  String autofillPlaceStatus(String place, String status);

  /// Title on the AutoFill page of a Mac, next to another one for Chrome. Also {place} in autofillPlaceStatus
  ///
  /// In en, this message translates to:
  /// **'Safari and other apps'**
  String get autofillPlaceSafari;

  /// Status of a database on the AutoFill page of a Mac: macOS does not use AuthPass for AutoFill. A button below the list turns it on
  ///
  /// In en, this message translates to:
  /// **'Turned off, see below'**
  String get autofillSystemOff;

  /// Status of a database on the AutoFill page of a Mac: it has the older format KDBX 3, which only works in Chrome
  ///
  /// In en, this message translates to:
  /// **'Needs KDBX 4. Upgrade it in the settings of the vault.'**
  String get autofillNeedsKdbx4;

  /// Status of a database on the AutoFill page: its entries can be filled there
  ///
  /// In en, this message translates to:
  /// **'Ready'**
  String get autofillReady;

  /// Status of a database on the AutoFill page: Chrome can’t use it until it is opened in AuthPass
  ///
  /// In en, this message translates to:
  /// **'Not open in AuthPass'**
  String get autofillClosed;

  /// Status of a database on the AutoFill page. The switch next to its name turns it on
  ///
  /// In en, this message translates to:
  /// **'AutoFill is turned off for this vault'**
  String get autofillDatabaseOff;

  /// Status of a database on the AutoFill page. It was paired with an older AuthPass, which did not remember the name
  ///
  /// In en, this message translates to:
  /// **'Not open in AuthPass. You’ll see its name once it’s open.'**
  String get chromeDatabaseNameless;

  /// Status of a database on the AutoFill page: Chrome can’t use it while it has unsaved changes
  ///
  /// In en, this message translates to:
  /// **'Save your changes in AuthPass first'**
  String get chromeDatabaseUnsaved;

  /// Status of a database on the AutoFill page: Chrome can’t use it, because AuthPass can’t check which file it is while signed out of the cloud storage
  ///
  /// In en, this message translates to:
  /// **'Sign in to its cloud storage in AuthPass first'**
  String get chromeDatabaseUnlocated;

  /// Status of a database on the AutoFill page: Chrome may not use it. The button “Add…” next to it changes that
  ///
  /// In en, this message translates to:
  /// **'Not allowed'**
  String get chromeDatabaseNotAllowed;

  /// Button next to a database: Chrome may not use it any more. The database itself stays as it is
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get chromeRemoveDatabase;

  /// What screen readers say for the button “Remove” next to a database
  ///
  /// In en, this message translates to:
  /// **'Remove {name}'**
  String chromeRemoveDatabaseNamed(String name);

  /// Button next to a database that is open: Chrome may use it, too. Asks for Touch ID or Windows Hello first
  ///
  /// In en, this message translates to:
  /// **'Add…'**
  String get chromeAddDatabase;

  /// What screen readers say for the button “Add…” next to a database
  ///
  /// In en, this message translates to:
  /// **'Add {name}'**
  String chromeAddDatabaseNamed(String name);

  /// Title of the question before removing the only database Chrome may use
  ///
  /// In en, this message translates to:
  /// **'Disconnect the browser?'**
  String get chromeRemoveLastTitle;

  /// Question before removing the only database Chrome may use. The buttons are “Cancel” and “Disconnect Chrome”
  ///
  /// In en, this message translates to:
  /// **'Your browser may use only “{name}”. If you remove it, AuthPass disconnects your browser. To use your browser again, you have to pair it again.'**
  String chromeRemoveLastDetails(String name);

  /// Chrome autofill setup in AuthPass preferences for waiting for storage
  ///
  /// In en, this message translates to:
  /// **'Waiting for your browser to save the pairing'**
  String get chromeWaitingForStorage;

  /// Chrome autofill setup in AuthPass preferences for storage hint
  ///
  /// In en, this message translates to:
  /// **'If your browser cannot save, cancel and try again.'**
  String get chromeStorageHint;

  /// Chrome autofill setup in AuthPass preferences for confirm pairing
  ///
  /// In en, this message translates to:
  /// **'Confirm pairing in AuthPass'**
  String get chromeConfirmPairing;

  /// Chrome autofill setup in AuthPass preferences for compare
  ///
  /// In en, this message translates to:
  /// **'Do the codes match?'**
  String get chromeCompare;

  /// Chrome autofill setup in AuthPass preferences for select databases
  ///
  /// In en, this message translates to:
  /// **'Choose the vaults this profile may use.'**
  String get chromeSelectDatabases;

  /// Shown while the button to confirm the pairing is disabled because no database is selected
  ///
  /// In en, this message translates to:
  /// **'Choose at least one vault.'**
  String get chromeSelectOne;

  /// Chrome autofill setup in AuthPass preferences for codes match
  ///
  /// In en, this message translates to:
  /// **'Codes match · Pair'**
  String get chromeCodesMatch;

  /// Chrome autofill setup in AuthPass preferences for waiting
  ///
  /// In en, this message translates to:
  /// **'Waiting for the browser'**
  String get chromeWaiting;

  /// Chrome autofill setup in AuthPass preferences for compare hint
  ///
  /// In en, this message translates to:
  /// **'Click Compare codes in your browser within 90 seconds.'**
  String get chromeCompareHint;

  /// Where to find the Compare codes button. AuthPass also opens a help page in Chrome. Options is an entry in Chrome’s own menu.
  ///
  /// In en, this message translates to:
  /// **'Can’t find it? Right-click the AuthPass icon in your browser’s toolbar and choose Options.'**
  String get chromeCompareFind;

  /// Shown on Windows if Chrome could not be started to continue the pairing
  ///
  /// In en, this message translates to:
  /// **'AuthPass couldn’t open this browser. Install its stable version for all Windows users.'**
  String get chromeNotFoundWindows;

  /// Shown when macOS cannot open the browser selected for pairing.
  ///
  /// In en, this message translates to:
  /// **'AuthPass couldn’t open this browser. Check that the stable version is installed on your Mac.'**
  String get browserNotFoundMac;

  /// Title of the dialog shown before the macOS folder picker opens
  ///
  /// In en, this message translates to:
  /// **'One click in the next window'**
  String get chromeFolderTitle;

  /// Explains the macOS folder picker. The button in the picker is always the English text Register helper.
  ///
  /// In en, this message translates to:
  /// **'Your Mac will show your browser’s NativeMessagingHosts folder. Don’t change anything, just click Register helper. You only do this once.'**
  String get chromeFolderDetails;

  /// Shown if another AuthPass copy registered the native messaging helper of a paired Chrome
  ///
  /// In en, this message translates to:
  /// **'Your browser is set up for another copy of AuthPass. To use this one, choose Register helper.'**
  String get chromeOtherCopy;

  /// Shown if another AuthPass copy registered the native messaging helper of a paired Chrome and only that copy can remove it
  ///
  /// In en, this message translates to:
  /// **'Another copy of AuthPass manages this browser. In that copy, disconnect the browser and choose Remove registration first.'**
  String get chromeOtherCopyBlocked;

  /// Shown if the native messaging helper of a paired Chrome is not registered
  ///
  /// In en, this message translates to:
  /// **'Your browser can’t reach AuthPass any more. Choose Register helper to fix this.'**
  String get chromeHelperMissing;

  /// Shown in the Chrome autofill settings if somebody installed the Chrome extension from a file instead of the Chrome Web Store and it is older than AuthPass expects. Below it is the button “Update the extension”
  ///
  /// In en, this message translates to:
  /// **'Your AuthPass extension in your browser is out of date. Your browser doesn’t update it, because it was installed by hand.'**
  String get chromeExtensionOutdated;

  /// Shown while AuthPass waits for Chrome, if an old version of the Chrome extension tried to pair. Below the message is the button “Update the extension”
  ///
  /// In en, this message translates to:
  /// **'This version of the AuthPass extension can’t pair with AuthPass any more. Update it in your browser, then start pairing again.'**
  String get chromeExtensionTooOld;

  /// Button that opens a web page explaining how to replace a Chrome extension that was installed by hand, or how to move to the version in the Chrome Web Store
  ///
  /// In en, this message translates to:
  /// **'Update the extension'**
  String get chromeUpdateExtension;

  /// Chrome autofill setup in AuthPass preferences for locked
  ///
  /// In en, this message translates to:
  /// **'Browser access locked'**
  String get chromeLocked;

  /// Chrome autofill setup in AuthPass preferences for opening
  ///
  /// In en, this message translates to:
  /// **'Opening vaults…'**
  String get chromeOpening;

  /// Chrome autofill setup in AuthPass preferences for unlock
  ///
  /// In en, this message translates to:
  /// **'Unlock'**
  String get chromeUnlock;

  /// Chrome account chooser after a site requests a login for lock
  ///
  /// In en, this message translates to:
  /// **'Lock browser access'**
  String get chromeLock;

  /// Chrome account chooser after a site requests a login for disconnect
  ///
  /// In en, this message translates to:
  /// **'Disconnect browser'**
  String get chromeDisconnect;

  /// Chrome account chooser after a site requests a login for finishing
  ///
  /// In en, this message translates to:
  /// **'Waiting for AuthPass to finish…'**
  String get chromeFinishing;

  /// Chrome account chooser: shown after choosing a one-time code, while AuthPass waits for the next one. The person can still cancel.
  ///
  /// In en, this message translates to:
  /// **'This code is about to expire. AuthPass fills in the next one in a few seconds.'**
  String get chromeNextCode;

  /// Chrome account chooser: shown above the list of all logins when none is saved for the website
  ///
  /// In en, this message translates to:
  /// **'No login is saved for this website. You can still choose another one.'**
  String get chromeNoLogins;

  /// Chrome account chooser: shown above the list of all logins with a one-time code when none of them is saved for the website
  ///
  /// In en, this message translates to:
  /// **'No one-time code is saved for this website. You can still choose another one.'**
  String get chromeNoCodeHere;

  /// Chrome account chooser: shown above an empty list when a website asks for a one-time code
  ///
  /// In en, this message translates to:
  /// **'None of the logins you share with your browser has a one-time code that AuthPass can fill in.'**
  String get chromeNoCodes;

  /// Chrome account chooser: last item below the logins saved for the website. Lists all logins this browser may use and starts a search.
  ///
  /// In en, this message translates to:
  /// **'Search all logins'**
  String get chromeSearch;

  /// Chrome account chooser: button to save a new login for the website
  ///
  /// In en, this message translates to:
  /// **'New login'**
  String get chromeNewLogin;

  /// Chrome account chooser: explanation above the user name and password fields
  ///
  /// In en, this message translates to:
  /// **'AuthPass saves this login for the website, then fills it in your browser.'**
  String get chromeNewLoginDetails;

  /// Chrome account chooser: button to save the new login and fill it in Chrome
  ///
  /// In en, this message translates to:
  /// **'Save and fill'**
  String get chromeSaveFill;

  /// Chrome account chooser: label of the list of databases to save the new login in
  ///
  /// In en, this message translates to:
  /// **'Save to'**
  String get chromeSaveTo;

  /// Chrome account chooser: shown after saving a new login or a remembered website failed
  ///
  /// In en, this message translates to:
  /// **'AuthPass couldn’t save the last change. Check the vault for sync problems or unsaved edits.'**
  String get chromeSaveFailed;

  /// Chrome autofill setup in AuthPass preferences: shown if a new login was saved, but the database also changed on another device. Chrome access is locked then and needs another approval.
  ///
  /// In en, this message translates to:
  /// **'The new login is saved, but not filled in, because browser access was locked meanwhile. Click AuthPass in your browser again to fill it in.'**
  String get chromeSavedOnly;

  /// Browser settings: like chromeSavedOnly, but for a login that was created for a sign-up form. The website was closed meanwhile, or Chrome access was locked.
  ///
  /// In en, this message translates to:
  /// **'The new login is saved, but the website didn’t get it. You can find it in AuthPass and copy its password.'**
  String get chromeSavedNotFilled;

  /// Title above the address of a website with a sign-up form in Chrome. Below it are the fields for the new login.
  ///
  /// In en, this message translates to:
  /// **'Save a new login'**
  String get chromeNewLoginFor;

  /// Below the username of a new login, if it comes from the website in Chrome and can’t be changed here. The person entered it there, or the website already knows it.
  ///
  /// In en, this message translates to:
  /// **'Taken from the page'**
  String get chromeNewLoginFromPage;

  /// Error below the password of a new login
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{This website needs at least 1 character.} other{This website needs at least {count} characters.}}'**
  String chromeNewLoginTooShort(int count);

  /// Error below the password of a new login
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{This website takes only 1 character.} other{This website takes at most {count} characters.}}'**
  String chromeNewLoginTooLong(int count);

  /// Below the username of a new login for a website in Chrome. Above the title of the login that is already saved, and the name of its vault.
  ///
  /// In en, this message translates to:
  /// **'AuthPass already has a login with this username for this website, so it doesn’t save another one. You can find it in AuthPass, to copy or change its password.'**
  String get chromeNewLoginExists;

  /// Instead of the fields for a new login for a sign-up form in Chrome
  ///
  /// In en, this message translates to:
  /// **'AuthPass can’t save a login in any vault that your browser can use. A vault may have unsaved changes or be read-only.'**
  String get chromeNewLoginNoVault;

  /// Chrome account chooser: warning before filling a login that is saved for a different website or for none
  ///
  /// In en, this message translates to:
  /// **'{username} isn’t saved for this website. Compare the addresses and only continue if you trust this one.'**
  String chromeElsewhere(String username);

  /// Chrome account chooser: label above the website the login is saved for
  ///
  /// In en, this message translates to:
  /// **'Saved for'**
  String get chromeSavedFor;

  /// Chrome account chooser: label above the address of the website asking for a login
  ///
  /// In en, this message translates to:
  /// **'This website'**
  String get chromeThisWebsite;

  /// Chrome account chooser: shown instead of an address if the login has none
  ///
  /// In en, this message translates to:
  /// **'No website'**
  String get chromeNoWebsite;

  /// Chrome account chooser: checkbox to add the website to the login
  ///
  /// In en, this message translates to:
  /// **'Remember this website for this login'**
  String get chromeRememberSite;

  /// Secondary action in the desktop browser chooser. Opens a review before adding a different website to the login.
  ///
  /// In en, this message translates to:
  /// **'Link this website…'**
  String get browserLinkWebsite;

  /// Title above the two website addresses. The login is the entry title or username.
  ///
  /// In en, this message translates to:
  /// **'Link this website to {login}?'**
  String browserLinkReview(String login);

  /// Above the saved address that stays in the login.
  ///
  /// In en, this message translates to:
  /// **'Keep original website'**
  String get browserLinkKeep;

  /// Above the address that will receive the login and be saved in the vault.
  ///
  /// In en, this message translates to:
  /// **'Add for this login'**
  String get browserLinkAdd;

  /// Phishing warning before linking a login to a different domain.
  ///
  /// In en, this message translates to:
  /// **'Only link if you know both websites use the same account. A fake sign-in page can steal your password.'**
  String get browserLinkWarning;

  /// Linking applies to the whole login even when only filling a username. Other clients can match a wider set of addresses.
  ///
  /// In en, this message translates to:
  /// **'Both sites will share one saved password, including future changes. AuthPass can offer the password and sign-in codes here without this warning. Other apps and devices using this vault may also suggest them on related sites or other ports.'**
  String get browserLinkEffect;

  /// Explains why the browser chooser always asks for authentication when linking.
  ///
  /// In en, this message translates to:
  /// **'Your device will ask you to verify again before filling and saving the link.'**
  String get browserLinkVerify;

  /// Confirms both filling now and saving a second website in the login.
  ///
  /// In en, this message translates to:
  /// **'Link and fill'**
  String get browserLinkFill;

  /// Why an embedded browser form only offers a one-time fill.
  ///
  /// In en, this message translates to:
  /// **'The embedded sign-in form receives your login. To link this website, open the sign-in page directly.'**
  String get browserLinkEmbedded;

  /// Why the chooser cannot add another website to the selected login right now.
  ///
  /// In en, this message translates to:
  /// **'You can fill once. To link this website, the vault must be writable and have no unsaved changes.'**
  String get browserLinkUnavailable;

  /// Message in AutoFill settings after linking. Both websites are shown as origins without paths or queries.
  ///
  /// In en, this message translates to:
  /// **'Added {website} to the login for {savedWebsite}. Undo removes the link for future visits. It can’t take back a login you already filled.'**
  String browserLinked(String website, String savedWebsite);

  /// Removes the additional website just saved in a login.
  ///
  /// In en, this message translates to:
  /// **'Undo link'**
  String get browserUndoLink;

  /// Reason shown by the system before undoing a website link.
  ///
  /// In en, this message translates to:
  /// **'remove {website} from this login'**
  String browserUndoLinkReason(String website);

  /// Chrome account chooser: button to fill the login and add the website to it
  ///
  /// In en, this message translates to:
  /// **'Fill and remember'**
  String get chromeFillRemember;

  /// Chrome account chooser: button to go back to the list of logins
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get chromeBackToLogins;

  /// Chrome account chooser after a site requests a login for once
  ///
  /// In en, this message translates to:
  /// **'Fill once'**
  String get chromeOnce;

  /// Device verification for a Chrome fill for every
  ///
  /// In en, this message translates to:
  /// **'Before every fill'**
  String get chromeEvery;

  /// Device verification for a Chrome fill for recent
  ///
  /// In en, this message translates to:
  /// **'Every 15 minutes'**
  String get chromeRecent;

  /// Device verification for a Chrome fill for never
  ///
  /// In en, this message translates to:
  /// **'Never'**
  String get chromeNever;

  /// Device verification for a Chrome fill for never warning
  ///
  /// In en, this message translates to:
  /// **'Any program running as you could then read passwords from the vaults this browser may fill from.'**
  String get chromeNeverWarning;

  /// Device verification for a Chrome fill for unlock reason
  ///
  /// In en, this message translates to:
  /// **'unlock access to the paired vaults for your browser'**
  String get chromeUnlockReason;

  /// What the system asks to confirm with Touch ID or Windows Hello, right after a click on AuthPass's button on a website. On a Mac it comes after 'AuthPass is trying to'.
  ///
  /// In en, this message translates to:
  /// **'unlock the paired vaults for {origin}'**
  String chromeUnlockForReason(String origin);

  /// Device verification for a Chrome fill for database
  ///
  /// In en, this message translates to:
  /// **'Vault'**
  String get chromeDatabase;

  /// Below the title “Chrome paired”. The list of databases on the same page shows why Chrome can’t use the other databases
  ///
  /// In en, this message translates to:
  /// **'{total, plural, =1{Your browser can use its vault.} other{Your browser can use {ready} of {total} vaults.}}'**
  String chromeUsing(int ready, int total);

  /// Below the title “Chrome access locked” if Chrome can’t use all of its databases now. The list of databases on the same page shows why. There are always at least two
  ///
  /// In en, this message translates to:
  /// **'{ready} of {total} vaults can be unlocked.'**
  String chromeUnlockSome(int ready, int total);

  /// Chrome autofill setup in AuthPass preferences for unlock for
  ///
  /// In en, this message translates to:
  /// **'Unlock to choose a login for {origin}'**
  String chromeUnlockFor(String origin);

  /// Shown instead of the unlock button. The list of databases on the same page shows for each one for example “Not open in AuthPass” or “Save your changes in AuthPass first”
  ///
  /// In en, this message translates to:
  /// **'{total, plural, =1{Your browser can’t use its vault right now. The list of vaults shows why.} other{Your browser can’t use any of its vaults right now. The list of vaults shows why.}}'**
  String chromeOpenPaired(int total);

  /// Shown while a database paired with Chrome is closed and a website asks for a login
  ///
  /// In en, this message translates to:
  /// **'Your browser is waiting for a login for {origin}. You’ll continue here afterwards.'**
  String chromeOpenPairedFor(String origin);

  /// Button that leads to the databases in AuthPass
  ///
  /// In en, this message translates to:
  /// **'Open vault'**
  String get chromeOpenDatabase;

  /// Title above the address of the website that asks for a username and password
  ///
  /// In en, this message translates to:
  /// **'Fill a login in your browser'**
  String get chromeFillBoth;

  /// Title above the address of the website that asks for a username
  ///
  /// In en, this message translates to:
  /// **'Fill a username in your browser'**
  String get chromeFillUser;

  /// Browser password chooser button for the account used on the preceding username page.
  ///
  /// In en, this message translates to:
  /// **'Continue with the same login'**
  String get chromeContinueLogin;

  /// Title above the address of the website that asks for a password
  ///
  /// In en, this message translates to:
  /// **'Fill a password in your browser'**
  String get chromeFillPassword;

  /// Title above the address of the website that asks for a one-time code, also known as TOTP or 2FA code
  ///
  /// In en, this message translates to:
  /// **'Fill a one-time code in your browser'**
  String get chromeFillCode;

  /// Below the address of the website that asks for a login, if its form is part of another page
  ///
  /// In en, this message translates to:
  /// **'Embedded in {page}'**
  String chromeFillEmbedded(String page);

  /// Chrome account chooser after a site requests a login for confirm related
  ///
  /// In en, this message translates to:
  /// **'Use {username} saved for {site} here?'**
  String chromeConfirmRelated(String username, String site);

  /// Chrome account chooser: question before filling a login into a form that a page embeds from another address of the same website. {site} is the address the login is saved for, {host} the address of the form.
  ///
  /// In en, this message translates to:
  /// **'{username} is saved for {site}, but {host} will get it. Only continue if you trust {host}.'**
  String chromeConfirmEmbedded(String username, String site, String host);

  /// Device verification for a Chrome fill for pair reason
  ///
  /// In en, this message translates to:
  /// **'pair your browser with {names}. Ask before filling: {frequency}.'**
  String chromePairReason(String names, String frequency);

  /// Device verification for a Chrome fill for turn off reason
  ///
  /// In en, this message translates to:
  /// **'turn off authentication for browser fills. {warning}'**
  String chromeTurnOffReason(String warning);

  /// Device verification for a Chrome fill for reduce reason
  ///
  /// In en, this message translates to:
  /// **'reduce authentication for your browser to “{frequency}”'**
  String chromeReduceReason(String frequency);

  /// Device verification for a Chrome fill for fill reason
  ///
  /// In en, this message translates to:
  /// **'fill a login on {origin}'**
  String chromeFillReason(String origin);

  /// Device verification before a login is filled in Chrome and the website is added to that login. Like chromeFillReason.
  ///
  /// In en, this message translates to:
  /// **'fill in and remember {origin}'**
  String chromeRememberReason(String origin);

  /// System verification for a browser login save, update or undo. The origin is a full HTTPS origin.
  ///
  /// In en, this message translates to:
  /// **'change saved logins for {origin}'**
  String browserWriteReason(String origin);

  /// Leave the browser save prompt and pick a login to replace the typed values.
  ///
  /// In en, this message translates to:
  /// **'Fill a saved login instead'**
  String get browserChooseInstead;

  /// Explanation above the exact matches for a password typed in a browser.
  ///
  /// In en, this message translates to:
  /// **'Replace the password with the one from this page? You can undo this here if the website rejects it.'**
  String get browserCheckUpdate;

  /// Change-password form without an exact matching login in a paired vault.
  ///
  /// In en, this message translates to:
  /// **'No matching login to update for this exact website. Check the account and open the correct vault.'**
  String get browserChangeMissing;

  /// Device verification before a new login for a website in Chrome is saved. Like chromeFillReason.
  ///
  /// In en, this message translates to:
  /// **'save a new login for {origin}'**
  String chromeSaveReason(String origin);

  /// Device verification before filling a one-time code in Chrome, like chromeFillReason
  ///
  /// In en, this message translates to:
  /// **'fill a one-time code on {origin}'**
  String chromeFillCodeReason(String origin);

  /// Reason in the Windows Hello prompt before a passkey is used for a website in Chrome. Like chromeFillReason.
  ///
  /// In en, this message translates to:
  /// **'sign in to {site} with a passkey'**
  String chromePasskeyReason(String site);

  /// Title above the address of the website that asks for a passkey in Chrome
  ///
  /// In en, this message translates to:
  /// **'Sign in with a passkey'**
  String get chromePasskeyAsks;

  /// Below the address of the website that asks for a passkey, if the passkey belongs to its parent domain, such as example.com for login.example.com
  ///
  /// In en, this message translates to:
  /// **'Asks for a passkey of {domain}'**
  String chromePasskeyFor(String domain);

  /// A website in Chrome asks for a passkey. Above the buttons chromePasskeyUse and chromePasskeyOther. Must not say whether AuthPass has a passkey for the website.
  ///
  /// In en, this message translates to:
  /// **'Do you want to use a passkey from AuthPass? Another one can be in your browser, on your phone or on a security key.'**
  String get chromePasskeyOffer;

  /// Button to sign in to a website in Chrome with a passkey from AuthPass
  ///
  /// In en, this message translates to:
  /// **'Use AuthPass'**
  String get chromePasskeyUse;

  /// Button to sign in to a website in Chrome with a passkey that is not in AuthPass. Chrome asks for it then.
  ///
  /// In en, this message translates to:
  /// **'Use another passkey'**
  String get chromePasskeyOther;

  /// Button in the window that asks for a passkey. AuthPass does not ask on this website any more, and Chrome handles its passkeys.
  ///
  /// In en, this message translates to:
  /// **'Always use the browser on this website'**
  String get chromePasskeyAlways;

  /// Above the list of passkeys for the website in Chrome
  ///
  /// In en, this message translates to:
  /// **'Which passkey do you want to use?'**
  String get chromePasskeyChoose;

  /// Instead of the list of passkeys for the website in Chrome, if there is none
  ///
  /// In en, this message translates to:
  /// **'AuthPass has no passkey for this website in the vaults that your browser can use.'**
  String get chromePasskeyNone;

  /// In the list of passkeys for a website in Chrome, if the passkey was created on another address of the same domain
  ///
  /// In en, this message translates to:
  /// **'Created on {site}'**
  String chromePasskeyCreatedOn(String site);

  /// Warning before a passkey is used on another address of the same domain. Above chromePasskeyBelongsTo and chromeThisWebsite.
  ///
  /// In en, this message translates to:
  /// **'The passkey of {username} wasn’t created on this website. Compare the addresses and only continue if you trust this one.'**
  String chromePasskeyLook(String username);

  /// Label above the address where a passkey was created, or the domain it belongs to
  ///
  /// In en, this message translates to:
  /// **'Passkey of'**
  String get chromePasskeyBelongsTo;

  /// Button to use a passkey on another address of the same domain, after chromePasskeyLook
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get chromePasskeySignIn;

  /// Reason in the Windows Hello prompt before a passkey is created for a website in Chrome. Like chromePasskeyReason.
  ///
  /// In en, this message translates to:
  /// **'create a passkey for {site}'**
  String chromePasskeyCreateReason(String site);

  /// Title above the address of the website in Chrome that wants to create a passkey, and button to continue with that
  ///
  /// In en, this message translates to:
  /// **'Create a passkey'**
  String get chromePasskeyCreate;

  /// A website in Chrome wants to create a passkey for this account. Above the buttons chromePasskeyUse and chromePasskeyCreateOther.
  ///
  /// In en, this message translates to:
  /// **'Do you want to save a passkey for {username} in AuthPass? You can also save it in your browser, on your phone or on a security key.'**
  String chromePasskeyCreateOffer(String username);

  /// Button to create a passkey for a website in Chrome outside of AuthPass. Chrome asks for the place then.
  ///
  /// In en, this message translates to:
  /// **'Save it somewhere else'**
  String get chromePasskeyCreateOther;

  /// Warning before a passkey is created for the parent domain of a website. Above chromePasskeyBelongsTo and chromeThisWebsite.
  ///
  /// In en, this message translates to:
  /// **'This passkey will work on every website of {domain}, not only on this one. Compare the addresses and only continue if you trust this website.'**
  String chromePasskeyCreateLook(String domain);

  /// Above the list of vaults for a new passkey
  ///
  /// In en, this message translates to:
  /// **'Which vault do you want to save the passkey in?'**
  String get chromePasskeyCreateVault;

  /// Instead of the list of vaults for a new passkey, if there is none
  ///
  /// In en, this message translates to:
  /// **'AuthPass can’t save a passkey in any vault that your browser can use. A vault may have unsaved changes or be read-only.'**
  String get chromePasskeyCreateNoVault;

  /// While a new passkey is saved, which can take a while with a cloud storage
  ///
  /// In en, this message translates to:
  /// **'Saving the passkey. Stay on the website until this is done.'**
  String get chromePasskeyCreateSaving;

  /// Button to leave the window while a new passkey is still being saved. Saving continues.
  ///
  /// In en, this message translates to:
  /// **'Keep using AuthPass'**
  String get chromePasskeyCreateHide;

  /// Instead of a new passkey for a website in Chrome
  ///
  /// In en, this message translates to:
  /// **'AuthPass already has a passkey for this account. Use it to sign in, or remove it from its entry before you create a new one.'**
  String get chromePasskeyCreateExists;

  /// Instead of a new passkey for a website in Chrome. Above the button placeTryAgain.
  ///
  /// In en, this message translates to:
  /// **'AuthPass couldn’t save the passkey. Check your connection and that the vault has no unsaved changes.'**
  String get chromePasskeyCreateFailed;

  /// Browser settings: a new passkey was saved after the website in Chrome was closed or left
  ///
  /// In en, this message translates to:
  /// **'The new passkey is saved, but the website didn’t get it. Create it on the website again within ten minutes, and AuthPass uses the same one.'**
  String get chromePasskeySavedOnly;

  /// Reason in the Touch ID or Windows Hello prompt before one more database is added to the pairing. On Mac it follows 'AuthPass is trying to'.
  ///
  /// In en, this message translates to:
  /// **'let your browser also use {name}'**
  String chromeAddReason(String name);

  /// Paired database label with a short local identifier for closed
  ///
  /// In en, this message translates to:
  /// **'Closed vault · {id}'**
  String chromeClosed(String id);

  /// Saved site access for the paired Chrome profile
  ///
  /// In en, this message translates to:
  /// **'Fill logins on websites'**
  String get chromeOtherSites;

  /// Explains the switch that lets the paired Chrome profile ask for logins on websites
  ///
  /// In en, this message translates to:
  /// **'On by default. You check the website and choose each login in AuthPass. While this is off, your browser can’t fill logins on websites. Disconnecting your browser restores the default.'**
  String get chromeOtherSitesInfo;

  /// Error when updating the local Chrome native host
  ///
  /// In en, this message translates to:
  /// **'Could not register the helper. Check the installation and remove any previous registration from its original app.'**
  String get chromeRegistrationFailed;

  /// Chrome helper registration repair dialog title and confirmation button
  ///
  /// In en, this message translates to:
  /// **'Repair registration'**
  String get chromeRepair;

  /// Ask before replacing a missing Windows native messaging helper after moving AuthPass
  ///
  /// In en, this message translates to:
  /// **'The registered helper is missing. Use this copy of AuthPass for Chrome, Edge and Brave for this Windows user?'**
  String get chromeRepairDetails;

  /// Ask before replacing the native messaging helper of another AuthPass copy on macOS
  ///
  /// In en, this message translates to:
  /// **'Another copy of AuthPass is registered. Use this copy for all profiles of this browser on this Mac?'**
  String get chromeRepairDetailsMac;

  /// Displayed when the local Chrome bridge cannot start or stops
  ///
  /// In en, this message translates to:
  /// **'Browser autofill requires Windows x64 or an Apple Silicon Mac with macOS 15 or later. If your device is supported, restart AuthPass and try again.'**
  String get chromeUnavailable;

  /// Like chromeUnavailable, on Linux. The names are desktop environments.
  ///
  /// In en, this message translates to:
  /// **'Browser autofill couldn’t start. If AuthPass is already open in another window, use that one. Browser autofill also needs a desktop that tells AuthPass when the screen is locked, such as GNOME, KDE Plasma, Cinnamon, MATE or Xfce. If you use one of them, restart AuthPass and try again.'**
  String get chromeUnavailableLinux;

  /// Switch back from Chrome settings to the open AuthPass workspace
  ///
  /// In en, this message translates to:
  /// **'Back to AuthPass'**
  String get chromeBack;

  /// Preference for sending app statistics to AuthPass
  ///
  /// In en, this message translates to:
  /// **'Share usage statistics'**
  String get shareUsageStatistics;

  /// Describes which data the optional app analytics include and exclude
  ///
  /// In en, this message translates to:
  /// **'Matomo counts installations, setup steps, storage choices, AutoFill settings, browser pairing, fills, saves, passkey use and errors. Browser requests include the extension version when known. Reports include a random ID saved here, app version and build, distribution, release track, OS version, processor architecture, device type, manufacturer and model family when known. On Linux they include the distribution and desktop. Vault contents, file names, sites, account details and error messages stay private. Turning this off stops reports and deletes the local ID.'**
  String get shareUsageStatisticsDetails;

  /// The analytics switch could not be saved to local storage
  ///
  /// In en, this message translates to:
  /// **'Could not save your choice. Statistics are off for this session. Please try again.'**
  String get usagePreferenceSaveFailed;

  /// No description provided for @fieldUserName.
  ///
  /// In en, this message translates to:
  /// **'User'**
  String get fieldUserName;

  /// No description provided for @fieldPassword.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get fieldPassword;

  /// No description provided for @fieldWebsite.
  ///
  /// In en, this message translates to:
  /// **'Website'**
  String get fieldWebsite;

  /// No description provided for @fieldTitle.
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get fieldTitle;

  /// Label of the field for a longer text in an entry.
  ///
  /// In en, this message translates to:
  /// **'Notes'**
  String get fieldNotes;

  /// Label for fields of TOTP (Time based one time passwords)
  ///
  /// In en, this message translates to:
  /// **'One Time Password (Time Based)'**
  String get fieldTotp;

  /// language switcher subtitle
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get english;

  /// language switcher subtitle
  ///
  /// In en, this message translates to:
  /// **'German'**
  String get german;

  /// language switcher subtitle
  ///
  /// In en, this message translates to:
  /// **'Russian'**
  String get russian;

  /// language switcher subtitle
  ///
  /// In en, this message translates to:
  /// **'Ukrainian'**
  String get ukrainian;

  /// language switcher subtitle
  ///
  /// In en, this message translates to:
  /// **'Lithuanian'**
  String get lithuanian;

  /// language switcher subtitle
  ///
  /// In en, this message translates to:
  /// **'French'**
  String get french;

  /// language switcher subtitle
  ///
  /// In en, this message translates to:
  /// **'Spanish'**
  String get spanish;

  /// language switcher subtitle
  ///
  /// In en, this message translates to:
  /// **'Indonesian'**
  String get indonesian;

  /// Language switcher subtitle
  ///
  /// In en, this message translates to:
  /// **'Turkish'**
  String get turkish;

  /// Language switcher subtitle
  ///
  /// In en, this message translates to:
  /// **'Hebrew'**
  String get hebrew;

  /// Language switcher subtitle
  ///
  /// In en, this message translates to:
  /// **'italian'**
  String get italian;

  /// Language switcher subtitle
  ///
  /// In en, this message translates to:
  /// **'Chinese Simplified'**
  String get chineseSimplified;

  /// Language switcher subtitle
  ///
  /// In en, this message translates to:
  /// **'Chinese Traditional'**
  String get chineseTraditional;

  /// Language switcher subtitle
  ///
  /// In en, this message translates to:
  /// **'Portuguese, Brazilian'**
  String get portugueseBrazilian;

  /// Language switcher subtitle
  ///
  /// In en, this message translates to:
  /// **'Slovak'**
  String get slovak;

  /// Language switcher subtitle
  ///
  /// In en, this message translates to:
  /// **'Dutch'**
  String get dutch;

  /// button on select file screen to create a new password database.
  ///
  /// In en, this message translates to:
  /// **'Create New Vault'**
  String get createNewFile;

  /// Displayed as placeholder in password list when no file is open.
  ///
  /// In en, this message translates to:
  /// **'Open Vault'**
  String get openFile;

  /// Status shown while we are loading files and trying to unlock them.
  ///
  /// In en, this message translates to:
  /// **'Quick unlocking vaults …'**
  String get quickUnlockingFiles;

  /// The vault opened, but the user cancelled saving its credentials. An earlier Quick Unlock enrollment may still work.
  ///
  /// In en, this message translates to:
  /// **'Quick Unlock setup was cancelled.'**
  String get quickUnlockSetupCanceled;

  /// The vault was opened or saved, but the device's biometric key store failed to save its credentials.
  ///
  /// In en, this message translates to:
  /// **'Could not save your password for Quick Unlock. You will need to enter it next time.'**
  String get quickUnlockSetupFailed;

  /// Progress shown while files are loaded during quick unlock.
  ///
  /// In en, this message translates to:
  /// **'Opening {fileName} … ({current} / {totalCount})'**
  String openFileProgress(Object fileName, Object current, Object totalCount);

  /// deprecated
  ///
  /// In en, this message translates to:
  /// **'New to AuthPass?\nCreate a vault'**
  String get createNewKeepass;

  /// No description provided for @noFilesHaveBeenOpenYet.
  ///
  /// In en, this message translates to:
  /// **'No vaults have been opened yet.'**
  String get noFilesHaveBeenOpenYet;

  /// No description provided for @preferenceLanguage.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get preferenceLanguage;

  /// Setting: how large all texts are, for example 125%
  ///
  /// In en, this message translates to:
  /// **'Text size'**
  String get preferenceTextScaleFactor;

  /// Setting: how much room the rows of a list and the buttons take
  ///
  /// In en, this message translates to:
  /// **'Row size'**
  String get preferenceVisualDensity;

  /// Value of the setting “Row size”: little room between rows
  ///
  /// In en, this message translates to:
  /// **'Compact'**
  String get preferenceRowsCompact;

  /// Value of the setting “Row size”
  ///
  /// In en, this message translates to:
  /// **'Normal'**
  String get preferenceRowsNormal;

  /// Value of the setting “Row size”: a lot of room between rows
  ///
  /// In en, this message translates to:
  /// **'Spacious'**
  String get preferenceRowsSpacious;

  /// No description provided for @preferenceTheme.
  ///
  /// In en, this message translates to:
  /// **'Theme'**
  String get preferenceTheme;

  /// No description provided for @preferenceThemeLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get preferenceThemeLight;

  /// No description provided for @preferenceThemeDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get preferenceThemeDark;

  /// No description provided for @preferenceSystemDefault.
  ///
  /// In en, this message translates to:
  /// **'System Default'**
  String get preferenceSystemDefault;

  /// No description provided for @preferenceDefault.
  ///
  /// In en, this message translates to:
  /// **'Default'**
  String get preferenceDefault;

  /// No description provided for @lockAllFiles.
  ///
  /// In en, this message translates to:
  /// **'Lock all open vaults'**
  String get lockAllFiles;

  /// Preference on Android and the Mac for the idle time before locking open vaults.
  ///
  /// In en, this message translates to:
  /// **'Lock AuthPass after inactivity'**
  String get idleLockTitle;

  /// Explains idleLockTitle on a Mac. “Your browser” is Chrome, Edge or Firefox with the extension of AuthPass.
  ///
  /// In en, this message translates to:
  /// **'The time starts when nobody uses the keyboard or mouse, in any app. AuthPass also locks when your Mac goes to sleep or locks its screen. Your browser can only use vaults while they are open.'**
  String get macIdleLockHelp;

  /// On the lock screen of a Mac, below “AuthPass is locked”. Says why it locked by itself.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Nobody used this Mac for 1 minute.} other{Nobody used this Mac for {count} minutes.}} You can change this time in the settings under “Security and privacy”.'**
  String autoLockedIdle(int count);

  /// Explains the Android inactivity timer and screen-off rule.
  ///
  /// In en, this message translates to:
  /// **'Time away from AuthPass counts. Turning off the screen always locks your vaults.'**
  String get idleLockHelp;

  /// Android preference limiting autofill after switching apps or filling once.
  ///
  /// In en, this message translates to:
  /// **'Reuse unlocked vaults for autofill'**
  String get reuseTitle;

  /// Explains the fixed autofill window and its interaction with app locking.
  ///
  /// In en, this message translates to:
  /// **'The time starts when you leave AuthPass or fill after unlocking. Locking ends reuse. Immediate locking always asks for an unlock.'**
  String get reuseHelp;

  /// Lock as soon as the Android app goes into the background.
  ///
  /// In en, this message translates to:
  /// **'Immediately on leaving AuthPass'**
  String get lockImmediately;

  /// Disable automatic locking for inactivity.
  ///
  /// In en, this message translates to:
  /// **'Never'**
  String get lockNever;

  /// Disable reuse of an unlocked session across Android autofill requests.
  ///
  /// In en, this message translates to:
  /// **'Ask every time'**
  String get reuseDisabled;

  /// Android autofill can use an unlocked vault for as long as AuthPass stays unlocked. The default.
  ///
  /// In en, this message translates to:
  /// **'Until AuthPass locks'**
  String get reuseUntilLock;

  /// Short Android autofill reuse duration.
  ///
  /// In en, this message translates to:
  /// **'30 seconds'**
  String get timeoutHalfMinute;

  /// Time until AuthPass locks by itself on Android and a Mac, and autofill reuse time on Android, in minutes.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 minute} other{{count} minutes}}'**
  String timeoutMinutes(int count);

  /// AutoFill page on a Mac, below autofillPlaceSafari, while macOS does not use AuthPass for AutoFill.
  ///
  /// In en, this message translates to:
  /// **'Off. Needs Touch ID, and vaults in the format KDBX 4.'**
  String get macAutofillOff;

  /// AutoFill page on a Mac, below autofillPlaceSafari, while macOS uses AuthPass for AutoFill. The copies also stay when AuthPass is locked.
  ///
  /// In en, this message translates to:
  /// **'On, even after you quit AuthPass. For that, AuthPass keeps an encrypted copy of each open vault until you close the vault. Needs KDBX 4.'**
  String get macAutofillOn;

  /// Button next to macAutofillOff. macOS then asks whether AuthPass may fill passwords.
  ///
  /// In en, this message translates to:
  /// **'Turn on'**
  String get macAutofillTurnOn;

  /// Button next to macAutofillOn. Opens the macOS app of that name, where AutoFill can be turned off. Use its name in your language.
  ///
  /// In en, this message translates to:
  /// **'System Settings'**
  String get macAutofillSystemSettings;

  /// macOS preference. Its values are 'Ask every time' (reuseDisabled), 30 seconds, 1 minute and 5 minutes.
  ///
  /// In en, this message translates to:
  /// **'Ask for Touch ID again after'**
  String get macAutofillReuseTitle;

  /// Explains macAutofillReuseTitle, below its choices.
  ///
  /// In en, this message translates to:
  /// **'The time starts when you use Touch ID to fill a password. It ends early if you lock AuthPass, close a vault or lock your Mac.'**
  String get macAutofillReuseHelp;

  /// Shown with macAutofillReuseHelp. Use the names macOS has for these settings in your language.
  ///
  /// In en, this message translates to:
  /// **'Safari may still ask for Touch ID itself. To change that, open System Settings › Touch ID & Password and look for “Use Touch ID for autofilling passwords”.'**
  String get macAutofillSafariHelp;

  /// macOS AutoFill window, shown over Safari and other apps. Title above the list of entries. {site} is the website or app which asks for a password.
  ///
  /// In en, this message translates to:
  /// **'Passwords for {site}'**
  String macAutofillWindowPasswordsFor(String site);

  /// macOS AutoFill window, shown over Safari and other apps. Title above the list of entries if macOS does not say which app asks.
  ///
  /// In en, this message translates to:
  /// **'Passwords'**
  String get macAutofillWindowPasswords;

  /// macOS AutoFill window, shown over Safari and other apps. Title above the list of entries with a one-time code (TOTP). {site} is the website or app which asks for a code.
  ///
  /// In en, this message translates to:
  /// **'One-time codes for {site}'**
  String macAutofillWindowCodesFor(String site);

  /// macOS AutoFill window, shown over Safari and other apps. Title above the list of entries with a one-time code if macOS does not say which app asks.
  ///
  /// In en, this message translates to:
  /// **'One-time codes (TOTP)'**
  String get macAutofillWindowCodes;

  /// macOS AutoFill window, shown over Safari and other apps. Title above the list if the website accepts a passkey. The list can also have passwords.
  ///
  /// In en, this message translates to:
  /// **'Sign in to {site}'**
  String macAutofillWindowSignInTo(String site);

  /// macOS AutoFill window, shown over Safari and other apps. Placeholder of the search field above the list.
  ///
  /// In en, this message translates to:
  /// **'Search all entries'**
  String get macAutofillWindowSearch;

  /// macOS AutoFill window, shown over Safari and other apps. Shown in place of the list if no entry is saved for the website.
  ///
  /// In en, this message translates to:
  /// **'No matching entries. You can search for another one.'**
  String get macAutofillWindowNoMatch;

  /// macOS AutoFill window, shown over Safari and other apps. Shown in place of the list if a search has no result.
  ///
  /// In en, this message translates to:
  /// **'Nothing found.'**
  String get macAutofillWindowNothingFound;

  /// macOS AutoFill window, shown over Safari and other apps. Below the list. These databases have to be opened in AuthPass once before AutoFill can use them. {databases} is a list of names.
  ///
  /// In en, this message translates to:
  /// **'Open in AuthPass to use again: {databases}'**
  String macAutofillWindowUnavailable(String databases);

  /// macOS AutoFill window, shown over Safari and other apps. Title of a security warning, see macAutofillWindowOtherSite.
  ///
  /// In en, this message translates to:
  /// **'Fill somewhere else?'**
  String get macAutofillWindowOtherSiteTitle;

  /// macOS AutoFill window, shown over Safari and other apps. Security warning before a password is filled into a website or app it is not saved for. "It" is the website or app.
  ///
  /// In en, this message translates to:
  /// **'“{entry}” is not saved for {site}. Only continue if you trust it with this password.'**
  String macAutofillWindowOtherSite(String entry, String site);

  /// macOS AutoFill window, shown over Safari and other apps. Like macAutofillWindowOtherSite, before a one-time code is filled. "It" is the website or app.
  ///
  /// In en, this message translates to:
  /// **'“{entry}” is not saved for {site}. Only continue if you trust it with this one-time code (TOTP).'**
  String macAutofillWindowOtherSiteCode(String entry, String site);

  /// macOS AutoFill window, shown over Safari and other apps. Button which fills the password in spite of the warning macAutofillWindowOtherSite.
  ///
  /// In en, this message translates to:
  /// **'Fill Anyway'**
  String get macAutofillWindowFillAnyway;

  /// macOS AutoFill window, shown over Safari and other apps. Button which closes the window or the warning without filling.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get macAutofillWindowCancel;

  /// macOS AutoFill window, shown over Safari and other apps. Button which fills the selected entry into the website or app.
  ///
  /// In en, this message translates to:
  /// **'Fill'**
  String get macAutofillWindowFill;

  /// macOS AutoFill window, shown over Safari and other apps. Button which signs in to the website with the selected passkey.
  ///
  /// In en, this message translates to:
  /// **'Sign In'**
  String get macAutofillWindowSignIn;

  /// macOS AutoFill window, shown over Safari and other apps. Button which asks for Touch ID.
  ///
  /// In en, this message translates to:
  /// **'Unlock'**
  String get macAutofillWindowUnlock;

  /// macOS AutoFill window, shown over Safari and other apps. Button which goes from an error message to the list of entries.
  ///
  /// In en, this message translates to:
  /// **'Show Entries'**
  String get macAutofillWindowShowEntries;

  /// macOS AutoFill window, shown over Safari and other apps. Button which closes the window and starts AuthPass.
  ///
  /// In en, this message translates to:
  /// **'Open AuthPass'**
  String get macAutofillWindowOpenAuthPass;

  /// macOS AutoFill window, shown over Safari and other apps. Shown for an entry without a title.
  ///
  /// In en, this message translates to:
  /// **'Untitled'**
  String get macAutofillWindowUntitled;

  /// macOS AutoFill window, shown over Safari and other apps. Shown for an entry without a user name.
  ///
  /// In en, this message translates to:
  /// **'No user name'**
  String get macAutofillWindowNoUserName;

  /// macOS AutoFill window, shown over Safari and other apps. Shown in the list, before the user name, for a passkey instead of a password.
  ///
  /// In en, this message translates to:
  /// **'Passkey'**
  String get macAutofillWindowPasskey;

  /// macOS AutoFill window, shown over Safari and other apps. macOS puts this into its own sentence, in English: “AuthPass is trying to fill a password.” Look at how other apps end that sentence in your language. Do not add a period.
  ///
  /// In en, this message translates to:
  /// **'fill a password'**
  String get macAutofillWindowTouchIdReason;

  /// macOS AutoFill window, shown over Safari and other apps. Like macAutofillWindowTouchIdReason: “AuthPass is trying to fill a one-time code (TOTP).”
  ///
  /// In en, this message translates to:
  /// **'fill a one-time code (TOTP)'**
  String get macAutofillWindowTouchIdCodeReason;

  /// macOS AutoFill window, shown over Safari and other apps. macOS puts this into its own sentence, in English: “AuthPass is trying to sign in with a passkey.” Look at how other apps end that sentence in your language. Do not add a period.
  ///
  /// In en, this message translates to:
  /// **'sign in with a passkey'**
  String get macAutofillWindowTouchIdSignInReason;

  /// macOS AutoFill window, shown over Safari and other apps. Title of a message in the AutoFill window. Explained by macAutofillWindowLocked.
  ///
  /// In en, this message translates to:
  /// **'AuthPass is locked'**
  String get macAutofillWindowLockedTitle;

  /// macOS AutoFill window, shown over Safari and other apps. Explains macAutofillWindowLockedTitle.
  ///
  /// In en, this message translates to:
  /// **'Use Touch ID to fill from your vaults.'**
  String get macAutofillWindowLocked;

  /// macOS AutoFill window, shown over Safari and other apps. Title of a message in the AutoFill window. Explained by macAutofillWindowNotPrepared.
  ///
  /// In en, this message translates to:
  /// **'Almost ready'**
  String get macAutofillWindowNotPreparedTitle;

  /// macOS AutoFill window, shown over Safari and other apps. Explains macAutofillWindowNotPreparedTitle. Shown if AuthPass was not used since the user turned it on in System Settings.
  ///
  /// In en, this message translates to:
  /// **'You turned on AutoFill, but AuthPass has not prepared your vaults for it yet. Open AuthPass, unlock your vault if it is locked, then try again here.'**
  String get macAutofillWindowNotPrepared;

  /// macOS AutoFill window, shown over Safari and other apps. Title of a message in the AutoFill window. Explained by macAutofillWindowNoDatabases.
  ///
  /// In en, this message translates to:
  /// **'Open AuthPass to use AutoFill'**
  String get macAutofillWindowNoDatabasesTitle;

  /// macOS AutoFill window, shown over Safari and other apps. Explains macAutofillWindowNoDatabasesTitle. KDBX is the name of the file format.
  ///
  /// In en, this message translates to:
  /// **'Unlock your vault in AuthPass once, then try again here.\n\nIf that does not help, open the settings of the vault in AuthPass. AutoFill has to be on, and a vault older than KDBX 4 has to be upgraded.'**
  String get macAutofillWindowNoDatabases;

  /// macOS AutoFill window, shown over Safari and other apps. Title of a message in the AutoFill window. Explained by macAutofillWindowOutdatedKeys.
  ///
  /// In en, this message translates to:
  /// **'Open your vault in AuthPass'**
  String get macAutofillWindowOutdatedKeysTitle;

  /// macOS AutoFill window, shown over Safari and other apps. Explains macAutofillWindowOutdatedKeysTitle.
  ///
  /// In en, this message translates to:
  /// **'It has to be opened there once before AutoFill can use it again.'**
  String get macAutofillWindowOutdatedKeys;

  /// macOS AutoFill window, shown over Safari and other apps. Title of a message in the AutoFill window. Explained by macAutofillWindowChanged.
  ///
  /// In en, this message translates to:
  /// **'Your vaults have changed'**
  String get macAutofillWindowChangedTitle;

  /// macOS AutoFill window, shown over Safari and other apps. Explains macAutofillWindowChangedTitle.
  ///
  /// In en, this message translates to:
  /// **'AuthPass was locked, or a vault was saved or closed. Unlock to continue.'**
  String get macAutofillWindowChanged;

  /// macOS AutoFill window, shown over Safari and other apps. Title of a message in the AutoFill window. Explained by macAutofillWindowTouchIdMissing.
  ///
  /// In en, this message translates to:
  /// **'AutoFill needs Touch ID'**
  String get macAutofillWindowTouchIdMissingTitle;

  /// macOS AutoFill window, shown over Safari and other apps. Explains macAutofillWindowTouchIdMissingTitle.
  ///
  /// In en, this message translates to:
  /// **'This Mac has no Touch ID, or it cannot be used right now. You can copy the password from AuthPass.'**
  String get macAutofillWindowTouchIdMissing;

  /// macOS AutoFill window, shown over Safari and other apps. Title of a message in the AutoFill window. Explained by macAutofillWindowTouchIdNotSetUp.
  ///
  /// In en, this message translates to:
  /// **'Touch ID is not set up'**
  String get macAutofillWindowTouchIdNotSetUpTitle;

  /// macOS AutoFill window, shown over Safari and other apps. Explains macAutofillWindowTouchIdNotSetUpTitle. Use the names macOS has for these settings in your language.
  ///
  /// In en, this message translates to:
  /// **'Add a fingerprint in System Settings › Touch ID & Password, then open your vault in AuthPass again.'**
  String get macAutofillWindowTouchIdNotSetUp;

  /// macOS AutoFill window, shown over Safari and other apps. Title of a message in the AutoFill window. Explained by macAutofillWindowTouchIdLocked.
  ///
  /// In en, this message translates to:
  /// **'Touch ID is locked'**
  String get macAutofillWindowTouchIdLockedTitle;

  /// macOS AutoFill window, shown over Safari and other apps. Explains macAutofillWindowTouchIdLockedTitle.
  ///
  /// In en, this message translates to:
  /// **'Lock your Mac and unlock it with your password. Then try again.'**
  String get macAutofillWindowTouchIdLocked;

  /// macOS AutoFill window, shown over Safari and other apps. Title of a message in the AutoFill window. Explained by macAutofillWindowTouchIdDisconnected.
  ///
  /// In en, this message translates to:
  /// **'Touch ID is not connected'**
  String get macAutofillWindowTouchIdDisconnectedTitle;

  /// macOS AutoFill window, shown over Safari and other apps. Explains macAutofillWindowTouchIdDisconnectedTitle. Shown while a MacBook is closed, so “open” means its lid.
  ///
  /// In en, this message translates to:
  /// **'Connect your keyboard with Touch ID, or open your Mac, and try again.'**
  String get macAutofillWindowTouchIdDisconnected;

  /// macOS AutoFill window, shown over Safari and other apps. Title of a message in the AutoFill window. Explained by macAutofillWindowTouchIdNotRecognized.
  ///
  /// In en, this message translates to:
  /// **'Touch ID did not recognize you'**
  String get macAutofillWindowTouchIdNotRecognizedTitle;

  /// macOS AutoFill window, shown over Safari and other apps. Explains macAutofillWindowTouchIdNotRecognizedTitle.
  ///
  /// In en, this message translates to:
  /// **'Try again.'**
  String get macAutofillWindowTouchIdNotRecognized;

  /// macOS AutoFill window, shown over Safari and other apps. Title of a message in the AutoFill window. Explained by macAutofillWindowEntryNotForSite.
  ///
  /// In en, this message translates to:
  /// **'This entry does not match'**
  String get macAutofillWindowEntryNotForSiteTitle;

  /// macOS AutoFill window, shown over Safari and other apps. Explains macAutofillWindowEntryNotForSiteTitle.
  ///
  /// In en, this message translates to:
  /// **'It was removed, or its website changed. Choose another entry from the list.'**
  String get macAutofillWindowEntryNotForSite;

  /// macOS AutoFill window, shown over Safari and other apps. Title of a message in the AutoFill window. Explained by macAutofillWindowEntryWithoutPassword.
  ///
  /// In en, this message translates to:
  /// **'This entry has no password'**
  String get macAutofillWindowEntryWithoutPasswordTitle;

  /// macOS AutoFill window, shown over Safari and other apps. Explains macAutofillWindowEntryWithoutPasswordTitle.
  ///
  /// In en, this message translates to:
  /// **'Add one in AuthPass, or choose another entry.'**
  String get macAutofillWindowEntryWithoutPassword;

  /// macOS AutoFill window, shown over Safari and other apps. Title of a message in the AutoFill window. Explained by macAutofillWindowPasskeyNotFound.
  ///
  /// In en, this message translates to:
  /// **'This passkey is not available'**
  String get macAutofillWindowPasskeyNotFoundTitle;

  /// macOS AutoFill window, shown over Safari and other apps. Explains macAutofillWindowPasskeyNotFoundTitle.
  ///
  /// In en, this message translates to:
  /// **'It was removed or changed in AuthPass. Cancel, and sign in another way.'**
  String get macAutofillWindowPasskeyNotFound;

  /// macOS AutoFill window, shown over Safari and other apps. Title of a message in the AutoFill window. Explained by macAutofillWindowCannotCreatePasskeys.
  ///
  /// In en, this message translates to:
  /// **'Creating passkeys needs macOS 15'**
  String get macAutofillWindowCannotCreatePasskeysTitle;

  /// macOS AutoFill window, shown over Safari and other apps. Explains macAutofillWindowCannotCreatePasskeysTitle.
  ///
  /// In en, this message translates to:
  /// **'Update macOS, or cancel and save this passkey somewhere else. Signing in with passkeys from AuthPass works on this Mac.'**
  String get macAutofillWindowCannotCreatePasskeys;

  /// macOS AutoFill window, shown over Safari and other apps. Shown below macAutofillWindowTouchIdMissingTitle if a website wants to create a passkey.
  ///
  /// In en, this message translates to:
  /// **'This Mac has no Touch ID, or it cannot be used right now. Cancel, and save this passkey somewhere else.'**
  String get macAutofillWindowCannotCreateWithoutTouchId;

  /// macOS AutoFill window, shown over Safari and other apps. Title when a website or app wants to create a passkey. site is an address such as example.com.
  ///
  /// In en, this message translates to:
  /// **'Create a passkey for {site}'**
  String macAutofillWindowNewPasskeyFor(String site);

  /// macOS AutoFill window, shown over Safari and other apps. Title above the website, the account and the vaults to choose from.
  ///
  /// In en, this message translates to:
  /// **'Create a passkey'**
  String get macAutofillWindowNewPasskey;

  /// macOS AutoFill window, shown over Safari and other apps. Label in front of the address of the website or app that wants to create a passkey.
  ///
  /// In en, this message translates to:
  /// **'Website or app'**
  String get macAutofillWindowSite;

  /// macOS AutoFill window, shown over Safari and other apps. Label in front of the user name which the website suggests for the new passkey.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get macAutofillWindowAccount;

  /// macOS AutoFill window, shown over Safari and other apps. Label in front of the open databases. The user chooses the one that should store the new passkey.
  ///
  /// In en, this message translates to:
  /// **'Save in'**
  String get macAutofillWindowSavePasskeyIn;

  /// macOS AutoFill window, shown over Safari and other apps. Button which asks for Touch ID and then creates the passkey, see macAutofillWindowNewPasskeyFor.
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get macAutofillWindowCreatePasskey;

  /// macOS AutoFill window, shown over Safari and other apps. Button which starts creating the passkey again after an error.
  ///
  /// In en, this message translates to:
  /// **'Try Again'**
  String get macAutofillWindowTryAgain;

  /// macOS AutoFill window, shown over Safari and other apps. Shown while AuthPass saves the database with the new passkey.
  ///
  /// In en, this message translates to:
  /// **'Saving the passkey…'**
  String get macAutofillWindowSavingPasskey;

  /// macOS AutoFill window, shown over Safari and other apps. macOS puts this into its own sentence, in English: “AuthPass is trying to create a passkey.” Look at how other apps end that sentence in your language. Do not add a period.
  ///
  /// In en, this message translates to:
  /// **'create a passkey'**
  String get macAutofillWindowTouchIdCreateReason;

  /// macOS AutoFill window, shown over Safari and other apps. Title of a message in the AutoFill window. Explained by macAutofillWindowUnlockForPasskey.
  ///
  /// In en, this message translates to:
  /// **'Unlock your vault in AuthPass'**
  String get macAutofillWindowUnlockForPasskeyTitle;

  /// macOS AutoFill window, shown over Safari and other apps. Explains macAutofillWindowUnlockForPasskeyTitle. The window stays open while the user unlocks the database in the AuthPass app.
  ///
  /// In en, this message translates to:
  /// **'AuthPass saves the new passkey there. This window continues by itself.'**
  String get macAutofillWindowUnlockForPasskey;

  /// macOS AutoFill window, shown over Safari and other apps. Title of a message in the AutoFill window. Explained by macAutofillWindowCannotStorePasskey.
  ///
  /// In en, this message translates to:
  /// **'No open vault can store the passkey'**
  String get macAutofillWindowCannotStorePasskeyTitle;

  /// macOS AutoFill window, shown over Safari and other apps. Explains macAutofillWindowCannotStorePasskeyTitle. KDBX is the name of the file format.
  ///
  /// In en, this message translates to:
  /// **'A vault can’t if it is read-only, has unsaved changes, is older than KDBX 4 or has AutoFill turned off. Change that or open another one in AuthPass. This window continues by itself.'**
  String get macAutofillWindowCannotStorePasskey;

  /// macOS AutoFill window, shown over Safari and other apps. Title of a message in the AutoFill window. Explained by macAutofillWindowPasskeyNotAccepted.
  ///
  /// In en, this message translates to:
  /// **'This website needs another kind of passkey'**
  String get macAutofillWindowPasskeyNotAcceptedTitle;

  /// macOS AutoFill window, shown over Safari and other apps. Explains macAutofillWindowPasskeyNotAcceptedTitle.
  ///
  /// In en, this message translates to:
  /// **'AuthPass cannot create it. Cancel, and save this passkey somewhere else.'**
  String get macAutofillWindowPasskeyNotAccepted;

  /// macOS AutoFill window, shown over Safari and other apps. Title of a message in the AutoFill window. Explained by macAutofillWindowPasskeyExists.
  ///
  /// In en, this message translates to:
  /// **'You already have this passkey'**
  String get macAutofillWindowPasskeyExistsTitle;

  /// macOS AutoFill window, shown over Safari and other apps. Explains macAutofillWindowPasskeyExistsTitle.
  ///
  /// In en, this message translates to:
  /// **'Your vault has a passkey for this account. To replace it, delete the old one in AuthPass first, then try again.'**
  String get macAutofillWindowPasskeyExists;

  /// macOS AutoFill window, shown over Safari and other apps. Title of a message in the AutoFill window. Explained by macAutofillWindowPasskeyNotSaved.
  ///
  /// In en, this message translates to:
  /// **'The passkey was not saved'**
  String get macAutofillWindowPasskeyNotSavedTitle;

  /// macOS AutoFill window, shown over Safari and other apps. Explains macAutofillWindowPasskeyNotSavedTitle.
  ///
  /// In en, this message translates to:
  /// **'AuthPass could not save your vault. Check there that it is open and can be saved, then try again.'**
  String get macAutofillWindowPasskeyNotSaved;

  /// macOS AutoFill window, shown over Safari and other apps. Title of a message when creating a passkey or signing in with one failed. Explained by macAutofillWindowPasskeyFailed.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong with the passkey'**
  String get macAutofillWindowPasskeyFailedTitle;

  /// macOS AutoFill window, shown over Safari and other apps. Explains macAutofillWindowPasskeyFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'Try again. If it happens again, quit AuthPass and open it once more.'**
  String get macAutofillWindowPasskeyFailed;

  /// macOS AutoFill window, shown over Safari and other apps. Title of a message in the AutoFill window. Explained by macAutofillWindowFailed.
  ///
  /// In en, this message translates to:
  /// **'AuthPass could not fill'**
  String get macAutofillWindowFailedTitle;

  /// macOS AutoFill window, shown over Safari and other apps. Explains macAutofillWindowFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Try again, or copy the password from AuthPass.'**
  String get macAutofillWindowFailed;

  /// iOS AutoFill window, shown over Safari and other apps. Above the address of the website or app that wants to create a passkey, which is on a line of its own, such as example.com.
  ///
  /// In en, this message translates to:
  /// **'New passkey for'**
  String get iosAutofillWindowNewPasskeyFor;

  /// iOS AutoFill window, shown over Safari and other apps. Label above the user name which the website suggests for the new passkey.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get iosAutofillWindowAccount;

  /// iOS AutoFill window, shown over Safari and other apps. Title above the vaults. A tap on one creates the new passkey there.
  ///
  /// In en, this message translates to:
  /// **'Which vault should it go into?'**
  String get iosAutofillWindowWhichVault;

  /// iOS AutoFill window, shown over Safari and other apps. Read aloud by VoiceOver after the name of a vault, below iosAutofillWindowWhichVault.
  ///
  /// In en, this message translates to:
  /// **'Creates the passkey in this vault'**
  String get iosAutofillWindowVaultHint;

  /// iOS AutoFill window, shown over Safari and other apps. Button which creates the passkey, if there is only one vault.
  ///
  /// In en, this message translates to:
  /// **'Create in {vault}'**
  String iosAutofillWindowCreateInVault(String vault);

  /// iOS AutoFill window, shown over Safari and other apps. Shown before a passkey is created. AutoFill can’t change a vault itself, so the app adds the new passkey when it is opened next.
  ///
  /// In en, this message translates to:
  /// **'Open AuthPass afterwards to add it to your vault. Until then it only works on this device.'**
  String get iosAutofillWindowOpenAfterwards;

  /// iOS AutoFill window, shown over Safari and other apps. Shown by iOS while it asks for Face ID or Touch ID.
  ///
  /// In en, this message translates to:
  /// **'Create a passkey for {site}'**
  String iosAutofillWindowFaceIdCreateReason(String site);

  /// iOS AutoFill window, shown over Safari and other apps. Error when a website wants to create a passkey. The only button is iosAutofillWindowClose.
  ///
  /// In en, this message translates to:
  /// **'This website or app doesn’t accept the kind of passkey AuthPass creates.'**
  String get iosAutofillWindowPasskeyNotAccepted;

  /// iOS AutoFill window, shown over Safari and other apps. Error when a website wants to create a passkey, but AutoFill is off for every vault.
  ///
  /// In en, this message translates to:
  /// **'Open AuthPass and turn on AutoFill for a vault. Then try again.'**
  String get iosAutofillWindowNoVaultsForPasskey;

  /// iOS AutoFill window, shown over Safari and other apps. Error when a website wants to create a passkey.
  ///
  /// In en, this message translates to:
  /// **'AuthPass can’t save a passkey in your vaults right now. Open your vault in AuthPass once, then try again.'**
  String get iosAutofillWindowCannotStorePasskey;

  /// iOS AutoFill window, shown over Safari and other apps. Error below the name of a vault.
  ///
  /// In en, this message translates to:
  /// **'AuthPass could not open this vault. Open it in AuthPass once, then try again.'**
  String get iosAutofillWindowVaultNotOpened;

  /// iOS AutoFill window, shown over Safari and other apps. Error when a website wants to create a passkey.
  ///
  /// In en, this message translates to:
  /// **'Your vault has a passkey for this account. To replace it, delete the old one in AuthPass first, then try again.'**
  String get iosAutofillWindowPasskeyExists;

  /// iOS AutoFill window, shown over Safari and other apps. Error when a website wants to create a passkey.
  ///
  /// In en, this message translates to:
  /// **'AuthPass could not create the passkey. Nothing was saved.'**
  String get iosAutofillWindowPasskeyFailed;

  /// iOS AutoFill window, shown over Safari and other apps. Button below an error which can’t be solved here. Closes the window.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get iosAutofillWindowClose;

  /// iOS AutoFill window, shown over Safari and other apps. Above the address of the website or app, which is on a line of its own, such as example.com. Logins to choose from are below.
  ///
  /// In en, this message translates to:
  /// **'Sign in to'**
  String get iosAutofillWindowSignInTo;

  /// iOS AutoFill window, shown over Safari and other apps. Above the title of the window. AutoFill is the name iOS has for this feature.
  ///
  /// In en, this message translates to:
  /// **'AuthPass AutoFill'**
  String get iosAutofillWindowAutoFill;

  /// iOS AutoFill window, shown over Safari and other apps. Title above the logins if iOS does not say which website or app asks.
  ///
  /// In en, this message translates to:
  /// **'Choose a login'**
  String get iosAutofillWindowChooseLogin;

  /// iOS AutoFill window, shown over Safari and other apps. Title above all entries, after the user chose AuthPass in the menu of any text field. Next, they choose whether to fill the user name, the password or the one-time code.
  ///
  /// In en, this message translates to:
  /// **'Choose an entry'**
  String get iosAutofillWindowChooseEntry;

  /// iOS AutoFill window, shown over Safari and other apps. In the empty search field above all entries.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get iosAutofillWindowSearch;

  /// iOS AutoFill window, shown over Safari and other apps. Instead of the entries if a search finds none.
  ///
  /// In en, this message translates to:
  /// **'Nothing found.'**
  String get iosAutofillWindowNothingFound;

  /// iOS AutoFill window, shown over Safari and other apps. Instead of the entries if none has a user name, a password or a one-time code.
  ///
  /// In en, this message translates to:
  /// **'Your vaults have nothing to fill yet.'**
  String get iosAutofillWindowNothingToInsert;

  /// iOS AutoFill window, shown over Safari and other apps. Above the title of the chosen entry, which is on a line of its own. Its user name, password and one-time code to choose from are below.
  ///
  /// In en, this message translates to:
  /// **'Fill from'**
  String get iosAutofillWindowInsertFrom;

  /// iOS AutoFill window, shown over Safari and other apps. Fills the user name of the chosen entry. The user name itself is below, if it isn't protected.
  ///
  /// In en, this message translates to:
  /// **'User name'**
  String get iosAutofillWindowUserName;

  /// iOS AutoFill window, shown over Safari and other apps. Fills the password of the chosen entry.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get iosAutofillWindowPassword;

  /// iOS AutoFill window, shown over Safari and other apps. Fills the current one-time code of the chosen entry.
  ///
  /// In en, this message translates to:
  /// **'One-time code (TOTP)'**
  String get iosAutofillWindowCode;

  /// iOS AutoFill window, shown over Safari and other apps. Below the user name, password and one-time code to choose from. Warns about fake websites, as AuthPass can't compare the address here.
  ///
  /// In en, this message translates to:
  /// **'iOS doesn’t tell AuthPass which website or app this is for. Check that it’s the right one.'**
  String get iosAutofillWindowInsertHint;

  /// iOS AutoFill window, shown over Safari and other apps. Title above the passkeys to choose from.
  ///
  /// In en, this message translates to:
  /// **'Passkeys'**
  String get iosAutofillWindowPasskeys;

  /// iOS AutoFill window, shown over Safari and other apps. Title above the passwords to choose from.
  ///
  /// In en, this message translates to:
  /// **'Passwords'**
  String get iosAutofillWindowPasswords;

  /// iOS AutoFill window, shown over Safari and other apps. Title above the logins with a one-time code to choose from.
  ///
  /// In en, this message translates to:
  /// **'One-time codes (TOTP)'**
  String get iosAutofillWindowCodes;

  /// iOS AutoFill window, shown over Safari and other apps. Instead of the title of an entry which has none.
  ///
  /// In en, this message translates to:
  /// **'Untitled'**
  String get iosAutofillWindowUntitled;

  /// iOS AutoFill window, shown over Safari and other apps. Below the logins, after a passkey was created. See iosAutofillWindowOpenAfterwards.
  ///
  /// In en, this message translates to:
  /// **'A new passkey is not in your vault yet. Open AuthPass to add it.'**
  String get iosAutofillWindowOneWaiting;

  /// iOS AutoFill window, shown over Safari and other apps. Like iosAutofillWindowOneWaiting, for two or more passkeys.
  ///
  /// In en, this message translates to:
  /// **'New passkeys which are not in your vaults yet: {count}. Open AuthPass to add them.'**
  String iosAutofillWindowSeveralWaiting(String count);

  /// iOS AutoFill window, shown over Safari and other apps. Shown instead of the logins to choose from.
  ///
  /// In en, this message translates to:
  /// **'You have no login for this website or app.'**
  String get iosAutofillWindowNoMatch;

  /// iOS AutoFill window, shown over Safari and other apps. Shown instead of the logins to choose from if the website or app asks for a one-time code.
  ///
  /// In en, this message translates to:
  /// **'You have no one-time code (TOTP) for this website or app.'**
  String get iosAutofillWindowNoCodeMatch;

  /// iOS AutoFill window, shown over Safari and other apps. Shown by iOS while it asks for Face ID or Touch ID.
  ///
  /// In en, this message translates to:
  /// **'Sign in to {site}'**
  String iosAutofillWindowFaceIdSignInReason(String site);

  /// iOS AutoFill window, shown over Safari and other apps. Shown by iOS while it asks for Face ID or Touch ID.
  ///
  /// In en, this message translates to:
  /// **'Unlock AuthPass to fill a password'**
  String get iosAutofillWindowFaceIdFillReason;

  /// iOS AutoFill window, shown over Safari and other apps. Shown by iOS while it asks for Face ID or Touch ID.
  ///
  /// In en, this message translates to:
  /// **'Unlock AuthPass to fill a one-time code (TOTP)'**
  String get iosAutofillWindowFaceIdCodeReason;

  /// iOS AutoFill window, shown over Safari and other apps. Shown by iOS while it asks for Face ID or Touch ID.
  ///
  /// In en, this message translates to:
  /// **'Unlock AuthPass to choose what to fill'**
  String get iosAutofillWindowFaceIdInsertReason;

  /// iOS AutoFill window, shown over Safari and other apps. Shown instead of the logins if AutoFill is off for every vault.
  ///
  /// In en, this message translates to:
  /// **'Open AuthPass and turn on AutoFill for a vault.'**
  String get iosAutofillWindowNoVaults;

  /// iOS AutoFill window, shown over Safari and other apps. Shown after the user cancelled Face ID, above the button iosAutofillWindowUnlock.
  ///
  /// In en, this message translates to:
  /// **'Unlock AuthPass to see your logins.'**
  String get iosAutofillWindowLockedEntries;

  /// iOS AutoFill window, shown over Safari and other apps. Shown after the user cancelled Face ID, above the button iosAutofillWindowUnlock.
  ///
  /// In en, this message translates to:
  /// **'Unlock AuthPass to use your passkey.'**
  String get iosAutofillWindowLockedPasskey;

  /// iOS AutoFill window, shown over Safari and other apps. Button which asks for Face ID or Touch ID again.
  ///
  /// In en, this message translates to:
  /// **'Unlock'**
  String get iosAutofillWindowUnlock;

  /// iOS AutoFill window, shown over Safari and other apps. Button below an error.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get iosAutofillWindowTryAgain;

  /// iOS AutoFill window, shown over Safari and other apps. Error. biometry is Face ID or Touch ID.
  ///
  /// In en, this message translates to:
  /// **'{biometry} did not recognize you. Try again.'**
  String iosAutofillWindowNotRecognized(String biometry);

  /// iOS AutoFill window, shown over Safari and other apps. Error. biometry is Face ID or Touch ID.
  ///
  /// In en, this message translates to:
  /// **'{biometry} is locked. Lock your device, unlock it with your passcode, then try again.'**
  String iosAutofillWindowBiometryLocked(String biometry);

  /// iOS AutoFill window, shown over Safari and other apps. Error.
  ///
  /// In en, this message translates to:
  /// **'AutoFill needs Face ID or Touch ID, which is not set up on this device.'**
  String get iosAutofillWindowBiometryNotSetUp;

  /// iOS AutoFill window, shown over Safari and other apps. Error.
  ///
  /// In en, this message translates to:
  /// **'AuthPass is updating your vaults. Try again.'**
  String get iosAutofillWindowVaultsChanging;

  /// iOS AutoFill window, shown over Safari and other apps. Error above the button iosAutofillWindowTryAgain.
  ///
  /// In en, this message translates to:
  /// **'AuthPass could not read your vaults.'**
  String get iosAutofillWindowVaultsNotRead;

  /// iOS AutoFill window, shown over Safari and other apps. Error after choosing a login.
  ///
  /// In en, this message translates to:
  /// **'AuthPass could not read that entry.'**
  String get iosAutofillWindowEntryNotRead;

  /// iOS AutoFill window, shown over Safari and other apps. Error after choosing a passkey which iOS suggested.
  ///
  /// In en, this message translates to:
  /// **'This passkey is not in your vaults any more. Open AuthPass to update the suggestions.'**
  String get iosAutofillWindowPasskeyNotFound;

  /// iOS AutoFill window, shown over Safari and other apps. Error after choosing a one-time code which iOS suggested.
  ///
  /// In en, this message translates to:
  /// **'This one-time code (TOTP) is not in your vaults any more. Open AuthPass to update the suggestions.'**
  String get iosAutofillWindowCodeNotFound;

  /// iOS AutoFill window, shown over Safari and other apps. Title of the page of AuthPass in the iOS settings for AutoFill. The names of the vaults are below.
  ///
  /// In en, this message translates to:
  /// **'Your vaults are ready'**
  String get iosAutofillWindowSetupReadyTitle;

  /// iOS AutoFill window, shown over Safari and other apps. Explains iosAutofillWindowSetupReadyTitle.
  ///
  /// In en, this message translates to:
  /// **'AuthPass offers the logins of these vaults when an app or website asks.'**
  String get iosAutofillWindowSetupReady;

  /// iOS AutoFill window, shown over Safari and other apps. Below the names of the vaults which AutoFill can use.
  ///
  /// In en, this message translates to:
  /// **'You can change this for each vault in AuthPass.'**
  String get iosAutofillWindowSetupChange;

  /// iOS AutoFill window, shown over Safari and other apps. Title of the page of AuthPass in the iOS settings for AutoFill.
  ///
  /// In en, this message translates to:
  /// **'No vaults yet'**
  String get iosAutofillWindowSetupEmptyTitle;

  /// iOS AutoFill window, shown over Safari and other apps. Explains iosAutofillWindowSetupEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Open AuthPass, choose a vault, and turn on AutoFill for it.\n\nEach vault is turned on separately, because AuthPass keeps a copy of it for AutoFill until you turn it off again.'**
  String get iosAutofillWindowSetupEmpty;

  /// iOS AutoFill window, shown over Safari and other apps. Title of the page of AuthPass in the iOS settings for AutoFill.
  ///
  /// In en, this message translates to:
  /// **'Open AuthPass to finish'**
  String get iosAutofillWindowSetupNoKeyTitle;

  /// iOS AutoFill window, shown over Safari and other apps. Explains iosAutofillWindowSetupNoKeyTitle.
  ///
  /// In en, this message translates to:
  /// **'AutoFill is turned on, but it can’t open your vault yet, or the vault was changed on another device. Open AuthPass and unlock it once.'**
  String get iosAutofillWindowSetupNoKey;

  /// iOS AutoFill window, shown over Safari and other apps. Title of the page of AuthPass in the iOS settings for AutoFill, for an error.
  ///
  /// In en, this message translates to:
  /// **'AutoFill is not ready'**
  String get iosAutofillWindowSetupBrokenTitle;

  /// iOS AutoFill window, shown over Safari and other apps. Explains iosAutofillWindowSetupBrokenTitle.
  ///
  /// In en, this message translates to:
  /// **'AutoFill can’t reach the files of AuthPass. Installing AuthPass again may help.'**
  String get iosAutofillWindowSetupNoContainer;

  /// iOS AutoFill window, shown over Safari and other apps. Explains iosAutofillWindowSetupBrokenTitle. A technical message follows.
  ///
  /// In en, this message translates to:
  /// **'The list of vaults could not be read.'**
  String get iosAutofillWindowSetupUnreadable;

  /// iOS AutoFill window, shown over Safari and other apps. Button which closes the page of AuthPass in the iOS settings.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get iosAutofillWindowDone;

  /// Android could not update a vault timeout preference.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t change the lock settings.'**
  String get timeoutUpdateFailed;

  /// After AuthPass locked by itself on Android or a Mac, confirm each open vault before resuming an edit or save.
  ///
  /// In en, this message translates to:
  /// **'Your changes are still open. Unlock each vault to continue.'**
  String get unlockDrafts;

  /// No description provided for @preferenceAllowScreenshots.
  ///
  /// In en, this message translates to:
  /// **'Allow Screenshots of the App'**
  String get preferenceAllowScreenshots;

  /// Android switch to choose AuthPass as the system autofill provider.
  ///
  /// In en, this message translates to:
  /// **'Use AuthPass for Android autofill'**
  String get androidAutofillTitle;

  /// Setup instructions while AuthPass is not the selected Android provider.
  ///
  /// In en, this message translates to:
  /// **'Choose AuthPass in Android settings. Chrome also needs its own setting.'**
  String get androidAutofillOff;

  /// Android has confirmed AuthPass as the current provider.
  ///
  /// In en, this message translates to:
  /// **'Android is using AuthPass. Tap a login field to get started.'**
  String get androidAutofillOn;

  /// On the AutoFill page of the settings on Android 7, instead of the switch for AutoFill.
  ///
  /// In en, this message translates to:
  /// **'AutoFill needs Android 8 or later.'**
  String get androidAutofillUnsupported;

  /// Retry action after Android cannot report the selected provider.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t check Android autofill. Tap to try again.'**
  String get androidAutofillUnknown;

  /// Browser reports that third-party autofill is enabled, independent of the Android provider.
  ///
  /// In en, this message translates to:
  /// **'Set to use Android’s autofill service'**
  String get androidAutofillBrowserOn;

  /// Hint when no installed Chrome version reports an autofill preference.
  ///
  /// In en, this message translates to:
  /// **'Chrome hasn’t reported its setting. If you use Chrome, select “Autofill using another service” in Chrome settings and restart Chrome. Tap to check again.'**
  String get androidAutofillBrowserUnknown;

  /// An Android or browser settings shortcut failed.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t open settings. Open them manually to change autofill.'**
  String get androidAutofillSettingsFailed;

  /// Opt in to account previews in Android’s autofill dropdown.
  ///
  /// In en, this message translates to:
  /// **'Show matching accounts'**
  String get androidAutofillPreviews;

  /// Android could not change the account preview preference.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t change account previews.'**
  String get androidAutofillPreviewsFailed;

  /// Explains what Android can display while an unlocked vault is available.
  ///
  /// In en, this message translates to:
  /// **'Show up to two entry titles and masked usernames in Android’s dropdown. Leave off to search privately in AuthPass.'**
  String get androidAutofillPreviewsHelp;

  /// Switch in the Android autofill settings. Shows AuthPass in the bar above the keys of the keyboard, not in a dropdown at the login field.
  ///
  /// In en, this message translates to:
  /// **'Suggestions in the keyboard'**
  String get androidAutofillInline;

  /// Below androidAutofillInline. Some keyboards ask for suggestions but do not show them.
  ///
  /// In en, this message translates to:
  /// **'Show AuthPass above the keys instead of in Android’s dropdown. If nothing appears there, your keyboard may not support it. Turn this off again.'**
  String get androidAutofillInlineHelp;

  /// Android could not change the preference androidAutofillInline.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t change suggestions in the keyboard.'**
  String get androidAutofillInlineFailed;

  /// Switch in the Android autofill settings. After somebody signed in to another app or a website, Android then asks whether AuthPass should save the login.
  ///
  /// In en, this message translates to:
  /// **'Offer to save logins'**
  String get androidOfferSave;

  /// Below androidOfferSave. The new password is one that somebody changed for a login which is already saved.
  ///
  /// In en, this message translates to:
  /// **'After you sign in to an app or website, Android asks whether AuthPass should save the login or your new password.'**
  String get androidOfferSaveHelp;

  /// Android could not change the preference androidOfferSave.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t change whether AuthPass offers to save logins.'**
  String get androidOfferSaveFailed;

  /// Shown once above the list of logins on Android, with a button to turn on androidOfferSave and one to dismiss this.
  ///
  /// In en, this message translates to:
  /// **'AuthPass can save the logins you type into apps and websites.'**
  String get androidOfferSaveNotice;

  /// Button below androidOfferSaveNotice.
  ///
  /// In en, this message translates to:
  /// **'Turn on'**
  String get androidOfferSaveTurnOn;

  /// Per-database Android autofill switch. Applies to suggestions and manual search.
  ///
  /// In en, this message translates to:
  /// **'Include this vault in Android autofill suggestions and Search AuthPass.'**
  String get androidAutofillVault;

  /// An Android autofill picker tried to open a database the user excluded.
  ///
  /// In en, this message translates to:
  /// **'Autofill is off for this vault. Open it in AuthPass to change that setting.'**
  String get autofillExcludedVault;

  /// Opens Android autofill preferences from the password list banner.
  ///
  /// In en, this message translates to:
  /// **'Set up autofill'**
  String get androidAutofillSetup;

  /// This text will shown as a banner on top of password list
  ///
  /// In en, this message translates to:
  /// **'Fill logins in other apps with AuthPass.'**
  String get enableAutofillSuggestionBanner;

  /// Button that is displayed in autofill suggestion warnings to dismiss the warning
  ///
  /// In en, this message translates to:
  /// **'Dismiss'**
  String get dismissAutofillSuggestionBannerButton;

  /// Button that is displayed in autofill suggestion warnings to enable autofill
  ///
  /// In en, this message translates to:
  /// **'Turn on'**
  String get enableAutofillSuggestionBannerButton;

  /// No description provided for @preferenceTitle.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get preferenceTitle;

  /// Page of the settings: when vaults lock, and what others can see
  ///
  /// In en, this message translates to:
  /// **'Security and privacy'**
  String get settingsSecurity;

  /// In the settings below “Security and privacy”: what is on that page
  ///
  /// In en, this message translates to:
  /// **'Locking, website icons and statistics'**
  String get settingsSecuritySummary;

  /// In the settings of the Android app below “AutoFill”: what that page is for
  ///
  /// In en, this message translates to:
  /// **'Fill logins in apps and websites'**
  String get settingsAutofillSummary;

  /// Page of the settings: how the app looks
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get settingsAppearance;

  /// In the settings below “Appearance”: what is on that page
  ///
  /// In en, this message translates to:
  /// **'Theme, text size and language'**
  String get settingsAppearanceSummary;

  /// Page of the settings: how the search works
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get settingsSearch;

  /// In the settings below “Search”: what is on that page
  ///
  /// In en, this message translates to:
  /// **'Where the search looks'**
  String get settingsSearchSummary;

  /// In the settings below “Vaults”, instead of the names of the open vaults
  ///
  /// In en, this message translates to:
  /// **'No vault is open'**
  String get settingsVaultsNoneOpen;

  /// Page of the settings: where to get help, and information about the app
  ///
  /// In en, this message translates to:
  /// **'Help and about'**
  String get settingsHelp;

  /// Version of the app in the settings
  ///
  /// In en, this message translates to:
  /// **'Version {version}'**
  String appVersion(String version);

  ///
  ///
  /// In en, this message translates to:
  /// **'Enable system wide shortcuts'**
  String get preferenceEnableSystemWideShortcuts;

  ///
  ///
  /// In en, this message translates to:
  /// **'Registers ctrl+alt+f as system wide shortcut to open search.'**
  String get preferenceEnableSystemWideShortcutsHelp;

  ///
  ///
  /// In en, this message translates to:
  /// **'Fields to search'**
  String get preferencesSearchFields;

  /// What is searched if the user chose no fields. Stands alone, and also as defaultSearchFields in preferencesSearchFieldPromptHelp.
  ///
  /// In en, this message translates to:
  /// **'Everything except passwords and other hidden fields'**
  String get preferencesSearchFieldsDefault;

  ///
  ///
  /// In en, this message translates to:
  /// **'Search fields'**
  String get preferencesSearchFieldPromptTitle;

  ///
  ///
  /// In en, this message translates to:
  /// **'Comma separated list of fields to use in the password list search.'**
  String get preferencesSearchFieldPromptLabel;

  ///
  ///
  /// In en, this message translates to:
  /// **'Use {wildCardCharacter} for all, leave empty for default ({defaultSearchFields})'**
  String preferencesSearchFieldPromptHelp(
    Object wildCardCharacter,
    Object defaultSearchFields,
  );

  /// No description provided for @aboutAppName.
  ///
  /// In en, this message translates to:
  /// **'AuthPass'**
  String get aboutAppName;

  /// No description provided for @aboutLinkFeedback.
  ///
  /// In en, this message translates to:
  /// **'We welcome any kind of feedback!'**
  String get aboutLinkFeedback;

  /// No description provided for @aboutLinkVisitWebsite.
  ///
  /// In en, this message translates to:
  /// **'Also make sure to visit our website'**
  String get aboutLinkVisitWebsite;

  /// No description provided for @aboutLinkGitHub.
  ///
  /// In en, this message translates to:
  /// **'And Open Source Project'**
  String get aboutLinkGitHub;

  /// No description provided for @aboutLogFile.
  ///
  /// In en, this message translates to:
  /// **'Log File: {logFilePath}'**
  String aboutLogFile(String logFilePath);

  /// No description provided for @aboutLinkContributors.
  ///
  /// In en, this message translates to:
  /// **'Show Contributors'**
  String get aboutLinkContributors;

  ///
  ///
  /// In en, this message translates to:
  /// **'Unable to open Url'**
  String get unableToLaunchUrlTitle;

  ///
  ///
  /// In en, this message translates to:
  /// **'Unable to launch {url}: {openError}'**
  String unableToLaunchUrlDescription(Object url, Object openError);

  ///
  ///
  /// In en, this message translates to:
  /// **'No application available for url.'**
  String get unableToLaunchUrlNoHandler;

  /// snackbar confirmation after opening a url externally
  ///
  /// In en, this message translates to:
  /// **'Opened URL: {url}'**
  String launchedUrl(Object url);

  /// No description provided for @menuItemGeneratePassword.
  ///
  /// In en, this message translates to:
  /// **'Generate Password'**
  String get menuItemGeneratePassword;

  /// No description provided for @menuItemPreferences.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get menuItemPreferences;

  /// No description provided for @menuItemOpenAnotherFile.
  ///
  /// In en, this message translates to:
  /// **'Open another vault'**
  String get menuItemOpenAnotherFile;

  /// No description provided for @menuItemCheckForUpdates.
  ///
  /// In en, this message translates to:
  /// **'Check for updates'**
  String get menuItemCheckForUpdates;

  /// No description provided for @menuItemSupport.
  ///
  /// In en, this message translates to:
  /// **'Send logs'**
  String get menuItemSupport;

  /// No description provided for @menuItemSupportSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Send logs by email'**
  String get menuItemSupportSubtitle;

  /// No description provided for @menuItemForum.
  ///
  /// In en, this message translates to:
  /// **'Support Forum'**
  String get menuItemForum;

  /// No description provided for @menuItemForumSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Report Problems and get help'**
  String get menuItemForumSubtitle;

  /// No description provided for @menuItemHelp.
  ///
  /// In en, this message translates to:
  /// **'Help'**
  String get menuItemHelp;

  /// No description provided for @menuItemHelpSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Show documentation'**
  String get menuItemHelpSubtitle;

  /// No description provided for @menuItemAbout.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get menuItemAbout;

  /// tooltip for button to open URL/Website of an entry.
  ///
  /// In en, this message translates to:
  /// **'Open URL'**
  String get actionOpenUrl;

  /// Master password input: show password as plain text during input. (shown as tooltip)
  ///
  /// In en, this message translates to:
  /// **'Reveal password'**
  String get passwordPlainText;

  /// Label for generated password
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get generatorPassword;

  /// screen title for password generator
  ///
  /// In en, this message translates to:
  /// **'Generate Password'**
  String get generatePassword;

  /// generic button label for 'Done' action.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get doneButtonLabel;

  /// No description provided for @characterSetLowerCase.
  ///
  /// In en, this message translates to:
  /// **'Lowercase (a-z)'**
  String get characterSetLowerCase;

  /// No description provided for @characterSetUpperCase.
  ///
  /// In en, this message translates to:
  /// **'Uppercase (A-Z)'**
  String get characterSetUpperCase;

  /// No description provided for @characterSetNumeric.
  ///
  /// In en, this message translates to:
  /// **'Digits (0-9)'**
  String get characterSetNumeric;

  /// No description provided for @characterSetUmlauts.
  ///
  /// In en, this message translates to:
  /// **'Umlauts (ä)'**
  String get characterSetUmlauts;

  /// No description provided for @characterSetSpecial.
  ///
  /// In en, this message translates to:
  /// **'Symbols (@%+)'**
  String get characterSetSpecial;

  /// Length of password
  ///
  /// In en, this message translates to:
  /// **'Length'**
  String get length;

  /// Label for custom length field
  ///
  /// In en, this message translates to:
  /// **'Custom Length'**
  String get customLength;

  /// Message displayed when files were saved. (One or more).
  ///
  /// In en, this message translates to:
  /// **'{numFiles, plural, =1 {One vault saved: {files}} other {{numFiles} vaults saved: {files}}}'**
  String savedFiles(int numFiles, Object files);

  /// Close all files and return to start screen.
  ///
  /// In en, this message translates to:
  /// **'Lock Vaults'**
  String get lockFiles;

  /// Placeholder in the password list search box
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get searchHint;

  /// search button tooltip/semantic label
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get searchButtonLabel;

  /// Remove existing group filter from password list
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get clear;

  /// Label displayed for android auto fill
  ///
  /// In en, this message translates to:
  /// **'Filter:'**
  String get autofillFilterPrefix;

  /// Label displayed during autofill when the list was narrowed to entries whose URL belongs to the requesting website or app, rather than by a text search. Followed by the domain or app name.
  ///
  /// In en, this message translates to:
  /// **'Matching entries for:'**
  String get autofillMatchPrefix;

  ///
  ///
  /// In en, this message translates to:
  /// **'Select password entry for autofill.'**
  String get autofillPrompt;

  /// Android autofill action that opens AuthPass when no unlocked vault session is available.
  ///
  /// In en, this message translates to:
  /// **'Unlock AuthPass'**
  String get autofillUnlock;

  /// Android autofill menu action and title of the private search window for open vaults.
  ///
  /// In en, this message translates to:
  /// **'Search AuthPass'**
  String get autofillSearch;

  /// Placeholder for searching unlocked vaults during Android autofill.
  ///
  /// In en, this message translates to:
  /// **'Title, username or website'**
  String get autofillSearchHint;

  /// No eligible entries match the Android autofill search.
  ///
  /// In en, this message translates to:
  /// **'No matching logins'**
  String get autofillSearchEmpty;

  /// Android autofill search has more results than can be displayed or some cannot be distinguished safely.
  ///
  /// In en, this message translates to:
  /// **'Refine your search to narrow the results.'**
  String get autofillSearchRefine;

  /// Android AutoFill suggestion on the password screen after filling a username on the previous screen. The account name stays private.
  ///
  /// In en, this message translates to:
  /// **'Continue with the same login'**
  String get autofillContinueLogin;

  /// Android autofill confirmation after selecting a credential whose destination could not be verified.
  ///
  /// In en, this message translates to:
  /// **'Share this login?'**
  String get autofillConfirmTitle;

  /// Security warning for an unverified app, ambiguous web origin or mismatch with the saved login.
  ///
  /// In en, this message translates to:
  /// **'AuthPass can’t verify this match. Only share your username and password if you trust this app.'**
  String get autofillWarning;

  /// Android autofill confirmation when the requesting form has only a password field.
  ///
  /// In en, this message translates to:
  /// **'AuthPass can’t verify this match. Only share your password if you trust this app.'**
  String get autofillPasswordOnlyWarning;

  /// Like autofillConfirmTitle, if the requesting form asks for a one-time code.
  ///
  /// In en, this message translates to:
  /// **'Share this one-time code (TOTP)?'**
  String get autofillConfirmCodeTitle;

  /// Android autofill confirmation when the requesting form asks for a one-time code.
  ///
  /// In en, this message translates to:
  /// **'AuthPass can’t verify this match. Only share your one-time code (TOTP) if you trust this app.'**
  String get autofillCodeWarning;

  /// Android autofill confirmation when someone taps a suggestion that has been on screen for more than a minute, or that was used before. There is no doubt about the login itself: it is saved for exactly this website, or always allowed in this app.
  ///
  /// In en, this message translates to:
  /// **'This suggestion isn’t new. Only share this login if you still want to sign in here.'**
  String get autofillOldWarning;

  /// Heading above the Android package that will receive the login.
  ///
  /// In en, this message translates to:
  /// **'Requesting app'**
  String get autofillRequester;

  /// Heading above one or more claimed web origins. The app’s claim may be false.
  ///
  /// In en, this message translates to:
  /// **'Website reported by the app'**
  String get autofillClaim;

  /// Below the address that gets the login, if its sign-in form is part of a page with another address
  ///
  /// In en, this message translates to:
  /// **'Embedded in {page}'**
  String autofillEmbedded(String page);

  /// Above the list of logins on Android, instead of the request to choose one. Nothing can be filled.
  ///
  /// In en, this message translates to:
  /// **'This form is embedded in a page of another website. AuthPass doesn’t fill it.'**
  String get autofillEmbeddedRefused;

  /// Heading above the websites or Android packages saved in the selected entry.
  ///
  /// In en, this message translates to:
  /// **'Saved for'**
  String get autofillDestination;

  /// Replaces missing or invalid app, website or saved destination details in the Android autofill warning.
  ///
  /// In en, this message translates to:
  /// **'Unknown or unavailable'**
  String get autofillUnknown;

  /// Confirm sending the selected login to the requesting Android app for this request only.
  ///
  /// In en, this message translates to:
  /// **'Share once'**
  String get autofillConfirmOnce;

  /// Android autofill confirmation when someone chose 'Always allow' for this login and app before, but the app has another signing certificate now. So it may come from somebody else.
  ///
  /// In en, this message translates to:
  /// **'This app is signed differently than when you always allowed it. It may be a fake. Only share this login if you trust it.'**
  String get autofillChangedWarning;

  /// Unchecked option in the Android autofill confirmation. AuthPass then fills this login in this app without asking. The app can be the name of an app, or its package name.
  ///
  /// In en, this message translates to:
  /// **'Always allow in {app}'**
  String autofillAlwaysApp(String app);

  /// Explanation under the checkbox autofillAlwaysApp. The permission stays on the device. The login also gets a link to the app if the vault can be changed, and that syncs.
  ///
  /// In en, this message translates to:
  /// **'AuthPass then fills this login there without asking, on this device only. You can undo it in Settings, AutoFill. The app may also be added to the login in your vault.'**
  String get autofillAlwaysAppHint;

  /// Unchecked option in the Android autofill confirmation. Adds the website to the login, so that AuthPass fills it there without asking.
  ///
  /// In en, this message translates to:
  /// **'Always allow on {website}'**
  String autofillAlwaysWebsite(String website);

  /// Explanation under the checkbox autofillAlwaysWebsite. The website is saved in the vault, which can be on several devices.
  ///
  /// In en, this message translates to:
  /// **'This adds the website to the login. AuthPass then fills it there without asking, on all your devices.'**
  String get autofillAlwaysWebsiteHint;

  /// Button of the Android autofill confirmation while the option to always allow the app or website is checked. Replaces autofillConfirmOnce.
  ///
  /// In en, this message translates to:
  /// **'Share and always allow'**
  String get autofillShareAlways;

  /// Android notification after a login was filled with 'Always allow', but the app or website could not be saved in the vault, or the storage provider did not confirm it.
  ///
  /// In en, this message translates to:
  /// **'AuthPass couldn’t confirm that the app or website was added to the login. Check your vault.'**
  String get autofillLinkFailed;

  /// Title of the Android window that saves a login somebody just typed into another app or a website.
  ///
  /// In en, this message translates to:
  /// **'Save login'**
  String get saveLoginTitle;

  /// Android window while a typed login is being checked or saved.
  ///
  /// In en, this message translates to:
  /// **'Saving…'**
  String get saveLoginSaving;

  /// Android window after a typed login was saved. The vault can be the name of its file.
  ///
  /// In en, this message translates to:
  /// **'Saved to {vault}'**
  String saveLoginSaved(String vault);

  /// Android window when somebody wants to save a login which is in the vault with the same username and password.
  ///
  /// In en, this message translates to:
  /// **'This login is already saved.'**
  String get saveLoginSame;

  /// Android window when somebody wants to save a login, and the vault has the same account with a different password. Below are the title, username and vault of that entry, and the button saveLoginUpdate.
  ///
  /// In en, this message translates to:
  /// **'This account is already saved with another password.'**
  String get saveLoginKnown;

  /// Like saveLoginKnown, but the vaults have several entries for this account. Each is listed below with its own button saveLoginUpdate.
  ///
  /// In en, this message translates to:
  /// **'This account is saved more than once, with other passwords. Which one do you want to update?'**
  String get saveLoginKnownSeveral;

  /// Android window after a tap on saveLoginUpdate, if the entry or the vault may have changed since the question. Shown above saveLoginKnown or saveLoginKnownSeveral, which ask the same question again.
  ///
  /// In en, this message translates to:
  /// **'AuthPass hasn’t replaced the password yet, because something has changed in the meantime, for example on another device.'**
  String get saveLoginChanged;

  /// Button in the Android window that saves a login. It replaces the password of the entry shown above.
  ///
  /// In en, this message translates to:
  /// **'Update password'**
  String get saveLoginUpdate;

  /// Android window after somebody saved a login or updated its password, and then took that back.
  ///
  /// In en, this message translates to:
  /// **'Undone'**
  String get saveLoginUndone;

  /// Android window after a login was saved, when taking that back failed. It can have worked although an error was reported. Below are the title, username and vault of the login.
  ///
  /// In en, this message translates to:
  /// **'AuthPass couldn’t undo this. Check this login in your vault.'**
  String get saveLoginUndoFailed;

  /// Like saveLoginUndoFailed, if somebody changed the login after it was saved, for example on another device.
  ///
  /// In en, this message translates to:
  /// **'This login was changed meanwhile, so AuthPass left it as it is.'**
  String get saveLoginUndoChanged;

  /// Android window above a field for the username. The login is saved without it if the user chooses saveLoginWithout.
  ///
  /// In en, this message translates to:
  /// **'AuthPass found no username. Without one, it can’t suggest this login in forms that ask for one.'**
  String get saveLoginNoUsername;

  /// Hint in the field for the username, in the Android window that saves a login.
  ///
  /// In en, this message translates to:
  /// **'Username'**
  String get saveLoginUsername;

  /// Button in the Android window that saves the login with the username that was just typed.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get saveLoginStore;

  /// Button in the Android window that saves a login although its username is missing.
  ///
  /// In en, this message translates to:
  /// **'Save without username'**
  String get saveLoginWithout;

  /// Heading above a list of vaults in the Android window that saves a typed login.
  ///
  /// In en, this message translates to:
  /// **'Save to'**
  String get saveLoginVault;

  /// Title of the Android window when a typed login could not be saved. The reason follows below.
  ///
  /// In en, this message translates to:
  /// **'Login not saved'**
  String get saveLoginFailed;

  /// Button in the Android window after a login could not be saved.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get saveLoginRetry;

  /// Button in the Android window after a login could not be saved. It shows the list of vaults again.
  ///
  /// In en, this message translates to:
  /// **'Another vault'**
  String get saveLoginOtherVault;

  /// Button in the Android window after a login could not be saved, so that the password is not lost.
  ///
  /// In en, this message translates to:
  /// **'Copy password'**
  String get saveLoginCopy;

  /// Shown when Android cannot verify the user to copy a pending password. Leaving the window open preserves the login.
  ///
  /// In en, this message translates to:
  /// **'Keep this window open. Unlock your vault in AuthPass or set up a screen lock, then try again.'**
  String get saveLoginCopyUnavailable;

  /// Confirmation before closing a locked or failed Android save request that still holds a password.
  ///
  /// In en, this message translates to:
  /// **'Discard this login? You may lose the only copy of the password.'**
  String get saveLoginConfirmDiscard;

  /// Button in the Android window that gives up a login which could not be saved.
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get saveLoginDiscard;

  /// Reason in the Android window why a typed login was not saved.
  ///
  /// In en, this message translates to:
  /// **'AuthPass couldn’t read the password in this form.'**
  String get saveLoginUnreadable;

  /// Reason in the Android window why a login from a sign-up form was not saved.
  ///
  /// In en, this message translates to:
  /// **'The two passwords in this form aren’t the same.'**
  String get saveLoginDifferent;

  /// Reason in the Android window why a typed login was not saved.
  ///
  /// In en, this message translates to:
  /// **'AuthPass can’t tell which app or website this login is for.'**
  String get saveLoginRefused;

  /// Reason in the Android window why a typed login was not saved: no vault is open. Once the vault is open in AuthPass, this window appears again by itself and continues.
  ///
  /// In en, this message translates to:
  /// **'Open AuthPass and unlock your vault. This window then comes back.'**
  String get saveLoginClosed;

  /// Android window that saves a typed login, while no vault is open. Below is the button saveLoginUnlock.
  ///
  /// In en, this message translates to:
  /// **'Unlock your vault to save this login.'**
  String get saveLoginLocked;

  /// Button in the Android window that saves a typed login. It opens AuthPass to unlock a vault.
  ///
  /// In en, this message translates to:
  /// **'Unlock'**
  String get saveLoginUnlock;

  /// Shown while saving a typed login on Android, after somebody chose saveLoginOtherVault. Below is a button that shows the list of vaults.
  ///
  /// In en, this message translates to:
  /// **'Open the vault in which you want to save this login.'**
  String get saveLoginNoVault;

  /// Reason in the Android window why a typed login was not saved.
  ///
  /// In en, this message translates to:
  /// **'This vault is excluded from AutoFill.'**
  String get saveLoginExcluded;

  /// Reason in the Android window why a typed login was not saved. The vault is read-only.
  ///
  /// In en, this message translates to:
  /// **'This vault can’t be changed.'**
  String get saveLoginReadOnly;

  /// Reason in the Android window why a typed login was not saved.
  ///
  /// In en, this message translates to:
  /// **'The vault has changes that aren’t saved yet. Save them in AuthPass, then try again.'**
  String get saveLoginUnsavedEdits;

  /// Reason in the Android window why a typed login was not saved. The vault is in a cloud storage.
  ///
  /// In en, this message translates to:
  /// **'AuthPass couldn’t load the current version of this vault. Check your connection, then try again.'**
  String get saveLoginUnreachable;

  /// Reason in the Android window why a typed login was not saved.
  ///
  /// In en, this message translates to:
  /// **'AuthPass is still saving something else. Try again in a moment.'**
  String get saveLoginBusy;

  /// Reason in the Android window why a typed login was not saved, if AuthPass doesn’t know more. The login can be stored although an error was reported.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong while saving. Trying again is safe, AuthPass looks for the login first.'**
  String get saveLoginError;

  /// Shown the next time AuthPass or its save window is open, after a login which somebody wanted to save was lost. The time is a short date and time.
  ///
  /// In en, this message translates to:
  /// **'An earlier login from {time} wasn’t saved.'**
  String saveLoginLost(String time);

  /// Shown the next time AuthPass or its save window is open, after a login was saved while no window could say so. The time is a short date and time.
  ///
  /// In en, this message translates to:
  /// **'An earlier login from {time} was saved.'**
  String saveLoginLate(String time);

  /// Heading in the Android autofill settings, above the apps in which AuthPass fills a login without asking.
  ///
  /// In en, this message translates to:
  /// **'Always allowed apps'**
  String get autofillAllowedApps;

  /// Explanation below autofillAllowedApps.
  ///
  /// In en, this message translates to:
  /// **'AuthPass fills the logins you chose for these apps without asking.'**
  String get autofillAllowedAppsHelp;

  /// Tooltip of the button that removes an app from autofillAllowedApps. AuthPass then asks before it fills a login there.
  ///
  /// In en, this message translates to:
  /// **'Ask again in {app}'**
  String autofillAllowedAppRemove(String app);

  /// An app could not be removed from autofillAllowedApps.
  ///
  /// In en, this message translates to:
  /// **'Couldn’t remove the app.'**
  String get autofillAllowedAppFailed;

  /// Title for signing in with passkeys stored in AuthPass, in Android settings and on the unlock screen.
  ///
  /// In en, this message translates to:
  /// **'Passkeys'**
  String get passkeys;

  /// Shown after unlocking a database for an Android passkey sign-in if it has no matching passkey. A button to open another file follows.
  ///
  /// In en, this message translates to:
  /// **'No passkey for {site} in the open vaults.'**
  String passkeyNotFound(String site);

  /// Android message when signing in with a passkey or creating one is refused because the requesting app is an unknown browser or is not listed by the website.
  ///
  /// In en, this message translates to:
  /// **'AuthPass couldn’t verify that this app may use passkeys for this site.'**
  String get passkeyRefused;

  /// Android message when signing with a chosen passkey failed, for example because it was deleted or the phone was locked.
  ///
  /// In en, this message translates to:
  /// **'AuthPass couldn’t sign in with this passkey. Try again.'**
  String get passkeyFailed;

  /// Android message when a database was opened with only a key file and the device has no screen lock, so AuthPass cannot confirm who is using it.
  ///
  /// In en, this message translates to:
  /// **'Set a screen lock on this device to use passkeys.'**
  String get passkeyScreenLock;

  /// At the top of an Android window. The address of the website or app that wants to create a passkey is below, on a line of its own, such as example.com.
  ///
  /// In en, this message translates to:
  /// **'New passkey for'**
  String get passkeyNewFor;

  /// Label above the user name which the website suggests for the new passkey. Below passkeyNewFor.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get passkeyAccount;

  /// Title above the open vaults in an Android window, when a website or app wants to create a passkey. The user taps the vault that should store it.
  ///
  /// In en, this message translates to:
  /// **'Which vault should it go into?'**
  String get passkeyChooseDatabase;

  /// Android message when a website or app wants to create a passkey, but no open database can store it.
  ///
  /// In en, this message translates to:
  /// **'None of the open vaults can store a new passkey. A vault can’t if it is read-only, is excluded from autofill or has unsaved changes.'**
  String get passkeyNoDatabase;

  /// Android message when a website or app wants to create a passkey for an account that already has one in the open databases.
  ///
  /// In en, this message translates to:
  /// **'Your vault already has a passkey for this account.'**
  String get passkeyExists;

  /// Android message when creating a passkey failed because the database could not be saved, for example without an internet connection.
  ///
  /// In en, this message translates to:
  /// **'AuthPass couldn’t save the passkey. Try again.'**
  String get passkeyNotSaved;

  /// Android message while saving a new passkey takes unusually long, for example with a slow connection.
  ///
  /// In en, this message translates to:
  /// **'AuthPass is still saving a passkey. Please wait.'**
  String get passkeySlow;

  /// Android message when a passkey cannot be created because the AuthPass app itself holds the database but is locked.
  ///
  /// In en, this message translates to:
  /// **'Open AuthPass and unlock your vault there, then try again.'**
  String get passkeyBusy;

  /// Status in Android autofill settings when AuthPass is turned on as a passkey provider.
  ///
  /// In en, this message translates to:
  /// **'Android can sign in with passkeys from your vaults and save new ones.'**
  String get androidPasskeysOn;

  /// Status in Android autofill settings when AuthPass is not turned on as a passkey provider. Beside a switch.
  ///
  /// In en, this message translates to:
  /// **'Turn this on to sign in with passkeys from your vaults.'**
  String get androidPasskeysOff;

  /// Title of a message on Android. AuthPass is chosen for AutoFill already, but passkeys only work after choosing it again in the list of Android.
  ///
  /// In en, this message translates to:
  /// **'Choose AuthPass once more'**
  String get androidPasskeysChooseTitle;

  /// Explains what to do in the settings of Android, which open next.
  ///
  /// In en, this message translates to:
  /// **'Android uses AuthPass for passwords, but not for passkeys yet. Choose AuthPass again in the list that opens now, and it is on for both. If you go back without choosing it, AutoFill stays off.'**
  String get androidPasskeysChooseBody;

  /// Button which opens the list of AutoFill services in the settings of Android.
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get androidPasskeysChooseContinue;

  /// Message after somebody came back from the settings of Android without choosing AuthPass.
  ///
  /// In en, this message translates to:
  /// **'AuthPass wasn’t chosen, so Android doesn’t use it for AutoFill now. You can turn it on again in the AutoFill settings.'**
  String get androidPasskeysNotChosen;

  /// Message after somebody chose AuthPass in the settings of Android, but only AutoFill is on. Some versions of Android may turn on passkeys separately.
  ///
  /// In en, this message translates to:
  /// **'Android uses AuthPass for passwords, but still not for passkeys. Look for AuthPass in Android’s settings for passwords and passkeys.'**
  String get androidPasskeysStillOff;

  /// Notice above the list of entries on Android.
  ///
  /// In en, this message translates to:
  /// **'Your vault has passkeys, but Android doesn’t ask AuthPass for them yet.'**
  String get passkeySuggestion;

  /// Button of the notice that Android doesn't ask AuthPass for passkeys.
  ///
  /// In en, this message translates to:
  /// **'Turn on passkeys'**
  String get passkeySuggestionAction;

  /// Tooltip of the button which closes the notice about passkeys.
  ///
  /// In en, this message translates to:
  /// **'Don’t show this again'**
  String get passkeySuggestionDismiss;

  /// Snackbar text when copying text to clipboard.
  ///
  /// In en, this message translates to:
  /// **'Copied to clipboard.'**
  String get copiedToClipboard;

  /// Text to display in place of a title, when password entry has no name assigned.
  ///
  /// In en, this message translates to:
  /// **'(no title)'**
  String get noTitle;

  /// Text to display in place of a user name in the password list if none is defined.
  ///
  /// In en, this message translates to:
  /// **'(no username)'**
  String get noUsername;

  /// Heading in the list of entries, below those from A to Z, above the entries which have no title.
  ///
  /// In en, this message translates to:
  /// **'Without a title'**
  String get entriesWithoutTitle;

  /// swipe action in password list to copy password
  ///
  /// In en, this message translates to:
  /// **'Copy Password'**
  String get swipeCopyPassword;

  /// swipe action in password list to copy username
  ///
  /// In en, this message translates to:
  /// **'Copy Username'**
  String get swipeCopyUsername;

  /// Hint below 'Copy Username' or 'Copy Password' in the copy menu of an entry in the list: swiping the entry to the left does the same.
  ///
  /// In en, this message translates to:
  /// **'Swipe left'**
  String get copyMenuSwipeLeft;

  /// Hint below 'Copy Username' or 'Copy Password' in the copy menu of an entry in the list: swiping the entry to the right does the same.
  ///
  /// In en, this message translates to:
  /// **'Swipe right'**
  String get copyMenuSwipeRight;

  /// Error message when trying to copy username from an entry which has none.
  ///
  /// In en, this message translates to:
  /// **'Entry has no username defined.'**
  String get copyUsernameNotExists;

  /// Error message when trying to copy password from an entry which has none.
  ///
  /// In en, this message translates to:
  /// **'Entry has no password defined.'**
  String get copyPasswordNotExists;

  /// snackbar confirmation that password was copied.
  ///
  /// In en, this message translates to:
  /// **'Copied password to clipboard.'**
  String get doneCopiedPassword;

  /// snackbar confirmation that username was copied.
  ///
  /// In en, this message translates to:
  /// **'Copied username to clipboard.'**
  String get doneCopiedUsername;

  /// snackbar confirmation that a one-time code (2FA) was copied.
  ///
  /// In en, this message translates to:
  /// **'Copied code to clipboard.'**
  String get doneCopiedCode;

  ///
  ///
  /// In en, this message translates to:
  /// **'Copied.'**
  String get doneCopiedField;

  ///
  ///
  /// In en, this message translates to:
  /// **'{fieldName} copied.'**
  String copiedFieldToClipboard(Object fieldName);

  /// Displayed when user wants to copy a field which is empty or not defined.
  ///
  /// In en, this message translates to:
  /// **'{fieldName} is empty.'**
  String copiedFieldEmpty(Object fieldName);

  /// Placeholder text shown when a user opens an empty password file.
  ///
  /// In en, this message translates to:
  /// **'You do not have any passwords yet.'**
  String get emptyPasswordVaultPlaceholder;

  /// Button shown under placeholder text when password database is empty
  ///
  /// In en, this message translates to:
  /// **'Create your first Password'**
  String get emptyPasswordVaultButtonLabel;

  /// generic loading indicator displayed during network request (e.g. when loading file list from cloud storage)
  ///
  /// In en, this message translates to:
  /// **'Loading'**
  String get loading;

  /// credential screen while unlocking file.
  ///
  /// In en, this message translates to:
  /// **'Opening vault …'**
  String get loadingFile;

  /// Choose a file previously created in AuthPass app sandbox
  ///
  /// In en, this message translates to:
  /// **'Vault in AuthPass'**
  String get internalFile;

  /// Choose a file previously created in AuthPass app sandbox
  ///
  /// In en, this message translates to:
  /// **'Created with AuthPass and stored inside the app'**
  String get internalFileSubtitle;

  /// Choose a file with the system's file picker. (ios/android)
  ///
  /// In en, this message translates to:
  /// **'File Picker'**
  String get filePicker;

  /// Choose a file with the system's file picker. (ios/android)
  ///
  /// In en, this message translates to:
  /// **'Open file from the device.'**
  String get filePickerSubtitle;

  ///
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get masterPasswordInputLabel;

  ///
  ///
  /// In en, this message translates to:
  /// **'Please enter your password.'**
  String get masterPasswordEmptyValidator;

  ///
  ///
  /// In en, this message translates to:
  /// **'Invalid password'**
  String get masterPasswordIncorrectValidator;

  /// label for a key file in combination with mater password
  ///
  /// In en, this message translates to:
  /// **'Use Key File'**
  String get useKeyFile;

  /// Tooltip/semantic label for close button
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get close;

  /// Tooltip for adding new password button (floating action button)
  ///
  /// In en, this message translates to:
  /// **'Add New Password'**
  String get addNewPassword;

  /// Title of error dialog when trying to open an invalid/unsupported file type
  ///
  /// In en, this message translates to:
  /// **'Not a vault'**
  String get errorOpenFileInvalidFileStructureTitle;

  /// Body of error dialog when trying to open an invalid/unsupported file type
  ///
  /// In en, this message translates to:
  /// **'The file ({fileName}) does not appear to be a valid KDBX file. Please either choose a valid KDBX file or create a new vault.'**
  String errorOpenFileInvalidFileStructureBody(Object fileName);

  /// Trying to open a database from a second file source which is already open.
  ///
  /// In en, this message translates to:
  /// **'Vault already open'**
  String get errorOpenFileAlreadyOpenTitle;

  /// Trying to open a database from a second file source which is already open.
  ///
  /// In en, this message translates to:
  /// **'The selected vault {databaseName} is already open from {openFileSource} (Tried to open from {newFileSource})'**
  String errorOpenFileAlreadyOpenBody(
    Object databaseName,
    Object openFileSource,
    Object newFileSource,
  );

  ///
  ///
  /// In en, this message translates to:
  /// **'Download from Url'**
  String get loadFromUrl;

  /// label for input box to enter url.
  ///
  /// In en, this message translates to:
  /// **'Enter URL'**
  String get loadFromUrlEnterUrl;

  /// validator error message when user does not enter a absolute url.
  ///
  /// In en, this message translates to:
  /// **'Please enter full url starting with http:// or https://'**
  String get loadFromUrlErrorEnterFullUrl;

  /// validator error message hwen user enters a url which could not be parsed.
  ///
  /// In en, this message translates to:
  /// **'Please enter a valid url.'**
  String get loadFromUrlErrorInvalidUrl;

  /// On linux when user has not given AuthPass permission to connect to secret service he has to execute a command on the console.
  ///
  /// In en, this message translates to:
  /// **'AuthPass requires permission to communicate with Secret Service to store credentials for cloud storage.\nPlease run the following command:'**
  String get linuxAppArmorWarning;

  /// button label for cancelling an action.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// error title when user selects a file which can't be downloaded.
  ///
  /// In en, this message translates to:
  /// **'Error while opening vault.'**
  String get errorLoadFileFromSourceTitle;

  /// error body when user selects a file which can't be downloaded.
  ///
  /// In en, this message translates to:
  /// **'Unable to open {source}.\n{error}'**
  String errorLoadFileFromSourceBody(Object source, Object error);

  /// generic error when opening a file (dialog title)
  ///
  /// In en, this message translates to:
  /// **'Unable to open vault'**
  String get errorUnlockFileTitle;

  /// Shown if a vault cannot be opened, because its protection against guessing (see vaultProtectionIntro) needs more memory than the device has. Also shown for a vault which was chosen for a comparison.
  ///
  /// In en, this message translates to:
  /// **'This device does not have enough free memory to open this vault. Close other apps and try again.\n\nIf that does not help, open the vault on a device with more memory. There, the page about the vault has \"{protection}\", with settings which need less.'**
  String errorUnlockFileMemory(String protection);

  /// generic error when opening a file (description)
  ///
  /// In en, this message translates to:
  /// **'Unknown error while trying to open the vault. {error}'**
  String errorUnlockFileBody(Object error);

  /// Title of the dialog shown when a database cannot be opened, but AuthPass still has the version which was being saved when it was interrupted
  ///
  /// In en, this message translates to:
  /// **'Restore the last save?'**
  String get interruptedSaveTitle;

  /// Body of the dialog which offers to restore a database after saving it was interrupted
  ///
  /// In en, this message translates to:
  /// **'{fileName} is damaged, probably because saving it was interrupted. AuthPass kept the version it was saving on {date}, and your password opens it.\n\nRestoring replaces the damaged file.'**
  String interruptedSaveBody(String fileName, String date);

  /// Button which restores the version of the database AuthPass kept, or its changes
  ///
  /// In en, this message translates to:
  /// **'Restore'**
  String get interruptedSaveRestore;

  /// Body of the dialog which offers to restore the last changes. The database itself is intact, but still has the version from before the interrupted save
  ///
  /// In en, this message translates to:
  /// **'AuthPass was interrupted while it was saving {fileName} on {date}. Your last changes are not in the file, but AuthPass kept them.\n\nIf you do not restore them now, they are lost the next time you save.'**
  String unfinishedSaveBody(String fileName, String date);

  /// Error shown while filling a password into another app, where a damaged database cannot be restored
  ///
  /// In en, this message translates to:
  /// **'{fileName} is damaged, probably because saving it was interrupted. AuthPass kept a version which can be restored. Open the AuthPass app to do that.'**
  String interruptedSaveOpenApp(String fileName);

  /// Button which opens the database without the last changes
  ///
  /// In en, this message translates to:
  /// **'Don\'t restore'**
  String get unfinishedSaveDiscard;

  /// Body of the dialog which offers to restore the last changes. The changes are listed below it
  ///
  /// In en, this message translates to:
  /// **'AuthPass was interrupted while it was saving {fileName} on {date}. The file is fine, but {count, plural, =1{your last change is} other{your last {count} changes are}} not in it:'**
  String unfinishedSaveChangesBody(String fileName, String date, int count);

  /// Follows a list of the first few changes
  ///
  /// In en, this message translates to:
  /// **'{count, plural, other{and {count} more}}'**
  String unfinishedSaveMore(int count);

  /// Follows the changes which are not in the database
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{If you do not restore it now, it is lost the next time you save.} other{If you do not restore them now, they are lost the next time you save.}}'**
  String unfinishedSaveWarning(int count);

  /// Button which shows all changes AuthPass can restore
  ///
  /// In en, this message translates to:
  /// **'More info'**
  String get unfinishedSaveMoreInfo;

  /// First line of the screen which shows all changes AuthPass can restore
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{The file is fine. Only your last changes are not in it.} =1{The file is fine. Only your last change is not in it.} other{The file is fine. Only your last {count} changes are not in it.}}'**
  String unfinishedSaveSummary(int count);

  /// Label of the date on which the version in the file was saved
  ///
  /// In en, this message translates to:
  /// **'File saved'**
  String get unfinishedSaveFileDate;

  /// Label of a date. Shown if it is not known when the file was saved
  ///
  /// In en, this message translates to:
  /// **'Last change in the file'**
  String get unfinishedSaveLastChange;

  /// Label of the date on which AuthPass kept the version with the last changes
  ///
  /// In en, this message translates to:
  /// **'Kept by AuthPass'**
  String get unfinishedSaveKeptDate;

  /// Hint for deciding whether to restore a changed password
  ///
  /// In en, this message translates to:
  /// **'If you already changed a password on the website, you need the new one.'**
  String get unfinishedSavePasswordHint;

  /// Follows the changes which are restored
  ///
  /// In en, this message translates to:
  /// **'Everything else in the file stays.'**
  String get unfinishedSaveRest;

  /// Follows the changes which are restored, if entries were changed
  ///
  /// In en, this message translates to:
  /// **'The old values stay in the history of the entries.'**
  String get unfinishedSaveHistory;

  /// Opens a choice of databases to compare the current one with
  ///
  /// In en, this message translates to:
  /// **'Compare with another vault'**
  String get compareDatabasesAction;

  /// Explains “Compare with another database”
  ///
  /// In en, this message translates to:
  /// **'See what is different. Neither vault is changed.'**
  String get compareDatabasesActionSubtitle;

  /// Title above a list of databases. The user chooses the one to compare with
  ///
  /// In en, this message translates to:
  /// **'Compare “{name}” with'**
  String compareDatabasesChoose(String name);

  /// Heading above the databases which are open at the moment
  ///
  /// In en, this message translates to:
  /// **'Open in AuthPass'**
  String get compareDatabasesOpenFiles;

  /// Opens the file picker of the system, to compare a database which is not open
  ///
  /// In en, this message translates to:
  /// **'Choose a file…'**
  String get compareDatabasesChooseFile;

  /// Explains “Choose a file…”. The file is not added to the recently used ones
  ///
  /// In en, this message translates to:
  /// **'Opened only for this comparison'**
  String get compareDatabasesChooseFileSubtitle;

  /// Shown while a database is decrypted to compare it
  ///
  /// In en, this message translates to:
  /// **'Opening the vault…'**
  String get compareDatabasesOpening;

  /// Title of a dialog which asks for the master password of a database
  ///
  /// In en, this message translates to:
  /// **'Password for {name}'**
  String compareDatabasesPasswordTitle(String name);

  /// Explains why a password is needed to compare a file with an open database
  ///
  /// In en, this message translates to:
  /// **'The master password of “{name}” does not open this file. AuthPass uses what you enter only for this comparison and does not save it.'**
  String compareDatabasesPasswordBody(String name);

  /// Button which opens the file with the password and compares it
  ///
  /// In en, this message translates to:
  /// **'Compare'**
  String get compareDatabasesCompare;

  /// Title of the screen which lists what is different in two databases
  ///
  /// In en, this message translates to:
  /// **'Compare vaults'**
  String get compareDatabasesTitle;

  /// Label of the database which was changed earlier, next to its name
  ///
  /// In en, this message translates to:
  /// **'Older'**
  String get compareDatabasesOlder;

  /// Label of the database which was changed later, next to its name
  ///
  /// In en, this message translates to:
  /// **'Newer'**
  String get compareDatabasesNewer;

  /// Button which compares the two databases the other way round
  ///
  /// In en, this message translates to:
  /// **'Swap older and newer'**
  String get compareDatabasesSwap;

  /// Date of the last change in a database
  ///
  /// In en, this message translates to:
  /// **'Last change {date}'**
  String compareDatabasesLastChange(String date);

  /// How many differences two databases have. The list of them follows
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 difference} other{{count} differences}}'**
  String compareDatabasesCount(int count);

  /// Shown instead of a list of differences
  ///
  /// In en, this message translates to:
  /// **'These vaults have nothing in common'**
  String get compareDatabasesNothingInCommonTitle;

  /// Explains why two databases have nothing in common, although their entries can look the same
  ///
  /// In en, this message translates to:
  /// **'They were probably created separately. AuthPass recognizes an entry by its internal ID, so it does not match entries which were typed in or imported twice.'**
  String get compareDatabasesNothingInCommonBody;

  /// Label of the number of entries in a database
  ///
  /// In en, this message translates to:
  /// **'Entries in {name}'**
  String compareDatabasesEntries(String name);

  /// Result of a comparison of two databases
  ///
  /// In en, this message translates to:
  /// **'No differences'**
  String get compareDatabasesNoDifferencesTitle;

  /// Result of a comparison of two databases
  ///
  /// In en, this message translates to:
  /// **'Both vaults have the same content.'**
  String get compareDatabasesNoDifferencesBody;

  /// Title of the error dialog if a database cannot be compared
  ///
  /// In en, this message translates to:
  /// **'Unable to compare the vaults'**
  String get compareDatabasesErrorTitle;

  /// Body of the error dialog if a database cannot be compared
  ///
  /// In en, this message translates to:
  /// **'The chosen file may be damaged, or it may not be a KDBX file. No vault was changed.'**
  String get compareDatabasesErrorBody;

  /// Follows the result of a comparison of two databases
  ///
  /// In en, this message translates to:
  /// **'The recycle bin and a few rarely used settings are not compared.'**
  String get compareDatabasesNotCompared;

  /// Follows the result of a comparison, if one of the databases is damaged in this way
  ///
  /// In en, this message translates to:
  /// **'Some entries in {name} have the same internal ID. Only the first of them is compared.'**
  String compareDatabasesDuplicates(String name);

  /// Heading in a comparison of two databases
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 new entry} other{{count} new entries}}'**
  String comparisonAddedEntries(int count);

  /// Heading in a comparison of two databases
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 changed entry} other{{count} changed entries}}'**
  String comparisonChangedEntries(int count);

  /// Heading in a comparison of two databases
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 deleted entry} other{{count} deleted entries}}'**
  String comparisonDeletedEntries(int count);

  /// Heading in a comparison of two databases
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 moved entry} other{{count} moved entries}}'**
  String comparisonMovedEntries(int count);

  /// Heading in a comparison of two databases, for groups and settings
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 other change} other{{count} other changes}}'**
  String comparisonOtherChanges(int count);

  /// Says what happened to an entry
  ///
  /// In en, this message translates to:
  /// **'New entry'**
  String get comparisonAddedEntry;

  /// Says what happened to an entry
  ///
  /// In en, this message translates to:
  /// **'Deleted entry'**
  String get comparisonDeletedEntry;

  /// Says what happened to a group of entries
  ///
  /// In en, this message translates to:
  /// **'New group'**
  String get comparisonAddedGroup;

  /// Says what happened to a group of entries
  ///
  /// In en, this message translates to:
  /// **'Deleted group'**
  String get comparisonDeletedGroup;

  /// Says what is different in an entry, a group or the settings
  ///
  /// In en, this message translates to:
  /// **'Changed: {fields}'**
  String comparisonChanged(String fields);

  /// Says that an entry or group was moved to another group
  ///
  /// In en, this message translates to:
  /// **'Moved to {group}'**
  String comparisonMovedTo(String group);

  /// Name for the settings of the database in a list of changes
  ///
  /// In en, this message translates to:
  /// **'Vault settings'**
  String get comparisonDatabase;

  /// Label of the new value of a field, next to the old one
  ///
  /// In en, this message translates to:
  /// **'New'**
  String get comparisonNew;

  /// Label of the old value of a field, next to the new one
  ///
  /// In en, this message translates to:
  /// **'Old'**
  String get comparisonOld;

  /// Kind of a change in an entry
  ///
  /// In en, this message translates to:
  /// **'Attachment'**
  String get comparisonAttachment;

  /// Kind of a change in a group or database
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get comparisonName;

  /// Kind of a change in a group or database
  ///
  /// In en, this message translates to:
  /// **'Notes'**
  String get comparisonNotes;

  /// Kind of a change in an entry or group
  ///
  /// In en, this message translates to:
  /// **'Tags'**
  String get comparisonTags;

  /// Kind of a change in an entry or group
  ///
  /// In en, this message translates to:
  /// **'Icon'**
  String get comparisonIcon;

  /// Kind of a change in an entry or group
  ///
  /// In en, this message translates to:
  /// **'Expiry date'**
  String get comparisonExpiry;

  /// Kind of a change in a database
  ///
  /// In en, this message translates to:
  /// **'Default user name'**
  String get comparisonDefaultUserName;

  /// Kind of a change in an entry, whose current version is the same
  ///
  /// In en, this message translates to:
  /// **'Older versions'**
  String get comparisonHistory;

  /// Kind of a change which is not described any further
  ///
  /// In en, this message translates to:
  /// **'Other details'**
  String get comparisonOther;

  /// Hides a password again which was shown before
  ///
  /// In en, this message translates to:
  /// **'Hide protected field'**
  String get comparisonHideValue;

  /// Dialog action to continue to next step (e.g. credential screen when finished with master password)
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get dialogContinue;

  /// action button in error dialogs to send email to support with log file.
  ///
  /// In en, this message translates to:
  /// **'Send Error Report'**
  String get dialogSendErrorReport;

  /// action button in error dialog to open forum and create new topic.
  ///
  /// In en, this message translates to:
  /// **'Report Error in Forum/Help'**
  String get dialogReportErrorForum;

  /// First line of the text which is filled in when somebody reports an error in the forum. The user writes the answer below it, before the technical details.
  ///
  /// In en, this message translates to:
  /// **'What were you doing when this happened?'**
  String get forumReportQuestion;

  /// menu action: edit item (e.g. delete a group)
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get editAction;

  ///
  ///
  /// In en, this message translates to:
  /// **'The master password is used to securely encrypt your vault. Make sure to remember it, it can not be restored.'**
  String get masterPasswordDescription;

  ///
  ///
  /// In en, this message translates to:
  /// **'Unsaved Changes'**
  String get unsavedChangesWarningTitle;

  ///
  ///
  /// In en, this message translates to:
  /// **'There are still unsaved changes. Do you want to discard changes?'**
  String get unsavedChangesWarningBody;

  ///
  ///
  /// In en, this message translates to:
  /// **'Discard Changes'**
  String get unsavedChangesDiscardActionLabel;

  /// Shown when saving an entry would overwrite a field that changed during editing. The draft stays open.
  ///
  /// In en, this message translates to:
  /// **'A field you edited changed elsewhere. Nothing was saved. Copy any edits you want to keep, then discard your changes and reopen the entry.'**
  String get entryFieldConflict;

  /// Warning in an open editor when a database reload removed the entry or its parent group. The user can still copy their draft.
  ///
  /// In en, this message translates to:
  /// **'This entry was deleted elsewhere. Your edits can’t be saved here. Copy anything you want to keep before closing.'**
  String get entryDeletedElsewhere;

  /// menu action: restore an entry/group which was moved into the recycle bin.
  ///
  /// In en, this message translates to:
  /// **'Restore'**
  String get restoreFromRecycleBinAction;

  /// menu action: delete item (e.g. delete a group)
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get deleteAction;

  /// undo action label (e.g. in a snackbar after deleting a group, or some other action)
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get undoButtonLabel;

  /// save file, for example button displayed in entry details
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get saveButtonLabel;

  /// dialog title for entering WebDAV settings.
  ///
  /// In en, this message translates to:
  /// **'WebDAV Settings'**
  String get webDavSettings;

  ///
  ///
  /// In en, this message translates to:
  /// **'URL'**
  String get webDavUrlLabel;

  ///
  ///
  /// In en, this message translates to:
  /// **'Base Url to your WebDAV service.'**
  String get webDavUrlHelperText;

  ///
  ///
  /// In en, this message translates to:
  /// **'Please enter a URL'**
  String get webDavUrlValidatorError;

  ///
  ///
  /// In en, this message translates to:
  /// **'Please enter a valid url with http:// or https://'**
  String get webDavUrlValidatorInvalidUrlError;

  ///
  ///
  /// In en, this message translates to:
  /// **'Username'**
  String get webDavAuthUser;

  ///
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get webDavAuthPassword;

  /// In a list of places to open or save a vault, below the servers which are already there. Leads to signing in to another server or account. WebDAV and Nextcloud are product names.
  ///
  /// In en, this message translates to:
  /// **'Add WebDAV or Nextcloud'**
  String get storageAddWebDav;

  /// In a list of places to open or save a vault, below the accounts which are already there. Leads to signing in to another account of the same storage.
  ///
  /// In en, this message translates to:
  /// **'Add another {storage} account'**
  String storageAddAnother(String storage);

  /// Title of a dialog. Somebody had to sign in to an account again, but chose another account.
  ///
  /// In en, this message translates to:
  /// **'This is another account'**
  String get storageOtherAccountTitle;

  /// Text of a dialog. Somebody had to sign in to an account again, but chose another account.
  ///
  /// In en, this message translates to:
  /// **'You signed in as {account}, but AuthPass asked for {expected}. Nothing changed for the vaults there.'**
  String storageOtherAccount(String account, String expected);

  /// Text of a dialog. Somebody had to sign in to open their vaults, but chose an account without them.
  ///
  /// In en, this message translates to:
  /// **'You signed in as {account}. AuthPass didn’t find {vaults} there, so nothing changed.'**
  String storageOtherAccountVaults(String account, String vaults);

  /// In a dialog, below the text about another account. There is a button to add it.
  ///
  /// In en, this message translates to:
  /// **'You can also add {account}, and use both.'**
  String storageOtherAccountAdd(String account);

  /// In a dialog about another account than the one which was asked for. That one is already in the list of storages.
  ///
  /// In en, this message translates to:
  /// **'You have already added {account}. Open its vaults from there.'**
  String storageOtherAccountThere(String account);

  /// Button in a dialog about another account than the one which was asked for. Adds that one, too.
  ///
  /// In en, this message translates to:
  /// **'Add account'**
  String get storageOtherAccountAddButton;

  /// Title of a dialog. Somebody signed in, but AuthPass can’t tell whether their vaults are in this account.
  ///
  /// In en, this message translates to:
  /// **'Is this the right account?'**
  String get storageUnsureAccountTitle;

  /// Text of a dialog. Somebody signed in, but AuthPass can’t tell whether their vaults are in this account. The storage only gives access to vaults which somebody chose there.
  ///
  /// In en, this message translates to:
  /// **'You signed in as {account}. AuthPass didn’t find {vaults} there. It may only need your permission again, or you used another account for {count, plural, =1{it} other{them}}.'**
  String storageUnsureAccount(String account, String vaults, int count);

  /// Button in the dialog “Is this the right account?”. AuthPass then uses this account for these vaults.
  ///
  /// In en, this message translates to:
  /// **'It’s the right one'**
  String get storageUnsureAccountUse;

  /// Text of a dialog, after somebody added another account of a storage.
  ///
  /// In en, this message translates to:
  /// **'{account} is added. You find it wherever you choose a storage.'**
  String storageOtherAccountAdded(String account);

  /// Title of a message, after somebody tried to add another server or account of a cloud storage. storageNotAddedText or storageTooManyAccounts follows.
  ///
  /// In en, this message translates to:
  /// **'Not added'**
  String get storageNotAddedTitle;

  /// Below storageNotAddedTitle, if the encrypted storage of the system didn’t accept the sign-in.
  ///
  /// In en, this message translates to:
  /// **'AuthPass couldn’t save the new account on this device. Your other accounts are unchanged.'**
  String get storageNotAddedText;

  /// Below storageNotAddedTitle. An account goes away once somebody signed out and the list of recent vaults has no vault of it.
  ///
  /// In en, this message translates to:
  /// **'AuthPass can’t keep any more accounts on this device. Sign out of one which you no longer need, and remove its vaults from the list.'**
  String get storageTooManyAccounts;

  /// In the menu of the list of files on a WebDAV server, and the title of the page which it opens. For a server which moved to another address.
  ///
  /// In en, this message translates to:
  /// **'Change address'**
  String get storageChangeAddress;

  /// At the top of the page storageChangeAddress. Below are fields for the new address and the password.
  ///
  /// In en, this message translates to:
  /// **'For a server which has moved. Your vaults stay in the list, and AuthPass looks for each of them in the same folder at the new address.'**
  String get storageChangeAddressText;

  /// After somebody entered the new address of a server with storageChangeAddress, but it is the one of another server in the list.
  ///
  /// In en, this message translates to:
  /// **'You have already added {server}. Open your vaults from there.'**
  String storageAddressTaken(String server);

  /// Somebody wants to open a vault from the list of recent vaults. Its server has another address since, see storageChangeAddress, and there is no copy on this device to compare with.
  ///
  /// In en, this message translates to:
  /// **'AuthPass only knows where “{name}” was at an earlier address of {server}. To keep using it, open it from the list of files there.'**
  String storageMovedNoCopy(String server, String name);

  /// A vault can't be saved, because its server has another address, see storageChangeAddress, and the vault is missing there or another one has its place.
  ///
  /// In en, this message translates to:
  /// **'AuthPass didn’t find this vault at the current address of {server}. Nothing was overwritten. To keep your changes, save them to another file with “{saveAs}”.'**
  String storageMovedNotSaved(String server, String saveAs);

  /// Page in the settings. Lists the accounts of cloud storages and the servers where somebody keeps vaults.
  ///
  /// In en, this message translates to:
  /// **'Storage accounts'**
  String get storageAccountsTitle;

  /// Below storageAccountsTitle in the settings. How many of the accounts need a sign-in before something can be saved there.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 needs a sign-in} other{{count} need a sign-in}}'**
  String storageAccountsNeedSignIn(int count);

  /// Below storageAccountsTitle in the settings, if no account needs a sign-in.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No accounts yet} =1{1 account} other{{count} accounts}}'**
  String storageAccountsCount(int count);

  /// Heading on the page storageAccountsTitle, above the accounts which need a sign-in.
  ///
  /// In en, this message translates to:
  /// **'Sign in to save changes'**
  String get storageAccountsToSignIn;

  /// Heading on the page storageAccountsTitle, above all other accounts.
  ///
  /// In en, this message translates to:
  /// **'Signed in'**
  String get storageAccountsSignedIn;

  /// Below the name of an account on the page storageAccountsTitle. Says which vaults are stored there.
  ///
  /// In en, this message translates to:
  /// **'For {vaults}'**
  String storageAccountFor(String vaults);

  /// Below the name of an account on the page storageAccountsTitle, for example “jane, for Personal and Family”. The account is a user name or the name of a storage such as Google Drive.
  ///
  /// In en, this message translates to:
  /// **'{account}, for {vaults}'**
  String storageAccountOfFor(String account, String vaults);

  /// Below the name of an account on the page storageAccountsTitle, if no vault on this device is stored there.
  ///
  /// In en, this message translates to:
  /// **'No vaults from here'**
  String get storageAccountNoVaults;

  /// The names of two vaults within a sentence.
  ///
  /// In en, this message translates to:
  /// **'{first} and {second}'**
  String storageVaultsTwo(String first, String second);

  /// The names of two vaults within a sentence, and how many others there are.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{first}, {second} and 1 more} other{{first}, {second} and {count} more}}'**
  String storageVaultsMore(String first, String second, int count);

  /// Below an account on the page storageAccountsTitle. The storage did not accept the sign-in the last time. Next to it is the button saveSignInButton.
  ///
  /// In en, this message translates to:
  /// **'Sign-in was refused'**
  String get storageSignInRefused;

  /// Below an account on the page storageAccountsTitle. Next to it is the button saveSignInButton.
  ///
  /// In en, this message translates to:
  /// **'Signed out'**
  String get storageSignedOut;

  /// Below an account on the page storageAccountsTitle, if the encrypted storage of the system doesn’t work, for example because the keyring is locked.
  ///
  /// In en, this message translates to:
  /// **'Sign-in can’t be read on this device'**
  String get storageSignInUnreadable;

  /// Button on the page storageAccountsTitle, and the title of the list which it opens. Leads to signing in to a storage.
  ///
  /// In en, this message translates to:
  /// **'Add an account'**
  String get storageAddAccount;

  /// Below storageAddAccount.
  ///
  /// In en, this message translates to:
  /// **'Your own server, Google Drive and more'**
  String get storageAddAccountHint;

  /// On the page storageAccountsTitle, if there are no accounts yet. Above the button storageAddAccount.
  ///
  /// In en, this message translates to:
  /// **'You can keep a vault on your own server, or in a storage such as Google Drive, OneDrive or Dropbox. Then you can open it on your other devices, too.'**
  String get storageAccountsNone;

  /// Like storageAccountsNone, for a version of AuthPass which only has WebDAV.
  ///
  /// In en, this message translates to:
  /// **'You can keep a vault on your own server, with WebDAV or Nextcloud. Then you can open it on your other devices, too.'**
  String get storageAccountsNoneServer;

  /// Link at the end of the page storageAccountsTitle, leads to the page about the account of AuthPass Cloud.
  ///
  /// In en, this message translates to:
  /// **'Your AuthPass Cloud account has its own page'**
  String get storageAccountsCloud;

  /// Heading on the page about an account of a storage, above the vaults which are stored there.
  ///
  /// In en, this message translates to:
  /// **'Vaults from here'**
  String get storageVaultsHere;

  /// Below the name of a vault on the page about an account of a storage. The vault is unlocked.
  ///
  /// In en, this message translates to:
  /// **'Open now'**
  String get storageVaultOpen;

  /// Below the name of a vault on the page about an account of a storage. The time is timeToday, timeYesterday or a date.
  ///
  /// In en, this message translates to:
  /// **'Last opened {time}'**
  String storageVaultLastOpened(String time);

  /// Below the name of a vault on the page about an account of a storage, if nobody is signed in there. When the copy for reading offline was saved. The time is timeToday, timeYesterday or a date.
  ///
  /// In en, this message translates to:
  /// **'Saved on this device, {time}'**
  String storageVaultCopy(String time);

  /// Heading on the page about an account of a storage, above the user name and the address.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get storageAccountHeading;

  /// Above the address of a server on the page about an account of a storage.
  ///
  /// In en, this message translates to:
  /// **'Address'**
  String get storageAddress;

  /// Button next to storageAddress, opens the page storageChangeAddress.
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get storageAddressChange;

  /// At the top of the page about an account of a storage.
  ///
  /// In en, this message translates to:
  /// **'{storage} refused the sign-in'**
  String storageRefusedTitle(String storage);

  /// At the top of the page about an account of a storage.
  ///
  /// In en, this message translates to:
  /// **'You are signed out of {storage}'**
  String storageSignedOutTitle(String storage);

  /// At the top of the page about an account of a storage, if the encrypted storage of the system doesn’t work, for example because the keyring is locked.
  ///
  /// In en, this message translates to:
  /// **'AuthPass can’t read your sign-in on this device'**
  String get storageUnreadableTitle;

  /// Below storageRefusedTitle, storageSignedOutTitle or storageUnreadableTitle. Names the vaults of the account.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{vaults} still opens with the copy saved on this device. To save changes, sign in again.} other{{vaults} still open with the copies saved on this device. To save changes, sign in again.}}'**
  String storageSignInToSave(int count, String vaults);

  /// Like storageSignInToSave, if there isn’t a copy of each vault on this device.
  ///
  /// In en, this message translates to:
  /// **'To open your vaults from here and to save changes, sign in again.'**
  String get storageSignInToOpen;

  /// Like storageSignInToSave, if no vault on this device is stored there.
  ///
  /// In en, this message translates to:
  /// **'To open a vault from here, sign in again.'**
  String get storageSignInToUse;

  /// Button below storageSignInToSave, and below storageNotSavedSignIn.
  ///
  /// In en, this message translates to:
  /// **'Sign in again'**
  String get storageSignInAgain;

  /// Below the row mailSignOut on the page about an account of a storage.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{vault} can stay in your list} other{Your vaults can stay in your list}}'**
  String storageSignOutKeeps(int count, String vault);

  /// Title of a question.
  ///
  /// In en, this message translates to:
  /// **'Sign out of {storage}?'**
  String storageSignOutTitle(String storage);

  /// Below storageSignOutTitle.
  ///
  /// In en, this message translates to:
  /// **'None of the vaults on this device are stored there.'**
  String get storageSignOutNoVaults;

  /// Below storageSignOutTitle. The choices are storageSignOutKeep and storageSignOutRemove.
  ///
  /// In en, this message translates to:
  /// **'What should happen to {vaults}?'**
  String storageSignOutVaults(String vaults);

  /// Choice below storageSignOutVaults, chosen from the start. The list is the one of recent vaults.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Keep it in the list} other{Keep them in the list}}'**
  String storageSignOutKeep(int count);

  /// Below storageSignOutKeep.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{It opens with the copy saved on this device. To save changes, sign in again.} other{They open with the copies saved on this device. To save changes, sign in again.}}'**
  String storageSignOutKeepText(int count);

  /// Below storageSignOutKeep, if there isn't a copy on this device of each vault.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{To open it later, sign in again.} other{To open all of them later, sign in again.}}'**
  String storageSignOutKeepNoCopy(int count);

  /// Title of a question while signing out of a storage and removing its vaults. This device may have the only current version of them.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{vaults} may only be up to date here} other{{vaults} may only be up to date here}}'**
  String storageOnlyHereTitle(int count, String vaults);

  /// Below storageOnlyHereTitle. For example, the address of the server was changed, and the vault was not found there yet.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{AuthPass doesn’t know whether {storage} has the current version of {vaults}. If you remove it, the copy on this device is deleted.} other{AuthPass doesn’t know whether {storage} has the current versions of {vaults}. If you remove them, the copies on this device are deleted.}}'**
  String storageOnlyHereText(int count, String vaults, String storage);

  /// Button below storageOnlyHereText.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Keep it and sign out} other{Keep them and sign out}}'**
  String storageOnlyHereKeep(int count);

  /// Button below storageOnlyHereText. Signs out and deletes the copies.
  ///
  /// In en, this message translates to:
  /// **'Remove anyway'**
  String get storageOnlyHereRemove;

  /// Title of a message after signing out of a storage.
  ///
  /// In en, this message translates to:
  /// **'Not everything was removed'**
  String get storageNotRemovedTitle;

  /// Below storageNotRemovedTitle.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{You are signed out, but AuthPass couldn’t remove {vaults} from this device.} other{You are signed out, but AuthPass couldn’t remove {vaults} from this device.}}'**
  String storageNotRemovedText(int count, String vaults);

  /// Choice below storageSignOutVaults.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Remove it from the list} other{Remove them from the list}}'**
  String storageSignOutRemove(int count);

  /// Below storageSignOutRemove, says which vaults are open and get closed. Followed by storageSignOutRemoveText.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{vaults} is closed.} other{{vaults} are closed.}}'**
  String storageSignOutCloses(int count, String vaults);

  /// Below storageSignOutRemove.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{The copy on this device is deleted. Nothing is deleted where the vault is stored.} other{The copies on this device are deleted. Nothing is deleted where the vaults are stored.}}'**
  String storageSignOutRemoveText(int count);

  /// Button if storageSignOutRemove is chosen.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Sign out and remove vault} other{Sign out and remove vaults}}'**
  String storageSignOutRemoveButton(int count);

  /// Title of a question while signing out of a storage.
  ///
  /// In en, this message translates to:
  /// **'Save {vaults} first?'**
  String storageSaveFirstTitle(String vaults);

  /// Below storageSaveFirstTitle.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{vaults} has changes that aren’t saved yet. After signing out, they can’t be saved to {storage}.} other{{vaults} have changes that aren’t saved yet. After signing out, they can’t be saved to {storage}.}}'**
  String storageSaveFirstText(int count, String vaults, String storage);

  /// Button below storageSaveFirstText.
  ///
  /// In en, this message translates to:
  /// **'Save and sign out'**
  String get storageSaveAndSignOut;

  /// Title after storageSaveAndSignOut did not work. Nobody is signed out yet.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{vaults} wasn’t saved} other{{vaults} weren’t saved}}'**
  String storageNotSavedTitle(int count, String vaults);

  /// Below storageNotSavedTitle, if there is no connection.
  ///
  /// In en, this message translates to:
  /// **'AuthPass can’t reach {storage} right now. You are still signed in.'**
  String storageNotSavedOffline(String storage);

  /// Below storageNotSavedTitle.
  ///
  /// In en, this message translates to:
  /// **'{storage} needs you to sign in again before something can be saved.'**
  String storageNotSavedSignIn(String storage);

  /// Below storageNotSavedTitle, for any other reason.
  ///
  /// In en, this message translates to:
  /// **'Saving to {storage} didn’t work. You are still signed in.'**
  String storageNotSavedOther(String storage);

  /// Below the reason why saving did not work, if the vaults get closed and removed from the list.
  ///
  /// In en, this message translates to:
  /// **'If you sign out without saving, your last changes in {vaults} are lost.'**
  String storageChangesLostClosed(String vaults);

  /// Below the reason why saving did not work, if the vaults stay open.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{If you sign out without saving, your last changes in {vaults} are lost once it is closed, unless you sign in again and save before.} other{If you sign out without saving, your last changes in {vaults} are lost once they are closed, unless you sign in again and save before.}}'**
  String storageChangesLostLater(int count, String vaults);

  /// Button below storageChangesLostClosed and storageChangesLostLater.
  ///
  /// In en, this message translates to:
  /// **'Sign out without saving'**
  String get storageSignOutWithoutSaving;

  /// On the page storageChangeAddress, above the address of the server.
  ///
  /// In en, this message translates to:
  /// **'Current address'**
  String get storageAddressNow;

  /// Field on the page storageChangeAddress.
  ///
  /// In en, this message translates to:
  /// **'New address'**
  String get storageAddressNew;

  /// Below the name of a vault on the page storageChangeAddress. AuthPass looks for the vault at the new address right away.
  ///
  /// In en, this message translates to:
  /// **'Checked now, as it is open'**
  String get storageAddressCheckedNow;

  /// Below the name of a vault on the page storageChangeAddress.
  ///
  /// In en, this message translates to:
  /// **'Checked the next time you open it'**
  String get storageAddressCheckedLater;

  /// Below the vaults on the page storageChangeAddress.
  ///
  /// In en, this message translates to:
  /// **'AuthPass only uses the new address for a vault after finding the same vault there.'**
  String get storageAddressSafe;

  /// Button on the page storageChangeAddress.
  ///
  /// In en, this message translates to:
  /// **'Check and change'**
  String get storageAddressCheck;

  ///
  ///
  /// In en, this message translates to:
  /// **'Successfully merged vault'**
  String get mergeSuccessDialogTitle;

  ///
  ///
  /// In en, this message translates to:
  /// **'Conflict detected while saving {fileName}, it was merged successfully with the remote file: \n\n{mergeSummary}'**
  String mergeSuccessDialogMessage(Object fileName, Object mergeSummary);

  ///
  ///
  /// In en, this message translates to:
  /// **'Please enter a valid email address.'**
  String get authPassCloudAuthEmailInvalid;

  /// title in the app bar for the groups list
  ///
  /// In en, this message translates to:
  /// **'Groups'**
  String get groupListAppBarTitle;

  ///
  ///
  /// In en, this message translates to:
  /// **'Clear Biometric Storage'**
  String get clearQuickUnlock;

  ///
  ///
  /// In en, this message translates to:
  /// **'Remove saved master passwords'**
  String get clearQuickUnlockSubtitle;

  ///
  ///
  /// In en, this message translates to:
  /// **'Unlock Vaults'**
  String get unlock;

  /// delete quick unlock (passwords stored in biometric storage)
  ///
  /// In en, this message translates to:
  /// **'Close vaults'**
  String get closePasswordFiles;

  /// Asks before the master passwords which were saved for fingerprint or face unlock are removed
  ///
  /// In en, this message translates to:
  /// **'All vaults close. After that, you need the master password to open them again.'**
  String get clearQuickUnlockConfirm;

  /// Button which removes the saved master passwords
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get clearQuickUnlockAction;

  ///
  ///
  /// In en, this message translates to:
  /// **'Removed saved master passwords from biometric storage.'**
  String get clearQuickUnlockSuccess;

  /// No description provided for @diacOptIn.
  ///
  /// In en, this message translates to:
  /// **'Opt in to In-App News, Surveys.'**
  String get diacOptIn;

  /// No description provided for @diacOptInSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Will occasionally send a network request to fetch news.'**
  String get diacOptInSubtitle;

  /// Preference which opens the settings of a browser, where the user has to allow third party autofill services.
  ///
  /// In en, this message translates to:
  /// **'Enable AutoFill in {browserName}'**
  String browserAutofillThirdPartyModeTitle(String browserName);

  /// Explains why autofill does not work inside a browser.
  ///
  /// In en, this message translates to:
  /// **'{browserName} currently uses its own password manager. Tap to open its settings and select “Autofill using another service”, then restart {browserName}.'**
  String browserAutofillThirdPartyModeSubtitle(String browserName);

  /// creating new kdbx file, prompt
  ///
  /// In en, this message translates to:
  /// **'Name of your new vault'**
  String get nameNewPasswordDatabase;

  /// Error message when no password database name is given.
  ///
  /// In en, this message translates to:
  /// **'Please enter a name for your new vault.'**
  String get validatorNameMissing;

  /// DEPRECATED FOR NOW help text for master password when creating new password database
  ///
  /// In en, this message translates to:
  /// **'Select a secure master Password. Make sure to remember it.'**
  String get masterPasswordHelpText;

  /// Creating new file: input field for master password
  ///
  /// In en, this message translates to:
  /// **'Master Password'**
  String get inputMasterPasswordText;

  /// Text displayed when master password is empty while creating new password database
  ///
  /// In en, this message translates to:
  /// **'Please enter a secure, rememberable password.'**
  String get masterPasswordMissingCreate;

  /// dialog title for error message when creating a new database with a name which already exists.
  ///
  /// In en, this message translates to:
  /// **'File Exists'**
  String get databaseExistsError;

  /// dialog body for error message when creating a new database with a name which already exists.
  ///
  /// In en, this message translates to:
  /// **'Error while trying to create vault {filePath}. File already exists. Please choose another name.'**
  String databaseExistsErrorDescription(Object filePath);

  /// Default database name when creating a new database file. (WITHOUT .kdbx extension)
  ///
  /// In en, this message translates to:
  /// **'Personal'**
  String get databaseCreateDefaultName;

  /// preferences: dynamically load website icons
  ///
  /// In en, this message translates to:
  /// **'Load website icons'**
  String get preferenceDynamicLoadIcons;

  /// Setting “Load website icons”: tells what is sent to whom. The request goes to the server of AuthPass, not to the website.
  ///
  /// In en, this message translates to:
  /// **'Sends the address in the field {urlFieldName} to the AuthPass server, which finds the icon.'**
  String preferenceDynamicLoadIconsSubtitle(Object urlFieldName);

  /// Title of the form which changes an entry. Also the name of its shortcut.
  ///
  /// In en, this message translates to:
  /// **'Edit entry'**
  String get entryEditTitle;

  /// Title of the form for an entry which was just added.
  ///
  /// In en, this message translates to:
  /// **'New entry'**
  String get entryNewTitle;

  /// Replaces the name of a value for a moment after it was copied, for example instead of Password. Keep it short.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get entryCopied;

  /// Tooltip and name of a button which copies a value of an entry.
  ///
  /// In en, this message translates to:
  /// **'Copy {fieldName}'**
  String entryCopyValue(String fieldName);

  /// Text on the button which copies the password. Keep it short.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get entryCopyAction;

  /// Tooltip of the button which shows a hidden value of an entry.
  ///
  /// In en, this message translates to:
  /// **'Show {fieldName}'**
  String entryShowValue(String fieldName);

  /// Tooltip of the button which hides a shown value of an entry again.
  ///
  /// In en, this message translates to:
  /// **'Hide {fieldName}'**
  String entryHideValue(String fieldName);

  /// What a screen reader says for the dots in place of a password.
  ///
  /// In en, this message translates to:
  /// **'hidden'**
  String get entryValueHidden;

  /// In place of the user name or the password of an entry which has none.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get entryValueNone;

  /// In place of a value of an entry which can’t be decoded.
  ///
  /// In en, this message translates to:
  /// **'This value is damaged and can’t be shown.'**
  String get entryValueUnreadable;

  /// Name of the one-time code (2FA) of an entry.
  ///
  /// In en, this message translates to:
  /// **'Code'**
  String get entryCode;

  /// Name of the one-time code (2FA) of an entry, and for how many seconds it is still valid.
  ///
  /// In en, this message translates to:
  /// **'Code, {seconds} s'**
  String entryCodeSeconds(int seconds);

  /// Tooltip of the button which opens the website of an entry in the browser.
  ///
  /// In en, this message translates to:
  /// **'Open website'**
  String get entryOpenWebsite;

  /// Below the word “Website”, in place of the website of an entry which has none. A tap opens the form to add it.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get entryAddWebsite;

  /// Heading above the files which are attached to an entry.
  ///
  /// In en, this message translates to:
  /// **'Attachments'**
  String get entryAttachments;

  /// Label before the name of the vault which an entry is in.
  ///
  /// In en, this message translates to:
  /// **'Vault'**
  String get entryVault;

  /// Below the password of an entry. A tap shows the passwords which it had before.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Earlier password} other{{count} earlier passwords}}'**
  String earlierPassword(int count);

  /// Below the password of an entry. A tap shows the user names which it had before.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Earlier user name} other{{count} earlier user names}}'**
  String earlierUserName(int count);

  /// In an entry whose one-time code was set up again or removed. A tap shows when that was, but not the old code.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Earlier one-time code (TOTP)} other{{count} earlier one-time codes (TOTP)}}'**
  String earlierCode(int count);

  /// In an entry whose passkey was replaced or removed. A tap shows the passkeys which it had before.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Earlier passkey} other{{count} earlier passkeys}}'**
  String earlierPasskey(int count);

  /// Right below a field of an entry, for example the notes. A tap shows what was in there before.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Earlier value} other{{count} earlier values}}'**
  String earlierValue(int count);

  /// In place of a field which an entry has no more. A tap shows what was in there before.
  ///
  /// In en, this message translates to:
  /// **'{field}, removed'**
  String earlierRemoved(String field);

  /// Below the last password which an entry had before. A tap shows the ones before that.
  ///
  /// In en, this message translates to:
  /// **'{count} more'**
  String earlierMore(int count);

  /// Hides the passwords again which earlierMore showed.
  ///
  /// In en, this message translates to:
  /// **'Show less'**
  String get earlierLess;

  /// Above a value which an entry had before.
  ///
  /// In en, this message translates to:
  /// **'Until {time}'**
  String earlierUntil(String time);

  /// Above the last password of an entry, right below the current one, if it was changed in the last few days.
  ///
  /// In en, this message translates to:
  /// **'Password until {time}'**
  String earlierPasswordUntil(String time);

  /// Full name of the one-time code of an entry, in its history.
  ///
  /// In en, this message translates to:
  /// **'One-time code (TOTP)'**
  String get entryCodeTotp;

  /// In place of a value which an entry didn’t have at that time, for example below “Password” and “Before”.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get entryPartNone;

  /// At the end of an entry, below when it was changed. A tap shows its history.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 earlier version} other{{count} earlier versions}}'**
  String entryVersions(int count);

  /// At the end of an entry. A tap shows its history.
  ///
  /// In en, this message translates to:
  /// **'Changed {time}'**
  String entryChangedAt(String time);

  /// Leads to what happened in a vault: which entries were changed, added, moved or deleted, and when.
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get historyTitle;

  /// Below historyTitle on the page about a vault.
  ///
  /// In en, this message translates to:
  /// **'See what changed, and use old passwords again'**
  String get historyHint;

  /// In the empty search field above the history of a vault.
  ///
  /// In en, this message translates to:
  /// **'Find in the history'**
  String get historySearch;

  /// In the history of a vault or of an entry in which nothing happened yet.
  ///
  /// In en, this message translates to:
  /// **'What you change from now on shows up here.'**
  String get historyEmpty;

  /// In place of the history, if the search finds nothing.
  ///
  /// In en, this message translates to:
  /// **'Nothing in the history fits your search.'**
  String get historyNothingFound;

  /// Beside the history of a vault, until somebody opens a change in it.
  ///
  /// In en, this message translates to:
  /// **'Choose a change'**
  String get historyChoose;

  /// Below the history of a vault or of an entry.
  ///
  /// In en, this message translates to:
  /// **'Each entry keeps its last {count, plural, =1{version} other{{count} versions}}. Older changes and some moves are missing here.'**
  String historyEndVersions(int count);

  /// Below the history of a vault which keeps all versions of its entries.
  ///
  /// In en, this message translates to:
  /// **'Some earlier moves are missing here.'**
  String get historyEnd;

  /// What happened to an entry. The names are what the app or the user calls the values, so they can stand anywhere in a sentence, but can’t be declined.
  ///
  /// In en, this message translates to:
  /// **'{names} changed'**
  String historyPartsChanged(String names);

  /// Like historyPartsChanged, if the entry had none of these values before.
  ///
  /// In en, this message translates to:
  /// **'{names} added'**
  String historyPartsAdded(String names);

  /// Like historyPartsChanged, if the entry has none of these values any more.
  ///
  /// In en, this message translates to:
  /// **'{names} removed'**
  String historyPartsRemoved(String names);

  /// The names in historyPartsChanged, if there are many.
  ///
  /// In en, this message translates to:
  /// **'{names} and {count} more'**
  String historyPartsMore(String names, int count);

  /// In the history, below the title of an entry: when it was added.
  ///
  /// In en, this message translates to:
  /// **'New entry'**
  String get historyNewEntry;

  /// In the history, below how many entries were added at the same time, for example by an import.
  ///
  /// In en, this message translates to:
  /// **'Added'**
  String get historyAdded;

  /// In the history, below the name of an entry or group: what happened to it.
  ///
  /// In en, this message translates to:
  /// **'Put in the trash'**
  String get historyTrashed;

  /// In the history, below the name of an entry or group: what happened to it.
  ///
  /// In en, this message translates to:
  /// **'Taken out of the trash'**
  String get historyRestored;

  /// In the history, below the name of an entry or group. Both are the names of groups.
  ///
  /// In en, this message translates to:
  /// **'Moved from {from} to {to}'**
  String historyMoved(String from, String to);

  /// Like historyMoved, if nobody knows from where.
  ///
  /// In en, this message translates to:
  /// **'Moved to {to}'**
  String historyMovedTo(String to);

  /// In the history, above historyDeleted. The vault doesn’t say which.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 entry or group} other{{count} entries or groups}}'**
  String historyDeletedCount(int count);

  /// In the history, below how many entries and groups were deleted from the trash.
  ///
  /// In en, this message translates to:
  /// **'Deleted for good'**
  String get historyDeleted;

  /// Explains what was deleted from the trash.
  ///
  /// In en, this message translates to:
  /// **'Nothing is left of them in this vault. It only says when it happened.'**
  String get historyDeletedHint;

  /// In the history, above historyMasterPasswordChanged.
  ///
  /// In en, this message translates to:
  /// **'Master password'**
  String get historyMasterPassword;

  /// In the history, below “Master password”. A key file or the encryption can have changed instead.
  ///
  /// In en, this message translates to:
  /// **'Changed'**
  String get historyMasterPasswordChanged;

  /// Explains what it means that the master password was changed.
  ///
  /// In en, this message translates to:
  /// **'Older copies of this vault still open only with the master password from before.'**
  String get historyMasterPasswordHint;

  /// Above the value which an entry had before a change.
  ///
  /// In en, this message translates to:
  /// **'Before'**
  String get historyBefore;

  /// Above the value which an entry got with a change.
  ///
  /// In en, this message translates to:
  /// **'After'**
  String get historyAfter;

  /// Like historyAfter, if the entry still has this value.
  ///
  /// In en, this message translates to:
  /// **'After, still in use'**
  String get historyAfterCurrent;

  /// Button below an earlier password of an entry. Replaces the current one with it.
  ///
  /// In en, this message translates to:
  /// **'Use the old password again'**
  String get historyUseOldPassword;

  /// Button below an earlier one-time code of an entry. Replaces the current one with it.
  ///
  /// In en, this message translates to:
  /// **'Use the old setup again'**
  String get historyUseOldCode;

  /// Button below an earlier passkey of an entry. Replaces the current one with it.
  ///
  /// In en, this message translates to:
  /// **'Bring the passkey back'**
  String get historyUseOldPasskey;

  /// Button below an earlier value of an entry, for example its notes. Replaces the current one with it.
  ///
  /// In en, this message translates to:
  /// **'Use the old value again'**
  String get historyUseOldValue;

  /// Below historyUseOldCode and historyUseOldPasskey.
  ///
  /// In en, this message translates to:
  /// **'Works as long as the website still knows it.'**
  String get historyOldKeyHint;

  /// Button below something which happened in the vault. Leads to rollbackTitle.
  ///
  /// In en, this message translates to:
  /// **'Take the whole vault back to before this'**
  String get rollbackAction;

  /// Below rollbackAction.
  ///
  /// In en, this message translates to:
  /// **'You see first what that changes.'**
  String get rollbackActionHint;

  /// Above a list of what changes if the whole vault becomes as it was at that time.
  ///
  /// In en, this message translates to:
  /// **'Go back to before {time}?'**
  String rollbackTitle(String time);

  /// Button below rollbackTitle. Makes the whole vault as it was then.
  ///
  /// In en, this message translates to:
  /// **'Go back'**
  String get rollbackConfirm;

  /// Message after rollbackConfirm, with a button to undo it.
  ///
  /// In en, this message translates to:
  /// **'The vault went back to before {time}'**
  String rollbackDone(String time);

  /// Message after rollbackConfirm in place of rollbackDone, if something had to stay as it is. With a button to undo it.
  ///
  /// In en, this message translates to:
  /// **'The vault went back to before {time}, but some things stay as they are now'**
  String rollbackDonePartly(String time);

  /// Below what changes if the vault goes back.
  ///
  /// In en, this message translates to:
  /// **'The vault doesn’t know in which group this was, so it stays where it is: {what}'**
  String rollbackUnplaced(String what);

  /// Below what changes if the vault goes back. Only about groups.
  ///
  /// In en, this message translates to:
  /// **'This was added later, but stays because something older is in it: {what}'**
  String rollbackKept(String what);

  /// Below what changes if the vault goes back. Going back never puts older entries and groups in the trash.
  ///
  /// In en, this message translates to:
  /// **'This may have been in the trash then, but stays where it is: {what}'**
  String rollbackOutside(String what);

  /// Above what changes if the vault goes back. The user already agreed, but for example another device changed something just then, so AuthPass asks again.
  ///
  /// In en, this message translates to:
  /// **'The vault has changed in the meantime. This is what goes back now.'**
  String get rollbackChanged;

  /// Heading above what comes out of the trash if the vault goes back.
  ///
  /// In en, this message translates to:
  /// **'Out of the trash: {what}'**
  String rollbackRestored(String what);

  /// Heading above the entries which get older values, for example a password, if the vault goes back.
  ///
  /// In en, this message translates to:
  /// **'Older values: {what}'**
  String rollbackValues(String what);

  /// Heading above what goes back to another group if the vault goes back.
  ///
  /// In en, this message translates to:
  /// **'Move back: {what}'**
  String rollbackMoved(String what);

  /// Heading above what goes to the trash if the vault goes back, because it was added later.
  ///
  /// In en, this message translates to:
  /// **'Into the trash: {what}'**
  String rollbackTrashed(String what);

  /// Warning before the vault goes back.
  ///
  /// In en, this message translates to:
  /// **'{name} loses its passkey. The history keeps it.'**
  String rollbackLosesPasskey(String name);

  /// Warning before the vault goes back.
  ///
  /// In en, this message translates to:
  /// **'{name} gets an older passkey. It may not work any more.'**
  String rollbackOlderPasskey(String name);

  /// Warning before the vault goes back.
  ///
  /// In en, this message translates to:
  /// **'{name} loses its one-time code (TOTP). The history keeps it.'**
  String rollbackLosesCode(String name);

  /// Warning before the vault goes back.
  ///
  /// In en, this message translates to:
  /// **'{name} gets an older one-time code (TOTP). It may not work any more.'**
  String rollbackOlderCode(String name);

  /// Below what changes if the vault goes back.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 entry stays as it is, because its version from then is gone.} other{{count} entries stay as they are, because their versions from then are gone.}}'**
  String rollbackUnknown(int count);

  /// Below what changes if the vault goes back.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 entry or group which was deleted for good since then stays deleted.} other{{count} entries or groups which were deleted for good since then stay deleted.}}'**
  String rollbackDeletedForGood(int count);

  /// Below what changes if the vault goes back, if the master password was changed since then.
  ///
  /// In en, this message translates to:
  /// **'The master password stays the current one.'**
  String get rollbackMasterPassword;

  /// Warning before the vault goes back, if it keeps no older versions of entries.
  ///
  /// In en, this message translates to:
  /// **'{name} loses its passkey for good.'**
  String rollbackLosesPasskeyForGood(String name);

  /// Warning before the vault goes back, if it keeps no older versions of entries.
  ///
  /// In en, this message translates to:
  /// **'{name} loses its one-time code (TOTP) for good.'**
  String rollbackLosesCodeForGood(String name);

  /// Below what changes if the vault goes back, in place of rollbackNothingLost.
  ///
  /// In en, this message translates to:
  /// **'This vault keeps no older versions. You can undo this only until you lock it.'**
  String get rollbackNoVersions;

  /// Below what changes if the vault goes back.
  ///
  /// In en, this message translates to:
  /// **'What you have today stays in the history or in the trash, and you can undo this.'**
  String get rollbackNothingLost;

  /// Button in the history. Moves an entry or group back to where it was.
  ///
  /// In en, this message translates to:
  /// **'Move back to {group}'**
  String historyMoveBack(String group);

  /// Within a sentence, for example “Until today, 08:47”.
  ///
  /// In en, this message translates to:
  /// **'today, {time}'**
  String timeToday(String time);

  /// Within a sentence, for example “Until yesterday, 21:05”.
  ///
  /// In en, this message translates to:
  /// **'yesterday, {time}'**
  String timeYesterday(String time);

  /// In place of an earlier one-time code of an entry, as the code itself changes all the time.
  ///
  /// In en, this message translates to:
  /// **'Set up {time}'**
  String earlierCodeSince(String time);

  /// In place of an earlier one-time code of an entry, if nobody knows when it was set up.
  ///
  /// In en, this message translates to:
  /// **'An earlier setup'**
  String get earlierCodeSetup;

  /// Button beside a value which an entry had before. Replaces the current value with it.
  ///
  /// In en, this message translates to:
  /// **'Use again'**
  String get earlierUseAgain;

  /// Message after an earlier password of an entry replaced the current one.
  ///
  /// In en, this message translates to:
  /// **'The old password is back'**
  String get earlierPasswordBack;

  /// Message after an earlier setup of the one-time code of an entry replaced the current one.
  ///
  /// In en, this message translates to:
  /// **'The old one-time code (TOTP) is back'**
  String get earlierCodeBack;

  /// Message after an entry got a passkey again which it had before.
  ///
  /// In en, this message translates to:
  /// **'The passkey is back'**
  String get earlierPasskeyBack;

  /// Message after an earlier value of a field of an entry replaced the current one.
  ///
  /// In en, this message translates to:
  /// **'“{field}” has its old value again'**
  String earlierValueBack(String field);

  /// Message after an entry got a file again which was attached to it before.
  ///
  /// In en, this message translates to:
  /// **'“{name}” is attached again'**
  String earlierAttachmentBack(String name);

  /// Label before the date and time of the last change of an entry.
  ///
  /// In en, this message translates to:
  /// **'Changed'**
  String get entryChanged;

  ///
  ///
  /// In en, this message translates to:
  /// **'Vault:'**
  String get entryInfoFile;

  ///
  ///
  /// In en, this message translates to:
  /// **'Last Modified:'**
  String get entryInfoLastModified;

  ///
  ///
  /// In en, this message translates to:
  /// **'{count} bytes, stored on AuthPass Cloud'**
  String sizeBytesStoredAuthPassCloud(Object count);

  ///
  ///
  /// In en, this message translates to:
  /// **'{count} bytes'**
  String sizeBytes(Object count);

  ///
  ///
  /// In en, this message translates to:
  /// **'Add Attachment'**
  String get entryAddAttachment;

  ///
  ///
  /// In en, this message translates to:
  /// **'Attached files will be embedded in your vault. This can significantly increase the time required to open and save it.'**
  String get entryAttachmentSizeWarning;

  /// Warning shown when user selects a large png file as custom icon.
  ///
  /// In en, this message translates to:
  /// **'Custom icons will be embedded in your vault. This can significantly increase the time required to open and save it.'**
  String get iconPngSizeWarning;

  /// Error when user selects an unsupported file as custom icon.
  ///
  /// In en, this message translates to:
  /// **'Chosen file is not a PNG.'**
  String get notPngError;

  /// Label in the form of an entry, above the group which contains it. Tapping it moves the entry to another group.
  ///
  /// In en, this message translates to:
  /// **'Group'**
  String get entryFormGroup;

  /// Title in the form of an entry, above the fields which the user added.
  ///
  /// In en, this message translates to:
  /// **'More fields'**
  String get entryFormMoreFields;

  /// Short button inside the box for the password. Makes a new password.
  ///
  /// In en, this message translates to:
  /// **'Generate'**
  String get entryFormGenerate;

  /// In the form of an entry without one-time codes, on a phone or tablet. Tapping it opens the camera.
  ///
  /// In en, this message translates to:
  /// **'Scan a QR code or type a key'**
  String get entryFormScanCode;

  /// In the form of an entry without one-time codes, on a computer. The key comes from the website.
  ///
  /// In en, this message translates to:
  /// **'Paste or type a key'**
  String get entryFormTypeCode;

  /// Shown in the empty box for the title of an entry.
  ///
  /// In en, this message translates to:
  /// **'For example the website name'**
  String get entryFormTitleHint;

  /// Can be turned on for a field which the user added. The value then shows as dots.
  ///
  /// In en, this message translates to:
  /// **'Hide value'**
  String get entryFormHideValue;

  /// Removes a field which the user added to an entry.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get entryFormRemoveField;

  /// Button below a generated password. Puts it into the entry which is being edited.
  ///
  /// In en, this message translates to:
  /// **'Use password'**
  String get generatorUse;

  /// Button in the password generator, next to 'Copy' or 'Use password'. Makes another password.
  ///
  /// In en, this message translates to:
  /// **'Another'**
  String get generatorAnother;

  /// One of two kinds of passwords in the password generator, next to 'Words'. Random letters, digits and symbols.
  ///
  /// In en, this message translates to:
  /// **'Characters'**
  String get generatorCharacters;

  /// One of two kinds of passwords in the password generator, next to 'Characters'. A few random words.
  ///
  /// In en, this message translates to:
  /// **'Words'**
  String get generatorWords;

  /// Explains the kind of password called 'Words' in the password generator. The words are always English.
  ///
  /// In en, this message translates to:
  /// **'Five random words. Easier to type on another device.'**
  String get generatorWordsHint;

  /// Opens the settings of the password generator for letters: lowercase, uppercase and umlauts. Below the switches for digits and symbols.
  ///
  /// In en, this message translates to:
  /// **'Letters'**
  String get generatorLetters;

  /// Below the field for the length of a new password.
  ///
  /// In en, this message translates to:
  /// **'From {min} to {max}'**
  String generatorLengthRange(int min, int max);

  /// In the menu of the one-time code of an entry. Replaces it with the code of another key or QR code.
  ///
  /// In en, this message translates to:
  /// **'Set up a new code'**
  String get entryFormReplaceCode;

  /// Button at the end of the form of an entry.
  ///
  /// In en, this message translates to:
  /// **'Delete entry'**
  String get entryFormDelete;

  ///
  ///
  /// In en, this message translates to:
  /// **'Add Field'**
  String get entryAddField;

  ///
  ///
  /// In en, this message translates to:
  /// **'Custom Field'**
  String get entryCustomField;

  ///
  ///
  /// In en, this message translates to:
  /// **'Adding new custom Field'**
  String get entryCustomFieldTitle;

  ///
  ///
  /// In en, this message translates to:
  /// **'Enter a name for the field'**
  String get entryCustomFieldInputLabel;

  ///
  ///
  /// In en, this message translates to:
  /// **'Copy Field'**
  String get swipeCopyField;

  ///
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get fieldRename;

  /// menu action: move a custom entry field one position up
  ///
  /// In en, this message translates to:
  /// **'Move Up'**
  String get fieldMoveUp;

  /// menu action: move a custom entry field one position down
  ///
  /// In en, this message translates to:
  /// **'Move Down'**
  String get fieldMoveDown;

  ///
  ///
  /// In en, this message translates to:
  /// **'Generate Password …'**
  String get fieldGeneratePassword;

  ///
  ///
  /// In en, this message translates to:
  /// **'Protect Value'**
  String get fieldProtect;

  ///
  ///
  /// In en, this message translates to:
  /// **'Unprotect Value'**
  String get fieldUnprotect;

  ///
  ///
  /// In en, this message translates to:
  /// **'Present'**
  String get fieldPresent;

  ///
  ///
  /// In en, this message translates to:
  /// **'Generate Email'**
  String get fieldGenerateEmail;

  /// Context menu entry which reverts to onboarding
  ///
  /// In en, this message translates to:
  /// **'Tour'**
  String get onboardingBackToOnboarding;

  /// Context menu entry which reverts to onboarding
  ///
  /// In en, this message translates to:
  /// **'Relive the first run experience 😅️'**
  String get onboardingBackToOnboardingSubtitle;

  /// Button that is displayed in backup warnings
  ///
  /// In en, this message translates to:
  /// **'Save to cloud'**
  String get backupButton;

  /// Button that is displayed in backup warnings to dismiss the warning
  ///
  /// In en, this message translates to:
  /// **'Dismiss'**
  String get dismissBackupButton;

  /// Warning message that is displayed in backup warnings
  ///
  /// In en, this message translates to:
  /// **'{databasename} is only on this device.'**
  String backupWarningMessage(Object databasename);

  /// Save as text
  ///
  /// In en, this message translates to:
  /// **'Save In...'**
  String get saveAs;

  /// Saving text
  ///
  /// In en, this message translates to:
  /// **'Saving'**
  String get saving;

  /// app bar title for opening/saving to cloud storage.
  ///
  /// In en, this message translates to:
  /// **'CloudStorage - {cloudStorageName}'**
  String cloudStorageAppBarTitle(Object cloudStorageName);

  ///
  ///
  /// In en, this message translates to:
  /// **'You will be redirected to authenticate AuthPass to access your data.'**
  String get cloudStorageLogInCaption;

  /// for oauth authentication user has to enter auth code - this is the label for the text field.
  ///
  /// In en, this message translates to:
  /// **'Enter code'**
  String get cloudStorageLogInCode;

  /// Shown while the login page of a cloud storage is open in the browser. 'This window' is the dialog in AuthPass.
  ///
  /// In en, this message translates to:
  /// **'Sign in with your browser. This window closes when you’re done.'**
  String get cloudStorageBrowserLogInMessage;

  /// Button which copies the address of the login page, for users who want to open it in another browser.
  ///
  /// In en, this message translates to:
  /// **'Copy link'**
  String get cloudStorageBrowserLogInCopyLink;

  /// Shown instead of cloudStorageBrowserLogInMessage if no browser could be started. The link is copied with the button cloudStorageBrowserLogInCopyLink.
  ///
  /// In en, this message translates to:
  /// **'AuthPass can’t open your browser. Copy the link and open it there. This window closes when you’re done.'**
  String get cloudStorageBrowserLogInNoBrowser;

  /// Shown when the user opens a recent vault from a cloud storage, but is not signed in there, or no longer. The button below it is cloudStorageLogInActionLabel.
  ///
  /// In en, this message translates to:
  /// **'To open this vault, sign in to {cloudStorageName}.'**
  String cloudStorageLogInAgain(Object cloudStorageName);

  /// Button which opens a page of the cloud storage, for example Google Drive, in the browser. The user signs in and chooses a vault there.
  ///
  /// In en, this message translates to:
  /// **'Choose a vault'**
  String get cloudStorageChooseVault;

  /// Shown below the button cloudStorageChooseVault. The page opens in the browser, or over AuthPass on an iPhone.
  ///
  /// In en, this message translates to:
  /// **'The page of {cloudStorageName} opens. AuthPass only gets access to the vaults you choose there.'**
  String cloudStorageChooseVaultCaption(Object cloudStorageName);

  /// Link below cloudStorageChooseVaultCaption, for users who want to create their first vault, or have already chosen their vault on another device.
  ///
  /// In en, this message translates to:
  /// **'Sign in without choosing a vault'**
  String get cloudStorageLogInWithoutChoosing;

  /// Heading of the list of vaults which the user has given AuthPass access to.
  ///
  /// In en, this message translates to:
  /// **'Your vaults in {cloudStorageName}'**
  String cloudStorageChosenVaults(Object cloudStorageName);

  /// Shown instead of the list of vaults if it is empty.
  ///
  /// In en, this message translates to:
  /// **'AuthPass doesn’t have access to a vault in {cloudStorageName} yet. Choose one, or create a new one.'**
  String cloudStorageNoChosenVaults(Object cloudStorageName);

  /// Button below the list of vaults. Does the same as cloudStorageChooseVault.
  ///
  /// In en, this message translates to:
  /// **'Choose another vault'**
  String get cloudStorageChooseAnotherVault;

  /// Shown when the user opens a recent vault from a cloud storage, but has not given AuthPass access to it, or is not signed in. The button below it is cloudStorageChooseVault.
  ///
  /// In en, this message translates to:
  /// **'AuthPass needs your permission to open “{vaultName}”. Choose it in {cloudStorageName} to allow that.'**
  String cloudStorageChooseVaultAgain(
    Object vaultName,
    Object cloudStorageName,
  );

  /// Like cloudStorageChooseVaultAgain, but shown when the user saves a vault. The vault can also have been deleted in the cloud storage.
  ///
  /// In en, this message translates to:
  /// **'AuthPass needs your permission to save “{vaultName}”. Choose it in {cloudStorageName} to allow that.\n\nIf it isn’t there anymore, keep your changes with “{saveAs}”.'**
  String cloudStorageChooseVaultToSave(
    Object vaultName,
    Object cloudStorageName,
    Object saveAs,
  );

  /// Like cloudStorageLogInAgain, but shown when the user saves a vault.
  ///
  /// In en, this message translates to:
  /// **'To save this vault, sign in to {cloudStorageName}.'**
  String cloudStorageLogInToSave(Object cloudStorageName);

  /// Shown after the user chose a file in a cloud storage which AuthPass can't open. The title is errorOpenFileInvalidFileStructureTitle.
  ///
  /// In en, this message translates to:
  /// **'“{fileName}” isn’t a vault. Choose another file. The names of vaults usually end in .kdbx.'**
  String cloudStorageChosenFileNotAVault(Object fileName);

  /// Shown if the user was asked to choose a certain vault in a cloud storage again, to give AuthPass access to it, but chose another one.
  ///
  /// In en, this message translates to:
  /// **'You chose a different vault. AuthPass still needs your permission for “{vaultName}”.'**
  String cloudStorageChoseOtherVault(Object vaultName);

  /// Shown in the browser after the user signed in to a cloud storage.
  ///
  /// In en, this message translates to:
  /// **'Done. You can close this page and go back to AuthPass.'**
  String get cloudStorageBrowserLogInDone;

  /// Shown in the browser if the user refused access to the cloud storage, or if the login failed.
  ///
  /// In en, this message translates to:
  /// **'You’re not signed in. Go back to AuthPass to try again.'**
  String get cloudStorageBrowserLogInFailed;

  ///
  ///
  /// In en, this message translates to:
  /// **'Unable to launch url. Please visit {url}'**
  String launchUrlError(Object url);

  /// when the user has not authenticated yet, he will see this button to start the login flow of a cloud storage backend.
  ///
  /// In en, this message translates to:
  /// **'Login to {cloudStorageName}'**
  String cloudStorageLogInActionLabel(Object cloudStorageName);

  ///
  ///
  /// In en, this message translates to:
  /// **'{cloudStorageName} Authentication'**
  String cloudStorageAuthCodeDialogTitle(Object cloudStorageName);

  ///
  ///
  /// In en, this message translates to:
  /// **'Authentication Code'**
  String get cloudStorageAuthCodeLabel;

  /// Title of the message cloudStorageSignInNotStoredBody.
  ///
  /// In en, this message translates to:
  /// **'Sign-in not saved'**
  String get cloudStorageSignInNotStoredTitle;

  /// Shown right after the user signed in to a cloud storage, if the encrypted storage of the system didn’t accept the sign-in.
  ///
  /// In en, this message translates to:
  /// **'You’re signed in to {cloudStorageName}, but AuthPass couldn’t save that on this device. After you close AuthPass, you’ll have to sign in again.'**
  String cloudStorageSignInNotStoredBody(Object cloudStorageName);

  ///
  ///
  /// In en, this message translates to:
  /// **'Error while authenticating'**
  String get cloudStorageAuthErrorTitle;

  ///
  ///
  /// In en, this message translates to:
  /// **'Error while trying to authenticate to {cloudStorageName}: {errorMessage}'**
  String cloudStorageAuthErrorMessage(
    Object cloudStorageName,
    Object errorMessage,
  );

  ///
  ///
  /// In en, this message translates to:
  /// **'Search Query'**
  String get cloudStorageSearchBoxLabel;

  ///
  ///
  /// In en, this message translates to:
  /// **'{itemCount} items in this folder.'**
  String cloudStorageItemsInFolder(Object itemCount);

  /// Title of the list with all mail. Also the first of the places which show mail, above the addresses.
  ///
  /// In en, this message translates to:
  /// **'Inbox'**
  String get mailInbox;

  /// Tooltip of the title above the list of mail. It opens a list with the inbox and with every address.
  ///
  /// In en, this message translates to:
  /// **'Choose which mail to show'**
  String get mailShowPlaces;

  /// Beside the inbox or an address: how much mail is unread. As short as possible.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, other{{count} new}}'**
  String mailNew(int count);

  /// Read out by screen readers before a mail which was not read yet.
  ///
  /// In en, this message translates to:
  /// **'New'**
  String get mailUnread;

  /// Heading above the list of email addresses which AuthPass Cloud made for somebody.
  ///
  /// In en, this message translates to:
  /// **'Addresses'**
  String get mailAddresses;

  /// Button and title of the dialog which makes a new email address.
  ///
  /// In en, this message translates to:
  /// **'New address'**
  String get mailNewAddress;

  /// Beside an email address which receives no mail. As short as possible.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get mailAddressOff;

  /// Heading above the mail which arrived today.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get mailToday;

  /// Heading above the mail which arrived yesterday.
  ///
  /// In en, this message translates to:
  /// **'Yesterday'**
  String get mailYesterday;

  /// Heading above new mail with a code or a link, at the top of the inbox.
  ///
  /// In en, this message translates to:
  /// **'Just arrived'**
  String get mailJustArrived;

  /// Above the code which AuthPass found in a mail, for example to sign in to a website.
  ///
  /// In en, this message translates to:
  /// **'Code in this mail'**
  String get mailCode;

  /// Above the most important link of a mail, for example to confirm an email address.
  ///
  /// In en, this message translates to:
  /// **'Link in this mail'**
  String get mailLink;

  /// Button beside mailLink, which opens the link in the browser. The tooltip shows where it leads to.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get mailOpenLink;

  /// Tooltip of the button which copies the link of a mail.
  ///
  /// In en, this message translates to:
  /// **'Copy link'**
  String get mailCopyLink;

  /// Name of the switch for an email address. Below it is mailReceivesOn or mailReceivesOff.
  ///
  /// In en, this message translates to:
  /// **'Receives mail'**
  String get mailReceives;

  /// Below mailReceives while an email address receives mail.
  ///
  /// In en, this message translates to:
  /// **'On'**
  String get mailReceivesOn;

  /// Below mailReceives while an email address receives no mail.
  ///
  /// In en, this message translates to:
  /// **'Off. Whoever writes to it gets an error.'**
  String get mailReceivesOff;

  /// When an email address was made.
  ///
  /// In en, this message translates to:
  /// **'Created {date}'**
  String mailAddressCreated(String date);

  /// Button which shows the entry to which an email address belongs.
  ///
  /// In en, this message translates to:
  /// **'Open entry'**
  String get mailOpenEntry;

  /// Button which deletes an email address, after asking.
  ///
  /// In en, this message translates to:
  /// **'Delete address'**
  String get mailDeleteAddress;

  /// Title of the question before an email address is deleted.
  ///
  /// In en, this message translates to:
  /// **'Delete the address of {name}?'**
  String mailDeleteAddressTitle(String name);

  /// Part of the question before an email address is deleted. mailDeleteAddressFinal follows.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No mail has come to it.} =1{Its mail is deleted, too.} other{Its {count} messages are deleted, too.}}'**
  String mailDeleteAddressMail(int count);

  /// Like mailDeleteAddressMail, if the number is not known.
  ///
  /// In en, this message translates to:
  /// **'All mail to it is deleted, too.'**
  String get mailDeleteAddressAllMail;

  /// The end of the question before an email address is deleted.
  ///
  /// In en, this message translates to:
  /// **'This can’t be undone. If you only want no more mail, turn the address off.'**
  String get mailDeleteAddressFinal;

  /// Like mailDeleteAddressFinal, for an address which is turned off already.
  ///
  /// In en, this message translates to:
  /// **'This can’t be undone.'**
  String get mailDeleteAddressFinalOff;

  /// Button of the question before an email address is deleted. The address stays, but receives no more mail.
  ///
  /// In en, this message translates to:
  /// **'Turn off instead'**
  String get mailTurnOffInstead;

  /// Confirmation that an email address receives no more mail.
  ///
  /// In en, this message translates to:
  /// **'{name}: address turned off'**
  String mailAddressTurnedOff(String name);

  /// Confirmation that an email address receives mail again.
  ///
  /// In en, this message translates to:
  /// **'{name}: receives mail again'**
  String mailAddressTurnedOn(String name);

  /// Confirmation that an email address was deleted.
  ///
  /// In en, this message translates to:
  /// **'Address deleted'**
  String get mailAddressDeleted;

  /// Title of the inbox while there is no mail.
  ///
  /// In en, this message translates to:
  /// **'No mail yet'**
  String get mailEmptyTitle;

  /// Below mailEmptyTitle. The button mailNewAddress follows.
  ///
  /// In en, this message translates to:
  /// **'Give a website one of your addresses. What it sends arrives here, and your own address stays private.'**
  String get mailEmptyBody;

  /// Title of the mail to one address while there is none.
  ///
  /// In en, this message translates to:
  /// **'Nothing here yet'**
  String get mailAddressEmptyTitle;

  /// Below mailAddressEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No mail has come to this address.'**
  String get mailAddressEmptyBody;

  /// Button below the mail to one address, which loads more of all mail.
  ///
  /// In en, this message translates to:
  /// **'Look for older mail'**
  String get mailOlder;

  /// Beside the list of mail, while none is open.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No new mail} =1{1 new message} other{{count} new messages}}'**
  String mailUnreadCount(int count);

  /// Below mailUnreadCount.
  ///
  /// In en, this message translates to:
  /// **'Choose a mail from the list to read it.'**
  String get mailChoose;

  /// Button which sends a copy of a mail to the own email address of the user.
  ///
  /// In en, this message translates to:
  /// **'Forward to me'**
  String get mailForward;

  /// Confirmation that a mail was forwarded.
  ///
  /// In en, this message translates to:
  /// **'Forwarded to your own address'**
  String get mailForwarded;

  /// Menu item for a mail.
  ///
  /// In en, this message translates to:
  /// **'Mark as unread'**
  String get mailMarkUnread;

  /// Below the menu item which deletes a mail, on phones. It teaches a faster way.
  ///
  /// In en, this message translates to:
  /// **'Or swipe the mail to the side'**
  String get mailSwipeHint;

  /// Tooltip of the button which opens the menu of a mail.
  ///
  /// In en, this message translates to:
  /// **'Actions for this mail'**
  String get mailMenu;

  /// Tooltip of the button which opens the menu above the list of mail, to make a new address or to sign out.
  ///
  /// In en, this message translates to:
  /// **'Addresses and account'**
  String get mailAccountMenu;

  /// Confirmation that a mail was deleted. The button undoButtonLabel is beside it.
  ///
  /// In en, this message translates to:
  /// **'Mail deleted'**
  String get mailDeleted;

  /// Instead of the subject of a mail which has none.
  ///
  /// In en, this message translates to:
  /// **'No subject'**
  String get mailNoSubject;

  /// Instead of the text of a mail which has none.
  ///
  /// In en, this message translates to:
  /// **'This mail has no text.'**
  String get mailNoText;

  /// Heading on the page about a vault, while AuthPass has not seen the master password.
  ///
  /// In en, this message translates to:
  /// **'Your master password protects this vault'**
  String get vaultProtectedTitle;

  /// Below vaultProtectedTitle. There is a button to check the password.
  ///
  /// In en, this message translates to:
  /// **'It matters more than anything else here. Type it once to see how good it is.'**
  String get vaultProtectedBody;

  /// Button and title of the dialog where somebody types the master password to see how good it is.
  ///
  /// In en, this message translates to:
  /// **'Check your master password'**
  String get vaultCheckPassword;

  /// Heading on the page about a vault with a weak or fair master password.
  ///
  /// In en, this message translates to:
  /// **'Your master password could be stronger'**
  String get vaultPasswordLowTitle;

  /// Below vaultPasswordLowTitle. Means words in the master password.
  ///
  /// In en, this message translates to:
  /// **'A few more words help more than anything else here.'**
  String get vaultPasswordLowBody;

  /// While AuthPass looks for passwords which are used more than once or easy to guess.
  ///
  /// In en, this message translates to:
  /// **'Checking the passwords…'**
  String get vaultChecking;

  /// Below what AuthPass found out about the passwords in a vault.
  ///
  /// In en, this message translates to:
  /// **'Checked on this device. Nothing is sent anywhere.'**
  String get vaultCheckedHere;

  /// Heading on the page about a vault, if there is nothing to improve.
  ///
  /// In en, this message translates to:
  /// **'Your passwords look good'**
  String get vaultFineTitle;

  /// Below vaultFineTitle.
  ///
  /// In en, this message translates to:
  /// **'None is used more than once or easy to guess. Short PINs don’t count.'**
  String get vaultFineBody;

  /// Heading above how good the master password is. The file is that of the vault.
  ///
  /// In en, this message translates to:
  /// **'If somebody gets the file'**
  String get vaultSectionFile;

  /// How good the master password is, on the page about a vault.
  ///
  /// In en, this message translates to:
  /// **'Master password'**
  String get vaultMasterPassword;

  /// Instead of what is good or bad about the master password, while AuthPass has not seen it.
  ///
  /// In en, this message translates to:
  /// **'Rated the next time you type it, or check it now'**
  String get vaultMasterPasswordHint;

  /// Instead of what is good or bad about the master password, if the vault has none.
  ///
  /// In en, this message translates to:
  /// **'Only a key file opens this vault'**
  String get vaultMasterPasswordNone;

  /// How good the master password is, while AuthPass doesn't know it.
  ///
  /// In en, this message translates to:
  /// **'Not checked'**
  String get vaultStatusUnknown;

  /// No passwords of this kind, for example none which is used more than once.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get vaultStatusNone;

  /// Heading above what AuthPass found out about the passwords in a vault.
  ///
  /// In en, this message translates to:
  /// **'The passwords inside'**
  String get vaultSectionPasswords;

  /// Passwords which several entries have. Also the title of the page with them.
  ///
  /// In en, this message translates to:
  /// **'Used more than once'**
  String get vaultShared;

  /// Nothing to improve about vaultShared.
  ///
  /// In en, this message translates to:
  /// **'Every entry has its own password'**
  String get vaultSharedNone;

  /// Button which leads to the entries which have the same password.
  ///
  /// In en, this message translates to:
  /// **'See shared passwords'**
  String get vaultSharedShow;

  /// Why no password should be used more than once.
  ///
  /// In en, this message translates to:
  /// **'If one website loses its passwords, somebody can try yours on the others.'**
  String get vaultSharedWhy;

  /// Passwords which are easy to guess. Also the title of the page with them.
  ///
  /// In en, this message translates to:
  /// **'Easy to guess'**
  String get vaultEasy;

  /// Nothing to improve about vaultEasy.
  ///
  /// In en, this message translates to:
  /// **'No password is easy to guess'**
  String get vaultEasyNone;

  /// Button which leads to the entries whose password is easy to guess.
  ///
  /// In en, this message translates to:
  /// **'See weak passwords'**
  String get vaultEasyShow;

  /// Why passwords which are easy to guess should be changed.
  ///
  /// In en, this message translates to:
  /// **'Somebody who guesses tries passwords like these first. The generator makes better ones.'**
  String get vaultEasyWhy;

  /// Heading above saving a second copy of the vault.
  ///
  /// In en, this message translates to:
  /// **'If you lose something'**
  String get vaultSectionLoss;

  /// Saves a copy of the vault to a place which the user chooses.
  ///
  /// In en, this message translates to:
  /// **'Save a second copy'**
  String get vaultCopy;

  /// Below vaultCopy.
  ///
  /// In en, this message translates to:
  /// **'For example on a USB stick, if you lose access to this one'**
  String get vaultCopyHint;

  /// Below vaultCopy.
  ///
  /// In en, this message translates to:
  /// **'Nobody can reset your master password. Write it down and keep it somewhere safe.'**
  String get vaultCopyNote;

  /// After saving a second copy of the vault.
  ///
  /// In en, this message translates to:
  /// **'Copy saved. It opens the same way as this vault.'**
  String get vaultCopySaved;

  /// After trying to save a second copy of the vault.
  ///
  /// In en, this message translates to:
  /// **'The copy could not be saved.'**
  String get vaultCopyFailed;

  /// After trying to save the second copy over the vault.
  ///
  /// In en, this message translates to:
  /// **'This is the vault itself. Choose another name or place for the copy.'**
  String get vaultCopySame;

  /// Heading above how many entries and other things the vault has.
  ///
  /// In en, this message translates to:
  /// **'In this vault'**
  String get vaultSectionContents;

  /// Below the number of entries which have a one-time code.
  ///
  /// In en, this message translates to:
  /// **'with a code'**
  String get vaultCountCodes;

  /// Below the number of deleted entries.
  ///
  /// In en, this message translates to:
  /// **'in the recycle bin'**
  String get vaultCountDeleted;

  /// Heading above everything which changes the vault as a whole.
  ///
  /// In en, this message translates to:
  /// **'Manage'**
  String get vaultSectionManage;

  /// Above the path and the storage of the vault.
  ///
  /// In en, this message translates to:
  /// **'Where it is'**
  String get vaultLocation;

  /// Changes the name and the color of a vault.
  ///
  /// In en, this message translates to:
  /// **'Name and color'**
  String get vaultNameAndColor;

  /// Label of the field with the name of a vault.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get vaultNameLabel;

  /// Below the button which upgrades the vault to KDBX 4.
  ///
  /// In en, this message translates to:
  /// **'The newer format protects better against guessing'**
  String get vaultUpgradeHint;

  /// How well a vault is protected, if a setting could do more.
  ///
  /// In en, this message translates to:
  /// **'Can be better'**
  String get vaultStatusBetter;

  /// How well a vault is protected against guessing.
  ///
  /// In en, this message translates to:
  /// **'Good'**
  String get vaultStatusGood;

  /// How much work somebody has who tries out master passwords. Also the title of the page where this can be changed.
  ///
  /// In en, this message translates to:
  /// **'Protection against guessing'**
  String get vaultProtection;

  /// Below vaultProtection, if the setting is good.
  ///
  /// In en, this message translates to:
  /// **'Every guess takes a lot of work'**
  String get vaultProtectionGood;

  /// Below vaultProtection, if a stronger setting is recommended.
  ///
  /// In en, this message translates to:
  /// **'This vault uses an old, light setting'**
  String get vaultProtectionLow;

  /// Below vaultProtection, for a vault from before the current method. Also what the vault uses now, on the page itself.
  ///
  /// In en, this message translates to:
  /// **'This vault uses an older method'**
  String get vaultProtectionOld;

  /// Button at the top of the page about a vault. Leads to the page vaultProtection.
  ///
  /// In en, this message translates to:
  /// **'Make guessing slower'**
  String get vaultProtectionAction;

  /// At the top of the page about a vault, above vaultProtectionAction.
  ///
  /// In en, this message translates to:
  /// **'Whoever gets the file can only try to guess the master password. One change makes every guess much more work.'**
  String get vaultProtectionWhy;

  /// At the top of the page vaultProtection.
  ///
  /// In en, this message translates to:
  /// **'Whoever gets the file has to guess the master password. AuthPass makes every guess slow. Your devices do the same work each time you unlock or save.'**
  String get vaultProtectionIntro;

  /// What the vault uses now, above its values, if that is none of the suggested settings.
  ///
  /// In en, this message translates to:
  /// **'Now'**
  String get vaultProtectionNow;

  /// The values of a setting, for example "1 MiB, 2 rounds".
  ///
  /// In en, this message translates to:
  /// **'{memory}, {rounds, plural, =1{1 round} other{{rounds} rounds}}'**
  String vaultProtectionValues(String memory, int rounds);

  /// Name of a setting, less than vaultProtectionStandard.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get vaultProtectionLight;

  /// Who vaultProtectionLight is for.
  ///
  /// In en, this message translates to:
  /// **'For very old or slow devices.'**
  String get vaultProtectionLightHint;

  /// Name of the recommended setting.
  ///
  /// In en, this message translates to:
  /// **'Standard'**
  String get vaultProtectionStandard;

  /// Who vaultProtectionStandard is for.
  ///
  /// In en, this message translates to:
  /// **'Right for almost everybody.'**
  String get vaultProtectionStandardHint;

  /// Beside vaultProtectionStandard.
  ///
  /// In en, this message translates to:
  /// **'Recommended'**
  String get vaultProtectionRecommended;

  /// Beside the setting which the vault has now, and on the button if there is nothing to change.
  ///
  /// In en, this message translates to:
  /// **'In use'**
  String get vaultProtectionInUse;

  /// Compares a setting with the one which the vault has now.
  ///
  /// In en, this message translates to:
  /// **'Every guess takes about {times} times as much work as now.'**
  String vaultProtectionWork(String times);

  /// A setting which protects less than the one which the vault has now.
  ///
  /// In en, this message translates to:
  /// **'Every guess takes less work than now.'**
  String get vaultProtectionLess;

  /// Compares a setting with the one which the vault has now, if that one has many rounds but little memory.
  ///
  /// In en, this message translates to:
  /// **'Needs more memory than now, which stops graphics cards from guessing quickly.'**
  String get vaultProtectionMoreMemory;

  /// What a setting costs.
  ///
  /// In en, this message translates to:
  /// **'About {seconds} s for each unlock and save on this device'**
  String vaultProtectionTime(String seconds);

  /// What a setting costs, if that is hardly noticeable.
  ///
  /// In en, this message translates to:
  /// **'Less than {seconds} s for each unlock and save on this device'**
  String vaultProtectionFast(String seconds);

  /// Until vaultProtectionTime is known.
  ///
  /// In en, this message translates to:
  /// **'Measuring how long this device needs …'**
  String get vaultProtectionMeasuring;

  /// For experts. Opens the list with memory, rounds and threads.
  ///
  /// In en, this message translates to:
  /// **'Own values'**
  String get vaultProtectionOwn;

  /// Explains vaultFormatMemory.
  ///
  /// In en, this message translates to:
  /// **'More memory makes graphics cards less useful for guessing.'**
  String get vaultProtectionMemoryHelp;

  /// Explains vaultFormatRounds.
  ///
  /// In en, this message translates to:
  /// **'More rounds take longer, but need no more memory.'**
  String get vaultProtectionRoundsHelp;

  /// Explains vaultFormatThreads.
  ///
  /// In en, this message translates to:
  /// **'More threads are faster on most computers, but hardly on phones.'**
  String get vaultProtectionThreadsHelp;

  /// Warning if somebody chooses a lot of memory.
  ///
  /// In en, this message translates to:
  /// **'More than 64 MiB can be too much for old phones, and for AutoFill of some other apps on an iPhone. They could not open the vault.'**
  String get vaultProtectionMemoryWarning;

  /// Button which changes the setting, for example "Use Standard".
  ///
  /// In en, this message translates to:
  /// **'Use {name}'**
  String vaultProtectionUse(String name);

  /// Button which changes the setting to values which somebody chose.
  ///
  /// In en, this message translates to:
  /// **'Use these values'**
  String get vaultProtectionUseValues;

  /// Button which returns to the setting from before the last change.
  ///
  /// In en, this message translates to:
  /// **'Change back'**
  String get vaultProtectionBack;

  /// After the setting was changed.
  ///
  /// In en, this message translates to:
  /// **'The new setting is saved'**
  String get vaultProtectionSaved;

  /// At the end of the page vaultProtection.
  ///
  /// In en, this message translates to:
  /// **'You do this once for all your devices. Slower ones take longer. Copies of the file from before keep the old setting. A longer master password helps even more.'**
  String get vaultProtectionNote;

  /// On the page vaultProtection, above a button for the upgrade.
  ///
  /// In en, this message translates to:
  /// **'This vault uses an older version of its format. Upgrade it first, then you can change the setting.'**
  String get vaultProtectionUpgrade;

  /// Leads to the technical details of the vault. Also the title of the page with them.
  ///
  /// In en, this message translates to:
  /// **'Exact values'**
  String get vaultFormat;

  /// Technical detail of a vault, for example KDBX 4.0.
  ///
  /// In en, this message translates to:
  /// **'Format'**
  String get vaultFormatVersion;

  /// Technical detail of a vault, for example AES.
  ///
  /// In en, this message translates to:
  /// **'Encryption'**
  String get vaultFormatCipher;

  /// Technical detail of a vault, for example ChaCha20.
  ///
  /// In en, this message translates to:
  /// **'Encryption of single passwords'**
  String get vaultFormatInner;

  /// Technical detail of a vault, for example Argon2.
  ///
  /// In en, this message translates to:
  /// **'Key derivation'**
  String get vaultFormatKdf;

  /// How much memory the key derivation needs, for example 64 MiB.
  ///
  /// In en, this message translates to:
  /// **'Memory'**
  String get vaultFormatMemory;

  /// How often the key derivation repeats its work.
  ///
  /// In en, this message translates to:
  /// **'Rounds'**
  String get vaultFormatRounds;

  /// How many processor cores the key derivation uses at once.
  ///
  /// In en, this message translates to:
  /// **'Threads'**
  String get vaultFormatThreads;

  /// In the dialog where somebody types the master password to see how good it is.
  ///
  /// In en, this message translates to:
  /// **'It stays on this device, and nothing about it is saved. The result is shown until you lock the vault.'**
  String get vaultCheckPrivate;

  /// Button which checks the master password.
  ///
  /// In en, this message translates to:
  /// **'Check'**
  String get vaultCheckAction;

  /// After checking the master password.
  ///
  /// In en, this message translates to:
  /// **'This isn’t the master password of this vault.'**
  String get vaultCheckWrong;

  /// After checking the master password, if AuthPass can't tell whether the vault has a key file.
  ///
  /// In en, this message translates to:
  /// **'This isn’t the master password of this vault. If the vault also needs a key file, lock it and open it with both. That rates the password, too.'**
  String get vaultCheckWrongOrKeyFile;

  /// On the page about a vault. Leads to a page with the same title, which saves all entries as a CSV file
  ///
  /// In en, this message translates to:
  /// **'Export as a CSV file'**
  String get vaultExport;

  /// Below vaultExport
  ///
  /// In en, this message translates to:
  /// **'Not encrypted. For moving to another password manager.'**
  String get vaultExportHint;

  /// First text on the page vaultExport
  ///
  /// In en, this message translates to:
  /// **'Other password managers and browsers can import this file, and so can AuthPass.'**
  String get vaultExportIntro;

  /// Warning on the page vaultExport
  ///
  /// In en, this message translates to:
  /// **'The file is not encrypted. Anyone who gets it can read every password in this vault.'**
  String get vaultExportUnencrypted;

  /// On the page vaultExport
  ///
  /// In en, this message translates to:
  /// **'A CSV file can’t hold everything. Attachments, passkeys, icons, dates and earlier versions of your entries are left out, and so is the recycle bin. Keep this vault until you have checked what is missing.'**
  String get vaultExportNotInFile;

  /// On the page vaultExport. A spreadsheet is a program like Excel
  ///
  /// In en, this message translates to:
  /// **'Don’t open the file in a spreadsheet. That can change passwords which look like a number or a formula.'**
  String get vaultExportSpreadsheet;

  /// On the page vaultExport, above the field for the master password
  ///
  /// In en, this message translates to:
  /// **'Type your master password again to export all entries.'**
  String get vaultExportConfirm;

  /// On the page vaultExport, if AuthPass can't tell whether the vault has a key file
  ///
  /// In en, this message translates to:
  /// **'This isn’t the master password of this vault. If the vault also needs a key file, add it, too.'**
  String get vaultExportWrong;

  /// On the page vaultExport, if the vault has only a key file and no master password
  ///
  /// In en, this message translates to:
  /// **'This isn’t the key file of this vault.'**
  String get vaultExportWrongKeyFile;

  /// Button on the page vaultExport. Asks where to save the file
  ///
  /// In en, this message translates to:
  /// **'Export'**
  String get vaultExportAction;

  /// On the page vaultExport, instead of the field for the master password
  ///
  /// In en, this message translates to:
  /// **'There are no entries to export.'**
  String get vaultExportEmpty;

  /// On the page vaultExport
  ///
  /// In en, this message translates to:
  /// **'The file could not be saved. If there is an incomplete one, delete it.'**
  String get vaultExportFailed;

  /// Title of a dialog before the file is saved
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 entry can’t be exported} other{{count} entries can’t be exported}}'**
  String vaultExportLeftOutTitle(int count);

  /// Text of a dialog before the file is saved. After the colon are the titles of one or more entries
  ///
  /// In en, this message translates to:
  /// **'They have something which is damaged or which a CSV file can’t hold: {names}'**
  String vaultExportLeftOutBody(String names);

  /// Button of a dialog before the file is saved
  ///
  /// In en, this message translates to:
  /// **'Export the others'**
  String get vaultExportLeftOutAction;

  /// Title of a dialog after the export
  ///
  /// In en, this message translates to:
  /// **'Don’t forget to delete the CSV file'**
  String get vaultExportDoneTitle;

  /// Text of a dialog after the export
  ///
  /// In en, this message translates to:
  /// **'“{file}” has {count, plural, =1{1 entry} other{{count} entries}}, and anyone can read the passwords there. Delete the file and empty the trash as soon as you don’t need it anymore.'**
  String vaultExportDoneBody(int count, String file);

  /// What makes a password easier to guess, after its length. For example: 14 characters · common words or names
  ///
  /// In en, this message translates to:
  /// **'common words or names'**
  String get vaultPasswordWords;

  /// What makes a password easier to guess, after its length, like aaa or abcabc.
  ///
  /// In en, this message translates to:
  /// **'repetitions'**
  String get vaultPasswordRepeats;

  /// What makes a password easier to guess, after its length, like abc, 1234 or qwerty.
  ///
  /// In en, this message translates to:
  /// **'simple rows'**
  String get vaultPasswordRows;

  /// What makes a password easier to guess, after its length.
  ///
  /// In en, this message translates to:
  /// **'years or dates'**
  String get vaultPasswordDates;

  /// Heading on the page about a vault.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 thing can be better} other{{count} things can be better}}'**
  String vaultBetterTitle(int count);

  /// Heading above entries which have the same password. There are always at least two.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 entry has this password} other{These {count} have the same password}}'**
  String vaultSharedGroup(int count);

  /// Below the number of entries, which is not part of this.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{entry} other{entries}}'**
  String vaultCountEntries(int count);

  /// Below the number of groups, which is not part of this.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{group} other{groups}}'**
  String vaultCountGroups(int count);

  /// Below the number of passkeys, which is not part of this.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{passkey} other{passkeys}}'**
  String vaultCountPasskeys(int count);

  /// Below the number of attachments, which is not part of this.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{attachment} other{attachments}}'**
  String vaultCountAttachments(int count);

  /// How long a password is.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 character} other{{count} characters}}'**
  String vaultPasswordLength(int count);

  /// How many entries have the same password as others. There are always at least two.
  ///
  /// In en, this message translates to:
  /// **'{passwords, plural, =1{{entries} entries share a password} other{{entries} entries share {passwords} passwords}}'**
  String vaultSharedCount(int passwords, int entries);

  /// The entries whose password is easy to guess, with the title of the first one.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{example}} other{{count} entries, for example {example}}}'**
  String vaultEasyExample(int count, String example);

  /// Instead of the text of a mail which is too complex or broken.
  ///
  /// In en, this message translates to:
  /// **'This mail can’t be shown. You can forward it, and read it in another app.'**
  String get mailUnreadable;

  /// Below the beginning of a very long mail.
  ///
  /// In en, this message translates to:
  /// **'This mail is too long to show all of it. Forward it to read the rest.'**
  String get mailTextCut;

  /// Title of the warning above a mail from somebody who doesn't belong to the entry.
  ///
  /// In en, this message translates to:
  /// **'Not from the website of {name}'**
  String mailWarningTitle(String name);

  /// Below mailWarningTitle.
  ///
  /// In en, this message translates to:
  /// **'{domain} wrote to the address you use for {name}. If you don’t know them, the address was probably passed on.'**
  String mailWarningBody(String domain, String name);

  /// Button of the warning mailWarningBody. The address then receives no more mail.
  ///
  /// In en, this message translates to:
  /// **'Turn address off'**
  String get mailTurnOff;

  /// Instead of the button mailTurnOff, if somebody turned the address off already.
  ///
  /// In en, this message translates to:
  /// **'This address is turned off.'**
  String get mailIsOff;

  /// Above the plain text of a mail which also has a designed version, beside the button mailShowDesigned.
  ///
  /// In en, this message translates to:
  /// **'The designed version can load pictures from the sender, who then knows that you opened it.'**
  String get mailPlainText;

  /// Above a mail as its sender designed it.
  ///
  /// In en, this message translates to:
  /// **'Designed version'**
  String get mailDesigned;

  /// Button beside mailDesigned.
  ///
  /// In en, this message translates to:
  /// **'Show plain text'**
  String get mailShowPlainText;

  /// Button beside mailPlainText.
  ///
  /// In en, this message translates to:
  /// **'Show designed version'**
  String get mailShowDesigned;

  /// Heading above the files in a mail.
  ///
  /// In en, this message translates to:
  /// **'Attachments'**
  String get mailAttachments;

  /// Heading above the address to which a mail was sent, below its text.
  ///
  /// In en, this message translates to:
  /// **'Sent to'**
  String get mailSentTo;

  /// Button below the address to which a mail was sent.
  ///
  /// In en, this message translates to:
  /// **'All mail to this address'**
  String get mailAllToAddress;

  /// Title of the page before somebody creates their first email address in AuthPass Cloud.
  ///
  /// In en, this message translates to:
  /// **'A mail address from AuthPass'**
  String get firstAddressTitle;

  /// Below firstAddressTitle. Here means in AuthPass.
  ///
  /// In en, this message translates to:
  /// **'Give each website its own address. Its mail arrives here.'**
  String get firstAddressLead;

  /// On the page firstAddressTitle, in bold. firstAddressVault follows on the same line.
  ///
  /// In en, this message translates to:
  /// **'Your vault is encrypted.'**
  String get firstAddressVaultTitle;

  /// Follows firstAddressVaultTitle. It is the vault.
  ///
  /// In en, this message translates to:
  /// **'Only you can read it.'**
  String get firstAddressVault;

  /// On the page firstAddressTitle, in bold: mail is not encrypted like the vault. firstAddressMail follows on the same line.
  ///
  /// In en, this message translates to:
  /// **'Mail is different.'**
  String get firstAddressMailTitle;

  /// Follows firstAddressMailTitle. Readable means that the mail service could read it. AuthPass Cloud is a name.
  ///
  /// In en, this message translates to:
  /// **'It arrives readable, and AuthPass Cloud keeps it for you like any mail service.'**
  String get firstAddressMail;

  /// On the page firstAddressTitle, in bold. It is the new email address, and the account is the one of AuthPass Cloud. firstAddressAccount follows on the same line.
  ///
  /// In en, this message translates to:
  /// **'It belongs to your account.'**
  String get firstAddressAccountTitle;

  /// Follows firstAddressAccountTitle. There means at the new email address.
  ///
  /// In en, this message translates to:
  /// **'Without the account, websites can’t reach you there.'**
  String get firstAddressAccount;

  /// Button of the page firstAddressTitle. Afterwards the address is created, or a dialog asks for its name.
  ///
  /// In en, this message translates to:
  /// **'Create an address'**
  String get firstAddressCreate;

  /// In the dialog mailNewAddress.
  ///
  /// In en, this message translates to:
  /// **'You get a random address. Mail to it arrives here.'**
  String get mailNewAddressBody;

  /// Label of the text field in the dialog mailNewAddress. The answer is the name of the address.
  ///
  /// In en, this message translates to:
  /// **'What is it for?'**
  String get mailNewAddressLabel;

  /// Hint in the empty text field mailNewAddressLabel.
  ///
  /// In en, this message translates to:
  /// **'For example: Holiday rental'**
  String get mailNewAddressExample;

  /// Error of the text field mailNewAddressLabel if it is empty.
  ///
  /// In en, this message translates to:
  /// **'Give it a name, so you know it later.'**
  String get mailNewAddressMissing;

  /// Tip in the dialog mailNewAddress.
  ///
  /// In en, this message translates to:
  /// **'For a login, make the address in the entry instead, in the menu of the username field. Then its mail shows the entry.'**
  String get mailNewAddressTip;

  /// Button of the dialog mailNewAddress.
  ///
  /// In en, this message translates to:
  /// **'Create address'**
  String get mailCreateAddress;

  /// Title of the dialog with the address which was just made.
  ///
  /// In en, this message translates to:
  /// **'Address for {name}'**
  String mailAddressFor(String name);

  /// Menu of the mail screen, and the button which confirms it: signs out of AuthPass Cloud on this device.
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get mailSignOut;

  /// Title of the question before signing out. AuthPass Cloud is a name.
  ///
  /// In en, this message translates to:
  /// **'Sign out of AuthPass Cloud?'**
  String get mailSignOutTitle;

  /// In the question mailSignOutTitle: what happens to the vaults from AuthPass Cloud. There is a copy of them on the device.
  ///
  /// In en, this message translates to:
  /// **'Vaults you opened on this device still open. Changes can’t be saved until you sign in again.'**
  String get cloudSignOutVaults;

  /// In the question mailSignOutTitle, below cloudSignOutVaults, if somebody has email addresses from AuthPass Cloud. Count is how many.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Mail to your AuthPass address keeps arriving.} other{Mail to your {count} AuthPass addresses keeps arriving.}} You see it when you are signed in.'**
  String cloudSignOutMail(int count);

  /// In place of cloudSignOutMail, if AuthPass couldn’t find out whether somebody has such addresses.
  ///
  /// In en, this message translates to:
  /// **'Mail to your AuthPass addresses keeps arriving, if you have any. You see it when you are signed in.'**
  String get cloudSignOutMailUnknown;

  /// title for error dialog shown when an error occurs while saving
  ///
  /// In en, this message translates to:
  /// **'Error while saving'**
  String get errorWhileSavingTitle;

  /// Title of a dialog if a cloud storage can’t be reached. Below it is one of the texts which start with noConnection.
  ///
  /// In en, this message translates to:
  /// **'No connection'**
  String get noConnectionTitle;

  /// In the dialog noConnectionTitle, after somebody changed something in a vault and saved it. The vault shows the changes, but they are only in memory.
  ///
  /// In en, this message translates to:
  /// **'AuthPass can’t reach {storage}, so your changes are not saved yet. Save again when you are online.\n\nUntil then, don’t lock or close AuthPass, or the changes are lost.'**
  String noConnectionChangesKept(String storage);

  /// In the dialog noConnectionTitle, for example after somebody chose a stronger protection for a vault. The connection can also be lost after the server got the vault.
  ///
  /// In en, this message translates to:
  /// **'AuthPass can’t reach {storage}, so it doesn’t know whether this was saved. Check it when you are online.'**
  String noConnectionNotSaved(String storage);

  /// In the dialog noConnectionTitle, after somebody entered a new master password. The connection can also be lost after the server got the vault, which then has the new one.
  ///
  /// In en, this message translates to:
  /// **'AuthPass can’t reach {storage}. Your vault probably still has the old master password, but keep the new one too until you could change it.'**
  String noConnectionPassword(String storage);

  /// In the dialog noConnectionTitle, if a vault can’t be opened. Usually the device has a copy of a vault which was open before.
  ///
  /// In en, this message translates to:
  /// **'AuthPass can’t reach {storage}, and there is no copy of “{name}” on this device. Try again when you are online.'**
  String noConnectionNoCopy(String storage, String name);

  /// In the dialog noConnectionTitle, if the current version of a vault can’t be loaded, or an attachment can’t be opened or added.
  ///
  /// In en, this message translates to:
  /// **'AuthPass can’t reach {storage}. Try again when you are online.'**
  String noConnectionText(String storage);

  /// In the dialog noConnectionTitle, after somebody entered the address of their own server (WebDAV) to sign in.
  ///
  /// In en, this message translates to:
  /// **'AuthPass can’t reach the server. Check its address and your connection.'**
  String get noConnectionAddress;

  /// Above the list of logins, if a vault from a cloud storage was opened without a connection. offlineCopyToday or similar follows in the same paragraph. Also a short message of its own after the button offlineRetry. Don’t mention the connection, as the storage can also have another problem.
  ///
  /// In en, this message translates to:
  /// **'AuthPass couldn’t load the current version.'**
  String get offlineNotLoaded;

  /// After offlineNotLoaded. The device keeps a copy of a vault from a cloud storage. offlineCopyHint follows.
  ///
  /// In en, this message translates to:
  /// **'This is the copy of “{name}” from today, {time}.'**
  String offlineCopyToday(String name, String time);

  /// Like offlineCopyToday.
  ///
  /// In en, this message translates to:
  /// **'This is the copy of “{name}” from yesterday, {time}.'**
  String offlineCopyYesterday(String name, String time);

  /// Like offlineCopyToday, if the copy is older than yesterday.
  ///
  /// In en, this message translates to:
  /// **'This is the copy of “{name}” from {date}, {time}.'**
  String offlineCopyOn(String name, String date, String time);

  /// Like offlineCopyToday, if AuthPass doesn’t know how old the copy is.
  ///
  /// In en, this message translates to:
  /// **'This is the copy of “{name}” on this device.'**
  String offlineCopyUndated(String name);

  /// Like offlineCopyToday, for more than one vault.
  ///
  /// In en, this message translates to:
  /// **'These vaults are copies on this device: {names}.'**
  String offlineCopies(String names);

  /// After offlineCopyToday, in the same paragraph.
  ///
  /// In en, this message translates to:
  /// **'You can use the logins as usual.'**
  String get offlineCopyHint;

  /// After offlineCopyHint, in the same paragraph. Saving needs a connection to the cloud storage.
  ///
  /// In en, this message translates to:
  /// **'Changes can only be saved online.'**
  String get offlineCopySaving;

  /// Button below offlineCopyHint. Loads the current version of the vault, if there is a connection by now.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get offlineRetry;

  /// Short message after the button offlineRetry. The current version would replace what somebody is typing.
  ///
  /// In en, this message translates to:
  /// **'Save or discard what you are editing first.'**
  String get offlineEditing;

  /// Short message while a vault is open. Another device, person or app saved it, and AuthPass has just loaded the new version by itself.
  ///
  /// In en, this message translates to:
  /// **'“{name}” was changed elsewhere and is up to date now.'**
  String vaultChangedElsewhere(String name);

  /// Like vaultChangedElsewhere, if the user has changes in this vault which are not saved yet. AuthPass keeps them together with the new version.
  ///
  /// In en, this message translates to:
  /// **'“{name}” was changed elsewhere and is up to date now. Your own changes are still there, but not saved yet.'**
  String vaultChangedElsewhereUnsaved(String name);

  /// Short message after the button offlineRetry.
  ///
  /// In en, this message translates to:
  /// **'Still no connection.'**
  String get offlineStill;

  /// Above the list of logins instead of offlineNotLoaded, if the server of the cloud storage answered with an error. offlineCopyToday or similar follows in the same paragraph.
  ///
  /// In en, this message translates to:
  /// **'{storage} has a problem right now.'**
  String offlineServerTrouble(String storage);

  /// Last sentence of the paragraph which starts with offlineServerTrouble.
  ///
  /// In en, this message translates to:
  /// **'AuthPass tries again by itself.'**
  String get offlineTriesAgain;

  /// In a dialog after offlineServerTrouble, if somebody wants to open a vault from this cloud storage.
  ///
  /// In en, this message translates to:
  /// **'There is no copy of “{name}” on this device. Try again later.'**
  String serverTroubleNoCopy(String name);

  /// Title of a dialog with unknownStorageText, after a tap on a vault in the list of recent vaults.
  ///
  /// In en, this message translates to:
  /// **'This version can’t open the vault'**
  String get unknownStorageTitle;

  /// In the dialog unknownStorageTitle. Somebody used a newer version, which supports more cloud storages, and then went back to an older one.
  ///
  /// In en, this message translates to:
  /// **'“{name}” was probably added with a newer version of AuthPass, which supports more storages. Update AuthPass and try again. Nothing happened to the vault itself.'**
  String unknownStorageText(String name);

  /// Short message after the button offlineRetry, if the paragraph above starts with offlineServerTrouble.
  ///
  /// In en, this message translates to:
  /// **'The problem is still there.'**
  String get offlineServerStill;

  /// Title of the page if somebody opens a vault which is in another account at AuthPass Cloud than the one which is signed in.
  ///
  /// In en, this message translates to:
  /// **'This vault is in another account'**
  String get cloudOtherAccountTitle;

  /// Below cloudOtherAccountTitle. The address of an account can change.
  ///
  /// In en, this message translates to:
  /// **'It belongs to the account last known as {owner}.'**
  String cloudOtherAccountOwner(String owner);

  /// Title of the page if the account at AuthPass Cloud doesn’t have a vault, and AuthPass doesn’t know whose it is.
  ///
  /// In en, this message translates to:
  /// **'This vault is not in your account'**
  String get cloudOtherAccountUnknownTitle;

  /// Below cloudOtherAccountUnknownTitle.
  ///
  /// In en, this message translates to:
  /// **'Another account can have it, or somebody deleted it.'**
  String get cloudOtherAccountUnknown;

  /// Title of the page if the account had the vault before.
  ///
  /// In en, this message translates to:
  /// **'This vault is no longer in {storage}'**
  String cloudOtherAccountGoneTitle(String storage);

  /// Below cloudOtherAccountGoneTitle.
  ///
  /// In en, this message translates to:
  /// **'It was in your account, so somebody probably deleted it there.'**
  String get cloudOtherAccountGone;

  /// Sentence after cloudOtherAccountOwner, cloudOtherAccountUnknown or cloudOtherAccountGone.
  ///
  /// In en, this message translates to:
  /// **'You are signed in as {account}.'**
  String cloudOtherAccountSignedInAs(String account);

  /// Last sentence on the page if somebody just tried to save the vault. Depending on the change, it stays in the open vault or was undone.
  ///
  /// In en, this message translates to:
  /// **'Your change was not saved.'**
  String get cloudOtherAccountNotSaved;

  /// Button on the page if AuthPass doesn’t know whose vault it is.
  ///
  /// In en, this message translates to:
  /// **'Sign in to another account'**
  String get cloudOtherAccountSignIn;

  /// Button which leads to signing in to the account of the vault.
  ///
  /// In en, this message translates to:
  /// **'Sign in as {owner}'**
  String cloudOtherAccountSignInAs(String owner);

  /// Button which opens the vault as it was when AuthPass loaded it last.
  ///
  /// In en, this message translates to:
  /// **'Open the copy on this device'**
  String get cloudOtherAccountOpenCopy;

  /// Button which closes the page, because the copy on this device is open already.
  ///
  /// In en, this message translates to:
  /// **'Keep using the copy'**
  String get cloudOtherAccountKeepCopy;

  /// First sentence of a notice above the logins. The other ones say how old the copy is.
  ///
  /// In en, this message translates to:
  /// **'Your account at {storage} doesn’t have this vault.'**
  String offlineOtherAccount(String storage);

  /// Last sentence of the notice with offlineOtherAccount.
  ///
  /// In en, this message translates to:
  /// **'Changes can’t be saved there now.'**
  String get offlineOtherAccountSaving;

  /// Button of the notice with offlineOtherAccount. It opens a page which explains it.
  ///
  /// In en, this message translates to:
  /// **'What to do'**
  String get offlineOtherAccountButton;

  /// Above the list of logins instead of offlineNotLoaded, after somebody changed the address of a server with storageChangeAddress. The vault is missing there, or another one has its place. offlineCopyToday or similar follows in the same paragraph.
  ///
  /// In en, this message translates to:
  /// **'AuthPass didn’t find this vault at the current address of {storage}, at least not with the same master password.'**
  String offlineMoved(String storage);

  /// Last sentence of the paragraph which starts with offlineMoved. The button below it is offlineRetry.
  ///
  /// In en, this message translates to:
  /// **'To save changes, open the vault from the list of files there.'**
  String get offlineMovedSaving;

  /// Above the list of logins instead of offlineNotLoaded, if somebody signed out of the cloud storage, or the sign-in ended. offlineCopyToday or similar follows in the same paragraph.
  ///
  /// In en, this message translates to:
  /// **'You are not signed in to {storage}.'**
  String offlineSignedOut(String storage);

  /// Last sentence of the paragraph which starts with offlineSignedOut. The button below it is saveSignInButton.
  ///
  /// In en, this message translates to:
  /// **'To save changes, sign in.'**
  String get offlineSignInToSave;

  /// In place of offlineSignInToSave, if AuthPass remembers the account from the last time.
  ///
  /// In en, this message translates to:
  /// **'To save changes, sign in as {account}.'**
  String offlineSignInAs(String account);

  /// Last sentence of the paragraph which starts with offlineNotLoaded, for a storage where AuthPass only gets access to the vaults somebody chose. The button below it is cloudStorageChooseVault.
  ///
  /// In en, this message translates to:
  /// **'To save changes, choose the vault in {storage} again.'**
  String offlineChooseToSave(String storage);

  ///
  ///
  /// In en, this message translates to:
  /// **'Unable to save file: {errorMessage}'**
  String errorWhileSavingBody(Object errorMessage);

  /// Title of a dialog. A vault in AuthPass Cloud could not be saved, because the user is signed out.
  ///
  /// In en, this message translates to:
  /// **'Sign in to save'**
  String get saveSignInTitle;

  /// Shown if a vault in AuthPass Cloud could not be saved, because the user is signed out. After signing in, the vault is saved without asking again.
  ///
  /// In en, this message translates to:
  /// **'Your changes are not saved yet, because you are not signed in to AuthPass Cloud. Keep the vault open until they are saved, or they are lost.'**
  String get saveSignInBody;

  /// Button below saveSignInBody and attachmentSignInBody. Opens the screen for signing in to AuthPass Cloud, and then carries on, for example saves the vault. Also below offlineSignInToSave, for any cloud storage.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get saveSignInButton;

  /// Shown if a vault cannot be saved, because its protection against guessing (see vaultProtectionIntro) needs more memory than the device has.
  ///
  /// In en, this message translates to:
  /// **'This device does not have enough free memory to save the vault. Nothing was saved, and nothing is lost while the vault stays open. Close other apps and try again.'**
  String get errorWhileSavingMemory;

  /// Shown if a database cannot be saved, because the stored file was changed by another device or app and cannot be opened with the password used here.
  ///
  /// In en, this message translates to:
  /// **'{fileName} was changed elsewhere, and AuthPass could not open the new version. Its master password may have been changed.\n\nNothing was overwritten. To keep your changes, save them to another file with \"{saveAs}\".'**
  String errorWhileSavingUnreadable(String fileName, String saveAs);

  /// keepass files loaded through a URL can't be saved.
  ///
  /// In en, this message translates to:
  /// **'Sorry, this vault does not support saving. Please open a vault from a local file. Or use \"Save As\".'**
  String get databaseDoesNotSupportSaving;

  /// dialog title for an invalid key of a one time password (OTP/TOTP)
  ///
  /// In en, this message translates to:
  /// **'Invalid Key'**
  String get otpInvalidKeyTitle;

  ///
  ///
  /// In en, this message translates to:
  /// **'Given input is not a valid base32 TOTP code. Please verify your input.'**
  String get otpInvalidKeyBody;

  /// Title of the dialog after somebody enters or scans the key for one-time codes (2FA). Explained by otpUnsupportedTokenBody.
  ///
  /// In en, this message translates to:
  /// **'Token not supported'**
  String get otpUnsupportedTokenTitle;

  /// Shown in place of the one-time code (2FA) of an entry, and in the dialog otpUnsupportedTokenTitle. The token itself is fine, but AuthPass would show wrong codes. Keep SHA1, SHA256, SHA512, HOTP and Steam as they are.
  ///
  /// In en, this message translates to:
  /// **'AuthPass can\'t create codes for this token. It supports time-based codes with SHA1, SHA256 or SHA512, but not counter-based (HOTP) or Steam codes.'**
  String get otpUnsupportedTokenBody;

  /// No description provided for @otpUnsupportedMigrationTitle.
  ///
  /// In en, this message translates to:
  /// **'Unsupported OTP Migration'**
  String get otpUnsupportedMigrationTitle;

  /// No description provided for @otpUnsupportedMigrationBody.
  ///
  /// In en, this message translates to:
  /// **'We currently only support single item migrations. Got {uriCount}'**
  String otpUnsupportedMigrationBody(Object uriCount);

  ///
  ///
  /// In en, this message translates to:
  /// **'Time Based Authentication'**
  String get otpPromptTitle;

  ///
  ///
  /// In en, this message translates to:
  /// **'Please enter time based key.'**
  String get otpPromptHelperText;

  ///
  ///
  /// In en, this message translates to:
  /// **'Error generating invite code: {errorMessage}'**
  String otpErrorMessageGeneration(Object errorMessage);

  ///
  ///
  /// In en, this message translates to:
  /// **'Copy Secret'**
  String get otpCopySecretActionLabel;

  /// The label for entries which show a one time token for a TOTP
  ///
  /// In en, this message translates to:
  /// **'One Time Token'**
  String get otpEntryLabel;

  ///
  ///
  /// In en, this message translates to:
  /// **'Protected field. Click to reveal.'**
  String get entryFieldProtected;

  ///
  ///
  /// In en, this message translates to:
  /// **'Show protected field'**
  String get entryFieldActionRevealField;

  /// Title of a dialog. An attachment could not be opened or added, because the user is signed out. Its button is saveSignInButton.
  ///
  /// In en, this message translates to:
  /// **'Sign in to AuthPass Cloud'**
  String get attachmentSignInTitle;

  /// Text of the dialog attachmentSignInTitle, both for opening and for adding an attachment. After signing in, AuthPass carries on without asking again.
  ///
  /// In en, this message translates to:
  /// **'AuthPass Cloud stores this attachment, so you have to sign in.'**
  String get attachmentSignInBody;

  /// Title of a dialog with attachmentMissing, attachmentChanged or attachmentUnknownFormat.
  ///
  /// In en, this message translates to:
  /// **'Can’t open the attachment'**
  String get attachmentUnavailableTitle;

  /// In the dialog attachmentUnavailableTitle. The vault only has a reference to the attachment, for example because the account was deleted.
  ///
  /// In en, this message translates to:
  /// **'This attachment is no longer in AuthPass Cloud.'**
  String get attachmentMissing;

  /// In the dialog attachmentUnavailableTitle. What the server sent is not what AuthPass has uploaded.
  ///
  /// In en, this message translates to:
  /// **'This attachment was changed or damaged in AuthPass Cloud, so AuthPass doesn’t open it.'**
  String get attachmentChanged;

  /// In the dialog attachmentUnavailableTitle.
  ///
  /// In en, this message translates to:
  /// **'This attachment was added with a newer version of AuthPass. Update AuthPass to open it.'**
  String get attachmentUnknownFormat;

  ///
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get entryAttachmentOpenActionLabel;

  ///
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get entryAttachmentShareActionLabel;

  /// the 'subject' passed to the system when sharing an attachment.
  ///
  /// In en, this message translates to:
  /// **'Attachment'**
  String get entryAttachmentShareSubject;

  ///
  ///
  /// In en, this message translates to:
  /// **'Save to device'**
  String get entryAttachmentSaveActionLabel;

  ///
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get entryAttachmentRemoveActionLabel;

  ///
  ///
  /// In en, this message translates to:
  /// **'Do you really want to delete {attachmentLabel}?'**
  String entryAttachmentRemoveConfirm(Object attachmentLabel);

  ///
  ///
  /// In en, this message translates to:
  /// **'Renaming field'**
  String get entryRenameFieldPromptTitle;

  ///
  ///
  /// In en, this message translates to:
  /// **'Hide'**
  String get removerecentfile;

  ///
  ///
  /// In en, this message translates to:
  /// **'Enter the new name for the field'**
  String get entryRenameFieldPromptLabel;

  /// Shown when renaming would overwrite an existing field or an unsaved edit.
  ///
  /// In en, this message translates to:
  /// **'That field name is already in use. Choose another name.'**
  String get entryFieldNameInUse;

  /// Shown when a regular entry field is added with, or renamed to, a name used for TOTP data.
  ///
  /// In en, this message translates to:
  /// **'That name is reserved for one-time passwords. Choose another name.'**
  String get entryFieldNameReserved;

  /// Shown when a custom entry field is added with, or renamed to, a name used for passkey data.
  ///
  /// In en, this message translates to:
  /// **'That name is reserved for passkeys. Choose another name.'**
  String get entryFieldNameReservedPasskey;

  /// Label of a read-only row in the entry details. The row shows the website and account name of the passkey stored in this entry.
  ///
  /// In en, this message translates to:
  /// **'Passkey'**
  String get entryPasskeyLabel;

  /// Title of a dialog that explains passkeys. It opens when the user taps the passkey in the entry details.
  ///
  /// In en, this message translates to:
  /// **'About this passkey'**
  String get entryPasskeyInfoTitle;

  /// First paragraph of the dialog that explains passkeys in the entry details.
  ///
  /// In en, this message translates to:
  /// **'A passkey lets you sign in without a password. Your vault keeps its private key. The website only has the matching public key, which nobody can use to sign in.'**
  String get entryPasskeyInfoBody;

  /// Second paragraph of the dialog that explains passkeys in the entry details. Website and user name are the regular entry fields.
  ///
  /// In en, this message translates to:
  /// **'This passkey only works for {site}. The website set that when the passkey was created. Changing this entry’s website or user name doesn’t affect it.'**
  String entryPasskeyInfoSite(String site);

  /// Last paragraph of the dialog that explains passkeys in the entry details.
  ///
  /// In en, this message translates to:
  /// **'Each entry holds one passkey. If you have several accounts on a website, each account’s passkey has its own entry.'**
  String get entryPasskeyInfoAccounts;

  /// Tooltip of the button beside the passkey in the entry details. It asks for confirmation before removing the passkey from the entry.
  ///
  /// In en, this message translates to:
  /// **'Remove passkey'**
  String get entryPasskeyRemoveAction;

  /// Title of the confirmation dialog for removing a passkey from an entry.
  ///
  /// In en, this message translates to:
  /// **'Remove this passkey?'**
  String get entryPasskeyRemoveTitle;

  /// Text of the confirmation dialog for removing a passkey from an entry. Until the user saves the entry, they can still discard the change.
  ///
  /// In en, this message translates to:
  /// **'You won’t be able to sign in with it any more. Make sure you have another way to sign in. The passkey is removed when you save the entry.'**
  String get entryPasskeyRemoveBody;

  /// Button that confirms removing a passkey from an entry.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get entryPasskeyRemoveConfirm;

  /// Shown in the passkey row of the entry details, in place of the website and account name, if AuthPass can’t read the stored passkey.
  ///
  /// In en, this message translates to:
  /// **'This passkey is incomplete, damaged or not supported.'**
  String get entryPasskeyUnreadable;

  ///
  ///
  /// In en, this message translates to:
  /// **'Paste from Clipboard'**
  String get promptDialogPasteActionTooltip;

  /// sometimes the paste shortcut is not working properly, so tell users they can use the paste button from the UI
  ///
  /// In en, this message translates to:
  /// **'Hint: If you need to paste, try the button to the left ;-)'**
  String get promptDialogPasteHint;

  ///
  ///
  /// In en, this message translates to:
  /// **'Error while handling action'**
  String get genericErrorDialogTitle;

  ///
  ///
  /// In en, this message translates to:
  /// **'Encountered an unexpected error. {errorMessage}'**
  String genericErrorDialogBody(Object errorMessage);

  /// menu entry in the 'save as' dialog for saving as local file.
  ///
  /// In en, this message translates to:
  /// **'Local File'**
  String get saveAsEntryLocalFile;

  /// When selecting custom icons, users can choose a png image. This is the name of the 'file group'
  ///
  /// In en, this message translates to:
  /// **'Images (png)'**
  String get fileTypePngs;

  ///
  ///
  /// In en, this message translates to:
  /// **'SELECT ICON'**
  String get selectIconDialogAction;

  ///
  ///
  /// In en, this message translates to:
  /// **'RETRY'**
  String get retryDialogActionLabel;

  ///
  ///
  /// In en, this message translates to:
  /// **'Error during api call. {errorMessage}'**
  String errorDuringNetworkCall(Object errorMessage);

  /// menu entry in password list to allow users to authenticate with AuthPass Cloud
  ///
  /// In en, this message translates to:
  /// **'Authenticate with AuthPass Cloud'**
  String get menuItemAuthPassCloudAuthenticate;

  ///
  ///
  /// In en, this message translates to:
  /// **'You have changes in \"{fileName}\", which does not support writing of changes.'**
  String changesWithoutSaving(Object fileName);

  ///
  ///
  /// In en, this message translates to:
  /// **'Save locally'**
  String get changesSaveLocally;

  /// Action to remove a selected color and reset to default.
  ///
  /// In en, this message translates to:
  /// **'Clear Color'**
  String get clearColor;

  /// Shown below the path of a database file which is stored on this device, in place of the name of a cloud storage.
  ///
  /// In en, this message translates to:
  /// **'This device'**
  String get databaseStorageDevice;

  /// Only on the website web.authpass.app. Shown below the name of a database file before it is unlocked, in its settings and after it was saved. A website cannot write to the file the user chose, so AuthPass keeps the changed copy in the browser.
  ///
  /// In en, this message translates to:
  /// **'AuthPass saves changes in this browser only, not in a file on your device.'**
  String get fileSavedInBrowserOnly;

  /// Shown below the path of a database file which was opened from a URL, in place of the name of a cloud storage.
  ///
  /// In en, this message translates to:
  /// **'Web address'**
  String get databaseStorageUrl;

  /// Shown below the name of the cloud storage of a database file. This is the account used in AuthPass. It is not necessarily the owner of the file, because the file can be shared.
  ///
  /// In en, this message translates to:
  /// **'Signed in as {account}'**
  String databaseStorageAccount(String account);

  /// Switch on the database screen, enabling this database for AutoFill on iPhone, iPad and Mac, and in Chrome.
  ///
  /// In en, this message translates to:
  /// **'AutoFill'**
  String get databaseAutofill;

  /// Explains what enabling AutoFill for a database does.
  ///
  /// In en, this message translates to:
  /// **'Offer this vault\'s entries when apps and websites ask for a password.'**
  String get databaseAutofillSubtitle;

  /// Shown when AutoFill is on for a database, so it is clear a second copy of the file exists and what removes it.
  ///
  /// In en, this message translates to:
  /// **'An encrypted copy of this vault is kept for AutoFill until you switch it off, or close the vault.'**
  String get databaseAutofillCopyWarning;

  /// Shown briefly after a database was closed or saved to another place. That worked, but the copy described in databaseAutofillCopyWarning is still there.
  ///
  /// In en, this message translates to:
  /// **'The encrypted copy kept for AutoFill could not be removed. AuthPass will try again later.'**
  String get databaseAutofillCopyNotRemoved;

  /// Shown briefly on an iPhone or iPad. The user created a passkey with AutoFill, which AuthPass adds to the vault later. That did not work now, for example without an internet connection.
  ///
  /// In en, this message translates to:
  /// **'A new passkey could not be saved in “{vaultName}” yet. Until then it only works on this device. AuthPass tries again when you return to the app.'**
  String newPasskeyNotSaved(String vaultName);

  /// Shown briefly on an iPhone or iPad. The user created a passkey with AutoFill, which AuthPass adds to the vault later. That is not possible now, because AutoFill was turned off for the vault or the vault is read-only.
  ///
  /// In en, this message translates to:
  /// **'A new passkey can\'t be saved in “{vaultName}”. Turn on AutoFill for this vault, and check that AuthPass can change the vault.'**
  String newPasskeyNotAllowed(String vaultName);

  /// Title of a question on an iPhone or iPad. AuthPass does not know for sure which vault a new passkey belongs to.
  ///
  /// In en, this message translates to:
  /// **'Add passkey to this vault?'**
  String get newPasskeyVaultTitle;

  /// Text of a question on an iPhone or iPad. The user created a passkey with AutoFill, but the vault it is for is not open, or was removed from the list of recent files.
  ///
  /// In en, this message translates to:
  /// **'You created a passkey for {website} in a vault that isn\'t open. “{vaultName}” seems to be the same vault or a copy of it. Add the passkey there? Everyone who can open “{vaultName}” can then use it.'**
  String newPasskeyVaultBody(String website, String vaultName);

  /// Button which adds the new passkey to the vault.
  ///
  /// In en, this message translates to:
  /// **'Add passkey'**
  String get newPasskeyVaultAdd;

  /// Button which leaves the new passkey out of the vault for now. AuthPass asks again another time.
  ///
  /// In en, this message translates to:
  /// **'Not now'**
  String get newPasskeyVaultNotNow;

  /// Shown once on an iPhone or iPad. A passkey the user created with AutoFill is lost, for example because the device was restored from a backup before AuthPass could add the passkey to the vault.
  ///
  /// In en, this message translates to:
  /// **'AuthPass can\'t read a new passkey that wasn\'t in your vault yet. If you can\'t sign in to a website any more, create a new passkey there.'**
  String get newPasskeyUnreadable;

  /// Shown instead of the AutoFill switch for kdbx3 databases, which cannot be mirrored for the extension.
  ///
  /// In en, this message translates to:
  /// **'AutoFill needs KDBX 4. Upgrade this vault below to use it.'**
  String get databaseAutofillNeedsKdbx4;

  /// Explains the AutoFill switch of a database where only Chrome uses it, for example on Windows. “AutoFill” is autofillPageTitle
  ///
  /// In en, this message translates to:
  /// **'Fill this vault’s entries in your browser, if you allow it under Settings › AutoFill.'**
  String get databaseAutofillChrome;

  /// Shown on a Mac after databaseAutofillCopyWarning or databaseAutofillSubtitle
  ///
  /// In en, this message translates to:
  /// **'This switch also applies to the browser extension.'**
  String get databaseAutofillAlsoChrome;

  /// Explains the AutoFill switch of a kdbx3 database on a Mac, where Chrome can use it, but Safari and other apps can’t
  ///
  /// In en, this message translates to:
  /// **'Applies only to the browser extension. Safari and other apps need KDBX 4. Upgrade this vault below to use it there, too.'**
  String get databaseAutofillOnlyChrome;

  /// Reminder that iOS needs AuthPass enabled as a credential provider as well.
  ///
  /// In en, this message translates to:
  /// **'Also turn AuthPass on in Settings › General › AutoFill & Passwords.'**
  String get databaseAutofillSystemHint;

  ///
  ///
  /// In en, this message translates to:
  /// **'Upgrade to {versionName}'**
  String databaseKdbxUpgradeVersion(Object versionName);

  /// Title of the dialog shown before a database is converted from the file format KDBX 3 to KDBX 4.
  ///
  /// In en, this message translates to:
  /// **'Upgrade to KDBX 4?'**
  String get kdbx4UpgradeDialogTitle;

  /// Explains what the upgrade of a database to KDBX 4 means for the user.
  ///
  /// In en, this message translates to:
  /// **'AutoFill needs this newer file format. Your master password stays the same.\n\nAuthPass cannot convert the file back. Other apps which open this vault must support KDBX 4.'**
  String get kdbx4UpgradeDialogMessage;

  /// Recommended button in the KDBX 4 upgrade dialog. The user chooses where to save a copy of the current file, then the upgrade starts.
  ///
  /// In en, this message translates to:
  /// **'Save a copy first'**
  String get kdbx4UpgradeCopyAction;

  /// Button in the KDBX 4 upgrade dialog, which starts the upgrade right away.
  ///
  /// In en, this message translates to:
  /// **'Upgrade without a copy'**
  String get kdbx4UpgradeWithoutCopyAction;

  /// Progress message while the current version of a database is loaded, before it is upgraded to KDBX 4.
  ///
  /// In en, this message translates to:
  /// **'Loading the current file'**
  String get kdbx4UpgradeLoading;

  /// Progress message while a database is upgraded to KDBX 4 and compared with the original.
  ///
  /// In en, this message translates to:
  /// **'Upgrading and checking'**
  String get kdbx4UpgradeRunning;

  /// Shown after a database was upgraded to KDBX 4, checked and saved.
  ///
  /// In en, this message translates to:
  /// **'{numEntries, plural, =0 {Upgraded to KDBX 4 and saved. AuthPass compared the new file with the old one, nothing was lost.} =1 {Upgraded to KDBX 4 and saved. AuthPass compared the new file with the old one, your entry is unchanged.} other {Upgraded to KDBX 4 and saved. AuthPass compared the new file with the old one, all {numEntries} entries are unchanged.}}'**
  String kdbx4UpgradeSuccessful(int numEntries);

  /// Title of the dialog shown if a database was not upgraded to KDBX 4. The message below it explains why.
  ///
  /// In en, this message translates to:
  /// **'Vault not upgraded'**
  String get kdbx4UpgradeFailedTitle;

  /// Reason why a database was not upgraded to KDBX 4: it was opened from a place AuthPass cannot write to.
  ///
  /// In en, this message translates to:
  /// **'AuthPass cannot save to this file. Save the vault in another place first, then upgrade it there.'**
  String get kdbx4UpgradeReadOnly;

  /// Reason why a database was not upgraded to KDBX 4: the user edited it and did not save yet.
  ///
  /// In en, this message translates to:
  /// **'This vault has unsaved changes. Save them first, then upgrade.'**
  String get kdbx4UpgradeUnsavedChanges;

  /// Reason why a database was not upgraded to KDBX 4: see duplicateEntriesDialogMessage. AuthPass offers the repair when the database is opened.
  ///
  /// In en, this message translates to:
  /// **'This vault contains duplicate entries. Close it, open it again and repair it first, then upgrade.'**
  String get kdbx4UpgradeDuplicateEntries;

  /// Reason why a database was not upgraded to KDBX 4: the file could not be loaded from where it is stored, for example without an internet connection.
  ///
  /// In en, this message translates to:
  /// **'AuthPass could not load the current version of this vault. Check your connection and try again.'**
  String get kdbx4UpgradeUnavailable;

  /// Reason why a database was not upgraded to KDBX 4: it already was, probably on another device.
  ///
  /// In en, this message translates to:
  /// **'This vault already uses KDBX 4. AuthPass has opened the current version.'**
  String get kdbx4UpgradeAlreadyUpgraded;

  /// Reason why a database was not upgraded to KDBX 4: it changed here or on another device while the upgrade was running.
  ///
  /// In en, this message translates to:
  /// **'The vault was changed or saved in the meantime. Nothing was upgraded. Please try again.'**
  String get kdbx4UpgradeChanged;

  /// Reason why a database was not upgraded to KDBX 4: the automatic check found a difference or could not read the upgraded file.
  ///
  /// In en, this message translates to:
  /// **'AuthPass checked the upgraded file, but it was not the same as the original. It was not saved. Your vault is unchanged and you can keep using it.'**
  String get kdbx4UpgradeCheckFailed;

  /// Reason why a database was not upgraded to KDBX 4: writing the file failed, for example without an internet connection.
  ///
  /// In en, this message translates to:
  /// **'The upgraded file could not be saved. AuthPass keeps using the old version. Check your connection and try again.'**
  String get kdbx4UpgradeNotSaved;

  /// Reason why a database was not upgraded to KDBX 4: the user wanted to save a copy first, but that failed.
  ///
  /// In en, this message translates to:
  /// **'The copy could not be saved, so the vault was not upgraded.'**
  String get kdbx4UpgradeCopyFailed;

  /// Reason why a database was not upgraded to KDBX 4: the user wanted to save a copy first, but chose the open file. The upgrade would overwrite that copy.
  ///
  /// In en, this message translates to:
  /// **'This is the vault itself. Choose another name or folder for the copy.'**
  String get kdbx4UpgradeCopySameFile;

  /// Above the path of a vault.
  ///
  /// In en, this message translates to:
  /// **'Path'**
  String get databasePath;

  ///
  ///
  /// In en, this message translates to:
  /// **'Reload and merge'**
  String get databaseReload;

  /// While an action is running this is displayed as status message. Don't worry too much, users should typically not see this for too long (if at all)
  ///
  /// In en, this message translates to:
  /// **'Status: {statusProgress}'**
  String progressStatus(Object statusProgress);

  ///
  ///
  /// In en, this message translates to:
  /// **'Finished Merge {status}'**
  String finishedMerge(Object status);

  ///
  ///
  /// In en, this message translates to:
  /// **'Close and lock'**
  String get closeAndLockFile;

  /// displayed instead of entry label, if entry has no name or it is blank.
  ///
  /// In en, this message translates to:
  /// **'(Unnamed)'**
  String get unnamedEntryPlaceholder;

  /// displayed instead of a groups name, it is unnamed or it's name is empty
  ///
  /// In en, this message translates to:
  /// **'(Unnamed)'**
  String get unnamedGroupPlaceholder;

  ///
  ///
  /// In en, this message translates to:
  /// **'(Unnamed)'**
  String get unnamedFilePlaceholder;

  ///
  ///
  /// In en, this message translates to:
  /// **'Vaults'**
  String get files;

  /// Tooltip for logging out of a cloud storage provider.
  ///
  /// In en, this message translates to:
  /// **'Logout'**
  String get logoutTooltip;

  /// Title of the message shown if signing out of a cloud storage didn't work.
  ///
  /// In en, this message translates to:
  /// **'You are not signed out'**
  String get signOutFailedTitle;

  /// Message shown if signing out of a cloud storage didn't work, for example because the password store of the computer is locked.
  ///
  /// In en, this message translates to:
  /// **'AuthPass could not delete your sign-in to {storage} from this device. Please try again.'**
  String signOutFailedBody(String storage);

  /// deleted file from cloud storage.
  ///
  /// In en, this message translates to:
  /// **'Successfully deleted file.'**
  String get successfullyDeletedFileCloudStorage;

  ///
  ///
  /// In en, this message translates to:
  /// **'Sharing Options for {fileName}'**
  String shareDialogTitle(Object fileName);

  ///
  ///
  /// In en, this message translates to:
  /// **'Share …'**
  String get shareFileActionLabel;

  ///
  ///
  /// In en, this message translates to:
  /// **'Vault not shared yet.'**
  String get shareTokenListEmptyScreenPlaceholder;

  /// User did not specify a description for a given share code.
  ///
  /// In en, this message translates to:
  /// **'No Label/Description'**
  String get shareTokenNoLabel;

  /// Share Code allows reading and writing
  ///
  /// In en, this message translates to:
  /// **'Read/Write'**
  String get shareTokenReadWrite;

  /// Share code only allows reading.
  ///
  /// In en, this message translates to:
  /// **'Read only'**
  String get shareTokenReadOnly;

  ///
  ///
  /// In en, this message translates to:
  /// **'Share vault'**
  String get shareCreateTokenDialogTitle;

  /// switch between read only and read/write
  ///
  /// In en, this message translates to:
  /// **'Read only'**
  String get shareCreateTokenReadOnly;

  /// help text for the switch between read only and read/write
  ///
  /// In en, this message translates to:
  /// **'Do not allow saving of changes'**
  String get shareCreateTokenReadOnlyHelpText;

  /// Allows users to add a description/label to a share code.
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get shareCreateTokenLabelText;

  /// the placeholder/hint text displayed when the user has not yet entered a label
  ///
  /// In en, this message translates to:
  /// **'Share for my friend'**
  String get shareCreateTokenLabelHint;

  ///
  ///
  /// In en, this message translates to:
  /// **'Optional label to differentiate share code.'**
  String get shareCreateTokenLabelHelp;

  /// snackbar when share code was created successfully.
  ///
  /// In en, this message translates to:
  /// **'Successfully created share code.'**
  String get shareCreateTokenSuccess;

  ///
  ///
  /// In en, this message translates to:
  /// **'Share vault with secret share code'**
  String get sharePresentDialogTitle;

  ///
  ///
  /// In en, this message translates to:
  /// **'Using the following share code users can access the vault. They will need the password and/or key file to open it.'**
  String get sharePresentDialogHelp;

  ///
  ///
  /// In en, this message translates to:
  /// **'Share Code'**
  String get sharePresentToken;

  ///
  ///
  /// In en, this message translates to:
  /// **'Copied share code to clipboard.'**
  String get sharePresentCopied;

  /// Allows users to open cloud files using a share code/token.
  ///
  /// In en, this message translates to:
  /// **'Open with Share Code'**
  String get authPassCloudOpenWithShareCodeTooltip;

  ///
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get authPassCloudShareFileActionLabel;

  /// A setting which can be turned on and off. Files attached to an entry are then stored in AuthPass Cloud instead of in the vault.
  ///
  /// In en, this message translates to:
  /// **'Keep new attachments in AuthPass Cloud'**
  String get preferenceAuthPassCloudAttachmentTitle;

  /// Below preferenceAuthPassCloudAttachmentTitle.
  ///
  /// In en, this message translates to:
  /// **'Encrypted and separate from the vault, so it stays small. Only for vaults in AuthPass Cloud. Attachments you already have stay where they are.'**
  String get preferenceAuthPassCloudAttachmentSubtitle;

  /// Leads to a page in the settings, which has the title cloudAttachmentsPageTitle. It lists the files which somebody has attached to entries and which AuthPass Cloud stores, and lets them delete those they no longer need.
  ///
  /// In en, this message translates to:
  /// **'Attachments in AuthPass Cloud'**
  String get cloudAttachmentsTitle;

  /// Title above the page to which cloudAttachmentsTitle leads. Has to be short, or else it is cut off on a phone.
  ///
  /// In en, this message translates to:
  /// **'Cloud attachments'**
  String get cloudAttachmentsPageTitle;

  /// Below cloudAttachmentsTitle, where the settings lead to the page.
  ///
  /// In en, this message translates to:
  /// **'See what is there, and delete what you no longer need'**
  String get cloudAttachmentsSubtitle;

  /// On the page cloudAttachmentsTitle. How many files there are and how large they are together.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 file} other{{count} files}}, {size}'**
  String cloudAttachmentsSum(int count, String size);

  /// On the page cloudAttachmentsTitle. Below cloudAttachmentsSum. “Their” are the files.
  ///
  /// In en, this message translates to:
  /// **'Encrypted: AuthPass Cloud knows neither their names nor what is in them.'**
  String get cloudAttachmentsEncrypted;

  /// In place of cloudAttachmentsEncrypted, as long as AuthPass Cloud has names which older versions of AuthPass have sent. AuthPass moves them into the vaults.
  ///
  /// In en, this message translates to:
  /// **'Encrypted: AuthPass Cloud can’t see what is in them. It still has {count, plural, =1{the name of 1 older file} other{the names of {count} older files}}, and forgets each one once it is saved in its vault.'**
  String cloudAttachmentsOldNames(int count);

  /// On the page cloudAttachmentsTitle. Shown if there is nothing to list.
  ///
  /// In en, this message translates to:
  /// **'There are no attachments in AuthPass Cloud. When you add one to an entry, it shows up here.'**
  String get cloudAttachmentsEmpty;

  /// On the page cloudAttachmentsTitle. Above the list, which then only has what the vaults know.
  ///
  /// In en, this message translates to:
  /// **'There is no connection to AuthPass Cloud. These are the attachments your open vaults know. You can delete files once you are connected again.'**
  String get cloudAttachmentsOffline;

  /// On the page cloudAttachmentsTitle. Shown instead of the list, with the button saveSignInButton.
  ///
  /// In en, this message translates to:
  /// **'Sign in to AuthPass Cloud to see your attachments there.'**
  String get cloudAttachmentsSignedOut;

  /// On the page cloudAttachmentsTitle. Shown instead of the list after an unexpected problem, with the button cloudAttachmentsRetry.
  ///
  /// In en, this message translates to:
  /// **'The list couldn’t be loaded.'**
  String get cloudAttachmentsFailed;

  /// On the page cloudAttachmentsTitle. Button which loads the list again.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get cloudAttachmentsRetry;

  /// On the page cloudAttachmentsTitle. Heading above files which can be deleted. cloudAttachmentsUnusedText explains it.
  ///
  /// In en, this message translates to:
  /// **'Not used any more'**
  String get cloudAttachmentsUnused;

  /// On the page cloudAttachmentsTitle. Below the heading cloudAttachmentsUnused.
  ///
  /// In en, this message translates to:
  /// **'No open vault has them any more, and AuthPass Cloud knows no other vault which does.'**
  String get cloudAttachmentsUnusedText;

  /// On the page cloudAttachmentsTitle. Button beside the heading cloudAttachmentsUnused. Leads to the dialog cloudAttachmentsDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Delete it} =2{Delete both} other{Delete all {count}}}'**
  String cloudAttachmentsDeleteAll(int count);

  /// On the page cloudAttachmentsTitle. Heading above files which are only in the history of an entry. cloudAttachmentsEarlierText explains it.
  ///
  /// In en, this message translates to:
  /// **'Only in earlier versions'**
  String get cloudAttachmentsEarlier;

  /// On the page cloudAttachmentsTitle. Below the heading cloudAttachmentsEarlier.
  ///
  /// In en, this message translates to:
  /// **'They were removed from the entry, but its history can still bring them back.'**
  String get cloudAttachmentsEarlierText;

  /// On the page cloudAttachmentsTitle. Button beside the heading cloudAttachmentsEarlier. Leads to a dialog to choose what to delete.
  ///
  /// In en, this message translates to:
  /// **'Choose'**
  String get cloudAttachmentsChoose;

  /// On the page cloudAttachmentsTitle. Heading above files which an entry has.
  ///
  /// In en, this message translates to:
  /// **'In use'**
  String get cloudAttachmentsInUse;

  /// On the page cloudAttachmentsTitle. Heading above a list of vaults, with the number of files in each.
  ///
  /// In en, this message translates to:
  /// **'From vaults which are not open'**
  String get cloudAttachmentsClosed;

  /// On the page cloudAttachmentsTitle. Below the heading cloudAttachmentsClosed. “Their” are the files.
  ///
  /// In en, this message translates to:
  /// **'Open the vault to see their names, and which of them it still uses.'**
  String get cloudAttachmentsClosedText;

  /// On the page cloudAttachmentsTitle. Instead of the name of a vault, below the heading cloudAttachmentsClosed. For example, somebody else has shared the vault, and this device doesn’t know it any more.
  ///
  /// In en, this message translates to:
  /// **'A vault which this device doesn’t know'**
  String get cloudAttachmentsOtherVault;

  /// On the page cloudAttachmentsTitle. Button beside a vault below the heading cloudAttachmentsClosed.
  ///
  /// In en, this message translates to:
  /// **'Open vault'**
  String get cloudAttachmentsOpenVault;

  /// On the page cloudAttachmentsTitle. Heading above files which none of the open vaults knows. cloudAttachmentsUnknownText explains it.
  ///
  /// In en, this message translates to:
  /// **'Not in your open vaults'**
  String get cloudAttachmentsUnknown;

  /// On the page cloudAttachmentsTitle. Below the heading cloudAttachmentsUnknown, and in the dialog about such a file.
  ///
  /// In en, this message translates to:
  /// **'Maybe a vault outside of AuthPass Cloud still uses them, for example one on a computer.'**
  String get cloudAttachmentsUnknownText;

  /// On the page cloudAttachmentsTitle. Instead of the name of a file.
  ///
  /// In en, this message translates to:
  /// **'Unknown file'**
  String get cloudAttachmentsUnknownFile;

  /// On the page cloudAttachmentsTitle. Leads to the files which were deleted and can still be brought back.
  ///
  /// In en, this message translates to:
  /// **'Deleted'**
  String get cloudAttachmentsDeletedTitle;

  /// On the page cloudAttachmentsTitle. Below cloudAttachmentsDeletedTitle.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 file} other{{count} files}}, kept for 30 days'**
  String cloudAttachmentsDeletedText(int count);

  /// On the page cloudAttachmentsTitle. Below a deleted file. From this day on, nobody can bring it back.
  ///
  /// In en, this message translates to:
  /// **'Gone on {date}'**
  String cloudAttachmentsGoneOn(String date);

  /// On the page cloudAttachmentsTitle. Button beside a deleted file.
  ///
  /// In en, this message translates to:
  /// **'Bring back'**
  String get cloudAttachmentsRestore;

  /// On the page cloudAttachmentsTitle. Short message after bringing back deleted files.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{The file is back} other{{count} files are back}}'**
  String cloudAttachmentsRestored(int count);

  /// On the page cloudAttachmentsTitle. Short message after deleting files, with the button undoButtonLabel.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 file deleted} other{{count} files deleted}}'**
  String cloudAttachmentsDeleted(int count);

  /// On the page cloudAttachmentsTitle. Short message after deleting files.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 file wasn’t deleted} other{{count} files weren’t deleted}}, because a vault might still need it'**
  String cloudAttachmentsStillNeeded(int count);

  /// On the page cloudAttachmentsTitle. Below the name of a file which only the history of an entry has.
  ///
  /// In en, this message translates to:
  /// **'Earlier version of {entry}'**
  String cloudAttachmentsEarlierOf(String entry);

  /// On the page cloudAttachmentsTitle. Below the name of a file which no entry has any more.
  ///
  /// In en, this message translates to:
  /// **'Was in {entry}'**
  String cloudAttachmentsWasIn(String entry);

  /// On the page cloudAttachmentsTitle. In the dialog about a file.
  ///
  /// In en, this message translates to:
  /// **'The entry “{entry}” has this file. To delete it, remove it from the entry first.'**
  String cloudAttachmentsInfoInUse(String entry);

  /// About a file in AuthPass Cloud, in place of cloudAttachmentsInfoInUse: the vault as it is stored still has it in the entry, so it can't be deleted yet.
  ///
  /// In en, this message translates to:
  /// **'It was removed from the entry “{entry}”, but the vault isn’t saved yet.'**
  String cloudAttachmentsInfoNotSaved(String entry);

  /// On the page cloudAttachmentsTitle. In the dialog about a file.
  ///
  /// In en, this message translates to:
  /// **'It was removed from the entry “{entry}”. An earlier version of the entry still has it.'**
  String cloudAttachmentsInfoEarlier(String entry);

  /// On the page cloudAttachmentsTitle. In the dialog about a file.
  ///
  /// In en, this message translates to:
  /// **'It was in the entry “{entry}”. No open vault has it any more.'**
  String cloudAttachmentsInfoUnused(String entry);

  /// About a file in AuthPass Cloud, in place of cloudAttachmentsInfoUnused, if the vault only knows its name.
  ///
  /// In en, this message translates to:
  /// **'No open vault has it any more. Nothing tells in which entry it was.'**
  String get cloudAttachmentsInfoNoEntry;

  /// About a file in AuthPass Cloud from the section cloudAttachmentsUnknown.
  ///
  /// In en, this message translates to:
  /// **'None of your open vaults knows this file. Maybe a vault outside of AuthPass Cloud still uses it, for example one on a computer.'**
  String get cloudAttachmentsInfoUnknown;

  /// On the page cloudAttachmentsTitle. In the dialog about a file. AuthPass Cloud keeps some of the versions of a vault which were saved before.
  ///
  /// In en, this message translates to:
  /// **'AuthPass Cloud keeps an earlier state of the vault which still has this file.'**
  String get cloudAttachmentsInfoSavedState;

  /// On the page cloudAttachmentsTitle. In the dialog about a file, instead of a button to delete it.
  ///
  /// In en, this message translates to:
  /// **'It can’t be deleted yet. Either it was added less than a day ago, or AuthPass Cloud doesn’t know yet whether a vault still needs it. It knows once you have saved your vaults with the current version of AuthPass.'**
  String get cloudAttachmentsInfoNotYet;

  /// On the page cloudAttachmentsTitle. Label above the size of a file in AuthPass Cloud.
  ///
  /// In en, this message translates to:
  /// **'Size'**
  String get cloudAttachmentsSize;

  /// On the page cloudAttachmentsTitle. Label above the day on which the file was added.
  ///
  /// In en, this message translates to:
  /// **'Added'**
  String get cloudAttachmentsAdded;

  /// On the page cloudAttachmentsTitle. Label above the day on which AuthPass last found the file in a vault.
  ///
  /// In en, this message translates to:
  /// **'Last seen in a vault'**
  String get cloudAttachmentsSeen;

  /// On the page cloudAttachmentsTitle. Button in the dialog about a file. Leads to the entry which has it.
  ///
  /// In en, this message translates to:
  /// **'Show entry'**
  String get cloudAttachmentsShowEntry;

  /// On the page cloudAttachmentsTitle. Title of the dialog before files are deleted. With several files, somebody can choose some of them.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Delete the attachment?} other{Delete attachments?}}'**
  String cloudAttachmentsDeleteTitle(int count);

  /// On the page cloudAttachmentsTitle. In the dialog cloudAttachmentsDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Earlier versions of “{entry}” still show its name, but can no longer open it.'**
  String cloudAttachmentsDeleteEarlier(String entry);

  /// On the page cloudAttachmentsTitle. In the dialog cloudAttachmentsDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'If another vault or an older copy of yours still has it, it can no longer open the file.'**
  String get cloudAttachmentsDeleteUnused;

  /// On the page cloudAttachmentsTitle. In the dialog cloudAttachmentsDeleteTitle, for a file which no open vault knows.
  ///
  /// In en, this message translates to:
  /// **'If a vault somewhere else still has it, that vault can no longer open the file.'**
  String get cloudAttachmentsDeleteUnknown;

  /// On the page cloudAttachmentsTitle. In the dialog cloudAttachmentsDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'You can bring back what you delete until {date}. If another vault still uses a file, open that vault before then, and AuthPass brings the file back.'**
  String cloudAttachmentsDeleteUntil(String date);

  /// The size of a file in kilobytes.
  ///
  /// In en, this message translates to:
  /// **'{size} KB'**
  String sizeKilobytes(int size);

  /// The size of a file in megabytes.
  ///
  /// In en, this message translates to:
  /// **'{size} MB'**
  String sizeMegabytes(double size);

  /// input dialog for inputting secret share code to access password file in AuthPassCloud
  ///
  /// In en, this message translates to:
  /// **'Input Secret Share Code'**
  String get shareCodeInputDialogTitle;

  /// button label for triggering QR code scanner
  ///
  /// In en, this message translates to:
  /// **'Scan QR Code'**
  String get shareCodeInputDialogScan;

  ///
  ///
  /// In en, this message translates to:
  /// **'Secret Share Code'**
  String get shareCodeInputLabel;

  ///
  ///
  /// In en, this message translates to:
  /// **'If you have received a share code, please paste it above.'**
  String get shareCodeInputHelperText;

  ///
  ///
  /// In en, this message translates to:
  /// **'Received a Share Code for AuthPass Cloud?'**
  String get shareCodeOpen;

  ///
  ///
  /// In en, this message translates to:
  /// **'Loading vault with share code'**
  String get shareCodeOpenScreenTitle;

  ///
  ///
  /// In en, this message translates to:
  /// **'Loading vault …'**
  String get shareCodeLoadingProgress;

  ///
  ///
  /// In en, this message translates to:
  /// **'OPEN'**
  String get shareCodeOpenFileButtonLabel;

  ///
  ///
  /// In en, this message translates to:
  /// **'Want to open this vault with one of our native Apps instead?'**
  String get shareCodeOpenInstallAppCaption;

  ///
  ///
  /// In en, this message translates to:
  /// **'Want to open this vault on another device?'**
  String get shareCodeOpenAnotherAppCaption;

  ///
  ///
  /// In en, this message translates to:
  /// **'Install App'**
  String get shareCodeOpenInstallAppButtonLabel;

  ///
  ///
  /// In en, this message translates to:
  /// **'Show Share Code'**
  String get shareCodeOpenShowCodeButtonLabel;

  /// label for the button to show the dialog for changing master password.
  ///
  /// In en, this message translates to:
  /// **'Change master password'**
  String get changeMasterPasswordActionLabel;

  ///
  ///
  /// In en, this message translates to:
  /// **'Save with new password'**
  String get changeMasterPasswordFormSubmit;

  ///
  ///
  /// In en, this message translates to:
  /// **'Successfully saved master password.'**
  String get changeMasterPasswordSuccess;

  /// Shown after changing the master password, if the user had to choose the key file again.
  ///
  /// In en, this message translates to:
  /// **'Successfully saved master password. The vault now opens with it and the key file {fileName}.'**
  String changeMasterPasswordSuccessKeyFile(String fileName);

  /// Title of the question before changing the master password of a database opened with Quick Unlock.
  ///
  /// In en, this message translates to:
  /// **'Does this vault use a key file?'**
  String get changeMasterPasswordKeyFileTitle;

  /// Question before changing the master password. Quick Unlock opens a database with a fingerprint or face. The buttons are 'Cancel', 'No Key File' and 'Choose Key File'.
  ///
  /// In en, this message translates to:
  /// **'The vault was opened with Quick Unlock, so AuthPass cannot tell. If it uses a key file, choose that file again. Without it, the vault will open with the new password alone.'**
  String get changeMasterPasswordKeyFileBody;

  /// Button to save the database with the new master password alone.
  ///
  /// In en, this message translates to:
  /// **'No Key File'**
  String get changeMasterPasswordNoKeyFile;

  /// Button to choose the key file which the database already uses, so it stays necessary with the new master password.
  ///
  /// In en, this message translates to:
  /// **'Choose Key File'**
  String get changeMasterPasswordChooseKeyFile;

  /// Shown if changing the master password first failed with an error, but the stored file turns out to have the new password. It can be a local file or one in a cloud storage.
  ///
  /// In en, this message translates to:
  /// **'The earlier change of the master password for {fileName} was saved after all. Use the new password from now on.'**
  String changeMasterPasswordConfirmed(String fileName);

  /// app bar title for change password screen.
  ///
  /// In en, this message translates to:
  /// **'Change master password'**
  String get changeMasterPasswordScreenTitle;

  ///
  ///
  /// In en, this message translates to:
  /// **'Copy Username'**
  String get shortcutCopyUsername;

  ///
  ///
  /// In en, this message translates to:
  /// **'Copy Password'**
  String get shortcutCopyPassword;

  ///
  ///
  /// In en, this message translates to:
  /// **'Copy TOTP'**
  String get shortcutCopyTotp;

  /// What the arrow keys up and down do. Shown next to these keys while no password is selected.
  ///
  /// In en, this message translates to:
  /// **'Move through the list'**
  String get shortcutMoveUpDown;

  /// Shown on large screens in the empty space beside the list, while no password is selected.
  ///
  /// In en, this message translates to:
  /// **'Select an entry to see it here.'**
  String get selectEntryPlaceholder;

  ///
  ///
  /// In en, this message translates to:
  /// **'Select the previous password'**
  String get shortcutMoveUp;

  ///
  ///
  /// In en, this message translates to:
  /// **'Select the next password'**
  String get shortcutMoveDown;

  ///
  ///
  /// In en, this message translates to:
  /// **'Generate Password'**
  String get shortcutGeneratePassword;

  ///
  ///
  /// In en, this message translates to:
  /// **'Copy URL'**
  String get shortcutCopyUrl;

  ///
  ///
  /// In en, this message translates to:
  /// **'Open URL'**
  String get shortcutOpenUrl;

  ///
  ///
  /// In en, this message translates to:
  /// **'Cancel Search'**
  String get shortcutCancelSearch;

  ///
  ///
  /// In en, this message translates to:
  /// **'Keyboard Shortcut Help'**
  String get shortcutShortcutHelp;

  /// title of dialog showing keyboard shortcuts.
  ///
  /// In en, this message translates to:
  /// **'Keyboard Shortcuts'**
  String get shortcutHelpTitle;

  /// No description provided for @unexpectedError.
  ///
  /// In en, this message translates to:
  /// **'Unexpected Error: {error}'**
  String unexpectedError(String error);

  /// No description provided for @googleDriveMorePermissionsRequired.
  ///
  /// In en, this message translates to:
  /// **'Additional permissions needed to access Google Drive.'**
  String get googleDriveMorePermissionsRequired;

  /// No description provided for @googleDriveRequestPermissionButtonLabel.
  ///
  /// In en, this message translates to:
  /// **'Request Permissions'**
  String get googleDriveRequestPermissionButtonLabel;

  /// No description provided for @scanQrCodeTitle.
  ///
  /// In en, this message translates to:
  /// **'Scan QR Code.'**
  String get scanQrCodeTitle;

  /// Title of the dialog which offers to repair a database containing entries which share an id.
  ///
  /// In en, this message translates to:
  /// **'Duplicate entries found'**
  String get duplicateEntriesDialogTitle;

  /// Explains the duplicate entries and what repairing them does. Deliberately does not say what caused them: any program which wrote this database could have, and we cannot tell which one did.
  ///
  /// In en, this message translates to:
  /// **'{fileName} contains {numEntries, plural, =1 {an entry which exists more than once: two or more copies of it share the same internal id} other {{numEntries} entries which exist more than once: several copies share the same internal id}}.\n\nYour passwords are all there, but synchronising this vault will not work correctly until it is repaired. Repairing keeps the most recently changed copy of each entry and moves the others into its history.'**
  String duplicateEntriesDialogMessage(String fileName, int numEntries);

  /// Confirm button of the duplicate entries dialog.
  ///
  /// In en, this message translates to:
  /// **'Repair now'**
  String get duplicateEntriesRepairAction;

  /// Dismiss button of the duplicate entries dialog.
  ///
  /// In en, this message translates to:
  /// **'Not now'**
  String get duplicateEntriesRepairLaterAction;

  /// Shown after the duplicate entries were repaired and the database saved.
  ///
  /// In en, this message translates to:
  /// **'{numEntries, plural, =1 {One entry was repaired} other {{numEntries} entries were repaired}} and the vault was saved.'**
  String duplicateEntriesRepairedMessage(int numEntries);

  /// Shown when repairing the duplicate entries failed, and nothing was changed.
  ///
  /// In en, this message translates to:
  /// **'The duplicate entries could not be repaired, and the vault was not saved.'**
  String get duplicateEntriesRepairFailedMessage;

  /// Shown when the duplicate entries were repaired but saving the database afterwards failed. Deliberately different from duplicateEntriesRepairFailedMessage: the repair did happen, so telling the user it failed would send them looking for duplicates which are no longer there.
  ///
  /// In en, this message translates to:
  /// **'The duplicate entries were merged, but the vault could not be saved. The repair is still there and will be included the next time the vault is saved.'**
  String get duplicateEntriesRepairNotSavedMessage;

  /// Menu item, and button on the page to create a new vault. Opens the page “Import passwords”
  ///
  /// In en, this message translates to:
  /// **'Import passwords from another app'**
  String get importPasswordsAction;

  /// Title of the page which reads the exported file of another password manager or browser
  ///
  /// In en, this message translates to:
  /// **'Import passwords'**
  String get importPasswordsTitle;

  /// First text on the page “Import passwords”
  ///
  /// In en, this message translates to:
  /// **'Export your passwords from your old password manager or browser as a CSV file. Then choose that file here.'**
  String get importPasswordsIntro;

  /// On the page “Import passwords”. Keep the names of the columns in English
  ///
  /// In en, this message translates to:
  /// **'AuthPass knows the files of {names}. Any other CSV file works too, if its first line names the columns in English, for example title, username, password, url and notes.'**
  String importPasswordsSources(String names);

  /// Warning on the page “Import passwords”
  ///
  /// In en, this message translates to:
  /// **'The CSV file is not encrypted. Anyone who gets it can read your passwords, so delete it right after the import.'**
  String get importPasswordsUnencrypted;

  /// Button which opens the file picker of the system
  ///
  /// In en, this message translates to:
  /// **'Choose CSV file…'**
  String get importPasswordsChoose;

  /// Button which opens the file picker of the system again, if it was the wrong file
  ///
  /// In en, this message translates to:
  /// **'Choose another file…'**
  String get importPasswordsChooseOther;

  /// Button below the list of what is in the file. Goes on to the name and master password of the new vault
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get importPasswordsContinue;

  /// Title above the list of what is in the file. An entry is a login or a note
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 entry found} other{{count} entries found}}'**
  String importPasswordsFound(int count);

  /// Below “12 entries found”, how many of them also have a one-time code (TOTP)
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 with a one-time code} other{{count} with one-time codes}}'**
  String importPasswordsCodes(int count);

  /// Above the list of what is in the file. For example, the codes of Steam work differently
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{AuthPass can’t use 1 of the one-time codes. It is kept as a protected field of its entry.} other{AuthPass can’t use {count} of the one-time codes. They are kept as protected fields of their entries.}}'**
  String importPasswordsUnreadableCodes(int count);

  /// Above the list of what is in the file
  ///
  /// In en, this message translates to:
  /// **'A CSV file never has everything. For example, passkeys and attachments are missing. Check what is missing before you delete anything in your old app.'**
  String get importPasswordsNotInFile;

  /// The chosen file is not a text file, or has an unknown encoding. UTF-8 is the name of an encoding
  ///
  /// In en, this message translates to:
  /// **'This is not a CSV file AuthPass can read. If you saved it again in a spreadsheet, choose CSV with UTF-8 there.'**
  String get importPasswordsErrorNotText;

  /// The chosen file has no rows
  ///
  /// In en, this message translates to:
  /// **'There are no passwords in this file.'**
  String get importPasswordsErrorEmpty;

  /// The chosen CSV file is damaged. Nothing was imported
  ///
  /// In en, this message translates to:
  /// **'AuthPass can’t read the row which starts in line {line}. A quotation mark or separator there is wrong, so passwords could be cut off. Correct the row or export the file again.'**
  String importPasswordsErrorLine(int line);

  /// The chosen CSV file has no column AuthPass knows as the one with the passwords. Keep “password” in English
  ///
  /// In en, this message translates to:
  /// **'AuthPass doesn’t know the columns of this file. Its first line has to name them in English, and one of them has to be “password”.'**
  String get importPasswordsErrorColumns;

  /// Opening the chosen file failed
  ///
  /// In en, this message translates to:
  /// **'The file could not be read.'**
  String get importPasswordsErrorRead;

  /// On the page to create a new vault, after choosing a file to import
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 entry} other{{count} entries}} from “{file}” will be in the new vault.'**
  String importPasswordsPending(int count, String file);

  /// Tooltip of the button next to “12 entries from … will be in the new vault”. The vault will be empty then
  ///
  /// In en, this message translates to:
  /// **'Don’t import'**
  String get importPasswordsRemove;

  /// On the page to import passwords and on the one to create a new vault, after the app was locked
  ///
  /// In en, this message translates to:
  /// **'AuthPass was locked and dropped the passwords to import. Choose the file again.'**
  String get importPasswordsDropped;

  /// Title of a dialog after the import
  ///
  /// In en, this message translates to:
  /// **'Now delete the CSV file'**
  String get importPasswordsDoneTitle;

  /// Text of a dialog after the import
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 entry is} other{{count} entries are}} in your new vault. “{file}” still has your passwords, and anyone can read them there. Delete the file and empty the trash.'**
  String importPasswordsDoneBody(int count, String file);

  /// Below “Import passwords from another app” on the page about a vault
  ///
  /// In en, this message translates to:
  /// **'See what is new before anything is changed.'**
  String get importPasswordsCompareHint;

  /// Shown instead of the import into an open vault, while an entry has changes which were not saved
  ///
  /// In en, this message translates to:
  /// **'Save or discard the entry you are editing first.'**
  String get importPasswordsUnsavedEdit;

  /// Above the list of what an import would change in a vault. An entry which is there, but would be changed, does not count
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 entry from “{file}” is already in “{vault}”.} other{{count} entries from “{file}” are already in “{vault}”.}}'**
  String importPasswordsUnchanged(int count, String file, String vault);

  /// Above the list of what an import would change in a vault
  ///
  /// In en, this message translates to:
  /// **'An entry with the same website and username is changed instead of added twice.'**
  String get importPasswordsMatching;

  /// Follows “An entry with the same website and username is changed instead of added twice.”
  ///
  /// In en, this message translates to:
  /// **'Its previous version stays in its history.'**
  String get importPasswordsHistory;

  /// Follows “An entry with the same website and username is changed instead of added twice.”, if the vault is set to keep no history
  ///
  /// In en, this message translates to:
  /// **'This vault keeps no previous versions, so whatever is replaced is gone.'**
  String get importPasswordsNoHistory;

  /// Below an entry which would be changed, if it has another title in the CSV file
  ///
  /// In en, this message translates to:
  /// **'In the file: {name}'**
  String importPasswordsInFile(String name);

  /// Shown if saving earlier changes failed, before the import
  ///
  /// In en, this message translates to:
  /// **'The vault could not be saved, so nothing was imported yet.'**
  String get importPasswordsNotImported;

  /// Above the list of what an import would change in a vault. The user can select each change with a checkbox
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 change would replace something, for example a password. Select it only if the file has the newer one.} other{{count} changes would replace something, for example a password. Select them only if the file has the newer ones.}}'**
  String importPasswordsReplaces(int count);

  /// Title of the page if everything from the CSV file is in the vault already
  ///
  /// In en, this message translates to:
  /// **'Nothing new'**
  String get importPasswordsNothingNewTitle;

  /// If everything from the CSV file is in the vault already
  ///
  /// In en, this message translates to:
  /// **'“{file}” still has your passwords, and anyone can read them there. Delete the file and empty the trash.'**
  String importPasswordsDelete(String file);

  /// Button which imports the selected entries into the open vault, and saves it
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{Import} other{Import {count}}}'**
  String importPasswordsImport(int count);

  /// Shown after the button to import, if another device changed one of the selected entries
  ///
  /// In en, this message translates to:
  /// **'The vault was changed in the meantime. Nothing was imported yet. Check the list again.'**
  String get importPasswordsVaultChanged;

  /// Shown after the import if saving the vault failed. There is a button to save it again
  ///
  /// In en, this message translates to:
  /// **'The entries are in the open vault, but it could not be saved yet. Keep the CSV file until it is saved.'**
  String get importPasswordsNotSaved;

  /// Text of a dialog after the import into an open vault. The title is “Now delete the CSV file”
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 entry was} other{{count} entries were}} imported into “{vault}”. “{file}” still has your passwords, and anyone can read them there. Delete the file and empty the trash.'**
  String importPasswordsDoneOpenBody(int count, String vault, String file);

  /// Title of a dialog after the import, if some entries were not selected
  ///
  /// In en, this message translates to:
  /// **'Before you delete the CSV file'**
  String get importPasswordsLeftOutTitle;

  /// A second paragraph in the dialog after the import into an open vault
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 entry was not selected. Its password or other details may be only in the file.} other{{count} entries were not selected. Their passwords or other details may be only in the file.}}'**
  String importPasswordsLeftOut(int count);

  /// Name of the list with every entry of all open vaults.
  ///
  /// In en, this message translates to:
  /// **'All entries'**
  String get placeAllEntries;

  /// Name of the list with the entries which somebody marked with a star, and heading above them in the list of all entries. Also on a narrow button.
  ///
  /// In en, this message translates to:
  /// **'Favorites'**
  String get placeFavorites;

  /// Shown in place of the list of favorites. The star is a button above an open entry.
  ///
  /// In en, this message translates to:
  /// **'Mark an entry with the star to find it here.'**
  String get placeFavoritesEmpty;

  /// Button with a star above an open entry.
  ///
  /// In en, this message translates to:
  /// **'Add to favorites'**
  String get favoriteAdd;

  /// Button with a filled star above an open entry which is a favorite.
  ///
  /// In en, this message translates to:
  /// **'Remove from favorites'**
  String get favoriteRemove;

  /// Main navigation: leads to the list of entries. As short as possible, there are four of these beside each other on a phone.
  ///
  /// In en, this message translates to:
  /// **'Entries'**
  String get navEntries;

  /// Main navigation: leads to the mails of AuthPass Cloud. As short as possible.
  ///
  /// In en, this message translates to:
  /// **'Mail'**
  String get navMail;

  /// Main navigation: leads to the password generator. As short as possible.
  ///
  /// In en, this message translates to:
  /// **'Generator'**
  String get navGenerator;

  /// Main navigation: leads to the settings. As short as possible.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get navSettings;

  /// Button which adds an entry, where there is little room. The longer form is newEntryAction.
  ///
  /// In en, this message translates to:
  /// **'New'**
  String get navNew;

  /// Button which adds an entry.
  ///
  /// In en, this message translates to:
  /// **'New entry'**
  String get newEntryAction;

  /// Title of the dialog which asks for a vault, if several are open.
  ///
  /// In en, this message translates to:
  /// **'Where should the new entry go?'**
  String get newEntryWhere;

  /// Tooltip of the title above the list of entries. It opens the list of vaults and groups to go to.
  ///
  /// In en, this message translates to:
  /// **'Show vaults and groups'**
  String get placesShow;

  /// Title above the list of open vaults.
  ///
  /// In en, this message translates to:
  /// **'Vaults'**
  String get placesVaults;

  /// Tooltip of the button which opens the details of a vault, for example to change its password.
  ///
  /// In en, this message translates to:
  /// **'Details of {vaultName}'**
  String placesVaultDetails(String vaultName);

  /// Tooltip of the arrow beside a group, which unfolds the groups in it.
  ///
  /// In en, this message translates to:
  /// **'Show groups in {groupName}'**
  String placesShowSubgroups(String groupName);

  /// Tooltip of the arrow beside a group, which folds the groups in it.
  ///
  /// In en, this message translates to:
  /// **'Hide groups in {groupName}'**
  String placesHideSubgroups(String groupName);

  /// How many entries a group or a list has.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0 {No entries} =1 {One entry} other {{count} entries}}'**
  String placeEntryCount(int count);

  /// Shown in place of the list of entries.
  ///
  /// In en, this message translates to:
  /// **'Nothing in this group yet.'**
  String get placeGroupEmpty;

  /// Hint in the search field while the list shows a single group, so the search only covers this group.
  ///
  /// In en, this message translates to:
  /// **'Search in {placeName}'**
  String searchInPlace(String placeName);

  /// Button below the results of a search in a single group. Repeats the search everywhere.
  ///
  /// In en, this message translates to:
  /// **'Search all entries'**
  String get searchEverywhere;

  /// Shown in place of the results of a search.
  ///
  /// In en, this message translates to:
  /// **'Nothing found.'**
  String get searchNoResults;

  /// Shown below searchNoResults.
  ///
  /// In en, this message translates to:
  /// **'Passwords and other hidden fields are not searched.'**
  String get searchNotHidden;

  /// Shown in small letters below a result of a search, if what somebody searched for is neither in its title nor in its username.
  ///
  /// In en, this message translates to:
  /// **'Found in {fieldName}'**
  String searchFoundIn(String fieldName);

  /// Tooltip of the button which ends the search and shows the list again.
  ///
  /// In en, this message translates to:
  /// **'End search'**
  String get searchClear;

  /// Main navigation on tablets: locks all vaults. As short as possible. The longer form is lockFiles.
  ///
  /// In en, this message translates to:
  /// **'Lock'**
  String get lockAction;

  /// Tooltip of the button which adds a group to the only open vault.
  ///
  /// In en, this message translates to:
  /// **'New group'**
  String get placesNewGroup;

  /// Title above the tree of vaults with the groups in them.
  ///
  /// In en, this message translates to:
  /// **'Vaults and groups'**
  String get placesVaultsAndGroups;

  /// Shown in place of the groups of a vault which has none yet.
  ///
  /// In en, this message translates to:
  /// **'Groups keep entries together, for example everything for work.'**
  String get groupsHint;

  /// Tooltip of the button with three dots which opens the menu of a group or a vault.
  ///
  /// In en, this message translates to:
  /// **'More for {groupName}'**
  String groupMenu(String groupName);

  /// Tooltip of the arrow which opens a group while entries are being selected.
  ///
  /// In en, this message translates to:
  /// **'Go to {groupName}'**
  String groupGoTo(String groupName);

  /// Menu item: opens the form with the name and the icon of a group.
  ///
  /// In en, this message translates to:
  /// **'Name and icon'**
  String get groupNameAndIcon;

  /// Menu item: lets the user type another name for the group.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get groupRename;

  /// Menu item: lets the user choose another icon for the group.
  ///
  /// In en, this message translates to:
  /// **'Change the icon'**
  String get groupChangeIcon;

  /// Menu item of a group: adds another group in it.
  ///
  /// In en, this message translates to:
  /// **'New group inside'**
  String get groupNewInside;

  /// Menu item: lets the user choose the group where an entry or a group goes.
  ///
  /// In en, this message translates to:
  /// **'Move to'**
  String get moveToAction;

  /// Menu item of a group: shows all entries, to choose those which belong in the group.
  ///
  /// In en, this message translates to:
  /// **'Add entries'**
  String get groupAddEntries;

  /// Menu item: starts to select several entries and groups in the list.
  ///
  /// In en, this message translates to:
  /// **'Select'**
  String get selectAction;

  /// Menu item of a vault: starts to select several entries in the list.
  ///
  /// In en, this message translates to:
  /// **'Select entries'**
  String get selectEntriesAction;

  /// Menu item or button: deletes an entry or a group with everything in it. It can be restored from the trash.
  ///
  /// In en, this message translates to:
  /// **'Put in the trash'**
  String get trashAction;

  /// Below trashAction in the menu of a group: what is in the group and is deleted with it.
  ///
  /// In en, this message translates to:
  /// **'with {contents}'**
  String trashWith(String contents);

  /// Menu item: removes a group, but keeps the entries and groups in it.
  ///
  /// In en, this message translates to:
  /// **'Remove only the group'**
  String get groupRemoveOnly;

  /// Below groupRemoveOnly.
  ///
  /// In en, this message translates to:
  /// **'What is in it goes to {groupName}'**
  String groupRemoveOnlyWhere(String groupName);

  /// Menu item: opens the page about a vault.
  ///
  /// In en, this message translates to:
  /// **'About this vault'**
  String get vaultAbout;

  /// Menu item: deletes everything in the trash for good.
  ///
  /// In en, this message translates to:
  /// **'Empty the trash'**
  String get trashEmptyAction;

  /// Below the menu item to restore something from the trash: the group where it goes.
  ///
  /// In en, this message translates to:
  /// **'to {groupName}'**
  String restoreTo(String groupName);

  /// Menu item and button: deletes something from the trash, which can’t be undone.
  ///
  /// In en, this message translates to:
  /// **'Delete for good'**
  String get deleteForGood;

  /// How many entries there are. Also used within sentences.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1 {1 entry} other {{count} entries}}'**
  String contentsEntries(int count);

  /// How many groups there are. Also used within sentences.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1 {1 group} other {{count} groups}}'**
  String contentsGroups(int count);

  /// How many entries and groups there are.
  ///
  /// In en, this message translates to:
  /// **'{entries} and {groups}'**
  String contentsBoth(String entries, String groups);

  /// Below the name of a group with nothing in it.
  ///
  /// In en, this message translates to:
  /// **'Empty'**
  String get contentsNone;

  /// The title of an entry or the name of a group within a sentence.
  ///
  /// In en, this message translates to:
  /// **'“{title}”'**
  String quotedTitle(String title);

  /// A group within a sentence, together with what is in it.
  ///
  /// In en, this message translates to:
  /// **'“{title}” with {contents}'**
  String quotedWith(String title, String contents);

  /// Message after moving entries or groups.
  ///
  /// In en, this message translates to:
  /// **'Moved {what} to {groupName}'**
  String changeMoved(String what, String groupName);

  /// Message after creating a group for what was moved.
  ///
  /// In en, this message translates to:
  /// **'Moved {what} to the new group {groupName}'**
  String changeMovedToNew(String what, String groupName);

  /// Message after deleting entries or groups.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1 {{what} is in the trash} other {{what} are in the trash}}'**
  String changeTrashed(int count, String what);

  /// Message after restoring one entry or one group from the trash.
  ///
  /// In en, this message translates to:
  /// **'{what} is back in {groupName}'**
  String changeRestored(String what, String groupName);

  /// Message after restoring several entries or groups from the trash.
  ///
  /// In en, this message translates to:
  /// **'Restored {what}'**
  String changeRestoredSeveral(String what);

  /// Message after removing only a group.
  ///
  /// In en, this message translates to:
  /// **'Removed the group “{groupName}”. What was in it is in {parentName}.'**
  String changeDissolved(String groupName, String parentName);

  /// Message after creating a group.
  ///
  /// In en, this message translates to:
  /// **'Created “{groupName}”'**
  String changeCreated(String groupName);

  /// Message after changing the name or the icon of a group.
  ///
  /// In en, this message translates to:
  /// **'Saved “{groupName}”'**
  String changeSaved(String groupName);

  /// Message after giving a group another name.
  ///
  /// In en, this message translates to:
  /// **'Renamed to “{groupName}”'**
  String changeRenamed(String groupName);

  /// Message after the last change to groups was undone.
  ///
  /// In en, this message translates to:
  /// **'Undone'**
  String get changeUndone;

  /// Message after the keyboard shortcut for undo.
  ///
  /// In en, this message translates to:
  /// **'Undone: {change}'**
  String changeUndoneWhat(String change);

  /// Message if the user wants to delete a group which contains the trash. That only happens in vaults which another app changed.
  ///
  /// In en, this message translates to:
  /// **'A group with the trash in it can’t be deleted.'**
  String get changeContainsTrash;

  /// Message after only a part of a change could be undone.
  ///
  /// In en, this message translates to:
  /// **'Something was changed again meanwhile. That stays as it is.'**
  String get changeUndoneIncomplete;

  /// Message if a group or an entry is gone when the user wants to move it.
  ///
  /// In en, this message translates to:
  /// **'This isn’t possible any more, because another device changed the vault.'**
  String get changeImpossible;

  /// Title of the question before something is deleted from the trash.
  ///
  /// In en, this message translates to:
  /// **'Delete “{title}” for good?'**
  String deleteForGoodTitle(String title);

  /// Title of the question before several entries or groups are deleted from the trash.
  ///
  /// In en, this message translates to:
  /// **'Delete these for good?'**
  String get deleteForGoodTitleSeveral;

  /// Text of the question before something is deleted from the trash.
  ///
  /// In en, this message translates to:
  /// **'This can’t be undone.'**
  String get deleteForGoodBody;

  /// Text of the question before a group or everything is deleted from the trash.
  ///
  /// In en, this message translates to:
  /// **'{contents} will be gone. This can’t be undone.'**
  String deleteForGoodBodyWith(String contents);

  /// Title of the question before everything in the trash is deleted.
  ///
  /// In en, this message translates to:
  /// **'Empty the trash?'**
  String get trashEmptyTitle;

  /// Shown in place of what is in the trash, and as a message after emptying it.
  ///
  /// In en, this message translates to:
  /// **'The trash is empty.'**
  String get trashIsEmpty;

  /// Message after deleting something from the trash.
  ///
  /// In en, this message translates to:
  /// **'Deleted for good'**
  String get deletedForGood;

  /// Button in an empty group: shows all entries, to choose those which belong in the group.
  ///
  /// In en, this message translates to:
  /// **'Choose entries'**
  String get groupChooseEntries;

  /// Title of the form with the name and the icon of a group.
  ///
  /// In en, this message translates to:
  /// **'Edit group'**
  String get groupEditTitle;

  /// Label of the field for the name of a group.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get groupNameLabel;

  /// Tooltip of the button with the icon of a group.
  ///
  /// In en, this message translates to:
  /// **'Choose an icon'**
  String get groupIconLabel;

  /// Label before the group or vault in which a group is, for example “In: Work”. The name is a line below.
  ///
  /// In en, this message translates to:
  /// **'In'**
  String get groupParentLabel;

  /// Where a group is which is in no other group.
  ///
  /// In en, this message translates to:
  /// **'{vaultName} (top)'**
  String groupParentTop(String vaultName);

  /// Button of the form for a new group. Then the user chooses which entries belong in it.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get groupNext;

  /// Button of the form for a new group.
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get groupCreate;

  /// Button of the form for a new group, if something was chosen before which goes into it.
  ///
  /// In en, this message translates to:
  /// **'Create and move'**
  String get groupCreateAndMove;

  /// Title of the list of groups where something can go.
  ///
  /// In en, this message translates to:
  /// **'Move {what}'**
  String pickTitle(String what);

  /// Title of the list of groups in which another group can be.
  ///
  /// In en, this message translates to:
  /// **'Where does it go?'**
  String get pickParentTitle;

  /// Hint in the search field above a list of groups.
  ///
  /// In en, this message translates to:
  /// **'Find a group'**
  String get pickSearch;

  /// Creates a group with the name which was typed in the search field.
  ///
  /// In en, this message translates to:
  /// **'New group “{groupName}”'**
  String pickNewNamed(String groupName);

  /// Heading above the groups which something was moved to last.
  ///
  /// In en, this message translates to:
  /// **'Used last'**
  String get pickRecent;

  /// Heading above all groups of the vault.
  ///
  /// In en, this message translates to:
  /// **'All groups'**
  String get pickAll;

  /// Beside the group in which the entry or group already is. Short.
  ///
  /// In en, this message translates to:
  /// **'Here now'**
  String get pickHere;

  /// Below the list of groups, if several vaults are open.
  ///
  /// In en, this message translates to:
  /// **'Only groups in {vaultName}. Entries can’t be moved to another vault yet.'**
  String pickOneVault(String vaultName);

  /// Title of the list to choose entries for a group.
  ///
  /// In en, this message translates to:
  /// **'What belongs in {groupName}?'**
  String fillTitle(String groupName);

  /// Hint in the search field above a list of entries.
  ///
  /// In en, this message translates to:
  /// **'Find entries'**
  String get fillSearch;

  /// Heading above the entries which are in no group.
  ///
  /// In en, this message translates to:
  /// **'Not in a group'**
  String get fillUngrouped;

  /// Heading above the entries which are in another group.
  ///
  /// In en, this message translates to:
  /// **'In other groups'**
  String get fillOther;

  /// Button: closes the list of entries without choosing any for the new group.
  ///
  /// In en, this message translates to:
  /// **'Leave it empty'**
  String get fillLeaveEmpty;

  /// Button: moves the chosen entries into the group.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0 {Move here} =1 {Move 1 entry here} other {Move {count} entries here}}'**
  String fillMove(int count);

  /// How many entries and groups are selected.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, other {{count} selected}}'**
  String selectionCount(int count);

  /// Below selectionCount: how many of the selected entries are not in the list, because the user went to another group.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, other {{count} of them not shown here}}'**
  String selectionElsewhere(int count);

  /// Tooltip of the button which ends selecting.
  ///
  /// In en, this message translates to:
  /// **'Stop selecting'**
  String get selectionStop;

  /// Button: selects everything in the list. Short.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get selectionAll;

  /// Button: moves the selected entries. Also beside the group of an entry. Short.
  ///
  /// In en, this message translates to:
  /// **'Move'**
  String get selectionMove;

  /// Message if the user wants to move selected entries from several vaults.
  ///
  /// In en, this message translates to:
  /// **'These are from different vaults. Only entries of the same vault can be moved together.'**
  String get selectionSeveralVaults;

  /// Below the title of an entry which is in no group. Lets the user choose one.
  ///
  /// In en, this message translates to:
  /// **'Put in a group'**
  String get entryPutInGroup;

  /// Below the title of an entry which was deleted.
  ///
  /// In en, this message translates to:
  /// **'In the trash'**
  String get entryInTrash;

  /// Description of a keyboard shortcut.
  ///
  /// In en, this message translates to:
  /// **'Rename the group'**
  String get shortcutRenameGroup;

  /// Description of a keyboard shortcut.
  ///
  /// In en, this message translates to:
  /// **'Put the selection in the trash'**
  String get shortcutTrash;

  /// Description of a keyboard shortcut.
  ///
  /// In en, this message translates to:
  /// **'Undo the last change to groups'**
  String get shortcutUndo;

  /// Headline of the first screen, for people who have no vault yet.
  ///
  /// In en, this message translates to:
  /// **'Remember one password. AuthPass remembers the rest.'**
  String get setupHeadline;

  /// Below setupHeadline.
  ///
  /// In en, this message translates to:
  /// **'Your logins are in an encrypted vault that belongs to you. No account needed.'**
  String get setupLead;

  /// Main choice below the recent vaults, where the first screen has setupNew. Also the title of the screen where a vault is created.
  ///
  /// In en, this message translates to:
  /// **'Create a vault'**
  String get setupCreate;

  /// First choice on the first screen, for people who never used a password manager. Creates a vault.
  ///
  /// In en, this message translates to:
  /// **'I’m new to this'**
  String get setupNew;

  /// Below setupNew.
  ///
  /// In en, this message translates to:
  /// **'Start with one login. It takes two minutes.'**
  String get setupNewHint;

  /// Second choice on the first screen and below the recent vaults. Leads to the places a vault can be opened from.
  ///
  /// In en, this message translates to:
  /// **'Open an existing vault'**
  String get setupOpen;

  /// Below setupOpen.
  ///
  /// In en, this message translates to:
  /// **'It is on this device or in the cloud. KeePass files (.kdbx) work too.'**
  String get setupOpenHint;

  /// Title of the start screen for people who opened a vault before, above the list of these vaults.
  ///
  /// In en, this message translates to:
  /// **'Your vaults'**
  String get recentVaultsTitle;

  /// Tooltip of the button next to a recent vault. Shows where exactly it is, and can hide it from the list.
  ///
  /// In en, this message translates to:
  /// **'About {name}'**
  String recentVaultDetails(String name);

  /// Only on the website web.authpass.app. Title of the question before a vault is deleted from the browser.
  ///
  /// In en, this message translates to:
  /// **'Delete {name}?'**
  String deleteStoredVaultTitle(String name);

  /// Below deleteStoredVaultTitle. The buttons are Cancel, deleteStoredVaultDownload and Delete.
  ///
  /// In en, this message translates to:
  /// **'This deletes the vault from this browser. If you have no other copy, everything in it is lost. You can download it first.'**
  String get deleteStoredVaultBody;

  /// Button below deleteStoredVaultBody. Downloads the vault as a file, and leaves the question open.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get deleteStoredVaultDownload;

  /// Title of the screen with the places a vault can be opened from: this device, cloud storages, a web address.
  ///
  /// In en, this message translates to:
  /// **'Where is your vault?'**
  String get openVaultTitle;

  /// Below "This device" on the screen with title openVaultTitle.
  ///
  /// In en, this message translates to:
  /// **'Pick a .kdbx file'**
  String get openVaultDeviceHint;

  /// A place to open a vault from. Both are product names.
  ///
  /// In en, this message translates to:
  /// **'WebDAV or Nextcloud'**
  String get openVaultWebDav;

  /// Below openVaultWebDav.
  ///
  /// In en, this message translates to:
  /// **'Your own server'**
  String get openVaultWebDavHint;

  /// Below "AuthPass Cloud" on the screen with title openVaultTitle.
  ///
  /// In en, this message translates to:
  /// **'Hosted by the AuthPass project'**
  String get openVaultCloudHint;

  /// Below "Web address" on the screen with title openVaultTitle.
  ///
  /// In en, this message translates to:
  /// **'Opens a vault from a link. Changes cannot be saved there.'**
  String get openVaultUrlHint;

  /// Where a vault is, in words.
  ///
  /// In en, this message translates to:
  /// **'{storage}, {folder} folder'**
  String vaultLocationFolder(String storage, String folder);

  /// Where a vault is, for the folder with downloads on Android.
  ///
  /// In en, this message translates to:
  /// **'This device, Downloads folder'**
  String get vaultLocationDownloads;

  /// Where a vault is, if AuthPass created it inside the app and not in a folder the user chose.
  ///
  /// In en, this message translates to:
  /// **'This device, in AuthPass'**
  String get vaultLocationApp;

  /// Where a vault is, if it was chosen in the app "Files" on an iPhone or iPad and AuthPass cannot tell more.
  ///
  /// In en, this message translates to:
  /// **'In the Files app'**
  String get vaultLocationFilesApp;

  /// Where a vault is, if the website web.authpass.app stored it in the browser.
  ///
  /// In en, this message translates to:
  /// **'This browser'**
  String get vaultLocationBrowser;

  /// Where a vault is, if another app on the device provides it and AuthPass does not know which one.
  ///
  /// In en, this message translates to:
  /// **'From another app'**
  String get vaultLocationOther;

  /// Where a vault is, if it was opened from a link.
  ///
  /// In en, this message translates to:
  /// **'Web address, {host}'**
  String vaultLocationUrl(String host);

  /// Above the name of a vault before it is unlocked.
  ///
  /// In en, this message translates to:
  /// **'{location}, last opened today'**
  String vaultOpenedToday(String location);

  /// Above the name of a vault before it is unlocked.
  ///
  /// In en, this message translates to:
  /// **'{location}, last opened yesterday'**
  String vaultOpenedYesterday(String location);

  /// Above the name of a vault before it is unlocked.
  ///
  /// In en, this message translates to:
  /// **'{location}, last opened {date}'**
  String vaultOpenedOn(String location, String date);

  /// Title of the page which shows five random words as the suggested master password.
  ///
  /// In en, this message translates to:
  /// **'These five words open your vault'**
  String get passphraseTitle;

  /// Below passphraseTitle.
  ///
  /// In en, this message translates to:
  /// **'They are the only password you have to remember. AuthPass drew them at random, so nobody can guess them.'**
  String get passphraseLead;

  /// Button below the five words: draws five new ones.
  ///
  /// In en, this message translates to:
  /// **'Other words'**
  String get passphraseOther;

  /// First sentence of the hint below the five words of the master password, in bold. passphrasePaperDetails follows.
  ///
  /// In en, this message translates to:
  /// **'Write them on paper and keep it at home.'**
  String get passphrasePaper;

  /// After passphrasePaper.
  ///
  /// In en, this message translates to:
  /// **'Not in a photo, a note on the phone or an email. You can change them later. But if you forget them, nobody can reset them, not even us.'**
  String get passphrasePaperDetails;

  /// Main button below the five words. The next page asks to type them.
  ///
  /// In en, this message translates to:
  /// **'I wrote them down'**
  String get passphraseWritten;

  /// Button below passphraseWritten, for a master password which people think of themselves.
  ///
  /// In en, this message translates to:
  /// **'I’d rather use my own'**
  String get passphraseOwn;

  /// Title of the page after passphraseWritten, where the five words have to be typed.
  ///
  /// In en, this message translates to:
  /// **'Type them once'**
  String get passphraseTypeTitle;

  /// Below passphraseTypeTitle.
  ///
  /// In en, this message translates to:
  /// **'From memory, or from your paper. Each word shows up here when it is right.'**
  String get passphraseTypeLead;

  /// Label of the text field on the page passphraseTypeTitle.
  ///
  /// In en, this message translates to:
  /// **'Your five words'**
  String get passphraseField;

  /// Below the text field passphraseField.
  ///
  /// In en, this message translates to:
  /// **'In small letters, with a space between the words.'**
  String get passphraseFieldHint;

  /// Button which shows the five words again, while they are being typed.
  ///
  /// In en, this message translates to:
  /// **'Show the words'**
  String get passphraseShow;

  /// Button which hides the five words again, see passphraseShow.
  ///
  /// In en, this message translates to:
  /// **'Hide the words'**
  String get passphraseHide;

  /// Below the text field passphraseField.
  ///
  /// In en, this message translates to:
  /// **'Word {position} is different.'**
  String passphraseWrong(int position);

  /// Below the text field passphraseField, when the words are right but written with capital letters or too many spaces.
  ///
  /// In en, this message translates to:
  /// **'Only small letters, one space between the words, and none at the end. AuthPass needs it exactly like that to open the vault.'**
  String get passphraseInexact;

  /// Below the text field passphraseField.
  ///
  /// In en, this message translates to:
  /// **'These are more than five words.'**
  String get passphraseTooMany;

  /// Below the text field passphraseField.
  ///
  /// In en, this message translates to:
  /// **'All five words are right.'**
  String get passphraseRight;

  /// Read by screen readers for one of the five words.
  ///
  /// In en, this message translates to:
  /// **'Word {position}: {word}'**
  String passphraseWord(int position, String word);

  /// Read by screen readers for one of the five words which was typed correctly.
  ///
  /// In en, this message translates to:
  /// **'Word {position}: {word}, right'**
  String passphraseWordRight(int position, String word);

  /// Read by screen readers for one of the five words which is not shown.
  ///
  /// In en, this message translates to:
  /// **'Word {position}, hidden'**
  String passphraseWordHidden(int position);

  /// Title of the page to choose a master password without the suggested words.
  ///
  /// In en, this message translates to:
  /// **'Your own master password'**
  String get ownPasswordTitle;

  /// Below ownPasswordTitle.
  ///
  /// In en, this message translates to:
  /// **'Long is better than complicated. Not one you use anywhere else.'**
  String get ownPasswordLead;

  /// First sentence of the hint below the master password, in bold. ownPasswordPaperDetails follows.
  ///
  /// In en, this message translates to:
  /// **'Write it on paper and keep it at home.'**
  String get ownPasswordPaper;

  /// After ownPasswordPaper.
  ///
  /// In en, this message translates to:
  /// **'Not in a photo, a note on the phone or an email. You can change it later. But if you forget it, nobody can reset it, not even us.'**
  String get ownPasswordPaperDetails;

  /// Button on the page ownPasswordTitle, leads back to the five random words.
  ///
  /// In en, this message translates to:
  /// **'Suggest words instead'**
  String get ownPasswordSuggest;

  /// Below the switch which turns on Quick Unlock for the new vault, for example with a fingerprint.
  ///
  /// In en, this message translates to:
  /// **'You still need the master password now and then.'**
  String get ownPasswordQuickUnlockHint;

  /// On the page which creates a vault. A button to change the name follows.
  ///
  /// In en, this message translates to:
  /// **'Named {name}, saved on this device.'**
  String createVaultNamedDevice(String name);

  /// On the page which creates a vault. A button to change the name follows.
  ///
  /// In en, this message translates to:
  /// **'Named {name}, saved in this browser.'**
  String createVaultNamedBrowser(String name);

  /// On the page which creates a vault, when the place is already named above. A button to change the name follows.
  ///
  /// In en, this message translates to:
  /// **'Named {name}.'**
  String createVaultNamed(String name);

  /// Button after createVaultNamedDevice, to change the name of the new vault.
  ///
  /// In en, this message translates to:
  /// **'Change'**
  String get createVaultChangeName;

  /// Read by screen readers instead of createVaultChangeName.
  ///
  /// In en, this message translates to:
  /// **'Change the name of the vault'**
  String get createVaultChangeNameSemantics;

  /// At the bottom of the first screen. The button setupStatisticsOff follows.
  ///
  /// In en, this message translates to:
  /// **'AuthPass shares setup steps, storage choices, feature use, device details and a random ID saved here with Matomo. Vault contents and sites stay private.'**
  String get setupStatistics;

  /// Button after setupStatistics, stops sharing usage statistics.
  ///
  /// In en, this message translates to:
  /// **'Turn off'**
  String get setupStatisticsOff;

  /// Replaces setupStatistics after setupStatisticsOff was pressed. The button setupStatisticsUndo follows.
  ///
  /// In en, this message translates to:
  /// **'Turned off. Nothing is counted.'**
  String get setupStatisticsIsOff;

  /// Button after setupStatisticsIsOff, shares usage statistics again.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get setupStatisticsUndo;

  /// Page of the settings with what is left to do after creating a vault.
  ///
  /// In en, this message translates to:
  /// **'Getting set up'**
  String get setupPageTitle;

  /// At the top of the page setupPageTitle.
  ///
  /// In en, this message translates to:
  /// **'What you put off is waiting here.'**
  String get setupPageLead;

  /// Below setupPageTitle in the overview of the settings.
  ///
  /// In en, this message translates to:
  /// **'{left, plural, =0{All done} =1{1 thing left} other{{left} things left}}'**
  String setupPageSummary(int left);

  /// Below something on the page setupPageTitle which was done already, like setupPartLogin.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get setupDone;

  /// Tooltip of the button which closes the suggestion for the next step after creating a vault.
  ///
  /// In en, this message translates to:
  /// **'Not now'**
  String get setupNotNow;

  /// Shown after setupNotNow was pressed, or placeLater on the page autofillSetupTitle. The text in quotes is setupPageTitle.
  ///
  /// In en, this message translates to:
  /// **'It is waiting in the settings, under “Getting set up”.'**
  String get setupPutOff;

  /// Title of a short form for the username and password of a website or an app, the first one in a new vault.
  ///
  /// In en, this message translates to:
  /// **'Your first login'**
  String get firstLoginTitle;

  /// Below firstLoginTitle.
  ///
  /// In en, this message translates to:
  /// **'Use the password you have today. You can change it later.'**
  String get firstLoginLead;

  /// Label of the first field in the form firstLoginTitle. Above it are buttons with the names of well-known sites, which fill it in.
  ///
  /// In en, this message translates to:
  /// **'Website or app'**
  String get firstLoginSite;

  /// Below the field firstLoginSite.
  ///
  /// In en, this message translates to:
  /// **'For example library.org. AuthPass needs the address to fill in the login there.'**
  String get firstLoginSiteHelp;

  /// Error below the field firstLoginSite if it is empty.
  ///
  /// In en, this message translates to:
  /// **'Please enter where this login is for.'**
  String get firstLoginSiteMissing;

  /// Label of the second field in the form firstLoginTitle.
  ///
  /// In en, this message translates to:
  /// **'Username or email'**
  String get firstLoginUser;

  /// Label of the third field in the form firstLoginTitle. It is the password for the website, not the master password.
  ///
  /// In en, this message translates to:
  /// **'Password there'**
  String get firstLoginPassword;

  /// Error below the field firstLoginPassword if it is empty.
  ///
  /// In en, this message translates to:
  /// **'Please enter the password you use there.'**
  String get firstLoginPasswordMissing;

  /// Button below the form firstLoginTitle.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get firstLoginSave;

  /// Below firstLoginSave. Leads to the normal form for a new entry.
  ///
  /// In en, this message translates to:
  /// **'Show all fields'**
  String get firstLoginAllFields;

  /// Error above the button firstLoginSave.
  ///
  /// In en, this message translates to:
  /// **'The vault couldn’t be saved, so the login is only here for now. Please try again.'**
  String get firstLoginFailed;

  /// Shown for a moment after the form firstLoginTitle, if this device has no AutoFill.
  ///
  /// In en, this message translates to:
  /// **'Your first login is saved.'**
  String get firstLoginSaved;

  /// Title of the page which leads to turning on AutoFill, after the first login was saved.
  ///
  /// In en, this message translates to:
  /// **'Let AuthPass type it for you'**
  String get autofillSetupTitle;

  /// Below autofillSetupTitle. The place is what can fill in on this device: a phone, a Mac together with Chrome, only a Mac, or only Chrome.
  ///
  /// In en, this message translates to:
  /// **'{place, select, phone{Your phone asks once which app may fill in passwords.} both{Your Mac and your browser each ask once.} mac{Your Mac asks once which app may fill in passwords.} other{Your browser needs the AuthPass extension.}}'**
  String autofillSetupLead(String place);

  /// First of three numbered steps below autofillSetupLead.
  ///
  /// In en, this message translates to:
  /// **'{place, select, phone{Tap the button below} other{Open the AutoFill page}}'**
  String autofillSetupOpen(String place);

  /// Second of three numbered steps below autofillSetupLead.
  ///
  /// In en, this message translates to:
  /// **'{place, select, phone{Choose AuthPass} both{Turn it on for Safari, or connect a browser} mac{Turn it on for Safari and other apps} other{Connect a browser}}'**
  String autofillSetupChoose(String place);

  /// Last of three numbered steps below autofillSetupLead.
  ///
  /// In en, this message translates to:
  /// **'Come back, we’ll try it right away'**
  String get autofillSetupReturn;

  /// Button below the three steps of the page autofillSetupTitle.
  ///
  /// In en, this message translates to:
  /// **'{place, select, phone{Turn it on} other{Open the AutoFill page}}'**
  String autofillSetupAction(String place);

  /// Title of the page after AutoFill was turned on.
  ///
  /// In en, this message translates to:
  /// **'Now try it'**
  String get autofillTryTitle;

  /// Below autofillTryTitle. The name is the title of the login, for example of a website.
  ///
  /// In en, this message translates to:
  /// **'{device, select, phone{Open {name} and tap the username field. AuthPass offers your login there.} other{Open {name} and click the username field. AuthPass offers your login there.}}'**
  String autofillTrySite(String device, String name);

  /// Below autofillTryTitle, if AuthPass has no address to open.
  ///
  /// In en, this message translates to:
  /// **'{device, select, phone{Sign in to an app or website you use, and tap the username field. AuthPass offers your logins there.} other{Sign in to a website you use, and click the username field. AuthPass offers your logins there.}}'**
  String autofillTryAnywhere(String device);

  /// Main button on the page autofillTryTitle. Opens the website of the login.
  ///
  /// In en, this message translates to:
  /// **'Open {name}'**
  String autofillTryOpen(String name);

  /// Below the button Done on the page autofillTryTitle, after the website was opened once.
  ///
  /// In en, this message translates to:
  /// **'Open {name} again'**
  String autofillTryAgain(String name);

  /// One of three things which make a new vault complete. It is always done.
  ///
  /// In en, this message translates to:
  /// **'Master password'**
  String get setupPartPassword;

  /// One of three things which make a new vault complete: an entry with a login.
  ///
  /// In en, this message translates to:
  /// **'First login'**
  String get setupPartLogin;

  /// One of three things which make a new vault complete: it is saved somewhere else than only on this device.
  ///
  /// In en, this message translates to:
  /// **'Second place'**
  String get setupPartPlace;

  /// Something to set up for a new vault: AuthPass enters logins in apps and websites.
  ///
  /// In en, this message translates to:
  /// **'Fills in for you'**
  String get setupPartAutofill;

  /// Title of the suggestion to save the first login.
  ///
  /// In en, this message translates to:
  /// **'Let AuthPass sign you in once'**
  String get setupLoginTitle;

  /// Below setupLoginTitle.
  ///
  /// In en, this message translates to:
  /// **'Pick a login you need often. After that you’ll never type it again.'**
  String get setupLoginText;

  /// Button below setupLoginText.
  ///
  /// In en, this message translates to:
  /// **'Add my first login'**
  String get setupLoginAction;

  /// Title of the suggestion to turn on AutoFill.
  ///
  /// In en, this message translates to:
  /// **'Let AuthPass fill in for you'**
  String get setupAutofillTitle;

  /// Below setupAutofillTitle.
  ///
  /// In en, this message translates to:
  /// **'{device, select, phone{Turn it on once in the settings of your phone.} other{Turn it on once. Then you don’t have to copy passwords.}}'**
  String setupAutofillText(String device);

  /// Button below setupAutofillText.
  ///
  /// In en, this message translates to:
  /// **'Turn it on'**
  String get setupAutofillAction;

  /// Title of the suggestion to save a vault in the cloud, too.
  ///
  /// In en, this message translates to:
  /// **'This vault is only on this phone'**
  String get setupPlacePhone;

  /// Title of the suggestion to save a vault in the cloud, too.
  ///
  /// In en, this message translates to:
  /// **'This vault is only on this computer'**
  String get setupPlaceComputer;

  /// Title of the suggestion to save a vault in the cloud, too.
  ///
  /// In en, this message translates to:
  /// **'This vault is only in this browser'**
  String get setupPlaceBrowser;

  /// Below a title like setupPlacePhone.
  ///
  /// In en, this message translates to:
  /// **'If you lose it, the passwords are gone. Keep the vault in a second place, too.'**
  String get setupPlaceText;

  /// In the list of things to do after creating a vault, if somebody only saved a copy of the vault somewhere else. The placeholder is a date.
  ///
  /// In en, this message translates to:
  /// **'There is a copy from {date}. Later changes are not in it.'**
  String setupPlaceCopy(String date);

  /// One of the things to do after creating a vault: having the master password written on paper.
  ///
  /// In en, this message translates to:
  /// **'On paper, at home'**
  String get setupPartPaper;

  /// Below setupPartPaper, if that isn’t done yet.
  ///
  /// In en, this message translates to:
  /// **'Write it down with a pen'**
  String get setupPaperHint;

  /// Title of a card which suggests to write the master password on paper.
  ///
  /// In en, this message translates to:
  /// **'Is your master password on paper?'**
  String get setupPaperTitle;

  /// Below the title setupPaperTitle.
  ///
  /// In en, this message translates to:
  /// **'A note in a drawer at home helps if you ever forget it.'**
  String get setupPaperText;

  /// Button below setupPaperText. Shows what to write on paper, which can also be printed.
  ///
  /// In en, this message translates to:
  /// **'Write it down'**
  String get setupPaperAction;

  /// Title of the page after creating a vault. It offers newVaultPlaceCloud, newVaultPlaceHere and newVaultPlaceOther.
  ///
  /// In en, this message translates to:
  /// **'Where do you want to keep your vault?'**
  String get newVaultPlaceTitle;

  /// Below newVaultPlaceTitle. "It" is the vault.
  ///
  /// In en, this message translates to:
  /// **'It is encrypted, so only you can open it, wherever it is.'**
  String get newVaultPlaceLead;

  /// First choice on the page newVaultPlaceTitle. The placeholder device is "phone", "browser" or "other", which is a computer.
  ///
  /// In en, this message translates to:
  /// **'{device, select, phone{This phone and AuthPass Cloud} browser{AuthPass Cloud} other{This computer and AuthPass Cloud}}'**
  String newVaultPlaceCloud(String device);

  /// Below newVaultPlaceCloud. The placeholder device is "phone", "browser" or "other", which is a computer.
  ///
  /// In en, this message translates to:
  /// **'{device, select, phone{Best for most people. If you lose the phone, sign in on a new one and your logins are there.} browser{Best for most people. Sign in on any device and your logins are there.} other{Best for most people. If the computer breaks, sign in on a new one and your logins are there.}}'**
  String newVaultPlaceCloudHint(String device);

  /// Second choice on the page newVaultPlaceTitle. The placeholder device is "phone", "browser" or "other", which is a computer.
  ///
  /// In en, this message translates to:
  /// **'{device, select, phone{Only this phone} browser{Only this browser} other{Only this computer}}'**
  String newVaultPlaceHere(String device);

  /// Below newVaultPlaceHere. The placeholder device is "phone", "browser" or "other", which is a computer.
  ///
  /// In en, this message translates to:
  /// **'{device, select, phone{No email address needed. If you lose the phone, your logins are gone.} browser{No email address needed. If the data of the browser is deleted, your logins are gone.} other{No email address needed. If the computer breaks, your logins are gone.}}'**
  String newVaultPlaceHereHint(String device);

  /// Third choice on the page newVaultPlaceTitle. The names of the clouds are below it, for example Dropbox. The placeholder device is "phone", "browser" or "other", which is a computer.
  ///
  /// In en, this message translates to:
  /// **'{device, select, phone{This phone and another cloud} browser{Another cloud} other{This computer and another cloud}}'**
  String newVaultPlaceOther(String device);

  /// Title of a page which suggests to keep the vault in AuthPass Cloud, too. The placeholder device is "phone" or "other", which is a computer.
  ///
  /// In en, this message translates to:
  /// **'{device, select, phone{If you lose this phone} other{If you lose this computer}}'**
  String placeTitle(String device);

  /// Below the title placeTitle.
  ///
  /// In en, this message translates to:
  /// **'AuthPass Cloud keeps your vault, too. Sign in on a new device, and your logins are there.'**
  String get placeLead;

  /// Start of a line on the page placeTitle, in bold. It goes on with placePrivateText. "We" are the people who make AuthPass.
  ///
  /// In en, this message translates to:
  /// **'We can’t read it.'**
  String get placePrivateTitle;

  /// After placePrivateTitle. "It" is the vault. The placeholder device is "phone" or "other", which is a computer.
  ///
  /// In en, this message translates to:
  /// **'{device, select, phone{It is encrypted before it leaves this phone.} other{It is encrypted before it leaves this computer.}}'**
  String placePrivateText(String device);

  /// Start of a line on the page placeTitle, in bold. It goes on with placeSignInText.
  ///
  /// In en, this message translates to:
  /// **'No new password.'**
  String get placeSignInTitle;

  /// After placeSignInTitle.
  ///
  /// In en, this message translates to:
  /// **'Your email address is enough.'**
  String get placeSignInText;

  /// Start of a line on the page placeTitle, in bold. It goes on with placeOfflineText.
  ///
  /// In en, this message translates to:
  /// **'Works offline.'**
  String get placeOfflineTitle;

  /// After placeOfflineTitle. The placeholder device is "phone" or "other", which is a computer.
  ///
  /// In en, this message translates to:
  /// **'{device, select, phone{This phone keeps a copy.} other{This computer keeps a copy.}}'**
  String placeOfflineText(String device);

  /// Main button on the page placeTitle. Don’t translate the name.
  ///
  /// In en, this message translates to:
  /// **'Use AuthPass Cloud'**
  String get placeUseCloud;

  /// Button on the page placeTitle, and title of the page after it. Leads to other cloud storages, like Google Drive.
  ///
  /// In en, this message translates to:
  /// **'Somewhere else'**
  String get placeOther;

  /// Button on the pages placeTitle, autofillSetupTitle and autofillTryTitle. Leaves the page without choosing anything.
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get placeLater;

  /// Below the title placeOther. The placeholder device is "phone" or "other", which is a computer.
  ///
  /// In en, this message translates to:
  /// **'{device, select, phone{AuthPass encrypts the vault before it leaves this phone.} other{AuthPass encrypts the vault before it leaves this computer.}}'**
  String placeOtherLead(String device);

  /// Below the name of a cloud storage, like Google Drive, on the page placeOther.
  ///
  /// In en, this message translates to:
  /// **'You sign in there once'**
  String get placeOtherSignIn;

  /// Below the name WebDAV on the page placeOther.
  ///
  /// In en, this message translates to:
  /// **'For example Nextcloud'**
  String get placeOtherWebDav;

  /// Last choice on the page placeOther. Saves a copy of the vault as a file.
  ///
  /// In en, this message translates to:
  /// **'Only save a copy'**
  String get placeCopy;

  /// Below placeCopy.
  ///
  /// In en, this message translates to:
  /// **'For example on a USB stick. Later changes are not in it.'**
  String get placeCopyHint;

  /// Title of the page for signing in to AuthPass Cloud.
  ///
  /// In en, this message translates to:
  /// **'Your email address'**
  String get cloudEmailTitle;

  /// Below the title cloudEmailTitle.
  ///
  /// In en, this message translates to:
  /// **'AuthPass sends you a link and a code. There is no new password to remember.'**
  String get cloudEmailLead;

  /// Label of the field on the page cloudEmailTitle.
  ///
  /// In en, this message translates to:
  /// **'Email address'**
  String get cloudEmailLabel;

  /// Button on the page cloudEmailTitle.
  ///
  /// In en, this message translates to:
  /// **'Send the email'**
  String get cloudEmailSend;

  /// Error below the field on the page cloudEmailTitle.
  ///
  /// In en, this message translates to:
  /// **'The email wasn’t sent. Check your connection and try again.'**
  String get cloudEmailFailed;

  /// Title of the page after sending a link by email.
  ///
  /// In en, this message translates to:
  /// **'Open the link in the email'**
  String get cloudLinkTitle;

  /// Below the title cloudLinkTitle. The placeholder is an email address.
  ///
  /// In en, this message translates to:
  /// **'We sent it to {email}. You can leave AuthPass for that. It carries on by itself.'**
  String cloudLinkLead(String email);

  /// Below the title cloudLinkTitle, if AuthPass was closed in the meantime and doesn’t know the email address any more.
  ///
  /// In en, this message translates to:
  /// **'You can leave AuthPass for that. It carries on by itself.'**
  String get cloudLinkLeadAgain;

  /// Next to a turning circle on the page cloudLinkTitle. "It" is the link.
  ///
  /// In en, this message translates to:
  /// **'Waiting for you to open it'**
  String get cloudLinkWaiting;

  /// On the page cloudLinkTitle, after a while.
  ///
  /// In en, this message translates to:
  /// **'Nothing there? Have a look into the spam folder, too.'**
  String get cloudLinkSpam;

  /// Button on the page cloudLinkTitle, after a while.
  ///
  /// In en, this message translates to:
  /// **'Send it again'**
  String get cloudLinkAgain;

  /// On the page cloudLinkTitle, after the button cloudLinkAgain.
  ///
  /// In en, this message translates to:
  /// **'Sent again. It can take a few minutes to arrive.'**
  String get cloudLinkSentAgain;

  /// On the page cloudLinkTitle instead of cloudLinkWaiting, if nobody opened the link in time. Below it are the buttons cloudLinkAgain and cloudLinkOther.
  ///
  /// In en, this message translates to:
  /// **'The link worked for one hour. Get a new one to carry on.'**
  String get cloudLinkRanOut;

  /// Button on the pages cloudLinkTitle and cloudTooManyTitle. Goes back to enter another email address.
  ///
  /// In en, this message translates to:
  /// **'Another address'**
  String get cloudLinkOther;

  /// Title of the page after AuthPass Cloud sent an email with a code and a link for signing in.
  ///
  /// In en, this message translates to:
  /// **'Look into your email'**
  String get cloudCodeTitle;

  /// Below the title cloudCodeTitle. cloudCodeHow comes after it.
  ///
  /// In en, this message translates to:
  /// **'We wrote to {email}.'**
  String cloudCodeLead(String email);

  /// On the page cloudCodeTitle instead of cloudCodeLead, if AuthPass doesn't know the address any more.
  ///
  /// In en, this message translates to:
  /// **'We sent you an email.'**
  String get cloudCodeLeadUnknown;

  /// Below the title cloudCodeTitle, above the field for the code. The placeholder device is "phone", "mac" or "other". On the others, links can’t open AuthPass.
  ///
  /// In en, this message translates to:
  /// **'{device, select, phone{Open the link on this phone, or type the code here:} mac{Open the link on this Mac, or type the code here:} other{Type the code from there here:}}'**
  String cloudCodeHow(String device);

  /// For screen readers: the field for the code on the page cloudCodeTitle.
  ///
  /// In en, this message translates to:
  /// **'Code from the email'**
  String get cloudCodeLabel;

  /// Error below the field for the code on the page cloudCodeTitle.
  ///
  /// In en, this message translates to:
  /// **'That is not the code. {count, plural, =1{You can try once more.} other{You can try {count} more times.}}'**
  String cloudCodeWrong(int count);

  /// On the page cloudCodeTitle instead of the field for the code. Below it is the button cloudLinkNewEmail.
  ///
  /// In en, this message translates to:
  /// **'The code has run out. Get a new one to carry on.'**
  String get cloudCodeRanOut;

  /// On the page cloudCodeTitle instead of the field for the code, for example after typing five wrong ones. Below it is the button cloudLinkNewEmail.
  ///
  /// In en, this message translates to:
  /// **'This code doesn’t count any more. Get a new one to carry on.'**
  String get cloudCodeEnded;

  /// Error below the field for the code on the page cloudCodeTitle.
  ///
  /// In en, this message translates to:
  /// **'AuthPass couldn’t check the code. Check your connection and try again.'**
  String get cloudCodeFailed;

  /// On the page cloudCodeTitle, after a while. The address is in cloudCodeLead.
  ///
  /// In en, this message translates to:
  /// **'Nothing there? Have a look into the spam folder, too. And is the address right, letter by letter?'**
  String get cloudCodeNothing;

  /// On the page cloudCodeTitle, after the button cloudLinkAgain.
  ///
  /// In en, this message translates to:
  /// **'Sent again, with the same code. It can take a few minutes to arrive.'**
  String get cloudCodeSentAgain;

  /// On the page cloudCodeTitle, after the button cloudLinkNewEmail.
  ///
  /// In en, this message translates to:
  /// **'Sent, with a new code. The one before doesn’t count any more.'**
  String get cloudCodeSentNew;

  /// Button on the page cloudCodeTitle. Leads to the page cloudNoEmailTitle.
  ///
  /// In en, this message translates to:
  /// **'I can’t open my email'**
  String get cloudCodeNoEmail;

  /// Title of a page for somebody who wants to sign in to AuthPass Cloud, but can’t read the email with the code.
  ///
  /// In en, this message translates to:
  /// **'You can’t open your email?'**
  String get cloudNoEmailTitle;

  /// Below the title cloudNoEmailTitle. Below it are cloudNoEmailPaperTitle, cloudNoEmailDeviceTitle and cloudNoEmailProviderTitle.
  ///
  /// In en, this message translates to:
  /// **'AuthPass has no other way to tell that it is you. But maybe one of these helps:'**
  String get cloudNoEmailLead;

  /// On the page cloudNoEmailTitle. cloudNoEmailPaper comes after it.
  ///
  /// In en, this message translates to:
  /// **'Did you write something down?'**
  String get cloudNoEmailPaperTitle;

  /// On the page cloudNoEmailTitle, after cloudNoEmailPaperTitle.
  ///
  /// In en, this message translates to:
  /// **'Maybe the way into your email is on paper at home.'**
  String get cloudNoEmailPaper;

  /// On the page cloudNoEmailTitle. cloudNoEmailDevice comes after it.
  ///
  /// In en, this message translates to:
  /// **'Is AuthPass still on another device?'**
  String get cloudNoEmailDeviceTitle;

  /// On the page cloudNoEmailTitle, after cloudNoEmailDeviceTitle.
  ///
  /// In en, this message translates to:
  /// **'Your vault still opens there. Save it somewhere else. Maybe you can also change the address of your account there, in the settings.'**
  String get cloudNoEmailDevice;

  /// On the page cloudNoEmailTitle. cloudNoEmailProvider comes after it.
  ///
  /// In en, this message translates to:
  /// **'Can you get your email back?'**
  String get cloudNoEmailProviderTitle;

  /// On the page cloudNoEmailTitle, after cloudNoEmailProviderTitle. "It" is the email.
  ///
  /// In en, this message translates to:
  /// **'Ask whoever runs it. Then come back here.'**
  String get cloudNoEmailProvider;

  /// Title of a page while the link from an email signs in to AuthPass Cloud.
  ///
  /// In en, this message translates to:
  /// **'Signing in…'**
  String get cloudLinkWorking;

  /// Title of the page after the link from an email signed in to AuthPass Cloud.
  ///
  /// In en, this message translates to:
  /// **'You are signed in'**
  String get cloudLinkSignedIn;

  /// Below the titles cloudLinkSignedIn and cloudLinkUsed.
  ///
  /// In en, this message translates to:
  /// **'To AuthPass Cloud as {email}.'**
  String cloudLinkSignedInAs(String email);

  /// Button on the page cloudLinkSignedIn. Shows the vaults in AuthPass Cloud.
  ///
  /// In en, this message translates to:
  /// **'Open your vault'**
  String get cloudLinkOpenVault;

  /// Title of the page if somebody opens the link from an email again.
  ///
  /// In en, this message translates to:
  /// **'You are signed in already'**
  String get cloudLinkUsed;

  /// Title of the page if somebody opens the link from an email, but there was a newer one.
  ///
  /// In en, this message translates to:
  /// **'This is an older email'**
  String get cloudLinkOlderTitle;

  /// Below the title cloudLinkOlderTitle.
  ///
  /// In en, this message translates to:
  /// **'Use the newest one.'**
  String get cloudLinkOlder;

  /// Title of the page if the link from an email has run out or was used.
  ///
  /// In en, this message translates to:
  /// **'This link doesn’t count any more'**
  String get cloudLinkEndedTitle;

  /// Below the title cloudLinkEndedTitle.
  ///
  /// In en, this message translates to:
  /// **'Links and codes work once, and only for 10 minutes.'**
  String get cloudLinkEnded;

  /// Button on the pages cloudCodeTitle and cloudLinkEndedTitle.
  ///
  /// In en, this message translates to:
  /// **'Get a new email'**
  String get cloudLinkNewEmail;

  /// Title of the page if AuthPass Cloud can’t be reached after opening the link from an email.
  ///
  /// In en, this message translates to:
  /// **'That didn’t work'**
  String get cloudLinkFailedTitle;

  /// Below the title cloudLinkFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'Check your connection and try again.'**
  String get cloudLinkFailed;

  /// Title of the page if somebody opens the link from an email on another device than the one where they want to sign in.
  ///
  /// In en, this message translates to:
  /// **'{device, select, phone{Nobody asked to sign in on this phone} other{Nobody asked to sign in on this computer}}'**
  String cloudLinkUnknownTitle(String device);

  /// Below the title cloudLinkUnknownTitle, above the code.
  ///
  /// In en, this message translates to:
  /// **'If you asked on another device, type this code there:'**
  String get cloudLinkUnknown;

  /// On the page cloudLinkUnknownTitle, below the code.
  ///
  /// In en, this message translates to:
  /// **'You didn’t ask at all? Then close this. Never pass the code on, also not to somebody who says they are from AuthPass.'**
  String get cloudLinkUnknownWarning;

  /// Below the field on the page cloudEmailTitle, if the email address probably has a typo. The placeholder is the corrected address.
  ///
  /// In en, this message translates to:
  /// **'Did you mean {email}?'**
  String cloudEmailSuggest(String email);

  /// Button below cloudEmailSuggest. Takes the corrected address.
  ///
  /// In en, this message translates to:
  /// **'Yes, use that'**
  String get cloudEmailSuggestYes;

  /// Button below cloudEmailSuggest. Keeps the address as it was typed.
  ///
  /// In en, this message translates to:
  /// **'No, mine is right'**
  String get cloudEmailSuggestNo;

  /// Error below the field on the page cloudEmailTitle. Emails to people without an account have a link to get no more of them.
  ///
  /// In en, this message translates to:
  /// **'Somebody asked AuthPass Cloud not to write to this address. The link in the email where they did that takes it back.'**
  String get cloudEmailNotWanted;

  /// Button on the page cloudEmailTitle. Opens the privacy policy on the website.
  ///
  /// In en, this message translates to:
  /// **'How AuthPass Cloud handles your data'**
  String get cloudEmailPrivacy;

  /// Button on the page cloudEmailTitle. Opens a page of the website.
  ///
  /// In en, this message translates to:
  /// **'What is AuthPass Cloud?'**
  String get cloudEmailAbout;

  /// Title of a page after asking AuthPass Cloud for an email, and also shown on the page cloudLinkTitle.
  ///
  /// In en, this message translates to:
  /// **'No email can go out right now'**
  String get cloudTooManyTitle;

  /// Below the title cloudTooManyTitle. There is a limit of emails for each day.
  ///
  /// In en, this message translates to:
  /// **'There were too many today.'**
  String get cloudTooManyLead;

  /// On the page cloudTooManyTitle. The placeholder time is for example "18:00".
  ///
  /// In en, this message translates to:
  /// **'{day, select, today{Try again at {time}.} tomorrow{Try again tomorrow at {time}.} other{Try again tomorrow.}}'**
  String cloudTooManyAgain(String day, String time);

  /// On the page cloudTooManyTitle. The placeholder device is "phone" or "other", which is a computer.
  ///
  /// In en, this message translates to:
  /// **'{device, select, phone{Your logins on this phone still open.} other{Your logins on this computer still open.}}'**
  String cloudTooManyLogins(String device);

  /// Title of a page with a turning circle, right after signing in to AuthPass Cloud to open a vault.
  ///
  /// In en, this message translates to:
  /// **'Looking for your vaults'**
  String get cloudVaultsLoading;

  /// Title of the page with the vaults in AuthPass Cloud. A tap on one opens it. Below it is the email address of the account.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Your vault} other{Which vault?}}'**
  String cloudVaultsTitle(int count);

  /// Below the name of a vault on the page cloudVaultsTitle. The placeholder time is for example "18:00".
  ///
  /// In en, this message translates to:
  /// **'Changed today, {time}'**
  String cloudVaultChangedToday(String time);

  /// Like cloudVaultChangedToday.
  ///
  /// In en, this message translates to:
  /// **'Changed yesterday'**
  String get cloudVaultChangedYesterday;

  /// Like cloudVaultChangedToday, for older ones. The placeholder date is for example "Mar 3, 2026".
  ///
  /// In en, this message translates to:
  /// **'Changed on {date}'**
  String cloudVaultChangedOn(String date);

  /// Title of the page after signing in to AuthPass Cloud to open a vault, if the account has none. Often somebody took the wrong one of their email addresses.
  ///
  /// In en, this message translates to:
  /// **'There is no vault here'**
  String get cloudVaultsNoneTitle;

  /// On the page cloudVaultsNoneTitle.
  ///
  /// In en, this message translates to:
  /// **'AuthPass Cloud has nothing for {email}. Is the address right?'**
  String cloudVaultsNone(String email);

  /// Like cloudVaultsNone, if AuthPass doesn’t know the address.
  ///
  /// In en, this message translates to:
  /// **'AuthPass Cloud has nothing for your email address. Is it the right one?'**
  String get cloudVaultsNoneUnknown;

  /// Button on the pages cloudVaultsNoneTitle and cloudVaultsTitle. Signs out of AuthPass Cloud, to sign in with another email address.
  ///
  /// In en, this message translates to:
  /// **'Use another address'**
  String get cloudVaultsOtherAddress;

  /// Button on the page cloudVaultsNoneTitle. The new vault is saved in AuthPass Cloud.
  ///
  /// In en, this message translates to:
  /// **'Create a vault here'**
  String get cloudVaultsCreate;

  /// In the menu of the page cloudVaultsTitle. Asks for the code which somebody got from the owner of the vault.
  ///
  /// In en, this message translates to:
  /// **'Open a shared vault'**
  String get cloudVaultsShared;

  /// In the menu of the page cloudVaultsTitle. Opens a list where each vault has a menu for that.
  ///
  /// In en, this message translates to:
  /// **'Share or delete vaults'**
  String get cloudVaultsManage;

  /// Below placeFailedTitle, if AuthPass couldn’t get the list of vaults although there is a connection. Above the button placeTryAgain.
  ///
  /// In en, this message translates to:
  /// **'AuthPass Cloud doesn’t answer the way it should. Try again in a few minutes.'**
  String get cloudVaultsFailed;

  /// In the settings below “AuthPass Cloud” if nobody is signed in, and the button on that page.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get cloudAccountSignIn;

  /// Below the email address of the account at AuthPass Cloud in the settings.
  ///
  /// In en, this message translates to:
  /// **'Signed in'**
  String get cloudAccountSignedIn;

  /// On the page “AuthPass Cloud” of the settings, if nobody is signed in. The button cloudAccountSignIn follows.
  ///
  /// In en, this message translates to:
  /// **'Keep your vault in AuthPass Cloud and open it on all your devices. You also get mail addresses for websites.'**
  String get cloudAccountAbout;

  /// On the page “AuthPass Cloud” of the settings, in place of cloudAccountAbout, if the server ended the sign-in of this device.
  ///
  /// In en, this message translates to:
  /// **'You are not signed in any more. Sign in again to see your account.'**
  String get cloudAccountEnded;

  /// On the page “AuthPass Cloud” of the settings, in place of the vaults, if there are none.
  ///
  /// In en, this message translates to:
  /// **'No vault in AuthPass Cloud'**
  String get cloudAccountNoVault;

  /// On the page “AuthPass Cloud” of the settings, in place of the vaults, if AuthPass couldn’t get their list. placeTryAgain follows, and a tap does that.
  ///
  /// In en, this message translates to:
  /// **'Your vaults didn’t load'**
  String get cloudAccountVaultsFailed;

  /// On the page “AuthPass Cloud” of the settings: leads to the page cloudAttachmentsPageTitle, which lists the files attached to entries that AuthPass Cloud stores.
  ///
  /// In en, this message translates to:
  /// **'Attachments'**
  String get cloudAccountAttachments;

  /// On the page “AuthPass Cloud” of the settings: how many email addresses somebody has for websites. Leads to the mail.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No mail address yet} =1{1 mail address} other{{count} mail addresses}}'**
  String cloudAccountAddresses(int count);

  /// Below cloudAccountAddresses: how many mails nobody has read yet.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 new mail} other{{count} new mails}}'**
  String cloudAccountNewMail(int count);

  /// On the page “AuthPass Cloud” of the settings, and the title of the page it leads to: the devices which are signed in to the account.
  ///
  /// In en, this message translates to:
  /// **'Devices'**
  String get cloudDevicesTitle;

  /// Below cloudDevicesTitle, if no other device is signed in to the account.
  ///
  /// In en, this message translates to:
  /// **'Only this one'**
  String get cloudDevicesOnlyThis;

  /// Below cloudDevicesTitle: how many other devices are signed in to the account.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{This one and 1 other} other{This one and {count} others}}'**
  String cloudDevicesOthers(int count);

  /// Below cloudDevicesTitle, if there are only older sign-ins besides this device, see cloudDevicesOlder.
  ///
  /// In en, this message translates to:
  /// **'This one and older sign-ins'**
  String get cloudDevicesThisAndOlder;

  /// Below cloudDevicesTitle: how many other devices are signed in, if there are older sign-ins as well, see cloudDevicesOlder.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{This one, 1 other and older sign-ins} other{This one, {count} others and older sign-ins}}'**
  String cloudDevicesOthersAndOlder(int count);

  /// On the page cloudDevicesTitle, above the list of the devices.
  ///
  /// In en, this message translates to:
  /// **'They are signed in to your account. Choose one to sign it out.'**
  String get cloudDevicesAbout;

  /// On the page cloudDevicesTitle: what kind of device is signed in. Don’t translate the words before the braces.
  ///
  /// In en, this message translates to:
  /// **'{system, select, android{Android device} ios{iPhone or iPad} macos{Mac} windows{Windows computer} linux{Linux computer} web{Web browser} other{Unknown device}}'**
  String cloudDeviceName(String system);

  /// On the page cloudDevicesTitle: the device somebody is looking at. Device is one of cloudDeviceName, for example “Mac”.
  ///
  /// In en, this message translates to:
  /// **'{device}, this one'**
  String cloudDeviceThis(String device);

  /// On the page cloudDevicesTitle, below the name of a device: since when it is signed in.
  ///
  /// In en, this message translates to:
  /// **'Signed in on {date}'**
  String cloudDeviceSince(String date);

  /// On the page cloudDevicesTitle, below the name of a device.
  ///
  /// In en, this message translates to:
  /// **'Used today'**
  String get cloudDeviceUsedToday;

  /// On the page cloudDevicesTitle, below the name of a device.
  ///
  /// In en, this message translates to:
  /// **'Used yesterday'**
  String get cloudDeviceUsedYesterday;

  /// On the page cloudDevicesTitle, below the name of a device.
  ///
  /// In en, this message translates to:
  /// **'Last used on {date}'**
  String cloudDeviceUsedOn(String date);

  /// On the page cloudDevicesTitle: title of the question after a tap on another device. What is known about the device comes first below it.
  ///
  /// In en, this message translates to:
  /// **'Sign out this device?'**
  String get cloudDeviceSignOutTitle;

  /// Checkbox in the question cloudDeviceSignOutTitle. The device then forgets Quick Unlock.
  ///
  /// In en, this message translates to:
  /// **'It was lost or stolen. Make it ask for the master password.'**
  String get cloudDeviceLost;

  /// Below the checkbox cloudDeviceLost.
  ///
  /// In en, this message translates to:
  /// **'This works as soon as it is online, with AuthPass 2.0 or later.'**
  String get cloudDeviceLostText;

  /// Message after signing out a device with the checkbox cloudDeviceLost.
  ///
  /// In en, this message translates to:
  /// **'Signed out. Once it is online, it asks for the master password.'**
  String get cloudDeviceLostDone;

  /// Title of a message on a device which somebody signed out elsewhere with the checkbox cloudDeviceLost.
  ///
  /// In en, this message translates to:
  /// **'This device was reported as lost'**
  String get cloudLostTitle;

  /// Text of the message cloudLostTitle.
  ///
  /// In en, this message translates to:
  /// **'Somebody who is signed in to your AuthPass Cloud account did that on another device. This one is signed out now. Your vaults are still here. Open them with the master password.'**
  String get cloudLostText;

  /// On the page cloudDevicesTitle: at the end of each question before signing out other devices.
  ///
  /// In en, this message translates to:
  /// **'The vaults and the mail in AuthPass Cloud can’t be reached from there any more. A copy of a vault can stay there, encrypted.'**
  String get cloudDeviceSignOutText;

  /// On the page cloudDevicesTitle: small text below everything else.
  ///
  /// In en, this message translates to:
  /// **'A device you don’t use for 180 days is signed out by itself. A copy of a vault can stay there, encrypted.'**
  String get cloudDevicesUnused;

  /// On the page cloudDevicesTitle: message after signing out other devices.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Signed out} other{{count} signed out}}'**
  String cloudDevicesSignedOut(int count);

  /// On the page cloudDevicesTitle: message after an unexpected problem.
  ///
  /// In en, this message translates to:
  /// **'Signing out didn’t work. Please try again.'**
  String get cloudDevicesSignOutFailed;

  /// On the page cloudDevicesTitle: shown instead of the list after an unexpected problem. A tap tries again.
  ///
  /// In en, this message translates to:
  /// **'Your devices could not be loaded'**
  String get cloudDevicesFailed;

  /// On the page cloudDevicesTitle: one entry for all sign-ins which nobody used since AuthPass Cloud lists devices.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 older sign-in} other{{count} older sign-ins}}'**
  String cloudDevicesOlder(int count);

  /// Below cloudDevicesOlder.
  ///
  /// In en, this message translates to:
  /// **'Not used since AuthPass Cloud lists devices'**
  String get cloudDevicesOlderText;

  /// On the page cloudDevicesTitle: title of the question after a tap on cloudDevicesOlder.
  ///
  /// In en, this message translates to:
  /// **'Sign out older sign-ins?'**
  String get cloudDevicesOlderSignOutTitle;

  /// On the page cloudDevicesTitle: first part of the question cloudDevicesOlderSignOutTitle.
  ///
  /// In en, this message translates to:
  /// **'They are from before AuthPass Cloud listed devices. If you still have a device you haven’t used lately, it can be one of them. Then sign in there again.'**
  String get cloudDevicesOlderSignOutText;

  /// On the page cloudDevicesTitle: button which signs out all devices but this one.
  ///
  /// In en, this message translates to:
  /// **'Sign out all others'**
  String get cloudDevicesSignOutOthers;

  /// On the page cloudDevicesTitle: title of the question after cloudDevicesSignOutOthers.
  ///
  /// In en, this message translates to:
  /// **'Sign out all others?'**
  String get cloudDevicesSignOutOthersTitle;

  /// On the page cloudDevicesTitle: first part of the question cloudDevicesSignOutOthersTitle.
  ///
  /// In en, this message translates to:
  /// **'Only this device stays signed in. On the others, you sign in again with an email.'**
  String get cloudDevicesSignOutOthersText;

  /// Title of a page of the settings, below “AuthPass Cloud”, where the account gets another email address. Also the entry which leads there, and its main button.
  ///
  /// In en, this message translates to:
  /// **'Change the address'**
  String get cloudAddressTitle;

  /// First text on the page cloudAddressTitle. “It” is the email address of the account.
  ///
  /// In en, this message translates to:
  /// **'Now it is {address}. Your vaults and mail addresses stay.'**
  String cloudAddressNow(String address);

  /// On the page cloudAddressTitle: label of the field for the new email address.
  ///
  /// In en, this message translates to:
  /// **'New address'**
  String get cloudAddressNew;

  /// On the page cloudAddressTitle: below the field cloudAddressNew, above the button cloudAddressSend.
  ///
  /// In en, this message translates to:
  /// **'Both addresses get an email with a code.'**
  String get cloudAddressSendText;

  /// On the page cloudAddressTitle: button which sends an email to each address.
  ///
  /// In en, this message translates to:
  /// **'Send the codes'**
  String get cloudAddressSend;

  /// On the page cloudAddressTitle: above the fields for the codes, after cloudAddressSend.
  ///
  /// In en, this message translates to:
  /// **'Look into both mailboxes, and type the codes here.'**
  String get cloudAddressCodesSent;

  /// Above a field for a code which was sent to this email address. Also for screen readers.
  ///
  /// In en, this message translates to:
  /// **'Code from {address}'**
  String cloudAccountCodeFrom(String address);

  /// Below the field for a code, after somebody asked for the email again.
  ///
  /// In en, this message translates to:
  /// **'Sent. It can take a few minutes to arrive.'**
  String get cloudAccountCodeSentAgain;

  /// On the page cloudAddressTitle: button below the field for the code from the old address. Somebody can’t open that mailbox.
  ///
  /// In en, this message translates to:
  /// **'I can’t open the old one'**
  String get cloudAddressLost;

  /// On the page cloudAddressTitle: button which takes back cloudAddressLost.
  ///
  /// In en, this message translates to:
  /// **'I can open the old one'**
  String get cloudAddressCanOpen;

  /// On the page cloudAddressTitle: after the button cloudAddressLost. The address is the old one.
  ///
  /// In en, this message translates to:
  /// **'Then AuthPass waits for 3 days. We write to {address}, and until then it can be stopped from there and from each of your devices.'**
  String cloudAddressWithout(String address);

  /// On the page cloudAddressTitle: in place of cloudAddressWithout, on a device which signed in with an old version of AuthPass.
  ///
  /// In en, this message translates to:
  /// **'This device can’t do that, as it signed in with an old link. Save the vault somewhere else and start a new account.'**
  String get cloudAddressWithoutCode;

  /// On the page cloudAddressTitle: main button after cloudAddressLost.
  ///
  /// In en, this message translates to:
  /// **'Change it in 3 days'**
  String get cloudAddressChangeLater;

  /// On the page cloudAddressTitle: error after the main button. The address is the new one.
  ///
  /// In en, this message translates to:
  /// **'{address} has an account of its own already. Take another address.'**
  String cloudAddressInUse(String address);

  /// On the page cloudAddressTitle: error after the main button.
  ///
  /// In en, this message translates to:
  /// **'That didn’t work. Check your connection and try again.'**
  String get cloudAddressFailed;

  /// Error below a field for an email address.
  ///
  /// In en, this message translates to:
  /// **'This address is from AuthPass Cloud itself. To read its mail you would have to be signed in already. Take another one.'**
  String get cloudAddressOwn;

  /// On the page cloudAddressTitle: error below the field cloudAddressNew.
  ///
  /// In en, this message translates to:
  /// **'This is the address you have now.'**
  String get cloudAddressSame;

  /// On the page cloudAddressTitle, and as a note above the logins with the button cloudAddressTitle.
  ///
  /// In en, this message translates to:
  /// **'The address of your account is from AuthPass Cloud itself. To read the code for signing in, you would have to be signed in already. Take another address, before you lose this device.'**
  String get cloudAddressOwnNow;

  /// Message after changing the address of the account.
  ///
  /// In en, this message translates to:
  /// **'Your address is now {address}. If you wrote down the old one, change it there, too.'**
  String cloudAddressChanged(String address);

  /// Title on the page cloudAddressTitle, and below the entry which leads there, while the change waits. The date is for example “Wed, Dec 30”.
  ///
  /// In en, this message translates to:
  /// **'The address changes on {date}'**
  String cloudAddressWaits(String date);

  /// Below cloudAddressWaits, on the device where somebody asked for it. The address is the old one.
  ///
  /// In en, this message translates to:
  /// **'You couldn’t open the old one, so AuthPass waits for 3 days. We wrote to {address}.'**
  String cloudAddressWaitsWhy(String address);

  /// After cloudAddressWaitsWhy or cloudAccountAskedOn, about changing the address. “There” is the mailbox of the address.
  ///
  /// In en, this message translates to:
  /// **'Until then it can be stopped from there, and from each of your devices.'**
  String get cloudAccountWaitsStop;

  /// Below cloudAddressWaits. On other devices only a part of the address is known, for example “a…@example.org”.
  ///
  /// In en, this message translates to:
  /// **'New address: {address}'**
  String cloudAddressNewIs(String address);

  /// Button below cloudAddressWaits. The account keeps its address.
  ///
  /// In en, this message translates to:
  /// **'Don’t change it'**
  String get cloudAddressKeep;

  /// Message after the button cloudAddressKeep or cloudAccountStop.
  ///
  /// In en, this message translates to:
  /// **'The address stays {address}.'**
  String cloudAddressKept(String address);

  /// Message after the button cloudAddressKeep or cloudAccountStop, if the address changed just before that.
  ///
  /// In en, this message translates to:
  /// **'It was too late. The address of your account is {address} now.'**
  String cloudAddressTooLate(String address);

  /// Message after the button cloudAddressKeep or cloudAccountStop, if it failed.
  ///
  /// In en, this message translates to:
  /// **'That didn’t work, so the address still changes. Check your connection and try again.'**
  String get cloudAddressKeepFailed;

  /// Note above the logins, at the start of the page with all entries. cloudAccountAskedOn or cloudAccountAskedHere comes after it.
  ///
  /// In en, this message translates to:
  /// **'The address of your AuthPass Cloud account changes on {date}, to {address}.'**
  String cloudAddressNotice(String date, String address);

  /// After cloudAddressNotice.
  ///
  /// In en, this message translates to:
  /// **'Asked for on this device.'**
  String get cloudAccountAskedHere;

  /// After cloudAddressNotice or below cloudAddressWaits: where somebody asked for the change. Don’t translate the words before the braces.
  ///
  /// In en, this message translates to:
  /// **'{system, select, android{Asked for on an Android device.} ios{Asked for on an iPhone or iPad.} macos{Asked for on a Mac.} windows{Asked for on a Windows computer.} linux{Asked for on a Linux computer.} web{Asked for in a web browser.} other{Asked for on another device.}}'**
  String cloudAccountAskedOn(String system);

  /// After cloudAccountAskedOn or cloudAccountAskedHere, above the buttons cloudAccountStop and cloudAccountWasMe.
  ///
  /// In en, this message translates to:
  /// **'Wasn’t that you?'**
  String get cloudAccountWasIt;

  /// Button below cloudAccountWasIt.
  ///
  /// In en, this message translates to:
  /// **'Stop it'**
  String get cloudAccountStop;

  /// Button below cloudAccountWasIt. Hides the note.
  ///
  /// In en, this message translates to:
  /// **'That was me'**
  String get cloudAccountWasMe;

  /// Message after cloudAddressKept, if somebody else asked for the change. A button leads to cloudDevicesTitle.
  ///
  /// In en, this message translates to:
  /// **'Look at your devices, too, and sign out any you don’t know.'**
  String get cloudAccountLookAtDevices;

  /// On a page about the account, in place of everything else. A tap tries again.
  ///
  /// In en, this message translates to:
  /// **'Your account could not be loaded'**
  String get cloudAccountFailed;

  /// Last entry on the page “AuthPass Cloud” of the settings. It is the account at AuthPass Cloud.
  ///
  /// In en, this message translates to:
  /// **'Delete the account'**
  String get cloudAccountDelete;

  /// On the page cloudAccountDelete, button below cloudDeleteWithoutCode: opens a web page where the account can be deleted.
  ///
  /// In en, this message translates to:
  /// **'On a page in your browser'**
  String get cloudAccountDeleteHow;

  /// On the page cloudAccountDelete of the settings: above a list, for example of cloudDeleteVaults and cloudDeleteMail.
  ///
  /// In en, this message translates to:
  /// **'This goes away'**
  String get cloudDeleteGoes;

  /// On the page cloudAccountDelete of the settings: above a list of cloudDeleteCopy.
  ///
  /// In en, this message translates to:
  /// **'This stays'**
  String get cloudDeleteStays;

  /// On the page cloudAccountDelete of the settings: below cloudDeleteGoes, if there is nothing in the account.
  ///
  /// In en, this message translates to:
  /// **'Your account at AuthPass Cloud'**
  String get cloudDeleteAccount;

  /// On the page cloudAccountDelete of the settings: below cloudDeleteGoes.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 vault in AuthPass Cloud, also for the people you share it with} other{{count} vaults in AuthPass Cloud, also for the people you share them with}}'**
  String cloudDeleteVaults(int count);

  /// On the page cloudAccountDelete of the settings: below cloudDeleteGoes.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 attachment in AuthPass Cloud. Save it somewhere else if you need it.} other{{count} attachments in AuthPass Cloud. Save those you need somewhere else.}}'**
  String cloudDeleteAttachments(int count);

  /// On the page cloudAccountDelete of the settings: below cloudDeleteGoes.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 mail address and its mail} other{{count} mail addresses and their mail}}'**
  String cloudDeleteMail(int count);

  /// On the page cloudAccountDelete of the settings: below cloudDeleteMail.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 of your logins uses a mail address which goes away. Change it first.} other{{count} of your logins use a mail address which goes away. Change those first.}}'**
  String cloudDeleteLogins(int count);

  /// On the page cloudAccountDelete of the settings: below cloudDeleteStays. The name is the one of a vault.
  ///
  /// In en, this message translates to:
  /// **'The copy of “{name}” on this {device, select, phone{phone} other{computer}}. It still opens.'**
  String cloudDeleteCopy(String name, String device);

  /// On the page cloudAccountDelete of the settings: entry for a vault without a copy on this device. A tap opens the vault.
  ///
  /// In en, this message translates to:
  /// **'“{name}” isn’t on this {device, select, phone{phone} other{computer}}'**
  String cloudDeleteOnlyThere(String device, String name);

  /// On the page cloudAccountDelete of the settings: entry for a vault which was changed since its copy on this device was made. A tap opens the vault.
  ///
  /// In en, this message translates to:
  /// **'The copy of “{name}” on this {device, select, phone{phone} other{computer}} is older'**
  String cloudDeleteOlder(String name, String device);

  /// On the page cloudAccountDelete of the settings: below cloudDeleteOlder.
  ///
  /// In en, this message translates to:
  /// **'The vault was changed since. To keep the changes, open it first.'**
  String get cloudDeleteOlderWhy;

  /// On the page cloudAccountDelete of the settings: below cloudDeleteOnlyThere.
  ///
  /// In en, this message translates to:
  /// **'To keep it, open it first.'**
  String get cloudDeleteOpenIt;

  /// On the page cloudAccountDelete of the settings: entry for a vault which is open. A tap leads to choosing a place.
  ///
  /// In en, this message translates to:
  /// **'Save “{name}” somewhere else'**
  String cloudDeleteSave(String name);

  /// On the page cloudAccountDelete of the settings: below cloudDeleteSave.
  ///
  /// In en, this message translates to:
  /// **'Otherwise you can’t save changes to it any more.'**
  String get cloudDeleteSaveWhy;

  /// On the page cloudAccountDelete of the settings: above the button cloudDeleteSend.
  ///
  /// In en, this message translates to:
  /// **'AuthPass sends a code to {address}, to be sure that it is you.'**
  String cloudDeleteSendText(String address);

  /// On the page cloudAccountDelete of the settings: button which sends the email.
  ///
  /// In en, this message translates to:
  /// **'Send the code'**
  String get cloudDeleteSend;

  /// On the page cloudAccountDelete of the settings: last text, below the main button cloudAccountDelete.
  ///
  /// In en, this message translates to:
  /// **'For 7 days after that you can sign in and take the account back. All your devices are signed out.'**
  String get cloudDeleteAgain;

  /// On the page cloudAccountDelete of the settings: button which takes back cloudCodeNoEmail.
  ///
  /// In en, this message translates to:
  /// **'I can open my email'**
  String get cloudDeleteCanOpen;

  /// On the page cloudAccountDelete of the settings: after the button cloudCodeNoEmail.
  ///
  /// In en, this message translates to:
  /// **'Then AuthPass waits for 3 days, and writes to {address}. Until then it can be stopped from that email and from each of your devices. After that you can’t take it back without that email.'**
  String cloudDeleteWithout(String address);

  /// On the page cloudAccountDelete of the settings: in place of cloudDeleteWithout, on a device which signed in with an old version of AuthPass.
  ///
  /// In en, this message translates to:
  /// **'This device can’t do that without the code from the email, as it signed in with an old link.'**
  String get cloudDeleteWithoutCode;

  /// On the page cloudAccountDelete of the settings: main button after cloudCodeNoEmail.
  ///
  /// In en, this message translates to:
  /// **'Delete it in 3 days'**
  String get cloudDeleteLater;

  /// Title in place of the page cloudAccountDelete, after that worked.
  ///
  /// In en, this message translates to:
  /// **'Your account is deleted'**
  String get cloudDeletedTitle;

  /// Below cloudDeletedTitle. The date is for example “Sun, Jan 3”.
  ///
  /// In en, this message translates to:
  /// **'On {date} it is erased. Before that day you can sign in and take it back.'**
  String cloudDeletedText(String date);

  /// Title on the page cloudAccountDelete, and below the entry which leads there, while the deletion waits. The date is for example “Wed, Dec 30”.
  ///
  /// In en, this message translates to:
  /// **'The account closes on {date}'**
  String cloudDeleteWaits(String date);

  /// Below cloudDeleteWaits, on the device where somebody asked for it.
  ///
  /// In en, this message translates to:
  /// **'You couldn’t open your email, so AuthPass waits for 3 days. We wrote to {address}.'**
  String cloudDeleteWaitsWhy(String address);

  /// Below cloudDeleteWaits, after cloudDeleteWaitsWhy or cloudAccountAskedOn.
  ///
  /// In en, this message translates to:
  /// **'Until then it can be stopped from your email, and from each of your devices.'**
  String get cloudDeleteWaitsStop;

  /// After cloudDeleteWaitsStop, below cloudDeleteWaits.
  ///
  /// In en, this message translates to:
  /// **'After that you can’t take it back without that email.'**
  String get cloudDeleteWaitsAfter;

  /// Button below cloudDeleteWaits.
  ///
  /// In en, this message translates to:
  /// **'Keep the account'**
  String get cloudDeleteKeep;

  /// Message after the button cloudDeleteKeep or cloudAccountStop.
  ///
  /// In en, this message translates to:
  /// **'Your account stays.'**
  String get cloudDeleteKept;

  /// Message after the button cloudDeleteKeep or cloudAccountStop, if it failed.
  ///
  /// In en, this message translates to:
  /// **'That didn’t work, so the account still closes. Check your connection and try again.'**
  String get cloudDeleteKeepFailed;

  /// Message after the button cloudDeleteKeep or cloudAccountStop, if this device is signed out already.
  ///
  /// In en, this message translates to:
  /// **'It was probably too late. Sign in again to take the account back.'**
  String get cloudDeleteKeepLate;

  /// Note above the logins, at the start of the page with all entries. cloudAccountAskedOn or cloudAccountAskedHere comes after it.
  ///
  /// In en, this message translates to:
  /// **'Your AuthPass Cloud account closes on {date}, with its vaults and mail addresses.'**
  String cloudDeleteNotice(String date);

  /// Page after signing in to an account which was deleted: title.
  ///
  /// In en, this message translates to:
  /// **'This account is deleted'**
  String get cloudBackTitle;

  /// Page after signing in to an account which was deleted: title, above cloudBackGone.
  ///
  /// In en, this message translates to:
  /// **'Something changed meanwhile'**
  String get cloudBackGoneTitle;

  /// Page after signing in to an account which was deleted: below the title. The date is for example “Sun, Jan 3”.
  ///
  /// In en, this message translates to:
  /// **'On {date} it is erased. Before that day you can have it back.'**
  String cloudBackText(String date);

  /// Page after signing in to an account which was deleted: what is still in the account.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 vault} other{{count} vaults}}'**
  String cloudBackVaults(int count);

  /// Page after signing in to an account which was deleted: main button.
  ///
  /// In en, this message translates to:
  /// **'Take it back'**
  String get cloudBackTake;

  /// Page after signing in to an account which was deleted: button which closes the page.
  ///
  /// In en, this message translates to:
  /// **'Leave it deleted'**
  String get cloudBackLeave;

  /// Page after signing in to an account which was deleted: button for somebody who doesn’t want to wait. Asks with cloudBackEraseTitle.
  ///
  /// In en, this message translates to:
  /// **'Erase it now'**
  String get cloudBackErase;

  /// Title of a question after the button cloudBackErase.
  ///
  /// In en, this message translates to:
  /// **'Erase the account for good?'**
  String get cloudBackEraseTitle;

  /// Below cloudBackEraseTitle.
  ///
  /// In en, this message translates to:
  /// **'Nobody can bring back its vaults and mail addresses then.'**
  String get cloudBackEraseText;

  /// Title of the page after cloudBackErase.
  ///
  /// In en, this message translates to:
  /// **'The account is erased'**
  String get cloudBackErased;

  /// Below cloudBackErased.
  ///
  /// In en, this message translates to:
  /// **'You can start again with the same address.'**
  String get cloudBackErasedText;

  /// Button below cloudBackErasedText and cloudBackGone. Leads to signing in.
  ///
  /// In en, this message translates to:
  /// **'Start again'**
  String get cloudBackStart;

  /// Page after signing in to an account which was deleted: text in place of cloudBackText, if a button didn’t work because something changed meanwhile.
  ///
  /// In en, this message translates to:
  /// **'This account isn’t deleted any more, or it was erased already. Sign in again to see which.'**
  String get cloudBackGone;

  /// Title of a page while the vault is being saved in another place.
  ///
  /// In en, this message translates to:
  /// **'Your vault is on its way'**
  String get placeSaving;

  /// Below the title placeSaving. It goes on in AuthPass, not if AuthPass is closed.
  ///
  /// In en, this message translates to:
  /// **'You can leave this page. Saving goes on.'**
  String get placeSavingLead;

  /// Title of a page after signing in to AuthPass Cloud to save a new vault there, if the account already has one. The placeholder is how many are shown below.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{There is already a vault here} other{There are already vaults here}}'**
  String placeExistsTitle(int count);

  /// Below the title placeExistsTitle. After it come the names of the vaults.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{email} has a vault in AuthPass Cloud.} other{{email} has these vaults in AuthPass Cloud.}}'**
  String placeExistsLead(int count, String email);

  /// Like placeExistsLead, if AuthPass could not find out the email address.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Your account has a vault in AuthPass Cloud.} other{Your account has these vaults in AuthPass Cloud.}}'**
  String placeExistsLeadUnknown(int count);

  /// Button on the page placeExistsTitle, below the name of the only vault. Opens it instead of saving the new one.
  ///
  /// In en, this message translates to:
  /// **'Open that vault'**
  String get placeExistsOpen;

  /// Button on the page placeExistsTitle. Saves the new vault next to those which are there.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Keep both} other{Save the new one, too}}'**
  String placeExistsKeep(int count);

  /// At the end of the page placeExistsTitle. The placeholder device is "phone" or "other", which is a computer.
  ///
  /// In en, this message translates to:
  /// **'{device, select, phone{If you open a vault from there, the new one stays only on this phone.} other{If you open a vault from there, the new one stays only on this computer.}}'**
  String placeExistsStays(String device);

  /// At the end of the page placeExistsTitle, if there is a vault with the same name. It is about the button placeExistsKeep.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{If you keep both, the new one is called “{name}”.} other{If you save the new one, too, it is called “{name}”.}}'**
  String placeExistsNewName(int count, String name);

  /// Appears at the bottom if somebody left the page placeSaving, and there is a question before the vault can be saved. Next to it is the button placeShow, which opens the page placeExistsTitle.
  ///
  /// In en, this message translates to:
  /// **'There is already a vault in AuthPass Cloud. Your new one isn’t saved there yet.'**
  String get placeExistsMessage;

  /// Appears at the bottom if saving failed after somebody left the page placeSaving. Next to it is the button placeShow.
  ///
  /// In en, this message translates to:
  /// **'Your vault couldn’t be saved in a second place. It is still here, and nothing is lost.'**
  String get placeFailedMessage;

  /// Button next to placeFailedMessage or placeSavedTitle. Opens the page which says what happened to the vault and what to do next.
  ///
  /// In en, this message translates to:
  /// **'Show'**
  String get placeShow;

  /// Title of the page placeSaving, if saving failed.
  ///
  /// In en, this message translates to:
  /// **'That didn’t work'**
  String get placeFailedTitle;

  /// Below the title placeFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'Your vault is still here, and nothing is lost. Check your connection and try again.'**
  String get placeFailedText;

  /// Button on the page placeFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get placeTryAgain;

  /// Title of a page after saving the vault there. The placeholder is the name of a cloud storage.
  ///
  /// In en, this message translates to:
  /// **'Your vault is in {place}, too'**
  String placeSavedTitle(String place);

  /// Below the title placeSavedTitle, for AuthPass Cloud. The placeholder is the text of a button, setupOpen.
  ///
  /// In en, this message translates to:
  /// **'On a new device, install AuthPass, choose “{open}” and sign in with your email address. After that you need your master password.'**
  String placeSavedCloud(String open);

  /// Below the title placeSavedTitle, for other storages. The placeholder is the text of a button, setupOpen.
  ///
  /// In en, this message translates to:
  /// **'On a new device, install AuthPass, choose “{open}” and sign in there. After that you need your master password.'**
  String placeSavedOther(String open);

  /// Title of a page after the last important step for a new vault. The logo of AuthPass, a key in three parts, is next to it.
  ///
  /// In en, this message translates to:
  /// **'Your key is complete'**
  String get placeCompleteTitle;

  /// Below the title placeCompleteTitle. The placeholder is the name of a cloud storage.
  ///
  /// In en, this message translates to:
  /// **'You know your master password, your first login is saved, and the vault is in {place}, too.'**
  String placeCompleteLead(String place);

  /// After saving a vault in a cloud, in bold. It goes on with placeOldText. The placeholder device is "phone" or "other", which is a computer.
  ///
  /// In en, this message translates to:
  /// **'{device, select, phone{There is an old copy on this phone.} other{There is an old copy on this computer.}}'**
  String placeOldTitle(String device);

  /// After placeOldTitle.
  ///
  /// In en, this message translates to:
  /// **'AuthPass doesn’t use it any more, so later changes are not in it.'**
  String get placeOldText;

  /// Button below placeOldText.
  ///
  /// In en, this message translates to:
  /// **'Delete the old copy'**
  String get placeOldRemove;

  /// After the button placeOldRemove.
  ///
  /// In en, this message translates to:
  /// **'The old copy is deleted.'**
  String get placeOldRemoved;

  /// After the button placeOldRemove, if it didn’t work. The placeholder is the name of a cloud storage.
  ///
  /// In en, this message translates to:
  /// **'AuthPass couldn’t check that the vault in {place} is complete, so the old copy is still there.'**
  String placeOldFailed(String place);

  /// Main button on the pages placeSavedTitle and autofillTryTitle. Leaves the page.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get placeDone;

  /// Title of a page with a sheet to write the master password on.
  ///
  /// In en, this message translates to:
  /// **'For your drawer at home'**
  String get paperTitle;

  /// Below the title paperTitle. "This" is what is shown below, for example the name of the vault.
  ///
  /// In en, this message translates to:
  /// **'Write this on any piece of paper, with your master password. It is your way back if you ever forget the password.'**
  String get paperLead;

  /// Below the title paperTitle after printing the sheet, instead of paperLead.
  ///
  /// In en, this message translates to:
  /// **'Now write your master password on the sheet with a pen. AuthPass doesn’t print it.'**
  String get paperPrintedLead;

  /// Heading on the sheet of paper.
  ///
  /// In en, this message translates to:
  /// **'My AuthPass vault'**
  String get paperHeading;

  /// On the sheet of paper, above the name of the vault.
  ///
  /// In en, this message translates to:
  /// **'Vault'**
  String get paperVault;

  /// On the sheet of paper, above the name of the cloud storage or a line to write on.
  ///
  /// In en, this message translates to:
  /// **'Where it is'**
  String get paperWhere;

  /// On the sheet of paper, above a line to write on. About the account of the cloud storage, if AuthPass doesn’t know its name.
  ///
  /// In en, this message translates to:
  /// **'Account, and how to get into it'**
  String get paperAccount;

  /// On the sheet of paper, above lines to write on.
  ///
  /// In en, this message translates to:
  /// **'Master password'**
  String get paperPassword;

  /// Title of a page some days after creating a vault, which opened with a fingerprint
  ///
  /// In en, this message translates to:
  /// **'Do you still know your master password?'**
  String get practiseTitle;

  /// Explains why AuthPass asks for the master password although it doesn't need it
  ///
  /// In en, this message translates to:
  /// **'Typing it now and then is how it sticks. Your vault is open already, so nothing can go wrong.'**
  String get practiseLead;

  /// Button which checks the master password somebody typed from memory
  ///
  /// In en, this message translates to:
  /// **'Check it'**
  String get practiseCheck;

  /// Button which skips typing the master password. AuthPass asks again tomorrow
  ///
  /// In en, this message translates to:
  /// **'Not today'**
  String get practiseLater;

  /// Button which leads to choosing a new master password
  ///
  /// In en, this message translates to:
  /// **'I don’t know it any more'**
  String get practiseForgot;

  /// Button which stops asking for the master password from time to time
  ///
  /// In en, this message translates to:
  /// **'Don’t ask again'**
  String get practiseStop;

  /// The master password which was typed from memory is wrong
  ///
  /// In en, this message translates to:
  /// **'That isn’t it. Try again, or choose a new one below while your vault is open.'**
  String get practiseWrong;

  /// The master password which was typed from memory is wrong. Somebody told AuthPass before that it is on a sheet of paper
  ///
  /// In en, this message translates to:
  /// **'That isn’t it. You also have it on paper.'**
  String get practiseWrongPaper;

  /// Message after typing the master password from memory
  ///
  /// In en, this message translates to:
  /// **'{days, plural, =1{Right. AuthPass asks again tomorrow.} other{Right. AuthPass asks again in {days} days.}}'**
  String practiseRight(int days);

  /// Message after typing the master password from memory
  ///
  /// In en, this message translates to:
  /// **'Right. AuthPass asks again in a week.'**
  String get practiseRightWeek;

  /// Message after typing the master password from memory
  ///
  /// In en, this message translates to:
  /// **'Right. AuthPass asks again in a month.'**
  String get practiseRightMonth;

  /// Message after choosing not to be asked for the master password any more. “Getting set up” is setupPageTitle
  ///
  /// In en, this message translates to:
  /// **'You can turn this on again in the settings, under “Getting set up”.'**
  String get practiseStopped;

  /// Name of a setting: AuthPass asks for the master password from time to time, so that nobody forgets it
  ///
  /// In en, this message translates to:
  /// **'In your head'**
  String get practisePart;

  /// The setting practisePart is off
  ///
  /// In en, this message translates to:
  /// **'AuthPass doesn’t ask for your master password.'**
  String get practiseNever;

  /// The setting practisePart is on, and it is time to ask
  ///
  /// In en, this message translates to:
  /// **'AuthPass asks for your master password the next time you open the vault.'**
  String get practiseSoon;

  /// The setting practisePart is on
  ///
  /// In en, this message translates to:
  /// **'AuthPass asks for your master password again after {date}.'**
  String practiseNext(String date);

  /// At the end of the sheet of paper. The placeholder is the text of a button, setupOpen.
  ///
  /// In en, this message translates to:
  /// **'How to open it: install AuthPass and choose “{open}”.'**
  String paperHowTo(String open);

  /// Second button on the page paperTitle, below paperByHand. "It" is the sheet of paper.
  ///
  /// In en, this message translates to:
  /// **'Print it instead'**
  String get paperPrint;

  /// Below the button paperPrint on a phone. “Print” is the text which the phone uses for it.
  ///
  /// In en, this message translates to:
  /// **'To print, choose “Print” in the list which opens, or send the sheet to a computer.'**
  String get paperPrintHint;

  /// Main button on the page paperTitle, for who copied the sheet by hand.
  ///
  /// In en, this message translates to:
  /// **'I wrote it down'**
  String get paperByHand;

  /// Main button on the page paperTitle after printing the sheet. "It" is the sheet of paper.
  ///
  /// In en, this message translates to:
  /// **'The password is on it'**
  String get paperFilledIn;

  /// Button on the page paperTitle after printing the sheet.
  ///
  /// In en, this message translates to:
  /// **'Print again'**
  String get paperPrintAgain;

  /// Error below the sheet on the page paperTitle.
  ///
  /// In en, this message translates to:
  /// **'The sheet couldn’t be printed. You can copy it by hand.'**
  String get paperFailed;

  /// Title of a dialog after changing the master password.
  ///
  /// In en, this message translates to:
  /// **'The old password still exists'**
  String get oldPasswordTitle;

  /// In the dialog oldPasswordTitle, if somebody has the old password on paper.
  ///
  /// In en, this message translates to:
  /// **'It is still on paper at home. Replace it with the new one.'**
  String get oldPasswordPaper;

  /// In the dialog oldPasswordTitle, if somebody saved a copy of the vault or has the old password on paper.
  ///
  /// In en, this message translates to:
  /// **'Copies of the vault from before still open with the old password.'**
  String get oldPasswordCopies;

  /// Button below setupPlaceText.
  ///
  /// In en, this message translates to:
  /// **'Choose a place'**
  String get setupPlaceAction;

  /// In the empty list of entries, while the suggestion to add the first one is beside it.
  ///
  /// In en, this message translates to:
  /// **'Your logins will be here.'**
  String get emptyVaultLogins;

  /// Label of the field for the name of a new vault.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get createVaultName;

  /// Label of the second password field when creating a vault. "It" is the master password from the field above.
  ///
  /// In en, this message translates to:
  /// **'Repeat it'**
  String get createVaultRepeat;

  /// Read by screen readers instead of createVaultRepeat.
  ///
  /// In en, this message translates to:
  /// **'Repeat the master password'**
  String get createVaultRepeatSemantics;

  /// Below createVaultRepeat.
  ///
  /// In en, this message translates to:
  /// **'The two passwords are not the same.'**
  String get createVaultMismatch;

  /// Button which creates the vault.
  ///
  /// In en, this message translates to:
  /// **'Create vault'**
  String get createVaultAction;

  /// Label of the field for the password which opens a vault.
  ///
  /// In en, this message translates to:
  /// **'Master password'**
  String get masterPasswordLabel;

  /// Next to the strength bars while the password field is empty. A recommendation.
  ///
  /// In en, this message translates to:
  /// **'At least 12 characters'**
  String get passwordStrengthHint;

  /// Strength of a password, lowest of four.
  ///
  /// In en, this message translates to:
  /// **'Weak'**
  String get passwordStrengthWeak;

  /// Strength of a password, second of four.
  ///
  /// In en, this message translates to:
  /// **'Fair'**
  String get passwordStrengthFair;

  /// Strength of a password, third of four.
  ///
  /// In en, this message translates to:
  /// **'Good'**
  String get passwordStrengthGood;

  /// Strength of a password, highest of four.
  ///
  /// In en, this message translates to:
  /// **'Strong'**
  String get passwordStrengthStrong;

  /// Title of a question before creating a vault with a weak master password.
  ///
  /// In en, this message translates to:
  /// **'Use a weak password?'**
  String get weakPasswordTitle;

  /// Text of the question with the title weakPasswordTitle.
  ///
  /// In en, this message translates to:
  /// **'Somebody who gets hold of your vault could guess it. Several random words are stronger, and easy to remember.'**
  String get weakPasswordBody;

  /// Answer to weakPasswordTitle: goes back to the password field.
  ///
  /// In en, this message translates to:
  /// **'Choose another'**
  String get weakPasswordChange;

  /// Answer to weakPasswordTitle: creates the vault with the weak password.
  ///
  /// In en, this message translates to:
  /// **'Use it anyway'**
  String get weakPasswordUse;

  /// Button which opens a vault with the password, or unlocks the app.
  ///
  /// In en, this message translates to:
  /// **'Unlock'**
  String get unlockVaultAction;

  /// Below the password field after a wrong master password.
  ///
  /// In en, this message translates to:
  /// **'That is not the right password. Nothing was cleared, check it and try again.'**
  String get unlockWrongPassword;

  /// Like unlockWrongPassword, if a key file was chosen too.
  ///
  /// In en, this message translates to:
  /// **'The password or the key file is not right. Nothing was cleared, check both and try again.'**
  String get unlockWrongPasswordOrKeyFile;

  /// After unlockWrongPassword, if the current version of a vault from a cloud storage couldn’t be loaded.
  ///
  /// In en, this message translates to:
  /// **'This is the copy on this device. If you changed the master password somewhere else, the copy still has the old one.'**
  String get unlockCopyPassword;

  /// Button below unlockCopyPassword, if somebody is signed out of the cloud storage. Loads the current version of the vault, which has the new master password.
  ///
  /// In en, this message translates to:
  /// **'Sign in to {storage}'**
  String unlockCopySignIn(String storage);

  /// Tooltip of the vault's name on the unlock screen. Leads back to the list of vaults.
  ///
  /// In en, this message translates to:
  /// **'Choose another vault'**
  String get unlockOtherVault;

  /// Label on the unlock screen. A key file is an optional second secret next to the master password.
  ///
  /// In en, this message translates to:
  /// **'Key file'**
  String get keyFileLabel;

  /// Below keyFileLabel if no key file was chosen.
  ///
  /// In en, this message translates to:
  /// **'None, tap to add'**
  String get keyFileNone;

  /// Tooltip of a button next to the chosen key file. Does not delete the file.
  ///
  /// In en, this message translates to:
  /// **'Remove the key file'**
  String get keyFileRemove;

  /// Title of the screen after creating a vault. "It" is the master password.
  ///
  /// In en, this message translates to:
  /// **'Type it less often'**
  String get quickUnlockTitle;

  /// Switch on the unlock screen, and button after creating a vault. On phones and tablets.
  ///
  /// In en, this message translates to:
  /// **'Unlock with fingerprint or face'**
  String get quickUnlockBiometric;

  /// Like quickUnlockBiometric, on a Mac.
  ///
  /// In en, this message translates to:
  /// **'Unlock with Touch ID'**
  String get quickUnlockTouchId;

  /// Like quickUnlockBiometric, on Linux and Windows.
  ///
  /// In en, this message translates to:
  /// **'Unlock without the master password'**
  String get quickUnlockComputer;

  /// Below the title quickUnlockTitle on the screen after creating a vault, above the button quickUnlockBiometric or quickUnlockTouchId.
  ///
  /// In en, this message translates to:
  /// **'Your master password still works.'**
  String get quickUnlockHint;

  /// Like quickUnlockHint, on Linux and Windows, above the button quickUnlockComputer. "It" is the master password, which the key store of the computer keeps.
  ///
  /// In en, this message translates to:
  /// **'This computer keeps it safe. Your master password still works.'**
  String get quickUnlockComputerHint;

  /// Button after creating a vault: keeps asking for the master password.
  ///
  /// In en, this message translates to:
  /// **'Not now'**
  String get quickUnlockNotNow;

  /// Title of the screen which is shown while the app is locked.
  ///
  /// In en, this message translates to:
  /// **'AuthPass is locked'**
  String get lockedTitle;

  /// In the window of Windows Hello, below the name of the account, before AuthPass signs in with a passkey.
  ///
  /// In en, this message translates to:
  /// **'Sign in to {site}'**
  String windowsPasskeySignIn(String site);

  /// In the window of Windows Hello, below the name of the account, before AuthPass creates a passkey.
  ///
  /// In en, this message translates to:
  /// **'Create a passkey for {site}'**
  String windowsPasskeyCreate(String site);

  /// In a bar above AuthPass, when a website or app asks for a passkey through Windows but no vault is open. A cancel button follows.
  ///
  /// In en, this message translates to:
  /// **'{site} asks for a passkey. Open your vault to continue.'**
  String windowsPasskeyOpen(String site);

  /// While Windows Hello asks for the PIN, the face or the fingerprint.
  ///
  /// In en, this message translates to:
  /// **'Waiting for Windows Hello …'**
  String get windowsPasskeyWait;

  /// Above the list of passkeys or vaults, after Windows Hello failed.
  ///
  /// In en, this message translates to:
  /// **'Windows Hello couldn’t check who you are. Try again.'**
  String get windowsPasskeyCheckFailed;

  /// At the top of the page about passkeys on Windows.
  ///
  /// In en, this message translates to:
  /// **'Use the passkeys from your vaults in browsers and apps, and save new ones in AuthPass.'**
  String get windowsPasskeysAbout;

  /// Status on the page about passkeys on Windows. A button to turn it on follows.
  ///
  /// In en, this message translates to:
  /// **'Windows doesn’t use passkeys from AuthPass.'**
  String get windowsPasskeysOff;

  /// Status on the page about passkeys on Windows, after AuthPass has registered. A button which opens the settings of Windows follows.
  ///
  /// In en, this message translates to:
  /// **'One step is left: turn on AuthPass in the settings of Windows.'**
  String get windowsPasskeysWaiting;

  /// Status on the page about passkeys on Windows.
  ///
  /// In en, this message translates to:
  /// **'Windows can sign in with passkeys from your vaults and save new ones.'**
  String get windowsPasskeysOn;

  /// Status on the page about passkeys on Windows, if it couldn’t be read.
  ///
  /// In en, this message translates to:
  /// **'Windows doesn’t say whether it uses passkeys from AuthPass.'**
  String get windowsPasskeysUnknown;

  /// On the page about passkeys on Windows. The page of a vault has a switch for AutoFill.
  ///
  /// In en, this message translates to:
  /// **'Windows keeps a list of the websites and account names of your passkeys, so it can offer them while your vaults are locked. Other programs on this computer can read it. It never contains the passkeys themselves. You can leave out a vault on its page.'**
  String get windowsPasskeysList;

  /// Message after turning on passkeys on Windows failed.
  ///
  /// In en, this message translates to:
  /// **'Windows didn’t accept AuthPass for passkeys. Install the latest updates of Windows and try again.'**
  String get windowsPasskeysRefused;

  /// Button which opens the page about passkeys in the settings of Windows.
  ///
  /// In en, this message translates to:
  /// **'Open Windows settings'**
  String get windowsPasskeysSettings;

  /// Below the switch for AutoFill on the page of a vault, on Windows.
  ///
  /// In en, this message translates to:
  /// **'Windows can offer the passkeys of this vault and save new ones in it.'**
  String get windowsPasskeysVault;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) => <String>[
    'ar',
    'de',
    'en',
    'es',
    'et',
    'fi',
    'fr',
    'he',
    'id',
    'it',
    'lt',
    'nl',
    'pa',
    'pl',
    'pt',
    'ru',
    'si',
    'sk',
    'tr',
    'uk',
    'zh',
  ].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when language+country codes are specified.
  switch (locale.languageCode) {
    case 'pt':
      {
        switch (locale.countryCode) {
          case 'BR':
            return AppLocalizationsPtBr();
        }
        break;
      }
    case 'zh':
      {
        switch (locale.countryCode) {
          case 'TW':
            return AppLocalizationsZhTw();
        }
        break;
      }
  }

  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'ar':
      return AppLocalizationsAr();
    case 'de':
      return AppLocalizationsDe();
    case 'en':
      return AppLocalizationsEn();
    case 'es':
      return AppLocalizationsEs();
    case 'et':
      return AppLocalizationsEt();
    case 'fi':
      return AppLocalizationsFi();
    case 'fr':
      return AppLocalizationsFr();
    case 'he':
      return AppLocalizationsHe();
    case 'id':
      return AppLocalizationsId();
    case 'it':
      return AppLocalizationsIt();
    case 'lt':
      return AppLocalizationsLt();
    case 'nl':
      return AppLocalizationsNl();
    case 'pa':
      return AppLocalizationsPa();
    case 'pl':
      return AppLocalizationsPl();
    case 'pt':
      return AppLocalizationsPt();
    case 'ru':
      return AppLocalizationsRu();
    case 'si':
      return AppLocalizationsSi();
    case 'sk':
      return AppLocalizationsSk();
    case 'tr':
      return AppLocalizationsTr();
    case 'uk':
      return AppLocalizationsUk();
    case 'zh':
      return AppLocalizationsZh();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
