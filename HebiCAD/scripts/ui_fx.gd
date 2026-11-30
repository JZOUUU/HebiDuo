class_name UiFx
extends RefCounted
## Small tween helpers that make the UI feel soft and responsive (all short, interruptible, no assets).

const FAST := 0.12
const MED := 0.22


static func _center_pivot(c: Control) -> void:
	c.pivot_offset = c.size * 0.5


## Buttons swell a little on hover and squish when pressed.
static func bouncy(b: BaseButton) -> void:
	if b.has_meta("fx_bouncy"):
		return
	b.set_meta("fx_bouncy", true)
	b.resized.connect(_center_pivot.bind(b))
	b.mouse_entered.connect(func() -> void: _scale_to(b, 1.05, FAST, Tween.TRANS_BACK))
	b.mouse_exited.connect(func() -> void: _scale_to(b, 1.0, FAST, Tween.TRANS_SINE))
	b.button_down.connect(func() -> void: _scale_to(b, 0.93, 0.07, Tween.TRANS_SINE))
	b.button_up.connect(func() -> void: _scale_to(b, 1.05 if b.is_hovered() else 1.0, MED, Tween.TRANS_ELASTIC))


## Cards / panels lift slightly when hovered.
static func hover_lift(c: Control) -> void:
	c.resized.connect(_center_pivot.bind(c))
	c.mouse_entered.connect(func() -> void: _scale_to(c, 1.025, FAST, Tween.TRANS_BACK))
	c.mouse_exited.connect(func() -> void: _scale_to(c, 1.0, FAST, Tween.TRANS_SINE))


static func _scale_to(c: Control, s: float, dur: float, trans: Tween.TransitionType) -> void:
	if not c.is_inside_tree():
		return
	_center_pivot(c)
	var old: Tween = c.get_meta("fx_scale_tween") if c.has_meta("fx_scale_tween") else null
	if old != null and old.is_valid():
		old.kill()
	var tw := c.create_tween()
	tw.tween_property(c, "scale", Vector2.ONE * s, dur).set_trans(trans).set_ease(Tween.EASE_OUT)
	c.set_meta("fx_scale_tween", tw)


## Bubble in: grow from 85 % with a little overshoot while fading in.
static func pop_in(c: Control, delay := 0.0) -> void:
	if not c.is_inside_tree():
		c.ready.connect(pop_in.bind(c, delay), CONNECT_ONE_SHOT)
		return
	c.modulate.a = 0.0
	c.scale = Vector2.ONE * 0.85
	c.call_deferred("set_pivot_offset", c.size * 0.5)
	var tw := c.create_tween().set_parallel(true)
	tw.tween_property(c, "modulate:a", 1.0, MED).set_delay(delay)
	tw.tween_property(c, "scale", Vector2.ONE, 0.35).set_delay(delay).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


static func fade_in(c: Control, dur := MED) -> void:
	c.visible = true
	c.modulate.a = 0.0
	c.scale = Vector2.ONE * 0.97
	_center_pivot(c)
	var tw := c.create_tween().set_parallel(true)
	tw.tween_property(c, "modulate:a", 1.0, dur)
	tw.tween_property(c, "scale", Vector2.ONE, dur * 1.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


static func fade_out(c: Control, dur := FAST) -> void:
	if not c.visible:
		return
	var tw := c.create_tween().set_parallel(true)
	tw.tween_property(c, "modulate:a", 0.0, dur)
	tw.tween_property(c, "scale", Vector2.ONE * 0.97, dur)
	tw.chain().tween_callback(func() -> void:
		c.visible = false
		c.modulate.a = 1.0
		c.scale = Vector2.ONE)


## Quick happy bounce (hotbar slot selected, value confirmed...).
static func bounce(c: Control, amount := 1.15) -> void:
	if not c.is_inside_tree():
		return
	_center_pivot(c)
	var tw := c.create_tween()
	tw.tween_property(c, "scale", Vector2.ONE * amount, 0.08).set_trans(Tween.TRANS_SINE)
	tw.tween_property(c, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)


## Flash a label with a colour, then settle back.
static func flash_label(l: Label, col: Color) -> void:
	if not l.is_inside_tree():
		return
	l.modulate = col.lightened(0.2)
	var tw := l.create_tween()
	tw.tween_property(l, "modulate", Color.WHITE, 0.6).set_trans(Tween.TRANS_SINE)


## 3D: a model pops into place (scale from 60 % with overshoot).
static func pop_3d(n: Node3D) -> void:
	if not n.is_inside_tree():
		return
	var target := n.scale
	n.scale = target * 0.6
	var tw := n.create_tween()
	tw.tween_property(n, "scale", target, 0.32).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
