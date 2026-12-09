extends Node2D
# Solid exterior color only; never cover the playable terrain.
func _ready() -> void:
 z_index=-1000 # Strictly below city terrain (-100), including its buildings.
 queue_redraw()
func _draw() -> void:
 draw_rect(Rect2(Vector2.ONE*-10000000,Vector2.ONE*20000000),tone(Session.city))
static func tone(map: Dictionary) -> Color:
 if map.get("environment","")=="space":return Color("080f1c")
 if map.id=="DENSE_FOREST":return Color("202b25")
 if map.id=="DOANS_ISLAND":return Color("243e46")
 return Color("292e32")
