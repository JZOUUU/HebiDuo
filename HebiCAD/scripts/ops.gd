extends RefCounted
## Stateless modelling operations: primitives, extrude, delete, merge, UV unwrap.

const MeshObj = preload("res://scripts/mesh_obj.gd")

const PRIMITIVES := ["Cube", "Plane", "Pyramid", "Prism", "Pent Prism", "Hex Prism", "Cylinder", "Sphere"]


# ---------------------------------------------------------------- primitives

static func make_primitive(kind: String, color: Color):
	var o = MeshObj.new()
	o.name = kind
	match kind:
		"Cube":
			o.verts = [Vector3(-.5, -.5, -.5), Vector3(.5, -.5, -.5), Vector3(.5, .5, -.5), Vector3(-.5, .5, -.5),
				Vector3(-.5, -.5, .5), Vector3(.5, -.5, .5), Vector3(.5, .5, .5), Vector3(-.5, .5, .5)]
			for idx in [[4, 5, 6, 7], [1, 0, 3, 2], [5, 1, 2, 6], [0, 4, 7, 3], [7, 6, 2, 3], [0, 1, 5, 4]]:
				o.faces.append(MeshObj.make_face(idx, color))
		"Plane":
			o.verts = [Vector3(-.5, 0, .5), Vector3(.5, 0, .5), Vector3(.5, 0, -.5), Vector3(-.5, 0, -.5)]
			o.faces.append(MeshObj.make_face([0, 1, 2, 3], color))
		"Pyramid":
			_ring(o, 4, -0.5, 0.5 * sqrt(2.0), PI / 4.0)
			o.verts.append(Vector3(0, 0.5, 0))
			o.faces.append(MeshObj.make_face([3, 2, 1, 0], color))
			for i in 4:
				o.faces.append(MeshObj.make_face([i, (i + 1) % 4, 4], color))
		"Prism":
			_prism(o, 3, color)
		"Pent Prism":
			_prism(o, 5, color)
		"Hex Prism":
			_prism(o, 6, color)
		"Cylinder":
			_prism(o, 12, color)
		"Sphere":
			_sphere(o, 12, 6, color)
	fix_orientation_convex(o)
	unwrap(o, range(o.faces.size()))
	if kind != "Plane":
		o.xform.origin = Vector3(0, 0.5, 0)
	return o


static func _ring(o, n: int, y: float, r: float, phase := 0.0) -> void:
	for i in n:
		var a := phase + TAU * i / n
		o.verts.append(Vector3(cos(a) * r, y, -sin(a) * r))


static func _prism(o, n: int, color: Color) -> void:
	_ring(o, n, -0.5, 0.5)
	_ring(o, n, 0.5, 0.5)
	var top := []
	var bottom := []
	for i in n:
		top.append(n + i)
		bottom.push_front(i)
		var j := (i + 1) % n
		o.faces.append(MeshObj.make_face([i, j, n + j, n + i], color))
	o.faces.append(MeshObj.make_face(top, color))
	o.faces.append(MeshObj.make_face(bottom, color))


static func _sphere(o, seg: int, rings: int, color: Color) -> void:
	o.verts.append(Vector3(0, 0.5, 0))
	for r in range(1, rings):
		var phi := PI * r / rings
		_ring(o, seg, 0.5 * cos(phi), 0.5 * sin(phi))
	o.verts.append(Vector3(0, -0.5, 0))
	var bottom: int = o.verts.size() - 1
	for i in seg:
		var j := (i + 1) % seg
		o.faces.append(MeshObj.make_face([0, 1 + i, 1 + j], color))
		for r in range(rings - 2):
			var a := 1 + r * seg
			var b := 1 + (r + 1) * seg
			o.faces.append(MeshObj.make_face([a + i, b + i, b + j, a + j], color))
		var last := 1 + (rings - 2) * seg
		o.faces.append(MeshObj.make_face([last + i, bottom, last + j], color))


## For convex shapes centred on the origin: make every face point away from the centre.
static func fix_orientation_convex(o) -> void:
	for fi in o.faces.size():
		if o.face_normal_local(fi).dot(o.face_center_local(fi)) < 0.0:
			flip_face(o, fi)


static func flip_face(o, fi: int) -> void:
	var f = o.faces[fi]
	var v := PackedInt32Array(f.v)
	var uv := PackedVector2Array(f.uv)
	v.reverse()
	uv.reverse()
	f.v = v
	f.uv = uv


# ---------------------------------------------------------------- UV unwrap

