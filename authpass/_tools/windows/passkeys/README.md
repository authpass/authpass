# Passkeys on Windows

The package in the Microsoft Store provides passkeys to Windows 11, see
[passkeys.md](../../../../docs/autofill/passkeys.md).

- `manifest.dart` adds the entry with which Windows starts AuthPass to the
  manifest of the package. `_tools/release.sh` calls it.
- `check.ps1` tests this on Windows 11. `provider_test.cpp` checks the rules of
  `windows/runner/passkey_provider.cpp` with made-up keys. Then it installs the
  package, and `client.cpp` calls it from outside. The workflow "windows
  passkeys" runs it.

Use `check.ps1` only on a disposable machine, as it trusts a certificate made on
the spot. It has to be Windows 11, because Windows Server 2025 has the functions
but refuses with `E_NOTIMPL`.

It can't show the settings of Windows, a browser or Windows Hello. That needs
Windows 11 with a PIN and a person.
