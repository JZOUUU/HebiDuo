extends PanelContainer
## Bottom panel, laid out like Hebiko's Build / Decorate panel: the mode switch (Model, Paint, Nodes,
## Surface) on the left, then the mode's tool column, its categories and a strip that shows the
## chosen category's page. Drag the top edge to resize it, drag the bars between the sections to
## resize the tool / category buttons (double-click resets). Narrow windows: icons only; very narrow
## windows: two rows, with the tools behind a Tools button.

signal mode_picked(m: String)
signal cat_changed(m: String, c: String)

const TOOL_PX := 34.0
const CAT_PX := 70.0
const MIN_HEIGHT := 150.0
const DEFAULT_HEIGHT := 210.0
const MODES := [
	["model", "Model", "Model (Tab): four views, shapes and mesh tools"],
	["paint", "Paint", "Paint (Tab): pencil, bucket, face colour, picker and UVs"],
	["nodes", "Nodes", "Nodes (Tab): build a texture from a node graph"],
	["surface", "Surface", "Surface (Tab): transparency and reflectivity per face"],
]

var mode := "model"
var cats := {}            # mode -> [[name, icon, tip], ...]
var cat := {}             # mode -> current category
var _pages := {}          # "mode/cat" -> [control, hint]
var _tools := {}          # mode -> [Button]
var preferred_height := DEFAULT_HEIGHT
var panel_height := DEFAULT_HEIGHT
var _cap := -1.0
var tool_px := TOOL_PX
var cat_px := CAT_PX
var narrow := false
var compact := false

var puck: BoxContainer
var puck_row: HBoxContainer
var tools_grid: GridContainer
var _outer: VBoxContainer
var _row: HBoxContainer
var _modes_box: BoxContainer
var _mode_btns := {}
var _cats: GridContainer
var _cat_btns := {}
var _strip: VBoxContainer
var _title: Label
var _hint: Label
var _body: PanelContainer
var _splits: Array[Control] = []
var _tools_btn: Button
var _tools_pop: PopupPanel
var _tools_pop_box: VBoxContainer

var _card: PanelContainer
var _card_tex: TextureRect
var _card_name: Label
var _card_info: Label
var _card_hint: Label


