extends SceneTree
const Stats = preload("res://scripts/ui/unit_statistics.gd")
var failures := 0
var checks := 0
func _initialize(): call_deferred("run")
func check(ok: bool, message: String):
 checks += 1; print("PASS: " if ok else "FAIL: ", message)
 if not ok: failures += 1
func settle():
 for i in range(5): await process_frame
func run():
 root.size = Vector2i(1280, 720)
 var session = root.get_node("Session")
 session.save_path = "user://menu_revision_test.json"; session.formation_presets = []; session.active_formation = "default"; session.reset_formation(); session.create_room()
 var menu = load("res://scenes/main_menu/menu.tscn").instantiate(); root.add_child(menu)
 menu._ask_player_id();await process_frame
 var identity_dialog=menu.get_children().filter(func(node):return node is AcceptDialog)[0]
 var identity_input=identity_dialog.get_children().filter(func(node):return node is LineEdit)[0]
 identity_input.text="Pilot013";identity_input.text_changed.emit(identity_input.text);identity_dialog.confirmed.emit()
 check(session.pilot_name=="Pilot013" and menu.find_child("PilotName",true,false).text=="Pilot013","first-launch ID confirmation persists and updates header")
 menu.show_section("base"); menu.show_page("formation"); await settle()
 var formation = menu.page_content.get_child(0)
 var view = formation.get_node("Body/Cards/Slot0/Column/Preview")
 var target=formation.get_node("Body/Cards/Slot1")
 check(target._can_drop_data(Vector2.ZERO,{"unit_id":"RGM_79"}),"formation card accepts portrait drag")
 target._drop_data(Vector2.ZERO,{"unit_id":"RGM_79"})
 check(session.formation[0].unit==session.formation[1].unit,"duplicate units may occupy separate slots")
 session.formation[1].shield=false
 check(session.formation[0].shield,"duplicate units have independent equipment dictionaries")
 check(is_equal_approx(view.visual.rotation,PI/2),"formation unit preview faces down")
 check(formation.get_node("Body/Cards/Slot0/Column/Actions/Select").disabled,"driver assignment remains unavailable")
 var scale_before: float = view.visual.scale.x
 var alternate: Dictionary = session.default_config("MS_06F"); view.configure(alternate); await settle()
 check(is_equal_approx(scale_before, view.visual.scale.x), "standard units share the same hangar camera scale")
 var title = formation.get_node("Body/Cards/Slot0/Column/Heading/Name")
 title.text = "这是一台名称非常长的测试单位用于检查名称自动滚动完整显示"
 title._process(3.0)
 check(title.scroll_offset > 0 and title.clip_contents and title.tooltip_text == title.text, "long name scrolls without growing the card")
 check(formation.get_node("Header/Switch") is Button, "formation preset switch is authored in scene")
 var original_unit: String = session.formation[0].unit
 var id: String = session.add_formation("测试编组")
 check(session.team_count() == 0, "new named formation starts with four empty slots")
 session.formation[0] = session.default_config("MS_09"); session.save_profile()
 session.select_formation("default")
 check(session.formation[0].unit == original_unit, "switching formation restores original equipment")
 session.select_formation(id); session.load_profile()
 check(session.active_formation == id and session.formation[0].unit == "MS_09", "named formation persists across profile reload")
 session.select_formation("default"); session.room.ready = true
 menu.pages.custom_slot = 0; menu.show_page("customize"); await settle()
 var custom = menu.page_content.get_child(0)
 check(custom.get_node("Body/Model/Info/Body/Performance/Rows").get_child_count() >= 12, "performance retains propulsion and turn parameters without EN")
 check(custom.get_node("Body/Model/Info/Body/Bonuses/Rows").get_child_count() >= 18, "bonuses include all damage defenses and terrain adaptability")
 check(Stats.ratings(custom.model.unit) == Stats.menu_data().units.RGM_79.radar, "native radar equals original JS baseline calculation")
 custom.select_info(2)
 check(custom.get_node("Body/Model/Info/Body/Bonuses").visible and not custom.get_node("Body/Model/Info/Body/Radar").visible, "unit information tabs switch panels")
 custom.select_equipment(1); await settle()
 var options = custom.replacements
 var replacement
 for candidate in options.get_children():
  if candidate is Button and not candidate.disabled: replacement = candidate; break
 check(replacement != null, "selected weapon has legal replacement cards")
 var weapon_before: int = int(custom.model.main_slots[1]); var cost_before: int = int(custom.model.cost)
 if replacement != null:
  var point: Vector2 = replacement.get_global_rect().get_center()
  var motion := InputEventMouseMotion.new(); motion.position = point; root.push_input(motion, true)
  for pressed in [true, false]:
   var click := InputEventMouseButton.new(); click.position = point; click.button_index = MOUSE_BUTTON_LEFT; click.pressed = pressed; root.push_input(click, true); await process_frame
  await settle()
 check(int(custom.model.main_slots[1]) != weapon_before and int(custom.model.cost) != cost_before, "replacement card changes real loadout and COST")
 check(not session.room.ready, "equipment change invalidates room readiness")
 check(custom.get_node("Body/Model/Preview").visual.model.cost == custom.model.cost, "preview and attributes refresh to the same loadout")
 var shield_index: int = custom.entries.find_custom(func(entry): return entry.kind == "shield")
 custom.select_equipment(shield_index); custom.replacements.get_child(0).pressed.emit(); await settle()
 check(float(custom.model.unit.shield.hp) == 0, "shield replacement card removes actual shield")
 custom.armament_tab = 2; custom.refresh_list()
 check(custom.entries.size() == 4, "four part slots match original empty inventory UI")
 menu.show_page("facilities"); await settle()
 var facilities = menu.page_content.get_child(0)
 check(facilities.get_node("Cards").get_child_count() == 5, "five authored facility cards")
 check(facilities.get_node("Cards/hq/Column/Art").layers.size() == 3, "HQ preview uses original layered facility textures")
 facilities.get_node("Cards/factory/Column/Actions/Upgrade").pressed.emit(); await settle()
 var dialog = facilities.get_child(facilities.get_child_count() - 1)
 check(dialog is AcceptDialog and dialog.visible, "facility upgrade opens original unavailable-state dialog")
 dialog.queue_free()
 check(menu.find_child("AnimationEditor", true, false) == null, "WIP editor toolbar excluded")
 menu.queue_free(); await settle()
 print("MENU REVISION ", checks, " checks, ", failures, " failures"); quit(failures)