## Planar-projects each face onto its own plane and packs them in a grid inside `region`
## (UV space, origin top-left). Relative face sizes are preserved. Used for new primitives.
static func unwrap(o, face_ids: Array, region := Rect2(0, 0, 1, 1)) -> void:
	var pairs := []
	for fi in face_ids:
		pairs.append([o, fi])
	unwrap_pairs(pairs, region)


## Same as unwrap() but for faces spread over several objects: pairs = [[obj, face_index], ...]
static func unwrap_pairs(pairs: Array, region := Rect2(0, 0, 1, 1)) -> void:
	if pairs.is_empty():
		return
	var polys := []
	var max_ext := 0.0001
	for pr in pairs:
		var pts := face_planar(pr[0], pr[1])
		var ext := Vector2.ZERO
		for q in pts:
			ext = ext.max(q)
		max_ext = max(max_ext, max(ext.x, ext.y))
		polys.append(pts)
	var cols := int(ceil(sqrt(float(pairs.size()))))
	var rows := int(ceil(float(pairs.size()) / cols))
	var cell := Vector2(region.size.x / cols, region.size.y / rows)
	var pad := 0.06
	var scale: float = min(cell.x, cell.y) * (1.0 - 2.0 * pad) / max_ext
	for i in pairs.size():
		var cell_origin := region.position + Vector2(i % cols, i / cols) * cell + cell * pad
		var uv := PackedVector2Array()
		for q in polys[i]:
			uv.append(cell_origin + q * scale)
		pairs[i][0].faces[pairs[i][1]].uv = uv


## Projects a face onto its own plane (object units, min corner at 0,0; v grows downward).
static func face_planar(o, fi: int) -> PackedVector2Array:
	var f = o.faces[fi]
	var n: Vector3 = o.face_normal_local(fi)
	var p0: Vector3 = o.verts[f.v[0]]
	# Prefer a world-aligned "up" so walls come out upright on the texture.
	var up := Vector3.UP if abs(n.y) < 0.9 else Vector3.FORWARD
	var u_axis := up.cross(n).normalized()
	if u_axis.length_squared() < 0.5:
		u_axis = (o.verts[f.v[1]] - p0).normalized()
	var v_axis := n.cross(u_axis).normalized()
	var pts := PackedVector2Array()
	var mn := Vector2(INF, INF)
	for vi in f.v:
		var d: Vector3 = o.verts[vi] - p0
		var q := Vector2(d.dot(u_axis), -d.dot(v_axis))
		pts.append(q)
		mn = mn.min(q)
	for k in pts.size():
		pts[k] -= mn
	return pts


## Packs faces into free space of a w x h pixel texture, at `density` pixels per unit,
## avoiding `occupied` (Array of Rect2i in pixels). With `snap`, corners land on whole texels.
## Returns false if they don't fit.
static func pack_pairs(pairs: Array, tex_size: Vector2i, density: float, occupied: Array, snap: bool) -> bool:
	var items := []
	for pr in pairs:
		var pts := face_planar(pr[0], pr[1])
		var ext := Vector2.ZERO
		for q in pts:
			ext = ext.max(q)
		var wh := Vector2i(max(1, int(ceil(ext.x * density - 0.01))), max(1, int(ceil(ext.y * density - 0.01))))
		items.append({"pr": pr, "pts": pts, "wh": wh})
	items.sort_custom(func(a, b): return a.wh.y > b.wh.y or (a.wh.y == b.wh.y and a.wh.x > b.wh.x))
	var used: Array = occupied.duplicate()
	var placements := []
	for it in items:
		var pos = _find_spot(it.wh, tex_size, used)
		if pos == null:
			return false
		used.append(Rect2i(pos, it.wh))
		placements.append([it, pos])
	for pl in placements:
		var it = pl[0]
		var pos: Vector2i = pl[1]
		var scale := density
		var uv := PackedVector2Array()
		for q in it.pts:
			var p: Vector2 = Vector2(pos) + q * scale
			if snap:
				p = p.round()
			uv.append(p / Vector2(tex_size))
		it.pr[0].faces[it.pr[1]].uv = uv
	return true


static func _find_spot(wh: Vector2i, tex_size: Vector2i, used: Array):
	# Candidate corners: origin plus the right/bottom edges of every placed rect (+1 px gap).
	var xs := [0]
	var ys := [0]
	for r in used:
		xs.append(r.end.x + 1)
		ys.append(r.end.y + 1)
	xs.sort()
	ys.sort()
	for y in ys:
		if y + wh.y > tex_size.y:
			continue
		for x in xs:
			if x + wh.x > tex_size.x:
				continue
			var cand := Rect2i(Vector2i(x, y), wh)
			var free := true
			for r in used:
				if cand.intersects(r.grow(1)):
					free = false
					break
			if free:
				return Vector2i(x, y)
	return null


