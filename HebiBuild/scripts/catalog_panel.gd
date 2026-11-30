class_name CatalogPanel
extends PanelContainer
## Bottom Build / Decorate panel: mode switch, tool buttons, category buttons and a thumbnail strip
## with a hover card. Build = structure (walls, doors, floors, stairs, roofs, kit pieces, terrain, water),
## Decorate = everything else. compact = embedded elsewhere (the inventory): only modes, categories and models.

signal asset_chosen(asset: Dictionary)
signal layout_changed
signal mode_changed(mode: String)
## A category tab was picked by the user (tool tabs like Terrain / Water / Environment included).
signal tab_changed(mode: String, tab: String)

const MAX_ITEMS := 800
const MIN_ICON := 48
const MAX_ICON := 256
const MIN_HEIGHT := 160.0
## Space an item needs on top of its icon (label lines + padding).
const ITEM_EXTRA := 46.0
const TOOL_PX := 34.0
const CAT_PX := 66.0
const MODE_COL := {"build": UiTheme.GREEN, "decorate": UiTheme.PURPLE}

var panel_height := 290.0
## The height the user chose (at 1x UI scale); the shown height may be smaller on small windows.
var preferred_height := 290.0
var _cap := -1.0
var icon_size := 88
## Size of the tool buttons and category buttons at 1x (dragged with the handles between the sections).
var tool_px := TOOL_PX
var cat_px := CAT_PX
var narrow := false
var compact := false

var library: AssetLibrary
var thumbs: Thumbnailer
var mode := "build"
var tabs := {"build": "Walls", "decorate": "Furniture"}
## Filled by the app: height level, first person, etc. (left of the tools).
var puck: VBoxContainer
## Filled by the app: gizmo and edit buttons.
var tools_grid: GridContainer

var _mode_btns := {}
var _mode_tools := {}
var _cats: GridContainer
var _cat_btns := {}
var _cats_box: Control
var _tools_box: Control
var _title: Label
var _search: LineEdit
var _list: ItemList
var _count: Label
var _pack: OptionButton
var _pack_filter := ""
var _size_label: Label
var _size_slider: HSlider
var _page_lbl: Label
var _pager: Array[Control] = []
var _head_extra: HBoxContainer
var _tab_buttons := {}
var _pane: PanelContainer
var _panes := {}
var _index_by_path := {}
var _splits: Array[Control] = []
var _drag_split := ""

var _card: PanelContainer
var _card_tex: TextureRect
var _card_name: Label
var _card_info: Label
var _card_hint: Label
var _hover_idx := -1
var _hover_t := 0.0


