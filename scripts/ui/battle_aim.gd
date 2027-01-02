extends RefCounted
const Throws = preload("res://scripts/core/throw_rules.gd")
const Art = preload("res://scripts/ui/battle_touch_art.gd")

static func show_throws(screen) -> bool:
 var actor = screen.world.player
 if actor.hp <= 0 or actor.cargo != null or actor.awaiting_deployment or actor.entry_remaining > 0 or actor.emergency_return_remaining >= 0: return false
 if not Throws.applies(actor.weapon_data()) and (actor.secondary_slot < 0 or not Throws.applies(actor.weapon_data(actor.secondary_slot))): return false
 return screen._interaction_available() and not screen.weapon_wheel.visible and not screen.builder.modal()

static func draw_throws(screen):
 var actor = screen.world.player
 var hud: Control = screen.hud
 for i in [actor.slot,actor.secondary_slot]:
  if i<0:continue
  var weapon: Dictionary = actor.weapon_data(i)
  if not Throws.applies(weapon) or actor.arsenal.damage_blocked(i):continue
  var aim: Vector2 = actor.order_target
  var origin: Vector2 = actor.visual.muzzle_position(i,actor.arsenal.barrels[i],actor.arsenal.barrels[i])
  var tint := Color("ffdb69") if Throws.item(weapon) else Color("83eeff")
  var n := Throws.count(weapon)
  var endpoint := Throws.destination(actor,weapon,aim,n-1)
  var landing: float = actor.elevation if actor.in_space else screen.world.projectile_system._surface_elevation(endpoint)
  var start: Vector2 = screen.world_to_hud(origin-Vector2.DOWN*actor.elevation)
  var end: Vector2 = screen.world_to_hud(endpoint-Vector2.DOWN*landing)
  var scale: Vector2 = screen.world_to_hud(origin-Vector2.DOWN)-screen.world_to_hud(origin)
  var path := PackedVector2Array()
  for k in 29:
   var t := k/28.0
   path.append(start.lerp(end,t)+scale*Throws.height(t))
  hud.draw_polyline(path,Color("05161f9c"),3.5,true)
  hud.draw_polyline(path,Color(tint,0.76),1.45,true)
  for k in range(3,28,4):hud.draw_circle(path[k],2.3,tint)
  for j in n:
   var p := Throws.destination(actor,weapon,aim,j)
   var h: float = actor.elevation if actor.in_space else screen.world.projectile_system._surface_elevation(p)
   var mark: Vector2 = screen.world_to_hud(p-Vector2.DOWN*h)
   var size := 9.0 if j==n-1 else 5.0
   hud.draw_arc(mark,size,0,TAU,28,INK,4,true)
   hud.draw_arc(mark,size,0,TAU,28,tint,2,true)
   hud.draw_circle(mark,2,tint)

static func lead(actor, target) -> Vector2:
 var w: Dictionary = actor.weapon_data()
 if w.get("type", "") == "melee" or float(w.get("lockSeconds", 0)) > 0 or w.get("projectile", {}).get("groundTarget", false) or Throws.applies(w): return target.position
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
# Both tracks fill bottom to top. Keep the aperture clear, even when both
# weapons are locking. Only an unpaired energy weapon uses the full circle.
const INK := Color("071623")
const READY_COLOR := Color("67f59f")
const RELOAD_COLOR := Color("ffda50")
const HOT := Color("ff605a")

static func charge_color(progress: float, empty: bool) -> Color:
 return Gauge.charge_color(progress,empty)

class Gauge:
 const BORDER := 1.2
 static func track(canvas: Node2D, side: int, radius: float, amount: float, color: Color, width: float, background := Color("3d515a")):
  var start := deg_to_rad(90 - 17*side) if side else -PI/2
  var span := deg_to_rad(-146*side) if side else TAU
  var steps := 32 if side else 64
  # Extend both ends by the outline thickness, including on clockwise arcs.
  var pad := signf(span)*BORDER/radius if side else 0.0
  canvas.draw_arc(Vector2.ZERO,radius,start-pad,start+span+pad,steps,INK,width+2*BORDER,true)
  canvas.draw_arc(Vector2.ZERO,radius,start,start+span,steps,background,width,true)
  if amount > 0:
   canvas.draw_arc(Vector2.ZERO,radius,start,start+span*amount,maxi(2,ceili(steps*amount)),color,width,true)

 static func charge_color(progress: float, empty: bool) -> Color:
  if empty: return Color.WHITE
  if progress >= 1.0: return READY_COLOR
  return RELOAD_COLOR if progress >= 0.5 else HOT

