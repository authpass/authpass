Phase 'Checking headed Chrome with a local synthetic page'
$browser = 'C:\Program Files\Google\Chrome\Application\chrome.exe'
$html = @'
<!doctype html><title>AuthPass GUI ready</title>
<button style="position:fixed;inset:0;background:#dddafa;font:28px system-ui"
 onclick="document.title='AuthPass GUI clicked';this.textContent='Click received'">AuthPass browser check</button>
'@
$html | Set-Content "$work\check.html" -Encoding UTF8
$url = ([Uri]"$work\check.html").AbsoluteUri
$proc = Start-Process $browser "--no-first-run --no-default-browser-check --user-data-dir=$work\browser --app=$url" -PassThru
try {
    $deadline = (Get-Date).AddSeconds(40)
    do {
        Start-Sleep -Milliseconds 500
        $proc.Refresh()
    } until ($proc.MainWindowTitle -like 'AuthPass GUI ready*' -or (Get-Date) -gt $deadline)
    if ($proc.MainWindowTitle -notlike 'AuthPass GUI ready*') { throw "Chrome did not show the test page: $($proc.MainWindowTitle)" }
    $handle = $proc.MainWindowHandle
    [void][Desktop]::ShowWindow($handle,3)
    [void][Desktop]::SetForegroundWindow($handle)
    Start-Sleep 1
    $bounds = [Windows.Forms.Screen]::PrimaryScreen.Bounds
    Click $handle ([int]($bounds.Width / 2)) ([int]($bounds.Height / 2))
    Start-Sleep 2
    $proc.Refresh()
    if ($proc.MainWindowTitle -notlike 'AuthPass GUI clicked*') { throw 'Chrome did not receive the click' }
    Capture chrome
    Write-Host 'PASS Chrome received a real desktop click'
} catch {
    Capture chrome-failure
    throw
} finally {
    if (!$proc.HasExited) { [void]$proc.CloseMainWindow(); [void]$proc.WaitForExit(5000) }
}
