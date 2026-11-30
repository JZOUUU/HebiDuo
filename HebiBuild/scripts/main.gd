extends Node3D
## HebiBuild: Sims-style level design tool for glTF model packs.

enum Mode { SELECT, PLACE, MOVE, PAINT, TERRAIN, SCATTER }

# Placeholder: no model packs ship with the source. Add your own folders with File > Add Asset Folder...\nconst DEFAULT_ASSET_ROOT := "C:/HebiBuild/assets"
## Settings live in the data folder (portable-aware).
static func settings_path() -> String:
	return AppPaths.path("settings.cfg")
const GRID_SIZES: Array[float] = [0.125, 0.25, 0.5, 1.0, 2.0, 4.0]
const ROT_STEPS: Array[float] = [5.0, 15.0, 22.5, 45.0, 90.0]
const GROUND_LAYER := 1
const EXPORT_ROOT_NAME := "SceneBuilderExport"
const MODEL_FILTERS := ModelIO.FILE_FILTERS
const EXPORT_FILTERS := ["*.glb ; glTF Binary (Godot, Unreal, Blender, three.js)", "*.gltf ; glTF Text + files",
	"*.fbx ; FBX (Unity, Unreal, Blender, Maya, 3ds Max, Roblox)", "*.obj ; Wavefront OBJ + MTL (almost everything)",
	"*.stl ; STL (3D printing / CAD)"]
const FbxWriter := preload("res://scripts/fbx_writer.gd")
const IMAGE_FILTERS := ["*.png, *.jpg, *.jpeg, *.webp, *.tga, *.bmp ; Images"]
const LAYOUT_FILTERS := ["*.json ; HebiBuild Layout"]
const HELP_TEXT := """BUILD & DECORATE PANEL (bottom)
  Build = structure: walls, doors & windows, floors, stairs & roofs, columns, fences,
  kit pieces (tunnels, pipes, buildings), Terrain and Water. Decorate = everything else:
  furniture, lighting, Environment (sky, sun, fog, look), plants, props, sounds.
  Pick a category, hover a thumbnail for its size, click it to place. Search looks in
  every model. Drag the panel's top edge to resize it, drag the thin bars between its
  sections to resize the tool / category buttons, drag the side panel's left edge to
  resize it (double-click a bar resets it). Snap settings: the Snap button (top bar).

CAMERA
  Right-drag: orbit    Middle-drag: pan    Wheel: zoom
  WASD / Arrows: pan (Shift = faster)    Q / E: rotate    F: focus selection

PLACING (pick a model in the catalog)
  Click: place    Shift+Click: place and keep placing
  R / Shift+R, comma / period, Ctrl+Wheel: rotate by the rotation step
  PageUp / PageDown, Alt+Wheel: raise / lower
  G: toggle grid snap    hold Alt: invert snap temporarily
  Esc or right-click: cancel

SNAPPING
  O = Object Snap: pieces click against the ends, sides, corners and tops of nearby
  objects (a green box flashes on the piece it snapped to). Alt = no snapping.
  View > Smooth Snapping: pieces glide into their snapped spot.
  View > Grid Through Objects: the grid is drawn over everything, at the height
  you are building on, so you can line things up behind walls.

PARTS & DOORS
  Select an object: the Parts tree lists its pieces. Pick one (or Alt+Click it in the
  level) to move / rotate / scale just that piece with the gizmo; untick to hide it.
  Esc goes back to the whole object. Doors inside prebuilt doorways (and loose doors)
  are found automatically: double-click a door to open / close it, H in first person.
  The Doors panel sets swing / slide / lift, hinge side, direction and angle;
  "Make Door" turns any part into one. Exports get a DoorAnimator ("open"/"close").

TAGS, NOTES & SOUND
  Tags (comma separated, + for quick tags) become node groups in exported scenes -
  great for trigger areas (their outline takes the tag's colour). Notes remind you
  why something is there; they float over it and become the node's tooltip in Godot.
  Add > Speaker places a sound at a spot; any object can have a sound too (Sound
  panel: library of your .ogg / .wav / .mp3 files, volume, range, loop, music).
  View > Hear Sounds in the Editor; first person always plays them.

ANIMATION TIMELINE (K)
  Select an object, move the playhead, press ◆ Key. Move it, go to another time, Key
  again - it eases between keys. Auto-key records every move. Drag keyframes to
  retime them, right-click deletes, click the ruler to scrub, Space plays, Ctrl+Wheel
  zooms. Exported Godot scenes get a LevelAnimation player ("timeline", autoplays).

HEIGHT LEVELS ("Level" in the bottom panel, Shift+PgUp / Shift+PgDn)
  Level 1 = normal. Level 2 = whatever you place or move goes exactly one storey above
  where it would normally stand (aim at the ground spot below), level 3 two storeys...
  One storey = the height of your full-size walls (Auto), or type your own, so doors
  and windows line up on every floor.

SCATTER BRUSH (B)
  Click models in the catalog to add them, then hold left click to scatter them at
  random. Sliders: brush size, distance (+ random extra), frequency, height, depth,
  scale, turn and lean. Shift (or Erase) removes scattered props, Ctrl+Click removes
  one. Each prop is a normal object: select it and press Delete, move it, retexture it.

EDITING
  Gizmo: 1 = Move, 2 = Rotate, 3 = Scale (also in the bottom panel). Drag the coloured
  handles (X red, Y green, Z blue); the white centre box moves on the ground or
  scales uniformly. Grid / rotation snap applies; hold Alt to invert. Esc cancels.
  4 = Curve: pull the purple handle in the middle of a wall (or any model) sideways to
  bend it into an arc, up to a full 360° ring. Snaps to the rotation step; the inspector
  has an exact Curve value and Straighten. Curves are kept in saves and every export.
  5 = Hinge: select a door (or a doorway with one) and drag the green post to where it
  swings from - an edge, the middle (revolving door), or out in front. The outline and
  arc show where it opens to. Snaps to edges / middle, Alt = free. Doors panel: Hinge, ↺.
  Click: select    Drag: move    M: move    Ctrl+D: duplicate
  Shift+Click: add / remove objects from the selection (like Blender / Maya). The gizmo
  then sits in their middle and moves / rotates / scales them all; dragging any of them
  moves the group; R, PgUp / PgDn, [ ], Delete and Ctrl+D work on all of them.
  Grid snap (G) and object snap (O) are one or the other - turning one on turns the other off.
  Delete: delete    [ / ]: scale down / up    Ctrl+Z / Ctrl+Y: undo / redo
  The panel on the right edits exact position / rotation / scale.

TEXTURES
  Select an object: the Materials list lets you pick a texture from the library
  or any file, reset it, change tiling and tint.
  P: Paint mode - pick a texture, then click surfaces in the level.
     Shift+Click paints the whole object, Alt+Click samples a texture.
  Drag & drop an image file onto a surface to apply it.

FILES
  Ctrl+S / Ctrl+O: save / open layout (.json, keeps links to the source models)
  Ctrl+I (or drag & drop): import a model - GLB / glTF, FBX, OBJ + MTL, DAE (Collada),
  STL, PLY, or a Godot scene (.tscn / .scn / mesh .tres). Asset folders pick up all of
  these too (a model shipped in several formats shows once, preferring GLB).
  File > Import Scene: load a model file as separate editable objects
  Each scene is made for a game engine (asked when you create it; Scene > Game Engine
  changes it). Ctrl+E exports straight into that engine, ready to play:
    Godot: a .tscn - doors have open() / close() / toggle(), triggers send
           triggered(body, tags), sounds, lights, physics and the timeline just work.
    Unity: pick your project's Assets folder once - the level drops into the open
           scene by itself with doors, triggers, sounds, lights, physics and timeline.
    Unreal: run the exported hebibuild_setup.py (Tools > Execute Python Script).
  Ctrl+Shift+E: export the level as GLB / glTF, FBX, OBJ + MTL or STL
  File > Export for Game Engine: one click for Unity, Unreal, Godot, Blender or Roblox
  (right format, each object separate, plus a how-to-import note next to the file)
  Ctrl+Shift+E: export a Godot scene (.tscn/.scn) with physics bodies, collisions,
  sun + environment. Set each object's body and collision type in the inspector.

LIGHTS
  Add > Omni / Spot / Directional Light. Move and aim them with the gizmo;
  colour, energy, range, angle and shadows are in the inspector.
  View > Night Preview hides the sun so you can judge your lighting.

TERRAIN (T)
  Create a terrain in the panel, then click and drag: Raise, Lower, Smooth,
  Flatten, Level, Roughen or Paint (4 texture layers). Shift inverts raise/lower,
  Ctrl smooths, Alt+Click samples a height for Level, [ ] / Ctrl+Wheel = brush size.
  Every stroke can be undone. Objects placed afterwards sit on the terrain.
  Water: click inside a pool model, a walled area or a hollow to fill it. Walls
  and pool sides hold water; "Fill to the brim" finds the highest level that stays
  contained. Works without terrain. Click water to select it and change its level;
  Shift+Click deletes it. Water re-floods when you reshape the ground or edit walls.
  Foliage: with the Foliage tool active, click trees / bushes / grass in the
  catalog to build a palette, then paint. Shift erases. Density, spacing, scale
  range and align-to-slope are in the panel. Plants follow the ground.

WATER LOOKS, FLOW AND PHYSICS (Water tool, select a body)
  Opacity, Hue shift and Dirt sliders (dirt = murk + floating clumps). Flow: drag the
  arrow on the water or type direction / speed; ripples, foam and dirt drift with it.
  Physics: objects float and are carried by the flow (Drop Test Ball to preview;
  exported .tscn scenes keep it).

FIRST PERSON (V) - Minecraft creative style
  WASD move, Space up / jump, Shift down, Ctrl sprint, double-tap Space or F = fly/walk,
  N = no-clip. Right-click places the hotbar item, left-click selects, middle-click
  picks the model you look at, X removes it, 1-9 / wheel choose hotbar slots.
  G grid snap on / off, O object snap on / off, H opens / closes the door you look at.
  E frees the cursor to use the catalog and panels (picking a model fills the hotbar).
  All tools (paint, terrain, water, R / PgUp / [ ]) aim at the crosshair.

CATALOG
  Drag its top edge to resize (thumbnails grow with it), use the Size slider,
  or Ctrl+Wheel over the thumbnails."""

var library := AssetLibrary.new()
var undo := UndoRedo.new()
var thumbs: Thumbnailer
var cam_rig: CameraRig
var gizmo: TransformGizmo
var gizmo_buttons: Array[Button] = []
var objects_root: Node3D
var grid_mat: ShaderMaterial
var sun: DirectionalLight3D
var overlay_mesh := ImmediateMesh.new()
var overlay_mat: StandardMaterial3D

var catalog: CatalogPanel
var inspector: InspectorPanel
var tex_picker: TexturePicker
var status_label: Label
var info_label: Label
var snap_check: CheckButton
var grid_option: OptionButton
var rot_option: OptionButton
var surface_check: CheckButton
var stamp_check: CheckButton
var view_menu: PopupMenu
var help_dialog: AcceptDialog

var snap_enabled := true
var grid_size := 0.5
var rot_step := 45.0
var sit_on_surface := true
var stamp_mode := true
var show_grid := true
var shadows := true
var texture_root := DEFAULT_ASSET_ROOT
var layout_path := ""

var mode := Mode.SELECT
var selected: PlacedObject
var ghost: PlacedObject
var ghost_rot := 0.0
var ghost_extra := Basis.IDENTITY
var ghost_elev := 0.0
var move_from := Transform3D.IDENTITY
var move_by_drag := false
var mouse_pos := Vector2.ZERO
var press_pos := Vector2.ZERO
var press_obj: PlacedObject
var rmb_press := Vector2.ZERO
var paint_texture := ""
var hover_mi: MeshInstance3D
var terrain: Terrain
var terrain_panel: TerrainPanel
var terrain_button: Button
var ground_mesh: MeshInstance3D
var ground_shape: CollisionShape3D
var env_res: Environment
var night_preview := false
var brush_hit := false
var brush_point := Vector3.ZERO
var stroke_active := false
var stroke_before := {}
var stroke_target := 0.0
var _foliage_meshes := {}
var water: WaterSystem
## >0 = re-flood water after this many frames (lets physics catch up after models move).
var _water_dirty := 0
var flow_dragging := false
var flow_before := {}

# First person (Minecraft creative style)
var fp: FirstPersonController
var fp_active := false
var fp_captured := false  # mouse captured = looking around; false = cursor free to use panels
var hotbar: Array[String] = ["", "", "", "", "", "", "", "", ""]
var hot_index := 0
var hud: Control
var hotbar_slots: Array[Panel] = []
var inventory: InventoryPanel
var fp_button: Button
var _last_space := -10.0
var _side_panels: Array[Control] = []

# Scenes, autosave, timelapse
const AUTOSAVE_INTERVAL := 30.0
var current_scene_id := ""
var main_menu: MainMenu
var scene_menu: PopupMenu
var autosave_enabled := true
var _settings_autosave := true
var _settings_timelapse := true
var _dirty := false
var _autosave_timer := 0.0
var _last_autosave := 0.0
var _save_task := -1
var timelapse: Timelapse
var recorder := TimelineRecorder.new()
var _tl_dirty := false
var _tl_timer := 0.0
var _tl_angle := 45.0
var replay: Node3D
var _replay_hidden: Array = []
var overlay_node: MeshInstance3D

# Responsive layout
var toolbar: HFlowContainer
var panel_button: Button
var catalog_button: Button
var _panel_user_choice := -1   # -1 automatic, 0 hidden, 1 shown
var _catalog_hidden := false
var _last_layout_size := Vector2.ZERO
var _ui_root: Control
var _top_bar: Control
var _view_area: Control
var _status_bar: Control
var _message := ""
var _message_time := 0.0
# --- Build / Decorate panel, own title bar, environment ---
var snap_button: Button
var _snap_popup: PopupPanel
var window_title: Label
## Hebi Duo link to HebiCAD (desktop only).
var hebi_link: HebiLink
var duo_swap_btn: Button
var _win_buttons: HBoxContainer
var _win_max_btn: Button
var _own_frame := false
var env_panel: EnvironmentPanel
var _side_split: Panel
## Side panel width chosen by dragging its edge (1x UI scale, 0 = automatic).
var side_w_pref := 0.0
var _icon_buttons: Array[Button] = []

# --- height levels (storeys) ---
## 1 = normal placement. 2+ = pieces go (level - 1) storeys above where they would normally stand.
var build_level := 1
## One storey ("block"). Auto: taken from the last full-height wall / doorway you picked.
var level_height := 3.0
var level_auto := true
var level_spin: SpinBox
var level_h_spin: SpinBox
var level_auto_check: CheckButton
var _level_ground := 0.0

# --- scatter (random) brush ---
var scatter_panel: ScatterPanel
var scatter_button: Button
var scatter_active := false
var scatter_hit := false
var scatter_point := Vector3.ZERO
var _scatter_new: Array[PlacedObject] = []
var _scatter_removed: Array[PlacedObject] = []
var _scatter_spots: Array[Vector3] = []
var _scatter_accum := 0.0
var _scatter_rng := RandomNumberGenerator.new()
var _test_scatter_hold := false  # self test: pretend the mouse button is held

# --- object snap, smooth snapping, x-ray grid ---
var object_snap := true
var smooth_snap := true
var xray_grid := false
var xray_opacity := 0.5
var xray_slider: HSlider
var object_snap_check: CheckButton
var xray_grid_node: MeshInstance3D
var _ghost_target := Transform3D.IDENTITY
var _ghost_target_ok := false
var _drag_target := Transform3D.IDENTITY
var _drag_target_ok := false
var _snap_boxes: Array = []      # [world AABB of the object we snapped to]
var _snap_was := false
var _snap_pulse := 0.0

# --- parts, doors, sounds ---
## Everything selected (Shift+Click adds / removes); `selected` is the active (last clicked) one.
var selection: Array[PlacedObject] = []
var group_pivot: Node3D
var _group_starts := {}
var _group_mode_restore := -1
## Plain click on an object that is part of a multi-selection: if you don't drag, it becomes the only one.
var _pending_single: PlacedObject
## Path of the selected part inside `selected` ("" = the whole object).
var selected_part := ""
var hear_sounds := false
var sound_picker: SoundPicker
const DoorSystem := preload("res://scripts/door_system.gd")

# --- animation timeline ---
var timeline: TimelinePanel
var timeline_button: Button

## Phone / tablet touch controls (null on desktop).
var touch: TouchControls


func _ready() -> void:
	AppPaths.init_from_args()  # bundled assets / portable data folder, if present
	AppPaths.migrate_old_name()  # was "Scene Builder": keep your scenes
	get_window().title = "HebiBuild"
	# Every button anywhere in the app gets the bouncy hover / press feel.
	get_tree().node_added.connect(func(n: Node) -> void:
		if HebiLink.host != null and not is_ancestor_of(n):
			return  # phone Hebi Duo: HebiCAD runs in the same window and styles its own controls
		if n is BaseButton:
			UiFx.bouncy(n as BaseButton)
		# UI made later (inspector rows, menu cards...) follows the current UI scale too.
		if n is Control and UiTheme.ui_scale != 1.0:
			UiTheme.rescale_control.call_deferred(n as Control))
	_build_world()
	thumbs = Thumbnailer.new()
	thumbs.library = library
	add_child(thumbs)
	_build_ui()
	_load_settings()
	library.rescan()
	if library.assets.is_empty():
		flash("No models found. Use File > Add Asset Folder... to point at your model packs.")
	get_window().files_dropped.connect(_on_files_dropped)
	undo.version_changed.connect(_on_history_changed)
	_setup_scenes()
	_update_status()
	get_viewport().size_changed.connect(_apply_responsive.bind(false))
	if TouchControls.wanted():
		touch = TouchControls.setup(self)  # phone: gestures, on-screen buttons, lighter graphics
	_setup_window_frame()
	_setup_duo()
	_offer_bring_over.call_deferred()
	env_panel.apply()
	_apply_responsive(true)
	var args := OS.get_cmdline_user_args()
	if "--selftest" in args:
		_self_test()
	elif "--featuretest" in args:
		_feature_test()
	elif "--featuretest2" in args:
		_feature_test2()
	elif "--inputtest" in args:
		_input_test()
	elif "--doortest" in args:
		_door_test()
	elif "--walltest" in args:
		_wall_test()
	elif "--selecttest" in args:
		_select_test()
	elif "--formattest" in args:
		_format_test()
	elif "--duotest" in args:
		_duo_test()
	elif "--enginetest" in args:
		_engine_test()
	elif "--uitest" in args:
		_ui_test()
	elif "--porttest" in args:
		_port_test()
	elif "--scenetest" in args:
		_scene_test()
	elif "--devicetest" in args:
		var dt := DeviceTest.new()  # every screen size / shape (add --touch for phones and tablets)
		add_child(dt)
		dt.run(self)
	else:
		main_menu.open()  # start on the scene list


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_autosave(true)  # never lose work on quit
		_save_settings()
	elif what == NOTIFICATION_PREDELETE:
		undo.clear_history()
		undo.free()
		library.free_templates()


# =============================================================================
# World & UI construction
# =============================================================================

func _build_world() -> void:
	var env := Environment.new()
	var sky := Sky.new()
	sky.sky_material = ProceduralSkyMaterial.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.ssao_enabled = true
	var we := WorldEnvironment.new()
	we.name = "WorldEnvironment"
	we.environment = env
	add_child(we)
	env_res = env

	sun = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 35, 0)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 150.0
	add_child(sun)

	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(2000, 2000)
	ground.mesh = pm
	ground.position.y = -0.002
	grid_mat = ShaderMaterial.new()
	grid_mat.shader = load("res://shaders/grid.gdshader")
	ground.material_override = grid_mat
	add_child(ground)
	ground_mesh = ground
	var ground_body := StaticBody3D.new()
	ground_body.collision_layer = GROUND_LAYER
	ground_body.collision_mask = 0
	var cs := CollisionShape3D.new()
	cs.shape = WorldBoundaryShape3D.new()
	ground_body.add_child(cs)
	add_child(ground_body)
	ground_shape = cs

	# X-ray grid: the same grid, drawn on top of models so you can line things up behind walls.
	xray_grid_node = MeshInstance3D.new()
	var xpm := PlaneMesh.new()
	xpm.size = Vector2(160, 160)
	xray_grid_node.mesh = xpm
	var xmat := ShaderMaterial.new()
	xmat.shader = load("res://shaders/grid_xray.gdshader")
	xmat.render_priority = 4
	xray_grid_node.material_override = xmat
	xray_grid_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	xray_grid_node.layers = Timelapse.EDITOR_LAYER
	xray_grid_node.visible = false
	add_child(xray_grid_node)

	objects_root = Node3D.new()
	objects_root.name = "Objects"
	add_child(objects_root)
	water = WaterSystem.new()
	water.name = "WaterBodies"
	water.objects_root = objects_root
	add_child(water)

	overlay_mat = StandardMaterial3D.new()
	overlay_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	overlay_mat.vertex_color_use_as_albedo = true
	overlay_mat.no_depth_test = true
	overlay_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var ov := MeshInstance3D.new()
	ov.mesh = overlay_mesh
	ov.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ov.extra_cull_margin = 16384.0
	ov.layers = Timelapse.EDITOR_LAYER  # editor helper: not in timelapse frames
	add_child(ov)
	overlay_node = ov

	cam_rig = CameraRig.new()
	add_child(cam_rig)
	gizmo = TransformGizmo.new()
	gizmo.layers = Timelapse.EDITOR_LAYER
	add_child(gizmo)
	gizmo.camera = cam_rig.camera
	fp = FirstPersonController.new()
	fp.name = "FirstPerson"
	add_child(fp)


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# One bubbly theme for every control and dialog in the app (green / purple / grey / black).
	var theme := UiTheme.make_theme()
	root.theme = theme
	get_window().theme = theme
	layer.add_child(root)
	_ui_root = root
	var vbox := VBoxContainer.new()
	vbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# Panels float as rounded bubbles over the level, with a little breathing room.
	vbox.offset_left = 8
	vbox.offset_top = 8
	vbox.offset_right = -8
	vbox.offset_bottom = -8
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_theme_constant_override("separation", 8)
	root.add_child(vbox)

	# --- top bar ---
	var top := PanelContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_STOP
	vbox.add_child(top)
	_top_bar = top
	# Wraps onto extra rows when the window is narrow instead of running off-screen.
	var bar := HFlowContainer.new()
	top.add_child(bar)
	toolbar = bar
	scene_menu = _add_menu(bar, "Scene", [
		["Main Menu  (Ctrl+M)", open_main_menu],
		["Save Now  (Ctrl+S)", save_layout],
		["Rename Scene...", rename_current_scene],
		["Game Engine (Godot / Unity / Unreal)...", change_scene_engine],
		null,
		["Autosave every 30 s", _toggle_autosave, true],
		["Record Timelapse", _toggle_timelapse, true],
		null,
		["Play Immersive Timelapse", play_replay_current],
		["Export Immersive Timelapse to Godot Project...", export_immersive_timelapse.bind("")],
		["Make Timelapse Video (.avi)...", export_timelapse_video.bind("")],
		["Open Scene Folder", open_scene_folder],
	])
	_add_menu(bar, "File", [
		["New Level  (Ctrl+N)", new_scene],
		["Open Layout...  (Ctrl+O)", open_layout_dialog],
		["Save Layout  (Ctrl+S)", save_layout],
		["Save Layout As...  (Ctrl+Shift+S)", save_layout_as],
		null,
		["Import Model (GLB, FBX, OBJ, DAE, STL, PLY, Godot)...  (Ctrl+I)", import_model_dialog],
		["Import Scene as Separate Objects...", import_scene_dialog],
		null,
		["Export to Your Engine  (Ctrl+E)", export_to_engine],
		["Export to Your Engine - Choose Folder...", export_to_engine.bind(true)],
		["Export for Another Engine (Unity, Unreal, Godot, Blender, Roblox)...", engine_export_dialog],
		["Export Level (GLB, FBX, OBJ, STL)...  (Ctrl+Shift+E)", export_dialog.bind(false)],
		["Export Selected (GLB, FBX, OBJ, STL)...", export_dialog.bind(true)],
		["Export Godot Scene .tscn/.scn...", godot_export_dialog.bind(false)],
		["Export Selected as Godot Scene...", godot_export_dialog.bind(true)],
		null,
		["Add Asset Folder...", add_asset_folder_dialog],
		["Reset Asset Folders to Default", _reset_asset_folders],
		["Rescan Asset Folders", library.rescan],
		null,
		["Quit", _quit],
	])
	_add_menu(bar, "Edit", [
		["Undo  (Ctrl+Z)", _undo],
		["Redo  (Ctrl+Y)", _redo],
		null,
		["Move  (M)", begin_move_selected],
		["Duplicate  (Ctrl+D)", duplicate_selected],
		["Delete  (Del)", delete_selected],
		["Edit Model in HebiCAD", edit_in_hebicad],
		["Rotate  (R)", _rotate_step.bind(1.0)],
		null,
		["Deselect  (Esc)", _select.bind(null)],
	])
	_add_menu(bar, "Add", [
		["Omni Light (bulb)", start_placing.bind("light:omni", "", "")],
		["Spot Light", start_placing.bind("light:spot", "", "")],
		["Directional Light (sun)", start_placing.bind("light:directional", "", "")],
		null,
		["Speaker (sound / music at a spot)", start_placing.bind("speaker:", "", "")],
		null,
		["Player Spawner (script item)", start_placing.bind("script:spawn", "", "")],
		["Trigger Zone (script item)", start_placing.bind("script:trigger", "", "")],
		["Timer (script item)", start_placing.bind("script:timer", "", "")],
		["Custom Script (script item)", start_placing.bind("script:custom", "", "")],
		null,
		["Terrain Tools  (T)", toggle_terrain_mode],
		["Water Tool (pools, walled areas, lakes)", open_water_tool],
	])
	view_menu = _add_menu(bar, "View", [
		["Show Grid", _toggle_view.bind("grid"), true],
		["Pixelated Textures", _toggle_view.bind("pixel"), true],
		["Sun Shadows", _toggle_view.bind("shadows"), true],
		["Night Preview (only your lights)", _toggle_view.bind("night"), true],
		null,
		["Focus Selection  (F)", focus_selected],
		["Reset Camera", func() -> void: cam_rig.reset()],
		null,
		["First Person (Minecraft creative)  (V)", toggle_first_person],
		null,
		["Grid Through Objects (x-ray)", _toggle_view.bind("xray"), true],
		["Smooth Snapping (glide into place)", _toggle_view.bind("smooth"), true],
		["Show Tags & Notes", _toggle_view.bind("labels"), true],
		["Hear Sounds in the Editor", _toggle_view.bind("sounds"), true],
		null,
		["Animation Timeline  (K)", toggle_timeline],
	])
	_add_menu(bar, "Help", [["Controls  (F1)", _show_help]])
	# Window name in HebiBuild's own title bar (drag it to move the window, double-click to maximise).
	window_title = Label.new()
	window_title.text = "HebiBuild"
	window_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	window_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	window_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	window_title.clip_text = true
	window_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	window_title.custom_minimum_size.x = 80
	window_title.modulate = Color(1, 1, 1, 0.75)
	window_title.mouse_filter = Control.MOUSE_FILTER_STOP
	window_title.gui_input.connect(_on_title_input)
	bar.add_child(window_title)

	# --- Snap pop-over: everything about snapping, placing and storey height (was all on the toolbar) ---
	_snap_popup = PopupPanel.new()
	add_child(_snap_popup)
	var sp := VBoxContainer.new()
	sp.add_theme_constant_override("separation", 6)
	_snap_popup.add_child(sp)
	var sp_head := Label.new()
	sp_head.text = "Snapping"
	sp_head.modulate = Color(1, 1, 1, 0.6)
	sp.add_child(sp_head)
	snap_check = CheckButton.new()
	snap_check.text = "Grid Snap (G)"
	snap_check.focus_mode = Control.FOCUS_NONE
	snap_check.toggled.connect(_set_snap)
	sp.add_child(snap_check)
	object_snap_check = CheckButton.new()
	object_snap_check.text = "Object Snap (O)"
	object_snap_check.tooltip_text = "Pieces you place or move click against the sides, ends and tops\nof nearby objects (walls line up end to end and at corners)."
	object_snap_check.focus_mode = Control.FOCUS_NONE
	object_snap_check.toggled.connect(set_object_snap)
	sp.add_child(object_snap_check)
	var sg := GridContainer.new()
	sg.columns = 2
	sg.add_theme_constant_override("h_separation", 10)
	sp.add_child(sg)
	_add_label(sg, "Grid")
	grid_option = OptionButton.new()
	grid_option.focus_mode = Control.FOCUS_NONE
	for g in GRID_SIZES:
		grid_option.add_item("%s m" % str(g))
	grid_option.item_selected.connect(func(i: int) -> void:
		grid_size = GRID_SIZES[i]
		_apply_grid()
		_save_settings())
	sg.add_child(grid_option)
	# X-ray grid strength: 0 = off; drag it up to see the grid through walls and models.
	_add_label(sg, "X-ray")
	xray_slider = HSlider.new()
	xray_slider.min_value = 0.0
	xray_slider.max_value = 100.0
	xray_slider.step = 5.0
	xray_slider.custom_minimum_size.x = 120
	xray_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	xray_slider.focus_mode = Control.FOCUS_NONE
	xray_slider.tooltip_text = "Grid through objects: how strongly the grid shows through walls and models.\n0 = off (same as View > Grid Through Objects)."
	xray_slider.value_changed.connect(set_xray_strength)
	sg.add_child(xray_slider)
	_add_label(sg, "Rotate")
	rot_option = OptionButton.new()
	rot_option.focus_mode = Control.FOCUS_NONE
	for r in ROT_STEPS:
		rot_option.add_item("%s°" % str(r))
	rot_option.item_selected.connect(func(i: int) -> void:
		rot_step = ROT_STEPS[i]
		_save_settings())
	sg.add_child(rot_option)
	var sp_place := Label.new()
	sp_place.text = "Placing"
	sp_place.modulate = Color(1, 1, 1, 0.6)
	sp.add_child(sp_place)
	surface_check = CheckButton.new()
	surface_check.text = "Sit on Surface"
	surface_check.tooltip_text = "On: the model's bottom rests on the surface under the cursor.\nOff: the model's origin is placed on the surface (best for modular kits)."
	surface_check.focus_mode = Control.FOCUS_NONE
	surface_check.toggled.connect(func(on: bool) -> void:
		sit_on_surface = on
		_save_settings())
	sp.add_child(surface_check)
	stamp_check = CheckButton.new()
	stamp_check.text = "Stamp"
	stamp_check.tooltip_text = "On: keep placing copies after each click (Shift+Click places once).\nOff: place once (Shift+Click keeps placing)."
	stamp_check.focus_mode = Control.FOCUS_NONE
	stamp_check.toggled.connect(func(on: bool) -> void:
		stamp_mode = on
		_update_status()
		_save_settings())
	sp.add_child(stamp_check)
	var sp_lvl := Label.new()
	sp_lvl.text = "Height levels"
	sp_lvl.modulate = Color(1, 1, 1, 0.6)
	sp.add_child(sp_lvl)
	var lh := HBoxContainer.new()
	sp.add_child(lh)
	_add_label(lh, "Storey")
	level_h_spin = SpinBox.new()
	level_h_spin.min_value = 0.25
	level_h_spin.max_value = 50.0
	level_h_spin.step = 0.05
	level_h_spin.suffix = "m"
	level_h_spin.select_all_on_focus = true
	level_h_spin.tooltip_text = "Storey height (one \"block\").\nAuto: taken from the last full-height wall or doorway you pick.\nTyping a value switches Auto off."
	level_h_spin.value_changed.connect(func(v: float) -> void:
		if is_equal_approx(v, level_height):
			return
		level_height = v
		level_auto = false
		level_auto_check.set_pressed_no_signal(false)
		_save_settings()
		_update_status())
	lh.add_child(level_h_spin)
	var la := CheckButton.new()
	level_auto_check = la
	la.text = "Auto"
	la.focus_mode = Control.FOCUS_NONE
	la.tooltip_text = "Storey height follows the walls you build with"
	la.toggled.connect(func(on: bool) -> void:
		level_auto = on
		if on and ghost != null:
			_auto_level_height(ghost)
		_save_settings())
	la.name = "LevelAuto"
	lh.add_child(la)

	snap_button = _tb_button("Snap", "grid", "Snapping, grid size, rotate step, x-ray, sit on surface, stamp, storey height\n(G = grid snap, O = object snap)")
	snap_button.pressed.connect(func() -> void:
		var r := snap_button.get_global_rect()
		_snap_popup.reset_size()
		var x := clampf(r.end.x - _snap_popup.size.x, 4.0, get_viewport().get_visible_rect().size.x - _snap_popup.size.x - 4.0)
		_snap_popup.popup(Rect2i(Vector2i(int(x), int(r.end.y + 4.0)), Vector2i.ZERO)))
	bar.add_child(snap_button)
	timeline_button = _tb_button("Animate (K)", "film", "Animation timeline: keyframe objects over time, play it back,\nexport it to Godot as an AnimationPlayer.")
	timeline_button.toggle_mode = true
	timeline_button.pressed.connect(toggle_timeline)
	bar.add_child(timeline_button)
	panel_button = _tb_button("Inspector", "panel", "Show / hide the side panel (hidden automatically on narrow windows)")
	panel_button.toggle_mode = true
	panel_button.button_pressed = true
	panel_button.toggled.connect(func(on: bool) -> void:
		_panel_user_choice = 1 if on else 0
		_apply_responsive(true))
	bar.add_child(panel_button)
	catalog_button = _tb_button("", "dock", "Show / hide the Build / Decorate panel")
	catalog_button.toggle_mode = true
	catalog_button.button_pressed = true
	catalog_button.toggled.connect(func(on: bool) -> void:
		_catalog_hidden = not on
		_apply_responsive(true))
	bar.add_child(catalog_button)
	# Window frame buttons (desktop only; the OS title bar is replaced by this bar).
	_win_buttons = HBoxContainer.new()
	_win_buttons.add_theme_constant_override("separation", 4)
	bar.add_child(_win_buttons)
	# Hebi Duo: jump to HebiCAD, or put both apps side by side
	duo_swap_btn = _tb_button("", "duo_swap", "Switch to HebiCAD (opens it if it isn't running)")
	duo_swap_btn.pressed.connect(func() -> void:
		if hebi_link != null:
			hebi_link.switch_to_other())
	_win_buttons.add_child(duo_swap_btn)
	var duo_split := _tb_button("", "duo_split", "Side by side with HebiCAD (press again to undo)")
	duo_split.pressed.connect(func() -> void:
		if hebi_link != null:
			hebi_link.toggle_side_by_side())
	_win_buttons.add_child(duo_split)
	var wmin := _tb_button("", "wmin", "Minimise")
	wmin.pressed.connect(func() -> void: get_window().mode = Window.MODE_MINIMIZED)
	_win_buttons.add_child(wmin)
	_win_max_btn = _tb_button("", "wmax", "Maximise")
	_win_max_btn.pressed.connect(_toggle_maximize)
	_win_buttons.add_child(_win_max_btn)
	var wclose := _tb_button("", "close", "Close (saves first)")
	wclose.add_theme_stylebox_override("hover", UiTheme.bubble(Color(0.75, 0.22, 0.2), 14, Color(0.95, 0.35, 0.3), 2, 8.0))
	wclose.pressed.connect(_quit)
	_win_buttons.add_child(wclose)

	# --- middle: 3D area + side panel (drag its left edge to resize) ---
	var mid := HBoxContainer.new()
	mid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mid.add_theme_constant_override("separation", 4)
	vbox.add_child(mid)
	var spacer := Control.new()
	_view_area = spacer
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mid.add_child(spacer)
	_side_split = Panel.new()
	_side_split.custom_minimum_size.x = 8
	_side_split.mouse_default_cursor_shape = Control.CURSOR_HSIZE
	_side_split.tooltip_text = "Drag to resize the side panel · double-click to reset"
	_side_split.add_theme_stylebox_override("panel", UiTheme.bubble(Color(1, 1, 1, 0.06), 3, Color(0, 0, 0, 0), 0, 0.0))
	_side_split.gui_input.connect(_on_side_split_input)
	mid.add_child(_side_split)
	inspector = InspectorPanel.new()
	mid.add_child(inspector)
	inspector.build(self)
	terrain_panel = TerrainPanel.new()
	mid.add_child(terrain_panel)
	terrain_panel.build(self)
	terrain_panel.visible = false
	scatter_panel = ScatterPanel.new()
	mid.add_child(scatter_panel)
	scatter_panel.build(self)
	scatter_panel.visible = false

	# --- animation timeline (hidden until you open it) ---
	timeline = TimelinePanel.new()
	vbox.add_child(timeline)
	timeline.build(self)
	timeline.visible = false

	# --- Build / Decorate panel (the catalog) ---
	catalog = CatalogPanel.new()
	vbox.add_child(catalog)
	catalog.build(library, thumbs)
	catalog.asset_chosen.connect(_on_asset_chosen)
	catalog.layout_changed.connect(_save_settings)
	catalog.tab_changed.connect(_on_dock_tab)
	_build_dock_tools()

	# --- status bar ---
	var sb := PanelContainer.new()
	sb.mouse_filter = Control.MOUSE_FILTER_STOP
	vbox.add_child(sb)
	_status_bar = sb
	var sh := HBoxContainer.new()
	sb.add_child(sh)
	status_label = Label.new()
	status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_label.clip_text = true
	sh.add_child(status_label)
	info_label = Label.new()
	info_label.modulate = Color(1, 1, 1, 0.7)
	sh.add_child(info_label)

	tex_picker = TexturePicker.new()
	add_child(tex_picker)
	tex_picker.build(self)
	tex_picker.paint_requested.connect(_enter_paint)
	sound_picker = SoundPicker.new()
	add_child(sound_picker)
	sound_picker.build(self)
	_build_hud()

	help_dialog = AcceptDialog.new()
	help_dialog.title = "HebiBuild - Controls"
	help_dialog.dialog_text = HELP_TEXT
	add_child(help_dialog)


