class_name PlacedObject
extends Node3D
## One object in the build: a loaded model plus picking collision and per-surface texture overrides.

const PICK_LAYER := 2
## Physics used when exporting to a Godot scene.
const BODY_TYPES: Array[String] = ["none", "static", "rigid", "area", "soft"]
const SHAPE_TYPES: Array[String] = ["trimesh", "convex", "box"]

static var _shape_cache := {}
static var _uid_counter := 0

## Stable id (kept in layouts) so the build history can follow this object through moves, deletes and undos.
var uid := ""

var body_type := "static"
var shape_type := "trimesh"
## Non-empty for light objects: {type, color, energy, range, angle, shadows}
var light_props := {}
var source_path := ""
var source_node := ""
var display_name := ""
var model: Node3D
var local_bounds := AABB()
## key "<mesh path>|<surface>" -> {texture: String, uv: [u, v], tint: "html color"}
var overrides := {}
## Curve (degrees of arc) along the longest horizontal side; 0 = straight. See MeshBender.
var bend := 0.0
var bend_axis := 0
## Bounds of the straight (unbent) model.
var flat_bounds := AABB()
## Placed by the scatter (random) brush: the brush's erase only removes these.
var scattered := false
## Custom tags (exported as node groups) - e.g. "checkpoint", "spawn", "cutscene_2" on trigger areas.
var tags: PackedStringArray = []
## Free text: why this is here / what it should do.
var notes := ""
## Moved / rotated parts of the model: path (relative to model) -> Transform3D.
var part_xforms := {}
## Hidden parts: path -> true.
var hidden_parts := {}
## Doors in this model: path ("." = whole model) -> {type, hinge, angle, dir, open, time}. See DoorSystem.
var doors := {}
## Sound played from this object (or this speaker): {stream, volume, range, loop, autoplay, music}.
var sound := {}
## Mesh parts you split into a part per material (re-done when the scene loads).
var split_paths: PackedStringArray = []
var _bodies: Array[StaticBody3D] = []
var _pickable := true
var _model_rest := Transform3D.IDENTITY
var _part_rest := {}
var _door_t := {}
var _door_tweens := {}

const MeshBender := preload("res://scripts/mesh_bender.gd")
const DoorSystem := preload("res://scripts/door_system.gd")
const TAG_COLORS: Array[Color] = [Color(0.45, 0.95, 0.55), Color(0.75, 0.5, 1.0), Color(1.0, 0.75, 0.3),
	Color(0.4, 0.8, 1.0), Color(1.0, 0.45, 0.6), Color(0.85, 0.95, 0.4)]

## Editors can hide all tag / note labels.
static var show_labels := true


static func new_uid() -> String:
	_uid_counter += 1
	return "o%x%04x" % [int(Time.get_unix_time_from_system() * 1000.0), _uid_counter]


func setup(p_model: Node3D, path: String, node_path: String, p_name: String) -> void:
	uid = new_uid()
	model = p_model
	source_path = path
	source_node = node_path
	display_name = p_name
	add_child(model)
	_model_rest = model.transform
	local_bounds = model.transform * Util.local_aabb(model)
	if local_bounds.size.length() < 0.001:
		local_bounds = AABB(Vector3(-0.25, 0, -0.25), Vector3(0.5, 0.5, 0.5))
	flat_bounds = local_bounds
	bend_axis = MeshBender.auto_axis(flat_bounds)
	# Doors that are only a material of the wall mesh (not their own node) become their own part.
	for mi in Util.mesh_instances(model):
		if mi.mesh != null and mi.mesh.get_surface_count() > 1 and not _in_door_node(mi):
			_split(mi, true)
	for n in model.find_children("*", "Node3D", true, false):
		_part_rest[Util.rel_path(model, n)] = (n as Node3D).transform
	doors = DoorSystem.detect(model, path)
	_build_collision()


