class_name SoundPicker
extends Window
## Sound library: every .ogg / .wav / .mp3 in your asset folders, searchable, with a preview button.

var _main: Node
var _search: LineEdit
var _list: ItemList
var _info: Label
var _files: PackedStringArray = []
var _shown: PackedStringArray = []
var _callback := Callable()
var _preview: AudioStreamPlayer
var _scanned := false


func build(main: Node) -> void:
	_main = main
	title = "Sound Library"
	size = Vector2i(720, 560)
	transient = true
	exclusive = false
	visible = false
	close_requested.connect(_close)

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
	_search.placeholder_text = "Search sounds (e.g. ambience, door, footstep, scream, rain)..."
	_search.clear_button_enabled = true
	_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search.text_changed.connect(func(_t: String) -> void: _refresh())
	top.add_child(_search)
	var file_btn := Button.new()
	file_btn.text = "Browse File..."
	file_btn.pressed.connect(func() -> void:
		_main._file_dialog(FileDialog.FILE_MODE_OPEN_FILE, ["*.ogg, *.wav, *.mp3 ; Sounds"], "Choose a sound", _choose))
	top.add_child(file_btn)
	_list = ItemList.new()
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.item_selected.connect(func(i: int) -> void: _play(_shown[i]))
	_list.item_activated.connect(func(i: int) -> void: _choose(_shown[i]))
	v.add_child(_list)
	_info = Label.new()
	_info.modulate = Color(1, 1, 1, 0.65)
	_info.text = "Click a sound to hear it, double-click (or Use) to pick it."
	v.add_child(_info)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	v.add_child(row)
	var stop := Button.new()
	stop.text = "Stop Preview"
	stop.pressed.connect(func() -> void: _preview.stop())
	row.add_child(stop)
	var use := Button.new()
	use.text = "Use Sound"
	use.pressed.connect(func() -> void:
		var sel := _list.get_selected_items()
		if not sel.is_empty():
			_choose(_shown[sel[0]]))
	row.add_child(use)
	_preview = AudioStreamPlayer.new()
	add_child(_preview)


func open_for(cb: Callable) -> void:
	_callback = cb
	if not _scanned:
		rescan()
	_refresh()
	popup_centered(Vector2i(int(720 * UiTheme.ui_scale), int(560 * UiTheme.ui_scale)))
	_search.grab_focus()


func rescan() -> void:
	_files.clear()
	for root in _main.library.roots:
		_files.append_array(Util.find_files(root, Util.AUDIO_EXTS, 20000))
	_scanned = true


## Every sound file found (for tests).
func files() -> PackedStringArray:
	if not _scanned:
		rescan()
	return _files


func _refresh() -> void:
	_list.clear()
	_shown.clear()
	var words := _search.text.to_lower().split(" ", false)
	for f in _files:
		var low := f.to_lower()
		var ok := true
		for w in words:
			if not low.contains(w):
				ok = false
				break
		if ok:
			_shown.append(f)
			var folder := f.get_base_dir().get_file()
			_list.add_item("%s      (%s)" % [f.get_file().get_basename(), folder])
		if _shown.size() >= 2000:
			break
	_info.text = "%d sounds%s. Click to hear, double-click to use." % [_shown.size(),
		"" if not _files.is_empty() else " - add a folder with .ogg / .wav / .mp3 files (File > Add Asset Folder)"]


func _play(path: String) -> void:
	var s := Util.load_audio(path, false)
	if s == null:
		_info.text = "Could not play " + path.get_file()
		return
	_preview.stream = s
	_preview.play()
	_info.text = "▶ " + path.get_file()


func _choose(path: String) -> void:
	_close()
	if _callback.is_valid():
		_callback.call(path)


func _close() -> void:
	_preview.stop()
	hide()
