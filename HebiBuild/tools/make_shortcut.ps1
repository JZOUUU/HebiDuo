<#
.SYNOPSIS
  Puts a "HebiBuild" shortcut with the snake icon on this PC's Desktop.
  Works from the portable folder (default: the folder two levels above this script, i.e. <package>\app\tools).
#>
param(
    [string]$Package = (Split-Path -Parent (Split-Path -Parent $PSScriptRoot))
)
$ErrorActionPreference = "Stop"
$exe = Join-Path $Package "runtime\HebiBuild.exe"
if (-not (Test-Path $exe)) { throw "HebiBuild.exe not found in $Package\runtime - point -Package at the portable HebiBuild folder." }
$lnkPath = Join-Path ([Environment]::GetFolderPath("Desktop")) "HebiBuild.lnk"
$sh = New-Object -ComObject WScript.Shell
$lnk = $sh.CreateShortcut($lnkPath)
# Start through the launcher so a first start on a new PC prepares the app; run it minimised (no console flash).
$lnk.TargetPath = Join-Path $Package "HebiBuild.bat"
$lnk.WorkingDirectory = $Package
$lnk.WindowStyle = 7
$lnk.IconLocation = (Join-Path $Package "hebibuild.ico") + ",0"
$lnk.Description = "HebiBuild - level design with a little bite"
$lnk.Save()
Write-Host "Desktop shortcut: $lnkPath"
