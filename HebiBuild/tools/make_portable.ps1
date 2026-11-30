<#
.SYNOPSIS
  Builds a self-contained "HebiBuild" folder for your own PCs: the app, the Godot runtime,
  your asset packs and your scenes, all in one folder you can copy to a USB stick or cloud drive.

.DESCRIPTION
  Layout of the result:
    HebiBuild.bat          double-click to start
    hebibuild.ico          the snake icon (used by the Desktop shortcut)
    runtime\            Godot (the program that runs the app), as HebiBuild.exe
    app\                HebiBuild itself
    assets\             your model packs (GLB models + textures only; FBX/OBJ/DAE/Blender/audio are left out)
    data\               your scenes, settings and thumbnail cache (they travel with the folder)

  Re-running only copies what changed. Personal use only: the asset packs are licensed to you.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tools\make_portable.ps1
  powershell -ExecutionPolicy Bypass -File tools\make_portable.ps1 -Destination "E:\HebiBuild" -Slim -Shortcut
#>
param(
    [string]$Destination = "$env:USERPROFILE\Documents\HebiBuild (Portable)",
    [string]$Assets = $env:HEBIDUO_ASSETS,
    [string]$Godot = "C:\Program Files (x86)\Steam\steamapps\common\Godot Engine",
    # Only the dedicated texture packs as paintable textures (about 1.0 GB instead of 1.6 GB).
    [switch]$Slim,
    # Copy your current scenes/settings into the folder even if it already has some (newer files win).
    [switch]$UpdateScenes,
    # Also put a "HebiBuild" shortcut (snake icon) on this PC's Desktop.
    [switch]$Shortcut,
    # Also make "HebiBuild Update.zip": just the program + sounds (no models / textures / scenes) to unzip
    # over an existing portable folder on another PC - your scenes there are left alone.
    [switch]$UpdateZip
)
$ErrorActionPreference = "Stop"
$project = Split-Path -Parent $PSScriptRoot
$marker = "scene_builder_portable.txt"  # name kept so older portable folders are still recognised

function Copy-Tree([string]$from, [string]$to, [string[]]$files, [string[]]$extra) {
    $args = @($from, $to) + $files + @("/S", "/R:1", "/W:1", "/NFL", "/NDL", "/NJH", "/NJS", "/NP") + $extra
    & robocopy @args | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "Copy failed ($LASTEXITCODE): $from -> $to" }
}

Write-Host "Building portable HebiBuild in: $Destination"
foreach ($d in "runtime", "app", "assets", "data") { New-Item -ItemType Directory -Force (Join-Path $Destination $d) | Out-Null }

Write-Host "  runtime..."
$runtime = Join-Path $Destination "runtime"
Copy-Tree $Godot $runtime @("steam_api64.dll", "LICENSE.txt", "COPYRIGHT.txt") @()
$exeSrc = Get-Item (Join-Path $Godot "godot.windows.opt.tools.64.exe")
$exeDst = Join-Path $runtime "HebiBuild.exe"
if (-not (Test-Path $exeDst) -or (Get-Item $exeDst).LastWriteTime -lt $exeSrc.LastWriteTime -or (Get-Item $exeDst).Length -ne $exeSrc.Length) {
    Copy-Item $exeSrc.FullName $exeDst -Force
}
$oldExe = Join-Path $runtime "godot.windows.opt.tools.64.exe"
if (Test-Path $oldExe) { Remove-Item $oldExe -Force }

Write-Host "  app..."
# .godot holds the script class list Godot needs to start the app, so it comes along (it's small).
Copy-Tree $project (Join-Path $Destination "app") @("*") @("/PURGE", "/XD", ".git", "/XF", "*.tmp")
Copy-Item (Join-Path $project "tools\hebibuild.ico") (Join-Path $Destination "hebibuild.ico") -Force

Write-Host "  assets (models)..."
$assetDest = Join-Path $Destination "assets"
Copy-Tree $Assets $assetDest @("*.glb", "*.gltf", "*.bin", "License Agreement.pdf") @()
Write-Host "  assets (sounds for speakers)..."
Copy-Tree $Assets $assetDest @("*.ogg", "*.wav", "*.mp3") @()
$images = @("*.png", "*.jpg", "*.jpeg", "*.webp", "*.tga", "*.bmp")
if ($Slim) {
    Write-Host "  assets (texture packs only)..."
    foreach ($pack in "PSX Textures", "PSX Textures II", "Experimental Textures - A Bonus Mini Pack") {
        $src = Join-Path $Assets $pack
        if (Test-Path $src) { Copy-Tree $src (Join-Path $assetDest $pack) $images @() }
    }
} else {
    Write-Host "  assets (all textures)..."
    Copy-Tree $Assets $assetDest $images @()
}
Set-Content -Path (Join-Path $assetDest $marker) -Value "Bundled asset packs for HebiBuild (personal use)." -Encoding UTF8

