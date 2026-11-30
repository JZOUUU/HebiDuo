extends VBoxContainer
## NODES mode: a GraphEdit over NodeGraph (this control, shown in the bottom panel's Graph page) and
## `side_box` with the live preview and the bake controls (shown in the side panel). Adding nodes,
## presets and deleting live in the bottom panel (Generators / Modifiers / Presets, tool column).

const NodeGraph = preload("res://scripts/node_graph.gd")

var editor
var graph                       # NodeGraph (data model, authoritative)
var ge: GraphEdit
var side_box: VBoxContainer
var preview: TextureRect
var preview_tex: ImageTexture
var per_face_btn: CheckButton
var snap_btn: CheckButton
var add_menu: PopupMenu
var _add_pos := Vector2.ZERO
var _dirty_timer: Timer


## Node types for the Generators (no inputs) and Modifiers (with inputs) pages.
static func generator_types() -> Array:
	return NodeGraph.ADD_ORDER.filter(func(t): return NodeGraph.TYPES[t].inputs.is_empty())


static func modifier_types() -> Array:
	return NodeGraph.ADD_ORDER.filter(func(t): return not NodeGraph.TYPES[t].inputs.is_empty())


static func type_title(t: String) -> String:
	return String(NodeGraph.TYPES[t].title).capitalize()


func setup(ed) -> void:
	editor = ed
	graph = NodeGraph.new()
	graph.load_preset("Bricks")
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 6)

	# Graph.
	ge = GraphEdit.new()
	ge.size_flags_vertical = Control.SIZE_EXPAND_FILL
	ge.custom_minimum_size = Vector2(240, 90)
	ge.right_disconnects = true
	ge.show_zoom_label = false
	ge.minimap_enabled = false
	ge.show_menu = false
	ge.resized.connect(func(): fit_view.call_deferred())
	ge.connection_request.connect(_on_connect)
	ge.disconnection_request.connect(_on_disconnect)
	ge.delete_nodes_request.connect(_on_delete_request)
	ge.popup_request.connect(_on_popup_request)
	add_child(ge)
	add_menu = PopupMenu.new()
	for t in NodeGraph.ADD_ORDER:
		add_menu.add_item(type_title(t))
	add_menu.index_pressed.connect(func(i): _add_node(NodeGraph.ADD_ORDER[i], _add_pos))
	add_child(add_menu)

	# Preview + bake (placed in the side panel by the editor).
	side_box = VBoxContainer.new()
	side_box.add_theme_constant_override("separation", 8)
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", UiTheme.bubble(UiTheme.BLACK, 12, Color(0, 0, 0, 0), 0, 6.0))
	frame.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	preview = TextureRect.new()
	preview.custom_minimum_size = Vector2(128, 128)
	preview.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	preview.stretch_mode = TextureRect.STRETCH_SCALE
	frame.add_child(preview)
	side_box.add_child(frame)
	var bake_head := Label.new()
	bake_head.text = "Bake"
	bake_head.modulate = Color(1, 1, 1, 0.6)
	side_box.add_child(bake_head)
	per_face_btn = CheckButton.new()
	per_face_btn.text = "One pattern per face"
	per_face_btn.button_pressed = true
	per_face_btn.focus_mode = Control.FOCUS_NONE
	per_face_btn.tooltip_text = "On: every face gets the whole pattern. Off: the pattern spans the texture."
	per_face_btn.toggled.connect(func(_v): queue_preview())
	side_box.add_child(per_face_btn)
	snap_btn = CheckButton.new()
	snap_btn.text = "Snap to palette"
	snap_btn.focus_mode = Control.FOCUS_NONE
	snap_btn.tooltip_text = "Round every pixel to the nearest palette colour (pixel-art look)"
	snap_btn.toggled.connect(func(_v): queue_preview())
	side_box.add_child(snap_btn)
	var bake_btn := Button.new()
	bake_btn.text = "Bake to selected faces"
	bake_btn.focus_mode = Control.FOCUS_NONE
	bake_btn.tooltip_text = "Write the pattern into the texture (all faces if none selected)"
	bake_btn.icon = UiIcons.texture("bake", 18, UiTheme.TEXT)
	bake_btn.set_meta("icon_id", "bake")
	UiTheme.tint_button(bake_btn, UiTheme.PURPLE)
	bake_btn.pressed.connect(func(): editor.bake_nodes())
	UiFx.bouncy(bake_btn)
	side_box.add_child(bake_btn)
	var hint := Label.new()
	hint.text = "Right-click the graph to add a node.\nDrag between sockets to connect, right-click a socket to disconnect.\nAll faces are baked if none are selected."
	hint.modulate = Color(1, 1, 1, 0.55)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	side_box.add_child(hint)

	_dirty_timer = Timer.new()
	_dirty_timer.one_shot = true
	_dirty_timer.wait_time = 0.12
	_dirty_timer.timeout.connect(_update_preview)
	add_child(_dirty_timer)
	_style_graph()
	rebuild()