## compact = embedded somewhere else (inventory): no resize handle, size set by the parent.
func build(lib: AssetLibrary, th: Thumbnailer, p_compact := false) -> void:
	library = lib
	thumbs = th
	compact = p_compact
	mouse_filter = Control.MOUSE_FILTER_STOP
	if not compact:
		custom_minimum_size.y = panel_height
	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 4)
	add_child(outer)

	# Drag handle on the top edge to resize the panel.
	var handle := Panel.new()
	handle.visible = not compact
	handle.custom_minimum_size = Vector2(90, 7)
	handle.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	handle.mouse_default_cursor_shape = Control.CURSOR_VSIZE
	handle.tooltip_text = "Drag to resize the panel"
	handle.add_theme_stylebox_override("panel", UiTheme.bubble(Color(1, 1, 1, 0.12), 4, Color(0, 0, 0, 0), 0, 0.0))
	handle.gui_input.connect(_on_handle_input)
	handle.mouse_entered.connect(func() -> void: handle.modulate = UiTheme.GREEN)
	handle.mouse_exited.connect(func() -> void: handle.modulate = Color.WHITE)
	outer.add_child(handle)

	var strip := VBoxContainer.new()
	strip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	strip.size_flags_vertical = Control.SIZE_EXPAND_FILL
	strip.add_theme_constant_override("separation", 6)

	if compact:
		var head := HBoxContainer.new()
		head.add_theme_constant_override("separation", 6)
		outer.add_child(head)
		var mb := HBoxContainer.new()
		head.add_child(mb)
		_build_mode_buttons(mb)
		var sc := ScrollContainer.new()
		sc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		sc.custom_minimum_size.y = 40
		head.add_child(sc)
		_cats = GridContainer.new()
		_cats.columns = 99
		sc.add_child(_cats)
		_cats_box = sc
		outer.add_child(strip)
	else:
		var row := HBoxContainer.new()
		row.size_flags_vertical = Control.SIZE_EXPAND_FILL
		row.add_theme_constant_override("separation", 4)
		outer.add_child(row)
		puck = VBoxContainer.new()
		puck.alignment = BoxContainer.ALIGNMENT_BEGIN
		puck.add_theme_constant_override("separation", 6)
		puck.custom_minimum_size.x = 118
		row.add_child(puck)
		var mbox := VBoxContainer.new()
		mbox.add_theme_constant_override("separation", 4)
		puck.add_child(mbox)
		_build_mode_buttons(mbox)
		row.add_child(_make_split("none"))
		tools_grid = GridContainer.new()
		tools_grid.columns = 3
		tools_grid.add_theme_constant_override("h_separation", 5)
		tools_grid.add_theme_constant_override("v_separation", 5)
		_tools_box = tools_grid
		row.add_child(tools_grid)
		row.add_child(_make_split("tool"))
		_cats = GridContainer.new()
		_cats.add_theme_constant_override("h_separation", 5)
		_cats.add_theme_constant_override("v_separation", 5)
		_cats_box = _cats
		row.add_child(_cats)
		row.add_child(_make_split("cat"))
		row.add_child(strip)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 6)
	strip.add_child(top)
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 16)
	_title.clip_text = true
	_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_title.custom_minimum_size.x = 70
	top.add_child(_title)
	_count = Label.new()
	_count.modulate = Color(1, 1, 1, 0.6)
	_count.clip_text = true
	top.add_child(_count)
	_head_extra = HBoxContainer.new()
	top.add_child(_head_extra)
	_search = LineEdit.new()
	_search.placeholder_text = "Search models (e.g. chair, wall, door)..."
	_search.clear_button_enabled = true
	_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search.custom_minimum_size.x = 80
	_search.text_changed.connect(func(_t: String) -> void: _refresh_list())
	_search.text_submitted.connect(func(_t: String) -> void: _search.release_focus())  # Enter = done typing
	top.add_child(_search)
	_pack = OptionButton.new()
	_pack.focus_mode = Control.FOCUS_NONE
	_pack.tooltip_text = "Show one pack folder only"
	_pack.fit_to_longest_item = false
	_pack.custom_minimum_size.x = 100
	_pack.clip_text = true
	_pack.set_meta("no_scale", true)
	_pack.item_selected.connect(func(i: int) -> void:
		_pack_filter = String(_pack.get_item_metadata(i))
		_refresh_list())
	top.add_child(_pack)
	_size_label = Label.new()
	_size_label.text = "Size"
	top.add_child(_size_label)
	_size_slider = HSlider.new()
	_size_slider.min_value = MIN_ICON
	_size_slider.max_value = MAX_ICON
	_size_slider.step = 4
	_size_slider.custom_minimum_size.x = 80
	_size_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_size_slider.focus_mode = Control.FOCUS_NONE
	_size_slider.tooltip_text = "Thumbnail size (Ctrl+Wheel over the thumbnails)"
	_size_slider.value = icon_size
	_size_slider.value_changed.connect(func(v: float) -> void: set_icon_size(int(v)))
	top.add_child(_size_slider)
	var prev := _icon_button("left", "Previous page", func() -> void: _page(-1))
	_page_lbl = Label.new()
	_page_lbl.modulate = Color(1, 1, 1, 0.6)
	var next := _icon_button("right", "Next page", func() -> void: _page(1))
	top.add_child(prev)
	top.add_child(_page_lbl)
	top.add_child(next)
	_pager = [prev, _page_lbl, next]

	_list = ItemList.new()
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.icon_mode = ItemList.ICON_MODE_TOP
	_list.max_columns = 0
	_list.same_column_width = true
	_list.max_text_lines = 2
	_list.allow_search = false
	_list.focus_mode = Control.FOCUS_NONE
	_list.item_clicked.connect(_on_item_clicked)
	_list.gui_input.connect(_on_list_input)
	_list.mouse_exited.connect(_hide_card)
	strip.add_child(_list)
	_apply_icon_size()

	_pane = PanelContainer.new()
	_pane.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_pane.add_theme_stylebox_override("panel", UiTheme.bubble(UiTheme.BLACK, 16, Color(0, 0, 0, 0), 0, 8.0))
	_pane.visible = false
	strip.add_child(_pane)

	if not compact:
		_build_card()
	thumbs.thumbnail_ready.connect(_on_thumb)
	library.changed.connect(rebuild)
	_rebuild_cats()
	_update_mode_look()
	apply_sizes()


