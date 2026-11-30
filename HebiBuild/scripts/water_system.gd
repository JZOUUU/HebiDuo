class_name WaterSystem
extends Node3D
## Water bodies that flood the space around a clicked point up to a level.
## Uses terrain heights AND placed models: walls, pool sides and rims stop water, and model floors hold it,
## so water works in man-made pools, in walled areas, on terrain basins, and with no terrain at all.
## Each body also has looks (opacity, hue shift, dirt), a flow (current) and optional physics.

const GROUND_MASK := 1
const PICK_MASK := 2
const TEST_BODY_LAYER := 4  # editor "test ball" layer
const FINE_CELL := 0.25    # grid used around models (pools, walled areas)
const COARSE_CELL := 0.5   # grid used for natural terrain lakes
const MAX_CELLS := 120000  # beyond this the water is treated as uncontained
const SEARCH_CAP := 30000  # smaller cap while searching for the brim level
const DIRS: Array[Vector2i] = [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1)]
## Per-body settings that do not change the flooded shape.
const DEFAULTS := {"opacity": 1.0, "hue": 0.0, "dirt": 0.0, "flow_x": 0.0, "flow_z": 0.0, "physics": false}
const DIRT_COLOR := Color(0.36, 0.27, 0.16)

## [{x, z, level, cell, opacity, hue, dirt, flow_x, flow_z, physics}]
var bodies: Array = []
## per body: {cells, edge, leak, center, min_floor}
var info: Array = []
var material: ShaderMaterial
var terrain: Terrain
var objects_root: Node3D

var _cells: Array = []    # per body: Dictionary Vector2i -> true
var _nodes: Array = []    # per body: container Node3D or null
var _obstacles := {}      # Vector2i (2 m tile) -> true where any model is
var _space: PhysicsDirectSpaceState3D


func _ready() -> void:
	material = ShaderMaterial.new()
	material.shader = load("res://shaders/water.gdshader")


# --- public API -------------------------------------------------------------------

static func with_defaults(b: Dictionary) -> Dictionary:
	var out := b.duplicate(true)
	for k in DEFAULTS:
		if not out.has(k):
			out[k] = DEFAULTS[k]
	return out


func set_bodies(b: Array) -> void:
	bodies = []
	for wb in b:
		bodies.append(with_defaults(wb))
	rebuild()


func rebuild() -> void:
	for c in get_children():
		remove_child(c)
		c.queue_free()
	info.clear()
	_cells.clear()
	_nodes.clear()
	_prepare()
	for i in bodies.size():
		bodies[i] = with_defaults(bodies[i])
		var wb: Dictionary = bodies[i]
		var cell := float(wb.cell) if wb.has("cell") else COARSE_CELL
		var r := _flood(float(wb.x), float(wb.z), float(wb.level), cell, MAX_CELLS)
		var cells: Dictionary = r.cells
		var keys := {}
		var center := Vector3.ZERO
		for k: Vector2i in cells:
			keys[k] = true
			center += Vector3((k.x + 0.5) * cell, 0, (k.y + 0.5) * cell)
		if not cells.is_empty():
			center /= cells.size()
		center.y = float(wb.level)
		_cells.append(keys)
		info.append({"cells": cells.size(), "edge": r.edge, "leak": r.leak, "center": center, "min_floor": r.min_floor})
		var node: Node3D = null
		if not cells.is_empty() and not r.leak:
			node = Node3D.new()
			node.name = "Water%d" % (i + 1)
			var surface := _build_mesh(cells, float(wb.level), cell)
			surface.material_override = material.duplicate()
			node.add_child(surface)
			add_child(node)
		_nodes.append(node)
		_refresh_body(i)


## Changes looks / flow / physics of one body without re-flooding it.
func set_body_props(i: int, props: Dictionary) -> void:
	if i < 0 or i >= bodies.size():
		return
	(bodies[i] as Dictionary).merge(props, true)
	_refresh_body(i)


func flow_of(i: int) -> Vector2:
	return Vector2(float(bodies[i].flow_x), float(bodies[i].flow_z))


## Index of the water body covering this point, or -1.
func water_at(p: Vector3) -> int:
	for i in _cells.size():
		var cell := float(bodies[i].get("cell", COARSE_CELL))
		if (_cells[i] as Dictionary).has(Vector2i(floori(p.x / cell), floori(p.z / cell))):
			return i
	return -1


## Grid size to use for a new body at this spot: fine near models (pools), coarse on open terrain.
func cell_for(x: float, z: float) -> float:
	_prepare()
	return FINE_CELL if _near_objects(x, z) else COARSE_CELL


