class_name HebiLink
extends Node
## Hebi Duo link: HebiBuild (level design) and HebiCAD (modelling) talk to each other on this PC, so they
## work as one package:
##   - switch_to_other()  the "swap" button: brings the other app to the front (starts it if needed)
##   - toggle_side_by_side()  both apps share the screen, left / right (again = back to how they were)
##   - send_model(path)  HebiCAD -> HebiBuild: place the model; HebiBuild -> HebiCAD: open it for editing
## Messages are tiny JSON packets over UDP on 127.0.0.1 (never leave the PC). The same file is in both apps.
## On phones / tablets both apps live in one app (Hebi Duo for Android): its host sets `host`, and swaps and
## hand-offs go straight through it (no network, no windows).

signal other_changed(alive: bool)
## The other app sent a model: HebiCAD opens it, HebiBuild places it.
signal model_received(path: String)

const APPS := ["HebiBuild", "HebiCAD"]
const PORTS := {"HebiBuild": 47811, "HebiCAD": 47812}
const BEAT := 0.5
const ALIVE := 2.0

var app := ""
var other := ""
var docked := ""          # "", "left" or "right"
var _udp := PacketPeerUDP.new()
var _listening := false
var _beat := 0.0
var _last_seen := -100.0
var _was_alive := false
var _restore := Rect2i()
var _restore_mode := DisplayServer.WINDOW_MODE_WINDOWED

## Hebi Duo for phones: the object that holds both apps (show_app, send_model, register_link). null on a PC.
static var host: Object = null


static func supported() -> bool:
	return host != null or not (OS.has_feature("android") or OS.has_feature("ios") or OS.has_feature("web"))


func start(app_name: String) -> void:
	app = app_name
	other = APPS[1] if app_name == APPS[0] else APPS[0]
	name = "HebiLink"
	if host != null:
		host.call("register_link", app, self)
		return
	if not supported():
		return
	_listening = _udp.bind(PORTS[app], "127.0.0.1") == OK
	_udp.set_dest_address("127.0.0.1", PORTS[other])
	_send({"cmd": "hello"})
	# startup requests from the other app / the launcher:  -- --dock left|right  --hebi-model <file>
	var args := OS.get_cmdline_user_args()
	for i in args.size():
		if args[i] == "--dock" and i + 1 < args.size():
			dock.call_deferred(args[i + 1])
		elif args[i] == "--hebi-model" and i + 1 < args.size():
			model_received.emit.call_deferred(args[i + 1])


func _process(delta: float) -> void:
	if host != null:
		return
	if not _listening:
		# port busy (e.g. an older copy still closing): keep trying every 2 s
		if app != "" and supported():
			_beat -= delta
			if _beat <= 0.0:
				_beat = 2.0
				_listening = _udp.bind(PORTS[app], "127.0.0.1") == OK
				if _listening:
					_udp.set_dest_address("127.0.0.1", PORTS[other])
		return
	_beat -= delta
	if _beat <= 0.0:
		_beat = BEAT
		_send({"cmd": "hello"})
	while _udp.get_available_packet_count() > 0:
		var msg: Variant = JSON.parse_string(_udp.get_packet().get_string_from_utf8())
		if typeof(msg) == TYPE_DICTIONARY:
			_handle(msg)
	var alive := other_alive()
	if alive != _was_alive:
		_was_alive = alive
		other_changed.emit(alive)


func _handle(msg: Dictionary) -> void:
	if String(msg.get("from", "")) != other:
		return
	_last_seen = Time.get_ticks_msec() / 1000.0
	match String(msg.get("cmd", "")):
		"focus":
			bring_to_front()
		"dock":
			dock(String(msg.get("side", "right")))
		"undock":
			undock()
		"model":
			bring_to_front()
			model_received.emit(String(msg.get("path", "")))


func _send(msg: Dictionary) -> void:
	if not _listening:
		return
	msg["from"] = app
	_udp.put_packet(JSON.stringify(msg).to_utf8_buffer())


func other_alive() -> bool:
	if host != null:
		return true
	return Time.get_ticks_msec() / 1000.0 - _last_seen < ALIVE


# --- the duo buttons -----------------------------------------------------------------------

## "Swap": the other app comes to the front. Side by side, this one stays; otherwise it steps back.
func switch_to_other() -> void:
	if host != null:
		host.call("show_app", other)
		return
	if not supported():
		return
	if other_alive():
		_send({"cmd": "focus"})
		if docked == "":
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_MINIMIZED)
	else:
		launch_other([])