## Puts a new version of the model in (e.g. re-sent from HebiCAD), keeping everything you set on the object.
func replace_model(m: Node3D) -> void:
	var keep_doors := doors.duplicate(true)
	if model != null:
		remove_child(model)
		model.queue_free()
	_bodies.clear()
	model = m
	add_child(model)
	_model_rest = model.transform
	local_bounds = model.transform * Util.local_aabb(model)
	if local_bounds.size.length() < 0.001:
		local_bounds = AABB(Vector3(-0.25, 0, -0.25), Vector3(0.5, 0.5, 0.5))
	flat_bounds = local_bounds
	bend_axis = MeshBender.auto_axis(flat_bounds)
	for mi in Util.mesh_instances(model):
		if mi.mesh != null and mi.mesh.get_surface_count() > 1 and not _in_door_node(mi):
			_split(mi, true)
	_part_rest.clear()
	for n in model.find_children("*", "Node3D", true, false):
		_part_rest[Util.rel_path(model, n)] = (n as Node3D).transform
	doors = DoorSystem.detect(model, source_path)
	for p: String in keep_doors:
		if part_node(p) != null:
			doors[p] = keep_doors[p]
	for p: String in part_xforms.keys():
		if part_node(p) == null:
			part_xforms.erase(p)
	_build_collision()
	if bend != 0.0:
		set_bend(bend)
	else:
		reapply_overrides()
	apply_parts()
	refresh_label()
	if not sound.is_empty():
		apply_sound()


# --- Curving ------------------------------------------------------------------------

func can_bend() -> bool:
	return not is_light() and model != null


## Curves the model by `deg` degrees of arc (0 = straight). Collision is rebuilt unless `live`
## (while dragging the curve handle, for speed); call finish_bend() afterwards.
func set_bend(deg: float, live := false) -> void:
	if not can_bend():
		return
	deg = clampf(deg, -360.0, 360.0)
	if absf(deg) < 0.05:
		deg = 0.0
	bend = deg
	# The rest transform, not model.transform: the landing "pop" animation scales the model briefly.
	MeshBender.apply(model, flat_bounds, bend, bend_axis, _model_rest)
	if bend == 0.0:
		local_bounds = flat_bounds
	else:
		local_bounds = MeshBender.model_bounds(model, _model_rest)
	if not live:
		finish_bend()


func finish_bend() -> void:
	for b in _bodies:
		if is_instance_valid(b):
			b.get_parent().remove_child(b)
			b.free()
	_bodies.clear()
	_build_collision()
	reapply_overrides()
	_refresh_body_layers()


# --- Parts (the model's own node tree) ------------------------------------------------

func part_node(path: String) -> Node3D:
	if model == null:
		return null
	return model if path == "." or path == "" else model.get_node_or_null(NodePath(path)) as Node3D


## Closed / resting transform of a part (your edit, or the model's original).
func part_rest(path: String) -> Transform3D:
	if part_xforms.has(path):
		return part_xforms[path]
	if path == "." or path == "":
		return _model_rest
	return _part_rest.get(path, Transform3D.IDENTITY)


func original_part_xform(path: String) -> Transform3D:
	return _model_rest if path == "." else _part_rest.get(path, Transform3D.IDENTITY)


## Sets a part's resting transform (null = back to the original). Doors keep working from the new spot.
func set_part_xform(path: String, xf: Variant) -> void:
	if xf == null or (xf as Transform3D).is_equal_approx(original_part_xform(path)):
		part_xforms.erase(path)
	else:
		part_xforms[path] = xf
	var n := part_node(path)
	if n != null:
		n.transform = part_rest(path)
	if doors.has(path):
		_apply_door(path, float(_door_t.get(path, 1.0 if doors[path].get("open", false) else 0.0)))


func set_part_hidden(path: String, on: bool) -> void:
	if on:
		hidden_parts[path] = true
	else:
		hidden_parts.erase(path)
	var n := part_node(path)
	if n != null:
		n.visible = not on
	_refresh_body_layers()


## Re-applies part edits, hidden parts and door states (after loading).
func apply_parts() -> void:
	for p: String in part_xforms:
		var n := part_node(p)
		if n != null:
			n.transform = part_xforms[p]
	for p: String in hidden_parts:
		var n := part_node(p)
		if n != null:
			n.visible = false
	for p: String in doors:
		_apply_door(p, 1.0 if doors[p].get("open", false) else 0.0)
	_refresh_body_layers()


## Parts list for the tree view: [{path, name, depth, kind}].
func part_list() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if model == null:
		return out
	var walk := func(self_fn: Callable, n: Node, depth: int) -> void:
		for c in n.get_children():
			if not (c is Node3D) or c is StaticBody3D or c is CollisionShape3D or c.has_meta("editor_only") \
					or c is AudioStreamPlayer3D or c is Label3D:
				continue
			var path := Util.rel_path(model, c)
			out.append({"path": path, "name": String(c.name), "depth": depth,
				"kind": "door" if doors.has(path) else ("mesh" if c is MeshInstance3D else "node")})
			self_fn.call(self_fn, c, depth + 1)
	walk.call(walk, model, 0)
	return out


