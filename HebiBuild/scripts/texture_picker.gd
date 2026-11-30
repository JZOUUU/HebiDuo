class_name TexturePicker
extends Window
## Texture library window: browse every image under the texture folder and pick one.

signal paint_requested(path: String)

const MAX_ITEMS := 3000
const LOADS_PER_FRAME := 16

var root_dir := ""
var _main: Node
var _search: LineEdit
var _list: ItemList
var _folder_label: Label
var _apply_btn: Button
var _files: PackedStringArray = []
var _thumbs := {}
var _pending: Array[int] = []
var _callback := Callable()
var _scanned_root := ""


func build(main: Node) -> void:
	_main = main
	title = "Texture Library"
	size = Vector2i(860, 620)
	transient = true
	exclusive = false
	visible = false
	close_requested.connect(hide)

	var bg := PanelContainer.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 8)
	bg.add_child(margin)
	var v := VBoxContainer.new()
	margin.add_child(v)

	var top := HBoxContainer.new()
	v.add_child(top)
	_search = LineEdit.new()
	_search.placeholder_text = "Search textures (e.g. brick, wood, metal)..."
	_search.clear_button_enabled = true
	_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search.text_changed.connect(func(_t: String) -> void: _refresh())
	top.add_child(_search)
	var folder_btn := Button.new()
	folder_btn.text = "Change Folder..."
	folder_btn.pressed.connect(func() -> void: _main.pick_folder("Texture folder", set_root))
	top.add_child(folder_btn)
	var file_btn := Button.new()
	file_btn.text = "Browse File..."
	file_btn.pressed.connect(func() -> void: _main.pick_image_file(_choose))
	top.add_child(file_btn)

	_folder_label = Label.new()
	_folder_label.modulate = Color(1, 1, 1, 0.6)
	_folder_label.clip_text = true
	v.add_child(_folder_label)

	_list = ItemList.new()
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.icon_mode = ItemList.ICON_MODE_TOP
	_list.max_columns = 0
	_list.fixed_icon_size = Vector2i(72, 72)
	_list.fixed_column_width = 92
	_list.same_column_width = true
	_list.max_text_lines = 1
	_list.allow_search = false
	_list.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_list.item_activated.connect(func(i: int) -> void: _choose(_list.get_item_metadata(i)))
	v.add_child(_list)

	var bottom := HBoxContainer.new()
	v.add_child(bottom)
	var hint := Label.new()
	hint.text = "Double-click a texture to use it."
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.modulate = Color(1, 1, 1, 0.6)
	bottom.add_child(hint)
	var paint_btn := Button.new()
	paint_btn.text = "Paint With Selected"
	paint_btn.tooltip_text = "Enter paint mode: click surfaces in the level to apply this texture."
	paint_btn.pressed.connect(func() -> void:
		var p := _selected_path()
		if p != "":
			hide()
			paint_requested.emit(p))
	bottom.add_child(paint_btn)
	_apply_btn = Button.new()
	_apply_btn.text = "Apply"
	_apply_btn.pressed.connect(func() -> void:
		var p := _selected_path()
		if p != "":
			_choose(p))
	bottom.add_child(_apply_btn)


## Opens the picker. With a valid callback, choosing a texture calls it; otherwise it starts paint mode.
func open_for(callback: Callable) -> void:
	_callback = callback
	_apply_btn.visible = callback.is_valid()
	title = "Texture Library - choose texture" if callback.is_valid() else "Texture Library - choose paint"
	if _scanned_root != root_dir:
		_rescan()
	popup_centered_ratio(0.7)
	_search.grab_focus()


func set_root(dir: String) -> void:
	root_dir = dir
	if _main.has_method("on_texture_root_changed"):
		_main.on_texture_root_changed(dir)
	_rescan()


func _rescan() -> void:
	_scanned_root = root_dir
	_files = PackedStringArray()
	if root_dir != "":
		for f in Util.find_files(root_dir, Util.IMAGE_EXTS):
			var b := f.get_file().get_basename().to_lower()
			# Skip non-colour maps (normal / emission / roughness) - they are not useful as paint.
			if b.ends_with("_normal") or b.ends_with("_nrm") or b.ends_with("_emission") or b.ends_with("_roughness"):
				continue
			_files.append(f)
	_folder_label.text = "%s  (%d images)" % [root_dir, _files.size()]
	_refresh()


func _refresh() -> void:
	_list.clear()
	_pending.clear()
	var terms := _search.text.strip_edges().to_lower().split(" ", false)
	for f in _files:
		var rel := f.substr(root_dir.length()).to_lower()
		var ok := true
		for t in terms:
			if not rel.contains(t):
				ok = false
				break
		if not ok:
			continue
		if _list.item_count >= MAX_ITEMS:
			break
		var tex: Texture2D = _thumbs.get(f)
		var i := _list.add_item(f.get_file().get_basename(), tex)
		_list.set_item_metadata(i, f)
		_list.set_item_tooltip(i, f)
		if tex == null:
			_pending.append(i)


func _process(_delta: float) -> void:
	if not visible:
		return
	var n := 0
	while n < LOADS_PER_FRAME and not _pending.is_empty():
		var i: int = _pending.pop_front()
		n += 1
		if i >= _list.item_count:
			continue
		var f: String = _list.get_item_metadata(i)
		var tex := _make_thumb(f)
		_thumbs[f] = tex
		if tex != null:
			_list.set_item_icon(i, tex)


func _make_thumb(path: String) -> Texture2D:
	var img := Image.load_from_file(path)
	if img == null or img.is_empty():
		return null
	if img.is_compressed():
		img.decompress()
	var m := maxi(img.get_width(), img.get_height())
	if m > 96:
		var sc := 96.0 / m
		img.resize(maxi(1, int(img.get_width() * sc)), maxi(1, int(img.get_height() * sc)), Image.INTERPOLATE_BILINEAR)
	return ImageTexture.create_from_image(img)


func _selected_path() -> String:
	var sel := _list.get_selected_items()
	return "" if sel.is_empty() else String(_list.get_item_metadata(sel[0]))


func _choose(path: String) -> void:
	hide()
	if _callback.is_valid():
		_callback.call(path)
	else:
		paint_requested.emit(path)
