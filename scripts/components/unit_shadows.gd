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
var shadow_bounds := Rect2()
var elapsed := UPDATE_INTERVAL
var redraw_count := 0
const MAX_DETAILED_UNITS := 24
const DETAIL_DISTANCE := 650.0
const SIMPLE_RADIUS := WarCombatActor.RADIUS * 0.7
var detail_limit:=MAX_DETAILED_UNITS
var detail_distance:=DETAIL_DISTANCE
var detailed_units := 0
var simplified_units := 0
var submitted_layers := 0
var paint_usec:=0
var soft_shadow:ImageTexture

# All low-detail grounded footprints use the same texture, tint and projection.
# Cache the 2x4 transform rows and patch just XY each draw. Keep the projection
# on the draw command so panning never causes a second transform upload.
var footprints: MultiMesh
var _batch := preload("res://scripts/core/battle_backend.gd").required("WarShadowBatch")
var rows: PackedFloat32Array:
 get: return _batch.rows()
var used: int:
 get: return _batch.used
var batching := false

func _begin_footprints() -> void:
 batching = world.presented_count >= 64
 if batching and footprints == null:
  footprints = MultiMesh.new()
  var quad := QuadMesh.new()
  quad.size = Vector2.ONE * (SIMPLE_RADIUS * 2.0)
  footprints.transform_format = MultiMesh.TRANSFORM_2D
  footprints.mesh = quad
 _batch.begin(footprints if batching else null, world.actors.size())

func _submit_footprints() -> void:
 if used == 0: return
 _batch.submit()
 painter.draw_set_transform_matrix(shadow_transform)
 painter.draw_multimesh(footprints, soft_shadow)

func _ready() -> void:
 z_index = -10
 if world.headless_worker: visible=false;set_process(false);return
 var image:=Image.create(64,64,false,Image.FORMAT_RGBA8)
 for y in range(64):
  for x in range(64):
   var radius:=Vector2((x+0.5)/32.0-1,(y+0.5)/32.0-1).length()
   image.set_pixel(x,y,Color(0,0,0,clampf((1.0-radius)*6,0,1)))
 soft_shadow=ImageTexture.create_from_image(image)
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
 if was_visible != visible and world.city.building_shadows != null:
  world.city.building_shadows.visible = visible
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
 var begin:=Time.get_ticks_usec()
 detailed_units=0;simplified_units=0;submitted_layers=0
 _begin_footprints()
 # The simulation keeps an extra band warm for fast camera pans. Don't submit
 # its off-screen skeletons to the mask or spend the detail budget on them.
 shadow_bounds=(shadow_transform.affine_inverse()*Rect2(Vector2.ZERO,Vector2(mask.size))).grow(150.0)
 var focus:=world.camera.position+world.camera.offset
 var distance_sq:=detail_distance*detail_distance
 var player := world.player
 _batch.collect(world.spatial.native_grid, player.state_kernel if player != null else null,
  self, shadow_bounds, world.city.shadow_direction, focus, distance_sq, detail_limit)
 _update_counts()
 _submit_footprints()
 painter.draw_set_transform_matrix(Transform2D.IDENTITY)
 paint_usec=Time.get_ticks_usec()-begin

func _update_counts() -> void:
 detailed_units = _batch.detailed
 submitted_layers += int(_batch.simplified) - simplified_units
 simplified_units = _batch.simplified

func paint_actor(actor: WarCombatActor,detailed:bool)->void:
 _batch.paint_one(actor.state_kernel,self,world.city.shadow_direction,detailed)
 _update_counts()

func _draw_soft(origin:Vector2,airborne:bool,elevation:float)->void:
 painter.draw_set_transform_matrix(shadow_transform*Transform2D(0,origin))
 if airborne:
  var altitude := clampf(elevation / 30.0, 0.0, 1.0)
  var radii := Vector2(1.4, 0.88) * SIMPLE_RADIUS
  painter.draw_texture_rect(soft_shadow,Rect2(-radii,radii*2),false,Color(1,1,1,lerpf(0.6,0.32,altitude)))
 else:
  painter.draw_texture_rect(soft_shadow,Rect2(Vector2.ONE*-SIMPLE_RADIUS,Vector2.ONE*SIMPLE_RADIUS*2),false)

func _draw_detail(visual,origin:Vector2)->void:
 var projection:Transform2D=Transform2D(Vector2(1,0),Vector2(0,0.65),origin)*Transform2D(visual.rotation,visual.scale,0,Vector2.ZERO)
 var projected := shadow_transform*projection
 if visual.native_shadows:
  submitted_layers += int(visual.native_layers.paint_shadows(painter, projected))
  return
 visual.sync_pose_nodes()
 for caster in visual.shadow_layers:
  var sprite:Sprite2D=caster.sprite
  if not sprite.visible or sprite.texture==null:continue
  if caster.texture!=sprite.texture or caster.frame!=sprite.frame:
   var cell:=sprite.texture.get_size()/Vector2(sprite.hframes,sprite.vframes)
   caster.texture=sprite.texture;caster.frame=sprite.frame;caster.rect=Rect2(-cell/2,cell);caster.source=Rect2(Vector2(sprite.frame_coords)*cell,cell)
  painter.draw_set_transform_matrix(projected*sprite.transform)
  painter.draw_texture_rect_region(sprite.texture,caster.rect,caster.source,Color.BLACK)
  submitted_layers+=1
