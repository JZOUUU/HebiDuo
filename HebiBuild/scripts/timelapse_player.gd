extends Node3D
## Immersive build timelapse - watch a level assemble itself and fly around it while it does.
## Standalone: uses only built-in Godot classes, so it can be dropped into any Godot 4 project.
##
## Controls:  Space play/pause · Left/Right step back/forward · Up/Down speed · R restart · H hide help
##            Hold right mouse to look · WASD move · Q/E down/up · Shift fast
##
## Exported folders contain: timelapse.tscn (this script), timeline.json, models/, textures/, shaders.

signal finished

@export var timeline_file := "timeline.json"
@export var steps_per_second := 2.0
@export var autoplay := true
@export var loop := true
@export var show_hud := true
## Adds a sky, ambient light and a sun if the scene has none.
@export var add_environment := true

## Optional: func(path: String, node_path: String) -> Node3D. HebiBuild passes its own model loader.
var loader: Callable
var base_dir := ""
var data := {}
var steps := 1
var t := 0.0
var playing := true

var _objs := {}            # uid -> {node: Node3D, entry: Dictionary, base_scale: Vector3}
var _terrain_mi: MeshInstance3D
var _terrain_mat: ShaderMaterial
var _tkey := -2
var _terrain_heights := PackedFloat32Array()
var _water_root: Node3D
var _wkey := -2
var _fol_root: Node3D
var _fkey := -2
var _mesh_cache := {}
var _tex_cache := {}
var _cam: Camera3D
var _yaw := 0.0
var _pitch := -0.4
var _hud: Label
var _bar: ProgressBar
var _hud_root: CanvasLayer


func _ready() -> void:
	if base_dir == "":
		base_dir = (get_script() as Script).resource_path.get_base_dir()
	if data.is_empty():
		var txt := FileAccess.get_file_as_string(_abs(timeline_file))
		var parsed: Variant = JSON.parse_string(txt)
		if parsed is Dictionary:
			data = parsed
	if data.is_empty():
		push_warning("Timelapse: no timeline found at " + _abs(timeline_file))
		return
	steps = maxi(1, int(data.get("steps", 1)))
	if add_environment:
		_add_environment()
	_build_objects()
	_terrain_mi = MeshInstance3D.new()
	_terrain_mi.name = "Terrain"
	add_child(_terrain_mi)
	_water_root = Node3D.new()
	_water_root.name = "Water"
	add_child(_water_root)
	_fol_root = Node3D.new()
	_fol_root.name = "Foliage"
	add_child(_fol_root)
	_setup_camera()
	if show_hud:
		_setup_hud()
	playing = autoplay
	_apply(0.0)
	if "--timelapse-verbose" in OS.get_cmdline_user_args():
		print("TIMELAPSE loaded objects=%d steps=%d terrain_keys=%d water_keys=%d foliage_keys=%d" % [_objs.size(), steps,
			(data.get("terrain", {}).get("keys", []) as Array).size(), (data.get("water", {}).get("keys", []) as Array).size(),
			(data.get("foliage", {}).get("keys", []) as Array).size()])


## Number of objects visible right now (for tests / tools).
func visible_count() -> int:
	var n := 0
	for uid: String in _objs:
		if (_objs[uid].node as Node3D).visible:
			n += 1
	return n


# --- loading ------------------------------------------------------------------------

func _abs(p: String) -> String:
	if p.begins_with("res://") or p.begins_with("user://") or p.is_absolute_path():
		return p
	return base_dir.path_join(p)


func _load_model(path: String, node_path: String) -> Node3D:
	if loader.is_valid():
		return loader.call(path, node_path)
	var res: Variant = load(_abs(path))
	if not (res is PackedScene):
		return null
	var inst := (res as PackedScene).instantiate() as Node3D
	if node_path == "" or inst == null:
		return inst
	var sub := inst.get_node_or_null(NodePath(node_path)) as Node3D
	if sub == null:
		return inst
	var copy := sub.duplicate() as Node3D
	copy.transform = Transform3D.IDENTITY
	inst.free()
	return copy


