class_name ScatterPanel
extends PanelContainer
## Side panel for the Scatter (random) brush: which models to scatter and how random they land.

var main: Node
var palette: Array[String] = []
var enabled := {}

var radius := 3.0          ## brush size (m)
var spacing := 1.0         ## minimum distance between props (m)
var spacing_jitter := 0.5  ## extra random distance on top of spacing (0..1 of spacing)
var frequency := 8.0       ## props per second while you hold the mouse
var height := 0.0          ## random lift, up to this many metres
var depth := 0.0           ## random sink into the surface, up to this many metres
var scale_min := 0.85
var scale_max := 1.2
var yaw_range := 360.0     ## random turn (degrees)
var tilt := 0.0            ## random lean (degrees)
var align := false         ## lean with the slope / surface
var ground_only := false   ## ignore models (only terrain / ground)
var erase := false

var _palette_box: VBoxContainer
var _info: Label
var _labels := {}
var _erase_btn: Button


func build(p_main: Node) -> void:
	main = p_main
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size.x = 340
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(v)
	var title := Label.new()
	title.text = "Scatter Brush"
	title.add_theme_font_size_override("font_size", 18)
	v.add_child(title)
	var hint := Label.new()
	hint.text = "Hold left click to scatter. Shift = erase scattered props, Ctrl+Click = remove one. Click models in the catalog to add them. [ ] = brush size. Every stroke is one undo."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.modulate = Color(1, 1, 1, 0.7)
	v.add_child(hint)

	var mode_row := HBoxContainer.new()
	v.add_child(mode_row)
	var group := ButtonGroup.new()
	for i in 2:
		var b := Button.new()
		b.text = ["Scatter", "Erase"][i]
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = i == 0
		b.focus_mode = Control.FOCUS_NONE
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func() -> void: erase = i == 1)
		mode_row.add_child(b)
		if i == 1:
			_erase_btn = b

	var g := GridContainer.new()
	g.columns = 3
	v.add_child(g)
	_row(g, "Brush size", "radius", 0.25, 30.0, 0.25, " m")
	_row(g, "Distance", "spacing", 0.1, 10.0, 0.05, " m", "Minimum distance between props")
	_row(g, "Distance random", "spacing_jitter", 0.0, 2.0, 0.05, "x", "Extra random gap on top of Distance (x Distance)")
	_row(g, "Frequency", "frequency", 0.5, 60.0, 0.5, "/s", "Props per second while you hold the mouse")
	_row(g, "Height", "height", 0.0, 10.0, 0.05, " m", "Random lift above the surface (0 = sit on it)")
	_row(g, "Depth", "depth", 0.0, 5.0, 0.05, " m", "Random sink into the surface")
	_row(g, "Scale min", "scale_min", 0.1, 5.0, 0.05, "x")
	_row(g, "Scale max", "scale_max", 0.1, 5.0, 0.05, "x")
	_row(g, "Turn", "yaw_range", 0.0, 360.0, 5.0, "°", "Random turn around the vertical axis")
	_row(g, "Lean", "tilt", 0.0, 45.0, 1.0, "°", "Random tilt")
	var al := CheckBox.new()
	al.text = "Lean with the surface"
	al.focus_mode = Control.FOCUS_NONE
	al.toggled.connect(func(on: bool) -> void: align = on)
	v.add_child(al)
	var go := CheckBox.new()
	go.text = "Only on terrain / ground (skip models)"
	go.focus_mode = Control.FOCUS_NONE
	go.toggled.connect(func(on: bool) -> void: ground_only = on)
	v.add_child(go)

	v.add_child(HSeparator.new())
	var ph := Label.new()
	ph.text = "Models (picked at random)"
	ph.add_theme_font_size_override("font_size", 16)
	v.add_child(ph)
	_palette_box = VBoxContainer.new()
	v.add_child(_palette_box)
	var br := HBoxContainer.new()
	v.add_child(br)
	var use_sel := Button.new()
	use_sel.text = "Add Selected"
	use_sel.focus_mode = Control.FOCUS_NONE
	use_sel.pressed.connect(func() -> void:
		if main.selected != null and not main.selected.is_light():
			add(main.selected.source_path))
	br.add_child(use_sel)
	var clr := Button.new()
	clr.text = "Clear"
	clr.focus_mode = Control.FOCUS_NONE
	clr.pressed.connect(func() -> void:
		palette.clear()
		_rebuild())
	br.add_child(clr)
	_info = Label.new()
	_info.modulate = Color(1, 1, 1, 0.7)
	v.add_child(_info)
	_rebuild()