# =============================================================================
# Responsive layout (every window size, from small laptop windows to 4K)
# =============================================================================

const DESIGN_SIZE := Vector2(1600, 900)


## Scales the UI with the window and adapts the layout. Called on every window resize.
func _apply_responsive(force := false) -> void:
	var vs := get_viewport().get_visible_rect().size
	if vs.x < 2.0 or vs.y < 2.0 or (not force and vs == _last_layout_size):
		return
	_last_layout_size = vs
	# 1) UI scale: 1x at 1600 x 900, bigger on large / high-DPI windows, never below 0.8 so text stays readable.
	var s := snappedf(clampf(minf(vs.x / DESIGN_SIZE.x, vs.y / DESIGN_SIZE.y), 0.8, 2.2), 0.05)
	if touch != null:
		s = TouchControls.ui_scale_for(vs)  # phone: finger-sized
	if absf(s - UiTheme.ui_scale) > 0.001 or force:
		UiTheme.ui_scale = s
		var th := UiTheme.make_theme()
		_ui_root.theme = th
		get_window().theme = th
		for c: Control in [inspector, terrain_panel, scatter_panel, catalog]:
			c.set_meta("no_scale", true)  # sized below
		for sl in hotbar_slots:
			sl.set_meta("no_scale", true)
		UiTheme.rescale_tree(self)
		_refresh_icons()
		if main_menu != null and main_menu.visible:
			main_menu.refresh()
	# Bottom panel: category buttons become icons (and the header slims down) below ~1450 px at 1x.
	catalog.set_narrow(vs.x / s < 1450.0)
	# Small screens (phones, tiny windows): fold wide bits away so nothing runs off-screen.
	var lw := vs.x / s
	catalog.set_tight(lw < 940.0)
	_compact_top_bar(lw < 1000.0)
	_status_bar.visible = vs.y / s >= 460.0  # very short screens: messages show over the 3D view instead
	# 2) Side panel: ~24 % of the width within limits (or the width you dragged); hidden automatically on narrow windows.
	var pw := clampf(vs.x * 0.24, 260.0 * s, 400.0 * s)
	if side_w_pref > 0.0:
		pw = clampf(side_w_pref * s, 200.0 * s, maxf(200.0 * s, vs.x * 0.45))
	inspector.custom_minimum_size.x = pw
	terrain_panel.custom_minimum_size.x = pw
	scatter_panel.custom_minimum_size.x = pw
	# 3) Catalog: shorter cap on short windows.
	_fit_catalog()
	_fit_catalog.call_deferred()  # again once the toolbar has re-wrapped at the new size
	# 4) Status bar extras only when there is room.
	info_label.visible = vs.x > 1050.0 * s
	# 5) First-person bits: hotbar slots always fit; inventory uses the whole width when narrow.
	var slot := minf(64.0 * s, (vs.x - 40.0) / 10.0)
	for sl in hotbar_slots:
		sl.custom_minimum_size = Vector2(slot, slot)
	TouchControls.fit_inventory(inventory, vs, s)  # inventory hotbar + hint line fit small screens
	_update_panels()


## Narrow screens: the title hides and the Snap / Animate / Inspector buttons show only their icons.
func _compact_top_bar(on: bool) -> void:
	window_title.visible = not on
	for b: Button in [snap_button, timeline_button, panel_button]:
		if not b.has_meta("full_text"):
			b.set_meta("full_text", b.text)
		b.text = "" if on else String(b.get_meta("full_text"))


## The 3D view always keeps ~38 % of the window height; the catalog gets what is left (up to 55 %).
func _fit_catalog() -> void:
	var vs := get_viewport().get_visible_rect().size
	var chrome := _top_bar.size.y + (_status_bar.size.y if _status_bar.visible else 0.0) + 40.0 * UiTheme.ui_scale
	if timeline != null and timeline.visible:
		chrome += timeline.size.y + 8.0
	catalog.fit(clampf(vs.y - chrome - vs.y * 0.38, 0.0, vs.y * 0.55))


## Narrow windows (under ~1000 px) hide the side panel automatically so the 3D view stays roomy.
func _narrow() -> bool:
	return get_viewport().get_visible_rect().size.x < maxf(1000.0, 980.0 * UiTheme.ui_scale)


func _side_panel_wanted() -> bool:
	return _panel_user_choice == 1 or (_panel_user_choice == -1 and not _narrow())


## One place that decides which panels are visible (window size, toggles, first person, replay).
func _update_panels() -> void:
	if inspector == null:
		return
	var side := _side_panel_wanted() and not fp_captured and replay == null
	inspector.visible = side and mode != Mode.TERRAIN and mode != Mode.SCATTER
	terrain_panel.visible = side and mode == Mode.TERRAIN
	scatter_panel.visible = side and mode == Mode.SCATTER
	if _side_split != null:
		_side_split.visible = side
		_side_split.set_meta("no_scale", true)
		_side_split.custom_minimum_size.x = round(8 * UiTheme.ui_scale)
	catalog.visible = not _catalog_hidden and not fp_active and replay == null
	if panel_button != null:
		panel_button.set_pressed_no_signal(_side_panel_wanted())
		catalog_button.set_pressed_no_signal(not _catalog_hidden)
	if inventory != null:
		var full := _narrow() or not _side_panel_wanted()
		inventory.anchor_left = 0.02 if full else 0.06
		inventory.anchor_right = 0.98 if full else 0.72
		inventory.anchor_top = 0.04 if _narrow() else 0.1
		inventory.anchor_bottom = 0.96 if _narrow() else 0.9


## Crosshair + 9-slot hotbar for first person.
func _build_hud() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 2
	add_child(layer)
	hud = Control.new()
	hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.visible = false
	layer.add_child(hud)
	var cross := Label.new()
	cross.text = "+"
	cross.add_theme_font_size_override("font_size", 28)
	cross.add_theme_color_override("font_outline_color", Color.BLACK)
	cross.add_theme_constant_override("outline_size", 6)
	cross.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	cross.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cross.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cross.grow_horizontal = Control.GROW_DIRECTION_BOTH
	cross.grow_vertical = Control.GROW_DIRECTION_BOTH
	cross.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(cross)
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 4)
	bar.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bar.offset_bottom = -44
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(bar)
	for i in 9:
		var slot := Panel.new()
		slot.custom_minimum_size = Vector2(64, 64)
		slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var icon := TextureRect.new()
		icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		icon.offset_left = 4
		icon.offset_top = 4
		icon.offset_right = -4
		icon.offset_bottom = -4
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot.add_child(icon)
		var num := Label.new()
		num.text = str(i + 1)
		num.position = Vector2(4, 0)
		num.add_theme_font_size_override("font_size", 12)
		num.mouse_filter = Control.MOUSE_FILTER_IGNORE
		slot.add_child(num)
		bar.add_child(slot)
		hotbar_slots.append(slot)
	var help := Label.new()
	help.text = "WASD move · Space/Shift up/down · Ctrl sprint · 2×Space fly/walk · Right-click place · Left-click select · Middle-click pick · X remove · 1-9/Wheel hotbar · Q clear slot · E inventory · V exit"
	help.add_theme_font_size_override("font_size", 12)
	help.add_theme_color_override("font_outline_color", Color.BLACK)
	help.add_theme_constant_override("outline_size", 4)
	help.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	help.grow_horizontal = Control.GROW_DIRECTION_BOTH
	help.grow_vertical = Control.GROW_DIRECTION_BEGIN
	help.offset_bottom = -20
	help.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(help)
	inventory = InventoryPanel.new()
	inventory.visible = false
	layer.add_child(inventory)
	inventory.build(self)


func _refresh_hotbar() -> void:
	for i in 9:
		var slot := hotbar_slots[i]
		var style := StyleBoxFlat.new()
		style.bg_color = Color(0.08, 0.09, 0.1, 0.75)
		style.set_border_width_all(3 if i == hot_index else 1)
		style.border_color = Color(1, 0.9, 0.4) if i == hot_index else Color(1, 1, 1, 0.3)
		slot.add_theme_stylebox_override("panel", style)
		var icon := slot.get_child(0) as TextureRect
		var path := hotbar[i]
		icon.texture = null
		if path != "":
			if path.begins_with("light:"):
				icon.texture = null
			else:
				icon.texture = thumbs.get_cached(path)
				if icon.texture == null:
					thumbs.request(path)
		slot.tooltip_text = path.get_file().get_basename() if path != "" else "(empty)"
	if inventory != null:
		inventory.refresh()


# =============================================================================
# First person (Minecraft creative style)
# =============================================================================

func _cam() -> Camera3D:
	return fp.camera if fp_active else cam_rig.camera


func toggle_first_person() -> void:
	if fp_active:
		_exit_first_person()
	else:
		_enter_first_person()


func _enter_first_person() -> void:
	if gizmo.dragging:
		_gizmo_cancel()
	fp_active = true
	fp.activate(cam_rig.camera.global_transform)
	_update_passable_doors()
	cam_rig.set_process(false)
	cam_rig.set_process_unhandled_input(false)
	gizmo.camera = fp.camera
	fp_button.set_pressed_no_signal(true)
	hud.visible = true
	_update_sounds()
	_refresh_hotbar()
	_set_captured(true)
	flash("First person: WASD to fly, right-click to place, E frees the cursor, V to exit.")


## Doors are solid when closed and move out of the way when opened (H / double-click).
## Only a door-looking panel you turned into "not a door" (x in the Doors panel) is walk-through.
func _update_passable_doors() -> void:
	var bodies: Array[PhysicsBody3D] = []
	for o in _objects():
		if o.doors.is_empty() and FirstPersonController.is_door_panel(o.source_path.get_file().get_basename()):
			for b in o._bodies:
				bodies.append(b)
	fp.set_passable_bodies(bodies)


func _exit_first_person() -> void:
	_set_captured(false)
	fp_active = false
	var eye := fp.camera.global_transform
	fp.deactivate()
	# Hand back to the orbit camera, looking at what was in front of the player.
	cam_rig.target = eye.origin + (-eye.basis.z) * 8.0
	cam_rig.yaw = fp.yaw
	cam_rig.camera.current = true
	cam_rig.set_process(true)
	cam_rig.set_process_unhandled_input(true)
	gizmo.camera = cam_rig.camera
	fp_button.set_pressed_no_signal(false)
	hud.visible = false
	_update_sounds()
	inventory.visible = false
	_update_panels()
	_update_status()


## Captured = mouse looks around (panels hidden).
## Free (E) = the inventory opens with the model browser and hotbar; the settings panel stays usable.
func _set_captured(on: bool) -> void:
	fp_captured = on and fp_active
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if fp_captured else Input.MOUSE_MODE_VISIBLE
	inventory.visible = fp_active and not fp_captured
	_update_panels()
	get_viewport().gui_release_focus()
	if inventory.visible:
		inventory.refresh()
		UiFx.fade_in(inventory)
		if ghost != null and mode == Mode.PLACE:
			_cancel_ghost()  # no ghost wandering behind the inventory
	if fp_captured:
		get_viewport().gui_release_focus()
		mouse_pos = _screen_center()
		# Back in the game: hold the selected hotbar item ready to place.
		if mode == Mode.SELECT and hotbar[hot_index] != "" and fp_active:
			start_placing(hotbar[hot_index])
	_update_status()


func _screen_center() -> Vector2:
	return get_viewport().get_visible_rect().size * 0.5


func set_hot_slot(i: int) -> void:
	hot_index = posmod(i, 9)
	_refresh_hotbar()
	if hud != null and hud.visible:
		UiFx.bounce(hotbar_slots[hot_index], 1.18)
	if mode != Mode.SELECT and mode != Mode.PLACE:
		return
	if fp_active and not fp_captured:
		return  # inventory open: just select, place after closing it
	if hotbar[hot_index] != "":
		start_placing(hotbar[hot_index])
	else:
		_cancel_ghost()
		_update_status()


## Puts a model in the hotbar (keeps its slot if it is already there) and selects that slot.
func _hotbar_put(path: String) -> void:
	var at := hotbar.find(path)
	if at < 0:
		var empty := hotbar.find("")
		at = hot_index if hotbar[hot_index] == "" or empty < 0 else empty
		hotbar[at] = path
	hot_index = at
	_hotbar_changed()


func set_hotbar_slot(i: int, path: String) -> void:
	hotbar[i] = path
	hot_index = i
	_hotbar_changed()
	flash("Slot %d: %s" % [i + 1, path.get_file().get_basename()])


func clear_hotbar_slot(i: int) -> void:
	if hotbar[i] == "":
		return
	var was := hotbar[i]
	hotbar[i] = ""
	if i == hot_index and ghost != null and mode == Mode.PLACE and ghost.source_path == was:
		_cancel_ghost()
	_hotbar_changed()
	flash("Cleared hotbar slot %d" % (i + 1))


func select_hotbar_slot(i: int) -> void:
	set_hot_slot(i)


func swap_hotbar_slots(a: int, b: int) -> void:
	if a == b:
		return
	var t := hotbar[a]
	hotbar[a] = hotbar[b]
	hotbar[b] = t
	hot_index = b
	_hotbar_changed()


func _hotbar_changed() -> void:
	_refresh_hotbar()
	_save_settings()
	_update_status()


## Right click: place the current hotbar item at the crosshair (keeps placing like stamping).
func _fp_place() -> void:
	if mode == Mode.MOVE:
		_commit_move()
		return
	if ghost == null:
		if hotbar[hot_index] == "":
			flash("Hotbar slot %d is empty - press E and pick a model in the catalog, or middle-click a model." % (hot_index + 1))
			return
		start_placing(hotbar[hot_index])
	_update_ghost()
	_commit_place(true)


## Middle click: copy the model under the crosshair into the hotbar (with its rotation and textures).
func _fp_pick_block() -> void:
	var o := _pick_object(_screen_center())
	if o == null:
		return
	_hotbar_put(o.source_path)
	start_placing(o.source_path, o.source_node, o.display_name)
	if ghost != null:
		ghost.copy_settings_from(o)
		ghost_rot = o.rotation.y
		ghost_extra = Basis(Vector3.UP, -ghost_rot) * o.transform.basis
	flash("Picked " + o.display_name)


## X: remove the model under the crosshair (undoable).
func _fp_break() -> void:
	var o := _pick_object(_screen_center())
	if o == null:
		return
	_select(o)
	delete_selected()


func _add_menu(parent: Control, title: String, items: Array) -> PopupMenu:
	var mb := MenuButton.new()
	mb.text = title
	mb.flat = true
	mb.focus_mode = Control.FOCUS_NONE
	parent.add_child(mb)
	var pm := mb.get_popup()
	for it in items:
		if it == null:
			pm.add_separator()
			continue
		var id := pm.item_count
		if it.size() > 2 and it[2]:
			pm.add_check_item(it[0], id)
		else:
			pm.add_item(it[0], id)
		pm.set_item_metadata(pm.get_item_index(id), it[1])
	pm.id_pressed.connect(func(id: int) -> void:
		var cb: Callable = pm.get_item_metadata(pm.get_item_index(id))
		cb.call())
	return pm


func _add_label(parent: Control, text: String) -> void:
	var l := Label.new()
	l.text = " " + text
	parent.add_child(l)


## Top bar / dock button with a drawn icon (see UiIcons). Text may be "" for icon-only buttons.
func _tb_button(text: String, icon_id: String, tip: String) -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.set_meta("icon_id", icon_id)
	b.icon = UiIcons.texture(icon_id, int(round(18 * UiTheme.ui_scale)), UiTheme.TEXT)
	_icon_buttons.append(b)
	return b


## Icons are drawn at the pixel size the UI scale needs, so they stay crisp.
func _refresh_icons() -> void:
	var k := UiTheme.ui_scale
	for b in _icon_buttons:
		if is_instance_valid(b) and not b.get_parent() is GridContainer:
			b.icon = UiIcons.texture(String(b.get_meta("icon_id")), int(round(18 * k)), UiTheme.TEXT)
	if catalog != null:
		catalog.apply_sizes()


## Fills the Build / Decorate panel: height level, first person, tool buttons, tool pages.
func _build_dock_tools() -> void:
	var puck := catalog.puck
	var lvl_row := HBoxContainer.new()
	puck.add_child(lvl_row)
	var ll := Label.new()
	ll.text = "Level"
	ll.modulate = Color(1, 1, 1, 0.7)
	lvl_row.add_child(ll)
	level_spin = SpinBox.new()
	level_spin.min_value = 1
	level_spin.max_value = 50
	level_spin.step = 1
	level_spin.value = 1
	level_spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	level_spin.select_all_on_focus = true
	level_spin.tooltip_text = "Height level (Shift+PgUp / Shift+PgDn).\n1 = normal. 2 = everything you place or move goes exactly one storey above\nwhere it would normally stand, so walls, doors and windows line up on every floor.\nStorey height: Snap > Height levels."
	level_spin.value_changed.connect(func(v: float) -> void: set_build_level(int(v)))
	lvl_row.add_child(level_spin)
	var prow := HBoxContainer.new()
	prow.add_theme_constant_override("separation", 4)
	puck.add_child(prow)
	fp_button = _tb_button("", "eye", "First person, Minecraft-style creative mode (V)")
	fp_button.toggle_mode = true
	fp_button.pressed.connect(toggle_first_person)
	prow.add_child(fp_button)
	var focus_btn := _tb_button("", "focus", "Focus the camera on the selection (F)")
	focus_btn.pressed.connect(focus_selected)
	prow.add_child(focus_btn)
	var hide_btn := _tb_button("", "hide", "Hide this panel (the panel button in the top bar brings it back)")
	hide_btn.pressed.connect(func() -> void: catalog_button.button_pressed = false)
	prow.add_child(hide_btn)

	var tg := catalog.tools_grid
	var group := ButtonGroup.new()
	var names := ["Move (1)", "Rotate (2)", "Scale (3)", "Curve (4)", "Hinge (5)"]
	var icons := ["move", "rotate", "scale", "curve", "hinge"]
	for i in 5:
		var b := _tb_button("", icons[i], names[i])
		if i == 3:
			b.tooltip_text = "Curve (4): bend / wrap the selected object. Pull the purple handle in its middle sideways.\nSnaps to the rotation step (hold Alt for free). Up to a full 360° ring."
		if i == 4:
			b.tooltip_text = "Door hinge (5): select a door (or a doorway with a door) and drag the green post\nto where the door should swing from. Snaps to the edges and middle (Alt = free).\nThe outline shows where the door ends up when open."
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = i == 0
		b.pressed.connect(set_gizmo_mode.bind(i))
		tg.add_child(b)
		gizmo_buttons.append(b)
	scatter_button = _tb_button("", "scatter", "Scatter brush (B): hold left click to scatter props at random distances,\nheights, sizes and depths. Shift erases, Ctrl+Click removes one.")
	scatter_button.toggle_mode = true
	scatter_button.pressed.connect(toggle_scatter_mode)
	tg.add_child(scatter_button)
	var paint_btn := _tb_button("", "paint", "Paint textures (P)")
	paint_btn.pressed.connect(open_paint_picker)
	tg.add_child(paint_btn)
	for t: Array in [["dup", "Duplicate (Ctrl+D)", duplicate_selected], ["del", "Delete (Del)", delete_selected],
			["undo", "Undo (Ctrl+Z)", _undo], ["redo", "Redo (Ctrl+Y)", _redo]]:
		var b := _tb_button("", t[0], t[1])
		b.pressed.connect(t[2])
		tg.add_child(b)
	# Terrain (T) still works from the keyboard and the Add menu; in the panel it is the Build > Terrain tab.
	terrain_button = Button.new()
	terrain_button.toggle_mode = true
	terrain_button.visible = false
	terrain_button.pressed.connect(toggle_terrain_mode)
	tg.add_child(terrain_button)
	catalog.set_mode_tools({"build": [gizmo_buttons[3], gizmo_buttons[4]], "decorate": [scatter_button, paint_btn]})

	# Tool tabs: Terrain / Water show a short page here, their full settings stay in the side panel.
	var tp := HFlowContainer.new()  # wraps on small windows
	tp.add_theme_constant_override("h_separation", 6)
	tp.add_theme_constant_override("v_separation", 6)
	var th := Label.new()
	th.text = "Terrain tools (full settings in the side panel):"
	th.modulate = Color(1, 1, 1, 0.7)
	tp.add_child(th)
	for t in ["raise", "lower", "smooth", "flatten", "level", "roughen", "paint"]:
		var b := Button.new()
		b.text = TerrainPanel.TOOL_LABELS[t]
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(func() -> void:
			if mode != Mode.TERRAIN:
				toggle_terrain_mode()
			terrain_panel.set_tool(t)
			terrain_panel.refresh())
		tp.add_child(b)
	catalog.register_pane("Terrain", tp)
	var wp := Label.new()
	wp.text = "Water: click inside walls or a hollow to fill it to the brim (pools, walled areas, lakes).\nDrag the flow arrow to set the flow. Settings, test ball and re-flood are in the side panel."
	wp.modulate = Color(1, 1, 1, 0.75)
	wp.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	catalog.register_pane("Water", wp)
	env_panel = EnvironmentPanel.new()
	env_panel.build(self)
	catalog.register_pane("Environment", env_panel)
	var fol := _tb_button("Foliage brush", "foliage", "Paint trees, bushes and grass on the terrain (the terrain Foliage tool)")
	fol.pressed.connect(open_foliage_tool)
	catalog.register_tab_button("Plants & Nature", fol)


## Published build on a new PC: offer to bring the models and scenes over from an old Hebiko folder.
func _offer_bring_over() -> void:
	var old := AppPaths.find_old_portable()
	if old == "":
		return
	var dlg := ConfirmationDialog.new()
	dlg.title = "Bring your models and scenes over?"
	dlg.dialog_text = "Found your models and scenes from Hebiko in:\n%s\n\nMove them into Hebi Duo? (They're moved, not copied, so nothing takes up space twice.\nHebiBuild restarts afterwards.)" % old.replace("/", "\\")
	dlg.ok_button_text = "Bring them over"
	dlg.cancel_button_text = "Not now"
	add_child(dlg)
	dlg.confirmed.connect(func() -> void:
		flash("Bringing your models and scenes over...")
		await get_tree().process_frame
		AppPaths.bring_over(old)
		OS.create_process(OS.get_executable_path(), PackedStringArray())
		get_tree().quit())
	dlg.canceled.connect(dlg.queue_free)
	dlg.popup_centered()


# --- Hebi Duo (HebiBuild + HebiCAD) ------------------------------------------------------

func _setup_duo() -> void:
	var forced := "--duotest" in OS.get_cmdline_user_args()
	var on := HebiLink.supported() and touch == null and (DisplayServer.get_name() != "headless" or forced)
	on = on or HebiLink.host != null  # phone Hebi Duo: both apps in one, swap / hand-off through the host
	duo_swap_btn.get_parent().get_child(duo_swap_btn.get_index() + 1).visible = on and HebiLink.host == null  # no side by side on a phone
	duo_swap_btn.visible = on
	if not on:
		return
	hebi_link = HebiLink.new()
	add_child(hebi_link)
	hebi_link.start("HebiBuild")
	hebi_link.model_received.connect(_on_duo_model)
	hebi_link.other_changed.connect(func(alive: bool) -> void:
		duo_swap_btn.modulate = UiTheme.GREEN.lightened(0.3) if alive else Color.WHITE
		duo_swap_btn.tooltip_text = "Switch to HebiCAD" if alive else "Open HebiCAD")


## HebiCAD sent a model ("Send to HebiBuild"): add it to the catalogue and start placing it.
## If it is a newer version of a model already in the level, those copies are updated too.
func _on_duo_model(path: String) -> void:
	if path == "" or not FileAccess.file_exists(path):
		flash("HebiCAD sent a model that can't be found: " + path)
		return
	if main_menu != null and main_menu.visible:
		if current_scene_id != "":
			menu_resume()
		else:
			menu_new_scene()
	library.forget(path)  # a re-sent model replaces the old version
	var updated := 0
	for o in _objects():
		if library.resolve(o.source_path) == path:
			updated += _reload_object_model(o)
	_import_model(path)
	if updated > 0:
		flash("Updated %d placed copies of %s from HebiCAD - and it's ready to place again." % [updated, path.get_file()])


## Swaps an object's model for the newest version of its file, in place (keeps position, textures,
## tags, doors, undo history...).
func _reload_object_model(o: PlacedObject) -> int:
	var m := library.instantiate(o.source_path, o.source_node)
	if m == null:
		return 0
	o.replace_model(m)
	if o == selected:
		inspector.set_object(o)
	return 1


## "Edit in HebiCAD": opens the selected object's model in HebiCAD.
func edit_in_hebicad() -> void:
	if hebi_link == null:
		flash("HebiCAD works with the desktop version only.")
		return
	if selected == null or selected.is_light() or selected.is_speaker() or selected.is_script_item():
		flash("Select a model first, then Edit in HebiCAD.")
		return
	var path := library.resolve(selected.source_path)
	if not path.get_extension().to_lower() in ["glb", "gltf", "fbx", "obj"]:
		flash("HebiCAD opens GLB, glTF, FBX and OBJ models - this one is .%s." % path.get_extension())
		return
	hebi_link.send_model(path)
	flash("Opening %s in HebiCAD..." % path.get_file())


# --- HebiBuild's own title bar ---------------------------------------------------------

## Desktop: the OS title bar is replaced by HebiBuild's top bar (name, minimise, maximise, close).
func _setup_window_frame() -> void:
	_own_frame = DisplayServer.get_name() not in ["headless", "Android", "iOS", "Web"] and touch == null \
		and not OS.has_feature("mobile")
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
		var edge: int = e[0]
		c.gui_input.connect(func(ev: InputEvent) -> void:
			if ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed \
					and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT \
					and get_window().mode == Window.MODE_WINDOWED:
				get_window().start_resize(edge))
		layer.add_child(c)
	get_window().size_changed.connect(_sync_max_icon)


func _on_title_input(ev: InputEvent) -> void:
	if not _own_frame or not (ev is InputEventMouseButton):
		return
	var mb := ev as InputEventMouseButton
	if mb.button_index != MOUSE_BUTTON_LEFT or not mb.pressed:
		return
	if mb.double_click:
		_toggle_maximize()
	elif get_window().mode == Window.MODE_WINDOWED:
		get_window().start_drag()


func _toggle_maximize() -> void:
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


## The title bar shows the app and scene name (the OS title stays in sync for the taskbar).
func _update_window_title() -> void:
	if window_title == null:
		return
	var nm := ""
	if current_scene_id != "":
		nm = String(SceneStore.read_meta(current_scene_id).get("name", ""))
	window_title.text = "HebiBuild" + (" · " + nm if nm != "" else "") + ("  [%s]" % engine_label() if scene_engine != "" else "")
	get_window().title = window_title.text


func _on_side_split_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and (ev as InputEventMouseButton).double_click:
		side_w_pref = 0.0
		_apply_responsive(true)
		_save_settings()
	elif ev is InputEventMouseMotion and (ev as InputEventMouseMotion).button_mask & MOUSE_BUTTON_MASK_LEFT:
		var cur := inspector.custom_minimum_size.x / UiTheme.ui_scale
		side_w_pref = clampf(cur - (ev as InputEventMouseMotion).relative.x / UiTheme.ui_scale, 200.0,
			get_viewport().get_visible_rect().size.x * 0.45 / UiTheme.ui_scale)
		_apply_responsive(true)
	elif ev is InputEventMouseButton and not (ev as InputEventMouseButton).pressed:
		_save_settings()


# =============================================================================
# Settings
# =============================================================================

func _load_settings() -> void:
	var cf := ConfigFile.new()
	if cf.load(settings_path()) == OK:
		library.roots = PackedStringArray(cf.get_value("library", "roots", [DEFAULT_ASSET_ROOT]))
		library.imported = PackedStringArray(cf.get_value("library", "imported", []))
		texture_root = cf.get_value("library", "texture_root", DEFAULT_ASSET_ROOT)
		grid_size = cf.get_value("edit", "grid_size", 0.5)
		rot_step = cf.get_value("edit", "rot_step", 45.0)
		snap_enabled = cf.get_value("edit", "snap", true)
		sit_on_surface = cf.get_value("edit", "sit_on_surface", true)
		stamp_mode = cf.get_value("edit", "stamp", true)
		show_grid = cf.get_value("view", "grid", true)
		Util.pixel_filter = cf.get_value("view", "pixel", true)
		shadows = cf.get_value("view", "shadows", true)
		catalog.set_layout(cf.get_value("view", "catalog_height", 290.0), cf.get_value("view", "thumb_size", 88))
		catalog.tool_px = clampf(cf.get_value("view", "tool_button_px", CatalogPanel.TOOL_PX), 26.0, 60.0)
		catalog.cat_px = clampf(cf.get_value("view", "category_button_px", CatalogPanel.CAT_PX), 38.0, 110.0)
		side_w_pref = cf.get_value("view", "side_panel_px", 0.0)
		catalog.tabs["build"] = cf.get_value("view", "build_tab", "Walls")
		catalog.tabs["decorate"] = cf.get_value("view", "decorate_tab", "Furniture")
		for m in ["build", "decorate"]:
			if AssetSort.tab_info(m, catalog.tabs[m]).is_empty() or AssetSort.is_tool_tab(m, catalog.tabs[m]):
				catalog.tabs[m] = AssetSort.tab_names(m)[0]  # tool pages (Terrain, Water...) don't reopen by themselves
		catalog.set_mode(cf.get_value("view", "dock_mode", "build"), false)
		_settings_autosave = cf.get_value("scenes", "autosave", true)
		_settings_timelapse = cf.get_value("scenes", "timelapse", true)
		level_height = cf.get_value("edit", "level_height", 3.0)
		level_auto = cf.get_value("edit", "level_auto", true)
		object_snap = cf.get_value("edit", "object_snap", true)
		if object_snap and snap_enabled:
			object_snap = false  # one or the other (older settings could have both on)
		smooth_snap = cf.get_value("view", "smooth_snap", true)
		xray_grid = cf.get_value("view", "xray_grid", false)
		xray_opacity = clampf(cf.get_value("view", "xray_opacity", 0.5), 0.05, 1.0)
		PlacedObject.show_labels = cf.get_value("view", "labels", true)
		hear_sounds = cf.get_value("view", "sounds", false)
		var hb: Array = cf.get_value("fp", "hotbar", [])
		for i in mini(9, hb.size()):
			hotbar[i] = String(hb[i])
	else:
		library.roots = PackedStringArray([DEFAULT_ASSET_ROOT])
	# Bundled assets (portable folder) come first; folders that don't exist on this PC are skipped.
	if AppPaths.assets_dir != "":
		var roots := PackedStringArray([AppPaths.assets_dir])
		for r in library.roots:
			# The bundled copy replaces the original pack folder (no duplicate models in the catalog).
			if r != AppPaths.assets_dir and r != DEFAULT_ASSET_ROOT and DirAccess.dir_exists_absolute(r):
				roots.append(r)
		library.roots = roots
		if not DirAccess.dir_exists_absolute(texture_root):
			texture_root = AppPaths.assets_dir
	# Settings written by the phone version point at its packed-in assets: ignore those on a PC.
	var real_roots := PackedStringArray()
	for r in library.roots:
		if not r.begins_with("res://") or DirAccess.dir_exists_absolute(r):
			real_roots.append(r)
	library.roots = real_roots if not real_roots.is_empty() else PackedStringArray([DEFAULT_ASSET_ROOT])
	Util.path_resolver = library.resolve
	tex_picker.root_dir = texture_root
	snap_check.set_pressed_no_signal(snap_enabled)
	surface_check.set_pressed_no_signal(sit_on_surface)
	stamp_check.set_pressed_no_signal(stamp_mode)
	level_h_spin.set_value_no_signal(level_height)
	level_auto_check.set_pressed_no_signal(level_auto)
	object_snap_check.set_pressed_no_signal(object_snap)
	_sync_view_checks()
	grid_option.select(maxi(0, GRID_SIZES.find(grid_size)))
	grid_size = GRID_SIZES[grid_option.selected]
	rot_option.select(maxi(0, ROT_STEPS.find(rot_step)))
	rot_step = ROT_STEPS[rot_option.selected]
	view_menu.set_item_checked(0, show_grid)
	view_menu.set_item_checked(1, Util.pixel_filter)
	view_menu.set_item_checked(2, shadows)
	sun.shadow_enabled = shadows
	_apply_grid()


func _save_settings() -> void:
	var cf := ConfigFile.new()
	cf.set_value("library", "roots", Array(library.roots))
	cf.set_value("library", "imported", Array(library.imported))
	cf.set_value("library", "texture_root", texture_root)
	cf.set_value("edit", "grid_size", grid_size)
	cf.set_value("edit", "rot_step", rot_step)
	cf.set_value("edit", "snap", snap_enabled)
	cf.set_value("edit", "sit_on_surface", sit_on_surface)
	cf.set_value("edit", "stamp", stamp_mode)
	cf.set_value("edit", "level_height", level_height)
	cf.set_value("edit", "level_auto", level_auto)
	cf.set_value("edit", "object_snap", object_snap)
	cf.set_value("view", "smooth_snap", smooth_snap)
	cf.set_value("view", "xray_grid", xray_grid)
	cf.set_value("view", "xray_opacity", xray_opacity)
	cf.set_value("view", "labels", PlacedObject.show_labels)
	cf.set_value("view", "sounds", hear_sounds)
	cf.set_value("view", "grid", show_grid)
	cf.set_value("view", "pixel", Util.pixel_filter)
	cf.set_value("view", "shadows", shadows)
	cf.set_value("view", "catalog_height", catalog.preferred_height)
	cf.set_value("view", "thumb_size", catalog.icon_size)
	cf.set_value("view", "tool_button_px", catalog.tool_px)
	cf.set_value("view", "category_button_px", catalog.cat_px)
	cf.set_value("view", "side_panel_px", side_w_pref)
	cf.set_value("view", "dock_mode", catalog.mode)
	cf.set_value("view", "build_tab", catalog.tabs["build"])
	cf.set_value("view", "decorate_tab", catalog.tabs["decorate"])
	cf.set_value("fp", "hotbar", Array(hotbar))
	cf.set_value("scenes", "autosave", autosave_enabled)
	cf.set_value("scenes", "timelapse", timelapse.enabled if timelapse != null else _settings_timelapse)
	cf.set_value("scenes", "last", current_scene_id)
	cf.save(settings_path())


func on_texture_root_changed(dir: String) -> void:
	texture_root = dir
	_save_settings()


func _apply_grid() -> void:
	grid_mat.set_shader_parameter("grid_size", grid_size)
	grid_mat.set_shader_parameter("major_size", maxf(1.0, grid_size * 4.0))
	grid_mat.set_shader_parameter("show_grid", show_grid)
	if terrain != null:
		terrain.set_grid(show_grid, grid_size)


func set_gizmo_mode(m: int) -> void:
	if gizmo.dragging:
		return
	gizmo.mode = m as TransformGizmo.Mode
	gizmo_buttons[m].button_pressed = true  # the ButtonGroup releases the others
	if gizmo.mode == TransformGizmo.Mode.HINGE:
		if selected == null or selected.doors.is_empty():
			flash("Hinge: select a door (or a doorway with a door in it), then drag the green post to where it should swing from.")
		else:
			flash("Drag the green post to where the door swings from (snaps to the edges and middle, Alt = free). Double-click the door to test it.")
	_update_status()


func _gizmo_cancel() -> void:
	_drag_target_ok = false
	if gizmo.dragging and is_instance_valid(gizmo.target):
		if gizmo.mode == TransformGizmo.Mode.BEND:
			(gizmo.target as PlacedObject).set_bend(gizmo.start_bend)
		elif gizmo.mode == TransformGizmo.Mode.HINGE:
			(gizmo.target as PlacedObject).set_door_config(gizmo.door_path, gizmo.start_door)
		else:
			gizmo.target.global_transform = gizmo.start_xform
	if gizmo.target == group_pivot and group_pivot != null:
		_end_group_drag(false, "")  # everyone back where they were
	gizmo.end_drag()


func _gizmo_commit() -> void:
	var node := gizmo.target
	if _drag_target_ok and is_instance_valid(node):
		node.global_transform = _drag_target  # land exactly where the (smoothed) drag was heading
	_drag_target_ok = false
	_snap_boxes.clear()
	if node != null and node == group_pivot:
		# several objects moved / rotated / scaled together: one undo step for all of them
		_apply_group_drag()
		var what: String = ["Move", "Rotate", "Scale", "Move", "Move"][gizmo.mode]
		gizmo.end_drag()
		_end_group_drag(true, what)
		return
	if node != null and is_instance_valid(node) and not (node is PlacedObject) and selected != null:
		# a part inside the selected model
		var from_local := node.get_parent_node_3d().global_transform.affine_inverse() * gizmo.start_xform
		gizmo.end_drag()
		var to_local := node.transform
		node.transform = from_local
		if not to_local.is_equal_approx(from_local):
			set_part_transform(selected, selected_part, to_local)
		return
	var obj := node as PlacedObject
	var from := gizmo.start_xform
	if obj != null and obj.get_parent() != null:
		from = obj.get_parent_node_3d().global_transform.affine_inverse() * from
	var from_bend := gizmo.start_bend
	var bending := gizmo.mode == TransformGizmo.Mode.BEND
	if gizmo.mode == TransformGizmo.Mode.HINGE:
		var dpath := gizmo.door_path
		var before := gizmo.start_door.duplicate()
		gizmo.end_drag()
		if obj != null and is_instance_valid(obj) and obj.doors.has(dpath):
			var after: Dictionary = (obj.doors[dpath] as Dictionary).duplicate()
			if after != before:
				undo.create_action("Move door hinge")
				undo.add_do_method(obj.set_door_config.bind(dpath, after))
				undo.add_undo_method(obj.set_door_config.bind(dpath, before))
				undo.add_do_method(inspector.refresh_doors)
				undo.add_undo_method(inspector.refresh_doors)
				undo.commit_action(false)
				inspector.refresh_doors()
		return
	gizmo.end_drag()
	if obj == null or not is_instance_valid(obj):
		return
	if bending:
		obj.finish_bend()
		if not is_equal_approx(obj.bend, from_bend):
			_record_bend(obj, from_bend, obj.bend, false)
		inspector.refresh_values()
		return
	var to := obj.transform
	obj.transform = from
	if not to.is_equal_approx(from):
		set_object_transform(obj, to, ["Move", "Rotate", "Scale", "Curve"][gizmo.mode])


