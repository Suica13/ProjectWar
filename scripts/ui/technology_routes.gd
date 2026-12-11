extends Control
var projects: Array = []
func _draw() -> void:
	var positions := {}
	for item in projects: positions[item.id] = Vector2(item.position[0], item.position[1])
	for item in projects:
		for parent in item.requires:
			if not positions.has(parent): continue
			var start: Vector2 = positions[parent] + Vector2(225, 65)
			var finish: Vector2 = positions[item.id] + Vector2(0, 65)
			var middle := (start.x + finish.x) * 0.5
			draw_polyline(PackedVector2Array([start, Vector2(middle, start.y), Vector2(middle, finish.y), finish]), Color("678c9d"), 2)
			draw_line(finish, finish + Vector2(-9,-5), Color("8bc4d5"), 2)
			draw_line(finish, finish + Vector2(-9,5), Color("8bc4d5"), 2)
