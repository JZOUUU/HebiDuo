class_name TouchControls
extends Control
## Phone / tablet version of HebiBuild (Android): touch gestures, on-screen buttons and lighter graphics.
## Only created on touch devices (or with  -- --touch  for testing on a PC). Desktop is unchanged.
##
## Build view:  1 finger drag = orbit · tap = select / place · drag the selected object = move it
##              drag a gizmo handle = move / turn / size it · 2 fingers = pan, pinch = zoom, twist = turn
## First person: left stick = walk / fly · drag anywhere = look · buttons = place, remove, up, down...

const TOUCH_HELP := """TOUCH CONTROLS (phone)
  One finger drag: orbit the camera.   Two fingers: drag = pan, pinch = zoom, twist = turn.
  Tap: select an object / place the model you picked in the catalog (it keeps placing:
  tap Done to stop). Drag the selected object to move it, or drag the gizmo handles.
  Tool buttons on the left: Undo, Redo, Move / Turn / Size / Bend gizmo, Rotate, Delete,
  Copy, Up / Down, Level - / +, Snap, Focus, Done (cancel / deselect), Walk (first person).
  Paint, Terrain and Scatter: one finger paints, two fingers move the camera.
  First person: left stick walks (or flies), drag anywhere to look, buttons place / remove /
  pick, Up / Down, Fly, Items (the inventory) and Exit. Android Back = Esc.
  Your scenes save by themselves (also when you switch apps)."""

const SELECT := 0
const PLACE := 1
const MOVE := 2
const PAINT := 3

enum G { NONE, PENDING, ORBIT, MAIN, MULTI }

static var active := false

var main: Node
var gesture := G.NONE
var _press: InputEventMouseButton
var _press_pos := Vector2.ZERO
var _replaying := false
var _fingers := {}  # index -> position (fingers that started on the 3D view)
var _two_dist := 0.0
var _two_angle := 0.0
var _two_mid := Vector2.ZERO

var _tools: PanelContainer
var _tool_grid: GridContainer
var _tools_toggle: Button
var _user_opened := false  # you opened the Tools box yourself: it stays open even if it covers a bit
var _gizmo_btns: Array[Button] = []
var _snap_btn: Button
var _fp_bar: PanelContainer
var _fp_items_btn: Button
var _stick: Panel
var _stick_knob: Panel
var _stick_finger := -1
var _stick_center := Vector2.ZERO
var _more_btn: Button
var _more_items: Array[Control] = []
var _last_vs := Vector2.ZERO
var _toast: Label
var _insets := Rect2(-1, -1, -1, -1)  # left, top, right, bottom last applied


static func wanted() -> bool:
	return OS.has_feature("mobile") or "--touch" in OS.get_cmdline_user_args()


## Tests only: pretend screen density (px per dp) and safe area.
static var test_density := 0.0
static var test_safe := Rect2()


## Pixels per dp (Android "density": 2.625 on a typical 1080p phone). Falls back to DPI / 160.
static func density() -> float:
	if test_density > 0.0:
		return test_density
	var d := DisplayServer.screen_get_scale()
	if d <= 1.0 and OS.has_feature("mobile"):
		d = DisplayServer.screen_get_dpi() / 160.0
	return maxf(1.0, d)


## The part of the screen not covered by notches, camera holes, rounded corners or the gesture bar.
static func safe_rect(vp: Viewport) -> Rect2:
	var full := Rect2(Vector2.ZERO, vp.get_visible_rect().size)
	if test_safe.has_area():
		return test_safe
	if OS.has_feature("mobile"):
		var r := Rect2(DisplayServer.get_display_safe_area())
		if r.has_area():
			return full.intersection(r)
	return full


## UI scale for touch screens: 1 logical px = 1 dp, so text (15 dp) is readable and buttons (44+ dp with
## UiTheme.touch_pad) are finger-sized on every phone / tablet - but never so big that the layout runs out of
## room (it needs about 640 x 360 logical px).
static func ui_scale_for(vs: Vector2) -> float:
	var room := minf(minf(vs.x, vs.y) / 360.0, maxf(vs.x, vs.y) / 640.0)
	return snappedf(clampf(minf(density(), room), 1.0, 4.0), 0.05)


## Phones (short side under 600 dp) stay in landscape - the editor needs the width. Tablets and
## foldables turn freely.
static func is_phone(screen: Vector2) -> bool:
	return minf(screen.x, screen.y) / density() < 600.0


