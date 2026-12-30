# Invoked by check.ps1 on disposable Windows 11 only. Nothing here is uploaded.
$name = 'CodeUX.AuthPass.Standalone'
if (Get-AppxPackage $name) { throw 'Expected a clean machine' }
$target = Join-Path $Work "AuthPass user's folder"
$compiler = Join-Path $Work 'inno.exe'
Invoke-Tool curl.exe @('--fail', '--silent', '--show-error', '--location', '--retry', '3',
    '-o', $compiler, 'https://github.com/jrsoftware/issrc/releases/download/is-6_7_4/innosetup-6.7.4.exe')
if ((Get-FileHash $compiler).Hash -ne 'a549929319f9120716677c685535ca4671e4b937b5fdc87e2585f32d8eb30e8c') {
    throw 'Unexpected Inno Setup download'
}
function Run-Setup($file, $options) {
    $process = Start-Process $file -ArgumentList "$options /SP- /VERYSILENT /SUPPRESSMSGBOXES /NORESTART" -PassThru
    if (!$process.WaitForExit(120000) -or $process.ExitCode) { throw "Setup failed for $file" }
}
Run-Setup $compiler "/CURRENTUSER /DIR=$Work\inno"
$certificate = New-SelfSignedCertificate -Type CodeSigningCert -Subject 'CN=AuthPass CI Only' `
    -CertStoreLocation 'Cert:\CurrentUser\My' -NotAfter (Get-Date).AddDays(1)
$public = Join-Path $Work 'test.cer'
Export-Certificate -Cert $certificate -FilePath $public | Out-Null
Import-Certificate -FilePath $public -CertStoreLocation 'Cert:\LocalMachine\TrustedPeople' | Out-Null
$build = "$PSScriptRoot\..\..\..\build\_authpass\windows"
$stage = "$build\release\authpass"

function Install-Version([int] $number) {
    Write-Host "=== Sign and install standalone build $number"
    New-Item -ItemType Directory -Force $stage | Out-Null
    Get-ChildItem -LiteralPath $App | Copy-Item -Destination $stage -Recurse -Force
    & "$PSScriptRoot\setup.ps1" -App $stage -Release "2.0.0_$number" -Version "2.0.$number.0" `
        -Compiler "$Work\inno\ISCC.exe" -TestThumbprint $certificate.Thumbprint
    $setup = "$build\setup\AuthPass-setup-2.0.0_$number.exe"
    foreach ($file in @($setup, "$stage\authpass.exe", "$stage\authpass-bridge.exe", "$stage\demo_pipe.dll")) {
        if ((Get-AuthenticodeSignature $file).SignerCertificate.Thumbprint -ne $certificate.Thumbprint) {
            throw "Unexpected signature on $file"
        }
    }
    Run-Setup $setup ('/CURRENTUSER /DIR="' + $target + '" /LOG="' + $Work + '\setup.log"')
    if ((Get-AppxPackage $name).Version -ne "2.0.$number.0") {
        Select-String -Path "$Work\setup.log" -Pattern 'identity operation failed'
        throw 'Identity package missing or wrong version'
    }
}
function Test-Activation {
    Invoke-Tool "$Work\client.exe" @()
    $started = @(Get-App)
    if ($started.Count -ne 1) { throw "Expected one provider, found $($started.Count)" }
    if ($started[0].Path -ne "$target\authpass.exe") {
        throw "Unexpected activation path $($started[0].Path)"
    }
    if ($started[0].MainWindowHandle -ne [IntPtr]::Zero) { throw 'Activation showed a window' }
    Wait-For 'Provider closes' 25 { (Get-App).Count -eq 0 }
}
try {
    Install-Version 1
    Test-Activation
    Install-Version 2
    Test-Activation
    Write-Host '=== The open standalone app handles Windows requests'
    # Use the shell as in the Store check. Direct children of the elevated
    # runner can run at a different integrity level than the COM server.
    $package = Get-AppxPackage $name
    Start-Process "shell:AppsFolder\$($package.PackageFamilyName)!AuthPass"
    try {
        Wait-For 'Main window' 50 {
            @(Get-App | Where-Object {
                $_.Path -eq "$target\authpass.exe" -and $_.MainWindowHandle -ne [IntPtr]::Zero
            }).Count -eq 1
        }
        $process = Get-App
        Start-Sleep -Seconds 10
        Invoke-Tool "$Work\client.exe" @()
        if (@(Get-App).Count -ne 1 -or $process.HasExited) { throw 'Expected the original app' }
    } finally {
        Get-App | Where-Object { $_.Path -eq "$target\authpass.exe" } | Stop-Process -Force
        Wait-For 'App closes before uninstall' 15 { (Get-App).Count -eq 0 }
        Run-Setup "$target\unins000.exe" ''
        if (Get-AppxPackage $name) { throw 'Identity survived uninstall' }
        Write-Host 'Standalone identity removed'
    }
    Write-Host 'Standalone installation, upgrade, activation and removal passed'
} finally {
    Get-App | Where-Object { $_.Path -eq "$target\authpass.exe" } | Stop-Process -Force
    Get-AppxPackage $name | Remove-AppxPackage
    Get-Item "Cert:\LocalMachine\TrustedPeople\$($certificate.Thumbprint)", "Cert:\CurrentUser\My\$($certificate.Thumbprint)" -ErrorAction SilentlyContinue | Remove-Item
}
