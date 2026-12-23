extends RefCounted
static func lead(actor, target) -> Vector2:
 var w: Dictionary = actor.weapon_data()
 if w.get("type", "") == "melee" or float(w.get("lockSeconds", 0)) > 0 or w.get("projectile", {}).get("groundTarget", false): return target.position
 var speed := float(w.get("tuning", {}).get("speed", 1000))
 if actor.arsenal.charge >= float(w.get("chargeSeconds", INF)): speed = float(w.get("fullCharge", {}).get("speed", speed * 1.25))
 var origin: Vector2 = actor.visual.muzzle_position(actor.slot)
 var r: Vector2 = target.position - origin; var v: Vector2 = target.velocity
 var a := v.length_squared() - speed * speed; var b := 2 * r.dot(v); var c := r.length_squared()
 var t := -1.0
 if absf(a) < 0.001:
  if absf(b) > 0.001: t = -c / b
 else:
  var d := b*b - 4*a*c
  if d >= 0:
   var t1 := (-b - sqrt(d)) / (2*a); var t2 := (-b + sqrt(d)) / (2*a)
   t = minf(t1, t2) if t1 > 0 and t2 > 0 else maxf(t1, t2)
 return target.position + v*t if t > 0 and t*speed <= float(w.get("tuning", {}).get("range", 1500)) else target.position
static func corners(canvas, center: Vector2, radius: float, color: Color):
 for x in [-1,1]:
  for y in [-1,1]:
   var p := center + Vector2(x,y)*radius
   canvas.draw_line(p,p-Vector2(x*12,0),color,2,true); canvas.draw_line(p,p-Vector2(0,y*12),color,2,true)
# Fixed arc endpoints keep the aiming aperture clear. The two sides match
# the weapon cards (secondary on the left, main on the right).
class Ring extends Node2D:
 const CHARGE = preload("res://assets/ui/reticle/charge.svg")
 const LOCK = preload("res://assets/ui/reticle/lock.svg")
 const RADIUS := 43.0
 var progress := 0.0
 var side := 0
 var dual := false
 var charging := false
 var tint := Color.TRANSPARENT
 var complete := false

 func update_state(value: float, lane: int, split: bool, is_charge: bool, next: Color, ready: bool):
  show()
  if progress == value and side == lane and dual == split and charging == is_charge and tint == next and complete == ready: return
  progress = value
  side = lane
  dual = split
  charging = is_charge
  tint = next
  complete = ready
  queue_redraw()

 func _draw():
  var start := deg_to_rad(46 if side > 0 else 134)
  var span := deg_to_rad(128 if dual else 268) * -side
  var points := 44 if dual else 88
  var end := start + span
  var stroke := 4.0 if complete else 3.0
  draw_arc(Vector2.ZERO,RADIUS,start,end,points,Color("071423e6"),6,true)
  draw_arc(Vector2.ZERO,RADIUS,start,end,points,Color(tint,0.24),3,true)
  if progress > 0:
   var edge := start + span * progress
   draw_arc(Vector2.ZERO,RADIUS,start,edge,maxi(3,ceili(points*progress)),tint,stroke,true)
   if not complete:
    var head := Vector2.from_angle(edge)
    draw_line(head*39,head*47,Color.WHITE,2,true)
  var divisions := 4 if dual else 8
  for i in range(divisions+1):
   var d := Vector2.from_angle(start + span * i / divisions)
   draw_line(d*40,d*46,Color("08141ed9"),1.5,true)
   draw_line(d*46,d*49,tint,1.8,true)
  var badge := Vector2(side*56,0)
  draw_circle(badge,9,Color("071622ed"),true,-1,true)
  draw_texture_rect(CHARGE if charging else LOCK,Rect2(badge-Vector2(9,9),Vector2(18,18)),false,tint)

