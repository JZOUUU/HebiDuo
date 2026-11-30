class_name CameraRig
extends Node3D
## Sims-style orbit camera. Right-drag orbit, middle-drag pan, wheel zoom, WASD/arrows pan, Q/E rotate.

var camera: Camera3D
var target := Vector3.ZERO
var yaw := deg_to_rad(45.0)
var pitch := deg_to_rad(-38.0)
var distance := 16.0
var _dist_goal := 16.0


func _ready() -> void:
	camera = Camera3D.new()
	camera.fov = 50.0
	camera.near = 0.05
	camera.far = 3000.0
	add_child(camera)
	camera.current = true
	_apply()


func reset() -> void:
	target = Vector3.ZERO
	yaw = deg_to_rad(45.0)
	pitch = deg_to_rad(-38.0)
	_dist_goal = 16.0


## Glides the camera to look at a point (smooth tween instead of a jump).
func focus(point: Vector3, size: float) -> void:
	_dist_goal = clampf(size * 2.2, 2.0, 200.0)
	if not is_inside_tree() or DisplayServer.get_name() == "headless":
		target = point
		return
	var tw := create_tween()
	tw.tween_property(self, "target", point, 0.45).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and not (mb.ctrl_pressed or mb.alt_pressed):
			if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
				_dist_goal = maxf(0.5, _dist_goal * 0.88)
			elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_dist_goal = minf(600.0, _dist_goal * 1.14)
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if mm.button_mask & MOUSE_BUTTON_MASK_RIGHT:
			yaw -= mm.relative.x * 0.006
			pitch = clampf(pitch - mm.relative.y * 0.006, deg_to_rad(-89.0), deg_to_rad(10.0))
		elif mm.button_mask & MOUSE_BUTTON_MASK_MIDDLE:
			var k := distance * 0.0016
			target += (-_right() * mm.relative.x + _forward() * mm.relative.y) * k


## Touch gestures (phone): orbit by a drag, pan by a two-finger drag, pinch zoom, two-finger twist.
func orbit(rel: Vector2) -> void:
	yaw -= rel.x * 0.006
	pitch = clampf(pitch - rel.y * 0.006, deg_to_rad(-89.0), deg_to_rad(10.0))


func pan(rel: Vector2) -> void:
	target += (-_right() * rel.x + _forward() * rel.y) * distance * 0.0016


func zoom_by(factor: float) -> void:
	_dist_goal = clampf(_dist_goal * factor, 0.5, 600.0)


func _process(delta: float) -> void:
	var f := get_viewport().gui_get_focus_owner()
	var typing := f is LineEdit or f is TextEdit
	if not typing and not Input.is_key_pressed(KEY_CTRL) and not Input.is_key_pressed(KEY_META):
		var move := Vector2.ZERO
		if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP): move.y += 1
		if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN): move.y -= 1
		if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT): move.x -= 1
		if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT): move.x += 1
		if Input.is_key_pressed(KEY_Q): yaw += 1.6 * delta
		if Input.is_key_pressed(KEY_E): yaw -= 1.6 * delta
		if move != Vector2.ZERO:
			var speed := distance * (1.6 if Input.is_key_pressed(KEY_SHIFT) else 0.8)
			target += (_right() * move.x + _forward() * move.y).normalized() * speed * delta
	distance = lerpf(distance, _dist_goal, 1.0 - exp(-delta * 12.0))
	_apply()


func _right() -> Vector3:
	return Vector3(cos(yaw), 0.0, -sin(yaw))


func _forward() -> Vector3:
	return Vector3(-sin(yaw), 0.0, -cos(yaw))


func _apply() -> void:
	position = target
	rotation = Vector3(pitch, yaw, 0.0)
	if camera:
		camera.position = Vector3(0.0, 0.0, distance)
