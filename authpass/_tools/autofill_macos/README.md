# macOS AutoFill prototype

A throwaway build that answers the questions under *First prototype* in
[macos.md](../../../docs/autofill/macos.md). It has its own Xcode project, uses
only the `.debug` ids, and works on a made-up vault. No release build uses it.

- `Host/`: stands in for AuthPass. Installs the vault, its key and the
  suggestions. Quits when its window closes, like AuthPass.
- `Extension/`: the AutoFill extension. Runs `autofill_module` without a window.
- `Shared/`: vault store, engine and log for both.

```bash
./build.sh -allowProvisioningUpdates   # the flag only creates the profiles
open build/derived/Build/Products/Release/AuthPassAutofillPrototype.app
```

Add `--args --install 5000 --self-test` to `open` to run the engine inside the
sandboxed host, without the extension.

For Safari, serve `login.html` as `http://localhost:8765`. The page says whether
the right password was filled. Turn **AuthPass Prototype** on in System Settings,
General, AutoFill & Passwords, then press **Publish suggestions** in the host.

Both processes write times, memory and results to the system log, never
passwords or keys:

```bash
log show --last 10m --style compact --predicate 'subsystem == "design.codeux.authpass.debug"'
```

To clean up: press **Remove everything**, turn the provider off in System
Settings, quit the app and delete `build/`.
