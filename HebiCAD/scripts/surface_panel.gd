extends ScrollContainer
## SURFACE mode page (bottom panel). Every face has its own light, transparency and reflectivity, and each
## has a direction. The page shows a 2D graph of the selected face with a circle in the middle: pull the
## circle left and the property points right, pull it up and it points down (double-click resets).
## Transparency and Reflectivity also have a value (0-100; reflectivity 100 = a polished mirror) and the
## falloff from an origin you drag around on the model. The page is picked with the panel's categories.

const MeshObj = preload("res://scripts/mesh_obj.gd")
const NAMES := {"l": "Light", "o": "Transparency", "r": "Reflectivity"}
const KEYS := {"l": "ld", "o": "od", "r": "rd"}

var editor
var page := "o"
var graph: FaceGraph
var graph_title: Label
var graph_read: Label
var reset_btn: Button
var value_box: VBoxContainer
var value_title: Label
var value_slider: HSlider
var value_label: Label
var value_note: Label
var mirror_btn: Button
var falloff_box: VBoxContainer
var light_box: VBoxContainer
var live_check: CheckButton
var strength_slider: HSlider
var strength_label: Label
var radius_slider: HSlider
var radius_label: Label
var curve_option: OptionButton
var invert_check: CheckButton
var _dragging := false
var _value_drag := false
var _into: Container


