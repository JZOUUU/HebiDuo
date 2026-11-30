class_name InspectorPanel
extends PanelContainer
## Right-hand panel: transform of the selected object and its material / texture slots.

var main: Node
var obj: PlacedObject
var apply_all := false

var _empty: Label
var _body: VBoxContainer
var _title: Label
var _path: Label
var _pos: Array[SpinBox] = []
var _rot: Array[SpinBox] = []
var _scale: Array[SpinBox] = []
var _uniform: CheckBox
var _body_opt: OptionButton
var _shape_opt: OptionButton
var _surf_box: VBoxContainer
var _phys_section: VBoxContainer
var _mat_section: VBoxContainer
var _light_section: VBoxContainer
var _l_color: ColorPickerButton
var _l_energy: SpinBox
var _l_range: SpinBox
var _l_range_label: Label
var _l_angle: SpinBox
var _l_angle_label: Label
var _l_shadows: CheckBox
var _rows: Array[Dictionary] = []
var _updating := false
var _curve_row: HBoxContainer
var _curve: SpinBox
# tags & notes
var _tags_edit: LineEdit
var _tag_menu: MenuButton
var _notes: TextEdit
var _trigger_hint: Label
# parts
var _parts_section: VBoxContainer
var _parts_tree: Tree
var _part_label: Label
var _parts_updating := false
# doors
var _doors_section: VBoxContainer
var _doors_box: VBoxContainer
# sound
var _sound_section: VBoxContainer
var _snd_file: Label
var _snd_volume: HSlider
var _snd_range: SpinBox
var _snd_loop: CheckBox
var _snd_auto: CheckBox
var _snd_music: CheckBox
var _snd_controls: Control