# =============================================================================
# Pieces
# =============================================================================

func _build_mode_buttons(parent: Control) -> void:
	var group := ButtonGroup.new()
	for m in ["build", "decorate"]:
		var b := Button.new()
		b.text = "Build" if m == "build" else "Decorate"
		b.tooltip_text = "Build: walls, doors, windows, floors, stairs, roofs, columns, fences, kit pieces, terrain, water" \
			if m == "build" else "Decorate: furniture, lights, environment, plants, props, signs, sounds"
		b.toggle_mode = true
		b.button_group = group
		b.focus_mode = Control.FOCUS_NONE
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.button_pressed = m == mode
		b.pressed.connect(set_mode.bind(m))
		b.set_meta("no_scale", true)
		_style_toggle(b, MODE_COL[m])
		UiFx.bouncy(b)
		parent.add_child(b)
		_mode_btns[m] = b


func _style_toggle(b: BaseButton, col: Color) -> void:
	b.add_theme_stylebox_override("pressed", UiTheme.bubble(col.darkened(0.6), 14, col, 2, 8.0))
	b.add_theme_stylebox_override("hover_pressed", UiTheme.bubble(col.darkened(0.5), 14, col.lightened(0.2), 2, 8.0))


func _icon_button(icon: String, tip: String, cb: Callable) -> Button:
	var b := Button.new()
	b.set_meta("icon_id", icon)
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.expand_icon = true
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.set_meta("no_scale", true)
	b.pressed.connect(cb)
	return b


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
			layout_changed.emit()
		elif mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed and _drag_split != "":
			_drag_split = ""
			layout_changed.emit()
		elif mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			_drag_split = kind
	elif event is InputEventMouseMotion and (event as InputEventMouseMotion).button_mask & MOUSE_BUTTON_MASK_LEFT:
		var dx := (event as InputEventMouseMotion).relative.x / k
		if kind == "tool":
			tool_px = clampf(tool_px + dx / maxf(tools_grid.columns, 1), 26.0, 60.0)
		else:
			cat_px = clampf(cat_px + dx / maxf(_cats.columns, 1), 38.0, 110.0)
		apply_sizes()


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
	_card_hint.text = "Click to place · Shift+Click: place once / keep placing · R rotates"
	for l: Label in [_card_name, _card_info, _card_hint]:
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		l.set_meta("no_scale", true)
		v.add_child(l)


# =============================================================================
# Modes, tabs and tool panes
# =============================================================================

func set_mode(m: String, emit := true) -> void:
	if not AssetSort.TABS.has(m):
		return
	var changed := m != mode
	mode = m
	if _mode_btns.has(m):
		(_mode_btns[m] as Button).set_pressed_no_signal(true)
		for k in _mode_btns:
			(_mode_btns[k] as Button).set_pressed_no_signal(k == m)
	_pack_filter = ""
	_rebuild_cats()
	_update_mode_look()
	_refresh_list()
	if emit:
		if changed:
			UiFx.bounce(_cats_box, 1.03)
		mode_changed.emit(m)
		tab_changed.emit(mode, tabs[mode])


## Selects a tab without telling the app (used to follow hotkeys like T).
func show_tab(m: String, tab: String) -> void:
	tabs[m] = tab
	if m != mode:
		set_mode(m, false)
	else:
		_rebuild_cats()
		_refresh_list()


func select_tab(tab: String) -> void:
	tabs[mode] = tab
	_pack_filter = ""
	_search.text = ""
	_rebuild_cats()
	_refresh_list()
	tab_changed.emit(mode, tab)


func current_tab() -> String:
	return tabs[mode]