## True if the part is one mesh with several materials (so it can be split into a part per material).
func can_split(path: String) -> bool:
	var mi := part_node(path) as MeshInstance3D
	return mi != null and mi.mesh is ArrayMesh and mi.mesh.get_surface_count() > 1 and bend == 0.0


## Splits a mesh part into one part per material (undo with unsplit_part). Returns the new part paths.
func split_part(path: String) -> PackedStringArray:
	var mi := part_node(path) as MeshInstance3D
	if mi == null or not can_split(path):
		return PackedStringArray()
	var made := _split(mi, false)
	if not path in split_paths:
		split_paths.append(path)
	for n: Node in mi.get_children():
		if n.has_meta("split_child"):
			_part_rest[Util.rel_path(model, n)] = Transform3D.IDENTITY
	finish_bend()  # rebuilds picking collision
	return made


func unsplit_part(path: String) -> void:
	var mi := part_node(path) as MeshInstance3D
	if mi == null or not mi.has_meta("unsplit_mesh"):
		return
	for n: Node in mi.get_children():
		if n.has_meta("split_child"):
			var p := Util.rel_path(model, n)
			doors.erase(p)
			part_xforms.erase(p)
			hidden_parts.erase(p)
			_part_rest.erase(p)
			mi.remove_child(n)
			n.free()
	mi.mesh = mi.get_meta("unsplit_mesh")
	mi.remove_meta("unsplit_mesh")
	var i := split_paths.find(path)
	if i >= 0:
		split_paths.remove_at(i)
	# keep the automatic door split (a door that was only a material stays a door)
	for p in _split(mi, true):
		_part_rest[p] = Transform3D.IDENTITY
		if not doors.has(p):
			make_door(p)
	finish_bend()


static var _split_cache := {}


## A mesh that already is (or sits inside) a door piece is never split automatically.
func _in_door_node(n: Node) -> bool:
	while n != null and n != self:
		if DoorSystem.is_door_name(String(n.name)):
			return true
		n = n.get_parent()
	return DoorSystem.is_door_name(source_path.get_file().get_basename())


## Moves surfaces of `mi` into child MeshInstance3Ds named after their materials.
## only_doors: just the door-like materials (automatic); otherwise every material but the first.
func _split(mi: MeshInstance3D, only_doors: bool) -> PackedStringArray:
	var mesh := mi.mesh as ArrayMesh
	var made: PackedStringArray = []
	if mesh == null or mesh.get_surface_count() < 2:
		return made
	var names: PackedStringArray = []
	var pick: Array[int] = []
	for s in mesh.get_surface_count():
		var mat := mesh.surface_get_material(s)
		var nm := mat.resource_name if mat != null and mat.resource_name != "" else "part_%d" % s
		names.append(nm)
		if only_doors:
			if DoorSystem.is_door_name(nm):
				pick.append(s)
		elif s > 0:
			pick.append(s)
	if pick.is_empty() or pick.size() == mesh.get_surface_count():
		return made
	var key := "%d|%s" % [mesh.get_instance_id(), str(pick)]
	var parts: Array = _split_cache.get(key, [])
	if parts.is_empty():
		var base := ArrayMesh.new()
		base.resource_name = mesh.resource_name
		var pieces: Array[ArrayMesh] = []
		for s in mesh.get_surface_count():
			var target := base
			if s in pick:
				target = ArrayMesh.new()
				target.resource_name = names[s]
				pieces.append(target)
			target.add_surface_from_arrays(mesh.surface_get_primitive_type(s), mesh.surface_get_arrays(s))
			target.surface_set_material(target.get_surface_count() - 1, mesh.surface_get_material(s))
			target.surface_set_name(target.get_surface_count() - 1, names[s])
		parts = [base, pieces]
		_split_cache[key] = parts
	if not mi.has_meta("unsplit_mesh"):
		mi.set_meta("unsplit_mesh", mesh)  # the untouched original
	mi.mesh = parts[0]
	var pieces2: Array = parts[1]
	for i in pieces2.size():
		var child := MeshInstance3D.new()
		child.mesh = pieces2[i]
		child.name = String(names[pick[i]]).validate_node_name()
		child.set_meta("split_child", true)
		mi.add_child(child, true)
		made.append(Util.rel_path(model, child))
	return made