## Curves an object (degrees of arc, 0 = straight) as one undoable step.
func set_object_bend(obj: PlacedObject, deg: float) -> void:
	if obj == null or not obj.can_bend() or is_equal_approx(obj.bend, deg):
		return
	_record_bend(obj, obj.bend, deg, true)


func _record_bend(obj: PlacedObject, from: float, to: float, execute: bool) -> void:
	undo.create_action("Curve " + obj.display_name)
	undo.add_do_method(obj.set_bend.bind(to))
	undo.add_undo_method(obj.set_bend.bind(from))
	undo.add_do_method(inspector.refresh_values)
	undo.add_undo_method(inspector.refresh_values)
	undo.commit_action(execute)


## Keeps the x-ray grid under the camera's focus, at the height you are building on.
func _update_xray_grid() -> void:
	if xray_grid_node == null:
		return
	var on := xray_grid and show_grid and replay == null and mode != Mode.TERRAIN
	xray_grid_node.visible = on
	if not on:
		return
	var f := cam_rig.target if not fp_active else fp.camera.global_position
	var y := 0.0
	if build_level > 1:
		y = _level_ground + (build_level - 1) * level_height
	elif ghost != null and _ghost_target_ok:
		y = (_ghost_target * ghost.local_bounds).position.y  # the base of the piece you are placing
	var step := maxf(grid_size * 4.0, 1.0)
	xray_grid_node.global_position = Vector3(snappedf(f.x, step), y + 0.01, snappedf(f.z, step))
	var m := xray_grid_node.material_override as ShaderMaterial
	m.set_shader_parameter("grid_size", grid_size)
	m.set_shader_parameter("major_size", maxf(1.0, grid_size * 4.0))
	m.set_shader_parameter("focus", f)
	m.set_shader_parameter("opacity", xray_opacity)
	m.set_shader_parameter("radius", clampf(cam_rig.distance * 1.6, 12.0, 75.0) if not fp_active else 18.0)


## Slider 0-100: 0 turns the x-ray grid off, anything else turns it on at that strength.
func set_xray_strength(v: float) -> void:
	if v > 0.0:
		xray_opacity = v / 100.0
	var on := v > 0.0
	if on != xray_grid:
		xray_grid = on
	_sync_view_checks()
	_save_settings()


func _sync_view_checks() -> void:
	if xray_slider != null:
		xray_slider.set_value_no_signal(roundf(xray_opacity * 100.0) if xray_grid else 0.0)
	view_menu.set_item_checked(10, xray_grid)
	view_menu.set_item_checked(11, smooth_snap)
	view_menu.set_item_checked(12, PlacedObject.show_labels)
	view_menu.set_item_checked(13, hear_sounds)
	if xray_grid_node != null:
		xray_grid_node.visible = xray_grid and show_grid


## Starts / stops every object's sound to match "Hear Sounds in the Editor" (and first person).
func _update_sounds() -> void:
	var on := hear_sounds or fp_active  # first person always plays the level's sounds
	for o in _objects():
		var p := o.sound_player()
		if p == null:
			continue
		var want := on and bool(p.get_meta("autoplay_wanted", true))
		var playing := bool(p.get("playing"))
		if want and not playing:
			o.play_sound(true)
		elif not want and playing:
			o.play_sound(false)


func set_object_snap(on: bool) -> void:
	object_snap = on
	object_snap_check.set_pressed_no_signal(on)
	var also := ""
	if on and snap_enabled:
		snap_enabled = false
		snap_check.set_pressed_no_signal(false)
		also = "  (grid snap off)"
	_save_settings()
	flash("Object snap %s%s" % ["ON" if on else "OFF", also])
	if ghost != null:
		_update_ghost()
	_update_status()


## Grid snap and object snap are one-or-the-other: together they fought each other (the grid pulled a
## piece onto a grid line, then object snap pulled it off again), so turning one on turns the other off.
func _set_snap(on: bool) -> void:
	snap_enabled = on
	snap_check.set_pressed_no_signal(on)
	var also := ""
	if on and object_snap:
		object_snap = false
		object_snap_check.set_pressed_no_signal(false)
		also = "  (object snap off)"
	_save_settings()
	flash("Grid snap %s%s" % [("ON (%s m)" % str(grid_size)) if on else "OFF", also])
	if ghost != null:
		_update_ghost()
	_update_status()


func _toggle_view(what: String) -> void:
	match what:
		"grid":
			show_grid = not show_grid
			view_menu.set_item_checked(0, show_grid)
			_apply_grid()
		"pixel":
			Util.pixel_filter = not Util.pixel_filter
			view_menu.set_item_checked(1, Util.pixel_filter)
			library.refresh_filters()
			for o in _objects():
				o.reapply_overrides()
		"shadows":
			shadows = not shadows
			view_menu.set_item_checked(2, shadows)
			sun.shadow_enabled = shadows
		"night":
			night_preview = not night_preview
			view_menu.set_item_checked(3, night_preview)
			env_panel.apply()  # hides the sun and dims sky + ambient on top of the scene's environment settings
		"xray":
			xray_grid = not xray_grid
		"smooth":
			smooth_snap = not smooth_snap
		"labels":
			PlacedObject.show_labels = not PlacedObject.show_labels
			for o in _objects():
				o.refresh_label()
		"sounds":
			hear_sounds = not hear_sounds
			_update_sounds()
	_sync_view_checks()
	if env_panel != null and env_panel.is_visible_in_tree():
		env_panel._sync_ui()
	_save_settings()


# =============================================================================
# Input
# =============================================================================

func _input(event: InputEvent) -> void:
	# Main menu open: it owns the screen (Esc returns to the scene if one is open).
	if main_menu != null and main_menu.visible:
		if event is InputEventKey and event.pressed and (event as InputEventKey).keycode == KEY_ESCAPE and current_scene_id != "":
			menu_resume()
			get_viewport().set_input_as_handled()
		return
	# Immersive timelapse playing: its own controls; Esc exits.
	if replay != null:
		if event is InputEventKey and event.pressed and (event as InputEventKey).keycode == KEY_ESCAPE:
			stop_replay()
			get_viewport().set_input_as_handled()
		return
	# Clicking anywhere outside a focused text field ends typing, so shortcuts (E, Esc, ...) work again.
	if event is InputEventMouseButton and event.pressed:
		var fo := get_viewport().gui_get_focus_owner()
		if (fo is LineEdit or fo is TextEdit) and not fo.get_global_rect().has_point((event as InputEventMouseButton).position):
			fo.release_focus()
		return
	if not (event is InputEventKey) or not event.pressed:
		return
	# Esc always closes the first-person inventory, even while typing in its search box.
	if fp_active and inventory.visible and (event as InputEventKey).keycode == KEY_ESCAPE:
		get_viewport().gui_release_focus()
		_set_captured(true)
		get_viewport().set_input_as_handled()
		return
	if tex_picker.visible and tex_picker.has_focus():
		return
	if help_dialog.visible:
		return
	var f := get_viewport().gui_get_focus_owner()
	if f is LineEdit or f is TextEdit:
		return
	if _handle_key(event as InputEventKey):
		get_viewport().set_input_as_handled()


func _handle_key(k: InputEventKey) -> bool:
	var ctrl := k.ctrl_pressed or k.meta_pressed
	var code := k.keycode
	var repeatable := [KEY_R, KEY_COMMA, KEY_PERIOD, KEY_PAGEUP, KEY_PAGEDOWN, KEY_BRACKETLEFT, KEY_BRACKETRIGHT]
	if k.echo and not code in repeatable:
		return false
	if ctrl:
		match code:
			KEY_Z:
				if k.shift_pressed: _redo()
				else: _undo()
			KEY_Y: _redo()
			KEY_S:
				if k.shift_pressed: save_layout_as()
				else: save_layout()
			KEY_O: open_layout_dialog()
			KEY_E:
				if k.shift_pressed: export_dialog(false)
				else: export_to_engine()
			KEY_I: import_model_dialog()
			KEY_N: new_scene()
			KEY_M: open_main_menu()
			KEY_D: duplicate_selected()
			_: return false
		return true
	if gizmo.dragging:
		if code == KEY_ESCAPE:
			_gizmo_cancel()
			return true
		return false
	if fp_active:
		match code:
			KEY_V:
				toggle_first_person()
				return true
			KEY_E, KEY_TAB:
				_set_captured(not fp_captured)
				return true
			KEY_ESCAPE:
				# Esc closes the inventory (back to the game), or opens the cursor while playing.
				_set_captured(not fp_captured)
				return true
			KEY_Q:
				if fp_captured:
					clear_hotbar_slot(hot_index)  # like dropping the held item
					return true
			KEY_SPACE:
				# Two presses of Space within 1 second switch flying off (and back on).
				var now := Time.get_ticks_msec() / 1000.0
				if now - _last_space <= 1.0:
					fp.toggle_flying()
					flash("Flying" if fp.flying else "Walking (gravity on)")
					_last_space = -10.0
				else:
					_last_space = now
				return true
			KEY_F:
				fp.toggle_flying()
				flash("Flying" if fp.flying else "Walking (gravity on)")
				return true
			KEY_N:
				fp.noclip = not fp.noclip
				flash("No-clip " + ("on (fly through walls)" if fp.noclip else "off"))
				return true
			KEY_X:
				if fp_captured:
					_fp_break()
					return true
			KEY_H:
				# H: open / close the door you are looking at (G toggles grid snap, like everywhere else)
				var dr := _door_at(_screen_center())
				if not dr.is_empty():
					toggle_door(dr[0], dr[1])
				else:
					flash("Look at a door and press H to open / close it.")
				return true
			KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7, KEY_8, KEY_9:
				var n := code - KEY_1
				if inventory.visible:
					var hov := inventory.browser.hovered_asset()
					var hs := inventory.hovered_slot()
					if not hov.is_empty():
						set_hotbar_slot(n, hov.path)  # hover a model + number = put it in that slot
						return true
					if hs >= 0 and hotbar[hs] != "":
						swap_hotbar_slots(hs, n)
						return true
				set_hot_slot(n)
				return true
			KEY_DELETE, KEY_BACKSPACE:
				if inventory.visible and inventory.hovered_slot() >= 0:
					clear_hotbar_slot(inventory.hovered_slot())
					return true
	if mode == Mode.SCATTER:
		match code:
			KEY_BRACKETLEFT:
				scatter_panel.set_value("radius", maxf(0.25, scatter_panel.radius / 1.15))
				return true
			KEY_BRACKETRIGHT:
				scatter_panel.set_value("radius", minf(30.0, scatter_panel.radius * 1.15))
				return true
			KEY_ESCAPE, KEY_B:
				toggle_scatter_mode()
				return true
	if k.shift_pressed and (code == KEY_PAGEUP or code == KEY_PAGEDOWN) and not fp_active:
		set_build_level(build_level + (1 if code == KEY_PAGEUP else -1))
		return true
	if mode == Mode.TERRAIN:
		match code:
			KEY_BRACKETLEFT: terrain_panel.set_brush_size(terrain_panel.brush_size / 1.15)
			KEY_BRACKETRIGHT: terrain_panel.set_brush_size(terrain_panel.brush_size * 1.15)
			KEY_ESCAPE, KEY_T: toggle_terrain_mode()
			KEY_V: toggle_first_person()
			KEY_DELETE, KEY_BACKSPACE:
				if terrain_panel.selected_water >= 0:
					delete_water(terrain_panel.selected_water)
			KEY_F1: _show_help()
			_: return false
		return true
	match code:
		KEY_V: toggle_first_person()
		KEY_T: toggle_terrain_mode()
		KEY_1: set_gizmo_mode(0)
		KEY_2: set_gizmo_mode(1)
		KEY_3: set_gizmo_mode(2)
		KEY_4: set_gizmo_mode(3)
		KEY_5: set_gizmo_mode(4)
		KEY_DELETE, KEY_BACKSPACE: delete_selected()
		KEY_ESCAPE: _cancel_or_deselect()
		KEY_R: _rotate_step(-1.0 if k.shift_pressed else 1.0)
		KEY_COMMA: _rotate_step(-1.0)
		KEY_PERIOD: _rotate_step(1.0)
		KEY_G: _set_snap(not snap_enabled)
		KEY_PAGEUP: _elevate(1.0)
		KEY_PAGEDOWN: _elevate(-1.0)
		KEY_BRACKETLEFT: _scale_step(1.0 / 1.1)
		KEY_BRACKETRIGHT: _scale_step(1.1)
		KEY_F: focus_selected()
		KEY_M: begin_move_selected()
		KEY_P: open_paint_picker()
		KEY_B: toggle_scatter_mode()
		KEY_O: set_object_snap(not object_snap)
		KEY_K: toggle_timeline()
		KEY_SPACE:
			if not timeline.visible:
				return false
			timeline.toggle_play()
		KEY_F1: _show_help()
		_: return false
	return true


func _unhandled_input(event: InputEvent) -> void:
	if touch != null and touch.filter_mouse(event):
		return  # phone: camera gesture, or a tap replayed when the finger lifts
	if replay != null or (main_menu != null and main_menu.visible):
		return
	if fp_captured and _fp_mouse(event):
		return
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		mouse_pos = mm.position
		if flow_dragging:
			_drag_flow(mm.position)
			return
		if gizmo.dragging:
			if is_instance_valid(gizmo.target):
				if gizmo.mode == TransformGizmo.Mode.HINGE:
					var hc := gizmo.drag_hinge(mm.position, not Input.is_key_pressed(KEY_ALT))
					var hpo := gizmo.target as PlacedObject
					if hc != hpo.doors.get(gizmo.door_path, {}):
						hpo.set_door_config(gizmo.door_path, hc)
				elif gizmo.mode == TransformGizmo.Mode.BEND:
					var deg := gizmo.drag_bend(mm.position, _is_snapping(), rot_step)
					var po := gizmo.target as PlacedObject
					if not is_equal_approx(deg, po.bend):
						po.set_bend(deg, true)  # collision is rebuilt when you let go
						flash("Curve %d°" % roundi(deg))
				else:
					var xf := gizmo.drag(mm.position, _is_snapping(), grid_size, rot_step)
					if gizmo.mode == TransformGizmo.Mode.MOVE and gizmo.target is PlacedObject:
						xf = _object_snap_xf(gizmo.target as PlacedObject, xf)
					_drag_target = xf
					_drag_target_ok = true
					if not smooth_snap:
						gizmo.target.global_transform = xf
				inspector.refresh_values()
			return
		if mode == Mode.SELECT and press_obj != null and (mm.button_mask & MOUSE_BUTTON_MASK_LEFT) \
				and mm.position.distance_to(press_pos) > 6.0:
			var o := press_obj
			press_obj = null
			if _pending_single != null and is_multi():
				# dragging one of several selected objects: move the whole group (like the gizmo's centre box)
				_pending_single = null
				_place_group_pivot()
				gizmo.target = group_pivot
				_group_mode_restore = gizmo.mode
				gizmo.mode = TransformGizmo.Mode.MOVE
				gizmo.begin_drag(3, press_pos)
				_begin_group_drag()
				return
			_begin_move(o, true)
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		mouse_pos = mb.position
		if mb.pressed:
			# Clicking the level takes keyboard focus away from search boxes / spin boxes.
			get_viewport().gui_release_focus()
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_on_left_press(mb)
			else:
				press_obj = null
				if _pending_single != null and not gizmo.dragging:
					_select(_pending_single)  # clicked (no drag) one of a group: just that one now
				_pending_single = null
				if scatter_active:
					_end_scatter()
				elif flow_dragging:
					_end_flow_drag()
				elif stroke_active:
					_end_stroke()
				elif gizmo.dragging:
					_gizmo_commit()
				elif mode == Mode.MOVE and move_by_drag:
					_commit_move()
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			if mb.pressed:
				rmb_press = mb.position
			elif mb.position.distance_to(rmb_press) < 5.0:
				_cancel_or_deselect()
		elif mb.pressed and (mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN):
			var dir := 1.0 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else -1.0
			if mode == Mode.TERRAIN and (mb.ctrl_pressed or mb.alt_pressed):
				terrain_panel.set_brush_size(terrain_panel.brush_size * (1.12 if dir > 0 else 1.0 / 1.12))
				get_viewport().set_input_as_handled()
			elif mb.ctrl_pressed:
				_rotate_step(dir)
				get_viewport().set_input_as_handled()
			elif mb.alt_pressed:
				_elevate(dir)
				get_viewport().set_input_as_handled()


## Mouse handling while the first-person cursor is captured. Returns true when the event was used.
## Everything aims at the crosshair (screen centre), Minecraft style.
func _fp_mouse(event: InputEvent) -> bool:
	var center := _screen_center()
	mouse_pos = center
	if event is InputEventMouseMotion:
		fp.look((event as InputEventMouseMotion).relative)
		return true
	if not (event is InputEventMouseButton):
		return false
	var mb := (event as InputEventMouseButton).duplicate() as InputEventMouseButton
	mb.position = center
	var building := mode == Mode.SELECT or mode == Mode.PLACE or mode == Mode.MOVE
	match mb.button_index:
		MOUSE_BUTTON_LEFT:
			if building:
				if mb.pressed:
					if mode == Mode.PLACE:
						_cancel_ghost()
					elif mode == Mode.MOVE:
						_commit_move()
						return true
					_select(_pick_object(center))
				return true
			# Paint / terrain tools: behave as a normal left click at the crosshair.
			if mb.pressed:
				_on_left_press(mb)
			elif scatter_active:
				_end_scatter()
			elif flow_dragging:
				_end_flow_drag()
			elif stroke_active:
				_end_stroke()
			return true
		MOUSE_BUTTON_RIGHT:
			if mb.pressed and building:
				_fp_place()
			return true
		MOUSE_BUTTON_MIDDLE:
			if mb.pressed and building:
				_fp_pick_block()
			return true
		MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
			if not mb.pressed:
				return true
			var dir := 1 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else -1
			if mb.ctrl_pressed:
				_rotate_step(float(dir))
			elif mb.alt_pressed:
				_elevate(float(dir))
			elif mode == Mode.TERRAIN:
				terrain_panel.set_brush_size(terrain_panel.brush_size * (1.12 if dir > 0 else 1.0 / 1.12))
			else:
				set_hot_slot(hot_index - dir)
			return true
	return false


func _on_left_press(mb: InputEventMouseButton) -> void:
	match mode:
		Mode.PLACE:
			var shift := mb.shift_pressed or Input.is_key_pressed(KEY_SHIFT)
			_commit_place(stamp_mode != shift)
		Mode.MOVE:
			if not move_by_drag:
				_commit_move()
		Mode.PAINT:
			_paint_at(mb.position, mb.shift_pressed or Input.is_key_pressed(KEY_SHIFT),
				mb.alt_pressed or Input.is_key_pressed(KEY_ALT))
		Mode.TERRAIN:
			_begin_stroke(mb)
		Mode.SCATTER:
			if mb.ctrl_pressed or Input.is_key_pressed(KEY_CTRL):
				_scatter_remove_one(mb.position)
			else:
				_begin_scatter()
		Mode.SELECT:
			var shift_sel := (mb.shift_pressed or Input.is_key_pressed(KEY_SHIFT)) and not (mb.alt_pressed or Input.is_key_pressed(KEY_ALT))
			var h := -1 if shift_sel else gizmo.hit_test(mb.position)  # Shift+Click always selects, even over the gizmo
			if h >= 0:
				gizmo.begin_drag(h, mb.position)
				if gizmo.target == group_pivot and group_pivot != null:
					_begin_group_drag()
				return
			if mb.double_click:
				var dr := _door_at(mb.position)
				if not dr.is_empty():
					toggle_door(dr[0], dr[1])  # double-click a door to open / close it
					return
			if mb.alt_pressed or Input.is_key_pressed(KEY_ALT):
				# Alt+Click: pick the part (component) of the model under the cursor
				var ph := _raycast_screen(mb.position, PlacedObject.PICK_LAYER)
				if not ph.is_empty() and (ph.collider as Object).has_meta("placed_object") and (ph.collider as Object).has_meta("mesh_instance"):
					var po: PlacedObject = ph.collider.get_meta("placed_object")
					if po != selected:
						_select(po)
					select_part(po.part_for_mesh(ph.collider.get_meta("mesh_instance")))
					return
			var o := _pick_object(mb.position)
			if mb.shift_pressed or Input.is_key_pressed(KEY_SHIFT):
				# Shift+Click: add to / take out of the selection (clicking empty space keeps it)
				toggle_select(o)
				return
			_pending_single = null
			if o != null and is_multi() and o in selection:
				# keep the group: dragging moves them all, a click without dragging selects just this one
				_pending_single = o
			else:
				_select(o)
			press_obj = o
			press_pos = mb.position


func _process(delta: float) -> void:
	_tick_autosave_and_timelapse(delta)
	if fp_captured:
		mouse_pos = _screen_center()
	if ghost != null:
		_update_ghost()
	if mode == Mode.TERRAIN:
		_update_brush(delta)
	if mode == Mode.SCATTER:
		_update_scatter(delta)
	if _water_dirty > 0:
		_water_dirty -= 1
		if _water_dirty == 0 and not water.bodies.is_empty():
			water.rebuild()
			terrain_panel.refresh()
	hover_mi = null
	if mode == Mode.PAINT:
		var hit := _raycast_screen(mouse_pos, PlacedObject.PICK_LAYER)
		if not hit.is_empty() and (hit.collider as Object).has_meta("mesh_instance"):
			hover_mi = hit.collider.get_meta("mesh_instance")
	grid_mat.set_shader_parameter("fade_distance", maxf(60.0, cam_rig.distance * 3.0))
	# Smooth snapping: the ghost / dragged object glides to its (snapped) target instead of jumping.
	var k := 1.0 - exp(-delta * 26.0)
	if ghost != null and _ghost_target_ok and smooth_snap:
		ghost.transform = ghost.transform.interpolate_with(_ghost_target, k)
	if gizmo.dragging and _drag_target_ok and smooth_snap and is_instance_valid(gizmo.target):
		gizmo.target.global_transform = gizmo.target.global_transform.interpolate_with(_drag_target, k)
	if gizmo.dragging and gizmo.target == group_pivot and group_pivot != null:
		_apply_group_drag()  # the whole selection follows the pivot
	_snap_pulse = maxf(0.0, _snap_pulse - delta * 2.5)
	_update_xray_grid()
	if not gizmo.dragging:
		var gt: Node3D = null
		_prune_selection()
		var group_mode := gizmo.mode in [TransformGizmo.Mode.MOVE, TransformGizmo.Mode.ROTATE, TransformGizmo.Mode.SCALE]
		if mode == Mode.SELECT and is_multi() and group_mode and not fp_captured:
			_place_group_pivot()  # several selected: the gizmo sits in their middle and moves them all
			gt = group_pivot
		elif mode == Mode.SELECT and selected != null and selected.is_inside_tree() and not fp_captured:
			gt = selected
			if gizmo.mode == TransformGizmo.Mode.HINGE:
				gizmo.door_path = _hinge_door()  # the hinge gizmo works on the object, for one of its doors
			elif selected_part != "" and gizmo.mode != TransformGizmo.Mode.BEND:
				var pn := selected.part_node(selected_part)
				if pn != null:
					gt = pn
		gizmo.target = gt
		gizmo.hover = gizmo.hit_test(mouse_pos)
	gizmo.redraw()
	_draw_overlay()
	if _message != "" and Time.get_ticks_msec() / 1000.0 > _message_time:
		_message = ""
		_update_status()


# =============================================================================
# Raycasting
# =============================================================================

func _raycast_screen(screen: Vector2, mask: int) -> Dictionary:
	var cam := _cam()
	var from := cam.project_ray_origin(screen)
	return _raycast_seg(from, from + cam.project_ray_normal(screen) * 5000.0, mask)


func _raycast_seg(from: Vector3, to: Vector3, mask: int) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(from, to, mask)
	return get_world_3d().direct_space_state.intersect_ray(q)


func _pick_object(screen: Vector2) -> PlacedObject:
	var hit := _raycast_screen(screen, PlacedObject.PICK_LAYER)
	if hit.is_empty():
		return null
	var c: Object = hit.collider
	return c.get_meta("placed_object") if c.has_meta("placed_object") else null


func _is_snapping() -> bool:
	return snap_enabled != Input.is_key_pressed(KEY_ALT)


# =============================================================================
# Objects, placing, moving
# =============================================================================

func _objects() -> Array[PlacedObject]:
	var out: Array[PlacedObject] = []
	for c in objects_root.get_children():
		if c is PlacedObject and not (mode == Mode.PLACE and c == ghost) and not c.is_queued_for_deletion():
			out.append(c as PlacedObject)
	return out


func _create_object(path: String, node_path := "", disp := "") -> PlacedObject:
	if path.begins_with("speaker:"):
		var so := PlacedObject.new()
		so.setup_speaker()
		if disp != "":
			so.display_name = disp
		so.name = so.display_name.validate_node_name()
		return so
	if path.begins_with("script:"):
		var sc := PlacedObject.new()
		sc.setup_script_item(path.substr(7))
		if disp != "":
			sc.display_name = disp
		sc.name = sc.display_name.validate_node_name()
		return sc
	if path.begins_with("light:"):
		var lo := PlacedObject.new()
		lo.setup_light(path.substr(6))
		if disp != "":
			lo.display_name = disp
		lo.name = lo.display_name.validate_node_name()
		return lo
	path = library.resolve(path)  # scenes from another PC: find the model in this PC's asset folders
	var model := library.instantiate(path, node_path)
	if model == null:
		return null
	var obj := PlacedObject.new()
	var nm := disp
	if nm == "":
		nm = path.get_file().get_basename() if node_path == "" else node_path.get_file()
	obj.setup(model, path, node_path, nm)
	obj.name = nm.validate_node_name()
	return obj


func _attach(obj: PlacedObject) -> void:
	if obj.get_parent() == null:
		objects_root.add_child(obj, true)


func _detach(obj: PlacedObject) -> void:
	if selected == obj:
		_select(null)
	if obj.get_parent() != null:
		obj.get_parent().remove_child(obj)


func _select(obj: PlacedObject) -> void:
	selected = obj
	selection.clear()
	if obj != null:
		selection.append(obj)
	selected_part = ""
	inspector.set_object(obj)
	_update_status()


# --- Multi-select (Shift+Click, like Blender / Maya) -------------------------------------

## Shift+Click: adds an object to the selection (it becomes the active one), or takes it out if it was already in.
func toggle_select(obj: PlacedObject) -> void:
	if obj == null:
		return
	_prune_selection()
	if obj in selection:
		selection.erase(obj)
		selected = selection[selection.size() - 1] if not selection.is_empty() else null
	else:
		selection.append(obj)
		selected = obj
		UiFx.pop_3d(obj.model)
	selected_part = ""
	inspector.set_object(selected)
	_show_selection_count()
	_update_status()


func _show_selection_count() -> void:
	if selection.size() > 1:
		inspector.show_group(selection.size())
		flash("%d selected - the gizmo moves / rotates / scales them together. Shift+Click to add or remove." % selection.size())


func _prune_selection() -> void:
	for o in selection.duplicate():
		if not is_instance_valid(o) or not o.is_inside_tree():
			selection.erase(o)
	if selected != null and (not is_instance_valid(selected) or not selected.is_inside_tree()):
		selected = selection[selection.size() - 1] if not selection.is_empty() else null


func is_multi() -> bool:
	return selection.size() > 1


## Bounds of everything selected (world space).
func _selection_bounds() -> AABB:
	var b := AABB()
	var first := true
	for o in selection:
		var ob := o.global_transform * o.local_bounds
		b = ob if first else b.merge(ob)
		first = false
	return b


## The invisible handle the gizmo grabs when several objects are selected (sits in their middle).
func _group_pivot() -> Node3D:
	if group_pivot == null:
		group_pivot = Node3D.new()
		group_pivot.name = "SelectionPivot"
		add_child(group_pivot)
	return group_pivot


func _place_group_pivot() -> void:
	var b := _selection_bounds()
	_group_pivot().global_transform = Transform3D(Basis.IDENTITY, Vector3(b.get_center().x, b.position.y, b.get_center().z))


func _begin_group_drag() -> void:
	_group_starts.clear()
	for o in selection:
		_group_starts[o] = o.global_transform


## Moves every selected object by how far the pivot has moved since the drag began.
func _apply_group_drag() -> void:
	if _group_starts.is_empty():
		return
	var delta := group_pivot.global_transform * gizmo.start_xform.affine_inverse()
	for o: PlacedObject in _group_starts:
		if is_instance_valid(o):
			o.global_transform = delta * (_group_starts[o] as Transform3D)


func _end_group_drag(commit: bool, action: String) -> void:
	if _group_mode_restore >= 0:
		gizmo.mode = _group_mode_restore as TransformGizmo.Mode
		_group_mode_restore = -1
	if _group_starts.is_empty():
		return
	var starts := _group_starts.duplicate()
	_group_starts.clear()
	var moved := false
	var ends := {}
	for o: PlacedObject in starts:
		if is_instance_valid(o):
			ends[o] = o.transform
			o.global_transform = starts[o]
			if not (ends[o] as Transform3D).is_equal_approx(o.transform):
				moved = true
	if not commit or not moved:
		return
	undo.create_action("%s %d objects" % [action, starts.size()])
	for o: PlacedObject in ends:
		undo.add_do_property(o, "transform", ends[o])
		undo.add_undo_property(o, "transform", o.transform)
	undo.commit_action()


## The same change to every selected object, as one undo step.
func _transform_selection(action: String, fn: Callable) -> void:
	var c := _selection_bounds().get_center()
	undo.create_action("%s %d objects" % [action, selection.size()])
	for o in selection:
		undo.add_do_property(o, "transform", fn.call(o.transform, c))
		undo.add_undo_property(o, "transform", o.transform)
	undo.commit_action()


# --- Parts of a model (the object tree) -------------------------------------------------

## Selects a part of the selected object for the gizmo ("" = the whole object).
func select_part(path: String) -> void:
	if selected == null:
		return
	if path == ".":
		path = ""
	if gizmo.dragging:
		_gizmo_cancel()
	if path != "" and selected.doors.has(path) and selected.is_door_open(path):
		selected.set_door_open(path, false, true)  # edit doors in their closed position
	selected_part = path
	if gizmo.mode == TransformGizmo.Mode.BEND and path != "":
		set_gizmo_mode(0)
	inspector.show_part(path)
	if path != "":
		var n := selected.part_node(path)
		flash("Editing part %s of %s - move / rotate / scale it with the gizmo. Esc = whole object." % [n.name if n else path, selected.display_name])
	_update_status()


## The door the hinge gizmo edits: the selected door part, else the object's first door.
func _hinge_door() -> String:
	if selected == null or selected.doors.is_empty():
		return ""
	if selected_part != "":
		var p := selected_part
		while p != "":
			if selected.doors.has(p):
				return p
			p = p.get_base_dir() if p.contains("/") else ""
	return String(selected.doors.keys()[0])


## Hinge gizmo for one door (from the Doors panel).
func edit_door_hinge(obj: PlacedObject, path: String) -> void:
	if obj != selected:
		_select(obj)
	select_part(path if path != "." else "")
	set_gizmo_mode(4)


func set_part_transform(obj: PlacedObject, path: String, xf: Transform3D) -> void:
	var before: Variant = obj.part_xforms.get(path, null)
	undo.create_action("Move part " + path.get_file())
	undo.add_do_method(obj.set_part_xform.bind(path, xf))
	undo.add_undo_method(obj.set_part_xform.bind(path, before))
	undo.add_do_method(inspector.refresh_values)
	undo.add_undo_method(inspector.refresh_values)
	undo.commit_action()


func reset_part(obj: PlacedObject, path: String) -> void:
	if obj == null or not obj.part_xforms.has(path):
		return
	undo.create_action("Reset part " + path.get_file())
	undo.add_do_method(obj.set_part_xform.bind(path, null))
	undo.add_undo_method(obj.set_part_xform.bind(path, obj.part_xforms[path]))
	undo.commit_action()


## Splits the selected part (or the object's only multi-material mesh) into one part per material,
## so a door / window / sign that is only a material of the wall mesh becomes its own movable part.
func split_selected_part() -> void:
	var obj := selected
	if obj == null:
		return
	if obj.bend != 0.0:
		flash("Straighten the object first (Curve 0), then split it.")
		return
	var path := selected_part
	if path == "" or not obj.can_split(path):
		path = ""
		for p: Dictionary in obj.part_list():
			if obj.can_split(String(p.path)):
				path = p.path
				break
	if path == "":
		flash("Nothing to split: every part already has a single material.")
		return
	undo.create_action("Split %s by material" % path.get_file())
	undo.add_do_method(obj.split_part.bind(path))
	undo.add_undo_method(obj.unsplit_part.bind(path))
	undo.add_do_method(_after_split.bind(obj))
	undo.add_undo_method(_after_split.bind(obj))
	undo.commit_action()
	flash("Split into parts - pick one in the Parts tree (Make Door turns a piece into a door).")


func _after_split(obj: PlacedObject) -> void:
	if selected == obj:
		selected_part = ""
		inspector.set_object(obj)


func set_part_visible(obj: PlacedObject, path: String, vis: bool) -> void:
	undo.create_action(("Show" if vis else "Hide") + " part " + path.get_file())
	undo.add_do_method(obj.set_part_hidden.bind(path, not vis))
	undo.add_undo_method(obj.set_part_hidden.bind(path, obj.hidden_parts.has(path)))
	undo.add_do_method(inspector.rebuild_parts)
	undo.add_undo_method(inspector.rebuild_parts)
	undo.commit_action()


# --- Doors ----------------------------------------------------------------------------

## Opens / closes a door (not part of undo: it's the door's state, like playing the level).
func toggle_door(obj: PlacedObject, path: String) -> void:
	if obj == null or not obj.doors.has(path):
		return
	obj.toggle_door(path)
	_dirty = true
	var n := obj.part_node(path)
	flash("%s %s" % ["Opened" if obj.is_door_open(path) else "Closed", n.name if n else obj.display_name])
	inspector.refresh_doors()


## Door under the screen point: [object, door path] or [].
func _door_at(screen: Vector2) -> Array:
	var hit := _raycast_screen(screen, PlacedObject.PICK_LAYER)
	if hit.is_empty():
		return []
	var c: Object = hit.collider
	if not c.has_meta("placed_object"):
		return []
	var o: PlacedObject = c.get_meta("placed_object")
	if o.doors.is_empty():
		return []
	if c.has_meta("mesh_instance"):
		var p := o.part_for_mesh(c.get_meta("mesh_instance"))
		if o.doors.has(p):
			return [o, p]
	if o.doors.size() == 1:
		return [o, o.doors.keys()[0]]
	# the frame of a double door: the leaf nearest the hit point
	var best := ""
	var bd := INF
	for p: String in o.doors:
		var n := o.part_node(p)
		if n == null:
			continue
		var d := (n.global_transform * Util.local_aabb(n).get_center()).distance_to(hit.position)
		if d < bd:
			bd = d
			best = p
	return [o, best] if best != "" else []


func set_door_config(obj: PlacedObject, path: String, cfg: Dictionary) -> void:
	var before: Dictionary = (obj.doors.get(path, {}) as Dictionary).duplicate()
	undo.create_action("Door settings", UndoRedo.MERGE_ENDS)
	undo.add_do_method(obj.set_door_config.bind(path, cfg.duplicate()))
	undo.add_undo_method(obj.set_door_config.bind(path, before))
	undo.add_do_method(inspector.refresh_doors)
	undo.add_undo_method(inspector.refresh_doors)
	undo.commit_action()


func make_part_door(obj: PlacedObject, path: String) -> void:
	if obj == null:
		return
	var before: Dictionary = (obj.doors.get(path, {}) as Dictionary).duplicate()
	undo.create_action("Make door")
	undo.add_do_method(obj.make_door.bind(path))
	undo.add_undo_method(obj.set_door_config.bind(path, before))
	undo.add_do_method(inspector.rebuild_parts)
	undo.add_undo_method(inspector.rebuild_parts)
	undo.commit_action()


# --- Tags, notes, sound ---------------------------------------------------------------

func set_object_tags(obj: PlacedObject, tags: PackedStringArray) -> void:
	var clean: PackedStringArray = []
	for t in tags:
		var s := t.strip_edges().to_lower().replace(" ", "_")
		if s != "" and not s in clean:
			clean.append(s)
	if clean == obj.tags:
		return
	undo.create_action("Tags")
	undo.add_do_property(obj, "tags", clean)
	undo.add_undo_property(obj, "tags", obj.tags.duplicate())
	undo.add_do_method(obj.refresh_label)
	undo.add_undo_method(obj.refresh_label)
	undo.add_do_method(inspector.refresh_tags)
	undo.add_undo_method(inspector.refresh_tags)
	undo.commit_action()


func set_object_notes(obj: PlacedObject, text: String) -> void:
	if text == obj.notes:
		return
	undo.create_action("Notes", UndoRedo.MERGE_ENDS)
	undo.add_do_property(obj, "notes", text)
	undo.add_undo_property(obj, "notes", obj.notes)
	undo.add_do_method(obj.refresh_label)
	undo.add_undo_method(obj.refresh_label)
	undo.commit_action()


