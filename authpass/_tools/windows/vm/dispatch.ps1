# Run Command uses SYSTEM. The payload must run only on the test user's desktop.
$ErrorActionPreference = 'Stop'
$job = '@JOB@'
$path = "C:\AuthPassLab\$job.ps1"
$stream = New-Object IO.MemoryStream(,[Convert]::FromBase64String('@DATA@'))
$gzip = New-Object IO.Compression.GZipStream($stream, [IO.Compression.CompressionMode]::Decompress)
$reader = New-Object IO.StreamReader($gzip)
try { $reader.ReadToEnd() | Set-Content -Encoding UTF8 -LiteralPath $path } finally { $reader.Dispose() }
$errors = $null
[void][Management.Automation.Language.Parser]::ParseFile($path, [ref]$null, [ref]$errors)
if ($errors) { throw $errors[0].Message }
$user = "$env:COMPUTERNAME\AuthPassTest"
$principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
$settings = New-ScheduledTaskSettingsSet -ExecutionTimeLimit (New-TimeSpan -Minutes 48)
$action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument "-NoProfile -NonInteractive -WindowStyle Hidden -File $path"
Register-ScheduledTask -TaskName $job -Action $action -Principal $principal -Settings $settings | Out-Null
Start-ScheduledTask -TaskName $job
"Dispatched $job to the test user's desktop"
