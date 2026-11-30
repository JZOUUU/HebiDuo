<#
.SYNOPSIS
  Builds the published "Hebi Duo" for Windows: real .exe programs (with icons, names and version info),
  no Godot editor, no .bat files.

.DESCRIPTION
  Hebi Duo (PC)\
    Hebi Duo.exe            the launcher: open HebiBuild, HebiCAD, or both side by side
    HebiBuild\HebiBuild.exe level design;  HebiBuild\assets = your model packs, HebiBuild\data = your scenes
    HebiCAD\HebiCAD.exe     modelling
    hebi_duo.cfg            marks the package (the apps find each other through it)
    shared\                 models handed between the two apps
    README.txt
  Each .exe has its program inside it (one file each). Your old portable folder's models and scenes are moved
  in the first time. On another PC, HebiBuild offers to bring them over by itself on first start.
  Personal use only: the asset packs are licensed to you.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tools\make_duo.ps1 -Shortcut -UpdateZip
#>
param(
    [string]$Destination = "$env:USERPROFILE\Desktop\Hebi Duo (PC)",
    # All three programs are built from this repo by default (HebiBuild\ and HebiCAD\ are Godot projects of their own).
    [string]$LauncherSrc = (Split-Path -Parent $PSScriptRoot),
    [string]$HebiBuildSrc = (Join-Path (Split-Path -Parent $PSScriptRoot) "HebiBuild"),
    [string]$HebiCadSrc = (Join-Path (Split-Path -Parent $PSScriptRoot) "HebiCAD"),
    [string]$Assets = $(if ($env:HEBIDUO_ASSETS) { $env:HEBIDUO_ASSETS } else { "$env:USERPROFILE\Desktop\GDEF\pizzadoggy assets" }),
    # A Godot 4.7.2 with the Windows export templates installed. Set HEBIDUO_GODOT or pass -ExportGodot.
    [string]$ExportGodot = $(if ($env:HEBIDUO_GODOT) { $env:HEBIDUO_GODOT } else { "$env:USERPROFILE\HebikoAndroidTools\godot\godot.windows.opt.tools.64.exe" }),
    # Older layouts to take the models + scenes from, the first time.
    [string[]]$OldPackages = @("$env:USERPROFILE\Documents\Hebi Duo\HebiBuild", "$env:USERPROFILE\Documents\Hebiko (Portable)"),
    [switch]$Shortcut,
    # "Hebi Duo (programs only).zip" next to the package: the three .exe files for a PC that already has the models.
    [switch]$UpdateZip
)
$ErrorActionPreference = "Stop"
$marker = "scene_builder_portable.txt"

function Copy-Tree([string]$from, [string]$to, [string[]]$files, [string[]]$extra) {
    $a = @($from, $to) + $files + @("/S", "/R:1", "/W:1", "/NFL", "/NDL", "/NJH", "/NJS", "/NP") + $extra
    & robocopy @a | Out-Null
    if ($LASTEXITCODE -ge 8) { throw "Copy failed ($LASTEXITCODE): $from -> $to" }
}

function Export-Exe([string]$project, [string]$out) {
    Write-Host "  exporting $(Split-Path -Leaf $out)..."
    if (Test-Path $out) { Remove-Item $out -Force }
    & $ExportGodot --headless --path $project --export-release "Windows Desktop" $out 2>&1 | Out-Null
    if (-not (Test-Path $out)) { throw "Export failed: $project -> $out" }
}

foreach ($p in $HebiBuildSrc, $HebiCadSrc, $LauncherSrc) {
    if (-not (Test-Path (Join-Path $p "project.godot"))) { throw "No Godot project at $p (expected project.godot)" }
}
if (-not (Test-Path $ExportGodot)) { throw "Godot not found at $ExportGodot - install Godot 4.7.2 + Windows export templates and set HEBIDUO_GODOT or pass -ExportGodot." }
Write-Host "Building Hebi Duo (published .exe) in: $Destination"
Write-Host "  sources: $LauncherSrc | $HebiBuildSrc | $HebiCadSrc"
$hb = Join-Path $Destination "HebiBuild"
foreach ($d in "HebiBuild", "HebiCAD", "shared") { New-Item -ItemType Directory -Force (Join-Path $Destination $d) | Out-Null }

# 1) Your models and scenes: moved in (not copied) from an older package, the first time.
foreach ($old in $OldPackages) {
    if ((Test-Path (Join-Path $old "assets\$marker")) -and -not (Test-Path (Join-Path $hb "assets\$marker"))) {
        Write-Host "  moving models + scenes over from $old ..."
        Remove-Item (Join-Path $hb "assets"), (Join-Path $hb "data") -Recurse -Force -ErrorAction SilentlyContinue
        Move-Item (Join-Path $old "assets") (Join-Path $hb "assets")
        if (Test-Path (Join-Path $old "data")) { Move-Item (Join-Path $old "data") (Join-Path $hb "data") }
    }
}
New-Item -ItemType Directory -Force (Join-Path $hb "assets"), (Join-Path $hb "data") | Out-Null

# 2) The three programs as real .exe files
Export-Exe $HebiBuildSrc (Join-Path $hb "HebiBuild.exe")
Export-Exe $HebiCadSrc (Join-Path $Destination "HebiCAD\HebiCAD.exe")
Export-Exe $LauncherSrc (Join-Path $Destination "Hebi Duo.exe")

