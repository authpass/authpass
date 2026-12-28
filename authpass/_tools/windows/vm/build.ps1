# Run entirely as AuthPassTest. Short paths matter for MSBuild and native plugins.
Phase "Fetching authpass/authpass $revision"
$source = "$env:USERPROFILE\$job"
$tools = "$env:USERPROFILE\flutter"
$env:PATH = "C:\Program Files\Git\cmd;$tools\bin;$env:PATH"
$env:PUB_CACHE = "$env:USERPROFILE\pub"
$env:FLUTTER_SUPPRESS_ANALYTICS = 'true'
$env:CI = 'true'
$env:GIT_TERMINAL_PROMPT = '0'
function Git-Checked {
    & git.exe @args
    if ($LASTEXITCODE) { throw "Git failed: $($args[0])" }
}
Git-Checked init -q $source
Set-Location $source
Git-Checked config core.autocrlf false
Git-Checked config core.longpaths true
Git-Checked remote add origin https://github.com/authpass/authpass.git
Git-Checked fetch --depth 1 origin $revision
Git-Checked checkout -q --detach FETCH_HEAD
if ((git.exe rev-parse HEAD) -ne $revision) { throw 'Wrong checkout' }
Git-Checked submodule update --init --depth 1 -- deps/diac deps/autofill_service deps/authpass-cloud
if ($diff) {
    $packed = [IO.MemoryStream]::new([Convert]::FromBase64String($diff))
    $unpacked = [IO.Compression.GZipStream]::new($packed, [IO.Compression.CompressionMode]::Decompress)
    $file = [IO.File]::Create("$work\changes.patch")
    try { $unpacked.CopyTo($file) } finally { $file.Dispose() }
    Git-Checked apply --check "$work\changes.patch"
    Git-Checked apply "$work\changes.patch"
}
Set-Location "$source\authpass"
if (!(Test-Path "$tools\bin\flutter.bat")) {
    Phase 'Extracting verified Flutter SDK'
    tar.exe -xf C:\AuthPassLab\flutter.zip -C $env:USERPROFILE
    if ($LASTEXITCODE) { throw 'Flutter extraction failed' }
}
Phase 'Resolving dependencies'
cmd.exe /d /c "flutter pub get > $work\pub.log 2>&1"
if ($LASTEXITCODE) {
    $msg = Get-Content "$work\pub.log" -Raw
    if ($msg -notmatch 'symlink support|Developer Mode|privilege is not held') {
        Get-Content "$work\pub.log" -Tail 15
        throw 'flutter pub get failed'
    }
    # Standard accounts cannot create symbolic links. Junctions do not require
    # Developer Mode. Use only plugins from this fresh checkout's own manifest.
    $plugins = (Get-Content .flutter-plugins-dependencies -Raw | ConvertFrom-Json).plugins
    if (!$plugins.windows) { throw 'No Windows plugin manifest' }
    # Flutter checks both desktop projects even when only building Windows.
    foreach ($platform in 'windows','linux') {
        if (!(Test-Path $platform)) { continue }
        $links = "$source\authpass\$platform\flutter\ephemeral\.plugin_symlinks"
        New-Item -ItemType Directory -Force $links | Out-Null
        foreach ($plugin in $plugins.$platform) {
            if ($plugin.name -notmatch '^\w+$') { throw 'Invalid plugin name' }
            $dest = Join-Path $links $plugin.name
            if (!(Test-Path $dest)) {
                New-Item -ItemType Junction -Path $dest -Target $plugin.path | Out-Null
            }
        }
    }
}
Phase 'Building Windows development app'
cmd.exe /d /c "flutter build windows --debug --no-pub --dart-define=AUTHPASS_PORTABLE=true --dart-define=AUTHPASS_WIN_AUTOUPDATE=false -t lib/env/development.dart > $work\build.log 2>&1"
$result = $LASTEXITCODE
Get-Content "$work\build.log" -Tail 20
if ($result) { throw "Windows build failed: $result" }
$dir = "$source\authpass\build\windows\x64"
$exe = "$dir\runner\Debug\authpass.exe"
Set-Location $work