const TAG_PRESETS := ["trigger", "interact", "event", "checkpoint", "spawn", "pickup", "damage", "cutscene", "door",
	"secret", "save_point", "enemy_spawn", "kill_zone", "teleport", "music_zone", "dialogue"]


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

	_empty = Label.new()
	_empty.text = "Nothing selected.\n\nPick a model in the catalog below to place it, or click an object in the level to select it.\n\nPress P to paint textures onto surfaces.\nF1 shows all controls."
	_empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_empty.modulate = Color(1, 1, 1, 0.7)
	v.add_child(_empty)

	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(_body)
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 18)
	_title.clip_text = true
	_body.add_child(_title)
	_path = Label.new()
	_path.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	_path.add_theme_font_size_override("font_size", 11)
	_path.modulate = Color(1, 1, 1, 0.55)
	_body.add_child(_path)

	var grid := GridContainer.new()
	grid.columns = 4
	_body.add_child(grid)
	_add_label(grid, "Position")
	for i in 3:
		_pos.append(_spin(grid, -100000, 100000, 0.01))
	_add_label(grid, "Rotation")
	for i in 3:
		_rot.append(_spin(grid, -360, 360, 0.5, "°"))
	_add_label(grid, "Scale")
	for i in 3:
		var s := _spin(grid, 0.01, 1000, 0.01)
		s.value_changed.connect(func(v: float) -> void: _on_scale_edited(i, v))
		_scale.append(s)
	_uniform = CheckBox.new()
	_uniform.text = "Uniform scale"
	_uniform.button_pressed = true
	_uniform.focus_mode = Control.FOCUS_NONE
	_body.add_child(_uniform)

	_curve_row = HBoxContainer.new()
	_body.add_child(_curve_row)
	_add_label(_curve_row, "Curve")
	_curve = SpinBox.new()
	_curve.min_value = -360
	_curve.max_value = 360
	_curve.step = 1
	_curve.suffix = "°"
	_curve.select_all_on_focus = true
	_curve.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_curve.tooltip_text = "Bend the object into an arc along its long side (walls, fences, rails).\n0 = straight, 360 = full ring. Or use the Curve gizmo (4) and pull its purple handle."
	_curve.value_changed.connect(func(v: float) -> void:
		if not _updating and obj != null:
			main.set_object_bend(obj, v))
	_curve_row.add_child(_curve)
	_button(_curve_row, "Straighten", func() -> void: main.set_object_bend(obj, 0.0))

	var btns := HBoxContainer.new()
	_body.add_child(btns)
	_button(btns, "Move (M)", func() -> void: main.begin_move_selected())
	_button(btns, "Duplicate", func() -> void: main.duplicate_selected())
	_button(btns, "Delete", func() -> void: main.delete_selected())
	_button(btns, "Focus", func() -> void: main.focus_selected())
	var cad := _button(btns, "Edit in HebiCAD", func() -> void: main.edit_in_hebicad())
	cad.tooltip_text = "Open this model in HebiCAD. When you Send to HebiBuild from there,\nevery copy in this level updates."
	cad.visible = HebiLink.supported()

	_build_tags_section()
	_build_parts_section()
	_build_doors_section()
	_build_sound_section()
	_build_light_section()

	_phys_section = VBoxContainer.new()
	_body.add_child(_phys_section)
	_phys_section.add_child(HSeparator.new())
	var ph := Label.new()
	ph.text = "Physics (Godot scene export)"
	ph.add_theme_font_size_override("font_size", 16)
	_phys_section.add_child(ph)
	var pgrid := GridContainer.new()
	pgrid.columns = 2
	_phys_section.add_child(pgrid)
	_add_label(pgrid, "Body")
	_body_opt = OptionButton.new()
	for t in ["None (visual only)", "Static (walls, floors)", "Rigid (falls, can be pushed)", "Area (trigger)", "Soft body (cloth / jelly)"]:
		_body_opt.add_item(t)
	_body_opt.focus_mode = Control.FOCUS_NONE
	_body_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body_opt.item_selected.connect(func(_i: int) -> void: _on_physics_edited())
	pgrid.add_child(_body_opt)
	_add_label(pgrid, "Collision")
	_shape_opt = OptionButton.new()
	for t in ["Trimesh (exact, static only)", "Convex hull", "Box"]:
		_shape_opt.add_item(t)
	_shape_opt.focus_mode = Control.FOCUS_NONE
	_shape_opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_shape_opt.item_selected.connect(func(_i: int) -> void: _on_physics_edited())
	pgrid.add_child(_shape_opt)

	_mat_section = VBoxContainer.new()
	_body.add_child(_mat_section)
	_mat_section.add_child(HSeparator.new())
	var mh := Label.new()
	mh.text = "Materials & Textures"
	mh.add_theme_font_size_override("font_size", 16)
	_mat_section.add_child(mh)
	var all_check := CheckBox.new()
	all_check.text = "Apply changes to all copies of this model"
	all_check.focus_mode = Control.FOCUS_NONE
	all_check.toggled.connect(func(on: bool) -> void: apply_all = on)
	_mat_section.add_child(all_check)
	var whole := HBoxContainer.new()
	_mat_section.add_child(whole)
	_button(whole, "Retexture Whole Object...", func() -> void:
		var o := obj
		main.open_texture_picker(func(p: String) -> void: main.retexture(o, _all_keys(o), p)))
	_button(whole, "Reset All", func() -> void: main.reset_surfaces(obj, _all_keys(obj)))
	_surf_box = VBoxContainer.new()
	_mat_section.add_child(_surf_box)
	set_object(null)


func _build_light_section() -> void:
	_light_section = VBoxContainer.new()
	_body.add_child(_light_section)
	_light_section.add_child(HSeparator.new())
	var lh := Label.new()
	lh.text = "Light"
	lh.add_theme_font_size_override("font_size", 16)
	_light_section.add_child(lh)
	var g := GridContainer.new()
	g.columns = 2
	_light_section.add_child(g)
	_add_label(g, "Color")
	_l_color = ColorPickerButton.new()
	_l_color.custom_minimum_size = Vector2(80, 28)
	_l_color.edit_alpha = false
	_l_color.color_changed.connect(func(c: Color) -> void: _on_light_edited("color", c.to_html(false)))
	g.add_child(_l_color)
	_add_label(g, "Energy")
	_l_energy = _light_spin(g, 0.0, 100.0, 0.1, "energy")
	_l_range_label = Label.new()
	_l_range_label.text = "Range (m)"
	g.add_child(_l_range_label)
	_l_range = _light_spin(g, 0.1, 1000.0, 0.1, "range")
	_l_angle_label = Label.new()
	_l_angle_label.text = "Spot angle"
	g.add_child(_l_angle_label)
	_l_angle = _light_spin(g, 1.0, 89.0, 0.5, "angle")
	_l_shadows = CheckBox.new()
	_l_shadows.text = "Cast shadows"
	_l_shadows.focus_mode = Control.FOCUS_NONE
	_l_shadows.toggled.connect(func(on: bool) -> void: _on_light_edited("shadows", on))
	_light_section.add_child(_l_shadows)
	var hint := Label.new()
	hint.text = "Aim spot / directional lights with the rotate gizmo (2). View > Night Preview shows only your lights."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.modulate = Color(1, 1, 1, 0.6)
	_light_section.add_child(hint)


