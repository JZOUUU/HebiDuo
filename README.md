# Hebi Duo

Godot launcher for **HebiBuild** (level design) and **HebiCAD** (modelling): open either one, or both side by side.
This repo holds the launcher and its build/release scripts. The HebiBuild and HebiCAD sources are separate Godot
projects (`SceneBuilder` and `meshcraft` on the author's PC, see `tools/make_duo.ps1`); their exported programs are
included in every release package.

## How updates work

- The repo is `JZOUUU/HebiDuo` (public). It is set in one place: the `REPO` constant at the top of the update section of `launcher.gd`.
- The installed version is the `VERSION` file (e.g. `1.0.0`, shown in the window title).
- On launch the launcher asks `https://api.github.com/repos/JZOUUU/HebiDuo/releases/latest` in the background. If it is offline or anything fails, nothing happens. If a newer version (semver compare against the release tag `vX.Y.Z`) exists, the footer button turns green: **Update to vX.Y.Z**. The check only informs.
- Clicking the button (with HebiBuild and HebiCAD closed) downloads `HebiDuo-vX.Y.Z.zip` and `HebiDuo-vX.Y.Z.zip.sha256` over HTTPS and compares the zip's SHA-256 with the published one. On mismatch it refuses and deletes the download.
- Then a small PowerShell helper (written by the launcher, not downloaded) runs after the launcher exits: it unpacks to a temp folder, backs up the old files to `_backup\v<old>`, copies in the new programs, and restores the backup if anything fails. It then asks whether to start Hebi Duo; nothing new is started without that click.
- The package contains only the programs: `Hebi Duo.exe`, `HebiBuild\HebiBuild.exe`, `HebiCAD\HebiCAD.exe`, `hebi_duo.cfg`, `README.txt`. Your models (`HebiBuild\assets`) and scenes (`HebiBuild\data`) are never touched.
- Updating only works in the installed (exported) Windows build, not from the Godot editor.

## Cut a release

1. Bump `VERSION` (e.g. `1.1.0`) and commit + push it.
2. Build the package and the release files (needs Godot with Windows export templates, see `tools/make_duo.ps1`):
   ```powershell
   powershell -ExecutionPolicy Bypass -File tools\make_release.ps1 -Build
   ```
   (omit `-Build` to pack an already built `Hebi Duo (PC)` folder). This writes `dist\HebiDuo-v1.1.0.zip` and `dist\HebiDuo-v1.1.0.zip.sha256`. It publishes nothing.
3. Publish, either with the GitHub CLI (the script prints the exact command):
   ```powershell
   gh release create v1.1.0 dist\HebiDuo-v1.1.0.zip dist\HebiDuo-v1.1.0.zip.sha256 --title "Hebi Duo v1.1.0" --notes "What's new"
   ```
   or on github.com: **Releases > Draft a new release**, new tag `v1.1.0`, attach **both** files, **Publish release**.

Both files must be attached and named exactly as above, or the launcher will not offer the update.
Build paths on another PC: set `HEBIDUO_ASSETS` (model packs) or pass the `-HebiBuildSrc`, `-HebiCadSrc`, `-ExportGodot` parameters of `make_duo.ps1`.
