param(
    [Parameter(Mandatory)][string]$Build,
    [string]$PreviewOrigin,
    [switch]$Msix,
    [switch]$FirefoxPreview
)
$ErrorActionPreference = 'Stop'
if ($FirefoxPreview -and !$PreviewOrigin) { throw 'Firefox requires a preview kit' }
$firefox = $FirefoxPreview -or !$PreviewOrigin
$firefoxCommand = if ($firefox) {
    'cl /nologo /EHsc /std:c++17 /W4 /WX /I. /DAUTHPASS_FIREFOX "' + "$PSScriptRoot\pipe.cpp" + '" /Fe:authpass-firefox.exe user32.lib || exit /b 1'
}
$build = (Resolve-Path -LiteralPath $Build).Path
if (!(Test-Path -LiteralPath "$build\authpass.exe")) { throw 'Missing AuthPass executable' }
$chrome = 'C:\Program Files\Google\Chrome\Application\chrome.exe'
$store = 'Chrome'
$flags = if ($firefox) { '/DAUTHPASS_FIREFOX' } else { '' }
if ($Msix) {
    if ($PreviewOrigin) { throw 'MSIX requires the published extension identity' }
    $store = 'ChromeMSIX'
    $flags = '/DAUTHPASS_MSIX /DAUTHPASS_FIREFOX'
}
if ($PreviewOrigin) {
    $origin = $PreviewOrigin
    $store = 'ChromePreview'
} else {
    $origin = & node.exe "$PSScriptRoot\..\..\..\..\browser_extensions\autofill\chrome\extension_key.mjs" --host
    if ($LASTEXITCODE) { throw 'Cannot verify the Chrome Web Store identity' }
}
if ($origin -isnot [string] -or !($origin -cmatch '^chrome-extension://([a-p]{32})/$')) {
    throw 'Invalid extension origin'
}
$id = $Matches[1]
$work = if ($PreviewOrigin) {
    # Keep compiler intermediates outside the portable preview kit.
    Join-Path $build '..\..\..\chrome-native'
} else {
    Join-Path (Split-Path $build -Parent) 'chrome-native'
}
New-Item -ItemType Directory -Force $work | Out-Null
Write-Host 'Compiling Windows named pipe and native messaging host'
$cpp = "$PSScriptRoot\pipe.cpp"
$security = "$PSScriptRoot\security.cpp"
$vswhere = 'C:\Program Files (x86)\Microsoft Visual Studio\Installer\vswhere.exe'
$vs = & $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if (!$vs) { throw 'MSVC not found' }
Push-Location $work
try {
@"
constexpr wchar_t kOrigin[] = L"$origin";
constexpr wchar_t kPipe[] = LR"(\\.\pipe\AuthPass-$id)";
constexpr wchar_t kChrome[] = LR"($chrome)";
constexpr wchar_t kStore[] = LR"(Software\AuthPass\$store\$id)";
"@ | Set-Content identity.h -Encoding ASCII
@"
@echo off
call "$vs\VC\Auxiliary\Build\vcvars64.bat" || exit /b 1
cl /nologo /EHsc /std:c++17 /W4 /WX /I. $flags /DDEMO_SERVER /LD "$cpp" "$security" /Fe:demo_pipe.dll /link windowsapp.lib crypt32.lib advapi32.lib user32.lib wtsapi32.lib || exit /b 1
cl /nologo /EHsc /std:c++17 /W4 /WX /I. "$cpp" /Fe:authpass-bridge.exe user32.lib || exit /b 1
$firefoxCommand
"@ | Set-Content build.cmd -Encoding ASCII
    cmd.exe /d /c 'build.cmd > native.log 2>&1'
    if ($LASTEXITCODE) {
        Get-Content "$work\native.log" -Tail 40
        throw 'Native build failed'
    }
    Move-Item demo_pipe.dll,authpass-bridge.exe -Destination $build -Force
    if ($firefox) { Move-Item authpass-firefox.exe -Destination $build -Force }
} finally {
    Pop-Location
}
$name = 'app.authpass.demo'
$manifest = "$build\$name.json"
@{
    name = $name
    description = 'AuthPass for Chrome'
    path = 'authpass-bridge.exe'
    type = 'stdio'
    allowed_origins = @($origin)
} | ConvertTo-Json | ForEach-Object { [IO.File]::WriteAllText($manifest, $_) }
if ($firefox) {
    $file = "$build\$name.firefox.json"
    @{
        name = $name
        description = 'AuthPass for Firefox'
        path = 'authpass-firefox.exe'
        type = 'stdio'
        allowed_extensions = @('autofill@authpass.app')
    } | ConvertTo-Json | ForEach-Object { [IO.File]::WriteAllText($file, $_) }
}