class Reticle extends Node2D:
 const SIGHT = preload("res://assets/ui/reticle/sight.svg")
 const PIN = preload("res://assets/ui/reticle/pin.svg")
 const HIT = preload("res://assets/ui/reticle/hit.svg")
 var rings: Array[Ring] = []
 var hit := Node2D.new()
 var hit_remaining := 0.0
 var marks := Node2D.new()
 var bar := Node2D.new()
 var font: Font
 var color := Color.TRANSPARENT
 var beam := false
 var full := false
 var heat := 0.0
 var tint := Color.WHITE
 var readiness := -1.0
 var overheated := false
 var warning_alpha := 0.0

 func _init() -> void:
  texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
  physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
  hide()
  add_child(marks)
  marks.draw.connect(_draw_marks)
  for i in 2:
   var ring := Ring.new()
   ring.hide()
   add_child(ring)
   rings.append(ring)
  add_child(bar)
  bar.draw.connect(_draw_bar)
  add_child(hit)
  hit.draw.connect(_draw_hit)
  hit.hide()
  set_process(false)

 func confirm_hit() -> void:
  hit_remaining = 0.16
  hit.scale = Vector2.ONE * 1.16
  hit.modulate.a = 1.0
  hit.show()
  set_process(true)

 func _process(delta: float) -> void:
  hit_remaining = maxf(0.0,hit_remaining-delta)
  hit.scale = Vector2.ONE * (1.0 + 0.16 * pow(hit_remaining / 0.16, 3))
  hit.modulate.a = minf(1.0,hit_remaining / 0.09)
  if hit_remaining <= 0.0:
   hit.hide()
   set_process(false)

 func _draw_hit() -> void:
  hit.draw_texture_rect(HIT,Rect2(-20,-20,40,40),false)

 func set_marks(next: Color, is_beam: bool, charged: bool, value: float, shade: Color) -> void:
  if color == next and beam == is_beam and full == charged and heat == value and tint == shade: return
  color = next
  beam = is_beam
  full = charged
  heat = value
  tint = shade
  marks.queue_redraw()

 func _draw_marks() -> void:
  marks.draw_texture_rect(SIGHT,Rect2(-34,-20,68,40),false,color)
  marks.draw_texture_rect(PIN,Rect2(-14,-14,28,28),false,Color.WHITE if not full else color)
  if beam:
   marks.draw_arc(Vector2.ZERO,20,-PI/2,TAU-PI/2,64,Color("071828dd"),4.5,true)
   marks.draw_arc(Vector2.ZERO,20,-PI/2,TAU-PI/2,64,Color(tint,0.28),2.5,true)
   if heat > 0: marks.draw_arc(Vector2.ZERO,20,-PI/2,-PI/2+TAU*heat,64,tint,2.5,true)

 func set_readiness(value: float, hot: bool, clock: float, next_font: Font) -> void:
  if not hot and not overheated and value == readiness and next_font == font: return
  readiness = value
  overheated = hot
  font = next_font
  if hot: warning_alpha = 0.65+0.2*sin(clock*5)
  bar.queue_redraw()

 func _draw_bar() -> void:
  var fill := Color("ff5252") if overheated else Color("84f8ed")
  bar.draw_rect(Rect2(-33,37,66,6),Color("071623e0"))
  bar.draw_rect(Rect2(-32,38,64*readiness,4),fill)
  if not overheated and readiness < 1: return
  var label := tr("过热") if overheated else tr("就绪")
  var origin := Vector2(-52,57)
  var ink := Color(0.27,0.03,0.03,warning_alpha) if overheated else Color("04101af0")
  bar.draw_string_outline(font,origin,label,HORIZONTAL_ALIGNMENT_CENTER,104,12,4,ink)
  bar.draw_string(font,origin,label,HORIZONTAL_ALIGNMENT_CENTER,104,12,Color("ff9494") if overheated else Color("c2fffa"))

static func draw_tracking(screen):
 if screen.spectating: return
 var actor = screen.world.player
 var hud = screen.hud
 var cursor: Vector2 = screen.aim_screen_position()
 if screen.scoped:
  var muzzle: Vector2 = screen.world_to_hud(actor.visual.displayed_muzzle(actor.visual.muzzle_position(actor.slot)))
  hud.draw_dashed_line(muzzle,cursor,Color("ff3b3b"),1.5,8,true)
 var target = screen.lock_target
 if is_instance_valid(target):
  var center: Vector2 = screen.world_to_hud(target.position)
  cursor = screen.reticle.position
  for x in [-1,1]:
   for y in [-1,1]:
    var vertices := PackedVector2Array([Vector2(x*24,y*39),Vector2(x*33,y*39),Vector2(x*40,y*32),Vector2(x*40,y*22)])
    for i in range(vertices.size()): vertices[i] += center
    hud.draw_polyline(vertices,Color("ffb77c"),2,true)
  hud.draw_string(screen.get_theme_default_font(),center+Vector2(-16,76),"%d u" % int(actor.position.distance_to(target.position)),HORIZONTAL_ALIGNMENT_LEFT,-1,11,Color("ffb77c"))
  hud.draw_dashed_line(center,cursor,Color("7de4d4"),1,5,true)