## Buttons in `tools_grid` (or anywhere) that only show in one mode: {"build": [..], "decorate": [..]}.
func set_mode_tools(map: Dictionary) -> void:
	_mode_tools = map
	_update_mode_look()


## A page shown in place of the thumbnails for a tool tab (Terrain, Water, Environment).
func register_pane(tab: String, c: Control) -> void:
	_panes[tab] = c
	c.visible = false
	if c.get_parent() == null:
		_pane.add_child(c)
	_refresh_list()


## An extra button in the strip header, shown only on one tab (e.g. Plants > Foliage brush).
func register_tab_button(tab: String, b: Control) -> void:
	_tab_buttons[b] = tab
	_head_extra.add_child(b)
	b.visible = tabs[mode] == tab


func _update_mode_look() -> void:
	var col: Color = MODE_COL[mode]
	if not compact:
		var sb := UiTheme.bubble(UiTheme.GREY_DARK, 18, Color(1, 1, 1, 0.05), 1, 10.0)
		sb.border_width_top = maxi(2, int(round(3 * UiTheme.ui_scale)))
		sb.border_color = col
		sb.shadow_color = Color(0, 0, 0, 0.35)
		sb.shadow_size = 8
		add_theme_stylebox_override("panel", sb)
	for m in _mode_tools:
		for c: Control in _mode_tools[m]:
			if is_instance_valid(c):
				c.visible = m == mode
	if _card != null:
		var cs := UiTheme.bubble(UiTheme.GREY_DARK, 18, col, 2, 10.0)
		cs.shadow_color = Color(0, 0, 0, 0.5)
		cs.shadow_size = 10
		_card.add_theme_stylebox_override("panel", cs)


func _rebuild_cats() -> void:
	if _cats == null:
		return
	for c in _cats.get_children():
		_cats.remove_child(c)
		c.queue_free()
	_cat_btns.clear()
	var group := ButtonGroup.new()
	var n := 0
	var counts := _tab_counts()
	for t: Array in AssetSort.TABS[mode]:
		var tab: String = t[0]
		var tool: bool = t[2] == "tool"
		if compact and tool:
			continue
		var b := Button.new()
		b.text = tab
		b.set_meta("icon_id", t[1])
		b.set_meta("no_scale", true)
		b.tooltip_text = tab + ("" if tool else "  (%d models)" % int(counts.get(tab, 0)))
		b.toggle_mode = true
		b.button_group = group
		b.focus_mode = Control.FOCUS_NONE
		b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP if not compact else VERTICAL_ALIGNMENT_CENTER
		if compact:
			b.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		b.clip_text = true
		b.button_pressed = tab == tabs[mode]
		_style_toggle(b, MODE_COL[mode])
		if tool:
			b.add_theme_stylebox_override("normal", UiTheme.bubble(Color(0, 0, 0, 0), 14, UiTheme.GREY_MID, 2, 8.0))
		b.pressed.connect(select_tab.bind(tab))
		_cats.add_child(b)
		_cat_btns[tab] = b
		n += 1
	if not compact:
		_cats.columns = int(ceil(n / (3.0 if tight else 2.0)))  # 3 rows on very narrow screens
	apply_sizes()


func _tab_counts() -> Dictionary:
	var counts := {}
	if library == null:
		return counts
	for a in library.assets:
		if String(a.get("mode", "")) == mode:
			counts[a.tab] = int(counts.get(a.tab, 0)) + 1
	return counts


