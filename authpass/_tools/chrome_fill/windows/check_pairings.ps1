param([string]$Library, [string]$Work)
$ErrorActionPreference = 'Stop'
if ($env:USERNAME -ne 'AuthPassTest') { throw 'Expected disposable Windows test account' }

# The DLL resolves the calling executable's directory. Use two small
# processes beside copies of the real library with the same extension ID.
$one = New-Item -ItemType Directory -Path "$Work\First copy"
$two = New-Item -ItemType Directory -Path "$Work\Second copy"
$compiler = New-Object System.CodeDom.Compiler.CompilerParameters
$compiler.CompilerOptions = '/platform:x64'
$compiler.OutputAssembly = "$one\probe.exe"
$compiler.GenerateExecutable = $true
$compiler.GenerateInMemory = $false
Add-Type -CompilerParameters $compiler -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
class Probe {
    [DllImport("demo_pipe.dll")] static extern int remember(byte[] data, uint length);
    [DllImport("demo_pipe.dll")] static extern int restore([Out] byte[] buffer);
    [DllImport("demo_pipe.dll")] static extern int forget(int failDelete);
    public static int Main(string[] args) {
        var buffer = new byte[4096];
        switch (args[0]) {
            case "empty": return restore(buffer) == 0 ? 0 : 1;
            case "save": return remember(new byte[] { byte.Parse(args[1]) }, 1) == 1 ? 0 : 1;
            case "read": return restore(buffer) == 1 && buffer[0] == byte.Parse(args[1]) ? 0 : 1;
            case "clear": return forget(0) == 1 ? 0 : 1;
            default: return 2;
        }
    }
}
'@
Copy-Item "$one\probe.exe" $two.FullName
Copy-Item $Library $one.FullName
Copy-Item $Library $two.FullName
function Assert-Pairing($folder, $operation, $sample = 0) {
    & "$folder\probe.exe" $operation $sample
    if ($LASTEXITCODE) { throw "Pairing isolation failed during $operation in $folder" }
}
Assert-Pairing $one save 1
Assert-Pairing $two empty
Assert-Pairing $two save 2
Assert-Pairing $one read 1
Assert-Pairing $two clear
Assert-Pairing $one read 1
Assert-Pairing $one save 3
Assert-Pairing $two empty
Assert-Pairing $one clear
Assert-Pairing $one empty
Write-Host 'Verified independent pairing, updates and disconnects across Windows installations'