func _load_tex(path: String) -> Texture2D:
	if path == "":
		return null
	if _tex_cache.has(path):
		return _tex_cache[path]
	var tex: Texture2D = null
	var p := _abs(path)
	if p.begins_with("res://") and ResourceLoader.exists(p):
		tex = load(p) as Texture2D
	else:
		var img := Image.load_from_file(p)
		if img != null and not img.is_empty():
			img.generate_mipmaps()
			tex = ImageTexture.create_from_image(img)
	_tex_cache[path] = tex
	return tex


static func _unpack(p: Array) -> PackedByteArray:
	return Marshalls.base64_to_raw(String(p[1])).decompress(int(p[0]), FileAccess.COMPRESSION_ZSTD)


static func _xf(a: Array) -> Transform3D:
	return Transform3D(Basis(Vector3(a[0], a[1], a[2]), Vector3(a[3], a[4], a[5]), Vector3(a[6], a[7], a[8])),
		Vector3(a[9], a[10], a[11]))


func _build_objects() -> void:
	var root := Node3D.new()
	root.name = "Objects"
	add_child(root)
	for uid: String in data.get("objects", {}):
		var e: Dictionary = data.objects[uid]
		var node: Node3D
		var path := String(e.path)
		if path.begins_with("light:"):
			node = _make_light(e.get("light", {"type": path.substr(6)}))
		else:
			var m := _load_model(path, String(e.get("node", "")))
			if m == null:
				continue
			node = Node3D.new()
			node.add_child(m)
			node.set_meta("model", m)
			if float(e.get("bend", 0.0)) != 0.0:
				# Curved walls: same bend as in the editor (mesh_bender.gd sits next to this script).
				var bender: Script = load((get_script() as Script).resource_path.get_base_dir().path_join("mesh_bender.gd"))
				if bender != null:
					var fb: AABB = bender.call("model_bounds", m)
					bender.call("apply", m, fb, float(e.bend), bender.call("auto_axis", fb))
		node.name = String(e.get("name", uid)).validate_node_name()
		node.visible = false
		root.add_child(node, true)
		_objs[uid] = {"node": node, "entry": e, "ovr_key": -1}


func _make_light(p: Dictionary) -> Node3D:
	var holder := Node3D.new()
	var l: Light3D
	match String(p.get("type", "omni")):
		"spot":
			l = SpotLight3D.new()
			(l as SpotLight3D).spot_range = float(p.get("range", 10.0))
			(l as SpotLight3D).spot_angle = float(p.get("angle", 35.0))
		"directional":
			l = DirectionalLight3D.new()
		_:
			l = OmniLight3D.new()
			(l as OmniLight3D).omni_range = float(p.get("range", 10.0))
	if String(p.get("type", "omni")) != "omni":
		l.rotation_degrees = Vector3(-90, 0, 0)
	l.light_color = Color.html(String(p.get("color", "ffffff")))
	l.light_energy = float(p.get("energy", 1.0))
	l.shadow_enabled = bool(p.get("shadows", true))
	holder.add_child(l)
	return holder


func _apply_overrides(o: Dictionary, ovr: Dictionary) -> void:
	var node: Node3D = o.node
	if not node.has_meta("model"):
		return
	var model: Node3D = node.get_meta("model")
	for key: String in ovr:
		var parts := key.rsplit("|", true, 1)
		var mi := (model if parts[0] == "." else model.get_node_or_null(NodePath(parts[0]))) as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var s := int(parts[1])
		if s >= mi.mesh.get_surface_count():
			continue
		var d: Dictionary = ovr[key]
		var base := mi.mesh.surface_get_material(s)
		var mat: StandardMaterial3D = base.duplicate() if base is StandardMaterial3D else StandardMaterial3D.new()
		if d.has("texture"):
			var tex := _load_tex(String(d.texture))
			if tex != null:
				mat.albedo_texture = tex
		if d.has("uv"):
			mat.uv1_scale = Vector3(float(d.uv[0]), float(d.uv[1]), 1)
		if d.has("tint"):
			mat.albedo_color = Color.html(String(d.tint))
		if d.has("metallic"):
			mat.metallic = float(d.metallic)
		if d.has("roughness"):
			mat.roughness = float(d.roughness)
		mi.set_surface_override_material(s, mat)


