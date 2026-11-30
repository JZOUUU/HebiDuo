extends RefCounted
## Doors inside models: swing on a hinge, slide sideways or lift up (garage doors).
## Finds the door parts of a model (e.g. "doorway_1/door_4", "doorway_2_wide/double_door_4_piece_1",
## "garage_door_frame_hr_2/garage_door_hm_5") or treats a loose door panel as one whole door.
## Self-contained so exported scenes / tests can use it without the rest of the app.

const TYPES: Array[String] = ["swing", "slide", "lift"]
const OPEN_TIME := 0.75


## True for names that are a moving door / gate part (not frames, handles or doorways).
static func is_door_name(n: String) -> bool:
	n = n.to_lower()
	for bad in ["handle", "frame", "doorway", "knob", "hinge", "lock"]:
		if n.contains(bad):
			return false
	return n.contains("door") or n.contains("hatch") or (n.contains("gate") and n.contains("moving"))


static func guess_type(n: String) -> String:
	n = n.to_lower()
	if n.contains("garage") or n.contains("shutter"):
		return "lift"
	if n.contains("elevator") or n.contains("sliding") or n.contains("blast") or n.ends_with("_a") or n.ends_with("_b") \
			or (n.contains("gate") and n.contains("moving")):
		return "slide"
	return "swing"


## All the door maths happens in OBJECT space (the placed object's own space, where Y is truly up),
## not in the door's parent space: inside many models the door sits under a part that is turned on
## its side (Z-up exports), and "up" there would spin the door flat like a fan.
## `space` = the door's parent space -> object space.
static func door_space(model: Node3D, model_rest: Transform3D, node: Node3D) -> Transform3D:
	if node == model:
		return Transform3D.IDENTITY
	return model_rest * _between(model, node.get_parent())


## Door bounds in object space when closed.
static func bounds_obj(space: Transform3D, rest: Transform3D, node: Node3D) -> AABB:
	return (space * rest) * _aabb(node)


## Door parts of `model` -> {path (relative to model, "." = the whole model): config}.
## `object_name` is the model's file name (a loose door panel becomes one whole door).
static func detect(model: Node3D, object_name: String) -> Dictionary:
	var out := {}
	var model_bounds := model.transform * _aabb(model)
	for n in model.find_children("*", "MeshInstance3D", true, false):
		if n.has_meta("editor_only") or not is_door_name(String(n.name)):
			continue
		# a handle / panel inside a door that is already a door moves with it
		var inside := false
		var p := n.get_parent()
		while p != null and p != model:
			if is_door_name(String(p.name)):
				inside = true
				break
			p = p.get_parent()
		if inside:
			continue
		var path := _rel(model, n)
		var node := n as Node3D
		# reference centre = the doorway's middle (object space)
		out[path] = make_config(node.transform, node, String(n.name), model_bounds.get_center(),
			door_space(model, model.transform, node))
	var base := object_name.get_file().get_basename()
	if out.is_empty() and (is_door_name(base) or (base.to_lower().begins_with("gate") and not base.to_lower().contains("frame"))):
		out["."] = make_config(model.transform, model, base, Vector3(INF, 0, 0), Transform3D.IDENTITY)
	return out


static func make_config(rest: Transform3D, node: Node3D, name_: String, ref: Vector3, space := Transform3D.IDENTITY) -> Dictionary:
	var b := bounds_obj(space, rest, node)
	var w := width_axis(b)
	var o := (space * rest).origin
	var side := -1.0
	var dmin := absf(o[w] - b.position[w])
	var dmax := absf(b.end[w] - o[w])
	if minf(dmin, dmax) < b.size[w] * 0.2:
		side = -1.0 if dmin <= dmax else 1.0   # the model's pivot sits on the hinge
	elif ref.x != INF:
		var c := b.get_center()[w]
		if c > ref[w] + 0.05:
			side = 1.0                           # right-hand leaf of a pair: hinge on the outer (right) edge
	# v2 = hinge worked out in object space (older saves were in the door's parent space)
	return {"type": guess_type(name_), "hinge": side, "angle": 100.0, "dir": 1.0, "open": false, "time": OPEN_TIME, "v": 2}


## The longer horizontal side of the door (0 = X, 2 = Z).
static func width_axis(b: AABB) -> int:
	return 0 if b.size.x >= b.size.z else 2


