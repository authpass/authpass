$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$work = "$env:LOCALAPPDATA\$job"
$out = "$work\out"
New-Item -ItemType Directory -Path $out -Force | Out-Null
Set-Location $work
function Phase($step) {
    $step | Set-Content "$out\phase"
    Write-Host "$(Get-Date -Format o) $step"
}
Start-Transcript -Path "$out\run.log" | Out-Null
try {
    $session = (Get-Process -Id $PID).SessionId
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]$identity
    if ($session -eq 0 -or $env:USERNAME -ne 'AuthPassTest' -or $principal.IsInRole('Administrators')) {
        throw 'Expected an interactive non-administrator account'
    }
    Phase "Preparing $env:USERNAME in session $session"
    Add-Type -AssemblyName System.Drawing,System.Windows.Forms,UIAutomationClient,UIAutomationTypes
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class Desktop {
    [StructLayout(LayoutKind.Sequential)] struct Point { public int x, y; }
    [DllImport("user32.dll")] static extern IntPtr WindowFromPoint(Point point);
    [DllImport("user32.dll")] static extern IntPtr GetAncestor(IntPtr window, uint flags);
    public static IntPtr RootAt(int x, int y) {
        return GetAncestor(WindowFromPoint(new Point { x = x, y = y }), 2); // GA_ROOT
    }
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr window);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr window, int cmd);
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] public static extern void mouse_event(uint flags, uint x, uint y, uint data, UIntPtr extra);
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
}
'@
    [void][Desktop]::SetProcessDPIAware()

    function Capture($name) {
        $area = [Windows.Forms.Screen]::PrimaryScreen.Bounds
        $img = New-Object Drawing.Bitmap($area.Width, $area.Height)
        $g = [Drawing.Graphics]::FromImage($img)
        try {
            $g.CopyFromScreen($area.Location, [Drawing.Point]::Empty, $area.Size)
            $img.Save("$out\$name.png", [Drawing.Imaging.ImageFormat]::Png)
        } finally { $g.Dispose(); $img.Dispose() }
    }

    function Click($window, $x, $y) {
        if (![Desktop]::SetCursorPos($x,$y)) { throw 'Desktop is locked or disconnected' }
        Start-Sleep -Milliseconds 150
        # A long compiler run can leave focus on the taskbar. The first
        # click may activate the app, but must never go to another window.
        if ([Desktop]::RootAt($x,$y) -ne $window) { throw 'Wrong window under pointer' }
        [Desktop]::mouse_event(2,0,0,0,[UIntPtr]::Zero)
        [Desktop]::mouse_event(4,0,0,0,[UIntPtr]::Zero)
    }
