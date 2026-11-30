extends Control
## HebiCAD editor: owns the document, selection, tools and the UI.

const MeshObj = preload("res://scripts/mesh_obj.gd")
const Ops = preload("res://scripts/ops.gd")
const Doc = preload("res://scripts/doc.gd")
const Exporter = preload("res://scripts/exporter.gd")
const ViewportPanel = preload("res://scripts/viewport_panel.gd")
const UVPanel = preload("res://scripts/uv_panel.gd")
const NodePanel = preload("res://scripts/node_panel.gd")
const SurfacePanel = preload("res://scripts/surface_panel.gd")
const Tutorial = preload("res://scripts/tutorial.gd")

const M_VERT := 0
const M_EDGE := 1
const M_FACE := 2
const M_OBJ := 3
const MODE_NAMES := ["Vertex", "Edge", "Face", "Object"]

var doc
var sel := {}                 # Vector3i -> true (see key helpers below)
var sel_mode := M_FACE
var tool := "select"          # select | color | texture
var cur_color := Color("d9774a")
var brush_size := 1.0
var snap_to_palette := false  # optional: round pencil/bucket strokes to the nearest palette colour
var snap := true
var grid := 0.25
var xf := {}                  # active modal transform
var hover_panel = null
var maximized = null

var views := []
var view_area: Control
var scene_root: Node3D
var mesh_nodes := []
var color_mat: StandardMaterial3D
var tex_mat: StandardMaterial3D
var tex: ImageTexture
var uv_panel
var status: Label
var title_label: Label
var ui_mode := "model"        # model | paint | nodes | surface
var _model_maximized = null
var nodes_panel
var surface_panel
var tutorial
var _mat_cache := {}
# Surface mode (per-face transparency "o" / reflectivity "r", 0-100).
var surf_prop := "o"
var surf_value := 50
var surf_page := "o"           # Surface page shown: l (light), o (transparency), r (reflectivity)
var surf_origin := Vector3(0, 0.5, 0)
var falloff_live := false
var falloff_strength := 100
var falloff_radius := 2.0
var falloff_curve := 0          # 0 smooth, 1 linear, 2 sharp, 3 constant
var falloff_invert := false
var surf_hover := -1            # value of the face under the mouse (-1 = none)
var context_menu: PopupMenu
var swatches := []
var mode_buttons := []        # selection-mode buttons (vertex, edge, face, object)
var tool_buttons := {}        # paint tool buttons
var color_preview: ColorPickerButton
var brush_slider: HSlider
var brush_label: Label
var file_dialog: FileDialog
var _dialog_action := ""
var confirm: ConfirmationDialog
var _confirm_action := Callable()
var help_dialog: AcceptDialog
var _stroke_open := false
var _last_paint_face := Vector2i(-1, -1)
var _last_title := ""
var last_message := ""


func _ready() -> void:
	_migrate_user_data()
	doc = Doc.new()
	get_tree().set_auto_accept_quit(false)
	_build_materials()
	_build_scene()
	_build_ui()
	_start_link()
	_sync_texture()
	var args := OS.get_cmdline_user_args()
	if args.size() > 0 and FileAccess.file_exists(args[0]):
		open_file(args[0])
	else:
		_add_object(Ops.make_primitive("Cube", cur_color))
		doc.dirty = false
	set_selection([])
	refresh(true)
	# Godot sets its own window title after startup; put ours back.
	_last_title = ""
	_update_status.call_deferred()


## The app was called Meshcraft, so its user:// folder moves from "Meshcraft" to "HebiCAD". On the first run
## the settings files (not caches, logs or test output) are copied across; the old folder is left in place.
func _migrate_user_data() -> void:
	var cur := OS.get_user_data_dir()
	var old := cur.get_base_dir().path_join("Meshcraft")
	if cur.get_file() != "HebiCAD" or not DirAccess.dir_exists_absolute(old):
		return
	var kinds := ["cfg", "json", "ini"]
	for f in DirAccess.get_files_at(cur):
		if f.get_extension() in kinds:
			return  # the new folder already has settings
	for f in DirAccess.get_files_at(old):
		if f.get_extension() in kinds:
			DirAccess.copy_absolute(old.path_join(f), cur.path_join(f))


# ---------------------------------------------------------------- the Hebi duo (HebiCAD + HebiBuild)

var link: HebiLink
var duo_box: HBoxContainer
var switch_btn: Button
var _other_alive := false


func _start_link() -> void:
	if not HebiLink.supported():
		return
	# Tests run headless and must not talk to (or hold the port of) real apps; --hebi-link switches it on there.
	if DisplayServer.get_name() == "headless" and not ("--hebi-link" in OS.get_cmdline_user_args()):
		return
	link = HebiLink.new()
	add_child(link)
	link.other_changed.connect(_on_other_changed)
	link.model_received.connect(_on_model_received)
	link.start("HebiCAD")


func _link_call(method: String) -> void:
	if link == null:
		message("Linking with HebiBuild is not available here")
		return
	link.call(method)
	# Docking resizes the window and undocking restores its old mode: make the maximise / restore icon follow.
	get_tree().create_timer(0.3).timeout.connect(_sync_max_icon)


func _on_other_changed(alive: bool) -> void:
	_other_alive = alive
	if switch_btn != null:
		switch_btn.set_meta("icon_col", UiTheme.GREEN if alive else UiTheme.TEXT)
		switch_btn.tooltip_text = "Switch to HebiBuild" + (" (it is open)" if alive else " (starts it)")
		switch_btn.icon = UiIcons.texture("swap", int(round(18 * UiTheme.ui_scale)), switch_btn.get_meta("icon_col"))


## HebiBuild asked to edit a model here (or the launcher passed one on the command line).
func _on_model_received(path: String) -> void:
	if path == "" or not FileAccess.file_exists(path):
		message("HebiBuild sent a model that could not be found")
		return
	_confirm_discard(func(): open_file(path))


## Exports the model as .glb into the shared folder (the document is left as it is) and hands it to HebiBuild.
func send_to_hebibuild() -> void:
	if link == null:
		message("Linking with HebiBuild is not available here")
		return
	if doc.objects.is_empty():
		message("Nothing to send: the model is empty")
		return
	var base: String = (doc.file_path.get_file().get_basename() if doc.file_path != "" else "model").replace(" ", "_").validate_filename()
	if base == "":
		base = "model"
	var path := HebiLink.shared_dir().path_join(base + ".glb")
	var err: Error = Exporter.export_gltf(doc, path)
	if err != OK:
		message("Could not send the model: " + error_string(err))
		return
	link.send_model(path)
	message("Sent %s to HebiBuild" % (base + ".glb"))


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_confirm_discard(func(): get_tree().quit())


# ================================================================ scene / materials

func _build_materials() -> void:
	color_mat = StandardMaterial3D.new()
	color_mat.vertex_color_use_as_albedo = true
	color_mat.vertex_color_is_srgb = true
	color_mat.roughness = 0.85
	color_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	tex_mat = StandardMaterial3D.new()
	tex_mat.roughness = 0.85
	tex_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	tex_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR


func _build_scene() -> void:
	scene_root = Node3D.new()
	scene_root.name = "Scene"
	add_child(scene_root)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-50), deg_to_rad(-35), 0)
	sun.light_energy = 1.0
	scene_root.add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.rotation = Vector3(deg_to_rad(-20), deg_to_rad(145), 0)
	fill.light_energy = 0.35
	scene_root.add_child(fill)
	scene_root.add_child(_grid_mesh(Vector3.RIGHT, Vector3.BACK, 2))
	scene_root.add_child(_grid_mesh(Vector3.RIGHT, Vector3.UP, 3))
	scene_root.add_child(_grid_mesh(Vector3.BACK, Vector3.UP, 4))


func _grid_mesh(a: Vector3, b: Vector3, layer: int) -> MeshInstance3D:
	var im := ImmediateMesh.new()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	im.surface_begin(Mesh.PRIMITIVE_LINES, mat)
	var n := 40
	var step := 0.5
	for i in range(-n, n + 1):
		var c := Color(1, 1, 1, 0.08) if i % 2 == 0 else Color(1, 1, 1, 0.035)
		if i == 0:
			c = _axis_color(b)
		im.surface_set_color(c)
		im.surface_add_vertex(a * (i * step) - b * (n * step))
		im.surface_add_vertex(a * (i * step) + b * (n * step))
		if i == 0:
			c = _axis_color(a)
		im.surface_set_color(c)
		im.surface_add_vertex(b * (i * step) - a * (n * step))
		im.surface_add_vertex(b * (i * step) + a * (n * step))
	im.surface_end()
	var mi := MeshInstance3D.new()
	mi.mesh = im
	mi.layers = 1 << (layer - 1)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


func _axis_color(v: Vector3) -> Color:
	if v == Vector3.RIGHT:
		return Color(0.85, 0.25, 0.25, 0.8)
	if v == Vector3.UP:
		return Color(0.25, 0.65, 0.25, 0.8)
	return Color(0.25, 0.45, 0.9, 0.8)


func _make_env(bg: Color) -> Environment:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = bg
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(1, 1, 1)
	env.ambient_light_energy = 0.55
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	# Reflective faces reflect a soft sky, while the visible background stays a flat colour.
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color("6f88c9")
	sm.sky_horizon_color = Color("f4ecd8")
	sm.ground_horizon_color = Color("c9b98f")
	sm.ground_bottom_color = Color("4a3f35")
	sky.sky_material = sm
	env.sky = sky
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	return env


# ================================================================ UI
# Hebiko's look (UiTheme, UiIcons, UiFx): HebiCAD draws its own slim title bar (menus, file name,
# Snap pop-over, window buttons), the views with a status pill, a resizable side panel (Paint: the
# texture, Nodes: preview and bake) and the bottom panel (DockPanel) with the mode switch, the
# mode's tools, its categories and a page strip. Tab / Shift+Tab still switch modes.

const DockPanel = preload("res://scripts/dock_panel.gd")
const DESIGN_SIZE := Vector2(1600, 900)
const SHAPE_COLOR := Color("d9774a")

var dock
var top_bar: PanelContainer
var menu_box: HBoxContainer
var hamb_menu: MenuButton
var logo: TextureRect
var snap_button: Button
var snap_popup: PopupPanel
var snap_check: CheckButton
var step_buttons := []
var side_btn: Button
var middle_row: HBoxContainer
var side_panel: PanelContainer
var side_split: Panel
var side_w_pref := 0.0
var paint_side: VBoxContainer
var nodes_side: VBoxContainer
var tex_info: Label
var status_pill: PanelContainer
var quad_button: Button
var tex_mode_buttons := {}
var _win_buttons: HBoxContainer
var _win_max_btn: Button
var _own_frame := false
var _icon_buttons := []
var _last_layout_size := Vector2.ZERO
var _side_narrow := false
var _side_open := false
var _compact := false
# Paint › Sheet layout (texture sheet big, 3D inset) and whether the paint tools also work on the model.
var paint_sheet := true
var paint_on_model := true
var sheet_holder: Control
var inset_frame: Panel
var layout_pill: PanelContainer
var layout_buttons := {}
var layout_chips := {}
var paint_model_check: CheckButton
var snap_palette_check: CheckButton
var _palette_popup: PopupPanel = null