## Called once by the app after its UI is built.
static func setup(app: Node) -> TouchControls:
	active = true
	UiTheme.touch_pad = 4.0  # finger-sized buttons, fields and menu rows
	if OS.has_feature("mobile"):
		var scr := Vector2(DisplayServer.screen_get_size())
		DisplayServer.screen_set_orientation(DisplayServer.SCREEN_SENSOR_LANDSCAPE if is_phone(scr)
			else DisplayServer.SCREEN_SENSOR)
	var layer := CanvasLayer.new()
	layer.layer = 3
	app.add_child(layer)
	var tc := TouchControls.new()
	tc.main = app
	layer.add_child(tc)
	tc._build()
	if is_phone(Vector2(DisplayServer.screen_get_size()) if OS.has_feature("mobile") else app.get_viewport().get_visible_rect().size):
		tc._tool_grid.visible = false  # phones: the Tools box starts folded (tap "Tools" to open it)
		tc._tools_toggle.text = "Tools ▸"
	tc._two_column_snap_popover()
	tc._lighter_graphics()
	tc._slim_toolbar()
	app.help_dialog.dialog_text = TOUCH_HELP + "\n\n" + String(app.help_dialog.dialog_text)
	app._panel_user_choice = 0  # side panel starts hidden on a phone (Panel button shows it)
	app.get_tree().node_added.connect(func(n: Node) -> void:
		if not app.is_ancestor_of(n):
			return  # another app in the same window (phone Hebi Duo)
		if n is Window and tc.theme != null:
			(n as Window).theme = tc.theme  # file dialogs etc. made later
		elif n is BaseButton:
			tc._floor_one.call_deferred(n))  # menu cards, category buttons... made later
	for c in app.hud.get_children():
		if c is Label and String((c as Label).text).begins_with("WASD"):
			(c as Label).visible = false  # keyboard help line: the touch buttons replace it
	if "--touchtest" in OS.get_cmdline_user_args():
		tc._touch_test.call_deferred()
	elif "--touchshot" in OS.get_cmdline_user_args():
		tc._touch_shots.call_deferred()
	return tc


# =============================================================================
# Setup
# =============================================================================

func _lighter_graphics() -> void:
	Engine.max_fps = 60
	var env: Environment = main.env_res
	env.ssao_enabled = false
	env.glow_enabled = false
	var sun: DirectionalLight3D = main.sun
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.directional_shadow_max_distance = 60.0
	RenderingServer.directional_shadow_atlas_set_size(2048, true)
	var vp := get_viewport()
	vp.msaa_3d = Viewport.MSAA_DISABLED
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	# Phones have very sharp screens: render the 3D a bit below full resolution (saves a lot of battery).
	var w := vp.get_visible_rect().size.x
	vp.scaling_3d_scale = 0.7 if w > 1800.0 else (0.85 if w > 1200.0 else 1.0)


## The top bar is already short (menus, Snap pop-over, Animate, panel buttons); on a phone the
## window buttons hide (there is no window) and long labels get shorter.
func _slim_toolbar() -> void:
	(main.timeline_button as Button).text = "Animate"
	if main._win_buttons != null:
		main._win_buttons.visible = false
	# "More" (snap, grid size, rotation step, stamp, storey height) is now the Snap pop-over.
	_more_btn = main.snap_button


