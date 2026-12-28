# Tests the passkey provider on Windows 11: its rules with made-up keys, and
# whether Windows can start the installed package.
#
# $App is the folder of the built app, with the manifest of the package in it.
#
# Only for a disposable machine: it trusts a certificate made on the spot.
param(
  [Parameter(Mandatory)] [string] $App,
  [Parameter(Mandatory)] [string] $Work
)
$ErrorActionPreference = 'Stop'

function Invoke-Tool([string] $tool, [string[]] $arguments) {
  & $tool @arguments | Out-Host
  if ($LASTEXITCODE -ne 0) { throw "$tool failed with $LASTEXITCODE" }
}

New-Item -ItemType Directory -Force $Work | Out-Null
$Work = (Resolve-Path $Work).Path
$App = (Resolve-Path $App).Path
$runner = (Resolve-Path "$PSScriptRoot\..\..\..\windows\runner").Path

$version = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
Write-Host "$($version.ProductName) $($version.CurrentBuild).$($version.UBR)"

$arm = $env:PROCESSOR_ARCHITECTURE -eq 'ARM64'
$tools = if ($arm) { 'ARM64' } else { 'x86.x64' }
$variables = if ($arm) { 'vcvarsarm64.bat' } else { 'vcvars64.bat' }

$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
$studio = & $vswhere -latest -products * -requires "Microsoft.VisualStudio.Component.VC.Tools.$tools" -property installationPath
if (-not $studio) { throw 'Visual Studio with C++ is missing' }
$kit = Get-ChildItem "${env:ProgramFiles(x86)}\Windows Kits\10\bin\10.*\$(if ($arm) { 'arm64' } else { 'x64' })\makeappx.exe" |
  Sort-Object { [version] $_.Directory.Parent.Name } | Select-Object -Last 1
if (-not $kit) { throw 'The Windows SDK is missing' }
$makeappx = $kit.FullName
$signtool = Join-Path $kit.Directory.FullName 'signtool.exe'


# Not through a pipe: a helper of the compiler stays and would keep it open.
function Build-Program([string] $name) {
  $script = Join-Path $Work "$name.cmd"
  $log = Join-Path $Work "$name.log"
  $objects = Join-Path $Work "$name-objects"
  New-Item -ItemType Directory -Force $objects | Out-Null
  @"
@echo off
call "$studio\VC\Auxiliary\Build\$variables" >nul || exit /b 1
cl /nologo /std:c++17 /EHsc /W4 /MT /DUNICODE /D_UNICODE /DNOMINMAX /I "$runner" /Fo"$objects\\" /Fe"$Work\$name.exe" "$PSScriptRoot\$name.cpp" "$runner\passkey_provider.cpp" ole32.lib shell32.lib bcrypt.lib ncrypt.lib > "$log" 2>&1 || exit /b 1
"@ | Set-Content -Encoding ascii $script
  & cmd.exe /c $script
  $built = $LASTEXITCODE
  Get-Content $log | Out-Host
  if ($built -ne 0) { throw "Building $name failed with $built" }
}

function Get-App { @(Get-Process authpass -ErrorAction SilentlyContinue) }

function Wait-For([string] $what, [int] $seconds, [scriptblock] $condition) {
  $deadline = (Get-Date).AddSeconds($seconds)
  while (-not (& $condition)) {
    if ((Get-Date) -gt $deadline) { throw "Waited $seconds seconds: $what" }
    Start-Sleep -Milliseconds 250
  }
}

Build-Program 'provider_test'
Build-Program 'client'

Write-Host '=== The rules of the provider'
Invoke-Tool (Join-Path $Work 'provider_test.exe') @()

$manifest = [xml](Get-Content -Raw (Join-Path $App 'AppxManifest.xml'))
$name = $manifest.Package.Identity.Name
$publisher = $manifest.Package.Identity.Publisher

$certificate = New-SelfSignedCertificate -Type Custom -Subject $publisher `
  -KeyUsage DigitalSignature -CertStoreLocation 'Cert:\CurrentUser\My' `
  -NotAfter (Get-Date).AddDays(1) `
  -TextExtension @('2.5.29.37={text}1.3.6.1.5.5.7.3.3', '2.5.29.19={text}')
$public = Join-Path $Work 'test.cer'
Export-Certificate -Cert $certificate -FilePath $public | Out-Null
Import-Certificate -FilePath $public -CertStoreLocation 'Cert:\LocalMachine\TrustedPeople' | Out-Null

try {
  $file = Join-Path $Work 'authpass.msix'
  Invoke-Tool $makeappx @('pack', '/o', '/q', '/d', $App, '/p', $file)
  Invoke-Tool $signtool @('sign', '/fd', 'SHA256', '/sha1', $certificate.Thumbprint, $file)
  Add-AppxPackage -Path $file
  $package = Get-AppxPackage $name

  Write-Host '=== Windows starts AuthPass'
  if ((Get-App).Count -ne 0) { throw 'AuthPass runs already' }
  Invoke-Tool (Join-Path $Work 'client.exe') @()
  $started = Get-App
  if ($started.Count -ne 1) { throw "Expected one AuthPass, not $($started.Count)" }
  if ($started[0].MainWindowHandle -ne 0) { throw 'It opened a window' }
  Wait-For 'AuthPass ends without a request' 25 { (Get-App).Count -eq 0 }
  Write-Host 'No window, and it ended by itself'

  Write-Host '=== AuthPass runs already'
  $id = $manifest.Package.Applications.Application.Id
  Start-Process "shell:AppsFolder\$($package.PackageFamilyName)!$id"
  Wait-For 'AuthPass opens its window' 60 { (Get-App | Where-Object { $_.MainWindowHandle -ne 0 }).Count -eq 1 }
  Start-Sleep -Seconds 10
  Invoke-Tool (Join-Path $Work 'client.exe') @()
  if ((Get-App).Count -ne 1) { throw 'Windows started another AuthPass' }
  Write-Host 'The open one answered'

  Add-Type -AssemblyName System.Windows.Forms, System.Drawing
  $screen = [Windows.Forms.Screen]::PrimaryScreen.Bounds
  $picture = New-Object Drawing.Bitmap $screen.Width, $screen.Height
  [Drawing.Graphics]::FromImage($picture).CopyFromScreen($screen.Location, [Drawing.Point]::Empty, $screen.Size)
  $picture.Save((Join-Path $Work 'authpass.png'))
} catch {
  Get-WinEvent -FilterHashtable @{ LogName = 'Application', 'System'; Level = 1, 2, 3; StartTime = (Get-Date).AddMinutes(-5) } -ErrorAction SilentlyContinue |
    Where-Object { $_.Message -match 'authpass|bf919d9e' } | Select-Object -First 8 |
    ForEach-Object { Write-Host "[$($_.ProviderName) $($_.Id)] $($_.Message)" }
  throw
} finally {
  Get-App | Where-Object { $_.Path -like "*$name*" } | Stop-Process -Force
  Get-AppxPackage $name | Remove-AppxPackage
  Get-Item "Cert:\LocalMachine\TrustedPeople\$($certificate.Thumbprint)", "Cert:\CurrentUser\My\$($certificate.Thumbprint)" -ErrorAction SilentlyContinue | Remove-Item
}
