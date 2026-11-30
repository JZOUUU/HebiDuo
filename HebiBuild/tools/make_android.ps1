<#
.SYNOPSIS
  Builds the Android version of HebiBuild: "HebiBuild.apk" with touch controls and a slim copy of your asset packs.

.DESCRIPTION
  Works on a copy of the project (so the PC project stays small and unchanged):
    1. Copies the project to %LOCALAPPDATA%\HebiBuildAndroidBuild\project
    2. Makes the slim asset set once (models with their textures scaled down to 256 px + the PSX Textures
       paint pack; no audio, no skyboxes) into ...\HebiBuildAndroidBuild\mobile_assets and copies it in as
       res://mobile_assets (packed into the APK as-is, not imported)
    3. Exports the APK with the Android preset (arm64, signed with your local debug key)

  Needs (installed once under %USERPROFILE%\HebiBuildAndroidTools): Godot 4.7.2 Android export templates,
  JDK 17, Android SDK (platform-tools, build-tools 36.1.0, platform 36) and debug.keystore.
  Personal use only: the asset packs are licensed to you - never share the APK.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tools\make_android.ps1
#>
param(
    [string]$Output = "$env:USERPROFILE\Documents\HebiBuild Android\HebiBuild.apk",
    [string]$Assets = $env:HEBIDUO_ASSETS,
    [string]$Tools = "$env:USERPROFILE\HebiBuildAndroidTools",
    # A private, self-contained copy of Godot 4.7.2 (its editor_data holds the Android templates + SDK paths).
    [string]$Godot = "$env:USERPROFILE\HebiBuildAndroidTools\godot\godot.windows.opt.tools.64.exe",
    [int]$MaxTexture = 256,
    # Make the slim asset set again (e.g. after adding packs).
    [switch]$RebuildAssets
)
$ErrorActionPreference = "Stop"
$project = Split-Path -Parent $PSScriptRoot
$work = Join-Path $env:LOCALAPPDATA "HebiBuildAndroidBuild"
$stage = Join-Path $work "project"
$slim = Join-Path $work "mobile_assets"
$marker = "scene_builder_portable.txt"

function Invoke-Godot([string[]]$GodotArgs) {
    $ErrorActionPreference = "Continue"  # Godot prints progress on stderr
    $out = & $Godot @GodotArgs 2>&1 | ForEach-Object { "$_" }
    $global:LASTGODOT = $out
    return $LASTEXITCODE
}

Write-Host "1/4 copying the project..."
New-Item -ItemType Directory -Force $stage | Out-Null
& robocopy $project $stage /MIR /XD .git .godot mobile_assets /XF "*.tmp" export_presets.cfg /R:1 /W:1 /NFL /NDL /NJH /NJS /NP | Out-Null
if ($LASTEXITCODE -ge 8) { throw "copy failed" }

if ($RebuildAssets -or -not (Test-Path (Join-Path $slim $marker))) {
    Write-Host "2/4 making the slim asset set (a few minutes, only the first time)..."
    if (Test-Path $slim) { Remove-Item $slim -Recurse -Force }
    $code = Invoke-Godot @("--headless", "--path", $project, "-s", "res://tools/make_mobile_assets.gd", "--",
        "--src", $Assets, "--dst", $slim, "--max", "$MaxTexture")
    $LASTGODOT | Select-String "MODELS|TEXTURES" | ForEach-Object { Write-Host "    $_" }
    if (-not (Test-Path (Join-Path $slim $marker))) { throw "making the slim asset set failed" }
} else {
    Write-Host "2/4 slim asset set already made (use -RebuildAssets to redo it)"
}
$dest = Join-Path $stage "mobile_assets"
& robocopy $slim $dest /MIR /R:1 /W:1 /NFL /NDL /NJH /NJS /NP /XF "*.import" | Out-Null
if ($LASTEXITCODE -ge 8) { throw "copy of assets failed" }
# Packed as-is (Godot's "Keep File" import), so the app loads them exactly like on the PC.
$keep = "[remap]`n`nimporter=`"keep`"`n"
Get-ChildItem $dest -Recurse -File | Where-Object { $_.Extension -match '^\.(glb|gltf|png|jpg|jpeg)$' } | ForEach-Object {
    $imp = $_.FullName + ".import"
    if (-not (Test-Path $imp)) { [IO.File]::WriteAllText($imp, $keep) }
}

Write-Host "3/4 preparing the Android export..."
$ks = ($Tools -replace '\\', '/') + "/debug.keystore"
$presets = @"
[preset.0]

name="Android"
platform="Android"
runnable=true
dedicated_server=false
custom_features="touch"
export_filter="all_resources"
include_filter="mobile_assets/*"
exclude_filter="tools/*, README.md"
export_path=""
encryption_include_filters=""
encryption_exclude_filters=""
encrypt_pck=false
encrypt_directory=false

[preset.0.options]

custom_template/debug=""
custom_template/release=""
gradle_build/use_gradle_build=false
architectures/armeabi-v7a=false
architectures/arm64-v8a=true
architectures/x86=false
architectures/x86_64=false
keystore/debug="$ks"
keystore/debug_user="androiddebugkey"
keystore/debug_password="android"
keystore/release="$ks"
keystore/release_user="androiddebugkey"
keystore/release_password="android"
version/code=1
version/name="1.0"
package/unique_name="com.hebibuild.leveldesign"
package/name="HebiBuild"
package/signed=true
package/app_category=2
package/retain_data_on_uninstall=true
package/exclude_from_recents=false
package/show_in_android_tv=false
package/show_in_app_library=true
package/show_as_launcher_app=false
launcher_icons/main_192x192="res://icon.png"
launcher_icons/adaptive_foreground_432x432=""
launcher_icons/adaptive_background_432x432=""
graphics/opengl_debug=false
xr_features/xr_mode=0
screen/immersive_mode=true
screen/support_small=true
screen/support_normal=true
screen/support_large=true
screen/support_xlarge=true
user_data_backup/allow=false
command_line/extra_args=""
apk_expansion/enable=false
"@
[IO.File]::WriteAllText((Join-Path $stage "export_presets.cfg"), $presets)
$code = Invoke-Godot @("--headless", "--path", $stage, "--editor", "--quit")

Write-Host "4/4 exporting the APK..."
New-Item -ItemType Directory -Force (Split-Path -Parent $Output) | Out-Null
if (Test-Path $Output) { Remove-Item $Output -Force }
$code = Invoke-Godot @("--headless", "--path", $stage, "--export-release", "Android", $Output)
$LASTGODOT | Select-String "ERROR|error:|not|fail" | Select-Object -First 30 | ForEach-Object { Write-Host "    $_" }
if (-not (Test-Path $Output)) { throw "export failed (exit $code)" }
# The v4 signature sidecar is only for "adb install --incremental"; the phone doesn't need it.
if (Test-Path "$Output.idsig") { Remove-Item "$Output.idsig" -Force }
Write-Host ("Done: {0} ({1:N0} MB)" -f $Output, ((Get-Item $Output).Length / 1MB))