func build() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size.y = panel_height
	_outer = VBoxContainer.new()
	_outer.add_theme_constant_override("separation", 4)
	add_child(_outer)
	# Drag handle on the top edge.
	var handle := Panel.new()
	handle.custom_minimum_size = Vector2(90, 7)
	handle.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	handle.mouse_default_cursor_shape = Control.CURSOR_VSIZE
	handle.tooltip_text = "Drag to resize the panel · double-click to reset"
	handle.add_theme_stylebox_override("panel", UiTheme.bubble(Color(1, 1, 1, 0.12), 4, Color(0, 0, 0, 0), 0, 0.0))
	handle.gui_input.connect(_on_handle_input)
	handle.mouse_entered.connect(func() -> void: handle.modulate = UiTheme.GREEN)
	handle.mouse_exited.connect(func() -> void: handle.modulate = Color.WHITE)
	_outer.add_child(handle)

	_row = HBoxContainer.new()
	_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_row.add_theme_constant_override("separation", 4)
	_outer.add_child(_row)
	puck = BoxContainer.new()
	puck.vertical = true
	puck.add_theme_constant_override("separation", 6)
	_row.add_child(puck)
	_modes_box = BoxContainer.new()
	_modes_box.vertical = true
	_modes_box.add_theme_constant_override("separation", 4)
	puck.add_child(_modes_box)
	var group := ButtonGroup.new()
	for m: Array in MODES:
		var b := Button.new()
		b.text = m[1]
		b.set_meta("label", m[1])
		b.tooltip_text = m[2]
		b.toggle_mode = true
		b.button_group = group
		b.focus_mode = Control.FOCUS_NONE
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.button_pressed = m[0] == mode
		b.set_meta("no_scale", true)
		_style_toggle(b, mode_color(m[0]))
		b.pressed.connect(func() -> void: mode_picked.emit(m[0]))
		UiFx.bouncy(b)
		_modes_box.add_child(b)
		_mode_btns[m[0]] = b
	puck_row = HBoxContainer.new()
	puck_row.add_theme_constant_override("separation", 4)
	puck.add_child(puck_row)
	_tools_btn = Button.new()
	_tools_btn.text = "Tools"
	_tools_btn.tooltip_text = "This mode's tools"
	_tools_btn.focus_mode = Control.FOCUS_NONE
	_tools_btn.set_meta("icon_id", "tools")
	_tools_btn.visible = false
	_tools_btn.pressed.connect(_open_tools_popup)
	puck.add_child(_tools_btn)

	_row.add_child(_make_split("none"))
	tools_grid = GridContainer.new()
	tools_grid.columns = 3
	tools_grid.add_theme_constant_override("h_separation", 5)
	tools_grid.add_theme_constant_override("v_separation", 5)
	tools_grid.set_meta("no_scale", true)
	_row.add_child(tools_grid)
	_row.add_child(_make_split("tool"))
	_cats = GridContainer.new()
	_cats.add_theme_constant_override("h_separation", 5)
	_cats.add_theme_constant_override("v_separation", 5)
	_row.add_child(_cats)
	_row.add_child(_make_split("cat"))

	_strip = VBoxContainer.new()
	_strip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_strip.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_strip.add_theme_constant_override("separation", 6)
	_row.add_child(_strip)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	_strip.add_child(head)
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 16)
	head.add_child(_title)
	_hint = Label.new()
	_hint.modulate = Color(1, 1, 1, 0.55)
	_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hint.clip_text = true
	_hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	head.add_child(_hint)
	_body = PanelContainer.new()
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_theme_stylebox_override("panel", UiTheme.bubble(UiTheme.BLACK, 16, Color(0, 0, 0, 0), 0, 8.0))
	_strip.add_child(_body)

	_tools_pop = PopupPanel.new()
	_tools_pop_box = VBoxContainer.new()
	_tools_pop.add_child(_tools_pop_box)
	add_child(_tools_pop)
	_build_card()
	for m: Array in MODES:
		cat[m[0]] = ""
		_tools[m[0]] = []
		cats[m[0]] = []
	apply_sizes()


static func mode_color(m: String) -> Color:
	return UiTheme.GREEN if m == "model" else UiTheme.PURPLE


func accent() -> Color:
	return mode_color(mode)


func _style_toggle(b: BaseButton, col: Color) -> void:
	b.add_theme_stylebox_override("pressed", UiTheme.bubble(col.darkened(0.6), 14, col, 2, 8.0))
	b.add_theme_stylebox_override("hover_pressed", UiTheme.bubble(col.darkened(0.5), 14, col.lightened(0.2), 2, 8.0))


# ---------------------------------------------------------------- filling the panel (by the app)

## A tool button that shows only in mode `m`.
func add_tool(m: String, b: Button) -> void:
	b.set_meta("no_scale", true)
	_tools[m].append(b)
	tools_grid.add_child(b)
	b.visible = m == mode
	UiFx.bouncy(b)


## A category of mode `m` and the page shown in the strip when it is picked.
func add_category(m: String, name: String, icon: String, tip: String, page: Control, hint := "") -> void:
	cats[m].append([name, icon, tip])
	# Pages scroll instead of pushing the panel wider or taller than small windows.
	var holder := page
	if page is ScrollContainer:
		pass
	elif page.get_parent() is ScrollContainer and page.get_parent().get_parent() == _body:
		holder = page.get_parent()
	else:
		holder = ScrollContainer.new()
		holder.add_child(page)
		page.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	holder.visible = false
	_pages[m + "/" + name] = [holder, hint]
	if holder.get_parent() == null:
		_body.add_child(holder)  # one page may serve several categories (Surface)
	if cat[m] == "":
		cat[m] = name


