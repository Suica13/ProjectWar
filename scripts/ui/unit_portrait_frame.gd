extends RefCounted
# Decorate existing TextureRects without changing their size or input handling.
static func apply(portrait: TextureRect) -> void:
	if portrait.has_node("PortraitBorder"): return
	var background := ColorRect.new(); background.name = "PortraitBackground"; background.color = Color("173542"); background.mouse_filter = Control.MOUSE_FILTER_IGNORE; background.show_behind_parent = true; portrait.add_child(background); background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var border := Panel.new(); border.name = "PortraitBorder"; border.mouse_filter = Control.MOUSE_FILTER_IGNORE; portrait.add_child(border); border.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var skin := StyleBoxFlat.new(); skin.draw_center = false; skin.border_color = Color("608b9b"); skin.set_border_width_all(1); border.add_theme_stylebox_override("panel", skin)
