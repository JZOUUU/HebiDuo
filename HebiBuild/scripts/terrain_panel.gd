class_name TerrainPanel
extends PanelContainer
## Right-hand panel shown in terrain mode: create terrain, pick a brush tool, size/strength/falloff, paint layers.

const TOOL_LABELS := {"raise": "Raise", "lower": "Lower", "smooth": "Smooth", "flatten": "Flatten",
	"level": "Level", "roughen": "Roughen", "paint": "Paint", "water": "Water", "foliage": "Foliage"}
const TOOL_HINTS := {
	"raise": "Click and hold to raise the ground. Shift = lower.",
	"lower": "Click and hold to dig. Shift = raise.",
	"smooth": "Softens bumps and sharp edges.",
	"flatten": "Flattens to the height where the stroke started.",
	"level": "Pulls ground to the Level height. Alt+Click samples a height.",
	"roughen": "Adds natural-looking noise.",
	"paint": "Paints the selected texture layer.",
	"water": "Click inside a pool, walled area or hollow to fill it. Walls and pool sides hold the water. Works without terrain. Click water to select it, Shift+Click deletes it.",
	"foliage": "Click models in the catalog to add them to the palette, then paint. Shift = erase.",
}
const SIZES: Array[float] = [32.0, 64.0, 128.0, 256.0]
const CELLS: Array[float] = [0.25, 0.5, 1.0]

var main: Node
var tool := "raise"
var brush_size := 4.0
var strength := 0.5
var falloff := 0.6
var level_height := 0.0
var paint_layer := 0

var _create_box: VBoxContainer
var _tools_box: VBoxContainer
var _size_opt: OptionButton
var _cell_opt: OptionButton
var _tool_buttons := {}
var _hint: Label
var _size_spin: HSlider
var _size_label: Label
var _strength: HSlider
var _falloff: HSlider
var _level_spin: SpinBox
var _layer_rows: Array[Dictionary] = []
var _tiling: SpinBox
var _layer_group := ButtonGroup.new()

