extends RefCounted
const Rules = preload("res://scripts/network/unit_paints.gd")
var parts := []
var keys := {}
var shared_layers := {}
var colors := {}
var scopes := {"unit":{}, "weapon":{}}
var group_cache := {}
var maps := {}
var saved := {}
var undo := []
var redo := []
var before = null

func collect(unit: String):
	var by_path := Rules.unit_art(unit)
	var equipment_rows := {}
	for path in by_path:
		var layers: Dictionary = by_path[path]
		if layers.keys().all(func(id): return str(id).to_lower().begins_with("armory_")): continue
		if Rules.colors_for(path).is_empty(): continue
		if layers.size()>1: shared_layers[path] = []
		# Prefer the original short name over generated kit and pose aliases.
		var ids := layers.keys()
		ids.sort_custom(func(a,b): return a.length()<b.length() if a.length()!=b.length() else a<b)
		for id in ids:
			var specific := Rules.part_key(path,id)
			var key: String = path if by_path[path].size()==1 else specific
			keys[specific] = key
			# Keep legacy layer keys for saves, but omit armory templates from editing.
			if layers.size()>1: shared_layers[path].append(specific)
			if str(id).to_lower().begins_with("armory_"): continue
			var bone: String = by_path[path][id].bone
			var equipment := bone.ends_with("_WeaponRoot") or not str(path).simplify_path().begins_with("res://assets/units/")
			if layers[id].has("scope"): equipment = layers[id].scope == "weapon"
			var scope := "weapon" if equipment else "unit"
			scopes[scope][key] = true
			colors[key] = {}
			for hex in Rules.colors_for(path): colors[key][hex] = true
			# Deduplicate aliases within a pose. Stowed art stays independently editable.
			var variant: String = layers[id].variant
			var tokens := str(id).to_lower().split("_")
			var stowed := "notusing" in tokens or "holstered" in tokens or variant=="收纳"
			if stowed and variant.is_empty(): variant = "收纳"
			var file := str(path).simplify_path()
			if stowed: file += "|stowed"
			if bone.begins_with("Turret_"): file += "|" + bone
			if equipment and equipment_rows.has(file):
				equipment_rows[file].members[key] = true
				continue
			var part := {"name":id,"variant":variant,"bone":bone,"path":path,"key":key,"scope":scope,"members":{key:true}}
			parts.append(part)
			if equipment: equipment_rows[file] = part
	parts.sort_custom(func(a,b): return a.scope < b.scope if a.scope != b.scope else str(a.name).naturalnocasecmp_to(b.name)<0)

func decode(unit: String, doc: Dictionary) -> Dictionary:
	var result := Rules.document_maps(unit,doc)
	for path in shared_layers:
		if not result.has(path): continue
		for key in shared_layers[path]:
			if not result.has(key): result[key] = result[path].duplicate()
		result.erase(path)
	return result

func groups(key: String, grouped: bool, similarity: int, scope: String = "") -> Array:
	var cache := [key,grouped,similarity,scope]
	if group_cache.has(cache): return group_cache[cache]
	var unique := {}
	for k in scopes.get(scope,colors):
		if key.is_empty() or key == k: unique.merge(colors[k])
	unique.erase("000000")
	var ordered := unique.keys()
	ordered.sort_custom(func(a,b): return sort_key(Color(a)) < sort_key(Color(b)))
	var result := []
	for hex in ordered:
		var c := Color(hex)
		var found := false
		if grouped:
			for group in result:
				var ref := Color(group[0])
				var neutral := c.s < 0.14 or c.v < 0.07
				if neutral != (ref.s < 0.14 or ref.v < 0.07): continue
				var hue := absf(c.h-ref.h)
				if neutral or (minf(hue,1-hue)*360 <= 3 + similarity*0.33 and absf(c.s-ref.s) <= 0.12+similarity*0.007):
					group.append(hex)
					found = true
					break
		if not found: result.append([hex])
	for group in result:
		group.sort_custom(func(a,b): return Color(a).get_luminance()<Color(b).get_luminance())
	if group_cache.size()>48: group_cache.clear()
	group_cache[cache] = result
	return result

static func sort_key(c: Color) -> float:
	return c.v if c.s < 0.14 or c.v < 0.07 else 2+floorf(fmod(c.h+0.04,1)*24)+c.v*0.9

static func ramp(group: Array, anchor: String, target: Color) -> Dictionary:
	var result := {}
	var mid := Color(anchor).get_luminance()
	var value := target.get_luminance()
	for hex in group:
		var delta := Color(hex).get_luminance()-mid
		var room := value if delta<0 else 1-value
		var span := mid if delta<0 else 1-mid
		var amount := absf(delta)*minf(1,room/maxf(0.001,span))/maxf(0.00001,room)
		var c := target.lerp(Color.BLACK if delta<0 else Color.WHITE,amount)
		result[hex] = c.to_html(false)
	return result

func begin():
	if before == null: before = maps.duplicate(true)

func commit():
	if before != null and before != maps:
		undo.append(before)
		if undo.size()>80: undo.pop_front()
		redo.clear()
	before = null

func step(forward: bool):
	commit()
	var stack := redo if forward else undo
	if stack.is_empty(): return
	(undo if forward else redo).append(maps)
	maps = stack.pop_back()

func edit(targets: Dictionary, replacements: Dictionary):
	for key in targets:
		if replacements.is_empty():
			maps.erase(key)
			continue
		var changes: Dictionary = maps.get(key,{})
		for hex in replacements:
			if hex=="000000" or not colors[key].has(hex): continue
			if replacements[hex] == hex: changes.erase(hex)
			else: changes[hex] = replacements[hex]
		if changes.is_empty(): maps.erase(key)
		else: maps[key] = changes
