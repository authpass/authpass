# Only for disposable Windows desktops. Use the actual 0.8.0 client with
# its store ID, fresh profiles, no sample-site permissions and no vault.
param([Parameter(Mandatory)][string]$Work)
$ErrorActionPreference = 'Stop'
if ($env:USERNAME -ne 'AuthPassTest' -and $env:RUNNER_ENVIRONMENT -ne 'github-hosted') {
    throw 'Expected a disposable desktop'
}
$key = 'HKCU:\Software\Google\Chrome\NativeMessagingHosts\app.authpass.demo'
if (Test-Path $key) { throw 'Unexpected existing registration' }
$source = (Resolve-Path "$PSScriptRoot\..\..\..\..").Path
$prior = 'e4b06a3bfa42bcf6a9af130c97e2c2337e88bdb0'
git.exe -C $source fetch --depth 1 origin $prior
if ($LASTEXITCODE) { throw 'Missing 0.8.0 sources' }
git.exe -C $source archive --format=zip "--output=$work\client.zip" $prior browser_extensions/autofill authpass/_tools/s11 authpass/_tools/chrome_fill/windows/check_release.mjs
if ($LASTEXITCODE) { throw 'Cannot archive 0.8.0' }
Expand-Archive "$work\client.zip" "$work\client"
$manifest = Get-Content "$work\client\browser_extensions\autofill\chrome\manifest.json" -Raw | ConvertFrom-Json
if ($manifest.version -ne '0.8.0') { throw 'Expected extension 0.8.0' }
Set-Location "$source\authpass"
flutter.bat build windows --release --no-pub --dart-define=AUTHPASS_PORTABLE=true --dart-define=AUTHPASS_CHROME_BETA=true --dart-define=AUTHPASS_CHROME_TEST=false --dart-define=AUTHPASS_WIN_AUTOUPDATE=false -t lib/env/development.dart
if ($LASTEXITCODE) { throw 'Windows build failed' }
$build = (Resolve-Path 'build\windows\x64\runner\Release').Path
& "$PSScriptRoot\build_host.ps1" -Build $build
Add-Type -OutputAssembly "$build\register.exe" -OutputType ConsoleApplication -TypeDefinition @'
using System.Runtime.InteropServices;
static class Register {
    [DllImport("demo_pipe.dll", CallingConvention = CallingConvention.Cdecl)]
    static extern int registerHost(int operation);
    static int Main(string[] args) { return registerHost(int.Parse(args[0])); }
}
'@
function Register-Helper($operation) {
    $result = Start-Process "$build\register.exe" -ArgumentList "$operation" -WorkingDirectory $build -PassThru -Wait
    if ($result.ExitCode -ne 1) { throw "Registration operation $operation failed" }
}
$app = $null
$failed = @()
try {
    Register-Helper 0
    $app = Start-Process "$build\authpass.exe" -WorkingDirectory $build -PassThru
    Start-Sleep -Seconds 12
    if ($app.HasExited) { throw 'AuthPass closed' }
    foreach ($browser in 'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe',
                         'C:\Program Files\BraveSoftware\Brave-Browser\Application\brave.exe',
                         'C:\Program Files\Google\Chrome\Application\chrome.exe') {
        $name = [IO.Path]::GetFileNameWithoutExtension($browser)
        $temp = New-Item -ItemType Directory "$work\$name"
        Write-Host "Checking $name with extension $($manifest.version)"
        & node.exe "$work\client\authpass\_tools\chrome_fill\windows\check_release.mjs" $browser $temp.FullName
        if ($LASTEXITCODE) { $failed += $name }
    }
} finally {
    if ($app -and !$app.HasExited) { $app.Kill(); $app.WaitForExit() }
    if (Test-Path $key) {
        Register-Helper 1
        # Unregistering leaves an empty key. A second test expects a clean profile.
        $entry = Get-Item $key
        if ($entry.ValueCount -eq 0 -and $entry.SubKeyCount -eq 0) {
            Remove-Item -LiteralPath $key
        }
    }
}
if ($failed.Count) { throw "Browser discovery failed for $failed" }
Write-Host 'All three browsers discovered AuthPass with 0.8.0'
