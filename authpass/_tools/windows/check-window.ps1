# Tests on Windows that AuthPass opens its window as it was left.
#
# $App is the folder of the built app.
#
# Only for a disposable machine: it changes the window AuthPass remembers.
param(
  [Parameter(Mandatory)] [string] $App,
  [Parameter(Mandatory)] [string] $Work
)
$ErrorActionPreference = 'Stop'

New-Item -ItemType Directory -Force $Work | Out-Null
$Work = (Resolve-Path $Work).Path
$exe = Join-Path (Resolve-Path $App).Path 'authpass.exe'
$key = 'HKCU:\Software\design.codeux\authpass'

Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class Win {
  [StructLayout(LayoutKind.Sequential)]
  public struct Rect { public int Left, Top, Right, Bottom; }
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr window, out Rect rect);
  [DllImport("user32.dll")] public static extern bool MoveWindow(IntPtr window, int x, int y, int width, int height, bool repaint);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr window, int command);
  [DllImport("user32.dll")] public static extern bool IsZoomed(IntPtr window);
  [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr window);
}
'@
[Win]::SetProcessDPIAware() | Out-Null
$area = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
Write-Host "Room on the screen: $area"

function Get-Rect($app) {
  $rect = New-Object Win+Rect
  if (-not [Win]::GetWindowRect($app.MainWindowHandle, [ref] $rect)) { throw 'No window' }
  "$($rect.Left),$($rect.Top) $($rect.Right - $rect.Left)x$($rect.Bottom - $rect.Top)"
}

function Start-App {
  $app = Start-Process $exe -WorkingDirectory (Split-Path $exe) -PassThru
  $deadline = (Get-Date).AddSeconds(60)
  while ($app.MainWindowHandle -eq 0) {
    if ($app.HasExited -or (Get-Date) -gt $deadline) { throw 'AuthPass opened no window' }
    Start-Sleep -Milliseconds 100
    $app.Refresh()
  }
  # Until Flutter runs, which could still change the window.
  Start-Sleep -Seconds 4
  $app
}

function Stop-App($app) {
  $app.CloseMainWindow() | Out-Null
  if (-not $app.WaitForExit(15000)) { throw 'AuthPass did not close' }
}

function Assert-Equal([string] $what, $actual, $expected) {
  Write-Host "${what}: $actual"
  if ("$actual" -ne "$expected") { throw "${what}: expected $expected, not $actual" }
}

function Save-Picture([string] $name) {
  $screen = [Windows.Forms.Screen]::PrimaryScreen.Bounds
  $picture = New-Object Drawing.Bitmap $screen.Width, $screen.Height
  [Drawing.Graphics]::FromImage($picture).CopyFromScreen($screen.Location, [Drawing.Point]::Empty, $screen.Size)
  $picture.Save((Join-Path $Work "$name.png"))
}

try {
  Remove-Item $key -Recurse -ErrorAction SilentlyContinue

  $app = Start-App
  $rect = New-Object Win+Rect
  [Win]::GetWindowRect($app.MainWindowHandle, [ref] $rect) | Out-Null
  Write-Host "First start: $(Get-Rect $app)"
  if ($rect.Left -lt $area.Left -or $rect.Top -lt $area.Top -or
      $rect.Right -gt $area.Right -or $rect.Bottom -gt $area.Bottom) {
    throw 'The window does not fit the screen'
  }
  Save-Picture 'window-first'
  # Smaller than allowed. The runner has no scaling.
  [Win]::MoveWindow($app.MainWindowHandle, 40, 50, 100, 100, $true) | Out-Null
  Assert-Equal 'Smallest' (Get-Rect $app) '40,50 416x500'
  [Win]::MoveWindow($app.MainWindowHandle, 60, 70, 700, 560, $true) | Out-Null
  Stop-App $app

  $app = Start-App
  Assert-Equal 'Started again' (Get-Rect $app) '60,70 700x560'
  Save-Picture 'window-again'
  [Win]::ShowWindow($app.MainWindowHandle, 3) | Out-Null # Maximize
  Stop-App $app

  $app = Start-App
  Assert-Equal 'Maximized' ([Win]::IsZoomed($app.MainWindowHandle)) $true
  [Win]::ShowWindow($app.MainWindowHandle, 6) | Out-Null # Minimize
  Stop-App $app

  $app = Start-App
  Assert-Equal 'Minimized' ([Win]::IsIconic($app.MainWindowHandle)) $false
  Assert-Equal 'Maximized before' ([Win]::IsZoomed($app.MainWindowHandle)) $true
  [Win]::ShowWindow($app.MainWindowHandle, 9) | Out-Null # Restore
  Assert-Equal 'Size before' (Get-Rect $app) '60,70 700x560'
  # As if it was on a screen which is gone.
  [Win]::MoveWindow($app.MainWindowHandle, 9000, 9000, 700, 560, $true) | Out-Null
  Stop-App $app

  $app = Start-App
  Assert-Equal 'Back on the screen' (Get-Rect $app) "$($area.Right - 700),$($area.Bottom - 560) 700x560"
  Stop-App $app

  Set-ItemProperty $key WindowPlacement ([byte[]] (1, 2, 3))
  $app = Start-App
  Write-Host "Unreadable: $(Get-Rect $app)"
  Stop-App $app
} finally {
  Get-Process authpass -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $exe } | Stop-Process -Force
  Remove-Item $key -Recurse -ErrorAction SilentlyContinue
}