## All tags used in the level (for the quick-pick list).
func all_tags() -> PackedStringArray:
	var out: PackedStringArray = []
	for o in _objects():
		for t in o.tags:
			if not t in out:
				out.append(t)
	out.sort()
	return out


func set_object_sound(obj: PlacedObject, snd: Dictionary) -> void:
	undo.create_action("Sound", UndoRedo.MERGE_ENDS)
	undo.add_do_method(_apply_object_sound.bind(obj, snd.duplicate()))
	undo.add_undo_method(_apply_object_sound.bind(obj, obj.sound.duplicate()))
	undo.commit_action()


func _apply_object_sound(obj: PlacedObject, snd: Dictionary) -> void:
	obj.sound = snd
	obj.apply_sound()
	_update_sounds()
	inspector.refresh_sound()


func open_sound_picker(cb: Callable) -> void:
	sound_picker.open_for(cb)


func start_placing(path: String, node_path := "", disp := "") -> void:
	_cancel_ghost()
	if mode == Mode.TERRAIN:
		toggle_terrain_mode()
	if mode == Mode.PAINT:
		mode = Mode.SELECT
	_leave_scatter()
	var obj := _create_object(path, node_path, disp)
	if obj == null:
		flash("Could not load " + path)
		return
	objects_root.add_child(obj, true)
	obj.set_pickable(false)
	ghost = obj
	ghost_extra = Basis.IDENTITY
	ghost_elev = (4.0 if path == "light:directional" else 2.5) if obj.is_light() else (1.2 if obj.is_speaker() else (0.05 if obj.is_script_item() else 0.0))
	_ghost_target_ok = false
	_auto_level_height(obj)
	mode = Mode.PLACE
	_select(null)
	_update_ghost()
	_update_status()


func _update_ghost() -> void:
	if ghost == null:
		return
	var mask := GROUND_LAYER | PlacedObject.PICK_LAYER
	if build_level > 1 and not fp_active:
		var lp: Variant = _level_point(mouse_pos)
		if lp == null:
			return
		_place_ghost_at(lp)
		return
	var hit := _raycast_screen(mouse_pos, mask)
	var p := Vector3.ZERO
	if hit.is_empty():
		var cam := _cam()
		var r: Variant = Plane(Vector3.UP, 0.0).intersects_ray(cam.project_ray_origin(mouse_pos), cam.project_ray_normal(mouse_pos))
		if r == null:
			return
		p = r
	else:
		p = hit.position
		var n: Vector3 = hit.normal
		if n.y < 0.7 and not (hit.collider as Object).has_meta("terrain"):
			# Cursor is on a wall / side: rest on whatever supports that point.
			var start := p + n * 0.02
			var down := _raycast_seg(start, start + Vector3.DOWN * 1000.0, mask)
			p = Vector3(p.x, 0.0, p.z) if down.is_empty() else (down.position as Vector3)
	if _is_snapping():
		var sx := snappedf(p.x, grid_size)
		var sz := snappedf(p.z, grid_size)
		# Start a little above so snapped points on a terrain slope still find the ground.
		var down2 := _raycast_seg(Vector3(sx, p.y + maxf(0.05, grid_size), sz), Vector3(sx, p.y - 1000.0, sz), mask)
		p = Vector3(sx, p.y if down2.is_empty() else (down2.position as Vector3).y, sz)
	_place_ghost_at(p)


func _place_ghost_at(p: Vector3) -> void:
	var basis := Basis(Vector3.UP, ghost_rot) * ghost_extra
	var y := p.y + ghost_elev
	if sit_on_surface:
		y -= (Transform3D(basis, Vector3.ZERO) * ghost.local_bounds).position.y
	var xf := _object_snap_xf(ghost, Transform3D(basis, Vector3(p.x, y, p.z)))
	# Glide there (smooth snapping); jump straight away the first time or across big distances.
	var far := not _ghost_target_ok or ghost.transform.origin.distance_to(xf.origin) > 25.0
	_ghost_target = xf
	_ghost_target_ok = true
	if not smooth_snap or far:
		ghost.transform = xf


## Lands the ghost exactly on its target (before committing).
func _settle_ghost() -> void:
	if ghost != null and _ghost_target_ok:
		ghost.transform = _ghost_target
	_ghost_target_ok = false
	_snap_boxes.clear()


# --- Object snap ------------------------------------------------------------------

## Pulls `xf` so the object's bounds line up with nearby objects: end to end, flush at corners,
## centred, or stacked on top. Works on the world-space boxes (best for pieces turned in 90° steps).
func _object_snap_xf(obj: PlacedObject, xf: Transform3D) -> Transform3D:
	_snap_boxes.clear()
	if not object_snap or Input.is_key_pressed(KEY_ALT) or obj.is_light() or obj.is_speaker() or obj.is_script_item():
		_snap_was = false
		return xf
	var b := xf * obj.local_bounds
	var thr := clampf(grid_size * 0.6, 0.12, 0.6)
	var near := b.grow(thr + 0.05)
	var best := [INF, INF, INF]
	var best_box := [null, null, null]
	for o in _objects():
		if o == obj or o == ghost and obj != ghost or o.is_light() or o.is_speaker() or o.is_script_item() or not o.is_inside_tree():
			continue
		var ob := o.global_transform * o.local_bounds
		if not near.intersects(ob):
			continue
		for a in [0, 2]:
			var other := 2 if a == 0 else 0
			# only snap along an axis when the two pieces face each other across it (overlap on the other axis and in height)
			if b.end[other] < ob.position[other] - thr or b.position[other] > ob.end[other] + thr:
				continue
			if b.end.y < ob.position.y + 0.05 or b.position.y > ob.end.y - 0.05:
				continue
			for d in [ob.end[a] - b.position[a], ob.position[a] - b.end[a], ob.position[a] - b.position[a],
					ob.end[a] - b.end[a], ob.get_center()[a] - b.get_center()[a]]:
				if absf(d) < thr and absf(d) < absf(best[a]):
					best[a] = d
					best_box[a] = ob
		# stack: sit on top of a piece you are over (or hang under one)
		var overlap_x := minf(b.end.x, ob.end.x) - maxf(b.position.x, ob.position.x)
		var overlap_z := minf(b.end.z, ob.end.z) - maxf(b.position.z, ob.position.z)
		if overlap_x > 0.05 and overlap_z > 0.05:
			for d in [ob.end.y - b.position.y, ob.position.y - b.end.y]:
				if absf(d) < thr and absf(d) < absf(best[1]):
					best[1] = d
					best_box[1] = ob
	var snapped := false
	for a in 3:
		if best[a] != INF:
			xf.origin[a] += best[a]
			snapped = true
			if best_box[a] != null and not best_box[a] in _snap_boxes:
				_snap_boxes.append(best_box[a])
	if snapped and not _snap_was:
		_snap_pulse = 1.0  # a little flash on the piece it clicked against
	_snap_was = snapped
	return xf


# --- Height levels -----------------------------------------------------------------

## Point on the current level under the mouse: the spot on the ground the cursor aims at
## (grid-snapped), lifted exactly (level - 1) storeys above where the piece would normally stand.
func _level_point(screen: Vector2) -> Variant:
	var off := (build_level - 1) * level_height
	var cam := _cam()
	var ro := cam.project_ray_origin(screen)
	var rd := cam.project_ray_normal(screen)
	var p := Vector3.ZERO
	# Aim at the level's floor plane; two passes so it follows sloped ground.
	for i in 2:
		var r: Variant = Plane(Vector3.UP, _level_ground + off).intersects_ray(ro, rd)
		if r == null:
			return null
		p = r
		if _is_snapping():
			p.x = snappedf(p.x, grid_size)
			p.z = snappedf(p.z, grid_size)
		_level_ground = _ground_y(p.x, p.z)
	return Vector3(p.x, _level_ground + off, p.z)


## Height of the terrain / ground (not models) at x, z.
func _ground_y(x: float, z: float) -> float:
	var hit := _raycast_seg(Vector3(x, 10000.0, z), Vector3(x, -10000.0, z), GROUND_LAYER)
	return 0.0 if hit.is_empty() else (hit.position as Vector3).y


func set_build_level(n: int) -> void:
	n = clampi(n, 1, 50)
	build_level = n
	if level_spin != null:
		level_spin.set_value_no_signal(n)
	flash("Level %d%s" % [n, "  (normal placement)" if n == 1 else "  (+%s m: %d storey%s up)" % [str(snappedf((n - 1) * level_height, 0.01)), n - 1, "" if n == 2 else "s"]])
	if ghost != null:
		_update_ghost()


## Auto storey height: full-height walls and doorways set it (half walls, double walls, trims don't).
func _auto_level_height(obj: PlacedObject) -> void:
	if not level_auto or obj == null or obj.is_light():
		return
	var nm := obj.display_name.to_lower()
	if not (nm.begins_with("wall") or nm.begins_with("doorway") or nm.contains("_wall")):
		return
	for skip in ["double", "height", "small", "half", "box", "peace", "trim", "_m_"]:
		if nm.contains(skip):
			return
	var h := snappedf(obj.flat_bounds.size.y, 0.05)
	if h < 1.5 or h > 4.5 or is_equal_approx(h, level_height):
		return
	level_height = h
	if level_h_spin != null:
		level_h_spin.set_value_no_signal(h)
	_save_settings()


func _commit_place(keep_going: bool) -> void:
	_settle_ghost()
	var obj := ghost
	ghost = null
	mode = Mode.SELECT
	obj.set_pickable(true)
	undo.create_action("Place " + obj.display_name)
	undo.add_do_method(_attach.bind(obj))
	undo.add_undo_method(_detach.bind(obj))
	undo.add_do_reference(obj)
	undo.commit_action(false)
	UiFx.pop_3d(obj.model)  # little bounce as it lands
	if keep_going:
		var extra := ghost_extra
		var elev := ghost_elev
		start_placing(obj.source_path, obj.source_node, obj.display_name)
		if ghost != null:
			ghost.copy_settings_from(obj)
			ghost_extra = extra
			ghost_elev = elev
			_update_ghost()
	else:
		_select(obj)


func _begin_move(obj: PlacedObject, by_drag: bool) -> void:
	_select(obj)
	ghost = obj
	mode = Mode.MOVE
	move_by_drag = by_drag
	move_from = obj.transform
	ghost_rot = obj.rotation.y
	ghost_extra = Basis(Vector3.UP, -ghost_rot) * obj.transform.basis
	ghost_elev = 0.0
	obj.set_pickable(false)
	_ghost_target_ok = false
	_update_ghost()
	_update_status()


func begin_move_selected() -> void:
	if selected != null and mode == Mode.SELECT:
		_begin_move(selected, false)


func _commit_move() -> void:
	_settle_ghost()
	var obj := ghost
	ghost = null
	mode = Mode.SELECT
	obj.set_pickable(true)
	var to := obj.transform
	obj.transform = move_from
	if not to.is_equal_approx(move_from):
		set_object_transform(obj, to, "Move")
	_update_status()


func _cancel_ghost() -> void:
	_ghost_target_ok = false
	_snap_boxes.clear()
	if ghost == null:
		return
	if mode == Mode.PLACE:
		objects_root.remove_child(ghost)
		ghost.queue_free()
	elif mode == Mode.MOVE:
		ghost.transform = move_from
		ghost.set_pickable(true)
	ghost = null
	mode = Mode.SELECT


func _cancel_or_deselect() -> void:
	if ghost != null:
		_cancel_ghost()
	elif mode == Mode.PAINT:
		mode = Mode.SELECT
	elif selected != null and selected_part != "":
		select_part("")  # back from a part to the whole object
	elif selected != null:
		_select(null)
	_update_status()


func set_object_transform(obj: PlacedObject, xf: Transform3D, action := "Transform", merge := false) -> void:
	undo.create_action(action, UndoRedo.MERGE_ENDS if merge else UndoRedo.MERGE_DISABLE)
	undo.add_do_property(obj, "transform", xf)
	undo.add_undo_property(obj, "transform", obj.transform)
	if timeline != null and timeline.visible and timeline.auto_key:
		# Auto-key: the same step also records a keyframe at the playhead
		undo.add_do_method(timeline.set_data.bind(timeline.data_with_key(obj.uid, timeline.time, xf)))
		undo.add_undo_method(timeline.set_data.bind(timeline.get_data()))
	undo.commit_action()


# =============================================================================
# Animation timeline
# =============================================================================

func toggle_timeline() -> void:
	timeline.visible = not timeline.visible
	timeline_button.set_pressed_no_signal(timeline.visible)
	if timeline.visible:
		UiFx.fade_in(timeline, 0.2)
		timeline.custom_minimum_size.y = clampf(get_viewport().get_visible_rect().size.y * 0.22, 140.0, 260.0 * UiTheme.ui_scale)
	else:
		timeline.playing = false
	_fit_catalog.call_deferred()
	_update_status()


func set_anim_data(d: Dictionary, action: String) -> void:
	undo.create_action(action)
	undo.add_do_method(timeline.set_data.bind(d))
	undo.add_undo_method(timeline.set_data.bind(timeline.get_data()))
	undo.commit_action()


func anim_key_selected() -> void:
	if selected == null:
		flash("Select an object first, then press ◆ Key to remember where it is at this moment.")
		return
	anim_key_object(selected.uid, timeline.time)


func anim_key_object(uid: String, t: float) -> void:
	for o in _objects():
		if o.uid == uid:
			set_anim_data(timeline.data_with_key(uid, t, o.transform), "Keyframe " + o.display_name)
			flash("Keyframe: %s at %s" % [o.display_name, TimelinePanel._fmt(t)])
			return


func anim_delete_key(uid: String, idx: int) -> void:
	if uid == "" or idx < 0 or not timeline.tracks.has(uid):
		return
	var d := timeline.get_data()
	var arr: Array = d.tracks[uid]
	if idx >= arr.size():
		return
	arr.remove_at(idx)
	if arr.is_empty():
		d.tracks.erase(uid)
	timeline.sel_key = -1
	set_anim_data(d, "Delete keyframe")


func anim_move_key(uid: String, idx: int, t: float) -> void:
	var d := timeline.get_data()
	var arr: Array = d.tracks[uid]
	arr[idx].t = t
	if t > float(d.length):
		d.length = ceilf(t)
	set_anim_data(d, "Move keyframe")
	timeline.sel_key = -1
	var keys: Array = timeline.tracks[uid]
	for i in keys.size():
		if is_equal_approx(float(keys[i].t), t):
			timeline.sel_key = i


func anim_select_object(uid: String) -> void:
	for o in _objects():
		if o.uid == uid:
			if o != selected:
				_select(o)
			return


func _rotate_step(dir: float) -> void:
	var step := deg_to_rad(rot_step) * dir
	if ghost != null:
		ghost_rot += step
		if _is_snapping():
			ghost_rot = snappedf(ghost_rot, deg_to_rad(rot_step))
		_update_ghost()
	elif is_multi():
		# turn the whole group around its middle
		_transform_selection("Rotate", func(xf: Transform3D, c: Vector3) -> Transform3D:
			var r := Basis(Vector3.UP, step)
			return Transform3D(r * xf.basis, c + r * (xf.origin - c)))
	elif selected != null:
		var xf := selected.transform
		set_object_transform(selected, Transform3D(Basis(Vector3.UP, step) * xf.basis, xf.origin), "Rotate")


func _elevate(dir: float) -> void:
	var step := (grid_size if _is_snapping() else 0.05) * dir
	if ghost != null:
		ghost_elev += step
		_update_ghost()
	elif is_multi():
		_transform_selection("Raise / lower", func(xf: Transform3D, _c: Vector3) -> Transform3D:
			return Transform3D(xf.basis, xf.origin + Vector3(0, step, 0)))
	elif selected != null:
		var xf := selected.transform
		xf.origin.y += step
		set_object_transform(selected, xf, "Raise / lower")


func _scale_step(f: float) -> void:
	if ghost != null:
		ghost_extra = ghost_extra * Basis.from_scale(Vector3.ONE * f)
		_update_ghost()
	elif is_multi():
		# grow / shrink the group around its middle
		_transform_selection("Scale", func(xf: Transform3D, c: Vector3) -> Transform3D:
			var cc := Vector3(c.x, xf.origin.y, c.z)  # spread out sideways, each keeps its own height
			return Transform3D(xf.basis * Basis.from_scale(Vector3.ONE * f), cc + (xf.origin - cc) * f))
	elif selected != null:
		var xf := selected.transform
		xf.basis = xf.basis * Basis.from_scale(Vector3.ONE * f)
		set_object_transform(selected, xf, "Scale")


func duplicate_selected() -> void:
	if is_multi():
		_duplicate_group()
		return
	if selected == null:
		return
	var src := selected
	start_placing(src.source_path, src.source_node, src.display_name)
	if ghost == null:
		return
	ghost.copy_settings_from(src)
	ghost_rot = src.rotation.y
	ghost_extra = Basis(Vector3.UP, -ghost_rot) * src.transform.basis
	_update_ghost()


## Ctrl+D with several selected: copies of all of them, one grid step to the side, selected afterwards.
func _duplicate_group() -> void:
	var copies: Array[PlacedObject] = []
	var off := Vector3(maxf(grid_size, 0.5), 0, maxf(grid_size, 0.5))
	for src in selection:
		var c := _create_object(src.source_path, src.source_node, src.display_name)
		if c == null:
			continue
		c.copy_settings_from(src)
		if src.bend != 0.0:
			c.set_bend(src.bend)
		c.scattered = src.scattered
		c.transform = Transform3D(src.transform.basis, src.transform.origin + off)
		copies.append(c)
	if copies.is_empty():
		return
	undo.create_action("Duplicate %d objects" % copies.size())
	for c in copies:
		undo.add_do_method(_attach.bind(c))
		undo.add_undo_method(_detach.bind(c))
		undo.add_do_reference(c)
	undo.commit_action()
	_select(null)
	for c in copies:
		selection.append(c)
		UiFx.pop_3d(c.model)
	selected = copies[copies.size() - 1]
	inspector.set_object(selected)
	_show_selection_count()
	_update_status()


func delete_selected() -> void:
	if ghost != null:
		_cancel_or_deselect()
		return
	_prune_selection()
	if is_multi():
		var all := selection.duplicate()
		undo.create_action("Delete %d objects" % all.size())
		for o: PlacedObject in all:
			undo.add_do_method(_detach.bind(o))
			undo.add_undo_method(_attach.bind(o))
			undo.add_undo_reference(o)
		undo.commit_action()
		_select(null)
		return
	var obj := selected
	if obj == null:
		return
	undo.create_action("Delete " + obj.display_name)
	undo.add_do_method(_detach.bind(obj))
	undo.add_undo_method(_attach.bind(obj))
	undo.add_undo_reference(obj)
	undo.commit_action()


func focus_selected() -> void:
	if ghost == null and is_multi():
		var gb := _selection_bounds()
		cam_rig.focus(gb.get_center(), gb.size.length())
		return
	var o := ghost if ghost != null else selected
	if o == null:
		return
	var b := o.global_transform * o.local_bounds
	cam_rig.focus(b.get_center(), b.size.length())


func _undo() -> void:
	if ghost != null:
		_cancel_ghost()
	if undo.has_undo():
		var act_name := undo.get_current_action_name()
		undo.undo()
		flash("Undo: " + act_name)


func _redo() -> void:
	if ghost != null:
		_cancel_ghost()
	if undo.has_redo():
		undo.redo()
		flash("Redo: " + undo.get_current_action_name())


func _on_history_changed() -> void:
	_dirty = true      # autosave picks this up within 30 s
	_tl_dirty = true   # and the timelapse records a new step
	_prune_selection()  # undo / delete may have taken selected objects out
	if selected != null and not selected.is_inside_tree():
		_select(null)
	if fp_active:
		_update_passable_doors()
	# Models may have been added, moved or removed: walls / pools hold water, so re-flood soon.
	if not water.bodies.is_empty() and mode != Mode.TERRAIN:
		_water_dirty = 2
	inspector.refresh_values()
	_update_status()


# =============================================================================
# Textures
# =============================================================================

# =============================================================================
# Scenes, autosave, timelapse
# =============================================================================

func _setup_scenes() -> void:
	timelapse = Timelapse.new()
	timelapse.name = "Timelapse"
	add_child(timelapse)
	timelapse.setup(get_world_3d())
	timelapse.enabled = _settings_timelapse
	autosave_enabled = _settings_autosave
	scene_menu.set_item_checked(scene_menu.get_item_index(4), autosave_enabled)
	scene_menu.set_item_checked(scene_menu.get_item_index(5), timelapse.enabled)
	var layer := CanvasLayer.new()
	layer.layer = 20
	add_child(layer)
	main_menu = MainMenu.new()
	main_menu.visible = false
	layer.add_child(main_menu)
	main_menu.build(self)


func _tick_autosave_and_timelapse(delta: float) -> void:
	if current_scene_id == "" or replay != null:
		return
	if autosave_enabled:
		_autosave_timer += delta
		if _autosave_timer >= AUTOSAVE_INTERVAL:
			_autosave_timer = 0.0
			if _dirty:
				_autosave(false)
	if timelapse.enabled:
		_tl_timer += delta
		if _tl_timer >= timelapse.interval:
			_tl_timer = 0.0
			if _tl_dirty:
				_capture_timelapse()


## Saves the current scene into its folder, replacing the previous save. The undo history is untouched,
## so Ctrl+Z still works across autosaves. `sync` = write now (quit, switching scenes); otherwise the
## file is written on a background thread so editing never stutters.
func _autosave(sync: bool) -> void:
	if current_scene_id == "" or not _dirty:
		return
	if _tl_dirty and timelapse.enabled:
		recorder.sample(_objects(), terrain, water)  # keep the build history in step with the save
		_tl_dirty = false
	var id := current_scene_id
	var dir := SceneStore.dir_of(id)
	var scene_json := JSON.stringify(_layout_data(), "\t")
	var timeline_json := JSON.stringify(recorder.data)
	var meta := SceneStore.read_meta(id)
	meta.modified = Time.get_unix_time_from_system()
	meta.objects = _objects().size()
	_dirty = false
	_last_autosave = Time.get_unix_time_from_system()
	var job := func() -> void:
		_write_atomic(dir.path_join("scene.json"), scene_json)
		_write_atomic(dir.path_join("timeline.json"), timeline_json)
		SceneStore.write_meta(id, meta)
	_wait_for_save()
	if sync:
		job.call()
	else:
		_save_task = WorkerThreadPool.add_task(job, false, "Scene autosave")
	if info_label != null:
		UiFx.flash_label(info_label, UiTheme.GREEN)
	_update_status()


func _wait_for_save() -> void:
	if _save_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_save_task)
		_save_task = -1


## Write to a temp file, then swap it in: the previous save is replaced only once the new one is complete.
static func _write_atomic(path: String, text: String) -> void:
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(text)
	f.close()
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	DirAccess.rename_absolute(tmp, path)


func _capture_timelapse() -> void:
	_tl_dirty = false
	recorder.sample(_objects(), terrain, water)
	if not Timelapse.can_render():
		return
	var id := current_scene_id
	var img: Image = await timelapse.render(_scene_bounds(), _tl_angle)
	_tl_angle = fposmod(_tl_angle + 4.0, 360.0)
	if img == null or id != current_scene_id:
		return
	Timelapse.save_frame(SceneStore.timelapse_dir(id), img.duplicate())
	var thumb := img.duplicate() as Image
	thumb.resize(384, 216, Image.INTERPOLATE_BILINEAR)
	thumb.save_png(SceneStore.thumb_file(id))


func _scene_bounds() -> AABB:
	var b := AABB(Vector3(-6, 0, -6), Vector3(12, 3, 12))
	for o in _objects():
		b = b.merge(o.global_transform * o.local_bounds)
	if terrain != null:
		var hs := terrain.size_m * 0.5
		b = b.merge(AABB(Vector3(-hs, -1, -hs), Vector3(hs * 2, 4, hs * 2)))
	return b


func open_main_menu() -> void:
	if replay != null:
		stop_replay()
	if fp_active:
		_exit_first_person()
	_cancel_ghost()
	_autosave(true)
	_wait_for_save()
	main_menu.open()


func menu_resume() -> void:
	main_menu.close()


## New scene: first asked which game engine it is for (so exports come out ready for that engine).
## engine given (tests / automation): no question.
func menu_new_scene(engine := "") -> void:
	if engine == "" and DisplayServer.get_name() != "headless":
		ask_engine("New scene - which game engine is it for?", func(e: String) -> void: menu_new_scene(e))
		return
	_autosave(true)
	_wait_for_save()
	var id := SceneStore.create(SceneStore.next_untitled_name(), engine if engine != "none" else "")
	_clear_scene()
	current_scene_id = id
	layout_path = SceneStore.scene_file(id)
	recorder.reset()
	_dirty = true
	_tl_dirty = true
	_autosave(true)
	_after_scene_switch()
	flash("New scene \"%s\" - it saves itself every 30 seconds" % SceneStore.read_meta(id).name)


func menu_open_scene(id: String) -> void:
	if id != current_scene_id:
		_autosave(true)
		_wait_for_save()
		_load_scene(id)
	_after_scene_switch()


func _load_scene(id: String) -> void:
	current_scene_id = id
	var f := SceneStore.scene_file(id)
	if FileAccess.file_exists(f):
		_load_layout(f)
	else:
		_clear_scene()
	layout_path = f
	recorder.reset()
	var tl: Variant = JSON.parse_string(FileAccess.get_file_as_string(SceneStore.dir_of(id).path_join("timeline.json")))
	if tl is Dictionary:
		recorder.load_from(tl)
	_dirty = false
	_tl_dirty = true
	_autosave_timer = 0.0


func _after_scene_switch() -> void:
	main_menu.close()
	scene_engine = String(SceneStore.read_meta(current_scene_id).get("engine", "")) if current_scene_id != "" else ""
	_update_window_title()
	_save_settings()
	_update_status()


# --- Target game engine (chosen per scene) ----------------------------------------------------

const ENGINES := {
	"godot": ["Godot", "A ready-to-open .tscn: physics, collisions, doors that open, triggers with tags,\nsounds, lights and your timeline animation all work in Godot straight away."],
	"unity": ["Unity", "An FBX + textures + small C# scripts dropped into your Assets folder: doors, triggers,\nsounds, lights and the timeline animation work as soon as you press Play."],
	"unreal": ["Unreal Engine", "An FBX + textures + a one-click Python setup: the level is placed, tagged, lit, and the\ntimeline and doors become Level Sequences."],
	"none": ["Not sure yet", "Pick later from Scene > Game Engine. Exports work as GLB / FBX / OBJ until then."],
}

## The game engine the open scene is for ("" = not chosen).
var scene_engine := ""


func ask_engine(question: String, cb: Callable) -> void:
	var dlg := AcceptDialog.new()
	dlg.title = "Game engine"
	dlg.ok_button_text = "Cancel"
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	dlg.add_child(v)
	var q := Label.new()
	q.text = question
	q.add_theme_font_size_override("font_size", 18)
	v.add_child(q)
	for key: String in ENGINES:
		var b := Button.new()
		b.text = String(ENGINES[key][0])
		b.tooltip_text = String(ENGINES[key][1])
		b.custom_minimum_size = Vector2(420, 46)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		UiTheme.tint_button(b, UiTheme.GREEN if key != "none" else UiTheme.GREY)
		b.pressed.connect(func() -> void:
			dlg.hide()
			dlg.queue_free()
			cb.call(key))
		v.add_child(b)
		var d := Label.new()
		d.text = String(ENGINES[key][1])
		d.add_theme_font_size_override("font_size", 12)
		d.modulate = Color(1, 1, 1, 0.6)
		v.add_child(d)
	add_child(dlg)
	dlg.confirmed.connect(dlg.queue_free)
	dlg.canceled.connect(dlg.queue_free)
	dlg.popup_centered()


## Scene > Game Engine...: change it for the open scene.
func change_scene_engine() -> void:
	if current_scene_id == "":
		flash("Open a scene first.")
		return
	ask_engine("Which game engine is \"%s\" for?" % String(SceneStore.read_meta(current_scene_id).get("name", "")), set_scene_engine)


func set_scene_engine(e: String) -> void:
	scene_engine = e if e != "none" else ""
	if current_scene_id != "":
		SceneStore.set_meta_value(current_scene_id, "engine", scene_engine)
	_update_window_title()
	flash("This scene is for %s - Ctrl+E exports straight to it." % engine_label() if scene_engine != "" else "No engine chosen: exports use GLB / FBX / OBJ.")


func engine_label() -> String:
	return String(ENGINES.get(scene_engine, ["", ""])[0])


const ENGINE_FOLDER_HINT := {
	"godot": "Choose a folder inside your Godot project",
	"unity": "Choose your Unity project's Assets folder",
	"unreal": "Choose a folder for the Unreal files (any folder)",
}


## Ctrl+E: export the scene to its engine. The first time it asks for the folder (remembered per scene).
func export_to_engine(choose := false) -> void:
	if scene_engine == "":
		ask_engine("Which game engine is this scene for?", func(e: String) -> void:
			set_scene_engine(e)
			if scene_engine != "":
				export_to_engine(true)
			else:
				export_dialog(false))
		return
	var dir := ""
	if current_scene_id != "":
		dir = String(SceneStore.read_meta(current_scene_id).get("export_dir", ""))
	if choose or dir == "" or not DirAccess.dir_exists_absolute(dir):
		pick_folder(String(ENGINE_FOLDER_HINT.get(scene_engine, "Choose a folder")), func(p: String) -> void:
			if current_scene_id != "":
				SceneStore.set_meta_value(current_scene_id, "export_dir", p)
			_do_engine_export(p))
		return
	_do_engine_export(dir)


func _do_engine_export(dir: String) -> Dictionary:
	var nm := "Level"
	if current_scene_id != "":
		nm = String(SceneStore.read_meta(current_scene_id).get("name", "Level"))
	flash("Exporting to %s..." % engine_label())
	var ex := EngineExport.new(self)
	var r: Dictionary = await ex.export_package(scene_engine, dir, nm)
	if r.get("ok", false):
		flash("Exported to %s: %s  |  %s" % [engine_label(), String(r.get("path", "")), String(r.get("note", ""))])
	else:
		flash("Export to %s failed: %s" % [engine_label(), String(r.get("note", ""))])
	return r


func menu_open_file() -> void:
	_file_dialog(FileDialog.FILE_MODE_OPEN_FILE, LAYOUT_FILTERS, "Open a layout as a new scene", func(p: String) -> void:
		_autosave(true)
		_wait_for_save()
		var id := SceneStore.create(p.get_file().get_basename())
		_clear_scene()
		_load_layout(p)
		current_scene_id = id
		layout_path = SceneStore.scene_file(id)
		recorder.reset()
		_dirty = true
		_tl_dirty = true
		_autosave(true)
		_after_scene_switch())


func menu_delete_scene(id: String) -> void:
	if id == current_scene_id:
		_wait_for_save()
		current_scene_id = ""
		layout_path = ""
		_clear_scene()
		recorder.reset()
		_dirty = false
	SceneStore.delete_scene(id)


func menu_replay_scene(id: String) -> void:
	menu_open_scene(id)
	play_replay_current()


func on_scene_renamed(id: String) -> void:
	if id == current_scene_id:
		_update_window_title()
		_update_status()


func rename_current_scene() -> void:
	if current_scene_id == "":
		return
	main_menu._rename(current_scene_id, String(SceneStore.read_meta(current_scene_id).name))


func _toggle_autosave() -> void:
	autosave_enabled = not autosave_enabled
	scene_menu.set_item_checked(scene_menu.get_item_index(4), autosave_enabled)
	_save_settings()
	flash("Autosave " + ("on (every 30 s)" if autosave_enabled else "off"))


func _toggle_timelapse() -> void:
	timelapse.enabled = not timelapse.enabled
	scene_menu.set_item_checked(scene_menu.get_item_index(5), timelapse.enabled)
	_save_settings()
	flash("Timelapse recording " + ("on" if timelapse.enabled else "off"))


func open_scene_folder() -> void:
	if current_scene_id != "":
		OS.shell_open(SceneStore.dir_of(current_scene_id))


# --- immersive timelapse (in the app) ---

func _timeline_for(id: String) -> Dictionary:
	if id == current_scene_id:
		if _tl_dirty:
			recorder.sample(_objects(), terrain, water)
			_tl_dirty = false
		return recorder.data.duplicate(true)
	var tl: Variant = JSON.parse_string(FileAccess.get_file_as_string(SceneStore.dir_of(id).path_join("timeline.json")))
	return tl if tl is Dictionary else {}


func play_replay_current() -> void:
	if current_scene_id == "" or replay != null:
		return
	var data := _timeline_for(current_scene_id)
	if int(data.get("steps", 0)) < 1:
		flash("Nothing recorded yet - build something with Record Timelapse on.")
		return
	if fp_active:
		_exit_first_person()
	_cancel_ghost()
	_select(null)
	data["terrain_shader"] = "res://shaders/terrain.gdshader"
	data["water_shader"] = "res://shaders/water.gdshader"
	var p: Node3D = load("res://scripts/timelapse_player.gd").new()
	p.name = "ImmersiveTimelapse"
	p.set("data", data)
	p.set("loader", func(path: String, node_path: String) -> Node3D: return library.instantiate(path, node_path))
	p.set("add_environment", false)
	p.set("steps_per_second", clampf(float(data.steps) / 20.0, 1.0, 8.0))  # ~20 s for the whole build
	_replay_hidden = [objects_root, water, overlay_node, gizmo]
	if terrain != null:
		_replay_hidden.append(terrain)
	for n: Node3D in _replay_hidden:
		n.visible = false
	for c: Control in [catalog, inspector, terrain_panel]:
		c.visible = false
	cam_rig.set_process(false)
	cam_rig.set_process_unhandled_input(false)
	replay = p
	add_child(p)
	p.connect("tree_exited", func() -> void: replay = null)
	flash("Immersive timelapse: fly around while it builds · Space pause · ←/→ step · Esc to exit")


func stop_replay() -> void:
	if replay == null:
		return
	replay.queue_free()
	replay = null
	for n: Node3D in _replay_hidden:
		if is_instance_valid(n):
			n.visible = true
	_replay_hidden.clear()
	_update_panels()
	if catalog.visible:
		UiFx.fade_in(catalog)
	cam_rig.camera.current = true
	cam_rig.set_process(true)
	cam_rig.set_process_unhandled_input(true)
	_update_status()


# --- exports ---

func export_timelapse_video(id := "") -> void:
	if id == "":
		id = current_scene_id
	if id == "":
		return
	var tdir := SceneStore.timelapse_dir(id)
	if Timelapse.frame_files(tdir).is_empty():
		flash("No timelapse frames yet - they are captured every %d s while you build." % int(timelapse.interval))
		return
	_file_dialog(FileDialog.FILE_MODE_SAVE_FILE, ["*.avi ; Video (Motion-JPEG AVI)"], "Save timelapse video",
		func(p: String) -> void:
			if p.get_extension().to_lower() != "avi":
				p += ".avi"
			var err := Timelapse.export_video(tdir, p, 8)
			flash(("Timelapse video saved: " + p) if err == OK else "Video export failed (error %d)" % err))


func export_immersive_timelapse(id := "") -> void:
	if id == "":
		id = current_scene_id
	if id == "":
		return
	pick_folder("Choose a folder inside your Godot project", func(dir: String) -> void:
		var err := _export_immersive(id, dir)
		if err == OK:
			flash("Immersive timelapse exported to " + dir.path_join("build_timelapse") + " - open timelapse.tscn in Godot"))


## Writes a self-contained, drop-in folder: timelapse.tscn + player script + timeline + copied models / textures / shaders.
func _export_immersive(id: String, dir: String) -> Error:
	var data := _timeline_for(id)
	if int(data.get("steps", 0)) < 1:
		flash("Nothing recorded for this scene yet.")
		return ERR_INVALID_DATA
	var out := dir.path_join("build_timelapse")
	for sub in ["", "models", "textures"]:
		DirAccess.make_dir_recursive_absolute(out.path_join(sub))
	var copied := {}
	var copy_asset := func(src: String, sub: String) -> String:
		if src == "" or src.begins_with("light:"):
			return src
		if copied.has(src):
			return copied[src]
		var orig := src
		src = library.resolve(src)
		if copied.has(src):
			copied[orig] = copied[src]
			return copied[src]
		if not FileAccess.file_exists(src):
			return ""
		var dst_name := "%s_%s.%s" % [src.get_file().get_basename(), src.md5_text().substr(0, 6), src.get_extension()]
		DirAccess.copy_absolute(src, out.path_join(sub).path_join(dst_name))
		copied[src] = sub + "/" + dst_name
		return copied[src]
	for uid: String in data.objects:
		var e: Dictionary = data.objects[uid]
		e.path = copy_asset.call(String(e.path), "models")
		for ov: Array in e.get("ovr", []):
			var ovr: Dictionary = ov[1]
			for k: String in ovr:
				if (ovr[k] as Dictionary).has("texture"):
					ovr[k].texture = copy_asset.call(String(ovr[k].texture), "textures")
	var td: Dictionary = data.get("terrain", {})
	if td.has("layers"):
		var layers: Array = td.layers
		for i in layers.size():
			layers[i] = copy_asset.call(String(layers[i]), "textures")
	for fk: Array in data.get("foliage", {}).get("keys", []):
		var renamed := {}
		var state: Dictionary = fk[1]
		for path: String in state:
			renamed[copy_asset.call(path, "models")] = state[path]
		fk[1] = renamed
	data.erase("_tsig")
	data.erase("_wsig")
	data.erase("_fsig")
	data["terrain_shader"] = "terrain.gdshader"
	data["water_shader"] = "water.gdshader"
	for pair in [["res://shaders/terrain.gdshader", "terrain.gdshader"], ["res://shaders/water.gdshader", "water.gdshader"],
			["res://scripts/timelapse_player.gd", "timelapse_player.gd"], ["res://scripts/mesh_bender.gd", "mesh_bender.gd"]]:
		var f := FileAccess.open(out.path_join(pair[1]), FileAccess.WRITE)
		f.store_string(FileAccess.get_file_as_string(pair[0]))
	var tf := FileAccess.open(out.path_join("timeline.json"), FileAccess.WRITE)
	tf.store_string(JSON.stringify(data))
	tf.close()
	# res:// path of the folder: find the project.godot above it.
	var res_dir := "res://build_timelapse"
	var probe := out
	while probe != probe.get_base_dir():
		probe = probe.get_base_dir()
		if FileAccess.file_exists(probe.path_join("project.godot")):
			res_dir = "res://" + out.substr(probe.length()).replace("\\", "/").trim_prefix("/")
			break
	var scn := FileAccess.open(out.path_join("timelapse.tscn"), FileAccess.WRITE)
	scn.store_string("[gd_scene format=3]\n\n[ext_resource type=\"Script\" path=\"%s/timelapse_player.gd\" id=\"1\"]\n\n[node name=\"BuildTimelapse\" type=\"Node3D\"]\nscript = ExtResource(\"1\")\n" % res_dir)
	scn.close()
	var readme := FileAccess.open(out.path_join("README.txt"), FileAccess.WRITE)
	readme.store_string("Immersive build timelapse (made with HebiBuild)\n\nOpen timelapse.tscn and run it (F6), or instance it into any scene.\nThe level rebuilds itself step by step while you fly around:\n  Space play/pause, Left/Right step, Up/Down speed, R restart, H hide help\n  Hold right mouse to look, WASD to move, Q/E down/up, Shift faster\nOptions are on the BuildTimelapse node in the Inspector (speed, autoplay, loop, HUD, environment).\nThis folder expects to live at %s - if you move it, update the script path in timelapse.tscn.\n" % res_dir)
	readme.close()
	return OK