## Sizes that depend on the UI scale and on the user's section sizes. Called after the theme is rescaled.
func apply_sizes() -> void:
	var k := UiTheme.ui_scale
	var col := UiTheme.TEXT
	for m in _mode_btns:
		var b: Button = _mode_btns[m]
		b.icon = UiIcons.texture(m, int(round(20 * k)), col)
		b.custom_minimum_size = Vector2(0, 34 * k).round()
	if puck != null:
		puck.custom_minimum_size.x = round(118 * k)
		puck.set_meta("no_scale", true)
	if tools_grid != null:
		tools_grid.set_meta("no_scale", true)
		for c in tools_grid.get_children():
			if c is Button:
				var b := c as Button
				b.set_meta("no_scale", true)
				b.custom_minimum_size = Vector2.ONE * round(tool_px * k)
				b.expand_icon = true
				if b.has_meta("icon_id"):
					b.icon = UiIcons.texture(String(b.get_meta("icon_id")), int(round(tool_px * 0.55 * k)), col)
	var cat_w := (46.0 if narrow and is_equal_approx(cat_px, CAT_PX) else cat_px)
	var labels := cat_w >= 58.0 or compact
	for tab in _cat_btns:
		var b: Button = _cat_btns[tab]
		if compact:
			b.custom_minimum_size = Vector2(0, 34 * k).round()
			b.icon = UiIcons.texture(String(b.get_meta("icon_id")), int(round(18 * k)), col)
			b.add_theme_font_size_override("font_size", int(round(13 * k)))
			continue
		b.custom_minimum_size = Vector2(cat_w, cat_w + 4.0).round() * k
		b.text = tab if labels else ""
		b.add_theme_font_size_override("font_size", int(round(clampf(cat_w * 0.165, 9.0, 13.0) * k)))
		b.icon = UiIcons.texture(String(b.get_meta("icon_id")), int(round(minf(cat_w * 0.36, 34.0) * k)), col)
	for p in _pager:
		if p is Button:
			(p as Button).custom_minimum_size = Vector2.ONE * round(26 * k)
			(p as Button).icon = UiIcons.texture(String(p.get_meta("icon_id")), int(round(14 * k)), col)
	for s in _splits:
		s.set_meta("no_scale", true)
		s.custom_minimum_size.x = round(8 * k)
	if _card_tex != null:
		_card_tex.custom_minimum_size = Vector2.ONE * round(84 * k)
		_card_name.add_theme_font_size_override("font_size", int(round(15 * k)))
		_card_info.add_theme_font_size_override("font_size", int(round(12 * k)))
		_card_hint.add_theme_font_size_override("font_size", int(round(11 * k)))
	_update_mode_look()


## Very narrow (phones, tiny windows): the tool buttons fold away (they are in the Edit menu, on the keys
## and, on touch screens, in the floating Tools box) and the section title hides, so the categories and
## models still fit.
var tight := false


func set_tight(on: bool) -> void:
	tight = on
	_title.visible = not on
	_pack.visible = not on  # the pack filter (search still finds everything)
	if compact or tools_grid == null:
		return
	tools_grid.visible = not on
	var row := tools_grid.get_parent()
	var i := tools_grid.get_index()
	if i + 1 < row.get_child_count():
		(row.get_child(i + 1) as Control).visible = not on  # its resize handle
	if _cats != null:
		_cats.columns = maxi(1, int(ceil(_cat_btns.size() / (3.0 if on else 2.0))))


## Narrow windows: category buttons become icons, the size slider and page count hide.
func set_narrow(on: bool) -> void:
	narrow = on
	if _size_slider != null:
		_size_slider.visible = not on
		_size_label.visible = not on
		_page_lbl.visible = not on
		_count.visible = not on
		_pack.custom_minimum_size.x = round((80.0 if on else 100.0) * UiTheme.ui_scale)
	apply_sizes()


# =============================================================================
# Size (unchanged behaviour: drag the top edge, Ctrl+Wheel, size slider)
# =============================================================================

## Restores saved layout (call after build). `height` is the preferred height at 1x UI scale.
func set_layout(height: float, icon: int) -> void:
	preferred_height = height
	fit()
	set_icon_size(icon)


## Shows the preferred height scaled to the UI, limited to what the window has room for.
## The preference itself is kept, so the panel grows back when the window gets bigger again.
func fit(cap := -1.0) -> void:
	if cap > 0.0:
		_cap = cap
	panel_height = clampf(preferred_height * UiTheme.ui_scale, MIN_HEIGHT * UiTheme.ui_scale, _max_height())
	custom_minimum_size.y = panel_height


## The panel may take at most `_cap` (or 55 % of the window) so the 3D view stays usable.
func _max_height() -> float:
	var cap := _cap if _cap > 0.0 else get_viewport_rect().size.y * 0.55
	return maxf(MIN_HEIGHT * UiTheme.ui_scale, cap)


func set_icon_size(s: int) -> void:
	icon_size = clampi(s, MIN_ICON, MAX_ICON)
	if _size_slider != null:
		_size_slider.set_value_no_signal(icon_size)
	_apply_icon_size()
	layout_changed.emit()


