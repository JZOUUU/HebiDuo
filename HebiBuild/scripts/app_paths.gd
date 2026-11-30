class_name AppPaths
extends RefCounted
## Where HebiBuild keeps its data and finds its assets.
## Normal:   settings, scenes and thumbnails live in user:// (%APPDATA%\Godot\app_userdata\HebiBuild).
## Portable: the launcher passes   -- --data "<folder>" --assets "<folder>"   so everything travels with the
##           portable folder (USB stick / cloud drive) and works on any of your PCs.

const MARKER := "scene_builder_portable.txt"

static var data_dir := "user://"
static var assets_dir := ""
static var portable := false


static func init_from_args() -> void:
	# Bundled layout (the portable "HebiBuild" folder): app/ next to assets/ and data/.
	# These are picked up automatically, however the app is started.
	var beside := ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()
	if OS.has_feature("template"):  # exported .exe: look next to the executable
		beside = OS.get_executable_path().get_base_dir()
	# Only folders made by the packaging script (they carry a marker file) are used.
	if FileAccess.file_exists(beside.path_join("assets").path_join(MARKER)):
		assets_dir = beside.path_join("assets")
	if FileAccess.file_exists(beside.path_join("data").path_join(MARKER)):
		data_dir = beside.path_join("data")
		portable = true
	# Android: the slim asset set is packed inside the app (made by tools/make_android.ps1).
	if FileAccess.file_exists("res://mobile_assets".path_join(MARKER)):
		assets_dir = "res://mobile_assets"
	var args := OS.get_cmdline_user_args()
	for i in args.size():
		var a := args[i]
		var val := ""
		if a.begins_with("--data=") or a.begins_with("--assets="):
			val = a.split("=", true, 1)[1]
		elif (a == "--data" or a == "--assets") and i + 1 < args.size():
			val = args[i + 1]
		else:
			continue
		val = val.strip_edges().trim_suffix("\\").trim_suffix("/").replace("\\", "/")
		if a.begins_with("--data"):
			DirAccess.make_dir_recursive_absolute(val)
			data_dir = val
			portable = true
		else:
			assets_dir = val


## Earlier names of this app, newest first ("Hebiko", before that "Scene Builder").
const OLD_NAMES := ["Hebiko", "Scene Builder"]


## On first start under the new name, bring the settings, scenes and thumbnails across from the
## newest old-name folder (the old folder is left as it was, as a backup).
static func migrate_old_name() -> void:
	if portable:
		return
	var new_dir := ProjectSettings.globalize_path("user://").trim_suffix("/")
	if FileAccess.file_exists(new_dir.path_join("settings.cfg")):
		return  # already migrated (or a fresh install that has been used)
	for old_name: String in OLD_NAMES:
		var old_dir := new_dir.get_base_dir().path_join(old_name)
		if new_dir.get_file() == old_name or not DirAccess.dir_exists_absolute(old_dir):
			continue
		for item in ["settings.cfg", "scenes", "thumbs"]:
			var src := old_dir.path_join(item)
			if FileAccess.file_exists(src):
				DirAccess.copy_absolute(src, new_dir.path_join(item))
			elif DirAccess.dir_exists_absolute(src):
				_copy_dir(src, new_dir.path_join(item))
		print("HebiBuild: brought over settings and scenes from the old %s folder." % old_name)
		return


static func _copy_dir(from: String, to: String) -> void:
	DirAccess.make_dir_recursive_absolute(to)
	var d := DirAccess.open(from)
	if d == null:
		return
	for f in d.get_files():
		DirAccess.copy_absolute(from.path_join(f), to.path_join(f))
	for sub in d.get_directories():
		_copy_dir(from.path_join(sub), to.path_join(sub))


## Published (.exe) build without its models yet (a fresh Hebi Duo on another PC): looks for an older
## Hebiko / HebiBuild portable folder in your usual places. Returns that folder ("" if none).
static func find_old_portable() -> String:
	if not OS.has_feature("template") or assets_dir != "":
		return ""
	var home := OS.get_environment("USERPROFILE").replace("\\", "/")
	var here := OS.get_executable_path().get_base_dir()
	for start in [home.path_join("Documents"), home.path_join("Desktop"), home.path_join("Downloads"), home.path_join("OneDrive")]:
		var hit := _find_marker(start, 6, here)
		if hit != "":
			return hit
	return ""


static func _find_marker(dir: String, depth: int, skip: String) -> String:
	if depth < 0 or not DirAccess.dir_exists_absolute(dir) or dir.begins_with(skip):
		return ""
	if FileAccess.file_exists(dir.path_join("assets").path_join(MARKER)):
		return dir
	var d := DirAccess.open(dir)
	if d == null:
		return ""
	for sub in d.get_directories():
		if sub.begins_with(".") or sub in ["node_modules", "AppData", "$RECYCLE.BIN"]:
			continue
		var r := _find_marker(dir.path_join(sub), depth - 1, skip)
		if r != "":
			return r
	return ""


## Moves the old folder's models and scenes next to this .exe (same drive: instant; otherwise copied).
static func bring_over(old_root: String) -> bool:
	var here := OS.get_executable_path().get_base_dir()
	for sub in ["assets", "data"]:
		var src := old_root.path_join(sub)
		var dst := here.path_join(sub)
		if not DirAccess.dir_exists_absolute(src) or FileAccess.file_exists(dst.path_join(MARKER)):
			continue  # nothing to bring, or already here
		if DirAccess.dir_exists_absolute(dst) and DirAccess.get_files_at(dst).is_empty() and DirAccess.get_directories_at(dst).is_empty():
			DirAccess.remove_absolute(dst)  # an empty placeholder folder would block the move
		if DirAccess.rename_absolute(src, dst) != OK:
			_copy_dir(src, dst)  # another drive: copy instead
	return FileAccess.file_exists(here.path_join("assets").path_join(MARKER))


## Absolute path of a file / folder inside the data folder.
static func path(rel: String) -> String:
	return ProjectSettings.globalize_path(data_dir).path_join(rel)