# water
var fill_height := 1.0
var selected_water := -1
var fill_to_brim := true
var _water_box: VBoxContainer
var _water_level: SpinBox
var _water_info: Label
var _terrain_only: VBoxContainer
var _wprops: VBoxContainer
var _wctl := {}
var _wupdating := false
# foliage
var foliage_palette: Array[String] = []
var foliage_enabled := {}
var density := 12.0
var spacing := 1.5
var scale_min := 0.8
var scale_max := 1.3
var align_to_slope := false
var _foliage_box: VBoxContainer
var _palette_box: VBoxContainer
var _foliage_info: Label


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
	title.text = "Terrain"
	title.add_theme_font_size_override("font_size", 18)
	v.add_child(title)

	# --- create ---
	_create_box = VBoxContainer.new()
	v.add_child(_create_box)
	var info := Label.new()
	info.text = "No terrain yet. Choose a size and resolution, then create a flat terrain to sculpt."
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_create_box.add_child(info)
	var g := GridContainer.new()
	g.columns = 2
	_create_box.add_child(g)
	_label(g, "Size")
	_size_opt = OptionButton.new()
	for s in SIZES:
		_size_opt.add_item("%d x %d m" % [s, s])
	_size_opt.select(1)
	g.add_child(_size_opt)
	_label(g, "Detail")
	_cell_opt = OptionButton.new()
	for c in CELLS:
		_cell_opt.add_item("%s m per vertex" % str(c))
	_cell_opt.select(1)
	g.add_child(_cell_opt)
	var create := Button.new()
	create.text = "Create Terrain"
	create.pressed.connect(func() -> void: main.create_terrain(SIZES[_size_opt.selected], CELLS[_cell_opt.selected]))
	_create_box.add_child(create)

	# --- tools ---
	_tools_box = VBoxContainer.new()
	v.add_child(_tools_box)
	var tg := GridContainer.new()
	tg.columns = 4
	_tools_box.add_child(tg)
	var group := ButtonGroup.new()
	for t in Terrain.TOOLS:
		var b := Button.new()
		b.text = TOOL_LABELS[t]
		b.toggle_mode = true
		b.button_group = group
		b.focus_mode = Control.FOCUS_NONE
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(set_tool.bind(t))
		tg.add_child(b)
		_tool_buttons[t] = b
	_hint = Label.new()
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.modulate = Color(1, 1, 1, 0.65)
	_tools_box.add_child(_hint)

	var bg := GridContainer.new()
	bg.columns = 3
	_tools_box.add_child(bg)
	_label(bg, "Size")
	_size_spin = _slider(bg, 0.5, 40.0, 0.5, brush_size, func(x: float) -> void: brush_size = x)
	_size_label = Label.new()
	_size_label.custom_minimum_size.x = 52
	bg.add_child(_size_label)
	_label(bg, "Strength")
	_strength = _slider(bg, 0.02, 1.0, 0.01, strength, func(x: float) -> void: strength = x)
	bg.add_child(Control.new())
	_label(bg, "Falloff")
	_falloff = _slider(bg, 0.0, 1.0, 0.01, falloff, func(x: float) -> void: falloff = x)
	bg.add_child(Control.new())
	var lv := HBoxContainer.new()
	_tools_box.add_child(lv)
	_label(lv, "Level height")
	_level_spin = SpinBox.new()
	_level_spin.min_value = -500
	_level_spin.max_value = 500
	_level_spin.step = 0.05
	_level_spin.suffix = "m"
	_level_spin.select_all_on_focus = true
	_level_spin.value_changed.connect(func(x: float) -> void: level_height = x)
	lv.add_child(_level_spin)
	var keys := Label.new()
	keys.text = "[ / ] brush size   Shift: invert raise/lower   Ctrl: smooth   Alt+Click: sample height"
	keys.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	keys.add_theme_font_size_override("font_size", 11)
	keys.modulate = Color(1, 1, 1, 0.55)
	_tools_box.add_child(keys)

	_build_water_box()
	_build_foliage_box()
	_terrain_only = VBoxContainer.new()
	_tools_box.add_child(_terrain_only)

	_terrain_only.add_child(HSeparator.new())
	var lh := Label.new()
	lh.text = "Paint layers"
	lh.add_theme_font_size_override("font_size", 16)
	_terrain_only.add_child(lh)
	for i in 4:
		var row := HBoxContainer.new()
		_terrain_only.add_child(row)
		var pick := CheckBox.new()
		pick.button_group = _layer_group
		pick.focus_mode = Control.FOCUS_NONE
		pick.button_pressed = i == 0
		pick.pressed.connect(func() -> void:
			paint_layer = i
			set_tool("paint"))
		row.add_child(pick)
		var prev := TextureRect.new()
		prev.custom_minimum_size = Vector2(44, 44)
		prev.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		prev.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		prev.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		row.add_child(prev)
		var name_l := Label.new()
		name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_l.clip_text = true
		row.add_child(name_l)
		var btn := Button.new()
		btn.text = "Texture..."
		btn.focus_mode = Control.FOCUS_NONE
		btn.pressed.connect(func() -> void:
			main.open_texture_picker(func(p: String) -> void: main.set_terrain_layer(i, p)))
		row.add_child(btn)
		_layer_rows.append({"check": pick, "preview": prev, "name": name_l})
	var trow := HBoxContainer.new()
	_terrain_only.add_child(trow)
	_label(trow, "Texture tiling (m)")
	_tiling = SpinBox.new()
	_tiling.min_value = 0.25
	_tiling.max_value = 64
	_tiling.step = 0.25
	_tiling.value_changed.connect(func(x: float) -> void: main.set_terrain_tiling(x))
	trow.add_child(_tiling)

	_terrain_only.add_child(HSeparator.new())
	var del := Button.new()
	del.text = "Delete Terrain..."
	del.focus_mode = Control.FOCUS_NONE
	del.pressed.connect(func() -> void: main.delete_terrain_confirm())
	_terrain_only.add_child(del)
	set_tool("raise")
	refresh()


