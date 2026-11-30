class_name TimelinePanel
extends PanelContainer
## Compact animation timeline (video-editor style): one track per animated object, keyframes as
## diamonds on a clip bar, a playhead you scrub, play / pause / loop. Keys store the object's
## whole transform; in between it eases smoothly. Exported to Godot scenes as an AnimationPlayer.
##
## Data: {length, loop, tracks: {uid: [{t, xf: [12 floats]}, ...]}}

signal changed

const ROW_H := 26.0
const RULER_H := 24.0
const HEAD_W := 132.0

var main: Node
var length := 10.0
var loop := true
var playing := false
var time := 0.0
var auto_key := false
## uid -> Array of {t, xf}
var tracks := {}
var px_per_sec := 60.0
var scroll_x := 0.0
var scroll_y := 0.0
var sel_uid := ""
var sel_key := -1

var _view: _TimelineView
var _play_btn: Button
var _time_label: Label
var _len_spin: SpinBox
var _loop_check: CheckBox
var _auto_btn: Button
var _uid_cache := {}


func build(p_main: Node) -> void:
	main = p_main
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size.y = 170
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	add_child(v)
	var bar := HFlowContainer.new()  # wraps onto a second row on narrow screens (phones)
	bar.add_theme_constant_override("h_separation", 6)
	bar.add_theme_constant_override("v_separation", 4)
	v.add_child(bar)
	_btn(bar, "⏮", "Back to the start", func() -> void: seek(0.0))
	_play_btn = _btn(bar, "▶", "Play / pause (Space while the timeline is open)", toggle_play)
	UiTheme.tint_button(_play_btn, UiTheme.GREEN)
	_btn(bar, "⏭", "To the end", func() -> void: seek(length))
	_time_label = Label.new()
	_time_label.custom_minimum_size.x = 120
	_time_label.add_theme_color_override("font_color", UiTheme.GREEN)
	bar.add_child(_time_label)
	var key_btn := _btn(bar, "◆ Key", "Add / update a keyframe for the selected object at the playhead", func() -> void: main.anim_key_selected())
	UiTheme.tint_button(key_btn, UiTheme.PURPLE)
	_auto_btn = _btn(bar, "● Auto-key", "On: every move / rotate / scale you make adds a keyframe at the playhead", func() -> void:
		auto_key = _auto_btn.button_pressed)
	_auto_btn.toggle_mode = true
	_btn(bar, "Delete Key", "Delete the selected keyframe (or right-click a keyframe)", func() -> void: main.anim_delete_key(sel_uid, sel_key))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(sp)
	var ll := Label.new()
	ll.text = "Length"
	bar.add_child(ll)
	_len_spin = SpinBox.new()
	_len_spin.min_value = 0.5
	_len_spin.max_value = 600
	_len_spin.step = 0.5
	_len_spin.suffix = "s"
	_len_spin.value = length
	_len_spin.value_changed.connect(func(x: float) -> void:
		if not is_equal_approx(x, length):
			var d := get_data()
			d.length = x
			main.set_anim_data(d, "Animation length"))
	bar.add_child(_len_spin)
	_loop_check = CheckBox.new()
	_loop_check.text = "Loop"
	_loop_check.button_pressed = loop
	_loop_check.focus_mode = Control.FOCUS_NONE
	_loop_check.toggled.connect(func(on: bool) -> void:
		if on != loop:
			var d := get_data()
			d.loop = on
			main.set_anim_data(d, "Animation loop"))
	bar.add_child(_loop_check)
	_btn(bar, "−", "Zoom out (Ctrl+Wheel)", func() -> void: zoom(1.0 / 1.25))
	_btn(bar, "+", "Zoom in (Ctrl+Wheel)", func() -> void: zoom(1.25))
	_btn(bar, "✕", "Close the timeline (K)", func() -> void: main.toggle_timeline())
	_view = _TimelineView.new()
	_view.panel = self
	_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_view.custom_minimum_size.y = 110
	_view.clip_contents = true
	v.add_child(_view)
	_update_label()


func _btn(parent: Control, text: String, tip: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


# --- data ---------------------------------------------------------------------------

func has_keys() -> bool:
	for u: String in tracks:
		if not (tracks[u] as Array).is_empty():
			return true
	return false


func get_data() -> Dictionary:
	return {"length": length, "loop": loop, "tracks": tracks.duplicate(true)}


func load_data(d: Dictionary) -> void:
	set_data(d)
	time = 0.0
	playing = false
	_update_label()


func set_data(d: Dictionary) -> void:
	length = float(d.get("length", 10.0))
	loop = bool(d.get("loop", true))
	tracks = (d.get("tracks", {}) as Dictionary).duplicate(true)
	for u: String in tracks:
		(tracks[u] as Array).sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.t) < float(b.t))
	if _len_spin != null:
		_len_spin.set_value_no_signal(length)
		_loop_check.set_pressed_no_signal(loop)
	if sel_uid != "" and (not tracks.has(sel_uid) or sel_key >= (tracks[sel_uid] as Array).size()):
		sel_key = -1
	_update_label()
	if _view != null:
		_view.queue_redraw()
	changed.emit()