static func rotate_uvs(o, face_ids: Array) -> void:
	for fi in face_ids:
		var f = o.faces[fi]
		var c := Vector2.ZERO
		for uv in f.uv:
			c += uv
		c /= max(1, f.uv.size())
		var nuv := PackedVector2Array()
		for uv in f.uv:
			var d: Vector2 = uv - c
			nuv.append(c + Vector2(-d.y, d.x))
		f.uv = nuv


static func flip_uvs(o, face_ids: Array) -> void:
	for fi in face_ids:
		var f = o.faces[fi]
		var c := 0.0
		for uv in f.uv:
			c += uv.x
		c /= max(1, f.uv.size())
		var nuv := PackedVector2Array()
		for uv in f.uv:
			nuv.append(Vector2(2.0 * c - uv.x, uv.y))
		f.uv = nuv


# ---------------------------------------------------------------- topology edits

## Region extrude: selected faces move onto duplicated vertices, side quads are added along
## the region boundary. Returns the duplicated vertex indices (for moving afterwards).
static func extrude_faces(o, face_ids: Array) -> Array:
	var sel := {}
	for fi in face_ids:
		sel[fi] = true
	# Directed edges of selected faces; a boundary edge has no reversed twin in the selection.
	var directed := {}
	for fi in face_ids:
		var f = o.faces[fi]
		var c: int = f.v.size()
		for k in c:
			directed[Vector2i(f.v[k], f.v[(k + 1) % c])] = [fi, k]
	var newv := {}
	for fi in face_ids:
		for vi in o.faces[fi].v:
			if not newv.has(vi):
				newv[vi] = o.verts.size()
				o.verts.append(o.verts[vi])
	var sides := []
	for e in directed.keys():
		if directed.has(Vector2i(e.y, e.x)):
			continue
		var info = directed[e]
		var f = o.faces[info[0]]
		var k: int = info[1]
		var c: int = f.v.size()
		var uva: Vector2 = f.uv[k]
		var uvb: Vector2 = f.uv[(k + 1) % c]
		var side = MeshObj.copy_surface(MeshObj.make_face([e.x, e.y, newv[e.x], newv[e.x]], f.c, [uva, uvb, uvb, uva], f.t), f)
		side.v = PackedInt32Array([e.x, e.y, newv[e.y], newv[e.x]])
		sides.append(side)
	for fi in face_ids:
		var f = o.faces[fi]
		var nv := PackedInt32Array()
		for vi in f.v:
			nv.append(newv[vi])
		f.v = nv
	o.faces.append_array(sides)
	return newv.values()


static func delete_faces(o, face_ids: Array) -> void:
	var dead := {}
	for fi in face_ids:
		dead[fi] = true
	var keep := []
	for fi in o.faces.size():
		if not dead.has(fi):
			keep.append(o.faces[fi])
	o.faces = keep
	o.cleanup()


static func delete_verts(o, vert_ids: Array) -> void:
	var dead := {}
	for vi in vert_ids:
		dead[vi] = true
	var keep := []
	for f in o.faces:
		var ok := true
		for vi in f.v:
			if dead.has(vi):
				ok = false
				break
		if ok:
			keep.append(f)
	o.faces = keep
	o.cleanup()


static func delete_edges(o, edges: Array) -> void:
	var es := {}
	for e in edges:
		es[Vector2i(min(e.x, e.y), max(e.x, e.y))] = true
	var keep := []
	for f in o.faces:
		var ok := true
		var c: int = f.v.size()
		for k in c:
			var a: int = f.v[k]
			var b: int = f.v[(k + 1) % c]
			if es.has(Vector2i(min(a, b), max(a, b))):
				ok = false
				break
		if ok:
			keep.append(f)
	o.faces = keep
	o.cleanup()


## Collapse the given vertices into their centroid.
static func merge_verts(o, vert_ids: Array) -> void:
	if vert_ids.size() < 2:
		return
	var c := Vector3.ZERO
	for vi in vert_ids:
		c += o.verts[vi]
	c /= vert_ids.size()
	var target: int = vert_ids[0]
	o.verts[target] = c
	var remap := {}
	for vi in vert_ids:
		remap[vi] = target
	for f in o.faces:
		var nv := PackedInt32Array()
		for vi in f.v:
			nv.append(remap.get(vi, vi))
		f.v = nv
	o.cleanup()


