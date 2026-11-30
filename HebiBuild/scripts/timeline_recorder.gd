class_name TimelineRecorder
extends RefCounted
## Records how a level is built, one "step" per sample, for the immersive timelapse:
##   objects  - when each appears / disappears, every move, texture changes
##   terrain  - height + paint snapshots (compressed) whenever they change
##   water    - surface rectangles + looks whenever they change
##   foliage  - plant transforms whenever they change
## The result is plain JSON that the standalone timelapse player can replay in any Godot project.

var data := {}
var _last_obj := {}       # uid -> {xf: Array, ovr: String}
var _last_terrain := ""
var _last_water := ""
var _last_foliage := ""


func _init() -> void:
	reset()


func reset() -> void:
	data = {"version": 1, "steps": 0, "objects": {}, "terrain": {"keys": []}, "water": {"keys": []}, "foliage": {"keys": []}}
	_last_obj.clear()
	_last_terrain = ""
	_last_water = ""
	_last_foliage = ""


func step_count() -> int:
	return int(data.steps)


func load_from(d: Dictionary) -> void:
	reset()
	if d.is_empty():
		return
	data = d
	# Rebuild the "last seen" state so recording continues seamlessly.
	for uid: String in data.objects:
		var e: Dictionary = data.objects[uid]
		var keys: Array = e.keys
		_last_obj[uid] = {"xf": keys[keys.size() - 1][1] if not keys.is_empty() else [],
			"ovr": JSON.stringify(e.ovr[e.ovr.size() - 1][1]) if not (e.ovr as Array).is_empty() else "{}"}
	_last_terrain = String(data.get("_tsig", ""))
	_last_water = String(data.get("_wsig", ""))
	_last_foliage = String(data.get("_fsig", ""))


## Records the current state as the next step. Returns true if anything changed.
func sample(objects: Array, terrain: Terrain, water: WaterSystem) -> bool:
	var step := int(data.steps)
	var changed := false
	var seen := {}
	for o: PlacedObject in objects:
		seen[o.uid] = true
		var xf := _xf_array(o.transform)
		var ovr := JSON.stringify(o.overrides)
		var e: Dictionary = data.objects.get(o.uid, {})
		if e.is_empty():
			e = {"path": o.source_path, "node": o.source_node, "name": o.display_name, "life": [[step, -1]],
				"keys": [[step, xf]], "ovr": [[step, o.overrides.duplicate(true)]]}
			if o.is_light():
				e["light"] = o.light_props.duplicate()
			if o.bend != 0.0:
				e["bend"] = o.bend
			data.objects[o.uid] = e
			_last_obj[o.uid] = {"xf": xf, "ovr": ovr}
			changed = true
			continue
		var life: Array = e.life
		if int(life[life.size() - 1][1]) != -1:  # came back (undo of a delete)
			life.append([step, -1])
			changed = true
		var last: Dictionary = _last_obj[o.uid]
		if not _same_xf(last.xf, xf):
			(e.keys as Array).append([step, xf])
			last.xf = xf
			changed = true
		if last.ovr != ovr:
			(e.ovr as Array).append([step, o.overrides.duplicate(true)])
			last.ovr = ovr
			changed = true
		if o.is_light():
			e["light"] = o.light_props.duplicate()
		if float(e.get("bend", 0.0)) != o.bend:
			e["bend"] = o.bend
			changed = true
	for uid: String in data.objects:
		if seen.has(uid):
			continue
		var life: Array = data.objects[uid].life
		if int(life[life.size() - 1][1]) == -1:
			life[life.size() - 1][1] = step  # removed
			changed = true

	changed = _sample_terrain(step, terrain) or changed
	changed = _sample_water(step, water) or changed
	changed = _sample_foliage(step, terrain) or changed
	if changed or step == 0:
		data.steps = step + 1
	return changed