## Which part a picked mesh belongs to, preferring doors (so clicking a handle finds its door).
func part_for_mesh(mi: Node) -> String:
	var n := mi
	while n != null and n != self:
		var p := Util.rel_path(model, n) if n != model else "."
		if doors.has(p):
			return p
		n = n.get_parent()
	return Util.rel_path(model, mi) if mi != model else "."


# --- Doors ------------------------------------------------------------------------

func is_door_open(path: String) -> bool:
	return bool((doors.get(path, {}) as Dictionary).get("open", false))


## The door's parent space -> this object's space (where Y is truly up).
func door_space(path: String) -> Transform3D:
	var n := part_node(path)
	return DoorSystem.door_space(model, _model_rest, n) if n != null else Transform3D.IDENTITY


## Closed door bounds in this object's space.
func door_bounds(path: String) -> AABB:
	var n := part_node(path)
	return DoorSystem.bounds_obj(door_space(path), part_rest(path), n) if n != null else AABB()


func _apply_door(path: String, t: float) -> void:
	var n := part_node(path)
	if n == null or not doors.has(path):
		return
	_door_t[path] = t
	n.transform = DoorSystem.pose(part_rest(path), door_bounds(path), doors[path], t, door_space(path))


## Opens / closes a door with a smooth swing (instant = no animation).
func set_door_open(path: String, open: bool, instant := false) -> void:
	if not doors.has(path):
		return
	doors[path]["open"] = open
	var target := 1.0 if open else 0.0
	if _door_tweens.has(path) and (_door_tweens[path] as Tween).is_valid():
		(_door_tweens[path] as Tween).kill()
	if instant or not is_inside_tree():
		_apply_door(path, target)
		return
	var tw := create_tween()
	tw.set_trans(Tween.TRANS_BACK if open else Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_method(func(x: float) -> void: _apply_door(path, x), float(_door_t.get(path, 1.0 - target)), target,
		float(doors[path].get("time", DoorSystem.OPEN_TIME)))
	_door_tweens[path] = tw


func toggle_door(path: String) -> void:
	set_door_open(path, not is_door_open(path))


## Changes a door's settings (type, hinge, angle, dir, time) and re-poses it.
func set_door_config(path: String, cfg: Dictionary) -> void:
	if cfg.is_empty():
		doors.erase(path)
		var n := part_node(path)
		if n != null:
			n.transform = part_rest(path)
		return
	doors[path] = cfg.duplicate()
	_apply_door(path, 1.0 if cfg.get("open", false) else 0.0)


func make_door(path: String) -> void:
	var n := part_node(path)
	if n == null:
		return
	var ref := Vector3(INF, 0, 0)
	if path != ".":
		ref = flat_bounds.get_center()  # the doorway's middle, object space
	set_door_config(path, DoorSystem.make_config(part_rest(path), n, String(n.name), ref, door_space(path)))


# --- Tags & notes ------------------------------------------------------------------

func tag_color() -> Color:
	if tags.is_empty():
		return Color(1, 1, 1, 0.8)
	return TAG_COLORS[absi(hash(tags[0])) % TAG_COLORS.size()]


## A floating label over the object with its tags and notes (editor only).
func refresh_label() -> void:
	var lbl := get_node_or_null("TagLabel") as Label3D
	if tags.is_empty() and notes.strip_edges() == "":
		if lbl != null:
			lbl.queue_free()
		return
	if lbl == null:
		lbl = Label3D.new()
		lbl.name = "TagLabel"
		lbl.set_meta("editor_only", true)
		lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lbl.no_depth_test = true
		lbl.fixed_size = true
		lbl.pixel_size = 0.0011
		lbl.font_size = 22
		lbl.outline_size = 8
		lbl.outline_modulate = Color(0.05, 0.05, 0.07, 0.9)
		lbl.render_priority = 5
		lbl.layers = 2
		add_child(lbl)
	var lines: PackedStringArray = []
	if not tags.is_empty():
		lines.append("# " + "  # ".join(tags))
	var nt := notes.strip_edges()
	if nt != "":
		lines.append(nt if nt.length() <= 70 else nt.substr(0, 68) + "...")
	lbl.text = "\n".join(lines)
	lbl.modulate = tag_color()
	lbl.visible = show_labels
	lbl.position = Vector3(local_bounds.get_center().x, local_bounds.end.y + 0.35, local_bounds.get_center().z)


# --- Sound -------------------------------------------------------------------------

func is_speaker() -> bool:
	return source_path.begins_with("speaker:")


## Speaker: a sound source on its own at a spot in the level.
func setup_speaker(props := {}) -> void:
	uid = new_uid()
	source_path = "speaker:"
	display_name = "Speaker"
	body_type = "none"
	model = Node3D.new()
	model.name = "Speaker"
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.72, 0.45, 1.0)
	var box := MeshInstance3D.new()
	box.name = "Icon"
	var bm := BoxMesh.new()
	bm.size = Vector3(0.22, 0.3, 0.22)
	box.mesh = bm
	box.material_override = mat
	box.set_meta("editor_only", true)
	box.layers = 2
	box.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	model.add_child(box)
	var cone := MeshInstance3D.new()
	cone.name = "Cone"
	var cm := CylinderMesh.new()
	cm.top_radius = 0.06
	cm.bottom_radius = 0.2
	cm.height = 0.2
	cone.mesh = cm
	var mat2 := mat.duplicate() as StandardMaterial3D
	mat2.albedo_color = Color(0.45, 0.95, 0.55)
	cone.material_override = mat2
	cone.transform = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-90)), Vector3(0, 0, 0.2))
	cone.set_meta("editor_only", true)
	cone.layers = 2
	cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	model.add_child(cone)
	add_child(model)
	local_bounds = AABB(Vector3(-0.2, -0.2, -0.2), Vector3(0.4, 0.4, 0.4))
	flat_bounds = local_bounds
	_add_pick_sphere(0.3)
	sound = {"stream": "", "volume": 0.0, "range": 20.0, "loop": true, "autoplay": true, "music": false}
	sound.merge(props, true)
	apply_sound()


