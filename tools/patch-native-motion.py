from pathlib import Path
import shutil,hashlib,json
r=Path('F:/GodotProject/project-war')
p=r/'scripts/gm_visual.gd';s=p.read_text('utf-8')
s=s.replace('if boosting:\n\t\tclip = "OnMoving"','''var hover: bool = actor != null and actor.abilities != null and actor.abilities.has_passive("hover_movement")
	if boosting or moving and hover or actor != null and actor.elevation > 2:
		clip = "OnMovingReversing" if actor != null and actor.velocity.dot(Vector2.from_angle(actor.facing)) < -1 and model.animations.has("OnMovingReversing") else "OnMoving"''',1)
s=s.replace('\t\tif moving:\n\t\t\tvar legs', '\t\tif moving and not (actor != null and actor.arsenal != null and actor.arsenal.melee_active()):\n\t\t\tvar legs',1)
s=s.replace('\tcurrent_pose = pose\n\tif actor != null and not actor.turret_angles.is_empty():','''	if actor != null and actor.arsenal != null and not dead and actor.stun_remaining <= 0:
		var native: Dictionary = model.unit.get("godotMotion", {})
		if moving and guarding:
			pose = pose.duplicate()
			var legs := pose_for("OnMoving" if boosting or hover else "OnMovingWalk", clock)
			for bone in ["Pelvis", "LeftFoot", "RightFoot", "LeftLeg", "RightLeg"]: pose[bone] = legs.get(bone, {})
		if moving and (boosting or hover) and absf(actor.velocity.normalized().dot(Vector2.from_angle(actor.facing))) < 0.707:
			var side := "right" if actor.velocity.dot(Vector2.from_angle(actor.facing).orthogonal()) >= 0 else "left"
			if native.has(side): pose = blend_native(pose, native[side], minf(1, actor.motor.boost_age / 0.12), actor.arsenal.attacking() or guarding or actor.reload_remaining > 0)
		if actor.arsenal.reloads[actor.slot] > 0 and native.has("reload"):
			var total := float(actor.weapon_data().tuning.get("reload", 1))
			var frame := clampi(int((1 - actor.arsenal.reloads[actor.slot] / maxf(0.01, total)) * 30), 0, 30)
			pose = blend_native(pose, native.reload[frame], 1, false, true)
		elif actor.arsenal.switch_remaining > 0 and actor.weapon_data().get("switchAnimation", true) and native.has("switch"):
			var total := float(actor.weapon_data().tuning.get("switchTime", 0.2))
			var frame := clampi(int((1 - actor.arsenal.switch_remaining / maxf(0.01, total)) * 30), 0, 30)
			pose = blend_native(pose, native.switch[frame], 1, false, true)
	current_pose = pose
	if actor != null and not actor.turret_angles.is_empty():''',1)
s+='''
func blend_native(base: Dictionary, action: Dictionary, weight: float, lower_only: bool = false, upper_only: bool = false) -> Dictionary:
	var result := base.duplicate()
	var lower := ["Pelvis", "LeftLeg", "RightLeg", "LeftFoot", "RightFoot"]
	for bone in action:
		if not action[bone] is Dictionary or lower_only and not bone in lower or upper_only and bone in lower: continue
		var value := {}
		for key in ["x", "y", "dir", "height"]: value[key] = lerpf(float(base.get(bone, {}).get(key, 0)), float(action[bone].get(key, 0)), weight)
		result[bone] = value
	return result
''';p.write_text(s,'utf-8')
p=r/'scripts/components/unit_motor.gd';s=p.read_text('utf-8').replace('var bounds := Vector2.ZERO','var bounds := Vector2.ZERO\nvar tank := false\nvar hover := false\nvar foot_cycle := 0.95\nvar foot_contacts: Array = [0.25, 0.75]')
s=s.replace('\tspeeds.clear(); turns.clear();', '''	tank = unit.get("presentation", {}).get("movement", "") == "tank" or vehicle.get("type", "") == "tank" or str(unit.id).begins_with("RX_75") or unit.id in ["RMV_1", "RTX_440", "Type61"]
	hover = unit.get("abilities", []).any(func(ability): return ability.id == "hover_movement")
	foot_cycle = 0.6 if tank else float(model.animations.get("OnMovingWalk", {}).get("duration", 0.95))
	foot_contacts = [0.0] if tank else model.audio.get("footstep", {}).get("contacts", [0.25, 0.75])
	speeds.clear(); turns.clear();''',1)
s=s.replace('if actor.visual.moving and not actor.boosting and vehicle.get("type", "") != "aircraft":\n\t\tfoot_clock += delta\n\t\tif foot_clock >= 0.6:\n\t\t\tfoot_clock = 0\n\t\t\tactor.feedback.emit(actor, "footstep", {})','''if actor.visual.moving and not actor.boosting and not hover and actor.elevation <= 1.1 and vehicle.get("type", "") not in ["aircraft", "ship"]:
		var previous_step := foot_clock; foot_clock += delta
		for contact in foot_contacts:
			if floori((foot_clock - float(contact)) / foot_cycle) > floori((previous_step - float(contact)) / foot_cycle): actor.feedback.emit(actor, "footstep", {"tank": tank})''')
s=s.replace('elif previous and not actor.boosting:\n\t\tactor.feedback.emit(actor, "landing", {})','else:\n\t\tfoot_clock = 0\n\t\tif previous and not actor.boosting: actor.feedback.emit(actor, "landing", {})')
p.write_text(s,'utf-8')
p=r/'scripts/battle_world.gd';s=p.read_text('utf-8').replace('key = "zakuFootstep" if "ZEON" in actor.model.unit.tags else "footstep"','key = "tankMovement" if details.get("tank", false) else ("zakuFootstep" if "ZEON" in actor.model.unit.tags else "footstep")');p.write_text(s,'utf-8')
p=r/'scripts/core/game_audio.gd';s=p.read_text('utf-8').replace('actor.hp > 0 and actor.boosting and','actor.hp > 0 and (actor.boosting or actor.motor.hover and actor.velocity.length_squared() > 25) and').replace('linear_to_db(float(sound.get("volume", 0.3)))','linear_to_db(float(sound.get("volume", 0.3)) * 0.35)');p.write_text(s,'utf-8')
asset='sounds/TankFoot_1.ogg';target=r/'assets'/asset;shutil.copyfile(Path('F:/ProjectWar/public/assets')/asset,target)
p=r/'data/import-manifest.json';m=json.loads(p.read_text('utf-8'));m['files']=[f for f in m['files'] if f['file']!=asset]+[{'file':asset,'sha256':hashlib.sha256(target.read_bytes()).hexdigest()}];p.write_text(json.dumps(m,ensure_ascii=False,separators=(',',':')),'utf-8')
p=r/'data/catalog.json';d=json.loads(p.read_text('utf-8'));d['audio']['tankMovement']={'file':'res://assets/'+asset,'volume':0.24};p.write_text(json.dumps(d,ensure_ascii=False,separators=(',',':')),'utf-8')
p=r/'tools/import-catalog.mjs';s=p.read_text('utf-8').replace('const audio=media(data.audio);', "const audio=media(data.audio);audio.tankMovement={file:asset('sounds/TankFoot_1.ogg'),volume:.24};");p.write_text(s,'utf-8')