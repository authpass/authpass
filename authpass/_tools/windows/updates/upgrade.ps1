# Run via windows-vm-test.sh --revision <commit> --scenario <this file>.
$ErrorActionPreference = 'Stop'
if ($env:USERNAME -ne 'AuthPassTest' -or !$source -or !$revision) {
    throw 'Expected a disposable AuthPass GUI source build'
}
$env:PATH = "$env:USERPROFILE\flutter\bin;C:\Program Files\Git\cmd;C:\Program Files\Git\usr\bin;$env:PATH"
$env:PUB_CACHE = "$env:USERPROFILE\pub"
$env:CI = 'true'
$env:FLUTTER_SUPPRESS_ANALYTICS = 'true'
Set-Location "$source\authpass"
function Fetch($url, $file, $digest) {
    curl.exe --fail --silent --show-error --location --retry 3 --max-time 180 -o $file $url
    if ($LASTEXITCODE -or (Get-FileHash $file).Hash -ne $digest) { throw "Bad download: $file" }
}
function Install($file, $options) {
    $proc = Start-Process $file -ArgumentList "$options /CURRENTUSER /SP- /VERYSILENT /SUPPRESSMSGBOXES /NORESTART" -PassThru
    if (!$proc.WaitForExit(120000) -or $proc.ExitCode) { throw "Setup failed for $file" }
}
Phase 'Compiling the standalone release using the development entry point'
cmd.exe /d /c "flutter build windows --release --no-pub --dart-define-from-file=windows/winsparkle.json --dart-define=AUTHPASS_VERSION=2.0.0 --dart-define=AUTHPASS_BUILD_NUMBER=9999 --dart-define=AUTHPASS_CHROME_BETA=true -t lib/env/development.dart > $work\release.log 2>&1"
if ($LASTEXITCODE) {
    Get-Content "$work\release.log" -Tail 16
    throw 'Windows release build failed'
}
Phase 'Packaging the standalone installer'
Fetch 'https://nodejs.org/dist/v22.24.0/win-x64/node.exe' "$work\node.exe" 'f691be7921d1e32d13307f3ed4ef16958d2ea36b69586c5a51043cbd220ca825'
$env:PATH = "$work;$env:PATH"
& 'C:\Program Files\Git\bin\bash.exe' _tools/windows/create_release.sh
if ($LASTEXITCODE) { throw 'Failed to stage desktop release' }
& .\_tools\windows\updates\stage.ps1
Fetch 'https://github.com/jrsoftware/issrc/releases/download/is-6_7_4/innosetup-6.7.4.exe' "$work\inno.exe" 'a549929319f9120716677c685535ca4671e4b937b5fdc87e2585f32d8eb30e8c'
Install "$work\inno.exe" "/DIR=$work\inno"
& "$work\inno\ISCC.exe" /Q /DMyAppVersion=2.0.0_9999 _tools\windows\AuthPassSetup.iss
if ($LASTEXITCODE) { throw 'Inno Setup compilation failed' }
$setup = "$source\authpass\build\_authpass\windows\setup\AuthPass-setup-2.0.0_9999.exe"
if (!(Test-Path $setup)) { throw 'Missing setup' }
Phase 'Built AuthPass-setup-2.0.0_9999.exe'