func _light_spin(parent: Control, minv: float, maxv: float, step: float, key: String) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = minv
	s.max_value = maxv
	s.step = step
	s.allow_greater = true
	s.select_all_on_focus = true
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.value_changed.connect(func(v: float) -> void: _on_light_edited(key, v))
	parent.add_child(s)
	return s


func _on_light_edited(key: String, value: Variant) -> void:
	if _updating or obj == null or not obj.is_light():
		return
	main.set_light_value(obj, key, value)


func _section(title: String) -> VBoxContainer:
	var s := VBoxContainer.new()
	_body.add_child(s)
	s.add_child(HSeparator.new())
	var h := Label.new()
	h.text = title
	h.add_theme_font_size_override("font_size", 16)
	s.add_child(h)
	return s


# --- Tags & notes --------------------------------------------------------------------

func _build_tags_section() -> void:
	var s := _section("Tags & Notes")
	var row := HBoxContainer.new()
	s.add_child(row)
	_tags_edit = LineEdit.new()
	_tags_edit.placeholder_text = "tags, comma separated (e.g. checkpoint, door_trigger)"
	_tags_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tags_edit.tooltip_text = "Tags become node groups in exported Godot scenes, so your game code can find\nthis object with get_tree().get_nodes_in_group(\"tag\") or is_in_group(\"tag\")."
	_tags_edit.text_submitted.connect(func(_t: String) -> void: _commit_tags())
	_tags_edit.focus_exited.connect(_commit_tags)
	row.add_child(_tags_edit)
	_tag_menu = MenuButton.new()
	_tag_menu.text = "+"
	_tag_menu.flat = false
	_tag_menu.tooltip_text = "Quick tags"
	_tag_menu.focus_mode = Control.FOCUS_NONE
	_tag_menu.about_to_popup.connect(_fill_tag_menu)
	_tag_menu.get_popup().index_pressed.connect(func(i: int) -> void:
		var t := _tag_menu.get_popup().get_item_text(i)
		if obj != null and not t in obj.tags:
			var tg := obj.tags.duplicate()
			tg.append(t)
			main.set_object_tags(obj, tg))
	row.add_child(_tag_menu)
	_trigger_hint = Label.new()
	_trigger_hint.text = "Trigger area: tags name the event, the outline in the level takes the tag's colour."
	_trigger_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_trigger_hint.add_theme_font_size_override("font_size", 11)
	_trigger_hint.modulate = Color(0.75, 1.0, 0.8, 0.8)
	s.add_child(_trigger_hint)
	_notes = TextEdit.new()
	_notes.placeholder_text = "Notes - why is this here? what should it do?\n(shown over the object, and as a tooltip in Godot)"
	_notes.custom_minimum_size.y = 70
	_notes.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_notes.text_changed.connect(func() -> void:
		if not _updating and obj != null:
			main.set_object_notes(obj, _notes.text))
	s.add_child(_notes)


func _fill_tag_menu() -> void:
	var pm := _tag_menu.get_popup()
	pm.clear()
	var used: PackedStringArray = main.all_tags()
	for t in used:
		pm.add_item(t)
	if not used.is_empty():
		pm.add_separator()
	for t in TAG_PRESETS:
		if not t in used:
			pm.add_item(t)


func _commit_tags() -> void:
	if obj == null or _updating:
		return
	main.set_object_tags(obj, PackedStringArray(_tags_edit.text.split(",", false)))


