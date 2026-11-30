extends SceneTree
## Test helper: pretends to be HebiCAD for HebiBuild's --duotest. Sends a model, waits for one back.
##   godot --headless --path <HebiBuild project> --script res://tools/duo_peer.gd -- <model file>

var link: HebiLink
var sent := false
var got := ""
var t := 0.0


func _initialize() -> void:
	link = HebiLink.new()
	root.add_child(link)
	link.start("HebiCAD")
	link.model_received.connect(func(p: String) -> void: got = p)
	print("PEER listening=", link._listening)


func _process(delta: float) -> bool:
	t += delta
	if not sent and link.other_alive():
		sent = true
		print("PEER HebiCAD sees HebiBuild after %.1f s, sending a model" % t)
		var args := OS.get_cmdline_user_args()
		link.send_model(args[0] if not args.is_empty() else "")
	if got != "":
		print("PEER HebiCAD was asked to open: ", got.get_file())
		return true
	return t > 20.0