# --- playback ------------------------------------------------------------------------

func _process(delta: float) -> void:
	if data.is_empty():
		return
	if playing:
		t += delta * steps_per_second
		if t >= steps:
			if loop:
				t = 0.0
			else:
				t = float(steps)
				playing = false
				finished.emit()
	_fly(delta)
	_apply(t)
	if _hud != null:
		_hud.text = "Build timelapse   step %d / %d   x%.1f   %s\nSpace play/pause · ←/→ step · ↑/↓ speed · R restart · H hide · hold right mouse to look · WASD/QE fly · Shift fast" % [
			mini(int(t) + 1, steps), steps, steps_per_second, "▶" if playing else "❚❚"]
		_bar.value = t / float(steps) * 100.0


## Shows the level as it was at time `s` (in steps, fractional = in-between).
func _apply(s: float) -> void:
	for uid: String in _objs:
		var o: Dictionary = _objs[uid]
		var e: Dictionary = o.entry
		var node: Node3D = o.node
		var alive := false
		var born := 0.0
		for span: Array in e.life:
			var b := float(span[0])
			var d := float(span[1])
			if s >= b and (d < 0.0 or s < d):
				alive = true
				born = b
		node.visible = alive
		if not alive:
			continue
		var keys: Array = e.keys
		var ki := 0
		for i in keys.size():
			if float(keys[i][0]) <= s:
				ki = i
		var xf := _xf(keys[ki][1])
		if ki + 1 < keys.size():
			var nb := float(keys[ki + 1][0])
			var f := clampf(s - (nb - 1.0), 0.0, 1.0)  # glide during the step before the next key
			if f > 0.0:
				xf = xf.interpolate_with(_xf(keys[ki + 1][1]), _ease(f))
		# Pop in: grow with a little overshoot when the object appears.
		var g := clampf((s - born) / 0.6, 0.0, 1.0)
		var pop := 1.0 + sin(g * PI) * 0.12 if g < 1.0 else 1.0
		if g < 1.0:
			pop *= _ease(g)
		xf.basis = xf.basis.scaled(Vector3.ONE * maxf(pop, 0.001))
		node.transform = xf
		var ovr: Array = e.get("ovr", [])
		var oi := -1
		for i in ovr.size():
			if float(ovr[i][0]) <= s:
				oi = i
		if oi != o.ovr_key:
			o.ovr_key = oi
			if oi >= 0:
				_apply_overrides(o, ovr[oi][1])
	_apply_terrain(s)
	_apply_water(s)
	_apply_foliage(s)


static func _ease(x: float) -> float:
	return x * x * (3.0 - 2.0 * x)


static func _key_at(keys: Array, s: float) -> int:
	var k := -1
	for i in keys.size():
		if float(keys[i][0]) <= s:
			k = i
	return k


func _apply_terrain(s: float) -> void:
	var td: Dictionary = data.get("terrain", {})
	var keys: Array = td.get("keys", [])
	var k := _key_at(keys, s)
	# Morph the ground during the step before each new terrain key.
	var morph := -1.0
	if k + 1 < keys.size() and keys[k + 1][1] != null and k >= 0 and keys[k][1] != null:
		morph = clampf(s - (float(keys[k + 1][0]) - 1.0), 0.0, 1.0)
	if k == _tkey and morph <= 0.0:
		return
	_tkey = k if morph <= 0.0 else -3
	if k < 0 or keys[k][1] == null:
		_terrain_mi.mesh = null
		return
	var res := int(round(float(td.size) / float(td.cell))) + 1
	var h := _unpack(keys[k][1].h).to_float32_array()
	if morph > 0.0 and res <= 257:
		var h2 := _unpack(keys[k + 1][1].h).to_float32_array()
		var f := _ease(morph)
		for i in mini(h.size(), h2.size()):
			h[i] = lerpf(h[i], h2[i], f)
	_build_terrain_mesh(td, res, h, keys[k][1].splat if morph < 0.5 else keys[k + 1][1].splat)


