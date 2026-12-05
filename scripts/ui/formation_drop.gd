extends PanelContainer
signal unit_dropped(id: String)
func _can_drop_data(_position: Vector2, data) -> bool:
 return data is Dictionary and data.get("unit_id") is String and Catalog.index.has(data.unit_id)
func _drop_data(_position: Vector2, data) -> void:
 if _can_drop_data(_position,data):unit_dropped.emit(data.unit_id)
