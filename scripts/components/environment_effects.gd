extends Node2D
var last_draw_clock := -INF
var last_particles_enabled := true
var world: WarBattleWorld
var splashes: Array = []
var wakes: Array = []
# One live pressure front per hover unit. Only the side clouds stay on the ground.
var skirt_fronts: Dictionary = {}
var clock := 0.0
var wake_clock := 0.0
const MAX_WAKE_EMITTERS := 48
const WAKE_LIFETIME := 0.8
var emitter_cursor:=0
var had_content:=false
const MAX_WAKES:=750
const WAKE_PARTS:=4
var wake_batch:MultiMesh
var wake_node:Node2D
var wake_material:ShaderMaterial
# Recycle expired slots instead of submitting the whole historical ring
# when only a handful of wakes remain. Generation checks still guard overflow.
var wake_free: Array[int] = []
var wake_cursor:=0
var wake_high_water:=0
var wake_generations:=PackedInt64Array()
var wake_generation:=0
const GPU_TIME_PERIOD:=2.0 # Above the longest wake lifetime; keeps half-float timestamps precise.
var uploaded_clock:=-INF
var water_texture: Texture2D = preload("res://assets/effects/water/EnterWater_1.png")
var trails: Node2D
var valley: Sprite2D
var valley_material: ShaderMaterial
var valley_height := -INF
static var cloud: Texture2D
static var dust: Texture2D
static var dust_noise: Texture2D
static var water_marks: Texture2D
func _ready():
 if world.headless_worker:set_process(false);return
 z_index = 8
 if Session.city.get("environment","ground") != "space":
  trails = preload("res://scripts/components/surface_trails.gd").new()
  trails.grid = world.spatial.native_grid
  add_child(trails)
 if dust == null:
  var stamp := Image.create(64,64,false,Image.FORMAT_RGBA8)
  for y in range(64):
   for x in range(64):
    var radius := Vector2((x+0.5)/32.0-1,(y+0.5)/32.0-1).length()
    var alpha := 0.0
    for layer in range(1,5): alpha += clampf((layer/4.0-radius)*32,0,1)*0.027
    stamp.set_pixel(x,y,Color(0.68,0.62,0.53,alpha))
  dust = ImageTexture.create_from_image(stamp)
  var noise:=FastNoiseLite.new()
  noise.seed=921
  noise.frequency=0.075
  noise.fractal_octaves=3
  dust_noise=ImageTexture.create_from_image(noise.get_seamless_image(128,128))
 if water_marks == null:
  var rings := Image.create(192,64,false,Image.FORMAT_RGBA8)
  for cell in range(3):
   for y in range(64):
    for x in range(64):
     var point := Vector2((x+0.5)/32-1,(y+0.5)/32-1)
     var radius := point.length()
     var theta := fposmod(point.angle(),TAU)
     var span := TAU if cell==0 else PI*(1.45 if cell==1 else 0.9)
     var alpha := clampf(1-absf(radius-0.8)/0.12,0,1)
     if cell>0: alpha *= clampf(minf(theta,span-theta)*12,0,1)
     rings.set_pixel(cell*64+x,y,Color(1,1,1,alpha))
  water_marks=ImageTexture.create_from_image(rings)
 _build_wake_batch()
 if cloud != null: return
 # Original 22-lobe cached cloud bank, generated once; no texture uploads per frame.
 # Composite in the same lobe order, visiting only their bounding boxes.
 # Accumulate in double precision until the single RGBA8 conversion.
 var picture := Image.create(320,192,false,Image.FORMAT_RGBA8)
 var opacity := PackedFloat64Array()
 opacity.resize(320*192)
 for i in 22:
  var cx := 60+(i*73)%200
  var cy := 55+(i*37)%80
  var radius := 32+(i*13)%29
  for y in range(maxi(0,cy-radius+1),mini(192,cy+radius)):
   for x in range(maxi(0,cx-radius+1),mini(320,cx+radius)):
    var d := Vector2(x-cx,y-cy).length()/float(radius)
    if d >= 1: continue
    var a := lerpf(0.17,0.11,d/0.4) if d < 0.4 else lerpf(0.11,0.0,(d-0.4)/0.6)
    var offset := y*320+x
    opacity[offset] = a + opacity[offset]*(1-a)
 for y in 192:
  for x in 320:
   picture.set_pixel(x,y,Color(0.86,0.93,0.96,opacity[y*320+x]))
 cloud = ImageTexture.create_from_image(picture)
