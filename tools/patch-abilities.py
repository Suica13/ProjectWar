from pathlib import Path
p=Path('scripts/combat_actor.gd');s=p.read_text(encoding='utf-8').replace('var health\n','var health\nvar abilities\nvar order_system := false\nvar order_flight := false\nvar order_transform := false\n')
s=s.replace('\tconfigure(config)','\tabilities = load("res://scripts/components/unit_abilities.gd").new(); abilities.name = "Abilities"; abilities.actor = self; add_child(abilities)\n\tconfigure(config)',1)
s=s.replace('\tarsenal.reset()','\tarsenal.reset()\n\tabilities.reset()',1).replace('\tmotor.step(delta)','\tabilities.step(delta)\n\tif hp <= 0: return\n\tmotor.step(delta)',1)
s+='''
func change_form(value: bool) -> void:
	var saved_ammo := {}
	for index in range(weapon_ids.size()): saved_ammo[weapon_ids[index]] = ammo[index]
	config["transformed"] = value
	model = Session.model(config)
	weapon_ids = model.weapons.map(func(item): return item.id)
	var mains: Array = model.main_slots
	slot = int(mains[1] if mains.size() > 1 else mains[0]) if not mains.is_empty() else 0
	secondary_slot = int(model.secondary_slots[0]) if not model.secondary_slots.is_empty() else -1
	arsenal.reset()
	for index in range(weapon_ids.size()): ammo[index] = mini(capacity(index), int(saved_ammo.get(weapon_ids[index], capacity(index))))
	visual.model = model; visual.weapon_slot = slot; visual.build_model()
'''
p.write_text(s,encoding='utf-8')
p=Path('scripts/battle_world.gd');s=p.read_text(encoding='utf-8').replace('\tactor.order_guard = command.get', '\tactor.order_system = command.get("system", false) == true\n\tactor.order_flight = command.get("flight", false) == true\n\tactor.order_transform = command.get("transform", false) == true\n\tactor.order_guard = command.get')
s=s.replace('\tvar key := event','''	if event == "ability":
		GameAudio.play_at(details.get("sound"), actor.position, player.position)
		asset_effect(str(details.get("effect", "")), actor.position)
	elif event == "selfDestruct":
		for target in spatial.nearby(actor.position, float(details.get("radius", 150))):
			if target.team != actor.team: target.apply_weapon_hit({"damageComponents": {"shell": details.get("shellDamage", 6000)}, "nativePayload": {"DpDamage": details.get("dp", 500)}}, actor.position, actor)
	var key := event''')
s=s.replace('\tkills += 1','\tkills += 1\n\tGameAudio.play_at(Catalog.audio.get("death"), actor.position, player.position)\n\tif _attacker == player: GameAudio.play_at(Catalog.audio.get("kill"), player.position, player.position)')
p.write_text(s,encoding='utf-8')
p=Path('scripts/components/unit_motor.gd');s=p.read_text(encoding='utf-8').replace('\tif actor.burn_remaining > 0 and rate < 0:', '\tif rate > 0 and not actor.abilities.active.is_empty(): rate *= float(actor.abilities.active.get("boostConsumptionMultiplier", 1))\n\tif actor.burn_remaining > 0 and rate < 0:')
s=s.replace('if boost_age < 0.5: speed *= 1.5','if boost_age < 0.5: speed *= 1.65 if actor.abilities.has_passive("forced_injection") else 1.5')
s=s.replace('\tvar target_velocity := direction * speed','\tspeed *= actor.abilities.speed_multiplier()\n\tif actor.abilities.transformed and actor.abilities.find_type(["transform"]).get("deploymentMode", false): speed = 0\n\tvar target_velocity := direction * speed')
s=s.replace('\tactor.move_and_slide()','\tif actor.abilities.evasion > 0: actor.velocity = actor.abilities.evade_direction * 600\n\tactor.move_and_slide()')
p.write_text(s,encoding='utf-8')
p=Path('scripts/components/unit_health.gd');s=p.read_text(encoding='utf-8').replace('\t\tvar value :=','\t\tif attacker != null: attack += attacker.abilities.attack_bonus("melee" if group == "melee" else "shooting")\n\t\tvar value :=')
s=s.replace('\t\tactor.dp +=', '\t\tif actor.boosting and actor.abilities.has_passive("assault_armor"): dp_damage *= 0.75\n\t\tif actor.arsenal.melee_active() and actor.abilities.has_passive("melee_combo_control"): dp_damage *= 0.75\n\t\tactor.dp +=')
p.write_text(s,encoding='utf-8')
p=Path('scripts/battle_screen.gd');s=p.read_text(encoding='utf-8').replace('"secondary": secondary_input or Input.is_physical_key_pressed(KEY_Q)}','"secondary": secondary_input or Input.is_physical_key_pressed(KEY_Q),\n\t\t"system": Input.is_physical_key_pressed(KEY_F), "flight": Input.is_physical_key_pressed(KEY_G), "transform": Input.is_physical_key_pressed(KEY_T)}')
s=s.replace('KEY_T:\n\t\t\t\ttouch_mode','KEY_F9:\n\t\t\t\ttouch_mode').replace('T 显示触屏操作','F 系统 · G 飞行 · T 变形 · F9 触屏操作')
s=s.replace('if Session.settings.performanceStats:', '''if not player.abilities.active.is_empty(): status.text += "  %s %.1fs" % [player.abilities.active.name, player.abilities.remaining]
	if player.abilities.charge > 0: status.text += "  系统启动 %d%%" % int(player.abilities.charge * 100)
	if Session.settings.performanceStats:''')
p.write_text(s,encoding='utf-8')
p=Path('scripts/components/battle_ai.gd');s=p.read_text(encoding='utf-8').replace('"reload": actor.capacity(selected)', '"system": target != null and actor.hp < actor.attributes.hp * 0.65,\n\t\t"reload": actor.capacity(selected)');p.write_text(s,encoding='utf-8')