func refresh_tags() -> void:
	if obj == null:
		return
	_updating = true
	if not _tags_edit.has_focus():
		_tags_edit.text = ", ".join(obj.tags)
	if not _notes.has_focus():
		_notes.text = obj.notes
	_trigger_hint.visible = obj.body_type == "area"
	_tags_edit.modulate = obj.tag_color() if not obj.tags.is_empty() else Color.WHITE
	_updating = false


# --- Parts tree ---------------------------------------------------------------------

func _build_parts_section() -> void:
	_parts_section = _section("Parts (object tree)")
	var hint := Label.new()
	hint.text = "Pick a part to move / rotate / scale it with the gizmo (or Alt+Click it in the level). Untick to hide it."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size", 11)
	hint.modulate = Color(1, 1, 1, 0.6)
	_parts_section.add_child(hint)
	_parts_tree = Tree.new()
	_parts_tree.columns = 2
	_parts_tree.hide_root = false
	_parts_tree.custom_minimum_size.y = 130
	_parts_tree.set_column_expand(1, false)
	_parts_tree.set_column_custom_minimum_width(1, 30)
	_parts_tree.focus_mode = Control.FOCUS_CLICK
	_parts_tree.item_selected.connect(func() -> void:
		if _parts_updating or obj == null:
			return
		var it := _parts_tree.get_selected()
		main.select_part(String(it.get_metadata(0)) if it != null else ""))
	_parts_tree.item_edited.connect(func() -> void:
		if _parts_updating or obj == null:
			return
		var it := _parts_tree.get_edited()
		if it != null and _parts_tree.get_edited_column() == 1:
			main.set_part_visible(obj, String(it.get_metadata(0)), it.is_checked(1)))
	_parts_section.add_child(_parts_tree)
	_part_label = Label.new()
	_part_label.add_theme_font_size_override("font_size", 12)
	_part_label.modulate = Color(0.8, 0.65, 1.0)
	_parts_section.add_child(_part_label)
	var row := HFlowContainer.new()
	_parts_section.add_child(row)
	_button(row, "Whole Object", func() -> void: main.select_part(""))
	_button(row, "Reset Part", func() -> void:
		if obj != null and main.selected_part != "":
			main.reset_part(obj, main.selected_part))
	var split := _button(row, "Split by Material", func() -> void: main.split_selected_part())
	split.tooltip_text = "One mesh with several materials (e.g. a wall with the door baked in)?\nSplit it into a part per material, then move / hide / Make Door on the pieces. Undoable."
	_button(row, "Make Door", func() -> void:
		if obj == null:
			return
		var p: String = main.selected_part if main.selected_part != "" else "."
		main.make_part_door(obj, p))


func rebuild_parts() -> void:
	if obj == null or _parts_tree == null:
		return
	_parts_updating = true
	_parts_tree.clear()
	var root := _parts_tree.create_item()
	root.set_text(0, obj.display_name + "  (whole object)")
	root.set_metadata(0, "")
	var stack: Array[TreeItem] = [root]
	var sel := root
	for p: Dictionary in obj.part_list():
		var depth := int(p.depth)
		while stack.size() > depth + 1:
			stack.pop_back()
		var it := _parts_tree.create_item(stack[stack.size() - 1])
		var icon := "🚪 " if p.kind == "door" else ("◆ " if p.kind == "mesh" else "○ ")
		it.set_text(0, icon + String(p.name))
		it.set_metadata(0, p.path)
		it.set_cell_mode(1, TreeItem.CELL_MODE_CHECK)
		it.set_checked(1, not obj.hidden_parts.has(p.path))
		it.set_editable(1, true)
		it.set_tooltip_text(1, "Show / hide this part (hidden parts are left out of exports)")
		if obj.part_xforms.has(p.path):
			it.set_custom_color(0, Color(0.8, 0.65, 1.0))
		if p.path == main.selected_part:
			sel = it
		stack.append(it)
	sel.select(0)
	_parts_updating = false
	show_part(main.selected_part)


func show_part(path: String) -> void:
	if _part_label == null:
		return
	_part_label.text = "Editing: whole object" if path == "" else "Editing part: %s%s" % [path,
		"  (moved)" if obj != null and obj.part_xforms.has(path) else ""]
	if _parts_tree != null and not _parts_updating:
		_parts_updating = true
		var it := _find_item(_parts_tree.get_root(), path)
		if it != null:
			it.select(0)
			_parts_tree.scroll_to_item(it)
		_parts_updating = false