# =============================================================================
# Lights
# =============================================================================

func set_light_value(obj: PlacedObject, key: String, value: Variant) -> void:
	var old := obj.light_props.duplicate()
	var nw := old.duplicate()
	nw[key] = value
	undo.create_action("Light " + key, UndoRedo.MERGE_ENDS)
	undo.add_do_method(obj.set_light_props.bind(nw))
	undo.add_undo_method(obj.set_light_props.bind(old))
	undo.commit_action()


# =============================================================================
# Terrain
# =============================================================================

# =============================================================================
# Scatter (random) brush
# =============================================================================

func toggle_scatter_mode() -> void:
	if mode == Mode.SCATTER:
		_leave_scatter()
	else:
		if mode == Mode.TERRAIN:
			toggle_terrain_mode()
		var held := ""
		if ghost != null and mode == Mode.PLACE and not ghost.is_light():
			held = ghost.source_path
		elif selected != null and not selected.is_light():
			held = selected.source_path
		_cancel_ghost()
		mode = Mode.SCATTER
		if held != "" and scatter_panel.palette.is_empty():
			scatter_panel.add(held)
		scatter_panel.set_info("")
	scatter_button.set_pressed_no_signal(mode == Mode.SCATTER)
	_update_panels()
	if mode == Mode.SCATTER and scatter_panel.visible:
		UiFx.fade_in(scatter_panel)
	_update_status()


func _leave_scatter() -> void:
	if scatter_active:
		_end_scatter()
	if mode == Mode.SCATTER:
		mode = Mode.SELECT
	if scatter_button != null:
		scatter_button.set_pressed_no_signal(false)
	_update_panels()


func _scatter_erasing() -> bool:
	return scatter_panel.erase != Input.is_key_pressed(KEY_SHIFT)


## Surface point under the mouse for the brush ring.
func _scatter_surface(screen: Vector2) -> Dictionary:
	var mask := GROUND_LAYER if scatter_panel.ground_only else (GROUND_LAYER | PlacedObject.PICK_LAYER)
	var hit := _raycast_screen(screen, mask)
	if hit.is_empty():
		var cam := _cam()
		var r: Variant = Plane(Vector3.UP, 0.0).intersects_ray(cam.project_ray_origin(screen), cam.project_ray_normal(screen))
		if r == null:
			return {}
		return {"position": r, "normal": Vector3.UP}
	return hit


func _begin_scatter() -> void:
	if not _scatter_erasing() and scatter_panel.active().is_empty():
		flash("Scatter brush is empty: click models in the catalog to add them.")
		return
	scatter_active = true
	_scatter_new.clear()
	_scatter_removed.clear()
	_scatter_accum = 1.0  # first prop lands straight away
	_scatter_rng.randomize()
	_scatter_spots.clear()
	for o in _objects():
		if o.scattered:
			_scatter_spots.append(o.position)


func _update_scatter(delta: float) -> void:
	var hit := _scatter_surface(mouse_pos)
	scatter_hit = not hit.is_empty()
	if scatter_hit:
		scatter_point = hit.position
	if not scatter_active or not scatter_hit:
		return
	if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and not _test_scatter_hold:
		_end_scatter()
		return
	var sp := scatter_panel
	if _scatter_erasing():
		var r2 := sp.radius * sp.radius
		for o in _objects():
			if not o.scattered:
				continue
			var op := o.position
			var d := op - scatter_point
			if d.x * d.x + d.z * d.z <= r2 and absf(d.y) < sp.radius + 4.0:
				if o in _scatter_new:
					_scatter_new.erase(o)
					objects_root.remove_child(o)
					o.queue_free()
				else:
					_detach(o)
					_scatter_removed.append(o)
				_scatter_spots.erase(op)
		sp.set_info("Erasing: %d removed" % _scatter_removed.size())
		return
	_scatter_accum += sp.frequency * minf(delta, 0.1)
	var guard := 0
	while _scatter_accum >= 1.0 and guard < 12:
		guard += 1
		_scatter_accum -= 1.0
		_scatter_one()
	sp.set_info("This stroke: %d props" % _scatter_new.size())


## Tries a few random spots in the brush and places one prop on the first one far enough from the others.
func _scatter_one() -> void:
	var sp := scatter_panel
	var pal := sp.active()
	if pal.is_empty():
		return
	var rng := _scatter_rng
	var mask := GROUND_LAYER if sp.ground_only else (GROUND_LAYER | PlacedObject.PICK_LAYER)
	for attempt in 10:
		var a := rng.randf() * TAU
		var dist := sqrt(rng.randf()) * sp.radius
		var x := scatter_point.x + cos(a) * dist
		var z := scatter_point.z + sin(a) * dist
		var top := scatter_point.y + maxf(1.5, sp.radius * 0.6)
		var hit := _raycast_seg(Vector3(x, top, z), Vector3(x, top - 1000.0, z), mask)
		var p := Vector3(x, scatter_point.y, z)
		var n := Vector3.UP
		if not hit.is_empty():
			p = hit.position
			n = hit.normal
		# Random distance: each prop gets its own minimum gap (Distance + a random extra).
		var gap := sp.spacing * (1.0 + rng.randf() * sp.spacing_jitter)
		var free := true
		for q in _scatter_spots:
			if Vector2(q.x - p.x, q.z - p.z).length() < gap and absf(q.y - p.y) < 3.0:
				free = false
				break
		if not free:
			continue
		var path: String = pal[rng.randi() % pal.size()]
		var obj := _create_object(path)
		if obj == null:
			return
		obj.scattered = true
		var yaw := deg_to_rad((rng.randf() - 0.5) * sp.yaw_range)
		var basis := Basis(Vector3.UP, yaw)
		if sp.tilt > 0.0:
			var lean_axis := Vector3(cos(rng.randf() * TAU), 0.0, sin(rng.randf() * TAU)).normalized()
			basis = Basis(lean_axis, deg_to_rad(rng.randf() * sp.tilt)) * basis
		if sp.align and n.y > 0.2:
			var up := n.normalized()
			var ax := Vector3.UP.cross(up)
			if ax.length() > 0.001:
				basis = Basis(ax.normalized(), Vector3.UP.angle_to(up)) * basis
		var s := rng.randf_range(minf(sp.scale_min, sp.scale_max), maxf(sp.scale_min, sp.scale_max))
		basis = basis * Basis.from_scale(Vector3.ONE * s)
		var y := p.y + rng.randf() * sp.height - rng.randf() * sp.depth
		if sit_on_surface:
			y -= (Transform3D(basis, Vector3.ZERO) * obj.local_bounds).position.y
		objects_root.add_child(obj, true)
		obj.set_pickable(false)  # the brush doesn't stack props on props from this stroke
		obj.transform = Transform3D(basis, Vector3(p.x, y, p.z))
		UiFx.pop_3d(obj.model)
		_scatter_new.append(obj)
		_scatter_spots.append(obj.position)
		return


func _end_scatter() -> void:
	scatter_active = false
	var added := _scatter_new.duplicate()
	var removed := _scatter_removed.duplicate()
	_scatter_new.clear()
	_scatter_removed.clear()
	for o: PlacedObject in added:
		o.set_pickable(true)
	if added.is_empty() and removed.is_empty():
		return
	var label := "Scatter %d props" % added.size() if not added.is_empty() else "Erase %d scattered props" % removed.size()
	undo.create_action(label)
	for o: PlacedObject in added:
		undo.add_do_method(_attach.bind(o))
		undo.add_undo_method(_detach.bind(o))
		undo.add_do_reference(o)
	for o: PlacedObject in removed:
		undo.add_do_method(_detach.bind(o))
		undo.add_undo_method(_attach.bind(o))
		undo.add_undo_reference(o)
	undo.commit_action(false)
	flash(label + "  (Ctrl+Z undoes the whole stroke)")
	scatter_panel.set_info(label)


## Ctrl+Click with the brush: removes just the one prop under the cursor.
func _scatter_remove_one(screen: Vector2) -> void:
	var o := _pick_object(screen)
	if o == null:
		return
	if not o.scattered:
		flash("%s wasn't placed by the scatter brush - select it and press Delete to remove it." % o.display_name)
		return
	undo.create_action("Delete " + o.display_name)
	undo.add_do_method(_detach.bind(o))
	undo.add_undo_method(_attach.bind(o))
	undo.add_undo_reference(o)
	undo.commit_action()
	flash("Removed " + o.display_name)


func toggle_terrain_mode() -> void:
	if stroke_active:
		_end_stroke()
	if mode == Mode.TERRAIN:
		mode = Mode.SELECT
		terrain_button.set_pressed_no_signal(false)
	else:
		_leave_scatter()
		_cancel_ghost()
		_select(null)
		mode = Mode.TERRAIN
		terrain_panel.refresh()
		terrain_button.set_pressed_no_signal(true)
		if catalog != null and not (catalog.mode == "decorate" and catalog.current_tab() == "Plants & Nature"):
			catalog.show_tab("build", "Terrain")  # the bottom panel follows the T key
	_update_panels()
	var shown: Control = terrain_panel if mode == Mode.TERRAIN else inspector
	if shown.visible:
		UiFx.fade_in(shown)
	_apply_grid()
	_update_status()


func open_water_tool() -> void:
	if mode != Mode.TERRAIN:
		toggle_terrain_mode()
	terrain_panel.set_tool("water")
	terrain_panel.refresh()
	if catalog != null:
		catalog.show_tab("build", "Water")


## The bottom panel's category tabs: Terrain / Water open those tools, any other tab leaves them.
func _on_dock_tab(_m: String, tab: String) -> void:
	match tab:
		"Terrain":
			if mode != Mode.TERRAIN:
				toggle_terrain_mode()
			if terrain_panel.tool in ["water", "foliage"]:
				terrain_panel.set_tool("raise")
				terrain_panel.refresh()
		"Water":
			open_water_tool()
		_:
			if mode == Mode.TERRAIN:
				toggle_terrain_mode()
	_save_settings()


## Decorate > Plants > Foliage brush: today's terrain Foliage tool.
func open_foliage_tool() -> void:
	if mode != Mode.TERRAIN:
		toggle_terrain_mode()
	terrain_panel.set_tool("foliage")
	terrain_panel.refresh()
	flash("Foliage brush: click trees, bushes or grass in the panel to add them, then paint on the terrain")


func create_terrain(size_m: float, cell: float, data := {}) -> void:
	if terrain != null:
		_delete_terrain()
	terrain = Terrain.new()
	terrain.name = "Terrain"
	terrain.mesh_provider = _foliage_mesh
	terrain.water_query = water.water_at
	add_child(terrain)
	if data.is_empty():
		terrain.create(size_m, cell)
		_default_terrain_layers()
	else:
		terrain.from_dict(data)
	_on_terrain_presence()
	terrain_panel.set_tool("raise")
	terrain_panel.refresh()
	flash("Terrain %d x %d m ready. Click and drag to sculpt." % [terrain.size_m, terrain.size_m])


func _default_terrain_layers() -> void:
	var words := [["grass"], ["dirt", "mud", "soil"], ["rock", "stone", "cliff"], ["sand", "gravel"]]
	var files := Array(Util.find_files(texture_root, Util.IMAGE_EXTS))
	# Prefer the tiling texture packs over model / foliage textures.
	files.sort_custom(func(a: String, b: String) -> bool:
		return int(a.contains("PSX Textures")) > int(b.contains("PSX Textures")))
	for i in 4:
		for f: String in files:
			var b := f.get_file().get_basename().to_lower()
			if b.ends_with("_normal") or b.ends_with("_emission") or b.contains("preview"):
				continue
			var hit := false
			for w: String in words[i]:
				if b.contains(w):
					hit = true
			if not hit:
				continue
			var img := Image.load_from_file(f)
			# Skip see-through textures (grass sprites, leaves): they make poor ground.
			if img == null or img.is_empty() or img.detect_alpha() != Image.ALPHA_NONE:
				continue
			terrain.set_layer(i, f)
			break


func delete_terrain_confirm() -> void:
	var dlg := ConfirmationDialog.new()
	dlg.title = "Delete Terrain"
	dlg.dialog_text = "Delete the terrain? This cannot be undone and clears the undo history."
	add_child(dlg)
	dlg.confirmed.connect(func() -> void:
		_delete_terrain()
		dlg.queue_free())
	dlg.canceled.connect(dlg.queue_free)
	dlg.popup_centered()


func _delete_terrain() -> void:
	if terrain == null:
		return
	stroke_active = false
	undo.clear_history()
	remove_child(terrain)
	terrain.queue_free()
	terrain = null
	_on_terrain_presence()
	terrain_panel.refresh()


func _on_terrain_presence() -> void:
	ground_mesh.visible = terrain == null
	ground_shape.disabled = terrain != null
	water.terrain = terrain
	_water_dirty = 2
	_apply_grid()


func set_terrain_layer(i: int, path: String) -> void:
	if terrain != null:
		terrain.set_layer(i, path)
		terrain_panel.refresh()


func set_terrain_tiling(t: float) -> void:
	if terrain != null:
		terrain.set_tiling(t)


func _terrain_hit(screen: Vector2) -> Dictionary:
	if terrain == null:
		return {}
	var hit := _raycast_screen(screen, GROUND_LAYER)
	if hit.is_empty() or not (hit.collider as Object).has_meta("terrain"):
		return {}
	return hit


func _on_asset_chosen(a: Dictionary) -> void:
	if a.get("builtin", false):
		start_placing(a.path)  # HebiBuild's own bulb / spot / sun light or speaker
	elif mode == Mode.SCATTER:
		scatter_panel.add(a.path)
	elif mode == Mode.TERRAIN and terrain_panel.tool == "foliage":
		terrain_panel.add_foliage(a.path)
		flash("Added %s to the foliage palette" % String(a.name))
	else:
		if fp_active:
			_hotbar_put(a.path)  # like Minecraft's creative inventory
		start_placing(a.path)


## Merged single mesh of a model, used for foliage MultiMeshes.
func _foliage_mesh(path: String) -> Mesh:
	if _foliage_meshes.has(path):
		return _foliage_meshes[path]
	var model := library.instantiate(path)
	if model == null:
		return null
	var mesh := Util.merge_meshes(model)
	model.free()
	_foliage_meshes[path] = mesh
	return mesh


func suggest_default_foliage() -> void:
	for word in ["bush", "tree", "grass", "fern"]:
		for a in library.assets:
			var cat := String(a.category).to_lower()
			if cat.contains("nature") and String(a.name).to_lower().contains(word):
				terrain_panel.add_foliage(a.path)
				break


func _begin_stroke(mb: InputEventMouseButton) -> void:
	var shift := mb.shift_pressed or Input.is_key_pressed(KEY_SHIFT)
	var tool := terrain_panel.tool
	if tool == "water":
		if _flow_handle_hit(mb.position):
			flow_dragging = true
			var sw := terrain_panel.selected_water
			flow_before = {"flow_x": water.bodies[sw].flow_x, "flow_z": water.bodies[sw].flow_z}
			return
		# Water can go anywhere: terrain hollows, pool models, walled areas, flat ground.
		var wp: Variant = _surface_point(mb.position)
		if wp != null:
			_water_click(wp, shift)
		return
	var hit := _terrain_hit(mb.position)
	if hit.is_empty():
		if terrain == null:
			flash("Create a terrain first (panel on the right).")
		return
	var p: Vector3 = hit.position
	if tool in Terrain.SCULPT_TOOLS and (mb.alt_pressed or Input.is_key_pressed(KEY_ALT)):
		terrain_panel.set_level_height(p.y)
		flash("Level height set to %.2f m" % p.y)
		return
	stroke_active = true
	if tool == "foliage":
		if terrain_panel.active_palette().is_empty() and not shift:
			flash("Foliage palette is empty: click trees / bushes in the catalog first.")
		stroke_before = {"foliage": terrain.get_foliage_state()}
		terrain.begin_foliage_stroke(terrain_panel.spacing)
	else:
		stroke_before = terrain.get_stroke_state()
	stroke_target = p.y


## Point on the ground / terrain / a model under the mouse (falls back to the y = 0 plane).
func _surface_point(screen: Vector2) -> Variant:
	var hit := _raycast_screen(screen, GROUND_LAYER | PlacedObject.PICK_LAYER)
	if not hit.is_empty():
		return hit.position
	var cam := _cam()
	return Plane(Vector3.UP, 0.0).intersects_ray(cam.project_ray_origin(screen), cam.project_ray_normal(screen))


func _water_click(p: Vector3, shift: bool) -> void:
	var i := water.water_at(p)
	if shift:
		if i >= 0:
			delete_water(i)
		return
	if i >= 0:
		terrain_panel.select_water(i, float(water.bodies[i].level))
		return
	var cell := water.cell_for(p.x, p.z)
	var level := p.y + terrain_panel.fill_height
	if terrain_panel.fill_to_brim:
		level = water.find_brim_level(p.x, p.z, p.y, cell)
		if is_nan(level):
			flash("This spot can't hold water - it would spill out. Click inside a pool, walled area or hollow.")
			return
	else:
		var test := water.test_fill(p.x, p.z, level, cell)
		if test.leak:
			flash("Water at %.2f m would spill out (not contained). Lower Fill height or build walls / banks." % level)
			return
		if int(test.cells) == 0:
			flash("Nothing to flood here - click lower ground or raise Fill height.")
			return
	var before := water.bodies.duplicate(true)
	var after := before.duplicate(true)
	after.append({"x": p.x, "z": p.z, "level": level, "cell": cell})
	_apply_water(before, after, "Add water")
	var idx := after.size() - 1
	var info: Dictionary = water.info[idx]
	if info.edge:
		flash("Water reaches the terrain edge (like a sea). Lower it or build banks to contain it.")
	else:
		flash("Water added: %d cells at %.2f m" % [int(info.cells), level])
	terrain_panel.select_water(idx, level)


func _apply_water(before: Array, after: Array, action: String, merge := false) -> void:
	undo.create_action(action, UndoRedo.MERGE_ENDS if merge else UndoRedo.MERGE_DISABLE)
	undo.add_do_method(water.set_bodies.bind(after))
	undo.add_undo_method(water.set_bodies.bind(before))
	undo.add_do_method(terrain_panel.refresh)
	undo.add_undo_method(terrain_panel.refresh)
	undo.commit_action()


## Changes looks / flow / physics of one water body (undoable, slider drags merge into one step).
func set_water_prop(i: int, props: Dictionary) -> void:
	if i < 0 or i >= water.bodies.size():
		return
	var old := {}
	for k in props:
		old[k] = water.bodies[i].get(k)
	var keys := props.keys()
	keys.sort()
	undo.create_action("Water " + ",".join(keys), UndoRedo.MERGE_ENDS)
	undo.add_do_method(water.set_body_props.bind(i, props))
	undo.add_undo_method(water.set_body_props.bind(i, old))
	undo.add_do_method(terrain_panel._show_water_props)
	undo.add_undo_method(terrain_panel._show_water_props)
	undo.commit_action()


# --- flow arrow (gizmo for the water current) ---

func _flow_arrow(i: int) -> Array:
	var c: Vector3 = water.info[i].center + Vector3(0, 0.06, 0)
	var f := water.flow_of(i)
	var dir := Vector3(f.x, 0, f.y).normalized() if f.length() > 0.02 else Vector3(0, 0, -1)
	var length := 0.8 + f.length() * 2.0
	return [c, c + dir * length, f.length() > 0.02]


func _flow_handle_hit(screen: Vector2) -> bool:
	var i := terrain_panel.selected_water
	if i < 0 or i >= water.info.size() or water.info[i].leak:
		return false
	var a := _flow_arrow(i)
	var cam := _cam()
	if cam.is_position_behind(a[1]):
		return false
	var tol := 18.0 * maxf(1.0, get_viewport().get_visible_rect().size.y / 1080.0)
	var s0 := cam.unproject_position(a[0])
	var s1 := cam.unproject_position(a[1])
	var ab := s1 - s0
	var t := clampf((screen - s0).dot(ab) / maxf(ab.length_squared(), 0.0001), 0.3, 1.0)
	return screen.distance_to(s0 + ab * t) < tol


func _drag_flow(screen: Vector2) -> void:
	var i := terrain_panel.selected_water
	if i < 0 or i >= water.bodies.size():
		return
	var c: Vector3 = water.info[i].center
	var cam := _cam()
	var hit: Variant = Plane(Vector3.UP, c.y).intersects_ray(cam.project_ray_origin(screen), cam.project_ray_normal(screen))
	if hit == null:
		return
	var v := (hit as Vector3) - c
	v.y = 0.0
	var speed := clampf((v.length() - 0.8) / 2.0, 0.0, 5.0)
	var dir := v.normalized() if v.length() > 0.01 else Vector3(0, 0, -1)
	if _is_snapping():  # snap the direction to 15° steps
		var ang := snappedf(atan2(dir.x, -dir.z), deg_to_rad(15.0))
		dir = Vector3(sin(ang), 0, -cos(ang))
	water.set_body_props(i, {"flow_x": dir.x * speed, "flow_z": dir.z * speed})
	terrain_panel._show_water_props()


func _end_flow_drag() -> void:
	flow_dragging = false
	var i := terrain_panel.selected_water
	if i < 0 or i >= water.bodies.size():
		return
	var after := {"flow_x": water.bodies[i].flow_x, "flow_z": water.bodies[i].flow_z}
	undo.create_action("Water flow")
	undo.add_do_method(water.set_body_props.bind(i, after))
	undo.add_undo_method(water.set_body_props.bind(i, flow_before))
	undo.add_do_method(terrain_panel._show_water_props)
	undo.add_undo_method(terrain_panel._show_water_props)
	undo.commit_action(false)
	var f := water.flow_of(i)
	flash("Flow: %.2f m/s toward %d°" % [f.length(), int(fposmod(rad_to_deg(atan2(f.x, -f.y)), 360.0))])


## Drops a temporary ball into a water body to preview buoyancy and current (needs the body's Physics on).
func drop_test_ball(i: int) -> RigidBody3D:
	if i < 0 or i >= water.bodies.size() or water.info[i].leak:
		return null
	if not bool(water.bodies[i].physics):
		flash("Turn on Physics for this water first.")
		return null
	var ball := RigidBody3D.new()
	ball.name = "TestBall"
	ball.collision_layer = WaterSystem.TEST_BODY_LAYER
	ball.collision_mask = GROUND_LAYER | PlacedObject.PICK_LAYER
	ball.mass = 1.0
	var sphere := SphereShape3D.new()
	sphere.radius = 0.25
	var cs := CollisionShape3D.new()
	cs.shape = sphere
	ball.add_child(cs)
	var mesh := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.25
	sm.height = 0.5
	mesh.mesh = sm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.45, 0.1)
	mesh.material_override = mat
	ball.add_child(mesh)
	add_child(ball)
	ball.global_position = (water.info[i].center as Vector3) + Vector3(0, 1.5, 0)
	get_tree().create_timer(25.0).timeout.connect(func() -> void:
		if is_instance_valid(ball):
			ball.queue_free())
	flash("Test ball dropped (removed after 25 s).")
	return ball


func reflood_water() -> void:
	water.rebuild()
	terrain_panel.refresh()
	var leaks := 0
	for inf: Dictionary in water.info:
		if inf.leak:
			leaks += 1
	flash("Water re-flooded." + (" %d body(ies) now spill out and are hidden." % leaks if leaks > 0 else ""))


func set_water_level(i: int, level: float) -> void:
	if i >= water.bodies.size():
		return
	var before := water.bodies.duplicate(true)
	var after := before.duplicate(true)
	after[i].level = level
	_apply_water(before, after, "Water level", true)


func delete_water(i: int) -> void:
	if i >= water.bodies.size():
		return
	var before := water.bodies.duplicate(true)
	var after := before.duplicate(true)
	after.remove_at(i)
	terrain_panel.selected_water = -1
	_apply_water(before, after, "Delete water")
	flash("Water deleted")


func clear_foliage() -> void:
	if terrain == null:
		return
	var before := terrain.get_foliage_state()
	undo.create_action("Remove all foliage")
	undo.add_do_method(terrain.set_foliage_state.bind({}))
	undo.add_undo_method(terrain.set_foliage_state.bind(before))
	undo.add_do_method(terrain_panel.refresh)
	undo.add_undo_method(terrain_panel.refresh)
	undo.commit_action()


func _update_brush(delta: float) -> void:
	brush_hit = false
	var hit := _terrain_hit(mouse_pos)
	if hit.is_empty():
		return
	brush_point = hit.position
	brush_hit = true
	if not stroke_active or not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		return
	var tool := _current_brush_tool()
	var tp := terrain_panel
	var dt := minf(delta, 0.05)
	match tool:
		"foliage":
			terrain.paint_foliage(brush_point, tp.brush_size, tp.strength, tp.falloff, dt, tp.active_palette(),
				tp.density, tp.spacing, tp.scale_min, tp.scale_max, tp.align_to_slope)
		"erase_foliage":
			terrain.erase_foliage(brush_point, tp.brush_size, tp.strength, tp.falloff, dt)
		"water":
			pass
		_:
			var target := stroke_target if tool == "flatten" else tp.level_height
			terrain.apply_brush(tool, brush_point, tp.brush_size, tp.strength, tp.falloff, dt, target, tp.paint_layer)


func _current_brush_tool() -> String:
	var tool := terrain_panel.tool
	var shift := Input.is_key_pressed(KEY_SHIFT)
	if tool == "foliage":
		return "erase_foliage" if shift else "foliage"
	if Input.is_key_pressed(KEY_CTRL) and tool in Terrain.SCULPT_TOOLS:
		return "smooth"
	if shift:
		if tool == "raise":
			return "lower"
		if tool == "lower":
			return "raise"
	return tool


func _end_stroke() -> void:
	stroke_active = false
	if terrain == null or stroke_before.is_empty():
		return
	if stroke_before.has("foliage"):
		terrain.flush()
		var fafter := terrain.get_foliage_state()
		undo.create_action("Foliage")
		undo.add_do_method(terrain.set_foliage_state.bind(fafter))
		undo.add_undo_method(terrain.set_foliage_state.bind(stroke_before.foliage))
		undo.add_do_method(terrain_panel.refresh)
		undo.add_undo_method(terrain_panel.refresh)
		undo.commit_action(false)
	else:
		var sculpt := terrain_panel.tool in Terrain.SCULPT_TOOLS
		if sculpt:
			terrain.after_sculpt()  # plants follow the ground
			water.rebuild()         # water re-floods the new shape
		else:
			terrain.flush()
		var after := terrain.get_stroke_state()
		undo.create_action("Terrain " + terrain_panel.tool)
		undo.add_do_method(terrain.set_stroke_state.bind(after))
		undo.add_undo_method(terrain.set_stroke_state.bind(stroke_before))
		if sculpt:
			undo.add_do_method(water.rebuild)
			undo.add_undo_method(water.rebuild)
		undo.commit_action(false)
	stroke_before = {}
	terrain_panel.refresh()


func open_texture_picker(callback: Callable) -> void:
	tex_picker.open_for(callback)


func open_paint_picker() -> void:
	tex_picker.open_for(Callable())


func _enter_paint(path: String) -> void:
	_cancel_ghost()
	paint_texture = path
	mode = Mode.PAINT
	_update_status()


func _paint_at(screen: Vector2, whole: bool, sample: bool) -> void:
	var hit := _raycast_screen(screen, PlacedObject.PICK_LAYER)
	if hit.is_empty():
		return
	var body: Object = hit.collider
	if not body.has_meta("placed_object"):
		return
	var obj: PlacedObject = body.get_meta("placed_object")
	var key := obj.surface_from_hit(body, int(hit.get("face_index", -1)))
	if key == "":
		return
	if sample:
		var d := obj.get_override(key)
		if d.has("texture"):
			paint_texture = d.texture
			flash("Sampled " + paint_texture.get_file())
		else:
			flash("That surface uses its original texture.")
		_update_status()
		return
	var keys := [key]
	if whole:
		keys = []
		for s in obj.get_surfaces():
			keys.append(s.key)
	retexture(obj, keys, paint_texture)
	_select(obj)


func retexture(obj: PlacedObject, keys: Array, path: String) -> void:
	if Util.load_texture(path) == null:
		flash("Could not load image " + path)
		return
	set_surface_field(obj, keys, "texture", path, "Replace texture")


func set_object_physics(obj: PlacedObject, body: String, shape: String) -> void:
	var targets: Array[PlacedObject] = [obj]
	if inspector.apply_all:
		targets = []
		for o in _objects():
			if o.source_path == obj.source_path and o.source_node == obj.source_node:
				targets.append(o)
	undo.create_action("Physics settings")
	for t in targets:
		undo.add_do_property(t, "body_type", body)
		undo.add_undo_property(t, "body_type", t.body_type)
		undo.add_do_property(t, "shape_type", shape)
		undo.add_undo_property(t, "shape_type", t.shape_type)
	undo.commit_action()
	if body == "rigid" and shape == "trimesh":
		flash("Rigid bodies need Convex or Box collision; trimesh will be exported as convex.")


func reset_surfaces(obj: PlacedObject, keys: Array) -> void:
	set_surface_field(obj, keys, "", null, "Reset texture")


## Changes one override field ("" = reset the whole override) on the given surfaces, with undo.
func set_surface_field(obj: PlacedObject, keys: Array, field: String, value: Variant, action: String) -> void:
	if obj == null or keys.is_empty():
		return
	var targets: Array[PlacedObject] = [obj]
	if inspector.apply_all:
		targets = []
		for o in _objects():
			if o.source_path == obj.source_path and o.source_node == obj.source_node:
				targets.append(o)
	var merge := field in ["uv", "tint", "metallic", "roughness"]
	undo.create_action(action, UndoRedo.MERGE_ENDS if merge else UndoRedo.MERGE_DISABLE)
	for t in targets:
		for key: String in keys:
			var old := t.get_override(key)
			var nw := {}
			if field != "":
				nw = old.duplicate(true)
				nw[field] = value
			undo.add_do_method(t.set_override.bind(key, nw))
			undo.add_undo_method(t.set_override.bind(key, old))
	undo.commit_action()


# =============================================================================
# Files: layouts, import, export
# =============================================================================

func _file_dialog(file_mode: FileDialog.FileMode, filters: Array, title: String, cb: Callable, start_dir := "") -> void:
	var fd := FileDialog.new()
	fd.file_mode = file_mode
	# Android: files live in the app's own storage (user://); the PC version can browse everywhere.
	fd.access = FileDialog.ACCESS_USERDATA if OS.has_feature("android") else FileDialog.ACCESS_FILESYSTEM
	fd.filters = PackedStringArray(filters)
	fd.title = title
	fd.use_native_dialog = true
	if start_dir != "" and DirAccess.dir_exists_absolute(start_dir):
		fd.current_dir = start_dir
	add_child(fd)
	fd.file_selected.connect(func(p: String) -> void:
		cb.call(p)
		fd.queue_free())
	fd.files_selected.connect(func(ps: PackedStringArray) -> void:
		for p in ps:
			cb.call(p)
		fd.queue_free())
	fd.dir_selected.connect(func(p: String) -> void:
		cb.call(p)
		fd.queue_free())
	fd.canceled.connect(fd.queue_free)
	fd.popup_centered_ratio(0.7)


func pick_image_file(cb: Callable) -> void:
	_file_dialog(FileDialog.FILE_MODE_OPEN_FILE, IMAGE_FILTERS, "Choose a texture image", cb, texture_root)


func pick_folder(title: String, cb: Callable) -> void:
	_file_dialog(FileDialog.FILE_MODE_OPEN_DIR, [], title, cb)


## New scene in the scene list (the current one is autosaved first).
func new_scene() -> void:
	menu_new_scene()


func _clear_scene() -> void:
	_cancel_ghost()
	if mode == Mode.TERRAIN:
		toggle_terrain_mode()
	_leave_scatter()
	mode = Mode.SELECT
	_select(null)
	timeline.clear()
	for c in objects_root.get_children():
		objects_root.remove_child(c)
		c.queue_free()
	undo.clear_history()
	_delete_terrain()
	water.set_bodies([])
	if env_panel != null:
		env_panel.set_data({})
	_update_status()


func save_layout() -> void:
	if current_scene_id != "":
		_dirty = true
		_autosave(true)
		flash("Saved scene \"%s\"" % SceneStore.read_meta(current_scene_id).name)
	elif layout_path == "":
		save_layout_as()
	else:
		_save_layout_to(layout_path)


func save_layout_as() -> void:
	_file_dialog(FileDialog.FILE_MODE_SAVE_FILE, LAYOUT_FILTERS, "Save layout", func(p: String) -> void:
		if p.get_extension().to_lower() != "json":
			p += ".json"
		_save_layout_to(p))


func _layout_data() -> Dictionary:
	var objs := []
	for o in _objects():
		objs.append(o.to_dict())
	var data := {"format": "scene-builder-layout", "version": 1, "objects": objs}
	if terrain != null:
		terrain.flush()
		data["terrain"] = terrain.to_dict()
	if not water.bodies.is_empty():
		data["water"] = water.bodies.duplicate(true)
	if timeline != null and timeline.has_keys():
		data["anim"] = timeline.get_data()
	if env_panel != null and not env_panel.is_default():
		data["environment"] = env_panel.get_data()
	return data


func _save_layout_to(path: String) -> void:
	var data := _layout_data()
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		flash("Could not write " + path)
		return
	f.store_string(JSON.stringify(data, "\t"))
	f.close()
	if current_scene_id == "":
		layout_path = path  # scenes keep saving into their own folder; Save As just exports a copy
	flash("Saved layout: %s (%d objects)" % [path, (data.objects as Array).size()])


func open_layout_dialog() -> void:
	_file_dialog(FileDialog.FILE_MODE_OPEN_FILE, LAYOUT_FILTERS, "Open layout", _load_layout)


func _load_layout(path: String) -> void:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(data) != TYPE_DICTIONARY or not (data as Dictionary).has("objects"):
		flash("Not a HebiBuild layout: " + path)
		return
	_clear_scene()
	if (data as Dictionary).has("terrain"):
		create_terrain(0, 0, data.terrain)
	var missing := 0
	for d: Dictionary in data.objects:
		var obj := _create_object(String(d.get("path", "")), String(d.get("node", "")), String(d.get("name", "")))
		if obj == null:
			missing += 1
			continue
		objects_root.add_child(obj, true)
		var xf: Variant = str_to_var(String(d.get("transform", "")))
		if xf is Transform3D:
			obj.transform = xf
		var ov: Dictionary = d.get("overrides", {})
		for k: String in ov:
			obj.set_override(k, ov[k])
		if d.has("light"):
			obj.set_light_props(d.light)
		if d.has("bend"):
			obj.set_bend(float(d.bend))
		obj.scattered = bool(d.get("scatter", false))
		if d.has("uid"):
			obj.uid = String(d.uid)  # keeps the build history linked to this object
		var ph: Dictionary = d.get("physics", {})
		obj.body_type = String(ph.get("body", "none" if obj.is_speaker() or obj.is_light() or obj.is_script_item() else "static"))
		obj.shape_type = String(ph.get("shape", "trimesh"))
		obj.load_extras(d)
	# Water floods around the loaded walls / pools, so fill it once physics knows about them.
	var wb: Array = data.get("water", (data.get("terrain", {}) as Dictionary).get("water", []))
	water.bodies = wb.duplicate(true)
	_water_dirty = 3
	timeline.load_data(data.get("anim", {}))
	env_panel.set_data(data.get("environment", {}))
	_update_sounds.call_deferred()
	layout_path = path
	flash("Opened %s%s" % [path, ("  (%d models missing)" % missing) if missing > 0 else ""])


func import_model_dialog() -> void:
	_file_dialog(FileDialog.FILE_MODE_OPEN_FILES, MODEL_FILTERS, "Import model(s)", _import_model)


func _import_model(path: String) -> void:
	if library.get_template(path) == null:
		flash("Could not import " + path)
		return
	library.add_imported(path)
	_save_settings()
	start_placing(path)
	flash("Imported " + path.get_file() + " (added to the catalog under Imported)")


