from pathlib import Path
p=Path('F:/GodotProject/project-war/scripts/battle_screen.gd');s=p.read_text('utf-8').replace('var artillery_slot := -1','var artillery_slot := -1\nvar pending_artillery: Dictionary = {}',1).replace('var mortar_slot :=','var mortar_slot: int =',1)
s=s.replace('\tvar mortar_slot: int =','\tif not pending_artillery.is_empty(): command.merge(pending_artillery, true); pending_artillery = {}\n\tvar mortar_slot: int =',1)
s=s.replace('if mortar_slot >= 0 and world.player.weapon_data(mortar_slot).has("mortar"):', 'if not command.has("artillery_slot") and mortar_slot >= 0 and world.player.weapon_data(mortar_slot).has("mortar"):')
s=s.replace('world.submit_command(world.player.actor_id, {"target": point, "artillery_slot": artillery_slot, "move": Vector2.ZERO})','pending_artillery = {"target": point, "artillery_slot": artillery_slot, "move": Vector2.ZERO, "fire": false, "secondary": false}')
p.write_text(s,'utf-8')