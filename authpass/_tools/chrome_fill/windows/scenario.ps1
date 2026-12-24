# Run through the disposable Windows GUI controller with --revision.
$ErrorActionPreference = 'Stop'
if ($env:USERNAME -ne 'AuthPassTest' -or !$source -or !$revision) {
    throw 'Expected a disposable AuthPass GUI source build'
}
$env:PATH = "$env:USERPROFILE\flutter\bin;C:\Program Files\Git\cmd;C:\Program Files\Git\usr\bin;$env:PATH"
$env:PUB_CACHE = "$env:USERPROFILE\pub"
$env:CI = 'true'
$env:FLUTTER_SUPPRESS_ANALYTICS = 'true'
$node = "$work\node.exe"
Phase 'Fetching pinned Node.js for the smoke driver'
curl.exe --fail --silent --show-error --retry 3 --max-time 120 -o $node https://nodejs.org/dist/v22.24.0/win-x64/node.exe
if ($LASTEXITCODE -or (Get-FileHash $node).Hash -ne 'f691be7921d1e32d13307f3ed4ef16958d2ea36b69586c5a51043cbd220ca825') {
    throw 'Failed Node verification'
}
Phase 'Fetching pinned 0.4.0 extension for the upgrade check'
git.exe -C $source fetch --depth 1 origin 0366ccb7911916de34a95de2104a08ae0752475f
if ($LASTEXITCODE) { throw 'Failed to fetch the previous client' }
$env:AUTHPASS_TEST_UPGRADE = '1'
Phase 'Building Windows AuthPass with Chrome integration'
& "$source\authpass\_tools\chrome_fill\windows\preview.ps1" -Work $work -SmokeOutput $out

Phase 'Verifying the interactive kit with Windows Hello unavailable'
$env:PATH = "$work;$env:PATH"
$kit = "$work\beta\portable"
& "$source\authpass\_tools\chrome_fill\windows\preview.ps1" -Work "$work\beta" -BuildOnly
foreach ($file in 'sample.mjs','fixture.html','BETA.md','extension\manifest.json','App\AuthPass\authpass-bridge.exe') {
    if (!(Test-Path "$kit\$file")) { throw "Missing $file" }
}
$app = Start-Process "$kit\App\AuthPass\authpass.exe" -WorkingDirectory "$kit\App\AuthPass" -PassThru
try {
    $deadline = (Get-Date).AddSeconds(60)
    do {
        Start-Sleep -Seconds 1
        $app.Refresh()
        if ($app.HasExited) { throw 'Interactive beta exited early' }
    } until ($app.MainWindowHandle -ne 0 -or (Get-Date) -ge $deadline)
    $window = $app.MainWindowHandle
    if (!$window) { throw 'Missing AuthPass window' }
    [void][Desktop]::ShowWindow($window,3)
    [void][Desktop]::SetForegroundWindow($window)
    Start-Sleep -Seconds 10
    # Windows can refuse to focus a new window after the browser tests, but
    # not a real click. Use the empty area below the title.
    $screen = [Windows.Forms.Screen]::PrimaryScreen.Bounds
    Click $window ([int]($screen.Width / 2)) 170
    Start-Sleep -Seconds 1
    Capture app
    if ([Desktop]::GetForegroundWindow() -ne $window) { throw 'AuthPass lost focus' }
    # Use the visible Chrome autofill button on the maximized test desktop.
    # A synthetic shortcut can be ignored before Flutter receives focus.
    Click $window ([int]($screen.Width / 2)) 43
    Start-Sleep -Seconds 2
    Capture hello
    if ((Get-FileHash "$out\app.png").Hash -eq (Get-FileHash "$out\hello.png").Hash) {
        throw 'Chrome autofill panel did not open'
    }
    if (Test-Path 'HKCU:\Software\Google\Chrome\NativeMessagingHosts\app.authpass.demo') {
        throw 'Unexpected automatic host registration'
    }
} finally {
    if (!$app.HasExited) {
        [void]$app.CloseMainWindow()
        if (!$app.WaitForExit(15000)) { $app.Kill() }
    }
}
