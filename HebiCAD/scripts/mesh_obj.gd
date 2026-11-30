extends RefCounted
## One editable polygon mesh object.
## Faces are n-gons stored counter-clockwise when seen from outside (OBJ/glTF convention).
## Each face: {"v": PackedInt32Array, "uv": PackedVector2Array, "c": Color, "t": bool (textured),
##             "o": int transparency 0-100, "r": int reflectivity 0-100,
##             optional "ld" / "od" / "rd": Vector2 = where the face graph's circle sits for the light,
##             transparency and reflectivity (-1..1; the property points the opposite way). Absent = default.}

## Per-face direction keys: light, transparency, reflectivity.
const DIR_KEYS := ["ld", "od", "rd"]

var name: String = "Mesh"
var xform: Transform3D = Transform3D.IDENTITY
var verts: Array = []   # Array[Vector3], local space
var faces: Array = []   # Array[Dictionary]


static func make_face(idx: Array, color: Color, uvs = null, textured := false) -> Dictionary:
	var v := PackedInt32Array(idx)
	var uv := PackedVector2Array()
	if uvs == null:
		uv.resize(v.size())
	else:
		uv = PackedVector2Array(uvs)
	return {"v": v, "uv": uv, "c": color, "t": textured, "o": 0, "r": 0}


## Copies the surface settings (colour, transparency, reflectivity and their directions) of `src` onto `dst`.
static func copy_surface(dst: Dictionary, src: Dictionary) -> Dictionary:
	dst.c = src.c
	dst.o = src.get("o", 0)
	dst.r = src.get("r", 0)
	copy_dirs(dst, src)
	return dst


static func copy_dirs(dst: Dictionary, src: Dictionary) -> void:
	for k in DIR_KEYS:
		if src.get(k) != null:
			dst[k] = src[k]
		else:
			dst.erase(k)


static func has_dirs(f: Dictionary) -> bool:
	for k in DIR_KEYS:
		if f.get(k) != null:
			return true
	return false


## True when two faces look the same (colour aside): texture flag, values and directions.
static func same_surface(a: Dictionary, b: Dictionary) -> bool:
	if a.get("o", 0) != b.get("o", 0) or a.get("r", 0) != b.get("r", 0):
		return false
	for k in DIR_KEYS:
		if a.get(k) != b.get(k):
			return false
	return true


func copy_from(o) -> void:
	name = o.name
	xform = o.xform
	verts = o.verts.duplicate()
	faces = []
	for f in o.faces:
		var nf := {"v": PackedInt32Array(f.v), "uv": PackedVector2Array(f.uv), "c": f.c, "t": f.t, "o": f.get("o", 0), "r": f.get("r", 0)}
		copy_dirs(nf, f)
		faces.append(nf)


# ---------------------------------------------------------------- geometry helpers

func world_vert(i: int) -> Vector3:
	return xform * verts[i]


func face_normal_local(fi: int) -> Vector3:
	# Newell's method: robust for any planar-ish polygon.
	var f = faces[fi]
	var n := Vector3.ZERO
	var c: int = f.v.size()
	for k in c:
		var a: Vector3 = verts[f.v[k]]
		var b: Vector3 = verts[f.v[(k + 1) % c]]
		n.x += (a.y - b.y) * (a.z + b.z)
		n.y += (a.z - b.z) * (a.x + b.x)
		n.z += (a.x - b.x) * (a.y + b.y)
	if n.length_squared() < 1e-12:
		return Vector3.UP
	return n.normalized()


func face_normal_world(fi: int) -> Vector3:
	var n := face_normal_local(fi)
	return (xform.basis.inverse().transposed() * n).normalized()


func face_center_local(fi: int) -> Vector3:
	var f = faces[fi]
	var s := Vector3.ZERO
	for vi in f.v:
		s += verts[vi]
	return s / max(1, f.v.size())


func face_center_world(fi: int) -> Vector3:
	return xform * face_center_local(fi)


func edges() -> Array:
	# Unique undirected edges as Vector2i(min, max).
	var seen := {}
	var out := []
	for f in faces:
		var c: int = f.v.size()
		for k in c:
			var a: int = f.v[k]
			var b: int = f.v[(k + 1) % c]
			var e := Vector2i(min(a, b), max(a, b))
			if not seen.has(e):
				seen[e] = true
				out.append(e)
	return out


func center_world() -> Vector3:
	if verts.is_empty():
		return xform.origin
	var s := Vector3.ZERO
	for v in verts:
		s += v
	return xform * (s / verts.size())