func _build_ui() -> void:
	UiTheme.ui_scale = 1.0
	var th := UiTheme.make_theme()
	theme = th
	get_window().theme = th
	var bg := ColorRect.new()
	bg.color = UiTheme.BLACK
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.offset_left = 8
	root.offset_top = 8
	root.offset_right = -8
	root.offset_bottom = -8
	root.add_theme_constant_override("separation", 8)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# --- title bar: menus · app and file name · Snap · side panel · window buttons
	top_bar = PanelContainer.new()
	top_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(top_bar)
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 4)
	top_bar.add_child(bar)
	logo = TextureRect.new()
	logo.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	logo.custom_minimum_size = Vector2(26, 26)
	logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(logo)
	var menus := _menu_items()
	hamb_menu = MenuButton.new()
	hamb_menu.flat = true
	hamb_menu.focus_mode = Control.FOCUS_NONE
	hamb_menu.tooltip_text = "Menus"
	hamb_menu.set_meta("icon_id", "menu")
	_icon_buttons.append(hamb_menu)
	hamb_menu.visible = false
	for title in menus.keys():
		var sub := PopupMenu.new()
		_fill_menu(sub, _without_accels(menus[title]))
		hamb_menu.get_popup().add_submenu_node_item(title, sub)
	bar.add_child(hamb_menu)
	menu_box = HBoxContainer.new()
	menu_box.add_theme_constant_override("separation", 2)
	bar.add_child(menu_box)
	for title in menus.keys():
		var mb := MenuButton.new()
		mb.text = title
		mb.flat = true
		mb.focus_mode = Control.FOCUS_NONE
		_fill_menu(mb.get_popup(), menus[title])
		menu_box.add_child(mb)
	title_label = Label.new()
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title_label.clip_text = true
	title_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title_label.custom_minimum_size.x = 60
	title_label.modulate = Color(1, 1, 1, 0.75)
	title_label.mouse_filter = Control.MOUSE_FILTER_STOP
	title_label.gui_input.connect(_on_title_input)
	bar.add_child(title_label)
	_build_snap_popup()
	snap_button = _tb_button("Grid", "grid", "Grid snap and grid step (hold Ctrl to flip snap while dragging)")
	snap_button.pressed.connect(func() -> void:
		var r := snap_button.get_global_rect()
		snap_popup.reset_size()
		var x := clampf(r.end.x - snap_popup.size.x, 4.0, get_viewport_rect().size.x - snap_popup.size.x - 4.0)
		snap_popup.popup(Rect2i(Vector2i(int(x), int(r.end.y + 4.0)), Vector2i.ZERO)))
	bar.add_child(snap_button)
	side_btn = _tb_button("Texture", "panel", "Show / hide the side panel")
	side_btn.toggle_mode = true
	side_btn.visible = false
	side_btn.toggled.connect(func(on: bool) -> void:
		_side_open = on
		_update_side())
	bar.add_child(side_btn)
	if HebiLink.supported():  # the Hebi duo: swap with HebiBuild, share the screen, send the model
		duo_box = HBoxContainer.new()
		duo_box.add_theme_constant_override("separation", 4)
		bar.add_child(duo_box)
		switch_btn = _tb_button("", "swap", "Switch to HebiBuild (starts it)")
		switch_btn.pressed.connect(func(): _link_call("switch_to_other"))
		duo_box.add_child(switch_btn)
		var sbs := _tb_button("", "sidebyside", "Side by side with HebiBuild (press again to put both back)")
		sbs.pressed.connect(func(): _link_call("toggle_side_by_side"))
		duo_box.add_child(sbs)
		var sendb := _tb_button("", "send", "Send this model to HebiBuild (File › Send to HebiBuild)")
		sendb.pressed.connect(send_to_hebibuild)
		duo_box.add_child(sendb)
	_win_buttons = HBoxContainer.new()
	_win_buttons.add_theme_constant_override("separation", 4)
	bar.add_child(_win_buttons)
	var wsep := VSeparator.new()
	_win_buttons.add_child(wsep)
	var wmin := _tb_button("", "wmin", "Minimise")
	wmin.pressed.connect(func() -> void: get_window().mode = Window.MODE_MINIMIZED)
	_win_buttons.add_child(wmin)
	_win_max_btn = _tb_button("", "wmax", "Maximise")
	_win_max_btn.pressed.connect(_toggle_window_max)
	_win_buttons.add_child(_win_max_btn)
	var wclose := _tb_button("", "close", "Close (asks first if there are unsaved changes)")
	wclose.add_theme_stylebox_override("hover", UiTheme.bubble(Color(0.75, 0.22, 0.2), 14, Color(0.95, 0.35, 0.3), 2, 8.0))
	wclose.pressed.connect(func() -> void: _confirm_discard(func(): get_tree().quit()))
	_win_buttons.add_child(wclose)

	# --- middle: views (+ status pill) · side panel (drag its left edge to resize)
	middle_row = HBoxContainer.new()
	middle_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	middle_row.add_theme_constant_override("separation", 4)
	middle_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(middle_row)
	view_area = Control.new()
	view_area.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	view_area.size_flags_vertical = Control.SIZE_EXPAND_FILL
	view_area.clip_contents = true
	view_area.resized.connect(func() -> void:
		_layout_views()
		if _side_narrow:
			_update_side())
	middle_row.add_child(view_area)
	var ink_bg := ColorRect.new()
	ink_bg.color = UiTheme.BLACK
	ink_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	ink_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	view_area.add_child(ink_bg)
	# Paint › Sheet layout: the texture sheet fills the views area (the texture view moves in here) and the
	# 3D view becomes a framed inset in the corner, like picoCAD 2.
	sheet_holder = Control.new()
	sheet_holder.set_anchors_preset(Control.PRESET_FULL_RECT)
	sheet_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sheet_holder.visible = false
	view_area.add_child(sheet_holder)
	inset_frame = Panel.new()
	inset_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inset_frame.set_meta("no_scale", true)
	inset_frame.visible = false
	view_area.add_child(inset_frame)
	var persp_env := _make_env(Color("2b2b33"))
	var ortho_env := _make_env(Color("222228"))
	for spec in [["top", 2], ["persp", 2], ["front", 4], ["right", 8]]:
		var p = ViewportPanel.new()
		view_area.add_child(p)
		p.setup(self, spec[0], persp_env if spec[0] == "persp" else ortho_env, spec[1])
		views.append(p)
	# Paint layout switch on the views (also in Paint › Palette, and Space).
	layout_pill = PanelContainer.new()
	layout_pill.add_theme_stylebox_override("panel", UiTheme.bubble(Color(UiTheme.BLACK, 0.85), 999, Color(0, 0, 0, 0), 0, 3.0))
	layout_pill.visible = false
	view_area.add_child(layout_pill)
	var lh := HBoxContainer.new()
	lh.add_theme_constant_override("separation", 2)
	layout_pill.add_child(lh)
	var lg := ButtonGroup.new()
	for spec in [[true, "Sheet", "texture", "Sheet: the texture sheet big, every face's area outlined, the 3D view as an inset (Space)"],
			[false, "3D", "model", "3D: the model big, the texture in the side panel (Space)"]]:
		var b := _tb_button(spec[1], spec[2], spec[3])
		b.toggle_mode = true
		b.button_group = lg
		b.pressed.connect(set_paint_sheet.bind(spec[0]))
		lh.add_child(b)
		layout_buttons[spec[0]] = b
	status_pill = PanelContainer.new()
	status_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status_pill.set_meta("no_scale", true)
	status_pill.add_theme_stylebox_override("panel", UiTheme.bubble(Color(UiTheme.BLACK, 0.85), 999, Color(0, 0, 0, 0), 0, 6.0))
	view_area.add_child(status_pill)
	status = Label.new()
	status.clip_text = true
	status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status_pill.add_child(status)
	side_split = Panel.new()
	side_split.custom_minimum_size.x = 8
	side_split.mouse_default_cursor_shape = Control.CURSOR_HSIZE
	side_split.tooltip_text = "Drag to resize the side panel · double-click to reset"
	side_split.add_theme_stylebox_override("panel", UiTheme.bubble(Color(1, 1, 1, 0.06), 3, Color(0, 0, 0, 0), 0, 0.0))
	side_split.gui_input.connect(_on_side_split_input)
	middle_row.add_child(side_split)
	side_panel = PanelContainer.new()
	side_panel.set_meta("no_scale", true)
	side_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	middle_row.add_child(side_panel)
	var side_scroll := ScrollContainer.new()
	side_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	side_panel.add_child(side_scroll)
	var side_v := VBoxContainer.new()
	side_v.add_theme_constant_override("separation", 8)
	side_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	side_v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	side_scroll.add_child(side_v)
	# Paint: the texture.
	paint_side = VBoxContainer.new()
	paint_side.size_flags_vertical = Control.SIZE_EXPAND_FILL
	paint_side.add_theme_constant_override("separation", 8)
	side_v.add_child(paint_side)
	paint_side.add_child(_side_head("Texture", "texture"))
	tex_info = paint_side.get_child(0).get_child(2)
	uv_panel = UVPanel.new()
	uv_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	uv_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	uv_panel.custom_minimum_size = Vector2(200, 200)
	paint_side.add_child(uv_panel)
	uv_panel.setup(self)
	var tex_hint := Label.new()
	tex_hint.text = "Draw here or on the model. Wheel zooms, pixel grid from 6×. Alt+click picks a colour."
	tex_hint.modulate = Color(1, 1, 1, 0.55)
	tex_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	paint_side.add_child(tex_hint)
	# Nodes: preview and bake (the graph itself is in the bottom panel).
	var np = NodePanel.new()
	np.setup(self)
	np.set_meta("content", np)
	nodes_panel = np
	nodes_side = VBoxContainer.new()
	nodes_side.add_theme_constant_override("separation", 8)
	side_v.add_child(nodes_side)
	nodes_side.add_child(_side_head("Preview", "nodes"))
	nodes_side.add_child(np.side_box)

	# --- bottom panel: modes · tools · categories · page
	dock = DockPanel.new()
	dock.set_meta("no_scale", true)
	root.add_child(dock)
	dock.build()
	dock.mode_picked.connect(set_ui_mode)
	dock.cat_changed.connect(_on_dock_cat)
	_build_dock()

	# --- popups and dialogs
	context_menu = PopupMenu.new()
	var add_sub := PopupMenu.new()
	for k in Ops.PRIMITIVES:
		add_sub.add_item(k)
	add_sub.index_pressed.connect(func(i): add_primitive(Ops.PRIMITIVES[i]))
	context_menu.add_submenu_node_item("Add Shape", add_sub)
	context_menu.add_separator()
	_fill_menu(context_menu, [
		["Move", KEY_G, func(): _key_transform("move")],
		["Rotate", KEY_R, func(): _key_transform("rotate")],
		["Scale", KEY_T, func(): _key_transform("scale")],
		["Extrude", KEY_E | KEY_MASK_CTRL, extrude],
		["Bevel", KEY_B | KEY_MASK_CTRL, bevel],
		["Bridge", KEY_B | KEY_MASK_CTRL | KEY_MASK_SHIFT, bridge],
		["Combine Objects", KEY_J | KEY_MASK_CTRL, combine_objects],
		["Merge Vertices", KEY_M, merge],
		["Flip Normals", KEY_N, flip_normals],
		["Weld by Distance", 0, weld],
		["Duplicate", KEY_D | KEY_MASK_CTRL, duplicate_objects],
		["Delete", KEY_X, delete_selection],
		[],
		["Select All", KEY_A, select_all],
		["Frame Selection", KEY_F, frame_selection],
		["Single / Quad View", KEY_SPACE, toggle_maximize],
	], 100)
	add_child(context_menu)

	file_dialog = FileDialog.new()
	file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	file_dialog.size = Vector2i(860, 560)
	file_dialog.file_selected.connect(_on_file_selected)
	add_child(file_dialog)
	confirm = ConfirmationDialog.new()
	confirm.title = "Unsaved changes"
	confirm.dialog_text = "The current model has unsaved changes.\nDiscard them?"
	confirm.ok_button_text = "Discard"
	confirm.confirmed.connect(func(): _confirm_action.call())
	add_child(confirm)
	help_dialog = AcceptDialog.new()
	help_dialog.title = "Shortcuts"
	help_dialog.dialog_text = HELP_TEXT
	add_child(help_dialog)
	tutorial = Tutorial.new()
	add_child(tutorial)
	tutorial.setup(self)
	_update_snap_menu()
	set_ui_mode("model")
	get_viewport().size_changed.connect(_apply_responsive)
	_apply_responsive(true)
	_setup_window_frame()


## The five menus. Items: [label, accelerator, action]. Only the File / Edit undo-redo / Help items keep
## the accelerators they had in the old ◆ HEBICAD menu; the rest show their key in the label (the key
## itself is handled by the views, as before).
func _menu_items() -> Dictionary:
	var add_items := []
	for k in Ops.PRIMITIVES:
		add_items.append([k, 0, add_primitive.bind(k)])
	var menus := {
		"File": [
			["New", KEY_N | KEY_MASK_CTRL, func(): _confirm_discard(new_document)],
			["Open…", KEY_O | KEY_MASK_CTRL, func(): _confirm_discard(func(): _file_dialog("open"))],
			["Save", KEY_S | KEY_MASK_CTRL, save_or_ask],
			["Save As…", KEY_S | KEY_MASK_CTRL | KEY_MASK_SHIFT, func(): _file_dialog("save")],
			[],
			["Import Texture…", 0, func(): _file_dialog("texture")],
			["Export Texture PNG…", 0, func(): _file_dialog("texpng")],
			[],
			["Quit", KEY_Q | KEY_MASK_CTRL, func(): _confirm_discard(func(): get_tree().quit())],
		],
		"Edit": [
			["Undo", KEY_Z | KEY_MASK_CTRL, undo],
			["Redo", KEY_Y | KEY_MASK_CTRL, redo],
			[],
			["Move  (G)", 0, _in_model(func(): _key_transform("move"))],
			["Rotate  (R)", 0, _in_model(func(): _key_transform("rotate"))],
			["Scale  (T)", 0, _in_model(func(): _key_transform("scale"))],
			["Extrude  (Ctrl+E)", 0, _in_model(extrude)],
			["Bevel  (Ctrl+B)", 0, _in_model(bevel)],
			["Bridge  (Ctrl+Shift+B)", 0, _in_model(bridge)],
			["Combine Objects  (Ctrl+J)", 0, _in_model(combine_objects)],
			["Merge Vertices  (M)", 0, _in_model(merge)],
			["Flip Normals  (N)", 0, _in_model(flip_normals)],
			["Weld by Distance", 0, _in_model(weld)],
			["Duplicate  (Ctrl+D)", 0, duplicate_objects],
			["Delete  (X)", 0, _in_model(delete_selection)],
			[],
			["Select All  (Ctrl+A)", 0, select_all],
			["Colour Selected Faces  (C)", 0, apply_color],
		],
		"Add": add_items,
		"View": [
			["Single / Quad View  (Space)", 0, _in_model(toggle_maximize)],
			["Frame Selection  (F)", 0, frame_selection],
			["Reset Cameras", 0, reset_cameras],
			[],
			["Next Mode  (Tab)", 0, toggle_ui_mode.bind(1)],
			["Previous Mode  (Shift+Tab)", 0, toggle_ui_mode.bind(-1)],
		],
		"Help": [
			["Shortcuts…", KEY_F1, func(): help_dialog.popup_centered()],
			["Cat Tutorial (with the Godot plush)", KEY_F2, func(): tutorial.toggle()],
		],
	}
	if HebiLink.supported():  # the Hebi duo: HebiCAD with HebiBuild
		var file_items: Array = menus["File"]
		file_items.insert(file_items.size() - 2, [])
		file_items.insert(file_items.size() - 2, ["Send to HebiBuild", 0, send_to_hebibuild])
		menus["View"].append_array([[], ["Switch to HebiBuild", 0, func(): _link_call("switch_to_other")],
			["Side by side with HebiBuild", 0, func(): _link_call("toggle_side_by_side")]])
	return menus


## The ☰ menu on narrow windows repeats the menus without accelerators (the keys still work).
func _without_accels(items: Array) -> Array:
	var out := []
	for it in items:
		out.append([] if it.is_empty() else [it[0], 0, it[2]])
	return out


## Model-only actions picked from a menu in another mode switch to Model first.
func _in_model(cb: Callable) -> Callable:
	return func() -> void:
		if ui_mode != "model":
			set_ui_mode("model")
		cb.call()


func _build_snap_popup() -> void:
	snap_popup = PopupPanel.new()
	add_child(snap_popup)
	var sp := VBoxContainer.new()
	sp.add_theme_constant_override("separation", 6)
	snap_popup.add_child(sp)
	var head := Label.new()
	head.text = "Snapping"
	head.modulate = Color(1, 1, 1, 0.6)
	sp.add_child(head)
	snap_check = CheckButton.new()
	snap_check.text = "Snap to grid"
	snap_check.tooltip_text = "Moves and new points snap to the grid (hold Ctrl while dragging to flip it)"
	snap_check.focus_mode = Control.FOCUS_NONE
	snap_check.toggled.connect(func(on: bool) -> void:
		snap = on
		_update_snap_menu())
	sp.add_child(snap_check)
	var sh := Label.new()
	sh.text = "Grid step"
	sh.modulate = Color(1, 1, 1, 0.6)
	sp.add_child(sh)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	sp.add_child(row)
	var g := ButtonGroup.new()
	for st in GRID_STEPS:
		var b := Button.new()
		b.text = str(st)
		b.tooltip_text = "Grid step: %s units" % str(st)
		b.toggle_mode = true
		b.button_group = g
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(func() -> void:
			grid = st
			snap = true
			_update_snap_menu())
		row.add_child(b)
		step_buttons.append(b)
	var hint := Label.new()
	hint.text = "Hold Ctrl while dragging to flip snap."
	hint.modulate = Color(1, 1, 1, 0.5)
	sp.add_child(hint)


func _side_head(title: String, icon: String) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	var ic := TextureRect.new()
	ic.texture = UiIcons.texture(icon, 20, UiTheme.TEXT)
	ic.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	h.add_child(ic)
	var l := Label.new()
	l.text = title
	l.add_theme_font_size_override("font_size", 16)
	h.add_child(l)
	var info := Label.new()
	info.modulate = Color(1, 1, 1, 0.55)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	info.clip_text = true
	h.add_child(info)
	return h


## Title bar / panel button with a drawn icon (see UiIcons). Text may be "" for icon-only buttons.
func _tb_button(text: String, icon_id: String, tip: String) -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.set_meta("icon_id", icon_id)
	b.icon = UiIcons.texture(icon_id, int(round(18 * UiTheme.ui_scale)), UiTheme.TEXT)
	_icon_buttons.append(b)
	UiFx.bouncy(b)
	return b


## Tool-column button (the panel sizes it and draws its icon).
func _tool(icon_id: String, tip: String, cb: Callable, toggle := false, group: ButtonGroup = null) -> Button:
	var b := Button.new()
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.set_meta("icon_id", icon_id)
	b.toggle_mode = toggle
	if group != null:
		b.button_group = group
	b.pressed.connect(cb)
	return b


## Icons are drawn at the pixel size the UI scale needs, so they stay crisp.
func _refresh_icons() -> void:
	var k := UiTheme.ui_scale
	for b in _icon_buttons:
		if is_instance_valid(b):
			b.icon = UiIcons.texture(String(b.get_meta("icon_id")), int(round(18 * k)), b.get_meta("icon_col", UiTheme.TEXT))
	if dock != null:
		dock.apply_sizes()
	_update_logo()


func _update_logo() -> void:
	if logo != null:
		logo.texture = UiIcons.texture("model", int(round(20 * UiTheme.ui_scale)), DockPanel.mode_color(ui_mode))


