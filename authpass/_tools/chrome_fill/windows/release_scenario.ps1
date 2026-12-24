# Run through the disposable Windows GUI controller with --revision.
$ErrorActionPreference = 'Stop'
if ($env:USERNAME -ne 'AuthPassTest' -or !$source -or !$revision) {
    throw 'Expected a disposable AuthPass GUI source build'
}
$env:PATH = "$env:USERPROFILE\flutter\bin;C:\Program Files\Git\cmd;C:\Program Files\Git\usr\bin;$env:PATH"
$env:PUB_CACHE = "$env:USERPROFILE\pub"
$env:CI = 'true'
$env:FLUTTER_SUPPRESS_ANALYTICS = 'true'
$node = "$work\node.exe"
Phase 'Fetching pinned Node.js for the smoke driver'
curl.exe --fail --silent --show-error --retry 3 --max-time 120 -o $node https://nodejs.org/dist/v22.24.0/win-x64/node.exe
if ($LASTEXITCODE -or (Get-FileHash $node).Hash -ne 'f691be7921d1e32d13307f3ed4ef16958d2ea36b69586c5a51043cbd220ca825') {
    throw 'Failed Node verification'
}
$env:PATH = "$work;$env:PATH"
Set-Location "$source\authpass"
Phase 'Compiling Windows release with the development entry point'
# No production credentials, test automation switches or sample vaults.
cmd.exe /d /c "flutter build windows --release --no-pub --dart-define=AUTHPASS_CHROME_BETA=true --dart-define=AUTHPASS_CHROME_TEST=false --dart-define=AUTHPASS_WIN_AUTOUPDATE=false -t lib/env/development.dart > $work\release.log 2>&1"
if ($LASTEXITCODE) {
    Get-Content "$work\release.log" -Tail 16
    throw 'Windows release build failed'
}
Phase 'Packaging the Windows installer with the registered extension ID'
& 'C:\Program Files\Git\bin\bash.exe' _tools/windows/create_release.sh
if ($LASTEXITCODE) { throw 'Failed to stage desktop release' }
$compiler = "$work\inno.exe"
curl.exe --fail --silent --show-error --location --retry 3 --max-time 150 -o $compiler https://github.com/jrsoftware/issrc/releases/download/is-6_7_4/innosetup-6.7.4.exe
if ($LASTEXITCODE -or (Get-FileHash $compiler).Hash -ne 'a549929319f9120716677c685535ca4671e4b937b5fdc87e2585f32d8eb30e8c') {
    throw 'Unexpected Inno Setup download'
}
function Run-Setup($file, $options) {
    $process = Start-Process $file -ArgumentList "$options /SP- /VERYSILENT /SUPPRESSMSGBOXES /NORESTART" -PassThru
    if (!$process.WaitForExit(120000) -or $process.ExitCode) { throw "Setup failed for $file" }
}
Run-Setup $compiler "/CURRENTUSER /DIR=$work\inno"
& "$work\inno\ISCC.exe" /Qp /DMyAppVersion=1.0.0_1 _tools\windows\AuthPassSetup.iss
if ($LASTEXITCODE) { throw 'Inno Setup compilation failed' }
$setup = "$source\authpass\build\_authpass\windows\setup\AuthPass-setup-1.0.0_1.exe"
$target = "$work\Installed AuthPass"
$key = 'HKCU:\Software\Google\Chrome\NativeMessagingHosts\app.authpass.demo'
if (Test-Path $key) { throw 'Unexpected registration before test' }
function Close-TestApp($process) {
    if ($process -and !$process.HasExited) {
        [void]$process.CloseMainWindow()
        if (!$process.WaitForExit(15000)) { $process.Kill(); $process.WaitForExit() }
    }
}
$screen = [Windows.Forms.Screen]::PrimaryScreen.Bounds
function Open-ChromeSettings($app, $prefix) {
    Start-Sleep -Seconds 12
    $app.Refresh()
    if (!$app.MainWindowHandle -or $app.HasExited) { throw 'No AuthPass window' }
    [void][Desktop]::ShowWindow($app.MainWindowHandle,3)
    [void][Desktop]::SetForegroundWindow($app.MainWindowHandle)
    Start-Sleep -Seconds 2
    if (!$prefix) { Capture installed }
    # Use the same path as the reviewer. Click checks window ownership.
    Click $app.MainWindowHandle ($screen.Width - 20) 51
    Start-Sleep -Seconds 1
    if (!$prefix) { Capture menu }
    Click $app.MainWindowHandle ($screen.Width - 150) 120
    Start-Sleep -Seconds 1
    if (!$prefix) { Capture preferences }
    Click $app.MainWindowHandle ([int]($screen.Width / 2)) 112
    Start-Sleep -Seconds 2
    Capture "${prefix}chrome"
}
# Pair Chrome registers the helper but needs an open database. Make the same
# call from a program beside the app, because it registers its own folder.
# 0 registers and 2 confirms a repair. Returns 1 for success, 2 if stale.
Add-Type -OutputAssembly "$work\register.exe" -OutputType ConsoleApplication -TypeDefinition @'
using System.Runtime.InteropServices;
static class Register {
    [DllImport("demo_pipe.dll", CallingConvention = CallingConvention.Cdecl)]
    static extern int registerHost(int operation);
    static int Main(string[] args) { return registerHost(int.Parse(args[0])); }
}
'@
function Register-Helper($folder, $operation) {
    Copy-Item "$work\register.exe" "$folder\register.exe"
    try {
        return (Start-Process "$folder\register.exe" -ArgumentList $operation -WorkingDirectory $folder -WindowStyle Hidden -PassThru -Wait).ExitCode
    } finally {
        Remove-Item "$folder\register.exe"
    }
}
Phase 'Compiling portable release with its own data directory'
cmd.exe /d /c "flutter build windows --release --no-pub --dart-define=AUTHPASS_PORTABLE=true --dart-define=AUTHPASS_CHROME_BETA=true --dart-define=AUTHPASS_CHROME_TEST=false --dart-define=AUTHPASS_WIN_AUTOUPDATE=false -t lib/env/development.dart > $work\portable.log 2>&1"
if ($LASTEXITCODE) {
    Get-Content "$work\portable.log" -Tail 16
    throw 'Windows portable build failed'
}
& 'C:\Program Files\Git\bin\bash.exe' _tools/windows/create_release.sh
if ($LASTEXITCODE) { throw 'Failed to stage portable release' }
$portable = "$work\Portable AuthPass"
Copy-Item 'build\_authpass\windows\release\authpass' $portable -Recurse
# The uninstaller deletes itself last, after its first process has ended. A
# setup that starts too early would get another uninstaller name.
function Uninstall {
    Run-Setup "$target\unins000.exe" ''
    # Test-Path fails with "Access is denied" while Windows deletes the file.
    for ($i = 0; (Get-ChildItem $target -Filter 'unins000.exe' -ErrorAction SilentlyContinue) -and $i -lt 60; $i++) {
        Start-Sleep -Milliseconds 500
    }
    if (Get-ChildItem $target -Filter 'unins000.exe' -ErrorAction SilentlyContinue) { throw 'Uninstaller did not finish' }
}
Phase 'Testing fresh install, upgrade, host identity and uninstall'
foreach ($pass in 1,2) {
    Run-Setup $setup "/CURRENTUSER /DIR=""$target"""
    $manifest = "$target\app.authpass.demo.json"
    $hostInfo = Get-Content -LiteralPath $manifest -Raw | ConvertFrom-Json
    if ($hostInfo.name -cne 'app.authpass.demo' -or $hostInfo.type -cne 'stdio' -or
        $hostInfo.path -cne 'authpass-bridge.exe' -or $hostInfo.allowed_origins.Count -ne 1 -or
        $hostInfo.allowed_origins[0] -cne 'chrome-extension://ihihmaghjcnhlgihikkiopeikigoicli/') {
        throw 'Wrong Chrome registration'
    }
    foreach ($file in 'authpass.exe','authpass-bridge.exe','demo_pipe.dll') {
        if (!(Test-Path "$target\$file" -PathType Leaf)) { throw "Missing $file" }
    }
    foreach ($file in 'Resources\personal.kdbx','Resources\work.kdbx','extension','sample.mjs','identity.h') {
        if (Test-Path "$target\$file") { throw "Unexpected test artifact $file" }
    }
    if ($pass -eq 1) {
        if (Test-Path $key) { throw 'Unexpected automatic host registration' }
        # An unregistered portable copy starts first and stays open while
        # Chrome connects to the installed copy. Both need their own pipe.
        $first = Start-Process "$portable\authpass.exe" -WorkingDirectory $portable -PassThru
        $app = $null
        try {
            Start-Sleep -Seconds 12
            $first.Refresh()
            if (!$first.MainWindowHandle -or $first.HasExited) { throw 'Portable app unavailable' }
            $app = Start-Process "$target\authpass.exe" -WorkingDirectory $target -PassThru
            Open-ChromeSettings $app ''
            if ((Get-FileHash "$out\installed.png").Hash -eq (Get-FileHash "$out\chrome.png").Hash) {
                throw 'Chrome settings did not open'
            }
            if (Test-Path $key) { throw 'Startup registered Chrome without consent' }
            if ((Register-Helper $target 0) -ne 1 -or !(Test-Path $key) -or (Get-Item $key).GetValue('') -ne $manifest) {
                throw 'AuthPass did not register the installed Chrome helper'
            }
            Phase 'Checking Chrome discovery against the installed app'
            $chrome = 'C:\Program Files\Google\Chrome\Application\chrome.exe'
            $signature = Get-AuthenticodeSignature $chrome
            if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notlike '*CN=Google LLC,*') {
                throw 'Expected machine-installed Google Chrome Stable'
            }
            & $node _tools\chrome_fill\windows\check_release.mjs $chrome $work
            if ($LASTEXITCODE) { throw 'Installed Chrome discovery failed' }
            if ($first.HasExited) { throw 'Portable app exited during discovery' }
            Open-ChromeSettings $first 'other'
            if ((Register-Helper $portable 0) -ne 0 -or (Get-Item $key).GetValue('') -ne $manifest) { throw 'Replaced a live installation' }
        } finally {
            Close-TestApp $app
            Close-TestApp $first
        }
    }
    if ((Get-Item $key).GetValue('') -ne $manifest) { throw 'Upgrade lost registration' }
}
Uninstall
if ((Test-Path $key) -and (Get-Item $key).GetValue('')) { throw 'Registration left after uninstall' }
if (Test-Path "$target\authpass-bridge.exe") { throw 'Helper left after uninstall' }
Phase 'Checking uninstall preserves a different installation'
Run-Setup $setup "/CURRENTUSER /DIR=""$target"""
$other = "$work\Other\app.authpass.demo.json"
[Microsoft.Win32.Registry]::CurrentUser.CreateSubKey('Software\Google\Chrome\NativeMessagingHosts\app.authpass.demo').Dispose()
Set-Item -Path $key -Value $other
Uninstall
if ((Get-Item $key).GetValue('') -ne $other) { throw 'Removed unrelated registration' }
Remove-Item $key
Write-Host 'Verified release installer, upgrade and owned registration cleanup'