func splash(point: Vector2):
 if splashes.size() >= 64: splashes.pop_front()
 splashes.append({"p":point,"birth":clock})
func _surface_contact(actor:WarCombatActor)->bool:
 return (actor.presentation_active and actor.hp>0 and not actor.silhouette
  and not actor.in_space and actor.elevation<=8.01 and not actor.abilities.flying
  and not actor.awaiting_deployment and actor.entry_remaining<=0 and not actor.cliff_fall)

func step(delta: float):
 if world.headless_worker:return
 clock += delta; wake_clock += delta
 if trails != null: trails.step(world.actors,delta,clock,Session.settings.particles,true)
 for list in [splashes,wakes]:
  var expired:=0
  while expired<list.size() and clock-float(list[expired].birth)>=WAKE_LIFETIME:
   retire_wake(list[expired]);expired+=1
  if expired>0:list.assign(list.slice(expired))
 if wakes.is_empty():wake_cursor=0;wake_high_water=0;wake_free.clear()
 if wake_clock >= 0.11:
  wake_clock = fmod(wake_clock,0.11)
  if Session.settings.particles:
   var emitted:=0
   var size := world.actors.size()
   for visited in size:
    if emitted >= MAX_WAKE_EMITTERS: break
    var actor := world.actors[emitter_cursor % size]
    emitter_cursor += 1
    # Most ground units have no skirt and are not boosting. Reject before
    # inspecting surface properties, but advance the round-robin cursor.
    if actor.motor.hover_skirt <= 0 and not actor.combat_view.boosting: continue
    if not _surface_contact(actor): continue
    if actor.motor.hover_skirt > 0 and not actor.submerged and not actor.on_foot():
     if emit_skirt(actor): emitted+=1
     continue
    if not actor.boosting:continue
    emitted+=1
    var angle := actor.facing
    var point := actor.position
    var wet := actor.submerged
    var water := actor.over_water
    for side in [-1,1]:
     append_wake({"p":point+Vector2(-18,side*18).rotated(angle),"angle":angle,"birth":clock,"wet":wet,"water":water})
 while wakes.size() > MAX_WAKES: retire_wake(wakes.pop_front())
func emit_skirt(actor: WarCombatActor) -> bool:
 var velocity := actor.velocity
 var speed := velocity.length()
 if speed < 6.0:return false
 var footprint: float = actor.motor.hover_skirt * 1.8
 var surface := 4 if actor.over_water else (5 if trails!=null and trails.snow>0 else 3)
 var point := actor.position + velocity / speed * 12.0 * footprint
 var previous: Dictionary = skirt_fronts.get(actor,{})
 if not previous.is_empty(): _hide_front(previous)
 var contact := {"p":point,"birth":clock,"angle":velocity.angle(),"surface":surface,"local_speed":speed/footprint,"footprint":footprint,"owner":actor}
 append_wake(contact)
 if wake_batch!=null: skirt_fronts[actor]=contact
 return true

func _hide_front(contact:Dictionary)->void:
 if wake_generations[contact.gpu_slot]==contact.gpu_generation:
  wake_batch.set_instance_custom_data(contact.gpu_slot*WAKE_PARTS+2,Color(-1,0,0,0))

