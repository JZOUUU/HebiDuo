class_name InventoryPanel
extends PanelContainer
## Minecraft-style creative inventory for first person: the model browser plus the 9 hotbar slots.
##   Click a model        -> put it in the selected slot
##   Hover a model + 1-9  -> put it in that slot
##   Drag a model / slot  -> drop on a slot (slot onto slot swaps)
##   Click a slot         -> select it      Right-click or x -> clear it

var main: Node
var browser: CatalogPanel
var _slots: Array[Panel] = []


func build(p_main: Node) -> void:
	main = p_main
	mouse_filter = Control.MOUSE_FILTER_STOP
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.1, 0.11, 0.13, 0.96)
	style.set_border_width_all(2)
	style.border_color = Color(1, 1, 1, 0.18)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(10)
	add_theme_stylebox_override("panel", style)
	# Centred, leaving the right-hand settings panel visible.
	set_anchors_preset(Control.PRESET_FULL_RECT)
	anchor_left = 0.06
	anchor_right = 0.72
	anchor_top = 0.1
	anchor_bottom = 0.9
	offset_left = 0
	offset_right = 0
	offset_top = 0
	offset_bottom = 0

	var v := VBoxContainer.new()
	add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	var title := Label.new()
	title.text = "Inventory"
	title.add_theme_font_size_override("font_size", 20)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var hint := Label.new()
	hint.text = "Click a model = selected slot · Hover + 1-9 = that slot · Drag onto a slot · Right-click a slot to clear · E / Esc to close"
	hint.modulate = Color(1, 1, 1, 0.6)
	hint.add_theme_font_size_override("font_size", 12)
	head.add_child(hint)

	browser = CatalogPanel.new()
	browser.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(browser)
	browser.build(main.library, main.thumbs, true)
	browser.enable_drag()
	browser.asset_chosen.connect(func(a: Dictionary) -> void: main.set_hotbar_slot(main.hot_index, a.path))
	if not main.library.assets.is_empty():
		browser.rebuild()

	var hb_row := HBoxContainer.new()
	hb_row.alignment = BoxContainer.ALIGNMENT_CENTER
	hb_row.add_theme_constant_override("separation", 6)
	v.add_child(hb_row)
	var hl := Label.new()
	hl.text = "Hotbar "
	hb_row.add_child(hl)
	for i in 9:
		hb_row.add_child(_make_slot(i))
	var clear_all := Button.new()
	clear_all.text = "Clear All"
	clear_all.focus_mode = Control.FOCUS_NONE
	clear_all.pressed.connect(func() -> void:
		for i in 9:
			main.clear_hotbar_slot(i))
	hb_row.add_child(clear_all)
	refresh()


func _make_slot(i: int) -> Panel:
	var slot := Panel.new()
	slot.custom_minimum_size = Vector2(72, 72)
	slot.mouse_filter = Control.MOUSE_FILTER_STOP
	slot.tooltip_text = "Slot %d" % (i + 1)
	var icon := TextureRect.new()
	icon.name = "Icon"
	icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	icon.offset_left = 6
	icon.offset_top = 6
	icon.offset_right = -6
	icon.offset_bottom = -6
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.add_child(icon)
	var num := Label.new()
	num.text = str(i + 1)
	num.position = Vector2(5, 1)
	num.add_theme_font_size_override("font_size", 12)
	num.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.add_child(num)
	var x := Button.new()
	x.name = "Clear"
	x.text = "×"
	x.flat = true
	x.focus_mode = Control.FOCUS_NONE
	x.tooltip_text = "Clear this slot"
	x.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	x.offset_left = -22
	x.offset_bottom = 22
	x.pressed.connect(func() -> void: main.clear_hotbar_slot(i))
	slot.add_child(x)
	slot.gui_input.connect(func(ev: InputEvent) -> void: _on_slot_input(i, ev))
	slot.set_drag_forwarding(func(_at: Vector2) -> Variant: return _slot_drag(i),
		func(_at: Vector2, data: Variant) -> bool: return data is Dictionary and (data.has("asset_path") or data.has("slot")),
		func(_at: Vector2, data: Variant) -> void: drop_on_slot(i, data))
	_slots.append(slot)
	return slot


func _on_slot_input(i: int, ev: InputEvent) -> void:
	if ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed:
		match (ev as InputEventMouseButton).button_index:
			MOUSE_BUTTON_LEFT:
				main.select_hotbar_slot(i)
			MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE:
				main.clear_hotbar_slot(i)


func _slot_drag(i: int) -> Variant:
	if main.hotbar[i] == "":
		return null
	var preview := TextureRect.new()
	preview.texture = (_slots[i].get_node("Icon") as TextureRect).texture
	preview.custom_minimum_size = Vector2(56, 56)
	preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	set_drag_preview(preview)
	return {"slot": i}


func drop_on_slot(i: int, data: Dictionary) -> void:
	if data.has("asset_path"):
		main.set_hotbar_slot(i, String(data.asset_path))
	elif data.has("slot"):
		main.swap_hotbar_slots(int(data.slot), i)


## Index of the hotbar slot under the mouse, or -1.
func hovered_slot() -> int:
	for i in _slots.size():
		if Rect2(Vector2.ZERO, _slots[i].size).has_point(_slots[i].get_local_mouse_position()):
			return i
	return -1


func refresh() -> void:
	for i in _slots.size():
		var slot := _slots[i]
		var style := StyleBoxFlat.new()
		style.bg_color = Color(0.06, 0.07, 0.08, 0.9)
		style.set_border_width_all(3 if i == main.hot_index else 1)
		style.border_color = Color(1, 0.9, 0.4) if i == main.hot_index else Color(1, 1, 1, 0.25)
		style.set_corner_radius_all(4)
		slot.add_theme_stylebox_override("panel", style)
		var path: String = main.hotbar[i]
		var icon := slot.get_node("Icon") as TextureRect
		icon.texture = main.thumbs.get_cached(path) if path != "" and not path.begins_with("light:") else null
		(slot.get_node("Clear") as Button).visible = path != ""
		slot.tooltip_text = "Slot %d: %s" % [i + 1, path.get_file().get_basename() if path != "" else "empty"]
