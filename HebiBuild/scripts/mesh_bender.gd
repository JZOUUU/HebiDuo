extends RefCounted
## Curves (wraps) a model around its vertical axis, like bending a wall into an arc.
## Self-contained (no other app scripts needed) so exported timelapses can use it too.
##
## The model is bent along its longest horizontal side ("along" axis). Its ends stay where they were
## and the middle bows sideways; at 360 degrees the two ends meet in a full ring.
## Long flat faces are sliced into thin strips first so even a 4-vertex wall curves smoothly,
## and the slices are taken at fixed planes so neighbouring triangles never crack apart.

const META := "unbent_mesh"
const MAX_CACHE := 256

static var _cache := {}


## Longest horizontal side of the bounds: 0 = X, 2 = Z.
static func auto_axis(bounds: AABB) -> int:
	return 0 if bounds.size.x >= bounds.size.z else 2


## The side axis the middle bows towards (the other horizontal axis).
static func side_axis(axis: int) -> int:
	return 2 if axis == 0 else 0


## Bends every mesh under `model`. `bounds` is the unbent bounds in the model's parent space
## (the space model.transform maps into). angle 0 restores the original meshes.
## `rest` is the model's resting transform (pass it when the model may be mid-animation).
static func apply(model: Node3D, bounds: AABB, angle_deg: float, axis: int, rest: Variant = null) -> void:
	var model_xf: Transform3D = rest if rest is Transform3D else model.transform
	for mi in _meshes(model):
		var orig: Mesh = mi.get_meta(META) if mi.has_meta(META) else mi.mesh
		if orig == null:
			continue
		if absf(angle_deg) < 0.01:
			mi.mesh = orig
			if mi.has_meta(META):
				mi.remove_meta(META)
			continue
		mi.set_meta(META, orig)
		var xf := model_xf * _between(model, mi)
		var key := "%d|%.2f|%d|%s|%s" % [orig.get_instance_id(), angle_deg, axis, var_to_str(bounds), var_to_str(xf)]
		var bent: Mesh = _cache.get(key)
		if bent == null:
			bent = bend_mesh(orig, xf, bounds, angle_deg, axis)
			if _cache.size() > MAX_CACHE:
				_cache.clear()
			_cache[key] = bent
		mi.mesh = bent


## Bounds of all meshes under `root` in root's parent space (root's own transform included).
static func model_bounds(root: Node3D, rest: Variant = null) -> AABB:
	var root_xf: Transform3D = rest if rest is Transform3D else root.transform
	var result := AABB()
	var first := true
	for mi in _meshes(root):
		if mi.mesh == null:
			continue
		var a: AABB = (root_xf * _between(root, mi)) * mi.mesh.get_aabb()
		result = a if first else result.merge(a)
		first = false
	return result


## Where a point of the unbent object (in object space) ends up after bending.
static func bend_point(p: Vector3, bounds: AABB, angle_deg: float, axis: int) -> Vector3:
	if absf(angle_deg) < 0.01:
		return p
	var side := side_axis(axis)
	var c := bounds.get_center()
	var length := maxf(bounds.size[axis], 0.001)
	var theta := deg_to_rad(angle_deg)
	var r := length / theta
	var sag := r * (1.0 - cos(theta * 0.5))
	var u := p[axis] - c[axis]
	var v := p[side] - c[side]
	var phi := u / r
	var out := p
	out[axis] = c[axis] + (r - v) * sin(phi)
	out[side] = c[side] + r - (r - v) * cos(phi) - sag
	return out


## How far the middle of the object moves sideways (towards -side) for a bend angle.
static func sag(bounds: AABB, angle_deg: float, axis: int) -> float:
	if absf(angle_deg) < 0.01:
		return 0.0
	var theta := deg_to_rad(angle_deg)
	return bounds.size[axis] / theta * (1.0 - cos(theta * 0.5))


