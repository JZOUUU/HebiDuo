class_name EngineExport
extends RefCounted
## "Export to <engine>": one click turns the open scene into something that works in that engine straight away.
##   Godot  -> <folder>/<Scene>.tscn  (physics, doors with open()/close(), triggers with tags, sounds, lights,
##             the timeline as an AnimationPlayer; scripts are built into the scene)
##   Unity  -> <Assets>/HebiBuild/<Scene>/<Scene>.fbx + _textures + _sounds + .hebibuild.json, and
##             <Assets>/HebiBuild/Scripts/*.cs (runtime) + Scripts/Editor/HebiBuildSetup.cs: the level appears in the
##             open scene by itself; doors, triggers, sounds, lights, physics and the timeline work on Play.
##   Unreal -> <folder>/<Scene>/<Scene>.fbx + _textures + _sounds + .hebibuild.json + hebibuild_setup.py
##             (Tools > Execute Python Script): places, tags and lights the level, builds Level Sequences.
## Data in the .hebibuild.json is in HebiBuild's own space (Y up, metres); the engine-side scripts convert it.

const FbxWriter := preload("res://scripts/fbx_writer.gd")
const DoorSystem := preload("res://scripts/door_system.gd")
const UNITY_FILES := ["HebiData", "HebiLevel", "HebiDoor", "HebiTimeline", "HebiTags", "HebiTrigger"]

var main: Node
var warnings: PackedStringArray = []


func _init(m: Node) -> void:
	main = m


static func safe_name(s: String) -> String:
	var n := s.strip_edges().replace(" ", "_").validate_filename()
	return n if n != "" else "Level"


## Returns {ok, path (main file), folder, note}.
func export_package(engine: String, dir: String, scene_name: String) -> Dictionary:
	var nm := safe_name(scene_name)
	match engine:
		"godot":
			return await _godot(dir, nm)
		"unity":
			return await _unity(dir, nm)
		"unreal":
			return await _unreal(dir, nm)
	return {"ok": false, "note": "No engine chosen for this scene."}


# --- Godot -----------------------------------------------------------------------------------------

func _godot(dir: String, nm: String) -> Dictionary:
	var path := dir.path_join(nm + ".tscn")
	var err: Error = await main._export_godot_scene(path, false, {"physics": true, "env": true, "compress": true})
	return {"ok": err == OK, "path": path, "folder": dir,
		"note": "Open %s in Godot. Doors: call open() / close() / toggle() on them (or click). Triggers emit \"triggered(body, tags)\". The timeline plays by itself." % path.get_file()}


# --- shared: FBX + data for Unity / Unreal -----------------------------------------------------------

