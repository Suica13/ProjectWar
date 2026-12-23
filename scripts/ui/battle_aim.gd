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

# Each weapon owns its heat arc and recovery strip. Keep these independent of
# the outer charge/lock meters, including when only one weapon has a meter.
class WeaponMeter extends Node2D:
 const MAIN := Color("82f8f0")
 const SUB := Color("ffcf70")
 const HOT := Color("ff5059")
 const INK := Color("061320ee")
 enum State { READY, BUSY, RELOAD, HOT_LOCK, EMPTY, BLOCKED }
 var secondary: bool
 var paired := false
 var split_heat := false
 var heat := -1.0
 var tint := Color.WHITE
 var readiness := 0.0
 var state := -1
 var font: Font

 func _init(is_secondary: bool):
  secondary = is_secondary
  hide()

 func update_state(actor, slot: int, weapon: Dictionary, dual: bool, two_heat_sources: bool, charged: bool, blocked: bool, face: Font):
  var arsenal = actor.arsenal
  var plan = arsenal.plans[slot]
  var hot: bool = arsenal.locked[slot]
  var value := -1.0
  var shade := MAIN
  if weapon.get("heat") is Dictionary:
   var spec: Dictionary = weapon.heat
   value = clampf(float(arsenal.heats[slot])/100.0,0,1)
   var shot := float(spec.get("perShot",30))
   if charged:
    shot = float(spec.get("fullCharge",weapon.get("parameters",{}).get("heat2",shot)))
   if hot: shade = HOT
   elif value*100+shot >= 100: shade = Color("ffda50")
  var remaining := float(arsenal.weapon_ready[slot])
  var reload_time := float(arsenal.reloads[slot])
  var status := State.READY
  var fill := 1.0
  if arsenal.damage_blocked(slot) or weapon.get("disabled",false):
   status = State.BLOCKED
   fill = 0.0
  elif hot:
   status = State.HOT_LOCK
   fill = 1.0 - maxf(value,0.0)
  elif reload_time > 0:
   status = State.RELOAD
   fill = 1.0 - reload_time / plan.reload_time
  elif actor.capacity(slot) > 0 and actor.ammo[slot] <= 0 and (value < 0 or arsenal.reserves[slot] <= 0):
   status = State.EMPTY
   fill = 0.0
  elif blocked or (not secondary and arsenal.wrist_active) or (plan.wrist and (arsenal.melee_active() or arsenal.charge_slot >= 0 or not arsenal.jobs.is_empty())):
   status = State.BUSY
   fill = 0.0
  elif remaining > 0:
   status = State.BUSY
   var duration: float = plan.cooldown if plan.ranged else float(weapon.get("recovery",plan.cooldown))
   fill = 1.0 - remaining / maxf(0.01,duration)
  fill = clampf(fill,0,1)
  show()
  if dual == paired and split_heat == two_heat_sources and heat == value and tint == shade and state == status and readiness == fill and font == face: return
  paired = dual
  split_heat = two_heat_sources
  heat = value
  tint = shade
  state = status
  readiness = fill
  font = face
  queue_redraw()

 func _draw():
  if heat >= 0:
   # One heat source owns the full circle, even in a two-weapon loadout.
   # Mirror its sweep and side marker to match the readiness strips.
   var start := -PI/2
   var span := -TAU if secondary else TAU
   if split_heat:
    start = deg_to_rad(98 if secondary else 82)
    span = deg_to_rad(164 if secondary else -164)
   elif paired:
    var side := PI if secondary else 0.0
    draw_arc(Vector2.ZERO,24,side-0.18,side+0.18,8,INK,4,true)
    draw_arc(Vector2.ZERO,24,side-0.18,side+0.18,8,SUB if secondary else MAIN,2,true)
   var points := 32 if split_heat else 64
   draw_arc(Vector2.ZERO,20,start,start+span,points,INK,5,true)
   draw_arc(Vector2.ZERO,20,start,start+span,points,Color(tint,0.32),3,true)
   if heat > 0: draw_arc(Vector2.ZERO,20,start,start+span*heat,points,tint,3,true)
  var x := (-25 if secondary else 25) if paired else 0
  var width := 44 if paired else 64
  var color := SUB if secondary else MAIN
  var label := tr("副射") if secondary else tr("主射")
  var track := Color("17313c")
  match state:
   State.READY:
    if not paired: label = tr("就绪")
   State.RELOAD:
    label = tr("装填")
   State.HOT_LOCK:
    label = tr("过热")
    color = HOT
    track = Color("590e1c")
   State.BLOCKED, State.EMPTY:
    label = "×" if state == State.BLOCKED else "0"
    color = HOT
    track = Color("590e1c")
  var left := x - width*0.5
  draw_rect(Rect2(left-1,37,width+2,6),INK)
  draw_rect(Rect2(left,38,width,4),track)
  if readiness > 0: draw_rect(Rect2(left,38,width*readiness,4),color)
  var size := 11 if paired else 12
  var text_width := font.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,size).x
  if text_width > width:
   size = maxi(8,floori(size*width/text_width))
   text_width = font.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,size).x
  var origin := Vector2(roundf(x-text_width*0.5),56)
  draw_string_outline(font,origin,label,HORIZONTAL_ALIGNMENT_LEFT,-1,size,4,INK)
  draw_string(font,origin,label,HORIZONTAL_ALIGNMENT_LEFT,-1,size,color.lightened(0.22))

