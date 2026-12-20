extends SceneTree
var failures := 0

func _initialize(): call_deferred("run")

func check(ok: bool, label: String):
	print("PASS: " if ok else "FAIL: ",label)
	if not ok: failures += 1

func run():
	var s = root.get_node("Session")
	var catalog = root.get_node("Catalog")
	s.save_path = "user://test_roster_revision.json"
	var gm = s.default_config("RGM_79")
	gm.paint_scheme = "blue"
	var slot = gm.duplicate(true)
	slot.hangar_index = 1
	var legacy = {"formation":[slot], "hangar_units":[s.default_config(),gm], "hangar_capacity":30, "unit_experience":{"RGM_79":8000}}
	var file = FileAccess.open(s.save_path,FileAccess.WRITE)
	file.store_string(JSON.stringify(legacy))
	file.close()
	s.load_profile()
	var expected = catalog.entries.filter(func(e):return not e.get("wip",false)).map(func(e):return e.id)
	var ids = s.hangar_units.map(func(item):return item.unit)
	check(ids.size()==expected.size()+1 and expected.all(func(id):return id in ids), "old save receives all %d non-WIP types without WIP grants" % expected.size())
	check(s.inventory_capacity()>=50 and ids.count("RGM_79")==2 and s.hangar_units[1].paint_scheme=="blue" and s.formation[0].hangar_index==1 and s.unit_experience.RGM_79==8000, "duplicates, paint, XP and slot indices preserved")
	check(s.save_profile(),"test profile saved")
	s.load_profile()
	check(ids==s.hangar_units.map(func(item):return item.unit),"reload grants no duplicates")
	var next_id = ids.back()
	s.hangar_units.pop_back()
	s.save_profile()
	s.load_profile()
	check(s.hangar_units.size()==ids.size()-1,"selling a copy cannot farm free grants")
	s.test_roster_ids.erase(next_id)
	s.save_profile()
	s.load_profile()
	check(s.hangar_units.back().unit==next_id, "newly released unit joins existing test save")
	legacy.profile_kind="normal"
	file=FileAccess.open(s.save_path,FileAccess.WRITE)
	file.store_string(JSON.stringify(legacy))
	file.close()
	s.load_profile()
	check(s.hangar_units.size()==2,"explicit non-test profile unchanged")
	quit(failures)