func _find_item(it: TreeItem, path: String) -> TreeItem:
	if it == null:
		return null
	if String(it.get_metadata(0)) == path:
		return it
	for c in it.get_children():
		var f := _find_item(c, path)
		if f != null:
			return f
	return null


# --- Doors -------------------------------------------------------------------------

func _build_doors_section() -> void:
	_doors_section = _section("Doors")
	_doors_box = VBoxContainer.new()
	_doors_section.add_child(_doors_box)


func refresh_doors() -> void:
	if obj == null or _doors_box == null:
		return
	for c in _doors_box.get_children():
		c.queue_free()
	_doors_section.visible = not obj.doors.is_empty()
	for path: String in obj.doors:
		var cfg: Dictionary = obj.doors[path]
		var box := VBoxContainer.new()
		_doors_box.add_child(box)
		var top := HBoxContainer.new()
		box.add_child(top)
		var n := obj.part_node(path)
		var l := Label.new()
		l.text = "🚪 " + (String(n.name) if n != null else path)
		l.clip_text = true
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top.add_child(l)
		var ob := _button(top, "Close" if obj.is_door_open(path) else "Open", func() -> void: main.toggle_door(obj, path))
		UiTheme.tint_button(ob, UiTheme.GREEN if not obj.is_door_open(path) else UiTheme.PURPLE)
		var hb := _button(top, "Hinge", func() -> void: main.edit_door_hinge(obj, path))
		hb.tooltip_text = "Move where this door swings from with the hinge gizmo (5)"
		if cfg.has("pivot_u"):
			var rb := _button(top, "↺", func() -> void:
				var c2: Dictionary = (obj.doors[path] as Dictionary).duplicate()
				c2.erase("pivot_u")
				c2.erase("pivot_v")
				main.set_door_config(obj, path, c2))
			rb.tooltip_text = "Hinge back to the door's edge"
		var xb := _button(top, "x", func() -> void: main.set_door_config(obj, path, {}))
		xb.tooltip_text = "Not a door (stays shut)"
		var g := GridContainer.new()
		g.columns = 4
		box.add_child(g)
		var typ := OptionButton.new()
		for t in ["Swing", "Slide", "Lift"]:
			typ.add_item(t)
		typ.select(maxi(0, ["swing", "slide", "lift"].find(String(cfg.get("type", "swing")))))
		typ.focus_mode = Control.FOCUS_NONE
		typ.item_selected.connect(func(i: int) -> void: _door_edit(path, "type", ["swing", "slide", "lift"][i]))
		g.add_child(typ)
		var hinge := Button.new()
		hinge.text = "Hinge: " + ("Left" if float(cfg.get("hinge", -1.0)) < 0.0 else "Right")
		hinge.tooltip_text = "Which edge it swings on (or which way it slides)"
		hinge.focus_mode = Control.FOCUS_NONE
		hinge.pressed.connect(func() -> void: _door_edit(path, "hinge", -float(cfg.get("hinge", -1.0))))
		g.add_child(hinge)
		var flip := Button.new()
		flip.text = "Flip ⟲"
		flip.tooltip_text = "Swing the other way (into / out of the room)"
		flip.focus_mode = Control.FOCUS_NONE
		flip.pressed.connect(func() -> void: _door_edit(path, "dir", -float(cfg.get("dir", 1.0))))
		g.add_child(flip)
		var ang := SpinBox.new()
		ang.min_value = 10
		ang.max_value = 180
		ang.step = 5
		ang.suffix = "°"
		ang.value = float(cfg.get("angle", 100.0))
		ang.tooltip_text = "How far it opens"
		ang.value_changed.connect(func(v: float) -> void: _door_edit(path, "angle", v))
		g.add_child(ang)


func _door_edit(path: String, key: String, value: Variant) -> void:
	if obj == null or not obj.doors.has(path):
		return
	var cfg: Dictionary = (obj.doors[path] as Dictionary).duplicate()
	cfg[key] = value
	main.set_door_config(obj, path, cfg)