func page(m: String, name: String) -> Control:
	return _pages[m + "/" + name][0] if _pages.has(m + "/" + name) else null


# ---------------------------------------------------------------- modes and categories

func set_mode(m: String) -> void:
	mode = m
	for k in _mode_btns:
		(_mode_btns[k] as Button).set_pressed_no_signal(k == m)
	for k in _tools:
		for b: Button in _tools[k]:
			b.visible = k == m
	_rebuild_cats()
	_show_page()
	_update_look()


func select_cat(name: String, emit := true) -> void:
	cat[mode] = name
	for k in _cat_btns:
		(_cat_btns[k] as Button).set_pressed_no_signal(k == name)
	_show_page()
	if emit:
		cat_changed.emit(mode, name)


## Selects a category without telling the app (to follow state changed elsewhere).
func show_cat(m: String, name: String) -> void:
	cat[m] = name
	if m == mode:
		select_cat(name, false)


func _rebuild_cats() -> void:
	for c in _cats.get_children():
		_cats.remove_child(c)
		c.queue_free()
	_cat_btns.clear()
	var group := ButtonGroup.new()
	for c: Array in cats[mode]:
		var b := Button.new()
		b.text = c[0]
		b.tooltip_text = c[2]
		b.set_meta("icon_id", c[1])
		b.set_meta("no_scale", true)
		b.toggle_mode = true
		b.button_group = group
		b.focus_mode = Control.FOCUS_NONE
		b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		b.clip_text = true
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART  # "Mesh tools" wraps instead of being cut off
		b.button_pressed = c[0] == cat[mode]
		_style_toggle(b, accent())
		b.pressed.connect(select_cat.bind(c[0]))
		UiFx.bouncy(b)
		_cats.add_child(b)
		_cat_btns[c[0]] = b
	_cats.columns = cats[mode].size() if compact else maxi(1, int(ceil(cats[mode].size() / 2.0)))
	apply_sizes()


func _show_page() -> void:
	var key: String = mode + "/" + String(cat[mode])
	for k in _pages:
		(_pages[k][0] as Control).visible = false
	if _pages.has(key):
		(_pages[key][0] as Control).visible = true
	_title.text = String(cat[mode])
	_hint.text = String(_pages[key][1]) if _pages.has(key) else ""


func _update_look() -> void:
	var col := accent()
	var sb := UiTheme.bubble(UiTheme.GREY_DARK, 18, Color(1, 1, 1, 0.05), 1, 10.0)
	sb.border_width_top = maxi(2, int(round(3 * UiTheme.ui_scale)))
	sb.border_color = col
	sb.shadow_color = Color(0, 0, 0, 0.35)
	sb.shadow_size = 8
	add_theme_stylebox_override("panel", sb)
	if _card != null:
		var cs := UiTheme.bubble(UiTheme.GREY_DARK, 18, col, 2, 10.0)
		cs.shadow_color = Color(0, 0, 0, 0.5)
		cs.shadow_size = 10
		_card.add_theme_stylebox_override("panel", cs)


# ---------------------------------------------------------------- sizes, narrow and compact layouts

