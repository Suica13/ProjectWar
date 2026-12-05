extends RefCounted

# Rebuilt once per simulation tick; all actor proximity queries share this index.
const CELL_SIZE := 320.0
var cells: Dictionary = {}
var living: Array = []

func rebuild(actors: Array) -> void:
	cells.clear(); living.clear()
	for actor in actors:
		if actor.hp <= 0:
			continue
		living.append(actor)
		var key := Vector2i(floori(actor.position.x / CELL_SIZE), floori(actor.position.y / CELL_SIZE))
		if not cells.has(key):
			cells[key] = []
		cells[key].append(actor)

func nearby(point: Vector2, radius: float) -> Array:
	var result: Array = []
	var first := Vector2i(floori((point.x - radius) / CELL_SIZE), floori((point.y - radius) / CELL_SIZE))
	var last := Vector2i(floori((point.x + radius) / CELL_SIZE), floori((point.y + radius) / CELL_SIZE))
	var radius_squared := radius * radius
	# Wide awareness queries cross more empty cells than there are actors.
	if (last.x - first.x + 1) * (last.y - first.y + 1) > living.size():
		for actor in living:
			if point.distance_squared_to(actor.position) <= radius_squared: result.append(actor)
		return result
	for x in range(first.x, last.x + 1):
		for y in range(first.y, last.y + 1):
			for actor in cells.get(Vector2i(x, y), []):
				if point.distance_squared_to(actor.position) <= radius_squared:
					result.append(actor)
	return result