## Blender-style edge bevel. `edge_list`: Array of Vector2i vertex pairs. `w`: offset width,
## `segs`: number of segments (1 = chamfer, more = rounded profile).
## Edges that end at an un-bevelled corner terminate cleanly on the next face, corners where
## several bevelled edges meet get a patch. Returns the new faces (dictionaries).
static func bevel_edges(o, edge_list: Array, w: float, segs: int) -> Array:
	if w <= 0.0 or edge_list.is_empty():
		return []
	segs = max(1, segs)
	var he := {}
	for fi in o.faces.size():
		var f = o.faces[fi]
		var c: int = f.v.size()
		for k in c:
			he[Vector2i(f.v[k], f.v[(k + 1) % c])] = fi
	var bev := {}
	for e in edge_list:
		var a: int = e.x
		var b: int = e.y
		# Only edges between two faces can be bevelled.
		if he.has(Vector2i(a, b)) and he.has(Vector2i(b, a)):
			bev[Vector2i(min(a, b), max(a, b))] = true
	if bev.is_empty():
		return []
	var is_bev := func(a: int, b: int) -> bool: return bev.has(Vector2i(min(a, b), max(a, b)))
	var bverts := {}
	for e in bev.keys():
		bverts[e.x] = true
		bverts[e.y] = true
	var orig_verts: Array = o.verts.duplicate()
	var new_points := {}      # vertex indices created by the bevel
	var slide := {}           # Vector2i(v, other) -> vertex index on edge v-other
	var corner_pt := {}       # Vector2i(face, v) -> vertex index replacing v in that face

	# Pass 1: new corner points for every face touching a bevelled edge at a bevelled vertex.
	for fi in o.faces.size():
		var f = o.faces[fi]
		var c: int = f.v.size()
		var n: Vector3 = o.face_normal_local(fi)
		for k in c:
			var v: int = f.v[k]
			if not bverts.has(v):
				continue
			var prev: int = f.v[(k - 1 + c) % c]
			var nxt: int = f.v[(k + 1) % c]
			var bp: bool = is_bev.call(prev, v)
			var bn: bool = is_bev.call(v, nxt)
			if not bp and not bn:
				continue
			if bp and bn:
				var p0: Vector3 = orig_verts[v]
				var d1: Vector3 = orig_verts[prev] - p0
				var d2: Vector3 = orig_verts[nxt] - p0
				var l1 := d1.length()
				var l2 := d2.length()
				d1 /= max(l1, 1e-9)
				d2 /= max(l2, 1e-9)
				var half := d1 + d2
				var pos: Vector3
				if half.length() < 1e-4:
					pos = p0 + n.cross(d2).normalized() * min(w, 0.45 * min(l1, l2))
				else:
					var cos_half := sqrt(max(0.0, (1.0 + d1.dot(d2)) * 0.5))
					var sin_half := sqrt(max(0.0, (1.0 - d1.dot(d2)) * 0.5))
					var dist: float = w / max(sin_half, 0.05)
					dist = min(dist, 0.45 * min(l1, l2) / max(cos_half, 0.05))
					pos = p0 + half.normalized() * dist
				corner_pt[Vector2i(fi, v)] = _new_vert(o, pos, new_points)
			else:
				var other := prev if bn else nxt
				var key := Vector2i(v, other)
				if not slide.has(key):
					var dir: Vector3 = orig_verts[other] - orig_verts[v]
					var length := dir.length()
					slide[key] = _new_vert(o, orig_verts[v] + dir / max(length, 1e-9) * min(w, 0.45 * length), new_points)
				corner_pt[Vector2i(fi, v)] = slide[key]

	var arcs := {}            # Vector3i(min, max, v) -> interior points from min to max
	var arc := func(a: int, b: int, v: int) -> Array:
		if segs <= 1 or a == b:
			return []
		var key := Vector3i(min(a, b), max(a, b), v)
		if not arcs.has(key):
			var pa: Vector3 = o.verts[key.x]
			var pb: Vector3 = o.verts[key.y]
			var pc: Vector3 = orig_verts[v]
			var pts := []
			for i in range(1, segs):
				var t := float(i) / segs
				pts.append(_new_vert(o, pa * (1 - t) * (1 - t) + pc * 2.0 * t * (1 - t) + pb * t * t, new_points))
			arcs[key] = pts
		var res: Array = arcs[key].duplicate()
		if a > b:
			res.reverse()
		return res

	# Pass 2: rebuild the original faces with their new corners.
	var new_faces := []
	var old_faces: Array = o.faces
	for fi in old_faces.size():
		var f = old_faces[fi]
		var c: int = f.v.size()
		var nv := []
		var nuv := []
		for k in c:
			var v: int = f.v[k]
			var prev: int = f.v[(k - 1 + c) % c]
			var nxt: int = f.v[(k + 1) % c]
			if corner_pt.has(Vector2i(fi, v)):
				var p: int = corner_pt[Vector2i(fi, v)]
				nv.append(p)
				nuv.append(_corner_uv(o, orig_verts, f, k, o.verts[p]))
				continue
			if not bverts.has(v):
				nv.append(v)
				nuv.append(f.uv[k])
				continue
			# Corner with no bevelled edge of its own, at a bevelled vertex.
			var s_prev = slide.get(Vector2i(v, prev))
			var s_next = slide.get(Vector2i(v, nxt))
			if s_prev != null and s_next != null and arcs_or_strip_meet(bev, v, prev, nxt, o, he):
				# The bevel ends here (e.g. one bevelled edge at a cube corner): skip v.
				for p in [s_prev] + arc.call(s_prev, s_next, v) + [s_next]:
					nv.append(p)
					nuv.append(_corner_uv(o, orig_verts, f, k, o.verts[p]))
				continue
			if s_prev != null:
				nv.append(s_prev)
				nuv.append(_corner_uv(o, orig_verts, f, k, o.verts[s_prev]))
			nv.append(v)
			nuv.append(f.uv[k])
			if s_next != null:
				nv.append(s_next)
				nuv.append(_corner_uv(o, orig_verts, f, k, o.verts[s_next]))
		new_faces.append(MeshObj.copy_surface(MeshObj.make_face(nv, f.c, nuv, f.t), f))

	# Bevel strips along each edge.
	var created := []
	for e in bev.keys():
		var a: int = e.x
		var b: int = e.y
		var f1: int = he[Vector2i(a, b)]
		var f2: int = he[Vector2i(b, a)]
		var a1: int = corner_pt[Vector2i(f1, a)]
		var b1: int = corner_pt[Vector2i(f1, b)]
		var a2: int = corner_pt[Vector2i(f2, a)]
		var b2: int = corner_pt[Vector2i(f2, b)]
		var side_a: Array = [a1] + arc.call(a1, a2, a) + [a2]
		var side_b: Array = [b1] + arc.call(b1, b2, b) + [b2]
		var F1: Dictionary = old_faces[f1]
		var col: Color = F1.c
		# Texture: the strip shows the band of F1's texture that the bevel cut away (from the new
		# edge out to the original edge), so it continues seamlessly from F1.
		var ka := _index_of(F1.v, a)
		var kb := _index_of(F1.v, b)
		var uva1 := _corner_uv(o, orig_verts, F1, ka, o.verts[a1])
		var uvb1 := _corner_uv(o, orig_verts, F1, kb, o.verts[b1])
		var uva0: Vector2 = F1.uv[ka]
		var uvb0: Vector2 = F1.uv[kb]
		for i in segs:
			var t0 := float(i) / segs
			var t1 := float(i + 1) / segs
			var uvs := [uvb1.lerp(uvb0, t0), uva1.lerp(uva0, t0), uva1.lerp(uva0, t1), uvb1.lerp(uvb0, t1)]
			var face = MeshObj.copy_surface(MeshObj.make_face([side_b[i], side_a[i], side_a[i + 1], side_b[i + 1]], col, uvs, F1.t), F1)
			new_faces.append(face)
			created.append(face)

	# Fill the holes left at corners where bevelled edges meet.
	var counts := {}
	for f in new_faces:
		var c: int = f.v.size()
		for k in c:
			counts[Vector2i(f.v[k], f.v[(k + 1) % c])] = true
	var hole_next := {}
	for key in counts.keys():
		if counts.has(Vector2i(key.y, key.x)):
			continue
		var involved: bool = (new_points.has(key.x) or bverts.has(key.x)) and (new_points.has(key.y) or bverts.has(key.y))
		if involved and (new_points.has(key.x) or new_points.has(key.y)):
			hole_next[key.y] = key.x        # reversed direction for the patch
	var used := {}
	for start in hole_next.keys():
		if used.has(start):
			continue
		var loop := []
		var cur: int = start
		var ok := true
		while true:
			if used.has(cur):
				ok = cur == start
				break
			used[cur] = true
			loop.append(cur)
			if not hole_next.has(cur):
				ok = false
				break
			cur = hole_next[cur]
		if ok and loop.size() >= 3:
			# The corner the patch replaces: the bevelled vertex nearest to its centre.
			var avg := Vector3.ZERO
			for vi in loop:
				avg += o.verts[vi]
			avg /= loop.size()
			var near_v: int = -1
			var best := INF
			for bv in bverts.keys():
				var dd: float = orig_verts[bv].distance_to(avg)
				if dd < best:
					best = dd
					near_v = bv
			# Source face: an original face at that corner (textured preferred) - its colour,
			# settings and texture mapping continue onto the patch.
			var src_face: Dictionary = old_faces[0]
			var src_k := 0
			var found := false
			for fi in old_faces.size():
				var kk := _index_of(old_faces[fi].v, near_v)
				if kk < 0:
					continue
				if not found or (old_faces[fi].t and not src_face.t):
					src_face = old_faces[fi]
					src_k = kk
					found = true
			var col: Color = src_face.c
			var puv := func(p: int) -> Vector2: return _corner_uv(o, orig_verts, src_face, src_k, o.verts[p])
			if loop.size() >= 6 and loop.size() % 2 == 0:
				# Rounded corner: quads around a centre point (like Blender's corner patch).
				var centre := _new_vert(o, avg.lerp(orig_verts[near_v], 0.35) if near_v >= 0 else avg, new_points)
				for i in range(0, loop.size(), 2):
					var ids := [centre, loop[(i - 1 + loop.size()) % loop.size()], loop[i], loop[(i + 1) % loop.size()]]
					var q = MeshObj.copy_surface(MeshObj.make_face(ids, col, ids.map(puv), src_face.t), src_face)
					new_faces.append(q)
					created.append(q)
				continue
			var patch = MeshObj.copy_surface(MeshObj.make_face(loop, col, loop.map(puv), src_face.t), src_face)
			new_faces.append(patch)
			created.append(patch)
	o.faces = new_faces
	o.cleanup()
	var out := []
	for f in created:
		if f in o.faces:
			out.append(f)
	return out


