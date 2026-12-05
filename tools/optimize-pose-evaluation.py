from pathlib import Path
r=Path('F:/GodotProject/project-war')
p=r/'scripts/gm_visual.gd';s=p.read_text('utf-8').replace('var sprites: Dictionary = {}','var sprites: Dictionary = {}\nvar layer_specs: Dictionary = {}')
s=s.replace('\tsprites.clear()','\tsprites.clear(); layer_specs.clear()',1).replace('\t\tlayers.append(layer)','\t\tlayers.append(layer); layer_specs[layer.name] = layer',1)
s=s.replace('func update_pose(delta: float) -> void:', 'func update_pose(delta: float, apply_sprites: bool = true) -> void:')
s=s.replace('model.unit.id + ":" + model.kit + ":" + clip_name','model.unit.id + ":" + model.kit + (":transformed:" if actor != null and actor.abilities != null and actor.abilities.transformed else ":base:") + clip_name')
needle='\tfor layer in layers:\n\t\tvar sprite: Sprite2D = sprites[layer.name]\n\t\tsprite.visible = layer_visible(layer)'
s=s.replace(needle, '''	if not apply_sprites: return
	var visible_state := visibility_state()
	var active_weapon: Dictionary = model.weapons[clampi(weapon_slot, 0, model.weapons.size() - 1)]
	for layer in layers:
		var sprite: Sprite2D = sprites[layer.name]
		sprite.visible = layer_visible(layer, visible_state)''',1)
s=s.replace('\t\tvar active_weapon: Dictionary = model.weapons[clampi(weapon_slot, 0, model.weapons.size() - 1)]\n','',1)
a=s.index('\t\tvar base: Dictionary = model.unit.skeleton.get(layer.bone');b=s.index('\nfunc play_attack',a)
block=s[a:b];block='\n'.join(line[1:] if line.startswith('\t') else line for line in block.splitlines()).replace('var p: Dictionary = pose.get','var p: Dictionary = current_pose.get')
s=s[:a]+'\t\tapply_layer_transform(layer, sprite)\n\nfunc apply_layer_transform(layer: Dictionary, sprite: Sprite2D) -> void:\n'+block+'\n'+s[b:]
s=s.replace('if muzzle.has("layer") and sprites.has(muzzle.layer):\n', 'if muzzle.has("layer") and sprites.has(muzzle.layer):\n\t\tapply_layer_transform(layer_specs[muzzle.layer], sprites[muzzle.layer])\n')
a=s.index('\tvar weapon: Dictionary = model.weapons[clampi(weapon_slot',s.index('func layer_visible'));b=s.index('\tif str(layer.name)',a)
varsblock=s[a:b]
s=s[:a]+'\tif vars.is_empty(): vars = visibility_state()\n'+s[b:]
s=s.replace('func layer_visible(layer: Dictionary) -> bool:', 'func layer_visible(layer: Dictionary, vars: Dictionary = {}) -> bool:')
s+='\nfunc visibility_state() -> Dictionary:\n'+varsblock+'\treturn vars\n'
p.write_text(s,'utf-8')
p=r/'scripts/components/weapon_controller.gd';s=p.read_text('utf-8').replace('actor.visual.update_pose(0)','actor.visual.update_pose(0, false)');p.write_text(s,'utf-8')
p=r/'scripts/components/projectile_system.gd';s=p.read_text('utf-8').replace('if actor.shield_hp <= 0: return INF\n\tvar nearest', 'if actor.shield_hp <= 0: return INF\n\tactor.visual.update_pose(0, false)\n\tvar nearest',1).replace('if not sprite.visible: continue\n\t\tvar origin:', 'if not actor.visual.layer_visible(layer): continue\n\t\tactor.visual.apply_layer_transform(layer, sprite)\n\t\tvar origin:',1);p.write_text(s,'utf-8')