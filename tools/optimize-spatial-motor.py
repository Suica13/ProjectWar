from pathlib import Path
r=Path('F:/GodotProject/project-war')
p=r/'scripts/spatial_index.gd';s=p.read_text('utf-8').replace('var cells: Dictionary = {}','var cells: Dictionary = {}\nvar living: Array = []')
s=s.replace('\tcells.clear()','\tcells.clear(); living.clear()',1).replace('\t\tvar key :=','\t\tliving.append(actor)\n\t\tvar key :=',1)
s=s.replace('\tvar radius_squared := radius * radius','''	var radius_squared := radius * radius
	# Wide awareness queries cross more empty cells than there are actors.
	if (last.x - first.x + 1) * (last.y - first.y + 1) > living.size():
		for actor in living:
			if point.distance_squared_to(actor.position) <= radius_squared: result.append(actor)
		return result''')
p.write_text(s,'utf-8')
p=r/'scripts/components/unit_motor.gd';s=p.read_text('utf-8').replace('var actor\n','''var actor
var unit: Dictionary = {}
var mobility: Dictionary = {}
var duel: Dictionary = {}
var vehicle: Dictionary = {}
var speeds := PackedFloat32Array()
var turns := PackedFloat32Array()
var bounds := Vector2.ZERO
func configure(model: Dictionary) -> void:
	unit = model.unit; mobility = unit.get("mobility", {}); duel = unit.get("duel", {}); vehicle = unit.get("vehicleController", {})
	speeds.clear(); turns.clear(); bounds = Vector2(Session.city.width - 32, Session.city.height - 32)
	for prefix in ["move", "boost"]:
		turns.append(deg_to_rad(float(mobility.get(prefix + "RotateSpeed", 110)) + float(unit.get("equipmentTurnSpeedPenalty", 0))))
		for shielded in [false, true]:
			var base := float(mobility.get(prefix + "Speed", 1.0))
			var shield: Dictionary = mobility.get("shield", {})
			if shielded: base = base * float(shield.get("shield" + prefix.capitalize() + "SpeedPerBuff", 1)) + float(shield.get("shield" + prefix.capitalize() + "SpeedFixedBuff", 0))
			for bearing in ["Front", "Side", "Back"]:
				var speed := base * float(mobility.get("worldScale", 240)) * float(mobility.get(prefix + bearing + "SpeedModifier", 1))
				if prefix == "boost": speed = maxf(0, speed + float(unit.get("equipmentBoostSpeedPenalty", 0)))
				speeds.append(speed)
''')
s=s.replace('''	var unit: Dictionary = actor.model.unit
	var mobility: Dictionary = unit.get("mobility", {})
	var duel: Dictionary = unit.get("duel", {})
	var vehicle: Dictionary = unit.get("vehicleController", {})
''','\tif unit.is_empty(): configure(actor.model)\n',1)
s=s.replace('var prefix := "boost" if actor.boosting else "move"\n\tvar turn := float(mobility.get(prefix + "RotateSpeed", 110)) + float(unit.get("equipmentTurnSpeedPenalty", 0))','var turn := turns[1 if actor.boosting else 0]')
s=s.replace('deg_to_rad(turn) * delta','turn * delta')
a=s.index('\tvar bearing :=');b=s.index('\tspeed *= actor.abilities.speed_multiplier()',a)
s=s[:a]+'''	var bearing := 0 if absf(relative) < PI / 4 else (2 if absf(relative) > PI * 0.75 else 1)
	var speed := float(speeds[(6 if actor.boosting else 0) + (3 if actor.shield_hp > 0 else 0) + bearing])
	if actor.guarding and not actor.boosting: speed *= 0.65
	if actor.boosting and boost_age < 0.5: speed *= 1.65 if actor.abilities.has_passive("forced_injection") else 1.5
'''+s[b:]
s=s.replace('Vector2(Session.city.width - 32, Session.city.height - 32)', 'bounds',1) if False else s
s=s.replace('actor.position.clamp(Vector2(32, 32), Vector2(Session.city.width - 32, Session.city.height - 32))','actor.position.clamp(Vector2(32, 32), bounds)')
p.write_text(s,'utf-8')
p=r/'scripts/combat_actor.gd';s=p.read_text('utf-8').replace('attributes = Session.stats(config)','attributes = Session.stats(config)\n\tmotor.configure(model)',1).replace('model = Session.model(config)\n\tweapon_ids', 'model = Session.model(config)\n\tmotor.configure(model)\n\tweapon_ids');p.write_text(s,'utf-8')