static func bend_mesh(mesh: Mesh, xf: Transform3D, bounds: AABB, angle_deg: float, axis: int) -> ArrayMesh:
	var out := ArrayMesh.new()
	var side := side_axis(axis)
	var length := maxf(bounds.size[axis], 0.001)
	var segs := clampi(int(ceil(absf(angle_deg) / 6.0)), 4, 72)
	var width := length / segs
	var u0 := bounds.position[axis]
	var theta := deg_to_rad(angle_deg)
	var r := length / theta
	var sg := r * (1.0 - cos(theta * 0.5))
	var c := bounds.get_center()
	var inv := xf.affine_inverse()
	var nrm_to := xf.basis.inverse().transposed()   # mesh -> object space, for normals
	var nrm_back := xf.basis.transposed()             # object -> mesh space, for normals
	var tan_back := xf.basis.inverse()
	for s in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(s)
		if mesh.surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
			out.add_surface_from_arrays(mesh.surface_get_primitive_type(s), arr)
			out.surface_set_material(out.get_surface_count() - 1, mesh.surface_get_material(s))
			continue
		var pv: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		var has_n: bool = arr[Mesh.ARRAY_NORMAL] != null
		var has_t: bool = arr[Mesh.ARRAY_TANGENT] != null
		var has_c: bool = arr[Mesh.ARRAY_COLOR] != null
		var has_uv: bool = arr[Mesh.ARRAY_TEX_UV] != null
		var has_uv2: bool = arr[Mesh.ARRAY_TEX_UV2] != null
		var pn: PackedVector3Array = arr[Mesh.ARRAY_NORMAL] if has_n else PackedVector3Array()
		var pt: PackedFloat32Array = arr[Mesh.ARRAY_TANGENT] if has_t else PackedFloat32Array()
		var pc: PackedColorArray = arr[Mesh.ARRAY_COLOR] if has_c else PackedColorArray()
		var puv: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV] if has_uv else PackedVector2Array()
		var puv2: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV2] if has_uv2 else PackedVector2Array()
		var idx: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		if idx.is_empty():
			idx.resize(pv.size())
			for i in pv.size():
				idx[i] = i
		# Vertices in object space: [pos, normal, tangent, colour, uv, uv2]
		var verts: Array = []
		verts.resize(pv.size())
		for i in pv.size():
			var tn := Vector4(1, 0, 0, 1)
			if has_t:
				var tv := xf.basis * Vector3(pt[i * 4], pt[i * 4 + 1], pt[i * 4 + 2])
				tn = Vector4(tv.x, tv.y, tv.z, pt[i * 4 + 3])
			verts[i] = [xf * pv[i], (nrm_to * pn[i]).normalized() if has_n else Vector3.UP, tn,
				pc[i] if has_c else Color.WHITE, puv[i] if has_uv else Vector2.ZERO, puv2[i] if has_uv2 else Vector2.ZERO]
		var b := _Builder.new()
		b.axis = axis
		b.side = side
		b.c = c
		b.r = r
		b.sg = sg
		b.inv = inv
		b.nrm_back = nrm_back
		b.tan_back = tan_back
		b.has_n = has_n
		b.has_t = has_t
		b.has_c = has_c
		b.has_uv = has_uv
		b.has_uv2 = has_uv2
		for ti in range(0, idx.size() - 2, 3):
			var tri: Array = [verts[idx[ti]], verts[idx[ti + 1]], verts[idx[ti + 2]]]
			var umin := INF
			var umax := -INF
			for vx: Array in tri:
				umin = minf(umin, (vx[0] as Vector3)[axis])
				umax = maxf(umax, (vx[0] as Vector3)[axis])
			var k0 := int(floor((umin - u0) / width + 1e-4))
			var k1 := int(floor((umax - u0) / width - 1e-4))
			if k1 <= k0:
				for vx: Array in tri:
					b.emit(vx)
				continue
			for k in range(k0, k1 + 1):
				var poly := _clip(tri, axis, u0 + k * width, 1.0)
				poly = _clip(poly, axis, u0 + (k + 1) * width, -1.0)
				for f in range(1, poly.size() - 1):
					b.emit(poly[0])
					b.emit(poly[f])
					b.emit(poly[f + 1])
		if b.o_v.is_empty():
			continue
		var na := []
		na.resize(Mesh.ARRAY_MAX)
		na[Mesh.ARRAY_VERTEX] = b.o_v
		if has_n:
			na[Mesh.ARRAY_NORMAL] = b.o_n
		if has_t:
			na[Mesh.ARRAY_TANGENT] = b.o_t
		if has_c:
			na[Mesh.ARRAY_COLOR] = b.o_c
		if has_uv:
			na[Mesh.ARRAY_TEX_UV] = b.o_uv
		if has_uv2:
			na[Mesh.ARRAY_TEX_UV2] = b.o_uv2
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, na)
		var si := out.get_surface_count() - 1
		out.surface_set_material(si, mesh.surface_get_material(s))
		if mesh is ArrayMesh:
			out.surface_set_name(si, (mesh as ArrayMesh).surface_get_name(s))
	out.resource_name = mesh.resource_name
	return out


