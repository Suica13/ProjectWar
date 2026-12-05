from pathlib import Path
import re
def edit(path,fn):
 p=Path(path);p.write_text(fn(p.read_text(encoding='utf-8-sig')),encoding='utf-8')
edit('scripts/components/unit_entry.gd',lambda s:s.replace('const SETTLE := 1.4','const SETTLE := 0.0').replace('var t :=','actor.visual.shield_visible = actor.shield_hp > 0\n\tvar t :='))
edit('scripts/combat_actor.gd',lambda s:s.replace('death_age += delta','death_age += delta\n\t\tmotor.brake(delta)').replace('\tvelocity = Vector2.ZERO\n\tarsenal.jobs.clear()', '\tarsenal.jobs.clear()').replace('hp = attributes.hp; energy = attributes.en; shield_hp = attributes.shield','hp = attributes.hp; energy = attributes.en; shield_hp = attributes.shield\n\tvisual.shield_visible = shield_hp > 0'))
edit('scripts/components/unit_motor.gd',lambda s:s.replace('if actor.stun_remaining > 0: target_velocity = Vector2.ZERO','if actor.stun_remaining > 0: target_velocity = Vector2.ZERO; direction = Vector2.ZERO').replace('if actor.arsenal.channeling(): actor.velocity = Vector2.ZERO','if actor.arsenal.channeling(): actor.velocity = actor.velocity.move_toward(Vector2.ZERO, 525 * delta)')+'''
func brake(delta: float) -> void:
 actor.velocity = actor.velocity.move_toward(Vector2.ZERO, 525 * delta)
 actor.move_and_slide()
''')
edit('scripts/session.gd',lambda s:s.replace('and room.get("ready", false) and formation_issues()', 'and formation_issues()'))
edit('scripts/ui/offline_room.gd',lambda s:re.sub(r' \$Actions/Formation.pressed.connect\(func\(\):\n.*?else: Session.room.ready = true; refresh\(\)\)', ' $Actions/Formation.pressed.connect(func(): formation_requested.emit())',s,flags=re.S).replace('"调整编组" if Session.room.ready else "确认编组"','"确认编组"'))
def weapons(s):
 s=s.replace('var actor\n','var actor\nvar reserves: Array = []\nvar empty_notified: Array = []\n')
 s=s.replace('actor.ammo = []; heat_specs = []','actor.ammo = []; heat_specs = []; reserves = []; empty_notified = []')
 s=s.replace('actor.ammo.append(capacity(index))','actor.ammo.append(capacity(index)); reserves.append(capacity(index) * 5); empty_notified.append(false)')
 s=s.replace('return int(weapon(index).get("tuning", {}).get("magazine", 0))','''var w := weapon(index)
	if w.get("type", "") == "melee" or w.get("id", "") == "none": return 0
	return maxi(1, int(w.get("ammoCapacity", w.get("tuning", {}).get("magazine", 0))) if int(w.get("tuning", {}).get("magazine", 0)) > 0 or w.has("ammoCapacity") else 10)''')
 s=s.replace('job.payload.has("mortar") or job.payload.get("volley",{}).has("schedule")','bool(job.payload.get("locksActions", false))')
 s=s.replace('heat_specs.append(weapon(index).get("heat"))','weapon(index)["locksActions"] = bool(weapon(index).get("locksActions", weapon(index).has("mortar")))\n\t\theat_specs.append(null)')
 start=s.index('\tvar energy := float(w.get("reloadEnergy", 0))');end=s.index('\treloads[index] =',start)
 s=s[:start]+'\tif reserves[index] <= 0: return\n'+s[end:]
 s=s.replace('actor.ammo[index] = capacity(index)','var transferred := mini(capacity(index) - int(actor.ammo[index]), int(reserves[index]))\n\t\t\t\tactor.ammo[index] += transferred; reserves[index] -= transferred; empty_notified[index] = false')
 s=s.replace('if melee_active(): combo_buffered = true','if melee_active():\n\t\t\t\tif not primary_held: combo_buffered = true')
 s=s.replace('reload_weapon(index); return false','''if not empty_notified[index]: actor.feedback.emit(actor, "empty", {}); empty_notified[index] = true
		return false''')
 s=re.sub(r'\tif float\(w.get\("energyCost".*?return false\n','',s)
 start=s.index('\tvar heat = payload.get("heat")');end=s.index('\tactor.visual.update_pose',start)
 s=s[:start]+s[end:]
 return s
edit('scripts/components/weapon_controller.gd',weapons)
edit('scripts/components/unit_abilities.gd',lambda s:s.replace(' and actor.energy >= float(spec.get("enCost",0))','').replace('\tactor.energy -= float(spec.get("enCost",0))',''))
edit('scripts/components/blade_trails.gd',lambda s:s.replace('0.28','0.34').replace('Color.WHITE,0.3','Color.WHITE,0.08').replace(')*0.3',')*0.38'))
edit('scripts/deployment_map.gd',lambda s:s.replace('var rect := map_rect()\n\tvar factor', 'var rect := map_rect()\n\tif radar: draw_rect(Rect2(Vector2.ONE, size-Vector2.ONE*2), Color("71a7b7"), false, 2)\n\tvar factor'))
edit('scripts/ui/map_cache.gd',lambda s:s.replace('atlas.render_target_update_mode = SubViewport.UPDATE_ONCE','atlas.render_target_update_mode = SubViewport.UPDATE_ALWAYS'))