func _build() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# --- build tools (left side of the 3D view) ---
	_tools = PanelContainer.new()
	_tools.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_tools)
	var col := VBoxContainer.new()
	_tools.add_child(col)
	_tools_toggle = _btn(col, "Tools ▾", func() -> void:
		_tool_grid.visible = not _tool_grid.visible
		_user_opened = _tool_grid.visible
		_tools_toggle.text = "Tools ▾" if _tool_grid.visible else "Tools ▸"
		_tools.reset_size())
	_tool_grid = GridContainer.new()
	_tool_grid.columns = 3
	col.add_child(_tool_grid)
	_btn(_tool_grid, "Undo", func() -> void: main._undo())
	_btn(_tool_grid, "Redo", func() -> void: main._redo())
	_btn(_tool_grid, "Done", func() -> void: main._cancel_or_deselect())
	var names := ["Move", "Turn", "Size", "Bend"]
	var group := ButtonGroup.new()
	for i in 4:
		var b := _btn(_tool_grid, names[i], func() -> void: main.set_gizmo_mode(i))
		b.toggle_mode = true
		b.button_group = group
		_gizmo_btns.append(b)
	_btn(_tool_grid, "Rotate", func() -> void: main._rotate_step(1.0))
	_btn(_tool_grid, "Delete", func() -> void: main.delete_selected())
	_btn(_tool_grid, "Copy", func() -> void: main.duplicate_selected())
	_btn(_tool_grid, "Up", func() -> void: main._elevate(1.0))
	_btn(_tool_grid, "Down", func() -> void: main._elevate(-1.0))
	_btn(_tool_grid, "Focus", func() -> void: main.focus_selected())
	_btn(_tool_grid, "Level -", func() -> void: main.set_build_level(main.build_level - 1))
	_btn(_tool_grid, "Level +", func() -> void: main.set_build_level(main.build_level + 1))
	_snap_btn = _btn(_tool_grid, "Snap", func() -> void: main._set_snap(not main.snap_enabled))
	_snap_btn.toggle_mode = true
	_btn(_tool_grid, "Walk", func() -> void: main.toggle_first_person())
	_btn(_tool_grid, "Help", func() -> void: main._show_help())

	# --- first person: stick (bottom left) + buttons (bottom right) ---
	_stick = Panel.new()
	_stick.mouse_filter = Control.MOUSE_FILTER_STOP
	_stick.add_theme_stylebox_override("panel", UiTheme.bubble(Color(0.05, 0.05, 0.07, 0.45), 999, Color(1, 1, 1, 0.25), 2))
	add_child(_stick)
	_stick_knob = Panel.new()
	_stick_knob.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stick_knob.add_theme_stylebox_override("panel", UiTheme.bubble(Color(UiTheme.GREEN, 0.85), 999))
	_stick.add_child(_stick_knob)
	_fp_bar = PanelContainer.new()
	_fp_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_fp_bar)
	var fg := GridContainer.new()
	fg.columns = 4
	_fp_bar.add_child(fg)
	_btn(fg, "Place", func() -> void:
		if main.fp_captured:
			main._fp_place())
	_btn(fg, "Remove", func() -> void:
		if main.fp_captured:
			main._fp_break())
	_btn(fg, "Pick", func() -> void:
		if main.fp_captured:
			main._fp_pick_block())
	_btn(fg, "Rotate", func() -> void: main._rotate_step(1.0))
	var up := _btn(fg, "Up", Callable())
	up.button_down.connect(func() -> void: main.fp.touch_up = 1.0)
	up.button_up.connect(func() -> void: main.fp.touch_up = 0.0)
	var down := _btn(fg, "Down", Callable())
	down.button_down.connect(func() -> void: main.fp.touch_up = -1.0)
	down.button_up.connect(func() -> void: main.fp.touch_up = 0.0)
	_btn(fg, "Fly", func() -> void:
		main.fp.toggle_flying()
		main.flash("Flying" if main.fp.flying else "Walking (gravity on)"))
	_btn(fg, "Door", func() -> void:
		var dr: Array = main._door_at(main._screen_center())
		if not dr.is_empty():
			main.toggle_door(dr[0], dr[1])
		else:
			main.flash("Look at a door, then tap Door."))
	_fp_items_btn = _btn(fg, "Items", func() -> void: main._set_captured(not main.fp_captured))
	_btn(fg, "Undo", func() -> void: main._undo())
	_btn(fg, "Slot +", func() -> void: main.set_hot_slot(main.hot_index + 1))
	_btn(fg, "Exit", func() -> void: main.toggle_first_person())
	_toast = Label.new()
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast.autowrap_mode = TextServer.AUTOWRAP_OFF
	_toast.add_theme_stylebox_override("normal", UiTheme.bubble(Color(0.05, 0.05, 0.07, 0.8), 14))
	_toast.visible = false
	add_child(_toast)


## Notches, camera holes, rounded corners and the gesture bar: the panels, hotbar and inventory keep clear.
func _apply_safe_area() -> void:
	var vs := get_viewport_rect().size
	var safe := safe_rect(get_viewport())
	var ins := Rect2(safe.position.x, safe.position.y, vs.x - safe.end.x, vs.y - safe.end.y)
	if ins == _insets:
		return
	_insets = ins
	var vbox := main._ui_root.get_child(0) as Control
	vbox.offset_left = 8 + ins.position.x
	vbox.offset_top = 8 + ins.position.y
	vbox.offset_right = -8 - ins.size.x
	vbox.offset_bottom = -8 - ins.size.y
	var bar := (main.hotbar_slots[0] as Control).get_parent() as Control
	bar.set_meta("base_bottom", bar.get_meta("base_bottom", bar.offset_bottom))
	bar.offset_bottom = float(bar.get_meta("base_bottom")) - ins.size.y
	var inv := main.inventory as Control
	inv.offset_left = ins.position.x
	inv.offset_top = ins.position.y
	inv.offset_right = -ins.size.x
	inv.offset_bottom = -ins.size.y
	main._apply_responsive.call_deferred(true)


## Every button at least 44 x 44 dp (logical px) - icon-only and tinted buttons included. Absolute
## floor, so it never compounds with the UI rescale (which works from each control's 1x size).
func _finger_floor() -> void:
	var m := 44.0 * UiTheme.ui_scale
	var roots: Array[Node] = [main._ui_root, main.hud.get_parent(), self]
	for w in main.find_children("*", "Window", true, false):
		roots.append(w)
	for r in roots:
		for c in r.find_children("*", "BaseButton", true, false):
			var b := c as Control
			b.custom_minimum_size = Vector2(maxf(b.custom_minimum_size.x, m), maxf(b.custom_minimum_size.y, m))


