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
# Moving/rotating a retained canvas item avoids retessellating 24
# antialiased arcs on every idle frame. Charge progress changes the radius.
class Ring extends Node2D:
 var radius := -1.0
 var full := false

 func show_at(center: Vector2, distance: float, complete: bool, tint: Color, phase: float) -> void:
  visible = true
  position = center
  rotation = 0.0 if complete else fmod(phase, TAU)
  self_modulate = tint
  if distance != radius or full != complete:
   radius = distance
   full = complete
   queue_redraw()

 func _draw() -> void:
  if radius < 0: return
  if full:
   draw_arc(Vector2.ZERO,radius,0,TAU,96,Color.WHITE,3,true)
  else:
   for segment in range(24):
    var angle := TAU*segment/24
    draw_arc(Vector2.ZERO,radius,angle,angle+TAU/40,5,Color.WHITE,2,true)

class Reticle extends Node2D:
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
  hit.scale = Vector2.ONE * 1.24
  hit.modulate.a = 1.0
  hit.show()
  set_process(true)

 func _process(delta: float) -> void:
  hit_remaining = maxf(0.0,hit_remaining-delta)
  hit.scale = Vector2.ONE * (1.0 + 0.24 * pow(hit_remaining / 0.16, 3))
  hit.modulate.a = minf(1.0,hit_remaining / 0.09)
  if hit_remaining <= 0.0:
   hit.hide()
   set_process(false)

 func _draw_hit() -> void:
  for i in 4:
   var d := Vector2.from_angle(PI/4 + i*PI/2)
   hit.draw_line(d*8,d*21,Color(0.02,0.05,0.09,0.9),5,true)
   hit.draw_line(d*9,d*20,Color.WHITE,2.6,true)

 func set_marks(next: Color, is_beam: bool, charged: bool, value: float, shade: Color) -> void:
  if color == next and beam == is_beam and full == charged and heat == value and tint == shade: return
  color = next
  beam = is_beam
  full = charged
  heat = value
  tint = shade
  marks.queue_redraw()

 func _draw_marks() -> void:
  if beam:
   marks.draw_arc(Vector2.ZERO,26,0,TAU,96,Color("294954"),4,true)
   if heat > 0: marks.draw_arc(Vector2.ZERO,26,-PI/2,-PI/2+TAU*heat,96,tint,4,true)
  marks.draw_line(Vector2(-11,0),Vector2(11,0),color,1.5,true)
  marks.draw_line(Vector2(0,-11),Vector2(0,11),color,1.5,true)
  if not beam:
   for side in [-1,1]:
    var p := Vector2(side*40,-22.5)
    marks.draw_polyline(PackedVector2Array([p+Vector2(-side*14,0),p,p+Vector2(0,45),p+Vector2(-side*14,45)]),color,3 if full else 1.5,true)

 func set_readiness(value: float, hot: bool, clock: float, next_font: Font) -> void:
  if not hot and not overheated and value == readiness and next_font == font: return
  readiness = value
  overheated = hot
  font = next_font
  if hot: warning_alpha = 0.65+0.2*sin(clock*5)
  bar.queue_redraw()

 func _draw_bar() -> void:
  bar.draw_rect(Rect2(-40,36,80,6),Color("0a1829"))
  bar.draw_rect(Rect2(-40,36,80*readiness,6),Color("ff4141") if overheated else Color("83eee3"))
  if overheated:
   bar.draw_rect(Rect2(-64,48,128,23),Color(0.35,0.03,0.03,warning_alpha))
   bar.draw_string(font,Vector2(-47,65),"OVERHEAT",HORIZONTAL_ALIGNMENT_LEFT,-1,16,Color("ff5555"))
  elif readiness >= 1: bar.draw_string(font,Vector2(-12,56),tr("就绪"),HORIZONTAL_ALIGNMENT_LEFT,-1,11,Color("a4f6ed"))

static func draw_tracking(screen):
 if screen.spectating: return
 var actor = screen.world.player
 var hud = screen.hud
 var cursor: Vector2 = screen.aim_screen_position()
 if screen.scoped:
  var muzzle: Vector2 = screen.world.get_global_transform_with_canvas() * actor.visual.muzzle_position(actor.slot) * screen.view_shrink
  hud.draw_dashed_line(muzzle,cursor,Color("ff3b3b"),1.5,8,true)
 var target = screen.lock_target
 if is_instance_valid(target):
  var center: Vector2 = screen.world.get_global_transform_with_canvas() * target.position * screen.view_shrink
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
  cursor = screen.world.get_global_transform_with_canvas() * lead(actor, target) * screen.view_shrink
 var color := Color("ffb77c") if is_instance_valid(target) else Color("9bd3d2")
 var full: bool = actor.arsenal.charge_slot >= 0 and actor.arsenal.charge >= float(w.get("chargeSeconds", 1))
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
 for i in 2:
  var slot: int = actor.slot if i == 0 else actor.secondary_slot
  if slot < 0:
   rings[i].hide()
   continue
  var weapon: Dictionary = actor.weapon_data(slot)
  if not weapon.has("chargeSeconds") and not weapon.has("lockSeconds"):
   rings[i].hide()
   continue
  var secondary: bool = slot == actor.secondary_slot
  var progress: float = clampf((actor.arsenal.secondary_charge if secondary else actor.arsenal.charge) / maxf(0.01,float(weapon.get("chargeSeconds",1))),0,1) if weapon.has("chargeSeconds") else actor.arsenal.lock_progress[slot]
  var radius := (110 - 65*progress) * (0.8 if secondary else 1.0)
  var empty: bool = actor.capacity(slot) > 0 and actor.ammo[slot] <= 0 and (not weapon.get("heat") is Dictionary or actor.arsenal.reserves[slot] <= 0)
  var tint := charge_color(progress, empty) if weapon.has("chargeSeconds") else Color.WHITE if empty else Color("ff6262") if progress >= 1 else Color("f6d463") if is_instance_valid(actor.arsenal.lock_targets[slot]) else Color("76e5a1")
  rings[i].show_at(Vector2.ZERO, radius, progress >= 1 and not empty, tint, screen.world.elapsed * 0.6)
 var readiness: float = 1 - minf(1,actor.cooldown / maxf(0.01,float(w.get("tuning",{}).get("interval",1))))
 if actor.stun_remaining > 0 or actor.arsenal.action_locked(): readiness = 0
 if actor.reload_remaining > 0: readiness = 1-actor.reload_remaining/maxf(0.01,float(w.tuning.get("reload",1)))
 var overheated: bool = actor.arsenal.locked[actor.slot]
 if overheated: readiness = float(actor.arsenal.heats[actor.slot])/100.0
 aim.set_readiness(readiness, overheated, screen.world.elapsed, screen.get_theme_default_font())

static func charge_color(progress: float, empty: bool) -> Color:
 return Color.WHITE if empty else Color("ff6262") if progress >= 1.0 else Color("f6d463") if progress >= 0.5 else Color("76e5a1")