# --- Script items ------------------------------------------------------------------
## Pre-made logic / marker items (Decorate > Script Items). Source path "script:<kind>".
## Each kind: [display name, color, tag it carries (exported as a node group + meta), note, body, box size].
## To add a kind: add a row here, a row in AssetSort.BUILTIN["Script Items"] and (optional) an Add menu entry.
const SCRIPT_KINDS := {
	"spawn": ["Player Spawner", Color(0.35, 0.9, 0.5), "player_spawn",
		"Player spawn point. The arrow shows the direction the player faces (rotate with R).", "none", Vector3(0.5, 0.05, 0.5)],
	"trigger": ["Trigger Zone", Color(1.0, 0.75, 0.25), "trigger",
		"Trigger zone: fires when something enters it (scale it to the size you need).", "area", Vector3(2, 2, 2)],
	"timer": ["Timer", Color(0.45, 0.7, 1.0), "timer",
		"Timer: fires every N seconds. Write the interval here, e.g. interval: 5", "none", Vector3(0.3, 0.3, 0.3)],
	"custom": ["Custom Script", Color(0.85, 0.5, 1.0), "script",
		"Custom script block: describe (or paste) the logic to run here.", "none", Vector3(0.3, 0.3, 0.3)],
}


func is_script_item() -> bool:
	return source_path.begins_with("script:")


func script_kind() -> String:
	return source_path.substr(7) if is_script_item() else ""


## A marker in the level: a small coloured box (plus a facing arrow for the spawner). Editor-only visuals.
func setup_script_item(kind: String) -> void:
	if not SCRIPT_KINDS.has(kind):
		kind = "custom"
	var k: Array = SCRIPT_KINDS[kind]
	uid = new_uid()
	source_path = "script:" + kind
	display_name = k[0]
	body_type = k[4]
	shape_type = "box"
	tags = PackedStringArray([k[2]])
	notes = k[3]
	model = Node3D.new()
	model.name = "ScriptItem"
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = k[1]
	var size: Vector3 = k[5]
	var box := MeshInstance3D.new()
	box.name = "Icon"
	var bm := BoxMesh.new()
	bm.size = size if kind != "trigger" else Vector3(0.3, 0.3, 0.3)
	box.mesh = bm
	box.material_override = mat
	box.set_meta("editor_only", true)
	box.layers = 2
	box.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	model.add_child(box)
	if kind == "spawn":
		var arrow := MeshInstance3D.new()
		arrow.name = "Facing"
		var cm := CylinderMesh.new()
		cm.top_radius = 0.0
		cm.bottom_radius = 0.15
		cm.height = 0.4
		arrow.mesh = cm
		arrow.material_override = mat
		# the cone's tip points along -Z, the direction the player will face
		arrow.transform = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(90)), Vector3(0, 0.1, -0.35))
		arrow.set_meta("editor_only", true)
		arrow.layers = 2
		arrow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		model.add_child(arrow)
	add_child(model)
	var half := size * 0.5 if kind != "spawn" else Vector3(0.25, 0.5, 0.5)
	local_bounds = AABB(-half, half * 2.0)
	if kind == "spawn":
		local_bounds = AABB(Vector3(-0.25, 0, -0.5), Vector3(0.5, 1.0, 0.75))
	flat_bounds = local_bounds
	_add_pick_sphere(0.3)


