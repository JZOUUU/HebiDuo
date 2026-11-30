class_name MainMenu
extends Control
## Start screen: every ongoing scene as a card (thumbnail, name, last edit, size), plus New / Continue / Open file.

var main: Node
var _margin: MarginContainer
var _grid: GridContainer
var _continue: Button
var _empty: Label


func build(p_main: Node) -> void:
	main = p_main
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var bg := ColorRect.new()
	bg.color = UiTheme.BLACK
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	# Soft coloured blobs drawn by the app itself (no image assets).
	var blobs := _Blobs.new()
	blobs.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	blobs.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(blobs)

	_margin = MarginContainer.new()
	var margin := _margin
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(margin)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 18)
	margin.add_child(v)

	var title := Label.new()
	title.text = "HebiBuild"
	title.add_theme_font_size_override("font_size", 46)
	title.add_theme_color_override("font_color", UiTheme.GREEN)
	v.add_child(title)
	var sub := Label.new()
	sub.text = "Level design with a little bite  ·  your scenes autosave every 30 seconds"
	sub.add_theme_color_override("font_color", UiTheme.GREY_LIGHT)
	v.add_child(sub)

	var row := HFlowContainer.new()  # wraps on narrow windows
	v.add_child(row)
	var new_btn := _big_button("+  New Scene", UiTheme.GREEN)
	new_btn.pressed.connect(func() -> void: main.menu_new_scene())
	row.add_child(new_btn)
	_continue = _big_button("Continue", UiTheme.PURPLE)
	_continue.pressed.connect(func() -> void: main.menu_resume())
	row.add_child(_continue)
	var open_btn := _big_button("Open Layout File...", UiTheme.GREY)
	open_btn.pressed.connect(func() -> void: main.menu_open_file())
	row.add_child(open_btn)
	var quit_btn := _big_button("Quit", UiTheme.GREY)
	quit_btn.pressed.connect(func() -> void: main._quit())
	row.add_child(quit_btn)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	var holder := VBoxContainer.new()
	holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(holder)
	_empty = Label.new()
	_empty.text = "No scenes yet - press New Scene to start building."
	_empty.add_theme_color_override("font_color", UiTheme.GREY_LIGHT)
	holder.add_child(_empty)
	_grid = GridContainer.new()
	_grid.columns = 4
	_grid.add_theme_constant_override("h_separation", 18)
	_grid.add_theme_constant_override("v_separation", 18)
	holder.add_child(_grid)
	resized.connect(_fit_columns)


func _big_button(text: String, col: Color) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(170, 52)
	b.focus_mode = Control.FOCUS_NONE
	UiTheme.tint_button(b, col)
	UiFx.bouncy(b)
	return b


## Margins, column count and card width follow the window size.
func _fit_columns() -> void:
	if _grid == null:
		return
	var k := UiTheme.ui_scale
	var side := clampf(size.x * 0.04, 12.0, 64.0 * k)
	_margin.add_theme_constant_override("margin_left", int(side))
	_margin.add_theme_constant_override("margin_right", int(side))
	_margin.add_theme_constant_override("margin_top", int(clampf(size.y * 0.04, 10.0, 40.0 * k)))
	_margin.add_theme_constant_override("margin_bottom", int(clampf(size.y * 0.03, 8.0, 32.0 * k)))
	var avail := size.x - side * 2.0 - 24.0
	var card := 300.0 * k
	var gap := 18.0 * k
	_grid.columns = maxi(1, int((avail + gap) / (card + gap)))
	if _grid.columns == 1:
		card = minf(card, avail)  # one column: the card fits the window
	for c in _grid.get_children():
		(c as Control).custom_minimum_size.x = card
		var thumb := c.get_child(0).get_child(0) as TextureRect
		thumb.custom_minimum_size = Vector2(card - 24.0 * k, (card - 24.0 * k) * 0.5625)


## Shows the menu with a fade + rise.
func open() -> void:
	refresh()
	visible = true
	UiFx.fade_in(self, 0.25)


func close() -> void:
	UiFx.fade_out(self, 0.18)


func refresh() -> void:
	for c in _grid.get_children():
		c.queue_free()
	var scenes := SceneStore.list()
	_empty.visible = scenes.is_empty()
	_continue.visible = main.current_scene_id != "" and SceneStore.exists(main.current_scene_id)
	var k := 0
	for s in scenes:
		var card := _card(s)
		_grid.add_child(card)
		UiFx.pop_in(card, 0.05 * k)  # cards bubble in one after another
		k += 1
	_fit_columns()