func clear() -> void:
	load_data({})
	sel_uid = ""
	sel_key = -1


static func xf_to_arr(xf: Transform3D) -> Array:
	var b := xf.basis
	return [b.x.x, b.x.y, b.x.z, b.y.x, b.y.y, b.y.z, b.z.x, b.z.y, b.z.z, xf.origin.x, xf.origin.y, xf.origin.z]


static func arr_to_xf(a: Array) -> Transform3D:
	return Transform3D(Basis(Vector3(a[0], a[1], a[2]), Vector3(a[3], a[4], a[5]), Vector3(a[6], a[7], a[8])),
		Vector3(a[9], a[10], a[11]))


## Data with a key for `uid` at time t (replacing a key within half a frame).
func data_with_key(uid: String, t: float, xf: Transform3D) -> Dictionary:
	var d := get_data()
	var arr: Array = d.tracks.get(uid, [])
	var placed := false
	for k: Dictionary in arr:
		if absf(float(k.t) - t) < 0.02:
			k.xf = xf_to_arr(xf)
			placed = true
	if not placed:
		arr.append({"t": t, "xf": xf_to_arr(xf)})
	arr.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a.t) < float(b.t))
	d.tracks[uid] = arr
	if t > float(d.length):
		d.length = ceilf(t)
	return d


## Transform of a track at time t (eased between keys).
static func sample(keys: Array, t: float) -> Transform3D:
	if keys.size() == 1 or t <= float(keys[0].t):
		return arr_to_xf(keys[0].xf)
	for i in range(keys.size() - 1):
		var a: Dictionary = keys[i]
		var b: Dictionary = keys[i + 1]
		if t <= float(b.t):
			var span := maxf(float(b.t) - float(a.t), 0.0001)
			var f := ease(clampf((t - float(a.t)) / span, 0.0, 1.0), -2.0)
			return arr_to_xf(a.xf).interpolate_with(arr_to_xf(b.xf), f)
	return arr_to_xf(keys[keys.size() - 1].xf)


# --- playback -----------------------------------------------------------------------

func toggle_play() -> void:
	if not has_keys():
		main.flash("No keyframes yet: select an object, move it, press ◆ Key (or turn on Auto-key).")
		return
	playing = not playing
	if playing and time >= length - 0.001:
		time = 0.0
	_play_btn.text = "❚❚" if playing else "▶"
	UiTheme.tint_button(_play_btn, UiTheme.PURPLE if playing else UiTheme.GREEN)


func seek(t: float) -> void:
	time = clampf(t, 0.0, length)
	apply_pose()
	_update_label()
	_view.queue_redraw()


func _process(delta: float) -> void:
	if not visible or not playing:
		return
	time += delta
	if time >= length:
		if loop:
			time = fmod(time, maxf(length, 0.001))
		else:
			time = length
			toggle_play()
	apply_pose()
	_update_label()
	_view.queue_redraw()


## Puts every animated object where its track says it is at the playhead.
func apply_pose() -> void:
	if tracks.is_empty():
		return
	var objs: Array = main._objects()
	if _uid_cache.size() != objs.size():
		_uid_cache.clear()
		for o in objs:
			_uid_cache[o.uid] = o
	for u: String in tracks:
		var keys: Array = tracks[u]
		if keys.is_empty():
			continue
		var o: Variant = _uid_cache.get(u)
		if o == null or not is_instance_valid(o) or not (o as Node).is_inside_tree():
			_uid_cache.clear()
			continue
		(o as Node3D).transform = sample(keys, time)


func _update_label() -> void:
	if _time_label != null:
		_time_label.text = "%s / %s" % [_fmt(time), _fmt(length)]


static func _fmt(t: float) -> String:
	return "%02d:%05.2f" % [int(t) / 60, fmod(t, 60.0)]


func zoom(f: float) -> void:
	px_per_sec = clampf(px_per_sec * f, 8.0, 600.0)
	_view.queue_redraw()


func track_uids() -> Array:
	var out := []
	for u: String in tracks:
		if not (tracks[u] as Array).is_empty():
			out.append(u)
	return out


func object_name(uid: String) -> String:
	for o in main._objects():
		if o.uid == uid:
			return o.display_name
	return "(deleted)"