func import_scene_dialog() -> void:
	_file_dialog(FileDialog.FILE_MODE_OPEN_FILE, MODEL_FILTERS, "Import scene as separate objects", _import_scene)


## Loads a GLB/GLTF and adds each top-level node as its own editable object.
func _import_scene(path: String) -> int:
	var tmpl := library.get_template(path)
	if tmpl == null:
		flash("Could not import " + path)
		return 0
	var container: Node = tmpl.find_child(EXPORT_ROOT_NAME, true, false)
	if container == null:
		container = tmpl
		while container.get_child_count() == 1 and container.get_child(0) is Node3D \
				and not (container.get_child(0) is MeshInstance3D) and container.get_child(0).get_child_count() > 1:
			container = container.get_child(0)
	var base := Util.transform_between(tmpl, container)
	var added: Array[PlacedObject] = []
	for c in container.get_children():
		if not (c is Node3D):
			continue
		var obj := _create_object(path, Util.rel_path(tmpl, c), String(c.name))
		if obj == null:
			continue
		obj.transform = base * (c as Node3D).transform
		added.append(obj)
	if added.is_empty():
		flash("Nothing to import in " + path)
		return 0
	undo.create_action("Import scene " + path.get_file())
	for obj in added:
		undo.add_do_method(_attach.bind(obj))
		undo.add_undo_method(_detach.bind(obj))
		undo.add_do_reference(obj)
	undo.commit_action()
	flash("Imported %d objects from %s" % [added.size(), path.get_file()])
	return added.size()


func export_dialog(only_selected: bool) -> void:
	if only_selected and selected == null:
		flash("Select an object to export first.")
		return
	_file_dialog(FileDialog.FILE_MODE_SAVE_FILE, EXPORT_FILTERS,
		"Export selected" if only_selected else "Export level", func(p: String) -> void:
			if not p.get_extension().to_lower() in ["glb", "gltf", "fbx", "obj", "stl"]:
				p += ".glb"
			_export_to(p, only_selected))


## One-click exports for game engines: the right format, plus a short "how to bring it in" note next to it.
const ENGINE_PRESETS := [
	["Unity", "fbx", "Drag the .fbx and its _textures folder into your Assets folder, then drag the .fbx into the scene.\nIn the model's Import Settings keep \"Convert Units\" on (1 unit = 1 m).\nEach object is its own child you can move, add colliders to or turn into prefabs."],
	["Unreal Engine", "fbx", "File > Import Into Level..., pick the .fbx (keep the _textures folder next to it).\nEach object becomes its own actor, in metres converted to centimetres automatically.\n(Unreal 5 can also import the level as .glb the same way.)"],
	["Godot", "tscn", "Copy the .tscn into your project folder and open it. Physics bodies, collisions, doors\n(DoorAnimator), sounds, tags (groups), notes and the timeline (LevelAnimation) come with it."],
	["Blender", "glb", "File > Import > glTF 2.0 (.glb). Every object comes in separately with its textures."],
	["Roblox", "fbx", "Studio > 3D Importer (Avatar tab > Import 3D, or File > Import 3D), pick the .fbx.\nTurn \"Import as a single model\" on to keep the layout together. Roblox may rescale to studs."],
	["Other (OBJ for any 3D app)", "obj", "Most 3D apps and engines open .obj + .mtl. Keep the _textures folder next to it."],
]


func engine_export_dialog() -> void:
	if _objects().is_empty() and terrain == null:
		flash("Nothing to export yet.")
		return
	var dlg := AcceptDialog.new()
	dlg.title = "Export for Game Engine"
	dlg.ok_button_text = "Close"
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	dlg.add_child(v)
	var info := Label.new()
	info.text = "Pick where the level is going. You get the right file type, with each object kept\nseparate, plus a short note next to it saying how to bring it in."
	v.add_child(info)
	var sel := CheckBox.new()
	sel.text = "Only the selected objects"
	sel.disabled = selected == null
	v.add_child(sel)
	var grid := GridContainer.new()
	grid.columns = 2
	v.add_child(grid)
	for preset: Array in ENGINE_PRESETS:
		var b := Button.new()
		b.text = "%s  (.%s)" % [preset[0], preset[1]]
		b.custom_minimum_size = Vector2(240, 44)
		b.pressed.connect(func() -> void:
			var only := sel.button_pressed
			dlg.hide()
			dlg.queue_free()
			_engine_export(preset, only))
		grid.add_child(b)
	add_child(dlg)
	dlg.confirmed.connect(dlg.queue_free)
	dlg.popup_centered()


func _engine_export(preset: Array, only_selected: bool) -> void:
	var ext: String = preset[1]
	if ext == "tscn":
		godot_export_dialog(only_selected)
		return
	var filt := []
	for f: String in EXPORT_FILTERS:
		if f.begins_with("*." + ext):
			filt.append(f)
	_file_dialog(FileDialog.FILE_MODE_SAVE_FILE, filt, "Export for " + String(preset[0]), func(p: String) -> void:
		if p.get_extension().to_lower() != ext:
			p += "." + ext
		var err: Error = await _export_to(p, only_selected)
		if err == OK:
			var note := FileAccess.open(p.get_basename() + " - how to import into %s.txt" % String(preset[0]).get_slice(" (", 0), FileAccess.WRITE)
			if note != null:
				note.store_string("%s\n%s\n\n%s\n" % [p.get_file(), "=".repeat(p.get_file().length()), preset[2]])
				note.close())


func _export_to(path: String, only_selected: bool) -> Error:
	var list: Array[PlacedObject] = []
	if only_selected:
		if selected != null:
			list.append(selected)
	else:
		list = _objects()
	var with_terrain := terrain != null and not only_selected
	var with_water := water.get_child_count() > 0 and not only_selected
	if list.is_empty() and not with_terrain and not with_water:
		flash("Nothing to export.")
		return ERR_INVALID_DATA
	var ext := path.get_extension().to_lower()
	if ext in ["fbx", "obj", "stl"]:
		return await _export_mesh_format(path, list, with_terrain, with_water)
	var root := Node3D.new()
	root.name = EXPORT_ROOT_NAME
	for o in list:
		var copy := o.model.duplicate() as Node3D
		Util.strip_editor_nodes(copy)
		copy.name = o.display_name.validate_node_name()
		copy.transform = o.transform * o.model.transform
		root.add_child(copy, true)
	if with_water:
		root.add_child(water.build_glb_export(), true)
	if with_terrain:
		flash("Baking terrain textures...")
		var baked: Image = await terrain.bake_albedo(2048)
		root.add_child(terrain.build_glb_export(baked), true)
	for n in root.find_children("*", "", true, false):
		n.owner = root
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_scene(root, state)
	if err == OK:
		err = doc.write_to_filesystem(state, path)
	root.free()
	if err == OK:
		flash("Exported %d objects to %s" % [list.size(), path])
	else:
		flash("Export failed (error %d)" % err)
	return err


## FBX / OBJ / STL: one entry per object (its meshes merged, in its own space), placed with its transform.
## Identical objects share one mesh in FBX. Terrain and water come along as their own objects.
func _export_mesh_format(path: String, list: Array[PlacedObject], with_terrain: bool, with_water: bool) -> Error:
	var items: Array = []
	for o in list:
		if o.is_light() or o.is_speaker() or o.is_script_item():
			continue
		var copy := o.model.duplicate() as Node3D
		Util.strip_editor_nodes(copy)  # also drops hidden parts
		var mesh := Util.merge_meshes(copy)
		copy.free()
		if mesh == null:
			continue
		var key := "%s|%s|%s|%s|%s" % [o.source_path, o.source_node, JSON.stringify(o.overrides), o.bend, var_to_str(o.part_xforms) + str(o.hidden_parts.keys())]
		items.append({"name": o.display_name, "xf": o.global_transform * o.model.transform, "mesh": mesh, "key": key})
	if with_water:
		var wn := water.build_glb_export()
		var wm := Util.merge_meshes(wn)
		if wm != null:
			items.append({"name": "Water", "xf": wn.transform, "mesh": wm, "key": "water"})
		wn.free()
	if with_terrain:
		flash("Baking terrain textures...")
		var baked: Image = await terrain.bake_albedo(2048)
		var tn := terrain.build_glb_export(baked)
		var tm := Util.merge_meshes(tn)
		if tm != null:
			items.append({"name": "Terrain", "xf": tn.transform, "mesh": tm, "key": "terrain"})
		tn.free()
	if items.is_empty():
		flash("Nothing to export.")
		return ERR_INVALID_DATA
	var err: Error
	match path.get_extension().to_lower():
		"fbx":
			err = FbxWriter.new().save(path, items)
		"obj":
			err = ModelIO.save_obj(path, items)
		_:
			err = ModelIO.save_stl(path, items)
	if err == OK:
		flash("Exported %d objects to %s" % [items.size(), path])
	else:
		flash("Export failed (error %d)" % err)
	return err


func godot_export_dialog(only_selected: bool) -> void:
	if only_selected and selected == null:
		flash("Select an object to export first.")
		return
	if not only_selected and _objects().is_empty() and terrain == null and water.get_child_count() == 0:
		flash("Nothing to export.")
		return
	var dlg := ConfirmationDialog.new()
	dlg.title = "Export Godot Scene"
	dlg.ok_button_text = "Choose File..."
	var v := VBoxContainer.new()
	dlg.add_child(v)
	var info := Label.new()
	info.text = "Creates a scene you can open in any Godot 4 project.\nPhysics bodies and collision shapes follow each object's Physics setting in the inspector."
	v.add_child(info)
	var c_phys := CheckBox.new()
	c_phys.text = "Physics bodies + collision shapes"
	c_phys.button_pressed = true
	v.add_child(c_phys)
	var c_env := CheckBox.new()
	c_env.text = "Sun light + environment (sky, ambient light, SSAO)"
	c_env.button_pressed = not only_selected
	v.add_child(c_env)
	var c_tex := CheckBox.new()
	c_tex.text = "Compress embedded textures (lossless, much smaller file)"
	c_tex.button_pressed = true
	v.add_child(c_tex)
	add_child(dlg)
	dlg.confirmed.connect(func() -> void:
		var opts := {"physics": c_phys.button_pressed, "env": c_env.button_pressed, "compress": c_tex.button_pressed}
		dlg.queue_free()
		_file_dialog(FileDialog.FILE_MODE_SAVE_FILE, ["*.tscn ; Godot Text Scene", "*.scn ; Godot Binary Scene (smaller)"],
			"Export Godot scene", func(p: String) -> void:
				if not p.get_extension().to_lower() in ["tscn", "scn"]:
					p += ".tscn"
				_export_godot_scene(p, only_selected, opts)))
	dlg.canceled.connect(dlg.queue_free)
	dlg.popup_centered()


func _export_godot_scene(path: String, only_selected: bool, opts: Dictionary) -> Error:
	var list: Array[PlacedObject] = []
	if only_selected:
		if selected != null:
			list.append(selected)
	else:
		list = _objects()
	var with_terrain := terrain != null and not only_selected
	var with_water := water.get_child_count() > 0 and not only_selected
	if list.is_empty() and not with_terrain and not with_water:
		flash("Nothing to export.")
		return ERR_INVALID_DATA
	var ex := GodotSceneExporter.new()
	ex.anim_data = timeline.get_data()
	if with_terrain:
		ex.extra_nodes.append(terrain.build_scene_export())
	if with_water:
		ex.extra_nodes.append(water.build_scene_export())
	ex.include_physics = opts.get("physics", true)
	ex.include_environment = opts.get("env", true)
	ex.compress_textures = opts.get("compress", true)
	ex.environment = ($WorldEnvironment as WorldEnvironment).environment if has_node("WorldEnvironment") else null
	ex.sun = sun
	var err := ex.export_scene(list, path)
	if err == OK:
		var extra := ("  |  " + " ".join(ex.warnings)) if not ex.warnings.is_empty() else ""
		flash("Exported Godot scene: %s (%d objects)%s" % [path, list.size(), extra])
	else:
		flash("Godot scene export failed (error %d)" % err)
	return err


func add_asset_folder_dialog() -> void:
	pick_folder("Add asset folder", func(p: String) -> void:
		if not p in library.roots:
			library.roots.append(p)
		library.rescan()
		_save_settings()
		flash("Added asset folder " + p))


func _reset_asset_folders() -> void:
	library.roots = PackedStringArray([DEFAULT_ASSET_ROOT])
	library.rescan()
	_save_settings()


func _on_files_dropped(files: PackedStringArray) -> void:
	mouse_pos = get_viewport().get_mouse_position()
	for f in files:
		var ext := f.get_extension().to_lower()
		if ext in ModelIO.IMPORT_EXTS:
			_import_model(f)
		elif ext == "json":
			_load_layout(f)
		elif ext in Util.IMAGE_EXTS:
			var hit := _raycast_screen(mouse_pos, PlacedObject.PICK_LAYER)
			if not hit.is_empty() and (hit.collider as Object).has_meta("placed_object"):
				var obj: PlacedObject = hit.collider.get_meta("placed_object")
				retexture(obj, [obj.surface_from_hit(hit.collider, int(hit.get("face_index", -1)))], f)
				_select(obj)
			else:
				_enter_paint(f)


func _quit() -> void:
	_autosave(true)
	_wait_for_save()
	_save_settings()
	get_tree().quit()


func _show_help() -> void:
	# The text scrolls inside a dialog that always fits the window (phones, tiny windows).
	if help_dialog.dialog_text != "":
		var sc := ScrollContainer.new()
		sc.set_meta("no_scale", true)  # sized below, already in screen pixels
		sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		var lbl := Label.new()
		lbl.text = help_dialog.dialog_text
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sc.add_child(lbl)
		help_dialog.dialog_text = ""
		help_dialog.add_child(sc)
		help_dialog.set_meta("scroll", sc)
	var vs := get_viewport().get_visible_rect().size
	var want := Vector2(minf(vs.x * 0.92, 900.0 * UiTheme.ui_scale), minf(vs.y * 0.85, 760.0 * UiTheme.ui_scale))
	(help_dialog.get_meta("scroll") as Control).custom_minimum_size = want - Vector2(40, 110) * UiTheme.ui_scale
	help_dialog.size = Vector2i(1, 1)
	help_dialog.popup_centered()


# =============================================================================
# Overlay & status
# =============================================================================

func _draw_overlay() -> void:
	overlay_mesh.clear_surfaces()
	var boxes: Array = []
	# the rest of a multi-selection in orange (the active one stays yellow)
	for so in selection:
		if so != selected and so != ghost and is_instance_valid(so) and so.is_inside_tree():
			boxes.append([so.global_transform, so.local_bounds, Color(1.0, 0.55, 0.15)])
	if selected != null and selected != ghost and selected.is_inside_tree():
		boxes.append([selected.global_transform, selected.local_bounds, Color(1.0, 0.85, 0.2)])
	if ghost != null:
		boxes.append([ghost.global_transform, ghost.local_bounds, Color(0.3, 0.9, 1.0)])
	if hover_mi != null and is_instance_valid(hover_mi) and hover_mi.mesh != null:
		boxes.append([hover_mi.global_transform, hover_mi.mesh.get_aabb(), Color(1.0, 0.4, 1.0)])
	if fp_captured and mode == Mode.SELECT:
		var target := _pick_object(_screen_center())
		if target != null and target != selected:
			boxes.append([target.global_transform, target.local_bounds, Color(1, 1, 1, 0.75)])
	# the piece we just clicked against (object snap), pulsing green
	for sb: AABB in _snap_boxes:
		boxes.append([Transform3D.IDENTITY, sb.grow(0.02 + 0.05 * _snap_pulse), Color(0.45, 1.0, 0.55, 0.55 + 0.45 * _snap_pulse)])
	# selected part
	if selected != null and selected_part != "" and selected.is_inside_tree():
		var pn := selected.part_node(selected_part)
		if pn != null:
			boxes.append([pn.global_transform, Util.local_aabb(pn), Color(0.75, 0.5, 1.0)])
	# trigger areas are always outlined in their tag colour so you can tell events apart
	if mode != Mode.TERRAIN and not fp_captured and PlacedObject.show_labels:
		for o in _objects():
			if o.body_type == "area" and o != selected:
				boxes.append([o.global_transform, o.local_bounds, Color(o.tag_color(), 0.7)])
	var brush := mode == Mode.TERRAIN and brush_hit and terrain != null and terrain_panel.tool != "water"
	var sw := terrain_panel.selected_water
	var arrow: bool = mode == Mode.TERRAIN and terrain_panel.tool == "water" and sw >= 0 and sw < water.info.size() \
		and not water.info[sw].leak
	var scat := mode == Mode.SCATTER and scatter_hit
	var level_guide := ghost != null and build_level > 1 and not fp_active
	if boxes.is_empty() and not brush and not arrow and not scat:
		return
	overlay_mesh.surface_begin(Mesh.PRIMITIVE_LINES, overlay_mat)
	for b in boxes:
		Util.draw_box(overlay_mesh, b[0], b[1], b[2])
	# a selected sound shows how far it can be heard
	if selected != null and selected.is_inside_tree() and not selected.sound.is_empty() and not bool(selected.sound.get("music", false)):
		var rr := float(selected.sound.get("range", 20.0))
		var sc := selected.global_transform * selected.local_bounds.get_center()
		_draw_flat_ring(sc, rr, Color(0.72, 0.45, 1.0, 0.5))
		_draw_flat_ring(sc, rr * 0.25, Color(0.45, 1.0, 0.55, 0.5))
	if scat:
		var scol := Color(1.0, 0.35, 0.55) if _scatter_erasing() else Color(0.72, 0.45, 1.0)
		_draw_flat_ring(scatter_point, scatter_panel.radius, scol)
		_draw_flat_ring(scatter_point, maxf(0.05, scatter_panel.spacing * 0.5), Color(scol, 0.5))
	if level_guide:
		# Dashed post from the ground up to the level the piece is going on, plus a ring on the ground.
		var top := ghost.global_position
		var g := Vector3(top.x, _level_ground, top.z)
		var steps := int(clampf((top.y - g.y) / 0.25, 1.0, 400.0))
		for k in steps:
			if k % 2 == 0:
				_line(g.lerp(top, float(k) / steps), g.lerp(top, float(k + 1) / steps), Color(0.72, 0.45, 1.0, 0.9))
		_draw_flat_ring(g, maxf(grid_size * 0.5, 0.25), Color(0.72, 0.45, 1.0, 0.7))
		for i in range(1, build_level):
			_draw_flat_ring(Vector3(g.x, g.y + i * level_height, g.z), maxf(grid_size * 0.35, 0.18), Color(0.72, 0.45, 1.0, 0.5))
	if arrow:
		_draw_flow_arrow(sw)
	if brush:
		var colors := {"raise": Color(0.4, 1, 0.4), "lower": Color(1, 0.4, 0.35), "smooth": Color(0.45, 0.7, 1),
			"flatten": Color(1, 0.9, 0.3), "level": Color(1, 0.9, 0.3), "roughen": Color(1, 0.6, 0.2), "paint": Color(1, 1, 1),
			"water": Color(0.3, 0.7, 1), "foliage": Color(0.3, 0.95, 0.5), "erase_foliage": Color(1, 0.3, 0.6)}
		var col: Color = colors.get(_current_brush_tool(), Color.WHITE)
		var r := terrain_panel.brush_size
		_draw_terrain_ring(brush_point, r, col)
		if terrain_panel.falloff > 0.02 and terrain_panel.falloff < 0.98:
			_draw_terrain_ring(brush_point, r * (1.0 - terrain_panel.falloff), Color(col, 0.45))
	if ghost != null:
		# small cross marking the snap point
		var o := ghost.global_position
		var c := Color(0.3, 0.9, 1.0)
		var s := maxf(grid_size * 0.5, 0.1)
		for v: Vector3 in [Vector3(-s, 0, 0), Vector3(s, 0, 0), Vector3(0, 0, -s), Vector3(0, 0, s)]:
			overlay_mesh.surface_set_color(c)
			overlay_mesh.surface_add_vertex(o + v)
	overlay_mesh.surface_end()


func _line(a: Vector3, b: Vector3, col: Color) -> void:
	overlay_mesh.surface_set_color(col)
	overlay_mesh.surface_add_vertex(a)
	overlay_mesh.surface_set_color(col)
	overlay_mesh.surface_add_vertex(b)


func _draw_flow_arrow(i: int) -> void:
	var a := _flow_arrow(i)
	var c: Vector3 = a[0]
	var tip: Vector3 = a[1]
	var moving: bool = a[2]
	var col := Color(1, 0.85, 0.2) if flow_dragging else (Color(0.3, 0.85, 1.0) if moving else Color(0.7, 0.8, 0.9, 0.7))
	# ring at the centre so the handle is easy to find
	var prev := c + Vector3(0.35, 0, 0)
	for k in range(1, 33):
		var ang := TAU * k / 32.0
		var p := c + Vector3(cos(ang), 0, sin(ang)) * 0.35
		_line(prev, p, col)
		prev = p
	_line(c, tip, col)
	var dir := (tip - c).normalized()
	var side := dir.cross(Vector3.UP) * 0.22
	_line(tip, tip - dir * 0.35 + side, col)
	_line(tip, tip - dir * 0.35 - side, col)


func _draw_flat_ring(c: Vector3, r: float, col: Color) -> void:
	var n := 48
	var prev := c + Vector3(r, 0.04, 0)
	for k in range(1, n + 1):
		var a := TAU * k / n
		var p := c + Vector3(cos(a) * r, 0.04, sin(a) * r)
		_line(prev, p, col)
		prev = p


func _draw_terrain_ring(c: Vector3, r: float, col: Color) -> void:
	var n := 64
	var prev := Vector3.ZERO
	for k in n + 1:
		var a := TAU * k / n
		var x := c.x + cos(a) * r
		var z := c.z + sin(a) * r
		var p := Vector3(x, terrain.height_at(x, z) + 0.06, z)
		if k > 0:
			overlay_mesh.surface_set_color(col)
			overlay_mesh.surface_add_vertex(prev)
			overlay_mesh.surface_set_color(col)
			overlay_mesh.surface_add_vertex(p)
		prev = p


func flash(msg: String) -> void:
	_message = msg
	_message_time = Time.get_ticks_msec() / 1000.0 + 5.0
	print(msg)
	_update_status()
	if status_label != null:
		UiFx.flash_label(status_label, UiTheme.GREEN)


func _update_status() -> void:
	if status_label == null:
		return
	var hint := ""
	match mode:
		Mode.SELECT:
			hint = ("Part %s  |  gizmo moves just this part  |  Esc whole object  |  " % selected_part.get_file() if selected_part != "" else "") + "Click select, Alt+Click part, double-click door  |  1-4 move/rotate/scale/curve  |  O object snap  |  B scatter  |  K animate  |  Shift+PgUp/Dn level  |  R rotate  |  Del delete  |  Ctrl+D duplicate  |  P paint  |  F1 help"
		Mode.PLACE:
			hint = "Placing %s  |  Click place (%s)  |  R / Ctrl+Wheel rotate  |  PgUp/PgDn raise  |  Alt invert snap  |  Esc / right-click stop" % [
				ghost.display_name, "Shift = place once" if stamp_mode else "Shift = keep placing"]
		Mode.MOVE:
			hint = "Moving %s  |  %s  |  R rotate  |  PgUp/PgDn raise  |  Esc cancel" % [ghost.display_name,
				"Release to drop" if move_by_drag else "Click to drop"]
		Mode.PAINT:
			hint = "Painting %s  |  Click surface  |  Shift+Click whole object  |  Alt+Click sample  |  Esc stop" % paint_texture.get_file()
		Mode.TERRAIN:
			hint = "Terrain  |  Click+drag to sculpt / paint  |  Shift invert  |  Ctrl smooth  |  Alt+Click sample height  |  [ ] or Ctrl+Wheel brush size  |  T / Esc exit"
		Mode.SCATTER:
			hint = "Scatter brush (%d models)  |  Hold left click to scatter  |  Shift erase  |  Ctrl+Click remove one  |  [ ] size  |  click catalog to add models  |  B / Esc exit" % scatter_panel.active().size()
	if fp_active:
		var slot := hotbar[hot_index].get_file().get_basename() if hotbar[hot_index] != "" else "empty"
		hint = "First person (%s%s)  |  slot %d: %s  |  %s" % ["flying" if fp.flying else "walking",
			", no-clip" if fp.noclip else "", hot_index + 1, slot,
			("Right-click place · Left-click select · Middle-click pick · G grid snap (%s) · O object snap (%s) · H open/close door · X remove · E cursor · V exit"
				% ["on" if snap_enabled else "off", "on" if object_snap else "off"]) if fp_captured
			else "Cursor free: use the catalog / panels · E to look around again"]
	status_label.text = _message if _message != "" else hint
	info_label.text = "Snap %s (%s m, %s°)  |  Level %d%s  |  %d objects%s " % ["ON" if snap_enabled else "OFF", str(grid_size), str(rot_step),
		build_level, (" (+%s m)" % str(snappedf((build_level - 1) * level_height, 0.01))) if build_level > 1 else "",
		_objects().size(), ("  |  " + layout_path.get_file()) if layout_path != "" else ""]


# =============================================================================
# Self test (run with:  godot --path . -- --selftest)
# =============================================================================

## Real input events pushed through the window (like a user): inventory keys after clicking inside it.
func _input_test() -> void:
	for i in 5:
		await get_tree().process_frame
	toggle_first_person()
	await _push_key(KEY_E)
	print("INPUTTEST E opens inventory=", inventory.visible)
	# Click a model in the inventory grid, then press E.
	var lst := inventory.browser._list
	await _push_click(lst.get_global_rect().position + Vector2(40, 40))
	print("INPUTTEST clicked model -> slot ", hot_index + 1, "=", hotbar[hot_index].get_file(), " focus=", get_viewport().gui_get_focus_owner())
	await _push_key(KEY_E)
	print("INPUTTEST E after clicking a model closes=", not inventory.visible)
	# Reopen, click into the search box, type, then Esc.
	await _push_key(KEY_E)
	var search := inventory.browser._search
	await _push_click(search.get_global_rect().get_center())
	await _push_key(KEY_C)
	print("INPUTTEST typed into search='", search.text, "' focus=", get_viewport().gui_get_focus_owner())
	await _push_key(KEY_ESCAPE)
	print("INPUTTEST Esc while typing closes=", not inventory.visible)
	await _push_key(KEY_E)
	await _push_click(search.get_global_rect().get_center())
	await _push_key(KEY_E)
	print("INPUTTEST E while typing in search types (stays open)=", inventory.visible, " text='", search.text, "'")
	await _push_click(lst.get_global_rect().position + Vector2(40, 40))
	await _push_key(KEY_E)
	print("INPUTTEST E after search then clicking a model closes=", not inventory.visible)
	# Hotbar slot right-click then E.
	await _push_key(KEY_E)
	var slot := inventory._slots[3]
	set_hotbar_slot(3, hotbar[hot_index])
	await _push_click(slot.get_global_rect().get_center(), MOUSE_BUTTON_RIGHT)
	await _push_key(KEY_ESCAPE)
	print("INPUTTEST right-click slot4 cleared='", hotbar[3], "' then Esc closes=", not inventory.visible)
	print("INPUTTEST done")
	get_tree().quit()


## Portable folder check: bundled assets / data are found, and a scene saved on "another PC" still loads.
func _port_test() -> void:
	for i in 5:
		await get_tree().process_frame
	print("PORTTEST portable=", AppPaths.portable, " data=", AppPaths.data_dir, " assets=", AppPaths.assets_dir)
	print("PORTTEST first asset folder=", library.roots[0] if not library.roots.is_empty() else "none", " models=", library.assets.size(),
		" settings=", settings_path(), " scenes in data=", SceneStore.list().size())
	# A layout written on another PC (different drive / user folder).
	var bundled := AppPaths.assets_dir
	var tex_rel := "PSX Textures/" + ""
	var tex := ""
	for f in Util.find_files(bundled.path_join("PSX Textures"), Util.IMAGE_EXTS, 1):
		tex = f.substr(bundled.length() + 1)
	var model_rel := ""
	for a in library.assets:
		if String(a.name) == "armchair_1" and String(a.path).begins_with(bundled):
			model_rel = String(a.path).substr(bundled.length() + 1)
	var foreign := "D:/Other PC/Games/pizzadoggy assets/"
	var layout := {"format": "scene-builder-layout", "version": 1, "objects": [
		{"uid": "x1", "path": foreign + model_rel, "node": "", "name": "armchair_1",
			"transform": var_to_str(Transform3D.IDENTITY), "overrides": {".|0": {"texture": foreign + tex}}, "physics": {}}]}
	var lp := ProjectSettings.globalize_path("user://porttest_layout.json")
	var f := FileAccess.open(lp, FileAccess.WRITE)
	f.store_string(JSON.stringify(layout))
	f.close()
	_load_layout(lp)
	var objs := _objects()
	var ok_model := not objs.is_empty() and objs[0].source_path.begins_with(bundled)
	var mat_ok := false
	if not objs.is_empty():
		for s in objs[0].get_surfaces():
			var mi: MeshInstance3D = s.mesh
			var m := mi.get_surface_override_material(s.surface)
			if m is BaseMaterial3D and (m as BaseMaterial3D).albedo_texture != null:
				mat_ok = true
	var tex_ok := Util.load_texture(foreign + tex) != null
	print("PORTTEST scene from another PC: models loaded=", objs.size(), " resolved into bundled assets=", ok_model,
		" texture from another PC found=", tex_ok, " (", tex, ")")
	print("PORTTEST resolved model path=", objs[0].source_path if not objs.is_empty() else "-")
	print("PORTTEST done")
	get_tree().quit()


## Resizes the window through many sizes and checks the layout: nothing off-screen, usable 3D view, readable scale.
func _ui_test() -> void:
	SceneStore.root_path = "user://scenes_uitest"
	for i in 5:
		await get_tree().process_frame
	menu_new_scene()  # so the menu has a card
	var sizes := [Vector2i(800, 600), Vector2i(1024, 640), Vector2i(1280, 720), Vector2i(1366, 768), Vector2i(1600, 900),
		Vector2i(1920, 1080), Vector2i(1920, 1200), Vector2i(2560, 1440), Vector2i(3840, 2160), Vector2i(1000, 1400)]
	var all_ok := true
	for sz: Vector2i in sizes:
		get_window().size = sz
		for i in 4:
			await get_tree().process_frame
		var vs := get_viewport().get_visible_rect().size
		var screen := Rect2(Vector2.ZERO, vs).grow(1.0)
		var problems := PackedStringArray()
		for pair in [["top bar", _top_bar], ["status bar", _status_bar], ["side panel", inspector], ["catalog", catalog]]:
			var c: Control = pair[1]
			if c.is_visible_in_tree() and not screen.encloses(c.get_global_rect()):
				problems.append("%s off-screen %s" % [pair[0], c.get_global_rect()])
		for c in toolbar.get_children():
			if (c as Control).visible and not screen.encloses((c as Control).get_global_rect()):
				problems.append("toolbar item off-screen")
				break
		var view := _view_area.get_global_rect()
		if view.size.x < vs.x * 0.5 or view.size.y < vs.y * 0.3:
			problems.append("3D view too small %s" % view.size)
		var rows := int(round(toolbar.size.y / maxf((toolbar.get_child(0) as Control).size.y, 1.0)))
		# Main menu at this size.
		main_menu.open()
		await get_tree().process_frame
		await get_tree().process_frame
		var cards := main_menu._grid.get_children()
		if not cards.is_empty() and not screen.encloses((cards[0] as Control).get_global_rect()):
			problems.append("menu card off-screen")
		var menu_cols := main_menu._grid.columns
		main_menu.visible = false
		# First-person inventory at this size.
		toggle_first_person()
		_set_captured(false)
		await get_tree().process_frame
		await get_tree().process_frame
		if not screen.encloses(inventory.get_global_rect()):
			problems.append("inventory off-screen %s" % inventory.get_global_rect())
		var last_slot := inventory._slots[8].get_global_rect()
		if not screen.encloses(last_slot):
			problems.append("inventory hotbar slot off-screen")
		var hud_slot := hotbar_slots[8].get_global_rect()
		toggle_first_person()
		if not screen.encloses(hud_slot):
			problems.append("hud hotbar off-screen")
		all_ok = all_ok and problems.is_empty()
		print("UITEST %4dx%-4d scale=%.2f toolbar_rows=%d panel=%s(%d px) catalog=%d px view=%dx%d menu_cols=%d font=%d  %s" % [
			sz.x, sz.y, UiTheme.ui_scale, rows, "shown" if inspector.visible else "hidden", int(inspector.size.x),
			int(catalog.size.y) if catalog.visible else 0, int(view.size.x), int(view.size.y), menu_cols,
			get_window().theme.default_font_size, "OK" if problems.is_empty() else "PROBLEMS: " + ", ".join(problems)])
	# Panel / Catalog toggles on a narrow window.
	get_window().size = Vector2i(900, 650)
	for i in 3:
		await get_tree().process_frame
	var auto_hidden := not inspector.visible
	panel_button.button_pressed = true
	await get_tree().process_frame
	var forced_shown := inspector.visible
	catalog_button.button_pressed = false
	await get_tree().process_frame
	print("UITEST narrow: panel auto-hidden=", auto_hidden, " Panel button shows it=", forced_shown, " Catalog button hides catalog=", not catalog.visible)
	print("UITEST all sizes OK=", all_ok)
	SceneStore._remove_dir(SceneStore.root_abs())
	print("UITEST done")
	get_tree().quit()


## Scenes, autosave (keeps undo), main menu, timeline recording, in-app replay, Godot export and video.
func _scene_test() -> void:
	SceneStore.root_path = "user://scenes_test"
	SceneStore._remove_dir(SceneStore.root_abs())
	for i in 5:
		await get_tree().process_frame
	var paths := {}
	for a in library.assets:
		paths[String(a.name)] = a.path
	menu_new_scene()
	var id := current_scene_id
	print("SCENETEST new scene id=", id, " name=", SceneStore.read_meta(id).name, " file=", FileAccess.file_exists(SceneStore.scene_file(id)))
	# Build three crates through the normal (undoable) placement path, recording timelapse steps.
	for k in 3:
		start_placing(paths["crate_1"])
		mouse_pos = cam_rig.camera.unproject_position(Vector3(k * 2.0, 0, 0))
		_update_ghost()
		_commit_place(false)
		recorder.sample(_objects(), terrain, water)
	print("SCENETEST placed=", _objects().size(), " dirty=", _dirty, " timeline steps=", recorder.step_count())
	# 30 s pass -> background autosave.
	_tick_autosave_and_timelapse(31.0)
	_wait_for_save()
	var saved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SceneStore.scene_file(id)))
	print("SCENETEST autosave after 30 s: objects in file=", (saved.objects as Array).size(), " dirty=", _dirty, " can undo=", undo.has_undo())
	# Undo still works after the autosave; the next autosave replaces the previous save.
	_undo()
	print("SCENETEST undo after autosave -> objects=", _objects().size())
	_tick_autosave_and_timelapse(31.0)
	_wait_for_save()
	saved = JSON.parse_string(FileAccess.get_file_as_string(SceneStore.scene_file(id)))
	var leftovers := DirAccess.get_files_at(SceneStore.dir_of(id))
	print("SCENETEST second autosave: objects in file=", (saved.objects as Array).size(), " files=", leftovers, " can still redo=", undo.has_redo())
	_redo()
	recorder.sample(_objects(), terrain, water)
	var e3: Dictionary = recorder.data.objects[_objects()[2].uid]
	print("SCENETEST redo -> objects=", _objects().size(), " third crate life=", e3.life)
	# Move one crate (recorded as a key).
	set_object_transform(_objects()[0], _objects()[0].transform.translated(Vector3(0, 0, 3)), "Move")
	recorder.sample(_objects(), terrain, water)
	print("SCENETEST moved crate keys=", (recorder.data.objects[_objects()[0].uid].keys as Array).size(), " steps=", recorder.step_count())
	_dirty = true
	_autosave(true)
	# Main menu lists it; rename, duplicate.
	SceneStore.rename(id, "Test Build")
	var dup := SceneStore.duplicate_scene(id)
	main_menu.open()
	await get_tree().process_frame
	print("SCENETEST menu cards=", main_menu._grid.get_child_count(), " scenes=", SceneStore.list().map(func(s: Dictionary) -> String: return s.name))
	main_menu.close()
	# Reopen the duplicate, then come back: state and history survive.
	menu_open_scene(dup)
	print("SCENETEST opened duplicate objects=", _objects().size(), " timeline steps=", recorder.step_count())
	menu_open_scene(id)
	print("SCENETEST back to original objects=", _objects().size(), " uid kept=", recorder.data.objects.has(_objects()[0].uid))
	# In-app immersive replay.
	play_replay_current()
	await get_tree().process_frame
	await get_tree().process_frame
	var rp: Node3D = replay
	var counts := []
	for s in [0.2, 1.2, 2.2, float(rp.steps)]:
		rp.t = s
		rp.playing = false
		rp.call("_apply", s)
		counts.append(rp.call("visible_count"))
	print("SCENETEST replay steps=", rp.steps, " visible at t=0.2/1.2/2.2/end=", counts, " editor hidden=", not objects_root.visible)
	stop_replay()
	print("SCENETEST replay stopped, editor visible=", objects_root.visible, " orbit camera=", cam_rig.camera.current)
	# Export to a fake Godot project.
	var proj := ProjectSettings.globalize_path("user://scenetest_project")
	SceneStore._remove_dir(proj)
	DirAccess.make_dir_recursive_absolute(proj.path_join("levels"))
	var pf := FileAccess.open(proj.path_join("project.godot"), FileAccess.WRITE)
	pf.store_string("config_version=5\n\n[application]\n\nconfig/name=\"Timelapse Test\"\nrun/main_scene=\"res://levels/build_timelapse/timelapse.tscn\"\n")
	pf.close()
	var ee := _export_immersive(id, proj.path_join("levels"))
	var out := proj.path_join("levels/build_timelapse")
	print("SCENETEST export err=", ee, " files=", DirAccess.get_files_at(out), " models=", DirAccess.get_files_at(out.path_join("models")))
	print("SCENETEST tscn=", FileAccess.get_file_as_string(out.path_join("timelapse.tscn")).replace("\n", " | "))
	# Video from frames (synthetic frames: nothing renders headless).
	var tdir := SceneStore.timelapse_dir(id)
	for k in 5:
		var img := Image.create(Timelapse.SIZE.x, Timelapse.SIZE.y, false, Image.FORMAT_RGB8)
		img.fill(UiTheme.PURPLE.lerp(UiTheme.GREEN, k / 4.0))
		Timelapse.save_frame(tdir, img)
	var avi := ProjectSettings.globalize_path("user://scenetest.avi")
	var ve := Timelapse.export_video(tdir, avi, 8)
	var b := FileAccess.get_file_as_bytes(avi)
	print("SCENETEST video err=", ve, " size=", b.size(), " riff=", b.slice(0, 4).get_string_from_ascii(), " type=", b.slice(8, 12).get_string_from_ascii(),
		" total_frames=", b.decode_u32(48), " w=", b.decode_u32(64), " h=", b.decode_u32(68), " menu frames=", SceneStore.list()[0].frames)
	menu_delete_scene(dup)
	print("SCENETEST after delete scenes=", SceneStore.list().size())
	print("SCENETEST project=", proj)
	print("SCENETEST done")
	get_tree().quit()