func _build_dock() -> void:
	# Under the mode switch: single / quad view, frame, undo.
	quad_button = _tb_button("", "single", "Single / quad view (Space)")
	quad_button.pressed.connect(_in_model(toggle_maximize))
	dock.puck_row.add_child(quad_button)
	var fb := _tb_button("", "focus", "Frame selection (F)")
	fb.pressed.connect(frame_selection)
	dock.puck_row.add_child(fb)
	var ub := _tb_button("", "undo", "Undo (Ctrl+Z)")
	ub.pressed.connect(undo)
	dock.puck_row.add_child(ub)

	# Model tools.
	var sg := ButtonGroup.new()
	var sm_tips := ["Vertex (1)", "Edge (2)", "Face (3)", "Object (4)"]
	for m in 4:
		var b := _tool(["vert", "edge", "face", "obj"][m], sm_tips[m], set_sel_mode.bind(m), true, sg)
		dock.add_tool("model", b)
		mode_buttons.append(b)
	for t in [["move", "Move (G), or just drag the selection"], ["rotate", "Rotate (R)"], ["scale", "Scale (T)"]]:
		dock.add_tool("model", _tool(t[0], t[1], _key_transform.bind(t[0])))
	dock.add_tool("model", _tool("dup", "Duplicate (Ctrl+D)", duplicate_objects))
	dock.add_tool("model", _tool("del", "Delete (X)", delete_selection))
	dock.add_tool("model", _tool("redo", "Redo (Ctrl+Y)", redo))
	# Paint tools.
	var pg := ButtonGroup.new()
	for spec in [
		["texture", "pencil", "Pencil (B): paint pixels on the model or the texture"],
		["bucket", "bucket", "Bucket (G): flood-fill an area of the texture"],
		["color", "facefill", "Face colour (C): give whole faces a flat colour"],
		["pick", "picker", "Picker (I, or Alt+click): pick a colour"],
		["uv", "uv", "UVs (V): pick faces in 3D, drag their corners on the texture"],
	]:
		var b := _tool(spec[1], spec[2], set_tool.bind(spec[0]), true, pg)
		tool_buttons[spec[0]] = b
		dock.add_tool("paint", b)
	dock.add_tool("paint", _tool("unwrap", "Unwrap the selected faces (U)", unwrap_selected))
	dock.add_tool("paint", _tool("redo", "Redo (Ctrl+Y)", redo))
	# Nodes tools.
	dock.add_tool("nodes", _tool("del", "Delete the selected nodes (or press Delete over the graph)", func(): nodes_panel.delete_selected()))
	dock.add_tool("nodes", _tool("redo", "Redo (Ctrl+Y)", redo))
	# Surface tools.
	dock.add_tool("surface", _tool("focus", "Move the falloff origin to the selection", origin_to_selection))
	dock.add_tool("surface", _tool("undo", "Undo (Ctrl+Z)", undo))
	dock.add_tool("surface", _tool("redo", "Redo (Ctrl+Y)", redo))

	# Model categories.
	var shapes := ScrollContainer.new()
	shapes.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var srow := HBoxContainer.new()
	srow.add_theme_constant_override("separation", 6)
	srow.size_flags_vertical = Control.SIZE_EXPAND_FILL
	shapes.add_child(srow)
	for k in Ops.PRIMITIVES:
		var th: Array = _shape_thumb(k)
		var b := Button.new()
		b.text = k
		b.icon = th[0]
		b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(92, 0)
		b.size_flags_vertical = Control.SIZE_EXPAND_FILL
		b.add_theme_stylebox_override("normal", UiTheme.bubble(Color(0, 0, 0, 0), 12, Color(0, 0, 0, 0), 0, 6.0))
		b.add_theme_stylebox_override("hover", UiTheme.bubble(Color(UiTheme.GREEN, 0.14), 12, Color(UiTheme.GREEN, 0.6), 2, 6.0))
		b.add_theme_font_size_override("font_size", 12)
		b.pressed.connect(func() -> void:
			dock.hide_card()
			add_primitive(k))
		b.mouse_entered.connect(func() -> void: dock.show_card(th[0], k, th[1], "Click to add · also in the Add menu and the right-click menu"))
		b.mouse_exited.connect(func() -> void: dock.hide_card())
		srow.add_child(b)
	dock.add_category("model", "Shapes", "shapes", "Add a shape", shapes, "Click a shape to add it · or right-click a view › Add Shape")
	var mt := _page_flow()
	for c in [["Extrude", "extrude", "Ctrl+E", extrude], ["Bevel", "bevel", "Ctrl+B · wheel = segments", bevel],
			["Bridge", "bridge", "Ctrl+Shift+B · two edge loops or two faces", bridge],
			["Combine objects", "combine", "Ctrl+J", combine_objects], ["Merge vertices", "merge", "M", merge],
			["Flip normals", "flip", "N", flip_normals], ["Weld by distance", "weld", "", weld],
			["Colour faces", "facefill", "C · the current colour", apply_color], ["Select all", "face", "Ctrl+A", select_all]]:
		mt.add_child(_chip(c[0], c[1], c[2], c[3]))
	dock.add_category("model", "Mesh tools", "extrude", "Extrude, bevel, bridge, combine, merge, flip, weld", mt, "The same actions as the right-click menu")
	var vw := _page_flow()
	vw.add_child(_chip("Single / quad view", "quad", "Space", toggle_maximize))
	vw.add_child(_chip("Frame selection", "focus", "F", frame_selection))
	vw.add_child(_chip("Reset cameras", "rotate", "", reset_cameras))
	var vh := Label.new()
	vh.text = "Right / middle drag orbits (3D) or pans · wheel zooms · WASD / arrows nudge, PgUp / PgDn in depth · click a flat view's name to see it from the other side"
	vh.modulate = Color(1, 1, 1, 0.55)
	vh.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vh.custom_minimum_size.x = 420
	vw.add_child(vh)
	dock.add_category("model", "View", "quad", "Single / quad view, frame, reset cameras", vw, "")

	# Paint categories.
	var pal := _page_flow()
	pal.add_theme_constant_override("h_separation", 14)
	color_preview = ColorPickerButton.new()
	color_preview.custom_minimum_size = Vector2(50, 46)
	color_preview.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	color_preview.color = cur_color
	color_preview.focus_mode = Control.FOCUS_NONE
	color_preview.tooltip_text = "Current colour (click for any colour)"
	color_preview.color_changed.connect(set_color)
	pal.add_child(color_preview)
	var grid_c := GridContainer.new()
	grid_c.columns = 16
	grid_c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	grid_c.add_theme_constant_override("h_separation", 4)
	grid_c.add_theme_constant_override("v_separation", 4)
	for i in doc.palette.size():
		var sw := Button.new()
		sw.custom_minimum_size = Vector2(22, 22)
		sw.focus_mode = Control.FOCUS_NONE
		sw.button_down.connect(func(): set_color(Color(doc.palette[i])))
		sw.gui_input.connect(_on_swatch_input.bind(i))
		grid_c.add_child(sw)
		swatches.append(sw)
	pal.add_child(grid_c)
	_refresh_palette_ui()
	var brush_box := VBoxContainer.new()
	brush_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var bl := Label.new()
	bl.text = "Brush  [ ]"
	bl.modulate = Color(1, 1, 1, 0.6)
	brush_box.add_child(bl)
	var brow := HBoxContainer.new()
	brush_slider = HSlider.new()
	brush_slider.min_value = 1
	brush_slider.max_value = 32
	brush_slider.value = brush_size
	brush_slider.custom_minimum_size.x = 130
	brush_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	brush_slider.focus_mode = Control.FOCUS_NONE
	brush_slider.tooltip_text = "Brush size  [ ]"
	brush_slider.value_changed.connect(_on_brush_changed)
	brow.add_child(brush_slider)
	brush_label = Label.new()
	brush_label.custom_minimum_size.x = 46
	brow.add_child(brush_label)
	brush_box.add_child(brow)
	pal.add_child(brush_box)
	var lay_box := VBoxContainer.new()
	lay_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var ll := Label.new()
	ll.text = "Layout  (Space)"
	ll.modulate = Color(1, 1, 1, 0.6)
	lay_box.add_child(ll)
	var lrow := HBoxContainer.new()
	var lg2 := ButtonGroup.new()
	for spec in [[true, "Sheet", "Texture sheet big, 3D view as an inset"], [false, "3D", "Model big, texture in the side panel"]]:
		var b := Button.new()
		b.text = spec[1]
		b.tooltip_text = spec[2] + " (Space)"
		b.toggle_mode = true
		b.button_group = lg2
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(set_paint_sheet.bind(spec[0]))
		UiFx.bouncy(b)
		lrow.add_child(b)
		layout_chips[spec[0]] = b
	lay_box.add_child(lrow)
	paint_model_check = CheckButton.new()
	paint_model_check.text = "Paint on the model"
	paint_model_check.tooltip_text = "On: the paint tools also work on the 3D view. Off: clicking the model only picks a face, and you paint on the sheet."
	paint_model_check.focus_mode = Control.FOCUS_NONE
	paint_model_check.button_pressed = paint_on_model
	paint_model_check.toggled.connect(func(on: bool) -> void:
		paint_on_model = on
		message("Painting on the model is " + ("on" if on else "off: paint on the sheet")))
	lay_box.add_child(paint_model_check)
	pal.add_child(lay_box)
	var snap_box := VBoxContainer.new()
	snap_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var sl := Label.new()
	sl.text = "Palette"
	sl.modulate = Color(1, 1, 1, 0.6)
	snap_box.add_child(sl)
	snap_palette_check = CheckButton.new()
	snap_palette_check.text = "Snap painting to palette"
	snap_palette_check.tooltip_text = "On: the pencil and bucket round every stroke to the nearest of these 32 colours. Off: paint any colour. Right-click a swatch to recolour it; the texture itself is never changed, so this is always safe to toggle."
	snap_palette_check.focus_mode = Control.FOCUS_NONE
	snap_palette_check.button_pressed = snap_to_palette
	snap_palette_check.toggled.connect(func(on: bool) -> void:
		snap_to_palette = on
		message("Snap painting to palette is " + ("on" if on else "off")))
	snap_box.add_child(snap_palette_check)
	pal.add_child(snap_box)
	_update_brush_label()
	dock.add_category("paint", "Palette", "palette", "32 colours, the current colour and the brush size", pal, "Double-click a colour to give it to the selected faces · right-click a colour to recolour it")
	var tx := _page_flow()
	var tg := ButtonGroup.new()
	for spec in [[1, "Pixel art", "texture", "Crisp texels"], [2, "Smooth", "surface", "Photos / painted"]]:
		var b := _chip(spec[1], spec[2], spec[3], _on_tex_menu.bind(spec[0]))
		b.toggle_mode = true
		b.button_group = tg
		tex_mode_buttons[spec[0]] = b
		tx.add_child(b)
	tx.add_child(VSeparator.new())
	for i in TEX_SIZES.size():
		var b := Button.new()
		b.text = str(TEX_SIZES[i])
		b.tooltip_text = "Resize the texture to %d px" % TEX_SIZES[i]
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(_on_tex_menu.bind(10 + i))
		tx.add_child(b)
	tx.add_child(VSeparator.new())
	tx.add_child(_chip("Import image…", "bake", "PNG / JPG / WEBP", _on_tex_menu.bind(30)))
	tx.add_child(_chip("Export PNG…", "texture", "", _on_tex_menu.bind(31)))
	tx.add_child(_chip("Clear", "del", "", _on_tex_menu.bind(32)))
	dock.add_category("paint", "Texture", "texture", "Pixel art or smooth, size, import, export, clear", tx, "Images over 256 px switch to Smooth")
	var uvp := _page_flow()
	uvp.add_child(_chip("Give every face its own area", "unwrap", "Every face of the model gets its own area on the sheet (faces already painted keep their pixels)", give_every_face_an_area))
	uvp.add_child(_chip("Unwrap", "unwrap", "U · lay the selected faces out on the texture", unwrap_selected))
	uvp.add_child(_chip("Fill", "bucket", "Fill their texture area with the colour", fill_faces_texture))
	uvp.add_child(_chip("Rotate 90°", "rotate", "", rotate_uvs))
	uvp.add_child(_chip("Flip", "flip", "", flip_uvs))
	uvp.add_child(_chip("Plain", "face", "Stop texturing the selected faces", untexture_faces))
	dock.add_category("paint", "UVs", "uv", "Every face its own area, unwrap, fill, rotate, flip, plain", uvp, "UVs tool (V): pick faces, then drag the corners of their areas on the sheet to reshape them")

	# Nodes categories.
	dock.add_category("nodes", "Graph", "nodes", "The node graph", nodes_panel, "Right-click to add a node · drag between sockets to connect · right-click a socket to disconnect")
	for spec in [["Generators", "gen", NodePanel.generator_types()], ["Modifiers", "mod", NodePanel.modifier_types()]]:
		var f := _page_flow()
		for t in spec[2]:
			f.add_child(_chip(NodePanel.type_title(t), spec[1], "Add to the graph", func() -> void:
				nodes_panel.add_node_centre(t)
				dock.select_cat("Graph")))
		dock.add_category("nodes", spec[0], spec[1], "Add a %s node" % String(spec[0]).to_lower().trim_suffix("s"), f, "Click to add it to the graph")
	var pres := ScrollContainer.new()
	pres.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var prow := HBoxContainer.new()
	prow.add_theme_constant_override("separation", 6)
	prow.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pres.add_child(prow)
	for pr in NodePanel.NodeGraph.PRESETS:
		var g = NodePanel.NodeGraph.new()
		g.load_preset(pr)
		var b := Button.new()
		b.text = pr
		b.icon = ImageTexture.create_from_image(g.render(48, 48, palette_colors(), false))
		b.expand_icon = true
		b.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(88, 0)
		b.size_flags_vertical = Control.SIZE_EXPAND_FILL
		b.add_theme_font_size_override("font_size", 12)
		b.tooltip_text = "Load the %s preset (replaces the graph)" % pr
		b.pressed.connect(func() -> void:
			nodes_panel.load_preset(pr)
			dock.select_cat("Graph"))
		prow.add_child(b)
	dock.add_category("nodes", "Presets", "preset", "Load a preset graph", pres, "Replaces the graph")

	# Surface categories: all three show the same page; the category picks the property and its face graph.
	var sp = SurfacePanel.new()
	sp.setup(self)
	sp.set_meta("content", sp)
	surface_panel = sp
	var shint := "Click a face, then pull the circle in its graph · drag on the model moves the falloff origin"
	dock.add_category("surface", "Light", "light", "Aim the light on each face individually", sp, shint)
	dock.add_category("surface", "Transparency", "transp", "Per-face transparency, 0 (solid) to 100, and which way it points", sp, shint)
	dock.add_category("surface", "Reflectivity", "reflect", "Per-face reflectivity, 0 (matte) to 100 (a polished mirror), and where the shine sits", sp, shint)
	dock.show_cat("surface", "Transparency")


func _page_flow() -> HFlowContainer:
	var f := HFlowContainer.new()
	f.add_theme_constant_override("h_separation", 6)
	f.add_theme_constant_override("v_separation", 6)
	return f


## A page button with an icon and a key hint in its tooltip.
func _chip(text: String, icon_id: String, tip: String, cb: Callable) -> Button:
	var b := _tb_button(text, icon_id, (text + ("  (" + tip + ")" if tip != "" else "")))
	b.pressed.connect(cb)
	return b


## The primitive rendered by HebiCAD itself (a small off-screen view), plus its size for the hover card.
func _shape_thumb(kind: String) -> Array:
	var o = Ops.make_primitive(kind, SHAPE_COLOR)
	var box: AABB = o.aabb_world()
	var vp := SubViewport.new()
	vp.size = Vector2i(128, 128)
	vp.transparent_bg = true
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	add_child(vp)
	var we := WorldEnvironment.new()
	we.environment = _make_env(Color(0, 0, 0, 0))
	vp.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(deg_to_rad(-50), deg_to_rad(-35), 0)
	vp.add_child(sun)
	var mi := MeshInstance3D.new()
	mi.mesh = o.build_mesh(material_for)
	mi.transform = o.xform
	vp.add_child(mi)
	var cam := Camera3D.new()
	cam.fov = 30.0
	vp.add_child(cam)
	var c := box.get_center()
	var r := maxf(0.5, box.size.length() * 0.5)
	cam.look_at_from_position(c + Vector3(1.0, 0.75, 1.3).normalized() * r * 4.0, c)
	var info := "%d vertices · %d faces\n%.2f × %.2f × %.2f m  (W × H × D)" % [o.verts.size(), o.faces.size(), box.size.x, box.size.y, box.size.z]
	return [vp.get_texture(), info]


func _on_dock_cat(m: String, c: String) -> void:
	if m == "surface":
		if c == "Light":
			surf_page = "l"
			surface_panel.get_meta("content").set_page("l")
			_update_status()
		else:
			set_surface_prop("o" if c == "Transparency" else "r")


# ---------------------------------------------------------------- responsive layout

## Scales the UI with the window and adapts the layout. Called on every window resize.
func _apply_responsive(force := false) -> void:
	var vs := get_viewport_rect().size
	if vs.x < 2.0 or vs.y < 2.0 or (not force and vs == _last_layout_size):
		return
	_last_layout_size = vs
	# 1x at 1600 x 900, bigger on large windows, never below 0.8 so text stays readable.
	var s := snappedf(clampf(minf(vs.x / DESIGN_SIZE.x, vs.y / DESIGN_SIZE.y), 0.8, 2.2), 0.05)
	if absf(s - UiTheme.ui_scale) > 0.001 or force:
		UiTheme.ui_scale = s
		var th := UiTheme.make_theme()
		theme = th
		get_window().theme = th
		UiTheme.rescale_tree(self)
		_refresh_icons()
	# Layout steps by width at the current scale (the scale never goes below 0.8, so small windows
	# count as a bit wider than they are): icons only < 1250, side panel as a slide-over < 1150,
	# two-row bottom panel and ☰ menus < 900 (or on short windows).
	var w := vs.x / s
	_compact = w < 900.0 or vs.y / s < 640.0
	dock.set_compact(_compact)
	dock.set_narrow(w < 1250.0)
	menu_box.visible = not _compact
	hamb_menu.visible = _compact
	if duo_box != null:
		duo_box.visible = not _compact  # on very narrow windows the same actions are in the File and View menus
	_side_narrow = w < 1150.0
	var pw := clampf(vs.x * 0.24, 250.0 * s, 380.0 * s)
	if side_w_pref > 0.0:
		pw = clampf(side_w_pref * s, 200.0 * s, maxf(200.0 * s, vs.x * 0.5))
	side_panel.custom_minimum_size.x = pw
	side_split.custom_minimum_size.x = round(8 * s)
	_update_snap_menu()
	_update_side()
	_fit_dock()
	_fit_dock.call_deferred()


## The views always keep about 38 % of the window height; the bottom panel gets what is left (up to 55 %).
func _fit_dock() -> void:
	var vs := get_viewport_rect().size
	var chrome := top_bar.size.y + 40.0 * UiTheme.ui_scale
	dock.fit(clampf(vs.y - chrome - vs.y * 0.38, 0.0, vs.y * 0.55))


## Side panel: beside the views on wide windows; on small windows a slide-over opened from the title bar.
func _update_side() -> void:
	if side_panel == null:
		return
	var has := ui_mode == "nodes" or (ui_mode == "paint" and not paint_sheet)
	paint_side.visible = ui_mode == "paint"
	nodes_side.visible = ui_mode == "nodes"
	side_btn.visible = has and _side_narrow
	side_btn.text = "" if _compact else ("Texture" if ui_mode == "paint" else "Preview")
	side_btn.set_pressed_no_signal(_side_open)
	if not has:
		side_panel.visible = false
		side_split.visible = false
		return
	if _side_narrow:
		side_split.visible = false
		side_panel.top_level = true
		side_panel.visible = _side_open
		if _side_open:
			var r := view_area.get_global_rect()
			var w := minf(side_panel.custom_minimum_size.x, r.size.x - 20.0)
			side_panel.size = Vector2(w, r.size.y - 12.0)
			side_panel.position = Vector2(r.end.x - w - 6.0, r.position.y + 6.0)
			if not side_panel.has_meta("shown"):
				UiFx.fade_in(side_panel)
			side_panel.set_meta("shown", true)
		else:
			side_panel.remove_meta("shown")
	else:
		side_panel.top_level = false
		side_panel.visible = true
		side_split.visible = true
		middle_row.queue_sort()


func _on_side_split_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and (ev as InputEventMouseButton).double_click:
		side_w_pref = 0.0
		_apply_responsive(true)
	elif ev is InputEventMouseMotion and (ev as InputEventMouseMotion).button_mask & MOUSE_BUTTON_MASK_LEFT:
		var cur := side_panel.custom_minimum_size.x / UiTheme.ui_scale
		side_w_pref = clampf(cur - (ev as InputEventMouseMotion).relative.x / UiTheme.ui_scale, 200.0,
			get_viewport_rect().size.x * 0.5 / UiTheme.ui_scale)
		side_panel.custom_minimum_size.x = side_w_pref * UiTheme.ui_scale


