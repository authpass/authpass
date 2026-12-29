param([string]$Build, [string]$Work, [string]$OutputDir)
$ErrorActionPreference = 'Stop'
if ($env:USERNAME -ne 'AuthPassTest') { throw 'Disposable desktop required' }
$firefox = 'C:\Program Files\Mozilla Firefox\firefox.exe'
$cert = Get-AuthenticodeSignature $firefox
if ($cert.Status -ne 'Valid' -or $cert.SignerCertificate.Subject -notlike '*CN=Mozilla Corporation,*') {
    throw 'Expected machine-installed Firefox'
}
$key = 'HKCU:\Software\Mozilla\NativeMessagingHosts\app.authpass.demo'
if (Test-Path $key) { throw 'Existing Mozilla registration' }
$manifest = "$Build\app.authpass.demo.firefox.json"
$env:AUTHPASS_FIREFOX_SMOKE = '1'
try {
    Set-Location $Work
    $driver = "$PSScriptRoot\check.mjs"
    Phase 'Verifying Firefox and AuthPass with two sample vaults'
    cmd.exe /d /c "$Work\node.exe $driver ""$firefox"" $Work $OutputDir $Build > $OutputDir\driver.log 2>&1"
    if ($LASTEXITCODE) { throw 'Firefox check failed. See driver.log.' }
    Set-Location "$PSScriptRoot\..\..\..\authpass"
    & dart.bat _tools/chrome_fill/check_saved_login.dart $Build
    if ($LASTEXITCODE) { throw 'Vault contents check failed' }
} finally {
    if (Test-Path $key) {
        $current = Get-Item $key
        if ($current.GetValue('') -eq $manifest -and $current.GetValue('AuthPassRegisteredPath') -eq $manifest) {
            Remove-Item $key
        } elseif (!$current.ValueCount -and !$current.SubKeyCount) {
            Remove-Item $key
        }
    }
    if (Test-Path $key) { throw 'Registration cleanup failed' }
    Write-Host 'Verified Firefox registration cleanup'
}
