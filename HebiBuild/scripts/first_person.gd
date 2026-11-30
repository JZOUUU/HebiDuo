class_name FirstPersonController
extends CharacterBody3D
## Minecraft-creative style first-person camera: fly (default) or walk with gravity, collides with the level.
## WASD move, Space up / jump, Shift down (flying) or crouch (walking), Ctrl sprint, N no-clip.
## Sized for PSX doorways (~0.8 m wide, 2 m tall), steps over thresholds, and door panels don't block it.

## PSX doorways in these packs can be as small as 0.45 m wide and 1.65 m tall.
const RADIUS := 0.16
const STAND_HEIGHT := 1.6
const CROUCH_HEIGHT := 1.1
const STAND_EYE := 1.5
const CROUCH_EYE := 0.95
const STEP_HEIGHT := 0.35
const GRAVITY := 22.0
const JUMP := 7.0
## For callers that need the standing eye height.
const EYE := STAND_EYE

var camera: Camera3D
var yaw := 0.0
var pitch := 0.0
var flying := true
var noclip := false
var crouching := false
var active := false
var walk_speed := 4.5
var fly_speed := 8.0
var mouse_sensitivity := 0.0025
var _shape: CollisionShape3D
var _capsule: CapsuleShape3D
var _excepted: Array[PhysicsBody3D] = []
var _auto_crouch := false
## After ducking automatically, stay down a moment (no bobbing up and down while squeezing through).
var _crouch_hold := 0.0
const CROUCH_HOLD := 0.45
## On-screen joystick / buttons (phone): x = strafe, y = forward(-) / back(+); up: +1 up / jump, -1 down.
var touch_move := Vector2.ZERO
var touch_up := 0.0


func _ready() -> void:
	collision_layer = 0          # nothing hits the player (raycasts, placement ignore it)
	collision_mask = 1 | 2       # ground / terrain + placed models
	floor_snap_length = STEP_HEIGHT + 0.05
	floor_max_angle = deg_to_rad(50.0)
	_capsule = CapsuleShape3D.new()
	_capsule.radius = RADIUS
	_shape = CollisionShape3D.new()
	_shape.shape = _capsule
	add_child(_shape)
	camera = Camera3D.new()
	camera.fov = 75.0
	camera.near = 0.03
	camera.far = 3000.0
	add_child(camera)
	_set_height(STAND_HEIGHT, STAND_EYE)
	set_physics_process(false)


func _set_height(h: float, eye: float) -> void:
	_capsule.height = h
	_shape.position.y = h * 0.5
	camera.position.y = eye


## Starts first person where the given camera is, looking the same way.
func activate(from: Transform3D) -> void:
	global_position = from.origin - Vector3(0, STAND_EYE, 0)
	var fwd := -from.basis.z
	yaw = atan2(-fwd.x, -fwd.z)
	pitch = clampf(asin(clampf(fwd.y, -1.0, 1.0)), -1.5, 1.5)
	_apply_look()
	velocity = Vector3.ZERO
	crouching = false
	_set_height(STAND_HEIGHT, STAND_EYE)
	camera.current = true
	active = true
	set_physics_process(true)


func deactivate() -> void:
	active = false
	set_physics_process(false)


func look(rel: Vector2) -> void:
	yaw -= rel.x * mouse_sensitivity
	pitch = clampf(pitch - rel.y * mouse_sensitivity, -1.55, 1.55)
	_apply_look()


func _apply_look() -> void:
	rotation = Vector3(0, yaw, 0)
	camera.rotation = Vector3(pitch, 0, 0)


func toggle_flying() -> void:
	flying = not flying
	velocity.y = 0.0


## Door panels (and gates) let the player through, like automatic doors. Door frames / doorways stay solid.
func set_passable_bodies(bodies: Array[PhysicsBody3D]) -> void:
	for b in _excepted:
		if is_instance_valid(b):
			remove_collision_exception_with(b)
	_excepted.clear()
	for b in bodies:
		if is_instance_valid(b):
			add_collision_exception_with(b)
			_excepted.append(b)


