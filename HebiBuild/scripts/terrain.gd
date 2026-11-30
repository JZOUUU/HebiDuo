class_name Terrain
extends Node3D
## Sculptable, paintable heightmap terrain (Planet Zoo style brushes).
## Centred on the origin. Rendered in chunks so a brush stroke only rebuilds what it touches.

const CHUNK := 32
const GROUND_LAYER := 1
const DEFAULT_COLORS: Array[Color] = [Color(0.33, 0.45, 0.22), Color(0.45, 0.35, 0.24), Color(0.48, 0.48, 0.48), Color(0.78, 0.7, 0.5)]
const TOOLS: Array[String] = ["raise", "lower", "smooth", "flatten", "level", "roughen", "paint", "water", "foliage"]
const SCULPT_TOOLS: Array[String] = ["raise", "lower", "smooth", "flatten", "level", "roughen"]

var size_m := 64.0
var cell := 0.5
var res := 129  # vertices per side
var heights := PackedFloat32Array()
var splat: Image
var splat_tex: ImageTexture
var layer_paths: Array[String] = ["", "", "", ""]
var tiling := 4.0
var material: ShaderMaterial

var _chunks: Array[MeshInstance3D] = []
var _chunk_count := 0
var _index_cache := {}
var _body: StaticBody3D
var _shape: HeightMapShape3D
var _dirty := {}
var _collision_dirty := false
var _collision_timer := 0.0
var _noise := FastNoiseLite.new()

## Foliage: path -> {mesh: Mesh, xf: Array (Transform3D), mmi: MultiMeshInstance3D}
var foliage := {}
## func(path: String) -> Mesh  (supplied by the editor so terrain can load foliage models)
var mesh_provider: Callable
var _foliage_root: Node3D
var _foliage_dirty := {}
var _fgrid := {}
var _fgrid_cell := 1.0
var _rng := RandomNumberGenerator.new()


func create(p_size: float, p_cell: float) -> void:
	size_m = p_size
	cell = p_cell
	res = int(round(size_m / cell)) + 1
	heights = PackedFloat32Array()
	heights.resize(res * res)
	var sres := (res - 1) * 2
	splat = Image.create(sres, sres, false, Image.FORMAT_RGB8)
	splat.fill(Color(1, 0, 0))
	_setup()


func _ready() -> void:
	_noise.frequency = 0.35
	_noise.fractal_octaves = 3


func _setup() -> void:
	for c in get_children():
		remove_child(c)
		c.queue_free()
	_chunks.clear()
	splat_tex = ImageTexture.create_from_image(splat)
	material = ShaderMaterial.new()
	material.shader = load("res://shaders/terrain.gdshader")
	material.set_shader_parameter("splat", splat_tex)
	material.set_shader_parameter("terrain_origin", Vector2(-size_m * 0.5, -size_m * 0.5))
	material.set_shader_parameter("terrain_size", size_m)
	_apply_layers()
	_chunk_count = int(ceil((res - 1) / float(CHUNK)))
	for cz in _chunk_count:
		for cx in _chunk_count:
			var mi := MeshInstance3D.new()
			mi.name = "Chunk_%d_%d" % [cx, cz]
			mi.material_override = material
			add_child(mi)
			_chunks.append(mi)
			_rebuild_chunk(cx, cz)
	_body = StaticBody3D.new()
	_body.name = "TerrainBody"
	_body.collision_layer = GROUND_LAYER
	_body.collision_mask = 0
	_body.set_meta("terrain", self)
	_shape = HeightMapShape3D.new()
	_shape.map_width = res
	_shape.map_depth = res
	var cs := CollisionShape3D.new()
	cs.shape = _shape
	cs.scale = Vector3.ONE * cell
	_body.add_child(cs)
	add_child(_body)
	_update_collision()

	_foliage_root = Node3D.new()
	_foliage_root.name = "Foliage"
	add_child(_foliage_root)
	for path: String in foliage:
		_make_mmi(path)


# --- layers ---------------------------------------------------------------------

func set_layer(i: int, path: String) -> void:
	layer_paths[i] = path
	_apply_layers()


func set_tiling(t: float) -> void:
	tiling = maxf(t, 0.1)
	material.set_shader_parameter("tiling", tiling)


