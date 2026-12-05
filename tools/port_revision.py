from pathlib import Path
root=Path(__file__).resolve().parent.parent
def edit(name, fn):
 p=root/name;p.write_text(fn(p.read_text(encoding='utf-8')),encoding='utf-8')
# Runtime now binds the authored nodes; no duplicate shell is constructed.
def menu(s):
 a=s.index('func _build_shell()');b=s.index('\nfunc show_section',a)
 fields=['nav','content_title','content_hint','breadcrumb','body','sidebar','brand','outer','settings_button','page_content']
 code='func _build_shell() -> void:\n'
 for f in fields:code+='\t'+f+' = find_child("'+''.join(x.title() for x in f.split('_'))+'", true, false)\n'
 code+='\tsettings_button.pressed.connect(func(): show_section("settings"))\n\tfor id in ["lobby", "base", "contact", "catalog"]:\n\t\tvar button = find_child("Primary_" + id, true, false)\n\t\tprimary_buttons[id] = button\n\t\tbutton.pressed.connect(func(): show_section(id))\n'
 return s[:a]+code+s[b:]
edit('scripts/menu.gd',menu)
def importer(s):
 a=s.index('const weapons =');b=s.index('const clips =',a)
 s=s[:a]+'''function asset(value, base='') {
  if(!value) return '';
  const relative=path.posix.normalize(base+value);
  copy(relative); return 'res://assets/'+relative;
}
const effects={};
const needed=new Set(['Boost_Start','Explosion_Ground_1']);
const weapons=data.weapons.slice(0,5).map(original=>{
 const w=structuredClone(original);
 w.damage=w.damagePerShot;
 w.sound=asset(w.sound?.file,'units/RGM_79/');
 w.icon=asset(w.icon);
 if(w.projectile){w.projectile.texture=asset(w.projectile.texture,'units/RGM_79/');if(w.projectile.trail?.texture)w.projectile.trail.texture=asset(w.projectile.trail.texture);}
 for(const id of [w.hitEffect,...(w.muzzleEffects||[]),...(w.meleeEffects||[]).flat()]) if(id)needed.add(id);
 return w;
});
for(const id of needed){
 if(!data.effects[id])throw new Error('Missing effect '+id);
 const e=structuredClone(data.effects[id]);
 e.texture=asset(e.texture,'effects/');
 e.sounds=(e.sounds||[]).map(v=>({...v,file:asset(v.file,'effects/')}));
 effects[id]=e;
}
''' + s[b:]
 return s.replace('{unit, animations:clips, weapons}','{unit, animations:clips, weapons, effects}')
edit('tools/import-assets.mjs',importer)
def session(s):
 s=s.replace('range(3)', 'range(4)').replace('mini(3,','mini(4,').replace('index < 2','true')
 s=s.replace('and formation[0].enabled','and team_count() > 0')
 # Remove invented module bonuses while retaining save compatibility.
 a=s.index('\tif config.module == 1:');b=s.index('\treturn result',a);s=s[:a]+s[b:]
 return s
edit('scripts/session.gd',session)
def pages(s):
 s=s.replace('友军席位（含玩家与编组，其余由 AI 补足）','友军席位（1 位玩家，其余由 AI 补足）')
 s=s.replace('编组按玩家、僚机 1、僚机 2 的顺序入场，受友军席位上限限制。倒下后 5 秒重新出击。','四槽编组是玩家的出击候选；每次只出击一台。击破后回到选机、选点界面。')
 s=s.replace('基础编组：1 台玩家机与最多 2 台僚机。仅包含 RGM-79 吉姆。','出击编组 · 四个候选槽位，每次选择一台出击。当前已移植 RGM-79 吉姆。')
 s=s.replace('range(3)', 'range(4)').replace('["玩家机", "僚机 1", "僚机 2"]','["出击槽 1", "出击槽 2", "出击槽 3", "出击槽 4"]')
 a=s.index('\tselect(parent, "基础调校"');b=s.index('\t_save_label(parent)',a);s=s[:a]+s[b:]
 return s
edit('scripts/menu_pages.gd',pages)
def actor(s):
 s=s.replace('var windup := 0.0','var windup := 0.0\nvar burst_left := 0\nvar burst_timer := 0.0\nvar burst_weapon: Dictionary = {}\nvar fire_held := false')
 s=s.replace('\tif index == 2:\n\t\treturn 60 # The old secondary uses a burst timer; offline build uses a visible magazine.\n','')
 s=s.replace('\tpending = {}\n\tinvulnerable', '\tpending = {}\n\tburst_left = 0\n\tfire_held = false\n\tinvulnerable')
 s=s.replace('\treload_slot = slot','\tvar cost := float(Session.weapon(weapon_ids[slot]).get("reloadEnergy", 0))\n\tif energy < cost:\n\t\treturn\n\tenergy -= cost\n\treload_slot = slot',1)
 s=s.replace('\tif order_fire:\n\t\ttry_fire()', '''\tif burst_left > 0:
		burst_timer -= delta
		if burst_timer <= 0:
			fired.emit(self, shot_origin(burst_weapon.id), Vector2.from_angle(facing), burst_weapon)
			burst_left -= 1
			burst_timer += float(burst_weapon.burst.interval)
	var mode: String = Session.weapon(weapon_ids[slot]).get("fireMode", "auto")
	if order_fire and (mode == "auto" or not fire_held):
		try_fire()
	fire_held = order_fire''')
 s=s.replace('or not pending.is_empty() or reload_slot', 'or burst_left > 0 or not pending.is_empty() or reload_slot')
 s=s.replace('\t\t\tfired.emit(self, shot_origin(shot.id), Vector2.from_angle(facing), shot)', '''\t\t\tfired.emit(self, shot_origin(shot.id), Vector2.from_angle(facing), shot)
			burst_weapon = shot
			burst_left = maxi(0, int(shot.get("burst", {}).get("count", 1)) - 1)
			burst_timer = float(shot.get("burst", {}).get("interval", 0))''')
 s=s.replace('\t\trespawn_remaining = 5.0','\t\tburst_left = 0\n\t\trespawn_remaining = 10.0')
 s=s.replace('\tvisual.play_attack("Common_Melee_A" if slot == 1 else "Common_Shoot_A")','\tvar clip = weapon_data.get("clip")\n\tif clip is String and not clip.is_empty():\n\t\tvisual.play_attack(clip)')
 return s