func _build_terrain_mesh(td: Dictionary, res: int, h: PackedFloat32Array, splat_b64: String) -> void:
	var size := float(td.size)
	var cell := float(td.cell)
	var half := size * 0.5
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	verts.resize(res * res)
	normals.resize(res * res)
	for z in res:
		for x in res:
			var i := z * res + x
			verts[i] = Vector3(-half + x * cell, h[i], -half + z * cell)
			var hl := h[z * res + maxi(x - 1, 0)]
			var hr := h[z * res + mini(x + 1, res - 1)]
			var hd := h[maxi(z - 1, 0) * res + x]
			var hu := h[mini(z + 1, res - 1) * res + x]
			normals[i] = Vector3(hl - hr, 2.0 * cell, hd - hu).normalized()
	var idx := PackedInt32Array()
	for z in res - 1:
		for x in res - 1:
			var i := z * res + x
			idx.append_array([i, i + 1, i + res, i + 1, i + res + 1, i + res])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_terrain_mi.mesh = mesh
	if _terrain_mat == null:
		_terrain_mat = ShaderMaterial.new()
		_terrain_mat.shader = load(_abs(String(data.get("terrain_shader", "terrain.gdshader"))))
		var layers: Array = td.get("layers", [])
		var colors := [Color(0.33, 0.45, 0.22), Color(0.45, 0.35, 0.24), Color(0.48, 0.48, 0.48), Color(0.78, 0.7, 0.5)]
		for i in 4:
			var tex := _load_tex(String(layers[i]) if i < layers.size() else "")
			if tex == null:
				var img := Image.create(4, 4, false, Image.FORMAT_RGB8)
				img.fill(colors[i])
				tex = ImageTexture.create_from_image(img)
			_terrain_mat.set_shader_parameter("layer%d" % i, tex)
		_terrain_mat.set_shader_parameter("tiling", float(td.get("tiling", 4.0)))
		_terrain_mat.set_shader_parameter("terrain_origin", Vector2(-half, -half))
		_terrain_mat.set_shader_parameter("terrain_size", size)
	var simg := Image.new()
	simg.load_png_from_buffer(Marshalls.base64_to_raw(splat_b64))
	_terrain_mat.set_shader_parameter("splat", ImageTexture.create_from_image(simg))
	_terrain_mi.material_override = _terrain_mat


func _apply_water(s: float) -> void:
	var keys: Array = data.get("water", {}).get("keys", [])
	var k := _key_at(keys, s)
	if k == _wkey:
		return
	_wkey = k
	for c in _water_root.get_children():
		c.queue_free()
	if k < 0:
		return
	var shader: Shader = load(_abs(String(data.get("water_shader", "water.gdshader"))))
	for b: Dictionary in keys[k][1]:
		var r := _unpack(b.rects).to_float32_array()
		var level := float(b.level)
		var verts := PackedVector3Array()
		var idx := PackedInt32Array()
		for q in range(0, r.size(), 4):
			var base := verts.size()
			verts.append_array([Vector3(r[q], level, r[q + 1]), Vector3(r[q + 2], level, r[q + 1]),
				Vector3(r[q], level, r[q + 3]), Vector3(r[q + 2], level, r[q + 3])])
			idx.append_array([base, base + 1, base + 2, base + 1, base + 3, base + 2])
		var normals := PackedVector3Array()
		normals.resize(verts.size())
		normals.fill(Vector3.UP)
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_INDEX] = idx
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		var mat := ShaderMaterial.new()
		mat.shader = shader
		mat.set_shader_parameter("opacity", float(b.opacity))
		mat.set_shader_parameter("hue_shift", float(b.hue))
		mat.set_shader_parameter("dirt", float(b.dirt))
		mat.set_shader_parameter("flow", Vector2(float(b.flow[0]), float(b.flow[1])))
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_water_root.add_child(mi)