## Inventory on small screens: the keyboard hint line hides (always on touch screens) and the
## 9 hotbar slots shrink to fit the width. Called by the app on every resize (PC too).
static func fit_inventory(inv: Control, vs: Vector2, k: float) -> void:
	inv.browser.set_narrow(vs.x / k < 1450.0)
	inv.browser.set_tight(vs.x / k < 940.0)
	var head := (inv.get_child(0) as Control).get_child(0) as Control
	if head.get_child_count() > 1:
		(head.get_child(1) as Control).visible = not active and vs.x / k > 1300.0  # "Click a model... E / Esc"
	var row := (inv._slots[0] as Control).get_parent() as Control
	var avail := vs.x * 0.96 - 40.0 * k
	var hl := row.get_child(0) as Control
	hl.visible = avail > 11.0 * 72.0 * k
	var slot := floorf(minf(72.0 * k, (avail - 140.0 * k) / 9.0 - 6.0 * k))
	for s in inv._slots:
		var c := s as Control
		c.set_meta("no_scale", true)
		if not is_equal_approx(c.custom_minimum_size.x, slot):
			c.custom_minimum_size = Vector2(slot, slot)


func _floor_one(b: Variant) -> void:
	if is_instance_valid(b) and b is Control:
		var m := 44.0 * UiTheme.ui_scale
		var c := b as Control
		c.custom_minimum_size = Vector2(maxf(c.custom_minimum_size.x, m), maxf(c.custom_minimum_size.y, m))


## Snap pop-over in two columns (it is too tall for a phone in landscape), kept on screen.
func _two_column_snap_popover() -> void:
	var pop: PopupPanel = main._snap_popup
	var sp := pop.get_child(0) as VBoxContainer
	var col2 := VBoxContainer.new()
	col2.add_theme_constant_override("separation", 6)
	var moving := false
	for c in sp.get_children():
		if c is Label and (c as Label).text == "Placing":
			moving = true
		if moving:
			sp.remove_child(c)
			col2.add_child(c)
	pop.remove_child(sp)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 16)
	hb.add_child(sp)
	hb.add_child(col2)
	pop.add_child(hb)
	main.snap_button.pressed.connect(func() -> void:
		await get_tree().process_frame
		var safe := safe_rect(get_viewport())
		var p := Vector2(pop.position)
		p.x = clampf(p.x, safe.position.x, safe.end.x - pop.size.x)
		p.y = clampf(p.y, safe.position.y, safe.end.y - pop.size.y)
		pop.position = Vector2i(p))