static func is_door_panel(model_name: String) -> bool:
	var n := model_name.to_lower()
	return (n.contains("door") or n.contains("gate")) and not (n.contains("doorway") or n.contains("frame"))


## Point the camera is looking at from, and its forward direction.
func eye_forward() -> Vector3:
	return -camera.global_transform.basis.z


func _physics_process(delta: float) -> void:
	if not active:
		return
	var f := get_viewport().gui_get_focus_owner()
	var typing := f is LineEdit or f is TextEdit
	var input := Vector2.ZERO
	var up := 0.0
	var sprint := false
	var shift := false
	if not typing:
		if Input.is_key_pressed(KEY_W): input.y -= 1
		if Input.is_key_pressed(KEY_S): input.y += 1
		if Input.is_key_pressed(KEY_A): input.x -= 1
		if Input.is_key_pressed(KEY_D): input.x += 1
		if Input.is_key_pressed(KEY_SPACE): up += 1
		shift = Input.is_key_pressed(KEY_SHIFT)
		sprint = Input.is_key_pressed(KEY_CTRL)
	input += touch_move
	if touch_up > 0.0:
		up += 1.0
	elif touch_up < 0.0:
		shift = true
	# Manual crouch = Shift while walking. When not held, this stands up as soon as there is headroom
	# (so an automatic duck under a low lintel ends by itself once through) - but not straight away.
	_crouch_hold = maxf(0.0, _crouch_hold - delta)
	_update_crouch(shift and not flying and not noclip)
	var dir := Basis(Vector3.UP, yaw) * Vector3(input.x, 0, input.y)
	if dir.length() > 1.0:
		dir = dir.normalized()
	if flying or noclip:
		var spd := fly_speed * (2.5 if sprint else 1.0)
		var vert := up - (1.0 if shift else 0.0)
		var target := dir * spd + Vector3(0, vert * spd, 0)
		velocity = velocity.lerp(target, 1.0 - exp(-delta * 10.0))
	else:
		var spd := walk_speed * (0.45 if crouching else (1.8 if sprint else 1.0))
		var h := Vector3(velocity.x, 0, velocity.z).lerp(dir * spd, 1.0 - exp(-delta * 12.0))
		velocity.x = h.x
		velocity.z = h.z
		if is_on_floor():
			velocity.y = JUMP if up > 0.0 and not crouching else -0.5
		else:
			velocity.y -= GRAVITY * delta
	if noclip:
		global_position += velocity * delta
	else:
		_step_up(delta)
		_try_auto_crouch(delta)
		_door_assist(delta)
		move_and_slide()
	if global_position.y < -300.0:  # fell out of the world
		global_position.y = 20.0
		velocity = Vector3.ZERO


## Climbs thresholds / small steps (up to STEP_HEIGHT) instead of getting stuck on them.
func _step_up(delta: float) -> void:
	var motion := Vector3(velocity.x, 0, velocity.z) * delta
	if motion.length() < 0.0005:
		return
	if not flying and not is_on_floor():
		return
	var xf := global_transform
	if not test_move(xf, motion):
		return  # nothing in the way
	var lift := Vector3(0, STEP_HEIGHT, 0)
	if test_move(xf, lift):
		return  # no headroom
	var raised := xf.translated(lift)
	if test_move(raised, motion):
		return  # a wall, not a step
	global_position += lift
	# Settle back down onto the step so we don't hop.
	var down := move_and_collide(Vector3(0, -STEP_HEIGHT, 0), true)
	if down != null:
		global_position.y -= maxf(down.get_travel().length() - 0.01, 0.0)


## True only when we walk (nearly) head-on into something. Brushing along a wall at an angle is
## normal sliding and must not trigger the doorway helpers (that made the view bob up and down).
func _head_on(motion: Vector3) -> bool:
	var c := move_and_collide(motion, true)
	if c == null:
		return false
	var n := c.get_normal()
	if absf(n.y) > 0.7:
		return false  # floor / ceiling, not a wall
	n.y = 0.0
	return n.normalized().dot(-motion.normalized()) > 0.8