func set_grid(show: bool, grid: float) -> void:
	material.set_shader_parameter("show_grid", show)
	material.set_shader_parameter("grid_size", grid)
	material.set_shader_parameter("major_size", maxf(1.0, grid * 4.0))


func layer_texture(i: int) -> Texture2D:
	return material.get_shader_parameter("layer%d" % i)


func _apply_layers() -> void:
	for i in 4:
		var tex: Texture2D = Util.load_texture(layer_paths[i]) if layer_paths[i] != "" else null
		if tex == null:
			var img := Image.create(4, 4, false, Image.FORMAT_RGB8)
			img.fill(DEFAULT_COLORS[i])
			tex = ImageTexture.create_from_image(img)
		material.set_shader_parameter("layer%d" % i, tex)
	material.set_shader_parameter("tiling", tiling)


# --- queries --------------------------------------------------------------------

func contains(p: Vector3) -> bool:
	var h := size_m * 0.5
	return p.x >= -h and p.x <= h and p.z >= -h and p.z <= h


func _h(ix: int, iz: int) -> float:
	return heights[clampi(iz, 0, res - 1) * res + clampi(ix, 0, res - 1)]


## Bilinear height at a world XZ position.
func height_at(x: float, z: float) -> float:
	var gx := clampf((x + size_m * 0.5) / cell, 0.0, res - 1.0)
	var gz := clampf((z + size_m * 0.5) / cell, 0.0, res - 1.0)
	var ix := int(gx)
	var iz := int(gz)
	var fx := gx - ix
	var fz := gz - iz
	return lerpf(lerpf(_h(ix, iz), _h(ix + 1, iz), fx), lerpf(_h(ix, iz + 1), _h(ix + 1, iz + 1), fx), fz)


# --- brushes --------------------------------------------------------------------

static func falloff_weight(t: float, falloff: float) -> float:
	var hard := 1.0 - falloff
	if t <= hard:
		return 1.0
	var s := clampf((t - hard) / maxf(falloff, 0.0001), 0.0, 1.0)
	return 1.0 - s * s * (3.0 - 2.0 * s)


## Applies one frame of a brush. `target` is the height for flatten/level, `layer` the paint layer.
func apply_brush(tool: String, p: Vector3, radius: float, strength: float, falloff: float, dt: float,
		target := 0.0, layer := 0) -> void:
	if tool == "paint":
		_paint(p, radius, strength, falloff, dt, layer)
		return
	var gx := (p.x + size_m * 0.5) / cell
	var gz := (p.z + size_m * 0.5) / cell
	var rc := radius / cell
	var ix0 := maxi(0, int(floor(gx - rc)))
	var ix1 := mini(res - 1, int(ceil(gx + rc)))
	var iz0 := maxi(0, int(floor(gz - rc)))
	var iz1 := mini(res - 1, int(ceil(gz + rc)))
	if ix0 > ix1 or iz0 > iz1:
		return
	var src := heights.duplicate() if tool == "smooth" else heights
	for iz in range(iz0, iz1 + 1):
		for ix in range(ix0, ix1 + 1):
			var d := Vector2(ix - gx, iz - gz).length() * cell
			if d >= radius:
				continue
			var w := falloff_weight(d / radius, falloff)
			var i := iz * res + ix
			var h := heights[i]
			match tool:
				"raise":
					h += strength * w * dt * 6.0
				"lower":
					h -= strength * w * dt * 6.0
				"smooth":
					var sum := 0.0
					for oz in range(-1, 2):
						for ox in range(-1, 2):
							sum += src[clampi(iz + oz, 0, res - 1) * res + clampi(ix + ox, 0, res - 1)]
					h = lerpf(h, sum / 9.0, clampf(w * strength * dt * 14.0, 0.0, 1.0))
				"flatten", "level":
					h = lerpf(h, target, clampf(w * strength * dt * 10.0, 0.0, 1.0))
				"roughen":
					h += _noise.get_noise_2d(ix * cell, iz * cell) * strength * w * dt * 5.0
			heights[i] = h
	_mark_dirty(ix0 - 1, iz0 - 1, ix1 + 1, iz1 + 1)