## Sizes that depend on the UI scale and on the user's section sizes. Called after the theme is rebuilt.
func apply_sizes() -> void:
	var k := UiTheme.ui_scale
	var col := UiTheme.TEXT
	for m in _mode_btns:
		var b: Button = _mode_btns[m]
		b.icon = UiIcons.texture(m, int(round(20 * k)), col)
		b.text = "" if (compact or narrow) else String(b.get_meta("label"))
		b.custom_minimum_size = Vector2(0, 32 * k).round()
	_modes_box.set_meta("no_scale", true)
	puck.set_meta("no_scale", true)
	puck.custom_minimum_size.x = 0.0 if (compact or narrow) else round(118 * k)
	for c in tools_grid.get_children():
		if c is Button:
			var b := c as Button
			b.custom_minimum_size = Vector2.ONE * round(tool_px * k)
			b.expand_icon = true
			b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
			if b.has_meta("icon_id"):
				b.icon = UiIcons.texture(String(b.get_meta("icon_id")), int(round(tool_px * 0.55 * k)), col)
	var cat_w := cat_px
	if narrow and is_equal_approx(cat_px, CAT_PX):
		cat_w = 48.0
	var labels := cat_w >= 58.0 and not compact
	for name in _cat_btns:
		var b: Button = _cat_btns[name]
		if compact:
			b.custom_minimum_size = Vector2(40, 34) * k
			b.text = ""
			b.icon = UiIcons.texture(String(b.get_meta("icon_id")), int(round(18 * k)), col)
			continue
		b.custom_minimum_size = (Vector2(cat_w, cat_w + 2.0) * k).round()
		b.text = name if labels else ""
		b.add_theme_font_size_override("font_size", int(round(clampf(cat_w * 0.16, 9.0, 13.0) * k)))
		b.icon = UiIcons.texture(String(b.get_meta("icon_id")), int(round(minf(cat_w * 0.36, 30.0) * k)), col)
	_tools_btn.icon = UiIcons.texture("tools", int(round(16 * k)), col)
	for s in _splits:
		s.set_meta("no_scale", true)
		s.custom_minimum_size.x = round(8 * k)
		s.visible = not compact
	if _card_tex != null:
		_card_tex.custom_minimum_size = Vector2.ONE * round(84 * k)
		_card_name.add_theme_font_size_override("font_size", int(round(15 * k)))
		_card_info.add_theme_font_size_override("font_size", int(round(12 * k)))
		_card_hint.add_theme_font_size_override("font_size", int(round(11 * k)))
	_update_look()


## Smaller windows: categories and mode buttons show icons only.
func set_narrow(on: bool) -> void:
	if on == narrow:
		return
	narrow = on
	apply_sizes()


## Very narrow windows: two rows (modes + categories on top, the page below); tools behind a button.
func set_compact(on: bool) -> void:
	if on == compact:
		return
	compact = on
	if on:
		_strip.reparent(_outer, false)
		tools_grid.reparent(_tools_pop_box, false)
		tools_grid.columns = 4
	else:
		_tools_pop.hide()
		tools_grid.reparent(_row, false)
		_row.move_child(tools_grid, 2)
		tools_grid.columns = 3
		_strip.reparent(_row, false)
	# Two-row layout: mode buttons in one row with the Tools button, next to the categories.
	puck.vertical = not on
	_modes_box.vertical = not on
	_tools_btn.visible = on
	puck_row.visible = not on
	_rebuild_cats()
	fit()


func _open_tools_popup() -> void:
	var r := _tools_btn.get_global_rect()
	_tools_pop.reset_size()
	var sz := _tools_pop.get_contents_minimum_size()
	_tools_pop.popup(Rect2i(Vector2i(int(r.position.x), int(r.position.y - sz.y - 12)), Vector2i.ZERO))


## Thin handle between the panel's sections: drag to resize the tool / category buttons, double-click resets.
func _make_split(kind: String) -> Control:
	var s := Panel.new()
	s.custom_minimum_size.x = 8
	s.size_flags_vertical = Control.SIZE_FILL
	s.add_theme_stylebox_override("panel", UiTheme.bubble(Color(1, 1, 1, 0.06), 3, Color(0, 0, 0, 0), 0, 0.0))
	if kind != "none":
		s.mouse_default_cursor_shape = Control.CURSOR_HSIZE
		s.tooltip_text = ("Drag to resize the tool buttons" if kind == "tool" else "Drag to resize the category buttons") + " · double-click to reset"
		s.mouse_entered.connect(func() -> void:
			s.add_theme_stylebox_override("panel", UiTheme.bubble(Color(UiTheme.GREEN, 0.55), 3, Color(0, 0, 0, 0), 0, 0.0)))
		s.mouse_exited.connect(func() -> void:
			s.add_theme_stylebox_override("panel", UiTheme.bubble(Color(1, 1, 1, 0.06), 3, Color(0, 0, 0, 0), 0, 0.0)))
		s.gui_input.connect(_on_split_input.bind(kind))
	else:
		s.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_splits.append(s)
	return s


