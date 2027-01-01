extends Node
## F6 entry point. Set up the local range before the HUD and the world enter the tree.
const Battle = preload("res://scenes/battle/battle_screen.tscn")
const Skirmish = preload("res://scripts/rts/gm_world.gd")
const RangeScreen = preload("res://scripts/rts/gm_screen.gd")
var screen
var world: WarBattleWorld
var skirmish

static func prepare_range() -> void:
	Session.save_path = "user://rts_gm_session.json"
	Session.reset_formation()
	Session.formation[0] = Session.default_config("RGM_79", "machine_gun")
	Session.create_room()
	Session.room.merge({"team_size":1, "enemies":0, "player_team":0, "training":true,
		"duration":86400, "fog_of_war":false, "faction":false}, true)
	Session.select_map("TRAINING")
	# Enlarge the in-memory deck only. Training terrain uses unscaled draw coordinates.
	var map: Dictionary = Session.city
	for layer in [map, map.deckSource]:
		for key in ["terraces", "ramps", "waterRegions"]:
			layer.erase(key)
		layer.columns = 180
		layer.rows = 150
		layer.width = layer.columns * layer.tileWidth
		layer.height = layer.rows * layer.tileHeight
		for name in ["bases", "spawns"]:
			for base in layer[name]:
				if base.x > layer.width * 0.5: base.x = layer.width - layer.tileWidth * 10
				else: base.x = layer.tileWidth * 10
				base.y = layer.height * 0.5
		layer.points.clear()
	MapCache.set_map(map)

func _ready() -> void:
	prepare_range()
	screen = Battle.instantiate()
	screen.set_script(RangeScreen)
	world = screen.get_node("WorldView/WorldViewport/World")
	skirmish = Skirmish.new()
	skirmish.world = world
	screen.skirmish = skirmish
	screen.returned.connect(get_tree().quit)
	add_child(screen)
	add_child(skirmish)
	screen.start_session()
	# The exercise runs outside the saved menu cap. User preferences on disk stay unchanged.
	Engine.max_fps = 0
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