func _add_pick_sphere(r: float) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = PICK_LAYER if _pickable else 0
	body.collision_mask = 0
	body.set_meta("placed_object", self)
	var cs := CollisionShape3D.new()
	var sph := SphereShape3D.new()
	sph.radius = r
	cs.shape = sph
	body.add_child(cs)
	model.add_child(body)
	_bodies.append(body)


## (Re)creates the sound player from `sound`. Plays only when the editor allows it (see Main).
func apply_sound() -> void:
	var old := model.get_node_or_null("Sound") if model != null else null
	if old != null:
		model.remove_child(old)
		old.queue_free()
	if sound.is_empty() or String(sound.get("stream", "")) == "":
		return
	var stream := Util.load_audio(String(sound.stream), bool(sound.get("loop", true)))
	if stream == null:
		return
	var p: Node
	if bool(sound.get("music", false)):
		var a := AudioStreamPlayer.new()
		a.stream = stream
		a.volume_db = float(sound.get("volume", 0.0))
		a.autoplay = bool(sound.get("autoplay", true))
		p = a
	else:
		var a3 := AudioStreamPlayer3D.new()
		a3.stream = stream
		a3.volume_db = float(sound.get("volume", 0.0))
		a3.max_distance = float(sound.get("range", 20.0))
		a3.unit_size = maxf(1.0, float(sound.get("range", 20.0)) / 6.0)
		a3.autoplay = bool(sound.get("autoplay", true))
		a3.position = local_bounds.get_center()
		p = a3
	p.name = "Sound"
	p.set_meta("autoplay_wanted", bool(sound.get("autoplay", true)))
	p.set("autoplay", false)  # the editor decides when sounds play
	model.add_child(p)


func sound_player() -> Node:
	return model.get_node_or_null("Sound") if model != null else null


func play_sound(on: bool) -> void:
	var p := sound_player()
	if p == null:
		return
	if on:
		p.call("play")
	else:
		p.call("stop")


func _refresh_body_layers() -> void:
	for b in _bodies:
		if not is_instance_valid(b):
			continue
		var on := _pickable
		if on and not hidden_parts.is_empty():
			var n: Node = b.get_parent()
			while n != null and n != self:
				if n is Node3D and not (n as Node3D).visible:
					on = false
					break
				n = n.get_parent()
		b.collision_layer = PICK_LAYER if on else 0


# --- Lights -----------------------------------------------------------------------

func is_light() -> bool:
	return not light_props.is_empty()


func setup_light(kind: String, props := {}) -> void:
	uid = new_uid()
	light_props = {"type": kind, "color": "ffe6c0", "energy": 2.0 if kind != "directional" else 1.0,
		"range": 10.0, "angle": 35.0, "shadows": true}
	light_props.merge(props, true)
	source_path = "light:" + kind
	display_name = kind.capitalize() + " Light"
	body_type = "none"
	model = Node3D.new()
	model.name = "Light"
	var l: Light3D
	match kind:
		"spot": l = SpotLight3D.new()
		"directional": l = DirectionalLight3D.new()
		_: l = OmniLight3D.new()
	l.name = "Light3D"
	if kind != "omni":
		l.rotation_degrees = Vector3(-90, 0, 0)  # point down; aim it with the rotate gizmo
	model.add_child(l)

	var bulb_mat := StandardMaterial3D.new()
	bulb_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var bulb := MeshInstance3D.new()
	bulb.name = "Bulb"
	var sm := SphereMesh.new()
	sm.radius = 0.15
	sm.height = 0.3
	sm.radial_segments = 12
	sm.rings = 6
	bulb.mesh = sm
	bulb.material_override = bulb_mat
	bulb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bulb.set_meta("editor_only", true)
	bulb.layers = 2  # editor helper layer: hidden from timelapse frames
	model.add_child(bulb)
	if kind != "omni":
		var cone := MeshInstance3D.new()
		cone.name = "Direction"
		var cm := CylinderMesh.new()
		cm.top_radius = 0.0
		cm.bottom_radius = 0.1
		cm.height = 0.5
		cone.mesh = cm
		cone.material_override = bulb_mat
		cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cone.transform = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-90)), Vector3(0, 0, -0.45))
		cone.set_meta("editor_only", true)
		cone.layers = 2
		l.add_child(cone)
	add_child(model)
	local_bounds = AABB(Vector3(-0.2, -0.2, -0.2), Vector3(0.4, 0.4, 0.4))

	var body := StaticBody3D.new()
	body.collision_layer = PICK_LAYER
	body.collision_mask = 0
	body.set_meta("placed_object", self)
	var cs := CollisionShape3D.new()
	var sph := SphereShape3D.new()
	sph.radius = 0.3
	cs.shape = sph
	body.add_child(cs)
	model.add_child(body)
	_bodies.append(body)
	apply_light()