## Adds a node of `type` in the middle of the visible graph (Generators / Modifiers pages).
func add_node_centre(type: String) -> void:
	_add_node(type, _centre_pos())


func delete_selected() -> void:
	_delete_selected()


func _style_graph() -> void:
	var t := Theme.new()
	t.set_stylebox("panel", "GraphEdit", UiTheme.bubble(UiTheme.BLACK, 14, Color(0, 0, 0, 0), 0, 0.0))
	t.set_color("grid_major", "GraphEdit", Color(UiTheme.TEXT, 0.08))
	t.set_color("grid_minor", "GraphEdit", Color(UiTheme.TEXT, 0.03))
	var node := UiTheme.bubble(UiTheme.GREY_DARK, 12, UiTheme.GREY_MID, 2, 8.0)
	node.corner_radius_top_left = 0
	node.corner_radius_top_right = 0
	node.border_width_top = 0
	t.set_stylebox("panel", "GraphNode", node)
	var node_sel := node.duplicate() as StyleBoxFlat
	node_sel.border_color = UiTheme.PURPLE
	t.set_stylebox("panel_selected", "GraphNode", node_sel)
	var tb := UiTheme.bubble(UiTheme.GREY, 12, UiTheme.GREY_MID, 2, 6.0)
	tb.corner_radius_bottom_left = 0
	tb.corner_radius_bottom_right = 0
	tb.border_width_bottom = 0
	t.set_stylebox("titlebar", "GraphNode", tb)
	var tbs := UiTheme.bubble(UiTheme.PURPLE.darkened(0.35), 12, UiTheme.PURPLE, 2, 6.0)
	tbs.corner_radius_bottom_left = 0
	tbs.corner_radius_bottom_right = 0
	tbs.border_width_bottom = 0
	t.set_stylebox("titlebar_selected", "GraphNode", tbs)
	t.set_color("font_color", "Label", UiTheme.TEXT)
	t.set_constant("separation", "GraphNode", 4)
	ge.theme = t


# ---------------------------------------------------------------- model <-> UI

func load_preset(name: String) -> void:
	graph.load_preset(name)
	rebuild()


func rebuild() -> void:
	ge.clear_connections()
	for c in ge.get_children():
		if c is GraphNode:
			ge.remove_child(c)
			c.queue_free()
	for id in graph.nodes.keys():
		ge.add_child(_make_node(id))
	for l in graph.links:
		ge.connect_node(l.from, 0, l.to, l.port)
	fit_view.call_deferred()
	queue_preview()


## Zoom and scroll so every node is visible.
func fit_view() -> void:
	var box := Rect2()
	var first := true
	for c in ge.get_children():
		if c is GraphNode:
			var r := Rect2(c.position_offset, c.size)
			box = r if first else box.merge(r)
			first = false
	if first or ge.size.x < 10:
		return
	box = box.grow(20)
	var z: float = clamp(min(ge.size.x / box.size.x, ge.size.y / box.size.y), 0.35, 1.0)
	ge.zoom = z
	ge.scroll_offset = box.position * z - (ge.size - box.size * z) * 0.5


func _make_node(id: String) -> GraphNode:
	var n: Dictionary = graph.nodes[id]
	var spec: Dictionary = NodeGraph.TYPES[n.type]
	var gn := GraphNode.new()
	gn.name = id
	gn.title = String(spec.title).capitalize()
	gn.position_offset = n.pos
	gn.position_offset_changed.connect(func(): graph.nodes[id].pos = gn.position_offset)
	var socket := UiTheme.GREEN
	var inputs: Array = spec.inputs
	var rows: int = max(1, inputs.size())
	for i in rows:
		var l := Label.new()
		l.text = inputs[i] if i < inputs.size() else "Out"
		if i >= inputs.size() or n.type != "output":
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		gn.add_child(l)
		var has_in: bool = i < inputs.size()
		var has_out: bool = i == 0 and n.type != "output"
		gn.set_slot(i, has_in, 0, socket, has_out, 0, socket)
	for p in spec.params:
		gn.add_child(_param_control(id, p, n.params[p[0]]))
	return gn