class Ring extends Node2D:
 const CHARGE = preload("res://assets/ui/reticle/charge.svg")
 const LOCK = preload("res://assets/ui/reticle/lock.svg")
 var progress := 0.0
 var side := 0
 var charging := false
 var complete := false

 func update_state(value: float, lane: int, is_charge: bool):
  if value <= 0:
   progress = 0
   charging = is_charge
   complete = false
   if visible: hide()
   return
  if progress == value and side == lane and charging == is_charge and visible: return
  progress = value
  side = lane
  charging = is_charge
  complete = value >= 1
  show()
  queue_redraw()

 func _draw():
  var shade := Gauge.charge_color(progress,false)
  Gauge.track(self,side,35,progress,shade,2.5 if complete else 2)
  var badge := Vector2(49*side,0)
  draw_circle(badge,8,INK,true,-1,true)
  draw_texture_rect(CHARGE if charging else LOCK,Rect2(badge-Vector2(8,8),Vector2(16,16)),false,shade)

class WeaponMeter extends Node2D:
 enum State { READY, BUSY, RELOAD, HOT_LOCK, EMPTY, BLOCKED }
 var secondary: bool
 var paired := false
 var heat := -1.0
 var tint := Color.WHITE
 const BAR_WIDTH := 64
 var readiness := 0.0
 var bar_pixels := 0
 var ready_clock := preload("res://scripts/ui/weapon_ready_clock.gd").new()
 var state := -1
 var font: Font

 func _init(is_secondary: bool):
  secondary = is_secondary
  side = -1 if secondary else 1
  hide()

 func update_state(actor, slot: int, weapon: Dictionary, dual: bool, blocked: bool, face: Font) -> bool:
  var arsenal = actor.arsenal
  var plan = arsenal.plans[slot]
  var hot: bool = arsenal.locked[slot]
  var value := clampf(float(arsenal.heats[slot])/100.0,0,1) if weapon.get("heat") is Dictionary else -1.0
  var capacity: int = actor.capacity(slot)
  var count := mini(capacity,8) if value < 0 and plan.ranged else 0
  var next_lit := lit_count(actor.ammo[slot],capacity) if count > 0 else 0
  var remaining := float(arsenal.weapon_ready[slot])
  var reload_time := float(arsenal.reloads[slot])
  var switching: bool = not secondary and arsenal.switch_remaining > 0 and is_equal_approx(remaining,arsenal.switch_remaining)
  var rapid: bool = count > 0 and plan.cooldown <= 0.16 and not switching and (
    (secondary and actor.order_secondary and plan.secondary_repeat) or
    (not secondary and actor.order_fire and plan.primary_repeat))
  var timed_busy := false
  var duration: float = plan.cooldown if plan.ranged else float(weapon.get("recovery",plan.cooldown))
  var channel_tick: bool = remaining > 0 and plan.ranged and arsenal.channeling() and actor.hp > 0 and actor.stun_remaining <= 0 and not actor.guarding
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
  elif capacity > 0 and actor.ammo[slot] <= 0 and (not plan.reserve_feed or arsenal.reserves[slot] <= 0):
   # The last shot can precede the auto-reload timer by one tick.
   status = State.RELOAD if arsenal.reserves[slot] > 0 else State.EMPTY
   fill = 0.0
  elif ((blocked and not channel_tick) or (not secondary and arsenal.wrist_active)
    or (arsenal.melee_active() and arsenal.combo_slot == slot)
    or (plan.wrist and (arsenal.melee_active() or arsenal.charge_slot >= 0 or arsenal.has_pending()))):
   status = State.BUSY
   fill = 0.0
  elif remaining > 0 and not rapid:
   status = State.BUSY
   timed_busy = true
   if switching: duration = float(weapon.get("tuning",{}).get("switchTime",0.2))
   fill = 1.0 - remaining / maxf(0.01,duration)
  fill = clampf(fill,0,1)
  var shade := READY_COLOR
  if status == State.RELOAD: shade = RELOAD_COLOR
  elif status == State.EMPTY or status == State.BLOCKED or status == State.HOT_LOCK: shade = HOT
  if not visible: show()
  var resource_changed := (dual != paired or rounds.size() != count or lit != next_lit
    or heat != value or state != status or font != face)
  var strip := fill
  if plan.ranged and (status == State.RELOAD or timed_busy):
   strip = ready_clock.progress(plan,remaining,duration,reload_time,status == State.RELOAD)
  else:
   ready_clock.clear()
  var pixels := floori(strip * (BAR_WIDTH / 2 if dual else BAR_WIDTH))
  if not resource_changed and readiness == fill and pixels == bar_pixels: return false
  var bar_changed := paired != dual or state != status or pixels != bar_pixels
  bar_pixels = pixels
  if resource_changed or status != State.BUSY or (value < 0 and count == 0):
   queue_redraw()
  paired = dual
  if rounds.size() != count: _layout_magazine(count)
  lit = next_lit
  available = 1.0-value if value >= 0 else fill
  heat = value
  tint = shade
  state = status
  readiness = fill
  font = face
  return bar_changed

 # Cache the silhouettes by layout. A shot only changes which rounds are lit.
 var rounds: Array[PackedVector2Array] = []
 var lit := 0
 var side := 1
 var available := 0.0

 static func lit_count(ammo: int, capacity: int) -> int:
  if capacity <= 8: return clampi(ammo,0,capacity)
  if ammo <= 0: return 0
  return clampi(roundi(8.0*ammo/capacity),1,8)

 func _layout_magazine(count: int):
  rounds.clear()
  for k in count:
   var angle := deg_to_rad(90 - (23.5 + 133.0*k/(count-1))*side) if count > 1 else (0.0 if side > 0 else PI)
   var center := Vector2.from_angle(angle)*27
   var shape := PackedVector2Array()
   for p in [Vector2(4,-2),Vector2(4,2),Vector2(-1,2),Vector2(-4,0),Vector2(-1,-2),Vector2(4,-2)]:
    shape.append(center+p.rotated(angle))
   rounds.append(shape)

 func _draw():
  var status := ""
  match state:
   State.RELOAD: status = tr("装填")
   State.HOT_LOCK: status = tr("过热")
   State.BLOCKED: status = "×"
   State.EMPTY: status = "0"
  if not status.is_empty():
   Gauge.track(self,side if paired else 0,26,readiness,tint,3.5,HOT if state == State.EMPTY else Color("3d515a"))
   var size := 11
   var label_width := font.get_string_size(status,HORIZONTAL_ALIGNMENT_LEFT,-1,size).x
   var origin := Vector2(side*(33+label_width*0.5)-label_width*0.5,4)
   draw_string_outline(font,origin,status,HORIZONTAL_ALIGNMENT_LEFT,-1,size,4,INK)
   draw_string(font,origin,status,HORIZONTAL_ALIGNMENT_LEFT,-1,size,tint)
   return
  if heat >= 0:
   Gauge.track(self,side if paired else 0,26,available,tint,3.5)
  elif not rounds.is_empty():
   for k in rounds.size():
    draw_polyline(rounds[k],INK,2.4,true)
    draw_colored_polygon(rounds[k],tint if k < lit else Color("44555f"))
  else:
   Gauge.track(self,side if paired else 0,26,readiness,tint,3.5)

