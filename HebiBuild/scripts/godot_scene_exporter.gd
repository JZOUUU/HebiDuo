class_name GodotSceneExporter
extends RefCounted
## Exports the level as a Godot scene (.tscn / .scn) with real physics bodies, collision shapes,
## materials and (optionally) the sun + environment, ready to drop into a game project.

var include_environment := true
var include_physics := true
var compress_textures := true
var environment: Environment
var sun: DirectionalLight3D
var warnings: PackedStringArray = []
## Extra ready-made nodes (e.g. terrain) added under the root.
var extra_nodes: Array[Node3D] = []
## Timeline animation (TimelinePanel.get_data()); exported as an AnimationPlayer.
var anim_data := {}
var _animated_uids := {}

const DoorSystem := preload("res://scripts/door_system.gd")

## Embedded in the scene (no extra files): doors you can open from code or by clicking them.
const DOOR_SCRIPT := """extends Node3D
## Door from HebiBuild. Call open(), close() or toggle() (e.g. when the player presses a key nearby),
## or click it (needs the camera's physics picking, on by default). Several doors: open("name").
@export var click_to_toggle := true
var is_open := {}

func _ready() -> void:
	for d in get_meta("doors", {}):
		is_open[d] = bool(get_meta("doors")[d].get("open", false))
	if has_signal("input_event"):
		connect("input_event", _on_input)
	for b in find_children("DoorBody", "AnimatableBody3D", true, false):
		b.connect("input_event", _on_input)

func _anim() -> AnimationPlayer:
	return get_node_or_null("DoorAnimator") as AnimationPlayer

func _suffix(door: String) -> String:
	return "" if is_open.size() <= 1 or door == "" else "_" + door.get_file().validate_node_name()

func _key(door: String) -> String:
	if door == "" and not is_open.is_empty():
		return is_open.keys()[0]
	for k in is_open:
		if String(k).get_file() == door or k == door:
			return k
	return door

func open(door := "") -> void:
	var k := _key(door)
	if _anim() and _anim().has_animation("open" + _suffix(k)):
		_anim().play("open" + _suffix(k))
		is_open[k] = true

func close(door := "") -> void:
	var k := _key(door)
	if _anim() and _anim().has_animation("close" + _suffix(k)):
		_anim().play("close" + _suffix(k))
		is_open[k] = false

func toggle(door := "") -> void:
	if is_open.get(_key(door), false):
		close(door)
	else:
		open(door)

func _on_input(_cam: Node, ev: InputEvent, _pos: Vector3, _n: Vector3, _i: int) -> void:
	if click_to_toggle and ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
		toggle()
"""

## Embedded on trigger areas: one signal with the tags, so game code can tell events apart.
const TRIGGER_SCRIPT := """extends Area3D
## Trigger area from HebiBuild. Its tags (also its groups) say what it is for.
signal triggered(body: Node3D, tags: PackedStringArray)
signal left(body: Node3D, tags: PackedStringArray)

func _ready() -> void:
	body_entered.connect(func(b: Node3D) -> void: triggered.emit(b, get_meta("tags", PackedStringArray())))
	body_exited.connect(func(b: Node3D) -> void: left.emit(b, get_meta("tags", PackedStringArray())))
"""


static func _script(src: String) -> GDScript:
	var s := GDScript.new()  # no resource_path -> saved inside the scene
	s.source_code = src
	s.reload()
	return s

var _tex_map := {}
var _mat_map := {}
var _mesh_map := {}
var _shape_map := {}


