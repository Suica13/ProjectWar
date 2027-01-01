extends Sprite2D
## One small alpha mask for the current interaction. Draw the combined silhouette
## so internal part seams, weapons and painted textures don't get separate rims.
const SIDE := 256
var subject: Node2D
var layers: Dictionary
var mask := SubViewport.new()
var painter := Node2D.new()
var refresh_after := 0

func _ready() -> void:
	hide()
	z_index = 300
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	mask.disable_3d = true
	mask.transparent_bg = true
	mask.size = Vector2i(SIDE,SIDE)
	mask.world_2d = World2D.new()
	mask.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(mask)
	mask.add_child(painter)
	painter.draw.connect(_paint_mask)
	texture = mask.get_texture()
	var rim := ShaderMaterial.new()
	rim.shader = preload("res://shaders/interaction_outline.gdshader")
	material = rim

func clear() -> void:
	hide()
	subject = null
	layers = {}

func highlight(node: Node2D, sprites: Dictionary, tint: Color) -> void:
	global_position = node.global_position
	self_modulate = tint
	var now := Time.get_ticks_msec()
	if subject == node and now < refresh_after: return
	subject = node
	layers = sprites
	show()
	refresh_after = now + 50
	mask.render_target_update_mode = SubViewport.UPDATE_ONCE
	painter.queue_redraw()

func _paint_mask() -> void:
	if not is_instance_valid(subject): return
	if subject.has_method("sync_pose_nodes"): subject.call("sync_pose_nodes")
	var origin := Transform2D(0,Vector2.ONE * (SIDE / 2.0) - subject.global_position)
	for sprite: Sprite2D in layers.values():
		if not is_instance_valid(sprite) or not sprite.is_visible_in_tree() or sprite.texture == null: continue
		var cell := sprite.texture.get_size() / Vector2(sprite.hframes,sprite.vframes)
		var source := Rect2(Vector2(sprite.frame_coords)*cell,cell)
		if sprite.region_enabled: source = sprite.region_rect
		var rect := sprite.get_rect()
		if sprite.flip_h: rect.size.x *= -1
		if sprite.flip_v: rect.size.y *= -1
		painter.draw_set_transform_matrix(origin * sprite.global_transform)
		painter.draw_texture_rect_region(sprite.texture,rect,source)