func _update_fronts()->void:
 for actor:WarCombatActor in skirt_fronts:
  var contact:Dictionary=skirt_fronts[actor]
  if wake_generations[contact.gpu_slot]!=contact.gpu_generation:continue
  if not is_instance_valid(actor) or not _surface_contact(actor) or actor.submerged or actor.on_foot() or actor.motor.hover_skirt<=0:
   _hide_front(contact)
   continue
  var speed:=actor.velocity.length()
  if speed<6:
   _hide_front(contact)
   continue
  var dir:=actor.velocity/speed
  var reverse:=smoothstep(0.1,0.95,-dir.dot(Vector2.from_angle(actor.facing)))
  var index:int=contact.gpu_slot*WAKE_PARTS+2
  var footprint:float=contact.footprint
  var pose:=Transform2D(dir.angle(),Vector2.ONE*footprint,0,actor.position)
  wake_batch.set_instance_transform_2d(index,pose)
  wake_batch.set_instance_custom_data(index,Color(fmod(contact.birth,GPU_TIME_PERIOD),speed/footprint,contact.surface,2.0+reverse))

func _draw() -> void:
 if not Session.settings.particles: return
 var visible_bounds:Rect2=get_viewport().get_canvas_transform().affine_inverse()*get_viewport_rect()
 visible_bounds=visible_bounds.grow(180)
 var fw := water_texture.get_width()/4.0
 for item in splashes:
  if not visible_bounds.has_point(item.p):continue
  var age:float=clock-item.birth
  var frame := mini(3,int(age*5)); var width: float = 150.0*(1-age*0.12)
  var size := Vector2(width,width*water_texture.get_height()/fw)
  draw_texture_rect_region(water_texture,Rect2(item.p-size/2,size),Rect2(frame*fw,0,fw,water_texture.get_height()),Color(1,1,1,0.5*(1-age/0.8)))
 draw_set_transform(Vector2.ZERO)
 var viewer = world.player
 if viewer == null or viewer.in_space or viewer.elevation < 30 or viewer.relief != null: return
 var extent: Vector2 = get_viewport_rect().size/world.camera.zoom
 var bounds := Rect2(world.camera.position+world.camera.offset-extent/2,extent)
 var spacing := maxf(520,maxf(extent.x,extent.y)/8)
 var drift := clock*9
 for row in range(floori(bounds.position.y/spacing)-1,ceili(bounds.end.y/spacing)+2):
  for col in range(floori((bounds.position.x-drift)/spacing)-1,ceili((bounds.end.x-drift)/spacing)+2):
   var noise := fposmod(sin(col*127.1+row*311.7)*43758.5453,1)
   if noise < 0.25: continue
   draw_texture_rect(cloud,Rect2(col*spacing+drift+noise*spacing*0.5,row*spacing+noise*spacing*0.8,spacing*(1.3+noise),spacing*(0.8+noise*0.35)),false,Color(1,1,1,0.55+noise*0.2))

func _build_valley() -> void:
 var relief = world.city.relief
 valley = Sprite2D.new()
 valley.centered = false
 valley.texture_filter = TEXTURE_FILTER_LINEAR
 valley.texture = relief.field_texture()
 valley.scale = Vector2.ONE * relief.cell
 valley_material = ShaderMaterial.new()
 valley_material.shader = preload("res://shaders/valley_clouds.gdshader")
 valley_material.set_shader_parameter("cloud_bank",cloud)
 valley_material.set_shader_parameter("map_size",Vector2(relief.cols,relief.rows)*relief.cell)
 valley.material = valley_material
 add_child(valley)