class Reticle extends Node2D:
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

 func _draw() -> void:
  # Outside edges correspond to the weapon cards. Both ready halves join seamlessly.
  const WIDTH := WeaponMeter.BAR_WIDTH
  const HALF := WIDTH / 2
  const Y := 42
  var paired := meters[0].paired
  draw_rect(Rect2(-HALF-1,Y-1,WIDTH+2,5),INK)
  draw_rect(Rect2(-HALF,Y,WIDTH,3),Color("394c56"))
  for i in (2 if paired else 1):
   var meter := meters[i]
   var pixels := meter.bar_pixels
   if pixels <= 0: continue
   var x := HALF-pixels if paired and i == 0 else -HALF
   var shade := Color("dcecf5") if meter.state == WeaponMeter.State.BUSY else meter.tint
   draw_rect(Rect2(x,Y,pixels,3),shade)
  if paired:
   draw_rect(Rect2(-1,Y-2,2,3),INK)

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
  marks.draw_texture_rect(PIN,Rect2(-14,-14,28,28),false,color)

static func draw_tracking(screen):
 if screen.spectating: return
 if show_throws(screen):draw_throws(screen)
 var actor = screen.world.player
 var hud = screen.hud
 var cursor: Vector2 = screen.aim_screen_position()
 if screen.scoped and screen.scope_stop.is_finite():
  var origin: Vector2 = actor.visual.muzzle_position(actor.slot)
  var muzzle: Vector2 = screen.world_to_hud(actor.visual.displayed_muzzle(origin))
  var endpoint: Vector2 = screen.world_to_hud(screen.scope_stop)
  if muzzle.distance_squared_to(endpoint) > 1:
   hud.draw_dashed_line(muzzle,endpoint,Color("ff3b3b"),1.5,8,true)
 var target = screen.lock_target
 if is_instance_valid(target):
  var center: Vector2 = screen.world_to_hud(target.position)
  cursor = screen.reticle.position
  var tint := Art.LOCK_PLAYER if screen.human_lock else Art.LOCK_PRIORITY
  var muzzle: Vector2 = screen.world_to_hud(actor.visual.displayed_muzzle(actor.visual.muzzle_position(actor.slot)))
  var direction := muzzle.direction_to(cursor)
  if muzzle.distance_squared_to(cursor) > 64*64:
   var start := muzzle + direction*12
   var end := cursor - direction*41
   hud.draw_line(start,end,Color("06162285"),3,true)
   hud.draw_dashed_line(start,end,Color(tint,0.85),1.5,7,true)
  if center.distance_squared_to(cursor) > 16:
   hud.draw_dashed_line(center,cursor,Color("7de4d4"),1,5,true)
  for x in [-1,1]:
   for y in [-1,1]:
    var vertices := PackedVector2Array([Vector2(x*24,y*39),Vector2(x*33,y*39),Vector2(x*40,y*32),Vector2(x*40,y*22)])
    for i in range(vertices.size()): vertices[i] += center
    hud.draw_polyline(vertices,tint,2,true)
  var badge := center + Vector2(-54 if center.x > hud.size.x-72 else 54,32 if center.y < 60 else -32)
  hud.draw_circle(badge,13,Color("061622e0"),true,-1,true)
  hud.draw_arc(badge,12,0,TAU,32,tint,1.25,true)
  Art.symbol(hud,screen.lock_symbol(),badge,20,tint)
  hud.draw_string(screen.get_theme_default_font(),center+Vector2(-16,76),"%d u" % int(actor.position.distance_to(target.position)),HORIZONTAL_ALIGNMENT_LEFT,-1,11,tint)

