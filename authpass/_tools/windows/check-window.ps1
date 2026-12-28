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
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindow(string windowClass, IntPtr title);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr window);
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr window, uint message, IntPtr wide, IntPtr narrow);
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

# Not MainWindowHandle, which can be a dialog, such as the one for updates.
function Get-Window { [Win]::FindWindow('FLUTTER_RUNNER_WIN32_WINDOW', [IntPtr]::Zero) }

function Get-Rect {
  $rect = New-Object Win+Rect
  if (-not [Win]::GetWindowRect((Get-Window), [ref] $rect)) { throw 'No window' }
  "$($rect.Left),$($rect.Top) $($rect.Right - $rect.Left)x$($rect.Bottom - $rect.Top)"
}

function Start-App {
  $process = Start-Process $exe -WorkingDirectory (Split-Path $exe) -PassThru
  $process.Handle | Out-Null # Otherwise there is no exit code later.
  $deadline = (Get-Date).AddSeconds(60)
  while ($true) {
    $process.Refresh()
    if ($process.HasExited) { throw "AuthPass ended with $($process.ExitCode)" }
    if ([Win]::IsWindowVisible((Get-Window))) { break }
    if ((Get-Date) -gt $deadline) {
      Save-Picture 'window-missing'
      throw 'AuthPass opened no window'
    }
    Start-Sleep -Milliseconds 100
  }
  # Until Flutter runs, which could still change the window.
  Start-Sleep -Seconds 4
  $process.Refresh()
  if ($process.HasExited) { throw "AuthPass ended with $($process.ExitCode)" }
  $process
}

function Stop-App($process) {
  [Win]::PostMessage((Get-Window), 0x10, [IntPtr]::Zero, [IntPtr]::Zero) | Out-Null # WM_CLOSE
  if (-not $process.WaitForExit(15000)) { throw 'AuthPass did not close' }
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
  Remove-ItemProperty $key WindowPlacement -ErrorAction SilentlyContinue

  $process = Start-App
  $rect = New-Object Win+Rect
  [Win]::GetWindowRect((Get-Window), [ref] $rect) | Out-Null
  Write-Host "First start: $(Get-Rect)"
  if ($rect.Left -lt $area.Left -or $rect.Top -lt $area.Top -or
      $rect.Right -gt $area.Right -or $rect.Bottom -gt $area.Bottom) {
    throw 'The window does not fit the screen'
  }
  Save-Picture 'window-first'
  # Smaller than allowed. The runner has no scaling.
  [Win]::MoveWindow((Get-Window), 40, 50, 100, 100, $true) | Out-Null
  Assert-Equal 'Smallest' (Get-Rect) '40,50 416x500'
  [Win]::MoveWindow((Get-Window), 60, 70, 700, 560, $true) | Out-Null
  Stop-App $process

  $process = Start-App
  Assert-Equal 'Started again' (Get-Rect) '60,70 700x560'
  Save-Picture 'window-again'
  [Win]::ShowWindow((Get-Window), 3) | Out-Null # Maximize
  Stop-App $process

  $process = Start-App
  Assert-Equal 'Maximized' ([Win]::IsZoomed((Get-Window))) $true
  [Win]::ShowWindow((Get-Window), 6) | Out-Null # Minimize
  Stop-App $process

  $process = Start-App
  Assert-Equal 'Minimized' ([Win]::IsIconic((Get-Window))) $false
  Assert-Equal 'Maximized before' ([Win]::IsZoomed((Get-Window))) $true
  [Win]::ShowWindow((Get-Window), 9) | Out-Null # Restore
  Assert-Equal 'Size before' (Get-Rect) '60,70 700x560'
  # As if it was on a screen which is gone.
  [Win]::MoveWindow((Get-Window), 9000, 9000, 700, 560, $true) | Out-Null
  Stop-App $process

  $process = Start-App
  Assert-Equal 'Back on the screen' (Get-Rect) "$($area.Right - 700),$($area.Bottom - 560) 700x560"
  Stop-App $process

  Set-ItemProperty $key WindowPlacement ([byte[]] (1, 2, 3))
  $process = Start-App
  Write-Host "Unreadable: $(Get-Rect)"
  Stop-App $process
} catch {
  Get-WinEvent -FilterHashtable @{ LogName = 'Application', 'System'; Level = 1, 2, 3; StartTime = (Get-Date).AddMinutes(-5) } -ErrorAction SilentlyContinue |
    Where-Object { $_.Message -match 'authpass' } | Select-Object -First 8 |
    ForEach-Object { Write-Host "[$($_.ProviderName) $($_.Id)] $($_.Message)" }
  throw
} finally {
  Get-Process authpass -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $exe } | Stop-Process -Force
  Remove-ItemProperty $key WindowPlacement -ErrorAction SilentlyContinue
}