func setup(ed) -> void:
	editor = ed
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 22)
	add_child(row)

	# The face graph.
	_into = _group(row, 236)
	graph_title = _title("Direction · selected face")
	graph = FaceGraph.new()
	graph.panel = self
	graph.custom_minimum_size = Vector2(236, 150)
	graph.tooltip_text = "Pull the circle: the property points the other way (left pulls it right, up pulls it down).\nDouble-click to reset."
	_into.add_child(graph)
	graph_read = Label.new()
	graph_read.modulate = Color(1, 1, 1, 0.6)
	graph_read.add_theme_font_size_override("font_size", 12)
	graph_read.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	graph_read.custom_minimum_size.x = 236
	_into.add_child(graph_read)

	# Value (transparency / reflectivity).
	value_box = _group(row, 250)
	_into = value_box
	value_title = _title("Value")
	var vrow := _slider_row("Value", 0, 100, 1, editor.surf_value)
	value_slider = vrow[0]
	value_label = vrow[1]
	value_slider.drag_started.connect(func(): _value_drag = true; editor.surface_value_begin())
	value_slider.drag_ended.connect(func(_c): _value_drag = false)
	value_slider.value_changed.connect(_on_value)
	var chips := HFlowContainer.new()
	chips.add_theme_constant_override("h_separation", 6)
	chips.add_theme_constant_override("v_separation", 6)
	_into.add_child(chips)
	var apply := _button(chips, "Apply to selected faces", "All faces if none are selected", func(): editor.apply_surface_value())
	UiTheme.tint_button(apply, UiTheme.PURPLE)
	mirror_btn = _button(chips, "Full: polished mirror", "Reflectivity 100 on the selected faces (all if none): a full mirror, like glass tiles or polished metal", func(): editor.polished_mirror())
	reset_btn = _button(chips, "Reset direction", "Put the circle back in the middle for the selected faces (or double-click the graph)", func(): editor.set_face_dir(KEYS[page], null, true))
	value_note = Label.new()
	value_note.modulate = Color(1, 1, 1, 0.55)
	value_note.add_theme_font_size_override("font_size", 12)
	value_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	value_note.custom_minimum_size.x = 250
	_into.add_child(value_note)

	# Light (per face).
	light_box = _group(row, 280)
	_into = light_box
	_title("Light")
	var ln := Label.new()
	ln.text = "Each face gets its own light. The circle in the middle means the light points straight at the face. Pull it left and the light points right, pull it up and it points down. Faces you leave alone use the scene light."
	ln.modulate = Color(1, 1, 1, 0.6)
	ln.add_theme_font_size_override("font_size", 12)
	ln.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ln.custom_minimum_size.x = 280
	_into.add_child(ln)
	var lrow := HFlowContainer.new()
	_into.add_child(lrow)
	_button(lrow, "Reset to the scene light", "The selected faces use the scene light again", func(): editor.set_face_dir("ld", null, true))

	# Falloff (transparency / reflectivity).
	falloff_box = _group(row, 300)
	_into = falloff_box
	_title("Falloff from origin")
	live_check = CheckButton.new()
	live_check.text = "Live (update while dragging)"
	live_check.focus_mode = Control.FOCUS_NONE
	live_check.tooltip_text = "Values follow the origin and the sliders in real time"
	live_check.toggled.connect(_on_live)
	_into.add_child(live_check)
	var srow := _slider_row("Strength", 0, 100, 1, editor.falloff_strength)
	strength_slider = srow[0]
	strength_label = srow[1]
	strength_slider.drag_started.connect(func(): _drag_start())
	strength_slider.drag_ended.connect(func(_changed): _dragging = false)
	strength_slider.value_changed.connect(_on_strength)
	var rrow := _slider_row("Radius", 0.1, 10.0, 0.1, editor.falloff_radius)
	radius_slider = rrow[0]
	radius_label = rrow[1]
	radius_slider.drag_started.connect(func(): _drag_start())
	radius_slider.drag_ended.connect(func(_changed): _dragging = false)
	radius_slider.value_changed.connect(_on_radius)
	var crow := HBoxContainer.new()
	var cl := Label.new()
	cl.text = "Curve"
	cl.custom_minimum_size.x = 80
	crow.add_child(cl)
	curve_option = OptionButton.new()
	for opt in ["Smooth", "Linear", "Sharp", "Constant"]:
		curve_option.add_item(opt)
	curve_option.focus_mode = Control.FOCUS_NONE
	curve_option.tooltip_text = "How the value fades out from the origin"
	curve_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	curve_option.item_selected.connect(_on_curve)
	crow.add_child(curve_option)
	_into.add_child(crow)
	invert_check = CheckButton.new()
	invert_check.text = "Invert (0 at origin)"
	invert_check.focus_mode = Control.FOCUS_NONE
	invert_check.tooltip_text = "The value is lowest at the origin and grows outward"
	invert_check.toggled.connect(_on_invert)
	_into.add_child(invert_check)
	var brow := HBoxContainer.new()
	brow.add_theme_constant_override("separation", 4)
	_into.add_child(brow)
	var once := _button(brow, "Apply once", "Write the falloff into the faces once (one undo step)", func(): editor.apply_falloff())
	once.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var to_sel := _button(brow, "Origin to selection", "Move the origin to the middle of the selection", func(): editor.origin_to_selection())
	to_sel.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	# How to use it.
	_into = _group(row, 200)
	var hint := Label.new()
	hint.text = "Click a face to pick it (Shift+click adds).\nDrag on the model to move the origin.\nNo selection = whole model."
	hint.modulate = Color(1, 1, 1, 0.55)
	_into.add_child(hint)
	set_page("o")


## Shows the page for "l" (light), "o" (transparency) or "r" (reflectivity).
func set_page(p: String) -> void:
	page = p
	var nm: String = NAMES[p]
	graph_title.text = "%s direction · selected face" % nm
	value_box.visible = p != "l"
	falloff_box.visible = p != "l"
	light_box.visible = p == "l"
	mirror_btn.visible = p == "r"
	value_title.text = "%s value" % nm
	value_note.text = ("100 is a full mirror, like glass tiles or polished metal. " if p == "r" else "0 is solid, 100 is almost clear. ") + "Faces you have not selected keep their own values."
	sync()