func _param_control(id: String, p: Array, value) -> Control:
	var row := HBoxContainer.new()
	var l := Label.new()
	l.text = String(p[0]).capitalize()
	l.custom_minimum_size.x = 80
	row.add_child(l)
	match p[1]:
		NodeGraph.P_FLOAT, NodeGraph.P_INT:
			var s := SpinBox.new()
			s.min_value = p[3]
			s.max_value = p[4]
			s.step = p[5]
			s.value = value
			s.custom_minimum_size.x = 96
			s.value_changed.connect(func(v): _set_param(id, p[0], int(v) if p[1] == NodeGraph.P_INT else v))
			row.add_child(s)
		NodeGraph.P_COLOR:
			var cp := ColorPickerButton.new()
			cp.color = value
			cp.custom_minimum_size = Vector2(96, 26)
			cp.edit_alpha = false
			cp.color_changed.connect(func(c): _set_param(id, p[0], c))
			row.add_child(cp)
		NodeGraph.P_ENUM:
			var ob := OptionButton.new()
			for opt in p[3]:
				ob.add_item(opt)
			ob.selected = int(value)
			ob.item_selected.connect(func(i): _set_param(id, p[0], i))
			row.add_child(ob)
		NodeGraph.P_BOOL:
			var cb := CheckBox.new()
			cb.button_pressed = value
			cb.toggled.connect(func(v): _set_param(id, p[0], v))
			row.add_child(cb)
	return row


func _set_param(id: String, name: String, value) -> void:
	graph.set_param(id, name, value)
	queue_preview()


func _add_node(type: String, pos: Vector2) -> void:
	var id: String = graph.add_node(type, pos)
	ge.add_child(_make_node(id))
	queue_preview()


func _centre_pos() -> Vector2:
	return (ge.scroll_offset + ge.size * 0.4) / ge.zoom


func _on_popup_request(at: Vector2) -> void:
	_add_pos = (ge.scroll_offset + at) / ge.zoom
	add_menu.reset_size()
	add_menu.position = Vector2i(ge.get_screen_position() + at)
	add_menu.popup()


func _on_connect(from: StringName, from_port: int, to: StringName, to_port: int) -> void:
	if graph.connect_nodes(str(from), str(to), to_port):
		# One link per input: drop the old visual link first.
		for c in ge.get_connection_list():
			if str(c.to_node) == str(to) and c.to_port == to_port:
				ge.disconnect_node(c.from_node, c.from_port, c.to_node, c.to_port)
		ge.connect_node(from, from_port, to, to_port)
		queue_preview()


func _on_disconnect(from: StringName, from_port: int, to: StringName, to_port: int) -> void:
	graph.disconnect_input(str(to), to_port)
	ge.disconnect_node(from, from_port, to, to_port)
	queue_preview()


func _on_delete_request(names: Array) -> void:
	for n in names:
		_remove(str(n))
	queue_preview()


func _delete_selected() -> void:
	for c in ge.get_children():
		if c is GraphNode and c.selected:
			_remove(str(c.name))
	queue_preview()


func _remove(id: String) -> void:
	if id == "out":
		return
	graph.remove_node(id)
	for c in ge.get_connection_list():
		if str(c.from_node) == id or str(c.to_node) == id:
			ge.disconnect_node(c.from_node, c.from_port, c.to_node, c.to_port)
	var gn := ge.get_node_or_null(NodePath(id))
	if gn:
		ge.remove_child(gn)
		gn.queue_free()


# ---------------------------------------------------------------- preview

func queue_preview() -> void:
	if _dirty_timer and is_inside_tree():
		_dirty_timer.start()
	else:
		_update_preview()


func _update_preview() -> void:
	# Preview at the real pixel size the bake will have (honest for pixel art).
	var n: int = editor.node_preview_size(per_face_btn.button_pressed)
	var img: Image = graph.render(n, n, editor.palette_colors(), snap_btn.button_pressed)
	preview.tooltip_text = "Preview at bake resolution: %d x %d pixels" % [n, n]
	if preview_tex == null or Vector2i(preview_tex.get_size()) != img.get_size():
		preview_tex = ImageTexture.create_from_image(img)
		preview.texture = preview_tex
	else:
		preview_tex.update(img)
