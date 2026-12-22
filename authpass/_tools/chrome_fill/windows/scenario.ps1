# Run through the disposable Windows GUI controller with --revision.
# No production app or independently installed extension is involved.
$ErrorActionPreference = 'Stop'
if ($env:USERNAME -ne 'AuthPassTest' -or !$source -or !$revision) {
    throw 'Expected a disposable AuthPass GUI source build'
}
$chrome = 'C:\Program Files\Google\Chrome\Application\chrome.exe'
$sig = Get-AuthenticodeSignature $chrome
if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notlike '*CN=Google LLC,*') {
    throw 'Expected machine-installed Google Chrome Stable'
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

Phase 'Building synthetic Windows Chrome chooser'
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
$before = (Get-FileHash $development).Hash
cmd.exe /d /c "flutter build windows --profile --no-pub --dart-define=WINDOWS_SMOKE=true --dart-define=$define -t _tools/chrome_fill/windows/main.dart > $work\chooser.log 2>&1"
if ($LASTEXITCODE) {
    Get-Content "$work\chooser.log" -Tail 18
    throw 'Chooser build failed'
}
if ((Get-FileHash $development).Hash -ne $before) { throw 'Development app changed' }
$build = "$work\demo"
Copy-Item 'build\windows\x64\runner\Profile' $build -Recurse
Move-Item $assets "$build\Resources"
$origin = & $node ..\browser_extensions\autofill\chrome\extension_key.mjs "$build\Resources\extension.der" "$build\extension" --chooser-smoke
if ($LASTEXITCODE -or !($origin -cmatch '^chrome-extension://([a-p]{32})/$')) {
    throw 'Invalid test extension origin'
}
$id = $Matches[1]

Phase 'Compiling Windows named pipe and native messaging host'
$cpp = "$source\authpass\_tools\chrome_fill\windows\pipe.cpp"
$vswhere = 'C:\Program Files (x86)\Microsoft Visual Studio\Installer\vswhere.exe'
$vs = & $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if (!$vs) { throw 'MSVC not found' }
Set-Location $work
@"
constexpr wchar_t kOrigin[] = L"$origin";
constexpr wchar_t kPipe[] = LR"(\\.\pipe\AuthPass-$id)";
constexpr wchar_t kChrome[] = LR"($chrome)";
"@ | Set-Content identity.h -Encoding ASCII
@"
@echo off
call "$vs\VC\Auxiliary\Build\vcvars64.bat" || exit /b 1
cl /nologo /EHsc /std:c++17 /W4 /WX /I. /DDEMO_SERVER /LD "$cpp" /Fe:demo_pipe.dll || exit /b 1
cl /nologo /EHsc /std:c++17 /W4 /WX /I. "$cpp" /Fe:authpass-bridge.exe || exit /b 1
"@ | Set-Content build.cmd -Encoding ASCII
& "$work\build.cmd"
if ($LASTEXITCODE) { throw 'Native build failed' }
Move-Item demo_pipe.dll,authpass-bridge.exe $build
$name = 'app.authpass.demo'
$manifest = "$build\$name.json"
@{
    name = $name
    description = 'AuthPass isolated Windows smoke test'
    path = "$build\authpass-bridge.exe"
    type = 'stdio'
    allowed_origins = @($origin)
} | ConvertTo-Json | Set-Content $manifest -Encoding ASCII

# Refuse to overwrite any existing registration. Remove only our value.
$parent = 'Software\Google\Chrome\NativeMessagingHosts'
[Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($parent).Dispose()
$key = "HKCU:\$parent\$name"
if (Test-Path $key) { throw 'Native host already registered' }
New-Item -Path $key -Value $manifest | Out-Null
try {
    if ((Get-Item $key).GetValue('') -ne $manifest) { throw 'Registration failed' }
    Phase 'Testing Chrome pairing, chooser, cancellation and synthetic fills'
    $env:AUTHPASS_STORE_SHOTS = $out
    cmd.exe /d /c "$node $source\authpass\_tools\chrome_fill\run.mjs ""$chrome"" $build --smoke-headed > $out\driver.log 2>&1"
    if ($LASTEXITCODE) { throw 'Windows Chrome test failed' }
} finally {
    if ((Get-Item $key).GetValue('') -eq $manifest) { Remove-Item $key }
    if (Test-Path $key) { throw 'Native host cleanup failed' }
    Write-Host 'Removed test host registration'
}
