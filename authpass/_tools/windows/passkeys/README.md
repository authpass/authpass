# Can AuthPass provide passkeys on Windows?

A probe, not a part of AuthPass. It registers as a passkey provider with
`WebAuthNPluginAddAuthenticator`, asks Windows to start it, stores a made-up
passkey name in the list for browsers and removes everything again. It never
answers a real request.

`run.ps1` does that three times: as a plain program, in an MSIX package as in the
Microsoft Store, and with a small identity package beside a normal installation.

Use it only on a disposable machine, as it trusts a certificate made on the spot.
The workflow "windows passkey probe" runs it on GitHub's Windows 11 for ARM.
Windows Server 2025 has the functions, but refuses with `E_NOTIMPL`. The workflow gets the [headers](https://github.com/microsoft/webauthn) from Microsoft (MIT).

It can't show whether the switch in the settings of Windows appears, or whether
browsers offer AuthPass. That needs Windows 11, Windows Hello and a person.