func _sample_terrain(step: int, terrain: Terrain) -> bool:
	var tk: Array = data.terrain.keys
	if terrain == null:
		if _last_terrain != "" and _last_terrain != "none":
			tk.append([step, null])
			_last_terrain = "none"
			data["_tsig"] = _last_terrain
			return true
		return false
	terrain.flush()
	var hb := terrain.heights.to_byte_array()
	var sb := terrain.splat.get_data()
	var sig := _md5(hb) + _md5(sb) + str(terrain.layer_paths) + str(terrain.tiling)
	if sig == _last_terrain:
		return false
	_last_terrain = sig
	data["_tsig"] = sig
	data.terrain["size"] = terrain.size_m
	data.terrain["cell"] = terrain.cell
	data.terrain["tiling"] = terrain.tiling
	data.terrain["layers"] = terrain.layer_paths.duplicate()
	tk.append([step, {"h": pack(hb), "splat": Marshalls.raw_to_base64(terrain.splat.save_png_to_buffer())}])
	return true


func _sample_water(step: int, water: WaterSystem) -> bool:
	var bodies := []
	for i in water.bodies.size():
		var node: Node3D = water._nodes[i] if i < water._nodes.size() else null
		if node == null:
			continue
		var wb: Dictionary = water.bodies[i]
		var mesh := (node.get_child(0) as MeshInstance3D).mesh
		var v: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var rects := PackedFloat32Array()
		for q in range(0, v.size(), 4):  # quads: v0 = (x0, z0), v3 = (x1, z1)
			rects.append_array([v[q].x, v[q].z, v[q + 3].x, v[q + 3].z])
		bodies.append({"level": float(wb.level), "opacity": float(wb.opacity), "hue": float(wb.hue), "dirt": float(wb.dirt),
			"flow": [float(wb.flow_x), float(wb.flow_z)], "rects": pack(rects.to_byte_array())})
	var sig := _md5(JSON.stringify(bodies).to_utf8_buffer())
	if sig == _last_water:
		return false
	_last_water = sig
	data["_wsig"] = sig
	(data.water.keys as Array).append([step, bodies])
	return true


func _sample_foliage(step: int, terrain: Terrain) -> bool:
	var state := {}
	if terrain != null:
		for path: String in terrain.foliage:
			var xs: Array = terrain.foliage[path].xf
			if xs.is_empty():
				continue
			var f := PackedFloat32Array()
			for xf: Transform3D in xs:
				f.append_array(_xf_array(xf))
			state[path] = pack(f.to_byte_array())
	var sig := _md5(JSON.stringify(state).to_utf8_buffer())
	if sig == _last_foliage:
		return false
	_last_foliage = sig
	data["_fsig"] = sig
	(data.foliage.keys as Array).append([step, state])
	return true


# --- helpers (the player has matching decoders) ------------------------------------

static func pack(bytes: PackedByteArray) -> Array:
	return [bytes.size(), Marshalls.raw_to_base64(bytes.compress(FileAccess.COMPRESSION_ZSTD))]


static func unpack(p: Array) -> PackedByteArray:
	return Marshalls.base64_to_raw(String(p[1])).decompress(int(p[0]), FileAccess.COMPRESSION_ZSTD)


static func _xf_array(xf: Transform3D) -> Array:
	var b := xf.basis
	return [snappedf(b.x.x, 0.0001), snappedf(b.x.y, 0.0001), snappedf(b.x.z, 0.0001),
		snappedf(b.y.x, 0.0001), snappedf(b.y.y, 0.0001), snappedf(b.y.z, 0.0001),
		snappedf(b.z.x, 0.0001), snappedf(b.z.y, 0.0001), snappedf(b.z.z, 0.0001),
		snappedf(xf.origin.x, 0.001), snappedf(xf.origin.y, 0.001), snappedf(xf.origin.z, 0.001)]


static func _same_xf(a: Array, b: Array) -> bool:
	if a.size() != b.size():
		return false
	for i in a.size():
		if absf(float(a[i]) - float(b[i])) > 0.0005:
			return false
	return true


static func _md5(bytes: PackedByteArray) -> String:
	var h := HashingContext.new()
	h.start(HashingContext.HASH_MD5)
	h.update(bytes)
	return h.finish().hex_encode()
