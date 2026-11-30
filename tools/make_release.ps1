<#
.SYNOPSIS
  Packs a Hebi Duo release: HebiDuo-vX.Y.Z.zip + HebiDuo-vX.Y.Z.zip.sha256 in .\dist, then prints the publish steps.
  Does NOT publish anything.

.DESCRIPTION
  The zip holds only the programs (Hebi Duo.exe, HebiBuild\HebiBuild.exe, HebiCAD\HebiCAD.exe, hebi_duo.cfg,
  README.txt) - never the licensed model packs or your scenes. The launcher's "Update" button downloads this zip,
  checks it against the .sha256 file and swaps the programs in.
  The version comes from the VERSION file (e.g. 1.2.0); the git tag / release is v1.2.0.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tools\make_release.ps1 -Build
#>
param(
    [string]$Package = "$env:USERPROFILE\Desktop\Hebi Duo (PC)",
    [string]$Out = (Join-Path (Split-Path -Parent $PSScriptRoot) "dist"),
    # Rebuild the package with make_duo.ps1 first (needs Godot + export templates, see that script).
    # It builds all three programs from this repo: launcher (root), HebiBuild\ and HebiCAD\.
    [switch]$Build
)
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$version = (Get-Content (Join-Path $root "VERSION") -Raw).Trim().TrimStart("v")
if ($version -notmatch '^\d+\.\d+\.\d+$') { throw "VERSION must look like 1.2.3 (got '$version')" }

if ($Build) { & (Join-Path $PSScriptRoot "make_duo.ps1") -Destination $Package }

$files = "Hebi Duo.exe", "HebiBuild\HebiBuild.exe", "HebiCAD\HebiCAD.exe", "hebi_duo.cfg", "README.txt"
foreach ($f in $files) { if (-not (Test-Path (Join-Path $Package $f))) { throw "Missing $f in $Package (run with -Build?)" } }

$name = "HebiDuo-v$version.zip"
New-Item -ItemType Directory -Force $Out | Out-Null
$stage = Join-Path $env:TEMP "hebiduo_release_stage"
if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }
foreach ($f in $files) {
    $dst = Join-Path $stage $f
    New-Item -ItemType Directory -Force (Split-Path -Parent $dst) | Out-Null
    Copy-Item (Join-Path $Package $f) $dst
}
$zip = Join-Path $Out $name
if (Test-Path $zip) { Remove-Item $zip -Force }
& tar.exe -a -c -f $zip -C $stage *
if ($LASTEXITCODE -ne 0) { throw "zip failed" }
Remove-Item $stage -Recurse -Force

$hash = (Get-FileHash $zip -Algorithm SHA256).Hash.ToLower()
$sum = "$zip.sha256"
[IO.File]::WriteAllText($sum, "$hash  $name`n", (New-Object Text.UTF8Encoding $false))

Write-Host ""
Write-Host ("Built {0} ({1:N1} MB)" -f $zip, ((Get-Item $zip).Length / 1MB))
Write-Host "SHA-256 $hash"
Write-Host ""
Write-Host "Publish (not done for you). Commit + push VERSION first, then either:"
Write-Host ""
Write-Host "  gh release create v$version `"$zip`" `"$sum`" --title `"Hebi Duo v$version`" --notes `"What's new...`""
Write-Host ""
Write-Host "or on github.com: Releases > Draft a new release > tag v$version > attach BOTH files above > Publish release."
