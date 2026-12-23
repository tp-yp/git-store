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

# Closing the window must keep the app in the tray.
$p.CloseMainWindow() | Out-Null
Start-Sleep 3
Get-Content err.txt, out.txt
if ($p.HasExited) { throw "Closing the window ended the app, code $($p.ExitCode)" }
Stop-Process $p
Write-Host 'Window, single copy and tray: OK'