func _apply_foliage(s: float) -> void:
	var keys: Array = data.get("foliage", {}).get("keys", [])
	var k := _key_at(keys, s)
	if k == _fkey:
		return
	_fkey = k
	for c in _fol_root.get_children():
		c.queue_free()
	if k < 0:
		return
	var state: Dictionary = keys[k][1]
	for path: String in state:
		var mesh := _foliage_mesh(path)
		if mesh == null:
			continue
		var f := _unpack(state[path]).to_float32_array()
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh
		mm.instance_count = f.size() / 12
		for i in mm.instance_count:
			var a := []
			for j in 12:
				a.append(f[i * 12 + j])
			mm.set_instance_transform(i, _xf(a))
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		_fol_root.add_child(mmi)


## One mesh per plant type (all its parts merged) for MultiMesh drawing.
func _foliage_mesh(path: String) -> Mesh:
	if _mesh_cache.has(path):
		return _mesh_cache[path]
	var model := _load_model(path, "")
	var out: ArrayMesh = null
	if model != null:
		out = ArrayMesh.new()
		var stack: Array = [[model, Transform3D.IDENTITY]]
		while not stack.is_empty():
			var it: Array = stack.pop_back()
			var n: Node = it[0]
			var xf: Transform3D = it[1]
			if n is MeshInstance3D and (n as MeshInstance3D).mesh != null:
				var mi := n as MeshInstance3D
				for s in mi.mesh.get_surface_count():
					var arr := mi.mesh.surface_get_arrays(s)
					var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
					for i in v.size():
						v[i] = xf * v[i]
					arr[Mesh.ARRAY_VERTEX] = v
					if arr[Mesh.ARRAY_NORMAL] != null:
						var nm: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
						for i in nm.size():
							nm[i] = (xf.basis * nm[i]).normalized()
						arr[Mesh.ARRAY_NORMAL] = nm
					arr[Mesh.ARRAY_TANGENT] = null
					arr[Mesh.ARRAY_BONES] = null
					arr[Mesh.ARRAY_WEIGHTS] = null
					out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
					out.surface_set_material(out.get_surface_count() - 1, mi.get_active_material(s))
			for c in n.get_children():
				if c is Node3D:
					stack.append([c, xf * (c as Node3D).transform])
		model.free()
	_mesh_cache[path] = out
	return out


# --- camera & HUD --------------------------------------------------------------------

func _setup_camera() -> void:
	_cam = Camera3D.new()
	_cam.name = "FlyCamera"
	_cam.fov = 70.0
	_cam.far = 4000.0
	add_child(_cam)
	# Start looking at the finished level from a 3/4 view.
	var b := AABB(Vector3(-8, 0, -8), Vector3(16, 4, 16))
	var first := true
	for uid: String in data.get("objects", {}):
		var keys: Array = data.objects[uid].keys
		if keys.is_empty():
			continue
		var p := _xf(keys[keys.size() - 1][1]).origin
		b = AABB(p, Vector3.ZERO) if first else b.expand(p)
		first = false
	var td: Dictionary = data.get("terrain", {})
	if not (td.get("keys", []) as Array).is_empty():
		var hs := float(td.get("size", 0.0)) * 0.5
		b = b.merge(AABB(Vector3(-hs, 0, -hs), Vector3(hs * 2, 2, hs * 2)))
	var r := maxf(b.size.length() * 0.5, 6.0)
	_cam.position = b.get_center() + Vector3(1, 0.8, 1).normalized() * r * 1.6
	_cam.look_at(b.get_center(), Vector3.UP)
	_yaw = _cam.rotation.y
	_pitch = _cam.rotation.x
	_cam.current = true