func _build_water_box() -> void:
	_water_box = VBoxContainer.new()
	_tools_box.add_child(_water_box)
	_water_box.add_child(HSeparator.new())
	var t := Label.new()
	t.text = "Water"
	t.add_theme_font_size_override("font_size", 16)
	_water_box.add_child(t)
	var brim := CheckBox.new()
	brim.text = "Fill to the brim (pools, walled areas, basins)"
	brim.tooltip_text = "On: finds the highest level the walls / banks can hold and fills to just below it.\nOff: fills to Fill height above the clicked point."
	brim.button_pressed = fill_to_brim
	brim.focus_mode = Control.FOCUS_NONE
	brim.toggled.connect(func(on: bool) -> void: fill_to_brim = on)
	_water_box.add_child(brim)
	var g := GridContainer.new()
	g.columns = 2
	_water_box.add_child(g)
	_label(g, "Fill height")
	var fh := _spin(g, 0.05, 50.0, 0.05, fill_height, "m")
	fh.value_changed.connect(func(x: float) -> void: fill_height = x)
	_label(g, "Selected level")
	_water_level = _spin(g, -500.0, 500.0, 0.05, 0.0, "m")
	_water_level.value_changed.connect(func(x: float) -> void:
		if selected_water >= 0:
			main.set_water_level(selected_water, x))
	var del := Button.new()
	del.text = "Delete Selected Water"
	del.focus_mode = Control.FOCUS_NONE
	del.pressed.connect(func() -> void:
		if selected_water >= 0:
			main.delete_water(selected_water))
	_water_box.add_child(del)
	var refl := Button.new()
	refl.text = "Re-flood All Water"
	refl.tooltip_text = "Recompute every water body (after moving walls or pool pieces)."
	refl.focus_mode = Control.FOCUS_NONE
	refl.pressed.connect(func() -> void: main.reflood_water())
	_water_box.add_child(refl)
	_water_info = Label.new()
	_water_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_water_info.modulate = Color(1, 1, 1, 0.65)
	_water_box.add_child(_water_info)
	_build_water_props()


func _build_water_props() -> void:
	_wprops = VBoxContainer.new()
	_water_box.add_child(_wprops)
	_wprops.add_child(HSeparator.new())
	var t := Label.new()
	t.text = "Selected water"
	t.add_theme_font_size_override("font_size", 15)
	_wprops.add_child(t)
	var g := GridContainer.new()
	g.columns = 3
	_wprops.add_child(g)
	_wctl["opacity"] = _prop_slider(g, "Opacity", 0.05, 1.0, 0.01, "opacity", func(v: float) -> String: return "%d%%" % int(v * 100))
	_wctl["hue"] = _prop_slider(g, "Hue shift", -180.0, 180.0, 1.0, "hue", func(v: float) -> String: return "%d°" % int(v))
	_wctl["dirt"] = _prop_slider(g, "Dirt", 0.0, 1.0, 0.01, "dirt", func(v: float) -> String: return "%d%%" % int(v * 100))
	var fg := GridContainer.new()
	fg.columns = 2
	_wprops.add_child(fg)
	_label(fg, "Flow direction")
	_wctl["angle"] = _spin(fg, 0.0, 360.0, 1.0, 0.0, "°")
	(_wctl["angle"] as SpinBox).value_changed.connect(func(_v: float) -> void: _on_flow_edited())
	_label(fg, "Flow speed")
	_wctl["speed"] = _spin(fg, 0.0, 5.0, 0.05, 0.0, "m/s")
	(_wctl["speed"] as SpinBox).value_changed.connect(func(_v: float) -> void: _on_flow_edited())
	var fh := Label.new()
	fh.text = "Or drag the flow arrow on the water. 0° = north (-Z), 90° = east (+X)."
	fh.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	fh.add_theme_font_size_override("font_size", 11)
	fh.modulate = Color(1, 1, 1, 0.55)
	_wprops.add_child(fh)
	var phys := CheckBox.new()
	phys.text = "Physics (objects float and drift with the flow)"
	phys.focus_mode = Control.FOCUS_NONE
	phys.toggled.connect(func(on: bool) -> void:
		if not _wupdating and selected_water >= 0:
			main.set_water_prop(selected_water, {"physics": on}))
	_wprops.add_child(phys)
	_wctl["physics"] = phys
	var ball := Button.new()
	ball.text = "Drop Test Ball"
	ball.tooltip_text = "Drops a temporary ball into the selected water to preview floating and flow."
	ball.focus_mode = Control.FOCUS_NONE
	ball.pressed.connect(func() -> void:
		if selected_water >= 0:
			main.drop_test_ball(selected_water))
	_wprops.add_child(ball)