## Builds the FBX items and the level data. Every name here is the same as the node name in the FBX.
func collect(sounds_dir: String) -> Dictionary:
	var names := {}
	var items: Array = []
	var objs: Array = []
	var doors: Array = []
	var frames := {}   # uid -> [name, owner frame correction (model rest)]
	for o: PlacedObject in main._objects():
		var uname := _unique(safe_name(o.display_name), names)
		var ox: Transform3D = o.global_transform
		var e := {"name": uname, "body": o.body_type, "shape": o.shape_type, "tags": Array(o.tags), "notes": o.notes,
			"trigger": o.body_type == "area"}
		if o.is_light():
			e["x"] = _xf(ox)
			e["light"] = {"type": String(o.light_props.type), "color": _col(Color.html(String(o.light_props.color))),
				"energy": float(o.light_props.energy), "range": float(o.light_props.range), "angle": float(o.light_props.angle),
				"shadows": bool(o.light_props.shadows)}
			objs.append(e)
			continue
		if not o.sound.is_empty() and String(o.sound.get("stream", "")) != "":
			var f := _copy_sound(String(o.sound.stream), sounds_dir)
			if f != "":
				e["sound"] = {"file": f, "volume": float(o.sound.get("volume", 0.0)), "range": float(o.sound.get("range", 20.0)),
					"loop": bool(o.sound.get("loop", true)), "autoplay": bool(o.sound.get("autoplay", true)), "music": bool(o.sound.get("music", false))}
		if o.is_script_item():
			e["x"] = _xf(ox)
			e["script_item"] = o.script_kind()   # spawn / trigger / timer / custom (tags + notes carry the details)
			e["box_center"] = _v(o.local_bounds.get_center())
			e["box_size"] = _v(o.local_bounds.size)
			objs.append(e)
			continue
		if o.is_speaker():
			e["x"] = _xf(ox)
			objs.append(e)
			continue
		var mr: Transform3D = o.part_rest(".")   # the FBX node frame = object * model rest
		var frame := ox * mr
		e["x"] = _xf(frame)
		var lb: AABB = mr.affine_inverse() * o.local_bounds
		e["box_center"] = _v(lb.get_center())
		e["box_size"] = _v(lb.size)
		frames[o.uid] = [uname, mr]
		var copy := o.model.duplicate() as Node3D
		Util.strip_editor_nodes(copy)
		var di := 0
		var whole_door := false
		var my_doors: Array = []   # [door entry, item, absolute samples] for this object
		for p: String in o.doors:
			var cfg: Dictionary = o.doors[p]
			var leaf_copy: Node3D = copy if p == "." else copy.get_node_or_null(NodePath(p)) as Node3D
			if leaf_copy == null:
				continue
			var b := o.door_bounds(p)
			var closed := o.door_space(p) * o.part_rest(p)   # leaf -> object space, closed
			var leaf_name := uname
			var leaf_mesh: ArrayMesh
			if p == ".":
				whole_door = true
				leaf_mesh = Util.merge_meshes(copy)
			else:
				di += 1
				leaf_name = _unique("%s__door%d" % [uname, di], names)
				leaf_mesh = Util.merge_meshes(leaf_copy)
				leaf_copy.get_parent().remove_child(leaf_copy)
				leaf_copy.free()
			if leaf_mesh == null:
				continue
			var samples: Array = []
			var abs_samples: Array = []
			for k in 13:
				var w := DoorSystem.motion(b, cfg, k / 12.0) * closed
				# a door inside a model moves relative to its object; a loose door moves in the level
				samples.append(_xf(ox * w if p == "." else mr.affine_inverse() * w))
				abs_samples.append(_xf(ox * w))
			var de := {"leaf": leaf_name, "owner": uname if p != "." else "", "type": String(cfg.get("type", "swing")),
				"time": float(cfg.get("time", 0.75)), "open": bool(cfg.get("open", false)), "samples": samples}
			doors.append(de)
			var it := {"name": leaf_name if p != "." else uname, "xf": ox * closed, "mesh": leaf_mesh, "key": ""}
			items.append(it)
			my_doors.append([de, it, abs_samples])
		if not whole_door:
			var body := Util.merge_meshes(copy)
			if body != null:
				var key := "%s|%s|%s|%s|%s" % [o.source_path, o.source_node, JSON.stringify(o.overrides), o.bend,
					var_to_str(o.part_xforms) + str(o.hidden_parts.keys()) + str(o.doors.keys())]
				items.append({"name": uname, "xf": frame, "mesh": body, "key": key})
			elif not my_doors.is_empty():
				# nothing but the door (a loose door): the door itself carries the object's name, tags and notes
				var first: Array = my_doors[0]
				names.erase(String(first[0].leaf))
				first[0].leaf = uname
				first[0].owner = ""
				first[0].samples = first[2]
				first[1].name = uname
				e["x"] = _xf(ox * TimelinePanel.arr_to_xf([1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0]) * o.door_space(o.doors.keys()[0]) * o.part_rest(o.doors.keys()[0]))
		copy.free()
		objs.append(e)
	# terrain + water as plain static objects
	if main.terrain != null:
		var baked: Image = await main.terrain.bake_albedo(2048)
		var tn: Node3D = main.terrain.build_glb_export(baked)
		var tm := Util.merge_meshes(tn)
		if tm != null:
			var tname := _unique("Terrain", names)
			items.append({"name": tname, "xf": tn.transform, "mesh": tm, "key": "terrain"})
			objs.append({"name": tname, "x": _xf(tn.transform), "body": "static", "shape": "trimesh", "tags": ["terrain"], "notes": ""})
		tn.free()
	if main.water.get_child_count() > 0:
		var wn: Node3D = main.water.build_glb_export()
		var wm := Util.merge_meshes(wn)
		if wm != null:
			var wname := _unique("Water", names)
			items.append({"name": wname, "xf": wn.transform, "mesh": wm, "key": "water"})
			objs.append({"name": wname, "x": _xf(wn.transform), "body": "none", "shape": "trimesh", "tags": ["water"], "notes": ""})
		wn.free()
	# timeline: object keys as FBX-node frames
	var tracks: Array = []
	var tl: Dictionary = main.timeline.get_data()
	for uid: String in tl.get("tracks", {}):
		if not frames.has(uid):
			continue
		var keys: Array = []
		for k: Dictionary in tl.tracks[uid]:
			keys.append({"t": float(k.t), "x": _xf(TimelinePanel.arr_to_xf(k.xf) * (frames[uid][1] as Transform3D))})
		tracks.append({"obj": frames[uid][0], "keys": keys})
	var data := {"version": 1, "scene": "", "objects": objs, "doors": doors, "anim_length": float(tl.get("length", 10.0)),
		"anim_loop": bool(tl.get("loop", true)), "tracks": tracks}
	if main.sun != null and main.sun.visible:
		data["sun"] = {"type": "directional", "color": _col(main.sun.light_color), "energy": main.sun.light_energy, "range": 0.0, "angle": 0.0,
			"shadows": main.sun.shadow_enabled}
		data["sun_x"] = _xf(main.sun.global_transform)
	return {"items": items, "data": data}


