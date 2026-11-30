class_name AssetSort
extends RefCounted
## Sorts every model into Build (structure) or Decorate (everything else) and a category tab.
## Rule, in order: 1) a short list of exceptions, 2) keywords in the model's file name (first match wins),
## 3) the pack folder, 4) Decorate > Props & Clutter.

const BUILD := "build"
const DECORATE := "decorate"

## Tabs per mode: [name, icon, kind]. kind "" = models, "tool" = a tool / settings page instead of models.
const TABS := {
	"build": [
		["Walls", "walls", ""], ["Doors & Windows", "doors", ""], ["Floors & Ceilings", "floors", ""],
		["Stairs & Roofs", "stairs", ""], ["Columns & Beams", "columns", ""], ["Fences & Railings", "fences", ""],
		["Structures", "structures", ""], ["Terrain", "terrain", "tool"], ["Water", "water", "tool"],
	],
	"decorate": [
		["Furniture", "furniture", ""], ["Lighting", "lighting", ""], ["Environment", "env", "tool"],
		["Plants & Nature", "plants", ""], ["Electronics", "electronics", ""], ["Props & Clutter", "props", ""],
		["Items & Tools", "items", ""], ["Signs & Decals", "signs", ""], ["Sound", "sound", ""],
		["Script Items", "script", ""],
	],
}

## HebiBuild's own placeable things, shown first in their tab: [path, name, icon].
const BUILTIN := {
	"Lighting": [["light:omni", "Bulb light", "lighting"], ["light:spot", "Spot light", "spot"], ["light:directional", "Sun light", "sun"]],
	"Sound": [["speaker:", "Speaker", "sound"]],
	## Logic / marker items. Path "script:<kind>" must match a kind in PlacedObject.SCRIPT_KINDS.
	"Script Items": [["script:spawn", "Player Spawner", "script_spawn"], ["script:trigger", "Trigger Zone", "script_trigger"],
		["script:timer", "Timer", "script_timer"], ["script:custom", "Custom Script", "script"]],
}

const OVERRIDES := {
	"pipe_melee": ["decorate", "Items & Tools"], "rusty_crowbar": ["decorate", "Items & Tools"],
	"boiler_hx": ["decorate", "Props & Clutter"], "wall_box": ["decorate", "Props & Clutter"],
	"drain_cover": ["decorate", "Props & Clutter"], "door_hr": ["build", "Doors & Windows"], "gate_1": ["build", "Doors & Windows"],
}

const NAME_RULES := [
	["decorate", "Lighting", ["lamp", "ceiling_fan", "fake_light", "light_source"]],
	["build", "Doors & Windows", ["doorway", "door_", "gate_", "window", "garage_door", "blast_door"]],
	["build", "Stairs & Roofs", ["stairs", "ramp_", "ladder", "roof", "chimney", "elevator_1", "elevator_2"]],
	["build", "Fences & Railings", ["fence", "barricade", "handrail", "railing", "bars_metal"]],
	["build", "Columns & Beams", ["pillar", "column", "beam_", "seam_"]],
	["build", "Floors & Ceilings", ["floor", "ceiling_peace", "asphalt", "platform", "catwalk"]],
	["build", "Walls", ["wall_", "arc_1_wall", "arc_2_wall", "half_arc", "corner_", "structure_piece"]],
	["build", "Structures", ["tunnel", "manhole", "bunker_entrance", "concrete_pipe", "pipe", "wires", "rainwater",
		"toilet_cabin", "warehouse", "garage", "shed_", "water_tower", "shipping_container_mx_1_hollow"]],
	["decorate", "Signs & Decals", ["sign_", "poster", "graffiti", "painting", "photo_frame", "cobweb", "note_1", "map_mx"]],
	["decorate", "Sound", ["speaker", "radio"]],
	["decorate", "Plants & Nature", ["tree", "fern", "grass", "mushroom", "stone_", "wheat", "cactus", "planter", "bush", "plant"]],
	["decorate", "Furniture", ["chair", "table", "sofa", "armchair", "bed", "wardrobe", "cabinet", "shelf", "bench",
		"stool", "mattress", "pillow", "toilet", "carpet", "curtain", "stand_mx"]],
	["decorate", "Electronics", ["computer", "pc_", "monitor", "tv_", "keyboard", "mouse", "screen", "cpu", "pcb",
		"phone", "console", "tablet", "outlet", "switch", "button", "keypad", "generator", "power_supply", "scanner", "vent"]],
]

const FOLDER_RULES := [
	["Decals", "decorate", "Signs & Decals"],
	["Modular Structures", "build", "Structures"],
	["Buildings", "build", "Structures"],
	["Structures", "build", "Structures"],
	["Doors & Gates", "build", "Doors & Windows"],
	["Modular Props", "build", "Fences & Railings"],
	["Furniture", "decorate", "Furniture"],
	["Light", "decorate", "Lighting"],
	["Nature", "decorate", "Plants & Nature"],
	["Electronics", "decorate", "Electronics"],
	["PSX Tech", "decorate", "Electronics"],
	["Weapons", "decorate", "Items & Tools"],
	["Items", "decorate", "Items & Tools"],
]


## Returns [mode, tab] for a model (category = the catalog folder path, name = file name without extension).
static func classify(category: String, model_name: String) -> Array:
	var n := model_name.to_lower()
	for o: String in OVERRIDES:
		if n.begins_with(o):
			return OVERRIDES[o]
	for r: Array in NAME_RULES:
		for k: String in r[2]:
			if n.begins_with(k) or n.contains("_" + k) or (k.length() > 5 and n.contains(k)):
				return [r[0], r[1]]
	for f: Array in FOLDER_RULES:
		if category.contains(f[0]):
			return [f[1], f[2]]
	return [DECORATE, "Props & Clutter"]


static func tab_names(mode: String) -> Array[String]:
	var out: Array[String] = []
	for t: Array in TABS[mode]:
		out.append(t[0])
	return out


static func tab_info(mode: String, tab: String) -> Array:
	for t: Array in TABS[mode]:
		if t[0] == tab:
			return t
	return []


static func is_tool_tab(mode: String, tab: String) -> bool:
	var t := tab_info(mode, tab)
	return not t.is_empty() and t[2] == "tool"