func export_scene(objects: Array[PlacedObject], path: String) -> Error:
	warnings.clear()
	_animated_uids.clear()
	for u: String in anim_data.get("tracks", {}):
		if not (anim_data.tracks[u] as Array).is_empty():
			_animated_uids[u] = true
	var root := Node3D.new()
	var root_name := path.get_file().get_basename().validate_node_name()
	root.name = root_name if root_name != "" else "Level"
	if include_environment and environment != null:
		var we := WorldEnvironment.new()
		we.name = "WorldEnvironment"
		var env := environment
		if env.sky != null and env.sky.sky_material is ShaderMaterial:
			# Skybox picked in Decorate > Environment: keep the shader and image inside the exported scene.
			env = environment.duplicate()
			env.sky = environment.sky.duplicate()
			var skm := _conv_shader_mat(environment.sky.sky_material as ShaderMaterial)
			var pano: Variant = skm.get_shader_parameter("panorama")
			if pano is ImageTexture:
				skm.set_shader_parameter("panorama", _conv_tex(pano))  # compressed, never raw pixels
			env.sky.sky_material = skm
		we.environment = env
		root.add_child(we)
		if sun != null:
			var s := DirectionalLight3D.new()
			s.name = "Sun"
			s.transform = sun.transform
			s.shadow_enabled = sun.shadow_enabled
			s.light_energy = sun.light_energy
			s.light_color = sun.light_color
			s.visible = sun.visible
			s.directional_shadow_max_distance = sun.directional_shadow_max_distance
			root.add_child(s)
	var objs := Node3D.new()
	objs.name = "Objects"
	root.add_child(objs)
	var holders := {}
	for o in objects:
		var h := _build(o)
		objs.add_child(h, true)
		holders[o.uid] = h
	_add_timeline(root, holders)
	for extra in extra_nodes:
		_convert_resources(extra)
		root.add_child(extra, true)
	for n in root.find_children("*", "", true, false):
		n.owner = root
	var packed := PackedScene.new()
	var err := packed.pack(root)
	if err == OK:
		var flags := ResourceSaver.FLAG_COMPRESS if path.get_extension().to_lower() == "scn" else 0
		err = ResourceSaver.save(packed, path, flags)
	root.free()
	return err


func _build(o: PlacedObject) -> Node3D:
	var model := o.model.duplicate() as Node3D
	Util.strip_editor_nodes(model)
	_convert_resources(model)

	var body := o.body_type if include_physics and not o.is_light() and not o.is_speaker() else "none"
	var shape := o.shape_type
	if body == "rigid" and shape == "trimesh":
		shape = "convex"
		_warn("%s: rigid bodies cannot use trimesh shapes, used convex instead." % o.display_name)
	if body == "static" and o.doors.has("."):
		body = "none"  # a loose door: its own moving body below carries the collision
	var animated := _animated_uids.has(o.uid)

	var holder: Node3D
	match body:
		"static": holder = AnimatableBody3D.new() if animated else StaticBody3D.new()
		"rigid": holder = RigidBody3D.new()
		"area": holder = Area3D.new()
		_: holder = Node3D.new()
	holder.name = o.display_name.validate_node_name()
	# Tags -> groups (find them in game code with get_nodes_in_group / is_in_group), notes -> tooltip in Godot.
	for t in o.tags:
		holder.add_to_group(t, true)
	if not o.tags.is_empty():
		holder.set_meta("tags", o.tags)
	if o.is_script_item():
		holder.set_meta("script_item", o.script_kind())  # spawn / trigger / timer / custom
		holder.add_to_group("script_items", true)
	if o.notes.strip_edges() != "":
		holder.editor_description = o.notes
		holder.set_meta("notes", o.notes)
	# Sounds: play on start if you asked for it
	for p in model.find_children("*", "", true, false):
		if (p is AudioStreamPlayer3D or p is AudioStreamPlayer) and p.has_meta("autoplay_wanted"):
			p.set("autoplay", bool(p.get_meta("autoplay_wanted")))
			p.remove_meta("autoplay_wanted")

	# Physics bodies must not be scaled: keep rotation + position on the body, bake scale into the model and shapes.
	var scale := o.transform.basis.get_scale()
	holder.transform = Transform3D(o.transform.basis.orthonormalized(), o.transform.origin)
	model.transform = Transform3D(Basis.from_scale(scale), Vector3.ZERO) * model.transform
	if body == "soft":
		model = _to_soft_bodies(model)
	holder.add_child(model)
	var door_nodes := {}
	if not o.doors.is_empty():
		door_nodes = _add_doors(o, holder, model, scale)
		if body != "rigid" and body != "area":
			holder.set_script(_script(DOOR_SCRIPT))
	elif body == "area":
		holder.set_script(_script(TRIGGER_SCRIPT))
	if body in ["static", "rigid", "area"]:
		_add_shapes(o, holder, model, shape, scale, door_nodes)
	return holder