func _paint(p: Vector3, radius: float, strength: float, falloff: float, dt: float, layer: int) -> void:
	var sres := splat.get_width()
	var px_per_m := sres / size_m
	var cx := (p.x + size_m * 0.5) * px_per_m
	var cz := (p.z + size_m * 0.5) * px_per_m
	var rp := radius * px_per_m
	var target := Color(0, 0, 0)
	if layer < 3:
		target[layer] = 1.0
	var changed := false
	for y in range(maxi(0, int(cz - rp)), mini(sres, int(cz + rp) + 1)):
		for x in range(maxi(0, int(cx - rp)), mini(sres, int(cx + rp) + 1)):
			var d := Vector2(x + 0.5 - cx, y + 0.5 - cz).length()
			if d >= rp:
				continue
			var w := falloff_weight(d / rp, falloff)
			splat.set_pixel(x, y, splat.get_pixel(x, y).lerp(target, clampf(w * strength * dt * 8.0, 0.0, 1.0)))
			changed = true
	if changed:
		splat_tex.update(splat)


func _mark_dirty(ix0: int, iz0: int, ix1: int, iz1: int) -> void:
	var c0x := clampi(ix0 / CHUNK, 0, _chunk_count - 1)
	var c1x := clampi(ix1 / CHUNK, 0, _chunk_count - 1)
	var c0z := clampi(iz0 / CHUNK, 0, _chunk_count - 1)
	var c1z := clampi(iz1 / CHUNK, 0, _chunk_count - 1)
	for cz in range(c0z, c1z + 1):
		for cx in range(c0x, c1x + 1):
			_dirty[Vector2i(cx, cz)] = true
	_collision_dirty = true


func _process(delta: float) -> void:
	for k: Vector2i in _dirty.keys():
		_rebuild_chunk(k.x, k.y)
	_dirty.clear()
	for path in _foliage_dirty.keys():
		_update_foliage(path)
	_foliage_dirty.clear()
	_collision_timer -= delta
	if _collision_dirty and _collision_timer <= 0.0:
		_update_collision()


## Forces pending mesh / collision updates now (end of a stroke, before export).
func flush() -> void:
	for k: Vector2i in _dirty.keys():
		_rebuild_chunk(k.x, k.y)
	_dirty.clear()
	if _collision_dirty:
		_update_collision()
	for path in _foliage_dirty.keys():
		_update_foliage(path)
	_foliage_dirty.clear()


## After the ground changed: plants follow the surface (the editor re-floods water separately).
func after_sculpt() -> void:
	flush()
	reground_foliage()
	flush()


func normal_at(x: float, z: float) -> Vector3:
	var e := cell
	return Vector3(height_at(x - e, z) - height_at(x + e, z), 2.0 * e, height_at(x, z - e) - height_at(x, z + e)).normalized()


## Water lives in WaterSystem; this asks it whether a point is under water (foliage avoids water).
var water_query: Callable


func water_at(p: Vector3) -> int:
	return int(water_query.call(p)) if water_query.is_valid() else -1


# --- foliage ----------------------------------------------------------------------

func ensure_foliage_type(path: String) -> bool:
	if foliage.has(path):
		return true
	var mesh: Mesh = mesh_provider.call(path) if mesh_provider.is_valid() else null
	if mesh == null:
		return false
	foliage[path] = {"mesh": mesh, "xf": [], "mmi": null}
	if _foliage_root != null:
		_make_mmi(path)
	return true


func _make_mmi(path: String) -> void:
	var f: Dictionary = foliage[path]
	var mmi := MultiMeshInstance3D.new()
	mmi.name = path.get_file().get_basename().validate_node_name()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = f.mesh
	mmi.multimesh = mm
	_foliage_root.add_child(mmi, true)
	f.mmi = mmi
	_foliage_dirty[path] = true


func _update_foliage(path: String) -> void:
	if not foliage.has(path) or foliage[path].mmi == null:
		return
	var xs: Array = foliage[path].xf
	var mm: MultiMesh = (foliage[path].mmi as MultiMeshInstance3D).multimesh
	mm.instance_count = xs.size()
	for i in xs.size():
		mm.set_instance_transform(i, xs[i])


func foliage_count() -> int:
	var n := 0
	for path: String in foliage:
		n += (foliage[path].xf as Array).size()
	return n


func begin_foliage_stroke(spacing: float) -> void:
	_fgrid_cell = maxf(spacing, 0.1)
	_fgrid.clear()
	for path: String in foliage:
		for xf: Transform3D in foliage[path].xf:
			_grid_add(xf.origin.x, xf.origin.z)