func _card(s: Dictionary) -> Control:
	var id: String = s.id
	var card := PanelContainer.new()
	card.set_meta("no_scale", true)  # width set by _fit_columns
	card.custom_minimum_size = Vector2(300, 0)
	card.add_theme_stylebox_override("panel", UiTheme.bubble(UiTheme.GREY_DARK, 22,
		UiTheme.PURPLE if id == main.current_scene_id else UiTheme.GREY))
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	card.add_child(v)
	var thumb := TextureRect.new()
	thumb.set_meta("no_scale", true)
	thumb.custom_minimum_size = Vector2(276, 155)
	thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	var tpath := SceneStore.thumb_file(id)
	if FileAccess.file_exists(tpath):
		var img := Image.load_from_file(tpath)
		if img != null and not img.is_empty():
			thumb.texture = ImageTexture.create_from_image(img)
	if thumb.texture == null:
		thumb.texture = UiTheme.placeholder_texture()
	v.add_child(thumb)
	var name_l := Label.new()
	name_l.text = String(s.name)
	name_l.add_theme_font_size_override("font_size", 18)
	name_l.clip_text = true
	v.add_child(name_l)
	var info := Label.new()
	info.text = "%s  ·  %d objects  ·  %d timelapse frames" % [SceneStore.ago(float(s.modified)), int(s.get("objects", 0)), int(s.frames)]
	info.add_theme_font_size_override("font_size", 12)
	info.add_theme_color_override("font_color", UiTheme.GREY_LIGHT)
	v.add_child(info)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	v.add_child(row)
	var open := _small(row, "Open", UiTheme.GREEN)
	open.pressed.connect(func() -> void: main.menu_open_scene(id))
	_small(row, "Replay", UiTheme.PURPLE).pressed.connect(func() -> void: main.menu_replay_scene(id))
	_small(row, "Video", UiTheme.GREY).pressed.connect(func() -> void: main.export_timelapse_video(id))
	var more := MenuButton.new()
	more.text = "···"
	more.flat = false
	more.focus_mode = Control.FOCUS_NONE
	UiTheme.tint_button(more, UiTheme.GREY)
	var pm := more.get_popup()
	pm.add_item("Rename...", 0)
	pm.add_item("Duplicate", 1)
	pm.add_item("Export Immersive Timelapse...", 2)
	pm.add_separator()
	pm.add_item("Delete...", 3)
	pm.id_pressed.connect(_on_more.bind(id, String(s.name)))
	row.add_child(more)
	# Double-click the card to open.
	card.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and (ev as InputEventMouseButton).double_click:
			main.menu_open_scene(id))
	UiFx.hover_lift(card)
	return card


func _on_more(pid: int, id: String, scene_name: String) -> void:
	match pid:
		0:
			_rename(id, scene_name)
		1:
			SceneStore.duplicate_scene(id)
			refresh()
		2:
			main.export_immersive_timelapse(id)
		3:
			_delete(id, scene_name)


func _small(parent: Control, text: String, col: Color) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	UiTheme.tint_button(b, col)
	UiFx.bouncy(b)
	parent.add_child(b)
	return b


func _rename(id: String, current: String) -> void:
	var dlg := AcceptDialog.new()
	dlg.title = "Rename Scene"
	var le := LineEdit.new()
	le.text = current
	le.select_all_on_focus = true
	dlg.add_child(le)
	add_child(dlg)
	dlg.confirmed.connect(func() -> void:
		if le.text.strip_edges() != "":
			SceneStore.rename(id, le.text.strip_edges())
			main.on_scene_renamed(id)
		refresh()
		dlg.queue_free())
	dlg.canceled.connect(dlg.queue_free)
	dlg.popup_centered(Vector2i(360, 100))
	le.grab_focus()


func _delete(id: String, scene_name: String) -> void:
	var dlg := ConfirmationDialog.new()
	dlg.title = "Delete Scene"
	dlg.dialog_text = "Delete \"%s\" and its timelapse? This cannot be undone." % scene_name
	add_child(dlg)
	dlg.confirmed.connect(func() -> void:
		main.menu_delete_scene(id)
		refresh()
		dlg.queue_free())
	dlg.canceled.connect(dlg.queue_free)
	dlg.popup_centered()


## Big soft drifting circles in the theme colours.
class _Blobs extends Control:
	var _t := 0.0

	func _process(delta: float) -> void:
		_t += delta
		if is_visible_in_tree():
			queue_redraw()

	func _draw() -> void:
		var s := size
		var blobs := [[UiTheme.GREEN, 0.18, 0.25, 0.32], [UiTheme.PURPLE, 0.82, 0.3, 0.36], [UiTheme.PURPLE, 0.3, 0.9, 0.26], [UiTheme.GREEN, 0.78, 0.95, 0.22]]
		for i in blobs.size():
			var b: Array = blobs[i]
			var c: Color = b[0]
			c.a = 0.07
			var p := Vector2(s.x * float(b[1]) + sin(_t * 0.3 + i) * 30.0, s.y * float(b[2]) + cos(_t * 0.25 + i * 2.0) * 24.0)
			var r := minf(s.x, s.y) * float(b[3])
			for k in 4:
				draw_circle(p, r * (1.0 - k * 0.18), c)
