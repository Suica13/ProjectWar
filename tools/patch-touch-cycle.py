from pathlib import Path
r=Path('F:/GodotProject/project-war')
p=r/'scripts/battle_world.gd';s=p.read_text('utf-8').replace('if not actor.is_player and actor.hp <= 0 and actor.respawn_remaining <= 0:', 'if not actor.is_player and ai_formations.has(actor.actor_id) and actor.hp <= 0 and actor.respawn_remaining <= 0:');p.write_text(s,'utf-8')
p=r/'tests/stress_100.gd';s=p.read_text('utf-8').replace('world.player.is_player = false','world.ai_formations[world.player.actor_id] = {"slots": world.ai.make_formation(0, 0), "ready": [0.0, 0.0, 0.0, 0.0], "active": 0}\n\tworld.player.is_player = false');p.write_text(s,'utf-8')
p=r/'scenes/battle/pages/battle_hud.tscn';s=p.read_text('utf-8')+'''
[node name="CycleSecondary" type="Button" parent="Abilities"]
layout_mode = 2
custom_minimum_size = Vector2(100, 40)
text = "切副武器 [Tab]"
''';p.write_text(s,'utf-8')
p=r/'scripts/battle_screen.gd';s=p.read_text('utf-8').replace('hud.get_node("Abilities/Lock").pressed.connect(_toggle_lock)','hud.get_node("Abilities/Lock").pressed.connect(_toggle_lock)\n\thud.get_node("Abilities/CycleSecondary").pressed.connect(func(): world.player.arsenal.cycle_secondary())')
s=s.replace('hud.get_node("Abilities").visible = not deploying','hud.get_node("Abilities/CycleSecondary").visible = player.model.secondary_slots.size() > 1\n\thud.get_node("Abilities").visible = not deploying');p.write_text(s,'utf-8')