## Result of trying a level: {cells, edge, leak}.
func test_fill(x: float, z: float, level: float, cell: float, cap := MAX_CELLS) -> Dictionary:
	_prepare()
	var r := _flood(x, z, level, cell, cap)
	return {"cells": (r.cells as Dictionary).size(), "edge": r.edge, "leak": r.leak}


## Highest level (just below the brim) that stays contained, starting from the floor at `floor_y`.
## Returns NAN when even a shallow fill would spill.
func find_brim_level(x: float, z: float, floor_y: float, cell: float, max_rise := 20.0) -> float:
	_prepare()
	var lo := floor_y + 0.03
	var first := _flood(x, z, lo, cell, SEARCH_CAP)
	if (first.cells as Dictionary).is_empty() or first.leak or first.edge:
		return NAN
	var hi := floor_y + max_rise
	for i in 14:
		var mid := (lo + hi) * 0.5
		var r := _flood(x, z, mid, cell, SEARCH_CAP)
		if not r.leak and not r.edge and not (r.cells as Dictionary).is_empty():
			lo = mid
		else:
			hi = mid
		if hi - lo < 0.01:
			break
	return lo - 0.04  # a little below the rim


# --- looks, dirt, physics ----------------------------------------------------------

func _refresh_body(i: int) -> void:
	var node: Node3D = _nodes[i] if i < _nodes.size() else null
	if node == null:
		return
	var wb: Dictionary = bodies[i]
	var surface := node.get_child(0) as MeshInstance3D
	var mat := surface.material_override as ShaderMaterial
	mat.set_shader_parameter("opacity", clampf(float(wb.opacity), 0.0, 1.0))
	mat.set_shader_parameter("hue_shift", float(wb.hue))
	mat.set_shader_parameter("dirt", clampf(float(wb.dirt), 0.0, 1.0))
	mat.set_shader_parameter("flow", flow_of(i))
	for c in node.get_children():
		if c != surface:
			node.remove_child(c)
			c.queue_free()
	if float(wb.dirt) > 0.01:
		node.add_child(_build_dirt(i))
	if bool(wb.physics):
		node.add_child(_build_current(i, TEST_BODY_LAYER))


## Floating dirt clumps under the surface, drifting with the current.
func _build_dirt(i: int) -> GPUParticles3D:
	var wb: Dictionary = bodies[i]
	var cell := float(wb.get("cell", COARSE_CELL))
	var keys: Array = (_cells[i] as Dictionary).keys()
	var level := float(wb.level)
	var depth := clampf(level - float(info[i].min_floor), 0.1, 2.0)
	var dirt := float(wb.dirt)
	var area := keys.size() * cell * cell
	var amount := clampi(int(area * dirt * 6.0), 12, 4000)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(i * 7919 + keys.size())
	# Points grouped into clumps around random wet cells.
	var clumps := maxi(2, amount / 12)
	var centres: Array[Vector2] = []
	for k in clumps:
		var c: Vector2i = keys[rng.randi() % keys.size()]
		centres.append(Vector2((c.x + 0.5) * cell, (c.y + 0.5) * cell))
	var img := Image.create(amount, 1, false, Image.FORMAT_RGBF)
	for k in amount:
		var c: Vector2 = centres[rng.randi() % centres.size()]
		var off := Vector2(rng.randfn(0.0, 0.22), rng.randfn(0.0, 0.22))
		var p := c + off
		if not (_cells[i] as Dictionary).has(Vector2i(floori(p.x / cell), floori(p.y / cell))):
			p = c
		var y := level - rng.randf_range(0.04, depth * 0.9)
		img.set_pixel(k, 0, Color(p.x, y, p.y))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_POINTS
	pm.emission_point_texture = ImageTexture.create_from_image(img)
	pm.emission_point_count = amount
	var flow := flow_of(i)
	pm.direction = Vector3(flow.x, 0.0, flow.y).normalized() if flow.length() > 0.01 else Vector3(1, 0, 0)
	pm.spread = 25.0 if flow.length() > 0.01 else 180.0
	pm.initial_velocity_min = flow.length() * 0.6 + 0.02
	pm.initial_velocity_max = flow.length() * 0.9 + 0.06
	pm.gravity = Vector3(0, -0.015, 0)
	pm.scale_min = 0.5
	pm.scale_max = 1.8
	pm.color = DIRT_COLOR
	var quad := QuadMesh.new()
	quad.size = Vector2(0.07, 0.07)
	var qm := StandardMaterial3D.new()
	qm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	qm.vertex_color_use_as_albedo = true
	qm.albedo_color = Color(1, 1, 1, 0.85)
	qm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	qm.roughness = 1.0
	quad.material = qm
	var p := GPUParticles3D.new()
	p.name = "Dirt"
	p.amount = amount
	p.lifetime = 7.0
	p.preprocess = 7.0
	p.randomness = 1.0
	p.local_coords = false
	p.process_material = pm
	p.draw_pass_1 = quad
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var bounds := _bounds(i).grow(2.0 + flow.length() * 7.0)
	p.visibility_aabb = bounds
	return p


