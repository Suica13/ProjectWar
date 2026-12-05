extends Node2D
var world
var trails: Array = []
var bursts: Array = []
var last: Dictionary = {}
var emission := 0.0
const LIMIT := 500
func _ready():
 z_index = 1
 var blend := CanvasItemMaterial.new(); blend.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD; material = blend
func mounts(actor) -> Array:
 var vehicle: Dictionary = actor.model.unit.get("vehicleController", {})
 if actor.motor.tank: return []
 var defaults := {"FF_B2":[{"x":-3,"y":-20,"size":1},{"x":3,"y":-20,"size":1}],"FF_S3":[{"x":-5,"y":-19,"size":1},{"x":5,"y":-19,"size":1}],"SalamisClass":[{"x":0,"y":-142,"size":4.5}],"MusaiClass":[{"x":-51,"y":-103,"size":3.75},{"x":51,"y":-103,"size":3.75}]}
 return vehicle.get("exhausts", defaults.get(actor.model.unit.id,[{"x":-5,"y":-7,"size":1},{"x":5,"y":-7,"size":1}]))
func burst(actor,event):
 if actor.over_water or actor.in_space: return
 if not actor.presentation_active or not Session.settings.particles or actor.motor.tank: return
 if bursts.size() >= 64: bursts.pop_front()
 bursts.append({"point":actor.position,"age":0.0,"ignition":event=="boostStart","angle":actor.facing})
func step(delta):
 for i in range(bursts.size()-1,-1,-1):
  bursts[i].age += delta
  if bursts[i].age > 0.65: bursts.remove_at(i)
 for i in range(trails.size()-1,-1,-1):
  trails[i].age += delta
  if trails[i].age >= trails[i].life: trails.remove_at(i)
 emission += delta
 if emission >= 1.0/30.0:
  emission = fmod(emission,1.0/30.0)
  for actor in world.actors:
   var active: bool = actor.presentation_active and actor.hp > 0 and ((actor.in_space and actor.velocity.length_squared() > 1) or actor.boosting or actor.abilities.flying or actor.model.unit.get("vehicleController",{}).get("type","") == "aircraft")
   if not active:
    last.erase(actor.actor_id); continue
   var positions: Array = []
   var old: Array = last.get(actor.actor_id,[])
   var nozzles := mounts(actor)
   var body: Dictionary = actor.model.unit.skeleton.get("Body",{})
   var pose: Dictionary = actor.visual.current_pose.get("Body",{})
   for i in range(nozzles.size()):
    var mount: Dictionary = nozzles[i]
    var angle := deg_to_rad(float(body.get("endDirOffset",0))+float(pose.get("dir",0)))
    var local := Vector2(float(body.get("y",0))+float(pose.get("y",0)),float(body.get("x",0))+float(pose.get("x",0))) + Vector2(float(mount.y),float(mount.x)).rotated(angle)*0.95
    var p: Vector2 = actor.visual.to_global(local); positions.append(p)
    var end: Vector2 = old[i] if old.size() > i and p.distance_to(old[i]) < 150 else p-Vector2.from_angle(actor.facing)*15
    trails.append({"a":p,"b":end,"age":0.0,"life":0.625 if actor.in_space and not actor.boosting else 1.0,"wet":actor.submerged,"space":actor.in_space,"direction":-Vector2.from_angle(actor.facing)*24,"width":float(mount.get("size",1))*10.5,"red":actor.abilities.active.get("type","") in ["overdrive","overboost"]})
   last[actor.actor_id] = positions
 while trails.size() > LIMIT: trails.pop_front()
 queue_redraw()
func _draw():
 if not Session.settings.particles: return
 for burst in bursts:
  var fade: float = pow(1-burst.age/0.65,2)
  var count := 36 if burst.ignition else 48
  for i in range(count):
   var rear: bool = i%2 == 1
   var index := i/2; var wave := index%2
   var age: float = burst.age-wave*0.055
   var life := 0.38+fposmod(sin(i*51.7)*43758.5453,1)*0.22
   if age < 0 or age >= life: continue
   var spread := (float(index/2)/float(count/4-1)-0.5)*PI*0.92
   var angle: float = burst.angle+(PI if rear else 0)+spread
   var direction := Vector2.from_angle(angle)
   var speed := (240 if rear else 155) if burst.ignition else 210
   var start: Vector2 = burst.point+Vector2(-8 if rear else 8,-13 if spread<0 else 13).rotated(burst.angle)
   var velocity: Vector2 = direction*(speed+fposmod(sin(i*13.7)*43758.5453,1)*45)
   var head: Vector2 = start+velocity*(1-exp(-2.6*age))/2.6+direction*sin(age*14)*9*exp(-age*3)-Vector2(0,maxf(0,55*age-180*age*age))
   var tail_age := maxf(0,age-0.03)
   var tail: Vector2 = start+velocity*(1-exp(-2.6*tail_age))/2.6+direction*sin(tail_age*14)*9*exp(-tail_age*3)-Vector2(0,maxf(0,55*tail_age-180*tail_age*tail_age))
   var color := Color("fff1ba") if age<life*0.3 else Color("edaa49")
   color.a = pow(1-age/life,1.3)
   draw_line(tail,head,color,1.2,true)
 for p in trails:
  var fade: float = pow(1-p.age/p.life,2)*(0.64 if p.wet else 1.0)*(0.65 if p.space else 1.0)
  var a: Vector2 = p.a+p.direction*p.age; var b: Vector2 = p.b+p.direction*p.age
  var tint := Color("ff6371") if p.red else Color("9bdbff")
  for layer in range(4,0,-1):
   tint.a = fade * (0.045 if layer > 1 else 0.2)
   draw_line(a,b,tint,maxf(0.5,p.width*fade*layer/2),true)