## Walking into the edge of a doorway? Slide sideways a little (up to 25 cm) if that lines up with the opening.
func _door_assist(delta: float) -> void:
	var motion := Vector3(velocity.x, 0, velocity.z) * delta
	if motion.length() < 0.0005 or not test_move(global_transform, motion) or not _head_on(motion):
		return
	if _find_side_gap(motion):
		return
	if not crouching:
		# Narrow AND low (e.g. 0.45 x 1.65 m hatch-doors): try lining up while ducking.
		_set_height(CROUCH_HEIGHT, CROUCH_EYE)
		if _find_side_gap(motion):
			crouching = true
			_auto_crouch = true
			_crouch_hold = CROUCH_HOLD
		else:
			_set_height(STAND_HEIGHT, STAND_EYE)


func _find_side_gap(motion: Vector3) -> bool:
	var side := motion.normalized().cross(Vector3.UP)
	var xf := global_transform
	var off := 0.01
	while off <= 0.25:
		for s in [1.0, -1.0]:
			var shift: Vector3 = side * off * s
			if not test_move(xf, shift) and not test_move(xf.translated(shift), motion):
				# Ease towards the gap rather than teleporting.
				global_position += shift.limit_length(maxf(motion.length() * 1.5, 0.02))
				return true
		off += 0.01
	return false


## Low lintel in the way? Duck automatically if the crouched body would fit; stand again when clear.
func _try_auto_crouch(delta: float) -> void:
	var motion := Vector3(velocity.x, 0, velocity.z) * delta
	if crouching or motion.length() < 0.0005 or not test_move(global_transform, motion) or not _head_on(motion):
		return
	# Only duck for something overhead: blocked at head height but clear lower down (a low lintel),
	# not for a door handle or a bump at chest height.
	if not _overhead_only(motion):
		return
	_set_height(CROUCH_HEIGHT, CROUCH_EYE)
	if test_move(global_transform, motion):
		_set_height(STAND_HEIGHT, STAND_EYE)  # still blocked: it's a wall, not a low gap
		return
	crouching = true
	_auto_crouch = true
	_crouch_hold = CROUCH_HOLD


## Is the thing in front only above crouch height? (a ray at knee and chest height passes, one at head height hits)
func _overhead_only(motion: Vector3) -> bool:
	var space := get_world_3d().direct_space_state
	var fwd := motion.normalized() * (RADIUS + 0.35)
	var ex: Array[RID] = [get_rid()]
	for b in _excepted:
		if is_instance_valid(b):
			ex.append(b.get_rid())
	for h in [0.3, CROUCH_HEIGHT - 0.1]:
		var q := PhysicsRayQueryParameters3D.create(global_position + Vector3(0, h, 0), global_position + Vector3(0, h, 0) + fwd, collision_mask, ex)
		if not space.intersect_ray(q).is_empty():
			return false  # blocked low down too: a wall or a door, ducking won't help
	return true


## Shift while walking = crouch (Minecraft sneak). Only stands up again if there is headroom.
func _update_crouch(want: bool) -> void:
	if want == crouching:
		return
	if not want and _auto_crouch and _crouch_hold > 0.0:
		return  # just ducked: stay down a moment
	if not want:
		var probe := CapsuleShape3D.new()
		probe.radius = RADIUS * 0.95
		probe.height = STAND_HEIGHT
		var q := PhysicsShapeQueryParameters3D.new()
		q.shape = probe
		q.transform = Transform3D(Basis.IDENTITY, global_position + Vector3(0, STAND_HEIGHT * 0.5 + 0.02, 0))
		q.collision_mask = collision_mask
		var ex: Array[RID] = [get_rid()]
		for b in _excepted:
			if is_instance_valid(b):
				ex.append(b.get_rid())
		q.exclude = ex
		if not get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty():
			return  # something above: stay crouched
		_auto_crouch = false
	crouching = want
	if crouching:
		_set_height(CROUCH_HEIGHT, CROUCH_EYE)
	else:
		_set_height(STAND_HEIGHT, STAND_EYE)
