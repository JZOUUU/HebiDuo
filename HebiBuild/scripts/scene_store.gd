class_name SceneStore
extends RefCounted
## Every scene lives in user://scenes/<id>/ :
##   scene.json   the level (same format as Save Layout)
##   meta.json    name, created / modified times, object count
##   thumb.png    picture for the main menu
##   timelapse/   numbered JPEG frames of the build

## "" = the scenes folder inside the data folder (user:// normally, the portable data folder when portable).
## Tests point this somewhere else so they never touch your real scenes.
static var root_path := ""


static func root_abs() -> String:
	var r := AppPaths.path("scenes") if root_path == "" else ProjectSettings.globalize_path(root_path)
	DirAccess.make_dir_recursive_absolute(r)
	return r


static func dir_of(id: String) -> String:
	return root_abs().path_join(id)


static func scene_file(id: String) -> String:
	return dir_of(id).path_join("scene.json")


static func thumb_file(id: String) -> String:
	return dir_of(id).path_join("thumb.png")


static func timelapse_dir(id: String) -> String:
	return dir_of(id).path_join("timelapse")


## engine: the game engine this scene is for ("godot", "unity", "unreal" or "" = not chosen / any).
static func create(scene_name: String, engine := "") -> String:
	var id := "s%d_%04d" % [int(Time.get_unix_time_from_system()), randi() % 10000]
	DirAccess.make_dir_recursive_absolute(dir_of(id))
	var now := Time.get_unix_time_from_system()
	write_meta(id, {"name": scene_name, "created": now, "modified": now, "objects": 0, "engine": engine})
	return id


static func set_meta_value(id: String, key: String, value: Variant) -> void:
	var m := read_meta(id)
	m[key] = value
	write_meta(id, m)


static func exists(id: String) -> bool:
	return id != "" and DirAccess.dir_exists_absolute(dir_of(id))


static func read_meta(id: String) -> Dictionary:
	var txt := FileAccess.get_file_as_string(dir_of(id).path_join("meta.json"))
	var d: Variant = JSON.parse_string(txt) if txt != "" else null
	return d if d is Dictionary else {"name": id, "created": 0.0, "modified": 0.0, "objects": 0}


static func write_meta(id: String, meta: Dictionary) -> void:
	var f := FileAccess.open(dir_of(id).path_join("meta.json"), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(meta, "\t"))


static func rename(id: String, new_name: String) -> void:
	var m := read_meta(id)
	m.name = new_name
	write_meta(id, m)


## All scenes, most recently edited first: [{id, name, modified, objects, frames, ...}]
static func list() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var d := DirAccess.open(root_abs())
	if d == null:
		return out
	for sub in d.get_directories():
		var m := read_meta(sub)
		m["id"] = sub
		m["frames"] = Timelapse.frame_files(timelapse_dir(sub)).size()
		out.append(m)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.modified) > float(b.modified))
	return out


static func next_untitled_name() -> String:
	var used := {}
	for s in list():
		used[String(s.name)] = true
	var n := 1
	while used.has("Untitled %d" % n):
		n += 1
	return "Untitled %d" % n


static func duplicate_scene(id: String) -> String:
	var m := read_meta(id)
	var copy := create(String(m.name) + " (copy)")
	_copy_dir(dir_of(id), dir_of(copy))
	var cm := read_meta(id)
	cm.name = String(m.name) + " (copy)"
	cm.modified = Time.get_unix_time_from_system()
	write_meta(copy, cm)
	return copy


static func delete_scene(id: String) -> void:
	if exists(id):
		_remove_dir(dir_of(id))


static func _copy_dir(from: String, to: String) -> void:
	DirAccess.make_dir_recursive_absolute(to)
	var d := DirAccess.open(from)
	if d == null:
		return
	for f in d.get_files():
		DirAccess.copy_absolute(from.path_join(f), to.path_join(f))
	for sub in d.get_directories():
		_copy_dir(from.path_join(sub), to.path_join(sub))


static func _remove_dir(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	for f in d.get_files():
		DirAccess.remove_absolute(path.path_join(f))
	for sub in d.get_directories():
		_remove_dir(path.path_join(sub))
	DirAccess.remove_absolute(path)


## "just now", "5 min ago", "3 h ago", "2 days ago"
static func ago(unix: float) -> String:
	var s := Time.get_unix_time_from_system() - unix
	if s < 60:
		return "just now"
	if s < 3600:
		return "%d min ago" % int(s / 60)
	if s < 86400:
		return "%d h ago" % int(s / 3600)
	return "%d days ago" % int(s / 86400)