# 3) Model packs (only what HebiBuild uses: GLB models, textures, sounds, the licence)
Write-Host "  model packs..."
$ad = Join-Path $hb "assets"
if (Test-Path $Assets) {
    Copy-Tree $Assets $ad @("*.glb", "*.gltf", "*.bin", "License Agreement.pdf", "*.png", "*.jpg", "*.jpeg", "*.webp", "*.tga", "*.bmp", "*.ogg", "*.wav", "*.mp3") @()
}
Set-Content -Path (Join-Path $ad $marker) -Value "Bundled asset packs for HebiBuild (personal use)." -Encoding UTF8
$dd = Join-Path $hb "data"
if (-not (Test-Path (Join-Path $dd "settings.cfg"))) {
    foreach ($n in "HebiBuild", "Hebiko", "Scene Builder") {
        $u = Join-Path $env:APPDATA "Godot\app_userdata\$n"
        if (Test-Path (Join-Path $u "settings.cfg")) {
            foreach ($sub in "scenes", "thumbs") { if (Test-Path (Join-Path $u $sub)) { Copy-Tree (Join-Path $u $sub) (Join-Path $dd $sub) @("*") @("/XO") } }
            Copy-Item (Join-Path $u "settings.cfg") $dd
            break
        }
    }
}
Set-Content -Path (Join-Path $dd $marker) -Value "HebiBuild portable data (scenes, settings, thumbnails)." -Encoding UTF8

# 4) Package marker + readme; nothing else at the top level
Set-Content -Path (Join-Path $Destination "hebi_duo.cfg") -Encoding ASCII -Value "[duo]`r`nversion=1`r`napps=[""HebiBuild"", ""HebiCAD""]`r`n"
foreach ($old in "runtime", "launcher", "HebiBuild\app", "HebiCAD\app", "Hebi Duo.bat", "HebiBuild.bat", "HebiCAD.bat", "Bring over my Hebiko stuff.bat", "bring_over.ps1", "hebiduo.ico", "hebibuild.ico", "hebicad.ico") {
    $p = Join-Path $Destination $old
    if (Test-Path $p) { Remove-Item $p -Recurse -Force }
}
$readme = @'
Hebi Duo  -  HebiBuild + HebiCAD
================================
Double-click "Hebi Duo.exe" (it also puts a Hebi Duo shortcut on your Desktop the first time).
  - Open HebiBuild (level design) or HebiCAD (modelling), or both side by side.
  - Inside either app:  the swap button (two arrows) jumps to the other one,
                        the split button puts the two side by side (press again to undo).
  - HebiCAD "Send to HebiBuild" puts your model straight into the level (copies already placed update).
  - HebiBuild "Edit in HebiCAD" (side panel / Edit menu) opens the selected model in HebiCAD.
  - HebiBuild: each scene is made for Godot, Unity or Unreal - Ctrl+E exports straight into that engine.

Copy this whole folder to a USB stick, external drive or cloud folder to use it on your other PCs.
HebiBuild's scenes are saved in HebiBuild\data inside this folder, so they go with it.

HebiBuild\assets holds your own licensed copy of the Pizza Doggy packs - for your personal use only,
please don't share this folder.
'@
Set-Content -Path (Join-Path $Destination "README.txt") -Value $readme -Encoding UTF8

if ($Shortcut) {
    $sh = New-Object -ComObject WScript.Shell
    $lnk = $sh.CreateShortcut((Join-Path ([Environment]::GetFolderPath("Desktop")) "Hebi Duo.lnk"))
    $lnk.TargetPath = Join-Path $Destination "Hebi Duo.exe"
    $lnk.WorkingDirectory = $Destination
    $lnk.IconLocation = (Join-Path $Destination "Hebi Duo.exe") + ",0"
    $lnk.Description = "Hebi Duo - HebiBuild + HebiCAD"
    $lnk.Save()
    Write-Host "Desktop shortcut: Hebi Duo.lnk"
}

if ($UpdateZip) {
    Write-Host "  programs-only zip..."
    $stage = Join-Path $env:TEMP "hebiduo_programs_stage"
    if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }
    New-Item -ItemType Directory -Force (Join-Path $stage "HebiBuild"), (Join-Path $stage "HebiCAD"), (Join-Path $stage "shared") | Out-Null
    Copy-Item (Join-Path $Destination "Hebi Duo.exe") $stage
    Copy-Item (Join-Path $hb "HebiBuild.exe") (Join-Path $stage "HebiBuild")
    Copy-Item (Join-Path $Destination "HebiCAD\HebiCAD.exe") (Join-Path $stage "HebiCAD")
    foreach ($f in "hebi_duo.cfg", "README.txt") { Copy-Item (Join-Path $Destination $f) $stage }
    $how = @'
Hebi Duo - setting up on another PC
===================================
1. Unzip this into a new folder, for example Documents\Hebi Duo.
2. Double-click "Hebi Duo.exe" (it adds a Desktop shortcut), then open HebiBuild.
3. HebiBuild finds your old Hebiko folder by itself and offers to bring your models and scenes over.
'@
    Set-Content -Path (Join-Path $stage "HOW TO SET UP.txt") -Value $how -Encoding UTF8
    $zip = Join-Path ([Environment]::GetFolderPath("MyDocuments")) "Hebi Duo (programs only).zip"
    if (Test-Path $zip) { Remove-Item $zip -Force }
    & tar.exe -a -c -f $zip -C $stage *
    if ($LASTEXITCODE -ne 0) { throw "zip failed" }
    Remove-Item $stage -Recurse -Force
    Write-Host ("Programs-only zip: {0} ({1:N0} MB)" -f $zip, ((Get-Item $zip).Length / 1MB))
}

$size = (Get-ChildItem $Destination -Recurse -File | Measure-Object Length -Sum).Sum / 1GB
Write-Host ("Done: {0:N2} GB in {1}" -f $size, $Destination)
