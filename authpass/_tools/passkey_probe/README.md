# Android passkey probe

Throwaway prototype for step 0 of [passkeys.md](../../../docs/autofill/passkeys.md).
A credential provider whose passkeys live in a synthetic KDBX file inside the
app. Signing uses `authpass_passkey/` in a Flutter engine without a view. It
shares nothing with AuthPass and must never hold a real account.

```bash
flutter build apk --debug --target-platform android-arm64
adb -s emulator-5554 install -r build/app/outputs/flutter-apk/app-debug.apk
adb -s emulator-5554 reverse tcp:8767 tcp:8767
python3 -I web/serve.py
```

Choose **Passkey Probe** in Android's credential settings and open
`http://localhost:8767` in Chrome. The page checks each response itself and
`serve.py` prints the outcome.