static func refresh(screen):
 var aim: Reticle = screen.reticle
 aim.visible = not screen.spectating
 if screen.spectating: return
 var rings := aim.rings
 var actor = screen.world.player; var w: Dictionary = actor.weapon_data()
 var cursor: Vector2 = screen.aim_screen_position()
 var target = screen.lock_target
 if is_instance_valid(target):
  cursor = screen.world_to_hud(lead(actor,target))
 var color := Color("ffb77c") if is_instance_valid(target) else Color("88f5fa")
 var full: bool = actor.arsenal.charge_slot == actor.slot and float(w.get("chargeSeconds",0)) > 0 and actor.arsenal.charge >= float(w.chargeSeconds)
 if full: color = Color("ff6262")
 var beam: bool = w.get("type", "") == "beam"
 var heat := 0.0
 var shade := Color.WHITE
 if beam:
  heat = clampf(float(actor.arsenal.heats[actor.slot])/100.0,0,1)
  var spec: Dictionary = w.get("heat", {}) if w.get("heat") is Dictionary else {}
  var shot_heat := float(spec.get("fullCharge",w.get("parameters",{}).get("heat2",spec.get("perShot",0)))) if full else float(spec.get("perShot",0))
  var hot: bool = actor.arsenal.locked[actor.slot]
  shade = Color("ff4444") if hot else Color("ffda50") if heat*100+shot_heat>=100 else Color("83eee3")
 aim.position = cursor
 aim.set_marks(color, beam, full, heat, shade)
 var sub: int = actor.secondary_slot
 var secondary_weapon: Dictionary = actor.weapon_data(sub) if sub >= 0 and sub != actor.slot else {}
 var split := has_meter(w) and has_meter(secondary_weapon)
 for i in 2:
  var slot: int = actor.slot if i == 0 else actor.secondary_slot
  var weapon := w if i == 0 else secondary_weapon
  if slot < 0 or not has_meter(weapon):
   rings[i].hide()
   continue
  var charging := float(weapon.get("chargeSeconds",0)) > 0
  var progress: float
  if charging:
   var elapsed: float = actor.arsenal.charge if i == 0 else actor.arsenal.secondary_charge
   var channel: int = actor.arsenal.charge_slot if i == 0 else actor.arsenal.secondary_charge_slot
   progress = clampf(elapsed / float(weapon.chargeSeconds),0,1) if channel == slot else 0.0
  else:
   progress = clampf(actor.arsenal.lock_progress[slot],0,1)
  var empty: bool = actor.capacity(slot) > 0 and actor.ammo[slot] <= 0 and (not weapon.get("heat") is Dictionary or actor.arsenal.reserves[slot] <= 0)
  var tint := charge_color(progress,empty)
  if not charging and not empty and progress < 1:
   tint = Color("f6d463") if is_instance_valid(actor.arsenal.lock_targets[slot]) else Color("76e5a1")
  rings[i].update_state(progress,1 if i == 0 else -1,split,charging,tint,progress >= 1 and not empty)
 var readiness: float = 1 - minf(1,actor.cooldown / maxf(0.01,float(w.get("tuning",{}).get("interval",1))))
 if actor.stun_remaining > 0 or actor.arsenal.action_locked(): readiness = 0
 if actor.reload_remaining > 0: readiness = 1-actor.reload_remaining/maxf(0.01,float(w.tuning.get("reload",1)))
 var overheated: bool = actor.arsenal.locked[actor.slot]
 if overheated: readiness = float(actor.arsenal.heats[actor.slot])/100.0
 aim.set_readiness(clampf(readiness,0,1), overheated, screen.world.elapsed, screen.get_theme_default_font())

static func has_meter(weapon: Dictionary) -> bool:
 return float(weapon.get("chargeSeconds",0)) > 0 or float(weapon.get("lockSeconds",0)) > 0

static func charge_color(progress: float, empty: bool) -> Color:
 return Color.WHITE if empty else Color("ff6262") if progress >= 1.0 else Color("f6d463") if progress >= 0.5 else Color("76e5a1")