## Maya-style Bridge. Connects two open edge loops of `o` with new faces.
## `edge_list`: Vector2i vertex pairs (open border edges), or empty when `face_ids` is given:
## then those faces are removed and the loops they leave open are bridged.
## `segs` = divisions between the loops. Returns {"faces": [...]} or {"error": String}.
## Loops of different length are joined with a fan of triangles/quads; closed loops are
## twisted automatically to the closest alignment.
static func bridge(o, edge_list: Array, face_ids: Array, segs: int) -> Dictionary:
	segs = max(1, segs)
	var candidates := []
	if not face_ids.is_empty():
		var dead := {}
		for fi in face_ids:
			dead[fi] = true
		var removed := []
		var keep := []
		for fi in o.faces.size():
			if dead.has(fi):
				removed.append(o.faces[fi])
			else:
				keep.append(o.faces[fi])
		o.faces = keep
		for f in removed:
			var c: int = f.v.size()
			for k in c:
				candidates.append(Vector2i(f.v[k], f.v[(k + 1) % c]))
	else:
		for e in edge_list:
			candidates.append(Vector2i(e.x, e.y))
	# Directed edges that exist in the mesh: border edges appear once.
	var he := {}
	for f in o.faces:
		var c: int = f.v.size()
		for k in c:
			he[Vector2i(f.v[k], f.v[(k + 1) % c])] = f
	var next := {}
	var has_prev := {}
	var src_face = null
	for e in candidates:
		var d := Vector2i(-1, -1)
		if he.has(e) and not he.has(Vector2i(e.y, e.x)):
			d = e
		elif he.has(Vector2i(e.y, e.x)) and not he.has(e):
			d = Vector2i(e.y, e.x)
		if d.x < 0:
			continue
		if next.has(d.x) and next[d.x] != d.y:
			return {"error": "Bridge: loops branch - select two clean edge loops"}
		next[d.x] = d.y
		has_prev[d.y] = true
		if src_face == null:
			src_face = he[d]
	if next.is_empty():
		return {"error": "Bridge: select open border edges (or two faces)"}
	# Split into loops.
	var comps := []
	var seen := {}
	for v in next.keys():
		if has_prev.has(v) or seen.has(v):
			continue
		var path := [v]
		seen[v] = true
		var cur: int = v
		while next.has(cur) and not seen.has(next[cur]):
			cur = next[cur]
			seen[cur] = true
			path.append(cur)
		if next.has(cur):
			path.append(next[cur])
		comps.append({"v": path, "closed": false})
	for v in next.keys():
		if seen.has(v):
			continue
		var cyc := []
		var cur: int = v
		while not seen.has(cur):
			seen[cur] = true
			cyc.append(cur)
			if not next.has(cur):
				return {"error": "Bridge: broken loop"}
			cur = next[cur]
		comps.append({"v": cyc, "closed": true})
	if comps.size() != 2:
		return {"error": "Bridge: need exactly two loops (found %d)" % comps.size()}
	if comps[0].closed != comps[1].closed:
		return {"error": "Bridge: both selections must be loops or both open chains"}
	var closed: bool = comps[0].closed
	var A: Array = comps[0].v
	var B: Array = comps[1].v.duplicate()
	B.reverse()           # the bridge walks the second loop against its face winding
	var nA := A.size()
	var nB := B.size()
	var L: int = max(nA, nB)
	var pa := []
	for k in L:
		pa.append(int(floor(float(k) * nA / L)))
	var best_off := 0
	if closed:
		var best_cost := INF
		for off in nB:
			var cost := 0.0
			for k in L:
				var pb: int = (off + int(floor(float(k) * nB / L))) % nB
				cost += o.verts[A[pa[k]]].distance_squared_to(o.verts[B[pb]])
			if cost < best_cost:
				best_cost = cost
				best_off = off
	var pairs := []
	for k in L:
		pairs.append([A[pa[k]], B[(best_off + int(floor(float(k) * nB / L))) % nB]])
	var rings := []
	for s in segs + 1:
		var ring := []
		for k in L:
			if s == 0:
				ring.append(pairs[k][0])
			elif s == segs:
				ring.append(pairs[k][1])
			else:
				var t := float(s) / segs
				ring.append(_new_vert(o, o.verts[pairs[k][0]].lerp(o.verts[pairs[k][1]], t), {}))
		rings.append(ring)
	var made := []
	var steps: int = L if closed else L - 1
	for s in segs:
		for k in steps:
			var k2 := (k + 1) % L
			var face = MeshObj.make_face([rings[s][k2], rings[s][k], rings[s + 1][k], rings[s + 1][k2]], src_face.c)
			MeshObj.copy_surface(face, src_face)
			made.append(face)
	o.faces.append_array(made)
	o.cleanup()
	var out := []
	for f in made:
		if f in o.faces:
			out.append(f)
	if out.is_empty():
		return {"error": "Bridge: nothing to connect"}
	return {"faces": out}


