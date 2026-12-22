param(
    [Parameter(Mandatory)][string]$Work,
    [string]$SmokeOutput,
    [switch]$BuildOnly
)
$ErrorActionPreference = 'Stop'
$source = (Resolve-Path "$PSScriptRoot\..\..\..\..").Path
if (!$SmokeOutput) {
    if (Test-Path $Work) { throw 'Choose a new preview folder' }
    $work = (New-Item -ItemType Directory $Work).FullName
} elseif ($env:USERNAME -ne 'AuthPassTest') {
    throw 'Simulated authentication requires the isolated test account'
}
$chrome = 'C:\Program Files\Google\Chrome\Application\chrome.exe'
$sig = Get-AuthenticodeSignature $chrome
if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notlike '*CN=Google LLC,*') {
    throw 'Expected machine-installed Google Chrome Stable'
}
$node = if ($SmokeOutput) { "$work\node.exe" } else { (Get-Command node.exe).Source }
$mode = if ($SmokeOutput) { '--chooser-smoke' } else { '--chooser' }
$simulate = if ($SmokeOutput) { 'true' } else { 'false' }
Write-Host 'Building Windows Chrome preview'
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
flutter.bat build windows --profile --no-pub --dart-define=AUTHPASS_PORTABLE=true --dart-define=AUTHPASS_WIN_AUTOUPDATE=false --dart-define=AUTHPASS_CHROME_BETA=true --dart-define=AUTHPASS_CHROME_TEST=$simulate --dart-define=$define -t lib/env/development.dart > "$work\chooser.log"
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

Write-Host 'Compiling Windows named pipe and native messaging host'
$cpp = "$source\authpass\_tools\chrome_fill\windows\pipe.cpp"
$security = "$source\authpass\_tools\chrome_fill\windows\security.cpp"
$vswhere = 'C:\Program Files (x86)\Microsoft Visual Studio\Installer\vswhere.exe'
$vs = & $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if (!$vs) { throw 'MSVC not found' }
Set-Location $work
@"
constexpr wchar_t kOrigin[] = L"$origin";
constexpr wchar_t kPipe[] = LR"(\\.\pipe\AuthPass-$id)";
constexpr wchar_t kChrome[] = LR"($chrome)";
constexpr wchar_t kStore[] = LR"(Software\AuthPass\ChromePreview\$id)";
"@ | Set-Content identity.h -Encoding ASCII
@"
@echo off
call "$vs\VC\Auxiliary\Build\vcvars64.bat" || exit /b 1
cl /nologo /EHsc /std:c++17 /W4 /WX /I. /DDEMO_SERVER /LD "$cpp" "$security" /Fe:demo_pipe.dll /link windowsapp.lib crypt32.lib advapi32.lib user32.lib wtsapi32.lib || exit /b 1
cl /nologo /EHsc /std:c++17 /W4 /WX /I. "$cpp" /Fe:authpass-bridge.exe || exit /b 1
"@ | Set-Content build.cmd -Encoding ASCII
cmd.exe /d /c 'build.cmd > native.log 2>&1'
if ($LASTEXITCODE) {
    Get-Content "$work\native.log" -Tail 40
    throw 'Native build failed'
}
Move-Item demo_pipe.dll,authpass-bridge.exe $build
$name = 'app.authpass.demo'
$manifest = "$build\$name.json"
@{
    name = $name
    description = 'AuthPass for Chrome preview'
    path = 'authpass-bridge.exe'
    type = 'stdio'
    allowed_origins = @($origin)
} | ConvertTo-Json | ForEach-Object { [IO.File]::WriteAllText($manifest, $_) }

if (!$SmokeOutput) {
    $kit = "$work\portable"
    Copy-Item "$PSScriptRoot\..\sample.mjs","$PSScriptRoot\..\fixture.html","$PSScriptRoot\..\BETA.md","$source\LICENSE" $kit
    Move-Item "$build\extension" "$kit\extension"
    if ($BuildOnly) { return }
    Write-Host "Open the sample databases from $build\Resources and register under Preferences > Chrome autofill"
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
    if ((Get-Item $store).GetValue('Pairing') -ne $null) { throw 'Pairing survived reset' }
    Remove-Item $store
} finally {
    if ((Test-Path $key) -and (Get-Item $key).GetValue('') -eq $manifest) { Remove-Item $key }
    if (Test-Path $key) { throw 'Native host cleanup failed' }
    Write-Host 'Removed preview host registration'
}
