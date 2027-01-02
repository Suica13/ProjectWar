extends SceneTree
const Rules = preload("res://scripts/core/skill_grades.gd")
var failures := 0

func _initialize():
	call_deferred("run")

func check(ok, message):
	if not ok:
		print("FAIL ", message)
		failures += 1

func run():
	var ui = load("res://scenes/developer/developer.tscn").instantiate()
	root.add_child(ui)
	while ui.session == null or not ui.session.ready_catalog:
		await process_frame
	var session = ui.session
	session.load_unit("RGM_79")
	var unit: Dictionary = session.variant().unit
	unit.abilities = []
	ui.page = 2
	for id in Rules.descriptions:
		var skill: Dictionary = session.skill_templates[id].duplicate(true)
		unit.abilities.append(skill)
		ui.skill_index = unit.abilities.size() - 1
		ui.render()
		var input: SpinBox = ui.right.find_child("SkillGrade", true, false)
		check(input != null and input.min_value == 1 and input.max_value == 3 and input.step == 1, id+" range")
		if input == null: continue
		input.value = 1
		await process_frame
		input = ui.right.find_child("SkillGrade", true, false)
		input.value = 3
		await process_frame
		check(int(skill.level) == 3 and skill.description == Rules.descriptions[id][2], id+" edit")
		check(session.preview_model().unit.abilities.any(func(a):return a.id == id and a.level == 3), id+" preview")
	ui.page = 0
	ui.render()
	var fields := {}
	for spin in ui.middle.find_children("*","SpinBox",true,false):
		var title = spin.get_parent().get_child(0)
		if title is Label: fields[title.text] = spin
	if fields.has("推进器容量"):
		fields["推进器容量"].value = 175
		check(is_equal_approx(unit.duel.boostRecoverSpeed,175/7.5) and is_equal_approx(unit.duel.boostOverHeatRecoverSpeed,35),"linked capacity")
		check(is_equal_approx(fields["过热恢复 / 秒"].value,35),"refresh control")
	else:
		check(false,"capacity control")
	ui.queue_free()
	await process_frame
	print("Skill editor failures=",failures)
	quit(failures)
