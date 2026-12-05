from pathlib import Path
p=Path('scripts/components/unit_abilities.gd');s=p.read_text('utf-8-sig');s=s.replace('var remaining := 0.0','''var age := 0.0
var charging_id := ""
var detonation_remaining := -1.0
var detonation: Dictionary = {}
var remaining := 0.0''');s=s.replace('active = {}; remaining = 0;', 'active = {}; age = 0; charging_id = ""; detonation_remaining = -1; detonation = {}; remaining = 0;');a=s.index('\tif not active.is_empty():',s.index('func step'));b=s.index('\tvar flight :=',a);s=s[:a]+'''	update_system(delta)
	if actor.hp <= 0: return
	if actor.stun_remaining > 0: charge = 0; flying = false; return
	if actor.arsenal.action_locked(): charge = 0; return
'''+s[b:];s += '''
func system_spec(boost_only: bool = false) -> Dictionary:
	if boost_only: return find_type(["fullboost", "overboost"])
	for spec in actor.model.unit.get("abilities", []):
		if spec.type in ["overdrive", "overboost", "fullboost"]: return spec
	return {}
func can_start(spec: Dictionary) -> bool:
	return not spec.is_empty() and actor.hp > actor.attributes.hp*float(spec.get("minHp",0)) and active.is_empty() and cooldown <= 0 and actor.stun_remaining <= 0 and actor.entry_remaining <= 0 and not actor.arsenal.action_locked() and not actor.arsenal.attacking() and actor.energy >= float(spec.get("enCost",0))
func update_system(delta: float, input_allowed: bool = true) -> void:
	if actor.hp <= 0: cancel_on_death(); return
	if detonation_remaining >= 0:
		detonation_remaining = maxf(0,detonation_remaining-delta)
		if detonation_remaining == 0:
			var payload := detonation.duplicate(true)
			detonation_remaining = -1; detonation.clear()
			actor.invulnerable = 0
			actor.feedback.emit(actor,"selfDestruct",payload)
			actor.die(actor); return
	if not active.is_empty():
		age += delta; remaining = maxf(0,remaining-delta)
		var drain := float(active.get("hpDrain",0))
		if drain > 0:
			actor.hp = maxf(0 if active.type == "overboost" else actor.attributes.hp*float(active.get("stopHp",0.1)),actor.hp-actor.attributes.hp*drain*delta)
			if actor.hp <= 0: actor.die(null); return
		if remaining <= 0 or active.type == "overdrive" and actor.hp <= actor.attributes.hp*0.1: finish_system()
	var holding: bool = actor.order_system or actor.order_boost_system
	if not holding: charge = 0; held = false; charging_id = ""; return
	var spec := system_spec(actor.order_boost_system)
	if not input_allowed or held or not can_start(spec): charge = 0; charging_id = ""; return
	if charging_id != str(spec.id): charge = 0; charging_id = str(spec.id)
	charge = minf(1,charge+delta)
	if charge < 1-0.000001: return
	active = spec; age = 0; remaining = float(spec.get("duration",60)); cooldown = remaining+float(spec.get("cooldown",30))
	actor.energy -= float(spec.get("enCost",0))
	if float(spec.get("heal",0)) > 0: actor.hp = minf(actor.attributes.hp,actor.hp+actor.attributes.hp*float(spec.heal))
	if spec.type in ["overboost","fullboost"]: actor.boost_heat = 0; actor.boost_exhausted = false
	if spec.has("selfDestruct"):
		detonation_remaining = remaining; detonation = spec.selfDestruct.duplicate(true)
	actor.arsenal.charge = 0; actor.arsenal.charge_slot = -1; actor.arsenal.secondary_charge = 0; actor.arsenal.secondary_charge_slot = -1
	actor.guarding = false; held = true; charge = 0; charging_id = ""
	if spec.has("form"): _system_visual(spec)
	actor.feedback.emit(actor,"systemStart",spec)
func finish_system() -> void:
	var expired := active
	active = {}; remaining = 0; charge = 0; charging_id = ""
	if expired.has("form"): _system_visual({})
	if expired.get("type","") == "overdrive":
		actor.velocity = Vector2.ZERO; actor.boosting = false; actor.guarding = false
		actor.arsenal.jobs.clear(); actor.arsenal.combo = -1; actor.arsenal.charge = 0; actor.arsenal.charge_slot = -1
		actor.arsenal.secondary_charge = 0; actor.arsenal.secondary_charge_slot = -1; actor.arsenal.switch_remaining = 0
		actor.arsenal.reloads.fill(0); actor.reload_remaining = 0
		actor.visual.attack_clip = ""
		if not actor.health.knocked_down:
			actor.stun_remaining = maxf(actor.stun_remaining,1); actor.visual.state_clip = "Common_Stun"
		actor.feedback.emit(actor,"stun",{})
	actor.feedback.emit(actor,"systemEnd",expired)
func cancel_on_death() -> void:
	var restore_form := active.has("form")
	active = {}; remaining = 0; charge = 0; charging_id = ""; detonation_remaining = -1; detonation.clear(); flying = false
	if restore_form: _system_visual({})
''';p.write_text(s,'utf-8')
p=Path('scripts/combat_actor.gd');s=p.read_text('utf-8-sig').replace('var order_system := false','var order_system := false\nvar order_boost_system := false').replace('UnitEnvironment.step(self,delta); return','abilities.cooldown = maxf(0,abilities.cooldown-delta); abilities.update_system(delta,false)\n\t\tUnitEnvironment.step(self,delta); return').replace('\thp = 0\n\tvelocity', '\thp = 0\n\tabilities.cancel_on_death()\n\tvelocity');p.write_text(s,'utf-8')
p=Path('scripts/battle_world.gd');s=p.read_text('utf-8-sig').replace('actor.order_system = false;', 'actor.order_system = false; actor.order_boost_system = false;').replace('\tactor.order_system = command.get("system", false) == true','\tactor.order_system = command.get("system", false) == true\n\tactor.order_boost_system = command.get("boost_system",false) == true').replace('if event == "ability":','if event in ["ability", "systemStart"]:').replace('\t\tasset_effect(str(details.get("effect", "")), actor.position)','\t\tif details.get("type", "") != "overdrive": asset_effect(str(details.get("effect", "")), actor.position)').replace('elif event == "selfDestruct":','elif event == "selfDestruct":\n\t\tasset_effect("Explosion_Hit_1",actor.position)');p.write_text(s,'utf-8')
p=Path('scripts/network/local_battle_transport.gd');s=p.read_text('utf-8-sig').replace('"system", "flight"','"system", "boost_system", "flight"').replace('"reload": actor.arsenal.reloads.duplicate(),','"system": {"id": actor.abilities.active.get("id",""), "age":actor.abilities.age,"remaining":actor.abilities.remaining,"cooldown":actor.abilities.cooldown,"charge":actor.abilities.charge,"detonation":actor.abilities.detonation_remaining},\n\t\t\t"reload": actor.arsenal.reloads.duplicate(),');p.write_text(s,'utf-8')
p=Path('scripts/components/unit_motor.gd');s=p.read_text('utf-8-sig').replace('var unlimited: bool = actor.abilities.active.get("type", "") in ["overboost","fullboost"]','var unlimited: bool = actor.abilities.active.get("type", "") in ["overboost","fullboost"] and not actor.abilities.active.has("selfDestruct")');p.write_text(s,'utf-8')
p=Path('scripts/gm_visual.gd');s=p.read_text('utf-8-sig').replace('\tcurrent_pose = pose\n','''	if actor != null and actor.abilities != null and not actor.abilities.active.is_empty() and not dead and actor.stun_remaining <= 0 and not actor.arsenal.attacking() and not guarding:
		var system_clip: Dictionary = model.animations.get("Common_System_A",{})
		if actor.abilities.age < float(system_clip.get("duration",0)): pose = pose_for("Common_System_A",actor.abilities.age,false)
	current_pose = pose
''',1);p.write_text(s,'utf-8')