## Both apps side by side (this one on the left); press again to put both back.
func toggle_side_by_side() -> void:
	if host != null:  # one screen on a phone: same as swap
		host.call("show_app", other)
		return
	if not supported():
		return
	if docked != "":
		undock()
		_send({"cmd": "undock"})
		return
	dock("left")
	if other_alive():
		_send({"cmd": "dock", "side": "right"})
		_send({"cmd": "focus"})
	else:
		launch_other(["--dock", "right"])


## Hands a model file to the other app (starting it if needed).
func send_model(path: String) -> void:
	if host != null and path != "":
		host.call("send_model", other, path)
		return
	if not supported() or path == "":
		return
	if other_alive():
		_send({"cmd": "model", "path": path})
		if docked == "":
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_MINIMIZED)
	else:
		launch_other(["--hebi-model", path])


func bring_to_front() -> void:
	if DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_MINIMIZED:
		DisplayServer.window_set_mode(_restore_mode if docked == "" else DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_move_to_foreground()
	get_window().grab_focus()


func dock(side: String) -> void:
	if docked == "":
		_restore_mode = DisplayServer.window_get_mode()
		if _restore_mode == DisplayServer.WINDOW_MODE_MINIMIZED:
			_restore_mode = DisplayServer.WINDOW_MODE_WINDOWED
		_restore = Rect2i(DisplayServer.window_get_position(), DisplayServer.window_get_size())
	docked = side
	var screen := DisplayServer.window_get_current_screen()
	var r := DisplayServer.screen_get_usable_rect(screen)
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	var half := r.size.x / 2
	DisplayServer.window_set_size(Vector2i(half, r.size.y))
	DisplayServer.window_set_position(Vector2i(r.position.x + (half if side == "right" else 0), r.position.y))
	bring_to_front()


func undock() -> void:
	if docked == "":
		return
	docked = ""
	if _restore.size.x > 0:
		DisplayServer.window_set_size(_restore.size)
		DisplayServer.window_set_position(_restore.position)
	DisplayServer.window_set_mode(_restore_mode)


# --- starting the other app -----------------------------------------------------------------

## Starts the other app with the same Godot runtime. Where it lives:
##   a duo package: "<duo>/<App>/app" next to "<duo>/hebi_duo.cfg"
##   or a sibling project folder (development): "SceneBuilder" <-> "meshcraft" / "HebiCAD" / "HebiBuild"
func launch_other(extra: Array) -> bool:
	if OS.has_feature("template"):
		# published build: "<duo>/<App>/<App>.exe"
		var exe := other_exe()
		if exe == "":
			return false
		var a := PackedStringArray(["--"])
		a.append_array(PackedStringArray(extra))
		return OS.create_process(exe, a) > 0
	var proj := other_project()
	if proj == "":
		return false
	var args := PackedStringArray(["--path", proj, "--"])
	args.append_array(PackedStringArray(extra))
	return OS.create_process(OS.get_executable_path(), args) > 0


## Published build: the other app's .exe in the duo folder ("" if not there).
func other_exe() -> String:
	var duo := duo_root()
	for cand in [duo.path_join(other).path_join(other + ".exe"), duo.path_join(other + ".exe")]:
		if duo != "" and FileAccess.file_exists(cand):
			return cand
	return ""


func other_project() -> String:
	var mine := ProjectSettings.globalize_path("res://").trim_suffix("/")
	var duo := duo_root()
	if duo != "":
		var p := duo.path_join(other).path_join("app")
		if FileAccess.file_exists(p.path_join("project.godot")):
			return p
	var parent := mine.get_base_dir()
	var names := ["HebiCAD", "meshcraft", "Meshcraft"] if other == "HebiCAD" else ["HebiBuild", "SceneBuilder", "Hebiko"]
	for n in names:
		for cand in [parent.path_join(n), parent.path_join(n).path_join("app"), parent.get_base_dir().path_join(n).path_join("app")]:
			if FileAccess.file_exists(cand.path_join("project.godot")):
				return cand
	return ""


## The duo package folder (has hebi_duo.cfg), or "" when the apps run on their own.
static func duo_root() -> String:
	# published build: start next to the .exe; otherwise next to the project folder
	var d := OS.get_executable_path().get_base_dir() if OS.has_feature("template") else ProjectSettings.globalize_path("res://").trim_suffix("/")
	for up in 4:
		if FileAccess.file_exists(d.path_join("hebi_duo.cfg")):
			return d
		d = d.get_base_dir()
	return ""


## Where models handed between the two apps are saved.
static func shared_dir() -> String:
	if host != null:
		var sd := ProjectSettings.globalize_path("user://shared")
		DirAccess.make_dir_recursive_absolute(sd)
		return sd
	var duo := duo_root()
	var d := duo.path_join("shared") if duo != "" else OS.get_data_dir().path_join("HebiDuo").path_join("shared")
	DirAccess.make_dir_recursive_absolute(d)
	return d
