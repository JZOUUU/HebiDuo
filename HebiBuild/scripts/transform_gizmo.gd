class_name TransformGizmo
extends MeshInstance3D
## Move / rotate / scale / curve handles drawn on top of the selected object.
## Handles: 0 = X, 1 = Y, 2 = Z, 3 = centre (move on ground plane / uniform scale), 4 = curve handle,
## 5 = door hinge (where a door swings from).

enum Mode { MOVE, ROTATE, SCALE, BEND, HINGE }

const BEND_HANDLE := 4
const HINGE_HANDLE := 5
const BEND_COLOR := Color(0.72, 0.45, 1.0)
const HINGE_COLOR := Color(0.45, 1.0, 0.55)
const MeshBender := preload("res://scripts/mesh_bender.gd")
const DoorSystem := preload("res://scripts/door_system.gd")

## Hinge mode: which door of the target object (path inside its model) the gizmo edits.
var door_path := ""
## Door settings when the hinge drag started.
var start_door := {}
var _hinge_plane_y := 0.0

## Bend angle (degrees) when the current curve drag started.
var start_bend := 0.0
var _bend_plane_y := 0.0

const AXIS_COLORS: Array[Color] = [Color(0.95, 0.3, 0.3), Color(0.4, 0.9, 0.35), Color(0.35, 0.55, 1.0), Color(0.95, 0.95, 0.95)]
const HOVER_COLOR := Color(1.0, 0.85, 0.2)
const RING_SEGMENTS := 48

var mode := Mode.MOVE
var target: Node3D
var camera: Camera3D
var hover := -1
var dragging := false
var drag_handle := -1
var start_xform := Transform3D.IDENTITY

var _im := ImmediateMesh.new()
var _mat := StandardMaterial3D.new()
var _size := 1.0
var _drag_t0 := 0.0
var _drag_p0 := Vector3.ZERO
var _drag_m0 := Vector2.ZERO
var _drag_v0 := Vector3.ZERO


func _ready() -> void:
	mesh = _im
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.vertex_color_use_as_albedo = true
	_mat.vertex_color_is_srgb = true  # keep the axis colours saturated
	_mat.no_depth_test = true
	_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.render_priority = 10
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	extra_cull_margin = 16384.0


func is_active() -> bool:
	return target != null and is_instance_valid(target) and target.is_inside_tree()


# --- geometry ---------------------------------------------------------------------

func _origin() -> Vector3:
	return target.global_position


func _axis(i: int) -> Vector3:
	if mode == Mode.SCALE:
		return target.global_transform.basis.orthonormalized()[i]
	return [Vector3.RIGHT, Vector3.UP, Vector3.BACK][i]


func _update_size() -> void:
	var d := camera.global_position.distance_to(_origin())
	_size = d * tan(deg_to_rad(camera.fov) * 0.5) * 0.28


func _px_tolerance() -> float:
	return 12.0 * maxf(1.0, get_viewport().get_visible_rect().size.y / 1080.0)


# --- drawing ----------------------------------------------------------------------

func redraw() -> void:
	_im.clear_surfaces()
	if not is_active() or camera == null:
		return
	_update_size()
	var o := _origin()
	if mode == Mode.BEND:
		_draw_bend()
		return
	if mode == Mode.HINGE:
		_draw_hinge()
		return
	_im.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _mat)
	var w := _size * 0.018
	for i in 3:
		var col := HOVER_COLOR if (hover == i or drag_handle == i) else AXIS_COLORS[i]
		var a := _axis(i)
		match mode:
			Mode.MOVE:
				var tip := o + a * _size
				_seg(o + a * _size * 0.12, tip, col, w)
				_cone(tip, a, _size * 0.22, _size * 0.07, col)
			Mode.SCALE:
				var tip := o + a * _size
				_seg(o + a * _size * 0.12, tip, col, w)
				_cube(tip, _size * 0.06, col)
			Mode.ROTATE:
				var pts := _ring_points(i)
				for k in pts.size():
					_seg(pts[k], pts[(k + 1) % pts.size()], col, w)
	if mode != Mode.ROTATE:
		var ccol := HOVER_COLOR if (hover == 3 or drag_handle == 3) else AXIS_COLORS[3]
		_cube(o, _size * 0.07, ccol)
	_im.surface_end()