# --- Sound -------------------------------------------------------------------------

func _build_sound_section() -> void:
	_sound_section = _section("Sound")
	var row := HBoxContainer.new()
	_sound_section.add_child(row)
	_snd_file = Label.new()
	_snd_file.clip_text = true
	_snd_file.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_snd_file)
	_button(row, "Choose...", func() -> void:
		var o := obj
		main.open_sound_picker(func(p: String) -> void:
			var s: Dictionary = o.sound.duplicate() if not o.sound.is_empty() else {"volume": 0.0, "range": 20.0, "loop": true, "autoplay": true, "music": false}
			s["stream"] = p
			main.set_object_sound(o, s)))
	var play := _button(row, "▶", func() -> void:
		if obj != null:
			obj.play_sound(true))
	play.tooltip_text = "Preview (plays from the object)"
	var stop := _button(row, "■", func() -> void:
		if obj != null:
			obj.play_sound(false))
	stop.tooltip_text = "Stop"
	var rm := _button(row, "x", func() -> void:
		if obj != null and not obj.sound.is_empty():
			main.set_object_sound(obj, {}))
	rm.tooltip_text = "Remove the sound"
	var c := VBoxContainer.new()
	_sound_section.add_child(c)
	_snd_controls = c
	var g := GridContainer.new()
	g.columns = 2
	c.add_child(g)
	_add_label(g, "Volume")
	_snd_volume = HSlider.new()
	_snd_volume.min_value = -40
	_snd_volume.max_value = 12
	_snd_volume.step = 0.5
	_snd_volume.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_snd_volume.focus_mode = Control.FOCUS_NONE
	_snd_volume.value_changed.connect(func(v: float) -> void: _sound_edit("volume", v))
	g.add_child(_snd_volume)
	_add_label(g, "Heard up to")
	_snd_range = SpinBox.new()
	_snd_range.min_value = 1
	_snd_range.max_value = 500
	_snd_range.step = 0.5
	_snd_range.suffix = "m"
	_snd_range.value_changed.connect(func(v: float) -> void: _sound_edit("range", v))
	g.add_child(_snd_range)
	var flags := HFlowContainer.new()
	c.add_child(flags)
	_snd_loop = _sound_check(flags, "Loop", "loop")
	_snd_auto = _sound_check(flags, "Play on start", "autoplay")
	_snd_music = _sound_check(flags, "Music (everywhere)", "music")
	_snd_music.tooltip_text = "On: plays at the same volume everywhere (music / ambience).\nOff: comes from this spot and fades with distance."


func _sound_check(parent: Control, text: String, key: String) -> CheckBox:
	var cb := CheckBox.new()
	cb.text = text
	cb.focus_mode = Control.FOCUS_NONE
	cb.toggled.connect(func(on: bool) -> void: _sound_edit(key, on))
	parent.add_child(cb)
	return cb


func _sound_edit(key: String, value: Variant) -> void:
	if _updating or obj == null or obj.sound.is_empty():
		return
	var s: Dictionary = obj.sound.duplicate()
	s[key] = value
	main.set_object_sound(obj, s)


func refresh_sound() -> void:
	if obj == null or _sound_section == null:
		return
	_updating = true
	var has := not obj.sound.is_empty() and String(obj.sound.get("stream", "")) != ""
	_snd_file.text = ("♪ " + String(obj.sound.stream).get_file()) if has else ("No sound yet - Choose... one" if obj.is_speaker() else "No sound (add one: footsteps, hum, music...)")
	_snd_controls.visible = not obj.sound.is_empty()
	if not obj.sound.is_empty():
		_snd_volume.value = float(obj.sound.get("volume", 0.0))
		_snd_range.value = float(obj.sound.get("range", 20.0))
		_snd_loop.button_pressed = bool(obj.sound.get("loop", true))
		_snd_auto.button_pressed = bool(obj.sound.get("autoplay", true))
		_snd_music.button_pressed = bool(obj.sound.get("music", false))
		_snd_range.editable = not _snd_music.button_pressed
	_updating = false


func _add_label(parent: Control, text: String) -> void:
	var l := Label.new()
	l.text = text
	parent.add_child(l)