func _apply_icon_size() -> void:
	if _list == null:
		return
	_list.fixed_icon_size = Vector2i(icon_size, icon_size)
	_list.fixed_column_width = icon_size + 22
	_list.max_text_lines = 2 if icon_size >= 72 else 1


func _on_handle_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and (event as InputEventMouseMotion).button_mask & MOUSE_BUTTON_MASK_LEFT:
		var max_h := _max_height()
		panel_height = clampf(panel_height - (event as InputEventMouseMotion).relative.y, MIN_HEIGHT * UiTheme.ui_scale, max_h)
		custom_minimum_size.y = panel_height
		preferred_height = panel_height / UiTheme.ui_scale  # remember the user's choice at 1x
		layout_changed.emit()


func _on_list_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.ctrl_pressed and mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			set_icon_size(icon_size + (12 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else -12))
			_list.accept_event()


func _page(dir: int) -> void:
	var sb := _list.get_v_scroll_bar()
	sb.value += dir * maxf(sb.page, 1.0)


# =============================================================================
# Drag out (inventory), hover, search
# =============================================================================

## Lets models be dragged out of the grid (drag data: {"asset_path": path}).
func enable_drag() -> void:
	_list.set_drag_forwarding(_get_list_drag, Callable(), Callable())


func _get_list_drag(at: Vector2) -> Variant:
	var i := _list.get_item_at_position(at, true)
	if i < 0:
		return null
	var a: Dictionary = _list.get_item_metadata(i)
	var preview := TextureRect.new()
	preview.texture = _list.get_item_icon(i)
	preview.custom_minimum_size = Vector2(56, 56)
	preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_list.set_drag_preview(preview)
	return {"asset_path": a.path}


## Model under the mouse cursor in the grid, or {}.
func hovered_asset() -> Dictionary:
	if _list == null or not _list.is_visible_in_tree():
		return {}
	var at := _list.get_local_mouse_position()
	if not Rect2(Vector2.ZERO, _list.size).has_point(at):
		return {}
	var i := _list.get_item_at_position(at, true)
	return _list.get_item_metadata(i) if i >= 0 else {}


func focus_search() -> void:
	_search.grab_focus()


func _process(delta: float) -> void:
	if _list == null or not is_visible_in_tree():
		return
	# Page count for the arrows.
	if _page_lbl.visible and _list.visible:
		var sb := _list.get_v_scroll_bar()
		var pages := maxi(1, int(ceil(sb.max_value / maxf(sb.page, 1.0) - 0.01)))
		var cur := mini(pages, int(round(sb.value / maxf(sb.page, 1.0))) + 1)
		var t := "%d / %d" % [cur, pages]
		if _page_lbl.text != t:
			_page_lbl.text = t
	# Hover card (mouse only; on touch a tap places straight away).
	if _card == null:
		return
	var idx := -1
	if _list.visible and not TouchControls.active and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		var at := _list.get_local_mouse_position()
		if Rect2(Vector2.ZERO, _list.size).has_point(at):
			idx = _list.get_item_at_position(at, true)
	if idx != _hover_idx:
		_hover_idx = idx
		_hover_t = 0.0
		_hide_card()
	if idx >= 0 and not _card.visible:
		_hover_t += delta
		if _hover_t > 0.3:
			_show_card(idx)


func _show_card(i: int) -> void:
	var a: Dictionary = _list.get_item_metadata(i)
	_card_tex.texture = _list.get_item_icon(i)
	_card_name.text = String(a.name)
	var lines := PackedStringArray()
	if not a.get("builtin", false):
		var s := thumbs.get_size(a.path)
		if s != Vector3.ZERO:
			lines.append("%.2f × %.2f × %.2f m  (W × H × D)" % [s.x, s.y, s.z])
	var m := String(a.get("mode", mode))
	lines.append("%s › %s" % ["Build" if m == "build" else "Decorate", String(a.get("tab", tabs[mode]))])
	lines.append("HebiBuild built-in" if a.get("builtin", false) else String(a.category))
	_card_info.text = "\n".join(lines)
	_card.reset_size()
	_card.visible = true
	var vs := get_viewport_rect().size
	var mp := get_global_mouse_position()
	var sz := _card.get_combined_minimum_size()
	_card.position = Vector2(clampf(mp.x - sz.x * 0.5, 8.0, vs.x - sz.x - 8.0), maxf(8.0, global_position.y - sz.y - 10.0))
	UiFx.pop_in(_card)


