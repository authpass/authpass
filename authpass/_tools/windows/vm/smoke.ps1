# Fresh English profile. Look for both wide, purple onboarding buttons.
# Flutter does not always publish a Windows UIA tree until a reader attaches.
function Find-Buttons($image) {
    $bmp = [Drawing.Bitmap]::FromFile($image)
    try {
        $x = [int]($bmp.Width * 0.75)
        $start = -1
        for ($y=0; $y -lt $bmp.Height; $y+=2) {
            $c = $bmp.GetPixel($x,$y)
            if ($c.B -gt 120 -and $c.B -gt ($c.G + 40) -and $c.B -gt ($c.R + 32)) {
                if ($start -lt 0) { $start = $y }
            } elseif ($start -ge 0) {
                if ($y - $start -ge 72) { [int](($start + $y) / 2) }
                $start = -1
            }
        }
    } finally { $bmp.Dispose() }
}

Phase 'Launching AuthPass'
# authpass.log.txt, or app.log.txt in 1.10.0 and older.
$log = "$dir\data\Temp\logs\*.log.txt"
if ($revision) { $log = "$dir\data\Temp\development\logs\*.log.txt" }
$app = Start-Process $exe -WorkingDirectory (Split-Path $exe) -PassThru
try {
    $deadline = (Get-Date).AddSeconds(60)
    do {
        Start-Sleep -Milliseconds 750
        $app.Refresh()
        if ($app.HasExited) { throw "Early AuthPass exit $($app.ExitCode)" }
        $window = $app.MainWindowHandle
    } until ($window -ne 0 -or (Get-Date) -ge $deadline)
    if (!$window.ToInt64() -or $app.SessionId -ne $session) { throw 'No AuthPass window in this session' }
    [void][Desktop]::ShowWindow($window,3)
    [void][Desktop]::SetForegroundWindow($window)
    $width = [Windows.Forms.Screen]::PrimaryScreen.Bounds.Width
    do {
        Start-Sleep -Seconds 1
        Capture onboarding
        $buttons = @(Find-Buttons "$out\onboarding.png")
    } until ($buttons.Count -eq 2 -or (Get-Date) -ge $deadline)
    if ($buttons.Count -ne 2) { throw "Expected two onboarding buttons, found $($buttons.Count)" }
    if ((Test-Path $log) -and (Select-String -Quiet -Path $log -SimpleMatch 'opened 0 files with quick unlock')) {
        throw 'File selection was already open before the click'
    }
    Phase "Clicking the first onboarding button in window $window at y=$($buttons[0])"
    Click $window ([int]($width * 0.75)) $buttons[0]
    $deadline = (Get-Date).AddSeconds(30)
    do {
        Start-Sleep -Seconds 1
        $opened = (Test-Path $log) -and (Select-String -Quiet -Path $log -SimpleMatch 'opened 0 files with quick unlock')
    } until ($opened -or (Get-Date) -ge $deadline)
    Capture selection
    if (!$opened) { throw "No SelectFileScreen quick-unlock event in $log" }
    if ([Desktop]::GetForegroundWindow() -ne $window -or @(Find-Buttons "$out\selection.png").Count -eq 2) {
        throw 'AuthPass did not visibly leave onboarding'
    }
    Write-Host 'PASS AuthPass navigated to SelectFileScreen after the desktop click'
} catch {
    Capture failure
    throw
} finally {
    if (!$app.HasExited) {
        [void]$app.CloseMainWindow()
        if (!$app.WaitForExit(5000)) { $app.Kill() }
    }
}