## Water volume that floats bodies and pushes them along the flow (Area3D gravity + drag, no script needed).
func _build_current(i: int, body_mask: int) -> Area3D:
	var wb: Dictionary = bodies[i]
	var cell := float(wb.get("cell", COARSE_CELL))
	var level := float(wb.level)
	var bottom := float(info[i].min_floor) - 0.05
	var top := level - 0.12  # floaters ride slightly submerged
	var area := Area3D.new()
	area.name = "Current"
	area.collision_layer = 0
	area.collision_mask = body_mask
	area.monitorable = false
	var flow := flow_of(i)
	var g := Vector3(flow.x * 2.5, 12.0, flow.y * 2.5)  # buoyancy up + current along the flow
	area.gravity_space_override = Area3D.SPACE_OVERRIDE_REPLACE
	area.gravity_direction = g.normalized()
	area.gravity = g.length()
	area.linear_damp_space_override = Area3D.SPACE_OVERRIDE_REPLACE
	area.linear_damp = 3.0
	area.angular_damp_space_override = Area3D.SPACE_OVERRIDE_REPLACE
	area.angular_damp = 3.0
	# One box per horizontal run of wet cells.
	var rows := {}
	for k: Vector2i in _cells[i]:
		if not rows.has(k.y):
			rows[k.y] = []
		(rows[k.y] as Array).append(k.x)
	for z: int in rows:
		var xs: Array = rows[z]
		xs.sort()
		var run_start: int = xs[0]
		var prev: int = xs[0]
		for j in range(1, xs.size() + 1):
			var x: int = xs[j] if j < xs.size() else prev + 2
			if x != prev + 1:
				var box := BoxShape3D.new()
				box.size = Vector3((prev - run_start + 1) * cell, maxf(top - bottom, 0.05), cell)
				var cs := CollisionShape3D.new()
				cs.shape = box
				cs.position = Vector3((run_start + (prev - run_start + 1) * 0.5) * cell, (top + bottom) * 0.5, (z + 0.5) * cell)
				area.add_child(cs)
				run_start = x
			prev = x
	return area


func _bounds(i: int) -> AABB:
	var cell := float(bodies[i].get("cell", COARSE_CELL))
	var b := AABB()
	var first := true
	for k: Vector2i in _cells[i]:
		var a := AABB(Vector3(k.x * cell, float(info[i].min_floor), k.y * cell),
			Vector3(cell, float(bodies[i].level) - float(info[i].min_floor) + 0.1, cell))
		b = a if first else b.merge(a)
		first = false
	return b


# --- flood fill -------------------------------------------------------------------

func _prepare() -> void:
	_space = get_world_3d().direct_space_state if is_inside_tree() else null
	_obstacles.clear()
	if objects_root == null:
		return
	for o in objects_root.get_children():
		if not (o is PlacedObject) or (o as PlacedObject).is_light():
			continue
		var po := o as PlacedObject
		var b := (po.global_transform * po.local_bounds).grow(0.5)
		for tz in range(floori(b.position.z / 2.0), floori(b.end.z / 2.0) + 1):
			for tx in range(floori(b.position.x / 2.0), floori(b.end.x / 2.0) + 1):
				_obstacles[Vector2i(tx, tz)] = true


func _near_objects(x: float, z: float) -> bool:
	return _obstacles.has(Vector2i(floori(x / 2.0), floori(z / 2.0)))


## Height of the floor under a cell centre, below `level`. NAN = no floor (outside the terrain).
func _floor(px: float, pz: float, level: float) -> float:
	if _space != null and _near_objects(px, pz):
		var q := PhysicsRayQueryParameters3D.create(Vector3(px, level - 0.005, pz), Vector3(px, level - 500.0, pz),
			GROUND_MASK | PICK_MASK)
		var hit := _space.intersect_ray(q)
		if not hit.is_empty():
			return (hit.position as Vector3).y
	if terrain != null:
		if not terrain.contains(Vector3(px, 0, pz)):
			return NAN
		return terrain.height_at(px, pz)
	return 0.0  # flat ground plane


## Distance from cell centre A to a wall between A and its neighbour, or -1 if the way is open.
func _wall_between(ax: float, az: float, bx: float, bz: float, level: float) -> float:
	if _space == null or not (_near_objects(ax, az) or _near_objects(bx, bz)):
		return -1.0
	var y := level - 0.03
	var from := Vector3(ax, y, az)
	var q := PhysicsRayQueryParameters3D.create(from, Vector3(bx, y, bz), PICK_MASK)
	var hit := _space.intersect_ray(q)
	if hit.is_empty():
		return -1.0
	return from.distance_to(hit.position)