## True when the face corner between edges (v-prev) and (v-nxt) is where a bevel strip ends,
## i.e. some bevelled edge at v has its two side faces sliding along exactly these two edges.
static func arcs_or_strip_meet(bev: Dictionary, v: int, prev: int, nxt: int, o, he: Dictionary) -> bool:
	var count := 0
	for e in bev.keys():
		if e.x == v or e.y == v:
			count += 1
	return count == 1


static func _index_of(vs: PackedInt32Array, v: int) -> int:
	for k in vs.size():
		if vs[k] == v:
			return k
	return -1


static func _new_vert(o, p: Vector3, set: Dictionary) -> int:
	o.verts.append(p)
	set[o.verts.size() - 1] = true
	return o.verts.size() - 1


## UV for a point inside a face near corner k, using the corner's two edges as an affine frame.
static func _corner_uv(o, orig_verts: Array, f: Dictionary, k: int, p: Vector3) -> Vector2:
	var c: int = f.v.size()
	var kp := (k - 1 + c) % c
	var kn := (k + 1) % c
	var o0: Vector3 = orig_verts[f.v[k]]
	var e1: Vector3 = orig_verts[f.v[kp]] - o0
	var e2: Vector3 = orig_verts[f.v[kn]] - o0
	var d := p - o0
	var a11 := e1.dot(e1)
	var a12 := e1.dot(e2)
	var a22 := e2.dot(e2)
	var det := a11 * a22 - a12 * a12
	if abs(det) < 1e-12:
		return f.uv[k]
	var b1 := d.dot(e1)
	var b2 := d.dot(e2)
	var al := (b1 * a22 - b2 * a12) / det
	var be := (a11 * b2 - a12 * b1) / det
	return f.uv[k] + (f.uv[kp] - f.uv[k]) * al + (f.uv[kn] - f.uv[k]) * be