func _row(g: GridContainer, text: String, prop: String, minv: float, maxv: float, step: float, unit: String, tip := "") -> void:
	var l := Label.new()
	l.text = text
	l.tooltip_text = tip
	l.mouse_filter = Control.MOUSE_FILTER_PASS
	g.add_child(l)
	var s := HSlider.new()
	s.min_value = minv
	s.max_value = maxv
	s.step = step
	s.value = float(get(prop))
	s.focus_mode = Control.FOCUS_NONE
	s.custom_minimum_size.x = 110
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.tooltip_text = tip
	g.add_child(s)
	var val := Label.new()
	val.custom_minimum_size.x = 56
	g.add_child(val)
	_labels[prop] = [s, val, unit]
	s.value_changed.connect(func(x: float) -> void:
		set(prop, x)
		if prop == "scale_min" and scale_max < x:
			set_value("scale_max", x)
		elif prop == "scale_max" and scale_min > x:
			set_value("scale_min", x)
		_update_label(prop))
	_update_label(prop)


func _update_label(prop: String) -> void:
	var e: Array = _labels[prop]
	(e[1] as Label).text = ("%d" % roundi(float(get(prop))) if (e[2] as String) == "°" else "%.2f" % float(get(prop))) + String(e[2])


## Sets a setting and its slider (used by keys and tests).
func set_value(prop: String, x: float) -> void:
	set(prop, x)
	if _labels.has(prop):
		((_labels[prop] as Array)[0] as HSlider).set_value_no_signal(x)
		_update_label(prop)


func set_erase(on: bool) -> void:
	erase = on
	if _erase_btn != null:
		_erase_btn.button_group.get_buttons()[1 if on else 0].button_pressed = true


func add(path: String) -> void:
	if path == "" or path.begins_with("light:"):
		return
	if not path in palette:
		palette.append(path)
		enabled[path] = true
		_rebuild()
	main.flash("Scatter: added %s" % path.get_file().get_basename())


func active() -> Array:
	var out := []
	for p in palette:
		if enabled.get(p, true):
			out.append(p)
	return out


func set_info(text: String) -> void:
	if _info != null:
		_info.text = text


func _rebuild() -> void:
	for c in _palette_box.get_children():
		c.queue_free()
	if palette.is_empty():
		var l := Label.new()
		l.text = "Empty - click models in the catalog to add them."
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.modulate = Color(1, 1, 1, 0.6)
		_palette_box.add_child(l)
		return
	for p in palette:
		var row := HBoxContainer.new()
		_palette_box.add_child(row)
		var on := CheckBox.new()
		on.button_pressed = enabled.get(p, true)
		on.focus_mode = Control.FOCUS_NONE
		on.toggled.connect(func(x: bool) -> void: enabled[p] = x)
		row.add_child(on)
		var icon := TextureRect.new()
		icon.custom_minimum_size = Vector2(40, 40)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.texture = main.thumbs.get_cached(p)
		row.add_child(icon)
		var l := Label.new()
		l.text = p.get_file().get_basename()
		l.clip_text = true
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(l)
		var x := Button.new()
		x.text = "X"
		x.focus_mode = Control.FOCUS_NONE
		x.tooltip_text = "Remove from the brush (props already scattered stay)"
		x.pressed.connect(func() -> void:
			palette.erase(p)
			_rebuild())
		row.add_child(x)