Write-Host "  data..."
$dataDest = Join-Path $Destination "data"
$userData = Join-Path $env:APPDATA "Godot\app_userdata\HebiBuild"
foreach ($old in "Hebiko", "Scene Builder") {
    if (-not (Test-Path (Join-Path $userData "settings.cfg"))) { $userData = Join-Path $env:APPDATA "Godot\app_userdata\$old" }
}
$hasScenes = Test-Path (Join-Path $dataDest "scenes")
if ((Test-Path $userData) -and ($UpdateScenes -or -not $hasScenes)) {
    foreach ($sub in "scenes", "thumbs") {
        $src = Join-Path $userData $sub
        if (Test-Path $src) { Copy-Tree $src (Join-Path $dataDest $sub) @("*") @("/XO") }
    }
    $cfg = Join-Path $userData "settings.cfg"
    if ((Test-Path $cfg) -and -not (Test-Path (Join-Path $dataDest "settings.cfg"))) { Copy-Item $cfg $dataDest }
} elseif ($hasScenes) {
    Write-Host "    (kept the scenes already in the portable folder - use -UpdateScenes to merge in this PC's)"
}
Set-Content -Path (Join-Path $dataDest $marker) -Value "HebiBuild portable data (scenes, settings, thumbnails)." -Encoding UTF8

$bat = @'
@echo off
rem HebiBuild - portable. Everything (app, assets, scenes) lives in this folder.
cd /d "%~dp0"
if not exist "app\.godot\global_script_class_cache.cfg" (
    echo First start on this PC: preparing HebiBuild...
    "runtime\HebiBuild.exe" --headless --path "app" --editor --quit >nul 2>&1
)
start "" "runtime\HebiBuild.exe" --path "app"
'@
Set-Content -Path (Join-Path $Destination "HebiBuild.bat") -Value $bat -Encoding ASCII
$oldBat = Join-Path $Destination "Scene Builder.bat"
if (Test-Path $oldBat) { Remove-Item $oldBat -Force }

$readme = @'
HebiBuild (portable)  -  level design with a little bite
=====================================================
Double-click "HebiBuild.bat" (or the HebiBuild shortcut on your Desktop). Nothing needs installing.

On another PC, run this once in PowerShell from this folder to get the Desktop shortcut too:
    powershell -ExecutionPolicy Bypass -File app\tools\make_shortcut.ps1

Copy this whole folder to a USB stick, external drive or cloud folder to use it on your other PCs.
Your scenes are saved in data\ inside this folder, so they go with it.

assets\ holds your own licensed copy of the Pizza Doggy packs - for your personal use only,
please don't share this folder.
'@
Set-Content -Path (Join-Path $Destination "README.txt") -Value $readme -Encoding UTF8

if ($Shortcut) { & (Join-Path $PSScriptRoot "make_shortcut.ps1") -Package $Destination }

if ($UpdateZip) {
    Write-Host "  update zip (program + sounds only)..."
    $stage = Join-Path $env:TEMP "hebibuild_update_stage"
    if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }
    New-Item -ItemType Directory -Force $stage | Out-Null
    Copy-Tree (Join-Path $Destination "app") (Join-Path $stage "app") @("*") @()
    Copy-Tree (Join-Path $Destination "runtime") (Join-Path $stage "runtime") @("*") @()
    Copy-Tree $assetDest (Join-Path $stage "assets") @("*.ogg", "*.wav", "*.mp3") @()
    foreach ($f in "HebiBuild.bat", "hebibuild.ico", "README.txt") { Copy-Item (Join-Path $Destination $f) $stage }
    $how = @'
HebiBuild update
=============
Unzip this INTO your existing "HebiBuild (Portable)" folder (the one with HebiBuild.bat in it)
and choose "Replace" when Windows asks. Your scenes, settings and models stay as they are.
'@
    Set-Content -Path (Join-Path $stage "HOW TO UPDATE.txt") -Value $how -Encoding UTF8
    $zip = Join-Path (Split-Path -Parent $Destination) "HebiBuild Update.zip"
    if (Test-Path $zip) { Remove-Item $zip -Force }
    & tar.exe -a -c -f $zip -C $stage *
    if ($LASTEXITCODE -ne 0) { throw "zip failed" }
    Remove-Item $stage -Recurse -Force
    Write-Host ("Update zip: {0} ({1:N0} MB)" -f $zip, ((Get-Item $zip).Length / 1MB))
}

$size = (Get-ChildItem $Destination -Recurse -File | Measure-Object Length -Sum).Sum / 1GB
Write-Host ("Done: {0:N2} GB in {1}" -f $size, $Destination)