## Curve gizmo: the wall's centre line (as it is bent now) and a handle you pull sideways.
func _draw_bend() -> void:
	var po := target as PlacedObject
	if po == null or not po.can_bend():
		return
	_im.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _mat)
	var xf := po.global_transform
	var fb := po.flat_bounds
	var ax := po.bend_axis
	var c := fb.get_center()
	var w := _size * 0.014
	var col := HOVER_COLOR if (hover == BEND_HANDLE or drag_handle == BEND_HANDLE) else BEND_COLOR
	# centre line, sampled along the length
	var prev := Vector3.ZERO
	for k in 33:
		var p := c
		p[ax] = fb.position[ax] + fb.size[ax] * k / 32.0
		var wp := xf * MeshBender.bend_point(p, fb, po.bend, ax)
		if k > 0:
			_seg(prev, wp, Color(col, 0.8), w)
		prev = wp
	# middle of the (bent) wall -> handle
	var mid := xf * MeshBender.bend_point(c, fb, po.bend, ax)
	var h := bend_handle_pos()
	_seg(mid, h, Color(col, 0.6), w * 0.7)
	_cube(h, _size * 0.08, col)
	# little end ticks so you can see where the wall ends sit
	for e in [-0.5, 0.5]:
		var p := c
		p[ax] = c[ax] + fb.size[ax] * e
		var ep := xf * MeshBender.bend_point(p, fb, po.bend, ax)
		_cube(ep, _size * 0.035, Color(col, 0.8))
	_im.surface_end()


## Door hinge gizmo: a green post where the door swings from, the door's open position as an
## outline and the arc its far edge sweeps through.
func _hinge_ok() -> bool:
	var po := target as PlacedObject
	return po != null and po.doors.has(door_path) and po.part_node(door_path) != null


## Door maths happen in the object's own space (Y is truly up); this maps that space to the world.
func _door_space() -> Transform3D:
	return (target as PlacedObject).global_transform


func hinge_handle_pos() -> Vector3:
	var po := target as PlacedObject
	return _door_space() * DoorSystem.hinge_point(po.door_bounds(door_path), po.doors[door_path])


func _draw_hinge() -> void:
	if not _hinge_ok():
		return
	var po := target as PlacedObject
	var cfg: Dictionary = po.doors[door_path]
	var n := po.part_node(door_path)
	var space := _door_space()
	var b := po.door_bounds(door_path)
	var closed := po.door_space(door_path) * po.part_rest(door_path)  # node -> object space, closed
	var local := DoorSystem._aabb(n)
	var col := HOVER_COLOR if (hover == HINGE_HANDLE or drag_handle == HINGE_HANDLE) else HINGE_COLOR
	var w := _size * 0.014
	_im.surface_begin(Mesh.PRIMITIVE_TRIANGLES, _mat)
	# hinge post, full door height
	var hp := DoorSystem.hinge_point(b, cfg)
	var bottom := hp
	bottom.y = b.position.y
	var top := hp
	top.y = b.end.y
	_seg(space * bottom, space * top, col, w * 1.6)
	# closed (faint) and open (bright) outlines
	if String(cfg.get("type", "swing")) == "swing":
		for k in [[0.0, Color(1, 1, 1, 0.25)], [1.0, Color(col, 0.85)]]:
			var xf: Transform3D = space * DoorSystem.motion(b, cfg, k[0]) * closed
			var c: Array[Vector3] = []
			for i in 8:
				c.append(xf * local.get_endpoint(i))
			for e in Util.BOX_EDGES:
				_seg(c[e[0]], c[e[1]], k[1], w * 0.6)
		# the arc the far edge travels (at mid height)
		var far := b.get_center()
		var wa := DoorSystem.width_axis(b)
		far[wa] = b.end[wa] if hp[wa] - b.position[wa] < b.size[wa] * 0.5 else b.position[wa]
		var prev := Vector3.ZERO
		for i in 25:
			var p := space * (DoorSystem.motion(b, cfg, float(i) / 24.0) * far)
			if i > 0:
				_seg(prev, p, Color(col, 0.7), w * 0.7)
			prev = p
	_cube(space * hp, _size * 0.08, col)
	_im.surface_end()


