param(
    [Parameter(Mandatory)][string]$Work,
    [string]$SmokeOutput,
    [switch]$BuildOnly,
    [switch]$FirefoxPreview
)
$ErrorActionPreference = 'Stop'
$source = (Resolve-Path "$PSScriptRoot\..\..\..\..").Path
if (!$SmokeOutput) {
    if (Test-Path $Work) { throw 'Choose a new preview folder' }
    $work = (New-Item -ItemType Directory $Work).FullName
} elseif ($env:USERNAME -ne 'AuthPassTest') {
    throw 'Simulated authentication requires the isolated test account'
}
if ($FirefoxPreview) {
    $sig = Get-AuthenticodeSignature 'C:\Program Files\Mozilla Firefox\firefox.exe'
    if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notlike '*CN=Mozilla Corporation,*') {
        throw 'Expected machine-installed Firefox Stable'
    }
} else {
    $chrome = 'C:\Program Files\Google\Chrome\Application\chrome.exe'
    $sig = Get-AuthenticodeSignature $chrome
    if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notlike '*CN=Google LLC,*') {
        throw 'Expected machine-installed Google Chrome Stable'
    }
}
$node = if ($SmokeOutput) { "$work\node.exe" } else { (Get-Command node.exe).Source }
$mode = if ($SmokeOutput) { '--chooser-smoke' } else { '--chooser' }
$simulate = if ($SmokeOutput) { 'true' } else { 'false' }
Write-Host 'Building Windows browser preview'
Set-Location "$source\authpass"
$assets = "$work\Resources"
New-Item -ItemType Directory $assets | Out-Null
$encoded = & dart.bat _tools/chrome_fill/generate.dart $assets
if ($LASTEXITCODE) { throw 'Failed to generate synthetic KDBX files' }
$define = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($encoded))
if ($define -notmatch '^DEMO_FILES=[A-Za-z0-9+/]{43}=:[A-Za-z0-9+/]{43}=$') { throw 'Invalid sample digests' }
# The controller replays runner\Debug in later jobs. Build the chooser
# separately so even an interrupted build cannot replace that app.
$development = 'build\windows\x64\runner\Debug\data\flutter_assets\kernel_blob.bin'
if ($SmokeOutput) { $before = (Get-FileHash $development).Hash }
$preview = $FirefoxPreview.IsPresent.ToString().ToLowerInvariant()
flutter.bat build windows --profile --no-pub --dart-define=AUTHPASS_PORTABLE=true --dart-define=AUTHPASS_WIN_AUTOUPDATE=false --dart-define=AUTHPASS_CHROME_BETA=true --dart-define=AUTHPASS_CHROME_TEST=$simulate --dart-define=AUTHPASS_FIREFOX_PREVIEW=$preview --dart-define=$define -t lib/env/development.dart > "$work\chooser.log"
if ($LASTEXITCODE) {
    Get-Content "$work\chooser.log" -Tail 18
    throw 'Chooser build failed'
}
if ($SmokeOutput -and (Get-FileHash $development).Hash -ne $before) { throw 'Development app changed' }
$build = "$work\portable\App\AuthPass"
New-Item -ItemType Directory "$work\portable\App" | Out-Null
Copy-Item 'build\windows\x64\runner\Profile' $build -Recurse
Move-Item $assets "$build\Resources"
$origin = & $node ..\browser_extensions\autofill\chrome\extension_key.mjs "$build\Resources\extension.der" "$build\extension" $mode
if ($LASTEXITCODE -or !($origin -cmatch '^chrome-extension://([a-p]{32})/$')) {
    throw 'Invalid test extension origin'
}
$id = $Matches[1]

& "$PSScriptRoot\build_host.ps1" -Build $build -PreviewOrigin $origin -FirefoxPreview:$FirefoxPreview
Set-Location $work
$name = 'app.authpass.demo'
$manifest = "$build\$name.json"
if ($FirefoxPreview) {
    if ($SmokeOutput) {
        & "$source\browser_extensions\autofill\firefox\desktop.ps1" -Build $build -Work $work -OutputDir $SmokeOutput
    } else {
        & $node "$source\browser_extensions\autofill\firefox\package.mjs" "$work\portable\firefox"
        if ($LASTEXITCODE) { throw 'Firefox package failed' }
        if (!$BuildOnly) { Start-Process "$build\authpass.exe" -WorkingDirectory $build }
    }
    return
}

if (!$SmokeOutput) {
    $kit = "$work\portable"
    Copy-Item "$PSScriptRoot\..\sample.mjs","$PSScriptRoot\..\fixture.html","$PSScriptRoot\..\BETA.md","$source\LICENSE" $kit
    Move-Item "$build\extension" "$kit\extension"
    if ($BuildOnly) { return }
    Write-Host "Open the sample databases from $build\Resources and register under Settings > AutoFill"
    Start-Process "$build\authpass.exe" -WorkingDirectory $build
    & $node "$kit\sample.mjs"
    if ($LASTEXITCODE) { throw 'Local site launcher failed' }
    return
}

# The app performs registration. Cleanup is only for the disposable test.
$parent = 'Software\Google\Chrome\NativeMessagingHosts'
[Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($parent).Dispose()
$key = "HKCU:\$parent\$name"
if (Test-Path $key) { throw 'Native host already registered' }
try {
    $out = $SmokeOutput
    Phase 'Testing Chrome pairing, chooser, cancellation and synthetic fills'
    $env:AUTHPASS_STORE_SHOTS = $out
    cmd.exe /d /c "$node $source\authpass\_tools\chrome_fill\run.mjs ""$chrome"" $build --smoke-headed > $out\driver.log 2>&1"
    if ($LASTEXITCODE) { throw 'Windows Chrome test failed' }
    Phase 'Restarting AuthPass and Chrome and verifying persistent pairing'
    cmd.exe /d /c "$node $source\authpass\_tools\chrome_fill\run.mjs ""$chrome"" $build --smoke-restart > $out\restart.log 2>&1"
    if ($LASTEXITCODE) { throw 'Windows restart test failed' }
    $store = "HKCU:\Software\AuthPass\ChromePreview\$id"
    if ((Get-Item $store).ValueCount -ne 0) { throw 'Pairing survived reset' }
    Phase 'Verifying pairing isolation across Windows installations'
    & "$PSScriptRoot\check_pairings.ps1" -Library "$build\demo_pipe.dll" -Work $work
    if ((Get-Item $store).ValueCount -ne 0) { throw 'Isolation test left a pairing' }
    Remove-Item $store
} finally {
    if ((Test-Path $key) -and (Get-Item $key).GetValue('') -eq $manifest) { Remove-Item $key }
    if (Test-Path $key) { throw 'Native host cleanup failed' }
    Write-Host 'Removed preview host registration'
}