func apply_light() -> void:
	var l := model.get_node_or_null("Light3D") as Light3D
	if l == null:
		return
	var col := Color.html(String(light_props.color))
	l.light_color = col
	l.light_energy = float(light_props.energy)
	l.shadow_enabled = bool(light_props.shadows)
	if l is OmniLight3D:
		(l as OmniLight3D).omni_range = float(light_props.range)
	elif l is SpotLight3D:
		(l as SpotLight3D).spot_range = float(light_props.range)
		(l as SpotLight3D).spot_angle = float(light_props.angle)
	var bulb := model.get_node_or_null("Bulb") as MeshInstance3D
	if bulb != null:
		(bulb.material_override as StandardMaterial3D).albedo_color = col


func set_light_props(props: Dictionary) -> void:
	light_props = props.duplicate()
	apply_light()


func _build_collision() -> void:
	for mi in Util.mesh_instances(model):
		if mi.mesh == null:
			continue
		var shape: Shape3D = _shape_cache.get(mi.mesh)
		if shape == null:
			shape = mi.mesh.create_trimesh_shape()
			if shape == null:
				continue
			# Picking must work from both sides (single-sided walls, flipped winding in some packs).
			if shape is ConcavePolygonShape3D:
				(shape as ConcavePolygonShape3D).backface_collision = true
			_shape_cache[mi.mesh] = shape
		var body := StaticBody3D.new()
		body.collision_layer = PICK_LAYER if _pickable else 0
		body.collision_mask = 0
		body.set_meta("placed_object", self)
		body.set_meta("mesh_instance", mi)
		var cs := CollisionShape3D.new()
		cs.shape = shape
		body.add_child(cs)
		mi.add_child(body)
		_bodies.append(body)


func set_pickable(on: bool) -> void:
	_pickable = on
	_refresh_body_layers()


# --- Surfaces & texture overrides -------------------------------------------------

func get_surfaces() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for mi in Util.mesh_instances(model):
		if mi.mesh == null:
			continue
		var rel := Util.rel_path(model, mi)
		for s in mi.mesh.get_surface_count():
			var mat := mi.mesh.surface_get_material(s)
			var mat_name := mat.resource_name if mat != null and mat.resource_name != "" else "surface %d" % s
			out.append({"key": "%s|%d" % [rel, s], "mesh": mi, "surface": s,
				"label": "%s / %s" % [mi.name, mat_name]})
	return out


func resolve(key: String) -> Array:
	var parts := key.rsplit("|", true, 1)
	if parts.size() != 2:
		return []
	var mi := (model if parts[0] == "." else model.get_node_or_null(NodePath(parts[0]))) as MeshInstance3D
	var s := int(parts[1])
	if mi == null or mi.mesh == null or s >= mi.mesh.get_surface_count():
		return []
	return [mi, s]


func get_override(key: String) -> Dictionary:
	return (overrides.get(key, {}) as Dictionary).duplicate(true)


func set_override(key: String, data: Dictionary) -> void:
	var r := resolve(key)
	if r.is_empty():
		return
	var mi: MeshInstance3D = r[0]
	var s: int = r[1]
	if data.is_empty():
		overrides.erase(key)
		mi.set_surface_override_material(s, null)
		return
	overrides[key] = data.duplicate(true)
	var base := mi.mesh.surface_get_material(s)
	var mat: StandardMaterial3D
	if base is StandardMaterial3D:
		mat = base.duplicate()
	else:
		mat = StandardMaterial3D.new()
	if data.has("texture"):
		var tex := Util.load_texture(data.texture)
		if tex != null:
			mat.albedo_texture = tex
			mat.resource_name = tex.resource_name
	if data.has("uv"):
		mat.uv1_scale = Vector3(float(data.uv[0]), float(data.uv[1]), 1.0)
	if data.has("tint"):
		mat.albedo_color = Color.html(data.tint)
	if data.has("metallic"):
		mat.metallic = float(data.metallic)
	if data.has("roughness"):
		mat.roughness = float(data.roughness)
	Util.apply_filter(mat)
	mi.set_surface_override_material(s, mat)


