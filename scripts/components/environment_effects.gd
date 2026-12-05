extends Node2D
var last_draw_clock := -INF
var last_particles_enabled := true
var world: WarBattleWorld
var splashes: Array = []
var wakes: Array = []
var clock := 0.0
var wake_clock := 0.0
var water_texture: Texture2D = preload("res://assets/effects/water/EnterWater_1.png")
static var cloud: Texture2D
static var dust: Texture2D
static var water_marks: Texture2D
func _ready():
 if world.headless_worker:set_process(false);return
 z_index = 8
 if dust == null:
  var stamp := Image.create(64,64,false,Image.FORMAT_RGBA8)
  for y in range(64):
   for x in range(64):
    var radius := Vector2((x+0.5)/32.0-1,(y+0.5)/32.0-1).length()
    var alpha := 0.0
    for layer in range(1,5): alpha += clampf((layer/4.0-radius)*32,0,1)*0.027
    stamp.set_pixel(x,y,Color(0.68,0.62,0.53,alpha))
  dust = ImageTexture.create_from_image(stamp)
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
 if cloud != null: return
 # Original 22-lobe cached cloud bank, generated once; no texture uploads per frame.
 var picture := Image.create(320,192,false,Image.FORMAT_RGBA8)
 for y in range(192):
  for x in range(320):
   var alpha := 0.0
   for i in range(22):
    var d := Vector2(x-(60+(i*73)%200),y-(55+(i*37)%80)).length()/float(32+(i*13)%29)
    if d < 1:
     var a := lerpf(0.17,0.11,d/0.4) if d < 0.4 else lerpf(0.11,0.0,(d-0.4)/0.6)
     alpha = a + alpha*(1-a)
   picture.set_pixel(x,y,Color(0.86,0.93,0.96,alpha))
 cloud = ImageTexture.create_from_image(picture)
func splash(point: Vector2):
 if splashes.size() >= 64: splashes.pop_front()
 splashes.append({"p":point,"age":0.0})
func step(delta: float):
 if world.headless_worker:return
 clock += delta; wake_clock += delta
 for list in [splashes,wakes]:
  for i in range(list.size()-1,-1,-1):
   list[i].age += delta
   if list[i].age >= 0.8: list.remove_at(i)
 if wake_clock >= 0.11:
  wake_clock = fmod(wake_clock,0.11)
  if Session.settings.particles:
   for actor in world.actors:
    if actor.in_space or actor.hp <= 0 or not actor.presentation_active or not (actor.boosting or actor.motor.hover and not actor.submerged and actor.velocity.length_squared() > 25) or actor.elevation > 8.01: continue
    for side in [-1,1]:
     wakes.append({"p":actor.position+Vector2(-18,side*18).rotated(actor.facing),"angle":actor.facing,"age":0.0,"wet":actor.submerged,"water":actor.over_water})
 while wakes.size() > 750: wakes.pop_front()
func _draw() -> void:
 if not Session.settings.particles: return
 var fw := water_texture.get_width()/4.0
 for item in splashes:
  var frame := mini(3,int(item.age*5)); var width: float = 150.0*(1-item.age*0.12)
  var size := Vector2(width,width*water_texture.get_height()/fw)
  draw_texture_rect_region(water_texture,Rect2(item.p-size/2,size),Rect2(frame*fw,0,fw,water_texture.get_height()),Color(1,1,1,0.5*(1-item.age/0.8)))
 for p in wakes:
  var t: float = p.age/0.8
  var size := 20*(1+t*1.8)
  var center: Vector2 = p.p-Vector2.from_angle(p.angle)*p.age*18
  if p.wet:
   center.y -= p.age*11
   for i in range(3):
    var theta: float = clock*19+i*2.1+t*3
    water_stamp(center+Vector2.from_angle(theta)*(4+i*3+t*9),1.5+i*0.65+t,0,0,Color(0.62,0.8,0.83,pow(1-t,1.5)*0.4))
   water_stamp(center,size*0.4,p.angle,1,Color(0.62,0.8,0.83,(1-t)*0.18))
  elif p.water:
   water_stamp(center,size*0.65,p.angle+PI*0.55,2,Color(0.77,0.93,0.96,pow(1-t,1.25)*0.55))
   for i in range(3): water_stamp(center+Vector2.from_angle(p.angle+PI*0.65+i*PI*0.35)*size*(0.6+t*0.5),1.4*(1-t)+0.4,0,0,Color(0.89,0.97,1,(1-t)*0.5))
  else:
   draw_set_transform(Vector2.ZERO)
   draw_texture_rect(dust,Rect2(center-Vector2.ONE*size,Vector2.ONE*size*2),false,Color(1,1,1,1-t))
 draw_set_transform(Vector2.ZERO)
 var viewer = world.player
 if viewer == null or viewer.in_space or viewer.elevation < 30: return
 var extent: Vector2 = get_viewport_rect().size/world.camera.zoom
 var bounds := Rect2(world.camera.position-extent/2,extent)
 var spacing := maxf(520,maxf(extent.x,extent.y)/8)
 var drift := clock*9
 for row in range(floori(bounds.position.y/spacing)-1,ceili(bounds.end.y/spacing)+2):
  for col in range(floori((bounds.position.x-drift)/spacing)-1,ceili((bounds.end.x-drift)/spacing)+2):
   var noise := fposmod(sin(col*127.1+row*311.7)*43758.5453,1)
   if noise < 0.25: continue
   draw_texture_rect(cloud,Rect2(col*spacing+drift+noise*spacing*0.5,row*spacing+noise*spacing*0.8,spacing*(1.3+noise),spacing*(0.8+noise*0.35)),false,Color(1,1,1,0.55+noise*0.2))

func water_stamp(center: Vector2,radius: float,angle: float,cell: int,color: Color) -> void:
 draw_set_transform(center,angle)
 var extent := radius/0.8
 draw_texture_rect_region(water_marks,Rect2(-extent,-extent,extent*2,extent*2),Rect2(cell*64,0,64,64),color)

func _process(_delta: float) -> void:
 if last_draw_clock != clock or last_particles_enabled != bool(Session.settings.particles):
  last_draw_clock = clock
  last_particles_enabled = bool(Session.settings.particles)
  queue_redraw()
