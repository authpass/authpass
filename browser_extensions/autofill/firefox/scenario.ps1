# Windows GUI controller --revision --patch --scenario, isolated desktop only.
$ErrorActionPreference = 'Stop'
if ($env:USERNAME -ne 'AuthPassTest' -or !$source -or !$revision) {
    throw 'Expected a disposable AuthPass GUI source build'
}
$env:PATH = "$env:USERPROFILE\flutter\bin;C:\Program Files\Git\cmd;C:\Program Files\Git\usr\bin;$env:PATH"
$env:PUB_CACHE = "$env:USERPROFILE\pub"
$env:CI = 'true'
$env:FLUTTER_SUPPRESS_ANALYTICS = 'true'
$node = "$work\node.exe"
curl.exe -fsSL --retry 3 --max-time 120 -o $node https://nodejs.org/dist/v22.24.0/win-x64/node.exe
if ($LASTEXITCODE -or (Get-FileHash $node).Hash -ne 'f691be7921d1e32d13307f3ed4ef16958d2ea36b69586c5a51043cbd220ca825') {
    throw 'Failed Node verification'
}
Phase 'Building Windows AuthPass with both native hosts'
& "$source\authpass\_tools\chrome_fill\windows\preview.ps1" -Work $work -SmokeOutput $out -FirefoxPreview