edit('scripts/combat_actor.gd',actor)
def world(s):
 s=s.replace('"module": index % 3','"module": 0').replace('if team == 0:\n\t\t\t\tvar squad','if actor.is_player:\n\t\t\t\tvar squad')
 s=s.replace('if actor.hp <= 0 and actor.respawn_remaining <= 0:', 'if not actor.is_player and actor.hp <= 0 and actor.respawn_remaining <= 0:')
 # AI retriggers semi-auto at the same control boundary as player inputs.
 s=s.replace('"fire": fire,','"fire": fire and not actor.fire_held,')
 s=s.replace('"damage": float(weapon_data.damage), "id": weapon_data.id}', '"damage": float(weapon_data.damage), "id": weapon_data.id, "age": 0.0}')
 s=s.replace('\t\tprojectiles.append(projectile)','\t\tprojectiles.append(projectile)\n\t\tfor id in weapon_data.get("muzzleEffects", []):\n\t\t\tasset_effect(id, origin, direction.angle())')
 s=s.replace('\t\t_effect(actor.position + direction * 90, Color("ff88db"), 100)','\t\tasset_effect("Cqb_Fire_1_Pink_R", actor.position + direction * 90, direction.angle())')
 s=s.replace('\t\t\t\tvictim.take_damage(float(weapon_data.damage)', '\t\t\t\tasset_effect(weapon_data.hitEffect, victim.position)\n\t\t\t\tvictim.take_damage(float(weapon_data.damage)')
 s=s.replace('\t\tvar start: Vector2 = p.position','\t\tp.age += delta\n\t\tvar weapon: Dictionary = Session.weapon(p.id)\n\t\tif p.age >= float(weapon.tuning.get("lifetime", 10)):\n\t\t\tp.remaining = 0\n\t\tvar start: Vector2 = p.position')
 s=s.replace('spatial.nearby(p.position, 130)', 'spatial.nearby(p.position, float(weapon.get("parameters", {}).get("explosionRadius", 155)))').replace('other.take_damage(p.damage * 0.5,', 'other.take_damage(float(weapon.get("explosionDamage", 2000)),')
 s=s.replace('\t\t\t_effect(p.position, Color("ff8acb") if beam else Color("ffc071"), 55 if p.id == "EF_HypeBazooka" else 18)', '\t\t\tasset_effect(weapon.hitEffect, p.position, p.direction.angle())')
 s=s.replace('\t_effect(actor.position, Color("ffac55"), 90)', '\tasset_effect("Explosion_Ground_1", actor.position)')
 s=s.replace('var kills := 0','var kills := 0\nvar textures: Dictionary = {}')
 a=s.index('func _draw()')
 s=s[:a]+'''func texture(path: String) -> Texture2D:
	if not textures.has(path):
		textures[path] = load(path)
	return textures[path]

func asset_effect(id: String, point: Vector2, angle: float = 0.0) -> void:
	if not Session.gm.effects.has(id) or effects.size() >= 256:
		return
	var data: Dictionary = Session.gm.effects[id]
	effects.append({"asset": id, "position": point, "angle": angle, "life": float(data.duration)})
	if audio_enabled and not data.sounds.is_empty() and player.position.distance_squared_to(point) < 1600000:
		var sound = audio_pool[audio_cursor % audio_pool.size()]
		audio_cursor += 1
		sound.position = point
		sound.stream = load(data.sounds[0].file)
		sound.play()

func _draw() -> void:
	for p in projectiles:
		var data: Dictionary = Session.weapon(p.id).projectile
		var tex := texture(data.texture)
		var dimensions := tex.get_size() * float(data.get("scale", 1)) * 2.6
		draw_set_transform(p.position, p.direction.angle() + PI / 2)
		draw_texture_rect(tex, Rect2(-dimensions / 2, dimensions), false)
	for effect in effects:
		if not effect.has("asset"):
			continue
		var data: Dictionary = Session.gm.effects[effect.asset]
		var tex := texture(data.texture)
		var age: float = float(data.duration) - effect.life
		var frame := mini(int(data.endFrame), int(data.startFrame) + int(age * float(data.fps)))
		var cell := Vector2(tex.get_width() / int(data.frames), tex.get_height())
		var dimensions := cell * lerpf(float(data.scaleFrom), float(data.scaleTo), age / float(data.duration)) * 2.6
		draw_set_transform(effect.position, effect.angle + deg_to_rad(float(data.get("rotation", 0))))
		draw_texture_rect_region(tex, Rect2(-dimensions / 2, dimensions), Rect2(Vector2(frame * cell.x, 0), cell), Color(1, 1, 1, float(data.alpha)))
	draw_set_transform(Vector2.ZERO)
'''
 return s
edit('scripts/battle_world.gd',world)