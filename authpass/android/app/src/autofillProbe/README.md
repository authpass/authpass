# A54 background engine experiment

This development-only provider answers every request with no dataset.
It replaces the normal service in the test APK. Use an isolated test
install and a synthetic vault. The [plan](../../../../../docs/autofill/android-popup-plan.md)
records the initial measurements and limitations.

From the Flutter app directory, build with

```sh
flutter build apk --debug --flavor playstoredev -t lib/env/development.dart \
  --dart-define=AUTOFILL_ENGINE_PROBE=true
```

Check that `design.codeux.authpass.dev.debug` is unused before installing.
Save the original Android provider and Chrome autofill choice. Select
**AuthPass Engine Probe** as the preferred service. For Chrome, choose
the other service in Chrome's autofill settings and restart the browser.

1. Open a disposable vault in the launcher. Monitor only the probe tag
   with `adb logcat -v raw -s AuthPassPing:I`. Check for a single launcher
   attachment and a ready event with an open vault.
2. Switch to a local Chrome login page or a native form in the test
   package `app.a54fixture.one`. Other clients are ignored. Keep AuthPass
   in the background. Focus the username on a fresh page or activity for
   each trial. Restarting the entire target task can foreground AuthPass.
3. Pair starts and results by process, generation and sequence. A paused
   reply requires an echoed sequence number and the original owner still
   reporting an open vault. Times are in microseconds, measured from
   service entry. The 300 ms limit classifies late replies as timeouts
   even if the main thread runs the timer late.
4. Repeat with the vault closed, the app process gone, after relaunch and
   after screen off. Expect closed or absent when no session is available.
   The probe deliberately measures long idle periods without applying the
   proposed product expiry. It grants no access to credentials.
5. Close the synthetic pages, restore the provider settings and remove
   only the disposable installs. Verify the original configuration.
