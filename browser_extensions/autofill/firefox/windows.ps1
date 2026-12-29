# Generate with windows_scenario.mjs. Use only in the disposable GUI runner.
$ErrorActionPreference = 'Stop'
if ($env:USERNAME -ne 'AuthPassTest' -or !$work -or !$out) { throw 'Expected the test desktop' }
$key = 'HKCU:\Software\Mozilla\NativeMessagingHosts\app.authpass.demo'
if (Test-Path $key) { throw 'Existing Mozilla registration' }
$env:PATH = "$work;C:\Program Files\Git\usr\bin;$env:PATH"
Phase 'Extracting Firefox preview and synthetic driver'
[IO.File]::WriteAllBytes("$work\preview.tar.gz", [Convert]::FromBase64String('@ARCHIVE@'))
& "$env:SystemRoot\System32\tar.exe" -xzf "$work\preview.tar.gz" -C $work
if ($LASTEXITCODE) { throw 'Could not extract test files' }
function Download($url, $name, $sha) {
    curl.exe -fsSL --retry 2 --max-time 120 -o "$work\$name" $url
    if ($LASTEXITCODE) { throw "Download failed for $name" }
    if ($sha -and (Get-FileHash "$work\$name").Hash -ne $sha) { throw "Bad checksum for $name" }
}
Phase 'Fetching pinned Node, 7zr and Mozilla Firefox'
Download 'https://nodejs.org/dist/v22.24.0/win-x64/node.exe' 'node.exe' 'f691be7921d1e32d13307f3ed4ef16958d2ea36b69586c5a51043cbd220ca825'
Download 'https://github.com/ip7z/7zip/releases/download/26.06/7zr.exe' '7zr.exe' 'e80db2dad715a6c5adabe292d31ed54e11f4e9b99ca349827b50573b175891bc'
Download 'https://download.mozilla.org/?product=firefox-latest-ssl&os=win64&lang=en-US' 'installer.exe'
function Verify-Mozilla($path) {
    $cert = Get-AuthenticodeSignature $path
    if ($cert.Status -ne 'Valid' -or $cert.SignerCertificate.Subject -notlike '*CN=Mozilla Corporation,*') {
        throw 'Invalid Mozilla signature'
    }
}
Verify-Mozilla "$work\installer.exe"
& "$work\7zr.exe" x -y "-o$work\browser" "$work\installer.exe"
if ($LASTEXITCODE) { throw 'Failed to extract Firefox' }
$firefox = "$work\browser\core\firefox.exe"
Verify-Mozilla $firefox
Phase 'Preparing isolated Firefox native messaging fixture'
$env:AUTHPASS_FIREFOX_FIXTURE = "$work\fixture.exe"
Add-Type -OutputAssembly $env:AUTHPASS_FIREFOX_FIXTURE -OutputType ConsoleApplication -TypeDefinition @'
using System;
using System.IO;
using System.Diagnostics;
class NativeFixture {
    static int Main(string[] args) {
        string work = AppDomain.CurrentDomain.BaseDirectory;
        string folder = Path.Combine(work, "firefox-test");
        string manifest = Path.Combine(folder, @"NativeMessagingHosts\app.authpass.demo.json");
        string log = Path.Combine(work, @"out\fixture.log");
        if (args.Length != 2 || args[0] != manifest || args[1] != "autofill@authpass.app") {
            File.AppendAllText(log, "Rejected arguments: " + args.Length + " path match " +
                (args.Length > 0 && args[0] == manifest) + "\n");
            return 64;
        }
        File.AppendAllText(log, "Verified caller arguments\n");
        var input = new BinaryReader(Console.OpenStandardInput());
        int size = input.ReadInt32();
        if (size <= 0 || size > 65536) return 65;
        byte[] message = input.ReadBytes(size);
        if (message.Length != size) return 66;
        var start = new ProcessStartInfo(Path.Combine(work, "node.exe"),
            "\"" + Path.Combine(folder, "fixture.mjs") + "\" \"" + manifest + "\" autofill@authpass.app");
        start.UseShellExecute = false;
        start.CreateNoWindow = true;
        start.RedirectStandardInput = true;
        start.RedirectStandardOutput = true;
        using (var child = Process.Start(start)) {
            using (var writer = new BinaryWriter(child.StandardInput.BaseStream)) {
                writer.Write(size);
                writer.Write(message);
            }
            var output = Console.OpenStandardOutput();
            child.StandardOutput.BaseStream.CopyTo(output);
            output.Flush();
            child.WaitForExit();
            File.AppendAllText(log, "Relay exit " + child.ExitCode + "\n");
            // Keep the host alive until Firefox closes its end of the port.
            // Each connection handles exactly one request.
            if (child.ExitCode == 0) input.BaseStream.ReadByte();
            return child.ExitCode;
        }
    }
}
'@
$manifest = "$work\firefox-test\NativeMessagingHosts\app.authpass.demo.json"
New-Item $key -Force | Out-Null
try {
    Set-Item $key -Value $manifest
    if ((Get-Item $key).GetValue('') -ne $manifest) { throw 'Registry path mismatch' }
    Phase 'Testing Firefox toolbar, pairing and cancellation with synthetic data'
    # PowerShell transcripts can omit the output of native programs.
    Set-Location $work
    & "$env:SystemRoot\System32\cmd.exe" /d /c '.\node.exe browser_extensions\autofill\firefox\check.mjs .\browser\core\firefox.exe . out > out\driver.log 2>&1'
    if ($LASTEXITCODE) { throw 'Firefox scenario failed. See driver.log and fixture.log.' }
    foreach ($name in 'connected','login') {
        if (!(Test-Path "$out\$name.png")) { throw "Missing $name screenshot" }
    }
} finally {
    if ((Get-Item $key).GetValue('') -eq $manifest) { Remove-Item $key }
    if (Test-Path $key) { throw 'Fixture registration remained' }
    Write-Host 'Removed test registration'
}