func _process(_delta: float) -> void:
 var enabled:=bool(Session.settings.particles)
 if world.city!=null and world.city.relief!=null and world.player!=null:
  var viewer = world.camera_target if is_instance_valid(world.camera_target) else world.player
  var height:float = world.city.relief.altitude(viewer)
  # The depth fade is exactly zero until we are >10 above the lowest cell.
  var active:bool = enabled and not viewer.awaiting_deployment and viewer.hp>0 and not world.suspended and height>world.city.relief.minimum_height+10.0
  if active and valley==null:_build_valley()
  if valley!=null:
   valley.visible = active
   if active and height!=valley_height:
    valley_height=height
    valley_material.set_shader_parameter("viewer_height",height)
 if wake_node!=null:
  wake_node.visible=enabled
  var count:=wake_high_water*WAKE_PARTS if enabled and not wakes.is_empty() else 0
  if wake_batch.visible_instance_count!=count: wake_batch.visible_instance_count=count
  if count>0 and uploaded_clock!=clock:
   _update_fronts()
   uploaded_clock=clock;wake_material.set_shader_parameter("simulation_time",clock)
 var content:bool=enabled and (not splashes.is_empty() or world.player!=null and not world.player.in_space and world.player.elevation>=30 and world.player.relief==null)
 if (content or had_content) and last_draw_clock!=clock or last_particles_enabled!=enabled:
  last_draw_clock=clock;last_particles_enabled=enabled;queue_redraw()
 had_content=content

func _build_wake_batch()->void:
 wake_batch=MultiMesh.new();wake_batch.transform_format=MultiMesh.TRANSFORM_2D;wake_batch.use_custom_data=true
 var quad:=QuadMesh.new();quad.size=Vector2.ONE*2;wake_batch.mesh=quad
 wake_batch.custom_aabb=AABB(Vector3(-256,-256,-1),Vector3(Session.city.width+512,Session.city.height+512,2))
 wake_batch.instance_count=MAX_WAKES*WAKE_PARTS;wake_batch.visible_instance_count=0
 wake_generations.resize(MAX_WAKES);wake_generations.fill(-1)
 wake_material=ShaderMaterial.new();wake_material.shader=preload("res://shaders/environment_wakes.gdshader")
 wake_material.set_shader_parameter("dust_texture",dust);wake_material.set_shader_parameter("water_texture",water_marks)
 wake_material.set_shader_parameter("dust_noise",dust_noise)
 wake_node=Node2D.new();wake_node.show_behind_parent=true;wake_node.material=wake_material;add_child(wake_node)
 wake_node.draw.connect(func():wake_node.draw_multimesh(wake_batch,null));wake_node.queue_redraw()
func append_wake(p:Dictionary)->void:
 wakes.append(p)
 if wake_batch==null:return
 var slot:int
 if not wake_free.is_empty():
  slot=wake_free.pop_back()
 elif wake_cursor<MAX_WAKES:
  slot=wake_cursor
  wake_cursor+=1
 else:
  # More than one full pool in a single simulation tick.
  slot=wakes[wakes.size()-1-MAX_WAKES].gpu_slot
 wake_generation+=1;p.gpu_slot=slot;p.gpu_generation=wake_generation;wake_generations[slot]=wake_generation
 var skirt := p.has("surface")
 var kind:float = p.surface if skirt else (1.0 if p.wet else 2.0 if p.water else 0.0)
 var pose := Transform2D(p.angle,Vector2.ONE*p.footprint,0,p.p) if skirt else Transform2D(0,p.p)
 var parameter:float = p.local_speed if skirt else p.angle
 for part in range(WAKE_PARTS):
  var index:=slot*WAKE_PARTS+part
  wake_batch.set_instance_transform_2d(index,pose)
  var stamp:=Color(-1,0,0,0) if skirt and part>=2 else Color(fmod(float(p.birth),GPU_TIME_PERIOD),parameter,kind,part)
  wake_batch.set_instance_custom_data(index,stamp)
 wake_high_water=maxi(wake_high_water,slot+1)

func retire_wake(p:Dictionary)->void:
 if p.has("owner") and is_same(skirt_fronts.get(p.owner),p):skirt_fronts.erase(p.owner)
 var slot:=int(p.get("gpu_slot",-1))
 if wake_batch==null or slot<0 or wake_generations[slot]!=int(p.gpu_generation):return
 wake_generations[slot]=-1
 wake_free.append(slot)
 while wake_high_water>0 and wake_generations[wake_high_water-1]<0:
  wake_high_water-=1
 for part in range(WAKE_PARTS):wake_batch.set_instance_custom_data(slot*WAKE_PARTS+part,Color(-1,0,0,0))
