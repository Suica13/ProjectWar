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
static func draw(screen):
 var actor = screen.world.player; var hud = screen.hud; var w: Dictionary = actor.weapon_data()
 var cursor: Vector2 = screen.get_viewport().get_mouse_position() if not screen.touch_mode else screen.size / 2
 var target = screen.lock_target
 if is_instance_valid(target):
  var center: Vector2 = screen.world.get_global_transform_with_canvas() * target.position * screen.view_shrink
  cursor = screen.world.get_global_transform_with_canvas() * lead(actor, target) * screen.view_shrink
  for x in [-1,1]:
   for y in [-1,1]:
    var vertices := PackedVector2Array([Vector2(x*24,y*39),Vector2(x*33,y*39),Vector2(x*40,y*32),Vector2(x*40,y*22)])
    for i in range(vertices.size()): vertices[i] += center
    hud.draw_polyline(vertices,Color("ffb77c"),2,true)
  hud.draw_string(screen.get_theme_default_font(),center+Vector2(-16,76),"%d u" % int(actor.position.distance_to(target.position)),HORIZONTAL_ALIGNMENT_LEFT,-1,11,Color("ffb77c"))
  hud.draw_dashed_line(center,cursor,Color("7de4d4"),1,5,true)
 var color := Color("ffb77c") if is_instance_valid(target) else Color("9bd3d2")
 var full: bool = actor.arsenal.charge_slot >= 0 and actor.arsenal.charge >= float(w.get("chargeSeconds", 1))
 if full: color = Color("ff6262")
 hud.draw_line(cursor-Vector2(11,0),cursor+Vector2(11,0),color,1.5,true)
 hud.draw_line(cursor-Vector2(0,11),cursor+Vector2(0,11),color,1.5,true)
 for side in [-1,1]:
  var p := cursor + Vector2(side*40,-22.5)
  hud.draw_polyline(PackedVector2Array([p+Vector2(-side*14,0),p,p+Vector2(0,45),p+Vector2(-side*14,45)]),color,3 if full else 1.5,true)
 for slot in [actor.slot,actor.secondary_slot]:
  if slot < 0: continue
  var weapon: Dictionary = actor.weapon_data(slot)
  if not weapon.has("chargeSeconds") and not weapon.has("lockSeconds"): continue
  var secondary: bool = slot == actor.secondary_slot
  var progress: float = clampf((actor.arsenal.secondary_charge if secondary else actor.arsenal.charge) / maxf(0.01,float(weapon.get("chargeSeconds",1))),0,1) if weapon.has("chargeSeconds") else actor.arsenal.lock_progress[slot]
  var radius := (110 - 65*progress) * (0.8 if secondary else 1.0)
  var empty: bool = actor.capacity(slot) > 0 and actor.ammo[slot] <= 0
  var tint := Color.WHITE if empty else Color("ff6262") if progress >= 1 else Color("f6d463") if is_instance_valid(actor.arsenal.lock_targets[slot]) else Color("76e5a1")
  if progress >= 1 and not empty: hud.draw_arc(cursor,radius,0,TAU,96,tint,3,true)
  else:
   for segment in range(24):
    var angle: float = screen.world.elapsed * 0.6 + TAU*segment/24
    hud.draw_arc(cursor,radius,angle,angle+TAU/40,5,tint,2,true)
 var readiness: float = 1 - minf(1,actor.cooldown / maxf(0.01,float(w.get("tuning",{}).get("interval",1))))
 if actor.stun_remaining > 0 or actor.arsenal.action_locked(): readiness = 0
 if actor.reload_remaining > 0: readiness = 1-actor.reload_remaining/maxf(0.01,float(w.tuning.get("reload",1)))
 hud.draw_rect(Rect2(cursor+Vector2(-40,36),Vector2(80,6)),Color("0a1829"))
 hud.draw_rect(Rect2(cursor+Vector2(-40,36),Vector2(80*readiness,6)),Color("83eee3"))
 if readiness >= 1: hud.draw_string(screen.get_theme_default_font(),cursor+Vector2(-12,56),"就绪",HORIZONTAL_ALIGNMENT_LEFT,-1,11,Color("a4f6ed"))
