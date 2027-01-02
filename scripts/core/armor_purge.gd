extends RefCounted

# The Magella Top is a conversion-only aircraft. The original MOD uses the
# tank's actual turret sprite and cannon, leaving the hull and Vulcans behind.
static func tank_top(base: Dictionary) -> Dictionary:
	var top := base.duplicate(true)
	var unit: Dictionary = top.unit
	unit.id = "MTank_Top"
	unit.name = "马哲兰坦克［炮塔脱离］"
	unit.layers = unit.layers.filter(func(layer): return layer.name == "Body_Turret")
	unit.abilities = []
	unit.vehicleController = {"type":"aircraft","flightHeight":20.0,"inertia":0.25,"turrets":[]}
	unit.presentation = {"movement":"aircraft"}
	unit.mobility.merge({"moveSpeed":50,"boostSpeed":100,"moveRotateSpeed":75,"boostRotateSpeed":75},true)
	unit.stats.adaptability.air = 100
	# MTank_Top.ini maxHp 3000, with the standard 0079 durability conversion.
	unit.stats.hp = 14500
	unit.boostCapacity = 100
	preload("res://scripts/core/unit_balance.gd").reset_boost_recovery(unit)
	top.weapons = [top.weapons[top.main_slots[0]]]
	top.main_slots = [0]
	top.secondary_slots = []
	return top

# Match equipped slots one to one. Prioritize stable ids across the entire
# kit before falling back to the weapon name in the source data.
static func match_slots(before: Dictionary, after: Dictionary, aliases: Dictionary) -> Dictionary:
	var remaining: Array = before.main_slots + before.secondary_slots
	var matched := {}
	for exact in [true,false]:
		for dest in after.main_slots + after.secondary_slots:
			if matched.has(dest): continue
			var weapon: Dictionary = after.weapons[dest]
			for source in remaining:
				var old: Dictionary = before.weapons[source]
				if exact:
					if old.id != aliases.get(weapon.id,weapon.id): continue
				elif str(old.get("name","")).is_empty() or old.name != weapon.get("name",""):
					continue
				matched[dest] = source
				remaining.erase(source)
				break
	return matched