func _button(parent: Control, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _spin(parent: Control, minv: float, maxv: float, step: float, suffix := "") -> SpinBox:
	var s := SpinBox.new()
	s.min_value = minv
	s.max_value = maxv
	s.step = step
	s.allow_greater = true
	s.allow_lesser = true
	s.suffix = suffix
	s.select_all_on_focus = true
	s.custom_minimum_size.x = 56
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.value_changed.connect(func(_v: float) -> void: _on_transform_edited())
	parent.add_child(s)
	return s


func _all_keys(o: PlacedObject) -> Array:
	var keys := []
	if o != null:
		for s in o.get_surfaces():
			keys.append(s.key)
	return keys


## Several objects selected: the panel shows the active one and how many more there are.
func show_group(count: int) -> void:
	if obj != null and _title != null:
		_title.text = "%s  (+%d more selected)" % [obj.display_name, count - 1]


func set_object(o: PlacedObject) -> void:
	obj = o
	_empty.visible = o == null
	_body.visible = o != null
	if o == null:
		return
	_title.text = o.display_name
	_path.text = o.source_path + (("  [%s]" % o.source_node) if o.source_node != "" else "")
	_light_section.visible = o.is_light()
	var plain := not o.is_light() and not o.is_speaker() and not o.is_script_item()  # a real model (not a built-in item)
	_curve_row.visible = o.can_bend() and not o.is_speaker() and not o.is_script_item()
	_phys_section.visible = plain
	_mat_section.visible = plain
	_parts_section.visible = plain and not o.part_list().is_empty()
	_rebuild_surfaces()
	rebuild_parts()
	refresh_doors()
	refresh_tags()
	refresh_sound()
	refresh_values()


func refresh_values() -> void:
	if obj == null or not is_instance_valid(obj):
		return
	_updating = true
	var rd := obj.rotation_degrees
	var sc := obj.transform.basis.get_scale()
	for i in 3:
		_pos[i].value = obj.position[i]
		_rot[i].value = rd[i]
		_scale[i].value = sc[i]
	_body_opt.select(maxi(0, PlacedObject.BODY_TYPES.find(obj.body_type)))
	_shape_opt.select(maxi(0, PlacedObject.SHAPE_TYPES.find(obj.shape_type)))
	_shape_opt.disabled = obj.body_type in ["none", "soft"]
	_curve.value = obj.bend
	_trigger_hint.visible = obj.body_type == "area"
	if obj.is_light():
		var lp := obj.light_props
		_l_color.color = Color.html(String(lp.color))
		_l_energy.value = float(lp.energy)
		_l_range.value = float(lp.range)
		_l_angle.value = float(lp.angle)
		_l_shadows.button_pressed = bool(lp.shadows)
		var t := String(lp.type)
		_l_range.visible = t != "directional"
		_l_range_label.visible = t != "directional"
		_l_angle.visible = t == "spot"
		_l_angle_label.visible = t == "spot"
	for row in _rows:
		var r := obj.resolve(row.key)
		if r.is_empty():
			continue
		var mat := (r[0] as MeshInstance3D).get_active_material(r[1])
		var preview: TextureRect = row.preview
		if mat is BaseMaterial3D:
			var bm := mat as BaseMaterial3D
			preview.texture = bm.albedo_texture
			(row.u as SpinBox).value = bm.uv1_scale.x
			(row.v as SpinBox).value = bm.uv1_scale.y
			(row.tint as ColorPickerButton).color = bm.albedo_color
			(row.metal as SpinBox).value = bm.metallic
			(row.rough as SpinBox).value = bm.roughness
		else:
			preview.texture = null
		var label: Label = row.label
		label.text = row.base_label + ("  *" if obj.overrides.has(row.key) else "")
	_updating = false


func _on_physics_edited() -> void:
	if _updating or obj == null:
		return
	main.set_object_physics(obj, PlacedObject.BODY_TYPES[_body_opt.selected], PlacedObject.SHAPE_TYPES[_shape_opt.selected])


func _on_scale_edited(index: int, v: float) -> void:
	if _updating or obj == null or not _uniform.button_pressed:
		return
	# Uniform: keep the proportions, driven by the edited axis.
	var old := obj.transform.basis.get_scale()
	var f := v / maxf(old[index], 0.0001)
	_updating = true
	for i in 3:
		if i != index:
			_scale[i].value = old[i] * f
	_updating = false
	_on_transform_edited()


func _on_transform_edited() -> void:
	if _updating or obj == null:
		return
	var pos := Vector3(_pos[0].value, _pos[1].value, _pos[2].value)
	var rot := Vector3(deg_to_rad(_rot[0].value), deg_to_rad(_rot[1].value), deg_to_rad(_rot[2].value))
	var s := Vector3(maxf(_scale[0].value, 0.001), maxf(_scale[1].value, 0.001), maxf(_scale[2].value, 0.001))
	var xf := Transform3D(Basis.from_euler(rot) * Basis.from_scale(s), pos)
	main.set_object_transform(obj, xf, "Edit transform", true)


func _rebuild_surfaces() -> void:
	for c in _surf_box.get_children():
		c.queue_free()
	_rows.clear()
	for s in obj.get_surfaces():
		var key: String = s.key
		var panel := PanelContainer.new()
		_surf_box.add_child(panel)
		var h := HBoxContainer.new()
		panel.add_child(h)
		var preview := TextureRect.new()
		preview.custom_minimum_size = Vector2(56, 56)
		preview.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		preview.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		preview.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		h.add_child(preview)
		var v := VBoxContainer.new()
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(v)
		var label := Label.new()
		label.clip_text = true
		label.text = s.label
		label.tooltip_text = key
		v.add_child(label)
		var b := HBoxContainer.new()
		v.add_child(b)
		_button(b, "Library...", func() -> void:
			var o := obj
			main.open_texture_picker(func(p: String) -> void: main.retexture(o, [key], p)))
		_button(b, "File...", func() -> void:
			var o := obj
			main.pick_image_file(func(p: String) -> void: main.retexture(o, [key], p)))
		_button(b, "Reset", func() -> void: main.reset_surfaces(obj, [key]))
		var uvrow := HBoxContainer.new()
		v.add_child(uvrow)
		_add_label(uvrow, "Tiling")
		var u := SpinBox.new()
		var vv := SpinBox.new()
		for sb: SpinBox in [u, vv]:
			sb.min_value = 0.01
			sb.max_value = 1000
			sb.step = 0.05
			sb.allow_greater = true
			sb.select_all_on_focus = true
			sb.custom_minimum_size.x = 56
			uvrow.add_child(sb)
		u.value_changed.connect(func(_x: float) -> void: _on_uv(key, u, vv))
		vv.value_changed.connect(func(_x: float) -> void: _on_uv(key, u, vv))
		var tint := ColorPickerButton.new()
		tint.custom_minimum_size = Vector2(40, 0)
		tint.tooltip_text = "Tint"
		tint.color_changed.connect(func(c: Color) -> void:
			if not _updating:
				main.set_surface_field(obj, [key], "tint", c.to_html(), "Tint"))
		uvrow.add_child(tint)
		var prow := HBoxContainer.new()
		v.add_child(prow)
		_add_label(prow, "Metal")
		var metal := _unit_spin(prow)
		_add_label(prow, "Rough")
		var rough := _unit_spin(prow)
		metal.value_changed.connect(func(x: float) -> void:
			if not _updating:
				main.set_surface_field(obj, [key], "metallic", x, "Metallic"))
		rough.value_changed.connect(func(x: float) -> void:
			if not _updating:
				main.set_surface_field(obj, [key], "roughness", x, "Roughness"))
		_rows.append({"key": key, "preview": preview, "u": u, "v": vv, "tint": tint, "metal": metal, "rough": rough,
			"label": label, "base_label": s.label})


func _unit_spin(parent: Control) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = 0.0
	s.max_value = 1.0
	s.step = 0.05
	s.select_all_on_focus = true
	s.custom_minimum_size.x = 56
	s.tooltip_text = "0 = matte / non-metal, 1 = fully metallic or rough. Metallic + low roughness = reflective."
	parent.add_child(s)
	return s


func _on_uv(key: String, u: SpinBox, v: SpinBox) -> void:
	if not _updating:
		main.set_surface_field(obj, [key], "uv", [u.value, v.value], "Texture tiling")
