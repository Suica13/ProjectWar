from pathlib import Path
p=Path('scripts/components/battle_ai.gd');s=p.read_text('utf-8-sig');s=s.replace('\tworld.submit_command(actor.actor_id,', '''	var system: Dictionary = actor.abilities.system_spec()
	var wants_system: bool = target != null and actor.hp < actor.attributes.hp*0.65 and actor.abilities.cooldown <= 0 and actor.abilities.active.is_empty() and not system.is_empty() and actor.hp > actor.attributes.hp*float(system.get("minHp",0)) and actor.energy >= float(system.get("enCost",0))
	if wants_system: fire = false; secondary = false; guard = false
	world.submit_command(actor.actor_id,''',1).replace('"system": target != null and actor.hp < actor.attributes.hp * 0.65,','"system": wants_system,');p.write_text(s,'utf-8')
p=Path('scenes/battle/pages/battle_hud.tscn');s=p.read_text('utf-8-sig').replace('[node name="Abilities" type="HBoxContainer" parent="."]\noffset_left = 20.0\noffset_top = 94.0\noffset_right = 400.0\noffset_bottom = 134.0','[node name="Abilities" type="HBoxContainer" parent="."]\noffset_left = 20.0\noffset_top = 212.0\noffset_right = 400.0\noffset_bottom = 252.0');p.write_text(s,'utf-8')
p=Path('tests/system_revision.gd');s=p.read_text('utf-8-sig').replace(' screen.queue_free();', ''' a.configure(session.default_config("RX_79_BD_1"));a.hp=a.attributes.hp*0.5;a.order_system=false;a.order_boost_system=false;a.order_boost=false;enemy.restore();a.position=Vector2(1900,3400);enemy.position=Vector2(2700,3400);world.spatial.rebuild(world.actors);world.ai.memory.clear()
 for i in range(70):
  world.ai.think(a);world._apply_command(a,world.commands[a.actor_id]);a.abilities.step(1.0/60);a.arsenal.step(1.0/60)
 check(a.abilities.active.get("id","")=="EXAM","AI reserves uninterrupted hold window and activates EXAM")
 check(screen.hud.get_node("Abilities").position.y>=200,"skill buttons sit below minimap")
 screen.queue_free();''');p.write_text(s,'utf-8')
p=Path('tools/verify.ps1');s=p.read_text('utf-8-sig').replace("'environment_revision',","'environment_revision', 'system_revision',");p.write_text(s,'utf-8')