func _prop_slider(g: GridContainer, title: String, minv: float, maxv: float, step: float, key: String, fmt: Callable) -> HSlider:
	_label(g, title)
	var val := Label.new()
	val.custom_minimum_size.x = 48
	var s := HSlider.new()
	s.min_value = minv
	s.max_value = maxv
	s.step = step
	s.focus_mode = Control.FOCUS_NONE
	s.custom_minimum_size.x = 100
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.value_changed.connect(func(v: float) -> void:
		val.text = fmt.call(v)
		if not _wupdating and selected_water >= 0:
			main.set_water_prop(selected_water, {key: v}))
	g.add_child(s)
	g.add_child(val)
	s.set_meta("label", val)
	s.set_meta("fmt", fmt)
	return s


func _on_flow_edited() -> void:
	if _wupdating or selected_water < 0:
		return
	var a := deg_to_rad((_wctl["angle"] as SpinBox).value)
	var sp := (_wctl["speed"] as SpinBox).value
	main.set_water_prop(selected_water, {"flow_x": sin(a) * sp, "flow_z": -cos(a) * sp})


## Shows the selected body's settings in the controls.
func _show_water_props() -> void:
	var w: WaterSystem = main.water
	_wprops.visible = selected_water >= 0 and selected_water < w.bodies.size()
	if not _wprops.visible:
		return
	var wb: Dictionary = w.bodies[selected_water]
	_wupdating = true
	for key in ["opacity", "hue", "dirt"]:
		var s := _wctl[key] as HSlider
		s.value = float(wb[key])
		(s.get_meta("label") as Label).text = (s.get_meta("fmt") as Callable).call(s.value)
	var f := Vector2(float(wb.flow_x), float(wb.flow_z))
	(_wctl["speed"] as SpinBox).value = f.length()
	if f.length() > 0.001:
		(_wctl["angle"] as SpinBox).value = fposmod(rad_to_deg(atan2(f.x, -f.y)), 360.0)
	(_wctl["physics"] as CheckBox).button_pressed = bool(wb.physics)
	_wupdating = false


func _build_foliage_box() -> void:
	_foliage_box = VBoxContainer.new()
	_tools_box.add_child(_foliage_box)
	_foliage_box.add_child(HSeparator.new())
	var t := Label.new()
	t.text = "Foliage palette"
	t.add_theme_font_size_override("font_size", 16)
	_foliage_box.add_child(t)
	var hint := Label.new()
	hint.text = "Click trees, bushes or grass in the catalog below to add them."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.modulate = Color(1, 1, 1, 0.65)
	_foliage_box.add_child(hint)
	_palette_box = VBoxContainer.new()
	_foliage_box.add_child(_palette_box)
	var g := GridContainer.new()
	g.columns = 3
	_foliage_box.add_child(g)
	_label(g, "Density")
	var dl := Label.new()
	_slider(g, 1.0, 80.0, 1.0, density, func(x: float) -> void:
		density = x
		dl.text = "%d /100m²" % int(x))
	dl.text = "%d /100m²" % int(density)
	g.add_child(dl)
	_label(g, "Spacing")
	var sl := Label.new()
	_slider(g, 0.2, 10.0, 0.1, spacing, func(x: float) -> void:
		spacing = x
		sl.text = "%.1f m" % x)
	sl.text = "%.1f m" % spacing
	g.add_child(sl)
	var sg := GridContainer.new()
	sg.columns = 4
	_foliage_box.add_child(sg)
	_label(sg, "Scale")
	var smin := _spin(sg, 0.05, 10.0, 0.05, scale_min, "")
	smin.value_changed.connect(func(x: float) -> void: scale_min = x)
	_label(sg, "to")
	var smax := _spin(sg, 0.05, 10.0, 0.05, scale_max, "")
	smax.value_changed.connect(func(x: float) -> void: scale_max = x)
	var al := CheckBox.new()
	al.text = "Align to slope"
	al.focus_mode = Control.FOCUS_NONE
	al.toggled.connect(func(on: bool) -> void: align_to_slope = on)
	_foliage_box.add_child(al)
	var clear := Button.new()
	clear.text = "Remove All Foliage"
	clear.focus_mode = Control.FOCUS_NONE
	clear.pressed.connect(func() -> void: main.clear_foliage())
	_foliage_box.add_child(clear)
	_foliage_info = Label.new()
	_foliage_info.modulate = Color(1, 1, 1, 0.65)
	_foliage_box.add_child(_foliage_info)


func _spin(parent: Control, minv: float, maxv: float, step: float, value: float, suffix: String) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = minv
	s.max_value = maxv
	s.step = step
	s.value = value
	s.suffix = suffix
	s.allow_greater = true
	s.allow_lesser = true
	s.select_all_on_focus = true
	parent.add_child(s)
	return s