## Keeps the part of a convex polygon where dir * (p[axis] - at) >= 0 (Sutherland-Hodgman).
static func _clip(poly: Array, axis: int, at: float, dir: float) -> Array:
	var out: Array = []
	var n := poly.size()
	for i in n:
		var a: Array = poly[i]
		var b: Array = poly[(i + 1) % n]
		var da := ((a[0] as Vector3)[axis] - at) * dir
		var db := ((b[0] as Vector3)[axis] - at) * dir
		if da >= 0.0:
			out.append(a)
		if (da >= 0.0) != (db >= 0.0):
			out.append(_lerp(a, b, da / (da - db)))
	return out


static func _lerp(a: Array, b: Array, t: float) -> Array:
	return [(a[0] as Vector3).lerp(b[0], t), (a[1] as Vector3).lerp(b[1], t).normalized(), (a[2] as Vector4).lerp(b[2], t),
		(a[3] as Color).lerp(b[3], t), (a[4] as Vector2).lerp(b[4], t), (a[5] as Vector2).lerp(b[5], t)]


## Collects the bent vertices of one surface.
class _Builder:
	var axis := 0
	var side := 2
	var c := Vector3.ZERO
	var r := 1.0
	var sg := 0.0
	var inv := Transform3D.IDENTITY
	var nrm_back := Basis.IDENTITY
	var tan_back := Basis.IDENTITY
	var has_n := false
	var has_t := false
	var has_c := false
	var has_uv := false
	var has_uv2 := false
	var o_v := PackedVector3Array()
	var o_n := PackedVector3Array()
	var o_t := PackedFloat32Array()
	var o_c := PackedColorArray()
	var o_uv := PackedVector2Array()
	var o_uv2 := PackedVector2Array()

	func emit(vx: Array) -> void:
		var p: Vector3 = vx[0]
		var u := p[axis] - c[axis]
		var v := p[side] - c[side]
		var phi := u / r
		var cs := cos(phi)
		var sn := sin(phi)
		var q := p
		q[axis] = c[axis] + (r - v) * sn
		q[side] = c[side] + r - (r - v) * cs - sg
		o_v.append(inv * q)
		if has_n:
			var n: Vector3 = vx[1]
			var nn := n
			nn[axis] = n[axis] * cs - n[side] * sn
			nn[side] = n[axis] * sn + n[side] * cs
			o_n.append((nrm_back * nn).normalized())
		if has_t:
			var t4: Vector4 = vx[2]
			var t := Vector3(t4.x, t4.y, t4.z)
			var tt := t
			tt[axis] = t[axis] * cs - t[side] * sn
			tt[side] = t[axis] * sn + t[side] * cs
			tt = (tan_back * tt).normalized()
			o_t.append_array([tt.x, tt.y, tt.z, t4.w])
		if has_c:
			o_c.append(vx[3])
		if has_uv:
			o_uv.append(vx[4])
		if has_uv2:
			o_uv2.append(vx[5])


static func _meshes(root: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if root is MeshInstance3D and not root.has_meta("editor_only"):
		out.append(root as MeshInstance3D)
	for n in root.find_children("*", "MeshInstance3D", true, false):
		if not n.has_meta("editor_only"):
			out.append(n as MeshInstance3D)
	return out


static func _between(root: Node, node: Node) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var n := node
	while n != null and n != root:
		if n is Node3D:
			xf = (n as Node3D).transform * xf
		n = n.get_parent()
	return xf