Phase 'Installing the published AuthPass 1.9.14 build 2385'
Fetch 'https://data.authpass.app/data/artifacts/AuthPass-setup-1.9.14_2385.exe' "$work\legacy.exe" '046cf754d9ae6806b14101c567c6a66874804417eefbfd751b88123b13a2fa50'
$target = "$work\Installed AuthPass"
$reg = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\{5083967D-6871-4C02-9015-ACF70795300F}_is1'
$prefs = 'HKCU:\Software\CodeUX.design\AuthPass\WinSparkle'
New-Item $prefs -Force | Out-Null
New-ItemProperty $prefs -Name CheckForUpdates -PropertyType String -Value '0' -Force | Out-Null
Install "$work\legacy.exe" "/DIR=""$target"""
function Launch($name) {
    $app = Start-Process "$target\authpass.exe" -WorkingDirectory $target -PassThru
    try {
        Start-Sleep -Seconds 10
        $app.Refresh()
        if (!$app.MainWindowHandle -or $app.HasExited) { throw "No AuthPass window: $name" }
        Capture $name
        $module = $app.Modules | Where-Object { $_.ModuleName -eq 'WinSparkle.dll' }
        if (!$module -or $module.FileName -ne "$target\WinSparkle.dll") { throw 'WinSparkle not loaded from install' }
        Phase "$name loaded WinSparkle $($module.FileVersionInfo.FileVersion) from install"
    } finally {
        if (!$app.HasExited) {
            [void]$app.CloseMainWindow()
            if (!$app.WaitForExit(10000)) { $app.Kill(); $app.WaitForExit() }
        }
    }
}
$old = Get-ItemProperty $reg
if ($old.DisplayVersion -notlike '1.9.14*' -or $old.InstallLocation.TrimEnd('\') -ne $target) {
    throw "Wrong legacy install: $($old.DisplayVersion) $($old.InstallLocation)"
}
Launch before
$vault = "$env:USERPROFILE\Documents\$job.kdbx"
& dart.bat _tools/windows/updates/vault.dart create $vault
if ($LASTEXITCODE) { throw 'Cannot create test vault' }
$hash = (Get-FileHash $vault).Hash
# Run each real DLL in a separate process. The original app has a fixed
# production URL. This host points the same updater at our loopback feed.
# Copy out the legacy DLL so the installer can replace it.
Copy-Item "$target\WinSparkle.dll" "$work\WinSparkle.dll"
Add-Type -OutputAssembly "$work\probe.exe" -OutputType ConsoleApplication -TypeDefinition @'
using System;
using System.IO;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Threading;
static class Probe {
    const string Dll = "WinSparkle.dll";
    [DllImport(Dll)] static extern void win_sparkle_set_appcast_url(string url);
    [DllImport(Dll, CharSet=CharSet.Unicode, ExactSpelling=true)]
    static extern void win_sparkle_set_app_details(string company, string app, string version);
    [DllImport(Dll, CharSet=CharSet.Unicode, ExactSpelling=true)]
    static extern void win_sparkle_set_app_build_version(string version);
    [DllImport(Dll)] static extern int win_sparkle_set_eddsa_public_key(string key);
    [DllImport(Dll)] static extern void win_sparkle_set_automatic_check_for_updates(int state);
    [DllImport(Dll)] static extern void win_sparkle_set_error_callback(Signal callback);
    [DllImport(Dll)] static extern void win_sparkle_set_shutdown_request_callback(Signal callback);
    [DllImport(Dll)] static extern void win_sparkle_set_user_run_installer_callback(Run callback);
    [DllImport(Dll)] static extern void win_sparkle_init();
    [DllImport(Dll)] static extern void win_sparkle_check_update_with_ui_and_install();
    [DllImport(Dll)] static extern void win_sparkle_cleanup();
    delegate void Signal();
    delegate int Run([MarshalAs(UnmanagedType.LPWStr)] string path);
    static volatile string result;
    static Signal error = () => result = "error";
    static Signal launched = () => { if (result == null) result = "launched"; };
    static Run installer = path => {
        using (var hash = SHA256.Create()) {
            result = BitConverter.ToString(hash.ComputeHash(File.ReadAllBytes(path))).Replace("-", "");
        }
        return 1;
    };
    static int Main(string[] args) {
        win_sparkle_set_app_details("AuthPassTest", args[0], "1.9.14+2385");
        win_sparkle_set_app_build_version("2385");
        win_sparkle_set_appcast_url(args[1]);
        win_sparkle_set_automatic_check_for_updates(0);
        win_sparkle_set_error_callback(error);
        win_sparkle_set_shutdown_request_callback(launched);
        if (args[0] != "legacy") {
            if (win_sparkle_set_eddsa_public_key(args[2]) != 1) return 2;
            win_sparkle_set_user_run_installer_callback(installer);
        }
        win_sparkle_init();
        win_sparkle_check_update_with_ui_and_install();
        for (int i = 0; i < 450 && result == null; i++) Thread.Sleep(100);
        File.WriteAllText(args[0] + ".txt", result ?? "timeout");
        Thread.Sleep(2500);
        win_sparkle_cleanup();
        return 0;
    }
}
'@
$server = Start-Process "$work\node.exe" -ArgumentList "_tools/windows/updates/fixture.mjs $setup $work\ready.json $revision" -WorkingDirectory "$source\authpass" -WindowStyle Hidden -PassThru -RedirectStandardOutput "$out\requests.log" -RedirectStandardError "$out\server.log"
try {
    for ($i=0; $i -lt 100 -and !(Test-Path "$work\ready.json") -and !$server.HasExited; $i++) {
        Start-Sleep -Milliseconds 100
    }
    $fixture = Get-Content "$work\ready.json" -Raw | ConvertFrom-Json
    function Probe($mode, $expected) {
        Phase "Checking $mode"
        $proc = Start-Process "$work\probe.exe" -WorkingDirectory $work -WindowStyle Hidden -PassThru -ArgumentList "$mode $($fixture.origin)/$mode/appcast.xml $($fixture.key)" -RedirectStandardError "$out\$mode.log"
        try {
            for ($i=0; $i -lt 490 -and !(Test-Path "$work\$mode.txt") -and !$proc.HasExited; $i++) {
                Start-Sleep -Milliseconds 100
            }
            Start-Sleep -Milliseconds 400
            if ($expected -eq 'error' -or !(Test-Path "$work\$mode.txt")) { Capture $mode }
            if (!$proc.WaitForExit(10000) -or $proc.ExitCode) { throw "Probe failed: $mode $($proc.ExitCode)" }
            $result = Get-Content "$work\$mode.txt" -Raw
            if ($result -ne $expected) { throw "Unexpected $mode result: $result" }
            Phase "$mode confirmed: $result"
        } finally {
            if (!$proc.HasExited) { $proc.Kill(); $proc.WaitForExit() }
        }
    }
    Probe legacy launched
    for ($i=0; $i -lt 90; $i++) {
        $current = Get-ItemProperty $reg -ErrorAction SilentlyContinue
        if ($current.DisplayVersion -eq '2.0.0_9999') { break }
        Start-Sleep -Seconds 1
    }
    if ($current.DisplayVersion -ne '2.0.0_9999' -or $current.InstallLocation -ne $old.InstallLocation) {
        Capture failure
        throw "In-place upgrade failed: $($current.DisplayVersion)"
    }
    Start-Sleep -Seconds 3
    if ((Get-FileHash "$target\WinSparkle.dll").Hash -ne (Get-FileHash 'build\_authpass\windows\release\authpass\WinSparkle.dll').Hash) {
        throw 'WinSparkle was not replaced'
    }
    Launch after
    if ((Get-ItemProperty $prefs).CheckForUpdates -ne '0') { throw 'Opt-out changed' }
    if ((Get-FileHash $vault).Hash -ne $hash) { throw 'Vault changed' }
    & dart.bat _tools/windows/updates/vault.dart verify $vault
    if ($LASTEXITCODE) { throw 'Vault cannot be reopened' }
    Phase 'In-place upgrade, opt-out and synthetic vault verified'
    Copy-Item "$target\WinSparkle.dll" "$work\WinSparkle.dll" -Force
    Probe valid $fixture.digest
    Probe tampered error
    Probe unsigned error
} finally {
    if (!$server.HasExited) { $server.Kill(); $server.WaitForExit() }
}