## Doors: each door part gets its own AnimatableBody3D (so its collision swings with it) and the
## object gets an AnimationPlayer "DoorAnimator" with "open" / "close" (or "open_<door>" for several).
func _add_doors(o: PlacedObject, holder: Node3D, model: Node3D, scale: Vector3) -> Dictionary:
	var nodes := {}
	var ap := AnimationPlayer.new()
	ap.name = "DoorAnimator"
	var lib := AnimationLibrary.new()
	var several := o.doors.size() > 1
	var cfgs := {}
	for p: String in o.doors:
		var dn := model if p == "." else model.get_node_or_null(NodePath(p)) as Node3D
		if dn == null:
			continue
		var cfg: Dictionary = o.doors[p]
		var rest := o.part_rest(p)
		var b := o.door_bounds(p)       # object space (Y up)
		var space := o.door_space(p)    # door parent -> object space
		var rel := String(model.name) + ("" if p == "." else "/" + p)
		if p == ".":
			# the model carries the scale baked in by _build
			rest = Transform3D(Basis.from_scale(scale), Vector3.ZERO) * rest
			b = Transform3D(Basis.from_scale(scale), Vector3.ZERO) * b
		DoorSystem.add_animations(lib, ("_" + String(dn.name).validate_node_name()) if several else "", rel, rest, b, cfg, space)
		cfgs[rel] = cfg.duplicate()
		nodes[dn] = true
		if include_physics:
			# Moves with the door every physics frame (and pushes players / props out of the way).
			var body := AnimatableBody3D.new()
			body.name = "DoorBody"
			body.sync_to_physics = true
			var i := 0
			for mi in Util.mesh_instances(dn):
				if mi.mesh == null:
					continue
				var cs := CollisionShape3D.new()
				cs.name = "CollisionShape3D" if i == 0 else "CollisionShape3D%d" % (i + 1)
				i += 1
				cs.shape = _shared_shape(mi.mesh, "convex")
				cs.transform = Util.transform_between(dn, mi) if mi != dn else Transform3D.IDENTITY
				body.add_child(cs)
			dn.add_child(body)
	ap.add_animation_library("", lib)
	ap.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_PHYSICS  # in step with the door's collision
	holder.add_child(ap)
	holder.add_to_group("doors", true)
	holder.set_meta("doors", cfgs)
	if holder.editor_description == "":
		holder.editor_description = "Doors: $DoorAnimator.play(\"open\") / play(\"close\")" + (" (one pair per door: open_<name>)" if several else "")
	return nodes


func _add_shapes(o: PlacedObject, holder: Node3D, model: Node3D, shape: String, scale: Vector3, skip := {}) -> void:
	if shape == "box":
		var bounds := Transform3D(Basis.from_scale(scale), Vector3.ZERO) * o.local_bounds
		var box := BoxShape3D.new()
		box.size = bounds.size.max(Vector3.ONE * 0.01)
		var cs := CollisionShape3D.new()
		cs.name = "CollisionShape3D"
		cs.shape = box
		cs.position = bounds.get_center()
		holder.add_child(cs)
		return
	var i := 0
	for mi in Util.mesh_instances(model):
		if mi.mesh == null or _inside(mi, skip, model):
			continue  # door parts have their own moving body
		var xf := model.transform * Util.transform_between(model, mi)
		var cs := CollisionShape3D.new()
		cs.name = "CollisionShape3D" if i == 0 else "CollisionShape3D%d" % (i + 1)
		i += 1
		if _is_unscaled(xf.basis):
			# Shareable shape, placed with the mesh's rigid transform.
			cs.shape = _shared_shape(mi.mesh, shape)
			cs.transform = xf
		else:
			cs.shape = _baked_shape(mi.mesh, shape, xf)
		if cs.shape != null:
			holder.add_child(cs)
		else:
			cs.free()


