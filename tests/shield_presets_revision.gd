extends SceneTree
const Store = preload("res://scripts/core/authored_catalog.gd")
const Resources = preload("res://scripts/core/unit_resources.gd")
const Builder = preload("res://scripts/core/loadout_builder.gd")
var failures := 0
func check(ok,detail):
	if not ok:
		failures += 1
		print("FAIL ",detail)

func _initialize(): call_deferred("run")
func run():
	check(load("res://scripts/developer/weapon_fields.gd") != null,"editor")
	var trainer = Store.read("res://data/authored/units/RGM_79T.json").variants[0]
	var count := 0
	for path in Store.files("res://data/library/shields"):
		var shield = Store.read(path)
		check(shield.hp>0 and FileAccess.file_exists(shield.art),shield.id)
		var selected = trainer.duplicate(true)
		selected.loadout.shields[shield.id] = shield
		selected.loadout.default_shield = shield.id
		var shielded = Builder.build(selected,{})
		if shield.get("bindings",[]).is_empty():
			check(shielded.unit.shield.hp == shield.hp and shielded.unit.layers.any(func(l):return l.get("shieldHitbox",{}).size()>0),"mount "+shield.id)
		var patched = shield.duplicate(true)
		patched.hp += 123
		var packed = Resources.pack({"shields":{shield.id:patched},"default_shield":shield.id})
		check(packed.shields[shield.id].get("$resource","")==path and Resources.resolve(packed).shields[shield.id].hp==patched.hp,"override "+shield.id)
		check(Store.read(path).hp==shield.hp,"preset untouched "+shield.id)
		count += 1
	check(count >= 14 and Builder.build(trainer,{}).unit.shield.hp==0,"unshielded trainer with reusable shields")
	print("SHIELD PRESETS ",count," checked, ",failures," failures")
	quit(int(failures>0))
