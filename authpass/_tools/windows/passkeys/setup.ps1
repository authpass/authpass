# Run after create_release.sh. Only the staged copy of the runner is modified.
[CmdletBinding(DefaultParameterSetName='Azure')]
param(
    [Parameter(Mandatory)] [string] $App,
    [Parameter(Mandatory)] [ValidatePattern('^\d+\.\d+\.\d+_\d+$')] [string] $Release,
    [Parameter(Mandatory)] [version] $Version,
    [Parameter(Mandatory)] [string] $Compiler,
    [Parameter(Mandatory, ParameterSetName='Azure')] [string] $Dlib,
    [Parameter(Mandatory, ParameterSetName='Azure')] [string] $Metadata,
    [Parameter(Mandatory, ParameterSetName='Test')] [string] $TestThumbprint
)
$ErrorActionPreference = 'Stop'
$App = (Resolve-Path -LiteralPath $App).Path
$work = Join-Path (Split-Path $App) 'identity'
$folder = Join-Path $work 'package'
New-Item -ItemType Directory -Force $folder | Out-Null
$kit = Get-ChildItem "${env:ProgramFiles(x86)}\Windows Kits\10\bin\10.*\x64\makeappx.exe" |
    Sort-Object { [version] $_.Directory.Parent.Name } | Select-Object -Last 1
if (!$kit) { throw 'Windows SDK required' }
$tools = $kit.Directory.FullName
function Invoke-Tool($file, $arguments) {
    & $file @arguments | Out-Host
    if ($LASTEXITCODE) { throw "$file failed with $LASTEXITCODE" }
}

if ($PSCmdlet.ParameterSetName -eq 'Test') {
    $sign = @('/sha1', $TestThumbprint)
} else {
    $sign = @('/tr', 'http://timestamp.acs.microsoft.com', '/td', 'SHA256',
              '/dlib', $Dlib, '/dmdf', $Metadata)
}
function Protect-File($path) {
    Invoke-Tool "$tools\signtool.exe" (@('sign', '/fd', 'SHA256') + $sign + $path)
    if (!$TestThumbprint) {
        Invoke-Tool "$tools\signtool.exe" @('verify', '/pa', $path)
    }
}

# Get the exact distinguished name, including any punctuation, from a signed
# executable. Azure rotates the actual certificate without changing this name.
$bridge = Join-Path $App 'authpass-bridge.exe'
Protect-File $bridge
$publisher = (Get-AuthenticodeSignature -LiteralPath $bridge).SignerCertificate.Subject
if (!$publisher) { throw 'Missing AuthPass signing identity' }
Protect-File "$App\demo_pipe.dll"
$manifest = [xml](Get-Content -Raw "$PSScriptRoot\standalone.xml")
$identity = $manifest.Package.Identity
$identity.Publisher = $publisher
$identity.Version = $Version.ToString()
$manifest.Save("$folder\AppxManifest.xml")
Copy-Item "$PSScriptRoot\..\portableapps\App\AppInfo\appicon_75.png" "$folder\logo.png" -Force

# Retain the runner's DPI, compatibility and elevation settings.
$exe = Join-Path $App 'authpass.exe'
$link = Join-Path $work 'runner.manifest'
Invoke-Tool "$tools\mt.exe" @('-nologo', "-inputresource:$exe;#1", "-out:$link")
$runner = New-Object System.Xml.XmlDocument
$runner.Load($link)
if ($runner.GetElementsByTagName('msix').Count) { throw 'Expected a fresh runner' }
$element = $runner.CreateElement('msix', 'urn:schemas-microsoft-com:msix.v1')
$element.SetAttribute('publisher', $publisher)
$element.SetAttribute('packageName', $identity.Name)
$element.SetAttribute('applicationId', $manifest.Package.Applications.Application.Id)
[void]$runner.DocumentElement.AppendChild($element)
$runner.Save($link)
Invoke-Tool "$tools\mt.exe" @('-nologo', '-manifest', $link, "-outputresource:$exe;#1")
Protect-File $exe

$package = Join-Path $App 'AuthPass.Identity.msix'
# External executables deliberately live outside the package.
Invoke-Tool $kit.FullName @('pack', '/o', '/nv', '/d', $folder, '/p', $package)
Protect-File $package

function Encode([string] $value) {
    return [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($value))
}
# Embed both commands in Setup, so uninstall never executes a loose script.
$source = Get-Content -Raw "$PSScriptRoot\register.ps1"
$common = '$subject = ''' + (Encode $publisher) + '''; $version = ''' + $Version + '''; '
$install = Encode ('$install = $true; ' + $common + $source)
$remove = Encode ('$install = $false; ' + $common + $source)
Invoke-Tool $Compiler @('/Q', "/DMyAppVersion=$Release", "/DPasskeyInstall=$install",
    "/DPasskeyRemove=$remove", "$PSScriptRoot\..\AuthPassSetup.iss")
$setup = "$PSScriptRoot\..\..\..\build\_authpass\windows\setup\AuthPass-setup-$Release.exe"
Protect-File $setup