func _hide_card() -> void:
	if _card != null:
		_card.visible = false


func rebuild() -> void:
	_rebuild_cats()
	_refresh_list()


func _rebuild_packs() -> void:
	var counts := {}
	for a in library.assets:
		if String(a.get("mode", "")) == mode and String(a.get("tab", "")) == tabs[mode]:
			counts[a.category] = int(counts.get(a.category, 0)) + 1
	_pack.clear()
	_pack.add_item("All packs")
	_pack.set_item_metadata(0, "")
	var keys: Array = counts.keys()
	keys.sort()
	for k: String in keys:
		var nice := k.substr(k.find("/") + 1) if k.contains("/") else k
		_pack.add_item("%s (%d)" % [nice, counts[k]])
		_pack.set_item_metadata(_pack.item_count - 1, k)
		if k == _pack_filter:
			_pack.select(_pack.item_count - 1)
	if _pack.selected < 0 or String(_pack.get_item_metadata(_pack.selected)) != _pack_filter:
		_pack_filter = ""
		_pack.select(0)


func _refresh_list() -> void:
	if _list == null or library == null:
		return
	thumbs.clear_queue()
	_hide_card()
	var tab: String = tabs[mode]
	var terms := _search.text.strip_edges().to_lower().split(" ", false)
	var searching := not terms.is_empty()
	var tool := AssetSort.is_tool_tab(mode, tab) and not searching and not compact
	for b in _tab_buttons:
		(b as Control).visible = _tab_buttons[b] == tab and not searching
	_list.visible = not tool
	_pane.visible = tool
	for t in _panes:
		(_panes[t] as Control).visible = tool and t == tab
	_pack.visible = not tool and not searching
	for p in _pager:
		p.visible = not tool and (p != _page_lbl or not narrow)
	_title.text = "Search: all models" if searching else tab
	if tool:
		_count.text = ""
		return
	if not searching:
		_rebuild_packs()
	_list.clear()
	_index_by_path.clear()
	var shown := 0
	var total := 0
	if not searching and not compact and AssetSort.BUILTIN.has(tab):
		for bi: Array in AssetSort.BUILTIN[tab]:
			var i := _list.add_item(bi[1], UiIcons.texture(bi[2], 96, UiTheme.GREY_LIGHT))
			_list.set_item_metadata(i, {"path": bi[0], "name": bi[1], "category": "HebiBuild", "mode": mode, "tab": tab, "builtin": true})
			_list.set_item_tooltip_enabled(i, false)
			total += 1
			shown += 1
	for a in library.assets:
		var cat: String = a.category
		if searching:
			var ok := true
			for t in terms:
				if not String(a.search).contains(t):
					ok = false
					break
			if not ok:
				continue
		else:
			if String(a.get("mode", "")) != mode or String(a.get("tab", "")) != tab:
				continue
			if _pack_filter != "" and not (cat == _pack_filter or cat.begins_with(_pack_filter + "/")):
				continue
		total += 1
		if shown >= MAX_ITEMS:
			continue
		var icon := thumbs.get_loaded(a.path)
		var i := _list.add_item(a.name, icon)
		_list.set_item_metadata(i, a)
		if compact:
			_list.set_item_tooltip(i, "%s\n%s" % [a.name, a.path])
		else:
			_list.set_item_tooltip_enabled(i, false)  # the hover card shows the details
		_index_by_path[a.path] = i
		if icon == null:
			thumbs.request(a.path)
		shown += 1
	_count.text = "%d models%s" % [total, (" (showing %d)" % shown) if shown < total else ""]


func _on_item_clicked(index: int, _at: Vector2, button: int) -> void:
	if button == MOUSE_BUTTON_LEFT:
		_hide_card()
		asset_chosen.emit(_list.get_item_metadata(index))


func _on_thumb(path: String, tex: Texture2D) -> void:
	if _index_by_path.has(path):
		var i: int = _index_by_path[path]
		if i < _list.item_count:
			_list.set_item_icon(i, tex)