## The door's movement at open amount t, in object space (applied on top of the closed pose).
static func motion(b: AABB, cfg: Dictionary, t: float) -> Transform3D:
	if t <= 0.0001:
		return Transform3D.IDENTITY
	var w := width_axis(b)
	var side := float(cfg.get("hinge", -1.0))
	match String(cfg.get("type", "swing")):
		"slide":
			var off := Vector3.ZERO
			off[w] = side * b.size[w] * 0.95 * t
			return Transform3D(Basis.IDENTITY, off)
		"lift":
			return Transform3D(Basis.IDENTITY, Vector3.UP * b.size.y * 0.92 * t)
		_:
			var pivot := hinge_point(b, cfg)
			var a := deg_to_rad(float(cfg.get("angle", 100.0))) * t * float(cfg.get("dir", 1.0)) * -side
			var rot := Basis(Vector3.UP, a)  # a real upright hinge
			return Transform3D(rot, pivot - rot * pivot)


## Door transform in its parent's space at open amount t (0 = closed, 1 = open).
## `rest` = closed transform (parent space), `b` = closed bounds in OBJECT space,
## `space` = parent space -> object space (see door_space).
static func pose(rest: Transform3D, b: AABB, cfg: Dictionary, t: float, space := Transform3D.IDENTITY) -> Transform3D:
	if t <= 0.0001:
		return rest
	return space.affine_inverse() * motion(b, cfg, t) * space * rest


## The thin horizontal side (thickness) axis.
static func thick_axis(b: AABB) -> int:
	return 2 if width_axis(b) == 0 else 0


## Where the door swings from (parent space, at mid height). Default: the hinge edge, in the
## middle of the door's thickness. A hinge you placed with the gizmo is stored as fractions of the
## closed door's size: pivot_u along the width (0 = one edge, 1 = the other), pivot_v across it.
static func hinge_point(b: AABB, cfg: Dictionary) -> Vector3:
	var w := width_axis(b)
	var t := thick_axis(b)
	var p := b.get_center()
	if cfg.has("pivot_u"):
		p[w] = b.position[w] + b.size[w] * float(cfg.pivot_u)
		p[t] = b.position[t] + b.size[t] * float(cfg.get("pivot_v", 0.5))
	else:
		p[w] = b.position[w] if float(cfg.get("hinge", -1.0)) < 0.0 else b.end[w]
	return p


## Bounds of a node's meshes in the node's own space.
static func _aabb(root: Node) -> AABB:
	var result := AABB()
	var first := true
	var stack: Array = [[root, Transform3D.IDENTITY]]
	while not stack.is_empty():
		var item: Array = stack.pop_back()
		var n: Node = item[0]
		var xf: Transform3D = item[1]
		if n is MeshInstance3D and (n as MeshInstance3D).mesh != null and not n.has_meta("editor_only"):
			var a: AABB = xf * (n as MeshInstance3D).mesh.get_aabb()
			result = a if first else result.merge(a)
			first = false
		for c in n.get_children():
			if c is Node3D:
				stack.append([c, xf * (c as Node3D).transform])
	return result


static func _rel(root: Node, node: Node) -> String:
	var parts: PackedStringArray = []
	var n := node
	while n != null and n != root:
		parts.insert(0, String(n.name))
		n = n.get_parent()
	return "." if parts.is_empty() else "/".join(parts)


static func _between(root: Node, node: Node) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var n := node
	while n != null and n != root:
		if n is Node3D:
			xf = (n as Node3D).transform * xf
		n = n.get_parent()
	return xf


## Builds "open" / "close" animations for exported scenes (keys follow the hinge arc).
## `node_path` is the door node path relative to the AnimationPlayer's root.
static func add_animations(lib: AnimationLibrary, suffix: String, node_path: String, rest: Transform3D, b: AABB, cfg: Dictionary, space := Transform3D.IDENTITY) -> void:
	var dur := float(cfg.get("time", OPEN_TIME))
	for which in ["open", "close"]:
		var anim := Animation.new()
		anim.length = dur
		var tp := anim.add_track(Animation.TYPE_POSITION_3D)
		var tr := anim.add_track(Animation.TYPE_ROTATION_3D)
		anim.track_set_path(tp, NodePath(node_path))
		anim.track_set_path(tr, NodePath(node_path))
		var steps := 12
		for k in steps + 1:
			var f := float(k) / steps
			var t := f if which == "open" else 1.0 - f
			t = ease(t, -2.0)  # smooth in / out
			var xf := pose(rest, b, cfg, t, space)
			anim.position_track_insert_key(tp, f * dur, xf.origin)
			anim.rotation_track_insert_key(tr, f * dur, xf.basis.get_rotation_quaternion())
		lib.add_animation(which + suffix, anim)