## Merges neighbouring faces that are flat, share an edge with matching UVs and material,
## and form a convex polygon. Turns imported triangle soup back into quads / n-gons.
static func rebuild_polygons(o) -> int:
	var merges := 0
	var changed := true
	while changed:
		changed = false
		var edge_faces := {}
		for fi in o.faces.size():
			var f = o.faces[fi]
			var c: int = f.v.size()
			for k in c:
				var a: int = f.v[k]
				var b: int = f.v[(k + 1) % c]
				var key := Vector2i(min(a, b), max(a, b))
				if not edge_faces.has(key):
					edge_faces[key] = []
				edge_faces[key].append(fi)
		var dead := {}
		for key in edge_faces.keys():
			var lst: Array = edge_faces[key]
			if lst.size() != 2 or dead.has(lst[0]) or dead.has(lst[1]):
				continue
			var merged = _try_merge(o, lst[0], lst[1], key)
			if merged == null:
				continue
			o.faces[lst[0]] = merged
			dead[lst[1]] = true
			merges += 1
			changed = true
		if changed:
			var keep := []
			for fi in o.faces.size():
				if not dead.has(fi):
					keep.append(o.faces[fi])
			o.faces = keep
	return merges


static func _try_merge(o, ia: int, ib: int, e: Vector2i):
	var A = o.faces[ia]
	var B = o.faces[ib]
	if A.t != B.t or (not A.t and not A.c.is_equal_approx(B.c)):
		return null
	if not MeshObj.same_surface(A, B):
		return null
	var na: Vector3 = o.face_normal_local(ia)
	var nb: Vector3 = o.face_normal_local(ib)
	if na.dot(nb) < 0.9999:
		return null
	# A must contain a->b and B b->a (consistent winding).
	var ka := _edge_index(A.v, e.x, e.y)
	var a_first := e.x
	if ka < 0:
		ka = _edge_index(A.v, e.y, e.x)
		a_first = e.y
	if ka < 0:
		return null
	var b_second := e.y if a_first == e.x else e.x
	var kb := _edge_index(B.v, b_second, a_first)
	if kb < 0:
		return null
	# UVs must agree on the shared edge (otherwise it is a texture seam).
	var ca: int = A.v.size()
	var cb: int = B.v.size()
	if A.t:
		var ua0: Vector2 = A.uv[ka]
		var ua1: Vector2 = A.uv[(ka + 1) % ca]
		var ub0: Vector2 = B.uv[kb]
		var ub1: Vector2 = B.uv[(kb + 1) % cb]
		if not ua0.is_equal_approx(ub1) or not ua1.is_equal_approx(ub0):
			return null
	# Walk A starting after the shared edge, then B's remaining vertices.
	var nv := PackedInt32Array()
	var nuv := PackedVector2Array()
	for i in ca:
		var k := (ka + 1 + i) % ca
		nv.append(A.v[k])
		nuv.append(A.uv[k])
	for i in range(2, cb):
		var k := (kb + i) % cb
		nv.append(B.v[k])
		nuv.append(B.uv[k])
	# Duplicate vertex (non-manifold join) -> reject.
	var seen := {}
	for v in nv:
		if seen.has(v):
			return null
		seen[v] = true
	if not _is_convex(o, nv, na):
		return null
	var merged := {"v": nv, "uv": nuv, "c": A.c, "t": A.t, "o": A.get("o", 0), "r": A.get("r", 0)}
	MeshObj.copy_dirs(merged, A)
	return merged


static func _edge_index(vs: PackedInt32Array, a: int, b: int) -> int:
	var c := vs.size()
	for k in c:
		if vs[k] == a and vs[(k + 1) % c] == b:
			return k
	return -1


static func _is_convex(o, vs: PackedInt32Array, n: Vector3) -> bool:
	var c := vs.size()
	for k in c:
		var p0: Vector3 = o.verts[vs[k]]
		var p1: Vector3 = o.verts[vs[(k + 1) % c]]
		var p2: Vector3 = o.verts[vs[(k + 2) % c]]
		if (p1 - p0).cross(p2 - p1).dot(n) < -1e-6:
			return false
	return true


## Weld vertices closer than `dist` (local space).
static func merge_by_distance(o, dist := 0.001) -> int:
	var remap := {}
	var count := 0
	for i in o.verts.size():
		if remap.has(i):
			continue
		for j in range(i + 1, o.verts.size()):
			if not remap.has(j) and o.verts[i].distance_to(o.verts[j]) <= dist:
				remap[j] = i
				count += 1
	for f in o.faces:
		var nv := PackedInt32Array()
		for vi in f.v:
			nv.append(remap.get(vi, vi))
		f.v = nv
	o.cleanup()
	return count