static func refresh(screen):
 var aim: Reticle = screen.reticle
 aim.visible = not screen.spectating
 if screen.spectating: return
 var rings := aim.rings
 var actor = screen.world.player; var w: Dictionary = actor.weapon_data()
 var cursor: Vector2 = screen.aim_screen_position()
 var target = screen.lock_target
 if is_instance_valid(target):
  cursor = screen.clamp_aim_screen(screen.world_to_hud(lead(actor,target)))
 var color := Color.WHITE
 if is_instance_valid(target): color = Art.LOCK_PLAYER if screen.human_lock else Art.LOCK_PRIORITY
 aim.position = cursor
 var sub: int = actor.secondary_slot
 var paired: bool = sub >= 0 and sub != actor.slot and sub < actor.arsenal.plans.size()
 var secondary_weapon: Dictionary = actor.weapon_data(sub) if paired else {}
 paired = paired and not secondary_weapon.get("placeholder",false) and secondary_weapon.get("id","none") != "none"
 var blocked: bool = actor.hp <= 0 or actor.stun_remaining > 0 or actor.guarding or actor.arsenal.action_locked()
 var face: Font = screen.get_theme_default_font()
 for i in 2:
  if i == 1 and not paired:
   rings[i].update_state(0,-1,false)
   if aim.meters[i].visible: aim.meters[i].hide()
   continue
  var slot: int = actor.slot if i == 0 else sub
  var weapon := w if i == 0 else secondary_weapon
  var charging: bool = actor.arsenal.plans[slot].charge > 0
  var progress := 0.0
  if charging:
   var elapsed: float = actor.arsenal.charge if i == 0 else actor.arsenal.secondary_charge
   var channel: int = actor.arsenal.charge_slot if i == 0 else actor.arsenal.secondary_charge_slot
   if channel == slot: progress = clampf(elapsed / float(weapon.chargeSeconds),0,1)
  var meter: WeaponMeter = aim.meters[i]
  if meter.update_state(actor,slot,weapon,paired,blocked,face): aim.queue_redraw()
  if not charging and float(weapon.get("lockSeconds",0)) > 0:
   progress = clampf(actor.arsenal.lock_progress[slot],0,1)
  if meter.state != WeaponMeter.State.READY: progress = 0
  rings[i].update_state(progress,meter.side,charging)
  if i == 0: aim.set_marks(READY_COLOR if rings[i].complete else color,rings[i].complete)