## Floods from (x, z). Returns {cells: Dictionary(Vector2i -> PackedFloat32Array clip[-x, +x, -z, +z]), edge, leak, min_floor}.
func _flood(x: float, z: float, level: float, cell: float, cap: int) -> Dictionary:
	var cells := {}
	var start := Vector2i(floori(x / cell), floori(z / cell))
	var h := cell * 0.5
	var f0 := _floor((start.x + 0.5) * cell, (start.y + 0.5) * cell, level)
	if is_nan(f0) or f0 >= level:
		return {"cells": cells, "edge": false, "leak": false, "min_floor": level}
	var min_floor := f0
	var visited := {start: true}
	var queue: Array[Vector2i] = [start]
	var head := 0
	var edge := false
	while head < queue.size():
		var c: Vector2i = queue[head]
		head += 1
		var cx := (c.x + 0.5) * cell
		var cz := (c.y + 0.5) * cell
		var clip := PackedFloat32Array([h, h, h, h])
		for di in 4:
			var n: Vector2i = c + DIRS[di]
			var nx := (n.x + 0.5) * cell
			var nz := (n.y + 0.5) * cell
			var wall := _wall_between(cx, cz, nx, nz, level)
			if wall >= 0.0:
				clip[di] = maxf(minf(wall - 0.01, h), 0.0)  # stop the surface at the wall
				continue
			if visited.has(n):
				continue
			visited[n] = true
			var fl := _floor(nx, nz, level)
			if is_nan(fl):
				edge = true
				continue
			if fl >= level:
				continue
			min_floor = minf(min_floor, fl)
			queue.append(n)
		cells[c] = clip
		if cells.size() > cap:
			return {"cells": cells, "edge": edge, "leak": true, "min_floor": min_floor}
	return {"cells": cells, "edge": edge, "leak": false, "min_floor": min_floor}


func _build_mesh(cells: Dictionary, level: float, cell: float) -> MeshInstance3D:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	for c: Vector2i in cells:
		var clip: PackedFloat32Array = cells[c]
		var cx := (c.x + 0.5) * cell
		var cz := (c.y + 0.5) * cell
		var x0 := cx - clip[0]
		var x1 := cx + clip[1]
		var z0 := cz - clip[2]
		var z1 := cz + clip[3]
		var b := verts.size()
		for p in [Vector3(x0, level, z0), Vector3(x1, level, z0), Vector3(x0, level, z1), Vector3(x1, level, z1)]:
			verts.append(p)
			normals.append(Vector3.UP)
			uvs.append(Vector2(p.x, p.z))
		idx.append_array([b, b + 1, b + 2, b + 1, b + 3, b + 2])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mi := MeshInstance3D.new()
	mi.name = "Surface"
	mi.mesh = mesh
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


# --- export -----------------------------------------------------------------------

## Water for a Godot scene: animated shader, dirt particles and (if enabled) the physics current.
func build_scene_export() -> Node3D:
	var root := Node3D.new()
	root.name = "Water"
	for i in _nodes.size():
		var node: Node3D = _nodes[i]
		if node == null:
			continue
		var copy := Node3D.new()
		copy.name = node.name
		var surf := (node.get_child(0) as MeshInstance3D).duplicate() as MeshInstance3D
		copy.add_child(surf)
		var wb: Dictionary = bodies[i]
		if float(wb.dirt) > 0.01:
			copy.add_child(_build_dirt(i))
		if bool(wb.physics):
			copy.add_child(_build_current(i, 1))  # affects the game's bodies (layer 1)
		root.add_child(copy)
	return root


## Water for glTF: a transparent material tinted like the water (glTF cannot carry the animated shader).
func build_glb_export() -> Node3D:
	var root := Node3D.new()
	root.name = "Water"
	for i in _nodes.size():
		var node: Node3D = _nodes[i]
		if node == null:
			continue
		var wb: Dictionary = bodies[i]
		var base := Color(0.12, 0.38, 0.45)
		var col := Color.from_hsv(fposmod(base.h + float(wb.hue) / 360.0, 1.0), base.s, base.v)
		col = col.lerp(DIRT_COLOR, float(wb.dirt) * 0.55)
		col.a = clampf((0.75 + float(wb.dirt) * 0.2) * float(wb.opacity), 0.0, 1.0)
		var mat := StandardMaterial3D.new()
		mat.resource_name = "Water"
		mat.albedo_color = col
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.roughness = 0.05
		var src := (node.get_child(0) as MeshInstance3D).mesh
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, src.surface_get_arrays(0))
		mesh.surface_set_material(0, mat)
		var mi := MeshInstance3D.new()
		mi.name = node.name
		mi.mesh = mesh
		root.add_child(mi)
	return root