## The drawn timeline: ruler, tracks, clip bars, keyframe diamonds and the playhead.
class _TimelineView extends Control:
	var panel: TimelinePanel
	var _drag := ""          # "scrub" / "key"
	var _drag_uid := ""
	var _drag_key := -1
	var _drag_t0 := 0.0
	var _hover := Vector2(-1, -1)

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		focus_mode = Control.FOCUS_CLICK

	func _x_of(t: float) -> float:
		return TimelinePanel.HEAD_W + t * panel.px_per_sec - panel.scroll_x

	func _t_of(x: float) -> float:
		return (x - TimelinePanel.HEAD_W + panel.scroll_x) / panel.px_per_sec

	func _row_y(i: int) -> float:
		return TimelinePanel.RULER_H + 4.0 + i * TimelinePanel.ROW_H - panel.scroll_y

	func _draw() -> void:
		var k := UiTheme.ui_scale
		var font := get_theme_default_font()
		var fs := int(12 * k)
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.06, 0.06, 0.075))
		var uids := panel.track_uids()
		# rows
		for i in uids.size():
			var y := _row_y(i)
			var u: String = uids[i]
			var row_col := Color(1, 1, 1, 0.03 if i % 2 == 0 else 0.0)
			if u == panel.sel_uid or (panel.main.selected != null and panel.main.selected.uid == u):
				row_col = Color(0.72, 0.45, 1.0, 0.1)
			draw_rect(Rect2(0, y, size.x, TimelinePanel.ROW_H), row_col)
			var keys: Array = panel.tracks[u]
			# clip bar from the first to the last key (like a video clip)
			var x0 := _x_of(float(keys[0].t))
			var x1 := _x_of(float(keys[keys.size() - 1].t))
			var bar := Rect2(x0 - 6, y + 4, maxf(x1 - x0 + 12, 12), TimelinePanel.ROW_H - 8)
			_round_rect(bar, Color(0.72, 0.45, 1.0, 0.28), 7)
			for ki in keys.size():
				var kx := _x_of(float(keys[ki].t))
				var sel := u == panel.sel_uid and ki == panel.sel_key
				var c := Color(1.0, 0.85, 0.25) if sel else Color(0.45, 1.0, 0.55)
				var r := 6.0 * k if not sel else 7.5 * k
				var cy := y + TimelinePanel.ROW_H * 0.5
				draw_colored_polygon(PackedVector2Array([Vector2(kx, cy - r), Vector2(kx + r, cy), Vector2(kx, cy + r), Vector2(kx - r, cy)]), c)
		# track names
		draw_rect(Rect2(0, 0, TimelinePanel.HEAD_W, size.y), Color(0.09, 0.09, 0.11))
		for i in uids.size():
			var y := _row_y(i)
			var nm := panel.object_name(uids[i])
			draw_string(font, Vector2(10, y + TimelinePanel.ROW_H * 0.5 + fs * 0.35), nm, HORIZONTAL_ALIGNMENT_LEFT, TimelinePanel.HEAD_W - 16, fs, Color(0.85, 0.88, 0.85))
		if uids.is_empty():
			draw_string(font, Vector2(TimelinePanel.HEAD_W + 14, TimelinePanel.RULER_H + 34), "Select an object, move the playhead, then press ◆ Key (or turn on Auto-key and just move things).",
				HORIZONTAL_ALIGNMENT_LEFT, size.x - TimelinePanel.HEAD_W - 20, fs, Color(1, 1, 1, 0.45))
		# ruler
		draw_rect(Rect2(0, 0, size.x, TimelinePanel.RULER_H), Color(0.11, 0.11, 0.135))
		var step := 1.0
		for s in [0.1, 0.25, 0.5, 1.0, 2.0, 5.0, 10.0, 30.0, 60.0]:
			if s * panel.px_per_sec >= 48.0 * k:
				step = s
				break
		var t := floorf(maxf(0.0, _t_of(TimelinePanel.HEAD_W)) / step) * step
		while _x_of(t) < size.x:
			var x := _x_of(t)
			if x >= TimelinePanel.HEAD_W:
				draw_line(Vector2(x, TimelinePanel.RULER_H - 7), Vector2(x, TimelinePanel.RULER_H), Color(1, 1, 1, 0.4))
				draw_string(font, Vector2(x + 3, TimelinePanel.RULER_H - 9), TimelinePanel._fmt(t).trim_prefix("00:"), HORIZONTAL_ALIGNMENT_LEFT, -1, int(10 * k), Color(1, 1, 1, 0.5))
				var hx := _x_of(t + step * 0.5)
				draw_line(Vector2(hx, TimelinePanel.RULER_H - 3), Vector2(hx, TimelinePanel.RULER_H), Color(1, 1, 1, 0.2))
			t += step
		# end of the animation
		var ex := _x_of(panel.length)
		if ex > TimelinePanel.HEAD_W:
			draw_rect(Rect2(ex, TimelinePanel.RULER_H, size.x - ex, size.y), Color(0, 0, 0, 0.35))
			draw_line(Vector2(ex, 0), Vector2(ex, size.y), Color(1, 1, 1, 0.25), 1.0)
		# playhead
		var px := _x_of(panel.time)
		if px >= TimelinePanel.HEAD_W - 1:
			draw_line(Vector2(px, 0), Vector2(px, size.y), Color(0.72, 0.45, 1.0), 2.0)
			_round_rect(Rect2(px - 7 * k, 2, 14 * k, TimelinePanel.RULER_H - 6), Color(0.45, 1.0, 0.55), 5)

	func _round_rect(r: Rect2, c: Color, rad: float) -> void:
		var sb := StyleBoxFlat.new()
		sb.bg_color = c
		sb.set_corner_radius_all(int(rad))
		draw_style_box(sb, r)

	func _key_at(p: Vector2) -> Array:
		var uids := panel.track_uids()
		for i in uids.size():
			var y := _row_y(i)
			if p.y < y or p.y > y + TimelinePanel.ROW_H:
				continue
			var keys: Array = panel.tracks[uids[i]]
			for ki in keys.size():
				if absf(_x_of(float(keys[ki].t)) - p.x) < 8.0:
					return [uids[i], ki]
			return [uids[i], -1]
		return []

	func _gui_input(ev: InputEvent) -> void:
		if ev is InputEventMouseButton:
			var mb := ev as InputEventMouseButton
			if mb.pressed and (mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN):
				var dir := 1.0 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0
				if mb.ctrl_pressed:
					panel.zoom(1.15 if dir > 0 else 1.0 / 1.15)
				elif mb.shift_pressed:
					panel.scroll_y = maxf(0.0, panel.scroll_y - dir * TimelinePanel.ROW_H)
				else:
					panel.scroll_x = maxf(0.0, panel.scroll_x - dir * 40.0)
				queue_redraw()
				accept_event()
				return
			if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
				if mb.position.y < TimelinePanel.RULER_H:
					_drag = "scrub"
					panel.playing = false
					panel.seek(_snap(_t_of(mb.position.x), mb.alt_pressed))
				elif mb.position.x < TimelinePanel.HEAD_W:
					var hit := _key_at(Vector2(TimelinePanel.HEAD_W + 1, mb.position.y))
					if not hit.is_empty():
						panel.main.anim_select_object(hit[0])
				else:
					var hit := _key_at(mb.position)
					if hit.is_empty() or int(hit[1]) < 0:
						_drag = "scrub"
						panel.seek(_snap(_t_of(mb.position.x), mb.alt_pressed))
						if not hit.is_empty() and mb.double_click:
							panel.main.anim_key_object(hit[0], panel.time)
					else:
						panel.sel_uid = hit[0]
						panel.sel_key = hit[1]
						panel.main.anim_select_object(hit[0])
						_drag = "key"
						_drag_uid = hit[0]
						_drag_key = hit[1]
						_drag_t0 = float(panel.tracks[_drag_uid][_drag_key].t)
						panel.seek(_drag_t0)
				queue_redraw()
				accept_event()
			elif mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
				if _drag == "key":
					var nt := float(panel.tracks[_drag_uid][_drag_key].t)
					panel.tracks[_drag_uid][_drag_key].t = _drag_t0  # restore, then commit as one undo step
					if not is_equal_approx(nt, _drag_t0):
						panel.main.anim_move_key(_drag_uid, _drag_key, nt)
				_drag = ""
				accept_event()
			elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
				var hit := _key_at(mb.position)
				if not hit.is_empty() and int(hit[1]) >= 0:
					panel.main.anim_delete_key(hit[0], hit[1])
				accept_event()
		elif ev is InputEventMouseMotion:
			var mm := ev as InputEventMouseMotion
			if _drag == "scrub":
				panel.seek(_snap(_t_of(mm.position.x), mm.alt_pressed))
			elif _drag == "key":
				var t := clampf(_snap(_t_of(mm.position.x), mm.alt_pressed), 0.0, 3600.0)
				panel.tracks[_drag_uid][_drag_key].t = t
				panel.time = t
				panel._update_label()
				queue_redraw()

	## Snaps times to 0.05 s (hold Alt for free).
	func _snap(t: float, free: bool) -> float:
		t = maxf(0.0, t)
		return t if free else snappedf(t, 0.05)
