# Run via windows-vm-test.sh --revision <commit> --scenario <this file>.
# Use the same portable directory across two independent app processes.
$env:PATH = "C:\Program Files\Git\cmd;$env:USERPROFILE\flutter\bin;$env:PATH"
$env:PUB_CACHE = "$env:USERPROFILE\pub"
$env:FLUTTER_SUPPRESS_ANALYTICS = 'true'
$env:CI = 'true'
Set-Location "$source\authpass"
$testExe = "$source\authpass\build\windows\x64\runner\Debug\authpass.exe"
$data = "$source\authpass\build\windows\x64\data\AppData\windows-auto-lock-test"
$copy = Join-Path $data 'recovery-v1-Zml4dHVyZQ=='
$fixture = Join-Path $data 'fixture.kdbx'

function Invoke-FlutterCheck($name, $arguments) {
    Phase "Testing $name"
    $log = "$work\$name.log"
    & cmd.exe /d /c "flutter test --no-pub -r expanded $arguments > $log 2>&1"
    $code = $LASTEXITCODE
    $summary = Select-String -Path $log -Pattern 'All tests passed!' | Select-Object -Last 1
    if ($code -ne 0 -or !$summary) {
        Get-Content $log -Tail 100 | Set-Content "$out\$name.log"
        throw "$name failed (exit $code). See $name.log"
    }
    Write-Host "$name $($summary.Line)"
}

function Get-TestApp {
    Get-Process -Name authpass -ErrorAction SilentlyContinue |
        Where-Object { $_.SessionId -eq $session -and $_.Path -eq $testExe }
}

if (Get-TestApp) { throw 'Another test is using this executable' }
try {
    $desktop = '-d windows --dart-define=AUTHPASS_PORTABLE=true --dart-define=AUTHPASS_WIN_AUTOUPDATE=false integration_test/desktop_auto_lock_test.dart'
    $env:AUTHPASS_TEST_RECOVERY_PHASE = 'lock'
    Invoke-FlutterCheck 'lock' $desktop
    if (Get-TestApp) { throw 'The locking process did not exit' }
    $bytes = [IO.File]::ReadAllBytes($copy)
    if ($bytes.Length -lt 12 -or [BitConverter]::ToString($bytes, 0, 8) -ne '03-D9-A2-9A-67-FB-4B-B5') {
        throw 'Missing KDBX header'
    }
    if (!(Test-Path $fixture)) { throw 'Original fixture missing after lock' }
    Write-Host "Verified KDBX recovery file after app exit ($($bytes.Length) bytes)"
    $env:AUTHPASS_TEST_RECOVERY_PHASE = 'restore'
    Invoke-FlutterCheck 'restore' $desktop
    $signals = Select-String -Path "$work\restore.log" -SimpleMatch 'Verified Windows session, disconnect, suspend, cover and missed suspend with Never'
    if (!$signals) { throw 'Windows native signal checks did not finish' }
    Write-Host $signals[-1].Line
    if (Test-Path $copy) { throw 'Recovery file survived a successful save' }
    if (Test-Path $fixture) { throw 'Fixture cleanup incomplete' }
    Write-Host 'Fresh process restored pending fields, saved, reopened and verified the original'
    Invoke-FlutterCheck 'policy' 'test/bloc/auto_lock_test.dart test/ui/widgets/app_auto_lock_test.dart test/kdbx_bloc_reload_test.dart'
} finally {
    Get-TestApp | Stop-Process -Force
}
