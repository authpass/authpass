# Embedded in Setup and its uninstaller. Inno sets the working directory to
# {app}, keeping paths (including quotes and $) out of PowerShell source.
# Setup supplies $install, $subject and $version at compile time.
$ErrorActionPreference = 'Stop'
$root = (Get-Location).ProviderPath
$name = 'CodeUX.AuthPass.Standalone'
$publisher = [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($subject))
$manager = [Windows.Management.Deployment.PackageManager,Windows.Management.Deployment,ContentType=WindowsRuntime]::new()
$packages = @(Get-AppxPackage -Name $name)
foreach ($package in $packages) {
    if ($package.Publisher -ne $publisher) { continue }
    $registered = $manager.FindPackageForUser('', $package.PackageFullName)
    # Never displace or remove another installation.
    if (!$registered -or !$registered.EffectiveExternalPath -or
        $registered.EffectiveExternalPath.TrimEnd('\') -ne $root.TrimEnd('\')) { exit 2 }
    if (!$install) {
        Remove-AppxPackage -Package $package.PackageFullName
        exit 0
    }
    # Reinstalling the same package would fail. Windows upgrades an older
    # package in place, keeping the user's provider choice.
    if ([version]$package.Version -eq [version]$version) { exit 0 }
    if ([version]$package.Version -gt [version]$version) { exit 3 }
}
if ($install) {
    Add-AppxPackage -Path (Join-Path $root 'AuthPass.Identity.msix') -ExternalLocation $root
}