## New door settings while dragging the hinge: pivot_u / pivot_v (fractions of the closed door's size),
## snapping to the edges and the middle unless `snap` is false.
func drag_hinge(mouse: Vector2, snap: bool) -> Dictionary:
	var po := target as PlacedObject
	var cfg: Dictionary = start_door.duplicate()
	var hit: Variant = Plane(Vector3.UP, _hinge_plane_y).intersects_ray(camera.project_ray_origin(mouse), camera.project_ray_normal(mouse))
	if hit == null:
		return cfg
	var b := po.door_bounds(door_path)
	var p := _door_space().affine_inverse() * (hit as Vector3)
	var wa := DoorSystem.width_axis(b)
	var ta := DoorSystem.thick_axis(b)
	var u := (p[wa] - b.position[wa]) / maxf(b.size[wa], 0.001)
	var v := (p[ta] - b.position[ta]) / maxf(b.size[ta], 0.001)
	if snap:
		for s in [0.0, 0.5, 1.0]:
			if absf(u - s) < 0.08:
				u = s
		for s in [0.0, 0.5, 1.0]:
			if absf((v - s) * b.size[ta]) < 0.06:
				v = s
	u = clampf(u, -0.25, 1.25)
	var reach := 0.6 / maxf(b.size[ta], 0.001)   # up to 60 cm in front of / behind the door
	v = clampf(v, -reach, 1.0 + reach)
	cfg["pivot_u"] = snappedf(u, 0.001)
	cfg["pivot_v"] = snappedf(v, 0.001)
	cfg["hinge"] = -1.0 if u < 0.5 else 1.0   # keeps "open" swinging away from the hinge
	return cfg


## World position of the curve handle: the wall's middle, pushed sideways in proportion to the bend.
func bend_handle_pos() -> Vector3:
	var po := target as PlacedObject
	var fb := po.flat_bounds
	var c := fb.get_center()
	var side := MeshBender.side_axis(po.bend_axis)
	c[side] -= deg_to_rad(po.bend) * fb.size[po.bend_axis] / 8.0
	return po.global_transform * c


## New bend angle (degrees) for the mouse position while dragging the curve handle.
func drag_bend(mouse: Vector2, snap: bool, step_deg: float) -> float:
	var po := target as PlacedObject
	var fb := po.flat_bounds
	var hit: Variant = Plane(Vector3.UP, _bend_plane_y).intersects_ray(camera.project_ray_origin(mouse), camera.project_ray_normal(mouse))
	if hit == null:
		return po.bend
	var local := po.global_transform.affine_inverse() * (hit as Vector3)
	var side := MeshBender.side_axis(po.bend_axis)
	var d := -(local[side] - fb.get_center()[side])
	var deg := rad_to_deg(8.0 * d / maxf(fb.size[po.bend_axis], 0.001))
	if snap:
		deg = snappedf(deg, step_deg)
	return clampf(deg, -360.0, 360.0)


func _ring_points(i: int) -> PackedVector3Array:
	var a := _axis(i)
	var u := a.cross(Vector3.UP if absf(a.y) < 0.9 else Vector3.RIGHT).normalized()
	var v := a.cross(u).normalized()
	var r := _size * 0.85
	var pts := PackedVector3Array()
	for k in RING_SEGMENTS:
		var t := TAU * k / RING_SEGMENTS
		pts.append(_origin() + (u * cos(t) + v * sin(t)) * r)
	return pts