func _is_unscaled(b: Basis) -> bool:
	return b.get_scale().is_equal_approx(Vector3.ONE)


func _shared_shape(mesh: Mesh, kind: String) -> Shape3D:
	var key := [mesh, kind]
	if _shape_map.has(key):
		return _shape_map[key]
	var s: Shape3D = mesh.create_trimesh_shape() if kind == "trimesh" else mesh.create_convex_shape(true, true)
	_shape_map[key] = s
	return s


func _baked_shape(mesh: Mesh, kind: String, xf: Transform3D) -> Shape3D:
	var pts := PackedVector3Array()
	if kind == "trimesh":
		for v in mesh.get_faces():
			pts.append(xf * v)
		var c := ConcavePolygonShape3D.new()
		c.set_faces(pts)
		return c
	var convex := mesh.create_convex_shape(true, true) as ConvexPolygonShape3D
	if convex == null:
		return null
	for v in convex.points:
		pts.append(xf * v)
	var out := ConvexPolygonShape3D.new()
	out.points = pts
	return out


static func _inside(n: Node, set_: Dictionary, stop: Node) -> bool:
	if set_.is_empty():
		return false
	var p := n
	while p != null:
		if set_.has(p):
			return true
		if p == stop:
			break
		p = p.get_parent()
	return false


## Timeline -> an AnimationPlayer "LevelAnimation" with one "timeline" animation (autoplays).
func _add_timeline(root: Node3D, holders: Dictionary) -> void:
	var tr: Dictionary = anim_data.get("tracks", {})
	if tr.is_empty():
		return
	var length := float(anim_data.get("length", 10.0))
	var anim := Animation.new()
	anim.length = length
	anim.loop_mode = Animation.LOOP_LINEAR if bool(anim_data.get("loop", true)) else Animation.LOOP_NONE
	for uid: String in tr:
		var keys: Array = tr[uid]
		if keys.is_empty() or not holders.has(uid):
			continue
		var h: Node3D = holders[uid]
		var path := NodePath("Objects/" + String(h.name))
		var tp := anim.add_track(Animation.TYPE_POSITION_3D)
		var trt := anim.add_track(Animation.TYPE_ROTATION_3D)
		anim.track_set_path(tp, path)
		anim.track_set_path(trt, path)
		# the holder keeps rotation + position (scale is baked into its model); sample so the easing matches the editor
		var t := 0.0
		var step := 1.0 / 20.0
		while t <= length + 0.0001:
			var xf := TimelinePanel.sample(keys, t)
			anim.position_track_insert_key(tp, t, xf.origin)
			anim.rotation_track_insert_key(trt, t, xf.basis.orthonormalized().get_rotation_quaternion())
			t += step
	var lib := AnimationLibrary.new()
	lib.add_animation("timeline", anim)
	var ap := AnimationPlayer.new()
	ap.name = "LevelAnimation"
	ap.add_animation_library("", lib)
	ap.autoplay = "timeline"
	root.add_child(ap)


func _to_soft_bodies(model: Node3D) -> Node3D:
	for mi in Util.mesh_instances(model):
		if mi.mesh == null:
			continue
		var sb := SoftBody3D.new()
		sb.name = mi.name
		sb.mesh = mi.mesh
		sb.transform = mi.transform
		for s in mi.mesh.get_surface_count():
			sb.set_surface_override_material(s, mi.get_surface_override_material(s))
		if mi == model:
			for c in mi.get_children():
				mi.remove_child(c)
				sb.add_child(c)
			mi.free()
			model = sb
			continue
		var parent := mi.get_parent()
		parent.add_child(sb)
		parent.move_child(sb, mi.get_index())
		for c in mi.get_children():
			mi.remove_child(c)
			sb.add_child(c)
		parent.remove_child(mi)
		mi.free()
	_warn("Soft bodies exported: tune pinned points, stiffness and mass in Godot.")
	return model


