# Only the disposable test package has this second application. It runs the
# shipped DLL with package identity without automating a Windows Hello prompt.
function Add-BrowserProbe($app, $manifest, $work) {
  $code = @"
using System;
using System.IO;
using System.Runtime.InteropServices;
static class Probe {
  const string dll = "demo_pipe.dll";
  [DllImport(dll)] static extern int prepareStore();
  [DllImport(dll)] static extern int hostStatus();
  [DllImport(dll)] static extern int registerHost(int operation);
  [DllImport(dll)] static extern int firefoxHostStatus();
  [DllImport(dll)] static extern int registerFirefoxHost(int operation);
  [DllImport(dll)] static extern int remember(byte[] bytes, int size);
  [DllImport(dll)] static extern int restore([Out] byte[] bytes);
  [DllImport(dll)] static extern int forget(int failDelete);

  static bool Test(string step) {
    if (prepareStore() != 1) return false;
    switch (step) {
      case "first":
        return hostStatus() == 3 && firefoxHostStatus() == 3 &&
            registerHost(0) == 1 && hostStatus() == 1 && firefoxHostStatus() == 3 &&
            registerFirefoxHost(0) == 1 && firefoxHostStatus() == 1 &&
            remember(new byte[] { 42 }, 1) == 1;
      case "missingFirefox":
        return hostStatus() == 1 && registerHost(0) == 1 &&
            firefoxHostStatus() == 0 && registerFirefoxHost(0) == 0;
      case "other":
        return hostStatus() == 0 && registerHost(1) == 0 &&
            firefoxHostStatus() == 0 && registerFirefoxHost(1) == 0;
      case "marker":
        return hostStatus() == 1 && firefoxHostStatus() != 1;
      case "changedMarker":
      case "missingMarker":
      case "missingPrivateOwner":
        return hostStatus() == 1 && firefoxHostStatus() == 0 &&
            registerFirefoxHost(0) == 0 && registerFirefoxHost(2) == 0 &&
            registerFirefoxHost(1) == 0;
      case "upgrade":
        byte[] data = new byte[4096];
        return hostStatus() == 1 && firefoxHostStatus() == 1 &&
            restore(data) == 1 && data[0] == 42 &&
            forget(0) == 1 && restore(data) == 0;
      case "removeFirefox":
        return registerFirefoxHost(1) == 1 && prepareStore() == 1 &&
            firefoxHostStatus() == 3 && hostStatus() == 1;
      case "remove":
        return registerHost(1) == 1 && prepareStore() == 1 &&
            hostStatus() == 3 && firefoxHostStatus() == 3;
      default: return false;
    }
  }

  static void Main() {
    string step = File.ReadAllText(@"$work\step").Trim();
    string result;
    try { result = Test(step) ? "ok" : "failed"; }
    catch (Exception e) { result = e.GetType().Name; }
    File.WriteAllText(@"$work\" + step + ".log", result);
  }
}
"@
  $provider = New-Object Microsoft.CSharp.CSharpCodeProvider
  $options = New-Object System.CodeDom.Compiler.CompilerParameters
  # VerifyVersionInfoW must see the same supported OS list as the Flutter runner.
  $options.CompilerOptions = '/platform:x64 /win32manifest:"' + $runner + '\runner.exe.manifest"'
  $options.GenerateExecutable = $true
  $options.OutputAssembly = "$app\probe.exe"
  $result = $provider.CompileAssemblyFromSource($options, $code)
  if ($result.Errors.HasErrors) { $result.Errors; throw 'Probe compilation failed' }

  $applications = $manifest.Package.Applications
  $probe = $applications.Application.CloneNode($true)
  $probe.SetAttribute('Id', 'probe')
  $probe.SetAttribute('Executable', 'probe.exe')
  $probe.RemoveChild($probe.Extensions) | Out-Null
  $applications.AppendChild($probe) | Out-Null
}

function Invoke-BrowserProbe($package, $work, $step) {
  [IO.File]::WriteAllText("$work\step", $step)
  Start-Process "shell:AppsFolder\$($package.PackageFamilyName)!probe"
  Wait-For "Browser probe $step" 30 { Test-Path "$work\$step.log" }
  Wait-For 'Probe closes' 10 { !(Get-Process probe -ErrorAction SilentlyContinue) }
  $result = Get-Content "$work\$step.log" -Raw
  Write-Host "Browser probe $step $result"
  if ($result -ne 'ok') { throw "Browser probe $step failed" }
}
