# EC2Launch runs this once as SYSTEM. Only install vendor tools here.
$ErrorActionPreference = 'Stop'
$root = 'C:\AuthPassLab'
$expires = (Get-Date).AddMinutes(@MINUTES@)
$login = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon'
try {
    $poweroff = New-ScheduledTaskAction -Execute "$env:SystemRoot\System32\shutdown.exe" -Argument '/s /f /t 0'
    $deadline = New-ScheduledTaskTrigger -Once -At $expires
    $settings = New-ScheduledTaskSettingsSet -StartWhenAvailable
    Register-ScheduledTask -TaskName AuthPassExpiry -Action $poweroff -Trigger $deadline -Settings $settings -User SYSTEM | Out-Null
} catch {
    shutdown.exe /s /t 60
    throw
}

function Fetch($url, $name, $sha, $publisher) {
    curl.exe --fail --silent --show-error --location --retry 3 --max-time 900 --output $name $url
    if ($LASTEXITCODE) { throw "Download failed: $name" }
    if ($sha) {
        if ((Get-FileHash $name).Hash -ne $sha) { throw "Bad checksum: $name" }
    } else {
        $cert = Get-AuthenticodeSignature $name
        if ($cert.Status -ne 'Valid' -or $cert.SignerCertificate.Subject -notlike "*CN=$publisher,*") {
            throw "Bad publisher: $name"
        }
    }
}

try {
    New-Item -ItemType Directory -Path $root | Out-Null
    Set-Location $root
    'Installing Git' | Set-Content phase
    Fetch 'https://github.com/git-for-windows/git/releases/download/v2.56.1.windows.2/Git-2.56.1.2-64-bit.exe' git.exe '4666c08263a3d9e2b2631cc27a4b4b4fac67ce9815470b8fe10219dc09bd8b1f'
    $git = Start-Process "$root\git.exe" '/VERYSILENT /NORESTART /NOCANCEL /SP-' -Wait -PassThru
    if ($git.ExitCode) { throw "Git installer exit $($git.ExitCode)" }

    'Installing Visual Studio and fetching Flutter' | Set-Content phase
    Fetch 'https://aka.ms/vs/17/release/vs_buildtools.exe' vs_buildtools.exe $null 'Microsoft Corporation'
    $argsVS = '--quiet --wait --norestart --nocache --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended --add Microsoft.VisualStudio.Component.VC.CMake.Project'
    $vs = Start-Process "$root\vs_buildtools.exe" $argsVS -PassThru
    Fetch 'https://storage.googleapis.com/flutter_infra_release/releases/@ARCHIVE@' flutter.zip '@SHA@'
    Fetch 'https://authpass-data.codeux.design/data/artifacts/AuthPass-portable-1.9.14_2385.zip' portable.zip '90d8a970ba875e67cf998192dc95dc4034afe25a9aad01f24a27df04cfab022a'
    Fetch 'https://dl.google.com/dl/chrome/install/googlechromestandaloneenterprise64.msi' chrome.msi $null 'Google LLC'
    $vs.WaitForExit()
    if ($vs.ExitCode -notin 0,3010) { throw "VS installer exit $($vs.ExitCode)" }
    'Installing Chrome' | Set-Content phase
    $chrome = Start-Process msiexec.exe "/i $root\chrome.msi /qn /norestart /L*v $root\chrome.log" -Wait -PassThru
    if ($chrome.ExitCode -notin 0,3010) { throw "Chrome installer exit $($chrome.ExitCode)" }

    # Never send the temporary password to CloudFormation, Run Command or a log.
    'Preparing a one-time console session' | Set-Content phase
    $name = 'AuthPassTest'
    $random = New-Object byte[] 32
    [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($random)
    $pw = [Convert]::ToBase64String($random) + 'aA1!'
    New-LocalUser -Name $name -Password (ConvertTo-SecureString $pw -AsPlainText -Force) -AccountExpires $expires | Out-Null
    if (!(Get-LocalGroupMember Users | Where-Object Name -eq "$env:COMPUTERNAME\$name")) {
        Add-LocalGroupMember Users $name
    }

    # Clear the one-use setting at sign-in, or after ten minutes if it fails.
    $cleanup = @'
$ErrorActionPreference = 'Stop'
$key = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Winlogon'
Set-ItemProperty $key AutoAdminLogon '0'
Remove-ItemProperty $key DefaultPassword -ErrorAction SilentlyContinue
if ((Get-Item $key).GetValueNames() -contains 'DefaultPassword') { throw 'Cleanup failed' }
Remove-ItemProperty $key AutoLogonCount -ErrorAction SilentlyContinue
'Cleared' | Set-Content C:\AuthPassLab\cleared
'@
    $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($cleanup))
    $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -NonInteractive -EncodedCommand $encoded"
    $atLogin = New-ScheduledTaskTrigger -AtLogOn -User "$env:COMPUTERNAME\$name"
    $fallback = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(10)
    Register-ScheduledTask -TaskName AuthPassClear -Action $action -Trigger $atLogin,$fallback -User SYSTEM -Settings $settings | Out-Null
    Set-ItemProperty $login DefaultUserName $name
    Set-ItemProperty $login DefaultDomainName $env:COMPUTERNAME
    Set-ItemProperty $login DefaultPassword $pw
    New-ItemProperty $login AutoLogonCount -PropertyType DWord -Value 1 -Force | Out-Null
    Set-ItemProperty $login AutoAdminLogon '1'
    'Restarting into the test desktop' | Set-Content phase
    shutdown.exe /r /t 5 /f
    if ($LASTEXITCODE) { throw 'Restart failed' }
} catch {
    Remove-ItemProperty $login DefaultPassword -ErrorAction SilentlyContinue
    Set-ItemProperty $login AutoAdminLogon '0'
    "FAILED: $($_.Exception.Message)" | Set-Content "$root\phase"
    throw
}