# --- resources --------------------------------------------------------------------

func _convert_resources(model: Node) -> void:
	for n in model.find_children("*", "MultiMeshInstance3D", true, false):
		var mmi := n as MultiMeshInstance3D
		# Export trees build their own MultiMeshes, so only the mesh needs converting.
		if mmi.multimesh != null and mmi.multimesh.mesh != null:
			mmi.multimesh.mesh = _conv_mesh(mmi.multimesh.mesh)
	for mi in Util.mesh_instances(model):
		if mi.material_override is ShaderMaterial:
			mi.material_override = _conv_shader_mat(mi.material_override)
		elif mi.material_override != null:
			mi.material_override = _conv_mat(mi.material_override)
		if mi.mesh == null:
			continue
		mi.mesh = _conv_mesh(mi.mesh)
		for s in mi.mesh.get_surface_count():
			var ov := mi.get_surface_override_material(s)
			if ov != null:
				mi.set_surface_override_material(s, _conv_mat(ov))


func _conv_mesh(mesh: Mesh) -> Mesh:
	if not compress_textures or not (mesh is ArrayMesh):
		return mesh
	if _mesh_map.has(mesh):
		return _mesh_map[mesh]
	var dup := mesh.duplicate() as ArrayMesh
	for s in dup.get_surface_count():
		dup.surface_set_material(s, _conv_mat(mesh.surface_get_material(s)))
	_mesh_map[mesh] = dup
	return dup


func _conv_mat(m: Material) -> Material:
	if m == null or not compress_textures or not (m is BaseMaterial3D):
		return m
	if _mat_map.has(m):
		return _mat_map[m]
	var d := m.duplicate() as BaseMaterial3D
	for p in BaseMaterial3D.TEXTURE_MAX:
		var t := d.get_texture(p)
		if t != null:
			d.set_texture(p, _conv_tex(t))
	_mat_map[m] = d
	return d


## Terrain / water materials: the shader code is embedded in the scene (not a link to this app's res://shaders),
## so the scene works in any project. Textures are compressed when enabled.
func _conv_shader_mat(m: ShaderMaterial) -> ShaderMaterial:
	if _mat_map.has(m):
		return _mat_map[m]
	var d := m.duplicate() as ShaderMaterial
	if m.shader != null:
		d.shader = _embed_shader(m.shader)
		if compress_textures:
			for u in m.shader.get_shader_uniform_list():
				var v: Variant = d.get_shader_parameter(u.name)
				if v is Texture2D:
					d.set_shader_parameter(u.name, _conv_tex(v))
	_mat_map[m] = d
	return d


var _shader_map := {}


func _embed_shader(s: Shader) -> Shader:
	if _shader_map.has(s):
		return _shader_map[s]
	var copy := Shader.new()  # no resource_path -> saved inside the scene
	copy.code = s.code
	_shader_map[s] = copy
	return copy


## Stores textures as lossless-compressed data inside the scene (much smaller than raw pixels).
func _conv_tex(t: Texture2D) -> Texture2D:
	if _tex_map.has(t):
		return _tex_map[t]
	var out: Texture2D = t
	if t.resource_path == "" or not t.resource_path.begins_with("res://"):
		var img := t.get_image()
		if img != null and not img.is_empty():
			img = img.duplicate()
			if img.is_compressed():
				img.decompress()
			img.clear_mipmaps()
			var pc := PortableCompressedTexture2D.new()
			pc.keep_compressed_buffer = true  # without this the image data is not written to the scene file
			pc.create_from_image(img, PortableCompressedTexture2D.COMPRESSION_MODE_LOSSLESS)
			pc.resource_name = t.resource_name
			out = pc
	_tex_map[t] = out
	return out


func _warn(msg: String) -> void:
	if not msg in warnings:
		warnings.append(msg)