func status_pill_height() -> float:
	return status_pill.get_combined_minimum_size().y + 14.0 * UiTheme.ui_scale if status_pill != null else 0.0


## Status text in a rounded pill at the bottom of the views.
func _place_status() -> void:
	if status_pill == null or view_area == null:
		return
	var s := view_area.size
	var font := status.get_theme_font("font")
	var fs := status.get_theme_font_size("font_size")
	var tw := font.get_string_size(status.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var w := minf(tw + 34.0 * UiTheme.ui_scale, s.x * 0.92)
	var h := status_pill.get_combined_minimum_size().y
	status_pill.size = Vector2(w, h)
	status_pill.position = Vector2(round((s.x - w) * 0.5), s.y - h - 10.0 * UiTheme.ui_scale)
	status_pill.visible = status.text != ""


# ---------------------------------------------------------------- HebiCAD's own title bar

## Desktop: the OS title bar is replaced by HebiCAD's (name, minimise, maximise, close).
func _setup_window_frame() -> void:
	_own_frame = DisplayServer.get_name() not in ["headless", "Android", "iOS", "Web"] and not OS.has_feature("mobile")
	_win_buttons.visible = _own_frame
	if not _own_frame:
		return
	get_window().borderless = true
	# Thin invisible edges to resize the window (a borderless window has no OS frame to grab).
	var edges := [
		[DisplayServer.WINDOW_EDGE_LEFT, Control.PRESET_LEFT_WIDE, Control.CURSOR_HSIZE],
		[DisplayServer.WINDOW_EDGE_RIGHT, Control.PRESET_RIGHT_WIDE, Control.CURSOR_HSIZE],
		[DisplayServer.WINDOW_EDGE_TOP, Control.PRESET_TOP_WIDE, Control.CURSOR_VSIZE],
		[DisplayServer.WINDOW_EDGE_BOTTOM, Control.PRESET_BOTTOM_WIDE, Control.CURSOR_VSIZE],
		[DisplayServer.WINDOW_EDGE_TOP_LEFT, Control.PRESET_TOP_LEFT, Control.CURSOR_FDIAGSIZE],
		[DisplayServer.WINDOW_EDGE_BOTTOM_RIGHT, Control.PRESET_BOTTOM_RIGHT, Control.CURSOR_FDIAGSIZE],
		[DisplayServer.WINDOW_EDGE_TOP_RIGHT, Control.PRESET_TOP_RIGHT, Control.CURSOR_BDIAGSIZE],
		[DisplayServer.WINDOW_EDGE_BOTTOM_LEFT, Control.PRESET_BOTTOM_LEFT, Control.CURSOR_BDIAGSIZE],
	]
	var layer := CanvasLayer.new()
	layer.layer = 10
	add_child(layer)
	for e: Array in edges:
		var c := Control.new()
		c.set_anchors_and_offsets_preset(e[1])
		var t := 5.0
		match int(e[1]):
			Control.PRESET_LEFT_WIDE:
				c.offset_right = t
			Control.PRESET_RIGHT_WIDE:
				c.offset_left = -t
			Control.PRESET_TOP_WIDE:
				c.offset_bottom = t
			Control.PRESET_BOTTOM_WIDE:
				c.offset_top = -t
			_:
				c.custom_minimum_size = Vector2(12, 12)
				c.size = Vector2(12, 12)
				c.set_anchors_and_offsets_preset(e[1], Control.PRESET_MODE_MINSIZE)
		c.mouse_default_cursor_shape = e[2]
		c.mouse_filter = Control.MOUSE_FILTER_STOP
		c.set_meta("no_scale", true)
		var edge: int = e[0]
		c.gui_input.connect(func(ev: InputEvent) -> void:
			if ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed \
					and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT \
					and get_window().mode == Window.MODE_WINDOWED:
				get_window().start_resize(edge))
		layer.add_child(c)
	get_window().size_changed.connect(_sync_max_icon)
	title_label.tooltip_text = "Drag to move the window · double-click to maximise"


func _on_title_input(ev: InputEvent) -> void:
	if not _own_frame or not (ev is InputEventMouseButton):
		return
	var mb := ev as InputEventMouseButton
	if mb.button_index != MOUSE_BUTTON_LEFT or not mb.pressed:
		return
	if mb.double_click:
		_toggle_window_max()
	elif get_window().mode == Window.MODE_WINDOWED:
		get_window().start_drag()


func _toggle_window_max() -> void:
	var w := get_window()
	w.mode = Window.MODE_WINDOWED if w.mode == Window.MODE_MAXIMIZED else Window.MODE_MAXIMIZED
	_sync_max_icon()


func _sync_max_icon() -> void:
	if _win_max_btn == null:
		return
	var maxed := get_window().mode == Window.MODE_MAXIMIZED
	_win_max_btn.set_meta("icon_id", "wrestore" if maxed else "wmax")
	_win_max_btn.icon = UiIcons.texture(String(_win_max_btn.get_meta("icon_id")), int(round(18 * UiTheme.ui_scale)), UiTheme.TEXT)
	_win_max_btn.tooltip_text = "Restore" if maxed else "Maximise"


const GRID_STEPS := [0.05, 0.1, 0.125, 0.25, 0.5, 1.0]
const TEX_SIZES := [32, 64, 128, 256, 512, 1024]

const HELP_TEXT := """TAB          switch MODEL / PAINT / NODES / SURFACE (SHIFT+TAB back)
RIGHT-CLICK  view menu - drag to orbit (3D) or pan (2D)
WHEEL        zoom      SPACE  maximise view      F  frame
CLICK A VIEW NAME  flip it: TOP / BOTTOM, FRONT / BACK, RIGHT / LEFT

MODEL
1 2 3 4      vertex / edge / face / object
DRAG         move selection (grid snap, CTRL flips)
G R T        move / rotate / scale, X Y Z lock axis
WASD / ARROWS nudge selection one grid step   PGUP / PGDN  nudge in depth
CTRL+A       select all     ALT+A  select none
CTRL+E (or E)  extrude     CTRL+B  bevel (wheel = segments)
CTRL+SHIFT+B  bridge two edge loops / two faces (wheel = divisions)
CTRL+J        combine selected objects into one (so they can be bridged)
M  merge     N  flip     X  delete     CTRL+D  copy
C            colour selected faces

PAINT
B  pencil    G  bucket fill    C  face colour
I  picker    V  edit UVs       U  unwrap faces
[ ]          brush size        ALT+CLICK  pick colour
SPACE        Sheet layout (one big sheet, model inset) / 3D layout
PAINT › TEXTURE  pixel art or smooth, size, import (any size)

SURFACE
CLICK        pick a face (SHIFT adds)     DRAG  move the falloff origin
GRAPH        pull the circle: the property points the other way
             double-click the graph to reset

CTRL+N O S   new / open / save    CTRL+Z Y  undo / redo    CTRL+Q  quit"""



func _fill_menu(pm: PopupMenu, items: Array, id_base := 0) -> void:
	var actions := []
	for it in items:
		if it.is_empty():
			pm.add_separator()
			actions.append(Callable())
			continue
		pm.add_item(it[0], id_base + actions.size(), it[1])
		actions.append(it[2])
	pm.id_pressed.connect(_on_menu_id.bind(actions, id_base))


func _popup_at(pm: PopupMenu, pos: Vector2) -> void:
	pm.reset_size()
	pm.position = Vector2i(pos)
	pm.popup()


func show_context_menu(global_pos: Vector2) -> void:
	_popup_at(context_menu, global_pos)


## Title-bar Snap button and its pop-over follow `snap` and `grid`.
func _update_snap_menu() -> void:
	if snap_button == null:
		return
	var narrow := get_viewport_rect().size.x / UiTheme.ui_scale < 1150.0
	snap_button.text = "" if narrow else (("Grid %s" % str(grid)) if snap else "Grid off")
	snap_button.tooltip_text = ("Grid snap: step %s" % str(grid) if snap else "Grid snap: off") + "\n(hold Ctrl to flip snap while dragging)"
	snap_check.set_pressed_no_signal(snap)
	for i in GRID_STEPS.size():
		step_buttons[i].set_pressed_no_signal(snap and is_equal_approx(GRID_STEPS[i], grid))


func _on_swatch_input(ev: InputEvent, idx: int) -> void:
	if ev is InputEventMouseButton and ev.pressed:
		if ev.button_index == MOUSE_BUTTON_LEFT and ev.double_click:
			set_color(Color(doc.palette[idx]))
			apply_color()
		elif ev.button_index == MOUSE_BUTTON_RIGHT:
			_edit_palette_swatch(idx)


## Right-click a palette swatch: pick its new colour. Only the 32-colour convenience palette
## changes (and it's undoable, like a paint stroke) — existing texture pixels are untouched.
func _edit_palette_swatch(idx: int) -> void:
	if _palette_popup:
		_palette_popup.queue_free()
		_palette_popup = null
	doc.push_undo()
	var pop := PopupPanel.new()
	var cp := ColorPicker.new()
	cp.color = Color(doc.palette[idx])
	cp.edit_alpha = false
	pop.add_child(cp)
	add_child(pop)
	_palette_popup = pop
	var changed := [false]   # one-elem array: a reference type, so both closures below share it
	cp.color_changed.connect(func(c: Color) -> void:
		changed[0] = true
		doc.palette[idx] = c.to_html(false)
		_refresh_palette_ui())
	pop.popup_hide.connect(func() -> void:
		if not changed[0]:
			doc.cancel_last()
		if _palette_popup == pop:
			_palette_popup = null
		pop.queue_free())
	var at := Vector2i(get_viewport().get_mouse_position())
	pop.popup(Rect2i(at, Vector2i(260, 300)))


## Re-colour the palette swatch buttons from doc.palette (after an edit, undo/redo, or a new/
## loaded document).
func _refresh_palette_ui() -> void:
	for i in swatches.size():
		if i >= doc.palette.size():
			break
		var sw = swatches[i]
		var col := Color(doc.palette[i])
		var sbx := UiTheme.bubble(col, 7, Color(0, 0, 0, 0), 0, 0.0)
		var sbs := UiTheme.bubble(col, 7, UiTheme.TEXT, 2, 0.0)
		sw.add_theme_stylebox_override("normal", sbx)
		sw.add_theme_stylebox_override("hover", UiTheme.bubble(col, 7, UiTheme.GREEN, 2, 0.0))
		sw.add_theme_stylebox_override("pressed", sbs)
		sw.set_meta("normal", sbx)
		sw.set_meta("selected", sbs)
		sw.set_meta("color", col)
		sw.tooltip_text = "#" + String(doc.palette[i]) + " · double-click to colour the selected faces · right-click to recolour"


func reset_cameras() -> void:
	for v in views:
		v.reset_view()


func _on_brush_changed(v: float) -> void:
	brush_size = v
	_update_brush_label()


func _update_brush_label() -> void:
	if brush_label:
		brush_label.text = "%d px" % int(brush_size)
	if uv_panel:
		uv_panel.queue_redraw()


const UI_MODES := ["model", "paint", "nodes", "surface"]


func set_ui_mode(m: String) -> void:
	if xf.size() > 0:
		cancel_transform()
	var was: String = ui_mode
	ui_mode = m
	last_message = ""
	get_viewport().gui_release_focus()
	dock.hide_card()
	dock.set_mode(m)
	snap_button.visible = m == "model"
	_update_side()
	_update_logo()
	if was == "model" and m != "model":
		_model_maximized = maximized
	if m == "model":
		maximized = _model_maximized
		tool = "select"
	else:
		maximized = views[1]
		if sel_mode != M_FACE:
			set_sel_mode(M_FACE)
		match m:
			"paint":
				if tool in ["select", "surface"]:
					tool = "texture"
			"nodes":
				tool = "select"
			"surface":
				tool = "surface"
	_layout_views()
	refresh(true)


func toggle_ui_mode(step := 1) -> void:
	var i := UI_MODES.find(ui_mode)
	set_ui_mode(UI_MODES[posmod(i + step, UI_MODES.size())])


## Paint: Sheet layout (true) or 3D layout (false). Space switches in Paint mode.
func set_paint_sheet(on: bool) -> void:
	paint_sheet = on
	_update_side()
	_layout_views()
	refresh(false)
	message("Sheet layout: every face's area on one big sheet, the model in the corner" if on else "3D layout: the model big, the texture in the side panel")


func _sync_layout_buttons() -> void:
	for k in layout_buttons:
		layout_buttons[k].set_pressed_no_signal(k == paint_sheet)
	for k in layout_chips:
		layout_chips[k].set_pressed_no_signal(k == paint_sheet)


## Every face of the model gets its own area on the sheet (painted faces keep their pixels; one undo step).
func give_every_face_an_area() -> void:
	if doc.objects.is_empty():
		message("The model is empty")
		return
	if sel_mode != M_FACE:
		set_sel_mode(M_FACE)
	var keep := sel.keys()
	select_all()
	unwrap_selected()
	set_selection(keep)
	message("Every face now has its own area on the sheet")


func _layout_views() -> void:
	var s := view_area.size
	var gap := 2.0
	var k := UiTheme.ui_scale
	var pad: float = round(10.0 * k)
	var sheet := ui_mode == "paint" and paint_sheet
	if uv_panel != null and sheet_holder != null:
		if sheet and uv_panel.get_parent() != sheet_holder:
			uv_panel.reparent(sheet_holder, false)
		elif not sheet and uv_panel.get_parent() != paint_side:
			uv_panel.reparent(paint_side, false)
			paint_side.move_child(uv_panel, 1)
		sheet_holder.visible = sheet
		inset_frame.visible = sheet
	if layout_pill != null:
		layout_pill.visible = ui_mode == "paint"
		_sync_layout_buttons()
		layout_pill.reset_size()
		var ps := layout_pill.get_combined_minimum_size()
		layout_pill.size = ps
		layout_pill.position = Vector2(pad, pad) if sheet else Vector2(round((s.x - ps.x) * 0.5), pad)
	if sheet and maximized != null:
		# The 3D view as a framed inset in the top-right corner; the sheet takes the rest.
		for v in views:
			v.visible = v == maximized
		var w := minf(clampf(s.x * 0.34, 200.0 * k, 460.0 * k), s.x * 0.5)
		var h := minf(clampf(s.y * 0.42, 150.0 * k, 340.0 * k), s.y * 0.6)
		maximized.position = Vector2(s.x - w - pad, pad).round()
		maximized.size = Vector2(w, h).round()
		var fw: float = round(3.0 * k)
		inset_frame.position = maximized.position - Vector2(fw, fw)
		inset_frame.size = maximized.size + Vector2(fw, fw) * 2.0
		inset_frame.add_theme_stylebox_override("panel", UiTheme.bubble(UiTheme.PURPLE, 6, UiTheme.PURPLE, 0, 0.0))
		var top: float = pad + (layout_pill.size.y + pad if layout_pill != null else 0.0)
		var right: float = s.x - pad if s.x - w - pad * 3.0 < s.x * 0.5 else s.x - w - pad * 3.0
		uv_panel.position = Vector2(pad, top)
		uv_panel.size = Vector2(maxf(100.0, right - pad), maxf(100.0, s.y - top - pad - status_pill_height()))
	elif maximized != null:
		for v in views:
			v.visible = v == maximized
		maximized.position = Vector2.ZERO
		maximized.size = s
	else:
		var hw := floorf((s.x - gap) * 0.5)
		var hh := floorf((s.y - gap) * 0.5)
		var rects := [Rect2(0, 0, hw, hh), Rect2(hw + gap, 0, s.x - hw - gap, hh), Rect2(0, hh + gap, hw, s.y - hh - gap), Rect2(hw + gap, hh + gap, s.x - hw - gap, s.y - hh - gap)]
		for i in views.size():
			views[i].visible = true
			views[i].position = rects[i].position
			views[i].size = rects[i].size
	for v in views:
		v.update_camera()
	if quad_button != null:
		var single := maximized != null
		quad_button.set_meta("icon_id", "quad" if single else "single")
		quad_button.icon = UiIcons.texture(String(quad_button.get_meta("icon_id")), int(round(18 * UiTheme.ui_scale)), UiTheme.TEXT)
		quad_button.tooltip_text = ("Quad view" if single else "Single view") + " (Space)"
		quad_button.disabled = ui_mode != "model"
	_place_status()


func toggle_maximize() -> void:
	if ui_mode != "model":
		return
	if maximized != null:
		maximized = null
	else:
		maximized = hover_panel if hover_panel != null else views[1]
	_layout_views()


# ================================================================ refresh

func refresh(rebuild := true) -> void:
	if rebuild:
		_sync_meshes()
	for v in views:
		v.overlay.queue_redraw()
	if uv_panel:
		uv_panel.queue_redraw()
	if ui_mode == "nodes" and nodes_panel:
		nodes_panel.get_meta("content").queue_preview()
	if ui_mode == "surface" and surface_panel:
		surface_panel.get_meta("content").sync()
	_update_status()


## Material for a group of faces: plain colour (vertex colours) or the texture, with the
## face group's transparency (0-100) and reflectivity (0-100). Faces with per-face directions (light,
## transparency, reflectivity) use the surface shader, which reads the directions from each vertex.
func material_for(textured: bool, tr: int, rf: int, dirs := false) -> Material:
	var key := Vector4i(1 if textured else 0, tr, rf, 1 if dirs else 0)
	if _mat_cache.has(key):
		return _mat_cache[key]
	if dirs:
		var sm := ShaderMaterial.new()
		sm.shader = _dir_shader(doc.tex_pixel, tr > 0)
		sm.set_shader_parameter("textured", textured)
		sm.set_shader_parameter("tex", tex)
		sm.set_shader_parameter("tr", tr / 100.0)
		sm.set_shader_parameter("rf", rf / 100.0)
		sm.set_shader_parameter("rough", Exporter.roughness_for(rf))
		_mat_cache[key] = sm
		return sm
	var m := StandardMaterial3D.new()
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if textured:
		m.albedo_texture = tex
		m.texture_filter = tex_mat.texture_filter
	else:
		m.vertex_color_use_as_albedo = true
		m.vertex_color_is_srgb = true
	m.metallic = rf / 100.0
	m.roughness = Exporter.roughness_for(rf)
	if tr > 0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color = Color(1, 1, 1, 1.0 - tr / 100.0)
	_mat_cache[key] = m
	return m


var _dir_shaders := {}


## The surface shader for faces with directions (cached per texture filter and transparency).
## Directions are where the face graph's circle sits; each property points the opposite way.
func _dir_shader(pixel: bool, alpha: bool) -> Shader:
	var key := Vector2i(1 if pixel else 0, 1 if alpha else 0)
	if _dir_shaders.has(key):
		return _dir_shaders[key]
	var sh := Shader.new()
	sh.code = """shader_type spatial;
render_mode cull_disabled%s;
uniform sampler2D tex : source_color, %s;
uniform bool textured = false;
uniform float tr = 0.0;
uniform float rf = 0.0;
uniform float rough = 0.9;
varying vec2 fc;
varying vec4 dirs;
varying vec4 lt;
vec3 to_linear(vec3 c) { return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c)); }
bool has_dir(float flags, int bit) { return (int(flags + 0.5) & bit) != 0; }
void vertex() { fc = UV2; dirs = CUSTOM0; lt = CUSTOM1; }
void fragment() {
	vec4 base = textured ? texture(tex, UV) : vec4(to_linear(COLOR.rgb), 1.0);
	vec3 alb = base.rgb;
	vec3 emis = vec3(0.0);
	float t_amt = tr;
	if (has_dir(lt.z, 2) && tr > 0.0) {
		vec2 p = -dirs.xy;
		float m = min(1.0, length(p));
		if (m > 0.02) {
			vec2 a = vec2(0.5) - p * 0.5;
			float k = clamp(dot(fc - a, p) / max(dot(p, p), 0.0001), 0.0, 1.0);
			t_amt = tr * (1.0 - m + m * k);
		}
	}
	if (has_dir(lt.z, 1)) {
		vec2 p = -lt.xy;
		float m = min(1.0, length(p));
		float k = 0.4 + 0.65 * sqrt(max(0.0, 1.0 - m * m));
		if (m > 0.02) { k *= 0.8 + 0.4 * clamp(dot(fc - vec2(0.5), normalize(p)) + 0.5, 0.0, 1.0); }
		emis += alb * k * 0.85;
		alb *= 0.15;
	}
	if (has_dir(lt.z, 4) && rf > 0.0) {
		vec2 c = vec2(0.5) - dirs.zw * 0.4;
		float d = length(fc - c) / max(0.05, 0.8 - 0.55 * rf);
		emis += vec3(0.95 * rf * (1.0 - smoothstep(0.0, 1.0, d))) * 0.6;
	}
	ALBEDO = alb;
	EMISSION = emis;
	METALLIC = rf;
	ROUGHNESS = rough;
	%s
}
""" % [", depth_draw_always" if alpha else "", "filter_nearest" if pixel else "filter_linear_mipmap", "ALPHA = base.a * (1.0 - t_amt * 0.85);" if alpha else ""]
	_dir_shaders[key] = sh
	return sh


func palette_colors() -> Array:
	var out := []
	for hex in doc.palette:
		out.append(Color(hex))
	return out


func _sync_meshes() -> void:
	while mesh_nodes.size() < doc.objects.size():
		var mi := MeshInstance3D.new()
		scene_root.add_child(mi)
		mesh_nodes.append(mi)
	while mesh_nodes.size() > doc.objects.size():
		mesh_nodes.pop_back().queue_free()
	for i in doc.objects.size():
		var o = doc.objects[i]
		mesh_nodes[i].mesh = o.build_mesh(material_for)
		mesh_nodes[i].transform = o.xform


func _sync_texture() -> void:
	var img: Image = doc.texture
	if tex == null or Vector2i(tex.get_size()) != img.get_size():
		tex = ImageTexture.create_from_image(img)
		tex_mat.albedo_texture = tex
		if uv_panel:
			uv_panel.fit()
	else:
		tex.update(img)
	tex_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST if doc.tex_pixel else BaseMaterial3D.TEXTURE_FILTER_LINEAR
	for key in _mat_cache.keys():
		var mat = _mat_cache[key]
		if mat is ShaderMaterial:
			mat.shader = _dir_shader(doc.tex_pixel, key.y > 0)
			mat.set_shader_parameter("tex", tex)
		elif key.x == 1:
			mat.albedo_texture = tex
			mat.texture_filter = tex_mat.texture_filter
	if uv_panel:
		uv_panel.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST if doc.tex_pixel else CanvasItem.TEXTURE_FILTER_LINEAR
	_update_tex_menu()


func _update_status() -> void:
	if status == null:
		return
	var s := ""
	if xf.size() > 0:
		var ax := "free"
		if xf.axis != Vector3.ZERO:
			ax = "axis " + str(xf.axis.snapped(Vector3(0.01, 0.01, 0.01)))
		if xf.kind == "bridge":
			s = "Bridge %s · wheel / + - = divisions · click finishes · Esc cancels" % xf.info
		elif xf.kind == "bevel":
			s = "Bevel %s · move the mouse = width · wheel = segments · Ctrl flips snap · click finishes · Esc cancels" % xf.info
		else:
			s = "%s %s [%s] · X Y Z lock an axis · Ctrl flips snap · click finishes · Esc cancels" % [xf.kind.capitalize(), xf.get("info", ""), ax]
	elif last_message != "":
		s = last_message
	elif ui_mode == "nodes":
		s = "Nodes: build a pattern · click / Shift+click faces to target them (%d) · Bake · Tab for the next mode" % sel.size()
	elif ui_mode == "surface":
		var what: String = {"l": "Light", "o": "Transparency", "r": "Reflectivity"}[surf_page]
		s = "%s: click a face, then pull the circle in its graph · Shift+click adds faces (%d selected) · drag on the model moves the origin%s" % [what, sel.size(), ("  ·  under the mouse: %d" % surf_hover) if surf_hover >= 0 and surf_page != "l" else ""]
	elif ui_mode == "model":
		s = "%s · %d selected · right-click for the menu · drag moves · WASD nudges · G R T · Ctrl+E extrude · Ctrl+B bevel · Tab" % [MODE_NAMES[sel_mode], sel.size()]
	else:
		s = {"texture": "Pencil: draw on the model or the texture · [ ] size · Alt+click picks · Tab for the next mode",
			"bucket": "Bucket: fill an area (on the model it stays inside the face) · Tab for the next mode",
			"color": "Face colour: click faces to give them a flat colour · Tab for the next mode",
			"pick": "Picker: click the model or the texture to pick a colour · Tab for the next mode",
			"uv": "UVs: click faces in 3D, drag their corners in the texture · U unwraps · Tab for the next mode",
			"select": "Tab for the next mode"}[tool]
	status.text = s
	_place_status()
	var fname: String = doc.file_path.get_file() if doc.file_path != "" else "untitled"
	title_label.text = "HebiCAD  ·  " + fname + (" •" if doc.dirty else "")
	var title := "HebiCAD — " + fname + (" *" if doc.dirty else "")
	if title != _last_title:
		_last_title = title
		DisplayServer.window_set_title(title)
	for m in mode_buttons.size():
		mode_buttons[m].set_pressed_no_signal(m == sel_mode)
	for k in tool_buttons.keys():
		tool_buttons[k].set_pressed_no_signal(k == tool)
	if color_preview:
		color_preview.color = cur_color
	for sw in swatches:
		var on: bool = sw.get_meta("color").is_equal_approx(cur_color)
		sw.add_theme_stylebox_override("normal", sw.get_meta("selected") if on else sw.get_meta("normal"))


func _on_menu_id(id: int, actions: Array, base: int) -> void:
	var i := id - base
	if i >= 0 and i < actions.size() and actions[i].is_valid():
		actions[i].call()


func message(t: String) -> void:
	last_message = t
	_update_status()


# ================================================================ selection

func set_sel_mode(m: int) -> void:
	if m == sel_mode:
		return
	var verts := sel_verts()          # oi -> Array of vi
	var new_sel := []
	match m:
		M_VERT:
			for oi in verts.keys():
				for vi in verts[oi]:
					new_sel.append(Vector3i(oi, vi, -1))
		M_EDGE:
			for oi in verts.keys():
				var vs := {}
				for vi in verts[oi]:
					vs[vi] = true
				for e in doc.objects[oi].edges():
					if vs.has(e.x) and vs.has(e.y):
						new_sel.append(Vector3i(oi, e.x, e.y))
		M_FACE:
			var faces := sel_faces()
			for oi in faces.keys():
				for fi in faces[oi]:
					new_sel.append(Vector3i(oi, fi, -1))
		M_OBJ:
			for oi in verts.keys():
				new_sel.append(Vector3i(oi, -1, -1))
	sel_mode = m
	set_selection(new_sel)


func set_tool(t: String) -> void:
	tool = t
	last_message = ""
	if uv_panel:
		uv_panel.mode = "uv" if t == "uv" else "paint"
	refresh(false)


func set_color(c: Color) -> void:
	cur_color = Color(c, 1.0)
	_update_status()


func set_selection(keys: Array) -> void:
	last_message = ""
	sel.clear()
	for k in keys:
		sel[k] = true
	refresh(false)


func toggle_select(key) -> void:
	if sel.has(key):
		sel.erase(key)
	else:
		sel[key] = true
	refresh(false)


func select_all() -> void:
	var keys := []
	for oi in doc.objects.size():
		keys.append_array(_all_keys(oi))
	set_selection(keys)


func _all_keys(oi: int) -> Array:
	var o = doc.objects[oi]
	var keys := []
	match sel_mode:
		M_VERT:
			for i in o.verts.size():
				keys.append(Vector3i(oi, i, -1))
		M_EDGE:
			for e in o.edges():
				keys.append(Vector3i(oi, e.x, e.y))
		M_FACE:
			for i in o.faces.size():
				keys.append(Vector3i(oi, i, -1))
		M_OBJ:
			keys.append(Vector3i(oi, -1, -1))
	return keys


## Selected vertices per object: {oi: [vi, ...]}
func sel_verts() -> Dictionary:
	var out := {}
	for k in sel.keys():
		var oi: int = k.x
		if oi >= doc.objects.size():
			continue
		var o = doc.objects[oi]
		if not out.has(oi):
			out[oi] = {}
		match sel_mode:
			M_VERT:
				out[oi][k.y] = true
			M_EDGE:
				out[oi][k.y] = true
				out[oi][k.z] = true
			M_FACE:
				if k.y < o.faces.size():
					for vi in o.faces[k.y].v:
						out[oi][vi] = true
			M_OBJ:
				for vi in o.verts.size():
					out[oi][vi] = true
	var res := {}
	for oi in out.keys():
		res[oi] = out[oi].keys()
	return res


## Selected faces per object: {oi: [fi, ...]} (faces fully covered in vertex/edge mode).
func sel_faces() -> Dictionary:
	var res := {}
	if sel_mode == M_FACE:
		for k in sel.keys():
			if k.x < doc.objects.size() and k.y < doc.objects[k.x].faces.size():
				if not res.has(k.x):
					res[k.x] = []
				res[k.x].append(k.y)
		return res
	if sel_mode == M_OBJ:
		for k in sel.keys():
			res[k.x] = range(doc.objects[k.x].faces.size())
		return res
	var verts := sel_verts()
	for oi in verts.keys():
		var vs := {}
		for vi in verts[oi]:
			vs[vi] = true
		var o = doc.objects[oi]
		for fi in o.faces.size():
			var ok := true
			for vi in o.faces[fi].v:
				if not vs.has(vi):
					ok = false
					break
			if ok:
				if not res.has(oi):
					res[oi] = []
				res[oi].append(fi)
	return res


func _face_pairs() -> Array:
	var pairs := []
	var faces := sel_faces()
	for oi in faces.keys():
		for fi in faces[oi]:
			pairs.append([doc.objects[oi], fi])
	return pairs


## Faces to show in the UV panel: [[obj, fi, is_selected], ...]
func uv_faces(only_selected: bool) -> Array:
	var faces := sel_faces()
	var out := []
	if faces.is_empty() and not only_selected:
		# Nothing selected: show every textured face faintly so the atlas layout is visible.
		for o in doc.objects:
			for fi in o.faces.size():
				if o.faces[fi].t:
					out.append([o, fi, false])
		return out
	# The sheet outlines every face's own area (all objects), with the selected faces highlighted.
	for oi in doc.objects.size():
		if only_selected and not faces.has(oi):
			continue
		var o = doc.objects[oi]
		var fs := {}
		for fi in faces.get(oi, []):
			fs[fi] = true
		for fi in o.faces.size():
			var s := fs.has(fi)
			if only_selected and not s:
				continue
			if s or o.faces[fi].t:
				out.append([o, fi, s])
	return out


func selection_center() -> Vector3:
	var verts := sel_verts()
	var c := Vector3.ZERO
	var n := 0
	for oi in verts.keys():
		for vi in verts[oi]:
			c += doc.objects[oi].world_vert(vi)
			n += 1
	return c / n if n > 0 else Vector3.ZERO


# ================================================================ picking

func pick(panel, pos: Vector2):
	match sel_mode:
		M_VERT:
			var best := 10.0
			var key = null
			for oi in doc.objects.size():
				var o = doc.objects[oi]
				for i in o.verts.size():
					var p = panel.project(o.world_vert(i))
					if p != null and p.distance_to(pos) < best:
						best = p.distance_to(pos)
						key = Vector3i(oi, i, -1)
			return key
		M_EDGE:
			var best := 8.0
			var key = null
			for oi in doc.objects.size():
				var o = doc.objects[oi]
				for e in o.edges():
					var a = panel.project(o.world_vert(e.x))
					var b = panel.project(o.world_vert(e.y))
					if a == null or b == null:
						continue
					var q := Geometry2D.get_closest_point_to_segment(pos, a, b)
					if q.distance_to(pos) < best:
						best = q.distance_to(pos)
						key = Vector3i(oi, e.x, e.y)
			return key
		_:
			var hit := _ray_pick_all(panel, pos)
			if hit.is_empty():
				return null
			if sel_mode == M_FACE:
				return Vector3i(hit.obj, hit.face, -1)
			return Vector3i(hit.obj, -1, -1)


func _ray_pick_all(panel, pos: Vector2) -> Dictionary:
	var o: Vector3 = panel.ray_origin(pos)
	var d: Vector3 = panel.ray_dir(pos)
	var best := {}
	for oi in doc.objects.size():
		var h: Dictionary = doc.objects[oi].ray_pick(o, d)
		if not h.is_empty() and (best.is_empty() or h.t < best.t):
			h["obj"] = oi
			best = h
	return best


func box_select(panel, r: Rect2, additive: bool) -> void:
	if not additive:
		sel.clear()
	for oi in doc.objects.size():
		var o = doc.objects[oi]
		var inside := func(p: Vector3) -> bool:
			var s = panel.project(p)
			return s != null and r.has_point(s)
		match sel_mode:
			M_VERT:
				for i in o.verts.size():
					if inside.call(o.world_vert(i)):
						sel[Vector3i(oi, i, -1)] = true
			M_EDGE:
				for e in o.edges():
					if inside.call(o.world_vert(e.x)) and inside.call(o.world_vert(e.y)):
						sel[Vector3i(oi, e.x, e.y)] = true
			M_FACE:
				for fi in o.faces.size():
					if inside.call(o.face_center_world(fi)):
						sel[Vector3i(oi, fi, -1)] = true
			M_OBJ:
				if inside.call(o.center_world()):
					sel[Vector3i(oi, -1, -1)] = true
	refresh(false)


# ================================================================ transforms

# ================================================================ bevel

## Edges to bevel for the current selection: selected edges, the edges of selected faces,
## edges between selected vertices, or every edge of selected objects. {oi: [Vector2i]}
func _bevel_edge_set() -> Dictionary:
	var out := {}
	match sel_mode:
		M_EDGE:
			for k in sel.keys():
				if not out.has(k.x):
					out[k.x] = []
				out[k.x].append(Vector2i(k.y, k.z))
		M_FACE:
			var faces := sel_faces()
			for oi in faces.keys():
				var es := {}
				var o = doc.objects[oi]
				for fi in faces[oi]:
					var f = o.faces[fi]
					var c: int = f.v.size()
					for k in c:
						var a: int = f.v[k]
						var b: int = f.v[(k + 1) % c]
						es[Vector2i(min(a, b), max(a, b))] = true
				out[oi] = es.keys()
		M_VERT:
			var verts := sel_verts()
			for oi in verts.keys():
				var vs := {}
				for vi in verts[oi]:
					vs[vi] = true
				var lst := []
				for e in doc.objects[oi].edges():
					if vs.has(e.x) and vs.has(e.y):
						lst.append(e)
				out[oi] = lst
		M_OBJ:
			for k in sel.keys():
				out[k.x] = doc.objects[k.x].edges()
	return out


## Start an interactive bevel (Ctrl+B): move the mouse away to widen, wheel for segments.
func bevel() -> void:
	if ui_mode != "model" or xf.size() > 0:
		return
	var edges := _bevel_edge_set()
	var total := 0
	for oi in edges.keys():
		total += edges[oi].size()
	if total == 0:
		message("Bevel: select edges, faces or objects first")
		return
	var panel = hover_panel if hover_panel != null else views[1]
	doc.push_undo()
	var orig := {}
	for oi in edges.keys():
		var copy = MeshObj.new()
		copy.copy_from(doc.objects[oi])
		orig[oi] = copy
	var start: Vector2 = panel.mouse_pos
	var ps: Vector2 = panel.cam.unproject_position(selection_center())
	if start.distance_to(ps) < 8.0:
		start = ps + Vector2(8, 0)
	xf = {"kind": "bevel", "panel": panel, "start": start, "pivot": selection_center(), "axis": Vector3.ZERO,
		"bev_orig": orig, "bev_edges": edges, "segs": 1, "width": 0.0, "created": [], "info": ""}
	_bevel_update(start)


## Maya-style Combine (Ctrl+J): merges the selected objects into one mesh (needed before Bridge
## can join parts of different shapes). The first selected object keeps its transform.
func combine_objects() -> void:
	var ids := {}
	for k in sel.keys():
		ids[k.x] = true
	var order := ids.keys()
	order.sort()
	if order.size() < 2:
		message("Combine: select two or more objects (Object mode, shift+click)")
		return
	doc.push_undo()
	var target = doc.objects[order[0]]
	var inv: Transform3D = target.xform.affine_inverse()
	for i in range(1, order.size()):
		var o = doc.objects[order[i]]
		var base: int = target.verts.size()
		var rel: Transform3D = inv * o.xform
		for v in o.verts:
			target.verts.append(rel * v)
		for f in o.faces:
			var nv := PackedInt32Array()
			for vi in f.v:
				nv.append(vi + base)
			var nf := {"v": nv, "uv": PackedVector2Array(f.uv), "c": f.c, "t": f.t, "o": f.get("o", 0), "r": f.get("r", 0)}
			MeshObj.copy_dirs(nf, f)
			target.faces.append(nf)
	for i in range(order.size() - 1, 0, -1):
		doc.objects.remove_at(order[i])
	set_selection([Vector3i(order[0], -1, -1)])
	sel_mode = M_OBJ
	refresh(true)
	message("Combined %d objects" % order.size())


## Wheel / +/- during a modal bevel or bridge.
func modal_segments(delta: int) -> void:
	match xf.get("kind", ""):
		"bevel": bevel_segments(delta)
		"bridge": bridge_segments(delta)


## Maya-style Bridge (Ctrl+Shift+B): joins two open edge loops - or two selected faces, which
## are removed first - with a band of faces. Wheel / +/- = divisions.
func bridge() -> void:
	if ui_mode != "model" or xf.size() > 0:
		return
	var oi := -1
	var edges := []
	var faces := []
	if sel_mode == M_EDGE:
		for k in sel.keys():
			if oi >= 0 and oi != k.x:
				message("Bridge: select edges of one object")
				return
			oi = k.x
			edges.append(Vector2i(k.y, k.z))
	elif sel_mode == M_FACE:
		for k in sel.keys():
			if oi >= 0 and oi != k.x:
				message("Bridge: select faces of one object")
				return
			oi = k.x
			faces.append(k.y)
	else:
		message("Bridge: use Edge mode (two open loops) or Face mode (two faces)")
		return
	if oi < 0:
		message("Bridge: select two edge loops or two faces first")
		return
	doc.push_undo()
	var orig = MeshObj.new()
	orig.copy_from(doc.objects[oi])
	var panel = hover_panel if hover_panel != null else views[1]
	xf = {"kind": "bridge", "panel": panel, "start": panel.mouse_pos, "pivot": selection_center(), "axis": Vector3.ZERO,
		"br_orig": orig, "br_oi": oi, "br_edges": edges, "br_faces": faces, "segs": 1, "created": [], "info": ""}
	if not _bridge_apply():
		xf = {}
		doc.cancel_last()
		_sync_texture()
		refresh(true)


func bridge_segments(delta: int) -> void:
	if xf.get("kind", "") != "bridge":
		return
	xf.segs = clampi(xf.segs + delta, 1, 24)
	_bridge_apply()


func _bridge_apply() -> bool:
	var o = doc.objects[xf.br_oi]
	o.copy_from(xf.br_orig)
	var res: Dictionary = Ops.bridge(o, xf.br_edges, xf.br_faces, xf.segs)
	if res.has("error"):
		message(res.error)
		return false
	xf.created = []
	for f in res.faces:
		xf.created.append([xf.br_oi, f])
	xf.info = "divisions %d" % xf.segs
	refresh(true)
	return true


func bevel_segments(delta: int) -> void:
	if xf.get("kind", "") != "bevel":
		return
	xf.segs = clampi(xf.segs + delta, 1, 12)
	_bevel_apply()


func _bevel_update(mouse: Vector2) -> void:
	var panel = xf.panel
	var ps: Vector2 = panel.cam.unproject_position(xf.pivot)
	var w: float = max(0.0, mouse.distance_to(ps) - xf.start.distance_to(ps)) * panel.units_per_pixel()
	if snap != Input.is_key_pressed(KEY_CTRL):
		w = snappedf(w, grid * 0.25)
	xf.width = w
	_bevel_apply()


func _bevel_apply() -> void:
	var created := []
	for oi in xf.bev_orig.keys():
		var o = doc.objects[oi]
		o.copy_from(xf.bev_orig[oi])
		for f in Ops.bevel_edges(o, xf.bev_edges[oi], xf.width, xf.segs):
			created.append([oi, f])
	xf.created = created
	xf.info = "width %.3f   segments %d (wheel)" % [xf.width, xf.segs]
	refresh(true)


func _bevel_select_result() -> void:
	var keys := []
	for pr in xf.created:
		var fi: int = doc.objects[pr[0]].faces.find(pr[1])
		if fi >= 0:
			keys.append(Vector3i(pr[0], fi, -1))
	sel_mode = M_FACE
	sel.clear()
	for k in keys:
		sel[k] = true
	message(("Bridged - %d new faces" if xf.kind == "bridge" else "Bevelled - %d new faces") % keys.size())


func _key_transform(kind: String) -> void:
	var p = hover_panel if hover_panel != null else views[1]
	begin_transform(p, kind, p.mouse_pos)


func begin_transform(panel, kind: String, mouse: Vector2, axis := Vector3.ZERO, push := true) -> void:
	if sel.is_empty() or xf.size() > 0:
		return
	if push:
		doc.push_undo()
	var orig := {}
	var orig_x := {}
	if sel_mode == M_OBJ:
		for k in sel.keys():
			orig_x[k.x] = doc.objects[k.x].xform
	else:
		var verts := sel_verts()
		for oi in verts.keys():
			var o = doc.objects[oi]
			var d := {}
			for vi in verts[oi]:
				d[vi] = o.verts[vi]
			orig[oi] = d
	var pivot := selection_center()
	if sel_mode == M_OBJ:
		pivot = Vector3.ZERO
		for oi in orig_x.keys():
			pivot += doc.objects[oi].xform.origin
		pivot /= max(1, orig_x.size())
	xf = {"kind": kind, "panel": panel, "start": mouse, "axis": axis, "orig": orig, "orig_x": orig_x, "pivot": pivot, "info": ""}
	_update_status()


func set_axis(a: Vector3) -> void:
	if xf.is_empty() or xf.kind in ["bevel", "bridge"]:
		return
	xf.axis = Vector3.ZERO if xf.axis == a else a
	update_transform(xf.panel, xf.panel.mouse_pos)


func update_transform(panel, mouse: Vector2) -> void:
	if xf.is_empty():
		return
	if xf.kind == "bridge":
		return
	if xf.kind == "bevel":
		_bevel_update(mouse)
		return
	panel = xf.panel
	var snapping := snap != Input.is_key_pressed(KEY_CTRL)
	var pivot: Vector3 = xf.pivot
	var axis: Vector3 = xf.axis
	var t := Transform3D.IDENTITY
	match xf.kind:
		"move":
			var delta: Vector3 = panel.plane_point(mouse, pivot) - panel.plane_point(xf.start, pivot)
			if axis != Vector3.ZERO:
				delta = axis * delta.dot(axis) if axis.length() > 0 else delta
				if panel.forward().abs().dot(axis.abs()) > 0.95:
					# Axis points into the screen: use vertical mouse motion instead.
					delta = axis * (xf.start.y - mouse.y) * panel.units_per_pixel()
			if snapping:
				if axis != Vector3.ZERO and not _is_world_axis(axis):
					delta = axis * snappedf(delta.dot(axis), grid)
				else:
					delta = delta.snapped(Vector3(grid, grid, grid))
			t = Transform3D(Basis.IDENTITY, delta)
			xf.info = "(%.2f, %.2f, %.2f)" % [delta.x, delta.y, delta.z]
		"rotate":
			var ps: Vector2 = panel.cam.unproject_position(pivot)
			var ang: float = (mouse - ps).angle() - (xf.start - ps).angle()
			var ax: Vector3 = panel.forward()
			if axis != Vector3.ZERO:
				ax = axis
				if axis.dot(panel.forward()) < 0:
					ang = -ang
			ang = wrapf(ang, -PI, PI)
			if snapping:
				ang = snappedf(ang, deg_to_rad(15.0))
			var b := Basis(ax.normalized(), ang)
			t = Transform3D(Basis.IDENTITY, pivot) * Transform3D(b, Vector3.ZERO) * Transform3D(Basis.IDENTITY, -pivot)
			xf.info = "%.0f°" % rad_to_deg(ang)
		"scale":
			var ps: Vector2 = panel.cam.unproject_position(pivot)
			var d0: float = max(4.0, xf.start.distance_to(ps))
			var f := mouse.distance_to(ps) / d0
			if snapping:
				f = max(0.0, snappedf(f, 0.1))
			var sv := Vector3(f, f, f)
			if axis != Vector3.ZERO:
				sv = Vector3.ONE + axis.abs() * (f - 1.0)
			t = Transform3D(Basis.IDENTITY, pivot) * Transform3D(Basis.from_scale(sv), Vector3.ZERO) * Transform3D(Basis.IDENTITY, -pivot)
			xf.info = "×%.2f" % f
	_apply_xf(t)
	refresh(true)


func _is_world_axis(a: Vector3) -> bool:
	return a.abs() in [Vector3.RIGHT, Vector3.UP, Vector3.BACK]


func _apply_xf(t: Transform3D) -> void:
	for oi in xf.orig_x.keys():
		doc.objects[oi].xform = t * xf.orig_x[oi]
	for oi in xf.orig.keys():
		var o = doc.objects[oi]
		var inv: Transform3D = o.xform.affine_inverse()
		for vi in xf.orig[oi].keys():
			o.verts[vi] = inv * (t * (o.xform * xf.orig[oi][vi]))


func confirm_transform() -> void:
	if xf.is_empty():
		return
	if xf.kind == "bevel" or xf.kind == "bridge":
		_bevel_select_result()
	xf = {}
	last_message = ""
	refresh(true)


func cancel_transform() -> void:
	if xf.is_empty():
		return
	xf = {}
	doc.cancel_last()
	_sync_texture()
	refresh(true)


# ================================================================ edit operations

func _add_object(o) -> int:
	var names := {}
	for ob in doc.objects:
		names[ob.name] = true
	var base: String = o.name
	var n := 2
	while names.has(o.name):
		o.name = "%s %d" % [base, n]
		n += 1
	doc.objects.append(o)
	return doc.objects.size() - 1


func add_primitive(kind: String) -> void:
	doc.push_undo()
	var o = Ops.make_primitive(kind, cur_color)
	var oi := _add_object(o)
	set_selection(_all_keys(oi))
	message("Added " + o.name)
	refresh(true)


func extrude() -> void:
	if sel_mode != M_FACE:
		set_sel_mode(M_FACE)
	var faces := sel_faces()
	if faces.is_empty():
		message("Extrude: select faces first")
		return
	doc.push_undo()
	var normal := Vector3.ZERO
	for oi in faces.keys():
		var o = doc.objects[oi]
		for fi in faces[oi]:
			normal += o.face_normal_world(fi)
		Ops.extrude_faces(o, faces[oi])
	refresh(true)
	var p = hover_panel if hover_panel != null else views[1]
	begin_transform(p, "move", p.mouse_pos, normal.normalized() if normal.length() > 0.001 else Vector3.ZERO, false)
	message("Extruded — move the mouse, click to place")


func delete_selection() -> void:
	if sel.is_empty():
		return
	doc.push_undo()
	match sel_mode:
		M_OBJ:
			var ids := []
			for k in sel.keys():
				ids.append(k.x)
			ids.sort()
			ids.reverse()
			for oi in ids:
				doc.objects.remove_at(oi)
		M_FACE:
			var faces := sel_faces()
			for oi in faces.keys():
				Ops.delete_faces(doc.objects[oi], faces[oi])
		M_VERT:
			var verts := sel_verts()
			for oi in verts.keys():
				Ops.delete_verts(doc.objects[oi], verts[oi])
		M_EDGE:
			var per := {}
			for k in sel.keys():
				if not per.has(k.x):
					per[k.x] = []
				per[k.x].append(Vector2i(k.y, k.z))
			for oi in per.keys():
				Ops.delete_edges(doc.objects[oi], per[oi])
	_remove_empty_objects()
	set_selection([])
	refresh(true)
	message("Deleted")


func _remove_empty_objects() -> void:
	var keep := []
	for o in doc.objects:
		if o.faces.size() > 0:
			keep.append(o)
	doc.objects = keep


func merge() -> void:
	var verts := sel_verts()
	var count := 0
	for oi in verts.keys():
		count += verts[oi].size()
	if count < 2 or sel_mode == M_OBJ:
		message("Merge: select 2+ vertices (or edges/faces) of a mesh")
		return
	doc.push_undo()
	for oi in verts.keys():
		Ops.merge_verts(doc.objects[oi], verts[oi])
	_remove_empty_objects()
	set_selection([])
	refresh(true)
	message("Merged %d vertices" % count)


func weld() -> void:
	doc.push_undo()
	var n := 0
	for oi in _selected_or_all_objects():
		n += Ops.merge_by_distance(doc.objects[oi], 0.001)
	set_selection([])
	refresh(true)
	message("Welded %d vertices" % n)


func _selected_or_all_objects() -> Array:
	var ids := {}
	for k in sel.keys():
		ids[k.x] = true
	return ids.keys() if ids.size() > 0 else range(doc.objects.size())


func flip_normals() -> void:
	var faces := sel_faces()
	if faces.is_empty():
		return
	doc.push_undo()
	for oi in faces.keys():
		for fi in faces[oi]:
			Ops.flip_face(doc.objects[oi], fi)
	refresh(true)
	message("Flipped normals")


func duplicate_objects() -> void:
	var ids := {}
	for k in sel.keys():
		ids[k.x] = true
	if ids.is_empty():
		return
	doc.push_undo()
	var new_keys := []
	for oi in ids.keys():
		var c = MeshObj.new()
		c.copy_from(doc.objects[oi])
		c.xform.origin += Vector3(grid * 2, 0, grid * 2)
		var ni := _add_object(c)
		if sel_mode == M_OBJ:
			new_keys.append(Vector3i(ni, -1, -1))
	if sel_mode != M_OBJ:
		sel_mode = M_OBJ
		for oi in range(doc.objects.size() - ids.size(), doc.objects.size()):
			new_keys.append(Vector3i(oi, -1, -1))
	set_selection(new_keys)
	refresh(true)
	message("Duplicated")


func apply_color() -> void:
	var pairs := _face_pairs()
	if pairs.is_empty():
		message("Select faces (or objects) to colour")
		return
	doc.push_undo()
	for pr in pairs:
		var f = pr[0].faces[pr[1]]
		f.c = cur_color
		f.t = false
	refresh(true)
	message("Coloured %d faces" % pairs.size())


func untexture_faces() -> void:
	var pairs := _face_pairs()
	if pairs.is_empty():
		return
	doc.push_undo()
	for pr in pairs:
		pr[0].faces[pr[1]].t = false
	refresh(true)


## Lay the selected faces out in free texture space (whole texels in pixel-art mode).
## Plain faces get their colour baked in; already-textured faces keep their painted pixels.
func unwrap_selected() -> void:
	var pairs := _face_pairs()
	if pairs.is_empty():
		message("Unwrap: select faces or objects first")
		return
	doc.push_undo()
	var src: Image = doc.texture.duplicate()
	var old_uvs := []
	for pr in pairs:
		old_uvs.append(PackedVector2Array(pr[0].faces[pr[1]].uv))
	_pack_faces(pairs)
	for i in pairs.size():
		var f = pairs[i][0].faces[pairs[i][1]]
		if f.t:
			_remap_texels(old_uvs[i], f.uv, src, doc.texture)
		else:
			_fill_uv_poly(f.uv, f.c)
		f.t = true
	_sync_texture()
	refresh(true)
	if last_message == "":
		message("Unwrapped %d faces onto the texture" % pairs.size())


func _face_key(o, fi: int) -> String:
	return "%d:%d" % [o.get_instance_id(), fi]


## Places faces in unused texture space at a consistent texel density.
func _pack_faces(pairs: Array) -> void:
	var size: Vector2i = doc.texture.get_size()
	var skip := {}
	for pr in pairs:
		skip[_face_key(pr[0], pr[1])] = true
	var occupied := []
	for o in doc.objects:
		for fi in o.faces.size():
			var f = o.faces[fi]
			if not f.t or skip.has(_face_key(o, fi)) or f.uv.is_empty():
				continue
			var mn := Vector2(INF, INF)
			var mx := Vector2(-INF, -INF)
			for uv in f.uv:
				mn = mn.min(uv * Vector2(size))
				mx = mx.max(uv * Vector2(size))
			var r := Rect2i(Vector2i(mn.floor()), Vector2i((mx.ceil() - mn.floor()).max(Vector2.ONE)))
			occupied.append(r)
	var density := float(size.x) / 8.0       # 128 px texture -> 16 texels per grid unit
	for i in 10:
		if Ops.pack_pairs(pairs, size, density, occupied, doc.tex_pixel):
			last_message = ""
			return
		density *= 0.75
	Ops.unwrap_pairs(pairs)
	last_message = "Texture is full - faces overlap now; rearrange them with the UV tool or resize the texture"


## Copies the pixels of one face from its old UV area to its new one (nearest sampling).
func _remap_texels(old_uv: PackedVector2Array, new_uv: PackedVector2Array, src: Image, dst: Image) -> void:
	if old_uv.size() < 3 or old_uv.size() != new_uv.size():
		return
	var sz := Vector2(dst.get_size())
	var ssz := Vector2(src.get_size())
	for k in range(1, new_uv.size() - 1):
		var a := new_uv[0] * sz
		var b := new_uv[k] * sz
		var c := new_uv[k + 1] * sz
		var oa := old_uv[0] * ssz
		var ob := old_uv[k] * ssz
		var oc := old_uv[k + 1] * ssz
		var mn := a.min(b).min(c).floor()
		var mx := a.max(b).max(c).ceil()
		var den := (b.y - c.y) * (a.x - c.x) + (c.x - b.x) * (a.y - c.y)
		if abs(den) < 1e-6:
			continue
		for y in range(max(0, int(mn.y)), min(dst.get_height(), int(mx.y))):
			for x in range(max(0, int(mn.x)), min(dst.get_width(), int(mx.x))):
				var p := Vector2(x + 0.5, y + 0.5)
				var w0 := ((b.y - c.y) * (p.x - c.x) + (c.x - b.x) * (p.y - c.y)) / den
				var w1 := ((c.y - a.y) * (p.x - c.x) + (a.x - c.x) * (p.y - c.y)) / den
				var w2 := 1.0 - w0 - w1
				if w0 < -0.01 or w1 < -0.01 or w2 < -0.01:
					continue
				var s := (oa * w0 + ob * w1 + oc * w2).floor()
				var sx := clampi(int(s.x), 0, src.get_width() - 1)
				var sy := clampi(int(s.y), 0, src.get_height() - 1)
				dst.set_pixel(x, y, src.get_pixel(sx, sy))


func fill_faces_texture() -> void:
	var pairs := _face_pairs()
	if pairs.is_empty():
		return
	doc.push_undo()
	for pr in pairs:
		var f = pr[0].faces[pr[1]]
		_fill_uv_poly(f.uv, cur_color)
		f.t = true
	_sync_texture()
	refresh(true)


func rotate_uvs() -> void:
	var pairs := _face_pairs()
	if pairs.is_empty():
		return
	doc.push_undo()
	for pr in pairs:
		Ops.rotate_uvs(pr[0], [pr[1]])
	_snap_uvs(pairs)
	refresh(true)


func flip_uvs() -> void:
	var pairs := _face_pairs()
	if pairs.is_empty():
		return
	doc.push_undo()
	for pr in pairs:
		Ops.flip_uvs(pr[0], [pr[1]])
	_snap_uvs(pairs)
	refresh(true)


## In pixel-art mode keep UV corners on whole texels.
func _snap_uvs(pairs: Array) -> void:
	if not doc.tex_pixel:
		return
	var sz := Vector2(doc.texture.get_size())
	for pr in pairs:
		var f = pr[0].faces[pr[1]]
		var nuv := PackedVector2Array()
		for uv in f.uv:
			nuv.append((uv * sz).round() / sz)
		f.uv = nuv


# ================================================================ painting

func begin_stroke() -> void:
	doc.push_undo()
	_stroke_open = true


func end_stroke() -> void:
	_stroke_open = false
	refresh(false)


func paint_face_color(panel, pos: Vector2) -> void:
	var hit := _ray_pick_all(panel, pos)
	if hit.is_empty():
		return
	var f = doc.objects[hit.obj].faces[hit.face]
	if f.c != cur_color or f.t:
		f.c = cur_color
		f.t = false
		refresh(true)


## Make sure the face under the mouse is textured (plain faces get their own spot, keeping
## their colour). Returns the (possibly refreshed) hit, or {}.
func _textured_hit(panel, pos: Vector2) -> Dictionary:
	var hit := _ray_pick_all(panel, pos)
	if hit.is_empty():
		return hit
	var o = doc.objects[hit.obj]
	var f = o.faces[hit.face]
	if not f.t:
		_pack_faces([[o, hit.face]])
		_fill_uv_poly(f.uv, f.c)
		f.t = true
		refresh(true)
		var h2 := _ray_pick_all(panel, pos)
		if not h2.is_empty():
			hit = h2
		_last_paint_face = Vector2i(-1, -1)
	return hit


## Pencil/brush on the model in a 3D view. Returns the uv painted at (for stroke continuity).
func paint_texture_3d(panel, pos: Vector2, last_uv):
	var hit := _textured_hit(panel, pos)
	if hit.is_empty():
		return null
	# Only connect stroke segments within the same face (other faces live elsewhere on the atlas).
	var face_id := Vector2i(hit.obj, hit.face)
	if face_id != _last_paint_face:
		last_uv = null
	_last_paint_face = face_id
	return paint_uv(hit.uv, last_uv)


## Bucket on the model: flood-fill inside the clicked face only.
func bucket_3d(panel, pos: Vector2) -> void:
	var hit := _textured_hit(panel, pos)
	if hit.is_empty():
		return
	var f = doc.objects[hit.obj].faces[hit.face]
	var poly := PackedVector2Array()
	for uv in f.uv:
		poly.append(uv * Vector2(doc.texture.get_size()))
	flood_fill(hit.uv, poly)


## Picker on the model: texel colour for textured faces, face colour otherwise.
func pick_3d(panel, pos: Vector2) -> void:
	var hit := _ray_pick_all(panel, pos)
	if hit.is_empty():
		return
	var f = doc.objects[hit.obj].faces[hit.face]
	if f.t:
		pick_uv(hit.uv)
	else:
		set_color(f.c)


func pick_uv(uv: Vector2) -> void:
	var img: Image = doc.texture
	var p := Vector2i((uv * Vector2(img.get_size())).floor())
	if p.x >= 0 and p.y >= 0 and p.x < img.get_width() and p.y < img.get_height():
		set_color(img.get_pixelv(p))


func paint_uv(uv: Vector2, last_uv):
	var img: Image = doc.texture
	var sz := Vector2(img.get_size())
	if doc.tex_pixel:
		var p := Vector2i((uv * sz).floor())
		if last_uv != null:
			for q in _line_px(Vector2i((last_uv * sz).floor()), p):
				_stamp_px(img, q)
		else:
			_stamp_px(img, p)
	else:
		var p := uv * sz
		if last_uv != null:
			var a: Vector2 = last_uv * sz
			var d := a.distance_to(p)
			var step: float = max(1.0, brush_size * 0.25)
			var n := int(d / step)
			for i in range(1, n + 1):
				_stamp_soft(img, a.lerp(p, float(i) / (n + 1)))
		_stamp_soft(img, p)
	_sync_texture()
	uv_panel.queue_redraw()
	return uv


## Hard pixel brush: 1 px pencil, larger sizes are pixel circles.
## The colour the pencil / bucket actually lay down: cur_color as-is, or the nearest palette
## colour when "Snap painting to palette" is on. Purely a paint-time choice — it never touches
## pixels already on the texture, so toggling it is lossless and reversible.
func _brush_color() -> Color:
	if not snap_to_palette or doc.palette.is_empty():
		return cur_color
	return _nearest_palette_color(cur_color)


func _nearest_palette_color(c: Color) -> Color:
	var best := Color(doc.palette[0])
	var best_d := INF
	for hex in doc.palette:
		var p := Color(hex)
		var d: float = (p.r - c.r) ** 2 + (p.g - c.g) ** 2 + (p.b - c.b) ** 2
		if d < best_d:
			best_d = d
			best = p
	return best


func _stamp_px(img: Image, c: Vector2i) -> void:
	var n := int(brush_size)
	var w := img.get_width()
	var h := img.get_height()
	var bc := _brush_color()
	if n <= 1:
		if c.x >= 0 and c.y >= 0 and c.x < w and c.y < h:
			img.set_pixelv(c, bc)
		return
	var half := (n - 1) / 2.0
	var r2 := (n / 2.0) * (n / 2.0) + 0.3
	for dy in n:
		for dx in n:
			if n > 2 and (dx - half) * (dx - half) + (dy - half) * (dy - half) > r2:
				continue
			var x := c.x + dx - int(floor(half))
			var y := c.y + dy - int(floor(half))
			if x >= 0 and y >= 0 and x < w and y < h:
				img.set_pixel(x, y, bc)


## Bresenham line between two texels (inclusive).
func _line_px(a: Vector2i, b: Vector2i) -> Array:
	var pts := []
	var dx: int = abs(b.x - a.x)
	var dy: int = -abs(b.y - a.y)
	var sx := 1 if a.x < b.x else -1
	var sy := 1 if a.y < b.y else -1
	var err := dx + dy
	var p := a
	for i in 4096:
		pts.append(p)
		if p == b:
			break
		var e2 := 2 * err
		if e2 >= dy:
			err += dy
			p.x += sx
		if e2 <= dx:
			err += dx
			p.y += sy
	return pts


## Soft round brush for smooth (non pixel-art) textures.
func _stamp_soft(img: Image, c: Vector2) -> void:
	var r: float = brush_size * 0.5
	var w := img.get_width()
	var h := img.get_height()
	var bc := _brush_color()
	var x0 := int(floor(c.x - r - 1))
	var x1 := int(ceil(c.x + r + 1))
	var y0 := int(floor(c.y - r - 1))
	var y1 := int(ceil(c.y + r + 1))
	for y in range(max(0, y0), min(h, y1)):
		for x in range(max(0, x0), min(w, x1)):
			var d := Vector2(x + 0.5, y + 0.5).distance_to(c)
			var a: float = clamp(r + 0.5 - d, 0.0, 1.0)
			if a <= 0.0:
				continue
			if a >= 1.0:
				img.set_pixel(x, y, bc)
			else:
				img.set_pixel(x, y, img.get_pixel(x, y).lerp(bc, a))


## Flood fill from a uv. Pixel art matches colours exactly, smooth textures with a tolerance.
## If `mask` (pixel-space polygon) is given, the fill stays inside it.
func flood_fill(uv: Vector2, mask := PackedVector2Array()) -> void:
	var img: Image = doc.texture
	var w := img.get_width()
	var h := img.get_height()
	var start := Vector2i((uv * Vector2(w, h)).floor())
	if start.x < 0 or start.y < 0 or start.x >= w or start.y >= h:
		return
	var target := img.get_pixelv(start)
	var bc := _brush_color()
	if target.is_equal_approx(bc):
		return
	var tol := 0.004 if doc.tex_pixel else 0.08
	var use_mask := mask.size() >= 3
	var seen := PackedByteArray()
	seen.resize(w * h)
	var stack := PackedInt32Array([start.y * w + start.x])
	var count := 0
	while stack.size() > 0:
		var idx: int = stack[stack.size() - 1]
		stack.resize(stack.size() - 1)
		if seen[idx]:
			continue
		seen[idx] = 1
		var x := idx % w
		var y := idx / w
		var c := img.get_pixel(x, y)
		if abs(c.r - target.r) > tol or abs(c.g - target.g) > tol or abs(c.b - target.b) > tol or abs(c.a - target.a) > tol:
			continue
		if use_mask and not Geometry2D.is_point_in_polygon(Vector2(x + 0.5, y + 0.5), mask):
			continue
		img.set_pixel(x, y, bc)
		count += 1
		if x > 0: stack.append(idx - 1)
		if x < w - 1: stack.append(idx + 1)
		if y > 0: stack.append(idx - w)
		if y < h - 1: stack.append(idx + w)
	_sync_texture()
	refresh(false)


## Scanline-fill a UV polygon in the texture. Pixel art covers exactly the texels whose centres
## are inside; smooth textures grow the polygon ~1.5 px to hide seams.
func _fill_uv_poly(uvs: PackedVector2Array, color: Color) -> void:
	var img: Image = doc.texture
	var sz := Vector2(img.get_size())
	var poly := PackedVector2Array()
	for uv in uvs:
		poly.append(uv * sz)
	if poly.size() < 3:
		return
	if not doc.tex_pixel:
		var grown := Geometry2D.offset_polygon(poly, 1.5)
		if grown.size() > 0:
			poly = grown[0]
	var ymin := INF
	var ymax := -INF
	for p in poly:
		ymin = min(ymin, p.y)
		ymax = max(ymax, p.y)
	for y in range(max(0, int(floor(ymin))), min(img.get_height(), int(ceil(ymax)))):
		var sy := y + 0.5
		var xs := []
		var c := poly.size()
		for i in c:
			var a := poly[i]
			var b := poly[(i + 1) % c]
			if (a.y <= sy and b.y > sy) or (b.y <= sy and a.y > sy):
				xs.append(a.x + (sy - a.y) / (b.y - a.y) * (b.x - a.x))
		xs.sort()
		for i in range(0, xs.size() - 1, 2):
			var xa := int(max(0, round(xs[i])))
			var xb := int(min(img.get_width(), round(xs[i + 1])))
			if xb > xa:
				img.fill_rect(Rect2i(xa, y, xb - xa, 1), color)


# ================================================================ node textures

## Bakes the node graph into the selected faces (or every face if none is selected).
## Plain faces get a spot on the texture first; the pattern then becomes their texture.
func bake_nodes() -> int:
	var pairs := _face_pairs()
	if pairs.is_empty():
		for o in doc.objects:
			for fi in o.faces.size():
				pairs.append([o, fi])
	doc.push_undo()
	var plain := []
	for pr in pairs:
		if not pr[0].faces[pr[1]].t:
			plain.append(pr)
	if not plain.is_empty():
		_pack_faces(plain)
	var sz := Vector2(doc.texture.get_size())
	var polys := []
	for pr in pairs:
		var f = pr[0].faces[pr[1]]
		f.t = true
		var poly := PackedVector2Array()
		for uv in f.uv:
			poly.append(uv * sz)
		polys.append(poly)
	var panel = nodes_panel.get_meta("content")
	var n: int = panel.graph.bake(doc.texture, polys, panel.per_face_btn.button_pressed, palette_colors(), panel.snap_btn.button_pressed)
	_sync_texture()
	refresh(true)
	message("Baked the node pattern into %d faces (%d pixels)" % [pairs.size(), n])
	return n


## Pixel size of the node preview: the texel size of the first target face (per-face mode),
## or the texture size. Keeps the preview truthful at pixel-art resolutions.
func node_preview_size(per_face: bool) -> int:
	var tsz := Vector2(doc.texture.get_size())
	if not per_face:
		return clampi(int(tsz.x), 16, 128)
	var pairs := _face_pairs()
	if pairs.is_empty():
		for o in doc.objects:
			if o.faces.size() > 0:
				pairs.append([o, 0])
				break
	if pairs.is_empty():
		return 64
	var o = pairs[0][0]
	var f = o.faces[pairs[0][1]]
	var ext := Vector2.ZERO
	if f.t:
		var mn := Vector2(INF, INF)
		var mx := Vector2(-INF, -INF)
		for uv in f.uv:
			mn = mn.min(uv * tsz)
			mx = mx.max(uv * tsz)
		ext = mx - mn
	else:
		for q in Ops.face_planar(o, pairs[0][1]):
			ext = ext.max(q)
		ext *= tsz.x / 8.0
	return clampi(int(round(max(ext.x, ext.y))), 8, 96)


# ================================================================ surface (transparency / reflectivity)

func _surface_targets() -> Array:
	var pairs := _face_pairs()
	if pairs.is_empty():
		for o in doc.objects:
			for fi in o.faces.size():
				pairs.append([o, fi])
	return pairs


func set_surface_prop(p: String) -> void:
	surf_prop = p
	surf_page = p
	if surface_panel:
		surface_panel.get_meta("content").set_page(p)
	if dock != null:
		dock.show_cat("surface", "Transparency" if p == "o" else "Reflectivity")
	refresh(true)


## The last selected face (Surface graphs show it): [object, face index], or null.
func surface_focus():
	if sel_mode != M_FACE:
		return null
	var keys := sel.keys()
	for i in range(keys.size() - 1, -1, -1):
		var k: Vector3i = keys[i]
		if k.x < doc.objects.size() and k.y >= 0 and k.y < doc.objects[k.x].faces.size():
			return [doc.objects[k.x], k.y]
	return null


func surface_targets_selected() -> Array:
	return _face_pairs()


## Sets a per-face direction (key = ld / od / rd; d = circle position -1..1, or null for the default)
## on the selected faces. push starts a new undo step (the start of a drag, a reset).
func set_face_dir(key: String, d, push := false) -> void:
	var pairs := _face_pairs()
	if pairs.is_empty():
		message("Click a face first")
		return
	if push:
		doc.push_undo()
	for pr in pairs:
		if d == null:
			pr[0].faces[pr[1]].erase(key)
		else:
			pr[0].faces[pr[1]][key] = d
	doc.dirty = true
	refresh(true)


var _value_undo := false


## The value slider is being dragged: one undo step for the whole drag.
func surface_value_begin() -> void:
	_value_undo = true


## Live value from the slider onto the selected faces only (Apply covers all faces when none are selected).
func set_face_value(prop: String, v: int, push := true) -> void:
	var pairs := _face_pairs()
	if pairs.is_empty() or prop == "l":
		return
	if push or _value_undo:
		doc.push_undo()
		_value_undo = false
	for pr in pairs:
		pr[0].faces[pr[1]][prop] = clampi(v, 0, 100)
	doc.dirty = true
	refresh(true)


## Reflectivity 100 (a full, polished mirror) on the selected faces, or all faces if none are selected.
func polished_mirror() -> void:
	doc.push_undo()
	var ts := _surface_targets()
	for pr in ts:
		pr[0].faces[pr[1]].r = 100
	surf_value = 100
	refresh(true)
	message("Polished mirror on %d faces" % ts.size())


## Sets the current property on the selected faces (all faces if none are selected).
func apply_surface_value(push := true) -> void:
	if push:
		doc.push_undo()
	for pr in _surface_targets():
		pr[0].faces[pr[1]][surf_prop] = clampi(surf_value, 0, 100)
	refresh(true)
	message("%s %d on %d faces" % ["Transparency" if surf_prop == "o" else "Reflectivity", surf_value, _surface_targets().size()])


## Value at world position `p` for the falloff around the origin.
func falloff_value(p: Vector3) -> int:
	var d: float = p.distance_to(surf_origin) / max(0.001, falloff_radius)
	var t: float = clamp(1.0 - d, 0.0, 1.0)
	match falloff_curve:
		0: t = t * t * (3.0 - 2.0 * t)
		2: t = t * t
		3: t = 1.0 if d <= 1.0 else 0.0
	if falloff_invert:
		t = 1.0 - t
	return int(round(falloff_strength * t))


## Writes falloff values (by distance from the origin) into the target faces.
func apply_falloff(push := true) -> void:
	if push:
		doc.push_undo()
	for pr in _surface_targets():
		var o = pr[0]
		pr[0].faces[pr[1]][surf_prop] = falloff_value(o.face_center_world(pr[1]))
	refresh(true)


func set_origin(p: Vector3) -> void:
	surf_origin = p
	if falloff_live:
		apply_falloff(false)
	else:
		refresh(false)


## Drag in a view: the origin sticks to the model surface, or slides in the view plane.
func move_origin(panel, pos: Vector2) -> void:
	var hit := _ray_pick_all(panel, pos)
	if not hit.is_empty():
		set_origin(hit.point)
	else:
		set_origin(panel.plane_point(pos, surf_origin))
	surface_hover(panel, pos)


func origin_drag_begin() -> void:
	if falloff_live:
		doc.push_undo()


func surface_hover(panel, pos: Vector2) -> void:
	var hit := _ray_pick_all(panel, pos)
	var v := -1
	if not hit.is_empty():
		v = doc.objects[hit.obj].faces[hit.face].get(surf_prop, 0)
	if v != surf_hover:
		surf_hover = v
		_update_status()


func origin_to_selection() -> void:
	if not sel.is_empty():
		set_origin(selection_center())


# ================================================================ texture settings

func _on_tex_menu(id: int) -> void:
	match id:
		1, 2:
			doc.push_undo()
			doc.tex_pixel = id == 1
			if doc.tex_pixel:
				var all := []
				for o in doc.objects:
					for fi in o.faces.size():
						all.append([o, fi])
				_snap_uvs(all)
			message("Texture mode: " + ("pixel art" if doc.tex_pixel else "smooth"))
		30:
			_file_dialog("texture")
			return
		31:
			_file_dialog("texpng")
			return
		32:
			doc.push_undo()
			doc.texture.fill(Color("f4ecd8"))
			for o in doc.objects:
				for f in o.faces:
					if f.t:
						_fill_uv_poly(f.uv, f.c)
		_:
			if id >= 10 and id < 10 + TEX_SIZES.size():
				resize_texture(TEX_SIZES[id - 10])
				return
	_sync_texture()
	refresh(true)


func resize_texture(n: int) -> void:
	doc.push_undo()
	var img: Image = doc.texture
	var h := int(round(float(n) * img.get_height() / img.get_width()))
	img.resize(n, max(1, h), Image.INTERPOLATE_NEAREST if doc.tex_pixel else Image.INTERPOLATE_BILINEAR)
	_sync_texture()
	uv_panel.fit()
	refresh(true)
	message("Texture is now %d × %d" % [img.get_width(), img.get_height()])


func _update_tex_menu() -> void:
	if tex_info == null:
		return
	var img: Image = doc.texture
	tex_info.text = "%d × %d · %s" % [img.get_width(), img.get_height(), "pixel art" if doc.tex_pixel else "smooth"]
	for id in tex_mode_buttons:
		tex_mode_buttons[id].set_pressed_no_signal((id == 1) == doc.tex_pixel)


# ================================================================ history / files

func undo() -> void:
	if xf.size() > 0:
		cancel_transform()
		return
	if doc.undo():
		_after_doc_swap()
		message("Undo")


func redo() -> void:
	if doc.redo():
		_after_doc_swap()
		message("Redo")


func _after_doc_swap() -> void:
	# Drop selection entries that no longer exist.
	var keep := []
	for k in sel.keys():
		if k.x < doc.objects.size():
			var o = doc.objects[k.x]
			match sel_mode:
				M_VERT:
					if k.y < o.verts.size(): keep.append(k)
				M_EDGE:
					if k.y < o.verts.size() and k.z < o.verts.size(): keep.append(k)
				M_FACE:
					if k.y < o.faces.size(): keep.append(k)
				M_OBJ:
					keep.append(k)
	sel.clear()
	for k in keep:
		sel[k] = true
	_sync_texture()
	_refresh_palette_ui()
	refresh(true)


func new_document() -> void:
	doc.new_document()
	set_selection([])
	_sync_texture()
	_refresh_palette_ui()
	uv_panel.fit()
	refresh(true)
	message("New model")


func open_file(path: String) -> Error:
	var err: Error = doc.load_file(path)
	if err != OK:
		message("Could not open %s (%s)" % [path.get_file(), error_string(err)])
		return err
	sel.clear()
	_sync_texture()
	_refresh_palette_ui()
	uv_panel.fit()
	refresh(true)
	frame_all()
	message("Opened " + path.get_file())
	return OK


## Saves straight to .glb / .gltf / .obj / .fbx (picked by extension, .glb if none).
func save_file(path: String) -> Error:
	if not path.get_extension().to_lower() in doc.SAVE_FORMATS:
		path += ".glb"
	var err: Error = doc.save_file(path)
	message(("Saved " + path.get_file()) if err == OK else "Save failed: " + error_string(err))
	return err


func save_or_ask() -> void:
	if doc.file_path != "" and doc.file_path.get_extension().to_lower() in doc.SAVE_FORMATS:
		save_file(doc.file_path)
	else:
		_file_dialog("save")


func import_texture(path: String) -> Error:
	var err: Error = doc.import_texture(path)
	if err == OK:
		_sync_texture()
		uv_panel.fit()
		refresh(true)
		message("Imported texture " + path.get_file())
	else:
		message("Could not load image " + path.get_file())
	return err


func _file_dialog(action: String) -> void:
	_dialog_action = action
	var fd := file_dialog
	fd.clear_filters()
	match action:
		"open":
			fd.file_mode = FileDialog.FILE_MODE_OPEN_FILE
			fd.title = "Open model"
			fd.add_filter("*.glb, *.gltf, *.obj, *.fbx", "3D models")
		"save":
			fd.file_mode = FileDialog.FILE_MODE_SAVE_FILE
			fd.title = "Save model (glb, gltf, obj or fbx)"
			fd.add_filter("*.glb", "glTF binary")
			fd.add_filter("*.gltf", "glTF text + .bin")
			fd.add_filter("*.obj", "Wavefront OBJ + .mtl")
			fd.add_filter("*.fbx", "FBX (binary)")
			fd.current_file = doc.file_path.get_file() if doc.file_path != "" else "model.glb"
		"texture":
			fd.file_mode = FileDialog.FILE_MODE_OPEN_FILE
			fd.title = "Import texture"
			fd.add_filter("*.png, *.jpg, *.jpeg, *.webp", "Images")
		"texpng":
			fd.file_mode = FileDialog.FILE_MODE_SAVE_FILE
			fd.title = "Export texture"
			fd.add_filter("*.png", "PNG image")
			fd.current_file = _base_name() + "_texture.png"
	if fd.current_dir == "" or fd.current_dir == "res://" or not DirAccess.dir_exists_absolute(fd.current_dir):
		fd.current_dir = doc.file_path.get_base_dir() if doc.file_path != "" else OS.get_system_dir(OS.SYSTEM_DIR_DOCUMENTS)
	fd.popup_centered()


func _base_name() -> String:
	return doc.file_path.get_file().get_basename() if doc.file_path != "" else "model"


func _on_file_selected(path: String) -> void:
	match _dialog_action:
		"open": open_file(path)
		"save": save_file(path)
		"texture": import_texture(path)
		"texpng":
			if path.get_extension().to_lower() != "png":
				path += ".png"
			var err: Error = doc.texture.save_png(path)
			message(("Saved texture " + path.get_file()) if err == OK else "Could not save texture")


func _confirm_discard(action: Callable) -> void:
	if not doc.dirty:
		action.call()
		return
	_confirm_action = action
	confirm.popup_centered()


# ================================================================ camera helpers

func frame_selection() -> void:
	var box = null
	var verts := sel_verts()
	for oi in verts.keys():
		for vi in verts[oi]:
			var p: Vector3 = doc.objects[oi].world_vert(vi)
			box = AABB(p, Vector3.ZERO) if box == null else box.expand(p)
	if box == null:
		frame_all()
		return
	for v in views:
		v.frame(box)


func frame_all() -> void:
	var box = null
	for o in doc.objects:
		box = o.aabb_world() if box == null else box.merge(o.aabb_world())
	if box == null:
		box = AABB(Vector3(-1, 0, -1), Vector3(2, 1, 2))
	for v in views:
		v.frame(box)


# ================================================================ keyboard

## Tab switches modes even while a text field (e.g. a node parameter) has focus.
func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_TAB and not event.ctrl_pressed:
		if xf.is_empty() and not (get_viewport().gui_get_focus_owner() is LineEdit and get_viewport().gui_get_focus_owner().is_editing()):
			toggle_ui_mode(-1 if event.shift_pressed else 1)
			get_viewport().set_input_as_handled()


const NUDGE_KEYS := [KEY_W, KEY_A, KEY_S, KEY_D, KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT, KEY_PAGEUP, KEY_PAGEDOWN]


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed:
		return
	var k: InputEventKey = event
	var code := k.keycode
	# WASD / arrow keys nudge the selection (key repeat allowed, like picoCAD).
	if ui_mode == "model" and xf.is_empty() and code in NUDGE_KEYS and not k.ctrl_pressed and not k.alt_pressed:
		nudge_key(code)
		get_viewport().set_input_as_handled()
		return
	if event.echo:
		return
	if xf.size() > 0:
		match code:
			KEY_X: set_axis(Vector3.RIGHT)
			KEY_Y: set_axis(Vector3.UP)
			KEY_Z:
				if k.ctrl_pressed:
					undo()
				else:
					set_axis(Vector3.BACK)
			KEY_ESCAPE: cancel_transform()
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE: confirm_transform()
			KEY_EQUAL, KEY_KP_ADD, KEY_PAGEUP: modal_segments(1)
			KEY_MINUS, KEY_KP_SUBTRACT, KEY_PAGEDOWN: modal_segments(-1)
		get_viewport().set_input_as_handled()
		return
	if k.ctrl_pressed:
		match code:
			KEY_Z:
				if k.shift_pressed: redo()
				else: undo()
			KEY_Y: redo()
			KEY_S:
				if k.shift_pressed: _file_dialog("save")
				else: save_or_ask()
			KEY_O: _confirm_discard(func(): _file_dialog("open"))
			KEY_N: _confirm_discard(new_document)
			KEY_D: duplicate_objects()
			KEY_A: select_all()
			KEY_Q: _confirm_discard(func(): get_tree().quit())  # also in File (for the ☰ menu on narrow windows)
			KEY_J:
				if ui_mode == "model": combine_objects()
			KEY_E:
				if ui_mode == "model": extrude()
			KEY_B:
				if ui_mode == "model":
					if k.shift_pressed: bridge()
					else: bevel()
			_: return
		get_viewport().set_input_as_handled()
		return
	# Keys shared by both modes.
	match code:
		KEY_A:
			if k.alt_pressed: set_selection([])
		KEY_F: frame_selection()
		KEY_U: unwrap_selected()
		KEY_BRACKETLEFT: brush_slider.value = max(1, brush_size - 2)
		KEY_BRACKETRIGHT: brush_slider.value = brush_size + 2
		KEY_F1: help_dialog.popup_centered()
		KEY_F2: tutorial.toggle()
		_:
			if ui_mode == "model":
				_model_key(k)
			elif ui_mode == "paint":
				_paint_key(k)
			return
	get_viewport().set_input_as_handled()


## Moves the selection one grid step: W/Up = up, S/Down = down, A/Left, D/Right in the hovered
## view, PageUp/PageDown = away from / towards the camera (depth).
func nudge_key(code: int) -> void:
	if sel.is_empty():
		return
	var panel = hover_panel if hover_panel != null else views[1]
	var b: Basis = panel.cam.global_transform.basis
	var dir := Vector3.ZERO
	match code:
		KEY_W, KEY_UP: dir = b.y
		KEY_S, KEY_DOWN: dir = -b.y
		KEY_A, KEY_LEFT: dir = -b.x
		KEY_D, KEY_RIGHT: dir = b.x
		KEY_PAGEUP: dir = -b.z
		KEY_PAGEDOWN: dir = b.z
	# Snap the direction to the nearest world axis so moves stay on the grid.
	var best := Vector3.RIGHT
	var bd := -1.0
	for ax in [Vector3.RIGHT, Vector3.UP, Vector3.BACK]:
		var d: float = abs(dir.dot(ax))
		if d > bd:
			bd = d
			best = ax * signf(dir.dot(ax))
	var now := Time.get_ticks_msec()
	if now - _last_nudge_ms > 600:
		doc.push_undo()
	_last_nudge_ms = now
	var delta: Vector3 = best * grid
	if sel_mode == M_OBJ:
		for k in sel.keys():
			doc.objects[k.x].xform.origin += delta
	else:
		var verts := sel_verts()
		for oi in verts.keys():
			var o = doc.objects[oi]
			var local: Vector3 = o.xform.basis.inverse() * delta
			for vi in verts[oi]:
				o.verts[vi] += local
	refresh(true)


var _last_nudge_ms := -10000


func _model_key(k: InputEventKey) -> void:
	match k.keycode:
		KEY_1: set_sel_mode(M_VERT)
		KEY_2: set_sel_mode(M_EDGE)
		KEY_3: set_sel_mode(M_FACE)
		KEY_4: set_sel_mode(M_OBJ)
		KEY_G: _key_transform("move")
		KEY_R: _key_transform("rotate")
		KEY_T: _key_transform("scale")
		KEY_E: extrude()
		KEY_M: merge()
		KEY_N: flip_normals()
		KEY_X, KEY_DELETE: delete_selection()
		KEY_SPACE: toggle_maximize()
		KEY_C: apply_color()
		KEY_ESCAPE: set_selection([])
		_: return
	get_viewport().set_input_as_handled()


func _paint_key(k: InputEventKey) -> void:
	match k.keycode:
		KEY_B: set_tool("texture")
		KEY_G: set_tool("bucket")
		KEY_C: set_tool("color")
		KEY_I: set_tool("pick")
		KEY_V: set_tool("uv")
		KEY_SPACE: set_paint_sheet(not paint_sheet)
		KEY_ESCAPE: set_selection([])
		_: return
	get_viewport().set_input_as_handled()
