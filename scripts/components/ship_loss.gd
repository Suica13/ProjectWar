extends RefCounted
## BattleUnit_Framework_Ships / LargeUnitDie_1: one secondary every 0.2 s.
const INTERVAL := 0.2
const SECONDARY_SOUND := {"file":"res://assets/sounds/Explosion_Hit_1.ogg","volume":0.25}
var random := RandomNumberGenerator.new()
var wrecks: Array[Dictionary] = []

func small(world, point: Vector2, space: bool) -> void:
	world.asset_effect("Explosion_Space_1" if space else "Explosion_Ground_1",point,random.randf_range(-PI,PI),false,true,{"ship_burst":true})

func ship(world, actor, previous: float) -> void:
	if not world.is_authority: return
	# Advance with the existing death clock, including the first hit at t=0.
	var time := ceili(previous / INTERVAL - 0.00001) * INTERVAL
	while time < minf(actor.death_age,float(actor.model.presentation.get("deathDelay",2))) - 0.00001:
		var offset := Vector2(random.randf_range(-100,100), random.randf_range(-60,60)) * preload("res://scripts/core/ship_scale.gd").rig_factor(actor.model.unit)
		small(world,actor.position + actor.visual.position + offset.rotated(actor.facing),actor.in_space)
		time += INTERVAL

func wreck(world, building: Dictionary) -> void:
	if not world.is_authority: return
	var centers := []
	# Sample only intact portions. This keeps secondary bursts off the empty break.
	var bounds: Rect2 = building.wall
	for i in (9 if building.headquarters else 6):
		var point := bounds.get_center()
		for attempt in 32:
			point = bounds.position + bounds.size * Vector2(random.randf_range(0.08,0.92),random.randf_range(0.08,0.92))
			if not building.has("hulls") or point.is_equal_approx(world.city.building_contact(building,point)): break
		centers.append(world.city.building_contact(building,point))
	small(world,centers.pop_back(),true)
	wrecks.append({"centers":centers,"wait":INTERVAL,"final":world.city.building_contact(building,bounds.get_center())})

func tick(world, delta: float) -> void:
	for i in range(wrecks.size()-1,-1,-1):
		var seq := wrecks[i]
		seq.wait -= delta
		while seq.wait <= 0.00001:
			if seq.centers.is_empty():
				world.asset_effect("Explosion_Space_1",seq.final,0,false,true,{"destruction":2})
				wrecks.remove_at(i)
				break
			small(world,seq.centers.pop_back(),true)
			seq.wait += INTERVAL