func _write_level(base: String, nm: String) -> Dictionary:
	DirAccess.make_dir_recursive_absolute(base)
	var c := await collect(base.path_join(nm + "_sounds"))
	if (c.items as Array).is_empty():
		return {"ok": false, "note": "Nothing to export yet."}
	c.data.scene = nm
	var fbx := base.path_join(nm + ".fbx")
	var err: Error = FbxWriter.new().save(fbx, c.items)
	if err != OK:
		return {"ok": false, "note": "Could not write %s (error %d)" % [fbx, err]}
	var jf := FileAccess.open(base.path_join(nm + ".hebibuild.json"), FileAccess.WRITE)
	jf.store_string(JSON.stringify(c.data, "\t"))
	jf.close()
	return {"ok": true, "path": fbx, "folder": base}


# --- Unity --------------------------------------------------------------------------------------------

func _unity(assets: String, nm: String) -> Dictionary:
	var root := assets.path_join("HebiBuild")
	var r := await _write_level(root.path_join(nm), nm)
	if not r.ok:
		return r
	var sd := root.path_join("Scripts")
	DirAccess.make_dir_recursive_absolute(sd.path_join("Editor"))
	for f: String in UNITY_FILES:
		_copy_template("res://engine_templates/unity/%s.cs.txt" % f, sd.path_join(f + ".cs"))
	_copy_template("res://engine_templates/unity/HebiBuildSetup.cs.txt", sd.path_join("Editor").path_join("HebiBuildSetup.cs"))
	var in_assets := assets.get_file() == "Assets" or FileAccess.file_exists(assets.get_base_dir().path_join("ProjectSettings/ProjectVersion.txt"))
	r.note = ("Switch to Unity: the level appears in the open scene by itself - press Play." if in_assets
		else "Tip: choose your Unity project's Assets folder (File > Export to Your Engine - Choose Folder).")
	return r


# --- Unreal -------------------------------------------------------------------------------------------

func _unreal(dir: String, nm: String) -> Dictionary:
	var base := dir.path_join(nm)
	var r := await _write_level(base, nm)
	if not r.ok:
		return r
	var src := FileAccess.get_file_as_string("res://engine_templates/unreal/hebibuild_setup.py.txt")
	var f := FileAccess.open(base.path_join("hebibuild_setup.py"), FileAccess.WRITE)
	f.store_string(src.replace("{SCENE}", nm))
	f.close()
	r.note = "In Unreal: Tools > Execute Python Script... > %s/hebibuild_setup.py - the level is placed and set up." % nm
	return r


# --- helpers -------------------------------------------------------------------------------------------

func _copy_template(from: String, to: String) -> void:
	var txt := FileAccess.get_file_as_string(from)
	if txt == "":
		warnings.append("missing template " + from)
		return
	var f := FileAccess.open(to, FileAccess.WRITE)
	f.store_string(txt)
	f.close()


func _copy_sound(src: String, dir: String) -> String:
	src = main.library.resolve(src)
	if not FileAccess.file_exists(src):
		return ""
	DirAccess.make_dir_recursive_absolute(dir)
	DirAccess.copy_absolute(src, dir.path_join(src.get_file()))
	return src.get_file()


static func _unique(n: String, names: Dictionary) -> String:
	var out := n
	var k := 1
	while names.has(out):
		k += 1
		out = "%s_%d" % [n, k]
	names[out] = true
	return out


static func _xf(t: Transform3D) -> Dictionary:
	var q := t.basis.orthonormalized().get_rotation_quaternion()
	var s := t.basis.get_scale()
	return {"p": [t.origin.x, t.origin.y, t.origin.z], "q": [q.x, q.y, q.z, q.w], "s": [s.x, s.y, s.z]}


static func _v(v: Vector3) -> Array:
	return [v.x, v.y, v.z]


static func _col(c: Color) -> Array:
	return [c.r, c.g, c.b]
