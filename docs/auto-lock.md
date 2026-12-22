# Main app auto-lock

## Try it on macOS

From `authpass/`, run `flutter run -d macos -t lib/env/development.dart`.
Open Preferences with Command-comma and choose **Lock AuthPass after
inactivity**. The development app stores this choice in its own AppData.
Ordinary release builds also use the shared timer. The Android popup
experiment and engine probe stay separate.

1. Select one minute and open a disposable vault. Type at 45 seconds,
   switch apps, and return before another minute elapses. Return again
   after the deadline and check that the previous contents never flash.
2. Repeat with unsaved edits in one of two vaults. Verify both, interrupt
   the second prompt with another lock, and confirm the first prompt returns.
   Check that the edits survive. Try the application menu and global search
   hotkey while locked.
3. Select Never. Verify that normal app switches leave the vault open.
   Try Control-Command-Q and fast user switching separately. Unlocking
   macOS must not unlock an AuthPass session that received a lock signal.
4. With Never selected, put a test Mac to sleep briefly. On wake expect a
   lock even if less than a minute elapsed. Check the message matches the
   first lock event. Manually locking must not display an inactivity notice.
5. After an idle lock, verify that **Change timeout** appears only after
   unlocking. Check with and without Quick Unlock and with pending changes.
6. With a disposable vault, type a new title and a password, hide the
   password and lock before saving. Wait for the encrypted recovery message,
   quit and restart. Verify the edits are still pending. Save, reopen the
   original, and confirm the next launch has no recovery prompt.

The [desktop integration test](../authpass/integration_test/desktop_auto_lock_test.dart)
uses a synthetic database and a separate test namespace. It waits a real
minute. Run it with `flutter test -d windows integration_test/desktop_auto_lock_test.dart`
or substitute `macos` on a Mac. It exercises inactivity and recovery without
locking or suspending the host.

On the [Windows VM](../authpass/_tools/windows/vm/README.md), pass
`--scenario "$PWD/authpass/_tools/windows/vm/auto-lock.ps1"` with a public
revision. The scenario runs the test in separate lock and restore processes,
checks the KDBX header between launches and runs the policy and recovery tests.
With **Never** selected, it also sends session lock/unlock, remote
disconnect/reconnect and power messages to its own Win32 window. It checks
the lock reason, release of the vault, the native cover during suspend
and a wake without a preceding suspend message.

For a real lock on a dedicated Windows desktop, set
`$env:AUTHPASS_TEST_RECOVERY_PHASE = 'workstation'` in PowerShell, run the
desktop integration test and press Win+L within 20 seconds of **Ready for
Windows workstation lock**. This mode waits for Windows to lock while an
edit is pending and inactivity is disabled. Run the test again with the
phase set to `restore` after signing back in. Remove the environment
variable afterwards. Never lock a shared test desktop during another job.

## Previous work