func aabb_world() -> AABB:
	if verts.is_empty():
		return AABB(xform.origin, Vector3.ZERO)
	var box := AABB(world_vert(0), Vector3.ZERO)
	for i in verts.size():
		box = box.expand(world_vert(i))
	return box


## Remove faces with < 3 distinct vertices and compact unused vertices.
func cleanup() -> void:
	var keep := []
	for f in faces:
		var nv := PackedInt32Array()
		var nuv := PackedVector2Array()
		var c: int = f.v.size()
		for k in c:
			var cur: int = f.v[k]
			if nv.size() > 0 and nv[nv.size() - 1] == cur:
				continue
			nv.append(cur)
			nuv.append(f.uv[k] if k < f.uv.size() else Vector2.ZERO)
		while nv.size() > 1 and nv[0] == nv[nv.size() - 1]:
			nv.remove_at(nv.size() - 1)
			nuv.remove_at(nuv.size() - 1)
		var uniq := {}
		for vi in nv:
			uniq[vi] = true
		if uniq.size() >= 3:
			f.v = nv
			f.uv = nuv
			keep.append(f)
	faces = keep
	var used := {}
	for f in faces:
		for vi in f.v:
			used[vi] = true
	var remap := {}
	var nverts := []
	for i in verts.size():
		if used.has(i):
			remap[i] = nverts.size()
			nverts.append(verts[i])
	verts = nverts
	for f in faces:
		var nv := PackedInt32Array()
		for vi in f.v:
			nv.append(remap[vi])
		f.v = nv


# ---------------------------------------------------------------- rendering

## Builds triangle arrays for a subset of faces. Godot treats clockwise as front-facing,
## so triangles are emitted reversed. If `world` is true, positions are baked to world space.
## With `dirs`, each vertex also gets UV2 = its place on the face (0..1, as in the face graph: x along the
## first edge, y toward the last corner) and CUSTOM0 / CUSTOM1 = the face's directions for the surface shader.
func build_arrays(face_filter: Callable, world := false, dirs := false) -> Array:
	var pos := PackedVector3Array()
	var nrm := PackedVector3Array()
	var col := PackedColorArray()
	var uvs := PackedVector2Array()
	var fc := PackedVector2Array()
	var c0 := PackedFloat32Array()
	var c1 := PackedFloat32Array()
	for fi in faces.size():
		var f = faces[fi]
		if not face_filter.call(f):
			continue
		var n := face_normal_world(fi) if world else face_normal_local(fi)
		var c: int = f.v.size()
		var coords := face_coords(fi) if dirs else PackedVector2Array()
		var od: Vector2 = f.get("od") if f.get("od") != null else Vector2.ZERO
		var rd: Vector2 = f.get("rd") if f.get("rd") != null else Vector2.ZERO
		var ld: Vector2 = f.get("ld") if f.get("ld") != null else Vector2.ZERO
		var flags := (1 if f.get("ld") != null else 0) + (2 if f.get("od") != null else 0) + (4 if f.get("rd") != null else 0)
		for k in range(1, c - 1):
			for corner in [0, k + 1, k]:
				var p: Vector3 = verts[f.v[corner]]
				pos.append(xform * p if world else p)
				nrm.append(n)
				col.append(f.c)
				uvs.append(f.uv[corner])
				if dirs:
					fc.append(coords[corner])
					c0.append_array([od.x, od.y, rd.x, rd.y])
					c1.append_array([ld.x, ld.y, float(flags), 0.0])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = pos
	arr[Mesh.ARRAY_NORMAL] = nrm
	arr[Mesh.ARRAY_COLOR] = col
	arr[Mesh.ARRAY_TEX_UV] = uvs
	if dirs:
		arr[Mesh.ARRAY_TEX_UV2] = fc
		arr[Mesh.ARRAY_CUSTOM0] = c0
		arr[Mesh.ARRAY_CUSTOM1] = c1
	return arr


## Real width and height of the face in its own plane (x along the first edge), for the face graph.
func face_size(fi: int) -> Vector2:
	var f = faces[fi]
	var c: int = f.v.size()
	if c < 3:
		return Vector2.ONE
	var o: Vector3 = verts[f.v[0]]
	var u: Vector3 = (verts[f.v[1]] - o).normalized()
	var w := face_normal_local(fi).cross(u).normalized()
	var mn := Vector2(INF, INF)
	var mx := Vector2(-INF, -INF)
	for vi in f.v:
		var q: Vector3 = verts[vi] - o
		var p := Vector2(q.dot(u), absf(q.dot(w)))
		mn = mn.min(p)
		mx = mx.max(p)
	return (mx - mn).max(Vector2(0.001, 0.001))