## Follows the selection and changes made elsewhere.
func sync() -> void:
	if graph == null:
		return
	var foc = editor.surface_focus()
	if foc != null and page != "l":
		value_slider.set_value_no_signal(foc[0].faces[foc[1]].get(page, 0))
		value_label.text = str(int(value_slider.value))
	graph.queue_redraw()
	graph_read.text = _readout(foc)
	reset_btn.disabled = foc == null


func _readout(foc) -> String:
	if foc == null:
		return "No face selected: click a face on the model."
	var f = foc[0].faces[foc[1]]
	var d = f.get(KEYS[page])
	var nsel: int = editor.surface_targets_selected().size()
	var s := "Face %d of %s" % [foc[1] + 1, foc[0].name]
	if nsel > 1:
		s += " · edits %d selected faces" % nsel
	if d == null:
		return s + " · " + ("uses the scene light" if page == "l" else "%s at its default" % NAMES[page].to_lower())
	var p: Vector2 = -d
	var w := "" if absf(p.x) < 0.1 else ("right" if p.x > 0 else "left")
	var h := "" if absf(p.y) < 0.1 else ("down" if p.y > 0 else "up")
	var parts := PackedStringArray()
	for x in [w, h]:
		if x != "":
			parts.append(x)
	var where := " and ".join(parts)
	return s + " · %s points %s" % [NAMES[page], where if where != "" else "straight out"]


func _group(parent: Control, w: float) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	v.custom_minimum_size.x = w
	parent.add_child(v)
	return v


func _title(t: String) -> Label:
	var l := Label.new()
	l.text = t
	l.modulate = Color(1, 1, 1, 0.6)
	_into.add_child(l)
	return l