func _tri(a: Vector3, b: Vector3, c: Vector3, col: Color) -> void:
	for p in [a, b, c]:
		_im.surface_set_color(col)
		_im.surface_add_vertex(p)


## Thick line: a camera-facing quad.
func _seg(a: Vector3, b: Vector3, col: Color, w: float) -> void:
	var view := (camera.global_position - (a + b) * 0.5).normalized()
	var side := (b - a).cross(view).normalized() * w
	_tri(a - side, a + side, b + side, col)
	_tri(a - side, b + side, b - side, col)


func _cone(tip: Vector3, dir: Vector3, length: float, radius: float, col: Color) -> void:
	var base := tip - dir * length
	var u := dir.cross(Vector3.UP if absf(dir.y) < 0.9 else Vector3.RIGHT).normalized()
	var v := dir.cross(u).normalized()
	var n := 12
	for k in n:
		var t0 := TAU * k / n
		var t1 := TAU * (k + 1) / n
		var p0 := base + (u * cos(t0) + v * sin(t0)) * radius
		var p1 := base + (u * cos(t1) + v * sin(t1)) * radius
		_tri(tip, p0, p1, col)
		_tri(base, p1, p0, col.darkened(0.3))


func _cube(c: Vector3, h: float, col: Color) -> void:
	var b := target.global_transform.basis.orthonormalized() if mode == Mode.SCALE else Basis.IDENTITY
	var x := b.x * h
	var y := b.y * h
	var z := b.z * h
	var faces := [[x, y, z], [-x, z, y], [y, z, x], [-y, x, z], [z, x, y], [-z, y, x]]
	for f in faces:
		var n: Vector3 = f[0]
		var s: Vector3 = f[1]
		var t: Vector3 = f[2]
		var shade := col.darkened(0.25 * (1.0 - absf(n.normalized().y)))
		_tri(c + n - s - t, c + n + s - t, c + n + s + t, shade)
		_tri(c + n - s - t, c + n + s + t, c + n - s + t, shade)


# --- hit testing ------------------------------------------------------------------

## Returns the handle under the mouse, or -1.
func hit_test(mouse: Vector2) -> int:
	if not is_active() or camera == null or camera.is_position_behind(_origin()):
		return -1
	_update_size()
	var tol := _px_tolerance()
	var o := _origin()
	if mode == Mode.HINGE:
		if not _hinge_ok():
			return -1
		var hh := hinge_handle_pos()
		if camera.is_position_behind(hh):
			return -1
		return HINGE_HANDLE if mouse.distance_to(camera.unproject_position(hh)) < tol * 1.6 else -1
	if mode == Mode.BEND:
		var po := target as PlacedObject
		if po == null or not po.can_bend():
			return -1
		var h := bend_handle_pos()
		if camera.is_position_behind(h):
			return -1
		return BEND_HANDLE if mouse.distance_to(camera.unproject_position(h)) < tol * 1.5 else -1
	if mode != Mode.ROTATE and mouse.distance_to(camera.unproject_position(o)) < tol * 1.2:
		return 3
	var best := -1
	var best_d := tol
	for i in 3:
		var d := INF
		if mode == Mode.ROTATE:
			var pts := _ring_points(i)
			for k in pts.size():
				d = minf(d, _dist_to_seg(mouse, pts[k], pts[(k + 1) % pts.size()]))
		else:
			d = _dist_to_seg(mouse, o + _axis(i) * _size * 0.12, o + _axis(i) * _size * 1.1)
		if d < best_d:
			best_d = d
			best = i
	return best


func _dist_to_seg(m: Vector2, a3: Vector3, b3: Vector3) -> float:
	if camera.is_position_behind(a3) or camera.is_position_behind(b3):
		return INF
	var a := camera.unproject_position(a3)
	var b := camera.unproject_position(b3)
	var ab := b - a
	var t := clampf((m - a).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.0, 1.0)
	return m.distance_to(a + ab * t)


# --- dragging ---------------------------------------------------------------------

