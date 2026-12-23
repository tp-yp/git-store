# Starts the built app, checks that it stays up with a window, and keeps a picture.
param([Parameter(Mandatory)][string]$Exe)
$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force screens | Out-Null
$p = Start-Process (Resolve-Path $Exe) -PassThru -RedirectStandardError err.txt -RedirectStandardOutput out.txt
$null = $p.Handle # keeps ExitCode readable after exit
Start-Sleep 12
$p.Refresh()
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
$b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
$bmp = New-Object System.Drawing.Bitmap $b.Width, $b.Height
[System.Drawing.Graphics]::FromImage($bmp).CopyFromScreen($b.Location, [System.Drawing.Point]::Empty, $b.Size)
$bmp.Save("$PWD\screens\screen-windows.png")
if ($p.HasExited) { throw "GitStore exited with code $($p.ExitCode)" }
if ($p.MainWindowHandle -eq 0) { throw 'GitStore is running but shows no window' }

# A second start must hand over to the first copy and leave.
$q = Start-Process (Resolve-Path $Exe) -PassThru
if (-not $q.WaitForExit(15000)) { throw 'A second copy kept running' }

# The title bar's close button must keep the app in the tray. It sends
# WM_SYSCOMMAND/SC_CLOSE; a bare WM_CLOSE, as an installer sends, really quits.
Add-Type -Namespace Smoke -Name Win -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool PostMessageW(IntPtr h, uint m, IntPtr w, IntPtr l);
[DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
'@
$h = $p.MainWindowHandle
[Smoke.Win]::PostMessageW($h, 0x0112, [IntPtr]0xF060, [IntPtr]::Zero) | Out-Null
Start-Sleep 3
Get-Content err.txt, out.txt
if ($p.HasExited) { throw "The close button ended the app, code $($p.ExitCode)" }
if ([Smoke.Win]::IsWindowVisible($h)) { throw 'The close button did not hide the window' }

# Starting it again must bring the hidden window back.
(Start-Process (Resolve-Path $Exe) -PassThru).WaitForExit(15000) | Out-Null
Start-Sleep 2
if (-not [Smoke.Win]::IsWindowVisible($h)) { throw 'The hidden window did not come back' }

[Smoke.Win]::PostMessageW($h, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero) | Out-Null
if (-not $p.WaitForExit(10000)) { throw 'The app did not quit when asked to' }
Write-Host 'Window, single copy, tray and quit: OK'