func _grid_add(x: float, z: float) -> void:
	var k := Vector2i(floori(x / _fgrid_cell), floori(z / _fgrid_cell))
	if not _fgrid.has(k):
		_fgrid[k] = PackedVector2Array()
	var arr: PackedVector2Array = _fgrid[k]
	arr.append(Vector2(x, z))
	_fgrid[k] = arr


func _too_close(x: float, z: float, spacing: float) -> bool:
	var k := Vector2i(floori(x / _fgrid_cell), floori(z / _fgrid_cell))
	for oz in range(-1, 2):
		for ox in range(-1, 2):
			var arr: PackedVector2Array = _fgrid.get(k + Vector2i(ox, oz), PackedVector2Array())
			for q in arr:
				if q.distance_to(Vector2(x, z)) < spacing:
					return true
	return false


## Scatters plants from `palette` inside the brush. `density` = target plants per 100 m2.
func paint_foliage(p: Vector3, radius: float, strength: float, falloff: float, dt: float, palette: Array,
		density: float, spacing: float, scale_min: float, scale_max: float, align: bool) -> void:
	if palette.is_empty():
		return
	var area := PI * radius * radius
	var attempts := clampi(int(ceil(area / 100.0 * density * strength * dt * 6.0)), 1, 300)
	for a in attempts:
		var ang := _rng.randf() * TAU
		var rr := radius * sqrt(_rng.randf())
		var x := p.x + cos(ang) * rr
		var z := p.z + sin(ang) * rr
		var q := Vector3(x, 0, z)
		if not contains(q) or water_at(q) >= 0:
			continue
		if _rng.randf() > falloff_weight(rr / radius, falloff):
			continue
		if _too_close(x, z, spacing):
			continue
		var path: String = palette[_rng.randi() % palette.size()]
		if not ensure_foliage_type(path):
			continue
		var b := Basis(Vector3.UP, _rng.randf() * TAU)
		if align:
			b = Basis(Quaternion(Vector3.UP, normal_at(x, z))) * b
		b = b.scaled(Vector3.ONE * _rng.randf_range(scale_min, maxf(scale_min, scale_max)))
		(foliage[path].xf as Array).append(Transform3D(b, Vector3(x, height_at(x, z), z)))
		_grid_add(x, z)
		_foliage_dirty[path] = true


func erase_foliage(p: Vector3, radius: float, strength: float, falloff: float, dt: float) -> void:
	var chance := clampf(strength * dt * 12.0, 0.0, 1.0)
	for path: String in foliage:
		var xs: Array = foliage[path].xf
		var keep := []
		for xf: Transform3D in xs:
			var d := Vector2(xf.origin.x - p.x, xf.origin.z - p.z).length()
			if d < radius and _rng.randf() < falloff_weight(d / radius, falloff) * chance:
				continue
			keep.append(xf)
		if keep.size() != xs.size():
			foliage[path].xf = keep
			_foliage_dirty[path] = true


func reground_foliage() -> void:
	for path: String in foliage:
		var xs: Array = foliage[path].xf
		for i in xs.size():
			var xf: Transform3D = xs[i]
			xf.origin.y = height_at(xf.origin.x, xf.origin.z)
			xs[i] = xf
		_foliage_dirty[path] = true


func get_foliage_state() -> Dictionary:
	var s := {}
	for path: String in foliage:
		s[path] = (foliage[path].xf as Array).duplicate()
	return s


func set_foliage_state(s: Dictionary) -> void:
	for path: String in foliage:
		if not s.has(path):
			foliage[path].xf = []
			_foliage_dirty[path] = true
	for path: String in s:
		if ensure_foliage_type(path):
			foliage[path].xf = (s[path] as Array).duplicate()
			_foliage_dirty[path] = true
	flush()


static func _pack_xforms(xs: Array) -> String:
	var f := PackedFloat32Array()
	for xf: Transform3D in xs:
		f.append_array([xf.basis.x.x, xf.basis.x.y, xf.basis.x.z, xf.basis.y.x, xf.basis.y.y, xf.basis.y.z,
			xf.basis.z.x, xf.basis.z.y, xf.basis.z.z, xf.origin.x, xf.origin.y, xf.origin.z])
	return Marshalls.raw_to_base64(f.to_byte_array())


