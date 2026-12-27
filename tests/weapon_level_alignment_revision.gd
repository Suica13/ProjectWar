extends SceneTree

const Store = preload("res://scripts/core/authored_catalog.gd")
const Library = "res://data/library/weapons"
var failures := 0
var kits := 0
var templates := 0
var rifle_users := {}

func _initialize():
	call_deferred("run")

func check(ok: bool, label: String):
	if not ok:
		failures += 1
		push_error(label)

func check_form(form: Dictionary, label: String):
	var guns: Array = form.weapons
	for slot in form.main_slots + form.secondary_slots:
		check(int(slot) >= 0 and int(slot) < guns.size(), label + " invalid slot")
	for entry in form.get("loadout", {}).get("library", {}).values():
		var index := int(entry.get("index", -1))
		check(index >= 0 and index < guns.size(), label + " unbound equipment")
	for gun in guns:
		var id := str(gun.get("id", ""))
		check(not "_Lv2" in id and int(gun.get("level", 1)) == 1, label + " " + id)
		check(not gun.get("availability", {}).has("mergedInto"), label + " redundant channel " + id)
		if id == "EF_RGM_79DO_BR":
			check(gun.get("simultaneousMounts", false) and gun.muzzle.mounts.size() == 2, label + " paired muzzles")
		if id == "EF_GroundTypeBeamRifle":
			rifle_users[label.get_slice("/", 0)] = true
	if form.has("transformed"):
		check_form(form.transformed, label + " transformed")

func run():
	for folder in DirAccess.get_directories_at(Library):
		var path := Library.path_join(folder).path_join("weapon.json")
		if not FileAccess.file_exists(path): continue
		var gun = Store.read(path)
		check(not "_Lv2" in folder and int(gun.get("level", 1)) == 1, path)
		check(not gun.get("availability", {}).has("mergedInto"), path)
		templates += 1
	for dir in ["res://data/units", "res://data/authored/units"]:
		for path in Store.files(dir):
			var doc = Store.read(path)
			for kit in doc.variants:
				check_form(kit, str(doc.id) + "/" + str(kit.id))
				kits += 1
	check(rifle_users.size() > 1, "shared ground rifle expected")
	check(kits > 100 and templates > 100, "empty catalogue")
	print("WEAPON LEVEL ALIGNMENT templates=", templates, " kits=", kits, " ground rifle users=", rifle_users.size(), " failures=", failures)
	quit(1 if failures else 0)