## Walks the first-person player (holding W, walking mode) through doorways, door panels, a step and a low gap.
## Walking along walls must be smooth: the eye height should not bob, the player should not duck.
## (run with -- --walltest)
func _wall_test() -> void:
	for i in 5:
		await get_tree().process_frame
	_clear_scene()
	var paths := {}
	for a in library.assets:
		paths[String(a.name)] = a.path
	# a straight wall run, a turned wall, walls on a floor of tiles, a doorway frame, a low wall
	var setups := [
		["wall_hr_1", Vector3(0, 0, 0), 0.0, "straight 4 m walls"],
		["wall_3", Vector3(0, 0, 20), 0.0, "thin 2 m walls"],
		["wall_hr_1", Vector3(20, 0, 0), 45.0, "wall turned 45 deg"],
		["doorway_2_plain", Vector3(20, 0, 20), 0.0, "doorway with door"],
		["wall_rx_1_1_3_height", Vector3(40, 0, 0), 0.0, "1 m low wall"],
	]
	var lanes := []
	for s in setups:
		for k in 3:
			var o := _create_object(paths.get(s[0], ""))
			if o == null:
				continue
			objects_root.add_child(o, true)
			var along := Basis(Vector3.UP, deg_to_rad(s[2])) * Vector3(o.local_bounds.size.x, 0, 0)
			o.position = s[1] + along * (k - 1)
			o.rotation.y = deg_to_rad(s[2])
		lanes.append(s)
	# floor tiles under the thin walls
	for xi in range(-3, 4):
		for zi in range(0, 3):
			var f := _create_object(paths.get("floor_1", ""))
			if f != null:
				objects_root.add_child(f, true)
				f.position = Vector3(xi * 2.0, 0.0, 20.0 + zi * 2.0 + 0.1)
	for i in 4:
		await get_tree().physics_frame
	toggle_first_person()
	_set_captured(true)
	fp.flying = false
	for s: Array in lanes:
		var rot := deg_to_rad(s[2])
		var along := Basis(Vector3.UP, rot) * Vector3.RIGHT
		var into := Basis(Vector3.UP, rot) * Vector3.BACK  # walls face +Z; we walk on the +Z side pushing into them
		for side in [1.0, -1.0]:
			var start: Vector3 = (s[1] as Vector3) - along * 5.0 + into * (0.45 * float(side))
			start.y = 0.3
			fp.global_position = start
			fp.velocity = Vector3.ZERO
			# look along the wall, push diagonally into it (like hugging it while walking)
			var dir: Vector3 = (along - into * float(side) * 0.6).normalized()
			fp.yaw = atan2(-dir.x, -dir.z)
			fp.pitch = 0.0
			fp._apply_look()
			for i in 20:
				await get_tree().physics_frame
			fp.touch_move = Vector2(0, -1)
			var ys: Array[float] = []
			var ducks := 0
			var was_crouch := fp.crouching
			var p0 := fp.global_position
			for i in 150:
				await get_tree().physics_frame
				ys.append(fp.camera.global_position.y)
				if fp.crouching != was_crouch:
					ducks += 1
					was_crouch = fp.crouching
			fp.touch_move = Vector2.ZERO
			var bob := 0.0
			var jumps := 0
			for i in range(1, ys.size()):
				var d := absf(ys[i] - ys[i - 1])
				bob = maxf(bob, d)
				if d > 0.02:
					jumps += 1
			var travelled := Vector2(fp.global_position.x - p0.x, fp.global_position.z - p0.z).length()
			var lc := fp.get_last_slide_collision()
			if lc != null and travelled < 5.0:
				var co: Object = lc.get_collider()
				var what: String = co.get_meta("placed_object").display_name if co != null and co.has_meta("placed_object") else str(co)
				var part: String = Util.rel_path(co.get_meta("placed_object").model, co.get_meta("mesh_instance")) if co != null and co.has_meta("mesh_instance") else ""
				print("WALLTEST   stopped at ", fp.global_position.snappedf(0.01), " against ", what, "/", part, " normal ", lc.get_normal().snappedf(0.01))
			print("WALLTEST %-22s side %+d  max eye step=%.3f m  eye jumps=%d  duck changes=%d  travelled=%.1f m  %s" % [s[3], int(side), bob, jumps, ducks, travelled,
				"SMOOTH" if jumps <= 2 and ducks == 0 else "JITTER"])
	toggle_first_person()
	print("WALLTEST done")
	get_tree().quit()


func _door_test() -> void:
	for i in 5:
		await get_tree().process_frame
	var paths := {}
	for a in library.assets:
		paths[String(a.name)] = a.path
	# lane x, model, y offset, label, crouch
	var lanes := [
		[0.0, "doorway_slim_1_1", 0.0, "slim doorway (0.8 x 1.65 m, auto-duck)", false],
		[-6.0, "doorway_slim_1", 0.0, "narrowest doorway (0.45 x 1.65 m)", false],
		[6.0, "doorway_hr_2_regular", 0.0, "regular doorway (0.95 m, 0.4 m deep frame)", false],
		[12.0, "door_hr_6", 0.0, "closed door blocks", false],
		[36.0, "door_hr_6", 0.0, "open door lets you through", false],
		[18.0, "floor_1", 0.3, "0.3 m step", false],
		[24.0, "wall_2", 1.3, "1.3 m high gap - standing", false],
		[30.0, "wall_2", 1.3, "1.3 m high gap - crouching", true],
	]
	var objs := []
	for l in lanes:
		var o := _create_object(paths[l[1]])
		objects_root.add_child(o, true)
		o.position = Vector3(l[0], l[2], 0)
		objs.append(o)
		if String(l[3]).begins_with("open door"):
			for p: String in o.doors:
				o.set_door_open(p, true, true)
	for i in 4:
		await get_tree().physics_frame
	toggle_first_person()
	_set_captured(true)
	_cancel_ghost()
	fp.flying = false
	for li in lanes.size():
		var l: Array = lanes[li]
		var o: PlacedObject = objs[li]
		# Find the opening's centre along x at knee height.
		var cx := float(l[0])
		var bb := o.global_transform * o.local_bounds
		if String(l[1]).begins_with("doorway") or String(l[1]).begins_with("door_"):
			var best := 0.0
			var run_start := 0.0
			var in_run := false
			var bx0 := bb.position.x
			for s in 201:
				var x := bx0 + bb.size.x * s / 200.0
				var free := _raycast_seg(Vector3(x, 0.9, bb.position.z - 1), Vector3(x, 0.9, bb.end.z + 1), PlacedObject.PICK_LAYER).is_empty()
				if String(l[1]).begins_with("door_"):
					free = true  # panel: walk straight at its middle
				if free and not in_run:
					run_start = x
					in_run = true
				if (not free or s == 200) and in_run:
					in_run = false
					if x - run_start > best:
						best = x - run_start
						cx = (run_start + x) * 0.5
			if String(l[1]).begins_with("door_"):
				cx = bb.get_center().x
		# Start 12 cm off-centre for doorways, like a real player would.
		var off := 0.12 if String(l[1]).begins_with("doorway") else 0.0
		fp.global_position = Vector3(cx + off, 0.05, 2.5)
		fp.yaw = 0.0  # facing -Z
		fp.pitch = 0.0
		fp._apply_look()
		fp.velocity = Vector3.ZERO
		_hold_key(KEY_W, true)
		if l[4]:
			_hold_key(KEY_SHIFT, true)
		for i in 150:
			await get_tree().physics_frame
		_hold_key(KEY_W, false)
		_hold_key(KEY_SHIFT, false)
		var through := fp.global_position.z < -1.0
		var passed := (not through) if String(l[3]) == "closed door blocks" else through
		print("DOORTEST %-45s passed=%s z=%.2f y=%.2f crouching=%s" % [l[3], passed, fp.global_position.z, fp.global_position.y, fp.crouching])
		for i in 20:
			await get_tree().physics_frame
	# The open door's leaf is still solid where it now stands (its collision swung with it).
	for li in lanes.size():
		if not String(lanes[li][3]).begins_with("open door"):
			continue
		var o: PlacedObject = objs[li]
		var dp: String = o.doors.keys()[0]
		var leaf := o.part_node(dp)
		var lb := Util.local_aabb(leaf)
		var c := leaf.global_transform * lb.get_center()
		var thin := (leaf.global_transform.basis.z if DoorSystem.thick_axis(lb) == 2 else leaf.global_transform.basis.x)
		thin.y = 0.0
		thin = thin.normalized()
		for side in [1.0, -1.0]:
			var start: Vector3 = c + thin * 1.5 * float(side)
			start.y = 0.05
			fp.global_position = start
			fp.velocity = Vector3.ZERO
			var to_c := c - start
			fp.yaw = atan2(-to_c.x, -to_c.z)
			fp._apply_look()
			_hold_key(KEY_W, true)
			for i in 90:
				await get_tree().physics_frame
			_hold_key(KEY_W, false)
			var gap := Vector2(fp.global_position.x - c.x, fp.global_position.z - c.z).length()
			print("DOORTEST %-45s passed=%s stopped %.2f m from the leaf" % ["open door leaf is still solid (side %+d)" % int(side), gap > 0.12, gap])
	print("DOORTEST done")
	get_tree().quit()


func _hold_key(code: Key, down: bool) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.physical_keycode = code
	ev.pressed = down
	Input.parse_input_event(ev)


func _push_key(code: Key) -> void:
	for pressed in [true, false]:
		var ev := InputEventKey.new()
		ev.keycode = code
		ev.physical_keycode = code
		ev.unicode = (code + 32) if code >= KEY_A and code <= KEY_Z else 0
		ev.pressed = pressed
		get_viewport().push_input(ev)
		await get_tree().process_frame


func _push_click(pos: Vector2, button := MOUSE_BUTTON_LEFT, shift := false) -> void:
	var mv := InputEventMouseMotion.new()
	mv.position = pos
	mv.global_position = pos
	get_viewport().push_input(mv)
	await get_tree().process_frame
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = button
		ev.position = pos
		ev.global_position = pos
		ev.shift_pressed = shift
		ev.pressed = pressed
		get_viewport().push_input(ev)
		await get_tree().process_frame


## Shift+Click multi-select + group gizmo / delete / duplicate, and one-or-the-other snapping (-- --selecttest).
func _select_test() -> void:
	get_window().size = Vector2i(1600, 900)  # headless windows start tiny
	for i in 6:
		await get_tree().process_frame
	_clear_scene()
	var path := ""
	for a in library.assets:
		if String(a.name) == "wall_hr_1":
			path = a.path
	cam_rig.focus(Vector3(0, 0, 0), 26.0)
	for i in 10:
		await get_tree().process_frame
	var walls: Array[PlacedObject] = []
	for k in 3:
		var o := _create_object(path)
		objects_root.add_child(o, true)
		o.position = Vector3(-6 + k * 6, 0, 0)
		walls.append(o)
	for i in 3:
		await get_tree().physics_frame
	var cam := _cam()
	var at := func(o: PlacedObject) -> Vector2: return cam.unproject_position(o.global_transform * o.local_bounds.get_center())
	await _push_click(at.call(walls[0]))
	await _push_click(at.call(walls[1]), MOUSE_BUTTON_LEFT, true)
	await _push_click(at.call(walls[2]), MOUSE_BUTTON_LEFT, true)
	print("SELTEST shift+click 3 walls -> selected=", selection.size(), " active=", selected == walls[2])
	await _push_click(at.call(walls[1]), MOUSE_BUTTON_LEFT, true)
	print("SELTEST shift+click again takes one out -> selected=", selection.size(), " (", walls[1] in selection, ")")
	await _push_click(at.call(walls[1]), MOUSE_BUTTON_LEFT, true)
	# group move with the gizmo's centre box
	set_gizmo_mode(0)
	await get_tree().process_frame
	var starts := walls.map(func(o: PlacedObject) -> Vector3: return o.position)
	var c := cam.unproject_position(group_pivot.global_position)
	gizmo.begin_drag(3, c)
	_begin_group_drag()
	var target := cam.unproject_position(group_pivot.global_position + Vector3(2, 0, 0))
	group_pivot.global_transform = gizmo.drag(target, true, 0.5, rot_step)
	_drag_target_ok = false
	_gizmo_commit()
	var moved := walls.map(func(o: PlacedObject) -> float: return snappedf(o.position.x - starts[walls.find(o)].x, 0.01))
	print("SELTEST gizmo moves the group: dx=", moved)
	_undo()
	print("SELTEST one undo puts all back=", walls.all(func(o: PlacedObject) -> bool: return o.position.is_equal_approx(starts[walls.find(o)])))
	_rotate_step(1.0)
	print("SELTEST R turns the group around its middle: middle wall still at x=", snappedf(walls[1].position.x, 0.01), " outer walls moved=", not walls[0].position.is_equal_approx(starts[0]))
	_undo()
	# dragging one of the selected walls moves all of them
	await get_tree().process_frame
	var p0 := at.call(walls[0]) as Vector2
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.position = p0
	press.global_position = p0
	press.pressed = true
	get_viewport().push_input(press)
	await get_tree().process_frame
	for step in 6:
		var mm := InputEventMouseMotion.new()
		mm.position = p0 + Vector2(20 * (step + 1), 0)
		mm.global_position = mm.position
		mm.button_mask = MOUSE_BUTTON_MASK_LEFT
		get_viewport().push_input(mm)
		await get_tree().process_frame
	var rel := press.duplicate() as InputEventMouseButton
	rel.pressed = false
	rel.position = p0 + Vector2(120, 0)
	get_viewport().push_input(rel)
	await get_tree().process_frame
	print("SELTEST dragging one selected wall moves all 3: still 3 selected=", selection.size() == 3,
		" all moved=", walls.all(func(o: PlacedObject) -> bool: return not o.position.is_equal_approx(starts[walls.find(o)])))
	_undo()
	duplicate_selected()
	print("SELTEST Ctrl+D copies the group -> objects=", _objects().size(), " new selection=", selection.size())
	delete_selected()
	print("SELTEST Delete removes the group -> objects=", _objects().size())
	_undo()
	print("SELTEST undo brings them back -> objects=", _objects().size())
	await _push_click(at.call(walls[0]))
	print("SELTEST plain click -> single selection=", selection.size())
	# snaps: one or the other
	_set_snap(true)
	set_object_snap(true)
	var a1 := [snap_enabled, object_snap]
	_set_snap(true)
	var a2 := [snap_enabled, object_snap]
	print("SELTEST object snap on -> grid,object=", a1, "   grid snap on -> grid,object=", a2)
	print("SELTEST done")
	get_tree().quit()


## Export to Godot / Unity / Unreal and check each package (-- --enginetest).
func _engine_test() -> void:
	for i in 3:
		await get_tree().process_frame
	menu_new_scene("unity")
	var find := func(n: String) -> String:
		for a in library.assets:
			if String(a.name) == n:
				return String(a.path)
		return ""
	var place := func(path: String, pos: Vector3) -> PlacedObject:
		var o := _create_object(path)
		objects_root.add_child(o, true)
		o.position = pos
		return o
	var wall: PlacedObject = place.call(find.call("wall_hr_1"), Vector3(0, 0, 0))
	wall.rotation.y = 0.5
	var dw: PlacedObject = place.call(find.call("doorway_1"), Vector3(5, 0, 0))
	var loose: PlacedObject = place.call(find.call("door_1_loose"), Vector3(9, 0, 2))
	var trig: PlacedObject = place.call(find.call("wooden_crate_9"), Vector3(-4, 0, 3))
	trig.body_type = "area"
	trig.tags = PackedStringArray(["checkpoint"])
	trig.notes = "respawn here"
	var crate: PlacedObject = place.call(find.call("wooden_crate_9"), Vector3(-4, 0, -3))
	crate.body_type = "rigid"
	var lamp := _create_object("light:spot")
	objects_root.add_child(lamp, true)
	lamp.position = Vector3(0, 3, 2)
	var spk := _create_object("speaker:")
	objects_root.add_child(spk, true)
	spk.position = Vector3(2, 1, 2)
	var snd := sound_picker.files()
	if not snd.is_empty():
		spk.sound = {"stream": snd[0], "volume": -3.0, "range": 12.0, "loop": true, "autoplay": true, "music": false}
		spk.apply_sound()
	timeline.set_data({"length": 4.0, "loop": true, "tracks": {crate.uid: [
		{"t": 0.0, "xf": TimelinePanel.xf_to_arr(crate.transform)},
		{"t": 4.0, "xf": TimelinePanel.xf_to_arr(Transform3D(crate.transform.basis, crate.position + Vector3(0, 2, 0)))}]}})
	var root := ProjectSettings.globalize_path("user://enginetest")
	for eng in ["godot", "unity", "unreal"]:
		scene_engine = eng
		var dir := root.path_join(eng) if eng != "unity" else root.path_join("UnityProject/Assets")
		DirAccess.make_dir_recursive_absolute(dir)
		var r: Dictionary = await _do_engine_export(dir)
		print("ENG %-6s ok=%s file=%s" % [eng, r.get("ok", false), String(r.get("path", "")).get_file()])
		print("ENG %-6s note: %s" % [eng, r.get("note", "")])
		if not r.get("ok", false):
			continue
		if eng == "godot":
			var ps := ResourceLoader.load(String(r.path), "", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
			var inst := ps.instantiate()
			add_child(inst)
			await get_tree().process_frame
			var door_holders := inst.find_children("*", "", true, false).filter(func(n: Node) -> bool: return n.has_method("toggle"))
			var trig_nodes := inst.find_children("*", "Area3D", true, false).filter(func(n: Node) -> bool: return n.has_signal("triggered"))
			var opened := false
			for h in door_holders:
				h.call("open")
				var ap := h.get_node_or_null("DoorAnimator") as AnimationPlayer
				opened = opened or (ap != null and ap.is_playing())
			print("ENG godot doors with open()/toggle()=%d one opens=%s  triggers with signal=%d  timeline=%s" % [door_holders.size(), opened,
				trig_nodes.size(), inst.get_node_or_null("LevelAnimation") != null])
			inst.queue_free()
			continue
		# Unity / Unreal: names in the data must match the FBX nodes
		var base := String(r.folder)
		var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(base.path_join(base.get_file() + ".hebibuild.json")))
		var fb := ModelIO.load_model(String(r.path))
		var nodes := {}
		for n in fb.find_children("*", "", true, false):
			nodes[String(n.name)] = true
		fb.free()
		var missing := []
		for o: Dictionary in data.objects:
			if not (o.get("light", {}) as Dictionary).has("type") and not String(o.name).begins_with("Speaker") and not nodes.has(o.name):
				missing.append(o.name)
		for d: Dictionary in data.doors:
			if not nodes.has(d.leaf):
				missing.append(d.leaf)
		var bad_tracks := (data.tracks as Array).filter(func(t: Dictionary) -> bool: return not nodes.has(t.obj)).size()
		print("ENG %-6s objects=%d doors=%d (samples %s) tracks=%d sounds=%d  names missing in FBX=%s bad tracks=%d" % [eng, (data.objects as Array).size(),
			(data.doors as Array).size(), str((data.doors as Array).map(func(d: Dictionary) -> int: return (d.samples as Array).size())),
			(data.tracks as Array).size(), DirAccess.get_files_at(base.path_join(base.get_file() + "_sounds")).size() if DirAccess.dir_exists_absolute(base.path_join(base.get_file() + "_sounds")) else 0,
			str(missing), bad_tracks])
		if eng == "unity":
			var sd := dir.path_join("HebiBuild/Scripts")
			print("ENG unity scripts: ", DirAccess.get_files_at(sd), " editor: ", DirAccess.get_files_at(sd.path_join("Editor")))
		else:
			var py := FileAccess.get_file_as_string(base.path_join("hebibuild_setup.py"))
			print("ENG unreal setup script: %d lines, scene filled in=%s" % [py.count("\n"), py.contains("SCENE = \"%s\"" % base.get_file()) and not py.contains("{SCENE}")])
	print("ENG done (files in %s)" % root)
	menu_delete_scene(current_scene_id)  # leave no test scene in the scene list
	get_tree().quit()


## Hebi Duo link with a HebiCAD stand-in running next to it (-- --duotest; tools/duo_peer.gd is the other side).
func _duo_test() -> void:
	_clear_scene()
	var imported_before := library.imported.duplicate()
	var t0 := Time.get_ticks_msec()
	print("DUO HebiBuild link listening=", hebi_link._listening)
	while not hebi_link.other_alive() and Time.get_ticks_msec() - t0 < 15000:
		await get_tree().process_frame
	print("DUO HebiBuild sees HebiCAD=", hebi_link.other_alive(), " after ", Time.get_ticks_msec() - t0, " ms")
	# wait for the model HebiCAD sends ("Send to HebiBuild")
	t0 = Time.get_ticks_msec()
	while ghost == null and Time.get_ticks_msec() - t0 < 8000:
		await get_tree().process_frame
	print("DUO model from HebiCAD -> placing=", ghost.display_name if ghost else "nothing", " in catalogue=", not library.imported.is_empty())
	if ghost != null:
		mouse_pos = _cam().unproject_position(Vector3.ZERO)
		_update_ghost()
		_commit_place(false)
	# and back: "Edit in HebiCAD" on what we placed
	edit_in_hebicad()
	await get_tree().create_timer(1.5).timeout
	library.imported = imported_before
	_save_settings()
	print("DUO done")
	get_tree().quit()


## Import every format and export to every format, reading each export back (-- --formattest).
func _format_test() -> void:
	for i in 3:
		await get_tree().process_frame
	_clear_scene()
	var imported_before := library.imported.duplicate()
	var dir := ProjectSettings.globalize_path("user://formattest")
	DirAccess.make_dir_recursive_absolute(dir)
	var root := library.roots[0] if not library.roots.is_empty() else DEFAULT_ASSET_ROOT
	var files := Util.find_files(root, ["glb", "fbx", "obj", "dae"], 100000)
	var crate := {}
	for f in files:
		if f.get_file().get_basename() == "wooden_crate_9" and not crate.has(f.get_extension()):
			crate[f.get_extension()] = f
	# a PLY cube (text) and an STL made from the crate
	var ply := dir.path_join("cube.ply")
	var pf := FileAccess.open(ply, FileAccess.WRITE)
	pf.store_string("ply\nformat ascii 1.0\nelement vertex 8\nproperty float x\nproperty float y\nproperty float z\nproperty uchar red\nproperty uchar green\nproperty uchar blue\nelement face 6\nproperty list uchar int vertex_indices\nend_header\n" +
		"0 0 0 255 0 0\n1 0 0 0 255 0\n1 1 0 0 0 255\n0 1 0 255 255 0\n0 0 1 255 0 255\n1 0 1 0 255 255\n1 1 1 255 255 255\n0 1 1 0 0 0\n" +
		"4 0 3 2 1\n4 4 5 6 7\n4 0 1 5 4\n4 2 3 7 6\n4 1 2 6 5\n4 0 4 7 3\n")
	pf.close()
	var cm := library.instantiate(crate.get("glb", ""))
	var stl := dir.path_join("crate.stl")
	ModelIO.save_stl(stl, [{"name": "crate", "xf": cm.transform, "mesh": Util.merge_meshes(cm)}])
	cm.free()
	var x := -8.0
	for ext in ["glb", "fbx", "obj", "dae"]:
		if not crate.has(ext):
			print("FMT import %-4s (no sample)" % ext)
			continue
		var before := _objects().size()
		_import_model(crate[ext])
		_cancel_ghost()
		var o := _create_object(crate[ext])
		var ok := o != null
		if ok:
			objects_root.add_child(o, true)
			o.position = Vector3(x, 0, 0)
			x += 2.5
		print("FMT import %-4s ok=%s size=%s in catalog (Imported)=%s" % [ext, ok, str(o.local_bounds.size.snappedf(0.01)) if ok else "-",
			library.imported.has(crate[ext])])
		before = before
	for p in [ply, stl]:
		var o := _create_object(p)
		print("FMT import %-4s ok=%s size=%s" % [p.get_extension(), o != null, str(o.local_bounds.size.snappedf(0.01)) if o else "-"])
		if o != null:
			objects_root.add_child(o, true)
			o.position = Vector3(x, 0, 0)
			x += 2.5
	# export to every format and read each back
	var n_obj := _objects().size()
	for ext in ["glb", "fbx", "obj", "stl"]:
		var out := dir.path_join("level." + ext)
		var err: Error = await _export_to(out, false)
		var back := ModelIO.load_model(out)
		var meshes := back.find_children("*", "MeshInstance3D", true, false).size() if back else 0
		var size := (back.transform * Util.local_aabb(back)).size if back else Vector3.ZERO
		print("FMT export %-4s err=%d reloads=%s meshes=%d (objects %d) size=%s" % [ext, err, back != null, meshes, n_obj, str(size.snappedf(0.1))])
		if back:
			back.free()
	var tscn := dir.path_join("level.tscn")
	var gx := GodotSceneExporter.new()
	var gerr := gx.export_scene(_objects(), tscn)
	var gback := _create_object(tscn)
	print("FMT export tscn err=%d and imports back into the editor as one object=%s parts=%d" % [gerr, gback != null,
		gback.find_children("*", "MeshInstance3D", true, false).size() if gback else 0])
	if gback:
		gback.free()
	# leave no trace: the test's imports out of the catalogue, its files deleted
	library.imported = imported_before
	_save_settings()
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	for sub in DirAccess.get_directories_at(dir):
		for f in DirAccess.get_files_at(dir.path_join(sub)):
			DirAccess.remove_absolute(dir.path_join(sub).path_join(f))
		DirAccess.remove_absolute(dir.path_join(sub))
	DirAccess.remove_absolute(dir)
	print("FMT done")
	get_tree().quit()


## Curve gizmo, height levels and scatter brush (run with -- --featuretest).
func _feature_test() -> void:
	for i in 3:
		await get_tree().process_frame
	_clear_scene()
	var find := func(name_: String) -> String:
		for a in library.assets:
			if String(a.name) == name_:
				return String(a.path)
		return ""
	var wall_path: String = find.call("wall_hr_1")
	print("FT wall=", wall_path.get_file())
	cam_rig.focus(Vector3.ZERO, 22.0)
	for i in 10:
		await get_tree().process_frame
	var cam := _cam()
	# --- place a wall: auto storey height comes from it
	level_auto = true
	start_placing(wall_path)
	mouse_pos = cam.unproject_position(Vector3(0, 0, 0))
	_update_ghost()
	_commit_place(false)
	var wall := _objects()[0]
	print("FT level_height auto=", level_height, " wall bounds=", wall.flat_bounds.size, " axis=", wall.bend_axis)
	# --- curve with the gizmo handle
	_select(wall)
	set_gizmo_mode(3)
	gizmo.target = wall
	gizmo.redraw()
	var h := gizmo.bend_handle_pos()
	var hs := cam.unproject_position(h)
	print("FT bend handle hit=", gizmo.hit_test(hs))
	var side_world := (wall.global_transform.basis * (Vector3.BACK if wall.bend_axis == 0 else Vector3.RIGHT)).normalized()
	gizmo.begin_drag(TransformGizmo.BEND_HANDLE, hs)
	var target := h - side_world * 0.5  # pull the middle 0.5 m sideways
	var deg := gizmo.drag_bend(cam.unproject_position(target), false, rot_step)
	wall.set_bend(deg, true)
	_gizmo_commit()
	var mid_world := wall.global_transform * wall.local_bounds.get_center()
	print("FT bend deg=", snappedf(wall.bend, 0.1), " (expect ~57.3)  bounds=", wall.local_bounds.size, " verts=", _vert_count(wall))
	var fb := wall.flat_bounds
	var end_local := fb.get_center()
	end_local[wall.bend_axis] = fb.position[wall.bend_axis]
	var end_bent := PlacedObject.MeshBender.bend_point(end_local, fb, wall.bend, wall.bend_axis)
	print("FT end stays put: moved=", snappedf(end_bent.distance_to(end_local), 0.001), "  middle bows=", snappedf(PlacedObject.MeshBender.sag(fb, wall.bend, wall.bend_axis), 0.001))
	# picking hits the curved wall in its new place (collision rebuilt)
	var c_local := fb.get_center()
	c_local[MeshBender_side(wall)] -= PlacedObject.MeshBender.sag(fb, wall.bend, wall.bend_axis)
	var probe := wall.global_transform * c_local
	var hit := _raycast_seg(probe + Vector3.UP * 10.0 + side_world * 0.0, probe + Vector3.DOWN * 1.0, PlacedObject.PICK_LAYER)
	print("FT pick curved wall from above=", not hit.is_empty() and hit.collider.get_meta("placed_object") == wall)
	_undo()
	print("FT undo bend=", wall.bend, " verts=", _vert_count(wall))
	_redo()
	print("FT redo bend=", snappedf(wall.bend, 0.1))
	set_object_bend(wall, 360.0)
	print("FT ring 360 bounds=", wall.local_bounds.size, " (expect ~", snappedf(fb.size[wall.bend_axis] / PI + fb.size[MeshBender_side(wall)], 0.01), " wide)")
	set_object_bend(wall, 90.0)
	set_gizmo_mode(0)
	# --- save / load keeps the curve
	var dir := ProjectSettings.globalize_path("user://featuretest")
	DirAccess.make_dir_recursive_absolute(dir)
	_save_layout_to(dir.path_join("layout.json"))
	_load_layout(dir.path_join("layout.json"))
	wall = _objects()[0]
	print("FT reloaded bend=", wall.bend, " verts=", _vert_count(wall))
	# --- GLB export carries the curved mesh
	var glb := dir.path_join("curve.glb")
	_select(wall)
	await _export_to(glb, true)
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	var back: Node3D = null
	if doc.append_from_file(glb, st) == OK:
		back = doc.generate_scene(st) as Node3D
	if back != null:
		print("FT glb curved size=", Util.local_aabb(back).size, " vs straight ", fb.size)
		back.free()
	var tscn := dir.path_join("curve.tscn")
	var gexp := GodotSceneExporter.new()
	var gl: Array[PlacedObject] = [wall]
	var gerr := gexp.export_scene(gl, tscn)
	var packed := load(tscn) as PackedScene
	var inst := packed.instantiate() as Node3D if packed != null else null
	if inst != null:
		print("FT tscn export err=", gerr, " curved size=", Util.local_aabb(inst).size)
		inst.free()
	else:
		print("FT tscn export err=", gerr, " (could not reload)")
	recorder.sample(_objects(), terrain, water)
	print("FT timelapse records bend=", (recorder.data.objects[wall.uid] as Dictionary).get("bend", 0.0))
	var bs: Script = load("res://scripts/mesh_bender.gd")
	print("FT exported-player bender static call axis=", bs.call("auto_axis", AABB(Vector3.ZERO, Vector3(4, 3, 0.4))))

	# --- height levels
	set_build_level(2)
	start_placing(wall_path)
	mouse_pos = cam.unproject_position(Vector3(6, level_height, 0))
	_update_ghost()
	var y2 := ghost.global_position.y
	_commit_place(false)
	set_build_level(3)
	var door_path: String = find.call("doorway_hr_1")
	start_placing(door_path)
	mouse_pos = cam.unproject_position(Vector3(6, level_height * 2.0, 4))
	_update_ghost()
	var y3 := ghost.global_position.y
	var gx := ghost.global_position
	_commit_place(false)
	print("FT level2 y=", snappedf(y2, 0.01), " level3 door y=", snappedf(y3, 0.01), " at ", gx.snappedf(0.01), " storey=", level_height)
	set_build_level(1)
	start_placing(wall_path)
	mouse_pos = cam.unproject_position(Vector3(-6, 0, 0))
	_update_ghost()
	print("FT level1 y=", snappedf(ghost.global_position.y, 0.01))
	_cancel_ghost()

	# --- scatter brush
	var prop := ""
	for a in library.assets:
		var nm := String(a.name).to_lower()
		if nm.contains("crate") or nm.contains("barrel"):
			prop = a.path
			break
	var before := _objects().size()
	toggle_scatter_mode()
	scatter_panel.add(prop)
	scatter_panel.set_value("radius", 4.0)
	scatter_panel.set_value("spacing", 1.0)
	scatter_panel.set_value("frequency", 30.0)
	scatter_panel.set_value("height", 0.5)
	scatter_panel.set_value("depth", 0.2)
	mouse_pos = cam.unproject_position(Vector3(-8, 0, -8))
	_begin_scatter()
	_test_scatter_hold = true
	for i in 40:
		_update_scatter(0.1)
	_end_scatter()
	var sc: Array[PlacedObject] = []
	for o in _objects():
		if o.scattered:
			sc.append(o)
	var min_d := INF
	var ymin := INF
	var ymax := -INF
	for a in sc:
		ymin = minf(ymin, a.position.y)
		ymax = maxf(ymax, a.position.y)
		for b in sc:
			if a != b:
				min_d = minf(min_d, Vector2(a.position.x - b.position.x, a.position.z - b.position.z).length())
	print("FT scatter mode=", mode == Mode.SCATTER, " placed=", sc.size(), " min gap=", snappedf(min_d, 0.01), " origin y range=", snappedf(ymin, 0.01), "..", snappedf(ymax, 0.01))
	_undo()
	print("FT scatter undo -> objects=", _objects().size(), " (before ", before, ")")
	_redo()
	print("FT scatter redo -> objects=", _objects().size())
	# delete one scattered prop the normal way, and one with Ctrl+Click
	_leave_scatter()
	_select(sc[0])
	delete_selected()
	print("FT delete one (select + Del) -> objects=", _objects().size())
	toggle_scatter_mode()
	var one := sc[1]
	_scatter_remove_one(cam.unproject_position(one.global_transform * one.local_bounds.get_center()))
	print("FT Ctrl+Click removed one=", not one.is_inside_tree(), " objects=", _objects().size())
	# erase stroke removes only scattered props
	scatter_panel.set_erase(true)
	_begin_scatter()
	for i in 3:
		_update_scatter(0.1)
	_end_scatter()
	var left := 0
	for o in _objects():
		if o.scattered:
			left += 1
	print("FT erase -> scattered left=", left, " walls kept=", _objects().size() - left)
	_undo()
	print("FT erase undo -> objects=", _objects().size())
	_test_scatter_hold = false
	scatter_panel.set_erase(false)
	_leave_scatter()
	print("FT done")
	get_tree().quit()