static func _unpack_xforms(s: String) -> Array:
	var f := Marshalls.base64_to_raw(s).to_float32_array()
	var out := []
	for i in range(0, f.size() - 11, 12):
		out.append(Transform3D(Basis(Vector3(f[i], f[i + 1], f[i + 2]), Vector3(f[i + 3], f[i + 4], f[i + 5]),
			Vector3(f[i + 6], f[i + 7], f[i + 8])), Vector3(f[i + 9], f[i + 10], f[i + 11])))
	return out


func _update_collision() -> void:
	var data := PackedFloat32Array()
	data.resize(heights.size())
	var inv := 1.0 / cell
	for i in heights.size():
		data[i] = heights[i] * inv
	_shape.map_data = data
	_collision_dirty = false
	_collision_timer = 0.12


# --- meshing --------------------------------------------------------------------

func _indices_for(w: int, h: int) -> PackedInt32Array:
	var key := Vector2i(w, h)
	if _index_cache.has(key):
		return _index_cache[key]
	var idx := PackedInt32Array()
	for z in h - 1:
		for x in w - 1:
			var i := z * w + x
			idx.append_array([i, i + 1, i + w, i + 1, i + w + 1, i + w])
	_index_cache[key] = idx
	return idx


func _rebuild_chunk(cx: int, cz: int) -> void:
	var x0 := cx * CHUNK
	var z0 := cz * CHUNK
	var x1 := mini(x0 + CHUNK, res - 1)
	var z1 := mini(z0 + CHUNK, res - 1)
	var w := x1 - x0 + 1
	var h := z1 - z0 + 1
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	verts.resize(w * h)
	normals.resize(w * h)
	uvs.resize(w * h)
	var half := size_m * 0.5
	var inv := 1.0 / (res - 1)
	var k := 0
	for iz in range(z0, z1 + 1):
		for ix in range(x0, x1 + 1):
			verts[k] = Vector3(-half + ix * cell, heights[iz * res + ix], -half + iz * cell)
			normals[k] = Vector3(_h(ix - 1, iz) - _h(ix + 1, iz), 2.0 * cell, _h(ix, iz - 1) - _h(ix, iz + 1)).normalized()
			uvs[k] = Vector2(ix * inv, iz * inv)
			k += 1
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = _indices_for(w, h)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_chunks[cz * _chunk_count + cx].mesh = mesh


func _rebuild_all() -> void:
	for cz in _chunk_count:
		for cx in _chunk_count:
			_rebuild_chunk(cx, cz)
	_dirty.clear()
	_update_collision()


# --- state (undo / save) ----------------------------------------------------------

func get_stroke_state() -> Dictionary:
	return {"heights": heights.duplicate(), "splat": splat.get_data()}


func set_stroke_state(s: Dictionary) -> void:
	heights = (s.heights as PackedFloat32Array).duplicate()
	splat.set_data(splat.get_width(), splat.get_height(), false, Image.FORMAT_RGB8, s.splat)
	splat_tex.update(splat)
	_rebuild_all()
	reground_foliage()


func to_dict() -> Dictionary:
	var fol := {}
	for path: String in foliage:
		fol[path] = _pack_xforms(foliage[path].xf)
	return {"size": size_m, "cell": cell, "tiling": tiling, "layers": layer_paths.duplicate(),
		"heights": Marshalls.raw_to_base64(heights.to_byte_array()),
		"splat": Marshalls.raw_to_base64(splat.save_png_to_buffer()),
		"foliage": fol}


func from_dict(d: Dictionary) -> void:
	size_m = float(d.get("size", 64.0))
	cell = float(d.get("cell", 0.5))
	res = int(round(size_m / cell)) + 1
	heights = Marshalls.base64_to_raw(String(d.get("heights", ""))).to_float32_array()
	if heights.size() != res * res:
		heights = PackedFloat32Array()
		heights.resize(res * res)
	splat = Image.new()
	if splat.load_png_from_buffer(Marshalls.base64_to_raw(String(d.get("splat", "")))) != OK or splat.get_width() != (res - 1) * 2:
		splat = Image.create((res - 1) * 2, (res - 1) * 2, false, Image.FORMAT_RGB8)
		splat.fill(Color(1, 0, 0))
	splat.convert(Image.FORMAT_RGB8)
	tiling = float(d.get("tiling", 4.0))
	var lp: Array = d.get("layers", ["", "", "", ""])
	for i in 4:
		layer_paths[i] = String(lp[i]) if i < lp.size() else ""
	foliage = {}
	_setup()
	var fol: Dictionary = d.get("foliage", {})
	for path: String in fol:
		if ensure_foliage_type(path):
			foliage[path].xf = _unpack_xforms(String(fol[path]))
			_foliage_dirty[path] = true
	flush()