class Reticle extends Node2D:
 const SIGHT = preload("res://assets/ui/reticle/sight.svg")
 const PIN = preload("res://assets/ui/reticle/pin.svg")
 const HIT = preload("res://assets/ui/reticle/hit.svg")
 var rings: Array[Ring] = []
 var hit := Node2D.new()
 var hit_remaining := 0.0
 var marks := Node2D.new()
 var meters: Array[WeaponMeter] = []
 var color := Color.TRANSPARENT
 var full := false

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
   var meter := WeaponMeter.new(i == 1)
   add_child(meter)
   meters.append(meter)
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

 func set_marks(next: Color, charged: bool) -> void:
  if color == next and full == charged: return
  color = next
  full = charged
  marks.queue_redraw()

 func _draw_marks() -> void:
  marks.draw_texture_rect(SIGHT,Rect2(-34,-20,68,40),false,color)
  marks.draw_texture_rect(PIN,Rect2(-14,-14,28,28),false,Color.WHITE if not full else color)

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
 aim.position = cursor
 var sub: int = actor.secondary_slot
 var paired: bool = sub >= 0 and sub != actor.slot and sub < actor.arsenal.plans.size()
 var secondary_weapon: Dictionary = actor.weapon_data(sub) if paired else {}
 paired = paired and not secondary_weapon.get("placeholder",false) and secondary_weapon.get("id","none") != "none"
 var split := paired and has_meter(w) and has_meter(secondary_weapon)
 var split_heat := paired and w.get("heat") is Dictionary and secondary_weapon.get("heat") is Dictionary
 var blocked: bool = actor.hp <= 0 or actor.stun_remaining > 0 or actor.guarding or actor.arsenal.action_locked()
 var face: Font = screen.get_theme_default_font()
 for i in 2:
  if i == 1 and not paired:
   rings[i].hide()
   aim.meters[i].hide()
   continue
  var slot: int = actor.slot if i == 0 else sub
  var weapon := w if i == 0 else secondary_weapon
  var charging := float(weapon.get("chargeSeconds",0)) > 0
  var progress := 0.0
  if charging:
   var elapsed: float = actor.arsenal.charge if i == 0 else actor.arsenal.secondary_charge
   var channel: int = actor.arsenal.charge_slot if i == 0 else actor.arsenal.secondary_charge_slot
   if channel == slot: progress = clampf(elapsed / float(weapon.chargeSeconds),0,1)
  var full := charging and progress >= 1
  if i == 0: aim.set_marks(Color("ff6262") if full else color,full)
  aim.meters[i].update_state(actor,slot,weapon,paired,split_heat,full,blocked,face)
  if not has_meter(weapon):
   rings[i].hide()
   continue
  if not charging:
   progress = clampf(actor.arsenal.lock_progress[slot],0,1)
  var empty: bool = actor.capacity(slot) > 0 and actor.ammo[slot] <= 0 and (not weapon.get("heat") is Dictionary or actor.arsenal.reserves[slot] <= 0)
  var tint := charge_color(progress,empty)
  if not charging and not empty and progress < 1:
   tint = Color("f6d463") if is_instance_valid(actor.arsenal.lock_targets[slot]) else Color("76e5a1")
  rings[i].update_state(progress,1 if i == 0 else -1,split,charging,tint,progress >= 1 and not empty)

static func has_meter(weapon: Dictionary) -> bool:
 return float(weapon.get("chargeSeconds",0)) > 0 or float(weapon.get("lockSeconds",0)) > 0

static func charge_color(progress: float, empty: bool) -> Color:
 return Color.WHITE if empty else Color("ff6262") if progress >= 1.0 else Color("f6d463") if progress >= 0.5 else Color("76e5a1")