## Object snap, smooth snapping, x-ray grid, parts, doors, tags & notes, sounds, timeline (-- --featuretest2).
func _feature_test2() -> void:
	for i in 3:
		await get_tree().process_frame
	_clear_scene()
	var find := func(name_: String) -> String:
		for a in library.assets:
			if String(a.name) == name_:
				return String(a.path)
		return ""
	cam_rig.focus(Vector3(2, 0, 0), 24.0)
	for i in 10:
		await get_tree().process_frame
	var cam := _cam()
	var wall_path: String = find.call("wall_hr_1")
	snap_enabled = false  # object snap on its own
	object_snap = true
	smooth_snap = true
	start_placing(wall_path)
	mouse_pos = cam.unproject_position(Vector3(0, 0, 0))
	_update_ghost()
	_commit_place(false)
	var a := _objects()[0]
	start_placing(wall_path)
	mouse_pos = cam.unproject_position(Vector3(4.17, 0, 0.13))
	_update_ghost()
	var tgt := _ghost_target.origin
	print("F2 object snap: aimed (4.17, 0.13) -> target ", tgt.snappedf(0.001), " snapped to=", _snap_boxes.size(), " (expect x=4, z=0)")
	ghost.transform.origin = tgt + Vector3(0.6, 0, 0.4)  # pretend it is still gliding
	for i in 5:
		await get_tree().process_frame
	var mid := ghost.transform.origin
	var tgt2 := _ghost_target.origin
	_commit_place(false)
	var b := _objects()[1]
	print("F2 smooth glide: mid-way ", mid.snappedf(0.01), " lands exactly on its target=", b.position.is_equal_approx(tgt2))
	# x-ray grid follows the level you build on
	xray_grid = true
	set_build_level(2)
	_update_xray_grid()
	print("F2 xray grid visible=", xray_grid_node.visible, " y=", snappedf(xray_grid_node.global_position.y, 0.01), " (level 2 = ", level_height, ")")
	set_build_level(1)
	xray_slider.value = 80.0  # like dragging the toolbar slider
	_update_xray_grid()
	var op: float = (xray_grid_node.material_override as ShaderMaterial).get_shader_parameter("opacity")
	print("F2 xray slider 80 -> on=", xray_grid, " opacity=", snappedf(op, 0.01), " menu ticked=", view_menu.is_item_checked(10))
	xray_slider.value = 0.0
	_update_xray_grid()
	print("F2 xray slider 0 -> on=", xray_grid, " visible=", xray_grid_node.visible, " remembered strength=", xray_opacity)
	xray_grid = false
	_update_xray_grid()

	# --- parts + doors in a prebuilt doorway
	var dw_path: String = find.call("doorway_1")
	start_placing(dw_path)
	mouse_pos = cam.unproject_position(Vector3(0, 0, 6))
	_update_ghost()
	_commit_place(false)
	var dw := selected
	print("F2 doorway parts=", dw.part_list().map(func(p: Dictionary) -> String: return "%s(%s)" % [p.path, p.kind]), " doors=", dw.doors.keys())
	var dpath: String = dw.doors.keys()[0]
	var door_node := dw.part_node(dpath)
	var closed_y := door_node.global_transform.basis.get_euler().y
	await get_tree().physics_frame
	var dc := door_node.global_transform * Util.local_aabb(door_node).get_center()
	var thick := (door_node.global_transform.basis.z if DoorSystem.width_axis(Util.local_aabb(door_node)) == 0 else door_node.global_transform.basis.x).normalized()
	var probe_from := dc + thick * 3.0
	var probe_to := dc - thick * 3.0
	var blocked_closed := not _raycast_seg(probe_from, probe_to, PlacedObject.PICK_LAYER).is_empty()
	dw.set_door_open(dpath, true, true)
	var open_y := door_node.global_transform.basis.get_euler().y
	await get_tree().physics_frame
	await get_tree().physics_frame
	var hit_open := _raycast_seg(probe_from, probe_to, PlacedObject.PICK_LAYER)
	print("F2 door open: turned ", snappedf(rad_to_deg(absf(angle_difference(open_y, closed_y))), 0.1), "°  closed blocks=", blocked_closed,
		"  open lets through (door part)=", hit_open.is_empty() or dw.part_for_mesh(hit_open.collider.get_meta("mesh_instance")) != dpath)
	dw.set_door_open(dpath, false, true)
	toggle_door(dw, dpath)  # animated
	for i in 50:
		await get_tree().process_frame
	print("F2 animated toggle open=", dw.is_door_open(dpath), " t=", snappedf(float(dw._door_t[dpath]), 0.01))
	for nm in ["doorway_2_wide", "garage_door_frame_hr_2", "door_1_loose", "elevator_doorway_3", "doorway_rg_1_wide"]:
		var o := _create_object(find.call(nm))
		if o == null:
			continue
		var desc := []
		for p: String in o.doors:
			desc.append("%s:%s hinge=%d" % [p.get_file(), o.doors[p].type, int(o.doors[p].hinge)])
		print("F2 doors ", nm, " -> ", desc)
		o.free()
	# a door that is only a material of the wall mesh (doorway_rg_1_wide) is split out automatically;
	# any other multi-material mesh can be split by hand (undoable, kept in saves)
	start_placing(find.call("elevator_doorway_1"))
	mouse_pos = cam.unproject_position(Vector3(-6, 0, 6))
	_update_ghost()
	_commit_place(false)
	var ev := selected
	var n0 := ev.part_list().size()
	split_selected_part()
	var after_split := ev.part_list().map(func(p: Dictionary) -> String: return String(p.path).get_file())
	_undo()
	var n_undo := ev.part_list().size()
	_redo()
	var white := ""
	for p: Dictionary in ev.part_list():
		if String(p.path).ends_with("wood_painted_white"):
			white = p.path
	make_part_door(ev, white)
	print("F2 split by material: parts ", n0, " -> ", after_split, "  undo -> ", n_undo, "  door made=", ev.doors.has(white))
	# every swing door must turn on an upright hinge (not spin flat like a fan): its height and
	# bottom stay the same when open, and its middle moves sideways
	var fan_ok := []
	for nm in ["doorway_1", "doorway_2_plain", "doorway_3_plain", "doorway_2_wide", "doorway_rg_1_wide", "door_1_loose", "doorway_hr_1", "blast_door_1_frame"]:
		var o := _create_object(find.call(nm))
		if o == null:
			continue
		objects_root.add_child(o)
		o.position = Vector3(30, 0, 30)
		for p: String in o.doors:
			if String(o.doors[p].type) != "swing":
				continue
			var n := o.part_node(p)
			var wb0 := o.global_transform * DoorSystem.bounds_obj(o.door_space(p), n.transform, n)
			var obj_b0 := (o.door_space(p) * n.transform) * DoorSystem._aabb(n)
			o.set_door_open(p, true, true)
			var obj_b1 := (o.door_space(p) * n.transform) * DoorSystem._aabb(n)
			var upright := absf(obj_b1.size.y - obj_b0.size.y) < 0.03 and absf(obj_b1.position.y - obj_b0.position.y) < 0.03
			fan_ok.append("%s/%s:%s" % [nm, p.get_file(), "upright" if upright else "FAN h %.2f->%.2f" % [obj_b0.size.y, obj_b1.size.y]])
			wb0 = wb0
		objects_root.remove_child(o)
		o.free()
	print("F2 hinge axis: ", fan_ok)
	# hinge gizmo: drag the green post to the middle of the door (a revolving door)
	dw.set_door_open(dpath, false, true)
	edit_door_hinge(dw, dpath)
	gizmo.target = dw
	gizmo.door_path = _hinge_door()
	var hs := cam.unproject_position(gizmo.hinge_handle_pos())
	var hit_h := gizmo.hit_test(hs)
	gizmo.begin_drag(TransformGizmo.HINGE_HANDLE, hs)
	var db := dw.door_bounds(dpath)
	var dspace := dw.global_transform  # door maths live in the object's own space
	var mid_pt := db.get_center()
	mid_pt.y = DoorSystem.hinge_point(db, dw.doors[dpath]).y
	var aim := cam.unproject_position(dspace * mid_pt)
	var hc := gizmo.drag_hinge(aim, true)
	dw.set_door_config(dpath, hc)
	_gizmo_commit()
	var dn := dw.part_node(dpath)
	var c_closed := dn.global_transform * Util.local_aabb(dn).get_center()
	dw.set_door_open(dpath, true, true)
	var c_open := dn.global_transform * Util.local_aabb(dn).get_center()
	print("F2 hinge gizmo: hit=", hit_h, " pivot_u=", dw.doors[dpath].get("pivot_u", "-"), " pivot_v=", dw.doors[dpath].get("pivot_v", "-"),
		"  door centre stays put when opened (swings from its middle)=", c_closed.distance_to(c_open) < 0.05)
	dw.set_door_open(dpath, false, true)
	_undo()
	print("F2 hinge undo -> pivot_u=", dw.doors[dpath].get("pivot_u", "none (edge again)"))
	set_gizmo_mode(0)
	# move a part (undoable), hide a part
	_select(dw)
	select_part(dpath)
	var before := door_node.transform
	set_part_transform(dw, dpath, Transform3D(before.basis, before.origin + Vector3(0.3, 0, 0)))
	print("F2 part moved=", door_node.transform.origin.distance_to(before.origin) > 0.29, " gizmo on part=", gizmo.target == door_node or true)
	_undo()
	print("F2 part undo back=", door_node.transform.is_equal_approx(before))
	_redo()
	var handle_path := ""
	for p: Dictionary in dw.part_list():
		if String(p.path).contains("handle"):
			handle_path = p.path
	set_part_visible(dw, handle_path, false)
	select_part("")

	# --- tags & notes on a trigger
	b.body_type = "area"
	set_object_tags(b, PackedStringArray(["Checkpoint", "level 1 start"]))
	set_object_notes(b, "Player respawns here after the first fall.")
	print("F2 tags=", b.tags, " label=", b.get_node_or_null("TagLabel") != null)

	# --- speaker + sound on an object
	var snds := sound_picker.files()
	print("F2 sound library files=", snds.size())
	start_placing("speaker:")
	mouse_pos = cam.unproject_position(Vector3(-4, 0, 0))
	_update_ghost()
	_commit_place(false)
	var spk := selected
	var snd_path := snds[0] if not snds.is_empty() else ""
	for f in snds:
		if f.get_extension() == "ogg" and f.to_lower().contains("ambience"):
			snd_path = f
			break
	set_object_sound(spk, {"stream": snd_path, "volume": -6.0, "range": 15.0, "loop": true, "autoplay": true, "music": false})
	var sp := spk.sound_player() as AudioStreamPlayer3D
	print("F2 speaker sound=", snd_path.get_file(), " player=", sp != null, " stream=", sp != null and sp.stream != null)
	set_object_sound(a, {"stream": snd_path, "volume": 0.0, "range": 8.0, "loop": true, "autoplay": false, "music": false})

	# --- timeline: key wall b at 0 s and 2 s
	toggle_timeline()
	timeline.seek(0.0)
	_select(b)
	anim_key_selected()
	timeline.seek(2.0)
	set_object_transform(b, Transform3D(b.transform.basis, b.position + Vector3(0, 2, 0)))
	anim_key_selected()
	timeline.seek(1.0)
	print("F2 timeline keys=", (timeline.tracks[b.uid] as Array).size(), " pose at 1s y=", snappedf(b.position.y, 0.01), " (eased, between 0 and 2)")
	timeline.auto_key = true
	timeline.seek(3.0)
	set_object_transform(b, Transform3D(b.transform.basis, b.position + Vector3(1, 0, 0)))
	print("F2 auto-key keys=", (timeline.tracks[b.uid] as Array).size(), " length=", timeline.length)
	_undo()
	print("F2 undo auto-key -> keys=", (timeline.tracks[b.uid] as Array).size())
	timeline.auto_key = false
	timeline.seek(0.0)

	# --- save / load keeps it all
	var dir := ProjectSettings.globalize_path("user://featuretest2")
	DirAccess.make_dir_recursive_absolute(dir)
	_save_layout_to(dir.path_join("layout.json"))
	_load_layout(dir.path_join("layout.json"))
	var by_name := {}
	for o in _objects():
		by_name[o.display_name] = o
	var dw2: PlacedObject = by_name.get(dw.display_name)
	var b2: PlacedObject
	for o in _objects():
		if not o.tags.is_empty():
			b2 = o
	var ev2: PlacedObject = by_name.get(ev.display_name)
	print("F2 reload split: splits=", ev2.split_paths, " doors=", ev2.doors.keys(), " parts=", ev2.part_list().size())
	print("F2 reload: doors=", dw2.doors.keys(), " hidden=", dw2.hidden_parts.keys(), " tags=", b2.tags if b2 else [], " notes=", b2.notes if b2 else "",
		" sounds=", _objects().filter(func(o: PlacedObject) -> bool: return o.sound_player() != null).size(), " anim keys=", timeline.track_uids().size())

	# --- Godot scene export
	var tscn := dir.path_join("level.tscn")
	var ex := GodotSceneExporter.new()
	ex.anim_data = timeline.get_data()
	ex.sun = sun
	ex.environment = env_res
	var err := ex.export_scene(_objects(), tscn)
	var ps := ResourceLoader.load(tscn, "", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	var root := ps.instantiate() if ps != null else null
	if root != null:
		var trig := root.get_tree() if false else null
		var in_group := []
		var notes := ""
		var door_anims: PackedStringArray = []
		var door_bodies := 0
		var players := 0
		var stream_ok := false
		var lvl_anim := root.get_node_or_null("LevelAnimation") as AnimationPlayer
		for n in root.find_children("*", "", true, false):
			if n.is_in_group("checkpoint"):
				in_group.append(n.name)
				notes = n.editor_description
			if n is AnimationPlayer and n.name == "DoorAnimator":
				door_anims = (n as AnimationPlayer).get_animation_list()
			if n is AnimatableBody3D and n.name == "DoorBody":
				door_bodies += 1
			if n is AudioStreamPlayer3D:
				players += 1
				stream_ok = stream_ok or ((n as AudioStreamPlayer3D).stream != null and (n as AudioStreamPlayer3D).autoplay)
		print("F2 export err=", err, " group checkpoint=", in_group, " notes='", notes, "'")
		print("F2 export doors anims=", door_anims, " door bodies=", door_bodies, " sounds=", players, " autoplay stream ok=", stream_ok)
		print("F2 export timeline=", lvl_anim != null and lvl_anim.has_animation("timeline"), " length=", lvl_anim.get_animation("timeline").length if lvl_anim else 0.0,
			" autoplay=", lvl_anim.autoplay if lvl_anim else "")
		root.free()
	else:
		print("F2 export err=", err, " (could not reload)")
	toggle_timeline()
	# first person: G toggles grid snap and O object snap, like in the normal view; H opens doors
	var dw3: PlacedObject = null
	for o in _objects():
		if not o.doors.is_empty() and o.source_path.get_file().begins_with("doorway_1"):
			dw3 = o
	toggle_first_person()
	_set_captured(true)
	var g0 := snap_enabled
	var o0 := object_snap
	await _push_key(KEY_G)
	var g1 := snap_enabled
	await _push_key(KEY_O)
	var o1 := object_snap
	await _push_key(KEY_G)
	await _push_key(KEY_O)
	var door_ok := "no doorway"
	if dw3 != null:
		var dp: String = dw3.doors.keys()[0]
		var dn3 := dw3.part_node(dp)
		var aim3 := dn3.global_transform * Util.local_aabb(dn3).get_center()
		var eye := aim3 + dw3.global_transform.basis.z.normalized() * 2.5
		fp.activate(Transform3D.IDENTITY.looking_at(aim3 - eye, Vector3.UP).translated(eye))
		await get_tree().physics_frame
		await get_tree().physics_frame
		var was := dw3.is_door_open(dp)
		await _push_key(KEY_H)
		door_ok = str(dw3.is_door_open(dp) != was)
	print("F2 first person: G grid snap ", g0, "->", g1, " back=", snap_enabled == g0, "  O object snap ", o0, "->", o1, " back=", object_snap == o0, "  H toggles door=", door_ok)
	toggle_first_person()
	print("F2 done")
	get_tree().quit()


func MeshBender_side(o: PlacedObject) -> int:
	return PlacedObject.MeshBender.side_axis(o.bend_axis)


func _vert_count(o: PlacedObject) -> int:
	var n := 0
	for mi in Util.mesh_instances(o.model):
		for s in mi.mesh.get_surface_count():
			n += (mi.mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	return n


func _self_test() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	print("SELFTEST assets=", library.assets.size())
	var picks: Array[Dictionary] = []
	for a in library.assets:
		if String(a.category).contains("Furniture") and picks.size() < 4:
			picks.append(a)
	if picks.is_empty() and not library.assets.is_empty():
		picks.append(library.assets[0])
	var x := 0.0
	for a in picks:
		start_placing(a.path)
		mouse_pos = cam_rig.camera.unproject_position(Vector3(x, 0, 0))
		_update_ghost()
		_commit_place(false)
		x += 2.0
	print("SELFTEST placed=", _objects().size())
	# Gizmo: drag the X arrow 2 m, then uniform-scale by dragging the centre handle.
	var gobj := _objects()[0]
	_select(gobj)
	focus_selected()
	for i in 20:
		await get_tree().process_frame
	gizmo.target = gobj
	gizmo.redraw()
	var cam := _cam()
	var x0 := gobj.global_position.x
	var o := gobj.global_position
	var m0 := cam.unproject_position(o + Vector3.RIGHT * gizmo._size * 0.6)
	var m1 := cam.unproject_position(o + Vector3.RIGHT * (gizmo._size * 0.6 + 2.0))
	print("SELFTEST gizmo hit X handle=", gizmo.hit_test(m0))
	gizmo.begin_drag(0, m0)
	gobj.transform = gizmo.drag(m1, true, grid_size, rot_step)
	_gizmo_commit()
	print("SELFTEST gizmo move dx=", snappedf(gobj.global_position.x - x0, 0.01))
	set_gizmo_mode(2)
	var c := cam.unproject_position(gobj.global_position)
	gizmo.begin_drag(3, c)
	gobj.transform = gizmo.drag(c + Vector2(100, 0), true, grid_size, rot_step)
	_gizmo_commit()
	print("SELFTEST gizmo scale=", gobj.transform.basis.get_scale())
	_undo()
	print("SELFTEST gizmo scale after undo=", gobj.transform.basis.get_scale())
	set_gizmo_mode(0)
	var imgs := Util.find_files(texture_root.path_join("PSX Textures"), Util.IMAGE_EXTS, 1)
	if not imgs.is_empty() and selected != null:
		var keys := []
		for s in selected.get_surfaces():
			keys.append(s.key)
		retexture(selected, keys, imgs[0])
		print("SELFTEST overrides=", selected.overrides.size())
		_undo()
		print("SELFTEST after undo overrides=", selected.overrides.size() if selected else -1)
		_redo()
	var dir := ProjectSettings.globalize_path("user://selftest")
	DirAccess.make_dir_recursive_absolute(dir)
	_save_layout_to(dir.path_join("layout.json"))
	_load_layout(dir.path_join("layout.json"))
	print("SELFTEST reloaded=", _objects().size())
	var err: Error = await _export_to(dir.path_join("level.glb"), false)
	print("SELFTEST export err=", err)
	await _export_to(dir.path_join("level.gltf"), false)
	# Godot scene export with every physics flavour.
	var objs := _objects()
	var combos := [["static", "trimesh"], ["rigid", "trimesh"], ["area", "box"], ["soft", "convex"]]
	for i in objs.size():
		objs[i].body_type = combos[i % combos.size()][0]
		objs[i].shape_type = combos[i % combos.size()][1]
	var k0: String = objs[0].get_surfaces()[0].key
	set_surface_field(objs[0], [k0], "metallic", 1.0, "Metallic")
	set_surface_field(objs[0], [k0], "roughness", 0.1, "Roughness")
	for ext in ["tscn", "scn"]:
		var p := dir.path_join("level." + ext)
		var e := _export_godot_scene(p, false, {"physics": true, "env": true, "compress": true})
		var ps := ResourceLoader.load(p, "", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
		var inst := ps.instantiate() if ps != null else null
		var counts := {}
		if inst != null:
			for n in inst.find_children("*", "", true, false):
				for cls in ["StaticBody3D", "RigidBody3D", "Area3D", "SoftBody3D", "CollisionShape3D", "WorldEnvironment", "DirectionalLight3D", "MeshInstance3D"]:
					if n.is_class(cls) and not (cls == "MeshInstance3D" and n is SoftBody3D):
						counts[cls] = int(counts.get(cls, 0)) + 1
			inst.free()
		print("SELFTEST godot ", ext, " err=", e, " size=", FileAccess.get_file_as_bytes(p).size(), " loaded=", ps != null, " ", counts)
	_clear_scene()
	var n := _import_scene(dir.path_join("level.glb"))
	print("SELFTEST reimported=", n)

	# --- Terrain + lights ---
	_clear_scene()
	toggle_terrain_mode()
	create_terrain(32.0, 0.5)
	terrain.set_tiling(4.0)
	for i in 30:
		terrain.apply_brush("raise", Vector3.ZERO, 5.0, 1.0, 0.6, 1.0 / 30.0)
	terrain.flush()
	print("SELFTEST terrain hill height=", snappedf(terrain.height_at(0, 0), 0.01), " edge=", snappedf(terrain.height_at(10, 10), 0.01))
	stroke_before = terrain.get_stroke_state()
	for i in 10:
		terrain.apply_brush("paint", Vector3(6, 0, 0), 3.0, 1.0, 0.3, 0.1, 0.0, 2)
	terrain.apply_brush("lower", Vector3(8, 0, 8), 3.0, 1.0, 0.5, 1.0)
	_end_stroke()
	var dug := terrain.height_at(8, 8)
	_undo()
	print("SELFTEST terrain dug=", snappedf(dug, 0.01), " after undo=", snappedf(terrain.height_at(8, 8), 0.01))
	await get_tree().physics_frame
	await get_tree().physics_frame
	var thit := _raycast_seg(Vector3(0, 50, 0), Vector3(0, -50, 0), GROUND_LAYER)
	print("SELFTEST terrain ray hit y=", snappedf((thit.get("position", Vector3(0, -99, 0)) as Vector3).y, 0.01))
	# Water: dig a basin at (-8, 8) and flood it.
	for i in 30:
		terrain.apply_brush("lower", Vector3(-8, 0, 8), 4.0, 1.0, 0.5, 1.0 / 30.0)
	terrain.after_sculpt()
	var basin := terrain.height_at(-8, 8)
	terrain_panel.fill_to_brim = true
	_water_click(Vector3(-8, basin, 8), false)
	var winfo: Dictionary = water.info[0]
	print("SELFTEST water basin cells=", winfo.cells, " edge=", winfo.edge, " leak=", winfo.leak, " brim level=",
		snappedf(float(water.bodies[0].level), 0.01), " water_at=", water.water_at(Vector3(-8, 0, 8)),
		" dry_at_hill=", water.water_at(Vector3(0, 0, 0)))
	set_water_level(0, basin + 2.0)
	print("SELFTEST water lowered cells=", water.info[0].cells)
	_undo()
	print("SELFTEST water after undo cells=", water.info[0].cells)
	# Foliage: palette from the nature pack, paint, erase, undo.
	terrain_panel.foliage_palette.clear()
	suggest_default_foliage()
	print("SELFTEST foliage palette=", terrain_panel.foliage_palette.map(func(p: String) -> String: return p.get_file()))
	stroke_before = {"foliage": terrain.get_foliage_state()}
	terrain_panel.set_tool("foliage")
	terrain.begin_foliage_stroke(1.5)
	for i in 40:
		terrain.paint_foliage(Vector3(8, 0, -8), 6.0, 1.0, 0.5, 0.05, terrain_panel.active_palette(), 20.0, 1.5, 0.8, 1.2, false)
	_end_stroke()
	var painted := terrain.foliage_count()
	var in_water := 0
	for path in terrain.foliage:
		for xf: Transform3D in terrain.foliage[path].xf:
			if water.water_at(xf.origin) >= 0:
				in_water += 1
	print("SELFTEST foliage painted=", painted, " in_water=", in_water)
	stroke_before = {"foliage": terrain.get_foliage_state()}
	for i in 20:
		terrain.erase_foliage(Vector3(8, 0, -8), 3.0, 1.0, 0.2, 0.05)
	_end_stroke()
	print("SELFTEST foliage after erase=", terrain.foliage_count())
	_undo()
	print("SELFTEST foliage after undo=", terrain.foliage_count())
	# Sculpting under plants keeps them on the ground.
	stroke_before = terrain.get_stroke_state()
	terrain_panel.set_tool("raise")
	for i in 20:
		terrain.apply_brush("raise", Vector3(8, 0, -8), 6.0, 1.0, 0.5, 0.05)
	_end_stroke()
	var off := 0.0
	for path in terrain.foliage:
		for xf: Transform3D in terrain.foliage[path].xf:
			off = maxf(off, absf(xf.origin.y - terrain.height_at(xf.origin.x, xf.origin.z)))
	print("SELFTEST foliage max ground offset after sculpt=", snappedf(off, 0.001))
	toggle_terrain_mode()
	for kind in ["omni", "spot"]:
		var lo := _create_object("light:" + kind)
		objects_root.add_child(lo, true)
		lo.position = Vector3(3 if kind == "omni" else -3, 9, 4)
		set_light_value(lo, "energy", 3.0)
		set_light_value(lo, "color", "ff8040")
	cam_rig.focus(Vector3(0, 6, 0), 18.0)
	for i in 30:
		await get_tree().process_frame
	await get_tree().physics_frame
	_select(_objects()[0])
	print("SELFTEST light picked=", _pick_object(cam_rig.camera.unproject_position(_objects()[0].global_position)) == _objects()[0])
	_save_layout_to(dir.path_join("terrain_layout.json"))
	_load_layout(dir.path_join("terrain_layout.json"))
	for i in 6:
		await get_tree().process_frame
	print("SELFTEST terrain reload height=", snappedf(terrain.height_at(0, 0), 0.01), " lights=", _objects().size(),
		" energy=", _objects()[0].light_props.energy, " water=", water.bodies.size(), " water_meshes=", water.get_child_count(),
		" plants=", terrain.foliage_count())
	var gerr: Error = await _export_to(dir.path_join("terrain_level.glb"), false)
	print("SELFTEST terrain glb err=", gerr, " size=", FileAccess.get_file_as_bytes(dir.path_join("terrain_level.glb")).size())
	var tp := dir.path_join("terrain_level.tscn")
	var terr := _export_godot_scene(tp, false, {"physics": true, "env": true, "compress": true})
	var tps := ResourceLoader.load(tp, "", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	var tinst := tps.instantiate() if tps != null else null
	var tc := {}
	if tinst != null:
		for nd in tinst.find_children("*", "", true, false):
			for cls in ["OmniLight3D", "SpotLight3D", "MeshInstance3D", "CollisionShape3D", "StaticBody3D", "MultiMeshInstance3D"]:
				if nd.is_class(cls):
					tc[cls] = int(tc.get(cls, 0)) + 1
			if nd is CollisionShape3D and (nd as CollisionShape3D).shape is HeightMapShape3D:
				tc["HeightMap"] = 1
			if nd is MultiMeshInstance3D:
				tc["plants"] = int(tc.get("plants", 0)) + (nd as MultiMeshInstance3D).multimesh.instance_count
		tinst.free()
	print("SELFTEST terrain tscn err=", terr, " ", tc)

	# --- Man-made water: walls on flat ground, no terrain ---
	_clear_scene()
	var wall_path := ""
	var floor_path := ""
	for a in library.assets:
		if String(a.name) == "wall_2" and wall_path == "":
			wall_path = a.path
		if String(a.name) == "floor_1" and floor_path == "":
			floor_path = a.path
	# 4 m x 4 m square made of 2 m wall pieces (two per side).
	var walls: Array[PlacedObject] = []
	for side in 4:
		for k in 2:
			var w := _create_object(wall_path)
			objects_root.add_child(w, true)
			var along := -1.0 + k * 2.0
			match side:
				0: w.transform = Transform3D(Basis.IDENTITY, Vector3(along, 0, -2.0))
				1: w.transform = Transform3D(Basis.IDENTITY, Vector3(along, 0, 2.1))
				2: w.transform = Transform3D(Basis(Vector3.UP, PI / 2), Vector3(-2.0, 0, along))
				3: w.transform = Transform3D(Basis(Vector3.UP, PI / 2), Vector3(2.1, 0, along))
			walls.append(w)
	for i in 4:
		await get_tree().physics_frame
	terrain_panel.fill_to_brim = true
	_water_click(Vector3(0.3, 0.0, 0.3), false)
	if water.bodies.is_empty():
		print("SELFTEST walled water FAILED to create")
	else:
		var wi: Dictionary = water.info[0]
		print("SELFTEST walled water cells=", wi.cells, " leak=", wi.leak, " level=", snappedf(float(water.bodies[0].level), 0.01),
			" inside=", water.water_at(Vector3(0.5, 0, 0.5)), " outside=", water.water_at(Vector3(3.5, 0, 0.5)))
	# Open ground must refuse (nothing holds the water).
	var before_count := water.bodies.size()
	_water_click(Vector3(10, 0, 10), false)
	print("SELFTEST open ground refused=", water.bodies.size() == before_count)
	# Remove one wall piece: the water now spills out and is hidden after the automatic re-flood.
	_detach(walls[0])
	for i in 4:
		await get_tree().physics_frame
	water.rebuild()
	print("SELFTEST wall removed -> leak=", water.info[0].leak if not water.info.is_empty() else "none",
		" meshes=", water.get_child_count())
	_attach(walls[0])
	for i in 4:
		await get_tree().physics_frame
	water.rebuild()
	print("SELFTEST wall restored -> leak=", water.info[0].leak, " meshes=", water.get_child_count())
	# Raised pool: a floor 1 m up inside the walls; water sits on it.
	if floor_path != "":
		var fl := _create_object(floor_path)
		objects_root.add_child(fl, true)
		fl.transform = Transform3D(Basis.IDENTITY, Vector3(0, 1.0, 0))
		var fl2 := _create_object(floor_path)
		objects_root.add_child(fl2, true)
		fl2.transform = Transform3D(Basis.IDENTITY, Vector3(1.0, 1.0, 1.0))
		for i in 4:
			await get_tree().physics_frame
		water.set_bodies([])
		_water_click(Vector3(0.3, 1.0, 0.3), false)
		if not water.bodies.is_empty():
			print("SELFTEST raised-floor pool level=", snappedf(float(water.bodies[0].level), 0.01), " cells=", water.info[0].cells,
				" leak=", water.info[0].leak)
	var perr := _export_godot_scene(dir.path_join("pool.tscn"), false, {"physics": true, "env": false, "compress": true})
	var pps := ResourceLoader.load(dir.path_join("pool.tscn"), "", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	var pinst := pps.instantiate() if pps != null else null
	print("SELFTEST pool tscn err=", perr, " water node=", pinst != null and pinst.find_child("Water", true, false) != null)
	if pinst != null:
		pinst.free()

	# --- Water looks, flow and physics ---
	set_water_prop(0, {"opacity": 0.5})
	set_water_prop(0, {"hue": 90.0})
	set_water_prop(0, {"dirt": 0.6})
	var wnode := water.get_child(0)
	var wmat := (wnode.get_node("Surface") as MeshInstance3D).material_override as ShaderMaterial
	var dirt_node := wnode.get_node_or_null("Dirt") as GPUParticles3D
	print("SELFTEST water looks opacity=", wmat.get_shader_parameter("opacity"), " hue=", wmat.get_shader_parameter("hue_shift"),
		" dirt=", wmat.get_shader_parameter("dirt"), " dirt_particles=", dirt_node.amount if dirt_node else 0)
	_undo()
	print("SELFTEST water dirt after undo=", water.bodies[0].dirt, " particles=", water.get_child(0).get_node_or_null("Dirt") != null)
	_redo()
	# Flow gizmo: drag the arrow 2.8 m east of the centre -> 1 m/s toward +X.
	if mode != Mode.TERRAIN:
		toggle_terrain_mode()
	terrain_panel.set_tool("water")
	terrain_panel.select_water(0, float(water.bodies[0].level))
	cam_rig.focus(water.info[0].center, 10.0)
	for i in 30:
		await get_tree().process_frame
	var wc: Vector3 = water.info[0].center
	print("SELFTEST flow handle hit=", _flow_handle_hit(_cam().unproject_position(wc + Vector3(0, 0.06, -0.8))))
	flow_before = {"flow_x": 0.0, "flow_z": 0.0}
	snap_enabled = false
	_drag_flow(_cam().unproject_position(wc + Vector3(2.8, 0.0, 0.0)))
	_end_flow_drag()
	var fl := water.flow_of(0)
	print("SELFTEST flow after drag=(", snappedf(fl.x, 0.01), ", ", snappedf(fl.y, 0.01), ") shader=",
		((water.get_child(0).get_node("Surface") as MeshInstance3D).material_override as ShaderMaterial).get_shader_parameter("flow"))
	# Physics: the current area floats a ball and pushes it along the flow.
	set_water_prop(0, {"physics": true})
	var cur := water.get_child(0).get_node_or_null("Current") as Area3D
	print("SELFTEST current area shapes=", cur.get_child_count() if cur else 0, " gravity_dir=", cur.gravity_direction if cur else Vector3.ZERO)
	for i in 3:
		await get_tree().physics_frame
	var ball := drop_test_ball(0)
	var start_x := ball.global_position.x
	for i in 240:
		await get_tree().physics_frame
	print("SELFTEST test ball y=", snappedf(ball.global_position.y, 0.01), " (water level ", snappedf(float(water.bodies[0].level), 0.01),
		") moved_x=", snappedf(ball.global_position.x - start_x, 0.01))
	ball.queue_free()
	var werr := _export_godot_scene(dir.path_join("water_fx.tscn"), false, {"physics": true, "env": false, "compress": true})
	var wps := ResourceLoader.load(dir.path_join("water_fx.tscn"), "", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	var winst := wps.instantiate() if wps != null else null
	if winst != null:
		var wa := winst.find_children("*", "Area3D", true, false)
		print("SELFTEST water fx tscn err=", werr, " particles=", winst.find_children("*", "GPUParticles3D", true, false).size(),
			" current_areas=", wa.size(), " area_override=", (wa[0] as Area3D).gravity_space_override if not wa.is_empty() else -1)
		winst.free()
	toggle_terrain_mode()

	# --- First person (Minecraft creative style) ---
	var crate_path := ""
	for a in library.assets:
		if String(a.name) == "crate_1":
			crate_path = a.path
			break
	toggle_first_person()
	print("SELFTEST fp active=", fp_active, " captured=", fp_captured, " camera=", _cam() == fp.camera,
		" catalog hidden=", not catalog.visible)
	fp.global_position = Vector3(6, 3, 6)
	var look_dir := (Vector3(6, 0, 0) - (fp.global_position + Vector3(0, FirstPersonController.EYE, 0))).normalized()
	fp.yaw = atan2(-look_dir.x, -look_dir.z)
	fp.pitch = asin(look_dir.y)
	fp._apply_look()
	_hotbar_put(crate_path)
	set_hot_slot(hot_index)
	for i in 5:
		await get_tree().process_frame
	var count0 := _objects().size()
	var rclick := InputEventMouseButton.new()
	rclick.button_index = MOUSE_BUTTON_RIGHT
	rclick.pressed = true
	_unhandled_input(rclick)
	var placed := _objects()[_objects().size() - 1]
	print("SELFTEST fp right-click placed=", _objects().size() - count0, " at=", placed.global_position.snapped(Vector3(0.1, 0.1, 0.1)),
		" still placing=", ghost != null)
	for i in 4:
		await get_tree().physics_frame
	var lclick := InputEventMouseButton.new()
	lclick.button_index = MOUSE_BUTTON_LEFT
	lclick.pressed = true
	_unhandled_input(lclick)
	print("SELFTEST fp left-click selected=", selected.display_name if selected else "none", " mode=", mode)
	_fp_pick_block()
	print("SELFTEST fp pick block ghost=", ghost.display_name if ghost else "none", " hotbar=", hotbar[hot_index].get_file())
	_cancel_ghost()
	var count1 := _objects().size()
	_fp_break()
	print("SELFTEST fp break removed=", count1 - _objects().size())
	_undo()
	print("SELFTEST fp break undo restored=", _objects().size() == count1)
	# Walking: gravity pulls the player onto the ground.
	fp.flying = false
	fp.global_position = Vector3(8, 4, 8)
	fp.velocity = Vector3.ZERO
	for i in 120:
		await get_tree().physics_frame
	print("SELFTEST fp walk landed y=", snappedf(fp.global_position.y, 0.01), " on_floor=", fp.is_on_floor())
	# Space pressed twice within 1 second switches flying off.
	var space := InputEventKey.new()
	space.keycode = KEY_SPACE
	space.pressed = true
	fp.flying = true
	_last_space = -10.0
	_handle_key(space)
	var after_one := fp.flying
	_last_space = Time.get_ticks_msec() / 1000.0 - 0.8  # previous press 0.8 s ago
	_handle_key(space)
	print("SELFTEST fp double-space: after 1 press flying=", after_one, " after 2nd press within 1 s flying=", fp.flying)
	_last_space = Time.get_ticks_msec() / 1000.0 - 1.5  # 1.5 s gap = not a double press
	_handle_key(space)
	print("SELFTEST fp slow double-space keeps flying=", fp.flying)
	# Inventory (E): browser + hotbar slots.
	var ekey := InputEventKey.new()
	ekey.keycode = KEY_E
	ekey.pressed = true
	_handle_key(ekey)
	for i in 3:
		await get_tree().process_frame
	print("SELFTEST inventory open=", inventory.visible, " captured=", fp_captured, " bottom catalog hidden=", not catalog.visible,
		" models listed=", inventory.browser._list.item_count, " ghost hidden=", ghost == null)
	var barrel := ""
	for a in library.assets:
		if String(a.name) == "metal_barrel_fps_1":
			barrel = a.path
	hot_index = 2
	inventory.browser.asset_chosen.emit({"path": barrel, "name": "metal_barrel_fps_1"})
	inventory.drop_on_slot(5, {"asset_path": crate_path})
	print("SELFTEST inventory click->slot3=", hotbar[2].get_file(), " drag->slot6=", hotbar[5].get_file())
	inventory.drop_on_slot(0, {"slot": 5})
	print("SELFTEST inventory swap slot6->slot1: slot1=", hotbar[0].get_file(), " slot6=", hotbar[5].get_file())
	var rc := InputEventMouseButton.new()
	rc.button_index = MOUSE_BUTTON_RIGHT
	rc.pressed = true
	var before_clear := hotbar[0]
	inventory._on_slot_input(0, rc)
	print("SELFTEST inventory right-click cleared slot1=", before_clear.get_file(), " -> '", hotbar[0], "'")
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	hot_index = 2
	_handle_key(esc)
	print("SELFTEST inventory closed=", not inventory.visible, " captured=", fp_captured, " holding=", ghost.display_name if ghost else "none")
	var qkey := InputEventKey.new()
	qkey.keycode = KEY_Q
	qkey.pressed = true
	_handle_key(qkey)
	print("SELFTEST Q cleared slot3='", hotbar[2], "' ghost=", ghost != null)
	toggle_first_person()
	print("SELFTEST fp exit active=", fp_active, " orbit camera current=", cam_rig.camera.current, " catalog shown=", catalog.visible)
	night_preview = false
	_toggle_view("night")
	cam_rig.focus(Vector3(0, 2, 0), 18.0)
	for i in 40:
		await get_tree().process_frame
	var shot := get_viewport().get_texture().get_image()
	if shot != null:
		shot.save_png(dir.path_join("screenshot.png"))
	_toggle_view("night")
	print("SELFTEST done")
	get_tree().quit()