# --- export -----------------------------------------------------------------------

## Node tree for a Godot scene: chunk meshes with the terrain shader + heightmap collision.
func build_scene_export() -> Node3D:
	flush()
	var root := Node3D.new()
	root.name = "Terrain"
	var mat := material.duplicate() as ShaderMaterial
	mat.set_shader_parameter("show_grid", false)
	for c in _chunks:
		var mi := MeshInstance3D.new()
		mi.name = c.name
		mi.mesh = c.mesh
		mi.material_override = mat
		root.add_child(mi)
	var body := StaticBody3D.new()
	body.name = "TerrainBody"
	var cs := CollisionShape3D.new()
	cs.name = "CollisionShape3D"
	var shape := HeightMapShape3D.new()
	shape.map_width = res
	shape.map_depth = res
	shape.map_data = _shape.map_data
	cs.shape = shape
	cs.scale = Vector3.ONE * cell
	body.add_child(cs)
	root.add_child(body)
	# Foliage stays as MultiMeshes (fast in-game).
	if foliage_count() > 0:
		var fr := Node3D.new()
		fr.name = "Foliage"
		root.add_child(fr)
		for path: String in foliage:
			var xs: Array = foliage[path].xf
			if xs.is_empty():
				continue
			var mmi := MultiMeshInstance3D.new()
			mmi.name = path.get_file().get_basename().validate_node_name()
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = foliage[path].mesh
			mm.instance_count = xs.size()
			for i in xs.size():
				mm.set_instance_transform(i, xs[i])
			mmi.multimesh = mm
			fr.add_child(mmi, true)
	return root


## Renders the painted terrain from above into a colour map (used for GLB export).
func bake_albedo(px: int) -> Image:
	flush()
	if DisplayServer.get_name() == "headless":
		return Image.new()  # nothing renders without a display; export falls back to an untextured terrain
	var vp := SubViewport.new()
	vp.size = Vector2i(px, px)
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color.BLACK
	env.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = size_m
	cam.near = 0.5
	cam.far = 5000.0
	cam.position = Vector3(0, 2000, 0)
	cam.rotation_degrees = Vector3(-90, 0, 0)
	vp.add_child(cam)
	var bake_mat := material.duplicate() as ShaderMaterial
	bake_mat.set_shader_parameter("bake_mode", true)
	bake_mat.set_shader_parameter("show_grid", false)
	for c in _chunks:
		var mi := MeshInstance3D.new()
		mi.mesh = c.mesh
		mi.material_override = bake_mat
		vp.add_child(mi)
	add_child(vp)
	cam.current = true
	await get_tree().process_frame
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	vp.queue_free()
	return img


## Node tree for GLB export: chunk meshes with a baked colour texture.
func build_glb_export(baked: Image) -> Node3D:
	var root := Node3D.new()
	root.name = "Terrain"
	var mat := StandardMaterial3D.new()
	mat.resource_name = "Terrain"
	mat.roughness = 1.0
	if baked != null and not baked.is_empty():
		baked.generate_mipmaps()
		mat.albedo_texture = ImageTexture.create_from_image(baked)
	for c in _chunks:
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, c.mesh.surface_get_arrays(0))
		mesh.surface_set_material(0, mat)
		var mi := MeshInstance3D.new()
		mi.name = c.name
		mi.mesh = mesh
		root.add_child(mi)
	# Foliage: one node per plant, sharing each plant's mesh.
	if foliage_count() > 0:
		var fr := Node3D.new()
		fr.name = "Foliage"
		root.add_child(fr)
		for path: String in foliage:
			var base := path.get_file().get_basename().validate_node_name()
			var k := 0
			for xf: Transform3D in foliage[path].xf:
				var fm := MeshInstance3D.new()
				fm.name = "%s_%d" % [base, k]
				fm.mesh = foliage[path].mesh
				fm.transform = xf
				fr.add_child(fm)
				k += 1
	return root