func _button(parent: Control, text: String, tip: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(cb)
	UiFx.bouncy(b)
	parent.add_child(b)
	return b


func _slider_row(label: String, mn: float, mx: float, step: float, value: float) -> Array:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var l := Label.new()
	l.text = label
	l.custom_minimum_size.x = 80
	row.add_child(l)
	var s := HSlider.new()
	s.min_value = mn
	s.max_value = mx
	s.step = step
	s.value = value
	s.focus_mode = Control.FOCUS_NONE
	s.tooltip_text = label
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(s)
	var v := Label.new()
	v.text = str(int(value)) if step >= 1.0 else "%.1f" % value
	v.custom_minimum_size.x = 40
	row.add_child(v)
	_into.add_child(row)
	return [s, v]


## The value slider changes the selected faces live (one undo step per drag).
func _on_value(v: float) -> void:
	editor.surf_value = int(v)
	value_label.text = str(int(v))
	editor.set_face_value(page, int(v), not _value_drag)


func _on_strength(v: float) -> void:
	editor.falloff_strength = int(v)
	strength_label.text = str(int(v))
	_live_update()


func _on_radius(v: float) -> void:
	editor.falloff_radius = v
	radius_label.text = "%.1f" % v
	_live_update()


func _on_curve(i: int) -> void:
	editor.falloff_curve = i
	_live_update(true)


func _on_invert(v: bool) -> void:
	editor.falloff_invert = v
	_live_update(true)


func _on_live(on: bool) -> void:
	editor.falloff_live = on
	if on:
		editor.apply_falloff(true)


func _drag_start() -> void:
	_dragging = true
	if editor.falloff_live:
		editor.doc.push_undo()


## Live mode: slider drags share one undo step; single clicks get their own.
func _live_update(discrete := false) -> void:
	if not editor.falloff_live:
		return
	editor.apply_falloff(discrete or not _dragging)


## 2D view of the selected face with the direction circle for the current page.
class FaceGraph extends Control:
	var panel
	var _down := false

	func _rect() -> Rect2:
		var foc = panel.editor.surface_focus()
		var fs := Vector2.ONE
		if foc != null:
			fs = foc[0].face_size(foc[1])
		var pad := 18.0 * UiTheme.ui_scale
		var avail := size - Vector2(pad, pad) * 2.0
		var sc: float = min(avail.x / max(fs.x, 0.001), avail.y / max(fs.y, 0.001))
		var rs := fs * sc
		return Rect2((size - rs) * 0.5, rs)

	func _draw() -> void:
		draw_style_box(UiTheme.bubble(UiTheme.BLACK, 14, Color(0, 0, 0, 0), 0, 0.0), Rect2(Vector2.ZERO, size))
		var font := get_theme_default_font()
		var foc = panel.editor.surface_focus()
		if foc == null:
			var t := "Click a face on the model"
			var fsz := int(14 * UiTheme.ui_scale)
			var tw := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz).x
			draw_string(font, Vector2((size.x - tw) * 0.5, size.y * 0.5 + fsz * 0.35), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, UiTheme.GREY_LIGHT)
			return
		var o = foc[0]
		var f = o.faces[foc[1]]
		var r := _rect()
		# The face itself, drawn the way the shader sees it (x along the first edge, y toward the last corner).
		var coords: PackedVector2Array = o.face_coords(foc[1])
		var poly := PackedVector2Array()
		for c in coords:
			poly.append(r.position + c * r.size)
		if poly.size() >= 3:
			draw_colored_polygon(poly, Color(f.c, 0.35))
			var closed := poly.duplicate()
			closed.append(poly[0])
			draw_polyline(closed, Color(1, 1, 1, 0.55), 2.0, true)
		var gc := Color(1, 1, 1, 0.1)
		for i in range(1, 4):
			draw_line(Vector2(r.position.x + r.size.x * i / 4.0, r.position.y), Vector2(r.position.x + r.size.x * i / 4.0, r.end.y), gc)
			draw_line(Vector2(r.position.x, r.position.y + r.size.y * i / 4.0), Vector2(r.end.x, r.position.y + r.size.y * i / 4.0), gc)
		var cen := r.get_center()
		draw_line(Vector2(cen.x, r.position.y), Vector2(cen.x, r.end.y), Color(1, 1, 1, 0.3), 1.5)
		draw_line(Vector2(r.position.x, cen.y), Vector2(r.end.x, cen.y), Color(1, 1, 1, 0.3), 1.5)
		var d = f.get(KEYS[panel.page])
		var cpos := cen
		if d != null:
			cpos = cen + (d as Vector2) * r.size * 0.5
			# Arrow from the middle to where the property points: the side opposite the circle.
			var tip := cen - (d as Vector2) * r.size * 0.5
			if tip.distance_to(cen) > 6.0:
				var yel := Color("ffcf4a")
				draw_line(cen, tip, yel, 3.0, true)
				var ang := (tip - cen).angle()
				var hl := 11.0 * UiTheme.ui_scale
				draw_colored_polygon(PackedVector2Array([tip, tip - Vector2(hl, 0).rotated(ang - 0.45), tip - Vector2(hl, 0).rotated(ang + 0.45)]), yel)
		var rad := 12.0 * UiTheme.ui_scale
		draw_circle(cpos, rad, UiTheme.PURPLE if d != null else Color(UiTheme.PURPLE, 0.35))
		draw_arc(cpos, rad, 0, TAU, 32, UiTheme.TEXT, 2.0, true)

	func _gui_input(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
			if e.pressed and e.double_click:
				panel.editor.set_face_dir(KEYS[panel.page], null, true)
				_down = false
			elif e.pressed:
				_down = true
				_place(e.position, true)
			else:
				_down = false
			accept_event()
		elif e is InputEventMouseMotion and _down:
			_place(e.position, false)
			accept_event()

	func _place(pos: Vector2, first: bool) -> void:
		if panel.editor.surface_focus() == null:
			return
		var r := _rect()
		var v := (pos - r.get_center()) / (r.size * 0.5)
		if v.length() > 1.0:
			v = v.normalized()
		panel.editor.set_face_dir(KEYS[panel.page], v, first)