func _on_split_input(event: InputEvent, kind: String) -> void:
	var k := UiTheme.ui_scale
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.double_click:
			if kind == "tool":
				tool_px = TOOL_PX
			else:
				cat_px = CAT_PX
			apply_sizes()
	elif event is InputEventMouseMotion and (event as InputEventMouseMotion).button_mask & MOUSE_BUTTON_MASK_LEFT:
		var dx := (event as InputEventMouseMotion).relative.x / k
		if kind == "tool":
			tool_px = clampf(tool_px + dx / maxf(tools_grid.columns, 1), 26.0, 60.0)
		else:
			cat_px = clampf(cat_px + dx / maxf(_cats.columns, 1), 38.0, 110.0)
		apply_sizes()


# ---------------------------------------------------------------- height

## Shows the preferred height scaled to the UI, limited to what the window has room for.
func fit(cap := -1.0) -> void:
	if cap > 0.0:
		_cap = cap
	var mn := MIN_HEIGHT * UiTheme.ui_scale
	panel_height = clampf(preferred_height * UiTheme.ui_scale, mn, _max_height())
	custom_minimum_size.y = panel_height


func _max_height() -> float:
	var cap := _cap if _cap > 0.0 else get_viewport_rect().size.y * 0.55
	return maxf(MIN_HEIGHT * UiTheme.ui_scale, cap)


func _on_handle_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and (event as InputEventMouseButton).double_click:
		preferred_height = DEFAULT_HEIGHT
		fit()
	elif event is InputEventMouseMotion and (event as InputEventMouseMotion).button_mask & MOUSE_BUTTON_MASK_LEFT:
		panel_height = clampf(panel_height - (event as InputEventMouseMotion).relative.y, MIN_HEIGHT * UiTheme.ui_scale, _max_height())
		custom_minimum_size.y = panel_height
		preferred_height = panel_height / UiTheme.ui_scale


# ---------------------------------------------------------------- hover card

func _build_card() -> void:
	_card = PanelContainer.new()
	_card.top_level = true
	_card.visible = false
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.z_index = 50
	_card.set_meta("no_scale", true)
	add_child(_card)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.add_child(h)
	_card_tex = TextureRect.new()
	_card_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_card_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_card_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card_tex.set_meta("no_scale", true)
	h.add_child(_card_tex)
	var v := VBoxContainer.new()
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_theme_constant_override("separation", 2)
	h.add_child(v)
	_card_name = Label.new()
	_card_info = Label.new()
	_card_info.modulate = Color(1, 1, 1, 0.75)
	_card_hint = Label.new()
	_card_hint.modulate = Color(1, 1, 1, 0.5)
	for l: Label in [_card_name, _card_info, _card_hint]:
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		l.set_meta("no_scale", true)
		v.add_child(l)


func show_card(tex: Texture2D, title: String, info: String, hint: String) -> void:
	_card_tex.texture = tex
	_card_name.text = title
	_card_info.text = info
	_card_hint.text = hint
	_card.reset_size()
	_card.visible = true
	var vs := get_viewport_rect().size
	var mp := get_global_mouse_position()
	var sz := _card.get_combined_minimum_size()
	_card.position = Vector2(clampf(mp.x - sz.x * 0.5, 8.0, vs.x - sz.x - 8.0), maxf(8.0, global_position.y - sz.y - 10.0))
	UiFx.pop_in(_card)


func hide_card() -> void:
	if _card != null:
		_card.visible = false
