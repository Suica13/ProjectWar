extends RefCounted

# Tiled and the editor keep source coordinates. Convert shipped maps once, after
# variant generation / mirroring, before navigation, battle and minimap diverge.
const FACTOR := 1.25
const MAPS := [
	"PVP_NY_1", "PVP_RIVER_DAY", "ORBITAL_FRONT_3BASE", "DOANS_ISLAND",
	"DENSE_FOREST", "PVP_FOREST_PASS", "ODESSA_01", "ODESSA_TILE",
	"TRAINING", "BREAKTHROUGH_TEST",
]
const LAYERS := [
	"terrainChunks", "sprites", "obstacles", "bases", "points", "spawns",
	"waterRegions", "dryRegions", "mountainRegions", "terraces", "ramps",
]
const LENGTHS := [
	"x", "y", "width", "height", "hitWidth", "hitHeight", "radius", "shadowLength", "mountScale",
]

# UI catalog entries describe battle extents. Baking tools continue to read
# the authored catalog, so re-exporting a map cannot compound its scale.
static func catalog() -> Array:
	var entries := preload("res://scripts/core/map_rules.gd").catalog()
	for entry in entries:
		if entry.id in MAPS:
			entry.width *= FACTOR
			entry.height *= FACTOR
	return entries

static func apply(map: Dictionary) -> void:
	if map.id not in MAPS or map.has("battleScale"): return
	# The procedural range paints its own markings in authored coordinates.
	if map.get("training", false) or map.has("sectors"):
		map.deckSource = map.duplicate(true)
	map.battleScale = FACTOR
	for field in ["width", "height", "tileWidth", "tileHeight", "baseRadius"]:
		if map.has(field): map[field] *= FACTOR
	for layer in LAYERS:
		for item in map.get(layer, []):
			_scale_item(item)
	for base in map.bases:
		# A fortress has implicit dimensions, unlike an authored ship hull.
		if not base.has("width"): base.battleScale = FACTOR
	for marker in map.get("expedition", {}).values():
		_scale_item(marker)
	for i in map.get("sectors", []).size():
		map.sectors[i] *= FACTOR
	for xy in map.get("cover", []):
		xy[0] *= FACTOR
		xy[1] *= FACTOR

static func _scale_item(item: Dictionary) -> void:
	# Do not scale texture padding, pivots, height levels, grid indices or masks.
	for field in LENGTHS:
		if item.has(field): item[field] *= FACTOR
	for polygon in item.get("shipHull", []):
		for i in polygon.size():
			polygon[i] *= FACTOR
