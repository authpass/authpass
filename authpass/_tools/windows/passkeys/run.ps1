# Builds the probe and asks Windows three times whether it may provide
# passkeys: as a plain program, in an MSIX package as in the Microsoft Store,
# and with a small identity package beside a normal installation.
#
# Only for a disposable machine: it trusts a certificate made on the spot.
param(
  [Parameter(Mandatory)] [string] $Headers,
  [Parameter(Mandatory)] [string] $Work
)
$ErrorActionPreference = 'Stop'
$publisher = 'CN=AuthPass Passkey Probe'

function Invoke-Tool([string] $tool, [string[]] $arguments) {
  & $tool @arguments | Out-Host
  if ($LASTEXITCODE -ne 0) { throw "$tool failed with $LASTEXITCODE" }
}

function Start-Probe([string] $program, [string] $log, [string] $mode = 'check') {
  $process = Start-Process $program -ArgumentList @($mode, "`"$log`"") -PassThru -WindowStyle Hidden
  $null = $process.Handle  # Otherwise the exit code is lost.
  if (-not $process.WaitForExit(60000)) {
    Write-Host 'Stopped after a minute'
    $process.Kill()
  } else {
    Write-Host ('Exit code 0x{0:X8}' -f $process.ExitCode)
  }
}

function Read-Log([string] $name, [string] $log) {
  $deadline = (Get-Date).AddSeconds(60)
  while ((Get-Date) -lt $deadline) {
    if ((Test-Path $log) -and (Select-String -Path $log -Pattern '^done=' -Quiet)) { break }
    Start-Sleep -Milliseconds 500
  }
  Write-Host "=== $name"
  if (-not (Test-Path $log)) { throw "$name left no log" }
  Get-Content $log | Out-Host
  if (-not (Select-String -Path $log -Pattern '^done=' -Quiet)) { throw "$name did not finish" }
}

New-Item -ItemType Directory -Force $Work | Out-Null
$Work = (Resolve-Path $Work).Path
$Headers = (Resolve-Path $Headers).Path
$logs = Join-Path $Work 'logs'
New-Item -ItemType Directory -Force $logs | Out-Null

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
$mt = Join-Path $kit.Directory.FullName 'mt.exe'

$exe = Join-Path $Work 'passkey_probe.exe'
$build = Join-Path $Work 'build.cmd'
@"
@echo off
call "$studio\VC\Auxiliary\Build\$variables" >nul || exit /b 1
cl /nologo /std:c++20 /EHsc /W4 /MT /DUNICODE /D_UNICODE /DWIN32_LEAN_AND_MEAN /I "$Headers" /Fo"$Work\\" /Fe"$exe" "$PSScriptRoot\probe.cpp" ole32.lib kernel32.lib > "$Work\build.log" 2>&1 || exit /b 1
"@ | Set-Content -Encoding ascii $build
# Not through a pipe: a helper of the compiler stays and would keep it open.
& cmd.exe /c $build
$built = $LASTEXITCODE
Get-Content (Join-Path $Work 'build.log') | Out-Host
if ($built -ne 0) { throw "Building failed with $built" }

$certificate = New-SelfSignedCertificate -Type Custom -Subject $publisher `
  -KeyUsage DigitalSignature -CertStoreLocation 'Cert:\CurrentUser\My' `
  -NotAfter (Get-Date).AddDays(1) `
  -TextExtension @('2.5.29.37={text}1.3.6.1.5.5.7.3.3', '2.5.29.19={text}')
$public = Join-Path $Work 'probe.cer'
Export-Certificate -Cert $certificate -FilePath $public | Out-Null
Import-Certificate -FilePath $public -CertStoreLocation 'Cert:\LocalMachine\TrustedPeople' | Out-Null

function New-Package([string] $name, [bool] $external) {
  $folder = Join-Path $Work $name
  New-Item -ItemType Directory -Force $folder | Out-Null
  Copy-Item "$PSScriptRoot\..\portableapps\App\AppInfo\appicon_75.png" (Join-Path $folder 'logo.png')
  $values = @{
    '{Name}' = $name
    '{Architecture}' = $(if ($arm) { 'arm64' } else { 'x64' })
    '{Behavior}' = $(if ($external) { 'win32App' } else { 'packagedClassicApp' })
    '{AllowExternal}' = $(if ($external) { '<uap10:AllowExternalContent>true</uap10:AllowExternalContent>' } else { '' })
    '{Unvirtualized}' = $(if ($external) { '<rescap:Capability Name="unvirtualizedResources" />' } else { '' })
  }
  $manifest = Get-Content -Raw "$PSScriptRoot\AppxManifest.xml"
  foreach ($key in $values.Keys) {
    if (-not $manifest.Contains($key)) { throw "$key is not in the manifest" }
    $manifest = $manifest.Replace($key, $values[$key])
  }
  [IO.File]::WriteAllText((Join-Path $folder 'AppxManifest.xml'), $manifest)
  if (-not $external) { Copy-Item $exe $folder }
  $file = Join-Path $Work "$name.msix"
  # Without /nv it refuses a package whose program is somewhere else.
  $arguments = @('pack', '/o', '/d', $folder, '/p', $file)
  if ($external) { $arguments += '/nv' }
  Invoke-Tool $makeappx $arguments
  Invoke-Tool $signtool @('sign', '/fd', 'SHA256', '/sha1', $certificate.Thumbprint, $file)
  return $file
}

$installed = @()
try {
  $log = Join-Path $logs 'plain.log'
  Start-Probe $exe $log
  Read-Log 'plain program' $log

  $store = New-Package 'AuthPassProbe.Store' $false
  Add-AppxPackage -Path $store
  $installed += 'AuthPassProbe.Store'
  $package = Get-AppxPackage 'AuthPassProbe.Store'
  $log = Join-Path $logs 'store.log'
  Invoke-CommandInDesktopPackage -PackageFamilyName $package.PackageFamilyName -AppId 'Probe' `
    -Command (Join-Path $package.InstallLocation 'passkey_probe.exe') -Args "check `"$log`""
  Read-Log 'MSIX, as in the Store' $log
  $log = Join-Path $logs 'store-start.log'
  Start-Probe $exe $log 'start'
  Read-Log 'MSIX, started from outside' $log
  Remove-AppxPackage $package.PackageFullName
  $installed = @()

  # The program names the package it belongs to in its own manifest.
  $beside = Join-Path $Work 'installed'
  New-Item -ItemType Directory -Force $beside | Out-Null
  $program = Join-Path $beside 'passkey_probe.exe'
  Copy-Item $exe $program
  $link = Join-Path $Work 'program.manifest'
  @"
<?xml version="1.0" encoding="utf-8"?>
<assembly manifestVersion="1.0" xmlns="urn:schemas-microsoft-com:asm.v1">
  <assemblyIdentity version="1.0.0.0" name="AuthPassProbe" />
  <msix xmlns="urn:schemas-microsoft-com:msix.v1" publisher="$publisher" packageName="AuthPassProbe.Beside" applicationId="Probe" />
</assembly>
"@ | Set-Content -Encoding ascii $link
  Invoke-Tool $mt @('-nologo', '-manifest', $link, "-outputresource:$program;#1")
  $identity = New-Package 'AuthPassProbe.Beside' $true
  Add-AppxPackage -Path $identity -ExternalLocation $beside
  $installed += 'AuthPassProbe.Beside'
  $log = Join-Path $logs 'beside.log'
  Start-Probe $program $log
  Read-Log 'installer with an identity package' $log
  $log = Join-Path $logs 'beside-start.log'
  Start-Probe $exe $log 'start'
  Read-Log 'installer with an identity package, started from outside' $log
} catch {
  Get-WinEvent -FilterHashtable @{ LogName = 'Application', 'System'; Level = 1, 2, 3; StartTime = (Get-Date).AddMinutes(-5) } -ErrorAction SilentlyContinue |
    Where-Object { $_.Message -match 'probe|5b0f1d1c' } | Select-Object -First 8 |
    ForEach-Object { Write-Host "[$($_.ProviderName) $($_.Id)] $($_.Message)" }
  throw
} finally {
  Get-Process passkey_probe -ErrorAction SilentlyContinue |
    Where-Object { $_.Path -like "$Work*" -or $_.Path -like '*AuthPassProbe*' } | Stop-Process -Force
  foreach ($name in $installed) { Get-AppxPackage $name | Remove-AppxPackage }
  Get-Item "Cert:\LocalMachine\TrustedPeople\$($certificate.Thumbprint)", "Cert:\CurrentUser\My\$($certificate.Thumbprint)" -ErrorAction SilentlyContinue | Remove-Item
}
