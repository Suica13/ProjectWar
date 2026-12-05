extends Node2D
var world
var splashes: Array = []
var wakes: Array = []
var clock := 0.0
var wake_clock := 0.0
var water_texture: Texture2D = preload("res://assets/effects/water/EnterWater_1.png")
static var cloud: Texture2D
func _ready():
 z_index = 8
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
 clock += delta; wake_clock += delta
 for list in [splashes,wakes]:
  for i in range(list.size()-1,-1,-1):
   list[i].age += delta
   if list[i].age >= 0.8: list.remove_at(i)
 if wake_clock >= 0.11:
  wake_clock = fmod(wake_clock,0.11)
  if Session.settings.particles:
   for actor in world.actors:
    if actor.in_space or actor.hp <= 0 or not actor.presentation_active or not actor.boosting or actor.elevation > 8.01: continue
    for side in [-1,1]:
     wakes.append({"p":actor.position+Vector2(-18,side*18).rotated(actor.facing),"angle":actor.facing,"age":0.0,"wet":actor.submerged,"water":actor.over_water})
 while wakes.size() > 750: wakes.pop_front()
 queue_redraw()
func _draw():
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
    draw_arc(center+Vector2.from_angle(theta)*(4+i*3+t*9),1.5+i*0.65+t,0,TAU,12,Color(0.62,0.8,0.83,pow(1-t,1.5)*0.4),1,true)
   draw_arc(center,size*0.4,p.angle,p.angle+PI*1.45,16,Color(0.62,0.8,0.83,(1-t)*0.18),1,true)
  elif p.water:
   draw_arc(center,size*0.65,p.angle+PI*0.55,p.angle+PI*1.45,16,Color(0.77,0.93,0.96,pow(1-t,1.25)*0.55),1.8,true)
   for i in range(3): draw_circle(center+Vector2.from_angle(p.angle+PI*0.65+i*PI*0.35)*size*(0.6+t*0.5),1.4*(1-t)+0.4,Color(0.89,0.97,1,(1-t)*0.5))
  else:
   for layer in range(4,0,-1): draw_circle(center,layer*size/4,Color(0.68,0.62,0.53,(1-t)*0.027),true,-1,true)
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