Phase 'Moving a registered portable installation'
$original = "$portable\app.authpass.demo.json"
$app = Start-Process "$portable\authpass.exe" -WorkingDirectory $portable -PassThru
try {
    Open-ChromeSettings $app 'before'
    if ((Register-Helper $portable 0) -ne 1 -or (Get-Item $key).GetValue('') -ne $original) { throw 'Portable registration failed' }
} finally {
    Close-TestApp $app
}
$moved = "$work\Moved AuthPass"
Move-Item $portable $moved
$app = Start-Process "$moved\authpass.exe" -WorkingDirectory $moved -PassThru
try {
    Open-ChromeSettings $app 'after'
    if ((Register-Helper $moved 0) -ne 2 -or (Get-Item $key).GetValue('') -ne $original) { throw 'Repaired without confirmation' }
    if ((Register-Helper $moved 2) -ne 1) { throw 'Repair refused' }
    $current = "$moved\app.authpass.demo.json"
    if ((Get-Item $key).GetValue('') -ne $current -or
        (Get-Item $key).GetValue('AuthPassRegisteredPath') -ne $current) { throw 'Repair failed' }
    New-Item -ItemType Directory "$work\moved-profile" | Out-Null
    & $node _tools\chrome_fill\windows\check_release.mjs $chrome "$work\moved-profile"
    if ($LASTEXITCODE) { throw 'Chrome discovery failed after repair' }
} finally {
    Close-TestApp $app
}
Remove-Item $key
Write-Host 'Verified simultaneous installations and confirmed portable repair'