func reapply_overrides() -> void:
	for key in overrides.keys():
		set_override(key, overrides[key])


## Maps a physics hit (body + face index) to a surface key.
func surface_from_hit(body: Object, face_index: int) -> String:
	if not body.has_meta("mesh_instance"):
		return ""
	var mi: MeshInstance3D = body.get_meta("mesh_instance")
	var s := 0
	if face_index >= 0 and mi.mesh is ArrayMesh:
		var am := mi.mesh as ArrayMesh
		var acc := 0
		for i in am.get_surface_count():
			if am.surface_get_primitive_type(i) != Mesh.PRIMITIVE_TRIANGLES:
				continue
			var il := am.surface_get_array_index_len(i)
			var n: int = (il if il > 0 else am.surface_get_array_len(i)) / 3
			if face_index < acc + n:
				s = i
				break
			acc += n
	return "%s|%d" % [Util.rel_path(model, mi), s]


func to_dict() -> Dictionary:
	var d := {"uid": uid, "path": source_path, "node": source_node, "name": display_name,
		"transform": var_to_str(transform), "overrides": overrides.duplicate(true),
		"physics": {"body": body_type, "shape": shape_type}}
	if is_light():
		d["light"] = light_props.duplicate()
	if bend != 0.0:
		d["bend"] = bend
	if scattered:
		d["scatter"] = true
	if not tags.is_empty():
		d["tags"] = Array(tags)
	if notes != "":
		d["notes"] = notes
	if not part_xforms.is_empty():
		var px := {}
		for p: String in part_xforms:
			px[p] = var_to_str(part_xforms[p])
		d["parts"] = px
	if not hidden_parts.is_empty():
		d["hidden"] = hidden_parts.keys()
	if not split_paths.is_empty():
		d["splits"] = Array(split_paths)
	d["doors"] = doors.duplicate(true)
	if not sound.is_empty():
		d["sound"] = sound.duplicate()
	return d


## Applies the extra fields of a saved object (tags, notes, parts, doors, sound).
func load_extras(d: Dictionary) -> void:
	for p in d.get("splits", []):
		split_part(String(p))  # before parts / doors, which may refer to the split pieces
	tags = PackedStringArray(d.get("tags", []))
	notes = String(d.get("notes", ""))
	var px: Dictionary = d.get("parts", {})
	for p: String in px:
		var xf: Variant = str_to_var(String(px[p]))
		if xf is Transform3D:
			part_xforms[p] = xf
	for p in d.get("hidden", []):
		hidden_parts[String(p)] = true
	if d.has("doors"):
		var saved: Dictionary = d.doors
		for p: String in saved:
			if part_node(p) == null:
				continue
			var s: Dictionary = (saved[p] as Dictionary).duplicate()
			if int(s.get("v", 1)) < 2 and doors.has(p):
				# saved by an older version (hinge worked out in the wrong space): keep your choices,
				# take the freshly worked-out hinge
				var fresh: Dictionary = (doors[p] as Dictionary).duplicate()
				for k in ["type", "angle", "open", "time"]:
					if s.has(k):
						fresh[k] = s[k]
				s = fresh
			doors[p] = s
		for p: String in doors.keys():
			if not saved.has(p):
				doors.erase(p)  # you removed this door
	if d.has("sound"):
		sound = (d.sound as Dictionary).duplicate()
		apply_sound()
	apply_parts()
	refresh_label()


func copy_settings_from(other: PlacedObject) -> void:
	body_type = other.body_type
	shape_type = other.shape_type
	for p in other.split_paths:
		if not p in split_paths:
			split_part(p)
	tags = other.tags.duplicate()
	notes = other.notes
	part_xforms = other.part_xforms.duplicate()
	hidden_parts = other.hidden_parts.duplicate()
	for p: String in other.doors:
		doors[p] = (other.doors[p] as Dictionary).duplicate()
		doors[p]["open"] = false
	if not other.sound.is_empty():
		sound = other.sound.duplicate()
		apply_sound()
	apply_parts()
	refresh_label()
	if other.bend != 0.0 and can_bend():
		set_bend(other.bend)
	if other.is_light():
		set_light_props(other.light_props)
	for k in other.overrides:
		set_override(k, other.overrides[k])
