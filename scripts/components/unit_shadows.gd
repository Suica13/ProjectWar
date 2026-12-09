extends Node2D
# One half-resolution opaque mask, faded once after compositing. Keep the animated
# silhouette without full-resolution overdraw or a full-rate second layer pass.
const RESOLUTION_SCALE := 0.5
const UPDATE_INTERVAL := 1.0 / 30.0
var world: WarBattleWorld
var painter: Node2D
var mask: SubViewport
var output: Sprite2D
var shadow_transform := Transform2D.IDENTITY
var elapsed := UPDATE_INTERVAL
var redraw_count := 0
func _ready() -> void:
 z_index = -10
 if world.headless_worker: visible=false;set_process(false);return
 mask=SubViewport.new()
 mask.disable_3d=true
 mask.transparent_bg=true
 mask.world_2d=World2D.new()
 mask.render_target_update_mode=SubViewport.UPDATE_DISABLED
 mask.render_target_clear_mode=SubViewport.CLEAR_MODE_ALWAYS
 add_child(mask)
 painter=Node2D.new()
 mask.add_child(painter)
 painter.draw.connect(paint)
 output=Sprite2D.new()
 output.centered=false
 output.texture=mask.get_texture()
 output.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR
 output.modulate=Color(1,1,1,0.32)
 add_child(output)
func _process(delta: float) -> void:
 var was_visible := visible
 visible = Session.settings.shadows
 if not visible:
  elapsed=UPDATE_INTERVAL
  return
 elapsed+=delta
 var target_size := Vector2i((get_viewport_rect().size*RESOLUTION_SCALE).ceil()).max(Vector2i.ONE)
 if elapsed < UPDATE_INTERVAL and mask.size==target_size and was_visible:return
 elapsed=fmod(elapsed,UPDATE_INTERVAL)
 mask.size=target_size
 shadow_transform=Transform2D.IDENTITY.scaled(Vector2.ONE*RESOLUTION_SCALE)*get_viewport().get_canvas_transform()
 # Keep the captured image anchored in world space while the camera moves
 # between mask updates, instead of dragging the old shadows with the screen.
 output.global_transform=shadow_transform.affine_inverse()
 painter.queue_redraw()
 mask.render_target_update_mode=SubViewport.UPDATE_ONCE
 redraw_count+=1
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
   painter.draw_set_transform_matrix(shadow_transform*projection*sprite.transform)
   var cell := sprite.texture.get_size()/Vector2(sprite.hframes,sprite.vframes)
   painter.draw_texture_rect_region(sprite.texture,Rect2(-cell/2,cell),Rect2(Vector2(sprite.frame_coords)*cell,cell),Color.BLACK)
 painter.draw_set_transform_matrix(Transform2D.IDENTITY)
