# Run from authpass/ after create_release.sh, for Inno Setup only.
$ErrorActionPreference = 'Stop'
$version = '0.9.4'
$sha256 = '6037df37fc263bd1650a1c4949681a9d40ffe991d01f35892a406cb5d103c976'
$target = 'build\_authpass\windows\release\authpass'
$stage = 'build\_authpass\windows\updater'
New-Item -ItemType Directory -Force $stage | Out-Null
$zip = "$stage\WinSparkle.zip"
curl.exe --fail --location --silent --show-error --retry 3 --max-time 180 -o $zip "https://github.com/vslavik/winsparkle/releases/download/v$version/WinSparkle-$version.zip"
if ($LASTEXITCODE -or (Get-FileHash $zip -Algorithm SHA256).Hash -ne $sha256) {
    throw 'WinSparkle download failed verification'
}
Expand-Archive -Path $zip -DestinationPath $stage -Force
$dist = "$stage\WinSparkle-$version"
Copy-Item "$dist\x64\Release\WinSparkle.dll" "$target\WinSparkle.dll"
Copy-Item "$dist\COPYING" "$target\WinSparkle-LICENSE.txt"
Copy-Item "$dist\COPYING.expat" "$target\WinSparkle-expat-LICENSE.txt"
