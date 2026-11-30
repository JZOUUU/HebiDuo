class_name AssetLibrary
extends RefCounted
## Scans folders for .glb/.gltf models and loads them at runtime (no Godot import step needed).

signal changed

## Folder names that only add noise to catalog categories.
const SKIP_SEGMENTS := ["models", "glb", "glb (recommended)", "gltf", "other-formats", "other formats", "fbx", "obj", "dae",
	"collada", "stl", "ply"]

var roots: PackedStringArray = []
var imported: PackedStringArray = []
## Each asset: {path, name, category, search}
var assets: Array[Dictionary] = []
var _templates := {}


func rescan() -> void:
	assets.clear()
	_resolved.clear()
	var seen := {}
	for r in roots:
		var root := r.replace("\\", "/").trim_suffix("/")
		# Packs often ship each model as GLB + FBX + OBJ + DAE: show it once, in the best format
		# (same pack + same name -> keep GLB, else glTF, FBX, DAE, OBJ, PLY, STL).
		var best := {}
		for f in Util.find_files(root, Util.MODEL_EXTS):
			if seen.has(f):
				continue
			# key = folder path without the format folders ("GLB (recommended)", "other-formats/OBJ"...) + name
			var segs: PackedStringArray = []
			for seg in f.get_base_dir().substr(root.length()).split("/", false):
				if not seg.strip_edges().to_lower() in SKIP_SEGMENTS:
					segs.append(seg.strip_edges().to_lower())
			var key := "/".join(segs) + "|" + f.get_file().get_basename().to_lower()
			var pr: int = ModelIO.PRIORITY.get(f.get_extension().to_lower(), 9)
			if not best.has(key) or pr < int(best[key][1]):
				best[key] = [f, pr]
		for key: String in best:
			var f: String = best[key][0]
			seen[f] = true
			assets.append(_make_asset(f, _category_for(f.get_base_dir(), root)))
	for p in imported:
		if not seen.has(p) and FileAccess.file_exists(p):
			seen[p] = true
			assets.append(_make_asset(p, "Imported"))
	assets.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if a.category != b.category:
			return String(a.category).naturalnocasecmp_to(b.category) < 0
		return String(a.name).naturalnocasecmp_to(b.name) < 0)
	changed.emit()


func add_imported(path: String) -> void:
	if not path in imported:
		imported.append(path)
	rescan()


func _make_asset(path: String, category: String) -> Dictionary:
	var nm := path.get_file().get_basename()
	var sort := AssetSort.classify(category, nm)
	return {"path": path, "name": nm, "category": category, "search": (category + "/" + nm).to_lower(),
		"mode": sort[0], "tab": sort[1]}


func _category_for(dir_path: String, root: String) -> String:
	var rel := dir_path.substr(root.length()).trim_prefix("/")
	var parts: Array[String] = [root.get_file()]
	for seg in rel.split("/", false):
		var s := seg.strip_edges()
		if s.to_lower() in SKIP_SEGMENTS:
			continue
		var last: String = parts[-1]
		if parts.size() > 1 and (last == s or last.begins_with(s) or s.begins_with(last)):
			# "PSX Mega Pack v3.2.1/PSX Mega Pack" -> keep the shorter, cleaner name
			if s.length() < last.length():
				parts[-1] = s
			continue
		parts.append(s)
	return "/".join(parts)


var _resolved := {}


## Finds a model / texture that a scene refers to, even if the scene was made on another PC or the packs
## moved (e.g. "C:/Users/me/Desktop/.../PSX Mega Pack/.../chair.glb" -> "<bundled assets>/PSX Mega Pack/.../chair.glb").
## Tries the saved path first, then the same relative path inside each asset folder in use.
func resolve(path: String) -> String:
	if path == "" or path.begins_with("light:") or path.begins_with("res://") or FileAccess.file_exists(path):
		return path
	if _resolved.has(path):
		return _resolved[path]
	var parts := path.replace("\\", "/").split("/", false)
	var found := path
	for i in range(1, parts.size()):
		var suffix := "/".join(parts.slice(i))
		for r in roots:
			var cand := r.path_join(suffix)
			if FileAccess.file_exists(cand):
				found = cand
				break
		if found != path:
			break
	_resolved[path] = found
	return found


## Returns the cached, prepared scene for a model file (not inside the tree; do not modify).
func get_template(path: String) -> Node3D:
	path = resolve(path)
	if _templates.has(path):
		return _templates[path]
	var tmpl := _load_gltf(path)
	if tmpl != null:
		_templates[path] = tmpl
	return tmpl


## Creates a new instance of a model (or of one node inside it when node_path is given).
## use_cache=false avoids keeping the model in memory (used for thumbnails).
func instantiate(path: String, node_path := "", use_cache := true) -> Node3D:
	path = resolve(path)
	var tmpl: Node3D = _templates.get(path)
	var fresh := false
	if tmpl == null:
		tmpl = _load_gltf(path)
		if tmpl == null:
			return null
		if use_cache:
			_templates[path] = tmpl
		else:
			fresh = true
	if fresh and node_path == "":
		return tmpl
	var src: Node = tmpl if node_path == "" else tmpl.get_node_or_null(NodePath(node_path))
	if src == null or not (src is Node3D):
		if fresh:
			tmpl.free()
		return null
	var copy := src.duplicate() as Node3D
	if node_path != "":
		copy.transform = Transform3D.IDENTITY
	if fresh:
		tmpl.free()
	return copy


## Drops the cached copy of a model file (it changed on disk, e.g. re-sent from HebiCAD).
func forget(path: String) -> void:
	path = resolve(path)
	if _templates.has(path):
		var t: Node = _templates[path]
		_templates.erase(path)
		if is_instance_valid(t):
			t.free()


func free_templates() -> void:
	for t in _templates.values():
		if is_instance_valid(t):
			t.free()
	_templates.clear()


func refresh_filters() -> void:
	for t in _templates.values():
		_prepare(t)


## Any supported model format (glTF, FBX, OBJ, DAE, STL, PLY, Godot scenes): see ModelIO.
func _load_gltf(path: String) -> Node3D:
	if not FileAccess.file_exists(path):
		push_warning("Model not found: " + path)
		return null
	var root := ModelIO.load_model(path)
	if root == null:
		push_warning("Failed to load " + path)
		return null
	_prepare(root)
	return root


func _prepare(root: Node) -> void:
	for mi in Util.mesh_instances(root):
		if mi.mesh == null:
			continue
		for s in mi.mesh.get_surface_count():
			Util.apply_filter(mi.mesh.surface_get_material(s))
