extends CanvasGroup
# Composite opaque animated layers once, then fade the whole shadow mask.
# No per-unit viewport, readback, texture generation or second pose evaluation.
var last_tick := -1
var world: WarBattleWorld
var painter: Node2D
func _ready() -> void:
 if world.headless_worker: visible=false;set_process(false);return
 z_index = -10
 self_modulate = Color(1,1,1,0.32)
 fit_margin = 0
 painter=Node2D.new()
 add_child(painter)
 painter.draw.connect(paint)
func _process(_delta: float) -> void:
 visible = Session.settings.shadows
 if visible and last_tick != Engine.get_physics_frames():
  painter.queue_redraw();last_tick=Engine.get_physics_frames()
func paint() -> void:
 for actor in world.actors:
  if not actor.presentation_active or actor.exploded or actor.silhouette or actor.submerged or actor.in_space: continue
  var visual = actor.visual
  var distance := 12.0+maxf(0,actor.elevation)*0.45
  var origin: Vector2 = actor.position+Vector2(visual.position.x,0)-Vector2.ONE*distance*sqrt(0.5)
  var projection := Transform2D(Vector2(1,0),Vector2(0,0.65),origin)*Transform2D(visual.rotation,visual.scale,0,Vector2.ZERO)
  for layer in visual.active_layers:
   if not layer.get("shadowCaster",true) or layer.has("frameFps") or str(layer.name).contains("Boost"): continue
   var conditions: Dictionary = layer.get("visibleWhen",{})
   if conditions.has("sustainedThrust") or conditions.has("moving"): continue
   var sprite: Sprite2D = visual.sprites[layer.name]
   if not sprite.visible or sprite.texture==null: continue
   painter.draw_set_transform_matrix(projection*sprite.transform)
   var cell := sprite.texture.get_size()/Vector2(sprite.hframes,sprite.vframes)
   painter.draw_texture_rect_region(sprite.texture,Rect2(-cell/2,cell),Rect2(Vector2(sprite.frame_coords)*cell,cell),Color.BLACK)
 painter.draw_set_transform_matrix(Transform2D.IDENTITY)