func _btn(parent: Control, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if cb.is_valid():
		b.pressed.connect(cb)
	parent.add_child(b)
	return b


# =============================================================================
# Layout (every frame: cheap, and follows the window / panels)
# =============================================================================

func _process(_delta: float) -> void:
	var menu_open: bool = main.main_menu != null and main.main_menu.visible
	var blocked: bool = menu_open or main.replay != null
	var fp_on: bool = main.fp_active
	var view: Rect2 = main._view_area.get_global_rect()
	var k := UiTheme.ui_scale
	if theme != main._ui_root.theme:
		theme = main._ui_root.theme  # same bubbly theme (and size) as the rest of the app
		_tools.reset_size()
		# Pop-ups (menus, Snap pop-over, dialogs) are separate windows: give them the finger-sized theme too.
		for w in main.find_children("*", "Window", true, false):
			(w as Window).theme = theme
		_finger_floor.call_deferred()
	_apply_safe_area()
	# Short screens (phones in landscape): the Build / Decorate panel starts folded (top-bar button opens it).
	var vsz := get_viewport_rect().size
	if vsz != _last_vs:
		_last_vs = vsz
		_finger_floor.call_deferred()
		if vsz.y / k < 460.0 and not main._catalog_hidden:
			main._catalog_hidden = true
			main._apply_responsive(true)
	# Messages, when the status bar is folded away on short screens.
	_toast.visible = not main._status_bar.visible and String(main._message) != "" and not blocked \
		and not main.inventory.visible
	if _toast.visible:
		_toast.text = String(main._message)
		_toast.reset_size()
		var tb := view.end.y
		if fp_on:
			tb = (main.hotbar_slots[0] as Control).get_global_rect().position.y  # above the hotbar
		var cx := get_viewport_rect().size.x * 0.5 if fp_on else view.get_center().x
		_toast.position = Vector2(cx - _toast.size.x * 0.5, tb - _toast.size.y - 8.0 * k)
	_tools.visible = not blocked and not fp_on and view.size.y > 120.0
	if _tools.visible:
		_tools.position = view.position + Vector2(4, 4) * k
		# Short 3D view (catalog open): lay the buttons out wider instead of taller.
		var bh := _gizmo_btns[0].size.y + 6.0 * k
		var head := _tools_toggle.size.y + 30.0 * k
		# Still too short: fold the box away (tap "Tools" to open it) so it never covers the catalog.
		var cols := 3 if head + 6.0 * bh <= view.size.y else 6
		var fits := head + (18 / cols) * bh <= view.size.y
		if cols != _tool_grid.columns or (not fits and _tool_grid.visible and not _user_opened):
			_tool_grid.columns = cols
			if not fits and not _user_opened:
				_tool_grid.visible = false
				_tools_toggle.text = "Tools ▸"
			_tools.reset_size()
		# Never hang over the panels below the 3D view: fold, and if even the "Tools" tab doesn't fit, hide.
		if _tools.position.y + _tools.get_combined_minimum_size().y > view.end.y:
			if _tool_grid.visible:
				_tool_grid.visible = false
				_tools_toggle.text = "Tools ▸"
				_tools.reset_size()
			if _tools.position.y + _tools.get_combined_minimum_size().y > view.end.y:
				_tools.visible = false
		for i in 4:
			_gizmo_btns[i].set_pressed_no_signal(main.gizmo_buttons[i].button_pressed)
		_snap_btn.set_pressed_no_signal(main.snap_enabled)
	_fp_bar.visible = not blocked and fp_on
	_stick.visible = _fp_bar.visible and main.fp_captured
	if _fp_bar.visible:
		var playing: bool = main.fp_captured
		_fp_items_btn.text = "Items" if playing else "Back"
		# Inventory open: only Back + Exit, tucked in its top corner so the models and hotbar stay free.
		for b in _fp_items_btn.get_parent().get_children():
			(b as Control).visible = playing or b == _fp_items_btn or (b as Button).text == "Exit"
		var safe := safe_rect(get_viewport())
		# Above the hotbar (and the status bar), inside the safe area.
		var bottom: float = (main.hotbar_slots[0] as Control).get_global_rect().position.y - 8.0 * k
		if main._status_bar.visible:
			bottom = minf(bottom, main._status_bar.get_global_rect().position.y - 8.0 * k)
		var fg := _fp_items_btn.get_parent() as GridContainer
		var room_h := bottom - view.position.y
		fg.columns = 4 if playing and room_h < 3.6 * 50.0 * k else (3 if playing else 2)
		_fp_bar.reset_size()
		if playing:
			_fp_bar.position = Vector2(safe.end.x - _fp_bar.size.x - 12.0 * k, bottom - _fp_bar.size.y)
		else:
			var inv: Rect2 = main.inventory.get_global_rect()
			_fp_bar.position = Vector2(inv.end.x - _fp_bar.size.x - 6.0 * k, inv.position.y + 6.0 * k)
		var d := clampf(minf(130.0 * k, room_h * 0.7), 90.0 * k, 130.0 * k)
		_stick.size = Vector2(d, d)
		_stick.position = Vector2(safe.position.x + 20 * k, bottom - d)
		_stick_knob.size = Vector2(d, d) * 0.4
		if _stick_finger < 0:
			_stick_knob.position = (_stick.size - _stick_knob.size) * 0.5
	if not _stick.visible and _stick_finger >= 0:
		_release_stick()
	# A model picked in the catalog starts in the middle of the 3D view (not under an old tap).
	if main.ghost != null and main.mode == PLACE and not fp_on and not view.has_point(main.mouse_pos):
		main.mouse_pos = view.get_center()


# =============================================================================
# Gestures
# =============================================================================

## Called first thing in the app's _unhandled_input. Returns true when a mouse event made from a
## touch should NOT reach the app (it is a camera gesture, or a tap that is replayed on release).
func filter_mouse(event: InputEvent) -> bool:
	if _replaying or not (event is InputEventMouse) or event.device != InputEvent.DEVICE_ID_EMULATION:
		return false
	if main.fp_active:
		# First person: drags look around (handled from the touch events); a tap = click at the crosshair.
		if not main.fp_captured:
			return false
		if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			var mb := event as InputEventMouseButton
			if mb.pressed:
				_press = mb.duplicate()
				_press_pos = mb.position
				gesture = G.PENDING
			elif gesture == G.PENDING and mb.position.distance_to(_press_pos) < _tap_slop():
				_replay(_press, mb)
			if not mb.pressed:
				gesture = G.NONE
		return true
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return false
		if mb.pressed:
			if _fingers.size() >= 2:
				gesture = G.MULTI
				return true
			if _wants_drag(mb.position):
				gesture = G.MAIN
				return false
			gesture = G.PENDING
			_press = mb.duplicate()
			_press_pos = mb.position
			return true
		var g := gesture
		gesture = G.NONE
		if g == G.MAIN:
			return false
		if g == G.PENDING:
			_replay(_press, mb)
		return true
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		match gesture:
			G.MAIN:
				return false
			G.PENDING:
				if mm.position.distance_to(_press_pos) > _tap_slop():
					gesture = G.ORBIT
				return true
			G.ORBIT:
				main.cam_rig.orbit(mm.relative / maxf(1.0, UiTheme.ui_scale))
				return true
			G.MULTI:
				return true
		return false
	return false


func _tap_slop() -> float:
	return 14.0 * maxf(1.0, UiTheme.ui_scale)


## Should a finger going down here act on the level (drag a handle, the selected object, a brush)
## instead of turning the camera?
func _wants_drag(pos: Vector2) -> bool:
	var m: int = main.mode
	if m > PAINT:
		return true  # terrain / scatter brushes
	if m == MOVE and main.move_by_drag:
		return true
	if m != SELECT:
		return false  # place / move / paint: drag = camera, tap = do it
	if main.gizmo.target != null and main.gizmo.hit_test(pos) >= 0:
		return true
	return main.selected != null and main._pick_object(pos) == main.selected


## A tap: aim at the tapped spot first (so a model lands where you tapped), then click.
func _replay(press: InputEventMouseButton, release: InputEventMouseButton) -> void:
	if press == null:
		return
	_replaying = true
	if not main.fp_captured:
		main.mouse_pos = press.position
		if main.ghost != null:
			main._update_ghost()
	main._unhandled_input(press)
	main._unhandled_input(release)
	_replaying = false


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed and _stick.visible and _stick_finger < 0 and _stick.get_global_rect().grow(20).has_point(st.position):
			_stick_finger = st.index
			_stick_center = _stick.get_global_rect().get_center()
			_move_stick(st.position)
			return
		if not st.pressed:
			if st.index == _stick_finger:
				_release_stick()
			if _fingers.erase(st.index) and _fingers.size() < 2 and gesture == G.MULTI:
				gesture = G.NONE if _fingers.is_empty() else G.MULTI
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		if sd.index == _stick_finger:
			_move_stick(sd.position)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed and st.index != _stick_finger:
			_fingers[st.index] = st.position
			if _fingers.size() == 2:
				_begin_two()
	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		if not _fingers.has(sd.index):
			return
		_fingers[sd.index] = sd.position
		if main.fp_active and main.fp_captured:
			main.fp.look(sd.relative * 1.4 / maxf(1.0, UiTheme.ui_scale))
		elif _fingers.size() >= 2:
			_update_two()


## Second finger down: stop whatever the first finger started (stroke, handle drag...) and switch to
## camera pan / pinch / twist.
func _begin_two() -> void:
	if main.fp_active:
		return
	if gesture == G.MAIN:
		if main.gizmo.dragging:
			main._gizmo_cancel()
		if main.stroke_active:
			main._end_stroke()
		if main.scatter_active:
			main._end_scatter()
		if main.flow_dragging:
			main._end_flow_drag()
		if main.mode == MOVE and main.move_by_drag:
			main._commit_move()
		main.press_obj = null
	gesture = G.MULTI
	var p := _two()
	_two_mid = (p[0] + p[1]) * 0.5
	_two_dist = maxf(1.0, p[0].distance_to(p[1]))
	_two_angle = (p[1] - p[0]).angle()


func _update_two() -> void:
	if gesture != G.MULTI:
		_begin_two()
		return
	var p := _two()
	var mid := (p[0] + p[1]) * 0.5
	var dist := maxf(1.0, p[0].distance_to(p[1]))
	var ang := (p[1] - p[0]).angle()
	var k := maxf(1.0, UiTheme.ui_scale)
	main.cam_rig.pan((mid - _two_mid) / k)
	main.cam_rig.zoom_by(_two_dist / dist)
	main.cam_rig.yaw -= wrapf(ang - _two_angle, -PI, PI)
	_two_mid = mid
	_two_dist = dist
	_two_angle = ang


func _two() -> Array[Vector2]:
	var keys := _fingers.keys()
	keys.sort()
	return [_fingers[keys[0]], _fingers[keys[1]]]


func _move_stick(pos: Vector2) -> void:
	var r := _stick.size.x * 0.5
	var off := (pos - _stick_center).limit_length(r)
	_stick_knob.position = _stick.size * 0.5 + off - _stick_knob.size * 0.5
	var v := off / r
	main.fp.touch_move = v if v.length() > 0.15 else Vector2.ZERO


func _release_stick() -> void:
	_stick_finger = -1
	main.fp.touch_move = Vector2.ZERO
	_stick_knob.position = (_stick.size - _stick_knob.size) * 0.5


# =============================================================================
# Android: Back button = Esc, save when the app goes to the background
# =============================================================================

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		for pressed in [true, false]:
			var ev := InputEventKey.new()
			ev.keycode = KEY_ESCAPE
			ev.physical_keycode = KEY_ESCAPE
			ev.pressed = pressed
			Input.parse_input_event(ev)
	elif what == NOTIFICATION_APPLICATION_PAUSED:
		if main != null and main.current_scene_id != "":
			main._autosave(true)
		if main != null:
			main._save_settings()


# =============================================================================
# Self test (run with:  godot --headless --path . -- --touch --touchtest)
# =============================================================================

func _touch_test() -> void:
	SceneStore.root_path = "user://scenes_touchtest"
	for i in 5:
		await get_tree().process_frame
	get_window().size = Vector2i(2400, 1080)  # a typical phone, landscape
	main.menu_new_scene()
	var wait_from := Time.get_ticks_msec()
	while main.main_menu.visible and Time.get_ticks_msec() - wait_from < 2000:
		await get_tree().process_frame  # the menu fades out
	for i in 8:
		await get_tree().process_frame
	var ok := true
	var view: Rect2 = main._view_area.get_global_rect()
	var c := view.get_center()
	print("TOUCHTEST ui_scale=", UiTheme.ui_scale, " view=", view.size, " tools visible=", _tools.visible)
	# 1) one-finger drag on empty ground orbits
	var yaw0: float = main.cam_rig.yaw
	await _t_drag(0, c, c + Vector2(240, 0))
	var orbit_ok: bool = absf(main.cam_rig.yaw - yaw0) > 0.1 and main._objects().is_empty()
	print("TOUCHTEST orbit yaw change=", snappedf(main.cam_rig.yaw - yaw0, 0.01), " ok=", orbit_ok)
	ok = ok and orbit_ok
	# 2) pick a model, tap: it lands where you tapped
	main.cam_rig.reset()
	for i in 10:
		await get_tree().process_frame
	var path := ""
	for a in main.library.assets:
		if String(a.name).begins_with("crate") or String(a.name).begins_with("barrel"):
			path = a.path
			break
	if path == "" and not main.library.assets.is_empty():
		path = main.library.assets[0].path
	main.start_placing(path)
	var spot := c + Vector2(120, 60)
	var cam: Camera3D = main.cam_rig.camera
	var want: Variant = Plane(Vector3.UP, 0).intersects_ray(cam.project_ray_origin(spot), cam.project_ray_normal(spot))
	await _t_tap(0, spot)
	var objs: Array = main._objects()
	var placed_ok := objs.size() == 1 and want != null and Vector2(objs[0].position.x, objs[0].position.z).distance_to(
		Vector2(want.x, want.z)) < 1.5
	print("TOUCHTEST tap to place: objects=", objs.size(), " at=", objs[0].position if objs.size() > 0 else null, " tapped ground=", want, " ok=", placed_ok)
	ok = ok and placed_ok
	main._cancel_or_deselect()  # Done: stop stamping
	main._cancel_or_deselect()
	# 3) tap the object: selected
	await _t_tap(0, cam.unproject_position(objs[0].global_position + Vector3(0, 0.2, 0)) if objs.size() > 0 else spot)
	var sel_ok: bool = objs.size() > 0 and main.selected == objs[0]
	print("TOUCHTEST tap selects=", sel_ok)
	ok = ok and sel_ok
	# 4) pinch out = zoom in, two-finger drag = pan
	var d0: float = main.cam_rig._dist_goal
	var t0: Vector3 = main.cam_rig.target
	_t_event(0, c - Vector2(50, 0), true)
	_t_event(1, c + Vector2(50, 0), true)
	for i in 10:
		_t_move(0, c - Vector2(50 + i * 15, 0) + Vector2(0, i * 6), Vector2(-15, 6))
		_t_move(1, c + Vector2(50 + i * 15, 0) + Vector2(0, i * 6), Vector2(15, 6))
		await get_tree().process_frame
	_t_event(1, c, false)
	_t_event(0, c, false)
	var pinch_ok: bool = main.cam_rig._dist_goal < d0 * 0.6 and main.cam_rig.target.distance_to(t0) > 0.01
	print("TOUCHTEST pinch zoom ", snappedf(d0, 0.1), " -> ", snappedf(main.cam_rig._dist_goal, 0.1), " pan moved=", main.cam_rig.target.distance_to(t0) > 0.01,
		" still selected=", main.selected != null, " objects=", main._objects().size(), " ok=", pinch_ok)
	ok = ok and pinch_ok and main._objects().size() == 1
	# 5) first person: stick walks forward, drag looks
	main.toggle_first_person()
	for i in 3:
		await get_tree().process_frame
	var p0: Vector3 = main.fp.global_position
	var fy0: float = main.fp.yaw
	var sc := _stick.get_global_rect().get_center()
	_t_event(3, sc, true)
	_t_move(3, sc + Vector2(0, -60) * UiTheme.ui_scale, Vector2(0, -60))
	for i in 20:
		await get_tree().physics_frame
	_t_event(3, sc, false)
	await _t_drag(0, c, c + Vector2(150, 0))
	var fp_ok: bool = main.fp.global_position.distance_to(p0) > 0.3 and absf(main.fp.yaw - fy0) > 0.05 and main.fp.touch_move == Vector2.ZERO
	print("TOUCHTEST first person moved=", snappedf(main.fp.global_position.distance_to(p0), 0.01), " looked=", snappedf(main.fp.yaw - fy0, 0.01), " ok=", fp_ok)
	ok = ok and fp_ok
	main.toggle_first_person()
	print("TOUCHTEST ", "PASS" if ok else "FAIL")
	main.get_tree().quit()


func _t_event(idx: int, pos: Vector2, down: bool) -> void:
	if idx == 0:
		var mb := InputEventMouseButton.new()
		mb.device = InputEvent.DEVICE_ID_EMULATION
		mb.button_index = MOUSE_BUTTON_LEFT
		mb.pressed = down
		mb.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
		mb.position = pos
		mb.global_position = pos
		get_viewport().push_input(mb)
	var st := InputEventScreenTouch.new()
	st.index = idx
	st.position = pos
	st.pressed = down
	get_viewport().push_input(st)


func _t_move(idx: int, pos: Vector2, rel: Vector2) -> void:
	if idx == 0:
		var mm := InputEventMouseMotion.new()
		mm.device = InputEvent.DEVICE_ID_EMULATION
		mm.button_mask = MOUSE_BUTTON_MASK_LEFT
		mm.position = pos
		mm.global_position = pos
		mm.relative = rel
		get_viewport().push_input(mm)
	var sd := InputEventScreenDrag.new()
	sd.index = idx
	sd.position = pos
	sd.relative = rel
	get_viewport().push_input(sd)


func _t_drag(idx: int, from: Vector2, to: Vector2) -> void:
	_t_event(idx, from, true)
	await get_tree().process_frame
	for i in 10:
		_t_move(idx, from.lerp(to, (i + 1) / 10.0), (to - from) / 10.0)
		await get_tree().process_frame
	_t_event(idx, to, false)
	await get_tree().process_frame


func _t_tap(idx: int, pos: Vector2) -> void:
	_t_event(idx, pos, true)
	await get_tree().process_frame
	_t_event(idx, pos, false)
	for i in 3:
		await get_tree().process_frame

## Screenshots of the phone layout (windowed run:  godot --path . -- --touch --touchshot <folder>)
func _touch_shots() -> void:
	var args := OS.get_cmdline_user_args()
	var dir := args[args.find("--touchshot") + 1] if args.find("--touchshot") + 1 < args.size() else "user://"
	var di := args.find("--density")
	if di >= 0 and di + 1 < args.size():
		test_density = float(args[di + 1])  # look like a phone of that density
		main._apply_responsive(true)
	SceneStore.root_path = "user://scenes_touchtest"
	for i in 10:
		await get_tree().process_frame
	await _shot(dir, "1_menu")
	main.menu_new_scene()
	for i in 10:
		await get_tree().process_frame
	var view: Rect2 = main._view_area.get_global_rect()
	if not main.library.assets.is_empty():
		main.start_placing(main.library.assets[min(40, main.library.assets.size() - 1)].path)
		await get_tree().process_frame
		await _t_tap(0, view.get_center())
		main._cancel_or_deselect()
		if not main._objects().is_empty():
			await _t_tap(0, main.cam_rig.camera.unproject_position(main._objects()[0].global_position + Vector3(0, 0.2, 0)))
	await _shot(dir, "2_build_selected")
	main.panel_button.button_pressed = true
	await _shot(dir, "3_side_panel")
	main.panel_button.button_pressed = false
	_more_btn.pressed.emit()
	await _shot(dir, "4_more")
	main._snap_popup.hide()
	main.toggle_first_person()
	await _shot(dir, "5_first_person")
	main._set_captured(false)
	await _shot(dir, "6_inventory")
	main._set_captured(true)
	main.toggle_first_person()
	main._show_help()
	await _shot(dir, "7_help")
	main.get_tree().quit()


func _shot(dir: String, name: String) -> void:
	for i in 12:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(dir.path_join(name + ".png"))