func begin_drag(handle: int, mouse: Vector2) -> void:
	dragging = true
	drag_handle = handle
	start_xform = target.global_transform  # world space, so parts inside a model work too
	_drag_m0 = mouse
	var o := _origin()
	if mode == Mode.BEND:
		start_bend = (target as PlacedObject).bend
		_bend_plane_y = bend_handle_pos().y
		return
	if mode == Mode.HINGE:
		start_door = ((target as PlacedObject).doors[door_path] as Dictionary).duplicate()
		_hinge_plane_y = hinge_handle_pos().y
		return
	match mode:
		Mode.MOVE:
			if handle == 3:
				_drag_p0 = _ray_plane(mouse, Plane(Vector3.UP, o.y), o)
			else:
				_drag_t0 = _axis_param(mouse, o, _axis(handle))
		Mode.ROTATE:
			_drag_v0 = _ray_plane(mouse, Plane(_axis(handle), o), o) - o


## Returns the new (world) transform for the target while dragging.
func drag(mouse: Vector2, snap: bool, grid: float, rot_step_deg: float) -> Transform3D:
	var xf := start_xform
	var o := start_xform.origin
	match mode:
		Mode.MOVE:
			if drag_handle == 3:
				var d := _ray_plane(mouse, Plane(Vector3.UP, o.y), o) - _drag_p0
				d.y = 0.0
				if snap:
					d = Vector3(snappedf(o.x + d.x, grid) - o.x, 0.0, snappedf(o.z + d.z, grid) - o.z)
				xf.origin = o + d
			else:
				var a := _axis(drag_handle)
				var delta := _axis_param(mouse, o, a) - _drag_t0
				if snap:
					var along := o.dot(a)
					delta = snappedf(along + delta, grid) - along
				xf.origin = o + a * delta
		Mode.ROTATE:
			var a := _axis(drag_handle)
			var cam_dir := camera.project_ray_normal(mouse)
			var angle := 0.0
			if absf(cam_dir.dot(a)) < 0.12:
				angle = (mouse.x - _drag_m0.x) * 0.01  # ring seen edge-on: use horizontal mouse motion
			else:
				var v := _ray_plane(mouse, Plane(a, o), o) - o
				angle = _drag_v0.signed_angle_to(v, a)
			if snap:
				angle = snappedf(angle, deg_to_rad(rot_step_deg))
			xf.basis = Basis(a, angle) * start_xform.basis
		Mode.SCALE:
			var f := 1.0
			if drag_handle == 3:
				f = 1.0 + ((mouse.x - _drag_m0.x) - (mouse.y - _drag_m0.y)) / 200.0
			else:
				var a := _axis(drag_handle)
				var s0 := camera.unproject_position(o)
				var s1 := camera.unproject_position(o + a * _size)
				var dir := s1 - s0
				f = 1.0 + (mouse - _drag_m0).dot(dir.normalized()) / maxf(dir.length(), 1.0)
			f = maxf(f, 0.02)
			if snap:
				f = maxf(snappedf(f, 0.1), 0.1)
			var sv := Vector3.ONE * f if drag_handle == 3 else Vector3.ONE
			if drag_handle != 3:
				sv[drag_handle] = f
			xf.basis = start_xform.basis * Basis.from_scale(sv)
	return xf


func end_drag() -> void:
	dragging = false
	drag_handle = -1


func _ray_plane(mouse: Vector2, plane: Plane, fallback: Vector3) -> Vector3:
	var hit: Variant = plane.intersects_ray(camera.project_ray_origin(mouse), camera.project_ray_normal(mouse))
	return fallback if hit == null else (hit as Vector3)


## Parameter along the axis line (origin o, direction a) closest to the mouse ray.
func _axis_param(mouse: Vector2, o: Vector3, a: Vector3) -> float:
	var ro := camera.project_ray_origin(mouse)
	var rd := camera.project_ray_normal(mouse)
	var w := o - ro
	var b := a.dot(rd)
	var denom := 1.0 - b * b
	if denom < 1e-5:
		return 0.0
	return (b * rd.dot(w) - a.dot(w)) / denom