## Each corner's place on the face, 0..1 in both directions: x runs along the first edge (corner 0 -> 1),
## y toward the last corner. The face graph draws the face the same way.
func face_coords(fi: int) -> PackedVector2Array:
	var f = faces[fi]
	var out := PackedVector2Array()
	var c: int = f.v.size()
	if c < 3:
		out.resize(c)
		return out
	var o: Vector3 = verts[f.v[0]]
	var n := face_normal_local(fi)
	var u: Vector3 = (verts[f.v[1]] - o).normalized()
	var w := n.cross(u).normalized()
	if w.dot(verts[f.v[c - 1]] - o) < 0.0:
		w = -w
	var mn := Vector2(INF, INF)
	var mx := Vector2(-INF, -INF)
	var raw := PackedVector2Array()
	for vi in f.v:
		var q: Vector3 = verts[vi] - o
		var p := Vector2(q.dot(u), q.dot(w))
		raw.append(p)
		mn = mn.min(p)
		mx = mx.max(p)
	var ext := (mx - mn).max(Vector2(0.0001, 0.0001))
	for p in raw:
		out.append((p - mn) / ext)
	return out


## One surface per (textured, transparency, reflectivity, has directions) group; `material_for` returns the
## material for such a group: material_for.call(textured: bool, transparency: int, reflectivity: int, dirs: bool).
## Faces with directions carry them per vertex (see build_arrays) for the surface shader.
func build_mesh(material_for: Callable) -> ArrayMesh:
	var m := ArrayMesh.new()
	var groups := {}
	var key_of := func(f) -> Vector4i: return Vector4i(1 if f.t else 0, f.get("o", 0), f.get("r", 0), 1 if has_dirs(f) else 0)
	for f in faces:
		groups[key_of.call(f)] = true
	var custom_fmt := (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) | (Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT)
	for key in groups.keys():
		var arr := build_arrays(func(f): return key_of.call(f) == key, false, key.w == 1)
		if arr[Mesh.ARRAY_VERTEX].size() == 0:
			continue
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, custom_fmt if key.w == 1 else 0)
		m.surface_set_material(m.get_surface_count() - 1, material_for.call(key.x == 1, key.y, key.z, key.w == 1))
	return m


static func heat_color(t: float) -> Color:
	t = clamp(t, 0.0, 1.0)
	var stops := [Color("1f3b8c"), Color("2f9fd6"), Color("79d65b"), Color("f7d44a"), Color("e8452f")]
	var x := t * (stops.size() - 1)
	var i := int(min(floor(x), stops.size() - 2))
	return (stops[i] as Color).lerp(stops[i + 1], x - i)

# ---------------------------------------------------------------- picking

## Ray (world space) vs faces. Returns {} or {"face": fi, "t": dist, "uv": Vector2, "point": Vector3}.
func ray_pick(origin: Vector3, dir: Vector3) -> Dictionary:
	var best := {}
	var best_t := INF
	for fi in faces.size():
		var f = faces[fi]
		var c: int = f.v.size()
		var a := world_vert(f.v[0])
		for k in range(1, c - 1):
			var b := world_vert(f.v[k])
			var cc := world_vert(f.v[k + 1])
			var hit = _ray_tri(origin, dir, a, b, cc)
			if hit != null and hit.x < best_t:
				best_t = hit.x
				var w0: float = 1.0 - hit.y - hit.z
				var uv: Vector2 = f.uv[0] * w0 + f.uv[k] * hit.y + f.uv[k + 1] * hit.z
				best = {"face": fi, "t": hit.x, "uv": uv, "point": origin + dir * hit.x}
	return best


static func _ray_tri(o: Vector3, d: Vector3, a: Vector3, b: Vector3, c: Vector3):
	# Möller–Trumbore, double sided. Returns Vector3(t, u, v) or null.
	var e1 := b - a
	var e2 := c - a
	var p := d.cross(e2)
	var det := e1.dot(p)
	if abs(det) < 1e-9:
		return null
	var inv := 1.0 / det
	var s := o - a
	var u := s.dot(p) * inv
	if u < 0.0 or u > 1.0:
		return null
	var q := s.cross(e1)
	var v := d.dot(q) * inv
	if v < 0.0 or u + v > 1.0:
		return null
	var t := e2.dot(q) * inv
	if t <= 1e-6:
		return null
	return Vector3(t, u, v)
