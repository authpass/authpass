# macOS AutoFill prototype

A throwaway build that answers the questions under *First prototype* in
[macos.md](../../../docs/autofill/macos.md). It has its own Xcode project, uses
only the `.debug` ids, and works on a made-up vault. No release build uses it.

- `Host/`: stands in for AuthPass. Installs the vault, its key and the
  suggestions. Quits when its window closes, like AuthPass.
- `Extension/`: the AutoFill extension. Runs `autofill_module` without a window.
- `Shared/`: vault store, engine and log for both.

You need Xcode signed in to the AuthPass team, `flutter` on the `PATH` and the
Ruby gem `xcodeproj`. The results came from Flutter 3.50.3.

```bash
./build.sh -allowProvisioningUpdates   # the flag lets Xcode create profiles, app ids and certificates
open build/derived/Build/Products/Release/AuthPassAutofillPrototype.app
```

Add `--args --install 5000 --self-test` to `open` to run the engine inside the
sandboxed host, without the extension.

For Safari, serve the test page and open `http://localhost:8765/login.html`. It
says whether the right password was filled.

```bash
python3 -m http.server 8765 --bind 127.0.0.1
```

Turn **AuthPassAutofillPrototype** on in System Settings, General, AutoFill &
Passwords, then press **Publish suggestions** in the host.

Both processes write times, memory and results to the system log, never
passwords or keys. The extension also logs the address of every site where its
list is opened, so turn it off when you are done.

```bash
log show --last 10m --style compact --predicate 'subsystem == "design.codeux.authpass.debug"'
```

To clean up: press **Remove everything**, turn the provider off in System
Settings, quit the app and delete `build/`. A small `autofill_lock` file without
any secret stays in the app group folder.

## Do not copy into the real extension

Found in review, by reading the code. The code is left as it was tested. In
`CredentialProviderViewController.swift`:

- **Cancel** does not stop a waiting Touch ID. A touch after it still unlocks.
- **Errors** other than Touch ID ones do not end the request, so without a window
  Safari gets no answer.
- **Filling without a window** can still ask for Touch ID if the time runs out at
  that moment.
- **The timer** of the old unlock keeps running during a new one and could close
  the new vault.
- **Locking the app** makes the next request ask again, but the open vault stays
  in memory until the timer ends. A fill already waiting for Touch ID goes
  through.
- **Two requests at once** are not kept apart.
- **The 60 seconds** follow the Mac's clock, so changing the clock changes them.
- **Site addresses** must not go to the system log.