func add_foliage(path: String) -> void:
	if path in foliage_palette:
		return
	foliage_palette.append(path)
	foliage_enabled[path] = true
	_rebuild_palette()


func active_palette() -> Array:
	var out := []
	for p in foliage_palette:
		if foliage_enabled.get(p, true):
			out.append(p)
	return out


func _rebuild_palette() -> void:
	for c in _palette_box.get_children():
		c.queue_free()
	for p in foliage_palette:
		var row := HBoxContainer.new()
		_palette_box.add_child(row)
		var on := CheckBox.new()
		on.button_pressed = foliage_enabled.get(p, true)
		on.focus_mode = Control.FOCUS_NONE
		on.toggled.connect(func(v: bool) -> void: foliage_enabled[p] = v)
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
		x.tooltip_text = "Remove from palette (painted plants stay)"
		x.pressed.connect(func() -> void:
			foliage_palette.erase(p)
			_rebuild_palette())
		row.add_child(x)


func select_water(i: int, level: float) -> void:
	selected_water = i
	_water_level.set_value_no_signal(snappedf(level, 0.01))
	refresh()


func _label(parent: Control, text: String) -> void:
	var l := Label.new()
	l.text = text
	parent.add_child(l)


func _slider(parent: Control, minv: float, maxv: float, step: float, value: float, cb: Callable) -> HSlider:
	var s := HSlider.new()
	s.min_value = minv
	s.max_value = maxv
	s.step = step
	s.value = value
	s.focus_mode = Control.FOCUS_NONE
	s.custom_minimum_size.x = 110
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	s.value_changed.connect(func(x: float) -> void:
		cb.call(x)
		_update_labels())
	parent.add_child(s)
	return s


func set_tool(t: String) -> void:
	tool = t
	(_tool_buttons[t] as Button).set_pressed_no_signal(true)
	for k in _tool_buttons:
		if k != t:
			(_tool_buttons[k] as Button).set_pressed_no_signal(false)
	_hint.text = TOOL_HINTS[t]
	if _water_box != null:
		_water_box.visible = t == "water"
		_foliage_box.visible = t == "foliage"
	if t == "foliage" and foliage_palette.is_empty() and main != null:
		main.suggest_default_foliage()


func set_brush_size(s: float) -> void:
	brush_size = clampf(s, 0.5, 40.0)
	_size_spin.set_value_no_signal(brush_size)
	_update_labels()


func set_level_height(h: float) -> void:
	level_height = h
	_level_spin.set_value_no_signal(snappedf(h, 0.01))


func _update_labels() -> void:
	_size_label.text = "%.1f m" % brush_size


func refresh() -> void:
	if main == null:
		return
	var t: Terrain = main.terrain
	var w: WaterSystem = main.water
	_create_box.visible = t == null
	# Water works without terrain (pools on flat ground); everything else needs a terrain.
	_terrain_only.visible = t != null
	for k: String in _tool_buttons:
		(_tool_buttons[k] as Button).disabled = t == null and k != "water"
	if t == null and tool != "water":
		set_tool("water")
	_update_labels()
	if selected_water >= w.bodies.size():
		selected_water = -1
	var lines := PackedStringArray()
	for i in w.bodies.size():
		var info: Dictionary = w.info[i] if i < w.info.size() else {}
		var note := ""
		if info.get("leak", false):
			note = "  (spills out - not shown; raise walls or lower it)"
		elif info.get("edge", false):
			note = "  (reaches the terrain edge)"
		lines.append("%s Water %d: level %.2f m, %d cells%s" % ["▶" if i == selected_water else " ", i + 1,
			float(w.bodies[i].level), int(info.get("cells", 0)), note])
	_water_info.text = "\n".join(lines) if not lines.is_empty() else "No water yet."
	_show_water_props()
	if t == null:
		return
	_tiling.set_value_no_signal(t.tiling)
	_foliage_info.text = "%d plants painted" % t.foliage_count()
	for i in 4:
		var row := _layer_rows[i]
		(row.preview as TextureRect).texture = t.layer_texture(i)
		(row.name as Label).text = t.layer_paths[i].get_file().get_basename() if t.layer_paths[i] != "" else ["Grass", "Dirt", "Rock", "Sand"][i] + " (colour)"