func _fly(delta: float) -> void:
	if _cam == null:
		return
	var f := get_viewport().gui_get_focus_owner()
	if f is LineEdit or f is TextEdit:
		return
	var move := Vector3.ZERO
	if Input.is_key_pressed(KEY_W): move.z -= 1
	if Input.is_key_pressed(KEY_S): move.z += 1
	if Input.is_key_pressed(KEY_A): move.x -= 1
	if Input.is_key_pressed(KEY_D): move.x += 1
	if Input.is_key_pressed(KEY_E): move.y += 1
	if Input.is_key_pressed(KEY_Q): move.y -= 1
	if move != Vector3.ZERO:
		var spd := 18.0 if Input.is_key_pressed(KEY_SHIFT) else 6.0
		_cam.position += (_cam.global_transform.basis * move.normalized()) * spd * delta


func _unhandled_input(event: InputEvent) -> void:
	if _cam == null:
		return
	if event is InputEventMouseMotion and (event as InputEventMouseMotion).button_mask & MOUSE_BUTTON_MASK_RIGHT:
		var rel := (event as InputEventMouseMotion).relative
		_yaw -= rel.x * 0.004
		_pitch = clampf(_pitch - rel.y * 0.004, -1.5, 1.5)
		_cam.rotation = Vector3(_pitch, _yaw, 0)
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_cam.position += -_cam.global_transform.basis.z * 1.5
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_cam.position += _cam.global_transform.basis.z * 1.5
	elif event is InputEventKey and (event as InputEventKey).pressed:
		match (event as InputEventKey).keycode:
			KEY_SPACE:
				playing = not playing
				if playing and t >= steps:
					t = 0.0
			KEY_RIGHT:
				t = minf(floorf(t) + 1.0, float(steps))
			KEY_LEFT:
				t = maxf(ceilf(t) - 1.0, 0.0)
			KEY_UP:
				steps_per_second = minf(steps_per_second * 1.5, 60.0)
			KEY_DOWN:
				steps_per_second = maxf(steps_per_second / 1.5, 0.1)
			KEY_R:
				t = 0.0
				playing = true
			KEY_H:
				if _hud_root != null:
					_hud_root.visible = not _hud_root.visible
			_:
				return
		get_viewport().set_input_as_handled()


func _setup_hud() -> void:
	_hud_root = CanvasLayer.new()
	_hud_root.layer = 5
	add_child(_hud_root)
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.06, 0.07, 0.82)
	sb.border_color = Color(0.45, 0.85, 0.4)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(18)
	sb.set_content_margin_all(12)
	panel.add_theme_stylebox_override("panel", sb)
	panel.position = Vector2(16, 16)
	_hud_root.add_child(panel)
	var v := VBoxContainer.new()
	panel.add_child(v)
	_hud = Label.new()
	v.add_child(_hud)
	_bar = ProgressBar.new()
	_bar.show_percentage = false
	_bar.custom_minimum_size = Vector2(420, 10)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.22, 0.22, 0.24)
	bg.set_corner_radius_all(6)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.62, 0.42, 0.95)
	fill.set_corner_radius_all(6)
	_bar.add_theme_stylebox_override("background", bg)
	_bar.add_theme_stylebox_override("fill", fill)
	v.add_child(_bar)


func _add_environment() -> void:
	# Only if the surrounding scene has no environment of its own.
	if get_viewport().find_world_3d() != null and get_viewport().find_world_3d().environment != null:
		return
	if get_tree().root.find_children("*", "WorldEnvironment", true, false).size() > 0:
		return
	var env := Environment.new()
	var sky := Sky.new()
	sky.sky_material = ProceduralSkyMaterial.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 35, 0)
	sun.shadow_enabled = true
	add_child(sun)