The open request [#14](https://github.com/authpass/authpass/issues/14) covers
all platforms. Android [#261](https://github.com/authpass/authpass/issues/261)
was closed as a duplicate. [#277](https://github.com/authpass/authpass/pull/277)
proposed closing files 30 seconds after pause and was closed unmerged.
The [split-screen report](https://github.com/authpass/authpass/issues/401)
and [#451](https://github.com/authpass/authpass/pull/451) give a regression
case for resizing a window while a vault is open.

[#532](https://github.com/authpass/authpass/pull/532) separates autofill reuse
from inactivity. [#537](https://github.com/authpass/authpass/pull/537) implements
the [Android preview](autofill/android-popup-plan.md#configurable-android-preview).
[#546](https://github.com/authpass/authpass/pull/546) builds on it and changes
the suggestion UI. This project targets only the main app.

## Shared behavior

The [Dart policy](../authpass/lib/bloc/auto_lock.dart) has two parts. The
Android preview uses the vault transitions and keeps its native timer.
The [Flutter host](../authpass/lib/ui/widgets/app_auto_lock.dart) runs on
Android, iOS, macOS, Windows, Linux and web. macOS adds a
[sleep-inclusive clock](https://developer.apple.com/documentation/driverkit/mach_continuous_time)
and a [native shield](../authpass/macos/Runner/MainFlutterWindow.swift).
The [Windows runner](../authpass/windows/runner/window_auto_lock.cpp) also
shields the Flutter view while handling session and power events.

- Use **5 minutes** by default. Offer 1, 5, 15, 30 minutes and Never.
  Never disables idle expiry only. Manual lock, detected system lock,
  sleep and user switching still apply. Keep Android's existing Immediate
  option and its document picker exception local to the preview.
- Start on the first vault open. During a password prompt, start on the
  first deliberate input even if there are no open vaults. Count taps,
  clicks, active scrolling, keystrokes and user edits
  through the software keyboard. Pass no text or field identifiers.
  Ignore hover, rebuilds, programmatic edits, saves, focus changes, additional
  open-file notifications and activity in other apps or autofill sessions.
- On hosts without a native clock, combine a stopwatch with wall time.
  Suspension can pause the stopwatch. A forward clock change can lock
  early. A clock rollback during suspension can hide time asleep.
  Check the deadline before accepting input, on visibility changes and before
  resuming verification. Time away counts. Discard input at or after expiry.
  [Flutter lifecycle callbacks](https://api.flutter.dev/flutter/dart-ui/AppLifecycleState.html)
  can be skipped. A timer alone cannot guarantee locking during suspension.
- On lock, block input, invalidate pending opens and clear credential prompts.
  With no open vault, keep the cleared prompt. Normally close clean vaults
  with Quick Unlock intact. Consult [KdbxBloc.preserveOnLock](../authpass/lib/bloc/kdbx_bloc.dart)
  synchronously before closing. Let queued and active saves, including
  Save As, finish under the cover. Close normally if everything was saved.
- Verify every vault with its master credentials before restoring the
  session. A second lock discards partial verification. An OS unlock alone
  gives no access.

## Encrypted recovery

[VaultRecovery](../authpass/lib/bloc/kdbx/vault_recovery.dart) captures
unsaved vault data and pending entry and group edits. The entry baseline,
staged field changes, hidden password edits and pending icon travel inside
an encrypted KDBX copy with the original credentials. An isolated copy also
holds the accepted source revision for conflict checks. Creating it leaves
the original untouched and never updates the autofill mirror.

Only vaults with outstanding changes get persistent copies. Native builds
use a temporary file and rename in app data. Web uses namespaced browser
storage, subject to quota and clearing. Clean peers participate in the
current unlock using encrypted bytes in memory. AuthPass checks decryption,
reads persisted bytes back and rechecks the live vaults and editors before
closing them and removing their routes. In-flight network operations can
retain references until they finish. Releasing references cannot guarantee
immediate erasure of managed memory.

On restart AuthPass checks the saved recovery records and recent vault IDs.
Recovery records survive clearing recents or browsing to the same file with
a new ID. **Recover later** leaves the copy in place for the next launch.
At startup this can skip one unavailable vault and continue with the rest.
During a live lock the whole session must be verified or deferred together.
Recovery requires the original
password and any key file. The editor reopens with its pending fields, and
the first save checks the current source for conflicts. A successful save
with no pending edits or an explicit discard of the last form-only change
retires the matching copy. Clearing site or application data can prevent
recovery.

If a save stalls, an edited modal prompt cannot be rebuilt, an editor
changes during capture or storage fails, keep the live editor hidden behind
master credential verification. The lock screen warns the user to unlock
and save before quitting. Termination before verification of the copy, or
while relying on this fallback, can lose in-memory work. This mechanism
protects edits at lock time. It does not continuously journal edits.

## Platform assessment

The portable implementation checks inactivity on lifecycle changes and
first input, and covers the Flutter UI while hidden. It cannot guarantee
an OS lock signal, an immediate lock during suspension or a private first
native frame. macOS and Windows send native events to this shared host.
The Android experiment has its own integration. Remaining work by platform
is listed below.

| Target | System lock and sleep | Visibility, return and privacy |
| --- | --- | --- |
| Android | Keep the preview's [screen-off signal](https://developer.android.com/reference/android/content/Intent#ACTION_SCREEN_OFF), which also fires on becoming non-interactive. It is stricter than waiting for keyguard. [elapsedRealtime](https://developer.android.com/reference/android/os/SystemClock#elapsedRealtime()) includes deep sleep. | Keep [LauncherLock](../authpass/android/app/src/autofillPopup/java/design/codeux/authpass/LauncherLock.kt) as sole authority. Preserve the native cover until the matching Flutter frame, the picker path and the existing screenshot setting. Test Home, split screen and screen off separately. |
| iOS | Treat [protected data becoming unavailable](https://developer.apple.com/documentation/uikit/uiapplication/protecteddatawillbecomeunavailablenotification) as a lock signal. It concerns file protection and cannot prove that every lock was observed while suspended. Recheck elapsed time on activation. | [Temporary interruptions](https://developer.apple.com/documentation/uikit/preparing-your-ui-to-run-in-the-background) include system panels. Avoid locking on every inactive transition. The existing [optional snapshot cover](../authpass/ios/Runner/SecureWindowChannel.swift) comes off at foreground entry. Add a separate return barrier before relying on it for expired sessions. Test Face ID, the picker and [switcher snapshots](https://github.com/authpass/authpass/issues/466). |
| macOS | [Session resignation](https://developer.apple.com/documentation/appkit/nsworkspace/sessiondidresignactivenotification) triggers a lock on user switching. Ordinary screen lock detection uses the undocumented distributed notification `com.apple.screenIsLocked` and is best effort. [Workspace sleep](https://developer.apple.com/documentation/appkit/nsworkspace/willsleepnotification) locks immediately and covers the window until wake. A wake without an observed sleep also locks. | Activation rechecks the deadline. The runner waits for a Flutter frame acknowledgement for the latest event. Verify first-frame privacy, Mission Control thumbnails, fast user switching and accessibility before release. |
| Windows | [Session notifications](https://learn.microsoft.com/en-us/windows/win32/termserv/wm-wtssession-change) lock on workstation lock and console or remote disconnect. If [registration](https://learn.microsoft.com/en-us/windows/win32/api/wtsapi32/nf-wtsapi32-wtsregistersessionnotification) fails at startup, detection is unavailable until a retry on activation succeeds. [Power broadcasts](https://learn.microsoft.com/en-us/windows/win32/power/wm-powerbroadcast) lock on suspend or [automatic resume](https://learn.microsoft.com/en-us/windows/win32/power/pbt-apmresumeautomatic) after a missed suspend. | The runner covers the window and disables Flutter input until wake and the latest frame acknowledgement. Activation, reconnect and Windows unlock only recheck the deadline. Test hardware sleep, first-frame privacy, taskbar previews and remote session changes separately. |
| Linux | Where available use the current [logind session](https://www.freedesktop.org/software/systemd/man/latest/org.freedesktop.login1.html) and PrepareForSleep. LockedHint depends on the desktop reporting it. Test bus access and missing signals in packaged builds. | Keep inactivity working without logind. Verify native window covering and resume on GNOME and KDE under Wayland and X11. Compositor thumbnails need separate testing. |
| Web | There is no dependable cross-browser system lock signal. [Idle Detection](https://developer.mozilla.org/en-US/docs/Web/API/Idle_Detection_API) requires permission and has limited support. Avoid requesting it by default. | [Hidden tabs throttle timers](https://developer.mozilla.org/en-US/docs/Web/API/Page_Visibility_API). Cover the document on hide and recheck on visibility, page restore and first input. Test sleep and back-forward cache restoration. A DOM cover cannot guarantee browser thumbnail redaction. |

## Integration checks for additional hosts

- In [AuthPassApp](../authpass/lib/main.dart), keep detached autofill pickers
  out of the main session. Subscribe to the initial open-file state and later
  empty/nonempty transitions. Feed foreground changes into the timer without
  synthesizing input. Run the lock callback synchronously through credential
  invalidation and the retain-or-close decision before awaiting any UI work.
- Check that [MobileFilePicker](../authpass/lib/ui/widgets/mobile_file_picker.dart)
  discards a late selection after a lock. Test key files during verification,
  cancelled selection, system Back and switching to another app.
- Gate the [global search hotkey](../authpass/lib/ui/widgets/keyboard_handler.dart)
  before it shows the window and invokes search. The
  [platform menu](../authpass/lib/ui/widgets/platform_menu_bar.dart) can push
  Preferences from outside the covered navigator. Test both while locked,
  alongside deep links, dialogs and late save messages.

Run from `authpass/` to check the policy and save paths without a device.
Repeat the first command with `--dart-define=AUTOFILL_POPUP=true` to exercise
the preview configuration.

```sh
flutter test test/bloc/auto_lock_test.dart test/ui/widgets/app_auto_lock_test.dart test/autofill/android_autofill_test.dart test/kdbx_bloc_reload_test.dart test/kdbx_bloc_background_load_test.dart
flutter test --platform chrome test/bloc/auto_lock_test.dart test/ui/widgets/app_auto_lock_test.dart
```

## Rollout decisions

1. **Upgrades** use the five-minute default immediately. Preserve explicit
   choices. Explain an automatic lock on the lock screen, including the
   actual timeout for inactivity. Offer Preferences after unlocking.
2. **Sleep, system lock and user switching** lock immediately when detected,
   including under Never. Otherwise check elapsed time on return.
3. **Privacy** keeps screenshot and app-switcher preferences independent.
   Cover sensitive content during lock and resume checks. Ordinary desktop
   focus changes leave the window visible.
4. **Autofill** has a separate authorization policy. The Chrome demo still
   uses its own companion. When connecting it to the main app, read
   [LockActivity.autofillSession](../authpass/lib/ui/widgets/lock_activity.dart).
   A null result blocks access even if vaults remain in memory. Cancel
   pending requests and clear cached approvals on invalidation. Recheck
   the same session and intended vault before delivery. A new request may
   prompt for unlock. Checking availability never extends the idle deadline.
   Preserve the Android preview's native timer and provider reuse policy.
